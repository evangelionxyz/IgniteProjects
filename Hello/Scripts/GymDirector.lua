-- Tactical Bot Gym Director: handles GPUI Editor actions & Zone 1 dynamic NavMesh barricade
local script = {}

local barricade_ent = nil
local barricade_obs_id = 0
local barricade_active = false
local barricade_origin = nil
local wave_counter = 0

local function set_barricade_state(active)
    barricade_active = active
    if not barricade_ent or not barricade_ent:is_valid() then
        barricade_ent = Ignite.FindEntityByName("MovingBarricade")
    end
    if barricade_ent and barricade_ent:is_valid() then
        local tr = barricade_ent:get_transform()
        if not barricade_origin then
            barricade_origin = tr.position
        end
        local next_y = active and 1.1 or -2.2
        tr.position = Ignite.Vec3(barricade_origin.x, next_y, barricade_origin.z)
        if active then
            if barricade_obs_id == 0 then
                barricade_obs_id = Ignite.NavMesh.AddObstacleAABB(
                    Ignite.Vec3(barricade_origin.x - 2.2, 0.0, barricade_origin.z - 0.55),
                    Ignite.Vec3(barricade_origin.x + 2.2, 2.4, barricade_origin.z + 0.55)
                )
            end
        else
            if barricade_obs_id ~= 0 then
                Ignite.NavMesh.RemoveObstacle(barricade_obs_id)
                barricade_obs_id = 0
            end
        end
    end
    Ignite.Log("[GymDirector] MovingBarricade active=" .. tostring(active) .. " obsId=" .. tostring(barricade_obs_id))
end

local function spawn_bot_wave(count)
    local template = Ignite.FindEntityByName("Bot_Patrol_1")
    if not template or not template:is_valid() then
        Ignite.LogWarn("[GymDirector] Cannot spawn wave: Bot_Patrol_1 template not found")
        return
    end
    wave_counter = wave_counter + 1
    for i = 1, count do
        local clone = Ignite.DuplicateEntity(template)
        if clone and clone:is_valid() then
            local ang = ((i - 1) / count) * 6.283185
            local r = 4.0 + (i % 3) * 1.4
            local spawn_pos = Ignite.Vec3(-16.0 + math.cos(ang) * r, 0.05, math.sin(ang) * r)
            clone:get_transform().position = spawn_pos
            if clone:has_component("NavAgent") then
                clone:get_component("NavAgent"):set_target(Ignite.Vec3(0.0, 0.0, 0.0))
            end
        end
    end
    Ignite.Log("[GymDirector] Spawned wave #" .. tostring(wave_counter) .. " (" .. tostring(count) .. " bots)")
end

function script.on_create(entity)
    Ignite.Log("[GymDirector] Tactical Bot Gym ready")
    _G.GymToggleBarricade = function()
        set_barricade_state(not barricade_active)
    end
    set_barricade_state(false)
end

function script.on_update(entity, dt)
    -- Drain actions pushed from the GPUI Editor AI Debug toolbar popover
    local act = Ignite.Scene.PopGymAction()
    while act do
        if act == "spawn_wave" then
            Ignite.Log("[GymDirector] Popped action: spawn_wave")
            spawn_bot_wave(10)
        elseif act == "radial_impulse" then
            Ignite.Log("[GymDirector] Popped action: radial_impulse")
            if _G.GymTriggerRadialImpulse then
                _G.GymTriggerRadialImpulse(Ignite.Vec3(0.0, 1.0, 0.0), 45.0, 85.0)
            else
                Ignite.LogWarn("[GymDirector] _G.GymTriggerRadialImpulse is not registered")
            end
        elseif act == "toggle_barricade" then
            Ignite.Log("[GymDirector] Popped action: toggle_barricade")
            set_barricade_state(not barricade_active)
        elseif act == "reset_scene" then
            Ignite.Log("[GymDirector] Popped action: reset_scene")
            Ignite.Scene.SetTimeScale(1.0)
        end
        act = Ignite.Scene.PopGymAction()
    end
end

return script
