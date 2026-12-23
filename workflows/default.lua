-- Workflow step types and their supported options:
-- Load with /addon load overflow; run a workflow with /overflow start [name].
-- Other commands: /overflow pause, resume, stop, debug, and next.
-- /overflow output none|chat|imgui selects the saved, per-character message
-- destination. Chat is the default; imgui shows the latest 100 messages.
-- Set navmesh = 'Zone.nav' in the workflow table to load a trusted Detour MSET
-- file from workflows. Both movement step types then use the mesh; without it,
-- movement is direct unless a step supplies an explicit navigation callback.
-- Optional navmesh_clearance = 0.4 sets wall clearance in world units (default
-- 0.4, greater than 0 and at most 10), separate from destination tolerance.
-- A route fails if the mesh cannot provide the requested clearance, including
-- at the start or endpoint. Adjust position or use a smaller clearance.
-- The mesh is static and may not reflect game obstacles. Supervise movement.
--   move_to accepts an optional z height for navmesh lookup. If omitted, the
--   player's current height is used for the destination.
--   move_to:  { type = 'move_to', x = 123.4, y = 56.7, tolerance = 0.3 }
--             Moves directly toward world X/Y until the tolerance threshold is reached.
--             point = function(state, step) return x, y, z end supplies a dynamic point.
--             check = function(state, step) return 'label' or nil end runs while moving;
--             a label stops movement and jumps to that step.
--   move_to_target:
--             { type = 'move_to_target', name = 'NPC Name', tolerance = 2.0, timeout = 30 }
--             Moves toward the nearest exact, case-insensitive name match, updating its
--             position while moving. Omit name to use the current target. The selected
--             entity is held for the step; this does not change the in-game target.
--             Distance is 2D; tolerance defaults to 0.3 and timeout to 30 seconds.
--             Both must be positive. Missing/lost targets or a timeout stop the workflow.
--             Set on_target_unavailable to a label to handle a missing or lost target.
--             on_position = function(state, x, y, z, index, id) end observes the live target.
--   move_to and move_to_target may optionally specify navigation = function(px, py, x, y).
--             Return next_x, next_y, true for the destination or false for a waypoint;
--             return nil, nil, nil, error_message when no safe route is available.
--             A workflow navmesh takes precedence over a step navigation callback.
--             Navigation is checked each tick, with stuck detection and a timeout
--             (30 seconds by default, configurable via timeout).
--   label:    { label = 'turn_in', type = 'target', name = 'NPC Name' }
--             Gives a step a jump target name for branch/jump/call/loop flow control.
--   wait:     { type = 'wait', duration = 1.0 }
--             Pauses execution for the given number of seconds.
--   fail:     { type = 'fail', message = 'Target unavailable' }
--             Stops the workflow with an error; message may also be a function(state, step).
--   pause:    { type = 'pause', to = 'retry_label', message = 'Adjust position' }
--             Pauses immediately and resumes at the given label; message may be a function.
--   interact: { type = 'interact' }
--             Sends the Enter key to interact with the current target or UI prompt.
--             Optionally set guard = function(state, step) return true or false end
--             and on_guard_failed = 'label'. The guard runs just before the keypress;
--             a false result jumps to the label instead of sending the key.
--   menu:     { type = 'menu', actions = T{ 'down', 'enter' }, delay = 0.25 }
--             Executes a fixed sequence of menu keys in order (up/down/left/right/enter);
--             delay adds a pause between each keypress.
--   target:   { type = 'target', name = 'NPC Name' }
--             Resolves a nearby entity by name and sets it as the current target.
--   wait_for_text:
--             { type = 'wait_for_text', pattern = 'You find a' }
--             { type = 'wait_for_text', contains = 'You find a' }
--             { type = 'wait_for_text', when = function(state, step) return true end }
--             Waits for a new line of incoming text that matches the condition.
--   set_flag: { type = 'set_flag', key = 'did_start', value = true }
--             Stores arbitrary workflow state in state.flags[key].
--   branch:   { type = 'branch', when = some_function, if_true = 'label_a', if_false = 'label_b' }
--             Evaluates a trusted Lua function and jumps to the given label or index.
--   jump:     { type = 'jump', to = 'label_name' }
--             Jumps unconditionally to a label or numeric step index.
--   call:     { type = 'call', to = 'subroutine_label' }
--             Pushes the next step onto a call stack, then jumps to the target.
--   return:   { type = 'return' }
--             Returns to the step after the most recent call.
--   loop:     { type = 'loop', to = 'label_name', count = 3 }
--             Loops back either a fixed number of times or while a when function returns true.
--   record_item:
--             { type = 'record_item', run = function(state, step) end }
--             Runs trusted workflow code for custom bookkeeping, then advances.
--   call_fn:
--             { type = 'call_fn', run = function(state, step) return 'next_label' end }
--             Runs trusted workflow code and optionally jumps to a returned label or index.
--
-- The workflow is order-sensitive: each step runs in sequence and advances only when the
-- completion condition for that step is satisfied.

return T{
    name = 'default',
    navmesh = '',

    steps = T{
        { type = 'move_to', x = 0, y = 0, tolerance = 0.3 },
        { type = 'wait', duration = 1.0 },
        { type = 'target', name = 'Moogle' },
        { type = 'interact' },
        { type = 'wait', duration = 0.5 },
        { type = 'menu', actions = T{ 'down', 'enter', 'enter' }, delay = 0.5 },
    },
};
