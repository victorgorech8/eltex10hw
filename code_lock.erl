-module(code_lock).
-behaviour(gen_statem).
-define(NAME, code_lock_3).

-export([start_link/2, stop/0]).
-export([button/1, set_lock_button/1, set_code/1, reset_attempts/0]).
-export([init/1, callback_mode/0, terminate/3]).
-export([handle_event/4]).

start_link(Code, LockButton) ->
    gen_statem:start_link(
        {local, ?NAME}, ?MODULE, {Code, LockButton}, []).

stop() ->
    gen_statem:stop(?NAME).

button(Button) ->
    gen_statem:cast(?NAME, {button, Button}).

set_lock_button(LockButton) ->
    gen_statem:call(?NAME, {set_lock_button, LockButton}).

set_code(NewCode) ->
    gen_statem:call(?NAME, {set_code, NewCode}).

reset_attempts() ->
    gen_statem:call(?NAME, reset_attempts).

init({Code, LockButton}) ->
    process_flag(trap_exit, true),
    Data = #{code => Code, length => length(Code), buttons => [], attempts => 0, max_attempts => 3},
    {ok, {locked, LockButton}, Data}.

callback_mode() ->
    [handle_event_function, state_enter].

%% State: locked
handle_event(enter, _OldState, {locked, _}, Data) ->
    do_lock(),
    {keep_state, Data#{buttons := [], attempts := 0}};

handle_event(state_timeout, button, {locked, _}, Data) ->
    {keep_state, Data#{buttons := []}};

handle_event(
    cast, {button, Button}, {locked, LockButton},
    #{code := Code, length := Length, buttons := Buttons, 
      attempts := Attempts, max_attempts := MaxAttempts} = Data) ->
    NewButtons =
        if
            length(Buttons) < Length ->
                Buttons;
            true ->
                tl(Buttons)
        end ++ [Button],
    
    if
        NewButtons =:= Code -> % Correct
            {next_state, {open, LockButton}, Data#{buttons := [], attempts := 0}};
        
        length(NewButtons) =:= Length ->
            NewAttempts = Attempts + 1,
            if
                NewAttempts >= MaxAttempts -> 
                    {next_state, suspended, Data#{buttons := [], attempts := NewAttempts},
                     [{state_timeout, 10000, resume}]}; 
                true -> 
                    {keep_state, Data#{buttons := NewButtons, attempts := NewAttempts},
                     [{state_timeout, 30_000, button}]}
            end;
        
        true -> % Incomplete
            {keep_state, Data#{buttons := NewButtons},
             [{state_timeout, 30_000, button}]}
    end;

%% State: suspended
handle_event(enter, _OldState, suspended, _Data) ->
    io:format("Suspended- many incorrect attempts! Waiting 10 seconds~n"),
    {keep_state_and_data, []};

handle_event(state_timeout, resume, suspended, Data) ->
    {next_state, {locked, maps:get(lock_button, Data, b)}, Data#{attempts := 0}};

handle_event(cast, {button, _}, suspended, _Data) ->
    io:format("Lock is suspended. Please wait~n"),
    keep_state_and_data;

%% State: open
handle_event(enter, _OldState, {open, _}, _Data) ->
    do_unlock(),
    {keep_state_and_data,
     [{state_timeout, 10000, lock}]}; % Time in milliseconds

handle_event(state_timeout, lock, {open, LockButton}, Data) ->
    {next_state, {locked, LockButton}, Data};

handle_event(cast, {button, LockButton}, {open, LockButton}, Data) ->
    {next_state, {locked, LockButton}, Data};

handle_event(cast, {button, _}, {open, _}, _Data) ->
    {keep_state_and_data, [postpone]};

%% Common events
handle_event(
    {call, From}, {set_lock_button, NewLockButton},
    {StateName, OldLockButton}, Data
) ->
    {next_state, {StateName, NewLockButton}, Data,
     [{reply, From, OldLockButton}]};



handle_event(
    {call, From}, reset_attempts,
    {locked, LockButton}, Data
) ->
    {keep_state, Data#{attempts := 0},
     [{reply, From, ok}]};

handle_event(
    {call, From}, reset_attempts,
    suspended, Data
) ->
    {next_state, {locked, maps:get(lock_button, Data, b)}, Data#{attempts := 0},
     [{reply, From, ok}]};

handle_event(
    {call, From}, reset_attempts,
    State, Data
) ->
    {keep_state, Data#{attempts := 0},
     [{reply, From, ok}]}.

do_lock() ->
    io:format("Locked~n", []).

do_unlock() ->
    io:format("Open~n", []).

terminate(_Reason, State, _Data) ->
    State =/= locked andalso do_lock(),
    ok.