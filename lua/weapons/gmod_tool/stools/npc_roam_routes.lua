TOOL.Category = "NPCs"
TOOL.Name = "NPC Roam Routes"
TOOL.Command = nil
TOOL.ConfigName = ""

TOOL.ClientConVar["route"] = "default"

local function routeName(tool)
    return NPCROAM.CleanRouteName(tool:GetClientInfo("route"))
end

function TOOL:LeftClick(trace)
    if CLIENT then return true end
    if not IsValid(self:GetOwner()) then return false end

    local route = routeName(self)
    if IsValid(trace.Entity) and trace.Entity:IsNPC() then
        if NPCROAM.AssignNPC(trace.Entity, route) then
            self:GetOwner():ChatPrint("[NPC Roam] Assigned NPC to route: " .. route)
        else
            self:GetOwner():ChatPrint("[NPC Roam] That route has no waypoints yet.")
        end
        return true
    end

    if not trace.Hit or trace.HitSky then return false end

    -- Snap the click location down onto walkable ground so points do not end
    -- up floating on walls, props, or uneven surfaces.
    local ground = util.TraceLine({
        start = trace.HitPos + Vector(0, 0, 48),
        endpos = trace.HitPos - Vector(0, 0, 512),
        filter = self:GetOwner(),
        mask = MASK_SOLID
    })
    if not ground.Hit or ground.HitSky or ground.HitNormal.z < 0.45 then
        self:GetOwner():ChatPrint("[NPC Roam] Aim at a floor or walkable surface to place a waypoint.")
        return false
    end

    local index = NPCROAM.AddWaypoint(route, ground.HitPos + ground.HitNormal * 2)
    self:GetOwner():ChatPrint("[NPC Roam] Added waypoint " .. index .. " to route: " .. route)
    return true
end

function TOOL:RightClick(trace)
    if CLIENT then return true end
    if not IsValid(self:GetOwner()) then return false end

    if IsValid(trace.Entity) and trace.Entity:IsNPC() then
        NPCROAM.UnassignNPC(trace.Entity)
        self:GetOwner():ChatPrint("[NPC Roam] NPC removed from its route.")
        return true
    end

    if not trace.Hit or trace.HitSky then return false end
    local route = routeName(self)
    if NPCROAM.RemoveNearestWaypoint(route, trace.HitPos, 220) then
        self:GetOwner():ChatPrint("[NPC Roam] Removed the nearest waypoint from: " .. route)
    else
        self:GetOwner():ChatPrint("[NPC Roam] No waypoint found close enough to remove.")
    end
    return true
end

function TOOL:Reload(trace)
    if CLIENT then return true end
    local route = routeName(self)
    local points = NPCROAM.Routes[route] or {}
    self:GetOwner():ChatPrint("[NPC Roam] Route '" .. route .. "' has " .. #points .. " waypoint(s). Left-click the ground to add points; right-click to remove one.")
    return true
end

if CLIENT then
    language.Add("tool.npc_roam_routes.name", "NPC Roam Routes")
    language.Add("tool.npc_roam_routes.desc", "Create exact point-to-point NPC walking paths without requiring a navmesh.")
    language.Add("tool.npc_roam_routes.0", "Left-click ground: add waypoint | Left-click NPC: assign route | Right-click ground: remove nearest waypoint | Right-click NPC: stop roaming")

    function TOOL:BuildCPanel(panel)
        panel:Help("Create point-to-point walking routes. This system does not require a navmesh; NPCs move between saved ground points using collision checks.")
        panel:TextEntry("Route name", "npc_roam_routes_route")
        panel:Help("Left-click walkable ground in the exact order you want the NPC to travel. NPCs move directly between these points without using navmesh navigation.")
        panel:Help("Left-click an NPC to assign the selected route directly. Right-click an NPC to stop it roaming.")
        panel:Help("Right-click near a waypoint to delete it. NPCs stop at solid obstacles rather than routing around them, so place points around walls and objects.")
    end

    function TOOL:DrawToolScreen(width, height)
        surface.SetDrawColor(18, 25, 36, 255)
        surface.DrawRect(0, 0, width, height)
        draw.SimpleText("NPC ROAM", "DermaLarge", width / 2, 16, color_white, TEXT_ALIGN_CENTER)
        draw.SimpleText("Route: " .. routeName(self), "DermaDefaultBold", width / 2, 52, Color(110, 190, 255), TEXT_ALIGN_CENTER)
        draw.SimpleText("LMB: add / assign", "DermaDefault", width / 2, 78, color_white, TEXT_ALIGN_CENTER)
        draw.SimpleText("RMB: remove / stop", "DermaDefault", width / 2, 96, color_white, TEXT_ALIGN_CENTER)
    end

    hook.Add("PostDrawTranslucentRenderables", "NPCROAM_DrawRouteEditor", function()
        if not IsValid(LocalPlayer()) then return end
        local weapon = LocalPlayer():GetActiveWeapon()
        if not IsValid(weapon) or weapon:GetClass() ~= "gmod_tool" then return end
        local tool = weapon:GetToolObject()
        if not tool or tool.Mode ~= "npc_roam_routes" then return end

        local points = NPCROAM.Routes[routeName(tool)] or {}
        for i, point in ipairs(points) do
            render.DrawWireframeSphere(point, 9, 8, 8, Color(70, 190, 255), true)
            if points[i + 1] then
                render.DrawLine(point + Vector(0, 0, 5), points[i + 1] + Vector(0, 0, 5), Color(70, 190, 255), true)
            end
        end
        if #points > 1 then
            render.DrawLine(points[#points] + Vector(0, 0, 5), points[1] + Vector(0, 0, 5), Color(70, 190, 255, 90), true)
        end
    end)
end
