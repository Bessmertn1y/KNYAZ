-- language: Luau, file: SkeletonESP_SilentAIM_CenterLocked.lua, target: Roblox LocalScript (StarterPlayerScripts)
local P = game:GetService("Players")
local U = game:GetService("UserInputService")
local R = game:GetService("RunService")
local LP = P.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")
local GS = game:GetService("GuiService")

local old = PG:FindFirstChild("SkeletonESP")
if old then
    local unload = old:FindFirstChild("Unload")
    if unload and unload:IsA("BindableEvent") then unload:Fire() end
    if old.Parent then old:Destroy() end
end

local S = {
    enabled = false,
    menuKey = Enum.KeyCode.RightShift,
    espKey  = Enum.KeyCode.F1,
    aimKey  = Enum.KeyCode.F2,
    skeleton  = {enabled = true, transparency = 0.4},
    head      = {enabled = true, transparency = 0.4},
    direction = {enabled = true, transparency = 0.3},
    silentaim = {
        enabled = false,
        fov = 33,
        bone = "Head",
        transparency = 0.35,
        showFov = true,
        ignoreTeam = true,
        spreadCompensation = 1.0,
        holdOnReleaseMs = 80,
        noRecoil = true,
        lead = 0.0
    }
}

local WHITE = Color3.new(1, 1, 1)
local BLUE  = Color3.fromRGB(0, 130, 255)
local RED   = Color3.fromRGB(255, 40, 40)
local GREEN = Color3.fromRGB(0, 255, 0)
local CYAN  = Color3.fromRGB(0, 220, 220)

local tracked, marks, connections = {}, {}, {}
local running = true
local aiming = false
local aimHold = false
local aimPart = nil
local releaseDeadline = 0
local silentBlocked = false

local preSnapCF = nil
local aimOrigin = nil
local savedCameraType = nil
local cameraTypeLocked = false
local savedMouseBehavior = nil
local savedMouseIcon = nil
local mouseStateLocked = false

local AIM_BIND_NAME = "LokeiiSilentAimLastPass"
local aimLastPassBound = false

local state = {
    gui = nil, overlay = nil, fovFrame = nil, fovStroke = nil,
    panel = nil, panelScale = nil, scrollESP = nil, scrollCombo = nil,
    tabESP = nil, tabCombo = nil, bindButtons = {}, setMasterSwitch = nil,
    activeSlider = nil, drag = nil, binding = nil, activeTab = "ESP"
}

local function connect(signal, callback)
    local c = signal:Connect(callback)
    table.insert(connections, c)
    return c
end

local function make(class, parent, props)
    local object = Instance.new(class)
    for k, v in pairs(props or {}) do object[k] = v end
    object.Parent = parent
    return object
end

local function track(x)
    if x and x:IsA("Humanoid") then tracked[x] = true end
end

local function buildIndex()
    local index = {names = {}, ids = {}, displays = {}}
    for _, p in ipairs(P:GetPlayers()) do
        index.names[string.lower(p.Name)] = p
        index.ids[tostring(p.UserId)] = p
        local n = string.lower(p.DisplayName)
        if index.displays[n] == nil then index.displays[n] = p else index.displays[n] = false end
    end
    return index
end

local function resolve(v, index)
    if typeof(v) == "Instance" then
        if v:IsA("Player") then return v
        elseif v:IsA("Model") then return P:GetPlayerFromCharacter(v) end
    end
    if type(v) == "string" or type(v) == "number" then
        local s = string.lower(tostring(v))
        s = s:match("^%s*(.-)%s*$")
        return index.names[s] or index.ids[s] or index.displays[s]
            or index.ids[s:match("^player[_%- ]*(%d+)$") or ""]
            or index.ids[s:match("^character[_%- ]*(%d+)$") or ""]
    end
end

local function ownerField(name)
    if type(name) ~= "string" then return false end
    local s = string.lower(name)
    return string.find(s, "owner", 1, true)
        or string.find(s, "player", 1, true)
        or string.find(s, "userid", 1, true)
        or string.find(s, "username", 1, true)
        or s == "displayname"
end

local function findOwner(m, h, index)
    local player = P:GetPlayerFromCharacter(m) or resolve(m.Name, index)
    if player then return player end
    local node = m
    while node and node ~= workspace do
        player = resolve(node.Name, index)
        if player then return player end
        for k, v in pairs(node:GetAttributes()) do
            if ownerField(k) then
                player = resolve(v, index)
                if player then return player end
            end
        end
        node = node.Parent
    end
    player = resolve(h.DisplayName, index)
    if player then return player end
    for _, x in ipairs(m:GetDescendants()) do
        if ownerField(x.Name) and (x:IsA("ObjectValue") or x:IsA("StringValue") or x:IsA("IntValue") or x:IsA("NumberValue")) then
            player = resolve(x.Value, index)
            if player then return player end
        end
        if x:IsA("TextLabel") and x:FindFirstAncestorOfClass("BillboardGui") then
            player = resolve(x.Text, index)
            if player then return player end
        end
    end
end

local function visible(x)
    while x do
        if x:IsA("GuiObject") and not x.Visible then return false end
        if x:IsA("ScreenGui") and not x.Enabled then return false end
        x = x.Parent
    end
    return true
end

local function getMode()
    local ffa, tdm = false, false
    for _, layer in ipairs(PG:GetChildren()) do
        if layer ~= state.gui then
            for _, x in ipairs(layer:GetDescendants()) do
                if x:IsA("TextLabel") or x:IsA("TextButton") then
                    local t = string.lower(x.Text)
                    if string.find(t, "командный бой", 1, true) or string.find(t, "team deathmatch", 1, true) or t == "tdm" then
                        if visible(x) then tdm = true end
                    elseif string.find(t, "каждый сам за себя", 1, true) or string.find(t, "free for all", 1, true) or string.find(t, "free-for-all", 1, true) or t == "ffa" then
                        if visible(x) then ffa = true end
                    end
                end
            end
        end
    end
    if tdm then return "TDM" end
    if ffa then return "FFA" end
    return "UNKNOWN"
