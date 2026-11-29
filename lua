--[[
    DARK HUB - MM2  v7.6
    - ภาษาไทย / English (Settings > Language) สลับได้ทันที ไม่ต้องรันใหม่
    - Auto Farm แบบ "เดินจริง" (Pathfinding) / "เลื่อน" ความเร็วจำกัด + สุ่มจังหวะแบบคน
    - ระบบแจ้งเตือนมุมขวาล่างแบบใหม่ (การ์ด + แถบเวลา + ซ้อนได้ 4 ใบ)
    - ลดแลค: เลิกฟัง DescendantAdded ทั้งแมพ, cache ส่วนที่ต้องวนทุกเฟรม, ลดความถี่บนมือถือ
    - มือถือ: ขนาดหน้าต่างปรับตามจอ, ปิด Acrylic, มีปุ่มลอยเปิด/ปิดเมนู
    - จัดหมวดหมู่ปุ่มเป็น Section ในแต่ละแท็บ
    - v7.6: เก็บปืนเฉพาะตอนอยู่ในรอบเกม (อยู่ในแมพ + มี Murderer + ปืนอยู่ในแมพ) ที่ Lobby จะไม่เก็บ
    - v7.5: ย้ายระบบซ่อนตัว (Safe Spot) ไปไว้ที่แท็บฟาร์ม
    - v7.4: ลบระบบยิงทั้งหมด (Auto ยิง + ปุ่มยิงทันที)
    - v7.3: เอา Auto ยิงและปุ่มยิงทันทีออก, ย้ายระบบวาร์ปเก็บปืนมาไว้ที่แท็บต่อสู้ > Sheriff
    - v7.2: เก็บปืนใหม่ (หยุดฟาร์มระหว่างเก็บ, ลองหลายความสูง), Auto ยิงตามระยะ (เข้าระยะแล้วยิงทันที)
    - v7.1: ลบ HUD/สถิตินับเหรียญ, แก้เก็บปืนไม่ติด, Auto ยิง Murderer เร็วและแม่นขึ้น
    - v7: เขียนระบบฟาร์มใหม่ (เดินทะลุกำแพง / เลื่อนที่ล็อกตำแหน่งกันตก / เดินตามทาง, เลือกเหรียญแบบมองล่วงหน้า)
    - v6: เติมระบบที่ยังไม่ครบ (Panic, Auto-rejoin, หลบ Murderer, ESP ซ่อน Innocent,
          แปลครบทั้งสองภาษา, แก้ Noclip cleanup)
]]

local env = (type(getgenv) == "function" and getgenv()) or _G

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local Players = game:GetService("Players")
while not Players.LocalPlayer do
    task.wait()
end

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local PathfindingService = game:GetService("PathfindingService")
local LocalPlayer = Players.LocalPlayer

local IsMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

-- ปิดตัวเก่าถ้าเคยรันไว้ (กัน UI/ลูปซ้อนกัน)
if type(env.DARK_HUB_MM2_UNLOAD) == "function" then
    pcall(env.DARK_HUB_MM2_UNLOAD)
    task.wait(0.3)
end

env.DARK_HUB_PERSIST = env.DARK_HUB_PERSIST or {}
local Persist = env.DARK_HUB_PERSIST

local function Log(...)
    warn("[DARK HUB]", ...)
end

local function SystemNotify(text)
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = "DARK HUB",
            Text = tostring(text),
            Duration = 8
        })
    end)
end

-- ==========================================
-- Language persistence
-- ==========================================

local LANG_FILE = "DarkHub_MM2_lang.txt"

local function LoadLang()
    if Persist.Lang == "th" or Persist.Lang == "en" then
        return Persist.Lang
    end
    if type(isfile) == "function" and type(readfile) == "function" then
        local ok, value = pcall(function()
            if isfile(LANG_FILE) then
                return readfile(LANG_FILE)
            end
            return nil
        end)
        if ok and type(value) == "string" then
            local code = string.match(value, "%a+")
            if code == "th" or code == "en" then
                return code
            end
        end
    end
    return "th"
end

local function SaveLang(code)
    Persist.Lang = code
    if type(writefile) == "function" then
        pcall(writefile, LANG_FILE, code)
    end
end

-- ==========================================
-- Loader
-- ==========================================

local function HttpGet(url)
    local ok, body = pcall(function()
        return game:HttpGet(url)
    end)
    if ok and type(body) == "string" and #body > 0 then
        return body
    end

    local req = (syn and syn.request) or (http and http.request) or http_request or request
    if type(req) == "function" then
        local ok2, res = pcall(req, { Url = url, Method = "GET" })
        if ok2 and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then
            return res.Body
        end
    end
    return nil
end

local function Compile(name, source)
    local compile = loadstring or load
    if type(compile) ~= "function" then
        return nil, "executor does not support loadstring / executor ไม่รองรับ loadstring"
    end
    local chunk, err = compile(source)
    if not chunk then
        return nil, name .. " compile error: " .. tostring(err)
    end
    local ok, result = pcall(chunk)
    if not ok then
        return nil, name .. " run error: " .. tostring(result)
    end
    if result == nil then
        return nil, name .. " returned nil"
    end
    return result
end

local SourceCache = {}

local function LoadModule(name, urls)
    if SourceCache[name] then
        local cached = Compile(name, SourceCache[name])
        if cached then
            return cached
        end
    end

    local lastErr = "no url"
    for _, url in ipairs(urls) do
        local source = HttpGet(url)
        if source then
            local module, err = Compile(name, source)
            if module then
                SourceCache[name] = source
                return module
            end
            lastErr = err
        else
            lastErr = name .. " download failed: " .. url
        end
        Log(lastErr)
    end
    return nil, lastErr
end

-- ==========================================
-- GUI parent / Notification system
-- ==========================================

local function GetGuiParent()
    local ok, ui = pcall(function()
        if type(gethui) == "function" then
            return gethui()
        end
        return nil
    end)
    if ok and ui then
        return ui
    end

    local ok2, core = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok2 and core then
        local probe = Instance.new("Folder")
        local canParent = pcall(function()
            probe.Parent = core
        end)
        probe:Destroy()
        if canParent then
            return core
        end
    end

    return LocalPlayer:WaitForChild("PlayerGui")
end

local NOTIFY_KINDS = {
    info = { color = Color3.fromRGB(90, 160, 255), icon = "i" },
    success = { color = Color3.fromRGB(80, 220, 140), icon = "✓" },
    warn = { color = Color3.fromRGB(255, 200, 80), icon = "!" },
    error = { color = Color3.fromRGB(255, 90, 90), icon = "×" },
}

local function CreateNotifier()
    local gui = Instance.new("ScreenGui")
    gui.Name = "DARK_HUB_Notify"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    pcall(function()
        if syn and syn.protect_gui then
            syn.protect_gui(gui)
        end
    end)
    gui.Parent = GetGuiParent()

    local holder = Instance.new("Frame")
    holder.Name = "Holder"
    holder.BackgroundTransparency = 1
    holder.AnchorPoint = Vector2.new(1, 1)
    holder.Position = UDim2.new(1, -12, 1, IsMobile and -110 or -16)
    holder.Size = UDim2.new(0, IsMobile and 235 or 290, 0.7, 0)
    holder.Parent = gui

    local layout = Instance.new("UIListLayout")
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
    layout.Padding = UDim.new(0, 6)
    layout.Parent = holder

    local active = {}
    local order = 0
    local lastKey, lastTime = "", 0

    local function Dismiss(card)
        for i = #active, 1, -1 do
            if active[i] == card then
                table.remove(active, i)
            end
        end
        if not card.Parent then
            return
        end
        pcall(function()
            TweenService:Create(card, TweenInfo.new(0.2), { GroupTransparency = 1 }):Play()
        end)
        task.delay(0.25, function()
            pcall(function()
                card:Destroy()
            end)
        end)
    end

    local function Push(title, content, duration, kind)
        local key = tostring(title) .. "|" .. tostring(content)
        if key == lastKey and os.clock() - lastTime < 1.2 then
            return
        end
        lastKey, lastTime = key, os.clock()

        local style = NOTIFY_KINDS[kind or "info"] or NOTIFY_KINDS.info
        duration = math.clamp(tonumber(duration) or 4, 1.5, 12)
        order = order + 1

        while #active >= 4 do
            local old = table.remove(active, 1)
            pcall(function()
                old:Destroy()
            end)
        end

        local card = Instance.new("CanvasGroup")
        card.Name = "Card"
        card.LayoutOrder = order
        card.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
        card.BackgroundTransparency = 0.04
        card.BorderSizePixel = 0
        card.Size = UDim2.new(1, 0, 0, 0)
        card.AutomaticSize = Enum.AutomaticSize.Y
        card.GroupTransparency = 1

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 10)
        corner.Parent = card

        local stroke = Instance.new("UIStroke")
        stroke.Color = style.color
        stroke.Transparency = 0.55
        stroke.Thickness = 1
        stroke.Parent = card

        local bar = Instance.new("Frame")
        bar.BackgroundColor3 = style.color
        bar.BorderSizePixel = 0
        bar.Size = UDim2.new(0, 3, 1, 0)
        bar.Parent = card

        local icon = Instance.new("TextLabel")
        icon.BackgroundColor3 = style.color
        icon.BackgroundTransparency = 0.82
        icon.Position = UDim2.new(0, 14, 0, 9)
        icon.Size = UDim2.new(0, 24, 0, 24)
        icon.Font = Enum.Font.GothamBold
        icon.Text = style.icon
        icon.TextColor3 = style.color
        icon.TextSize = 14
        icon.Parent = card
        local iconCorner = Instance.new("UICorner")
        iconCorner.CornerRadius = UDim.new(1, 0)
        iconCorner.Parent = icon

        local body = Instance.new("Frame")
        body.BackgroundTransparency = 1
        body.Position = UDim2.new(0, 46, 0, 0)
        body.Size = UDim2.new(1, -56, 0, 0)
        body.AutomaticSize = Enum.AutomaticSize.Y
        body.Parent = card

        local bodyLayout = Instance.new("UIListLayout")
        bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
        bodyLayout.Padding = UDim.new(0, 2)
        bodyLayout.Parent = body

        local bodyPad = Instance.new("UIPadding")
        bodyPad.PaddingTop = UDim.new(0, 9)
        bodyPad.PaddingBottom = UDim.new(0, 13)
        bodyPad.Parent = body

        local titleLabel = Instance.new("TextLabel")
        titleLabel.LayoutOrder = 1
        titleLabel.BackgroundTransparency = 1
        titleLabel.Size = UDim2.new(1, 0, 0, 0)
        titleLabel.AutomaticSize = Enum.AutomaticSize.Y
        titleLabel.TextWrapped = true
        titleLabel.TextXAlignment = Enum.TextXAlignment.Left
        titleLabel.Font = Enum.Font.GothamBold
        titleLabel.TextSize = 13
        titleLabel.TextColor3 = Color3.fromRGB(245, 245, 250)
        titleLabel.Text = tostring(title)
        titleLabel.Parent = body

        if content and content ~= "" then
            local msg = Instance.new("TextLabel")
            msg.LayoutOrder = 2
            msg.BackgroundTransparency = 1
            msg.Size = UDim2.new(1, 0, 0, 0)
            msg.AutomaticSize = Enum.AutomaticSize.Y
            msg.TextWrapped = true
            msg.TextXAlignment = Enum.TextXAlignment.Left
            msg.Font = Enum.Font.GothamMedium
            msg.TextSize = 12
            msg.TextColor3 = Color3.fromRGB(185, 185, 196)
            msg.Text = tostring(content)
            msg.Parent = body
        end

        local progress = Instance.new("Frame")
        progress.BackgroundColor3 = style.color
        progress.BackgroundTransparency = 0.35
        progress.BorderSizePixel = 0
        progress.Position = UDim2.new(0, 0, 1, -2)
        progress.Size = UDim2.new(1, 0, 0, 2)
        progress.Parent = card

        card.Parent = holder
        table.insert(active, card)

        pcall(function()
            TweenService:Create(card, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                GroupTransparency = 0
            }):Play()
            TweenService:Create(progress, TweenInfo.new(duration, Enum.EasingStyle.Linear), {
                Size = UDim2.new(0, 0, 0, 2)
            }):Play()
        end)

        task.delay(duration, function()
            Dismiss(card)
        end)
    end

    return {
        Push = Push,
        Destroy = function()
            pcall(function()
                gui:Destroy()
            end)
        end
    }
end

-- ==========================================
-- Build (สร้าง UI + ระบบทั้งหมด)
-- ==========================================

local StartScript

