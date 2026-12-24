-- Tactical Bot AI: C++ BTReactiveSelector + AIPerception + NavAgent + 2D BlendSpace + IK + Ragdoll Recovery
local script = {}

script.zone_mode = Ignite.SerializeField("cover"):tooltip("patrol | cover | ik | ragdoll")
script.patrol_radius = Ignite.SerializeField(5.5):range(1.5, 18.0):tooltip("Patrol wander radius")
script.shoot_cooldown = Ignite.SerializeField(1.35):range(0.3, 5.0):tooltip("Time between tactical bursts")

local home_pos = nil
local player_ent = nil
local shoot_timer = 0.5
local search_timer = 0.0
local cover_pos = nil
local peek_timer = 0.0
local patrol_target = nil
local strafe_timer = 0.0
local strafe_target = nil
local recovery_phase = "none" -- none | ragdoll | blend_out | get_up
local blend_out_weight = 1.0
local get_up_timer = 0.0
local init_done = false

local function get_player_pos()
    if not player_ent or not player_ent:is_valid() then
        player_ent = Ignite.FindEntityByName("Player")
    end
    if player_ent and player_ent:is_valid() then
        return player_ent:get_transform().position, player_ent.id
    end
    return nil, 0
end

local function update_locomotion_and_ik(entity, dt, target_pos, is_aiming)
    if not entity:has_component("SkeletalMesh") then return end
    local sk = entity:get_component("SkeletalMesh")
    local tr = entity:get_transform()

    if entity:has_component("NavAgent") then
        local ag = entity:get_component("NavAgent")
        local vel = ag.velocity or Ignite.Vec3(0, 0, 0)
        local flat_spd = math.sqrt(vel.x * vel.x + vel.z * vel.z)
        local norm_spd = Ignite.Math.Clamp(flat_spd / math.max(0.5, ag.max_speed), 0.0, 1.0)

        local yaw_rad = math.rad(tr.rotation.y)
        local fwd = Ignite.Vec3(math.sin(yaw_rad), 0.0, math.cos(yaw_rad))
        local right = Ignite.Vec3(math.cos(yaw_rad), 0.0, -math.sin(yaw_rad))
        local v_dir = (flat_spd > 0.05) and (Ignite.Vec3(vel.x, 0, vel.z) / flat_spd) or Ignite.Vec3(0, 0, 0)

        sk:set_float("Forward", v_dir:dot(fwd) * norm_spd)
        sk:set_float("Strafe", v_dir:dot(right) * norm_spd)
    end

    -- Foot IK enabled across stairs, slopes, and uneven terrain
    sk.foot_ik_enabled = true
    sk.foot_ik_weight = 1.0

    -- Look-At IK tracks player when aiming or inside IK showcase zone
    if target_pos and (is_aiming or script.zone_mode == "ik") then
        sk.look_at_enabled = true
        sk.look_at_weight = 1.0
        sk.look_at_target = target_pos + Ignite.Vec3(0.0, 1.45, 0.0)
    else
        sk.look_at_weight = 0.0
    end
end

