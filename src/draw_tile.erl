-module(draw_tile).
-behaviour(gen_server).
-export([start_link/1, set_pixel/6, subscribe/2, unsubscribe/2, snapshot/2]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

-record(tile, {key, size, pixels, subscribers = #{}, version = 0}).

% Запускает процесс тайла с заданными координатами.
start_link(Key) -> gen_server:start_link(?MODULE, Key, []).
% Просит тайл изменить пиксель и ждёт ответа.
% Pid — адрес тайла, X и Y — координаты внутри него.
set_pixel(Pid, X, Y, Color, Name, Id) ->
    gen_server:call(Pid, {pixel, X, Y, Color, Name, Id}).
% Подписывает процесс на изменения тайла.
subscribe(Pid, Subscriber) -> gen_server:call(Pid, {subscribe, Subscriber}).
% Отправляет запрос на отписку от изменений тайла.
unsubscribe(Pid, Subscriber) -> gen_server:cast(Pid, {unsubscribe, Subscriber}).
% Запрашивает версию и пиксели тайла с ограничением времени ожидания.
snapshot(Pid, Timeout) -> gen_server:call(Pid, snapshot, Timeout).

% Загружает пиксели тайла и регистрирует его адрес.
init(Key) ->
    {_, _, Size} = draw_app:dimensions(),
    Pixels = draw_store:load_tile(Key),
    ok = draw_registry:register_tile(Key, self()),
    {ok, #tile{key = Key, size = Size, pixels = Pixels}}.

% Обрабатывает запись пикселя, подписку и запрос снимка.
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
% Здесь Pid — адрес подписчика (Subscriber из subscribe/2).
handle_call({subscribe, Pid}, _, State = #tile{subscribers = Subs}) ->
    New = case maps:is_key(Pid, Subs) of
        true -> Subs;
        false -> Subs#{Pid => monitor(process, Pid)}
    end,
    {reply, ok, State#tile{subscribers = New}};
handle_call(snapshot, _, State = #tile{version = Version, pixels = Pixels}) ->
    {reply, {Version, Pixels}, State}.

% Обрабатывает отписку от тайла.
handle_cast({unsubscribe, Pid}, State) -> {noreply, remove(Pid, State)}.
% Удаляет подписчика после завершения его процесса.
handle_info({'DOWN', _, process, Pid, _}, State) -> {noreply, remove(Pid, State)}.

% Удаляет подписчика и снимает монитор его процесса.
remove(Pid, State = #tile{subscribers = Subs}) ->
    case maps:take(Pid, Subs) of
        {Ref, Remaining} ->
            demonitor(Ref, [flush]),
            State#tile{subscribers = Remaining};
        error -> State
    end.

% Отправляет изменение подписчику или завершает перегруженную сессию.
% Pid — адрес подписчика, self() — адрес тайла.
notify(Pid, Version, Update) ->
    case process_info(Pid, message_queue_len) of
        {message_queue_len, N} when N < 128 -> Pid ! {pixel, self(), Version, Update};
        {message_queue_len, _} -> exit(Pid, slow_client);
        undefined -> ok
    end.
