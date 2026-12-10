-module(draw_ws).
-behaviour(cowboy_websocket).
-export([init/2, websocket_init/1, websocket_handle/2, websocket_info/2, terminate/3]).

% Подготавливает WebSocket и ограничивает размер кадра.
init(Req, _) ->
    {cowboy_websocket, Req, undefined, #{max_frame_size => 4096}}.

% Запускает сессию клиента и наблюдает за ней.
% self() — адрес WebSocket, Pid — адрес новой сессии.
websocket_init(_) ->
    {ok, Pid} = draw_conn_sup:start_connection(self()),
    {[], {Pid, monitor(process, Pid)}}.

% Передаёт текст сессии и закрывает перегруженное соединение.
websocket_handle({text, Text}, State = {Pid, _}) ->
    case process_info(Pid, message_queue_len) of
        {message_queue_len, N} when N < 128 ->
            gen_server:cast(Pid, {text, Text}),
            {[], State};
        _ -> {[{close, 1013, <<"session busy">>}], State}
    end;
websocket_handle(_, State) -> {[], State}.

% Отправляет ответы клиенту и обрабатывает завершение сессии.
websocket_info({send, Frame}, State) -> {[Frame], State};
websocket_info({'DOWN', Ref, process, Pid, slow_client}, State = {Pid, Ref}) ->
    {[{close, 1013, <<"slow client">>}], State};
websocket_info({'DOWN', Ref, process, Pid, _}, State = {Pid, Ref}) ->
    {[{close, 1012, <<"session ended; reconnect">>}], State};
websocket_info(_, State) -> {[], State}.

% Завершает обработку закрытого WebSocket.
terminate(_, _, _) -> ok.
