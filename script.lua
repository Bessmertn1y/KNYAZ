-- language: Luau, file: CHILE_PROJECT_Noclip_NoAutoWalk.lua, target: Roblox LocalScript (StarterPlayerScripts)
-- Меню — как в прошлом билде (без изменений логики).
-- ДОБАВЛЕНО: виджет активных функций в правом верхнем углу, с отступом 16 px от краёв.
-- Показывает строки только для включённых функций: ESP / Скелет / Голова / Взгляд / SilentAIM / NoClip / Полёт.
-- Логика ESP, SilentAIM, NoClip, Fly, блокировки предметов, ввода — НЕ ТРОНУТА.
-- ДОБАВЛЕНО: клиентский ключ-гейт — меню скрыто до ввода ключа CHILE-SAN-DIEGO-2025.

local P = game:GetService("Players")
local U = game:GetService("UserInputService")
local R = game:GetService("RunService")
local T = game:GetService("TweenService")
local LP = P.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")

local old = PG:FindFirstChild("CHILE PROJECT") or PG:FindFirstChild("SkeletonESP")
if old then
    local unload = old:FindFirstChild("Unload")
    if unload and unload:IsA("BindableEvent") then unload:Fire() end
    if old.Parent then old:Destroy() end
end

local S = {
    enabled = false,
    noclip = false,
    fly = false,
    flyKey = Enum.KeyCode.F,
    flySpeed = 60,
    noclipKey = Enum.KeyCode.F3,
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
        autoLead = true
    }
}

local saveSettings
do
    local json = game:GetService("HttpService")
    local path = "CHILE_Aurora_Duo_" .. tostring(LP.UserId) .. ".json"
    local available = type(readfile) == "function" and type(writefile) == "function"
    local limits = {flySpeed={10,150},fov={20,600},holdOnReleaseMs={0,200}}
    local function copy(src, dst)
        for k, default in pairs(dst) do
            local v = src[k]
            if typeof(default) == "table" then
                if type(v) == "table" then copy(v,default) end
            elseif typeof(default) == "EnumItem" then
                if type(v) == "string" then
                    local ok,key = pcall(function() return Enum.KeyCode[v] end)
                    if ok and typeof(key) == "EnumItem" and key ~= Enum.KeyCode.Unknown then dst[k]=key end
                end
            elseif type(default) == "boolean" and type(v) == "boolean" then
                dst[k]=v
            elseif type(default) == "number" and type(v) == "number" and v == v then
                local range=limits[k]
                dst[k]=range and math.clamp(math.floor(v+0.5),range[1],range[2]) or math.clamp(v,0,1)
            end
        end
    end
    local function pack(t)
        local result={}
        for k,v in pairs(t) do
            if typeof(v)=="EnumItem" then result[k]=v.Name
            elseif type(v)=="table" then result[k]=pack(v)
            else result[k]=v end
        end
        return result
    end
    if available then
        local ok,data=pcall(readfile,path)
        if ok then
            local valid,config=pcall(function() return json:JSONDecode(data) end)
            if valid and type(config)=="table" then copy(config,S)
            else warn("CHILE: повреждён файл настроек. Использованы стандартные значения.") end
        end
    else
        warn("CHILE: для сохранения настроек нужны readfile и writefile.")
    end
    local busy,dirty,reported=false,false,false
    saveSettings=function()
        if not available then return end
        dirty=true
        if busy then return end
        busy=true
        repeat
            dirty=false
            local ok=pcall(function() writefile(path,json:JSONEncode(pack(S))) end)
            if not ok and not reported then
                reported=true
                warn("CHILE: не удалось записать настройки.")
            end
        until not dirty
        busy=false
    end
end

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

-- noclip state
local noclipOriginal = {}
local noclipApplied = {}
local noclipChar = nil
local noclipCharDescConn = nil
local noclipChildConn = nil
local noclipRootPart = nil
local noclipRootOrig = nil

-- КЛЮЧ-ГЕЙТ
local UNLOCKED = false
local VALID_KEY = "CHILE-SAN-DIEGO-2027"
local keyGate = nil
local menuPanelRef = nil
local keyInput = nil
local keyButton = nil
local keyHint = nil
local keyErrorUntil = 0

-- кэши / тайминги
local frameCount = 0
local lastRefresh = 0
local lastBuildIndex = 0
local cachedIndex = {names = {}, ids = {}, displays = {}}
local lastModeCheck = 0
local cachedMode = "UNKNOWN"
local lastTargetSearch = 0
local lastFovUpdate = 0
local lastPingUpdate = 0
local cachedPing = 0.04
local cachedPlayerTeam = nil

local cachedVpSize = Vector2.new(1, 1)
local cachedFovRad = 1.0
local cachedHalfH = 1
local cachedFovPx = 33
local cachedTargetTan = 0.1
local cachedTargetAngle = 0.1
local fovParamsDirty = true

local lastAimPoint = nil
local lastAimGoal = nil

local blockedToolCache = {}