end

local function getColor(p, mode)
    if mode == "FFA" or not p then return WHITE end
    if p.Neutral and mode ~= "TDM" then return WHITE end
    if p.Team then
        local name = string.upper(p.Team.Name)
        if name == "ALPHA" then return BLUE end
        if name == "BRAVO" then return RED end
    end
    if p.TeamColor.Name == "Bright blue" then return BLUE
    elseif p.TeamColor.Name == "Bright red" then return RED end
    return WHITE
end

local function isAlly(owner)
    if not S.silentaim.ignoreTeam or not owner or not LP.Team then return false end
    return owner.Team == LP.Team
end

local function newLine(color, z)
    if not state.overlay or not state.overlay.Parent then return nil end
    return make("Frame", state.overlay, {
        BackgroundColor3 = color, BackgroundTransparency = 0.3,
        BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = z or 1, Visible = false, Active = false
    })
end

local function draw2D(line, a, b, transparency)
    if not line or not line.Parent then return end
    if transparency >= 1 then line.Visible = false return end
    local d = b - a
    local mid = (a + b) / 2
    line.Position = UDim2.fromOffset(mid.X, mid.Y)
    line.Size = UDim2.fromOffset(math.max(d.Magnitude, 1), 1)
    line.Rotation = math.deg(math.atan2(d.Y, d.X))
    line.BackgroundTransparency = transparency
    line.Visible = true
end

local function draw3D(cam, line, p, q)
    if not line or not line.Parent then return end
    local a, av = cam:WorldToViewportPoint(p)
    local b, bv = cam:WorldToViewportPoint(q)
    if a.Z > 0 and b.Z > 0 and (av or bv) then
        draw2D(line, Vector2.new(a.X, a.Y), Vector2.new(b.X, b.Y), S.skeleton.transparency)
    else
        line.Visible = false
    end
end

local function findHead(m)
    local head = m:FindFirstChild("Head")
    if head and head:IsA("BasePart") then return head, 0 end
    for _, x in ipairs(m:GetDescendants()) do
        if x:IsA("BasePart") and string.find(string.lower(x.Name), "head", 1, true) and not x:FindFirstAncestorOfClass("Accessory") then
            return x, 0
        end
        if x:IsA("Motor6D") and string.lower(x.Name) == "neck" and x.Part1 then return x.Part1, 0 end
    end
    local torso = m:FindFirstChild("UpperTorso") or m:FindFirstChild("Torso") or m:FindFirstChild("HumanoidRootPart")
    if torso and torso:IsA("BasePart") then return torso, torso.Size.Y / 2 + 0.5 end
end

local function getLinks(m)
    local links = {}
    local function add(a, b, ay, by)
        local p = m:FindFirstChild(a)
        local q = m:FindFirstChild(b)
        if p and q and p:IsA("BasePart") and q:IsA("BasePart") then
            table.insert(links, {p, q, ay or 0, by or 0})
        end
    end
    if m:FindFirstChild("UpperTorso") then
        add("Head", "UpperTorso"); add("UpperTorso", "LowerTorso")
        for _, s in ipairs({"Left", "Right"}) do
            add("UpperTorso", s.."UpperArm"); add(s.."UpperArm", s.."LowerArm"); add(s.."LowerArm", s.."Hand")
            add("LowerTorso", s.."UpperLeg"); add(s.."UpperLeg", s.."LowerLeg"); add(s.."LowerLeg", s.."Foot")
        end
    elseif m:FindFirstChild("Torso") then
        add("Head", "Torso", 0, 0.4); add("Torso", "Torso", 0.4, -0.4)
        for _, s in ipairs({"Left", "Right"}) do
            add("Torso", s.." Arm", 0.4, 0.4); add(s.." Arm", s.." Arm", 0.4, -0.5)
            add("Torso", s.." Leg", -0.4, 0.4); add(s.." Leg", s.." Leg", 0.4, -0.5)
        end
    else
        for _, x in ipairs(m:GetDescendants()) do
            if x:IsA("Motor6D") and x.Part0 and x.Part1 then table.insert(links, {x.Part0, x.Part1, 0, 0}) end
        end
    end
    return links
end

local function remove(m)
    local data = marks[m]
    if not data then return end
    for _, line in ipairs(data.lines) do if line and line.Parent then line:Destroy() end end
    for _, line in ipairs(data.circle) do if line and line.Parent then line:Destroy() end end
    if data.direction and data.direction.Parent then data.direction:Destroy() end
    marks[m] = nil
end

local function clear()
    for m in pairs(marks) do remove(m) end
    table.clear(marks)
end

local function refresh()
    if not S.enabled then clear() return end
    if not state.gui or not state.gui.Parent then return end
    local wanted, index, mode = {}, buildIndex(), getMode()
    for h in pairs(tracked) do
        if not h or not h.Parent then
            tracked[h] = nil
        else
            local m = h.Parent
            if m and m:IsA("Model") and h.Health > 0 and m ~= LP.Character and m:IsDescendantOf(workspace)
                and (not workspace.CurrentCamera or not m:IsDescendantOf(workspace.CurrentCamera)) then
                local owner = findOwner(m, h, index)
                if owner ~= LP then
                    wanted[m] = true
                    local color = getColor(owner, mode)
                    local data = marks[m]
                    if not data then
                        data = {links = {}, lines = {}, circle = {}, direction = newLine(GREEN, 4)}
                        marks[m] = data
                    end
                    data.links = S.skeleton.enabled and getLinks(m) or {}
                    if S.head.enabled or S.direction.enabled then
                        data.head, data.offset = findHead(m)
                    else
                        data.head, data.offset = nil, nil
                    end
                    while #data.lines < #data.links do table.insert(data.lines, newLine(color, 1)) end
                    while #data.lines > #data.links do
                        local l = table.remove(data.lines)
                        if l then l:Destroy() end
                    end
                    local count = S.head.enabled and 12 or 0
                    while #data.circle < count do table.insert(data.circle, newLine(WHITE, 3)) end
                    while #data.circle > count do
                        local l = table.remove(data.circle)
                        if l then l:Destroy() end
                    end
                    for _, line in ipairs(data.lines) do if line and line.Parent then line.BackgroundColor3 = color end end
                    if data.direction and data.direction.Parent then
                        if not S.direction.enabled then data.direction.Visible = false end
                    end
                end
            end
        end
    end
    for m in pairs(marks) do if not wanted[m] then remove(m) end end
