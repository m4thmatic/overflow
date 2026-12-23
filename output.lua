local settings = require('settings');
local imgui = require('imgui');

local output = {};
local config = settings.load(T{ output_mode = 'chat' });
local messages = {};
local scroll_to_bottom = false;
local max_messages = 100;

local function valid_mode(mode)
    return mode == 'none' or mode == 'chat' or mode == 'imgui';
end

local function apply_settings(updated)
    config = updated;
    if (not valid_mode(config.output_mode)) then
        print('[overflow] Invalid saved output mode; using chat. Use /overflow output none|chat|imgui to change it.');
        config.output_mode = 'chat';
    end
end

apply_settings(config);
settings.register('settings', 'overflow_output', apply_settings);

function output.write(message)
    if (config.output_mode == 'chat') then
        print(message);
    elseif (config.output_mode == 'imgui') then
        messages[#messages + 1] = message;
        if (#messages > max_messages) then
            table.remove(messages, 1);
        end
        scroll_to_bottom = true;
    end
end

function output.log(message)
    output.write('[' .. addon.name .. '] ' .. message);
end

function output.set_mode(mode)
    if (not valid_mode(mode)) then
        print('[overflow] Usage: /overflow output none|chat|imgui');
        return false;
    end
    local previous = config.output_mode;
    config.output_mode = mode;
    local saved = settings.save();
    local file, file_error = io.open(settings.settings_path() .. '\\settings.lua', 'r');
    local contents = nil;
    if (file ~= nil) then
        contents = file:read('*a');
        file:close();
    end
    local expected = 'settings["output_mode"] = ' .. string.format('%q', mode) .. ';';
    if (not saved or contents == nil or not contents:find(expected, 1, true)) then
        config.output_mode = previous;
        print('[overflow] Could not verify saved output mode' .. (file_error and ': ' .. file_error or '.'));
        return false;
    end
    output.log('Output mode: ' .. mode .. '.');
    return true;
end

function output.render()
    if (config.output_mode ~= 'imgui') then
        return;
    end
    imgui.SetNextWindowSize({ 420, 220 }, ImGuiCond_FirstUseEver);
    if (imgui.Begin('Overflow##output', true)) then
        imgui.PushTextWrapPos(0);
        for _, message in ipairs(messages) do
            imgui.TextUnformatted(message);
        end
        imgui.PopTextWrapPos();
        if (scroll_to_bottom and #messages > 0) then
            imgui.SetScrollHereY(1.0);
            scroll_to_bottom = false;
        end
    end
    imgui.End();
end

return output;
