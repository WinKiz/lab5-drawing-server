-module(draw_registry).
-behaviour(gen_server).
-export([start_link/0, register_tile/2, tile/1, player/2]).
-export([init/1, handle_call/3, handle_info/2]).

start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

register_tile(Key, Pid) -> gen_server:call(?MODULE, {tile, Key, Pid}).
player(Id, Pid) -> gen_server:call(?MODULE, {player, Id, Pid}).

tile(Key) ->
    case ets:lookup(?MODULE, {tile, Key}) of
        [{_, Pid}] -> Pid;
        [] ->
            % A restarted registry can recover live tiles from their supervisor.
            case lists:keyfind(Key, 1, supervisor:which_children(draw_tile_sup)) of
                {Key, Pid, _, _} when is_pid(Pid) -> Pid;
                _ -> error(tile_unavailable)
            end
    end.

init([]) ->
    ets:new(?MODULE, [named_table, protected, {read_concurrency, true}]),
    {ok, #{}}.

handle_call({tile, Key, Pid}, _, Players) ->
    ets:insert(?MODULE, {{tile, Key}, Pid}),
    {reply, ok, Players};
handle_call({player, Id, Pid}, _, Players) ->
    Ref = monitor(process, Pid),
    ets:insert(?MODULE, {{player, Id}, Pid}),
    {reply, ok, Players#{Ref => Id}}.

handle_info({'DOWN', Ref, process, _, _}, Players) ->
    case maps:take(Ref, Players) of
        {Id, Remaining} ->
            ets:delete(?MODULE, {player, Id}),
            {noreply, Remaining};
        error -> {noreply, Players}
    end.