end

local function hideHead(data)
    for _, line in ipairs(data.circle) do if line and line.Parent then line.Visible = false end end
    if data.direction and data.direction.Parent then data.direction.Visible = false end
end

local function renderHead(cam, data)
    local head = data.head
    if (not S.head.enabled and not S.direction.enabled) or not head or not head.Parent then
        hideHead(data); return
    end
    local pos = head.CFrame:PointToWorldSpace(Vector3.new(0, data.offset or 0, 0))
    local center, onScreen = cam:WorldToViewportPoint(pos)
    if not onScreen or center.Z <= 0 then hideHead(data) return end
    local size = (data.offset or 0) > 0 and 0.5 or math.max(head.Size.X, head.Size.Y) / 2
    local edge = cam:WorldToViewportPoint(pos + cam.CFrame.RightVector * size)
    local radius = math.clamp(math.abs(edge.X - center.X), 2.5, 80)
    local c = Vector2.new(center.X, center.Y)
    if S.head.enabled then
        for i, line in ipairs(data.circle) do
            local a = (i - 1) / 12 * math.pi * 2
            local b = i / 12 * math.pi * 2
            draw2D(line, c + Vector2.new(math.cos(a), math.sin(a)) * radius, c + Vector2.new(math.cos(b), math.sin(b)) * radius, S.head.transparency)
        end
    else
        for _, line in ipairs(data.circle) do if line and line.Parent then line.Visible = false end end
    end
    if not S.direction.enabled or S.direction.transparency >= 1 then
        if data.direction and data.direction.Parent then data.direction.Visible = false end
        return
    end
    local target = cam:WorldToViewportPoint(pos + head.CFrame.LookVector * 4)
    local d = Vector2.new(target.X, target.Y) - c
    if target.Z > 0 and d.Magnitude > 0.5 then
        draw2D(data.direction, c, c + d.Unit * math.clamp(d.Magnitude, radius + 4, radius + 80), S.direction.transparency)
    else
        if data.direction and data.direction.Parent then
            data.direction.Position = UDim2.fromOffset(c.X, c.Y)
            data.direction.Size = UDim2.fromOffset(2, 2)
            data.direction.Rotation = 0
            data.direction.BackgroundTransparency = S.direction.transparency
            data.direction.Visible = true
        end
    end
end

-- GRENADE
local GRENADE_PATTERNS = {"m67","frag","grenade","mk2","m26","rgd","f1","he grenade","hegrenade","smoke","flashbang","molotov","incendiary","impact"}
local function isGrenadeTool(tool)
    if not tool or not tool:IsA("Tool") then return false end
    local name = string.lower(tool.Name)
    for _, pattern in ipairs(GRENADE_PATTERNS) do
        if string.find(name, pattern, 1, true) then return true end
    end
    for _, attr in ipairs({"ToolType","Type","Class","Category"}) do
        local v = tool:GetAttribute(attr)
        if type(v) == "string" then
            local lv = string.lower(v)
            for _, pattern in ipairs(GRENADE_PATTERNS) do
                if string.find(lv, pattern, 1, true) then return true end
            end
        end
    end
    return false
end
local function checkGrenade()
    local char = LP.Character
    local blocked = false
    if char then
        for _, child in ipairs(char:GetChildren()) do
            if child:IsA("Tool") and isGrenadeTool(child) then blocked = true break end
        end
        if not blocked then
            for _, d in ipairs(char:GetDescendants()) do
                if d:IsA("Tool") and isGrenadeTool(d) then blocked = true break end
            end
        end
    end
    silentBlocked = blocked
    if blocked then aiming = false; aimHold = false; aimPart = nil; releaseDeadline = 0; restoreCameraAndMouse() end
end
local charConnections = {}
local function bindCharacter(char)
    for _, c in ipairs(charConnections) do c:Disconnect() end
    table.clear(charConnections)
    if not char then return end
    table.insert(charConnections, char.ChildAdded:Connect(function(child)
        if child:IsA("Tool") then checkGrenade(); if silentBlocked then aiming = false; aimHold = false; aimPart = nil; releaseDeadline = 0; restoreCameraAndMouse() end end
    end))
    table.insert(charConnections, char.ChildRemoved:Connect(function(child)
        if child:IsA("Tool") then task.defer(checkGrenade) end
    end))
    checkGrenade()
end
LP.CharacterAdded:Connect(function(char) task.wait(0.2); bindCharacter(char) end)
if LP.Character then bindCharacter(LP.Character) end
task.spawn(function() while running do task.wait(0.1); checkGrenade() end end)

-- SILENT AIM
local function getAimPart(m)
    if not m or not m:IsA("Model") then return nil end
    local part = m:FindFirstChild(S.silentaim.bone)
    if part and part:IsA("BasePart") then return part end
    for _, alt in ipairs({"Head","UpperTorso","HumanoidRootPart","Torso"}) do
        local p = m:FindFirstChild(alt)
        if p and p:IsA("BasePart") then return p end
    end
    return nil
end

