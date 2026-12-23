local ffi = require('ffi');

ffi.cdef[[
void* __cdecl overflow_nav_open(const char* path, char* err, int err_size);
void __cdecl overflow_nav_close(void* handle);
int __cdecl overflow_nav_path(void* handle, const float* start, const float* destination,
    float* points, int capacity, float clearance, char* err, int err_size);
]];

local navmesh = {};
local bridge = nil;
local handle = nil;
local route = nil;
local clearance = nil;
local waypoint_radius_squared = 0.3 * 0.3;

local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) ~= math.huge;
end

local function distance_squared(x, y, a, b)
    return (x - a) * (x - a) + (y - b) * (y - b);
end

local function can_advance_waypoint(px, py, pz, points, next_index)
    local start = ffi.new('float[3]', { px, py, pz });
    local offset = next_index * 3;
    local destination = ffi.new('float[3]', { points[offset], points[offset + 1], points[offset + 2] });
    local candidate = ffi.new('float[?]', 512 * 3);
    local error_buffer = ffi.new('char[256]');
    local count = bridge.overflow_nav_path(handle, start, destination, candidate, 512, clearance, error_buffer, 256);
    if (count < 1) then
        return false;
    end
    local last = (count - 1) * 3;
    if (distance_squared(candidate[0], candidate[1], px, py) > 0.000001 or
        distance_squared(candidate[last], candidate[last + 1], destination[0], destination[1]) > 0.000001) then
        return false;
    end
    -- Detour may emit coincident XY points at different heights on polygon boundaries.
    for i = 1, count - 2 do
        local x, y = candidate[i * 3], candidate[i * 3 + 1];
        if (distance_squared(x, y, px, py) > 0.000001 and
            distance_squared(x, y, destination[0], destination[1]) > 0.000001) then
            return false;
        end
    end
    return true;
end

function navmesh.close()
    route = nil;
    clearance = nil;
    if (handle ~= nil) then
        bridge.overflow_nav_close(handle);
        handle = nil;
    end
end

function navmesh.reset()
    route = nil;
end

function navmesh.open(addon_file, name, wall_clearance)
    if (type(name) ~= 'string' or not name:match('^[%w_%.%-]+%.nav$') or name:find('..', 1, true)) then
        return false, 'navmesh must be a .nav filename in the workflows folder';
    end
    if (wall_clearance == nil) then
        wall_clearance = 0.4;
    end
    if (not finite(wall_clearance) or wall_clearance <= 0 or wall_clearance > 10) then
        return false, 'navmesh_clearance must be a number greater than 0 and at most 10';
    end
    if (bridge == nil) then
        local ok, result = pcall(ffi.load, addon_file('native\\overflow_nav_clearance.dll'));
        if (not ok) then
            return false, 'cannot load navmesh bridge: ' .. tostring(result);
        end
        bridge = result;
    end

    local error_buffer = ffi.new('char[256]');
    local new_handle = bridge.overflow_nav_open(addon_file('workflows\\' .. name), error_buffer, 256);
    if (new_handle == nil) then
        return false, ffi.string(error_buffer);
    end
    navmesh.close();
    handle = new_handle;
    clearance = wall_clearance;
    return true;
end

function navmesh.next_point(px, py, pz, x, y, z, tolerance)
    if (handle == nil) then
        return nil, nil, nil, 'navmesh is not loaded';
    end
    if (not finite(px) or not finite(py) or not finite(pz) or not finite(x) or
        not finite(y) or not finite(z) or not finite(tolerance) or tolerance <= 0) then
        return nil, nil, nil, 'invalid position or tolerance for navmesh navigation';
    end
    if (distance_squared(px, py, x, y) <= tolerance * tolerance) then
        return px, py, true;
    end

    local endpoint_changed = route ~= nil and
        distance_squared(route.points[(route.count - 1) * 3], route.points[(route.count - 1) * 3 + 1], x, y) > tolerance * tolerance;
    if (route == nil or distance_squared(x, y, route.x, route.y) >= 1 or
        math.abs(z - route.z) >= 1 or endpoint_changed) then
        local start = ffi.new('float[3]', { px, py, pz });
        local destination = ffi.new('float[3]', { x, y, z });
        local points = ffi.new('float[?]', 512 * 3);
        local error_buffer = ffi.new('char[256]');
        local count = bridge.overflow_nav_path(handle, start, destination, points, 512, clearance, error_buffer, 256);
        if (count < 1) then
            return nil, nil, nil, ffi.string(error_buffer);
        end
        local last = (count - 1) * 3;
        if (distance_squared(points[last], points[last + 1], x, y) > tolerance * tolerance) then
            return nil, nil, nil, 'navmesh endpoint is outside the destination tolerance';
        end
        local start_offset = distance_squared(px, py, points[0], points[1]);
        if (start_offset > 0.25) then
            return nil, nil, nil, 'player is too far from the navmesh path';
        end
        route = { points = points, count = count, index = start_offset > 0.0025 and 0 or (count > 1 and 1 or 0), x = x, y = y, z = z };
    end

    local points = route.points;
    local index = route.index;
    while (index < route.count - 1) do
        local distance = distance_squared(px, py, points[index * 3], points[index * 3 + 1]);
        if (distance <= 0.0025) then
            index = index + 1;
        elseif (distance <= waypoint_radius_squared) then
            local check = route.waypoint_check;
            if (check ~= nil and check.index == index and
                distance_squared(px, py, check.x, check.y) < 0.000625 and math.abs(pz - check.z) < 0.025) then
                break;
            end
            route.waypoint_check = { index = index, x = px, y = py, z = pz };
            if (not can_advance_waypoint(px, py, pz, points, index + 1)) then
                break;
            end
            index = index + 1;
        else
            break;
        end
    end
    route.index = index;
    local last = index == route.count - 1;
    if (last and distance_squared(px, py, x, y) <= tolerance * tolerance) then
        return px, py, true;
    end
    local nx, ny = points[index * 3], points[index * 3 + 1];
    if (last and distance_squared(px, py, nx, ny) <= 0.0025) then
        return nil, nil, nil, 'navmesh endpoint did not reach the destination tolerance';
    end
    return nx, ny, false;
end

return navmesh;
