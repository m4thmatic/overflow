--[[
 * Addons - Copyright (c) 2025 Ashita Development Team
 * Contact: https://www.ashitaxi.com/
 * Contact: https://discord.gg/Ashita
 *
 * This file is part of Ashita.
 *
 * Ashita is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Ashita is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Ashita.  If not, see <https://www.gnu.org/licenses/>.
--]]

addon.name      = 'overflow';
addon.author    = 'Mathemagic';
addon.version   = '1.0.0';
--addon.desc      = 'Workflow-driven task management.';
--addon.link      = 'https://ashitaxi.com/';

require 'common';

local function addon_file(name)
    local path = addon.path;
    if (path == nil or path == '') then
        return name;
    end

    if (path:sub(-1) ~= '\\') then
        path = path .. '\\';
    end

    return path .. name;
end

addon.output = dofile(addon_file('output.lua'));
local state = dofile(addon_file('state.lua'));
local movement = dofile(addon_file('movement.lua'));
local runner = dofile(addon_file('runner.lua'));
local workflow_loader = dofile(addon_file('workflow_loader.lua'));
local navmesh = dofile(addon_file('navmesh.lua'));

workflow_loader.init(addon_file);
runner.init(state, movement, workflow_loader, navmesh, addon_file);

ashita.events.register('unload', 'unload_cb', function ()
    navmesh.close();
    movement.stop_moving();
end);

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1] ~= '/overflow') then
        return;
    end

    e.blocked = true;

    if (#args >= 2 and args[2]:any('output')) then
        addon.output.set_mode(#args == 3 and args[3]:lower() or nil);
        return;
    end

    if ((#args == 2 or #args == 3) and args[2]:any('start')) then
        runner.start(args[3]);
        return;
    end

    if (#args == 2 and args[2]:any('debug')) then
        runner.toggle_debug();
        return;
    end

    if (#args == 2 and args[2]:any('next')) then
        runner.allow_next();
        return;
    end

    if (#args == 2 and args[2]:any('pause')) then
        runner.pause();
        return;
    end

    if (#args == 2 and args[2]:any('resume')) then
        runner.resume();
        return;
    end

    if (#args == 2 and args[2]:any('stop')) then
        runner.stop();
        return;
    end
end);

ashita.events.register('text_in', 'text_in_cb', function (e)
    runner.handle_incoming_text(e);
end);

ashita.events.register('d3d_present', 'present_cb', function ()
    runner.run_workflow_tick();
    addon.output.render();
end);