local function aimPoint(target)
    if not target or not target.Parent then return nil end
    if S.silentaim.lead and S.silentaim.lead > 0 then
        local vel = target.AssemblyLinearVelocity
        if vel and vel.Magnitude > 0.5 then
            return target.Position + vel * (1 / 60 + 0.04) * S.silentaim.lead
        end
    end
    return target.Position
end

local function inFov(target, refCF)
    if not target or not target.Parent then return false end
    local cam = workspace.CurrentCamera
    if not cam then return false end
    refCF = refCF or cam.CFrame
    local vp = cam.ViewportSize
    local toTarget = target.Position - refCF.Position
    if toTarget.Magnitude < 1 then return true end
    local dir = toTarget.Unit
    local dot = math.clamp(dir:Dot(refCF.LookVector), -1, 1)
    local angle = math.acos(dot)
    local vFovRad = math.rad(cam.FieldOfView)
    local tanHalfV = math.tan(vFovRad / 2)
    local halfH = vp.Y / 2
    local targetTan = (S.silentaim.fov / halfH) * tanHalfV
    local targetAngle = math.atan(targetTan)
    return angle <= targetAngle
end

local function findBestTarget(refCF)
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    refCF = refCF or cam.CFrame
    local index = buildIndex()
    local best, bestDist = nil, math.huge
    for h in pairs(tracked) do
        if h and h.Parent then
            local m = h.Parent
            if m and m:IsA("Model") and h.Health > 0 and m ~= LP.Character and m:IsDescendantOf(workspace) then
                local owner = findOwner(m, h, index)
                if owner ~= LP and not isAlly(owner) then
                    local part = getAimPart(m)
                    if part and inFov(part, refCF) then
                        local sp, onScreen = cam:WorldToViewportPoint(part.Position)
                        if onScreen and sp.Z > 0 then
                            local vp = cam.ViewportSize
                            local center = Vector2.new(vp.X / 2, vp.Y / 2)
                            local d = Vector2.new(sp.X - center.X, sp.Y - center.Y)
                            local dist = d.Magnitude
                            if dist < bestDist then bestDist = dist; best = part end
                        end
                    end
                end
            end
        end
    end
    return best, bestDist
end

local function lockCameraAndMouse()
    local cam = workspace.CurrentCamera
    if cam and not cameraTypeLocked then
        savedCameraType = cam.CameraType
        cameraTypeLocked = true
    end
    if cam then pcall(function() cam.CameraType = Enum.CameraType.Scriptable end) end
    if not mouseStateLocked then
        savedMouseBehavior = U.MouseBehavior
        savedMouseIcon = U.MouseIconEnabled
        mouseStateLocked = true
    end
    pcall(function()
        U.MouseBehavior = Enum.MouseBehavior.LockCenter
        U.MouseIconEnabled = false
    end)
    pcall(function() GS.MouseIconEnabled = false end)
end

local function restoreCameraAndMouse()
    if cameraTypeLocked then
        local cam = workspace.CurrentCamera
        if cam and savedCameraType then
            pcall(function() cam.CameraType = savedCameraType end)
        end
        savedCameraType = nil
        cameraTypeLocked = false
    end
    if mouseStateLocked then
        pcall(function()
            if savedMouseBehavior then U.MouseBehavior = savedMouseBehavior end
            if savedMouseIcon ~= nil then U.MouseIconEnabled = savedMouseIcon end
        end)
        pcall(function() GS.MouseIconEnabled = true end)
        savedMouseBehavior = nil
        savedMouseIcon = nil
        mouseStateLocked = false
    end
end

local function applyCamera(target)
    if silentBlocked then return end
    if not target or not target.Parent then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local origin = aimOrigin or cam.CFrame.Position
    local ap = aimPoint(target)
    if not ap then return end
    local goal = CFrame.lookAt(origin, ap)
    local t = math.clamp(S.silentaim.spreadCompensation, 0, 1)
    if t >= 0.999 then
        cam.CFrame = goal
    elseif t > 0 then
        cam.CFrame = cam.CFrame:Lerp(goal, t)
    end
end

local function startAim()
    if silentBlocked then return end
    if not S.silentaim.enabled then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    aimOrigin = cam.CFrame.Position
    preSnapCF = cam.CFrame
    local target = findBestTarget(preSnapCF)
    if not target then
        aimOrigin = nil
        return
    end
    aimPart = target
    aiming = true
    lockCameraAndMouse()
    applyCamera(target)
end

local function stopAim()
    aiming = false
    preSnapCF = nil
    aimOrigin = nil
    restoreCameraAndMouse()
    if S.silentaim.holdOnReleaseMs > 0 then
        releaseDeadline = tick() + S.silentaim.holdOnReleaseMs / 1000
    end
end

local function updateFovVisual()
    if not state.fovFrame or not state.fovFrame.Parent then return end
    if S.silentaim.showFov and S.silentaim.enabled and not silentBlocked then
        state.fovFrame.Visible = true
        state.fovFrame.Size = UDim2.fromOffset(S.silentaim.fov * 2, S.silentaim.fov * 2)
        if state.fovStroke then state.fovStroke.Transparency = S.silentaim.transparency end
    else
        state.fovFrame.Visible = false
    end
end

local function keyName(key)
    local names = {RightShift = "Right Shift", LeftShift = "Left Shift", RightControl = "Right Ctrl",
        LeftControl = "Left Ctrl", RightAlt = "Right Alt", LeftAlt = "Left Alt", Backspace = "Backspace", Return = "Enter"}
    return names[key.Name] or key.Name
end

local function refreshBinds()
    for field, button in pairs(state.bindButtons) do
        if button and button.Parent then
            button.Text = state.binding == field and "Нажми клавишу" or keyName(S[field])
            button.TextColor3 = state.binding == field and Color3.fromRGB(70, 139, 255) or Color3.fromRGB(242, 246, 252)
        end
    end
