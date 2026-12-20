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

    -- Let Source's NPC navigator perform all route movement. This preserves
    -- each model's native locomotion, turning, and animation behavior.
    function NPCROAM.StartRandomRoam(npc)
        if not isRoamableNPC(npc) then return false end
        NPCROAM.Active[npc] = { mode = "random", nextMove = 0 }
        npc.NPCROAM_Route = nil
        return true
    end

    local function issueRouteWaypoint(npc, state)
        local points = NPCROAM.Routes[state.route]
        if not points or #points == 0 then return false end

        local target = points[state.index]
        if not target then
            state.index = 1
            target = points[1]
        end

        -- SCHED_FORCED_GO asks the engine navigator to walk to the supplied
        -- last position using the NPC's own locomotion and animation system.
        if npc.SetLastPosition and npc.SetSchedule and SCHED_FORCED_GO then
            npc:SetLastPosition(target)
            npc:SetSchedule(SCHED_FORCED_GO)
            state.lastCommand = CurTime()
            return true
        end

        return false
    end

    function NPCROAM.AssignNPC(npc, routeName)
        if not isRoamableNPC(npc) then return false end
        routeName = cleanRouteName(routeName)
        local points = NPCROAM.Routes[routeName]
        if not points or #points == 0 then return false end

        NPCROAM.Active[npc] = {
            mode = "route",
            route = routeName,
            index = 1,
            nextMove = 0,
            lastCommand = 0
        }
        npc.NPCROAM_Route = routeName
        return issueRouteWaypoint(npc, NPCROAM.Active[npc])
    end

    function NPCROAM.UnassignNPC(npc)
        if not IsValid(npc) then return end
        NPCROAM.Active[npc] = nil
        npc.NPCROAM_Route = nil
        -- Do not reset the NPC's sequence or activity. Its own AI regains control.
        if npc.SetSchedule and SCHED_IDLE_STAND then
            npc:SetSchedule(SCHED_IDLE_STAND)
        end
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
                -- Immediately stop controlling an NPC that enters combat.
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

                    -- Advance only after the engine navigator has brought the
                    -- NPC close to the current waypoint.
                    if npc:GetPos():DistToSqr(target) <= 56 * 56 then
                        state.index = state.index + 1
                        if state.index > #points then state.index = 1 end
                        state.nextMove = CurTime() + 0.15
                        issueRouteWaypoint(npc, state)
                    elseif CurTime() - (state.lastCommand or 0) > 4 then
                        -- Re-issue if the engine schedule ended or was replaced.
                        issueRouteWaypoint(npc, state)
                        state.nextMove = CurTime() + 1
                    else
                        state.nextMove = CurTime() + 0.5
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
