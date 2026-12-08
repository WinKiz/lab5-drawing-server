-module(draw_tile_sup).
-behaviour(supervisor).
-export([start_link/0, init/1, keys/0]).

start_link() -> supervisor:start_link({local, ?MODULE}, ?MODULE, []).

keys() ->
    {Width, Height, Size} = draw_app:dimensions(),
    [{TX, TY} || TY <- lists:seq(0, (Height - 1) div Size),
                 TX <- lists:seq(0, (Width - 1) div Size)].

init([]) ->
    Children = [#{id => Key, start => {draw_tile, start_link, [Key]}}
                || Key <- keys()],
    {ok, {{one_for_one, 5, 10}, Children}}.