end

-- MENU
local C = {
    panel  = Color3.fromRGB(19, 24, 32), card = Color3.fromRGB(29, 36, 47),
    border = Color3.fromRGB(49, 59, 75), text = Color3.fromRGB(242, 246, 252),
    muted  = Color3.fromRGB(168, 180, 198), off = Color3.fromRGB(64, 75, 91),
    accent = Color3.fromRGB(70, 139, 255), danger = Color3.fromRGB(255, 113, 113),
    cyan   = Color3.fromRGB(0, 220, 220)
}
local WIDTH, HEIGHT = 400, 640

local function buildGui()
    table.clear(state.bindButtons)
    state.activeSlider = nil
    state.drag = nil

    local gui = make("ScreenGui", PG, {
        Name = "SkeletonESP", IgnoreGuiInset = true, ResetOnSpawn = false,
        DisplayOrder = 999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    })
    pcall(function() gui.ScreenInsets = Enum.ScreenInsets.None end)
    state.gui = gui

    local overlay = make("Frame", gui, {
        Name = "Overlay", BackgroundTransparency = 1,
        Size = UDim2.fromScale(1, 1), Active = false, Visible = S.enabled, ZIndex = 1
    })
    state.overlay = overlay

    local fovFrame = make("Frame", gui, {
        Name = "FovCircle", BackgroundTransparency = 1,
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(S.silentaim.fov * 2, S.silentaim.fov * 2),
        Visible = false, ZIndex = 2, Active = false
    })
    make("UICorner", fovFrame, {CornerRadius = UDim.new(0.5, 0)})
    local fovStroke = make("UIStroke", fovFrame, {Color = CYAN, Thickness = 1.5, Transparency = S.silentaim.transparency})
    state.fovFrame = fovFrame
    state.fovStroke = fovStroke

    local panel = make("Frame", gui, {
        Name = "Menu", Size = UDim2.fromOffset(WIDTH, HEIGHT),
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = C.panel, BorderSizePixel = 0, ZIndex = 20, Active = true
    })
    local panelScale = make("UIScale", panel, {Scale = 1})
    state.panel = panel
    state.panelScale = panelScale

    local function round(obj, radius) make("UICorner", obj, {CornerRadius = UDim.new(0, radius)}) end
    local function border(obj) make("UIStroke", obj, {Color = C.border, Thickness = 1}) end
    round(panel, 14); border(panel)

    local function label(parent, content, x, y, w, h, size, color, bold)
        return make("TextLabel", parent, {
            BackgroundTransparency = 1, Text = content,
            Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
            Font = bold and Enum.Font.GothamMedium or Enum.Font.Gotham,
            TextSize = size, TextColor3 = color or C.text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center, ZIndex = 22
        })
    end

    local dragGrip = make("TextButton", panel, {
        Name = "DragGrip", Text = "Настройки", AutoButtonColor = false,
        Font = Enum.Font.GothamBold, TextSize = 17, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Position = UDim2.fromOffset(16, 5), Size = UDim2.fromOffset(260, 36), ZIndex = 22
    })

    local close = make("TextButton", panel, {
        Text = "×", AutoButtonColor = false, Font = Enum.Font.GothamMedium,
        TextSize = 24, TextColor3 = C.muted, BackgroundColor3 = C.card,
        BorderSizePixel = 0, Position = UDim2.fromOffset(354, 8),
        Size = UDim2.fromOffset(33, 30), ZIndex = 23
    })
    round(close, 8)

    local tabBar = make("Frame", panel, {
        Position = UDim2.fromOffset(12, 42), Size = UDim2.fromOffset(WIDTH - 24, 34),
        BackgroundTransparency = 1, ZIndex = 21
    })

    local function makeTab(name, x, width)
        local btn = make("TextButton", tabBar, {
            Text = name, AutoButtonColor = false, Font = Enum.Font.GothamMedium,
            TextSize = 13, TextColor3 = C.muted, BackgroundColor3 = C.card,
            BorderSizePixel = 0, Position = UDim2.fromOffset(x, 0),
            Size = UDim2.fromOffset(width, 34), ZIndex = 22
        })
        round(btn, 8); border(btn)
        return btn
    end

    local tabW = (WIDTH - 24 - 6) / 2
    local tabESP = makeTab("ESP", 0, tabW)
    local tabCombo = makeTab("Combo", tabW + 6, tabW)
    state.tabESP = tabESP
    state.tabCombo = tabCombo

    local function makeScroll(contentHeight)
        return make("ScrollingFrame", panel, {
            Position = UDim2.fromOffset(12, 82),
            Size = UDim2.fromOffset(WIDTH - 24, HEIGHT - 94),
            BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 4, ScrollBarImageColor3 = C.border,
            CanvasSize = UDim2.fromOffset(0, contentHeight),
            ScrollingDirection = Enum.ScrollingDirection.Y,
            ClipsDescendants = true, ZIndex = 21, Visible = false
        })
    end

    local scrollESP = makeScroll(384)
    local scrollCombo = makeScroll(384)
    state.scrollESP = scrollESP
    state.scrollCombo = scrollCombo

    local function card(parent, y, height)
        local row = make("Frame", parent, {
            Position = UDim2.fromOffset(0, y), Size = UDim2.fromOffset(WIDTH - 24, height),
            BackgroundColor3 = C.card, BorderSizePixel = 0, ClipsDescendants = false, ZIndex = 21
        })
        round(row, 9)
        return row
    end

    local function makeSwitch(row, y, initial, changed)
        local switch = make("TextButton", row, {
            Position = UDim2.fromOffset(324, y), Size = UDim2.fromOffset(44, 24),
            BackgroundColor3 = C.off, BorderSizePixel = 0, Text = "", AutoButtonColor = false, ZIndex = 23
        })
        round(switch, 12)
        local knob = make("Frame", switch, {
            Size = UDim2.fromOffset(18, 18), BackgroundColor3 = C.text, BorderSizePixel = 0, ZIndex = 24, Active = false
        })
        round(knob, 9)
        local current = initial
        local function set(value)
            current = value
            switch.BackgroundColor3 = value and C.accent or C.off
            knob.Position = UDim2.fromOffset(value and 23 or 3, 3)
        end
        set(initial)
        connect(switch.Activated, function()
            local nextValue = not current
            changed(nextValue)
            set(nextValue)
        end)
        return set
    end

    local function makeSlider(row, y, initial, minV, maxV, integer, fmt, changed)
        local valueLabel = label(row, fmt(initial), 326, y, 42, 25, 12, C.text)
        valueLabel.TextXAlignment = Enum.TextXAlignment.Right
        local slider = make("TextButton", row, {
            Position = UDim2.fromOffset(120, y - 1), Size = UDim2.fromOffset(197, 26),
            BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 23, Active = true
        })
        local bar = make("Frame", slider, {
            Position = UDim2.new(0, 3, 0.5, -3), Size = UDim2.new(1, -6, 0, 6),
            BackgroundColor3 = C.off, BorderSizePixel = 0, ZIndex = 23
        })
        round(bar, 3)
        local fill = make("Frame", bar, {
            Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.accent, BorderSizePixel = 0, ZIndex = 24
        })
        round(fill, 3)
        local thumb = make("Frame", bar, {
            Size = UDim2.fromOffset(12, 12), AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0, 0.5), BackgroundColor3 = C.text, BorderSizePixel = 0, ZIndex = 25
        })
        round(thumb, 6)
        local current = initial
        local function visual(value)
            local t = (value - minV) / (maxV - minV)
            fill.Size = UDim2.fromScale(t, 1)
            thumb.Position = UDim2.fromScale(t, 0.5)
            valueLabel.Text = fmt(value)
        end
        local function set(value)
            if integer then value = math.floor(value + 0.5) end
            value = math.clamp(value, minV, maxV)
            current = value
            visual(value)
            changed(value)
        end
        visual(initial)
        local function updateFromX(x)
            if bar.AbsoluteSize.X <= 0 then return end
            local t = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
            set(minV + (maxV - minV) * t)
        end
        connect(slider.InputBegan, function(input)
            local kind = input.UserInputType
            if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
                state.drag = nil
                state.activeSlider = {input = input, kind = kind, update = updateFromX}
                updateFromX(input.Position.X)
            end
        end)
        return set
    end

    local function setEnabled(value)
        S.enabled = value
        if state.overlay then state.overlay.Visible = value end
        if state.setMasterSwitch then state.setMasterSwitch(value) end
        refresh()
    end

    local master = card(scrollESP, 0, 43)
    label(master, "Включить ESP", 12, 0, 240, 43, 14, C.text, true)
    state.setMasterSwitch = makeSwitch(master, 9, S.enabled, setEnabled)

    local function makeComponent(parent, name, y, settings)
        local row = card(parent, y, 67)
        label(row, name, 12, 1, 260, 30, 14, C.text, true)
        makeSwitch(row, 5, settings.enabled, function(value) settings.enabled = value; refresh() end)
        label(row, "Прозрачность", 12, 36, 110, 25, 12, C.muted)
        makeSlider(row, 36, settings.transparency, 0, 1, false,
            function(v) return tostring(math.floor(v * 100 + 0.5)) .. "%" end,
            function(v) settings.transparency = v end)
    end

    makeComponent(scrollESP, "Скелет", 50, S.skeleton)
    makeComponent(scrollESP, "Обводка головы", 124, S.head)
    makeComponent(scrollESP, "Направление взгляда", 198, S.direction)

    local function makeBind(parent, title, y, field)
        local row = card(parent, y, 42)
        label(row, title, 12, 0, 200, 42, 13, C.text, true)
        local button = make("TextButton", row, {
            Position = UDim2.fromOffset(220, 7), Size = UDim2.fromOffset(126, 28),
            Text = keyName(S[field]), TextSize = 12, TextColor3 = C.text,
            Font = Enum.Font.GothamMedium, BackgroundColor3 = C.panel,
            AutoButtonColor = true, BorderSizePixel = 0, ZIndex = 23
        })
        round(button, 6); border(button)
        state.bindButtons[field] = button
        connect(button.Activated, function()
            state.binding = (state.binding == field) and nil or field
            refreshBinds()
        end)
    end

    makeBind(scrollESP, "Клавиша меню", 272, "menuKey")
    makeBind(scrollESP, "Клавиша ESP", 320, "espKey")

    local aimCard = card(scrollCombo, 0, 300)
    label(aimCard, "SilentAIM (Camera)", 12, 1, 240, 30, 14, C.text, true)
    makeSwitch(aimCard, 5, S.silentaim.enabled, function(value)
        S.silentaim.enabled = value
        updateFovVisual()
        if not value then aiming = false; releaseDeadline = 0; preSnapCF = nil; aimOrigin = nil; restoreCameraAndMouse() end
    end)
    label(aimCard, "FOV (px)", 12, 38, 100, 25, 12, C.muted)
    makeSlider(aimCard, 38, S.silentaim.fov, 20, 600, true,
        function(v) return tostring(math.floor(v + 0.5)) end,
        function(v) S.silentaim.fov = v; if S.silentaim.enabled then updateFovVisual() end end)
    label(aimCard, "Кость", 12, 70, 100, 25, 12, C.muted)
    local boneOrder = {"Head","UpperTorso","HumanoidRootPart"}
    local boneIndex = 1
    for i, b in ipairs(boneOrder) do if b == S.silentaim.bone then boneIndex = i break end end
    local boneBtn = make("TextButton", aimCard, {
        Position = UDim2.fromOffset(120, 68), Size = UDim2.fromOffset(197, 26),
        Text = boneOrder[boneIndex], TextSize = 12, TextColor3 = C.text,
        Font = Enum.Font.GothamMedium, BackgroundColor3 = C.panel,
        AutoButtonColor = true, BorderSizePixel = 0, ZIndex = 23
    })
    round(boneBtn, 6); border(boneBtn)
    connect(boneBtn.Activated, function()
        boneIndex = boneIndex % #boneOrder + 1
        S.silentaim.bone = boneOrder[boneIndex]
        boneBtn.Text = S.silentaim.bone
    end)

    label(aimCard, "Жёсткость", 12, 102, 100, 25, 12, C.muted)
    makeSlider(aimCard, 102, S.silentaim.spreadCompensation, 0, 1, false,
        function(v) return tostring(math.floor(v * 100 + 0.5)) .. "%" end,
        function(v) S.silentaim.spreadCompensation = v end)

    label(aimCard, "Держать после клика", 12, 134, 180, 25, 12, C.muted)
    makeSlider(aimCard, 134, S.silentaim.holdOnReleaseMs, 0, 200, true,
        function(v) return tostring(math.floor(v + 0.5)) .. " мс" end,
        function(v) S.silentaim.holdOnReleaseMs = v end)

    label(aimCard, "Убрать отдачу", 12, 166, 180, 25, 12, C.muted)
    makeSwitch(aimCard, 167, S.silentaim.noRecoil, function(value) S.silentaim.noRecoil = value end)

    label(aimCard, "Упреждение (даль)", 12, 198, 180, 25, 12, C.muted)
    makeSlider(aimCard, 198, S.silentaim.lead, 0, 1, false,
        function(v) return tostring(math.floor(v * 100 + 0.5)) .. "%" end,
        function(v) S.silentaim.lead = v end)

    label(aimCard, "Прозрачность FOV", 12, 230, 130, 25, 12, C.muted)
    makeSlider(aimCard, 230, S.silentaim.transparency, 0, 1, false,
        function(v) return tostring(math.floor(v * 100 + 0.5)) .. "%" end,
        function(v) S.silentaim.transparency = v; if state.fovStroke then state.fovStroke.Transparency = v end end)
    label(aimCard, "Показывать круг FOV", 12, 262, 180, 25, 12, C.muted)
    makeSwitch(aimCard, 263, S.silentaim.showFov, function(value) S.silentaim.showFov = value; updateFovVisual() end)

    makeBind(scrollCombo, "Клавиша SilentAIM", 308, "aimKey")

    local function refreshTabs()
        tabESP.TextColor3 = state.activeTab == "ESP" and C.text or C.muted
        tabESP.BackgroundColor3 = state.activeTab == "ESP" and C.accent or C.card
        tabCombo.TextColor3 = state.activeTab == "Combo" and C.text or C.muted
        tabCombo.BackgroundColor3 = state.activeTab == "Combo" and C.accent or C.card
        scrollESP.Visible = state.activeTab == "ESP"
        scrollCombo.Visible = state.activeTab == "Combo"
    end
    local function setTab(name) state.activeTab = name; refreshTabs() end
    connect(tabESP.Activated, function() setTab("ESP") end)
    connect(tabCombo.Activated, function() setTab("Combo") end)
    refreshTabs()

    local function setMenuVisible(value)
        panel.Visible = value
        state.binding, state.activeSlider, state.drag = nil, nil, nil
        refreshBinds()
    end
    connect(close.Activated, function() setMenuVisible(false) end)

    local function fitPanel()
        local cam = workspace.CurrentCamera
        if not cam then return end
        local ok, vp = pcall(function() return cam.ViewportSize end)
        if ok and vp and vp.X > 0 and vp.Y > 0 then
            panelScale.Scale = math.clamp(math.min((vp.X - 16) / WIDTH, (vp.Y - 16) / HEIGHT), 0.3, 1)
        end
    end
    task.defer(fitPanel)
    connect(R.RenderStepped, fitPanel)

    connect(dragGrip.InputBegan, function(input)
        local kind = input.UserInputType
        if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
            state.activeSlider = nil
            state.drag = {input = input, kind = kind, start = Vector2.new(input.Position.X, input.Position.Y),
                center = panel.AbsolutePosition + panel.AbsoluteSize / 2}
        end
    end)

    local function matchesMovement(capture, input)
        if capture.kind == Enum.UserInputType.MouseButton1 then
            return input.UserInputType == Enum.UserInputType.MouseMovement
        end
        return input == capture.input
    end

    connect(U.InputChanged, function(input)
        if state.activeSlider and matchesMovement(state.activeSlider, input) then
            state.activeSlider.update(input.Position.X)
        elseif state.drag and matchesMovement(state.drag, input) then
            local delta = Vector2.new(input.Position.X, input.Position.Y) - state.drag.start
            local center = state.drag.center + delta
            local cam = workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
            local half = panel.AbsoluteSize / 2
            local x = vp.X >= 2 * half.X and math.clamp(center.X, half.X, vp.X - half.X) or vp.X / 2
            local y = vp.Y >= 2 * half.Y and math.clamp(center.Y, half.Y, vp.Y - half.Y) or vp.Y / 2
            panel.Position = UDim2.fromOffset(x, y)
        end
    end)

    connect(U.InputEnded, function(input)
        if state.activeSlider and (input == state.activeSlider.input or (state.activeSlider.kind == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1)) then
            state.activeSlider = nil
        end
        if state.drag and (input == state.drag.input or (state.drag.kind == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1)) then
            state.drag = nil
        end
    end)
