-- Ignite Lua Script: TestScript
local script = {}

local transform = {}
local time = 0
local speed = 5;
local rotation_speed = 360 -- 360 degrees per second
local distance = 2
local offset = {}

function script.on_create(entity)
    Ignite.Log("Creating entity " .. entity.name)

    transform = entity:get_component("Transform")
    offset = transform.position
end

function script.on_update(entity, delta_time)
    time = time + delta_time

    transform.rotation =
    {
        x = 0,
        y = time * rotation_speed,
        z = 0
    }

    transform.position =
    {
        x = (math.sin(time * -speed) * distance) + offset.x,
        y = (math.sin(time * -speed) * distance) + offset.y,
        z = (math.cos(time * -speed) * distance) + offset.z
    }
end

function script.on_fixed_update(entity)
end

function script.on_destroy(entity)
end

return script
