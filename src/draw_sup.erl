-module(draw_sup).
-behaviour(supervisor).
-export([start_link/0, init/1]).

start_link() -> supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    Children = [child(draw_registry, worker), child(draw_store, worker),
                child(draw_tile_sup, supervisor), child(draw_conn_sup, supervisor),
                child(draw_web, supervisor)],
    {ok, {{one_for_one, 5, 10}, Children}}.

child(Module, Type) ->
    #{id => Module, start => {Module, start_link, []}, type => Type}.