end

-- input
connect(U.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 and S.silentaim.enabled and not silentBlocked then
        aimHold = true
        startAim()
    end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    local key = input.KeyCode
    if key == Enum.KeyCode.Unknown then return end
    if state.binding then
        if key == Enum.KeyCode.Escape then state.binding = nil; refreshBinds(); return end
        local other = state.binding == "menuKey" and "espKey" or state.binding == "espKey" and "aimKey" or "menuKey"
        if key == S[other] then
            local btn = state.bindButtons[state.binding]
            if btn and btn.Parent then btn.Text = "Клавиша занята"; btn.TextColor3 = C.danger end
            return
        end
        S[state.binding] = key
        state.binding = nil
        refreshBinds()
        return
    end
    if U:GetFocusedTextBox() then return end
    if key == S.menuKey then
        if state.panel then state.panel.Visible = not state.panel.Visible end
        state.binding, state.activeSlider, state.drag = nil, nil, nil
        refreshBinds()
    elseif key == S.espKey then
        S.enabled = not S.enabled
        if state.overlay then state.overlay.Visible = S.enabled end
        if state.setMasterSwitch then state.setMasterSwitch(S.enabled) end
        refresh()
    elseif key == S.aimKey then
        S.silentaim.enabled = not S.silentaim.enabled
        updateFovVisual()
    end
end)

