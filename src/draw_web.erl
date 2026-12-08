-module(draw_web).
-behaviour(supervisor).
-export([start_link/0, init/1]).

start_link() -> supervisor:start_link(?MODULE, []).

init([]) ->
    Routes = cowboy_router:compile([{'_', [
        {"/ws", draw_ws, []},
        {"/", cowboy_static, {priv_file, draw, "static/index.html"}},
        {"/[...]", cowboy_static, {priv_dir, draw, "static"}}
    ]}]),
    Port = draw_app:get(port, 8080),
    Listener = ranch:child_spec(draw_http, ranch_tcp,
        #{socket_opts => [{port, Port}], max_connections => 100},
        cowboy_clear, #{env => #{dispatch => Routes}}),
    {ok, {{one_for_one, 5, 10}, [Listener]}}.