function script.on_create(entity)
    local tr = entity:get_transform()
    home_pos = tr.position
    patrol_target = home_pos
    shoot_timer = 0.6 + (entity.id % 7) * 0.15

    if not entity:has_component("BehaviorTree") then
        entity:add_component("BehaviorTree")
    end
    local bt = entity:get_component("BehaviorTree")
    bt.tree_name = "TacticalBot_" .. tostring(script.zone_mode)
    bt.sight_range = 18.0
    bt.sight_half_angle = 58.0
    bt.hearing_range = 16.0
    bt.alert_decay_seconds = 5.5

    local nav = entity:has_component("NavAgent") and entity:get_component("NavAgent") or nil
    local sk = entity:has_component("SkeletalMesh") and entity:get_component("SkeletalMesh") or nil
    local rag = entity:has_component("Ragdoll") and entity:get_component("Ragdoll") or nil

    -- Build real C++ BTReactiveSelector hierarchy:
    -- RagdollRecover > CombatTakeCoverPeekShoot > InvestigateSound > SearchLastKnown > Patrol
    local ragdoll_branch = Ignite.BT.Sequence("RagdollRecoverSeq", {
        Ignite.BT.Condition("IsRagdoll", function()
            return (rag and rag.active) or bt:get_bb_bool("isKnockedDown", false) or recovery_phase ~= "none"
        end),
        Ignite.BT.Action("RagdollRecover", function(dt)
            if not rag then
                bt:set_bb_bool("isKnockedDown", false)
                recovery_phase = "none"
                return "success"
            end

            if recovery_phase == "none" then
                recovery_phase = "ragdoll"
                rag.active = true
                rag.blend_weight = 1.0
                if nav then nav:clear_target() end
            end

            if recovery_phase == "ragdoll" then
                local kt = bt:get_bb_float("knockdownTimer", 0.0) + dt
                bt:set_bb_float("knockdownTimer", kt)
                if rag:is_settled(0.28, 0.55) or kt > 4.2 then
                    -- Align entity root cleanly to settled hips before blending back into animation
                    local hips = rag:get_hips_position()
                    local cur_pos = entity:get_transform().position
                    entity:get_transform().position = Ignite.Vec3(hips.x, math.max(0.0, hips.y - 0.12), hips.z)
                    local face_up = rag:is_face_up()
                    bt:set_bb_bool("recoverFaceUp", face_up)
                    if sk then
                        sk:set_bool("IsGettingUp", true)
                        sk:play_state("GetUp")
                    end
                    blend_out_weight = 1.0
                    recovery_phase = "blend_out"
                end
                return "running"
            end

            if recovery_phase == "blend_out" then
                blend_out_weight = math.max(0.0, blend_out_weight - dt * 1.8)
                rag.blend_weight = blend_out_weight
                if blend_out_weight <= 0.001 then
                    rag.active = false
                    rag.blend_weight = 1.0
                    get_up_timer = 0.0
                    recovery_phase = "get_up"
                end
                return "running"
            end

            if recovery_phase == "get_up" then
                get_up_timer = get_up_timer + dt
                if get_up_timer >= 0.75 then
                    if sk then
                        sk:set_bool("IsGettingUp", false)
                        sk:play_state("Locomotion")
                    end
                    bt:set_bb_bool("isKnockedDown", false)
                    recovery_phase = "none"
                    return "success"
                end
                return "running"
            end

            return "running"
        end)
    })

    local combat_branch = Ignite.BT.Sequence("CombatSeq", {
        Ignite.BT.Condition("CanSeeThreat", function()
            return bt.can_see_target
        end),
        Ignite.BT.Action("CombatTakeCoverPeekShoot", function(dt)
            local ppos = get_player_pos()
            if not ppos then return "failure" end

            if nav then
                nav.facing_mode = "target"
                nav.face_target = ppos
            end

            peek_timer = peek_timer + dt
            shoot_timer = shoot_timer - dt

            if not cover_pos and script.zone_mode == "cover" then
                cover_pos = Ignite.NavMesh.FindCoverPoint(entity:get_transform().position, ppos, 10.0)
            end

            if script.zone_mode == "cover" then
                if cover_pos and nav and (peek_timer < 1.8) then
                    nav:set_target(cover_pos)
                    if sk then sk:set_bool("IsCrouching", nav.remaining_distance < 0.7) end
                else
                    if sk then sk:set_bool("IsCrouching", false) end
                    if peek_timer > 3.6 then
                        peek_timer = 0.0
                        cover_pos = nil
                    end
                end
            else
                if sk then sk:set_bool("IsCrouching", false) end
                if nav then
                    strafe_timer = strafe_timer - dt
                    local arrived_strafe = nav.has_target and nav.remaining_distance < 0.85
                    if strafe_timer <= 0.0 or not nav.has_target or arrived_strafe then
                        local cur_pos = entity:get_transform().position
                        local best_pt = nil
                        for _ = 1, 6 do
                            local cand = Ignite.NavMesh.FindRandomPointInRadius(home_pos, math.max(3.5, script.patrol_radius))
                            if cand and (cand - cur_pos):length() >= 2.2 then
                                best_pt = cand
                                break
                            end
                            best_pt = cand or best_pt
                        end
                        if best_pt then
                            strafe_target = best_pt
                            nav:set_target(strafe_target)
                        end
                        strafe_timer = 2.0
                    end
                end
            end

            if shoot_timer <= 0.0 and sk then
                shoot_timer = script.shoot_cooldown
                sk:play_montage("Assets/Characters/TacticalBot/UpperBodyShoot.mtg", 0.06, 0.14, 1.0, false)
                local eye = entity:get_transform().position + Ignite.Vec3(0, 1.45, 0)
                local tgt = ppos + Ignite.Vec3(0, 1.25, 0)
                Ignite.Debug.DrawLine(eye, tgt, Ignite.Vec4(1.0, 0.28, 0.2, 1.0))
            end

            return "running"
        end)
    })

    local investigate_branch = Ignite.BT.Sequence("InvestigateSeq", {
        Ignite.BT.Condition("HeardSound", function()
            return bt.has_heard_sound and not bt.can_see_target
        end),
        Ignite.BT.Action("InvestigateSound", function(dt)
            if sk then sk:set_bool("IsCrouching", false) end
            local tgt = bt.last_heard_pos
            if nav then
                nav.facing_mode = "velocity"
                nav:set_target(tgt)
                if nav.remaining_distance < 1.0 then
                    return "success"
                end
            end
            return "running"
        end)
    })

    local search_branch = Ignite.BT.Sequence("SearchSeq", {
        Ignite.BT.Condition("HasAlert", function()
            return bt.has_alert and not bt.can_see_target
        end),
        Ignite.BT.Action("SearchLastKnown", function(dt)
            if sk then sk:set_bool("IsCrouching", false) end
            search_timer = search_timer + dt
            if nav then
                nav.facing_mode = "target"
                nav.face_target = bt.last_known_pos
                nav:set_target(bt.last_known_pos)
            end
            if search_timer > 4.0 then
                search_timer = 0.0
                return "failure"
            end
            return "running"
        end)
    })

    local patrol_branch = Ignite.BT.Action("Patrol", function(dt)
        if sk then sk:set_bool("IsCrouching", false) end
        if nav then
            nav.facing_mode = "velocity"
            local arrived = nav.has_target and nav.remaining_distance < 0.85
            if not nav.has_target or arrived then
                local cur_pos = entity:get_transform().position
                local best_pt = nil
                for _ = 1, 6 do
                    local next_pt = Ignite.NavMesh.FindRandomPointInRadius(home_pos, script.patrol_radius)
                    if next_pt and (next_pt - cur_pos):length() >= 2.5 then
                        best_pt = next_pt
                        break
                    end
                    best_pt = next_pt or best_pt
                end
                if best_pt then
                    patrol_target = best_pt
                    nav:set_target(patrol_target)
                end
            end
        end
        return "running"
    end)

    local root = Ignite.BT.ReactiveSelector("BotRoot", {
        ragdoll_branch,
        combat_branch,
        investigate_branch,
        search_branch,
        patrol_branch
    })
    bt:set_root(root)
    init_done = true
end

function script.on_update(entity, dt)
    if not init_done then
        script.on_create(entity)
    end
    local ppos, pid = get_player_pos()
    local bt = entity:get_component("BehaviorTree")
    if ppos and bt then
        bt:update_perception(ppos, pid, dt)
    end
    local is_aiming = bt and (bt.can_see_target or bt.has_alert)
    update_locomotion_and_ik(entity, dt, ppos, is_aiming)
end

return script