connect(U.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        aimHold = false
        stopAim()
    end
end)

connect(R.RenderStepped, function()
    if not S.silentaim.enabled or silentBlocked then return end
    local cam = workspace.CurrentCamera
    if not cam then return end

    if aimHold then
        if mouseStateLocked then
            pcall(function()
                U.MouseBehavior = Enum.MouseBehavior.LockCenter
                U.MouseIconEnabled = false
            end)
        end
        preSnapCF = cam.CFrame
        local target = findBestTarget(preSnapCF)
        if target then
            aimPart = target
            aiming = true
            applyCamera(target)
        else
            aiming = false
            aimPart = nil
            restoreCameraAndMouse()
        end
    elseif aiming and releaseDeadline > 0 then
        if tick() >= releaseDeadline then
            releaseDeadline = 0
            aiming = false
            preSnapCF = nil
            aimOrigin = nil
            restoreCameraAndMouse()
        else
            if aimPart and aimPart.Parent then applyCamera(aimPart) end
        end
    end
end)

local function bindLastPass()
    if aimLastPassBound then return end
    aimLastPassBound = true
    pcall(function()
        R:BindToRenderStep(AIM_BIND_NAME, Enum.RenderPriority.Last.Value + 100, function()
            if silentBlocked then return end
            if not S.silentaim.enabled then return end
            if not aimHold then return end
            pcall(function()
                U.MouseBehavior = Enum.MouseBehavior.LockCenter
                U.MouseIconEnabled = false
            end)
            pcall(function() GS.MouseIconEnabled = false end)
            if not S.silentaim.noRecoil then return end
            if not aimPart or not aimPart.Parent then return end
            local cam = workspace.CurrentCamera
            if not cam then return end
            local ap = aimPoint(aimPart)
            if not ap then return end
            local origin = aimOrigin or cam.CFrame.Position
            cam.CFrame = CFrame.lookAt(origin, ap)
        end)
    end)
