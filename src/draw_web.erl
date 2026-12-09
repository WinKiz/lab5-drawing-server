-module(draw_web).
-behaviour(supervisor).
-export([start_link/0, init/1, init/2]).

start_link() -> supervisor:start_link(?MODULE, []).

init([]) ->
    Routes = cowboy_router:compile([{'_', [
        {"/ws", draw_ws, []},
        {"/", ?MODULE, {"index.html", <<"text/html; charset=utf-8">>}},
        {"/app.js", ?MODULE, {"app.js", <<"text/javascript; charset=utf-8">>}},
        {"/style.css", ?MODULE, {"style.css", <<"text/css; charset=utf-8">>}}
    ]}]),
    Port = draw_app:get(port, 8080),
    Listener = ranch:child_spec(draw_http, ranch_tcp,
        #{socket_opts => [{port, Port}], max_connections => 100},
        cowboy_clear, #{env => #{dispatch => Routes}}),
    {ok, {{one_for_one, 5, 10}, [Listener]}}.

init(Req, {Name, ContentType} = State) ->
    Path = filename:join([code:priv_dir(draw), "static", Name]),
    Response = case file:read_file(Path) of
        {ok, Body} ->
            cowboy_req:reply(200, #{<<"content-type">> => ContentType}, Body, Req);
        {error, _} -> cowboy_req:reply(404, Req)
    end,
    {ok, Response, State}.
