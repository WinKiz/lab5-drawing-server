-module(draw_web).
-behaviour(supervisor).
-export([start_link/0, init/1, init/2]).

% Запускает супервизор сетевого сервера.
start_link() -> supervisor:start_link(?MODULE, []).

% Настраивает маршруты и создаёт описание сетевого слушателя для супервизора.
init([]) ->
    % Cowboy выбирает обработчик по пути запроса; '_' подходит для любого хоста.
    Routes = cowboy_router:compile([{'_', [
        % WebSocket-запрос передаётся обработчику draw_ws.
        {"/ws", draw_ws, []},
        % Запросы файлов обрабатывает init/2 этого модуля; передаём имя и тип файла.
        {"/", ?MODULE, {"index.html", <<"text/html; charset=utf-8">>}},
        {"/app.js", ?MODULE, {"app.js", <<"text/javascript; charset=utf-8">>}},
        {"/style.css", ?MODULE, {"style.css", <<"text/css; charset=utf-8">>}}
    ]}]),
    % Получаем порт из настроек приложения, 8080 — значение по умолчанию.
    Port = draw_app:get(port, 8080),
    % Ranch создаёт описание слушателя: имя, транспорт, настройки и маршруты Cowboy.
    Listener = ranch:child_spec(draw_http, ranch_tcp,
        #{socket_opts => [{port, Port}], max_connections => 100},
        cowboy_clear, #{env => #{dispatch => Routes}}),
    % Супервизор запустит слушатель и при необходимости перезапустит его.
    {ok, {{one_for_one, 5, 10}, [Listener]}}.

% Cowboy вызывает этот вариант init для запроса статического файла.
init(Req, {Name, ContentType} = State) ->
    % Собираем путь к файлу в папке priv/static приложения draw.
    Path = filename:join([code:priv_dir(draw), "static", Name]),
    % Отправляем файл с его типом при успехе или ответ 404 при ошибке чтения.
    Response = case file:read_file(Path) of
        {ok, Body} ->
            cowboy_req:reply(200, #{<<"content-type">> => ContentType}, Body, Req);
        {error, _} -> cowboy_req:reply(404, Req)
    end,
    % Возвращаем Cowboy обработанный запрос и прежние параметры маршрута.
    {ok, Response, State}.
