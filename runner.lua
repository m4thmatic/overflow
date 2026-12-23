local runner = {};

local state = nil;
local movement = nil;
local workflow_loader = nil;
local navmesh = nil;
local addon_file = nil;

local function log(msg)
    addon.output.log(msg);
end

local function quote(value)
    return '\'' .. tostring(value) .. '\'';
end

local function stop_with_error(msg)
    state.active = false;
    state.last_status = 'error';
    if (state.pending_key_up ~= nil) then
        AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey ' .. state.pending_key_up .. ' up');
        state.pending_key_up = nil;
        state.pending_key_release_at = 0;
    end
    movement.stop_moving();
    navmesh.close();
    state.navmesh_loaded = false;
    log(msg);
end

local function queue_key(key)
    if (key == nil or key == '') then
        return false;
    end

    if (state.pending_key_up ~= nil) then
        return false;
    end

    AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey ' .. key .. ' down');
    state.pending_key_up = key;
    state.pending_key_release_at = os.clock() + 0.1;
    return true;
end

local function process_pending_key_release()
    if (state.pending_key_up == nil) then
        return true;
    end

    if (os.clock() < state.pending_key_release_at) then
        return false;
    end

    AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey ' .. state.pending_key_up .. ' up');
    state.pending_key_up = nil;
    state.pending_key_release_at = 0;
    return true;
end

