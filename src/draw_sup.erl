-module(draw_sup).
-behaviour(supervisor).
-export([start_link/0, init/1]).

% Запускает главный супервизор и регистрирует его имя.
start_link() -> supervisor:start_link({local, ?MODULE}, ?MODULE, []).

% Задаёт порядок запуска детей и правила их перезапуска.
init([]) ->
    Children = [child(draw_registry, worker), child(draw_store, worker),
                child(draw_tile_sup, supervisor), child(draw_conn_sup, supervisor),
                child(draw_web, supervisor)],
    {ok, {{one_for_one, 5, 10}, Children}}.

% Составляет описание запуска и типа дочернего процесса.
child(Module, Type) ->
    #{id => Module, start => {Module, start_link, []}, type => Type}.
