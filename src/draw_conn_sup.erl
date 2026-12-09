-module(draw_conn_sup).
-behaviour(supervisor).
-export([start_link/0, start_connection/1, init/1]).

% Запускает супервизор клиентских соединений.
start_link() -> supervisor:start_link({local, ?MODULE}, ?MODULE, []).

% Запускает временный процесс сессии для WebSocket.
start_connection(Socket) ->
    Child = #{id => make_ref(), restart => temporary,
              start => {draw_connection, start_link, [Socket]}},
    supervisor:start_child(?MODULE, Child).

% Подготавливает супервизор с пустым списком соединений.
init([]) -> {ok, {{one_for_one, 5, 10}, []}}.