local state = {
    gui = nil, overlay = nil, fovFrame = nil, fovStroke = nil,
    panel = nil, panelScale = nil, scrollESP = nil, scrollCombo = nil,
    tabESP = nil, tabCombo = nil, bindButtons = {}, setMasterSwitch = nil,
    activeSlider = nil, drag = nil, binding = nil, activeTab = "ESP",
    noclipSwitch = nil,
    activeHUD = nil, activeRows = {}, lastActiveSig = ""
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

local function markFovDirty()
    fovParamsDirty = true
end

local function updateFovCache()
    if not fovParamsDirty then return end
    fovParamsDirty = false
    local cam = workspace.CurrentCamera
    if not cam then return end
    cachedVpSize = cam.ViewportSize
    cachedFovRad = math.rad(cam.FieldOfView)
    local tanHalfV = math.tan(cachedFovRad * 0.5)
    cachedHalfH = math.max(cachedVpSize.Y, 1) * 0.5
    cachedFovPx = S.silentaim.fov
    cachedTargetTan = (cachedFovPx / cachedHalfH) * tanHalfV
    cachedTargetAngle = math.atan(cachedTargetTan)
end

local function buildIndex(force)
    local now = tick()
    if not force and now - lastBuildIndex < 1.0 then return cachedIndex end
    lastBuildIndex = now
    local index = {names = {}, ids = {}, displays = {}}
    for _, p in ipairs(P:GetPlayers()) do
        index.names[string.lower(p.Name)] = p
        index.ids[tostring(p.UserId)] = p
        local n = string.lower(p.DisplayName)
        if index.displays[n] == nil then index.displays[n] = p else index.displays[n] = false end
    end
    cachedIndex = index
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
        local attrs = node:GetAttributes()
        if next(attrs) then
            for k, v in pairs(attrs) do
                if ownerField(k) then
                    player = resolve(v, index)
                    if player then return player end
                end
            end
        end
        node = node.Parent
    end
    player = resolve(h.DisplayName, index)
    if player then return player end
    for _, x in ipairs(m:GetDescendants()) do
        if ownerField(x.Name) then
            local cls = x.ClassName
            if cls == "ObjectValue" or cls == "StringValue" or cls == "IntValue" or cls == "NumberValue" then
                player = resolve(x.Value, index)
                if player then return player end
            elseif cls == "TextLabel" and x:FindFirstAncestorOfClass("BillboardGui") then
                player = resolve(x.Text, index)
                if player then return player end
            end
        end
    end
end

local function visible(x)
    while x do
        local cls = x.ClassName
        if cls == "Frame" or cls == "TextLabel" or cls == "TextButton" or cls == "ImageLabel" or cls == "ImageButton" then
            if not x.Visible then return false end
        elseif cls == "ScreenGui" then
            if not x.Enabled then return false end
        end
        x = x.Parent
    end
    return true
end

local function getMode()
    local now = tick()
    if now - lastModeCheck < 1.0 then return cachedMode end
    lastModeCheck = now
    local ffa, tdm = false, false
    for _, layer in ipairs(PG:GetChildren()) do
        if layer ~= state.gui then
            for _, x in ipairs(layer:GetDescendants()) do
                local cls = x.ClassName
                if cls == "TextLabel" or cls == "TextButton" then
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
    cachedMode = tdm and "TDM" or (ffa and "FFA" or "UNKNOWN")
    return cachedMode
end

local function getColor(p, mode)
    if mode == "FFA" or not p then return WHITE end
    if p.Neutral and mode ~= "TDM" then return WHITE end
    if p.Team then
        local name = string.upper(p.Team.Name)
        if name == "ALPHA" then return BLUE end
        if name == "BRAVO" then return RED end
    end
    local tc = p.TeamColor
    if tc.Name == "Bright blue" then return BLUE
    elseif tc.Name == "Bright red" then return RED end
    return WHITE
end

local function isAlly(owner)
    if not S.silentaim.ignoreTeam or not owner then return false end
    if not cachedPlayerTeam then cachedPlayerTeam = LP.Team end
    if not cachedPlayerTeam then return false end
    return owner.Team == cachedPlayerTeam
end

local function newLine(color, z)
    local ov = state.overlay
    if not ov or not ov.Parent then return nil end
    return make("Frame", ov, {
        BackgroundColor3 = color, BackgroundTransparency = 0.3,
        BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
        ZIndex = z or 1, Visible = false, Active = false
    })
end

local function draw2D(line, a, b, transparency)
    if not line or not line.Parent then return end
    if transparency >= 1 then
        if line.Visible then line.Visible = false end
        return
    end
    local d = b - a
    local mid = (a + b) * 0.5
    line.Position = UDim2.fromOffset(mid.X, mid.Y)
    line.Size = UDim2.fromOffset(math.max(d.Magnitude, 1), 1)
    line.Rotation = math.deg(math.atan2(d.Y, d.X))
    line.BackgroundTransparency = transparency
    if not line.Visible then line.Visible = true end
end

local function draw3D(cam, line, p, q)
    if not line or not line.Parent then return end
    local a, av = cam:WorldToViewportPoint(p)
    local b, bv = cam:WorldToViewportPoint(q)
    if a.Z > 0 and b.Z > 0 and (av or bv) then
        draw2D(line, Vector2.new(a.X, a.Y), Vector2.new(b.X, b.Y), S.skeleton.transparency)
    elseif line.Visible then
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
    if torso and torso:IsA("BasePart") then return torso, torso.Size.Y * 0.5 + 0.5 end
end

local function getLinks(m)
    local links = {}
    local function add(a, b, ay, by)
        local p = m:FindFirstChild(a)
        local q = m:FindFirstChild(b)
        if p and q and p:IsA("BasePart") and q:IsA("BasePart") then
            links[#links + 1] = {p, q, ay or 0, by or 0}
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
            if x:IsA("Motor6D") and x.Part0 and x.Part1 then links[#links + 1] = {x.Part0, x.Part1, 0, 0} end
        end
    end
    return links
end

local function remove(m)
    local data = marks[m]
    if not data then return end
    local lines = data.lines
    for i = 1, #lines do
        local l = lines[i]
        if l and l.Parent then l:Destroy() end
    end
    local circle = data.circle
    for i = 1, #circle do
        local l = circle[i]
        if l and l.Parent then l:Destroy() end
    end
    if data.direction and data.direction.Parent then data.direction:Destroy() end
    marks[m] = nil
end

local function clear()
    for m in pairs(marks) do remove(m) end
    table.clear(marks)
end

local function refresh()
    if not S.enabled then clear() return end
    local g = state.gui
    if not g or not g.Parent then return end
    local wanted, index, mode = {}, buildIndex(false), getMode()
    local cam = workspace.CurrentCamera
    for h in pairs(tracked) do
        if not h or not h.Parent then
            tracked[h] = nil
        else
            local m = h.Parent
            if m and m:IsA("Model") and h.Health > 0 and m ~= LP.Character and m:IsDescendantOf(workspace)
                and (not cam or not m:IsDescendantOf(cam)) then
                local owner = findOwner(m, h, index)
                if owner ~= LP then
                    wanted[m] = true
                    local color = getColor(owner, mode)
                    local data = marks[m]
                    if not data then
                        data = {links = {}, lines = {}, circle = {}, direction = newLine(GREEN, 4)}
                        marks[m] = data
                    end
                    if S.skeleton.enabled then
                        data.links = getLinks(m)
                    else
                        data.links = {}
                    end
                    if S.head.enabled or S.direction.enabled then
                        data.head, data.offset = findHead(m)
                    else
                        data.head, data.offset = nil, nil
                    end
                    while #data.lines < #data.links do data.lines[#data.lines + 1] = newLine(color, 1) end
                    while #data.lines > #data.links do
                        local l = table.remove(data.lines)
                        if l then l:Destroy() end
                    end
                    local count = S.head.enabled and 12 or 0
                    while #data.circle < count do data.circle[#data.circle + 1] = newLine(WHITE, 3) end
                    while #data.circle > count do
                        local l = table.remove(data.circle)
                        if l then l:Destroy() end
                    end
                    for i = 1, #data.lines do
                        local line = data.lines[i]
                        if line and line.Parent then line.BackgroundColor3 = color end
                    end
                    if data.direction and data.direction.Parent then
                        if not S.direction.enabled and data.direction.Visible then data.direction.Visible = false end
                    end
                end
            end
        end
    end
    for m in pairs(marks) do if not wanted[m] then remove(m) end end
end

local function hideHead(data)
    local circle = data.circle
    for i = 1, #circle do
        local l = circle[i]
        if l and l.Parent and l.Visible then l.Visible = false end
    end
    if data.direction and data.direction.Parent and data.direction.Visible then
        data.direction.Visible = false
    end
end

local function renderHead(cam, data)
    local head = data.head
    if (not S.head.enabled and not S.direction.enabled) or not head or not head.Parent then
        hideHead(data); return
    end
    local pos = head.CFrame:PointToWorldSpace(Vector3.new(0, data.offset or 0, 0))
    local center, onScreen = cam:WorldToViewportPoint(pos)
    if not onScreen or center.Z <= 0 then hideHead(data) return end
    local size
    if (data.offset or 0) > 0 then size = 0.5
    else
        local hx, hy = head.Size.X, head.Size.Y
        size = (hx > hy and hx or hy) * 0.5
    end
    local edge = cam:WorldToViewportPoint(pos + cam.CFrame.RightVector * size)
    local radius = math.clamp(math.abs(edge.X - center.X), 2.5, 80)
    local cx, cy = center.X, center.Y
    local c = Vector2.new(cx, cy)
    if S.head.enabled then
        local step = math.pi * 2 / 12
        local circle = data.circle
        for i = 1, #circle do
            local line = circle[i]
            local a = (i - 1) * step
            local b = i * step
            draw2D(line, c + Vector2.new(math.cos(a), math.sin(a)) * radius, c + Vector2.new(math.cos(b), math.sin(b)) * radius, S.head.transparency)
        end
    else
        for i = 1, #data.circle do
            local l = data.circle[i]
            if l and l.Parent and l.Visible then l.Visible = false end
        end
    end
    if not S.direction.enabled or S.direction.transparency >= 1 then
        if data.direction and data.direction.Parent and data.direction.Visible then data.direction.Visible = false end
        return
    end
    local target = cam:WorldToViewportPoint(pos + head.CFrame.LookVector * 4)
    local dx, dy = target.X - cx, target.Y - cy
    local d = Vector2.new(dx, dy)
    local dir = data.direction
    if target.Z > 0 and d.Magnitude > 0.5 then
        draw2D(dir, c, c + d.Unit * math.clamp(d.Magnitude, radius + 4, radius + 80), S.direction.transparency)
    elseif dir and dir.Parent then
        dir.Position = UDim2.fromOffset(cx, cy)
        dir.Size = UDim2.fromOffset(2, 2)
        dir.Rotation = 0
        dir.BackgroundTransparency = S.direction.transparency
        if not dir.Visible then dir.Visible = true end
    end
end

-- ══════════════════════════════════════════════════════════════════════════
--  NOCLIP (не тронут)
-- ══════════════════════════════════════════════════════════════════════════
local function applyNoclipToPart(part)
    if not part or not part:IsA("BasePart") then return end
    if noclipOriginal[part] == nil then
        noclipOriginal[part] = part.CanCollide
    end
    if part.CanCollide then
        part.CanCollide = false
        noclipApplied[part] = true
    end
end

local function applyNoclipToCharacter(char)
    if not char then return end
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("BasePart") then
            applyNoclipToPart(d)
        end
    end
end

local function restoreNoclip()
    for part in pairs(noclipApplied) do
        if part and part.Parent then
            local orig = noclipOriginal[part]
            part.CanCollide = orig ~= nil and orig or true
        end
    end
    if noclipRootPart and noclipRootPart.Parent and noclipRootOrig then
        pcall(function()
            noclipRootPart.Anchored = noclipRootOrig.Anchored
        end)
    end
    table.clear(noclipApplied)
    table.clear(noclipOriginal)
    noclipRootPart = nil
    noclipRootOrig = nil
end

local function setNoclip(value)
    S.noclip = value
    if state.noclipSwitch then state.noclipSwitch(value) end
    if value then
        local char = LP.Character
        if char then applyNoclipToCharacter(char) end
        if noclipChar then
            if noclipCharDescConn then noclipCharDescConn:Disconnect() end
            if noclipChildConn then noclipChildConn:Disconnect() end
            noclipCharDescConn = noclipChar.DescendantAdded:Connect(function(d)
                if S.noclip and d:IsA("BasePart") then applyNoclipToPart(d) end
            end)
            noclipChildConn = noclipChar.ChildAdded:Connect(function(c)
                if S.noclip and c:IsA("BasePart") then applyNoclipToPart(c) end
            end)
        end
    else
        restoreNoclip()
    end
end

local function toggleNoclip()
    setNoclip(not S.noclip)
end

local function bindNoclipCharacter(char)
    if noclipCharDescConn then noclipCharDescConn:Disconnect(); noclipCharDescConn = nil end
    if noclipChildConn then noclipChildConn:Disconnect(); noclipChildConn = nil end
    noclipChar = char
    if not char then return end
    noclipCharDescConn = char.DescendantAdded:Connect(function(d)
        if S.noclip and d:IsA("BasePart") then applyNoclipToPart(d) end
    end)
    noclipChildConn = char.ChildAdded:Connect(function(c)
        if S.noclip and c:IsA("BasePart") then applyNoclipToPart(c) end
    end)
    if S.noclip then
        task.defer(function() applyNoclipToCharacter(char) end)
    end
end

-- BLOCK ITEMS (не тронут)
local BLOCK_PATTERNS = {
    "m67", "frag", "grenade", "mk2", "m26", "rgd", "f1", "he grenade",
    "hegrenade", "smoke", "flashbang", "molotov", "incendiary", "impact",
    "semtex", "cluster", "thermite",
    "повязка", "жгут", "аптечка", "аптечк", "бинт", "медиц", "медпакет",
    "bandage", "tourniquet", "medkit", "med kit", "first aid", "firstaid",
    "heal", "health", "painkiller", "medicine"
}

local function isBlockedTool(tool)
    if not tool or not tool:IsA("Tool") then return false end
    local cached = blockedToolCache[tool]
    if cached ~= nil then return cached end
    local name = string.lower(tool.Name)
    local result = false
    for _, pattern in ipairs(BLOCK_PATTERNS) do
        if string.find(name, pattern, 1, true) then result = true break end
    end
    if not result then
        for _, attr in ipairs({"ToolType", "Type", "Class", "Category", "Kind", "ItemType"}) do
            local v = tool:GetAttribute(attr)
            if type(v) == "string" then
                local lv = string.lower(v)
                for _, pattern in ipairs(BLOCK_PATTERNS) do
                    if string.find(lv, pattern, 1, true) then result = true break end
                end
                if result then break end
            end
        end
    end
    if not result then
        local tip = tool:FindFirstChild("ToolTip")
        if tip and tip:IsA("StringValue") and type(tip.Value) == "string" then
            local lv = string.lower(tip.Value)
            for _, pattern in ipairs(BLOCK_PATTERNS) do
                if string.find(lv, pattern, 1, true) then result = true break end
            end
        end
    end
    blockedToolCache[tool] = result
    return result
end

local function checkBlocked()
    local char = LP.Character
    local blocked = false
    if char then
        local children = char:GetChildren()
        for i = 1, #children do
            local child = children[i]
            if child:IsA("Tool") and isBlockedTool(child) then blocked = true break end
        end
        if not blocked then
            local desc = char:GetDescendants()
            for i = 1, #desc do
                local d = desc[i]
                if d:IsA("Tool") and isBlockedTool(d) then blocked = true break end
            end
        end
    end
    if blocked ~= silentBlocked then silentBlocked = blocked end
    if blocked then
        aiming = false; aimHold = false; aimPart = nil; releaseDeadline = 0
    end
end

local toolConnections = {}
local charConnections = {}
local function bindCharacter(char)
    for _, c in ipairs(charConnections) do c:Disconnect() end
    table.clear(charConnections)
    if not char then return end
    charConnections[#charConnections + 1] = char.ChildAdded:Connect(function(child)
        if child:IsA("Tool") then
            blockedToolCache[child] = nil
            checkBlocked()
            local c1 = child.Activated:Connect(function()
                if isBlockedTool(child) then
                    silentBlocked = true
                    aiming = false; aimHold = false; aimPart = nil; releaseDeadline = 0
                end
            end)
            local c2 = child.Equipped:Connect(function() task.defer(checkBlocked) end)
            local c3 = child.Unequipped:Connect(function() task.defer(checkBlocked) end)
            toolConnections[#toolConnections + 1] = c1
            toolConnections[#toolConnections + 1] = c2
            toolConnections[#toolConnections + 1] = c3
        end
    end)
    charConnections[#charConnections + 1] = char.ChildRemoved:Connect(function(child)
        if child:IsA("Tool") then
            blockedToolCache[child] = nil
            task.defer(checkBlocked)
        end
    end)
    checkBlocked()
    bindNoclipCharacter(char)
end

LP.CharacterAdded:Connect(function(char) task.wait(0.2); bindCharacter(char) end)
if LP.Character then bindCharacter(LP.Character) end

task.spawn(function()
    while running do
        task.wait(0.25)
        checkBlocked()
    end
end)

-- SILENT AIM CORE (не тронут)
local function getAimPart(m)
    if not m or not m:IsA("Model") then return nil end
    local head = m:FindFirstChild("Head")
    if head and head:IsA("BasePart") then return head end
    for _, alt in ipairs({"UpperTorso","HumanoidRootPart","Torso"}) do
        local p = m:FindFirstChild(alt)
        if p and p:IsA("BasePart") then return p end
    end
    return nil
end

local function inFov(part, refCF)
    if not part or not part.Parent then return false end
    local cam = workspace.CurrentCamera
    if not cam then return false end
    updateFovCache()
    refCF = refCF or preSnapCF or cam.CFrame
    local toTarget = part.Position - refCF.Position
    if toTarget.Magnitude < 0.1 then return true end
    local dir = toTarget.Unit
    local dot = math.clamp(dir:Dot(refCF.LookVector), -1, 1)
    local angle = math.acos(dot)
    return angle <= cachedTargetAngle
end

local function findBestTarget()
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    updateFovCache()
    local vp = cachedVpSize
    local cx, cy = vp.X * 0.5, vp.Y * 0.5
    local center = Vector2.new(cx, cy)
    local fov = cachedFovPx
    local index = buildIndex(false)
    local ref = preSnapCF or cam.CFrame
    local best, bestDist = nil, math.huge
    for h in pairs(tracked) do
        if h and h.Parent then
            local m = h.Parent
            if m and m:IsA("Model") and h.Health > 0 and m ~= LP.Character and m:IsDescendantOf(workspace) then
                local owner = findOwner(m, h, index)
                if owner ~= LP and not isAlly(owner) then
                    local part = getAimPart(m)
                    if part and inFov(part, ref) then
                        local sp, onScreen = cam:WorldToViewportPoint(part.Position)
                        if onScreen and sp.Z > 0 then
                            local dx, dy = sp.X - cx, sp.Y - cy
                            local dist = math.sqrt(dx * dx + dy * dy)
                            if dist <= fov and dist < bestDist then bestDist = dist; best = part end
                        end
                    end
                end
            end
        end
    end
    return best, bestDist
end

local function aimPoint(target)
    if not target or not target.Parent then return nil end
    if not S.silentaim.autoLead then return target.Position end
    local vel = target.AssemblyLinearVelocity
    if not vel or vel.Magnitude < 0.5 then return target.Position end
    local now = tick()
    if now - lastPingUpdate > 1.0 then
        lastPingUpdate = now
        local ok, p = pcall(function() return LP:GetNetworkPing() end)
        if ok and type(p) == "number" and p > 0 then cachedPing = p end
    end
    local leadTime = (1 / 60) + math.clamp(cachedPing, 0.0, 0.25)
    return target.Position + vel * leadTime
end

local frameOrigin = nil

local function applyCamera(target)
    if silentBlocked then return end
    if not target or not target.Parent then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    if not frameOrigin then frameOrigin = cam.CFrame.Position end
    local ap = aimPoint(target)
    if not ap then return end
    local goal = CFrame.lookAt(frameOrigin, ap)
    lastAimPoint = ap
    lastAimGoal = goal
    local t = math.clamp(S.silentaim.spreadCompensation, 0, 1)
    if t >= 0.999 then
        cam.CFrame = goal
    elseif t > 0 then
        cam.CFrame = cam.CFrame:Lerp(goal, t)
    end
end

local function clearAimHold()
    aiming, aimHold, aimPart, releaseDeadline = false, false, nil, 0
    frameOrigin, preSnapCF, lastAimPoint, lastAimGoal = nil, nil, nil, nil
end

local function startAim()
    if silentBlocked then return end
    if not S.silentaim.enabled then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    preSnapCF = cam.CFrame
    local target = findBestTarget()
    if not target then return end
    aimPart = target
    aiming = true
    frameOrigin = nil
    applyCamera(target)
end

local function stopAim()
    if not aimHold then return end
    aimHold = false
    frameOrigin, preSnapCF = nil, nil
    local ms = S.silentaim.holdOnReleaseMs
    if ms > 0 and aiming and aimPart and aimPart.Parent and S.silentaim.enabled and not silentBlocked then
        releaseDeadline = tick() + ms / 1000
    else
        clearAimHold()
    end
end

local function updateFovVisual()
    local ff = state.fovFrame
    if not ff or not ff.Parent then return end
    if S.silentaim.showFov and S.silentaim.enabled and not silentBlocked then
        if not ff.Visible then ff.Visible = true end
        ff.Size = UDim2.fromOffset(S.silentaim.fov * 2, S.silentaim.fov * 2)
        if state.fovStroke then state.fovStroke.Transparency = S.silentaim.transparency end
    elseif ff.Visible then
        ff.Visible = false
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

-- ══════════════════════════════════════════════════════════════════════════
--  ВИДЖЕТ АКТИВНЫХ ФУНКЦИЙ (новое)
-- ══════════════════════════════════════════════════════════════════════════
local function buildActiveHUD()
    local hud = make("Frame", state.gui, {
        Name = "ActiveHUD",
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -16, 0, 16),
        Size = UDim2.fromOffset(150, 30),
        BackgroundColor3 = Color3.fromRGB(16,20,33), BackgroundTransparency = 0.08,
        ZIndex = 40,
        Visible = false,
    })
    make("UICorner",hud,{CornerRadius=UDim.new(0,11)})
    local rim=make("UIStroke",hud,{Thickness=1,Transparency=0.22,Color=Color3.new(1,1,1)})
    local key=ColorSequenceKeypoint.new
    local gradient=make("UIGradient",rim,{Rotation=28,Color=ColorSequence.new({
        key(0,Color3.fromRGB(91,248,227)),key(0.38,Color3.fromRGB(111,145,245)),
        key(0.65,Color3.fromRGB(183,139,255)),key(1,Color3.fromRGB(91,248,227))
    })})
    local sheen=T:Create(gradient,TweenInfo.new(4.2,Enum.EasingStyle.Sine,Enum.EasingDirection.InOut,-1,true),
        {Offset=Vector2.new(0.32,0)})
    gradient.Offset=Vector2.new(-0.32,0)
    connect(hud:GetPropertyChangedSignal("Visible"),function()
        if hud.Visible then sheen:Play() else sheen:Pause() end
    end)
    connect(hud.Destroying,function() sheen:Cancel() end)
    state.activeHUD = hud
    state.activeRows = {}
    return hud
end

local function rebuildActiveHUD()
    local hud = state.activeHUD
    if not hud or not hud.Parent then return end
    for _, row in ipairs(state.activeRows) do
        if row and row.Parent then row:Destroy() end
    end
    table.clear(state.activeRows)

    local entries = {}
    if S.enabled then
        table.insert(entries, {"ESP", Color3.fromRGB(91, 248, 227)})
        if S.skeleton.enabled then table.insert(entries, {"Скелет", Color3.fromRGB(117, 217, 240)}) end
        if S.head.enabled then table.insert(entries, {"Голова", Color3.fromRGB(117, 217, 240)}) end
        if S.direction.enabled then table.insert(entries, {"Взгляд", Color3.fromRGB(117, 217, 240)}) end
    end
    if S.silentaim.enabled then
        table.insert(entries, {"SilentAIM", Color3.fromRGB(183, 139, 255)})
    end
    if S.noclip then
        table.insert(entries, {"NoClip", Color3.fromRGB(248, 162, 218)})
    end

    if S.fly then table.insert(entries, {"Полёт", Color3.fromRGB(100, 245, 191)}) end
    local rowH = 26
    local gap = 4
    local total = #entries
    if total == 0 then
        hud.Visible = false
        hud.Size = UDim2.fromOffset(150, 30)
        return
    end
    hud.Visible = true
    hud.Size = UDim2.fromOffset(150, total * rowH + (total - 1) * gap)

    for i, entry in ipairs(entries) do
        local text, color = entry[1], entry[2]
        local y = (i - 1) * (rowH + gap)
        local row=make("Frame",hud,{
            Position=UDim2.fromOffset(0,y),Size=UDim2.fromOffset(150,rowH),
            BackgroundTransparency=1,BorderSizePixel=0,ZIndex=41
        })
        if i>1 then
            make("Frame",row,{Position=UDim2.fromOffset(12,-2),Size=UDim2.fromOffset(126,1),
                BorderSizePixel=0,BackgroundColor3=Color3.fromRGB(55,66,88),BackgroundTransparency=0.46,ZIndex=42})
        end
        local nested=i>1 and text~="SilentAIM" and text~="NoClip" and text~="Полёт"
        local x=nested and 26 or 12
        make("TextLabel",row,{BackgroundTransparency=1,Text=text,
            Position=UDim2.fromOffset(x,0),Size=UDim2.fromOffset(120-x,rowH),
            Font=nested and Enum.Font.GothamMedium or Enum.Font.GothamBold,
            TextSize=12,TextColor3=nested and Color3.fromRGB(201,215,239) or Color3.fromRGB(245,249,255),
            TextXAlignment=Enum.TextXAlignment.Left,ZIndex=42})
        if nested then
            local tick=make("Frame",row,{Position=UDim2.fromOffset(12,12),Size=UDim2.fromOffset(7,2),
                BackgroundColor3=color,BackgroundTransparency=0.35,BorderSizePixel=0,ZIndex=42})
            make("UICorner",tick,{CornerRadius=UDim.new(1,0)})
        end
        for _,d in ipairs({14,7}) do
            local light=make("Frame",row,{AnchorPoint=Vector2.new(0.5,0.5),
                Position=UDim2.fromOffset(134,13),Size=UDim2.fromOffset(d,d),
                BackgroundColor3=color,BackgroundTransparency=d==14 and 0.85 or 0,
                BorderSizePixel=0,ZIndex=d==14 and 42 or 43})
            make("UICorner",light,{CornerRadius=UDim.new(1,0)})
        end
        state.activeRows[#state.activeRows+1]=row
    end
end

local function updateActiveHUD()
    local entries = {}
    if S.enabled then
        table.insert(entries, "ESP")
        if S.skeleton.enabled then table.insert(entries, "Скелет") end
        if S.head.enabled then table.insert(entries, "Голова") end
        if S.direction.enabled then table.insert(entries, "Взгляд") end
    end
    if S.silentaim.enabled then table.insert(entries, "SilentAIM") end
    if S.noclip then table.insert(entries, "NoClip") end
    if S.fly then table.insert(entries, "Полёт") end
    local sig = table.concat(entries, ",")
    if sig ~= state.lastActiveSig then
        state.lastActiveSig = sig
        rebuildActiveHUD()
    end
end

-- ══════════════════════════════════════════════════════════════════════════
--  МЕНЮ (без изменений)
-- ══════════════════════════════════════════════════════════════════════════
local C = {
    panel     = Color3.fromRGB(17, 21, 32),
    panel_top = Color3.fromRGB(23, 30, 43),
    card      = Color3.fromRGB(27, 33, 48),
    card_top  = Color3.fromRGB(30, 39, 54),
    border    = Color3.fromRGB(63, 79, 104),
    text      = Color3.fromRGB(240, 245, 255),
    muted     = Color3.fromRGB(162, 178, 201),
    off       = Color3.fromRGB(49, 61, 79),
    accent    = Color3.fromRGB(108, 234, 222),
    accent2   = Color3.fromRGB(66, 207, 234),
    danger    = Color3.fromRGB(255, 113, 113),
    cyan      = Color3.fromRGB(0, 220, 220),
    bind_bg   = Color3.fromRGB(17, 24, 37),
    bind_bg_h = Color3.fromRGB(38, 55, 78),
    bind_bd   = Color3.fromRGB(82, 105, 137),
    esp_acc   = Color3.fromRGB(67, 200, 231),
    aim_acc   = Color3.fromRGB(102, 145, 246),
    nc_acc    = Color3.fromRGB(166, 141, 234),
    bind_acc  = Color3.fromRGB(107, 134, 168),
    creator   = Color3.fromRGB(141, 160, 186),
}
local WIDTH, HEIGHT = 680, 646
local function keyTaken(field,key)
    for _,other in ipairs({"menuKey","espKey","aimKey","noclipKey","flyKey"}) do
        if other~=field and S[other]==key then return true end
    end
    if field=="flyKey" then
        local k=Enum.KeyCode
        return key==k.W or key==k.A or key==k.S or key==k.D or key==k.Space or key==k.LeftControl
    end
    return false
end
if keyTaken("flyKey",S.flyKey) then
    for _,k in ipairs({Enum.KeyCode.F,Enum.KeyCode.G,Enum.KeyCode.H,Enum.KeyCode.J,Enum.KeyCode.K}) do
        if not keyTaken("flyKey",k) then S.flyKey=k break end
    end
end

local function setFlight(value)
    S.fly=value
    if state.flySwitch then state.flySwitch(value) end
    updateActiveHUD()
end

local function attachFlight(gui)
    local root,attachment,motor
    local function release()
        if motor then motor:Destroy() end
        if attachment then attachment:Destroy() end
        root,attachment,motor=nil,nil,nil
    end
    local function step()
        if not S.fly or not gui.Parent then
            if root then release() end
            return
        end
        local char=LP.Character
        local hum=char and char:FindFirstChildOfClass("Humanoid")
        local part=char and char:FindFirstChild("HumanoidRootPart")
        local cam=workspace.CurrentCamera
        if not part or not hum or hum.Health<=0 or hum.Sit or part.Anchored or not cam then
            release()
            return
        end
        if root~=part or not motor or motor.Parent~=part or attachment.Parent~=part then
            release()
            root=part
            attachment=make("Attachment",root,{Name="AuroraFlightAnchor"})
            motor=make("LinearVelocity",root,{
                Name="AuroraFlight",Attachment0=attachment,RelativeTo=Enum.ActuatorRelativeTo.World,
                VelocityConstraintMode=Enum.VelocityConstraintMode.Vector,
                MaxForce=math.max(10000,root.AssemblyMass*(workspace.Gravity+500)),
                VectorVelocity=Vector3.zero
            })
        end
        if state.binding or U:GetFocusedTextBox() then motor.VectorVelocity=Vector3.zero return end
        local k=Enum.KeyCode
        local function axis(positive,negative)
            return (U:IsKeyDown(positive) and 1 or 0)-(U:IsKeyDown(negative) and 1 or 0)
        end
        local right=cam.CFrame.RightVector
        right=Vector3.new(right.X,0,right.Z)
        if right.Magnitude<0.001 then right=Vector3.xAxis else right=right.Unit end
        local forward=Vector3.new(right.Z,0,-right.X)
        local move=forward*axis(k.W,k.S)+right*axis(k.D,k.A)
        if move.Magnitude>1 then move=move.Unit end
        motor.VectorVelocity=move*S.flySpeed+Vector3.new(0,axis(k.Space,k.LeftControl)*S.flySpeed*0.75,0)
    end
    local tickConnection=connect(R.PreSimulation,step)
    gui.Destroying:Connect(function()
        tickConnection:Disconnect()
        release()
    end)
end

-- ══════════════════════════════════════════════════════════════════════════
--  КЛЮЧ-ГЕЙТ (новое): панель активации до ввода VALID_KEY
-- ══════════════════════════════════════════════════════════════════════════
local function buildKeyGate(gui)
    local gate = make("Frame", gui, {
        Name = "KeyGate",
        Size = UDim2.fromOffset(360, 190),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = C.panel,
        BorderSizePixel = 0, ZIndex = 200, Active = true, Visible = true,
    })
    make("UICorner", gate, { CornerRadius = UDim.new(0, 14) })
    make("UIStroke", gate, { Color = C.border, Thickness = 1, Transparency = 0.25 })
    make("UIGradient", gate, {
        Rotation = 90,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, C.panel_top),
            ColorSequenceKeypoint.new(1, C.panel),
        }),
    })
    -- тень внутри gate
    make("ImageLabel", gate, {
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.fromOffset(420, 250), BackgroundTransparency = 1,
        Image = "rbxassetid://6014261993", ImageColor3 = Color3.new(0, 0, 0),
        ImageTransparency = 0.45, ScaleType = Enum.ScaleType.Slice,
        SliceCenter = Rect.new(49, 49, 450, 450), ZIndex = 0,
    })

    make("TextLabel", gate, {
        BackgroundTransparency = 1, Text = "АКТИВАЦИЯ",
        Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 22),
        Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 201,
    })
    make("TextLabel", gate, {
        BackgroundTransparency = 1, Text = "Введите ключ доступа, чтобы открыть меню",
        Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 16),
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.muted,
        TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 201,
    })

    local input = make("TextBox", gate, {
        Name = "KeyInput",
        Position = UDim2.fromOffset(30, 72), Size = UDim2.fromOffset(300, 36),
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Font = Enum.Font.Code, TextSize = 13, TextColor3 = C.text,
        PlaceholderText = "CHILE-…", PlaceholderColor3 = C.muted,
        Text = "", ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 201,
    })
    make("UICorner", input, { CornerRadius = UDim.new(0, 8) })
    make("UIStroke", input, { Color = C.bind_bd, Thickness = 1, Transparency = 0.3 })
    keyInput = input

    local button = make("TextButton", gate, {
        Name = "KeyActivate",
        Position = UDim2.fromOffset(30, 118), Size = UDim2.fromOffset(300, 34),
        BackgroundColor3 = C.accent, BorderSizePixel = 0, AutoButtonColor = false,
        Text = "Активировать", Font = Enum.Font.GothamBold, TextSize = 13,
        TextColor3 = Color3.fromRGB(12, 18, 28), ZIndex = 202,
    })
    make("UICorner", button, { CornerRadius = UDim.new(0, 8) })
    keyButton = button

    local hint = make("TextLabel", gate, {
        BackgroundTransparency = 1, Text = "",
        Position = UDim2.fromOffset(0, 158), Size = UDim2.new(1, 0, 0, 18),
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.danger,
        TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 201,
    })
    keyHint = hint

    keyGate = gate
    return gate
end

local function tryUnlock()
    if UNLOCKED then return end
    local entered = keyInput and keyInput.Text or ""
    entered = entered:match("^%s*(.-)%s*$")
    if entered == VALID_KEY then
        UNLOCKED = true
        if keyGate then keyGate:Destroy(); keyGate = nil end
        if state.panel then state.panel.Visible = true end
        keyHint = nil; keyInput = nil; keyButton = nil
        updateActiveHUD()
    else
        if keyHint then keyHint.Text = "Неверный ключ" end
        if keyInput then
            keyInput.Text = ""
            keyInput:CaptureFocus()
        end
    end
end

local function lockMenu(panel)
    panel.Visible = false
    if not keyGate then
        buildKeyGate(state.gui)
        if keyButton then
            keyButton.Activated:Connect(tryUnlock)
        end
        if keyInput then
            keyInput.FocusLost:Connect(function(enterPressed)
                if enterPressed then tryUnlock() end
            end)
            task.defer(function()
                if keyInput and keyInput.Parent then keyInput:CaptureFocus() end
            end)
        end
    end
end

local function buildGui()
    table.clear(state.bindButtons)
    state.activeSlider = nil
    state.drag = nil

    local gui = make("ScreenGui", PG, {
        Name = "CHILE PROJECT", IgnoreGuiInset = true, ResetOnSpawn = false,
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

    buildActiveHUD()

    local panel = make("Frame", gui, {
        Name = "Menu", Size = UDim2.fromOffset(WIDTH, HEIGHT),
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = C.panel, BorderSizePixel = 0, ZIndex = 20, Active = true,
        Visible = UNLOCKED,
    })
    local panelScale = make("UIScale", panel, {Scale = 1})
    state.panel = panel
    state.panelScale = panelScale
    menuPanelRef = panel

    local function round(obj, radius) make("UICorner", obj, {CornerRadius = UDim.new(0, radius)}) end
    local function border(obj, color, transparency)
        make("UIStroke", obj, {Color = color or C.border, Thickness = 1, Transparency = transparency or 0.3})
    end
    round(panel, 16); border(panel, C.border, 0.25)
    make("UIGradient", panel, {
        Rotation = 90,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, C.panel_top),
            ColorSequenceKeypoint.new(1, C.panel),
        }),
    })

    make("ImageLabel", panel, {
        Name = "Shadow",
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.fromOffset(WIDTH + 60, HEIGHT + 60),
        BackgroundTransparency = 1,
        Image = "rbxassetid://6014261993",
        ImageColor3 = Color3.new(0, 0, 0),
        ImageTransparency = 0.45,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = Rect.new(49, 49, 450, 450),
        ZIndex = 0,
    })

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

    local header = make("Frame", panel, {
        Name = "Header", Size = UDim2.fromOffset(WIDTH, 46),
        BackgroundTransparency = 1, Active = true, ZIndex = 21,
    })
    local dragGrip = make("TextButton", header, {
        Name = "DragGrip", Text = "", AutoButtonColor = false,
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(WIDTH, 46), ZIndex = 21,
    })
    local title = make("TextLabel", header, {
        Text = "CHILE PROJECT", Font = Enum.Font.GothamBold, TextSize = 19,
        TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Left,
        BackgroundTransparency = 1, Position = UDim2.fromOffset(18, 2),
        Size = UDim2.fromOffset(260, 26), ZIndex = 22,
    })
    make("UIGradient", title, {
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, C.accent),
            ColorSequenceKeypoint.new(1, Color3.new(1, 1, 1)),
        }),
    })
    make("TextLabel", header, {
        BackgroundTransparency = 1, Text = "ESP • SilentAIM • NoClip • Fly",
        Position = UDim2.fromOffset(18, 26), Size = UDim2.fromOffset(260, 16),
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.muted,
        TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 22,
    })

    local close = make("TextButton", header, {
        Text = "×", AutoButtonColor = false, Font = Enum.Font.GothamMedium,
        TextSize = 24, TextColor3 = C.muted, BackgroundColor3 = C.card,
        BorderSizePixel = 0, Position = UDim2.fromOffset(WIDTH - 46, 8),
        Size = UDim2.fromOffset(33, 30), ZIndex = 23
    })
    round(close, 8); border(close, C.border, 0.4)

    local tabBar = make("Frame", panel, {
        Position = UDim2.fromOffset(12, 50),
        Size = UDim2.fromOffset(WIDTH - 24, 36),
        BackgroundTransparency = 1, ZIndex = 21
    })

    local function makeTab(name, x, width)
        local btn = make("TextButton", tabBar, {
            Text = name, AutoButtonColor = false, Font = Enum.Font.GothamBold,
            TextSize = 13, TextColor3 = C.muted, BackgroundColor3 = C.card,
            BorderSizePixel = 0, Position = UDim2.fromOffset(x, 0),
            Size = UDim2.fromOffset(width, 36), ZIndex = 22
        })
        round(btn, 9); border(btn, C.border, 0.4)
        return btn
    end

    local tabW = (WIDTH - 24 - 6) / 2
    local tabESP = makeTab("ESP", 0, tabW)
    local tabCombo = makeTab("Combo", tabW + 6, tabW)
    state.tabESP = tabESP
    state.tabCombo = tabCombo

    local creatorLabel = make("TextLabel", panel, {
        Name = "CreatorLabel",
        BackgroundTransparency = 1,
        Text = "🔗  Создатель — https://t.me/Gde_Chile",
        Position = UDim2.fromOffset(12, HEIGHT - 30),
        Size = UDim2.fromOffset(WIDTH - 24, 22),
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = C.creator,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 22
    })
    make("Frame", panel, {
        Position = UDim2.fromOffset(18, HEIGHT - 38),
        Size = UDim2.fromOffset(WIDTH - 36, 1),
        BackgroundColor3 = C.border, BackgroundTransparency = 0.5,
        BorderSizePixel = 0, ZIndex = 22,
    })

    local function makeScroll(contentHeight)
        return make("ScrollingFrame", panel, {
            Position = UDim2.fromOffset(12, 92),
            Size = UDim2.fromOffset(WIDTH - 24, HEIGHT - 132),
            BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 4, ScrollBarImageColor3 = C.border,
            CanvasSize = UDim2.fromOffset(0, contentHeight),
            ScrollingDirection = Enum.ScrollingDirection.Y,
            ClipsDescendants = true, ZIndex = 21, Visible = false
        })
    end

    local scrollESP = makeScroll(480)
    local scrollCombo = makeScroll(384)
    state.scrollESP = scrollESP
    state.scrollCombo = scrollCombo

    local function card(parent, y, height, accent)
        local row = make("Frame", parent, {
            Position = UDim2.fromOffset(0, y),
            Size = UDim2.fromOffset(WIDTH - 24, height),
            BackgroundColor3 = C.card, BorderSizePixel = 0,
            ClipsDescendants = false, ZIndex = 21
        })
        round(row, 10); border(row, C.border, 0.45)
        make("UIGradient", row, {
            Rotation = 90,
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, C.card_top),
                ColorSequenceKeypoint.new(1, C.card),
            }),
        })
        if accent then
            local stripe = make("Frame", row, {
                Size = UDim2.fromOffset(4, height - 12),
                Position = UDim2.fromOffset(6, 6),
                BackgroundColor3 = accent, BorderSizePixel = 0, ZIndex = 24,
            })
            round(stripe, 2)
        end
        return row
    end

    local function makeSwitch(row, y, initial, changed)
        local switch = make("TextButton", row, {
            Position = UDim2.fromOffset(340, y), Size = UDim2.fromOffset(48, 26),
            BackgroundColor3 = C.off, BorderSizePixel = 0, Text = "",
            AutoButtonColor = false, ZIndex = 23
        })
        round(switch, 13)
        border(switch, C.border, 0.35)
        local knob = make("Frame", switch, {
            Size = UDim2.fromOffset(20, 20), BackgroundColor3 = C.text,
            BorderSizePixel = 0, ZIndex = 24, Active = false
        })
        round(knob, 10)
        make("UIStroke", knob, { Color = Color3.fromRGB(0, 0, 0), Thickness = 1, Transparency = 0.6 })
        local current = initial
        local function set(value)
            current = value
            switch.BackgroundColor3 = value and C.accent or C.off
            knob.Position = UDim2.fromOffset(value and 25 or 3, 3)
            knob.BackgroundColor3 = value and Color3.new(1, 1, 1) or C.text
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
        local valueLabel = make("TextLabel", row, {
            BackgroundTransparency = 1, Text = fmt(initial),
            Position = UDim2.fromOffset(340, y), Size = UDim2.fromOffset(48, 25),
            Font = Enum.Font.Code, TextSize = 13, TextColor3 = C.text,
            TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 25,
        })
        local slider = make("TextButton", row, {
            Position = UDim2.fromOffset(130, y - 1), Size = UDim2.fromOffset(200, 26),
            BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
            ZIndex = 23, Active = true
        })
        local bar = make("Frame", slider, {
            Position = UDim2.new(0, 3, 0.5, -3), Size = UDim2.new(1, -6, 0, 6),
            BackgroundColor3 = C.off, BorderSizePixel = 0, ZIndex = 23
        })
        round(bar, 3)
        local fill = make("Frame", bar, {
            Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.accent,
            BorderSizePixel = 0, ZIndex = 24
        })
        round(fill, 3)
        make("UIGradient", fill, {
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, C.accent),
                ColorSequenceKeypoint.new(1, C.accent2),
            }),
        })
        local thumb = make("Frame", bar, {
            Size = UDim2.fromOffset(14, 14), AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0, 0.5), BackgroundColor3 = C.text,
            BorderSizePixel = 0, ZIndex = 25
        })
        round(thumb, 7)
        make("UIStroke", thumb, { Color = Color3.fromRGB(0, 0, 0), Thickness = 1, Transparency = 0.5 })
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
        updateActiveHUD()
    end

    local master = card(scrollESP, 0, 46, C.esp_acc)
    label(master, "Включить ESP", 18, 0, 240, 46, 14, C.text, true)
    state.setMasterSwitch = makeSwitch(master, 10, S.enabled, setEnabled)

    local function makeComponent(parent, name, y, settings)
        local row = card(parent, y, 70, C.esp_acc)
        label(row, name, 18, 2, 260, 30, 14, C.text, true)
        makeSwitch(row, 4, settings.enabled, function(value)
            settings.enabled = value
            refresh()
            updateActiveHUD()
        end)
        label(row, "Прозрачность", 18, 38, 110, 25, 12, C.muted)
        makeSlider(row, 38, settings.transparency, 0, 1, false,
            function(v) return tostring(math.floor(v * 100 + 0.5)) .. "%" end,
            function(v) settings.transparency = v end)
    end

    makeComponent(scrollESP, "Скелет", 54, S.skeleton)
    makeComponent(scrollESP, "Обводка головы", 132, S.head)
    makeComponent(scrollESP, "Направление взгляда", 210, S.direction)

    local noclipRow = card(scrollESP, 288, 48, C.nc_acc)
    label(noclipRow, "Проход сквозь стены", 18, 0, 250, 48, 14, C.text, true)
    state.noclipSwitch = makeSwitch(noclipRow, 11, S.noclip, function(value)
        setNoclip(value)
        updateActiveHUD()
    end)

    local function makeBind(parent, title, y, field)
        local row = card(parent, y, 44, C.bind_acc)
        label(row, title, 18, 0, 200, 44, 13, C.text, true)
        local button = make("TextButton", row, {
            Position = UDim2.fromOffset(220, 8), Size = UDim2.fromOffset(150, 28),
            Text = keyName(S[field]), TextSize = 12, TextColor3 = C.text,
            Font = Enum.Font.GothamBold, BackgroundColor3 = C.bind_bg,
            AutoButtonColor = false, BorderSizePixel = 0, ZIndex = 23
        })
        round(button, 8); border(button, C.bind_bd, 0.3)
        state.bindButtons[field] = button
        connect(button.Activated, function()
            state.binding = (state.binding == field) and nil or field
            refreshBinds()
        end)
    end

    makeBind(scrollESP, "Клавиша Noclip", 344, "noclipKey")
    makeBind(scrollESP, "Клавиша меню", 394, "menuKey")
    makeBind(scrollESP, "Клавиша ESP", 444, "espKey")

    local aimCard = card(scrollCombo, 0, 274, C.aim_acc)
    label(aimCard, "SilentAIM (Camera)", 18, 2, 240, 30, 14, C.text, true)
    makeSwitch(aimCard, 4, S.silentaim.enabled, function(value)
        S.silentaim.enabled = value
        updateFovVisual()
        updateActiveHUD()
        if not value then aiming = false; releaseDeadline = 0; preSnapCF = nil end
    end)
    label(aimCard, "FOV (px)", 18, 40, 100, 25, 12, C.muted)
    makeSlider(aimCard, 40, S.silentaim.fov, 20, 600, true,
        function(v) return tostring(math.floor(v + 0.5)) end,
        function(v)
            S.silentaim.fov = v
            markFovDirty()
            if S.silentaim.enabled then updateFovVisual() end
        end)

    label(aimCard, "Жёсткость", 18, 72, 100, 25, 12, C.muted)
    makeSlider(aimCard, 72, S.silentaim.spreadCompensation, 0, 1, false,
        function(v) return tostring(math.floor(v * 100 + 0.5)) .. "%" end,
        function(v) S.silentaim.spreadCompensation = v end)

    label(aimCard, "Держать после клика", 18, 104, 180, 25, 12, C.muted)
    makeSlider(aimCard, 104, S.silentaim.holdOnReleaseMs, 0, 200, true,
        function(v) return tostring(math.floor(v + 0.5)) .. " мс" end,
        function(v) S.silentaim.holdOnReleaseMs = v end)

    label(aimCard, "Убрать отдачу", 18, 136, 180, 25, 12, C.muted)
    makeSwitch(aimCard, 137, S.silentaim.noRecoil, function(value)
        S.silentaim.noRecoil = value
    end)

    label(aimCard, "Авто-упреждение", 18, 168, 180, 25, 12, C.muted)
    makeSwitch(aimCard, 169, S.silentaim.autoLead, function(value)
        S.silentaim.autoLead = value
    end)

    label(aimCard, "Прозрачность FOV", 18, 200, 130, 25, 12, C.muted)
    makeSlider(aimCard, 200, S.silentaim.transparency, 0, 1, false,
        function(v) return tostring(math.floor(v * 100 + 0.5)) .. "%" end,
        function(v)
            S.silentaim.transparency = v
            if state.fovStroke then state.fovStroke.Transparency = v end
        end)
    label(aimCard, "Показывать круг FOV", 18, 232, 180, 25, 12, C.muted)
    makeSwitch(aimCard, 233, S.silentaim.showFov, function(value)
        S.silentaim.showFov = value
        updateFovVisual()
    end)

    makeBind(scrollCombo, "Клавиша SilentAIM", 282, "aimKey")

    -- Fly-карточка в Combo (новая, чтобы F-биндер и скорость были доступны)
    local flyCard = card(scrollCombo, 330, 86, C.esp_acc)
    label(flyCard, "Полёт (Fly)", 18, 2, 240, 30, 14, C.text, true)
    makeSwitch(flyCard, 4, S.fly, function(value) setFlight(value) end)
    label(flyCard, "Скорость", 18, 42, 100, 25, 12, C.muted)
    makeSlider(flyCard, 42, S.flySpeed, 10, 150, true,
        function(v) return tostring(math.floor(v + 0.5)) end,
        function(v) S.flySpeed = v end)
    makeBind(scrollCombo, "Клавиша Fly", 420, "flyKey")

    local function refreshTabs()
        tabESP.TextColor3 = state.activeTab == "ESP" and C.text or C.muted
        tabESP.BackgroundColor3 = state.activeTab == "ESP" and C.accent or C.card
        tabCombo.TextColor3 = state.activeTab == "Combo" and C.text or C.muted
        tabCombo.BackgroundColor3 = state.activeTab == "Combo" and C.accent or C.card
        scrollESP.Visible = state.activeTab == "ESP"
        scrollCombo.Visible = state.activeTab == "Combo"
    end

    local function setTab(name)
        state.activeTab = name
        refreshTabs()
    end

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

    -- блокируем меню до ввода ключа
    if not UNLOCKED then
        lockMenu(panel)
    end