local function Build(lang, carry)
    local function L(th, en)
        if lang == "th" then
            return th
        end
        return en
    end

    local Fluent, fluentErr = LoadModule("Fluent", {
        "https://github.com/dawid-scripts/Fluent/releases/latest/download/main.lua",
        "https://raw.githubusercontent.com/discoart/FluentPlus/refs/heads/main/release.lua",
    })

    if not Fluent then
        Log("UI load failed / โหลด UI ไม่สำเร็จ:", fluentErr)
        SystemNotify("UI failed to load - check F9 / โหลด UI ไม่สำเร็จ - ดู F9")
        return
    end

    local SaveManager = LoadModule("SaveManager", {
        "https://raw.githubusercontent.com/dawid-scripts/Fluent/master/Addons/SaveManager.lua",
    })
    local InterfaceManager = LoadModule("InterfaceManager", {
        "https://raw.githubusercontent.com/dawid-scripts/Fluent/master/Addons/InterfaceManager.lua",
    })

    -- ---------- shared state ----------

    local GlobalConnections = {}
    local CleanupCallbacks = {}
    local IsShuttingDown = false
    local NotifOn = true
    local Notifier = CreateNotifier()

    local function TrackConnection(connection)
        if connection then
            table.insert(GlobalConnections, connection)
        end
        return connection
    end

    local function RegisterCleanup(callback)
        table.insert(CleanupCallbacks, callback)
    end

    local function Disconnect(connection)
        if connection then
            pcall(function()
                connection:Disconnect()
            end)
        end
    end

    local function Notify(title, content, duration, kind)
        if NotifOn then
            pcall(Notifier.Push, title or "DARK HUB", content or "", duration or 4, kind or "info")
        end
    end

    -- ให้ addon ของ Fluent (SaveManager ฯลฯ) ใช้ระบบแจ้งเตือนของเราด้วย
    pcall(function()
        Fluent.Notify = function(_, cfg)
            cfg = type(cfg) == "table" and cfg or {}
            Notify(cfg.Title, cfg.Content or cfg.SubContent, cfg.Duration, "info")
        end
    end)

    local function IsUnloaded()
        return IsShuttingDown or Fluent.Unloaded == true
    end

    -- ความถี่ลดลงบนมือถือ
    local function Iv(seconds)
        if IsMobile then
            return seconds * 1.5
        end
        return seconds
    end

    local UnloadFn

    local function Shutdown()
        if IsShuttingDown then
            return
        end
        IsShuttingDown = true

        for i = #CleanupCallbacks, 1, -1 do
            pcall(CleanupCallbacks[i])
        end
        for i = #GlobalConnections, 1, -1 do
            Disconnect(GlobalConnections[i])
            GlobalConnections[i] = nil
        end
        Notifier.Destroy()

        if env.DARK_HUB_MM2_UNLOAD == UnloadFn then
            env.DARK_HUB_MM2_UNLOAD = nil
        end
    end

    local function FullUnload()
        Shutdown()
        pcall(function()
            Fluent:Destroy()
        end)
    end

    UnloadFn = FullUnload
    env.DARK_HUB_MM2_UNLOAD = UnloadFn

    -- สถานะร่วมระหว่างระบบ (เก็บปืนจะสั่งให้ฟาร์มหยุดชั่วคราว)
    local Busy = { grab = false }

    -- ---------- character helpers ----------

    local function GetCamera()
        return Workspace.CurrentCamera
    end

    local function GetCharacter()
        return LocalPlayer.Character
    end

    local function GetRoot()
        local c = LocalPlayer.Character
        return c and c:FindFirstChild("HumanoidRootPart")
    end

    local function GetHumanoid()
        local c = LocalPlayer.Character
        return c and c:FindFirstChildOfClass("Humanoid")
    end

    local function HasItem(player, itemName)
        local c = player.Character
        if c and c:FindFirstChild(itemName) then
            return true
        end
        local b = player:FindFirstChildOfClass("Backpack")
        return b ~= nil and b:FindFirstChild(itemName) ~= nil
    end

    local function IsAlive(player)
        local c = player.Character
        local h = c and c:FindFirstChildOfClass("Humanoid")
        return h ~= nil and h.Health > 0 and c:FindFirstChild("HumanoidRootPart") ~= nil
    end

    local function FindPlayerWithItem(itemName)
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer and IsAlive(p) and HasItem(p, itemName) then
                return p
            end
        end
        return nil
    end

    local function GetMurderer()
        return FindPlayerWithItem("Knife")
    end

    local function GetSheriff()
        return FindPlayerWithItem("Gun")
    end

    local function TeleportTo(cf)
        local root = GetRoot()
        if not root then
            return false
        end
        pcall(function()
            root.CFrame = cf
            root.AssemblyLinearVelocity = Vector3.zero
        end)
        return true
    end

    local function FindTool(name)
        local c = GetCharacter()
        local tool = c and c:FindFirstChild(name)
        if tool then
            return tool
        end
        local b = LocalPlayer:FindFirstChildOfClass("Backpack")
        return b and b:FindFirstChild(name)
    end

    local function EquipTool(tool)
        local c = GetCharacter()
        if not tool or not c then
            return
        end
        if tool.Parent ~= c then
            local h = GetHumanoid()
            if h then
                pcall(function()
                    h:EquipTool(tool)
                end)
                task.wait(0.15)
            end
        end
    end

    -- ---------- map helpers (ไม่ใช้ DescendantAdded ทั้งแมพ เพื่อลดแลค) ----------

    local MapCache, MapCacheTime = nil, 0

    local function GetMapModel(force)
        if not force and MapCache and MapCache.Parent and os.clock() - MapCacheTime < 1 then
            return MapCache
        end
        MapCacheTime = os.clock()
        MapCache = nil
        for _, child in ipairs(Workspace:GetChildren()) do
            if child:IsA("Model") and child.Name ~= "Lobby" then
                if child:FindFirstChild("CoinContainer") or child:FindFirstChild("Spawns") then
                    MapCache = child
                    break
                end
            end
        end
        return MapCache
    end

    local function PartOf(obj)
        if not obj then
            return nil
        end
        if obj:IsA("BasePart") then
            return obj
        end
        if obj:IsA("Model") then
            return obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart", true)
        end
        return nil
    end

    -- หาปืนที่ตกพื้น (แคชผลไว้ ลดการค้นซ้ำ)
    local DropCache, DropShallowT, DropDeepT = nil, 0, 0

    local function GetGunDropPart()
        if DropCache and DropCache.Parent then
            return DropCache
        end
        DropCache = nil

        local now = os.clock()
        if now - DropShallowT < 0.2 then
            return nil
        end
        DropShallowT = now

        local drop = Workspace:FindFirstChild("GunDrop")
        if not drop then
            local map = GetMapModel()
            drop = map and map:FindFirstChild("GunDrop", true)
        end
        -- ค้นทั้ง Workspace แบบไม่ถี่ (กรณีเกมย้ายตำแหน่งของ GunDrop)
        if not drop and now - DropDeepT > 2 then
            DropDeepT = now
            drop = Workspace:FindFirstChild("GunDrop", true)
        end
        DropCache = PartOf(drop)
        return DropCache
    end

    -- ---------- shared noclip manager (cache ชิ้นส่วน ไม่วน GetDescendants ทุกเฟรม) ----------

    local Noclip = { owners = {}, count = 0, conn = nil, addConn = nil, parts = {}, saved = {}, char = nil }

    local function NoclipRefresh()
        Disconnect(Noclip.addConn)
        Noclip.addConn = nil
        table.clear(Noclip.parts)
        local c = LocalPlayer.Character
        Noclip.char = c
        if not c then
            return
        end
        local function Add(d)
            if d:IsA("BasePart") then
                Noclip.parts[#Noclip.parts + 1] = d
                if Noclip.saved[d] == nil then
                    Noclip.saved[d] = d.CanCollide
                end
            end
        end
        for _, d in ipairs(c:GetDescendants()) do
            Add(d)
        end
        Noclip.addConn = c.DescendantAdded:Connect(Add)
    end

    local function SetNoclip(owner, on)
        local had = Noclip.owners[owner]
        if on and not had then
            Noclip.owners[owner] = true
            Noclip.count = Noclip.count + 1
            if Noclip.count == 1 then
                NoclipRefresh()
                Noclip.conn = RunService.Stepped:Connect(function()
                    if LocalPlayer.Character ~= Noclip.char then
                        NoclipRefresh()
                    end
                    local parts = Noclip.parts
                    for i = 1, #parts do
                        local p = parts[i]
                        if p.CanCollide then
                            p.CanCollide = false
                        end
                    end
                end)
            end
        elseif not on and had then
            Noclip.owners[owner] = nil
            Noclip.count = Noclip.count - 1
            if Noclip.count <= 0 then
                Noclip.count = 0
                Disconnect(Noclip.conn)
                Disconnect(Noclip.addConn)
                Noclip.conn, Noclip.addConn = nil, nil
                for part, original in pairs(Noclip.saved) do
                    if part.Parent then
                        pcall(function()
                            part.CanCollide = original
                        end)
                    end
                end
                table.clear(Noclip.saved)
                table.clear(Noclip.parts)
            end
        end
    end

    RegisterCleanup(function()
        Disconnect(Noclip.conn)
        Disconnect(Noclip.addConn)
        Noclip.conn, Noclip.addConn = nil, nil
        for part, original in pairs(Noclip.saved) do
            if part.Parent then
                pcall(function()
                    part.CanCollide = original
                end)
            end
        end
        table.clear(Noclip.saved)
        table.clear(Noclip.parts)
        Noclip.owners = {}
        Noclip.count = 0
    end)

    -- ==========================================
    -- Window / Tabs / Sections
    -- ==========================================

    local viewport = (GetCamera() and GetCamera().ViewportSize) or Vector2.new(1280, 720)
    local winW = math.clamp(viewport.X - 40, 320, 580)
    local winH = math.clamp(viewport.Y - 60, 260, 460)

    local Window = Fluent:CreateWindow({
        Title = "DARK HUB",
        SubTitle = "MM2 v7.6",
        TabWidth = (winW < 480) and 110 or 160,
        Size = UDim2.fromOffset(winW, winH),
        Acrylic = not IsMobile,
        Theme = "Dark",
        MinimizeKey = Enum.KeyCode.LeftControl
    })

    local function AddTab(title, icon)
        local ok, tab = pcall(function()
            return Window:AddTab({ Title = title, Icon = icon })
        end)
        if ok and tab then
            return tab
        end
        return Window:AddTab({ Title = title, Icon = "" })
    end

    local function Sec(tab, title)
        local ok, section = pcall(function()
            return tab:AddSection(title)
        end)
        if ok and section then
            return section
        end
        return tab
    end

    local Tabs = {
        Visual = AddTab(L("การมองเห็น", "Visual"), "eye"),
        Player = AddTab(L("ผู้เล่น", "Player"), "user"),
        Combat = AddTab(L("ต่อสู้", "Combat"), "crosshair"),
        Farm = AddTab(L("ฟาร์ม", "Farm"), "coins"),
        Teleport = AddTab(L("วาร์ป", "Teleport"), "map-pin"),
        World = AddTab(L("โลก/ระบบ", "World"), "sun"),
        Settings = AddTab(L("ตั้งค่า", "Settings"), "settings")
    }

    local S = {
        ESP = Sec(Tabs.Visual, L("ESP มองทะลุ", "ESP")),
        Info = Sec(Tabs.Visual, L("ข้อมูลผู้เล่น", "Player info")),
        Alert = Sec(Tabs.Visual, L("แจ้งเตือนรอบเกม", "Round alerts")),

        Move = Sec(Tabs.Player, L("การเคลื่อนที่", "Movement")),
        Jump = Sec(Tabs.Player, L("การกระโดด", "Jumping")),
        Safety = Sec(Tabs.Player, L("ความปลอดภัย", "Safety")),
        Utility = Sec(Tabs.Player, L("เครื่องมือ", "Utility")),

        Sheriff = Sec(Tabs.Combat, "Sheriff"),
        Murderer = Sec(Tabs.Combat, "Murderer"),
        Hitbox = Sec(Tabs.Combat, "Hitbox"),

        Coin = Sec(Tabs.Farm, L("ฟาร์มเหรียญ", "Coin farm")),
        TPHide = Sec(Tabs.Farm, L("ซ่อนตัว", "Hide")),

        TPPlayers = Sec(Tabs.Teleport, L("ผู้เล่น", "Players")),
        TPRoles = Sec(Tabs.Teleport, L("ตาม Role", "By role")),
        TPPlaces = Sec(Tabs.Teleport, L("สถานที่", "Places")),

        Light = Sec(Tabs.World, L("แสง / กล้อง", "Lighting / Camera")),
        Perf = Sec(Tabs.World, L("ประสิทธิภาพ", "Performance")),
        Server = Sec(Tabs.World, L("เซิร์ฟเวอร์", "Server")),

        Lang = Sec(Tabs.Settings, L("ภาษา", "Language")),
        General = Sec(Tabs.Settings, L("ทั่วไป", "General")),
        Script = Sec(Tabs.Settings, L("สคริปต์", "Script"))
    }

    local Options = Fluent.Options

    -- ==========================================
    -- Visual: Role ESP
    -- ==========================================

    do
        local ESPEnabled = false
        local Highlights = {}
        local RoleData = {}
        local RoleRemote = nil
        local Fetching = false
        local FetchStarted = 0
        local LastFetch = 0
        -- ดึง role จากเซิร์ฟไม่ถี่ (ลดความเสี่ยงโดนตรวจจับจากการยิง remote ถี่ๆ)
        local FETCH_INTERVAL = 8
        local ShowInnocent = true

        local function RoleColor(role)
            if role == "Murderer" then
                return Color3.fromRGB(255, 0, 0)
            elseif role == "Sheriff" then
                return Color3.fromRGB(0, 120, 255)
            end
            return Color3.fromRGB(0, 255, 0)
        end

        local function FindRoleRemote()
            if RoleRemote and RoleRemote.Parent then
                return RoleRemote
            end
            local found = ReplicatedStorage:FindFirstChild("GetPlayerData", true)
            if found and found:IsA("RemoteFunction") then
                RoleRemote = found
            end
            return RoleRemote
        end

        local function FetchRoles()
            if IsUnloaded() then
                return
            end
            if Fetching and os.clock() - FetchStarted < 6 then
                return
            end
            local remote = FindRoleRemote()
            if not remote then
                return
            end

            Fetching = true
            FetchStarted = os.clock()
            LastFetch = FetchStarted

            task.spawn(function()
                local ok, data = pcall(function()
                    return remote:InvokeServer()
                end)
                if ok and type(data) == "table" and not IsUnloaded() then
                    RoleData = data
                end
                Fetching = false
            end)
        end

        local function GetRole(player)
            -- ตรวจจากไอเทมจริงก่อน (ไม่ต้องยิง remote และเป็นข้อมูลสด)
            if HasItem(player, "Knife") then
                return "Murderer"
            end
            if HasItem(player, "Gun") then
                return "Sheriff"
            end

            local info = RoleData[player.Name] or RoleData[tostring(player.UserId)] or RoleData[player.UserId]
            if type(info) == "table" then
                local role = info.Role or info.role
                if role == "Murderer" then
                    return "Murderer"
                elseif role == "Sheriff" or role == "Hero" then
                    return "Sheriff"
                end
            end
            return "Innocent"
        end

        local function RemoveHighlight(player)
            local hl = Highlights[player]
            if hl then
                pcall(function()
                    hl:Destroy()
                end)
                Highlights[player] = nil
            end
        end

        local function UpdatePlayer(player)
            local char = player.Character
            if not char or not char:FindFirstChild("HumanoidRootPart") then
                RemoveHighlight(player)
                return
            end

            local hum = char:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health <= 0 then
                RemoveHighlight(player)
                return
            end

            local role = GetRole(player)
            if role == "Innocent" and not ShowInnocent then
                RemoveHighlight(player)
                return
            end

            local color = RoleColor(role)
            local hl = Highlights[player]

            if hl and hl.Parent and hl.Adornee == char then
                if hl.FillColor ~= color then
                    hl.FillColor = color
                    hl.OutlineColor = color
                end
                return
            end

            RemoveHighlight(player)

            hl = Instance.new("Highlight")
            hl.Name = "MM2_Role_ESP"
            hl.Adornee = char
            hl.FillColor = color
            hl.FillTransparency = 0.5
            hl.OutlineColor = color
            hl.OutlineTransparency = 0
            hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            hl.Parent = char
            Highlights[player] = hl
        end

        local function ClearAll()
            local list = {}
            for player in pairs(Highlights) do
                table.insert(list, player)
            end
            for _, player in ipairs(list) do
                RemoveHighlight(player)
            end
        end

        local Toggle = S.ESP:AddToggle("MM2_ESP_Toggle", {
            Title = L("Role ESP", "Role ESP"),
            Description = L("แดง = Murderer, น้ำเงิน = Sheriff, เขียว = Innocent", "Red = Murderer, Blue = Sheriff, Green = Innocent"),
            Default = false
        })

        Toggle:OnChanged(function(state)
            ESPEnabled = state == true
            if ESPEnabled then
                FetchRoles()
            else
                ClearAll()
            end
        end)

        local InnocentToggle = S.ESP:AddToggle("MM2_ESP_Innocent", {
            Title = L("แสดง Innocent (สีเขียว) ด้วย", "Also show Innocents (green)"),
            Description = L("ปิดเพื่อเห็นแค่ Murderer / Sheriff", "Turn off to highlight only Murderer / Sheriff"),
            Default = true
        })

        InnocentToggle:OnChanged(function(state)
            ShowInnocent = state == true
        end)

        TrackConnection(Players.PlayerRemoving:Connect(function(player)
            RemoveHighlight(player)
            RoleData[player.Name] = nil
        end))

        task.spawn(function()
            while not IsUnloaded() do
                if ESPEnabled then
                    if os.clock() - LastFetch >= FETCH_INTERVAL then
                        FetchRoles()
                    end
                    for _, player in ipairs(Players:GetPlayers()) do
                        if player ~= LocalPlayer then
                            pcall(UpdatePlayer, player)
                        end
                    end
                end
                task.wait(Iv(0.5))
            end
        end)

        RegisterCleanup(function()
            ESPEnabled = false
            ClearAll()
        end)
    end

    -- ==========================================
    -- Visual: Distance indicator
    -- ==========================================

    do
        local Enabled = false
        local ShowName = false
        local Cache = {}
        local Running = false

        local function DistColor(d)
            if d <= 10 then
                return Color3.fromRGB(255, 50, 50)
            elseif d <= 25 then
                return Color3.fromRGB(255, 200, 50)
            end
            return Color3.fromRGB(50, 255, 50)
        end

        local function Remove(player)
            local b = Cache[player]
            if b then
                pcall(function()
                    b:Destroy()
                end)
                Cache[player] = nil
            end
        end

        local function Create(player, head)
            local b = Instance.new("BillboardGui")
            b.Name = "MM2_Distance_Billboard"
            b.Size = UDim2.new(0, 90, 0, 36)
            b.StudsOffset = Vector3.new(0, 2.8, 0)
            b.AlwaysOnTop = true
            b.Adornee = head
            b.Parent = head

            local l = Instance.new("TextLabel")
            l.Name = "DistanceLabel"
            l.Size = UDim2.new(1, 0, 1, 0)
            l.BackgroundTransparency = 1
            l.TextColor3 = Color3.new(1, 1, 1)
            l.TextStrokeTransparency = 0
            l.TextScaled = true
            l.Font = Enum.Font.GothamBold
            l.Text = ""
            l.Parent = b

            Cache[player] = b
            return b
        end

        local function Update(player)
            local char = player.Character
            local head = char and char:FindFirstChild("Head")
            local myRoot = GetRoot()
            if not head or not myRoot then
                Remove(player)
                return
            end

            local b = Cache[player]
            if not b or not b.Parent or b.Adornee ~= head then
                Remove(player)
                b = Create(player, head)
            end

            local label = b:FindFirstChild("DistanceLabel")
            if not label then
                Remove(player)
                return
            end

            local d = (head.Position - myRoot.Position).Magnitude
            local text = string.format("%dm", math.floor(d + 0.5))
            if ShowName then
                text = player.DisplayName .. "\n" .. text
            end
            if label.Text ~= text then
                label.Text = text
            end
            label.TextColor3 = DistColor(d)
        end

        local function ClearAll()
            local list = {}
            for player in pairs(Cache) do
                table.insert(list, player)
            end
            for _, player in ipairs(list) do
                Remove(player)
            end
        end

        local function StartLoop()
            if Running then
                return
            end
            Running = true
            task.spawn(function()
                while Enabled and not IsUnloaded() do
                    for _, player in ipairs(Players:GetPlayers()) do
                        if player ~= LocalPlayer then
                            pcall(Update, player)
                        end
                    end
                    task.wait(Iv(0.2))
                end
                Running = false
            end)
        end

        local Toggle = S.Info:AddToggle("MM2_Distance_Toggle", {
            Title = L("แสดงระยะห่าง", "Show distance"),
            Default = false
        })

        local NameToggle = S.Info:AddToggle("MM2_Distance_Name", {
            Title = L("แสดงชื่อผู้เล่นพร้อมระยะ", "Show player names"),
            Default = false
        })

        Toggle:OnChanged(function(state)
            Enabled = state == true
            if Enabled then
                StartLoop()
            else
                ClearAll()
            end
        end)

        NameToggle:OnChanged(function(state)
            ShowName = state == true
        end)

        TrackConnection(Players.PlayerRemoving:Connect(Remove))

        RegisterCleanup(function()
            Enabled = false
            ClearAll()
        end)
    end

    -- ==========================================
    -- Visual: Round alerts
    -- ==========================================

    do
        local Enabled = false
        local LastMurderer, LastSheriff, LastRole = nil, nil, nil
        local HadDrop = false

        local Toggle = S.Alert:AddToggle("MM2_Notifier", {
            Title = L("แจ้งเตือน Role / ปืนตกพื้น", "Role / gun-drop alerts"),
            Description = L("แจ้งชื่อ Murderer, Sheriff, role ของคุณ และตอนปืนตก", "Announces Murderer, Sheriff, your role and gun drops"),
            Default = false
        })

        Toggle:OnChanged(function(state)
            Enabled = state == true
            LastMurderer, LastSheriff, LastRole = nil, nil, nil
            HadDrop = false
        end)

        task.spawn(function()
            while not IsUnloaded() do
                if Enabled then
                    local m = GetMurderer()
                    local s = GetSheriff()
                    local mName = m and m.Name or nil
                    local sName = s and s.Name or nil

                    if mName ~= LastMurderer then
                        if mName then
                            Notify("Murderer", mName, 5, "error")
                        end
                        LastMurderer = mName
                    end
                    if sName ~= LastSheriff then
                        if sName then
                            Notify("Sheriff", sName, 5, "info")
                        end
                        LastSheriff = sName
                    end

                    local myRole = nil
                    if HasItem(LocalPlayer, "Knife") then
                        myRole = "Murderer"
                    elseif HasItem(LocalPlayer, "Gun") then
                        myRole = "Sheriff"
                    end
                    if myRole ~= LastRole then
                        if myRole then
                            Notify(L("role ของคุณ", "Your role"), myRole, 5, myRole == "Murderer" and "error" or "info")
                        end
                        LastRole = myRole
                    end

                    local dropExists = GetGunDropPart() ~= nil
                    if dropExists and not HadDrop then
                        Notify(L("ปืนตกพื้น!", "Gun dropped!"), L("Sheriff ตายแล้ว", "The Sheriff died"), 4, "warn")
                    end
                    HadDrop = dropExists
                end
                task.wait(Iv(1))
            end
        end)
    end

    -- ==========================================
    -- Player: Movement
    -- ==========================================

    do
        local SpeedEnabled = false
        local Multiplier = 2
        local SpeedStates = setmetatable({}, { __mode = "k" })
        local SpeedConn = nil

        local FlySpeed = 60
        local FlyConn, FlyBV, FlyBG = nil, nil, nil

        local InfJump = false
        local JumpValue = 80
        local JumpConn = nil
        local JumpSaved = setmetatable({}, { __mode = "k" })

        local ClickTP = false
        local AntiFling = false
        local AntiVoid = false
        local LastSafe = nil
        local FlingParts = {}

        -- Speed
        local function ApplySpeed(h)
            local s = SpeedStates[h]
            if not s then
                s = { base = h.WalkSpeed, last = nil }
                SpeedStates[h] = s
            end
            if s.last == nil or math.abs(h.WalkSpeed - s.last) > 0.01 then
                s.base = h.WalkSpeed
            end
            local target = s.base * Multiplier
            h.WalkSpeed = target
            s.last = target
        end

        local function ResetSpeed()
            for h, s in pairs(SpeedStates) do
                if h.Parent then
                    pcall(function()
                        h.WalkSpeed = s.base
                    end)
                end
            end
            table.clear(SpeedStates)
        end

        local function StopSpeed()
            Disconnect(SpeedConn)
            SpeedConn = nil
            ResetSpeed()
        end

        -- Fly
        local function StopFly()
            Disconnect(FlyConn)
            FlyConn = nil
            if FlyBV then
                pcall(function()
                    FlyBV:Destroy()
                end)
                FlyBV = nil
            end
            if FlyBG then
                pcall(function()
                    FlyBG:Destroy()
                end)
                FlyBG = nil
            end
            local h = GetHumanoid()
            if h then
                pcall(function()
                    h.PlatformStand = false
                end)
            end
        end

        local function StartFly()
            StopFly()
            FlyConn = RunService.Heartbeat:Connect(function()
                local root, hum, cam = GetRoot(), GetHumanoid(), GetCamera()
                if not root or not hum or hum.Health <= 0 or not cam then
                    return
                end

                if not FlyBV or FlyBV.Parent ~= root then
                    if FlyBV then
                        pcall(function()
                            FlyBV:Destroy()
                        end)
                    end
                    if FlyBG then
                        pcall(function()
                            FlyBG:Destroy()
                        end)
                    end

                    FlyBV = Instance.new("BodyVelocity")
                    FlyBV.Name = "DARK_HUB_FlyVelocity"
                    FlyBV.MaxForce = Vector3.new(1e7, 1e7, 1e7)
                    FlyBV.P = 16000
                    FlyBV.Velocity = Vector3.zero
                    FlyBV.Parent = root

                    FlyBG = Instance.new("BodyGyro")
                    FlyBG.Name = "DARK_HUB_FlyGyro"
                    FlyBG.MaxTorque = Vector3.new(1e7, 1e7, 1e7)
                    FlyBG.P = 12000
                    FlyBG.D = 600
                    FlyBG.CFrame = root.CFrame
                    FlyBG.Parent = root

                    hum.PlatformStand = true
                end

                local md = hum.MoveDirection
                local rel = cam.CFrame:VectorToObjectSpace(md)
                local move = cam.CFrame.LookVector * -rel.Z + cam.CFrame.RightVector * rel.X
                if move.Magnitude > 0.01 then
                    move = move.Unit * math.min(1, md.Magnitude)
                end

                local vert = 0
                if UserInputService:IsKeyDown(Enum.KeyCode.Space) or hum.Jump then
                    vert = FlySpeed
                end
                if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then
                    vert = -FlySpeed
                end

                FlyBV.Velocity = move * FlySpeed + Vector3.new(0, vert, 0)

                local look = cam.CFrame.LookVector
                local flat = Vector3.new(look.X, 0, look.Z)
                if flat.Magnitude > 0.05 then
                    FlyBG.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
                end
            end)
        end

        -- Jump power
        local function RestoreJump()
            for h, s in pairs(JumpSaved) do
                if h.Parent then
                    pcall(function()
                        h.UseJumpPower = s.use
                        h.JumpPower = s.power
                    end)
                end
            end
            table.clear(JumpSaved)
        end

        local function StopJump()
            Disconnect(JumpConn)
            JumpConn = nil
            RestoreJump()
        end

        local function StartJump()
            Disconnect(JumpConn)
            JumpConn = RunService.Heartbeat:Connect(function()
                local h = GetHumanoid()
                if not h then
                    return
                end
                if not JumpSaved[h] then
                    JumpSaved[h] = { use = h.UseJumpPower, power = h.JumpPower }
                end
                if not h.UseJumpPower then
                    h.UseJumpPower = true
                end
                if h.JumpPower ~= JumpValue then
                    h.JumpPower = JumpValue
                end
            end)
        end

        -- UI: Movement
        local SpeedToggle = S.Move:AddToggle("MM2_Speed_Toggle", {
            Title = L("วิ่งไว", "Speed boost"),
            Description = L("เซิร์ฟเวอร์อ่านค่า WalkSpeed ได้ เสี่ยงโดนเตะ แนะนำ 1.5-2 เท่า", "Server can read WalkSpeed - risky. Keep it 1.5-2x"),
            Default = false
        })

        local SpeedSlider = S.Move:AddSlider("MM2_Speed_Slider", {
            Title = L("ระดับความเร็ว (เท่า)", "Speed multiplier"),
            Default = 2,
            Min = 1,
            Max = 10,
            Rounding = 1
        })

        SpeedSlider:OnChanged(function(value)
            Multiplier = math.clamp(tonumber(value) or 2, 1, 10)
        end)

        SpeedToggle:OnChanged(function(state)
            SpeedEnabled = state == true
            if SpeedEnabled then
                Disconnect(SpeedConn)
                SpeedConn = RunService.Heartbeat:Connect(function()
                    local h = GetHumanoid()
                    if h and h.Health > 0 then
                        ApplySpeed(h)
                    end
                end)
            else
                StopSpeed()
            end
        end)

        local FlyToggle = S.Move:AddToggle("MM2_Fly", {
            Title = L("บิน (Fly)  [ปุ่ม F]", "Fly  [F key]"),
            Description = L("เดิน/จอยสติ๊ก = ไปทางกล้อง (ก้มกล้อง = ลง, เงยกล้อง = ขึ้น), Space/กระโดด = ขึ้น, Shift = ลง", "Move = follow camera (look down = descend, look up = ascend), Space/Jump = up, Shift = down"),
            Default = false
        })

        local FlySlider = S.Move:AddSlider("MM2_FlySpeed", {
            Title = L("ความเร็วบิน", "Fly speed"),
            Default = 60,
            Min = 20,
            Max = 150,
            Rounding = 0
        })

        FlySlider:OnChanged(function(v)
            FlySpeed = math.clamp(tonumber(v) or 60, 20, 150)
        end)

        FlyToggle:OnChanged(function(state)
            if state == true then
                pcall(function()
                    if Options.MM2_CoinFarm_Toggle and Options.MM2_CoinFarm_Toggle.Value then
                        Options.MM2_CoinFarm_Toggle:SetValue(false)
                    end
                end)
                StartFly()
            else
                StopFly()
            end
        end)

        local NoclipToggle = S.Move:AddToggle("MM2_Noclip", {
            Title = L("ทะลุกำแพง (Noclip)  [ปุ่ม N]", "Noclip  [N key]"),
            Default = false
        })

        NoclipToggle:OnChanged(function(state)
            SetNoclip("user", state == true)
        end)

        -- UI: Jump
        local InfJumpToggle = S.Jump:AddToggle("MM2_InfJump", {
            Title = L("กระโดดไม่จำกัด", "Infinite jump"),
            Default = false
        })

        InfJumpToggle:OnChanged(function(state)
            InfJump = state == true
        end)

        local JumpToggle = S.Jump:AddToggle("MM2_JumpToggle", {
            Title = L("ปรับแรงกระโดด", "Custom jump power"),
            Default = false
        })

        local JumpSlider = S.Jump:AddSlider("MM2_JumpSlider", {
            Title = L("แรงกระโดด", "Jump power"),
            Default = 80,
            Min = 50,
            Max = 250,
            Rounding = 0
        })

        JumpSlider:OnChanged(function(v)
            JumpValue = math.clamp(tonumber(v) or 80, 50, 250)
        end)

        JumpToggle:OnChanged(function(state)
            if state == true then
                StartJump()
            else
                StopJump()
            end
        end)

        -- UI: Safety
        local AntiFlingToggle = S.Safety:AddToggle("MM2_AntiFling", {
            Title = L("Anti-Fling (กันโดนเหวี่ยง)", "Anti-Fling"),
            Description = L("ปิดการชนผู้เล่นอื่น และหยุดแรงหมุน/ความเร็วผิดปกติ", "Disables collision with others and cancels abnormal spin/velocity"),
            Default = true
        })

        AntiFlingToggle:OnChanged(function(state)
            AntiFling = state == true
        end)

        local AntiVoidToggle = S.Safety:AddToggle("MM2_AntiVoid", {
            Title = L("Anti-Void (กันตกแมพ)", "Anti-Void"),
            Description = L("วาร์ปกลับจุดยืนล่าสุดถ้าตกใต้แมพ", "Returns you to your last safe spot if you fall under the map"),
            Default = true
        })

        AntiVoidToggle:OnChanged(function(state)
            AntiVoid = state == true
        end)

        -- UI: Utility
        local ClickTPToggle = S.Utility:AddToggle("MM2_ClickTP", {
            Title = L("Alt + คลิก = วาร์ปไปจุดที่คลิก", "Alt + Click teleport"),
            Default = false
        })

        ClickTPToggle:OnChanged(function(state)
            ClickTP = state == true
        end)

        S.Utility:AddButton({
            Title = L("รีเซ็ตตัวละคร", "Reset character"),
            Callback = function()
                local h = GetHumanoid()
                if h then
                    h.Health = 0
                end
            end
        })

        -- Anti-Fling: cache รายการชิ้นส่วน ไม่วนใหม่ทุกเฟรม
        task.spawn(function()
            while not IsUnloaded() do
                if AntiFling then
                    local list = {}
                    for _, p in ipairs(Players:GetPlayers()) do
                        if p ~= LocalPlayer and p.Character then
                            for _, part in ipairs(p.Character:GetChildren()) do
                                if part:IsA("BasePart") then
                                    list[#list + 1] = part
                                end
                            end
                        end
                    end
                    FlingParts = list
                end
                task.wait(1)
            end
        end)

        TrackConnection(RunService.Stepped:Connect(function()
            if not AntiFling then
                return
            end

            local list = FlingParts
            for i = 1, #list do
                local part = list[i]
                if part.Parent and part.CanCollide then
                    part.CanCollide = false
                end
            end

            local root = GetRoot()
            if root then
                if root.AssemblyAngularVelocity.Magnitude > 40 or root.AssemblyLinearVelocity.Magnitude > 300 then
                    root.AssemblyAngularVelocity = Vector3.zero
                    root.AssemblyLinearVelocity = Vector3.zero
                end
            end
        end))

        -- Anti-Void
        task.spawn(function()
            while not IsUnloaded() do
                if AntiVoid then
                    local root, hum = GetRoot(), GetHumanoid()
                    if root and hum and hum.Health > 0 then
                        local voidY = Workspace.FallenPartsDestroyHeight + 80
                        if root.Position.Y < voidY then
                            if LastSafe then
                                TeleportTo(LastSafe + Vector3.new(0, 4, 0))
                            end
                        elseif hum.FloorMaterial ~= Enum.Material.Air then
                            LastSafe = root.CFrame
                        end
                    end
                end
                task.wait(Iv(0.3))
            end
        end)

        TrackConnection(UserInputService.JumpRequest:Connect(function()
            if InfJump then
                local h = GetHumanoid()
                if h then
                    pcall(function()
                        h:ChangeState(Enum.HumanoidStateType.Jumping)
                    end)
                end
            end
        end))

        local mouse = LocalPlayer:GetMouse()
        TrackConnection(mouse.Button1Down:Connect(function()
            if ClickTP and UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt) and mouse.Hit then
                TeleportTo(CFrame.new(mouse.Hit.Position + Vector3.new(0, 3, 0)))
            end
        end))

        TrackConnection(UserInputService.InputBegan:Connect(function(input, processed)
            if processed or UserInputService:GetFocusedTextBox() then
                return
            end
            local opt = nil
            if input.KeyCode == Enum.KeyCode.F then
                opt = Options.MM2_Fly
            elseif input.KeyCode == Enum.KeyCode.N then
                opt = Options.MM2_Noclip
            end
            if opt then
                pcall(function()
                    opt:SetValue(not opt.Value)
                end)
            end
        end))

        RegisterCleanup(function()
            StopFly()
            StopSpeed()
            StopJump()
            SetNoclip("user", false)
            AntiFling = false
            AntiVoid = false
            InfJump = false
        end)
    end

    -- ==========================================
    -- Combat
    -- ==========================================

    do

        local KillAura = false
        local KillRange = 12
        local LastStab = 0
        local KillAllBusy = false

        local HitboxEnabled = false
        local HitboxSize = 8
        local HitboxOriginal = setmetatable({}, { __mode = "k" })

        local function StabTarget(knife, target)
            local tRoot = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
            if not tRoot then
                return
            end

            pcall(function()
                local stab = knife:FindFirstChild("Stab")
                if stab and stab:IsA("RemoteEvent") then
                    stab:FireServer("Slash")
                end
            end)

            pcall(function()
                knife:Activate()
            end)

            local handle = knife:FindFirstChild("Handle")
            if handle and type(firetouchinterest) == "function" then
                pcall(firetouchinterest, handle, tRoot, 0)
                pcall(firetouchinterest, handle, tRoot, 1)
            end
        end

        local function KillAllNow()
            if KillAllBusy then
                return
            end
            local knife = FindTool("Knife")
            if not knife then
                Notify("DARK HUB", L("คุณไม่ใช่ Murderer (ไม่มีมีด)", "You are not the Murderer (no knife)"), 3, "warn")
                return
            end

            KillAllBusy = true
            local root = GetRoot()
            local origin = root and root.CFrame
            EquipTool(knife)

            for _, p in ipairs(Players:GetPlayers()) do
                if IsAlive(p) and p ~= LocalPlayer then
                    if not GetRoot() then
                        break
                    end
                    TeleportTo(p.Character.HumanoidRootPart.CFrame * CFrame.new(0, 0, 2.5))
                    task.wait(0.12)
                    StabTarget(knife, p)
                    task.wait(0.25)
                end
            end

            if origin then
                TeleportTo(origin)
            end
            KillAllBusy = false
        end

        local function RestoreHitboxes()
            for root, o in pairs(HitboxOriginal) do
                if root.Parent then
                    pcall(function()
                        root.Size = o.size
                        root.Transparency = o.transparency
                        root.CanCollide = o.collide
                    end)
                end
            end
            table.clear(HitboxOriginal)
        end

        -- Murderer
        local AuraToggle = S.Murderer:AddToggle("MM2_KillAura", {
            Title = "Kill Aura",
            Description = L("ใช้เมื่อคุณมีมีด แทงคนในระยะอัตโนมัติ", "Needs the knife. Stabs players in range automatically"),
            Default = false
        })

        AuraToggle:OnChanged(function(state)
            KillAura = state == true
        end)

        local AuraSlider = S.Murderer:AddSlider("MM2_KillRange", {
            Title = L("ระยะ Kill Aura", "Kill Aura range"),
            Default = 12,
            Min = 5,
            Max = 30,
            Rounding = 0
        })

        AuraSlider:OnChanged(function(v)
            KillRange = math.clamp(tonumber(v) or 12, 5, 30)
        end)

        S.Murderer:AddButton({
            Title = L("Kill All (วาร์ปแทงทีละคนแล้วกลับ)", "Kill All (teleport-stab, then return)"),
            Callback = function()
                task.spawn(KillAllNow)
            end
        })

        -- Hitbox
        local HitboxToggle = S.Hitbox:AddToggle("MM2_Hitbox", {
            Title = L("ขยาย Hitbox ผู้เล่นอื่น", "Expand enemy hitbox"),
            Description = L("แก้ไขฝั่งเราเท่านั้น เซิร์ฟเวอร์อาจไม่นับ", "Client-side only - the server may ignore it"),
            Default = false
        })

        local HitboxSlider = S.Hitbox:AddSlider("MM2_HitboxSize", {
            Title = L("ขนาด Hitbox", "Hitbox size"),
            Default = 8,
            Min = 3,
            Max = 20,
            Rounding = 0
        })

        HitboxSlider:OnChanged(function(v)
            HitboxSize = math.clamp(tonumber(v) or 8, 3, 20)
        end)

        HitboxToggle:OnChanged(function(state)
            HitboxEnabled = state == true
            if not HitboxEnabled then
                RestoreHitboxes()
            end
        end)

        task.spawn(function()
            while not IsUnloaded() do
                if KillAura and not KillAllBusy and os.clock() - LastStab >= 0.4 then
                    local knife = FindTool("Knife")
                    local root = GetRoot()
                    if knife and root and IsAlive(LocalPlayer) then
                        local targets = {}
                        for _, p in ipairs(Players:GetPlayers()) do
                            if p ~= LocalPlayer and IsAlive(p) then
                                local d = (p.Character.HumanoidRootPart.Position - root.Position).Magnitude
                                if d <= KillRange then
                                    table.insert(targets, p)
                                end
                            end
                        end
                        if #targets > 0 then
                            EquipTool(knife)
                            for _, p in ipairs(targets) do
                                StabTarget(knife, p)
                            end
                            LastStab = os.clock()
                        end
                    end
                end
                task.wait(Iv(0.12))
            end
        end)

        task.spawn(function()
            while not IsUnloaded() do
                if HitboxEnabled then
                    for _, p in ipairs(Players:GetPlayers()) do
                        if p ~= LocalPlayer and IsAlive(p) then
                            local r = p.Character.HumanoidRootPart
                            if HitboxOriginal[r] == nil then
                                HitboxOriginal[r] = {
                                    size = r.Size,
                                    transparency = r.Transparency,
                                    collide = r.CanCollide
                                }
                            end
                            r.Size = Vector3.new(HitboxSize, HitboxSize, HitboxSize)
                            r.Transparency = 0.75
                            r.CanCollide = false
                        end
                    end
                end
                task.wait(Iv(0.5))
            end
        end)

        RegisterCleanup(function()
            KillAura = false
            HitboxEnabled = false
            RestoreHitboxes()
        end)
    end

    -- ==========================================
    -- Farm: Coin farm
    -- ==========================================

    do
        local FarmEnabled = false
        local RunId = 0
        local Mode = Persist.FarmMode
        if Mode ~= "glide" and Mode ~= "path" then
            Mode = "walk"
        end
        local GlideSpeed = 28
        local Humanize = true
        local TouchAssist = false
        local LimitEnabled = true
        local BagLimit = 40
        local AvoidMurderer = true

        -- ตัวนับภายใน (ใช้กับระบบหยุดเมื่อครบจำนวน ไม่แสดงบนหน้าจอ)
        local Collected = 0
        local LastCoinSeen = os.clock()
        local BagNotified = false

        local CoinList = {}
        local DeepList = {}
        local FallbackContainer = nil
        local lastFallback, lastDeepScan = 0, 0
        local Ignored = setmetatable({}, { __mode = "k" })
        local HasTouch = type(firetouchinterest) == "function"

        -- ตัวควบคุมการเคลื่อนที่ (ทำงานทุก Heartbeat)
        local Target = nil      -- ตำแหน่งเหรียญที่กำลังไป
        local HoldCF = nil      -- ล็อกตำแหน่งตอนพัก (โหมดเลื่อน) กันตกทะลุพื้น
        local MoveConn = nil
        local jitter, jitterT = 1, 0
        local lastGroundY, airTime = nil, 0

        -- ---------- coin list ----------

        local function RefreshCoins()
            local map = GetMapModel(true)
            local container = map and map:FindFirstChild("CoinContainer")

            if not container and os.clock() - lastFallback > 3 then
                lastFallback = os.clock()
                FallbackContainer = Workspace:FindFirstChild("CoinContainer", true)
            end
            container = container or FallbackContainer

            if container and container.Parent then
                local list = {}
                for _, c in ipairs(container:GetChildren()) do
                    local part = PartOf(c)
                    if part then
                        list[#list + 1] = part
                    end
                end
                CoinList = list
                return
            end

            -- ไม่มี CoinContainer: หา Coin_Server ในแมพ (สแกนไม่ถี่)
            if map and os.clock() - lastDeepScan > 3 then
                lastDeepScan = os.clock()
                local list = {}
                for _, d in ipairs(map:GetDescendants()) do
                    if d.Name == "Coin_Server" and d:IsA("BasePart") then
                        list[#list + 1] = d
                    end
                end
                DeepList = list
            end
            CoinList = map and DeepList or {}
        end

        local function MarkTried(coin)
            local rec = Ignored[coin]
            local tries = (rec and rec.tries or 0) + 1
            Ignored[coin] = {
                untilTime = os.clock() + (tries >= 3 and 30 or 1.2),
                tries = tries
            }
        end

        -- เลือกเหรียญแบบมองล่วงหน้า 1 ก้าว (ลดการเดินวนกลับไปกลับมา)
        local function PickCoin(origin, avoidPos)
            local now = os.clock()
            local cands = {}
            for i = 1, #CoinList do
                local c = CoinList[i]
                if c.Parent then
                    local rec = Ignored[c]
                    if not rec or rec.untilTime <= now then
                        if not (avoidPos and (c.Position - avoidPos).Magnitude < 22) then
                            cands[#cands + 1] = c
                        end
                    end
                end
            end
            if #cands == 0 then
                return nil
            end

            local best, bestScore = nil, nil
            for i = 1, #cands do
                local p = cands[i].Position
                local d1 = (p - origin).Magnitude
                local d2 = math.huge
                for j = 1, #cands do
                    if j ~= i then
                        local d = (cands[j].Position - p).Magnitude
                        if d < d2 then
                            d2 = d
                        end
                    end
                end
                if d2 == math.huge then
                    d2 = 0
                end
                local score = d1 + 0.35 * d2
                if not bestScore or score < bestScore then
                    best, bestScore = cands[i], score
                end
            end
            return best
        end

        -- ---------- movement controller ----------

        local function StopMover()
            Disconnect(MoveConn)
            MoveConn = nil
            Target, HoldCF = nil, nil
            lastGroundY, airTime = nil, 0
        end

        local function StartMover()
            if MoveConn then
                return
            end

            MoveConn = RunService.Heartbeat:Connect(function(dt)
                if not FarmEnabled or Busy.grab then
                    return
                end

                local root, hum = GetRoot(), GetHumanoid()
                if not root or not hum or hum.Health <= 0 then
                    Target, HoldCF = nil, nil
                    return
                end
                dt = math.min(dt, 0.1)

                -- ถ้าเกมวาร์ปเรา (เช่น กลับ Lobby) ให้ปล่อยการล็อกทันที
                if HoldCF and (root.Position - HoldCF.Position).Magnitude > 15 then
                    Target, HoldCF = nil, nil
                    return
                end

                if Mode == "glide" then
                    if Target then
                        local off = Target - root.Position
                        local dist = off.Magnitude
                        if dist > 0.4 then
                            jitterT = jitterT - dt
                            if jitterT <= 0 then
                                jitterT = 0.4 + math.random() * 0.6
                                jitter = Humanize and (0.88 + math.random() * 0.24) or 1
                            end

                            local step = math.min(GlideSpeed * jitter * dt, dist)
                            local newPos = root.Position + off.Unit * step
                            local flat = Vector3.new(off.X, 0, off.Z)
                            local cf
                            if flat.Magnitude > 0.05 then
                                cf = CFrame.lookAt(newPos, newPos + flat)
                            else
                                cf = CFrame.new(newPos)
                            end
                            root.CFrame = cf
                            HoldCF = cf
                        elseif HoldCF then
                            root.CFrame = HoldCF
                        end
                    elseif HoldCF then
                        root.CFrame = HoldCF
                    end

                    if Target or HoldCF then
                        root.AssemblyLinearVelocity = Vector3.zero
                        root.AssemblyAngularVelocity = Vector3.zero
                    end

                elseif Mode == "walk" then
                    if Target then
                        local off = Target - root.Position
                        local flat = Vector3.new(off.X, 0, off.Z)
                        local dy = (Target.Y + 1.5) - root.Position.Y

                        if math.abs(dy) > 3.5 then
                            -- เหรียญอยู่คนละชั้น: ช่วยขึ้น/ลงทะลุพื้น-เพดาน
                            lastGroundY, airTime = nil, 0
                            local vy = math.sign(dy) * math.min(26, math.abs(dy) * 4 + 8)
                            local ws = math.max(hum.WalkSpeed, 8)
                            local h = Vector3.zero
                            if flat.Magnitude > 1.2 then
                                h = flat.Unit * ws
                            end
                            root.AssemblyLinearVelocity = Vector3.new(h.X, vy, h.Z)
                        else
                            -- เดินปกติ: ถ้าตกทะลุพื้นให้ดึงกลับระดับพื้นล่าสุด
                            if hum.FloorMaterial ~= Enum.Material.Air then
                                lastGroundY = root.Position.Y
                                airTime = 0
                            else
                                airTime = airTime + dt
                                if airTime > 0.45 and lastGroundY and root.AssemblyLinearVelocity.Y < -8 then
                                    root.CFrame = CFrame.new(root.Position.X, lastGroundY, root.Position.Z)
                                        * (root.CFrame - root.CFrame.Position)
                                    root.AssemblyLinearVelocity = Vector3.zero
                                    airTime = 0
                                end
                            end
                        end
                    else
                        airTime = 0
                    end
                end
            end)
        end

        -- โหมดเดินตามเส้นทางจริง (Pathfinding ไม่ทะลุกำแพง)
        local function WalkPath(coin, alive)
            local root, hum = GetRoot(), GetHumanoid()
            if not root or not hum then
                return false
            end

            local path = PathfindingService:CreatePath({
                AgentRadius = 2,
                AgentHeight = 5,
                AgentCanJump = true,
                WaypointSpacing = 8
            })

            local okPath = pcall(function()
                path:ComputeAsync(root.Position, coin.Position)
            end)

            local function WalkPoint(point, timeout, stopDist)
                hum:MoveTo(point)
                local t0 = os.clock()
                while alive() and coin.Parent do
                    root = GetRoot()
                    if not root then
                        return false
                    end
                    local d = Vector3.new(root.Position.X - point.X, 0, root.Position.Z - point.Z).Magnitude
                    if d < stopDist or os.clock() - t0 > timeout then
                        return d < stopDist + 2
                    end
                    task.wait(0.06)
                end
                return false
            end

            if okPath and path.Status == Enum.PathStatus.Success then
                local wps = path:GetWaypoints()
                for i = 2, #wps do
                    if not alive() or not coin.Parent then
                        return false
                    end
                    local wp = wps[i]
                    if wp.Action == Enum.PathWaypointAction.Jump then
                        hum.Jump = true
                    end
                    WalkPoint(wp.Position, 3, 3)
                end
            end

            return WalkPoint(coin.Position, 2.5, 2)
        end

        -- ไปหาเหรียญ 1 เหรียญ คืนค่า true ถ้าไปถึง
        local function Reach(coin, alive)
            if Mode == "path" then
                SetNoclip("farm", false)
                Target, HoldCF = nil, nil
                return WalkPath(coin, alive)
            end

            SetNoclip("farm", true)
            StartMover()

            local started = os.clock()
            local bestDist, lastImprove = math.huge, os.clock()
            local lastMoveCmd = 0
            local arrived = false

            while alive() and coin.Parent do
                local root, hum = GetRoot(), GetHumanoid()
                if not root or not hum then
                    break
                end

                local cpos = coin.Position
                Target = cpos
                local off = cpos - root.Position
                local flat = Vector3.new(off.X, 0, off.Z).Magnitude
                local dist = off.Magnitude

                if Mode == "glide" then
                    arrived = dist < 1.0
                else
                    local dy = math.abs((cpos.Y + 1.5) - root.Position.Y)
                    arrived = flat < 1.8 and dy < 4
                    if os.clock() - lastMoveCmd > 0.2 then
                        lastMoveCmd = os.clock()
                        hum:MoveTo(Vector3.new(cpos.X, root.Position.Y, cpos.Z))
                    end
                end

                if arrived then
                    break
                end

                if dist < bestDist - 0.6 then
                    bestDist = dist
                    lastImprove = os.clock()
                end
                -- ติดค้าง 3 วินาที หรือนานเกิน 30 วินาที ให้ข้ามเหรียญนี้
                if os.clock() - lastImprove > 3 or os.clock() - started > 30 then
                    break
                end

                task.wait(0.03)
            end

            Target = nil
            if Mode == "walk" then
                local root, hum = GetRoot(), GetHumanoid()
                if root and hum then
                    pcall(function()
                        hum:MoveTo(root.Position)
                    end)
                end
            end
            return arrived
        end

        -- ---------- main loop ----------

        local function FarmLoop(runId)
            local coinsSinceBreak = 0
            local lastScan = 0

            local function Alive()
                if not FarmEnabled or runId ~= RunId or IsUnloaded() or Busy.grab then
                    return false
                end
                local c = LocalPlayer.Character
                local h = c and c:FindFirstChildOfClass("Humanoid")
                return h ~= nil and h.Health > 0 and c:FindFirstChild("HumanoidRootPart") ~= nil
            end

            while FarmEnabled and runId == RunId and not IsUnloaded() do
                if Busy.grab then
                    -- กำลังเก็บปืน: หยุดฟาร์มชั่วคราว ไม่ให้ดึงตัวละครออกจากปืน
                    Target, HoldCF = nil, nil
                    task.wait(0.1)
                elseif not Alive() then
                    Target, HoldCF = nil, nil
                    SetNoclip("farm", false)
                    task.wait(0.5)
                else
                    if os.clock() - lastScan > 1 then
                        RefreshCoins()
                        lastScan = os.clock()
                    end

                    local root = GetRoot()
                    local avoidPos = nil
                    if AvoidMurderer and not HasItem(LocalPlayer, "Knife") then
                        local m = GetMurderer()
                        local mr = m and m.Character and m.Character:FindFirstChild("HumanoidRootPart")
                        avoidPos = mr and mr.Position
                    end

                    local coin = root and PickCoin(root.Position, avoidPos)

                    if not coin then
                        Target, HoldCF = nil, nil
                        SetNoclip("farm", false)
                        if os.clock() - LastCoinSeen > 4 then
                            Collected = 0
                            BagNotified = false
                        end
                        task.wait(Iv(0.35))

                    elseif LimitEnabled and Collected >= BagLimit then
                        Target, HoldCF = nil, nil
                        SetNoclip("farm", false)
                        LastCoinSeen = os.clock()
                        if not BagNotified then
                            BagNotified = true
                            Notify(
                                L("เก็บครบแล้ว", "Bag full"),
                                L("ครบ " .. BagLimit .. " เหรียญ รอรอบถัดไป", "Collected " .. BagLimit .. " coins. Waiting for the next round"),
                                5,
                                "success"
                            )
                        end
                        task.wait(0.6)

                    else
                        LastCoinSeen = os.clock()

                        local arrived = Reach(coin, Alive)

                        if Alive() then
                            if TouchAssist and HasTouch and arrived and coin.Parent then
                                local r = GetRoot()
                                if r then
                                    pcall(function()
                                        firetouchinterest(r, coin, 0)
                                        firetouchinterest(r, coin, 1)
                                    end)
                                end
                            end

                            -- รอให้เหรียญถูกเก็บ (เช็คถี่ๆ เพื่อไม่เสียเวลา)
                            local t0 = os.clock()
                            local waitMax = 0.4 + (Humanize and math.random() * 0.1 or 0)
                            while coin.Parent and os.clock() - t0 < waitMax and Alive() do
                                task.wait(0.03)
                            end

                            if not coin.Parent then
                                if arrived then
                                    Collected = Collected + 1
                                    coinsSinceBreak = coinsSinceBreak + 1
                                end
                            else
                                MarkTried(coin)
                            end

                            -- จังหวะแบบคน: พักสั้นๆ และพักยาวทุก 6-10 เหรียญ
                            if Humanize then
                                task.wait(0.05 + math.random() * 0.25)
                                if coinsSinceBreak >= math.random(6, 10) then
                                    coinsSinceBreak = 0
                                    task.wait(0.7 + math.random() * 1.0)
                                end
                            end
                        end
                    end
                end
            end

            Target, HoldCF = nil, nil
            SetNoclip("farm", false)
        end

        local FarmToggle

        local function StartFarm()
            if IsUnloaded() then
                return
            end
            FarmEnabled = true
            RunId = RunId + 1
            Collected = 0
            BagNotified = false
            LastCoinSeen = os.clock()
            Target, HoldCF = nil, nil
            local id = RunId

            task.spawn(function()
                local ok, err = xpcall(function()
                    FarmLoop(id)
                end, function(m)
                    return tostring(m)
                end)

                if not ok and id == RunId then
                    FarmEnabled = false
                    StopMover()
                    SetNoclip("farm", false)
                    Notify("Auto Farm", L("หยุดเพราะ error: ", "Stopped on error: ") .. tostring(err), 6, "error")
                    if FarmToggle then
                        pcall(function()
                            FarmToggle:SetValue(false)
                        end)
                    end
                end
            end)
        end

        local function StopFarm()
            FarmEnabled = false
            RunId = RunId + 1
            StopMover()
            SetNoclip("farm", false)
            local h, r = GetHumanoid(), GetRoot()
            if h and r then
                pcall(function()
                    h:MoveTo(r.Position)
                end)
            end
        end

        TrackConnection(LocalPlayer.CharacterAdded:Connect(function()
            Target, HoldCF = nil, nil
            lastGroundY, airTime = nil, 0
        end))

        -- ---------- UI ----------

        FarmToggle = S.Coin:AddToggle("MM2_CoinFarm_Toggle", {
            Title = L("Auto Farm เหรียญ", "Auto farm coins"),
            Description = L("เก็บเหรียญของแมพอัตโนมัติ หยุดเองเมื่อครบ/ไม่มีเหรียญ", "Collects the map's coins and pauses when full / no coins"),
            Default = false
        })

        local ModeValues = {
            L("เดินทะลุกำแพง (เนียน แนะนำ)", "Walk through walls (natural, recommended)"),
            L("เลื่อนเร็ว (ไวสุด เสี่ยงกว่า)", "Glide (fastest, riskier)"),
            L("เดินตามเส้นทางจริง (ไม่ทะลุ)", "Follow real paths (no clipping)")
        }
        local ModeKeys = { "walk", "glide", "path" }
        local ModeIndex = 1
        for i, k in ipairs(ModeKeys) do
            if k == Mode then
                ModeIndex = i
            end
        end

        local ModeDropdown = S.Coin:AddDropdown("MM2_Farm_Mode", {
            Title = L("โหมดการเก็บ", "Farm mode"),
            Description = L("เดินทะลุ = เดินด้วย WalkSpeed ปกติ ตรงไปหาเหรียญ ไม่ติดกำแพง", "Walk = normal WalkSpeed, straight to the coin, ignores walls"),
            Values = ModeValues,
            Multi = false,
            Default = ModeIndex
        })

        ModeDropdown:OnChanged(function(value)
            for i, v in ipairs(ModeValues) do
                if v == value then
                    Mode = ModeKeys[i]
                    Persist.FarmMode = Mode
                    Target, HoldCF = nil, nil
                    if Mode == "path" then
                        SetNoclip("farm", false)
                    end
                end
            end
        end)

        local SpeedSlider = S.Coin:AddSlider("MM2_Farm_Speed", {
            Title = L("ความเร็วเลื่อน (เฉพาะโหมดเลื่อน)", "Glide speed (glide mode only)"),
            Description = L("16-28 ใกล้การเดินปกติ ยิ่งสูงยิ่งเสี่ยง", "16-28 is close to normal walking; higher is riskier"),
            Default = 28,
            Min = 16,
            Max = 80,
            Rounding = 0
        })

        SpeedSlider:OnChanged(function(value)
            GlideSpeed = math.clamp(tonumber(value) or 28, 16, 80)
        end)

        local HumanToggle = S.Coin:AddToggle("MM2_Farm_Humanize", {
            Title = L("สุ่มจังหวะแบบคนเล่น", "Humanize timing"),
            Description = L("พักสั้นๆ สุ่มความเร็ว ลดโอกาสโดนระบบตรวจจับ", "Random short pauses and speed variation"),
            Default = true
        })

        HumanToggle:OnChanged(function(state)
            Humanize = state == true
        end)

        local TouchToggle = S.Coin:AddToggle("MM2_Farm_TouchAssist", {
            Title = L("ช่วยแตะเหรียญ (firetouchinterest)", "Touch assist (firetouchinterest)"),
            Description = L("เปิดเมื่อเก็บไม่ติด แต่เสี่ยงขึ้น", "Enable only if coins are not picked up; riskier"),
            Default = false
        })

        TouchToggle:OnChanged(function(state)
            TouchAssist = state == true
        end)

        local LimitToggle = S.Coin:AddToggle("MM2_Farm_Limit", {
            Title = L("หยุดเมื่อครบจำนวนเหรียญ", "Stop at coin limit"),
            Default = true
        })

        local LimitSlider = S.Coin:AddSlider("MM2_Farm_BagLimit", {
            Title = L("จำนวนเหรียญสูงสุดต่อรอบ", "Max coins per round"),
            Description = L("ปกติ 40 (VIP/gamepass อาจมากกว่า)", "Usually 40 (VIP / gamepass may be higher)"),
            Default = 40,
            Min = 10,
            Max = 60,
            Rounding = 0
        })

        LimitToggle:OnChanged(function(state)
            LimitEnabled = state == true
        end)

        LimitSlider:OnChanged(function(value)
            BagLimit = math.clamp(math.floor((tonumber(value) or 40) + 0.5), 10, 60)
        end)

        local AvoidToggle = S.Coin:AddToggle("MM2_Farm_Avoid", {
            Title = L("หลบ Murderer", "Avoid the Murderer"),
            Description = L("ข้ามเหรียญที่อยู่ใกล้ Murderer (ในระยะ 22 studs)", "Skips coins within 22 studs of the Murderer"),
            Default = true
        })

        AvoidToggle:OnChanged(function(state)
            AvoidMurderer = state == true
        end)

        FarmToggle:OnChanged(function(state)
            if state == true then
                pcall(function()
                    if Options.MM2_Fly and Options.MM2_Fly.Value then
                        Options.MM2_Fly:SetValue(false)
                    end
                end)
                StartFarm()
                Notify("Auto Farm", L("เริ่มทำงานแล้ว", "Started"), 3, "success")
            else
                StopFarm()
            end
        end)

        RegisterCleanup(function()
            StopFarm()
            CoinList = {}
        end)
    end

    -- ==========================================
    -- Farm: Dropped gun
    -- ==========================================

    do
        local AutoGrab = false
        local Grabbing = false
        local LastAttempt = 0

        local TOUCH_NAMES = {
            "HumanoidRootPart", "Head", "LeftFoot", "RightFoot",
            "Left Leg", "Right Leg", "LowerTorso", "UpperTorso", "Torso"
        }
        -- ลองยืนหลายความสูง เผื่อปืนฝังพื้น/ลอย
        local HEIGHTS = { 0, 2.5, -1, 4 }

        -- เช็กว่าจุด pos อยู่ในขอบเขตของแมพ (ใช้แยก Lobby ออกจากแมพรอบเกม)
        local function InsideMap(map, pos)
            local ok, cf, size = pcall(function()
                return map:GetBoundingBox()
            end)
            if not ok or not cf then
                return false
            end
            local rel = cf:PointToObjectSpace(pos)
            local half = size / 2 + Vector3.new(40, 60, 40)
            return math.abs(rel.X) <= half.X
                and math.abs(rel.Y) <= half.Y
                and math.abs(rel.Z) <= half.Z
        end

        -- เช็กว่ารอบเกมกำลังเล่นอยู่ และเราอยู่ในแมพ (ไม่ใช่ Lobby)
        local function IsInRound(dropPart)
            local map = GetMapModel()
            if not map then
                return false
            end

            local root = GetRoot()
            if not root or not InsideMap(map, root.Position) then
                return false
            end

            -- ต้องมี Murderer ถึงถือว่ารอบเริ่มแล้ว
            if not (GetMurderer() or HasItem(LocalPlayer, "Knife")) then
                return false
            end

            -- ปืนต้องอยู่ในแมพของรอบนี้
            if dropPart and not InsideMap(map, dropPart.Position) then
                return false
            end

            return true
        end

        local function GrabGun()
            if Grabbing then
                return false, "busy"
            end

            local char = GetCharacter()
            local root = GetRoot()
            local hum = GetHumanoid()
            if not char or not root or not hum or hum.Health <= 0 then
                return false, "no_char"
            end
            if HasItem(LocalPlayer, "Gun") then
                return false, "has_gun"
            end
            if HasItem(LocalPlayer, "Knife") then
                return false, "murderer"
            end

            if not IsInRound() then
                return false, "not_in_round"
            end

            local drop = GetGunDropPart()
            if not drop then
                return false, "no_gun"
            end

            if not IsInRound(drop) then
                return false, "not_in_round"
            end

            local info = drop:GetFullName()

            Grabbing = true
            Busy.grab = true
            LastAttempt = os.clock()

            local origin = root.CFrame
            local got = false

            local ok = pcall(function()
                task.wait(0.06) -- ให้ระบบฟาร์มหยุดก่อน

                local touchParts = {}
                for _, name in ipairs(TOUCH_NAMES) do
                    local p = char:FindFirstChild(name)
                    if p and p:IsA("BasePart") then
                        touchParts[#touchParts + 1] = p
                    end
                end
                local canTouch = type(firetouchinterest) == "function"

                -- ยืนทับปืนและล็อกตำแหน่งทุก 0.05 วิ นานสุด ~2 วิ จนกว่าปืนจะเข้ากระเป๋า
                for i = 1, 40 do
                    if not (char.Parent and root.Parent and drop.Parent) then
                        break
                    end

                    local h = HEIGHTS[(i % #HEIGHTS) + 1]
                    root.CFrame = CFrame.new(drop.Position + Vector3.new(0, h, 0))
                    root.AssemblyLinearVelocity = Vector3.zero
                    root.AssemblyAngularVelocity = Vector3.zero

                    if canTouch then
                        for _, part in ipairs(touchParts) do
                            pcall(function()
                                firetouchinterest(part, drop, 0)
                                firetouchinterest(part, drop, 1)
                            end)
                        end
                    end

                    task.wait(0.05)
                    if HasItem(LocalPlayer, "Gun") then
                        got = true
                        break
                    end
                end

                if not got then
                    task.wait(0.1)
                    got = HasItem(LocalPlayer, "Gun")
                end
            end)

            if LocalPlayer.Character == char and root.Parent then
                pcall(function()
                    root.CFrame = origin
                    root.AssemblyLinearVelocity = Vector3.zero
                end)
            end

            Busy.grab = false
            Grabbing = false
            LastAttempt = os.clock()

            if not ok then
                return false, "failed", info
            end
            return got, got and "ok" or "failed", info
        end

        local Toggle = S.Sheriff:AddToggle("MM2_GunGrab_Toggle", {
            Title = L("เก็บปืนที่ตกพื้นอัตโนมัติ", "Auto-grab dropped gun"),
            Description = L("วาร์ปไปเก็บแล้วกลับที่เดิม เฉพาะตอนอยู่ในรอบเกม (ไม่ทำงานที่ Lobby / ถ้าคุณเป็น Murderer)", "Teleports to the gun and back, only during a round (not in Lobby / as Murderer)"),
            Default = false
        })

        Toggle:OnChanged(function(state)
            AutoGrab = state == true
        end)

        S.Sheriff:AddButton({
            Title = L("เก็บปืนตอนนี้", "Grab gun now"),
            Callback = function()
                task.spawn(function()
                    local ok, reason, info = GrabGun()
                    if ok then
                        Notify("DARK HUB", L("เก็บปืนสำเร็จ", "Gun picked up"), 3, "success")
                    elseif reason == "no_gun" then
                        Notify("DARK HUB", L("ไม่พบปืนตกพื้นในขณะนี้", "No dropped gun right now"), 3, "warn")
                    elseif reason == "not_in_round" then
                        Notify("DARK HUB", L("ยังไม่อยู่ในรอบเกม (อยู่ Lobby หรือรอบยังไม่เริ่ม)", "Not in a round (in Lobby or round not started)"), 3, "warn")
                    elseif reason == "murderer" then
                        Notify("DARK HUB", L("คุณเป็น Murderer เก็บปืนไม่ได้", "Murderers cannot take the gun"), 3, "warn")
                    elseif reason == "has_gun" then
                        Notify("DARK HUB", L("คุณมีปืนอยู่แล้ว", "You already have the gun"), 3, "info")
                    elseif reason == "failed" then
                        Notify("DARK HUB", L("ไปถึงแล้วแต่เก็บไม่ติด ลองใหม่ | ", "Reached it but pickup failed. Try again | ") .. tostring(info), 5, "warn")
                    end
                end)
            end
        })

        task.spawn(function()
            while not IsUnloaded() do
                if AutoGrab and not Grabbing and os.clock() - LastAttempt > 0.6 then
                    if IsInRound() then
                        pcall(GrabGun)
                    end
                end
                task.wait(Iv(0.2))
            end
        end)

        RegisterCleanup(function()
            AutoGrab = false
            Busy.grab = false
        end)
    end

    -- ==========================================
    -- Teleport
    -- ==========================================

    do
        local SelectedName = nil
        local Spectating = false
        local SafePart = nil
        local SafeOrigin = nil

        local function PlayerNames()
            local list = {}
            for _, p in ipairs(Players:GetPlayers()) do
                if p ~= LocalPlayer then
                    table.insert(list, p.Name)
                end
            end
            table.sort(list)
            if #list == 0 then
                list[1] = L("(ไม่มีผู้เล่นอื่น)", "(no other players)")
            end
            return list
        end

        local function GetSelected()
            if not SelectedName then
                return nil
            end
            return Players:FindFirstChild(SelectedName)
        end

        local Dropdown = S.TPPlayers:AddDropdown("MM2_TP_Player", {
            Title = L("เลือกผู้เล่น", "Select player"),
            Values = PlayerNames(),
            Multi = false
        })

        Dropdown:OnChanged(function(value)
            SelectedName = value
        end)

        local function RefreshDropdown()
            pcall(function()
                Dropdown:SetValues(PlayerNames())
            end)
        end

        TrackConnection(Players.PlayerAdded:Connect(function()
            task.delay(0.5, RefreshDropdown)
        end))
        TrackConnection(Players.PlayerRemoving:Connect(function()
            task.delay(0.5, RefreshDropdown)
        end))

        local function TPToPlayer(p)
            local r = p and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
            if r then
                TeleportTo(r.CFrame * CFrame.new(0, 0, 3))
                return true
            end
            return false
        end

        S.TPPlayers:AddButton({
            Title = L("วาร์ปไปหาผู้เล่นที่เลือก", "Teleport to selected player"),
            Callback = function()
                if not TPToPlayer(GetSelected()) then
                    Notify("DARK HUB", L("วาร์ปไม่ได้ (ผู้เล่นไม่อยู่หรือยังไม่เกิด)", "Cannot teleport (player missing or not spawned)"), 3, "warn")
                end
            end
        })

        local SpecToggle = S.TPPlayers:AddToggle("MM2_Spectate", {
            Title = L("ดูมุมมองผู้เล่นที่เลือก (Spectate)", "Spectate selected player"),
            Default = false
        })

        local function ResetCamera()
            local cam, h = GetCamera(), GetHumanoid()
            if cam and h then
                pcall(function()
                    cam.CameraSubject = h
                end)
            end
        end

        SpecToggle:OnChanged(function(state)
            Spectating = state == true
            if not Spectating then
                ResetCamera()
            end
        end)

        S.TPRoles:AddButton({
            Title = L("วาร์ปไปหา Murderer", "Teleport to Murderer"),
            Callback = function()
                if not TPToPlayer(GetMurderer()) then
                    Notify("DARK HUB", L("ไม่พบ Murderer", "Murderer not found"), 3, "warn")
                end
            end
        })

        S.TPRoles:AddButton({
            Title = L("วาร์ปไปหา Sheriff", "Teleport to Sheriff"),
            Callback = function()
                if not TPToPlayer(GetSheriff()) then
                    Notify("DARK HUB", L("ไม่พบ Sheriff", "Sheriff not found"), 3, "warn")
                end
            end
        })

        local function RandomPart(container)
            local parts = {}
            for _, d in ipairs(container:GetDescendants()) do
                if d:IsA("BasePart") then
                    table.insert(parts, d)
                end
            end
            if #parts > 0 then
                return parts[math.random(1, #parts)]
            end
            return nil
        end

        S.TPPlaces:AddButton({
            Title = L("วาร์ปไป Lobby", "Teleport to Lobby"),
            Callback = function()
                local lobby = Workspace:FindFirstChild("Lobby")
                local target = nil

                if lobby then
                    local spawns = lobby:FindFirstChild("Spawns")
                    target = spawns and RandomPart(spawns)
                end
                if not target then
                    target = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
                end

                if target then
                    TeleportTo(target.CFrame + Vector3.new(0, 4, 0))
                elseif lobby and lobby:IsA("Model") then
                    TeleportTo(lobby:GetPivot() + Vector3.new(0, 6, 0))
                else
                    Notify("DARK HUB", L("ไม่พบ Lobby", "Lobby not found"), 3, "warn")
                end
            end
        })

        S.TPPlaces:AddButton({
            Title = L("วาร์ปเข้าแมพ (ตอนมีรอบ)", "Teleport into the map (during a round)"),
            Callback = function()
                local map = GetMapModel(true)
                if not map then
                    Notify("DARK HUB", L("ยังไม่มีแมพในรอบนี้", "No map loaded right now"), 3, "warn")
                    return
                end
                local spawns = map:FindFirstChild("Spawns")
                local part = spawns and RandomPart(spawns)
                if part then
                    TeleportTo(part.CFrame + Vector3.new(0, 4, 0))
                else
                    TeleportTo(map:GetPivot() + Vector3.new(0, 6, 0))
                end
            end
        })

        S.TPPlaces:AddButton({
            Title = L("วาร์ปไปปืนที่ตกพื้น", "Teleport to dropped gun"),
            Callback = function()
                local part = GetGunDropPart()
                if part then
                    TeleportTo(part.CFrame + Vector3.new(0, 2, 0))
                else
                    Notify("DARK HUB", L("ไม่พบปืนตกพื้น", "No dropped gun found"), 3, "warn")
                end
            end
        })

        local function GetSafePart()
            if SafePart and SafePart.Parent then
                return SafePart
            end
            SafePart = Instance.new("Part")
            SafePart.Name = "DARK_HUB_SafeSpot"
            SafePart.Size = Vector3.new(80, 2, 80)
            SafePart.Anchored = true
            SafePart.CanCollide = true
            SafePart.Transparency = 0.6
            SafePart.Position = Vector3.new(0, 6000, 0)
            SafePart.Parent = Workspace
            return SafePart
        end

        local SafeToggle = S.TPHide:AddToggle("MM2_SafeSpot", {
            Title = L("ซ่อนตัวที่ Safe Spot", "Hide at Safe Spot"),
            Description = L("วาร์ปขึ้นแพลตฟอร์มลอยฟ้า ปิดเพื่อกลับที่เดิม", "Teleports you to a sky platform; turn off to return"),
            Default = false
        })

        SafeToggle:OnChanged(function(state)
            if state == true then
                local root = GetRoot()
                if root then
                    SafeOrigin = root.CFrame
                    TeleportTo(GetSafePart().CFrame + Vector3.new(0, 4, 0))
                end
            else
                if SafeOrigin then
                    TeleportTo(SafeOrigin)
                    SafeOrigin = nil
                end
            end
        end)

        task.spawn(function()
            while not IsUnloaded() do
                if Spectating then
                    local p = GetSelected()
                    local h = p and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
                    local cam = GetCamera()
                    if h and cam and cam.CameraSubject ~= h then
                        pcall(function()
                            cam.CameraSubject = h
                        end)
                    end
                end
                task.wait(Iv(0.3))
            end
        end)

        RegisterCleanup(function()
            Spectating = false
            ResetCamera()
            if SafeOrigin then
                TeleportTo(SafeOrigin)
                SafeOrigin = nil
            end
            if SafePart then
                pcall(function()
                    SafePart:Destroy()
                end)
                SafePart = nil
            end
        end)
    end

    -- ==========================================
    -- World
    -- ==========================================

    do
        local FullbrightOn = false
        local LightSaved = nil
        local FOVOn = false
        local FOVValue = 90
        local FOVSaved = nil
        local FPSSaved = setmetatable({}, { __mode = "k" })
        local FPSConn = nil
        local FPSShadowSaved = nil
        local FPSToken = 0

        local function RestoreLighting()
            if LightSaved then
                pcall(function()
                    Lighting.Brightness = LightSaved.Brightness
                    Lighting.ClockTime = LightSaved.ClockTime
                    Lighting.FogEnd = LightSaved.FogEnd
                    Lighting.GlobalShadows = LightSaved.GlobalShadows
                    Lighting.Ambient = LightSaved.Ambient
                    Lighting.OutdoorAmbient = LightSaved.OutdoorAmbient
                end)
                LightSaved = nil
            end
        end

        local function RestoreFOV()
            local cam = GetCamera()
            if cam and FOVSaved then
                pcall(function()
                    cam.FieldOfView = FOVSaved
                end)
            end
            FOVSaved = nil
        end

        local function IsEffect(obj)
            return obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Beam")
                or obj:IsA("Smoke") or obj:IsA("Fire") or obj:IsA("Sparkles")
        end

        local function DisableEffect(obj)
            if FPSSaved[obj] == nil and IsEffect(obj) then
                FPSSaved[obj] = obj.Enabled
                pcall(function()
                    obj.Enabled = false
                end)
            end
        end

        local function RestoreFPS()
            FPSToken = FPSToken + 1
            Disconnect(FPSConn)
            FPSConn = nil
            for obj, was in pairs(FPSSaved) do
                if obj.Parent then
                    pcall(function()
                        obj.Enabled = was
                    end)
                end
            end
            table.clear(FPSSaved)
            if FPSShadowSaved ~= nil then
                pcall(function()
                    Lighting.GlobalShadows = FPSShadowSaved
                end)
                FPSShadowSaved = nil
            end
        end

        local FBToggle = S.Light:AddToggle("MM2_Fullbright", {
            Title = L("Fullbright (สว่าง ไม่มีหมอก)", "Fullbright (bright, no fog)"),
            Default = false
        })

        FBToggle:OnChanged(function(state)
            FullbrightOn = state == true
            if FullbrightOn then
                if not LightSaved then
                    LightSaved = {
                        Brightness = Lighting.Brightness,
                        ClockTime = Lighting.ClockTime,
                        FogEnd = Lighting.FogEnd,
                        GlobalShadows = Lighting.GlobalShadows,
                        Ambient = Lighting.Ambient,
                        OutdoorAmbient = Lighting.OutdoorAmbient
                    }
                end
            else
                RestoreLighting()
            end
        end)

        local FOVToggle = S.Light:AddToggle("MM2_FOVToggle", {
            Title = L("ปรับ FOV กล้อง", "Custom FOV"),
            Default = false
        })

        local FOVSlider = S.Light:AddSlider("MM2_FOVSlider", {
            Title = "FOV",
            Default = 90,
            Min = 60,
            Max = 120,
            Rounding = 0
        })

        FOVSlider:OnChanged(function(v)
            FOVValue = math.clamp(tonumber(v) or 90, 60, 120)
        end)

        FOVToggle:OnChanged(function(state)
            FOVOn = state == true
            if FOVOn then
                local cam = GetCamera()
                if cam and not FOVSaved then
                    FOVSaved = cam.FieldOfView
                end
            else
                RestoreFOV()
            end
        end)

        local FPSToggle = S.Perf:AddToggle("MM2_FPSBoost", {
            Title = L("FPS Boost (ปิดเอฟเฟกต์/เงา)", "FPS boost (no effects / shadows)"),
            Description = L("แนะนำสำหรับมือถือ", "Recommended on mobile"),
            Default = false
        })

        FPSToggle:OnChanged(function(state)
            if state == true then
                FPSShadowSaved = Lighting.GlobalShadows
                pcall(function()
                    Lighting.GlobalShadows = false
                end)
                Disconnect(FPSConn)
                FPSConn = Workspace.DescendantAdded:Connect(DisableEffect)

                FPSToken = FPSToken + 1
                local token = FPSToken
                task.spawn(function()
                    -- สแกนเป็นช่วงๆ ไม่ค้างเฟรม
                    local count = 0
                    for _, obj in ipairs(Workspace:GetDescendants()) do
                        if token ~= FPSToken or IsUnloaded() then
                            return
                        end
                        DisableEffect(obj)
                        count = count + 1
                        if count % 400 == 0 then
                            task.wait()
                        end
                    end
                end)
            else
                RestoreFPS()
            end
        end)

        S.Server:AddButton({
            Title = L("Rejoin (เข้าเซิร์ฟเดิมใหม่)", "Rejoin this server"),
            Callback = function()
                pcall(function()
                    TeleportService:Teleport(game.PlaceId, LocalPlayer)
                end)
            end
        })

        S.Server:AddButton({
            Title = L("Server Hop (ย้ายเซิร์ฟ)", "Server hop"),
            Callback = function()
                task.spawn(function()
                    local url = string.format(
                        "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100",
                        game.PlaceId
                    )
                    local body = HttpGet(url)
                    if not body then
                        Notify("Server Hop", L("ดึงรายชื่อเซิร์ฟไม่ได้", "Could not fetch the server list"), 4, "error")
                        return
                    end

                    local ok, data = pcall(function()
                        return HttpService:JSONDecode(body)
                    end)
                    if not ok or type(data) ~= "table" or type(data.data) ~= "table" then
                        Notify("Server Hop", L("อ่านข้อมูลเซิร์ฟไม่สำเร็จ", "Could not read server data"), 4, "error")
                        return
                    end

                    local candidates = {}
                    for _, srv in ipairs(data.data) do
                        if srv.id ~= game.JobId and srv.playing and srv.maxPlayers and srv.playing < srv.maxPlayers - 1 then
                            table.insert(candidates, srv.id)
                        end
                    end

                    if #candidates == 0 then
                        Notify("Server Hop", L("ไม่พบเซิร์ฟที่ย้ายไปได้", "No joinable server found"), 4, "warn")
                        return
                    end

                    Notify("Server Hop", L("กำลังย้ายเซิร์ฟ...", "Hopping..."), 3, "info")
                    pcall(function()
                        TeleportService:TeleportToPlaceInstance(
                            game.PlaceId,
                            candidates[math.random(1, #candidates)],
                            LocalPlayer
                        )
                    end)
                end)
            end
        })

        task.spawn(function()
            while not IsUnloaded() do
                if FullbrightOn then
                    pcall(function()
                        Lighting.Brightness = 2
                        Lighting.ClockTime = 14
                        Lighting.FogEnd = 1e6
                        Lighting.GlobalShadows = false
                        Lighting.Ambient = Color3.fromRGB(190, 190, 190)
                        Lighting.OutdoorAmbient = Color3.fromRGB(190, 190, 190)
                    end)
                end
                if FOVOn then
                    local cam = GetCamera()
                    if cam and cam.FieldOfView ~= FOVValue then
                        pcall(function()
                            cam.FieldOfView = FOVValue
                        end)
                    end
                end
                task.wait(Iv(0.25))
            end
        end)

        RegisterCleanup(function()
            FullbrightOn = false
            FOVOn = false
            RestoreLighting()
            RestoreFOV()
            RestoreFPS()
        end)
    end

    -- ==========================================
    -- Settings: Language / General / Script
    -- ==========================================

    do
        -- Language
        local LangValues = { "ไทย", "English" }
        local LangDropdown = S.Lang:AddDropdown("MM2_Language", {
            Title = L("ภาษา / Language", "Language / ภาษา"),
            Description = L("สลับภาษาแล้วเมนูจะโหลดใหม่ (ค่าตั้งต่างๆ ยังอยู่)", "Switching reloads the menu (your settings are kept)"),
            Values = LangValues,
            Multi = false,
            Default = (lang == "en") and 2 or 1
        })

        LangDropdown:OnChanged(function(value)
            local code = (value == "English") and "en" or "th"
            if code == lang then
                return
            end

            -- เก็บค่า Toggle/Slider ไว้ใช้หลังสร้างเมนูใหม่
            local EXCLUDE = { MM2_SafeSpot = true, MM2_Spectate = true }
            local snapshot = {}
            for idx, opt in pairs(Options) do
                if (opt.Type == "Toggle" or opt.Type == "Slider") and not EXCLUDE[idx] then
                    snapshot[idx] = opt.Value
                end
            end

            SaveLang(code)

            task.spawn(function()
                task.wait(0.1)
                FullUnload()
                task.wait(0.4)
                StartScript(code, snapshot)
            end)
        end)

        -- General
        local NotifToggle = S.General:AddToggle("MM2_NotifOn", {
            Title = L("เปิดการแจ้งเตือน", "Enable notifications"),
            Default = true
        })

        NotifToggle:OnChanged(function(state)
            NotifOn = state == true
        end)

        local AntiAFK = true
        local VirtualUser = game:GetService("VirtualUser")

        local AFKToggle = S.General:AddToggle("MM2_AntiAFK", {
            Title = "Anti-AFK",
            Default = true
        })

        AFKToggle:OnChanged(function(state)
            AntiAFK = state == true
        end)

        TrackConnection(LocalPlayer.Idled:Connect(function()
            if AntiAFK then
                pcall(function()
                    VirtualUser:CaptureController()
                    VirtualUser:ClickButton2(Vector2.new())
                end)
            end
        end))

        -- ปุ่มลอยสำหรับมือถือ (เปิด/ปิดเมนู)
        local floatGui = Instance.new("ScreenGui")
        floatGui.Name = "DARK_HUB_Float"
        floatGui.ResetOnSpawn = false
        floatGui.DisplayOrder = 998
        floatGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        pcall(function()
            if syn and syn.protect_gui then
                syn.protect_gui(floatGui)
            end
        end)
        floatGui.Parent = GetGuiParent()
        floatGui.Enabled = IsMobile

        local btn = Instance.new("TextButton")
        btn.Size = UDim2.fromOffset(44, 44)
        btn.Position = UDim2.new(0, 10, 0.4, 0)
        btn.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
        btn.BackgroundTransparency = 0.12
        btn.Text = "DH"
        btn.TextColor3 = Color3.fromRGB(245, 245, 250)
        btn.Font = Enum.Font.GothamBold
        btn.TextSize = 14
        btn.AutoButtonColor = true
        btn.Parent = floatGui

        local btnCorner = Instance.new("UICorner")
        btnCorner.CornerRadius = UDim.new(1, 0)
        btnCorner.Parent = btn

        local btnStroke = Instance.new("UIStroke")
        btnStroke.Color = Color3.fromRGB(90, 160, 255)
        btnStroke.Transparency = 0.3
        btnStroke.Parent = btn

        local dragging, moved = false, false
        local dragStart, startPos = Vector2.zero, btn.Position

        local function IsPointer(input)
            return input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1
        end

        TrackConnection(btn.InputBegan:Connect(function(input)
            if IsPointer(input) then
                dragging, moved = true, false
                dragStart = Vector2.new(input.Position.X, input.Position.Y)
                startPos = btn.Position
            end
        end))

        TrackConnection(btn.InputEnded:Connect(function(input)
            if IsPointer(input) and dragging then
                dragging = false
                if not moved then
                    pcall(function()
                        Window:Minimize()
                    end)
                end
            end
        end))

        TrackConnection(UserInputService.InputChanged:Connect(function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseMovement) then
                local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
                if delta.Magnitude > 8 then
                    moved = true
                end
                if moved then
                    btn.Position = UDim2.new(
                        startPos.X.Scale, startPos.X.Offset + delta.X,
                        startPos.Y.Scale, startPos.Y.Offset + delta.Y
                    )
                end
            end
        end))

        local FloatToggle = S.General:AddToggle("MM2_FloatBtn", {
            Title = L("ปุ่มลอยเปิด/ปิดเมนู", "Floating menu button"),
            Description = L("ลากย้ายได้ แตะเพื่อย่อ/ขยายเมนู (แนะนำบนมือถือ)", "Draggable; tap to minimize/restore the menu (recommended on mobile)"),
            Default = IsMobile
        })

        FloatToggle:OnChanged(function(state)
            floatGui.Enabled = state == true
        end)

        RegisterCleanup(function()
            pcall(function()
                floatGui:Destroy()
            end)
        end)

        -- Auto-rejoin / teleport failure
        local AutoRejoin = false
        local GuiService = game:GetService("GuiService")
        Persist.RejoinCount = Persist.RejoinCount or 0

        local RejoinToggle = S.General:AddToggle("MM2_AutoRejoin", {
            Title = L("เข้าเกมใหม่อัตโนมัติเมื่อหลุด/ถูกเตะ", "Auto-rejoin after disconnect / kick"),
            Description = L("ลองสูงสุด 3 ครั้งต่อเซสชัน (สคริปต์ต้องรันใหม่เอง)", "Up to 3 tries per session (you must re-run the script)"),
            Default = false
        })

        RejoinToggle:OnChanged(function(state)
            AutoRejoin = state == true
        end)

        TrackConnection(GuiService.ErrorMessageChanged:Connect(function(message)
            if AutoRejoin and type(message) == "string" and message ~= "" and Persist.RejoinCount < 3 then
                Persist.RejoinCount = Persist.RejoinCount + 1
                task.delay(3, function()
                    pcall(function()
                        TeleportService:Teleport(game.PlaceId, LocalPlayer)
                    end)
                end)
            end
        end))

        TrackConnection(TeleportService.TeleportInitFailed:Connect(function(_, _, message)
            Notify("Teleport", tostring(message), 5, "error")
        end))

        -- Panic: ปิดทุกฟีเจอร์ทันที
        local PANIC_IDS = {
            "MM2_ESP_Toggle", "MM2_Distance_Toggle", "MM2_Distance_Name", "MM2_Notifier",
            "MM2_Speed_Toggle", "MM2_Fly", "MM2_Noclip", "MM2_InfJump", "MM2_JumpToggle", "MM2_ClickTP",
            "MM2_KillAura", "MM2_Hitbox",
            "MM2_CoinFarm_Toggle", "MM2_GunGrab_Toggle",
            "MM2_Spectate", "MM2_SafeSpot",
            "MM2_Fullbright", "MM2_FOVToggle", "MM2_FPSBoost"
        }

        local function PanicOff()
            for _, id in ipairs(PANIC_IDS) do
                local opt = Options[id]
                if opt and opt.Value == true then
                    pcall(opt.SetValue, opt, false)
                end
            end
            Notify("PANIC", L("ปิดทุกฟีเจอร์แล้ว", "All features turned off"), 3, "warn")
        end

        TrackConnection(UserInputService.InputBegan:Connect(function(input, processed)
            if not processed and input.KeyCode == Enum.KeyCode.End then
                PanicOff()
            end
        end))

        S.General:AddParagraph({
            Title = L("ปุ่มลัด", "Hotkeys"),
            Content = L("F = บิน | N = Noclip | End = Panic (ปิดทุกฟีเจอร์) | Alt+คลิก = วาร์ป | Left Ctrl = ย่อเมนู",
                        "F = Fly | N = Noclip | End = Panic (all off) | Alt+Click = teleport | Left Ctrl = minimize")
        })

        -- Script
        S.Script:AddButton({
            Title = L("ปิดทุกฟีเจอร์ (Panic)", "Turn everything off (Panic)"),
            Description = L("ปิด toggle ทั้งหมดทันที แต่ยังเปิดเมนูค้างไว้", "Disables every toggle at once but keeps the menu open"),
            Callback = PanicOff
        })

        S.Script:AddButton({
            Title = L("ปิดสคริปต์ (Unload)", "Unload script"),
            Description = L("ปิดทุกระบบและลบเมนู", "Stops every feature and removes the UI"),
            Callback = FullUnload
        })
    end

    -- ==========================================
    -- Addons (Interface / Config)
    -- ==========================================

    local AddonsReady = false

    if SaveManager and InterfaceManager then
        AddonsReady = pcall(function()
            SaveManager:SetLibrary(Fluent)
            InterfaceManager:SetLibrary(Fluent)
            SaveManager:IgnoreThemeSettings()
            SaveManager:SetIgnoreIndexes({
                "MM2_Language", "MM2_Farm_Mode", "MM2_TP_Player",
                "MM2_SafeSpot", "MM2_Spectate"
            })
            InterfaceManager:SetFolder("FluentScriptHub")
            SaveManager:SetFolder("FluentScriptHub/mm2")
            InterfaceManager:BuildInterfaceSection(Tabs.Settings)
            SaveManager:BuildConfigSection(Tabs.Settings)
        end)
    end

    pcall(function()
        Window:SelectTab(1)
    end)

    if carry then
        -- กลับมาจากการสลับภาษา: คืนค่าที่ตั้งไว้
        for idx, value in pairs(carry) do
            local opt = Options[idx]
            if opt and opt.SetValue then
                pcall(opt.SetValue, opt, value)
            end
        end
        Notify("DARK HUB", L("สลับเป็นภาษาไทยแล้ว", "Switched to English"), 3, "success")
    else
        Notify(
            "DARK HUB v7.6",
            L("โหลดเรียบร้อย  กด Left Ctrl เพื่อย่อ/ขยาย", "Loaded. Press Left Ctrl to minimize / restore"),
            5,
            "success"
        )
        if AddonsReady then
            pcall(function()
                SaveManager:LoadAutoloadConfig()
            end)
        else
            Notify("DARK HUB", L("โหลดระบบ Save Config ไม่สำเร็จ แต่ระบบหลักยังใช้ได้", "Save config unavailable; the main features still work"), 5, "warn")
        end
    end

    task.spawn(function()
        while not IsUnloaded() do
            task.wait(0.5)
        end
        Shutdown()
    end)
end

StartScript = function(lang, carry)
    local ok, err = xpcall(function()
        Build(lang, carry)
    end, function(message)
        return debug.traceback(tostring(message), 2)
    end)

    if not ok then
        Log("Script error / สคริปต์ error:", err)
        SystemNotify("Script error - see F9 / สคริปต์ error - ดูใน F9")
    end
end

StartScript(LoadLang(), nil)
