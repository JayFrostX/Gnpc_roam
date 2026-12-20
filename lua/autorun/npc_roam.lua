if SERVER then
    AddCSLuaFile()
end

NPCROAM = NPCROAM or {}
NPCROAM.Version = "1.1.0"
NPCROAM.Routes = NPCROAM.Routes or {}
NPCROAM.Active = NPCROAM.Active or {}

local DATA_DIR = "npc_roam"

local function cleanRouteName(name)
    name = string.Trim(tostring(name or "default"))
    name = string.lower(name)
    name = string.gsub(name, "[^%w_%-]", "_")
    name = string.sub(name, 1, 32)
    if name == "" then name = "default" end
    return name
end

NPCROAM.CleanRouteName = cleanRouteName

local function mapFile()
    return DATA_DIR .. "/" .. string.lower(game.GetMap()) .. ".json"
end

function NPCROAM.SaveRoutes()
    if not SERVER then return end
    if not file.Exists(DATA_DIR, "DATA") then file.CreateDir(DATA_DIR) end

    local serializable = {}
    for name, points in pairs(NPCROAM.Routes) do
        serializable[name] = {}
        for _, point in ipairs(points) do
            serializable[name][#serializable[name] + 1] = {
                pos = { x = point.x, y = point.y, z = point.z }
            }
        end
    end

    file.Write(mapFile(), util.TableToJSON(serializable, true) or "{}")
end

