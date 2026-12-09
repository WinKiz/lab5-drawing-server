-module(draw_app).
-behaviour(application).
-export([start/2, prep_stop/1, stop/1, get/2, dimensions/0]).

% Запускает главный супервизор приложения.
start(_, _) ->
    draw_sup:start_link().

% Перед остановкой закрывает сетевой сервер и сохраняет холст.
prep_stop(State) ->
    % Stop new requests and close sockets before taking the final snapshot.
    _ = supervisor:terminate_child(draw_sup, draw_web),
    _ = draw_store:save(),
    State.

% Завершает остановку приложения.
stop(_) -> ok.

% Читает настройку приложения или возвращает значение по умолчанию.
get(Key, Default) -> application:get_env(draw, Key, Default).

% Возвращает ширину, высоту холста и размер тайла.
dimensions() ->
    {get(width, 128), get(height, 128), get(tile_size, 16)}.
