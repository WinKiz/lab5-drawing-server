-module(draw_registry).
-behaviour(gen_server).
-export([start_link/0, register_tile/2, tile/1]).
-export([init/1, handle_call/3, handle_cast/2]).

% Запускает процесс реестра тайлов.
start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

% Просит реестр сохранить координаты и адрес процесса тайла.
register_tile(Key, Pid) -> gen_server:call(?MODULE, {tile, Key, Pid}).

% Находит адрес тайла по координатам в таблице или у супервизора.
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

% Создаёт таблицу для координат тайлов и адресов процессов.
init([]) ->
    ets:new(?MODULE, [named_table, protected, {read_concurrency, true}]),
    {ok, undefined}.

% Записывает адрес тайла в таблицу и подтверждает регистрацию.
handle_call({tile, Key, Pid}, _, State) ->
    ets:insert(?MODULE, {{tile, Key}, Pid}),
    {reply, ok, State}.

% Принимает асинхронное сообщение, оставляя состояние прежним.
handle_cast(_, State) -> {noreply, State}.
