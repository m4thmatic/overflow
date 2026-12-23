local workflow_loader = {};

local addon_file = nil;

local function log(msg)
    addon.output.log(msg);
end

function workflow_loader.init(addon_file_fn)
    addon_file = addon_file_fn;
end

function workflow_loader.load(name)
    local workflow_name = name;
    if (workflow_name == nil or workflow_name == '') then
        workflow_name = 'default';
    end

    if (addon_file == nil) then
        log('Workflow loader is not initialized.');
        return nil;
    end

    local path = addon_file('workflows\\' .. workflow_name .. '.lua');
    local chunk, err = loadfile(path);
    if (chunk == nil) then
        log('Failed to load workflow "' .. workflow_name .. '": ' .. tostring(err));
        return nil;
    end

    local workflow = chunk();
    if (type(workflow) ~= 'table') then
        log('Workflow "' .. workflow_name .. '" did not return a table.');
        return nil;
    end

    if (workflow.name == nil) then
        workflow.name = workflow_name;
    end

    return workflow;
end

return workflow_loader;