end

-- input (не тронут, кроме добавленного вызова updateActiveHUD после переключений и проверки UNLOCKED)
connect(U.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 and S.silentaim.enabled and not silentBlocked then
        if not UNLOCKED then return end
        aimHold = true
        frameOrigin = nil
        startAim()
    end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    local key = input.KeyCode
    if key == Enum.KeyCode.Unknown then return end
    if state.binding then
        if key == Enum.KeyCode.Escape then state.binding = nil; refreshBinds(); return end
        local other = state.binding == "menuKey" and "espKey" or state.binding == "espKey" and "aimKey" or state.binding == "aimKey" and "menuKey" or "noclipKey"
        if key == S[other] then
            local btn = state.bindButtons[state.binding]
            if btn and btn.Parent then
                btn.Text = "Клавиша занята"
                btn.TextColor3 = C.danger
            end
            return
        end
        S[state.binding] = key
        state.binding = nil
        refreshBinds()
        return
    end
    if U:GetFocusedTextBox() then return end
    if key == S.menuKey then
        if not UNLOCKED then return end
        if state.panel then state.panel.Visible = not state.panel.Visible end
        state.binding, state.activeSlider, state.drag = nil, nil, nil
        refreshBinds()
    elseif key == S.espKey then
        if not UNLOCKED then return end
        S.enabled = not S.enabled
        if state.overlay then state.overlay.Visible = S.enabled end
        if state.setMasterSwitch then state.setMasterSwitch(S.enabled) end
        refresh()
        updateActiveHUD()
    elseif key == S.aimKey then
        if not UNLOCKED then return end
        S.silentaim.enabled = not S.silentaim.enabled
        updateFovVisual()
        updateActiveHUD()
    elseif key == S.noclipKey then
        if not UNLOCKED then return end
        toggleNoclip()
        updateActiveHUD()
    elseif key == S.flyKey then
        if not UNLOCKED then return end
        setFlight(not S.fly)
    end
end)

