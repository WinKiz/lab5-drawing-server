-module(draw_app).
-behaviour(application).
-export([start/2, prep_stop/1, stop/1, get/2, dimensions/0]).

start(_, _) ->
    draw_sup:start_link().

prep_stop(State) ->
    % Stop new requests and close sockets before taking the final snapshot.
    _ = supervisor:terminate_child(draw_sup, draw_web),
    _ = draw_store:save(),
    State.

stop(_) -> ok.

get(Key, Default) -> application:get_env(draw, Key, Default).

dimensions() ->
    {get(width, 128), get(height, 128), get(tile_size, 16)}.
