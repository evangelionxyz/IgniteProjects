-- Tactical Bot Gym Director: handles in-game RmlUI HUD actions & Zone 1 dynamic NavMesh barricade
local script = {}

local barricade_ent = nil
local barricade_obs_id = 0
local barricade_active = false
local barricade_origin = nil
local wave_counter = 0
local ui_bound = false
local hud_widget = nil
local hud_refresh_timer = 0.0

local function count_bots()
    local all = Ignite.GetEntitiesWith("BehaviorTree")
    return all and #all or 0
end

local function update_hud_telemetry()
    if not hud_widget then return end
    hud_widget:set_text("bot-count", "Bots: " .. tostring(count_bots()))
    local scale = Ignite.Scene.GetTimeScale()
    hud_widget:set_text("slowmo-pill", string.format("%.1fx", scale))
    hud_widget:set_text("btn-slow-mo", (scale < 0.5) and "Slow-Mo: ON" or "Slow-Mo 0.2x")
end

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
    if hud_widget then
        hud_widget:set_text("btn-toggle-barricade", active and "Barricade: ON" or "Barricade")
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
    if hud_widget then
        hud_widget:set_text("status-badge", "WAVE #" .. tostring(wave_counter))
    end
    update_hud_telemetry()
    Ignite.Log("[GymDirector] Spawned wave #" .. tostring(wave_counter) .. " (" .. tostring(count) .. " bots)")
end

local function bind_hud_controls()
    if ui_bound then return end
    local player = Ignite.FindEntityByName("Player")
    if not player or not player:is_valid() or not player:has_component("Widget") then
        return
    end
    hud_widget = player:get_component("Widget")
    hud_widget:on_click("btn-spawn-wave", function()
        spawn_bot_wave(10)
    end)
    hud_widget:on_click("btn-radial-impulse", function()
        if _G.GymTriggerRadialImpulse then
            _G.GymTriggerRadialImpulse(Ignite.Vec3(0.0, 1.0, 0.0), 45.0, 85.0)
        end
        hud_widget:set_text("status-badge", "IMPULSE")
    end)
    hud_widget:on_click("btn-toggle-barricade", function()
        set_barricade_state(not barricade_active)
    end)
    hud_widget:on_click("btn-slow-mo", function()
        local cur = Ignite.Scene.GetTimeScale()
        Ignite.Scene.SetTimeScale((cur < 0.5) and 1.0 or 0.2)
        update_hud_telemetry()
    end)
    hud_widget:on_click("btn-reset-scene", function()
        Ignite.Scene.SetTimeScale(1.0)
        set_barricade_state(false)
        hud_widget:set_text("status-badge", "RESET")
        update_hud_telemetry()
    end)
    ui_bound = true
    update_hud_telemetry()
end

function script.on_create(entity)
    Ignite.Log("[GymDirector] Tactical Bot Gym ready")
    _G.GymToggleBarricade = function()
        set_barricade_state(not barricade_active)
    end
    set_barricade_state(false)
    bind_hud_controls()
end

function script.on_update(entity, dt)
    if not ui_bound then
        bind_hud_controls()
    end
    hud_refresh_timer = hud_refresh_timer + dt
    if hud_refresh_timer >= 0.25 then
        hud_refresh_timer = 0.0
        update_hud_telemetry()
    end
end

return script