local function advance_step()
    state.move_target_index = nil;
    state.move_target_id = nil;
    state.navigation_progress = nil;
    navmesh.reset();
    state.step_index = state.step_index + 1;
    state.step_started_at = os.clock();
    state.menu_action_index = 1;
    state.menu_action_started_at = 0;

    if (state.workflow ~= nil and state.step_index > #state.workflow.steps) then
        state.active = false;
        state.last_status = 'complete';
        movement.stop_moving();
        navmesh.close();
        state.navmesh_loaded = false;
        log('Workflow complete.');
    end
end

local function set_step_index(index)
    state.move_target_index = nil;
    state.move_target_id = nil;
    state.navigation_progress = nil;
    navmesh.reset();
    state.step_index = index;
    state.step_started_at = os.clock();
    state.menu_action_index = 1;
    state.menu_action_started_at = 0;
end

local function jump_to(target)
    if (type(target) == 'number') then
        if (target < 1 or target > #state.workflow.steps) then
            stop_with_error('Workflow stopped: invalid step index jump.');
            return false;
        end

        set_step_index(target);
        return true;
    end

    if (type(target) == 'string') then
        local index = state.labels[target];
        if (index == nil) then
            stop_with_error('Workflow stopped: unknown label "' .. target .. '".');
            return false;
        end

        set_step_index(index);
        return true;
    end

    stop_with_error('Workflow stopped: invalid jump target.');
    return false;
end

local function resolve_point(step)
    if (type(step.point) == 'function') then
        return step.point(state, step);
    end
    if (step.x ~= nil and step.y ~= nil) then
        return step.x, step.y, step.z;
    end

    if (type(step.target) == 'table' and step.target.kind == 'point') then
        return step.target.x, step.target.y;
    end

    return nil, nil;
end

local function resolve_target_name(step)
    if (step.name ~= nil) then
        return step.name;
    end

    if (type(step.target) == 'table' and step.target.kind == 'name') then
        return step.target.name;
    end

    return nil;
end

local function matches_text(step)
    if (state.last_text == nil or state.last_text_at < state.step_started_at) then
        return false;
    end

    if (type(step.when) == 'function') then
        return step.when(state, step) == true;
    end

    if (type(step.pattern) == 'string') then
        return string.match(state.last_text, step.pattern) ~= nil;
    end

    if (type(step.contains) == 'string') then
        return state.last_text:find(step.contains, 1, true) ~= nil;
    end

    if (type(step.equals) == 'string') then
        return state.last_text == step.equals;
    end

    return false;
end

local function invoke_step_function(step, field_name)
    local fn = step[field_name];
    if (type(fn) ~= 'function') then
        return nil;
    end

    return fn(state, step);
end

local function index_labels(workflow)
    state.labels = {};

    for i = 1, #workflow.steps do
        local step = workflow.steps[i];
        local label = step.label;
        if (type(label) == 'string' and label ~= '') then
            state.labels[label] = i;
        end
    end
end

local function is_auto_debug_step(step)
    local step_type = step.type or 'wait';
    return (
        step_type == 'wait' or
        step_type == 'wait_for_text'
    );
end

local function format_step(step)
    local step_type = step.type or 'wait';
    local prefix = '[' .. tostring(state.step_index) .. '] ' .. step_type;

    if (step.label ~= nil and step.label ~= '') then
        prefix = prefix .. ' label=' .. quote(step.label);
    end

    if (step_type == 'move_to') then
        local x, y = resolve_point(step);
        return prefix .. ' x=' .. tostring(x) .. ' y=' .. tostring(y) .. ' tolerance=' .. tostring(step.tolerance or 0.3);
    end

    if (step_type == 'move_to_target') then
        return prefix .. ' name=' .. quote(resolve_target_name(step) or '<current>') ..
            ' tolerance=' .. tostring(step.tolerance or 0.3) .. ' timeout=' .. tostring(step.timeout or 30);
    end

    if (step_type == 'wait') then
        return prefix .. ' duration=' .. tostring(step.duration or 1.0);
    end

    if (step_type == 'interact') then
        return prefix .. ' key=' .. quote(step.key or 'enter');
    end

    if (step_type == 'menu') then
        local actions = step.actions or T{};
        local list = '';
        for i = 1, #actions do
            if (i > 1) then
                list = list .. ',';
            end
            list = list .. tostring(actions[i]);
        end
        return prefix .. ' actions=[' .. list .. '] delay=' .. tostring(step.delay or 0.0);
    end

    if (step_type == 'target') then
        return prefix .. ' name=' .. quote(resolve_target_name(step) or '');
    end

    if (step_type == 'wait_for_text') then
        if (type(step.pattern) == 'string') then
            return prefix .. ' pattern=' .. quote(step.pattern);
        end
        if (type(step.contains) == 'string') then
            return prefix .. ' contains=' .. quote(step.contains);
        end
        if (type(step.equals) == 'string') then
            return prefix .. ' equals=' .. quote(step.equals);
        end
        return prefix .. ' when=<function>';
    end

    if (step_type == 'set_flag') then
        return prefix .. ' key=' .. quote(step.key or '') .. ' value=' .. tostring(step.value);
    end

    if (step_type == 'branch') then
        return prefix .. ' if_true=' .. quote(step.if_true or '') .. ' if_false=' .. quote(step.if_false or '');
    end

    if (step_type == 'jump' or step_type == 'call' or step_type == 'loop') then
        return prefix .. ' to=' .. quote(step.to or '') .. (step.count ~= nil and (' count=' .. tostring(step.count)) or '');
    end

    if (step_type == 'return') then
        return prefix;
    end

    if (step_type == 'record_item' or step_type == 'call_fn') then
        return prefix .. ' run=<function>';
    end

    return prefix;
end

local function reset_debug_step_state()
    state.debug_step_armed = false;
    state.debug_running_step_index = 0;
    state.debug_announced_step_key = nil;
end

local function navigate_to(step, x, y, z, tolerance)
    if (not state.navmesh_loaded and type(step.navigation) ~= 'function') then
        stop_with_error('Workflow stopped: navigation must be a function.');
        return false;
    end
    local px, py, pz = movement.current_position();
    if (type(px) ~= 'number' or type(py) ~= 'number' or px ~= px or py ~= py or
        math.abs(px) == math.huge or math.abs(py) == math.huge) then
        stop_with_error('Workflow stopped: player position is unavailable.');
        return false;
    end

    local nx, ny, final, err;
    if (state.navmesh_loaded) then
        local destination_z = z;
        if (destination_z == nil) then destination_z = pz; end
        nx, ny, final, err = navmesh.next_point(px, py, pz, x, y, destination_z, tolerance);
    else
        nx, ny, final, err = step.navigation(px, py, x, y);
    end
    if (nx == nil or ny == nil) then
        stop_with_error('Workflow stopped: ' .. (err or 'navigation failed') .. '.');
        return false;
    end
    if (final and movement.move_towards_point(nx, ny, tolerance)) then
        return true;
    end

    local now = os.clock();
    local progress = state.navigation_progress;
    if (progress == nil) then
        state.navigation_progress = { x = px, y = py, at = now };
    elseif (now - progress.at >= 5) then
        local dx, dy = px - progress.x, py - progress.y;
        if (dx * dx + dy * dy < 0.25) then
            stop_with_error('Workflow stopped: navigation movement appears stuck.');
            return false;
        end
        state.navigation_progress = { x = px, y = py, at = now };
    end
    if (not final and movement.move_towards_point(nx, ny, 0.05)) then
        if (not state.navmesh_loaded) then
            stop_with_error('Workflow stopped: detour waypoint reached but no clear onward route is available.');
        end
    end
    return false;
end

local function run_step(step)
    if (step == nil) then
        advance_step();
        return;
    end

    local step_type = step.type or 'wait';

    if (step_type == 'move_to') then
        if (step.point ~= nil and type(step.point) ~= 'function') then
            stop_with_error('Workflow stopped: move_to point must be a function.');
            return;
        end
        local x, y, z = resolve_point(step);
        if (x == nil or y == nil) then
            stop_with_error('Workflow stopped: move_to step missing x/y.');
            return;
        end

        if (step.check ~= nil) then
            if (type(step.check) ~= 'function') then
                stop_with_error('Workflow stopped: move_to check must be a function.');
                return;
            end
            local result = step.check(state, step);
            if (result ~= nil) then
                movement.stop_moving();
                jump_to(result);
                return;
            end
        end

        if (step.navigation ~= nil or state.navmesh_loaded) then
            local timeout = step.timeout;
            if (timeout == nil) then timeout = 30; end
            if (type(timeout) ~= 'number' or timeout ~= timeout or timeout <= 0 or timeout == math.huge) then
                stop_with_error('Workflow stopped: navigation timeout must be a positive finite number.');
                return;
            end
            if ((os.clock() - state.step_started_at) >= timeout) then
                stop_with_error('Workflow stopped: navigation timed out.');
                return;
            end
        end
        local arrived;
        if (step.navigation ~= nil or state.navmesh_loaded) then
            arrived = navigate_to(step, x, y, z or step.z, step.tolerance or 0.3);
        else
            arrived = movement.move_towards_point(x, y, step.tolerance or 0.3);
        end
        if (arrived) then
            advance_step();
        end
        return;
    end

    if (step_type == 'move_to_target') then
        local name = resolve_target_name(step);
        local tolerance = step.tolerance;
        local timeout = step.timeout;
        if (tolerance == nil) then tolerance = 0.3; end
        if (timeout == nil) then timeout = 30; end
        if (name ~= nil and (type(name) ~= 'string' or name == '')) then
            stop_with_error('Workflow stopped: move_to_target name must be a non-empty string.');
            return;
        end
        if (type(tolerance) ~= 'number' or tolerance ~= tolerance or tolerance <= 0 or tolerance == math.huge or
            type(timeout) ~= 'number' or timeout ~= timeout or timeout <= 0 or timeout == math.huge) then
            stop_with_error('Workflow stopped: move_to_target tolerance and timeout must be positive finite numbers.');
            return;
        end
        if ((os.clock() - state.step_started_at) >= timeout) then
            stop_with_error('Workflow stopped: move_to_target timed out.');
            return;
        end

        if (state.move_target_index == nil) then
            local index, id, err, reason = movement.find_target(name);
            if (index == nil) then
                if (step.on_target_unavailable ~= nil and
                    (reason == 'target_unavailable' or reason == 'not_found')) then
                    log('Target unavailable during approach: ' .. err .. '. Retrying target lookup.');
                    jump_to(step.on_target_unavailable);
                    return;
                end
                stop_with_error('Workflow stopped: move_to_target: ' .. err .. '.');
                return;
            end
            state.move_target_index, state.move_target_id = index, id;
        end

        local x, y, err, reason = movement.target_position(state.move_target_index, state.move_target_id);
        if (x == nil) then
            if (step.on_target_unavailable ~= nil and reason == 'target_unavailable') then
                movement.stop_moving();
                log('Target unavailable during approach: ' .. err .. '. Retrying target lookup.');
                jump_to(step.on_target_unavailable);
                return;
            end
            stop_with_error('Workflow stopped: move_to_target: ' .. err .. '.');
            return;
        end
        local z = nil;
        if (state.navmesh_loaded or step.on_position ~= nil) then
            z = movement.position_height(state.move_target_index);
            if (type(z) ~= 'number' or z ~= z or math.abs(z) == math.huge) then
                stop_with_error('Workflow stopped: target height is unavailable.');
                return;
            end
        end
        if (step.on_position ~= nil) then
            if (type(step.on_position) ~= 'function') then
                stop_with_error('Workflow stopped: move_to_target on_position must be a function.');
                return;
            end
            step.on_position(state, x, y, z, state.move_target_index, state.move_target_id);
        end
        local arrived;
        if (step.navigation ~= nil or state.navmesh_loaded) then
            arrived = navigate_to(step, x, y, z, tolerance);
        else
            arrived = movement.move_towards_point(x, y, tolerance);
        end
        if (arrived) then
            advance_step();
        end
        return;
    end

    if (step_type == 'wait') then
        local duration = step.duration or 1.0;
        if ((os.clock() - state.step_started_at) >= duration) then
            advance_step();
        end
        return;
    end

    if (step_type == 'fail') then
        local message = step.message;
        if (type(message) == 'function') then
            message = message(state, step);
        end
        stop_with_error('Workflow stopped: ' .. tostring(message or 'workflow failure') .. '.');
        return;
    end

    if (step_type == 'pause') then
        local message = step.message;
        if (type(message) == 'function') then
            message = message(state, step);
        end
        if (step.to == nil) then
            stop_with_error('Workflow stopped: pause step missing resume target.');
            return;
        end
        if (not jump_to(step.to)) then
            return;
        end
        if (message ~= nil) then
            log(tostring(message));
        end
        runner.pause();
        return;
    end

    if (step_type == 'interact') then
        if (step.guard ~= nil) then
            if (type(step.guard) ~= 'function' or step.on_guard_failed == nil) then
                stop_with_error('Workflow stopped: interact guard requires a function and an on_guard_failed target.');
                return;
            end
            local allowed = step.guard(state, step);
            if (type(allowed) ~= 'boolean') then
                stop_with_error('Workflow stopped: interact guard must return a boolean.');
                return;
            end
            if (not allowed) then
                jump_to(step.on_guard_failed);
                return;
            end
        end
        if (queue_key(step.key or 'enter')) then
            advance_step();
        end
        return;
    end

    if (step_type == 'menu') then
        local actions = step.actions or T{};
        local delay = step.delay or 0.0;
        if (state.menu_action_index > #actions) then
            advance_step();
            return;
        end

        if (state.menu_action_started_at ~= 0 and delay > 0.0) then
            if ((os.clock() - state.menu_action_started_at) < delay) then
                return;
            end
        end

        local action = actions[state.menu_action_index];
        if (action == 'enter' or action == 'up' or action == 'down' or action == 'left' or action == 'right' or action == 'esc') then
            if (queue_key(action)) then
                state.menu_action_started_at = os.clock();
                state.menu_action_index = state.menu_action_index + 1;
                if (state.menu_action_index > #actions) then
                    advance_step();
                end
            end
            return;
        end

        advance_step();
        return;
    end

    if (step_type == 'target') then
        local entity = AshitaCore:GetMemoryManager():GetEntity();
        local target_name = resolve_target_name(step);
        if (entity ~= nil and target_name ~= nil) then
            target_name = target_name:lower();
            for i = 0, entity:GetEntityMapSize() - 1 do
                local name = entity:GetName(i);
                if (name ~= nil and name:lower():find(target_name, 1, true) ~= nil) then
                    local target = AshitaCore:GetMemoryManager():GetTarget();
                    if (target ~= nil) then
                        target:SetTarget(i, true);
                    end
                    break;
                end
            end
        end
        advance_step();
        return;
    end

    if (step_type == 'wait_for_text') then
        if (matches_text(step)) then
            advance_step();
        end
        return;
    end

    if (step_type == 'set_flag') then
        if (type(step.key) ~= 'string' or step.key == '') then
            stop_with_error('Workflow stopped: set_flag step missing key.');
            return;
        end

        local value = step.value;
        if (type(step.value) == 'function') then
            value = step.value(state, step);
        end

        state.flags[step.key] = value;
        advance_step();
        return;
    end

    if (step_type == 'record_item') then
        invoke_step_function(step, 'run');
        advance_step();
        return;
    end

    if (step_type == 'branch') then
        if (type(step.when) ~= 'function') then
            stop_with_error('Workflow stopped: branch step missing when function.');
            return;
        end

        local target = step.when(state, step) and step.if_true or step.if_false;
        if (target == nil) then
            advance_step();
            return;
        end

        jump_to(target);
        return;
    end

    if (step_type == 'jump') then
        if (step.to == nil) then
            stop_with_error('Workflow stopped: jump step missing target.');
            return;
        end

        jump_to(step.to);
        return;
    end

    if (step_type == 'call') then
        if (step.to == nil) then
            stop_with_error('Workflow stopped: call step missing target.');
            return;
        end

        state.call_stack:append(state.step_index + 1);
        jump_to(step.to);
        return;
    end

    if (step_type == 'return') then
        if (#state.call_stack == 0) then
            stop_with_error('Workflow stopped: return step without call stack.');
            return;
        end

        local return_index = state.call_stack[#state.call_stack];
        state.call_stack:remove(#state.call_stack);
        jump_to(return_index);
        return;
    end

    if (step_type == 'loop') then
        if (step.to == nil) then
            stop_with_error('Workflow stopped: loop step missing target.');
            return;
        end

        if (type(step.when) == 'function') then
            if (step.when(state, step)) then
                jump_to(step.to);
            else
                advance_step();
            end
            return;
        end

        if (type(step.count) == 'number') then
            local key = step.key or tostring(state.step_index);
            local remaining = state.loop_counters[key];
            if (remaining == nil) then
                remaining = step.count;
            end

            if (remaining > 0) then
                state.loop_counters[key] = remaining - 1;
                jump_to(step.to);
            else
                state.loop_counters[key] = nil;
                advance_step();
            end
            return;
        end

        stop_with_error('Workflow stopped: loop step requires when or count.');
        return;
    end

    if (step_type == 'call_fn') then
        local result = invoke_step_function(step, 'run');
        if (result ~= nil) then
            jump_to(result);
            return;
        end

        advance_step();
        return;
    end

    advance_step();
end

function runner.init(runtime_state, movement_api, workflow_loader_api, navmesh_api, addon_file_fn)
    state = runtime_state;
    movement = movement_api;
    workflow_loader = workflow_loader_api;
    navmesh = navmesh_api;
    addon_file = addon_file_fn;
end

function runner.start(name)
    local workflow_name = name;
    if (workflow_name == nil or workflow_name == '') then
        workflow_name = 'default';
    end

    local workflow = workflow_loader.load(workflow_name);
    if (workflow == nil) then
        return false;
    end

    if (workflow.steps == nil or #workflow.steps == 0) then
        log('No workflow steps configured.');
        return false;
    end

    if (workflow.navmesh ~= nil) then
        local ok, err = navmesh.open(addon_file, workflow.navmesh, workflow.navmesh_clearance);
        if (not ok) then
            log('Cannot start workflow: ' .. err .. '.');
            return false;
        end
    else
        navmesh.close();
    end

    movement.stop_moving();
    state.workflow = workflow;
    state.navmesh_loaded = workflow.navmesh ~= nil;
    state.move_target_index = nil;
    state.move_target_id = nil;
    state.navigation_progress = nil;
    state.workflow_name = workflow_name;
    state.flags = {};
    state.call_stack = T{};
    state.loop_counters = {};
    state.active = true;
    state.paused = false;
    state.step_index = 1;
    state.step_started_at = os.clock();
    state.menu_action_index = 1;
    state.menu_action_started_at = 0;
    state.pending_key_up = nil;
    state.pending_key_release_at = 0;
    state.pause_started_at = 0;
    state.last_text = nil;
    state.last_text_at = 0;
    state.last_status = 'running';
    reset_debug_step_state();
    index_labels(workflow);
    if (type(state.workflow.on_start) == 'function') then
        state.workflow.on_start(state);
    end
    log('Workflow started: ' .. (state.workflow.name or workflow_name));
    return true;
end

function runner.pause()
    if (state.workflow == nil or not state.active) then
        log('No active workflow to pause.');
        return false;
    end

    state.active = false;
    state.paused = true;
    state.pause_started_at = os.clock();
    state.last_status = 'paused';
    navmesh.reset();
    state.navigation_progress = nil;
    if (state.pending_key_up ~= nil) then
        AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey ' .. state.pending_key_up .. ' up');
        state.pending_key_up = nil;
        state.pending_key_release_at = 0;
    end
    movement.stop_moving();
    log('Paused.');
    return true;
end

function runner.resume()
    if (state.workflow == nil) then
        log('No workflow to resume.');
        return false;
    end

    if (state.active and not state.paused) then
        log('Workflow is already running.');
        return false;
    end

    if (state.workflow.navmesh ~= nil and not state.navmesh_loaded) then
        local ok, err = navmesh.open(addon_file, state.workflow.navmesh, state.workflow.navmesh_clearance);
        if (not ok) then
            log('Cannot resume workflow: ' .. err .. '.');
            return false;
        end
        state.navmesh_loaded = true;
    end

    local elapsed_pause = 0;
    if (state.pause_started_at > 0) then
        elapsed_pause = os.clock() - state.pause_started_at;
        state.step_started_at = state.step_started_at + elapsed_pause;
        if (state.menu_action_started_at > 0) then
            state.menu_action_started_at = state.menu_action_started_at + elapsed_pause;
        end
        if (state.navigation_progress ~= nil) then
            state.navigation_progress.at = state.navigation_progress.at + elapsed_pause;
        end
        state.pause_started_at = 0;
    end

    state.active = true;
    state.paused = false;
    state.last_status = 'running';
    log('Resumed.');
    return true;
end

function runner.stop()
    state.active = false;
    state.paused = false;
    state.pause_started_at = 0;
    state.step_index = 1;
    state.step_started_at = 0;
    state.menu_action_index = 1;
    state.menu_action_started_at = 0;
    state.last_status = 'stopped';
    state.move_target_index = nil;
    state.move_target_id = nil;
    state.navigation_progress = nil;
    navmesh.close();
    state.navmesh_loaded = false;
    if (state.pending_key_up ~= nil) then
        AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey ' .. state.pending_key_up .. ' up');
        state.pending_key_up = nil;
        state.pending_key_release_at = 0;
    end
    movement.stop_moving();
    reset_debug_step_state();
    log('Stopped.');
    return true;
end

function runner.toggle_debug()
    state.debug_enabled = not state.debug_enabled;
    reset_debug_step_state();
    if (state.debug_enabled) then
        log('Debug mode enabled.');
    else
        log('Debug mode disabled.');
    end
    return state.debug_enabled;
end

function runner.allow_next()
    if (not state.debug_enabled) then
        log('Debug mode is not enabled.');
        return false;
    end

    if (not state.active or state.workflow == nil) then
        log('No active workflow to advance.');
        return false;
    end

    local step = state.workflow.steps[state.step_index];
    if (step == nil) then
        log('No current step to advance.');
        return false;
    end

    if (is_auto_debug_step(step)) then
        log('Current step auto-runs in debug mode: ' .. format_step(step));
        return true;
    end

    state.debug_step_armed = true;
    state.debug_announced_step_key = nil;
    log('Advancing: ' .. format_step(step));
    return true;
end

function runner.handle_incoming_text(e)
    if (e == nil or e.injected == true or type(e.message) ~= 'string') then
        return;
    end

    state.last_text = e.message;
    state.last_text_at = os.clock();

    if (state.workflow ~= nil and type(state.workflow.on_text) == 'function') then
        state.workflow.on_text(state, e);
    end
end

function runner.run_workflow_tick()
    if (not process_pending_key_release()) then
        return;
    end

    if (state.active and not state.paused and state.workflow ~= nil) then
        local step = state.workflow.steps[state.step_index];
        if (step == nil) then
            state.active = false;
            state.last_status = 'complete';
            movement.stop_moving();
            navmesh.close();
            state.navmesh_loaded = false;
            reset_debug_step_state();
            log('Workflow complete.');
            return;
        end

        if (state.debug_enabled) then
            local current_step_index = state.step_index;
            local step_key = state.workflow_name .. ':' .. tostring(state.step_index);

            if (is_auto_debug_step(step)) then
                if (state.debug_announced_step_key ~= step_key) then
                    log('Auto step: ' .. format_step(step));
                    state.debug_announced_step_key = step_key;
                end

                run_step(step);
                if (not state.active or state.step_index ~= current_step_index) then
                    reset_debug_step_state();
                end
                return;
            end

            if (state.debug_running_step_index == state.step_index) then
                run_step(step);
                if (not state.active or state.step_index ~= current_step_index) then
                    reset_debug_step_state();
                end
                return;
            end

            if (state.debug_step_armed) then
                state.debug_step_armed = false;
                state.debug_running_step_index = state.step_index;
                if ((step.type == 'move_to_target' and state.move_target_index == nil) or
                    (step.type == 'move_to' and (step.navigation ~= nil or state.navmesh_loaded) and state.navigation_progress == nil)) then
                    state.step_started_at = os.clock();
                end
                run_step(step);
                if (not state.active or state.step_index ~= current_step_index) then
                    reset_debug_step_state();
                end
                return;
            end

            if (state.debug_announced_step_key ~= step_key) then
                log('Next step: ' .. format_step(step));
                state.debug_announced_step_key = step_key;
            end
            return;
        end

        run_step(step);
        return;
    end
end

return runner;
