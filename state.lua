local state = {
    active = false,
    paused = false,
    workflow = nil,
    workflow_name = 'default',
    labels = {},
    flags = {},
    call_stack = T{},
    loop_counters = {},
    debug_enabled = false,
    debug_step_armed = false,
    debug_running_step_index = 0,
    debug_announced_step_key = nil,
    pending_key_up = nil,
    pending_key_release_at = 0,
    pause_started_at = 0,
    step_index = 1,
    step_started_at = 0,
    menu_action_index = 1,
    menu_action_started_at = 0,
    target_x = nil,
    target_y = nil,
    move_target_index = nil,
    move_target_id = nil,
    navigation_progress = nil,
    navmesh_loaded = false,
    stop_distance = 0.3,
    last_text = nil,
    last_text_at = 0,
    last_status = 'idle',
};

function state.reset_runtime()
    state.active = false;
    state.paused = false;
    state.workflow = nil;
    state.workflow_name = 'default';
    state.labels = {};
    state.flags = {};
    state.call_stack = T{};
    state.loop_counters = {};
    state.debug_enabled = false;
    state.debug_step_armed = false;
    state.debug_running_step_index = 0;
    state.debug_announced_step_key = nil;
    state.pending_key_up = nil;
    state.pending_key_release_at = 0;
    state.pause_started_at = 0;
    state.step_index = 1;
    state.step_started_at = 0;
    state.menu_action_index = 1;
    state.menu_action_started_at = 0;
    state.target_x = nil;
    state.target_y = nil;
    state.move_target_index = nil;
    state.move_target_id = nil;
    state.navigation_progress = nil;
    state.navmesh_loaded = false;
    state.last_text = nil;
    state.last_text_at = 0;
    state.last_status = 'idle';
end

return state;