function NPCROAM.LoadRoutes()
    if not SERVER then return end
    NPCROAM.Routes = {}
    if not file.Exists(mapFile(), "DATA") then return end

    local decoded = util.JSONToTable(file.Read(mapFile(), "DATA") or "")
    if not istable(decoded) then return end

    for name, points in pairs(decoded) do
        if istable(points) then
            NPCROAM.Routes[cleanRouteName(name)] = {}
            for _, entry in ipairs(points) do
                local p = entry.pos or entry
                if istable(p) and isnumber(tonumber(p.x)) and isnumber(tonumber(p.y)) and isnumber(tonumber(p.z)) then
                    NPCROAM.Routes[cleanRouteName(name)][#NPCROAM.Routes[cleanRouteName(name)] + 1] =
                        Vector(tonumber(p.x), tonumber(p.y), tonumber(p.z))
                end
            end
        end
    end
end

if SERVER then
    util.AddNetworkString("npc_roam_sync")

    local function syncRoutes()
        net.Start("npc_roam_sync")
            net.WriteTable(NPCROAM.Routes)
        net.Broadcast()
    end

    function NPCROAM.AddWaypoint(routeName, position)
        routeName = cleanRouteName(routeName)
        NPCROAM.Routes[routeName] = NPCROAM.Routes[routeName] or {}
        table.insert(NPCROAM.Routes[routeName], Vector(position.x, position.y, position.z))
        NPCROAM.SaveRoutes()
        syncRoutes()
        return #NPCROAM.Routes[routeName]
    end

    function NPCROAM.RemoveNearestWaypoint(routeName, position, maxDistance)
        routeName = cleanRouteName(routeName)
        local points = NPCROAM.Routes[routeName]
        if not points or #points == 0 then return false end

        local bestIndex, bestDistance
        for index, point in ipairs(points) do
            local distance = point:DistToSqr(position)
            if not bestDistance or distance < bestDistance then
                bestIndex, bestDistance = index, distance
            end
        end

        if not bestIndex or bestDistance > (maxDistance or 180) ^ 2 then return false end
        table.remove(points, bestIndex)
        if #points == 0 then NPCROAM.Routes[routeName] = nil end
        NPCROAM.SaveRoutes()
        syncRoutes()
        return true
    end

    -- Hostile NPCs must be left entirely to their normal combat AI.
    -- Check both the NPC's current enemy and its disposition toward every player.
    local function isHostileToPlayers(npc)
        if not IsValid(npc) then return false end

        if npc.GetEnemy then
            local enemy = npc:GetEnemy()
            if IsValid(enemy) and enemy:IsPlayer() then return true end
        end

        if npc.Disposition and D_HT then
            for _, ply in ipairs(player.GetAll()) do
                if IsValid(ply) and npc:Disposition(ply) == D_HT then
                    return true
                end
            end
        end

        return false
    end

    local function isRoamableNPC(ent)
        return IsValid(ent) and ent:IsNPC() and ent:Health() > 0 and not isHostileToPlayers(ent)
    end

    local function nearestRoute(position)
        local chosenName, chosenDistance
        for name, points in pairs(NPCROAM.Routes) do
            if #points > 0 then
                local distance = points[1]:DistToSqr(position)
                if not chosenDistance or distance < chosenDistance then
                    chosenName, chosenDistance = name, distance
                end
            end
        end
        return chosenName
    end

    -- Preserve and restore the exact sequence used by each NPC model.
    -- Direct SetPos movement does not drive Source's normal locomotion state,
    -- so routed NPCs need their model's actual walk sequence selected explicitly.
    local function captureNPCAnimation(npc)
        return {
            originalActivity = npc:GetActivity(),
            originalSequence = npc:GetSequence(),
            originalCycle = npc:GetCycle(),
            originalPlaybackRate = npc:GetPlaybackRate(),
            originalAutomaticFrameAdvance = npc.AutomaticFrameAdvance
        }
    end

    local function restoreNPCAnimation(npc, state)
        if not IsValid(npc) or not state then return end

        if state.originalSequence and state.originalSequence >= 0 then
            npc:ResetSequence(state.originalSequence)
            if state.originalCycle then npc:SetCycle(state.originalCycle) end
        elseif state.originalActivity and npc.SetActivity then
            npc:SetActivity(state.originalActivity)
        end

        if state.originalPlaybackRate ~= nil then
            npc:SetPlaybackRate(state.originalPlaybackRate)
        end
        if npc.SetAutomaticFrameAdvance and state.originalAutomaticFrameAdvance ~= nil then
            npc:SetAutomaticFrameAdvance(state.originalAutomaticFrameAdvance)
        end
    end

    local function startWalkAnimation(npc, state)
        if state.walkSequenceSet then return end

        local sequence = -1
        if npc.SelectWeightedSequence and ACT_WALK then
            sequence = npc:SelectWeightedSequence(ACT_WALK) or -1
        end

        if sequence >= 0 then
            npc:ResetSequence(sequence)
            npc:SetCycle(0)
            npc:SetPlaybackRate(1)
            if npc.SetAutomaticFrameAdvance then
                npc:SetAutomaticFrameAdvance(true)
            end
            state.walkSequenceSet = true
            state.walkSequence = sequence
        elseif npc.SetActivity and ACT_WALK then
            -- Fallback for scripted NPCs whose models do not expose a walk sequence.
            npc:SetActivity(ACT_WALK)
        end
    end

    -- NPCs without an assigned route use the engine's idle-wander schedule.
    function NPCROAM.StartRandomRoam(npc)
        if not isRoamableNPC(npc) then return false end
        restoreNPCAnimation(npc, NPCROAM.Active[npc])
        NPCROAM.Active[npc] = { mode = "random", nextMove = 0 }
        npc.NPCROAM_Route = nil
        return true
    end

    function NPCROAM.AssignNPC(npc, routeName)
        if not isRoamableNPC(npc) then return false end
        routeName = cleanRouteName(routeName)
        local points = NPCROAM.Routes[routeName]
        if not points or #points == 0 then return false end

        local previousState = NPCROAM.Active[npc]
        local animation = previousState and previousState.originalSequence ~= nil
            and previousState
            or captureNPCAnimation(npc)

        restoreNPCAnimation(npc, previousState)
        NPCROAM.Active[npc] = {
            mode = "route",
            route = routeName,
            index = 1,
            nextMove = 0,
            lastPosition = npc:GetPos(),
            stuckSince = CurTime(),
            speed = 105,
            originalActivity = animation.originalActivity,
            originalSequence = animation.originalSequence,
            originalCycle = animation.originalCycle,
            originalPlaybackRate = animation.originalPlaybackRate,
            originalAutomaticFrameAdvance = animation.originalAutomaticFrameAdvance
        }

        -- Prevent the NPC's old AI schedule from immediately replacing our
        -- explicitly selected model walk sequence.
        if npc.SetSchedule and SCHED_NONE then npc:SetSchedule(SCHED_NONE) end
        startWalkAnimation(npc, NPCROAM.Active[npc])
        npc.NPCROAM_Route = routeName
        return true
    end

    function NPCROAM.UnassignNPC(npc)
        if not IsValid(npc) then return end
        local state = NPCROAM.Active[npc]
        restoreNPCAnimation(npc, state)
        NPCROAM.Active[npc] = nil
        npc.NPCROAM_Route = nil
    end

    -- Find walkable ground beneath a candidate position. This uses world
    -- collision traces, not navmesh areas or node graphs.
    local function groundPosition(npc, position)
        local startPos = position + Vector(0, 0, 48)
        local tr = util.TraceLine({
            start = startPos,
            endpos = position - Vector(0, 0, 160),
            filter = npc,
            mask = MASK_NPCSOLID
        })
        if not tr.Hit or tr.HitSky then return nil end
        return tr.HitPos + Vector(0, 0, 2)
    end

    local function moveNPC(npc, state, target, deltaTime)
        local current = npc:GetPos()
        local destination = groundPosition(npc, target)
        if not destination then
            state.nextMove = CurTime() + 0.5
            return
        end

        local offset = destination - current
        local horizontal = Vector(offset.x, offset.y, 0)
        local distance = horizontal:Length()
        if distance <= 24 then
            state.index = state.index + 1
            local points = NPCROAM.Routes[state.route] or {}
            if state.index > #points then state.index = 1 end
            state.nextMove = CurTime() + 0.05
            return
        end

        local direction = horizontal:GetNormalized()
        local stepDistance = math.min(distance, state.speed * math.min(deltaTime or 0.1, 0.15))
        local candidate = current + direction * stepDistance
        local floorPos = groundPosition(npc, candidate)
        if not floorPos then
            state.blockedSince = state.blockedSince or CurTime()
            state.nextMove = CurTime() + 0.1
            return
        end

        -- A swept NPC-sized hull prevents walking through walls, props, and
        -- other solid map geometry while keeping movement independent of navmesh.
        local mins, maxs = npc:OBBMins(), npc:OBBMaxs()
        local lift = Vector(0, 0, 4)
        local hull = util.TraceHull({
            start = current + lift,
            endpos = floorPos + lift,
            mins = mins,
            maxs = maxs,
            filter = npc,
            mask = MASK_NPCSOLID
        })

        if hull.Hit then
            state.blockedSince = state.blockedSince or CurTime()
            state.nextMove = CurTime() + 0.1
            return
        end

        state.blockedSince = nil
        npc:SetAngles(Angle(0, direction:Angle().y, 0))
        npc:SetPos(floorPos)

        -- Reassert the model-specific walk sequence if an NPC AI update replaced it.
        if not state.walkSequenceSet or npc:GetSequence() ~= state.walkSequence then
            state.walkSequenceSet = false
            startWalkAnimation(npc, state)
        end
        if npc.SetAutomaticFrameAdvance then npc:SetAutomaticFrameAdvance(true) end
        npc:SetPlaybackRate(1)

        state.lastPosition = floorPos
        state.stuckSince = CurTime()
        state.nextMove = CurTime() + 0.05
    end

    hook.Add("OnEntityCreated", "NPCROAM_AutoAssign", function(ent)
        if not SERVER then return end
        timer.Simple(0.25, function()
            if not isRoamableNPC(ent) then return end
            if ent.NPCROAM_Disabled then return end
            local route = nearestRoute(ent:GetPos())
            if route then NPCROAM.AssignNPC(ent, route) else NPCROAM.StartRandomRoam(ent) end
        end)
    end)

    hook.Add("EntityRemoved", "NPCROAM_Cleanup", function(ent)
        NPCROAM.Active[ent] = nil
    end)

    timer.Create("NPCROAM_Update", 0.05, 0, function()
        for npc, state in pairs(NPCROAM.Active) do
            if not IsValid(npc) or npc:Health() <= 0 then
                NPCROAM.Active[npc] = nil
            elseif isHostileToPlayers(npc) then
                -- Stop issuing roam schedules as soon as this NPC becomes hostile.
                restoreNPCAnimation(npc, state)
                NPCROAM.Active[npc] = nil
                npc.NPCROAM_Route = nil
            elseif state.mode == "random" then
                if CurTime() >= state.nextMove then
                    local wanderSchedule = SCHED_IDLE_WANDER or SCHED_IDLE_STAND
                    if wanderSchedule then npc:SetSchedule(wanderSchedule) end
                    state.nextMove = CurTime() + math.Rand(8, 14)
                end
            else
                local points = NPCROAM.Routes[state.route]
                if not points or #points == 0 then
                    NPCROAM.StartRandomRoam(npc)
                elseif CurTime() >= state.nextMove then
                    local target = points[state.index]
                    if not target then
                        state.index = 1
                        target = points[1]
                    end

                    if npc:GetPos():DistToSqr(target) <= 24 * 24 then
                        state.index = state.index + 1
                        if state.index > #points then state.index = 1 end
                        state.nextMove = CurTime() + 0.05
                    else
                        moveNPC(npc, state, target, 0.05)
                        -- If geometry blocks this segment, keep the NPC at the
                        -- obstruction instead of skipping ahead to a different point.
                        if state.blockedSince and CurTime() - state.blockedSince > 12 then
                            state.nextMove = CurTime() + 1
                        end
                    end
                end
            end
        end
    end)

    hook.Add("InitPostEntity", "NPCROAM_LoadMapRoutes", function()
        NPCROAM.LoadRoutes()
        timer.Simple(1, function()
            syncRoutes()
            for _, ent in ipairs(ents.GetAll()) do
                if isRoamableNPC(ent) and not ent.NPCROAM_Disabled then
                    local route = nearestRoute(ent:GetPos())
                    if route then NPCROAM.AssignNPC(ent, route) else NPCROAM.StartRandomRoam(ent) end
                end
            end
        end)
    end)
end

if CLIENT then
    net.Receive("npc_roam_sync", function()
        NPCROAM.Routes = net.ReadTable() or {}
    end)
end
