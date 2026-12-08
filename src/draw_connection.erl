-module(draw_connection).
-behaviour(gen_server).
-export([start_link/1]).
-export([init/1, handle_cast/2, handle_info/2, terminate/2]).

-record(conn, {socket, name, tiles = [], versions = #{}, credits, last_ms}).

start_link(Socket) -> gen_server:start_link(?MODULE, Socket, []).

init(Socket) ->
    monitor(process, Socket),
    {ok, #conn{socket = Socket, credits = draw_app:get(burst, 40) * 1000,
               last_ms = erlang:monotonic_time(millisecond)}}.

handle_cast({text, Text}, State) when byte_size(Text) > 4096 ->
    {noreply, fail(message_too_large, <<"maximum message size is 4096 bytes">>, State)};
handle_cast({text, Text}, State) ->
    {noreply, request(decode(Text), State)}.

handle_info({pixel, Tile, Version, Update}, State = #conn{versions = Versions}) ->
    case maps:find(Tile, Versions) of
        {ok, Seen} when Version > Seen ->
            send(#{type => pixels, changes => [Update]}, State),
            {noreply, State#conn{versions = Versions#{Tile => Version}}};
        _ -> {noreply, State}
    end;
handle_info({'DOWN', _, process, Socket, _}, State = #conn{socket = Socket}) ->
    {stop, normal, State};
handle_info({'DOWN', _, process, _, _}, State) ->
    % Reconnecting subscribes the client to the new tile and sends its snapshot.
    {stop, normal, State}.

terminate(_, #conn{tiles = Tiles}) ->
    lists:foreach(fun({_, Pid}) -> draw_tile:unsubscribe(Pid, self()) end, Tiles).

decode(Text) ->
    try json:decode(Text)
    catch error:_ -> invalid_json end.

request(invalid_json, State) ->
    fail(bad_json, <<"invalid JSON">>, State);
request(#{<<"type">> := <<"join">>, <<"name">> := Name}, State = #conn{name = undefined}) ->
    case valid_name(Name) of
        true -> join(Name, State);
        false -> fail(bad_request, <<"name must contain 1 to 32 printable characters">>, State)
    end;
request(#{<<"type">> := <<"join">>}, State) ->
    fail(bad_request, <<"invalid or repeated join">>, State);
request(#{<<"type">> := Type}, State = #conn{name = undefined})
  when Type =:= <<"pixel">>; Type =:= <<"pixels">>; Type =:= <<"resync">> ->
    fail(not_joined, <<"send join first">>, State);
request(#{<<"type">> := <<"pixel">>} = Pixel, State) ->
    case validate(Pixel) of
        {ok, Valid} -> apply_pixels([Valid], State);
        {error, Code, Message} -> fail(Code, Message, State)
    end;
request(#{<<"type">> := <<"pixels">>, <<"changes">> := Changes}, State)
  when is_list(Changes), length(Changes) >= 1, length(Changes) =< 40 ->
    Results = [validate(Pixel) || Pixel <- Changes],
    case lists:keyfind(error, 1, Results) of
        {error, Code, Message} -> fail(Code, Message, State);
        false -> apply_pixels([Pixel || {ok, Pixel} <- Results], State)
    end;
request(#{<<"type">> := <<"viewport">>}, State) ->
    fail(unsupported_viewport, <<"all tiles are subscribed">>, State);
request(#{<<"type">> := <<"resync">>}, State) ->
    send_snapshot(State);
request(_, State) ->
    fail(bad_request, <<"unknown type or invalid fields">>, State).

valid_name(Name) when is_binary(Name) ->
    case unicode:characters_to_list(Name) of
        Chars when is_list(Chars), length(Chars) >= 1, length(Chars) =< 32 ->
            string:trim(Chars) =/= [] andalso
            lists:all(fun(C) -> C >= 32 andalso (C < 127 orelse C > 159) end, Chars);
        _ -> false
    end;
valid_name(_) -> false.

validate(#{<<"x">> := X, <<"y">> := Y, <<"color">> := Color} = Pixel)
  when is_integer(X), is_integer(Y) ->
    {Width, Height, _} = draw_app:dimensions(),
    if
        X < 0; X >= Width; Y < 0; Y >= Height ->
            {error, out_of_bounds, <<"pixel is outside the canvas">>};
        not is_integer(Color); Color < 0; Color > 15 ->
            {error, bad_color, <<"color must be an integer from 0 to 15">>};
        true ->
            {ok, {X, Y, Color, maps:get(<<"id">>, Pixel, undefined)}}
    end;
validate(_) -> {error, bad_request, <<"expected integer x and y and a color">>}.

join(Name, State) ->
    Id = integer_to_binary(erlang:unique_integer([positive, monotonic])),
    ok = draw_registry:player(<<"p-", Id/binary>>, self()),
    Tiles = [subscribe(Key) || Key <- draw_tile_sup:keys()],
    {Width, Height, TileSize} = draw_app:dimensions(),
    send(#{type => welcome, playerId => <<"p-", Id/binary>>, width => Width,
           height => Height, tileSize => TileSize, palette => palette()}, State),
    send_snapshot(State#conn{name = Name, tiles = Tiles}).

subscribe(Key) ->
    Pid = draw_registry:tile(Key),
    monitor(process, Pid),
    ok = draw_tile:subscribe(Pid, self()),
    {Key, Pid}.

send_snapshot(State = #conn{tiles = Tiles}) ->
    {Width, Height, Size} = draw_app:dimensions(),
    Captures = [{Key, Pid, draw_tile:snapshot(Pid, 1000)} || {Key, Pid} <- Tiles],
    Versions = maps:from_list([{Pid, Version} || {_, Pid, {Version, _}} <- Captures]),
    Pixels = maps:from_list([{Key, Tile} || {Key, _, {_, Tile}} <- Captures]),
    Bytes = << <<(pixel_at(X, Y, Size, Pixels))>> ||
              Y <- lists:seq(0, Height - 1), X <- lists:seq(0, Width - 1) >>,
    send(#{type => snapshot, width => Width, height => Height, encoding => base64,
           pixels => base64:encode(Bytes)}, State),
    State#conn{versions = Versions}.

pixel_at(X, Y, Size, Tiles) ->
    Tile = maps:get({X div Size, Y div Size}, Tiles),
    maps:get({X rem Size, Y rem Size}, Tile, 0).

apply_pixels(Pixels, State = #conn{credits = Credits, last_ms = Last, name = Name}) ->
    Now = erlang:monotonic_time(millisecond),
    Available = min(draw_app:get(burst, 40) * 1000,
                    Credits + (Now - Last) * draw_app:get(rate, 20)),
    Cost = length(Pixels) * 1000,
    Updated = State#conn{credits = Available, last_ms = Now},
    case Available >= Cost of
        true ->
            {_, _, Size} = draw_app:dimensions(),
            lists:foreach(fun({X, Y, Color, Id}) ->
                Pid = draw_registry:tile({X div Size, Y div Size}),
                ok = draw_tile:set_pixel(Pid, X rem Size, Y rem Size, Color, Name, Id)
            end, Pixels),
            Updated#conn{credits = Available - Cost};
        false -> fail(rate_limited, <<"too many pixels">>, Updated)
    end.

fail(Code, Message, State) ->
    send(#{type => error, code => Code, message => Message}, State),
    State.

send(Value, #conn{socket = Socket}) ->
    case process_info(Socket, message_queue_len) of
        {message_queue_len, N} when N < 128 ->
            Socket ! {send, {text, iolist_to_binary(json:encode(Value))}};
        {message_queue_len, _} -> exit(slow_client);
        undefined -> exit(normal)
    end.

palette() ->
    [<<"#ffffff">>, <<"#000000">>, <<"#ff0000">>, <<"#ff8800">>,
     <<"#ffee00">>, <<"#99dd00">>, <<"#00aa44">>, <<"#00bbcc">>,
     <<"#2288ff">>, <<"#0033aa">>, <<"#7733cc">>, <<"#ee55aa">>,
     <<"#884422">>, <<"#777777">>, <<"#bbbbbb">>, <<"#ffcc99">>].