connect(U.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        aimHold = false
        stopAim()
    end
end)

-- SilentAIM tick (не тронут)
connect(R.RenderStepped, function()
    if not S.silentaim.enabled or silentBlocked then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local now = tick()

    if aimHold then
        if now - lastTargetSearch >= 0.033 then
            lastTargetSearch = now
            preSnapCF = cam.CFrame
            local target = findBestTarget()
            if target then
                aimPart = target
                aiming = true
            else
                aiming = false
                aimPart = nil
            end
        end
        if aimPart and aimPart.Parent then
            applyCamera(aimPart)
            if S.silentaim.noRecoil then
                if lastAimPoint then
                    cam.CFrame = CFrame.lookAt(frameOrigin or cam.CFrame.Position, lastAimPoint)
                end
            end
        end
    elseif aiming and releaseDeadline > 0 then
        if now >= releaseDeadline then
            releaseDeadline = 0
            aiming = false
            frameOrigin = nil
            preSnapCF = nil
            lastAimPoint = nil
        else
            if aimPart and aimPart.Parent then applyCamera(aimPart) end
        end
    end
    if aimHold then frameOrigin = nil end
end)

-- Heartbeat second-pass snap (не тронут)
connect(R.Heartbeat, function()
    if silentBlocked then return end
    if not S.silentaim.enabled or not aimHold then return end
    if not aimPart or not aimPart.Parent then return end
    if not lastAimPoint then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    cam.CFrame = CFrame.lookAt(cam.CFrame.Position, lastAimPoint)
end)

