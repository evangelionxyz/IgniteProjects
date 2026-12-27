-- Tactical Bot Gym: 3rd-Person Player Controller (Aim + Raycast Shoot + Radial Shove)
local script = {}

script.move_speed = Ignite.SerializeField(6.5):range(2.0, 15.0):tooltip("Base walk speed")
script.sprint_speed = Ignite.SerializeField(10.5):range(4.0, 22.0):tooltip("Sprint speed")
script.jump_speed = Ignite.SerializeField(6.8):range(2.0, 15.0):tooltip("Jump velocity")
script.shoot_impulse = Ignite.SerializeField(58.0):range(10.0, 150.0):tooltip("Ragdoll hit impulse")
script.radial_impulse = Ignite.SerializeField(68.0):range(20.0, 180.0):tooltip("Radial knockback impulse")
script.gunshot_alert_radius = Ignite.SerializeField(24.0):range(5.0, 60.0):tooltip("Gunshot AI hearing radius")

local yaw = 0.0
local pitch = -0.06
local fire_cooldown = 0.0
local shove_cooldown = 0.0
local last_mouse = nil
local key_b_down = false
local key_t_down = false
local key_esc_down = false
local menu_open = false
local tracer_timer = 0.0
local tracer_a = nil
local tracer_b = nil

local function get_bots()
    local list = {}
    local all = Ignite.GetEntitiesWith("BehaviorTree")
    if all then
        for _, e in ipairs(all) do
            table.insert(list, e)
        end
    end
    return list
end

local function alert_bots_sound(origin, radius)
    for _, bot in ipairs(get_bots()) do
        if bot:has_component("BehaviorTree") then
            local bt = bot:get_component("BehaviorTree")
            bt:notify_sound(origin, radius)
        end
    end
end

local function knockdown_bot(bot, impulse_vec, hit_pos)
    if not bot or not bot:is_valid() then return end
    if bot:has_component("BehaviorTree") then
        local bt = bot:get_component("BehaviorTree")
        bt:set_bb_bool("isKnockedDown", true)
        bt:set_bb_float("knockdownTimer", 0.0)
        bt:set_bb_vec3("pendingImpulse", impulse_vec)
        bt:set_bb_vec3("pendingHitPos", hit_pos or bot:get_transform().position)
    end
    if bot:has_component("Ragdoll") then
        local rag = bot:get_component("Ragdoll")
        rag.active = true
        rag.blend_weight = 1.0
        if hit_pos then
            local ok = rag:add_impulse_at_position(impulse_vec, hit_pos)
            if not ok then
                rag:add_impulse(impulse_vec, -1)
            end
        else
            rag:add_impulse(impulse_vec, -1)
        end
    end
    if bot:has_component("NavAgent") then
        local ag = bot:get_component("NavAgent")
        ag:clear_target()
    end
end

