local movement = {};

function movement.get_player_index()
    local party = AshitaCore:GetMemoryManager():GetParty();
    if (party == nil) then
        return nil;
    end

    local index = party:GetMemberTargetIndex(0);
    if (index == 0) then
        return nil;
    end

    return index;
end

function movement.queue_key(key)
    if (key == nil or key == '') then
        return;
    end

    AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey ' .. key .. ' down');
    AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey ' .. key .. ' up');
end

function movement.stop_moving()
    local follow = AshitaCore:GetMemoryManager():GetAutoFollow();
    if (follow ~= nil) then
        follow:SetFollowDeltaX(0.0);
        follow:SetFollowDeltaZ(0.0);
        follow:SetFollowDeltaY(0.0);
        follow:SetFollowDeltaW(0.0);
        follow:SetIsAutoRunning(0);
    end
end

function movement.current_position()
    local entity = AshitaCore:GetMemoryManager():GetEntity();
    if (entity == nil) then
        return nil, nil;
    end

    local player_index = movement.get_player_index();
    if (player_index == nil) then
        return nil, nil;
    end

    return entity:GetLocalPositionX(player_index), entity:GetLocalPositionY(player_index), entity:GetLocalPositionZ(player_index);
end

function movement.position_height(index)
    local entity = AshitaCore:GetMemoryManager():GetEntity();
    if (entity == nil or index == nil) then
        return nil;
    end
    return entity:GetLocalPositionZ(index);
end

local function valid_number(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge;
end

function movement.find_target(name)
    local memory = AshitaCore:GetMemoryManager();
    local entity = memory:GetEntity();
    if (entity == nil) then
        return nil, nil, 'entity manager is unavailable';
    end

    if (name == nil) then
        local target = memory:GetTarget();
        local index = target ~= nil and target:GetTargetIndex(0) or 0;
        if (index <= 0 or index >= entity:GetEntityMapSize()) then
            return nil, nil, 'no current target', 'target_unavailable';
        end
        local id = entity:GetServerId(index);
        local target_name = entity:GetName(index);
        if (id == nil or id == 0 or target_name == nil or target_name == '') then
            return nil, nil, 'current target is unavailable', 'target_unavailable';
        end
        return index, id;
    end

    local px, py = movement.current_position();
    if (not valid_number(px) or not valid_number(py)) then
        return nil, nil, 'player position is unavailable';
    end

    local best_index, best_id, best_distance = nil, nil, nil;
    local normalized_name = name:lower();
    for i = 1, entity:GetEntityMapSize() - 1 do
        local candidate_name = entity:GetName(i);
        local id = entity:GetServerId(i);
        if (candidate_name ~= nil and candidate_name:lower() == normalized_name and id ~= nil and id ~= 0) then
            local x, y = entity:GetLocalPositionX(i), entity:GetLocalPositionY(i);
            if (valid_number(x) and valid_number(y)) then
                local dx, dy = x - px, y - py;
                local distance = (dx * dx) + (dy * dy);
                if (best_distance == nil or distance < best_distance) then
                    best_index, best_id, best_distance = i, id, distance;
                end
            end
        end
    end

    if (best_index == nil) then
        return nil, nil, 'target "' .. name .. '" was not found', 'not_found';
    end
    return best_index, best_id;
end

function movement.target_position(index, id)
    local entity = AshitaCore:GetMemoryManager():GetEntity();
    if (entity == nil) then
        return nil, nil, 'entity manager is unavailable';
    end
    if (index <= 0 or index >= entity:GetEntityMapSize() or
        entity:GetServerId(index) ~= id or entity:GetName(index) == nil or entity:GetName(index) == '') then
        return nil, nil, 'target is no longer available', 'target_unavailable';
    end

    local x, y = entity:GetLocalPositionX(index), entity:GetLocalPositionY(index);
    if (not valid_number(x) or not valid_number(y)) then
        return nil, nil, 'target position is unavailable';
    end
    local px, py = movement.current_position();
    if (not valid_number(px) or not valid_number(py)) then
        return nil, nil, 'player position is unavailable';
    end
    return x, y;
end

function movement.move_towards_point(x, y, tolerance)
    local entity = AshitaCore:GetMemoryManager():GetEntity();
    if (entity == nil) then
        return false;
    end

    local player_index = movement.get_player_index();
    if (player_index == nil) then
        return false;
    end

    local px = entity:GetLocalPositionX(player_index);
    local py = entity:GetLocalPositionY(player_index);
    local dx = x - px;
    local dy = y - py;
    local dist = math.sqrt((dx * dx) + (dy * dy));

    if (dist <= tolerance) then
        movement.stop_moving();
        return true;
    end

    local follow = AshitaCore:GetMemoryManager():GetAutoFollow();
    if (follow == nil) then
        return false;
    end

    local nx = dx / dist;
    local ny = dy / dist;
    follow:SetFollowDeltaX(nx);
    follow:SetFollowDeltaY(ny);
    follow:SetFollowDeltaZ(0.0);
    follow:SetFollowDeltaW(1.0);
    follow:SetIsAutoRunning(1);
    return false;
end

return movement;
