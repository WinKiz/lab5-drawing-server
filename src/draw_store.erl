-module(draw_store).
-behaviour(gen_server).
-export([start_link/0, save/0, load_tile/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

% Запускает процесс хранения снимков холста.
start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).
% Запрашивает сохранение холста и ждёт результата.
save() -> gen_server:call(?MODULE, save, infinity).

% Возвращает сохранённые пиксели указанного тайла.
load_tile(Key) ->
    [{saved, Tiles}] = ets:lookup(?MODULE, saved),
    maps:get(Key, Tiles, #{}).

% Подготавливает путь, загружает снимок и запускает таймер сохранения.
init([]) ->
    Path = filename:join(draw_app:get(data_dir, "data"), "canvas.term"),
    ok = filelib:ensure_dir(Path),
    ets:new(?MODULE, [named_table, protected]),
    ets:insert(?MODULE, {saved, read_snapshot(Path)}),
    schedule(),
    {ok, Path}.

% Обрабатывает запрос на сохранение холста.
handle_call(save, _, Path) -> {reply, write_snapshot(Path), Path}.
% По таймеру сохраняет холст и планирует следующее сохранение.
handle_info(save, Path) ->
    _ = write_snapshot(Path),
    schedule(),
    {noreply, Path}.

% Назначает время следующего сохранения.
schedule() -> erlang:send_after(draw_app:get(snapshot_ms, 5000), self(), save).

% Читает снимок с диска и проверяет размеры холста.
read_snapshot(Path) ->
    Shape = draw_app:dimensions(),
    case file:read_file(Path) of
        {ok, Data} ->
            try binary_to_term(Data, [safe]) of
                {Shape, Tiles} when is_map(Tiles) -> Tiles;
                _ -> #{}
            catch error:badarg -> #{} end;
        {error, enoent} -> #{};
        {error, Reason} -> error({read_snapshot, Reason})
    end.

% Собирает снимки тайлов и сохраняет их в файл.
write_snapshot(Path) ->
    try
        Tiles = maps:from_list([read_tile(Key) || Key <- draw_tile_sup:keys()]),
        Data = term_to_binary({draw_app:dimensions(), Tiles}),
        Temp = Path ++ ".tmp",
        ok = file:write_file(Temp, Data, [sync]),
        ok = file:rename(Temp, Path),
        ets:insert(?MODULE, {saved, Tiles}),
        ok
    catch Class:Reason ->
        logger:warning("Canvas save failed: ~p:~p", [Class, Reason]),
        {error, Reason}
    end.

% Получает текущие пиксели одного тайла.
read_tile(Key) ->
    {_, Pixels} = draw_tile:snapshot(draw_registry:tile(Key), 500),
    {Key, Pixels}.

% Принимает асинхронное сообщение без изменения состояния.
handle_cast(_, State) -> {noreply, State}.