function script.on_create(entity)
    Ignite.Log("[GymPlayer] Initialized 3rd-person Tactical Bot Gym controller")
    last_mouse = Ignite.Input.GetMousePosition()
    menu_open = false
    _G.GymIsMenuOpen = function()
        return menu_open
    end
    _G.GymSetMenuOpen = function(open)
        menu_open = open and true or false
        if Ignite.Input.SetCursorMode then
            Ignite.Input.SetCursorMode(menu_open and "Normal" or "Disabled")
        end
        last_mouse = Ignite.Input.GetMousePosition()
        Ignite.Log("[GymPlayer] Menu open -> " .. tostring(menu_open))
    end
    -- Expose global helper so GymDirector can reuse radial knockback cleanly
    _G.GymTriggerRadialImpulse = function(origin, radius, strength)
        local bots = get_bots()
        local hit_count = 0
        for _, bot in ipairs(bots) do
            local pos = bot:get_transform().position
            local delta = pos - origin
            local dist = delta:length()
            if dist <= radius then
                local dir = (dist > 0.05) and (delta / dist) or Ignite.Vec3(1, 0, 0)
                local falloff = math.max(0.45, 1.0 - (dist / radius))
                local imp = Ignite.Vec3(dir.x * strength * falloff, strength * 0.65 * falloff, dir.z * strength * falloff)
                knockdown_bot(bot, imp, pos + Ignite.Vec3(0, 1.1, 0))
                hit_count = hit_count + 1
            end
        end
        Ignite.Log("[GymPlayer] Radial impulse knocked down " .. tostring(hit_count) .. "/" .. tostring(#bots) .. " bots (origin=" .. tostring(origin.x) .. "," .. tostring(origin.y) .. "," .. tostring(origin.z) .. ", r=" .. tostring(radius) .. ", str=" .. tostring(strength) .. ")")
        alert_bots_sound(origin, radius * 1.4)
    end
end

function script.on_update(entity, dt)
    -- ESC toggles script-driven cursor menu WITHOUT pausing the scene
    local esc_now = Ignite.Input.IsKeyPressed(Ignite.Key.Escape)
    if esc_now and not key_esc_down then
        _G.GymSetMenuOpen(not menu_open)
    end
    key_esc_down = esc_now

    if menu_open then
        last_mouse = Ignite.Input.GetMousePosition()
        return
    end

    fire_cooldown = math.max(0.0, fire_cooldown - dt)
    shove_cooldown = math.max(0.0, shove_cooldown - dt)
    if tracer_timer > 0.0 then
        tracer_timer = tracer_timer - dt
        if tracer_a and tracer_b then
            Ignite.Debug.DrawLine(tracer_a, tracer_b, Ignite.Vec4(1.0, 0.85, 0.25, 1.0))
        end
    end

    local tr = entity:get_transform()
    local pos = tr.position

    -- Free 360 mouse look when cursor is locked (CursorMode.Disabled == 2), or RMB drag fallback
    local cursor_mode = Ignite.Input.GetCursorMode and Ignite.Input.GetCursorMode() or 0
    local mp = Ignite.Input.GetMousePosition()
    if cursor_mode == 2 then
        local delta = Ignite.Input.GetMouseDelta and Ignite.Input.GetMouseDelta() or nil
        if delta then
            yaw = yaw - delta.x * 0.0045
            pitch = Ignite.Math.Clamp(pitch - delta.y * 0.0035, -0.85, 0.45)
        end
    elseif last_mouse and mp and Ignite.Input.IsMouseButtonPressed(Ignite.Mouse.Right) then
        local dx = mp.x - last_mouse.x
        local dy = mp.y - last_mouse.y
        yaw = yaw - dx * 0.0045
        pitch = Ignite.Math.Clamp(pitch - dy * 0.0035, -0.85, 0.45)
    end
    last_mouse = mp

    local is_aiming = Ignite.Input.IsMouseButtonPressed(Ignite.Mouse.Right)
    local is_sprinting = Ignite.Input.IsKeyPressed(Ignite.Key.LeftShift)
    local speed = is_sprinting and script.sprint_speed or script.move_speed
    if is_aiming then
        speed = script.move_speed * 0.72
    end

    local fwd = Ignite.Vec3(math.sin(yaw), 0.0, math.cos(yaw))
    local right = Ignite.Vec3(math.cos(yaw), 0.0, -math.sin(yaw))
    local move = Ignite.Vec3(0.0, 0.0, 0.0)

    if Ignite.Input.IsKeyPressed(Ignite.Key.W) then move = move + fwd end
    if Ignite.Input.IsKeyPressed(Ignite.Key.S) then move = move - fwd end
    if Ignite.Input.IsKeyPressed(Ignite.Key.D) then move = move - right end
    if Ignite.Input.IsKeyPressed(Ignite.Key.A) then move = move + right end

    if move:length() > 0.01 then
        move = move:normalized() * speed
    end

    tr.rotation = Ignite.Vec3(0.0, math.deg(yaw), 0.0)

    if entity:has_component("CharacterController") then
        local cc = entity:get_component("CharacterController")
        local vy = cc.linear_velocity.y
        if Ignite.Input.IsKeyPressed(Ignite.Key.Space) and cc.is_grounded then
            vy = script.jump_speed
        end
        cc.linear_velocity = Ignite.Vec3(move.x, vy, move.z)
    else
        tr.position = pos + move * dt
    end

    -- 3rd-person orbit camera with level ADS zoom on RMB (aligned straight with crosshair ray)
    local cam_ent = Ignite.FindEntityByName("PlayerCamera")
    local cam_origin = pos + Ignite.Vec3(0.0, 1.85, 0.0)
    local cam_dir = Ignite.Vec3(
        math.sin(yaw) * math.cos(pitch),
        math.sin(pitch),
        math.cos(yaw) * math.cos(pitch)
    ):normalized()
    local dist = is_aiming and 2.6 or 5.2
    local shoulder = right * (is_aiming and 0.65 or 0.45)
    local eye = cam_origin + shoulder + Ignite.Vec3(0.0, 0.2, 0.0)

    if cam_ent and cam_ent:is_valid() then
        local cam_tr = cam_ent:get_transform()
        local target_cam_pos = eye - cam_dir * dist
        cam_tr.position = cam_tr.position:lerp(target_cam_pos, Ignite.Math.Clamp(dt * 12.0, 0.0, 1.0))
        cam_tr:look_at(eye + cam_dir * 40.0)
        if cam_ent:has_component("Camera") then
            local cam = cam_ent:get_component("Camera")
            local target_fov = is_aiming and 44.0 or 62.0
            cam.fov = Ignite.Math.Lerp(cam.fov, target_fov, Ignite.Math.Clamp(dt * 10.0, 0.0, 1.0))
        end
    end

    -- LMB: Raycast shoot straight along the center crosshair ray (eye + cam_dir)
    if Ignite.Input.IsMouseButtonPressed(Ignite.Mouse.Left) and fire_cooldown <= 0.0 then
        fire_cooldown = 0.22
        local muzzle = pos + Ignite.Vec3(0.0, 1.45, 0.0) + right * 0.25 + fwd * 0.55
        local hit = Ignite.Physics.Raycast(eye, cam_dir, 60.0)
        local end_pt = eye + cam_dir * 45.0
        if hit and hit.hit then
            end_pt = hit.point
            local hit_ent = hit.entity
            if hit_ent and hit_ent:is_valid() and hit_ent:has_component("BehaviorTree") then
                local imp = cam_dir * script.shoot_impulse + Ignite.Vec3(0.0, 14.0, 0.0)
                -- First hit triggers localized ragdoll knockdown in Zone 4 or high-impact shots; otherwise flinch montage
                local zone_z = hit_ent:get_transform().position.z
                if is_aiming or zone_z < -6.0 then
                    knockdown_bot(hit_ent, imp, hit.point)
                else
                    if hit_ent:has_component("SkeletalMesh") then
                        local sk = hit_ent:get_component("SkeletalMesh")
                        sk:play_montage("Assets/Characters/TacticalBot/UpperBodyFlinch.mtg", 0.05, 0.12, 1.0, false)
                    end
                    local bt = hit_ent:get_component("BehaviorTree")
                    bt:notify_sound(pos, script.gunshot_alert_radius)
                end
            end
        end
        tracer_a = muzzle
        tracer_b = end_pt
        tracer_timer = 0.14
        alert_bots_sound(pos, script.gunshot_alert_radius)
    end

    -- G / F: Radial knockback shove / grenade burst around player
    if (Ignite.Input.IsKeyPressed(Ignite.Key.G) or Ignite.Input.IsKeyPressed(Ignite.Key.F)) and shove_cooldown <= 0.0 then
        shove_cooldown = 0.9
        local blast_origin = pos + fwd * 2.0 + Ignite.Vec3(0.0, 0.8, 0.0)
        if _G.GymTriggerRadialImpulse then
            _G.GymTriggerRadialImpulse(blast_origin, 10.5, script.radial_impulse)
        end
    end

    -- B: Toggle Zone 1 Moving Barricade
    local b_now = Ignite.Input.IsKeyPressed(Ignite.Key.B)
    if b_now and not key_b_down and _G.GymToggleBarricade then
        _G.GymToggleBarricade()
    end
    key_b_down = b_now

    -- T: Toggle 0.2x Slow-Mo
    local t_now = Ignite.Input.IsKeyPressed(Ignite.Key.T)
    if t_now and not key_t_down then
        local cur = Ignite.Scene.GetTimeScale()
        Ignite.Scene.SetTimeScale((cur < 0.5) and 1.0 or 0.2)
    end
    key_t_down = t_now
end

return script