end

local function unbindLastPass()
    if not aimLastPassBound then return end
    aimLastPassBound = false
    pcall(function()
        R:UnbindFromRenderStep(AIM_BIND_NAME)
    end)
end

local _origStartAim = startAim
startAim = function()
    _origStartAim()
    if S.silentaim.noRecoil then bindLastPass() end
end

local _origStopAim = stopAim
stopAim = function()
    unbindLastPass()
    _origStopAim()
end

connect(R.RenderStepped, function()
    if not S.enabled then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    for _, data in pairs(marks) do
        for i, link in ipairs(data.links) do
            local p, q, line = link[1], link[2], data.lines[i]
            if S.skeleton.enabled and p and q and p.Parent and q.Parent then
                draw3D(cam, line,
                    p.CFrame:PointToWorldSpace(Vector3.new(0, p.Size.Y * link[3], 0)),
                    q.CFrame:PointToWorldSpace(Vector3.new(0, q.Size.Y * link[4], 0)))
            elseif line and line.Parent then
                line.Visible = false
            end
        end
        renderHead(cam, data)
    end
    updateFovVisual()
end)

local function resetTransient()
    aiming = false; aimHold = false; aimPart = nil; releaseDeadline = 0
    preSnapCF = nil
    aimOrigin = nil
    unbindLastPass()
    restoreCameraAndMouse()
    clear()
    table.clear(tracked)
    for _, x in ipairs(workspace:GetDescendants()) do
        if x:IsA("Humanoid") then tracked[x] = true end
    end
end

connect(workspace.DescendantAdded, track)
connect(workspace.DescendantRemoving, function(x)
    if x:IsA("Humanoid") then
        tracked[x] = nil
        local m = x.Parent
        if m and marks[m] then remove(m) end
    end
end)
for _, x in ipairs(workspace:GetDescendants()) do track(x) end

local function rebuild()
    resetTransient()
    if state.gui and state.gui.Parent then state.gui:Destroy() end
    for _, c in ipairs(connections) do c:Disconnect() end
    table.clear(connections)
    buildGui()
end

LP.CharacterAdded:Connect(function(char)
    task.wait(0.2)
    resetTransient()
    bindCharacter(char)
    if not state.gui or not state.gui.Parent then rebuild() end
end)
LP.CharacterRemoving:Connect(function() resetTransient() end)

PG.ChildRemoved:Connect(function(child)
    if child == state.gui then task.defer(rebuild) end
end)

workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    task.defer(function() updateFovVisual() end)
end)

buildGui()

task.spawn(function()
    while running do
        task.wait(1.5)
        if not state.gui or not state.gui.Parent or state.gui.Parent ~= PG then
            rebuild()
        else
            for h in pairs(tracked) do
                if not h or not h.Parent then tracked[h] = nil end
            end
        end
    end
end)

task.spawn(function()
    while running do
        task.wait(0.5)
        if S.enabled then refresh() end
    end
end)