-- ESP render (не тронут)
connect(R.RenderStepped, function()
    if not S.enabled then return end
    frameCount = frameCount + 1
    if frameCount % 2 ~= 0 then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    for _, data in pairs(marks) do
        local links = data.links
        local lines = data.lines
        for i = 1, #links do
            local link = links[i]
            local p, q, line = link[1], link[2], lines[i]
            if S.skeleton.enabled and p and q and p.Parent and q.Parent then
                draw3D(cam, line,
                    p.CFrame:PointToWorldSpace(Vector3.new(0, p.Size.Y * link[3], 0)),
                    q.CFrame:PointToWorldSpace(Vector3.new(0, q.Size.Y * link[4], 0)))
            elseif line and line.Parent and line.Visible then
                line.Visible = false
            end
        end
        renderHead(cam, data)
    end
end)

-- FOV visual (не тронут)
connect(R.RenderStepped, function()
    local now = tick()
    if now - lastFovUpdate < 0.05 then return end
    lastFovUpdate = now
    updateFovVisual()
end)

-- NOCLIP (не тронут)
local function noclipApplyPhase()
    if not S.noclip then return end
    local char = LP.Character
    if not char then return end
    applyNoclipToCharacter(char)
end

connect(R.Stepped, noclipApplyPhase)
connect(R.Heartbeat, noclipApplyPhase)
connect(R.RenderStepped, noclipApplyPhase)

