-module(draw_tile).
-behaviour(gen_server).
-export([start_link/1, set_pixel/6, subscribe/2, unsubscribe/2, snapshot/2]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

-record(tile, {key, size, pixels, subscribers = #{}, version = 0}).

start_link(Key) -> gen_server:start_link(?MODULE, Key, []).
set_pixel(Pid, X, Y, Color, Name, Id) ->
    gen_server:call(Pid, {pixel, X, Y, Color, Name, Id}).
subscribe(Pid, Subscriber) -> gen_server:call(Pid, {subscribe, Subscriber}).
unsubscribe(Pid, Subscriber) -> gen_server:cast(Pid, {unsubscribe, Subscriber}).
snapshot(Pid, Timeout) -> gen_server:call(Pid, snapshot, Timeout).

init(Key) ->
    {_, _, Size} = draw_app:dimensions(),
    Pixels = draw_store:load_tile(Key),
    ok = draw_registry:register_tile(Key, self()),
    {ok, #tile{key = Key, size = Size, pixels = Pixels}}.

handle_call({pixel, X, Y, Color, Name, Id}, _, State = #tile{size = Size})
  when is_integer(X), X >= 0, X < Size, is_integer(Y), Y >= 0, Y < Size,
       is_integer(Color), Color >= 0, Color =< 15 ->
    #tile{key = {TX, TY}, pixels = Old, subscribers = Subs, version = Version} = State,
    Pixels = case Color of
        0 -> maps:remove({X, Y}, Old);
        _ -> Old#{{X, Y} => Color}
    end,
    Change = #{x => TX * Size + X, y => TY * Size + Y, color => Color, by => Name},
    Update = case Id of undefined -> Change; _ -> Change#{id => Id} end,
    Next = Version + 1,
    maps:foreach(fun(Pid, _) -> notify(Pid, Next, Update) end, Subs),
    {reply, ok, State#tile{pixels = Pixels, version = Next}};
handle_call({pixel, _, _, _, _, _}, _, State) ->
    {reply, {error, invalid_pixel}, State};
handle_call({subscribe, Pid}, _, State = #tile{subscribers = Subs}) ->
    New = case maps:is_key(Pid, Subs) of
        true -> Subs;
        false -> Subs#{Pid => monitor(process, Pid)}
    end,
    {reply, ok, State#tile{subscribers = New}};
handle_call(snapshot, _, State = #tile{version = Version, pixels = Pixels}) ->
    {reply, {Version, Pixels}, State}.

handle_cast({unsubscribe, Pid}, State) -> {noreply, remove(Pid, State)}.
handle_info({'DOWN', _, process, Pid, _}, State) -> {noreply, remove(Pid, State)}.

remove(Pid, State = #tile{subscribers = Subs}) ->
    case maps:take(Pid, Subs) of
        {Ref, Remaining} ->
            demonitor(Ref, [flush]),
            State#tile{subscribers = Remaining};
        error -> State
    end.

notify(Pid, Version, Update) ->
    case process_info(Pid, message_queue_len) of
        {message_queue_len, N} when N < 128 -> Pid ! {pixel, self(), Version, Update};
        {message_queue_len, _} -> exit(Pid, slow_client);
        undefined -> ok
    end.