-- auto heal (не тронут)
local function resetTransient()
    aiming = false
    aimHold = false
    aimPart = nil
    releaseDeadline = 0
    frameOrigin = nil
    preSnapCF = nil
    lastAimPoint = nil
    clear()
    table.clear(tracked)
    table.clear(blockedToolCache)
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
    state.lastActiveSig = ""
    state.activeHUD = nil
    state.activeRows = {}
    buildGui()
    rebuildActiveHUD()
end

LP.CharacterAdded:Connect(function(char)
    task.wait(0.2)
    cachedPlayerTeam = LP.Team
    resetTransient()
    bindCharacter(char)
    if S.noclip then task.defer(function() applyNoclipToCharacter(char) end) end
    if not state.gui or not state.gui.Parent then rebuild() end
end)
LP.CharacterRemoving:Connect(function()
    if S.noclip then restoreNoclip() end
    resetTransient()
end)

PG.ChildRemoved:Connect(function(child)
    if child == state.gui then task.defer(rebuild) end
end)

workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    markFovDirty()
    task.defer(function() updateFovVisual() end)
end)

buildGui()
rebuildActiveHUD()
attachFlight(state.gui)

task.spawn(function()
    while running do
        task.wait(2)
        if not state.gui or not state.gui.Parent or state.gui.Parent ~= PG then
            rebuild()
        else
            for h in pairs(tracked) do
                if not h or not h.Parent then tracked[h] = nil end
            end
            updateActiveHUD()
        end
    end
end)

task.spawn(function()
    while running do
        task.wait(0.8)
        if S.enabled then refresh() end
        updateActiveHUD()
    end
end)
