--[[
    BALT · Animation Hub  (v1.8)
    Разделы:   Animation · Creator · Configs
    Открыть / скрыть меню: плавающая кнопка "B" или RightShift

    Файлы:
      BaltAnimation.json          - текущие (последние применённые) анимации
      BaltConfigs.json            - все сохранённые конфиги + автозагрузка
      GreyLikesToSmellUrFeet.json - база анимаций (как и раньше)
]]

local BaltOk, BaltErr = pcall(function()

local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer

if not LocalPlayer.Character or LocalPlayer.Character:WaitForChild("Humanoid").RigType ~= Enum.HumanoidRigType.R15 then
    game.StarterGui:SetCore("SendNotification", {Title = "R6", Text = "You're on R6, bro. Change to R15!", Duration = 60})
    return
end

local st = os.clock()
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local camera = workspace.CurrentCamera

cloneref = cloneref or function(o) return o end
local BaltGui = cloneref(game:GetService("CoreGui")) or game:GetService("CoreGui")

-- если Balt уже запущен - аккуратно выгружаем старую копию (GUI, циклы, коннекты)
local genv = (getgenv and getgenv()) or _G
if type(genv.BaltUnload) == "function" then
    pcall(genv.BaltUnload)
    task.wait()
end
local running = true
local connections = {}
local function track(conn)
    table.insert(connections, conn)
    return conn
end

-- уведомления создаются ниже, после построения интерфейса (в стиле меню)
local NotifyAnim = function() end

-- =====================================================================
--                         КОНСТАНТЫ И УТИЛИТЫ
-- =====================================================================
local ANIM_PREFIX = "http://www.roblox.com/asset/?id="
local STATE_FILE = "BaltAnimation.json"
local CONFIGS_FILE = "BaltConfigs.json"
local DB_FILE = "GreyLikesToSmellUrFeet.json"
local VOTE_PLACE = 7041939546

-- порядок слотов: idle, walk, run, jump, fall, climb, swim, swim idle
local ANIM_TYPES = {"Idle", "Walk", "Run", "Jump", "Fall", "Climb", "Swim", "SwimIdle"}
local TYPE_LABEL = {
    Idle = "Idle", Walk = "Walk", Run = "Run", Jump = "Jump", Fall = "Fall",
    Climb = "Climb", Swim = "Swim", SwimIdle = "Swim Idle",
    Emote = "Emote", All = "All", Extra = "Extra",
}
local SLOTS = {
    Idle     = {set = "idle",     anims = {"Animation1", "Animation2"}},
    Walk     = {set = "walk",     anims = {"WalkAnim"}},
    Run      = {set = "run",      anims = {"RunAnim"}},
    Jump     = {set = "jump",     anims = {"JumpAnim"}},
    Fall     = {set = "fall",     anims = {"FallAnim"}},
    Climb    = {set = "climb",    anims = {"ClimbAnim"}},
    Swim     = {set = "swim",     anims = {"Swim"}},
    SwimIdle = {set = "swimidle", anims = {"SwimIdle"}},
}
local TYPE_ORDER = {Emote = 20}
for i, t in ipairs(ANIM_TYPES) do TYPE_ORDER[t] = i end

local Util = {}

function Util.read(path)
    if not (isfile and readfile) then return nil end
    local ok, res = pcall(function()
        if isfile(path) then return readfile(path) end
        return nil
    end)
    if ok then return res end
    return nil
end

function Util.write(path, data)
    if not writefile or type(data) ~= "string" then return false end
    return (pcall(writefile, path, data))
end

function Util.decode(str)
    if type(str) ~= "string" or str == "" then return nil end
    local ok, res = pcall(function() return HttpService:JSONDecode(str) end)
    if ok then return res end
    return nil
end

function Util.encode(tbl)
    local ok, res = pcall(function() return HttpService:JSONEncode(tbl) end)
    if ok then return res end
    return nil
end

function Util.copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Util.copy(x) end
    return t
end

function Util.trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "rbxassetid://123", "123", 123 -> "123"
function Util.cleanId(v)
    if type(v) == "number" then
        if v ~= v or v < 0 then return nil end
        return string.format("%.0f", v)
    elseif type(v) == "string" then
        return v:match("%d+")
    end
    return nil
end

function Util.firstId(v)
    if type(v) == "table" then return Util.cleanId(v[1]) end
    return Util.cleanId(v)
end

-- Idle -> {"id1", "id2"}, остальные слоты -> "id"
function Util.normalizeSlot(animType, v)
    if v == nil then return nil end
    if animType == "Idle" then
        local a, b
        if type(v) == "table" then
            a, b = Util.cleanId(v[1]), Util.cleanId(v[2])
        else
            a = Util.cleanId(v)
        end
        if not a then return nil end
        return {a, b or a}
    end
    if type(v) == "table" then v = v[1] end
    return Util.cleanId(v)
end

function Util.normalizeAnims(src)
    local out = {}
    if type(src) ~= "table" then return out end
    for _, t in ipairs(ANIM_TYPES) do
        out[t] = Util.normalizeSlot(t, src[t])
    end
    return out
end

function Util.sameSlot(a, b)
    if a == nil or b == nil then return a == nil and b == nil end
    local ta = type(a) == "table" and a or {a}
    local tb = type(b) == "table" and b or {b}
    local a1, b1 = Util.cleanId(ta[1]), Util.cleanId(tb[1])
    if a1 ~= b1 then return false end
    return (Util.cleanId(ta[2]) or a1) == (Util.cleanId(tb[2]) or b1)
end

function Util.countSlots(anims)
    local n = 0
    if type(anims) ~= "table" then return 0 end
    for _, t in ipairs(ANIM_TYPES) do
        if anims[t] ~= nil then n += 1 end
    end
    return n
end

function Util.allowedName(name)
    return not name:find("[VOTE]", 1, true) or game.PlaceId == VOTE_PLACE
end

-- =====================================================================
--                    СОСТОЯНИЕ И МГНОВЕННОЕ ПРИМЕНЕНИЕ
-- =====================================================================
local lastAnimations = {}   -- [slot] = "id" | {"id1","id2"}
local lastNames = {}        -- [slot] = отображаемое имя анимации
-- [slot] = {"url1", ...} дефолтные id персонажа (для отката). Переживают перезапуск скрипта в той же сессии
local defaultIds = type(genv.BaltDefaults) == "table" and genv.BaltDefaults or {}
genv.BaltDefaults = defaultIds
local Animations            -- база анимаций (загружается ниже)
local fileAnimations = {}

local function saveState()
    local data = {}
    for _, t in ipairs(ANIM_TYPES) do data[t] = lastAnimations[t] end
    data._names = lastNames
    Util.write(STATE_FILE, Util.encode(data))
end

local function resolveName(t, v)
    if v == nil or type(Animations) ~= "table" or type(Animations[t]) ~= "table" then return nil end
    for name, data in pairs(Animations[t]) do
        if Util.sameSlot(data, v) then return name end
    end
    local id = Util.firstId(v)
    for name, data in pairs(Animations[t]) do
        if Util.firstId(data) == id then return name end
    end
    return nil
end

local function slotName(t)
    local v = lastAnimations[t]
    if v == nil then return nil end
    return lastNames[t] or resolveName(t, v) or ("ID " .. tostring(Util.firstId(v)))
end

local function captureDefaults(character, force)
    character = character or LocalPlayer.Character
    local Animate = character and character:FindFirstChild("Animate")
    if not Animate then return end
    for t, slot in pairs(SLOTS) do
        if force or defaultIds[t] == nil then
            local set = Animate:FindFirstChild(slot.set)
            if set then
                local ids = {}
                for i, animName in ipairs(slot.anims) do
                    local a = set:FindFirstChild(animName)
                    if a and a:IsA("Animation") then ids[i] = a.AnimationId end
                end
                if ids[1] then defaultIds[t] = ids end
            end
        end
    end
end

-- =====================================================================
--   ДВИЖОК ПРИМЕНЕНИЯ АНИМАЦИЙ (v2)
--   Почему раньше у других игроков было 20-30 сек без анимаций:
--   старый способ гасил ВСЕ треки (Stop(0)), сбрасывал id в 0, анкерил
--   персонажа и дёргал состояния Humanoid (GettingUp/Freefall/Swimming).
--   Стандартный Animate после этого "думал", что трек ещё играет, и не
--   запускал новый, пока не сменится состояние, а другие клиенты получали
--   пачку остановленных треков / треков с id 0 и долго не могли синхронизироваться.
--   Новый способ:
--     1) новые анимации сначала предзагружаются (ContentProvider),
--        старая анимация в это время продолжает играть;
--     2) Animate выключается, все треки гасятся (без смешивания),
--        записываются новые id, Animate включается заново и сразу
--        проигрывает новые треки - они нормально реплицируются всем;
--     3) никаких freeze / anchor / PlatformStand / ChangeState
--        и никаких периодических перезапусков.
-- =====================================================================
local ContentProvider = game:GetService("ContentProvider")
-- персонаж, у которого уже сняты дефолтные id (до этого в его Animate ничего не пишем)
local preparedCharacter = nil

-- желаемые URL для слота (или nil, если слот не задан)
local function desiredUrls(t, restoreDefaults)
    local value = lastAnimations[t]
    if value ~= nil then
        local ids = type(value) == "table" and value or {value}
        local out = {}
        for i, id in ipairs(ids) do out[i] = ANIM_PREFIX .. tostring(id) end
        return out
    elseif restoreDefaults and defaultIds[t] then
        return defaultIds[t]
    end
    return nil
end

local function collectUrls(restoreDefaults)
    local list, seen = {}, {}
    for _, t in ipairs(ANIM_TYPES) do
        local urls = desiredUrls(t, restoreDefaults)
        if urls then
            for _, u in ipairs(urls) do
                local id = Util.cleanId(u)
                if id and id ~= "0" and not seen[id] then
                    seen[id] = true
                    table.insert(list, u)
                end
            end
        end
    end
    return list
end

-- предзагрузка анимаций, ждём не дольше timeout секунд
local function preloadUrls(urls, timeout)
    if #urls == 0 then return end
    local insts = {}
    for _, url in ipairs(urls) do
        local a = Instance.new("Animation")
        a.AnimationId = url
        table.insert(insts, a)
    end
    local done = false
    task.spawn(function()
        pcall(function() ContentProvider:PreloadAsync(insts) end)
        done = true
    end)
    if timeout and timeout > 0 then
        local t0 = os.clock()
        while not done and os.clock() - t0 < timeout do task.wait() end
    end
end

-- записывает id в Animate; сравнение только по числовому id.
-- dryRun = true -> только проверяет, есть ли что менять. true = есть отличия
local function writeSlotIds(Animate, restoreDefaults, dryRun)
    local changed = false
    for _, t in ipairs(ANIM_TYPES) do
        local slot = SLOTS[t]
        local set = Animate:FindFirstChild(slot.set)
        local urls = set and desiredUrls(t, restoreDefaults)
        if urls then
            for i, animName in ipairs(slot.anims) do
                local anim = set:FindFirstChild(animName)
                local url = urls[i] or urls[1]
                if anim and anim:IsA("Animation") and url and Util.cleanId(anim.AnimationId) ~= Util.cleanId(url) then
                    if dryRun then return true end
                    pcall(function() anim.AnimationId = url end)
                    changed = true
                end
            end
        end
    end
    return changed
end

-- Полная перезагрузка анимаций (проверенный способ, как в Infinite Yield):
--   1) Animate выключается - он больше ни на что не реагирует;
--   2) гасятся ВСЕ играющие треки, чтобы старые/дефолтные анимации
--      не смешивались с новыми (из-за смешивания поза "не дотягивала");
--   3) пока Animate выключен, записываются новые id;
--   4) Animate включается и сразу проигрывает новые анимации на полную.
local lastRestart = 0
local appliedAnimate = nil   -- Animate, в который мы уже применили анимации
local function reloadAnimate(character, Animate, restoreDefaults)
    lastRestart = os.clock()
    local hum = character and character:FindFirstChildOfClass("Humanoid")
    local disabled = pcall(function() Animate.Disabled = true end)
    if hum then
        pcall(function()
            for _, tr in ipairs(hum:GetPlayingAnimationTracks()) do tr:Stop(0) end
        end)
    end
    writeSlotIds(Animate, restoreDefaults)
    local restarted = false
    if disabled then
        task.wait()
        restarted = pcall(function() Animate.Disabled = false end)
    end
    -- запасной путь (если исполнитель не даёт перезапустить скрипт)
    if not restarted and hum then
        pcall(function() Animate.Disabled = false end)
        pcall(function() hum:ChangeState(Enum.HumanoidStateType.Landed) end)
    end
    appliedAnimate = Animate
end

-- opts: restoreDefaults (пустые слоты -> стандартные), preload (ждать предзагрузку), force
local function applyNow(character, opts)
    opts = opts or {}
    character = character or LocalPlayer.Character
    local Animate = character and character:FindFirstChild("Animate")
    if not Animate or character ~= preparedCharacter then return false end
    local urls = collectUrls(opts.restoreDefaults)
    if opts.preload then
        preloadUrls(urls, 2.5)
    else
        task.spawn(preloadUrls, urls, 0)
    end
    if not running or Animate.Parent ~= character then return false end
    if opts.force or writeSlotIds(Animate, opts.restoreDefaults, true) then
        reloadAnimate(character, Animate, opts.restoreDefaults)
    else
        appliedAnimate = Animate
    end
    return true
end

-- очередь применения: при быстрых кликах применяется только последний выбор
local applyBusy, applyQueued, queuedOpts = false, false, {}
local function requestApply(opts)
    opts = opts or {}
    queuedOpts.restoreDefaults = queuedOpts.restoreDefaults or opts.restoreDefaults
    queuedOpts.preload = queuedOpts.preload or opts.preload
    applyQueued = true
    if applyBusy then return end
    applyBusy = true
    task.spawn(function()
        while applyQueued and running do
            applyQueued = false
            local o = queuedOpts
            queuedOpts = {}
            local ok, err = pcall(applyNow, nil, o)
            if not ok then warn("[Balt] apply failed:", err) end
        end
        applyBusy = false
    end)
end

-- =====================================================================
--                         СИСТЕМА КОНФИГОВ
-- =====================================================================
local Configs = {list = {}, autoload = ""}

function Configs.sanitize(name)
    local s = Util.trim(name):gsub("%c", "")
    local len = utf8.len(s)
    if not len then
        s = s:gsub("[\128-\255]", "")
        len = #s
    end
    if len > 24 then
        s = s:sub(1, utf8.offset(s, 25) - 1)
    end
    return Util.trim(s)
end

function Configs.load()
    Configs.list = {}
    Configs.autoload = ""
    local data = Util.decode(Util.read(CONFIGS_FILE))
    if type(data) ~= "table" then return end
    if type(data.configs) == "table" then
        for name, cfg in pairs(data.configs) do
            if type(name) == "string" and type(cfg) == "table" then
                local names = {}
                if type(cfg.names) == "table" then
                    for _, t in ipairs(ANIM_TYPES) do
                        if type(cfg.names[t]) == "string" then names[t] = cfg.names[t] end
                    end
                end
                Configs.list[name] = {
                    anims = Util.normalizeAnims(cfg.anims),
                    names = names,
                    created = tonumber(cfg.created) or os.time(),
                    updated = tonumber(cfg.updated) or os.time(),
                }
            end
        end
    end
    if type(data.autoload) == "string" and Configs.list[data.autoload] then
        Configs.autoload = data.autoload
    end
end

function Configs.save()
    return Util.write(CONFIGS_FILE, Util.encode({
        version = 1,
        autoload = Configs.autoload,
        configs = Configs.list,
    }))
end

function Configs.sortedNames()
    local names = {}
    for name in pairs(Configs.list) do table.insert(names, name) end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    return names
end

function Configs.count()
    local n = 0
    for _ in pairs(Configs.list) do n += 1 end
    return n
end

function Configs.uniqueName(base)
    if not Configs.list[base] then return base end
    local i = 2
    while Configs.list[base .. " (" .. i .. ")"] do i += 1 end
    return base .. " (" .. i .. ")"
end

-- сохраняет ВСЕ 8 слотов текущего состояния (пустой слот = дефолтная анимация)
function Configs.saveCurrent(name)
    name = Configs.sanitize(name)
    if name == "" then return false, "Enter a config name" end
    local old = Configs.list[name]
    local names = {}
    for _, t in ipairs(ANIM_TYPES) do
        if lastAnimations[t] ~= nil then names[t] = slotName(t) end
    end
    Configs.list[name] = {
        anims = Util.normalizeAnims(lastAnimations),
        names = names,
        created = old and old.created or os.time(),
        updated = os.time(),
    }
    Configs.save()
    return true, old and "updated" or "saved", name
end

function Configs.apply(name)
    local cfg = Configs.list[name]
    if not cfg then return false end
    for _, t in ipairs(ANIM_TYPES) do
        local v = Util.copy(cfg.anims[t])
        lastAnimations[t] = v
        lastNames[t] = (v ~= nil) and (cfg.names[t] or resolveName(t, v)) or nil
    end
    saveState()
    requestApply({restoreDefaults = true, preload = true})
    return true
end

function Configs.isCurrent(name)
    local cfg = Configs.list[name]
    if not cfg then return false end
    for _, t in ipairs(ANIM_TYPES) do
        if not Util.sameSlot(cfg.anims[t], lastAnimations[t]) then return false end
    end
    return true
end

function Configs.delete(name)
    if not Configs.list[name] then return false end
    Configs.list[name] = nil
    if Configs.autoload == name then Configs.autoload = "" end
    Configs.save()
    return true
end

function Configs.rename(old, new)
    new = Configs.sanitize(new)
    if new == "" then return false, "Name can't be empty" end
    if not Configs.list[old] then return false, "Config not found" end
    if new == old then return true, new end
    if Configs.list[new] then return false, "Config '" .. new .. "' already exists" end
    Configs.list[new] = Configs.list[old]
    Configs.list[old] = nil
    if Configs.autoload == old then Configs.autoload = new end
    Configs.save()
    return true, new
end

function Configs.toggleAutoload(name)
    if Configs.autoload == name then
        Configs.autoload = ""
    elseif Configs.list[name] then
        Configs.autoload = name
    end
    Configs.save()
    return Configs.autoload == name
end

function Configs.export(name)
    local cfg = Configs.list[name]
    if not cfg then return nil end
    return Util.encode({balt = 1, name = name, anims = cfg.anims, names = cfg.names})
end

-- принимает код из Export, а также содержимое BaltAnimation.json
function Configs.import(text)
    local data = Util.decode(Util.trim(text))
    if type(data) ~= "table" then return false, "Invalid config code" end
    local anims = Util.normalizeAnims(type(data.anims) == "table" and data.anims or data)
    if Util.countSlots(anims) == 0 then return false, "No animations found in code" end
    local base = Configs.sanitize(type(data.name) == "string" and data.name or "Imported")
    if base == "" then base = "Imported" end
    local name = Configs.uniqueName(base)
    local srcNames = type(data.names) == "table" and data.names or (type(data._names) == "table" and data._names) or {}
    local names = {}
    for _, t in ipairs(ANIM_TYPES) do
        if anims[t] ~= nil and type(srcNames[t]) == "string" then names[t] = srcNames[t] end
    end
    Configs.list[name] = {anims = anims, names = names, created = os.time(), updated = os.time()}
    Configs.save()
    return true, name
end

-- =====================================================================
--               ЗАГРУЗКА СОСТОЯНИЯ + ПРИМЕНЕНИЕ ПОСЛЕ ИНЖЕКТА
-- =====================================================================
do
    local raw = Util.read(STATE_FILE)
    local data = Util.decode(raw)
    if type(data) ~= "table" then
        local legacy = Util.read("MeWhenUrMom.json")
        data = Util.decode(legacy)
        if type(data) == "table" then Util.write(STATE_FILE, legacy) end
    end
    if type(data) == "table" then
        local anims = Util.normalizeAnims(data)
        for _, t in ipairs(ANIM_TYPES) do lastAnimations[t] = anims[t] end
        if type(data._names) == "table" then
            for _, t in ipairs(ANIM_TYPES) do
                if lastAnimations[t] ~= nil and type(data._names[t]) == "string" then
                    lastNames[t] = data._names[t]
                end
            end
        end
    end
end

Configs.load()
captureDefaults(LocalPlayer.Character)
preparedCharacter = LocalPlayer.Character

-- автозагрузка выбранного конфига
if Configs.autoload ~= "" and Configs.list[Configs.autoload] then
    local cfg = Configs.list[Configs.autoload]
    for _, t in ipairs(ANIM_TYPES) do
        lastAnimations[t] = Util.copy(cfg.anims[t])
        lastNames[t] = cfg.anims[t] ~= nil and cfg.names[t] or nil
    end
    saveState()
end

-- сразу после инжекта: без ожидания, предзагрузка идёт параллельно
if next(lastAnimations) then
    applyNow(nil, {})
end

-- респавн: id записываются как только появился Animate, затем он перезапускается
track(LocalPlayer.CharacterAdded:Connect(function(character)
    local animate = character:WaitForChild("Animate", 10)
    if not animate or not running then return end
    animate:WaitForChild("idle", 3)
    character:WaitForChild("Humanoid", 5)
    captureDefaults(character, true)
    preparedCharacter = character
    if next(lastAnimations) then
        applyNow(character, {})
    end
end))

-- watchdog: следит, чтобы анимации не пропадали, но НИКОГДА не перебивает
-- играющую анимацию периодическими перезапусками (из-за этого они обрывались).
--   * игра сбросила id -> тихо возвращаем их (Animate сам подхватит при следующей смене позы);
--   * игра заменила сам скрипт Animate -> одна полная перезагрузка (не чаще раза в 3 сек).
task.spawn(function()
    while running do
        task.wait(1)
        if running and not applyBusy and next(lastAnimations) then
            local char = LocalPlayer.Character
            local Animate = char and char == preparedCharacter and char:FindFirstChild("Animate")
            if Animate then
                if Animate ~= appliedAnimate then
                    if os.clock() - lastRestart > 3 then requestApply({}) end
                else
                    pcall(writeSlotIds, Animate, false)
                end
            end
        end
    end
end)

-- =====================================================================
--                    ДЕЙСТВИЯ С ПЕРСОНАЖЕМ
-- =====================================================================
local function setAnimation(animType, animationId, displayName)
    local slot = SLOTS[animType]
    if not slot then return false, "unknown slot" end
    local value = Util.normalizeSlot(animType, animationId)
    if value == nil then return false, "bad id" end
    local char = LocalPlayer.Character
    local Animate = char and char:FindFirstChild("Animate")
    if not Animate then return false, "Animate not found" end
    if not Animate:FindFirstChild(slot.set) then return false, "slot not supported in this game" end
    lastAnimations[animType] = value
    lastNames[animType] = displayName
    saveState()
    requestApply({preload = true})
    return true
end

-- Эмоция играет поверх обычных анимаций с приоритетом Action:
-- обычные анимации НЕ останавливаются, поэтому после эмоции персонаж
-- сразу возвращается к своему idle, а не стоит "столбом".
local emoteTrack, emoteConn
local function stopEmote()
    if emoteConn then emoteConn:Disconnect() emoteConn = nil end
    if emoteTrack then
        pcall(function() emoteTrack:Stop(0.2) end)
        emoteTrack = nil
    end
end

local function PlayEmote(animationId)
    stopEmote()
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return false end
    local animation = Instance.new("Animation")
    animation.AnimationId = "rbxassetid://" .. tostring(animationId)
    local animator = humanoid:FindFirstChildOfClass("Animator") or humanoid
    local ok, trackObj = pcall(function() return animator:LoadAnimation(animation) end)
    if not ok or not trackObj then return false end
    trackObj.Priority = Enum.AnimationPriority.Action
    trackObj:Play(0.15)
    emoteTrack = trackObj
    local started = os.clock()
    emoteConn = RunService.Heartbeat:Connect(function()
        if os.clock() - started < 0.3 then return end
        if not trackObj.IsPlaying or humanoid.MoveDirection.Magnitude > 0 or not humanoid.Parent then
            if emoteTrack == trackObj then stopEmote() end
        end
    end)
    return true
end

local setclip = setclipboard or toclipboard

-- =====================================================================
--   ПРОВЕРКА И ИСПРАВЛЕНИЕ ID АНИМАЦИЙ
--   Почему свои анимации были "застывшими": чаще всего вставляют ID
--   предмета из каталога (например, "Stylish Idle" или целый пак),
--   а это НЕ ID анимации. Внутри такого предмета лежит папка с
--   настоящими Animation. Раньше скрипт понимал только одиночную
--   Animation и записывал ID предмета как есть -> анимация не грузилась.
--   Теперь:
--     1) скрипт реально загружает анимацию и проверяет, что она играет
--        (у трека появляется длина);
--     2) если не играет - достаёт настоящий ID из предмета каталога
--        (ищет Animation внутри, с учётом слота: Animation1/2, WalkAnim, ...);
--     3) если и так не вышло - пишет понятную причину, а не ставит "пустую" анимацию.
-- =====================================================================
local MarketplaceService = game:GetService("MarketplaceService")
local Resolver = {ok = {}, map = {}}

-- true = анимация реально загружается, false = нет, nil = проверить нельзя (нет персонажа)
function Resolver.playable(id, timeout)
    id = Util.cleanId(id)
    if not id then return false end
    if id == "0" or Resolver.ok[id] then return true end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local animator = hum and hum:FindFirstChildOfClass("Animator")
    if not animator then return nil end
    local anim = Instance.new("Animation")
    anim.AnimationId = ANIM_PREFIX .. id
    local ok, tr = pcall(function() return animator:LoadAnimation(anim) end)
    if not ok or not tr then return false end
    local t0 = os.clock()
    while tr.Length <= 0 and os.clock() - t0 < (timeout or 4) do task.wait(0.05) end
    local good = tr.Length > 0
    pcall(function() tr:Destroy() end)
    if good then Resolver.ok[id] = true end
    return good
end

-- достаёт настоящие ID анимаций из предмета каталога / пака
function Resolver.fromAsset(id, slotType)
    id = Util.cleanId(id)
    if not id then return nil end
    local key = id .. "|" .. tostring(slotType)
    if Resolver.map[key] ~= nil then return Resolver.map[key] or nil end
    local ok, objs = pcall(function() return game:GetObjects("rbxassetid://" .. id) end)
    if not ok or type(objs) ~= "table" or not objs[1] then
        Resolver.map[key] = false
        return nil
    end
    local found = {}
    for _, root in ipairs(objs) do
        local list = {}
        if root:IsA("Animation") then table.insert(list, root) end
        for _, d in ipairs(root:GetDescendants()) do
            if d:IsA("Animation") then table.insert(list, d) end
        end
        for _, a in ipairs(list) do
            local aid = Util.cleanId(a.AnimationId)
            if aid and aid ~= id and aid ~= "0" then table.insert(found, {name = a.Name, id = aid}) end
        end
        pcall(function() root:Destroy() end)
    end
    if #found == 0 then
        Resolver.map[key] = false
        return nil
    end
    local wanted = SLOTS[slotType] and SLOTS[slotType].anims or {}
    local res = {}
    for i, animName in ipairs(wanted) do
        for _, f in ipairs(found) do
            if f.name == animName then res[i] = f.id break end
        end
    end
    res[1] = res[1] or found[1].id
    if slotType == "Idle" then res[2] = res[2] or (found[2] and found[2].id) or res[1] end
    Resolver.map[key] = res
    return res
end

-- понятная причина, почему анимация не работает
function Resolver.reason(id)
    local ok, info = pcall(function() return MarketplaceService:GetProductInfo(tonumber(id)) end)
    if not ok or type(info) ~= "table" then return "asset not found — check the ID" end
    local at = tonumber(info.AssetTypeId) or 0
    if at == 24 then
        return "animation is private or not allowed in this game"
    elseif (at >= 48 and at <= 56) or at == 61 then
        return "catalog item — copy the real animation ID (executor can't read it)"
    end
    return "'" .. tostring(info.Name) .. "' is not an animation"
end

-- проверяет слот целиком. Возвращает ok, исправленные данные, changed, причина
function Resolver.ensure(slotType, data)
    local value = Util.normalizeSlot(slotType, data)
    if value == nil then return false, nil, false, "invalid ID" end
    local ids = type(value) == "table" and {value[1], value[2]} or {value}
    local changed = false
    for i, id in ipairs(ids) do
        local good = Resolver.playable(id)
        if good == false then
            local res = Resolver.fromAsset(id, slotType)
            local candidate = res and (res[i] or res[1])
            if candidate and Resolver.playable(candidate) ~= false then
                ids[i] = candidate
                changed = true
            else
                return false, nil, false, Resolver.reason(id)
            end
        end
    end
    local out = (slotType == "Idle") and {ids[1], ids[2] or ids[1]} or ids[1]
    return true, out, changed
end

-- =====================================================================
--                           БАЗА АНИМАЦИЙ
-- =====================================================================
local OriginalAnimations = {
    ["Idle"] = {
        ["2016 Animation (mm2)"] = {"387947158", "387947464"},
        ["(UGC) Oh Really?"] = {"98004748982532", "98004748982532"},
        ["Astronaut"] = {"891621366", "891633237"},
        ["Adidas Community"] = {"122257458498464", "102357151005774"},
        ["Bold"] = {"16738333868", "16738334710"},
        ["(UGC) Slasher"] = {"140051337061095", "140051337061095"},
        ["(UGC) Retro"] = {"80479383912838", "80479383912838"},
        ["(UGC) Magician"] = {"139433213852503", "139433213852503"},
        ["(UGC) John Doe"] = {"72526127498800", "72526127498800"},
        ["(UGC) Noli"] = {"139360856809483", "139360856809483"},
        ["(UGC) Coolkid"] = {"95203125292023", "95203125292023"},
        ["(UGC) Survivor Injured"] = {"73905365652295", "73905365652295"},
        ["(UGC) Retro Zombie"] = {"90806086002292", "90806086002292"},
        ["(UGC) 1x1x1x1"] = {"76780522821306", "76780522821306"},
        ["Borock"] = {"3293641938", "3293642554"},
        ["Bubbly"] = {"910004836", "910009958"},
        ["Cartoony"] = {"742637544", "742638445"},
        ["Confident"] = {"1069977950", "1069987858"},
        ["Catwalk Glam"] = {"133806214992291", "94970088341563"},
        ["Cowboy"] = {"1014390418", "1014398616"},
        ["Drooling Zombie"] = {"3489171152", "3489171152"},
        ["Elder"] = {"10921101664", "10921102574"},
        ["Ghost"] = {"616006778", "616008087"},
        ["Knight"] = {"657595757", "657568135"},
        ["Levitation"] = {"616006778", "616008087"},
        ["Mage"] = {"707742142", "707855907"},
        ["MrToilet"] = {"4417977954", "4417978624"},
        ["Ninja"] = {"656117400", "656118341"},
        ["NFL"] = {"92080889861410", "74451233229259"},
        ["OldSchool"] = {"10921230744", "10921232093"},
        ["Patrol"] = {"1149612882", "1150842221"},
        ["Pirate"] = {"750781874", "750782770"},
        ["Default Retarget"] = {"95884606664820", "95884606664820"},
        ["Very Long"] = {"18307781743", "18307781743"},
        ["Sway"] = {"560832030", "560833564"},
        ["Popstar"] = {"1212900985", "1150842221"},
        ["Princess"] = {"941003647", "941013098"},
        ["R6"] = {"12521158637", "12521162526"},
        ["R15 Reanimated"] = {"4211217646", "4211218409"},
        ["Realistic"] = {"17172918855", "17173014241"},
        ["Robot"] = {"616088211", "616089559"},
        ["Sneaky"] = {"1132473842", "1132477671"},
        ["Sports (Adidas)"] = {"18537376492", "18537371272"},
        ["Soldier"] = {"3972151362", "3972151362"},
        ["Stylish"] = {"616136790", "616138447"},
        ["Stylized Female"] = {"4708191566", "4708192150"},
        ["Superhero"] = {"10921288909", "10921290167"},
        ["Toy"] = {"782841498", "782845736"},
        ["Udzal"] = {"3303162274", "3303162549"},
        ["Vampire"] = {"1083445855", "1083450166"},
        ["Werewolf"] = {"1083195517", "1083214717"},
        ["Wicked (Popular)"] = {"118832222982049", "76049494037641"},
        ["No Boundaries (Walmart)"] = {"18747067405", "18747063918"},
        ["Zombie"] = {"616158929", "616160636"},
        ["(UGC) Zombie"] = {"77672872857991", "77672872857991"},
        ["(UGC) TailWag"] = {"129026910898635", "129026910898635"},
        ["[VOTE] warming up"] = {"83573330053643", "83573330053643"},
        ["cesus"] = {"115879733952840", "115879733952840"},
        ["[VOTE] Float"] = {"110375749767299", "110375749767299"},
        ["Sway"] = {"560832030", "560833564"},
        ["Vampire"] = {"1083445855", "1083450166"},
        ["UGC Oneleft"] = {"121217497452435", "121217497452435"},
        ["Realistic"] = {"17172918855", "17173014241"},
        ["AuraFarming"] = {"138665010911335", "138665010911335"},
        ["Borock"] = {"3293641938", "3293642554"},
        ["(UGC) Retro Zombie"] = {"90806086002292", "90806086002292"},
        ["[VOTE] Mech Float"] = {"74447366032908", "74447366032908"},
        ["Badware"] = {"140131631438778", "140131631438778"},
        ["(UGC) Oh Really?"] = {"98004748982532", "98004748982532"},
        ["Wicked \"Dancing Through Life\""] = {"92849173543269", "132238900951109"},
        ["Unboxed By Amazon"] = {"98281136301627", "138183121662404"}
    },
    ["Walk"] = {
        ["Geto"] = "85811471336028",
        ["Patrol"] = "1151231493",
        ["Drooling Zombie"] = "3489174223",
        ["Adidas Community"] = "122150855457006",
        ["Levitation"] = "616013216",
        ["Catwalk Glam"] = "109168724482748",
        ["Knight"] = "10921127095",
        ["Pirate"] = "750785693",
        ["Bold"] = "16738340646",
        ["Sports (Adidas)"] = "18537392113",
        ["Zombie"] = "616168032",
        ["Astronaut"] = "891667138",
        ["Cartoony"] = "742640026",
        ["Ninja"] = "656121766",
        ["Confident"] = "1070017263",
        ["Wicked \"Dancing Through Life\""] = "73718308412641",
        ["Unboxed By Amazon"] = "90478085024465",
        ["Gojo"] = "95643163365384",
        ["R15 Reanimated"] = "4211223236",
        ["Ghost"] = "616013216",
        ["2016 Animation (mm2)"] = "387947975",
        ["(UGC) Zombie"] = "113603435314095",
        ["No Boundaries (Walmart)"] = "18747074203",
        ["Rthro"] = "10921269718",
        ["Werewolf"] = "1083178339",
        ["Wicked (Popular)"] = "92072849924640",
        ["Vampire"] = "1083473930",
        ["Popstar"] = "1212980338",
        ["Mage"] = "707897309",
        ["(UGC) Smooth"] = "76630051272791",
        ["R6"] = "12518152696",
        ["NFL"] = "110358958299415",
        ["Bubbly"] = "910034870",
        ["(UGC) Retro"] = "107806791584829",
        ["(UGC) Retro Zombie"] = "140703855480494",
        ["OldSchool"] = "10921244891",
        ["Elder"] = "10921111375",
        ["Stylish"] = "616146177",
        ["Stylized Female"] = "4708193840",
        ["Robot"] = "616095330",
        ["Sneaky"] = "1132510133",
        ["Superhero"] = "10921298616",
        ["Udzal"] = "3303162967",
        ["Toy"] = "782843345",
        ["Default Retarget"] = "115825677624788",
        ["Princess"] = "941028902",
        ["Cowboy"] = "1014421541"
    },
    ["Run"] = {
        ["Robot"] = "10921250460",
        ["Patrol"] = "1150967949",
        ["Drooling Zombie"] = "3489173414",
        ["Adidas Community"] = "82598234841035",
        ["Heavy Run (Udzal / Borock)"] = "3236836670",
        ["Catwalk Glam"] = "81024476153754",
        ["Knight"] = "10921121197",
        ["Pirate"] = "750783738",
        ["Bold"] = "16738337225",
        ["Sports (Adidas)"] = "18537384940",
        ["Zombie"] = "616163682",
        ["Astronaut"] = "10921039308",
        ["Cartoony"] = "10921076136",
        ["Ninja"] = "656118852",
        ["(UGC) Dog"] = "130072963359721",
        ["Wicked \"Dancing Through Life\""] = "135515454877967",
        ["Unboxed By Amazon"] = "134824450619865",
        ["[UGC] Flipping"] = "124427738251511",
        ["Sneaky"] = "1132494274",
        ["R6"] = "12518152696",
        ["[VOTE] Aura"] = "120142877225965",
        ["Popstar"] = "1212980348",
        ["[UGC] reset"] = "0",
        ["Wicked (Popular)"] = "72301599441680",
        ["[UGC] chibi"] = "85887415033585",
        ["R15 Reanimated"] = "4211220381",
        ["Mage"] = "10921148209",
        ["Ghost"] = "616013216",
        ["Rthro"] = "10921261968",
        ["Confident"] = "1070001516",
        ["Stylized Female"] = "4708192705",
        ["No Boundaries (Walmart)"] = "18747070484",
        ["Elder"] = "10921104374",
        ["Werewolf"] = "10921336997",
        ["[UGC] Girly"] = "128578785610052",
        ["Stylish"] = "10921276116",
        ["(UGC) Pride"] = "116462200642360",
        ["NFL"] = "117333533048078",
        ["(UGC) Soccer"] = "116881956670910",
        ["MrToilet"] = "4417979645",
        ["[VOTE] Float"] = "71267457613791",
        ["Levitation"] = "616010382",
        ["(UGC) Retro"] = "107806791584829",
        ["(UGC) Retro Zombie"] = "140703855480494",
        ["OldSchool"] = "10921240218",
        ["Vampire"] = "10921320299",
        ["furry"] = "102269417125238",
        ["Bubbly"] = "10921057244",
        ["fake wicked"] = "138992096476836",
        ["2016 Animation (mm2)"] = "387947975",
        ["[UGC] ball"] = "132499588684957",
        ["Superhero"] = "10921291831",
        ["Toy"] = "10921306285",
        ["Default Retarget"] = "102294264237491",
        ["Princess"] = "941015281",
        ["Cowboy"] = "1014401683"
    },
    ["Jump"] = {
        ["Robot"] = "616090535",
        ["Patrol"] = "1148811837",
        ["Adidas Community"] = "75290611992385",
        ["Levitation"] = "616008936",
        ["Catwalk Glam"] = "116936326516985",
        ["Knight"] = "910016857",
        ["Pirate"] = "750782230",
        ["Bold"] = "16738336650",
        ["Sports (Adidas)"] = "18537380791",
        ["Zombie"] = "616161997",
        ["Astronaut"] = "891627522",
        ["Cartoony"] = "742637942",
        ["Ninja"] = "656117878",
        ["Confident"] = "1069984524",
        ["Wicked \"Dancing Through Life\""] = "78508480717326",
        ["Unboxed By Amazon"] = "121454505477205",
        ["R6"] = "12520880485",
        ["R15 Reanimated"] = "4211219390",
        ["Ghost"] = "616008936",
        ["Rthro"] = "10921263860",
        ["No Boundaries (Walmart)"] = "18747069148",
        ["Werewolf"] = "1083218792",
        ["Cowboy"] = "1014394726",
        ["UGC"] = "91788124131212",
        ["[VOTE] Animal"] = "131203832825082",
        ["Popstar"] = "1212954642",
        ["Mage"] = "10921149743",
        ["Sneaky"] = "1132489853",
        ["Superhero"] = "10921294559",
        ["Elder"] = "10921107367",
        ["(UGC) Retro"] = "139390570947836",
        ["NFL"] = "119846112151352",
        ["OldSchool"] = "10921242013",
        ["Stylized Female"] = "4708188025",
        ["Stylish"] = "616139451",
        ["Bubbly"] = "910016857",
        ["[VOTE] Float"] = "75611679208549",
        ["[VOTE] Aura"] = "93382302369459",
        ["Vampire"] = "1083455352",
        ["Wicked (Popular)"] = "104325245285198",
        ["Toy"] = "10921308158",
        ["Default Retarget"] = "117150377950987",
        ["Princess"] = "941008832",
        ["[UGC] happy"] = "72388373557525"
    },
    ["Fall"] = {
        ["Robot"] = "616087089",
        ["Patrol"] = "1148863382",
        ["Adidas Community"] = "98600215928904",
        ["Levitation"] = "616005863",
        ["Catwalk Glam"] = "92294537340807",
        ["Knight"] = "10921122579",
        ["Pirate"] = "750780242",
        ["Bold"] = "16738333171",
        ["Sports (Adidas)"] = "18537367238",
        ["Zombie"] = "616157476",
        ["Astronaut"] = "891617961",
        ["Cartoony"] = "742637151",
        ["Ninja"] = "656115606",
        ["Confident"] = "1069973677",
        ["Wicked \"Dancing Through Life\""] = "78147885297412",
        ["Unboxed By Amazon"] = "94788218468396",
        ["R6"] = "12520972571",
        ["[UGC] skydiving"] = "102674302534126",
        ["R15 Reanimated"] = "4211216152",
        ["Rthro"] = "10921262864",
        ["No Boundaries (Walmart)"] = "18747062535",
        ["Werewolf"] = "1083189019",
        ["[VOTE] TPose"] = "139027266704971",
        ["Mage"] = "707829716",
        ["[VOTE] Animal"] = "77069224396280",
        ["Wicked (Popular)"] = "121152442762481",
        ["Popstar"] = "1212900995",
        ["NFL"] = "129773241321032",
        ["OldSchool"] = "10921241244",
        ["Sneaky"] = "1132469004",
        ["Elder"] = "10921105765",
        ["Bubbly"] = "910001910",
        ["Stylish"] = "616134815",
        ["Stylized Female"] = "4708186162",
        ["Vampire"] = "1083443587",
        ["Superhero"] = "10921293373",
        ["Toy"] = "782846423",
        ["Default Retarget"] = "110205622518029",
        ["Princess"] = "941000007",
        ["Cowboy"] = "1014384571"
    },
    ["SwimIdle"] = {
        ["Sneaky"] = "1132506407",
        ["SuperHero"] = "10921297391",
        ["Adidas Community"] = "109346520324160",
        ["Levitation"] = "10921139478",
        ["Catwalk Glam"] = "98854111361360",
        ["Knight"] = "10921125935",
        ["Pirate"] = "750785176",
        ["Bold"] = "16738339817",
        ["Sports (Adidas)"] = "18537387180",
        ["Stylized"] = "4708190607",
        ["Astronaut"] = "891663592",
        ["Cartoony"] = "10921079380",
        ["Wicked (Popular)"] = "113199415118199",
        ["Mage"] = "707894699",
        ["Wicked \"Dancing Through Life\""] = "129183123083281",
        ["Unboxed By Amazon"] = "129126268464847",
        ["R6"] = "12518152696",
        ["Rthro"] = "10921265698",
        ["CowBoy"] = "1014411816",
        ["No Boundaries (Walmart)"] = "18747071682",
        ["Werewolf"] = "10921341319",
        ["NFL"] = "79090109939093",
        ["OldSchool"] = "10921244018",
        ["Robot"] = "10921253767",
        ["Elder"] = "10921110146",
        ["Bubbly"] = "910030921",
        ["Patrol"] = "1151221899",
        ["Vampire"] = "10921325443",
        ["Popstar"] = "1212998578",
        ["Ninja"] = "656118341",
        ["Toy"] = "10921310341",
        ["Confident"] = "1070012133",
        ["Princess"] = "941025398",
        ["Stylish"] = "10921281964"
    },
    ["Swim"] = {
        ["Sneaky"] = "1132500520",
        ["Patrol"] = "1151204998",
        ["Adidas Community"] = "133308483266208",
        ["Levitation"] = "10921138209",
        ["Catwalk Glam"] = "134591743181628",
        ["Knight"] = "10921125160",
        ["Pirate"] = "750784579",
        ["Bold"] = "16738339158",
        ["Sports (Adidas)"] = "18537389531",
        ["Zombie"] = "616165109",
        ["Astronaut"] = "891663592",
        ["Cartoony"] = "10921079380",
        ["Wicked (Popular)"] = "99384245425157",
        ["Mage"] = "707876443",
        ["PopStar"] = "1212998578",
        ["Unboxed By Amazon"] = "105962919001086",
        ["R6"] = "12518152696",
        ["[VOTE] Boat"] = "85689117221382",
        ["Rthro"] = "10921264784",
        ["CowBoy"] = "1014406523",
        ["No Boundaries (Walmart)"] = "18747073181",
        ["Werewolf"] = "10921340419",
        ["NFL"] = "132697394189921",
        ["OldSchool"] = "10921243048",
        ["Wicked \"Dancing Through Life\""] = "110657013921774",
        ["Elder"] = "10921108971",
        ["Bubbly"] = "910028158",
        ["Robot"] = "10921253142",
        ["[VOTE] Aura"] = "80645586378736",
        ["Vampire"] = "10921324408",
        ["Stylish"] = "10921281000",
        ["Toy"] = "10921309319",
        ["SuperHero"] = "10921295495",
        ["Princess"] = "941018893",
        ["Confident"] = "1070009914"
    },
    ["Climb"] = {
        ["Robot"] = "616086039",
        ["Patrol"] = "1148811837",
        ["Adidas Community"] = "88763136693023",
        ["Levitation"] = "10921132092",
        ["Catwalk Glam"] = "119377220967554",
        ["Knight"] = "10921125160",
        ["[VOTE] Animal"] = "124810859712282",
        ["Bold"] = "16738332169",
        ["Sports (Adidas)"] = "18537363391",
        ["Zombie"] = "616156119",
        ["Astronaut"] = "10921032124",
        ["Cartoony"] = "742636889",
        ["Ninja"] = "656114359",
        ["Confident"] = "1069946257",
        ["Wicked \"Dancing Through Life\""] = "129447497744818",
        ["Unboxed By Amazon"] = "121145883950231",
        ["R6"] = "12520982150",
        ["Ghost"] = "616003713",
        ["Rthro"] = "10921257536",
        ["CowBoy"] = "1014380606",
        ["No Boundaries (Walmart)"] = "18747060903",
        ["Mage"] = "707826056",
        ["[VOTE] sticky"] = "77520617871799",
        ["Reanimated R15"] = "4211214992",
        ["Popstar"] = "1213044953",
        ["(UGC) Retro"] = "121075390792786",
        ["NFL"] = "134630013742019",
        ["OldSchool"] = "10921229866",
        ["Sneaky"] = "1132461372",
        ["Elder"] = "845392038",
        ["Stylized Female"] = "4708184253",
        ["Stylish"] = "10921271391",
        ["SuperHero"] = "10921286911",
        ["WereWolf"] = "10921329322",
        ["Vampire"] = "1083439238",
        ["Toy"] = "10921300839",
        ["Wicked (Popular)"] = "131326830509784",
        ["Princess"] = "940996062",
        ["[VOTE] Rope"] = "134977367563514"
    }
}

do
    local data = Util.decode(Util.read(DB_FILE))
    if type(data) == "table" then
        Animations = data
    else
        Animations = Util.copy(OriginalAnimations)
        Util.write(DB_FILE, Util.encode(OriginalAnimations))
    end
    fileAnimations = Util.copy(Animations)
end

local function saveDatabase()
    Util.write(DB_FILE, Util.encode(Animations))
end

-- 100 популярных эмоций Roblox (ID анимаций R15, не каталожные ID).
-- Формат: {"Название", ID}. Проигрываются поверх обычных анимаций.
local EMOTES = {
    {"Wave", 507770239}, {"Point", 507770453}, {"Cheer", 507770677}, {"Laugh", 507770818},
    {"Dance", 507771019}, {"Dance 2", 507776043}, {"Dance 3", 507777268},
    {"Hello", 3344650532}, {"Salute", 3333474484}, {"Shrug", 3334392772}, {"Tilt", 3334538554},
    {"Stadium", 3338055167}, {"Point 2", 3344585679}, {"Applaud", 5915693819}, {"Agree", 4841397952},
    {"Disagree", 4841401869}, {"Happy", 4841405708}, {"Sad", 4841407203}, {"Shy", 3337978742},
    {"Haha", 3337966527}, {"Confused", 4940561610}, {"Cower", 4940563117}, {"Curtsy", 4555816777},
    {"Beckon", 5230598276}, {"Bored", 5230599789}, {"Sleep", 4686925579}, {"Tantrum", 5104341999},
    {"Celebrate", 3338097973}, {"Jumping Wave", 4940564896}, {"Jumping Cheer", 5895324424},
    {"High Wave", 5915690960}, {"Dismissive Wave", 3333272779}, {"Floss Dance", 5917459365},
    {"Robot", 3338025566}, {"Monkey", 3333499508}, {"Fashionable", 3333331310}, {"Baby Dance", 4265725525},
    {"Cha-Cha", 6862001787}, {"Shuffle", 4349242221}, {"Top Rock", 3361276673}, {"Around Town", 3303391864},
    {"Fancy Feet", 3333432454}, {"Hype Dance", 3695333486}, {"Bodybuilder", 3333387824}, {"Idol", 4101966434},
    {"Godlike", 3337994105}, {"Hero Landing", 5104344710}, {"Line Dance", 4049037604}, {"Side to Side", 3333136415},
    {"Dolphin Dance", 5918726674}, {"Samba", 6869766175}, {"Break Dance", 5915648917}, {"Greatest", 3338042785},
    {"Twirl", 3334968680}, {"Dizzy", 3361426436}, {"Fast Hands", 4265701731}, {"Tree", 4049551434},
    {"Power Blast", 4841403964}, {"Swish", 3361481910}, {"Rock On", 5915714366}, {"Block Partier", 6862022283},
    {"Dorky Dance", 4212455378}, {"Zombie", 4210116953}, {"T", 3338010159}, {"Fishing", 3334832150},
    {"Keeping Time", 4555808220}, {"Air Dance", 4555782893}, {"Y", 4349285876}, {"Louder", 3338083565},
    {"Sneaky", 3334424322}, {"Heisman Pose", 3695263073}, {"Jacks", 3338066331}, {"Superhero Reveal", 3695373233},
    {"Air Guitar", 3695300085}, {"Bunny Hop", 4641985101}, {"Sandwich Dance", 4406555273}, {"Chicken Dance", 4841399916},
    {"High Hands", 9710985298}, {"Super Charge", 10478338114}, {"Swag Walk", 10478341260},
    {"Old Town Road - Lil Nas X", 5937560570}, {"Panini Dance - Lil Nas X", 5915713518},
    {"Rodeo Dance - Lil Nas X", 5918728267}, {"HOLIDAY Dance - Lil Nas X", 5937558680},
    {"Country Line Dance - Lil Nas X", 5915712534}, {"Show Dem Wrists - KSI", 7198989668},
    {"Boxing Punch - KSI", 7202863182}, {"Hips Poppin' - Zara Larsson", 6797888062},
    {"Hyperfast 5G Dance", 9408617181}, {"Victory - 24kGoldn", 9178377686}, {"Quiet Waves", 7465981288},
    {"Wanna Play?", 16646423316}, {"Mini Kong", 17000021306}, {"Festive Dance", 15679621440},
    {"Skadoosh - Kung Fu Panda 4", 16371217304}, {"SpongeBob Dance", 18443245017}, {"Shrek Roar", 18524313628},
    {"TMNT Dance", 18665811005}, {"HOT TO GO! - Chappell Roan", 85267023718407}, {"Rasputin - Boney M.", 114872820353992},
}


-- =====================================================================
--                                 UI
-- =====================================================================
local Theme = {
    Bg        = Color3.fromRGB(15, 15, 21),
    Panel     = Color3.fromRGB(22, 22, 31),
    Panel2    = Color3.fromRGB(30, 30, 42),
    Hover     = Color3.fromRGB(41, 41, 57),
    Stroke    = Color3.fromRGB(56, 56, 80),
    Text      = Color3.fromRGB(236, 236, 245),
    SubText   = Color3.fromRGB(152, 152, 176),
    Muted     = Color3.fromRGB(98, 98, 124),
    Accent    = Color3.fromRGB(132, 96, 255),
    Accent2   = Color3.fromRGB(64, 172, 255),
    Danger    = Color3.fromRGB(240, 82, 98),
    DangerDim = Color3.fromRGB(64, 30, 40),
    Success   = Color3.fromRGB(72, 214, 140),
    Warn      = Color3.fromRGB(255, 196, 80),
}
local TypeColor = {
    All      = Theme.Accent,
    Idle     = Color3.fromRGB(130, 160, 255),
    Walk     = Color3.fromRGB(90, 215, 150),
    Run      = Color3.fromRGB(255, 150, 85),
    Jump     = Color3.fromRGB(255, 205, 90),
    Fall     = Color3.fromRGB(195, 125, 255),
    Climb    = Color3.fromRGB(255, 120, 170),
    Swim     = Color3.fromRGB(70, 195, 240),
    SwimIdle = Color3.fromRGB(110, 225, 215),
    Emote    = Color3.fromRGB(255, 110, 120),
    Extra    = Color3.fromRGB(255, 110, 120),
}
local SHADOW_IMG = "rbxassetid://6014261993"

-- =====================================================================
--                               ТЕМЫ
-- =====================================================================
local THEME_FILE = "BaltTheme.json"
local THEME_PRESETS = {
    {name = "Violet",  c1 = Color3.fromRGB(132, 96, 255),  c2 = Color3.fromRGB(64, 172, 255)},
    {name = "Sunset",  c1 = Color3.fromRGB(255, 62, 88),   c2 = Color3.fromRGB(255, 166, 64)},
    {name = "Ocean",   c1 = Color3.fromRGB(0, 118, 255),   c2 = Color3.fromRGB(0, 222, 210)},
    {name = "Mint",    c1 = Color3.fromRGB(30, 200, 120),  c2 = Color3.fromRGB(170, 240, 90)},
    {name = "Sakura",  c1 = Color3.fromRGB(255, 92, 170),  c2 = Color3.fromRGB(190, 110, 255)},
    {name = "Gold",    c1 = Color3.fromRGB(255, 200, 50),  c2 = Color3.fromRGB(255, 118, 40)},
    {name = "Aurora",  c1 = Color3.fromRGB(0, 214, 170),   c2 = Color3.fromRGB(150, 90, 255)},
    {name = "Crimson", c1 = Color3.fromRGB(255, 40, 72),   c2 = Color3.fromRGB(150, 24, 110)},
    {name = "Ice",     c1 = Color3.fromRGB(120, 200, 255), c2 = Color3.fromRGB(225, 245, 255)},
    {name = "Mono",    c1 = Color3.fromRGB(235, 235, 245), c2 = Color3.fromRGB(120, 120, 140)},
}
local ThemeState = {
    preset = "Violet",
    custom1 = Color3.fromRGB(255, 70, 130),
    custom2 = Color3.fromRGB(80, 120, 255),
}

local function hexOf(c)
    return string.format("#%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end

local function parseHex(s)
    s = Util.trim(s):gsub("#", "")
    if not s:match("^%x%x%x%x%x%x$") then return nil end
    return Color3.fromRGB(tonumber(s:sub(1, 2), 16), tonumber(s:sub(3, 4), 16), tonumber(s:sub(5, 6), 16))
end

local function findPreset(name)
    for _, p in ipairs(THEME_PRESETS) do
        if p.name == name then return p end
    end
    return nil
end

local function themeColors()
    if ThemeState.preset == "Custom" then return ThemeState.custom1, ThemeState.custom2 end
    local p = findPreset(ThemeState.preset) or THEME_PRESETS[1]
    return p.c1, p.c2
end

-- Текст на кнопках цвета темы всегда чёрный.
-- (UIGradient на кнопке красит и сам текст, поэтому белый текст
--  становился цветом кнопки и пропадал; чёрный остаётся чёрным.)
local ON_ACCENT = Color3.fromRGB(10, 10, 14)

local function deriveTheme()
    local c1, c2 = themeColors()
    Theme.Accent, Theme.Accent2 = c1, c2
    -- обводки слегка окрашены в цвет темы
    Theme.Stroke = c1:Lerp(c2, 0.5):Lerp(Color3.fromRGB(40, 40, 54), 0.74)
    Theme.OnAccent = ON_ACCENT
    TypeColor.All = c1
end

do
    local data = Util.decode(Util.read(THEME_FILE))
    if type(data) == "table" then
        if type(data.preset) == "string" and (data.preset == "Custom" or findPreset(data.preset)) then
            ThemeState.preset = data.preset
        end
        local c1 = type(data.custom1) == "string" and parseHex(data.custom1)
        local c2 = type(data.custom2) == "string" and parseHex(data.custom2)
        if c1 then ThemeState.custom1 = c1 end
        if c2 then ThemeState.custom2 = c2 end
    end
end
deriveTheme()

local function saveTheme()
    Util.write(THEME_FILE, Util.encode({
        preset = ThemeState.preset,
        custom1 = hexOf(ThemeState.custom1),
        custom2 = hexOf(ThemeState.custom2),
    }))
end

-- реестр объектов, которые перекрашиваются при смене темы
local Themed = {grads = {}, strokes = {}, onAccent = {}, scrolls = {}, hooks = {}, adds = 0}
local function themedAdd(tbl, obj, value)
    tbl[obj] = value or true
    Themed.adds += 1
    if Themed.adds % 300 == 0 then
        task.defer(function()
            for _, t in ipairs({Themed.grads, Themed.strokes, Themed.onAccent, Themed.scrolls}) do
                for o in pairs(t) do
                    if o.Parent == nil then t[o] = nil end
                end
            end
        end)
    end
end

local function themedGradient(rot, reverse)
    local g = Instance.new("UIGradient")
    g.Rotation = rot or 0
    g.Color = reverse and ColorSequence.new(Theme.Accent2, Theme.Accent) or ColorSequence.new(Theme.Accent, Theme.Accent2)
    themedAdd(Themed.grads, g, reverse and "reverse" or "normal")
    return g
end

local function applyTheme()
    deriveTheme()
    local seqN = ColorSequence.new(Theme.Accent, Theme.Accent2)
    local seqR = ColorSequence.new(Theme.Accent2, Theme.Accent)
    for g, mode in pairs(Themed.grads) do
        if g.Parent then g.Color = (mode == "reverse") and seqR or seqN else Themed.grads[g] = nil end
    end
    for s in pairs(Themed.strokes) do
        if s.Parent then s.Color = Theme.Stroke else Themed.strokes[s] = nil end
    end
    for t in pairs(Themed.onAccent) do
        if t.Parent then t.TextColor3 = Theme.OnAccent else Themed.onAccent[t] = nil end
    end
    for sc in pairs(Themed.scrolls) do
        if sc.Parent then sc.ScrollBarImageColor3 = Theme.Accent else Themed.scrolls[sc] = nil end
    end
    for _, fn in ipairs(Themed.hooks) do
        local ok, err = pcall(fn)
        if not ok then warn("[Balt] theme hook:", err) end
    end
end

local UI = {}

local function New(class, props, children)
    local obj = Instance.new(class)
    local parent
    for k, v in pairs(props or {}) do
        if k == "Parent" then parent = v else obj[k] = v end
    end
    for _, c in ipairs(children or {}) do c.Parent = obj end
    if parent then obj.Parent = parent end
    return obj
end

local function Corner(r) return New("UICorner", {CornerRadius = UDim.new(0, r or 8)}) end
local function Round() return New("UICorner", {CornerRadius = UDim.new(1, 0)}) end
local function Stroke(color, thick, transp)
    local s = New("UIStroke", {
        Color = color or Theme.Stroke, Thickness = thick or 1, Transparency = transp or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    })
    if color == nil or color == Theme.Stroke then themedAdd(Themed.strokes, s) end
    return s
end
local function Pad(l, r, t, b)
    return New("UIPadding", {
        PaddingLeft = UDim.new(0, l or 0), PaddingRight = UDim.new(0, r or l or 0),
        PaddingTop = UDim.new(0, t or l or 0), PaddingBottom = UDim.new(0, b or t or l or 0),
    })
end
local function List(dir, pad, halign, valign)
    return New("UIListLayout", {
        FillDirection = dir or Enum.FillDirection.Vertical,
        Padding = UDim.new(0, pad or 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = halign or Enum.HorizontalAlignment.Left,
        VerticalAlignment = valign or Enum.VerticalAlignment.Top,
    })
end
local function Tween(obj, time, props, style, dir)
    local tw = TweenService:Create(obj, TweenInfo.new(time, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out), props)
    tw:Play()
    return tw
end
local function Label(props, children)
    local base = {
        BackgroundTransparency = 1, BorderSizePixel = 0, Font = Enum.Font.Gotham, TextSize = 13,
        TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left, Text = "",
    }
    for k, v in pairs(props) do base[k] = v end
    return New("TextLabel", base, children)
end
local function Panel(props, children)
    local base = {BackgroundColor3 = Theme.Panel, BorderSizePixel = 0}
    for k, v in pairs(props) do base[k] = v end
    local f = New("Frame", base, children)
    Corner(10).Parent = f
    Stroke(Theme.Stroke, 1, 0.55).Parent = f
    return f
end
local function Scroll(props, children)
    local base = {
        BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.Accent, ScrollBarImageTransparency = 0.25,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
    }
    for k, v in pairs(props) do base[k] = v end
    local sc = New("ScrollingFrame", base, children)
    themedAdd(Themed.scrolls, sc)
    return sc
end

-- style: "accent" | "ghost" | "danger"
local function Button(props, style)
    style = style or "ghost"
    local base = {
        AutoButtonColor = false, BorderSizePixel = 0, Font = Enum.Font.GothamBold, TextSize = 13,
        TextColor3 = Theme.Text, Text = "",
    }
    for k, v in pairs(props) do base[k] = v end
    local idle, hover
    if style == "accent" then
        idle, hover = Color3.new(1, 1, 1), Color3.fromRGB(210, 210, 222)
    elseif style == "danger" then
        idle, hover = Theme.DangerDim, Color3.fromRGB(110, 40, 54)
        base.TextColor3 = Color3.fromRGB(255, 150, 160)
    else
        idle, hover = Theme.Panel2, Theme.Hover
    end
    base.BackgroundColor3 = idle
    if style == "accent" then base.TextColor3 = Theme.OnAccent end
    local btn = New("TextButton", base, {Corner(8)})
    if style == "accent" then
        themedGradient(0).Parent = btn
        themedAdd(Themed.onAccent, btn)
    else
        Stroke(style == "danger" and Theme.Danger or Theme.Stroke, 1, style == "danger" and 0.6 or 0.4).Parent = btn
    end
    btn.MouseEnter:Connect(function() Tween(btn, 0.15, {BackgroundColor3 = hover}) end)
    btn.MouseLeave:Connect(function() Tween(btn, 0.15, {BackgroundColor3 = idle}) end)
    return btn
end

local function Input(parent, props)
    local holder = New("Frame", {
        BackgroundColor3 = Theme.Panel2, BorderSizePixel = 0,
        Size = props.Size or UDim2.new(1, 0, 0, 32), Position = props.Position or UDim2.new(),
        LayoutOrder = props.LayoutOrder or 0, Parent = parent,
    }, {Corner(8)})
    local st = Stroke(Theme.Stroke, 1, 0.4)
    st.Parent = holder
    local box = New("TextBox", {
        BackgroundTransparency = 1, Position = UDim2.new(0, 10, 0, 0),
        Size = UDim2.new(1, -20 - (props.RightInset or 0), 1, 0),
        Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = Theme.Text, Text = "",
        PlaceholderText = props.PlaceholderText or "", PlaceholderColor3 = Theme.Muted,
        ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left,
        ClipsDescendants = true, Parent = holder,
    })
    box.Focused:Connect(function() Tween(st, 0.15, {Color = Theme.Accent, Transparency = 0}) end)
    box.FocusLost:Connect(function() Tween(st, 0.15, {Color = Theme.Stroke, Transparency = 0.4}) end)
    return box, holder
end

-- двойное подтверждение для опасных действий
local function withConfirm(btn, confirmText, action)
    local armed, original, token = false, nil, 0
    btn.MouseButton1Click:Connect(function()
        token += 1
        if armed then
            armed = false
            btn.Text = original
            action()
        else
            armed = true
            original = btn.Text
            btn.Text = confirmText
            local my = token
            task.delay(2.5, function()
                if armed and token == my then
                    armed = false
                    btn.Text = original
                end
            end)
        end
    end)
end

-- перетаскивание (мышь + тач). onClick вызывается, если не было перемещения
local function makeDraggable(handle, target, onClick)
    local dragging, moved, dragInput, startPos, startInput = false, false, nil, nil, nil
    handle.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
        dragging, moved = true, false
        dragInput, startInput, startPos = input, input.Position, target.Position
        local conn
        conn = input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                conn:Disconnect()
                if dragging then
                    dragging = false
                    if not moved and onClick then onClick() end
                end
            end
        end)
    end)
    track(UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        local t = input.UserInputType
        if t ~= Enum.UserInputType.MouseMovement and t ~= Enum.UserInputType.Touch then return end
        if t == Enum.UserInputType.Touch and dragInput and dragInput.UserInputType == Enum.UserInputType.Touch and input ~= dragInput then return end
        local delta = input.Position - startInput
        if not moved and Vector2.new(delta.X, delta.Y).Magnitude < 6 then return end
        moved = true
        target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end))
end

-- ---------------------------------------------------------------- ScreenGui
pcall(function()
    local old = BaltGui:FindFirstChild("DraggableGui")
    if old then old:Destroy() end
end)

local gui = New("ScreenGui", {
    Name = "BaltUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 999,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
do
    local placed = false
    if gethui then placed = pcall(function() gui.Parent = gethui() end) end
    if not placed or not gui.Parent then placed = pcall(function() gui.Parent = BaltGui end) end
    if not placed or not gui.Parent then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end
    for _, other in ipairs(gui.Parent:GetChildren()) do
        if other ~= gui and other.Name == "BaltUI" then other:Destroy() end
    end
end

genv.BaltUnload = function()
    running = false
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    table.clear(connections)
    pcall(function() gui:Destroy() end)
end

local function computeScale()
    local vp = camera.ViewportSize
    return math.clamp(math.min(vp.X / 720, vp.Y / 480), 0.55, 1.15)
end
local baseScale = computeScale()

-- ---------------------------------------------------------------- окно
local WIN_W, WIN_H = 690, 420
UI.Root = New("Frame", {
    Name = "Root", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(WIN_W, WIN_H), BackgroundTransparency = 1, Parent = gui,
})
UI.RootScale = New("UIScale", {Scale = baseScale, Parent = UI.Root})
New("ImageLabel", {
    Name = "Shadow", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.new(1, 64, 1, 64), BackgroundTransparency = 1, Image = SHADOW_IMG,
    ImageColor3 = Color3.new(0, 0, 0), ImageTransparency = 0.4, ScaleType = Enum.ScaleType.Slice,
    SliceCenter = Rect.new(49, 49, 450, 450), ZIndex = 0, Parent = UI.Root,
})
UI.Window = New("Frame", {
    Name = "Window", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.Bg,
    BorderSizePixel = 0, ZIndex = 1, Parent = UI.Root,
}, {
    Corner(14),
    New("UIGradient", {Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 216)), Rotation = 90}),
})
UI.WindowStroke = New("UIStroke", {
    Color = Color3.new(1, 1, 1), Thickness = 1.2, Transparency = 0.4,
    ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = UI.Window,
})
themedGradient(35).Parent = UI.WindowStroke

-- верхняя панель
UI.TopBar = New("Frame", {Name = "TopBar", Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1, Parent = UI.Window})
-- логотип: "кристалл" из вложенных ромбов в цветах темы
local function makeMark(parent, size, props)
    local holder = New("Frame", {Size = UDim2.fromOffset(size, size), BackgroundTransparency = 1, Parent = parent})
    for k, v in pairs(props or {}) do holder[k] = v end
    local side = math.floor(size * 0.7 + 0.5)
    local outer = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(side, side),
        Rotation = 45, BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = holder,
    }, {Corner(math.max(3, math.floor(side * 0.26)))})
    themedGradient(0).Parent = outer
    local inset = math.max(3, math.floor(side * 0.2))
    local inner = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, -inset * 2, 1, -inset * 2),
        BackgroundColor3 = Theme.Bg, BorderSizePixel = 0, Parent = outer,
    }, {Corner(math.max(2, math.floor(side * 0.16)))})
    local core = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.46, 0.46),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = inner,
    }, {Corner(math.max(2, math.floor(side * 0.08)))})
    themedGradient(180).Parent = core
    return holder, outer
end

do
    local _, outer = makeMark(UI.TopBar, 40, {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 34, 0.5, 0)})
    UI.LogoMark = outer
    Label({Text = "BALT", Font = Enum.Font.GothamBlack, TextSize = 16, Position = UDim2.fromOffset(62, 9), Size = UDim2.fromOffset(86, 17), Parent = UI.TopBar})
    Label({Text = "animation hub", TextSize = 11, TextColor3 = Theme.SubText, Position = UDim2.fromOffset(62, 27), Size = UDim2.fromOffset(86, 14), Parent = UI.TopBar})
end

local TABS = {"Animation", "Creator", "Configs", "Themes"}
local TAB_W = 94
UI.TabBar = New("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(TAB_W * #TABS + 8, 36), BackgroundColor3 = Theme.Panel, Parent = UI.TopBar,
}, {Corner(11), Stroke(Theme.Stroke, 1, 0.45)})
UI.TabIndicator = New("Frame", {
    Size = UDim2.fromOffset(TAB_W, 28), Position = UDim2.fromOffset(4, 4),
    BackgroundColor3 = Color3.new(1, 1, 1), ZIndex = 1, Parent = UI.TabBar,
}, {Corner(8), themedGradient(0)})
UI.TabButtons = {}
for i, name in ipairs(TABS) do
    UI.TabButtons[name] = New("TextButton", {
        Text = name, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Theme.SubText,
        BackgroundTransparency = 1, AutoButtonColor = false, ZIndex = 2,
        Size = UDim2.fromOffset(TAB_W, 28), Position = UDim2.fromOffset(4 + (i - 1) * TAB_W, 4), Parent = UI.TabBar,
    })
end

UI.HideBtn = Button({Text = "–", TextSize = 18, Size = UDim2.fromOffset(32, 32), Position = UDim2.new(1, -46, 0.5, -16), Parent = UI.TopBar}, "ghost")

do
    local divider = New("Frame", {
        Size = UDim2.new(1, -28, 0, 1), Position = UDim2.fromOffset(14, 52), BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0, Parent = UI.Window,
    })
    local g = themedGradient(0)
    g.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.35), NumberSequenceKeypoint.new(1, 1),
    })
    g.Parent = divider
end

UI.Content = New("Frame", {
    Name = "Content", Position = UDim2.fromOffset(14, 64), Size = UDim2.new(1, -28, 1, -64 - 38),
    BackgroundTransparency = 1, ClipsDescendants = true, Parent = UI.Window,
})

-- нижняя строка статуса (вместо спама уведомлениями)
UI.Footer = New("Frame", {Position = UDim2.new(0, 14, 1, -32), Size = UDim2.new(1, -28, 0, 24), BackgroundTransparency = 1, Parent = UI.Window})
UI.StatusDot = New("Frame", {Size = UDim2.fromOffset(8, 8), Position = UDim2.new(0, 2, 0.5, -4), BackgroundColor3 = Theme.Success, Parent = UI.Footer}, {Round()})
UI.StatusText = Label({
    Text = "Ready", TextSize = 12, TextColor3 = Theme.SubText, Position = UDim2.fromOffset(18, 0),
    Size = UDim2.new(1, -230, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, Parent = UI.Footer,
})
Label({
    Text = "Version: 1.8", TextSize = 11, TextColor3 = Theme.Muted,
    TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -210, 0, 0), Size = UDim2.new(0, 210, 1, 0), Parent = UI.Footer,
})

local statusToken = 0
local function setStatus(text, kind)
    statusToken += 1
    local my = statusToken
    local color = (kind == "error" and Theme.Danger) or (kind == "warn" and Theme.Warn) or (kind == "info" and Theme.Accent2) or Theme.Success
    UI.StatusText.Text = text
    UI.StatusText.TextColor3 = Theme.Text
    UI.StatusDot.BackgroundColor3 = color
    UI.StatusDot.Size = UDim2.fromOffset(12, 12)
    UI.StatusDot.Position = UDim2.new(0, 0, 0.5, -6)
    Tween(UI.StatusDot, 0.35, {Size = UDim2.fromOffset(8, 8), Position = UDim2.new(0, 2, 0.5, -4)}, Enum.EasingStyle.Back)
    Tween(UI.StatusText, 1.5, {TextColor3 = Theme.SubText})
    task.delay(4, function()
        if statusToken == my and UI.StatusText.Parent then
            UI.StatusText.Text = "Ready"
            UI.StatusDot.BackgroundColor3 = Theme.Success
        end
    end)
end

-- =====================================================================
--                   УВЕДОМЛЕНИЯ (в стиле меню)
-- =====================================================================
UI.Toasts = New("Frame", {
    Name = "Toasts", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 16),
    Size = UDim2.new(0, 290, 1, -32), BackgroundTransparency = 1, ZIndex = 50, Parent = gui,
}, {
    New("UIListLayout", {Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Right}),
})
UI.ToastScale = New("UIScale", {Scale = math.clamp(baseScale, 0.8, 1.05), Parent = UI.Toasts})

local TOAST_H, TOAST_MAX = 60, 4
local toastCount, activeToasts = 0, {}

local function fadeToast(t, show, time)
    for _, f in ipairs(t.fades) do
        Tween(f[1], time, {[f[2]] = show and f[3] or 1})
    end
end

local function dismissToast(t)
    if t.closing then return end
    t.closing = true
    for i, x in ipairs(activeToasts) do
        if x == t then table.remove(activeToasts, i) break end
    end
    Tween(t.card, 0.22, {Position = UDim2.fromOffset(40, 0)}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
    fadeToast(t, false, 0.2)
    task.delay(0.2, function()
        Tween(t.holder, 0.18, {Size = UDim2.new(1, 0, 0, 0)})
        task.delay(0.2, function() pcall(function() t.holder:Destroy() end) end)
    end)
end

-- main - крупный текст, sub - пояснение, badge - метка справа
local function Notify(main, sub, badge, badgeColor, duration, kind)
    if not gui.Parent then return end
    duration = math.max(tonumber(duration) or 2.5, 2.5)
    toastCount += 1
    local holder = New("Frame", {Size = UDim2.new(1, 0, 0, TOAST_H), BackgroundTransparency = 1, LayoutOrder = -toastCount, Parent = UI.Toasts})
    local card = New("Frame", {
        Size = UDim2.fromScale(1, 1), Position = UDim2.fromOffset(60, 0), BackgroundColor3 = Theme.Panel,
        BackgroundTransparency = 1, BorderSizePixel = 0, Parent = holder,
    }, {
        Corner(10),
        New("UIGradient", {Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 216)), Rotation = 90}),
    })
    local stroke = Stroke(nil, 1, 1)
    stroke.Parent = card
    local isError = kind == "error"
    local bar = New("Frame", {
        Position = UDim2.new(0, 11, 0, 13), Size = UDim2.new(0, 3, 1, -26), BackgroundColor3 = isError and Theme.Danger or Color3.new(1, 1, 1),
        BackgroundTransparency = 1, BorderSizePixel = 0, Parent = card,
    }, {Round()})
    if not isError then themedGradient(90).Parent = bar end
    local titleL = Label({
        Text = tostring(main or ""), Font = Enum.Font.GothamBold, TextSize = 13, TextTransparency = 1,
        Position = UDim2.fromOffset(24, 11), Size = UDim2.new(1, badge and -104 or -36, 0, 17),
        TextTruncate = Enum.TextTruncate.AtEnd, Parent = card,
    })
    local subL = Label({
        Text = tostring(sub or ""), TextSize = 12, TextColor3 = isError and Color3.fromRGB(255, 150, 160) or Theme.SubText,
        TextTransparency = 1, Position = UDim2.fromOffset(24, 30), Size = UDim2.new(1, -36, 0, 16),
        TextTruncate = Enum.TextTruncate.AtEnd, Parent = card,
    })
    local progress = New("Frame", {
        Position = UDim2.new(0, 11, 1, -5), Size = UDim2.new(1, -22, 0, 2), BackgroundColor3 = isError and Theme.Danger or Color3.new(1, 1, 1),
        BackgroundTransparency = 1, BorderSizePixel = 0, Parent = card,
    }, {Round()})
    if not isError then themedGradient(0).Parent = progress end

    local t = {holder = holder, card = card, fades = {
        {card, "BackgroundTransparency", 0.04}, {stroke, "Transparency", 0.25}, {bar, "BackgroundTransparency", 0},
        {titleL, "TextTransparency", 0}, {subL, "TextTransparency", 0}, {progress, "BackgroundTransparency", 0.45},
    }}
    if badge then
        local color = badgeColor or Theme.Accent
        local b = Label({
            Text = tostring(badge), Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = color, TextTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Center, BackgroundColor3 = color, BackgroundTransparency = 1,
            AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -11, 0, 11), Size = UDim2.fromOffset(64, 18), Parent = card,
        }, {Round()})
        table.insert(t.fades, {b, "TextTransparency", 0})
        table.insert(t.fades, {b, "BackgroundTransparency", 0.82})
    end

    table.insert(activeToasts, t)
    while #activeToasts > TOAST_MAX do dismissToast(activeToasts[1]) end

    Tween(card, 0.35, {Position = UDim2.fromOffset(0, 0)}, Enum.EasingStyle.Back)
    fadeToast(t, true, 0.25)
    Tween(progress, duration, {Size = UDim2.new(0, 0, 0, 2)}, Enum.EasingStyle.Linear)
    card.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dismissToast(t)
        end
    end)
    task.delay(duration, function() dismissToast(t) end)
end

-- совместимость со старыми вызовами NotifyAnim(тип, имя, время)
NotifyAnim = function(title, text, time)
    if SLOTS[title] then
        Notify(text, "Animation applied", TYPE_LABEL[title], TypeColor[title], time)
    elseif title == "Config" then
        Notify(text, "Config loaded", "Config", nil, time)
    else
        Notify(title, text, nil, nil, time)
    end
end

-- страницы
UI.Pages = {}
local function makePage(name)
    local p = New("Frame", {Name = name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = UI.Content})
    UI.Pages[name] = p
    return p
end

local currentTab
local tabCallbacks = {}
local function selectTab(name)
    if currentTab == name then return end
    currentTab = name
    for i, n in ipairs(TABS) do
        local active = n == name
        Tween(UI.TabButtons[n], 0.2, {TextColor3 = active and Theme.OnAccent or Theme.SubText})
        local page = UI.Pages[n]
        if active then
            Tween(UI.TabIndicator, 0.32, {Position = UDim2.fromOffset(4 + (i - 1) * TAB_W, 4)})
            page.Visible = true
            page.Position = UDim2.fromOffset(0, 12)
            Tween(page, 0.28, {Position = UDim2.fromOffset(0, 0)})
        else
            page.Visible = false
        end
    end
    if tabCallbacks[name] then task.spawn(tabCallbacks[name]) end
end
for _, name in ipairs(TABS) do
    UI.TabButtons[name].MouseButton1Click:Connect(function() selectTab(name) end)
end

-- вперёд объявленные функции обновления
local onStateChanged, refreshConfigList, refreshManageList

-- =====================================================================
--                          TAB: ANIMATION
-- =====================================================================
local AnimPage = makePage("Animation")
local SIDEBAR_W = 200

UI.AnimLeft = New("Frame", {Size = UDim2.new(1, -SIDEBAR_W - 10, 1, 0), BackgroundTransparency = 1, Parent = AnimPage})
UI.SearchBox, UI.SearchHolder = Input(UI.AnimLeft, {PlaceholderText = "Search animations...", Size = UDim2.new(1, 0, 0, 32), RightInset = 60})
UI.CountLabel = Label({
    Text = "0", TextSize = 11, TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Right,
    Position = UDim2.new(1, -70, 0, 0), Size = UDim2.new(0, 60, 1, 0), Parent = UI.SearchHolder,
})
UI.AnimScroll = Scroll({Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 1, -40), Parent = UI.AnimLeft}, {
    New("UIGridLayout", {CellSize = UDim2.new(0.5, -4, 0, 38), CellPadding = UDim2.fromOffset(8, 6), SortOrder = Enum.SortOrder.LayoutOrder}),
    New("UIPadding", {PaddingLeft = UDim.new(0, 2), PaddingTop = UDim.new(0, 2), PaddingRight = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4)}),
})
UI.AnimEmpty = Label({
    Text = "Nothing found", TextSize = 13, TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Center,
    Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 60), Visible = false, Parent = UI.AnimLeft,
})

local AnimEntries = {}
local AnimEntryByKey = {}
local currentCategory = "All"
local onEntryClick

local function isEntryActive(e)
    return e.kind == "anim" and Util.sameSlot(lastAnimations[e.type], e.data)
end

local function styleEntry(e)
    local active = isEntryActive(e)
    if e.active == active then return end
    e.active = active
    local color = TypeColor[e.type] or Theme.Accent
    e.stroke.Color = active and color or Theme.Stroke
    e.stroke.Transparency = active and 0.1 or 0.65
    e.dot.Visible = active
    e.nameLabel.Position = UDim2.fromOffset(active and 22 or 12, 0)
    e.nameLabel.Font = active and Enum.Font.GothamBold or Enum.Font.GothamMedium
end

local function createEntry(kind, t, name, data)
    local key = kind .. "|" .. t .. "|" .. name
    local existing = AnimEntryByKey[key]
    if existing then
        existing.data = data
        existing.active = nil
        styleEntry(existing)
        return existing
    end
    local color = TypeColor[t] or Theme.Accent
    local btn = New("TextButton", {AutoButtonColor = false, Text = "", BackgroundColor3 = Theme.Panel2, BorderSizePixel = 0, Parent = UI.AnimScroll}, {Corner(8)})
    local stroke = Stroke(Theme.Stroke, 1, 0.65)
    stroke.Parent = btn
    local e = {
        kind = kind, type = t, name = name, data = data, button = btn, stroke = stroke,
        category = (kind == "anim") and t or "Extra",
        search = (name .. " " .. (TYPE_LABEL[t] or t)):lower(),
        sortKey = name:lower(),
    }
    e.dot = New("Frame", {Size = UDim2.fromOffset(6, 6), Position = UDim2.new(0, 10, 0.5, -3), BackgroundColor3 = color, Visible = false, Parent = btn}, {Round()})
    e.nameLabel = Label({
        Text = name, Font = Enum.Font.GothamMedium, TextSize = 13, Position = UDim2.fromOffset(12, 0),
        Size = UDim2.new(1, -88, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, Parent = btn,
    })
    Label({
        Text = TYPE_LABEL[t] or t, Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = color,
        TextXAlignment = Enum.TextXAlignment.Center, BackgroundTransparency = 0.82, BackgroundColor3 = color,
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(62, 18), Parent = btn,
    }, {Round()})
    btn.MouseEnter:Connect(function() Tween(btn, 0.12, {BackgroundColor3 = Theme.Hover}) end)
    btn.MouseLeave:Connect(function() Tween(btn, 0.12, {BackgroundColor3 = Theme.Panel2}) end)
    btn.MouseButton1Click:Connect(function() onEntryClick(e) end)
    AnimEntryByKey[key] = e
    table.insert(AnimEntries, e)
    styleEntry(e)
    return e
end

local function removeEntry(kind, t, name)
    local key = kind .. "|" .. t .. "|" .. name
    local e = AnimEntryByKey[key]
    if not e then return end
    AnimEntryByKey[key] = nil
    pcall(function() e.button:Destroy() end)
    for i, x in ipairs(AnimEntries) do
        if x == e then table.remove(AnimEntries, i) break end
    end
end

local function reorderEntries()
    table.sort(AnimEntries, function(a, b)
        local oa, ob = TYPE_ORDER[a.type] or 99, TYPE_ORDER[b.type] or 99
        if oa ~= ob then return oa < ob end
        return a.sortKey < b.sortKey
    end)
    for i, e in ipairs(AnimEntries) do
        if e.button.LayoutOrder ~= i then e.button.LayoutOrder = i end
    end
end

local function applyFilter(resetScroll)
    local q = Util.trim(UI.SearchBox.Text):lower()
    local shown = 0
    for _, e in ipairs(AnimEntries) do
        local vis = (currentCategory == "All" or e.category == currentCategory)
            and (q == "" or e.search:find(q, 1, true) ~= nil)
        e.button.Visible = vis
        if vis then shown += 1 end
    end
    UI.CountLabel.Text = tostring(shown)
    UI.AnimEmpty.Visible = shown == 0
    if resetScroll then UI.AnimScroll.CanvasPosition = Vector2.new(0, 0) end
end
do
    local token = 0
    UI.SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
        token += 1
        local my = token
        task.delay(0.08, function()
            if my == token then applyFilter(true) end
        end)
    end)
end

-- боковая панель: категории + текущие анимации по слотам
UI.Side = Panel({Position = UDim2.new(1, -SIDEBAR_W, 0, 0), Size = UDim2.new(0, SIDEBAR_W, 1, 0), Parent = AnimPage})
UI.SideList = Scroll({Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 1, -52), ScrollBarThickness = 2, Parent = UI.Side}, {List(nil, 2), Pad(2, 2, 2, 2)})
UI.SideRows = {}

local function setCategory(cat)
    currentCategory = cat
    for c, row in pairs(UI.SideRows) do
        local active = c == cat
        Tween(row.button, 0.15, {BackgroundTransparency = active and 0 or 1})
        Tween(row.stroke, 0.15, {Transparency = active and 0.35 or 1})
        row.title.TextColor3 = active and Theme.Text or Color3.fromRGB(205, 205, 220)
    end
    applyFilter(true)
end

local function makeSideRow(cat, title, order)
    local color = TypeColor[cat] or Theme.Accent
    local btn = New("TextButton", {
        AutoButtonColor = false, Text = "", BackgroundColor3 = Theme.Panel2, BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 24), LayoutOrder = order, Parent = UI.SideList,
    }, {Corner(7)})
    local st = Stroke(color, 1, 1)
    st.Parent = btn
    local bar = New("Frame", {Size = UDim2.fromOffset(3, 12), Position = UDim2.new(0, 7, 0.5, -6), BackgroundColor3 = color, BorderSizePixel = 0, Parent = btn}, {Round()})
    local titleL = Label({Text = title, Font = Enum.Font.GothamBold, TextSize = 12, Position = UDim2.fromOffset(17, 0), Size = UDim2.new(0, 64, 1, 0), Parent = btn})
    local valueL = Label({
        Text = "", TextSize = 11, TextColor3 = Theme.SubText, Position = UDim2.fromOffset(82, 0),
        Size = UDim2.new(1, -90, 1, 0), TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, Parent = btn,
    })
    btn.MouseEnter:Connect(function() if currentCategory ~= cat then Tween(btn, 0.12, {BackgroundTransparency = 0.5}) end end)
    btn.MouseLeave:Connect(function() if currentCategory ~= cat then Tween(btn, 0.12, {BackgroundTransparency = 1}) end end)
    btn.MouseButton1Click:Connect(function() setCategory(cat) end)
    UI.SideRows[cat] = {button = btn, stroke = st, title = titleL, value = valueL, bar = bar}
end

makeSideRow("All", "All", 0)
for i, t in ipairs(ANIM_TYPES) do makeSideRow(t, TYPE_LABEL[t], i) end
makeSideRow("Extra", "Extra", 20)

local function updateSidebar()
    for _, t in ipairs(ANIM_TYPES) do
        local row = UI.SideRows[t]
        local name = slotName(t)
        row.value.Text = name or "Default"
        row.value.TextColor3 = name and Theme.Text or Theme.Muted
    end
    local total = 0
    for _, e in ipairs(AnimEntries) do if e.kind == "anim" then total += 1 end end
    UI.SideRows.All.value.Text = total .. " anims"
    UI.SideRows.Extra.value.Text = #EMOTES .. " emotes"
end

UI.SideSave = Button({Text = "Save as config", TextSize = 12, Position = UDim2.new(0, 6, 1, -40), Size = UDim2.new(1, -86, 0, 34), Parent = UI.Side}, "accent")
UI.SideReset = Button({Text = "Reset", TextSize = 12, Position = UDim2.new(1, -76, 1, -40), Size = UDim2.new(0, 70, 0, 34), Parent = UI.Side}, "ghost")

withConfirm(UI.SideReset, "Sure?", function()
    for _, t in ipairs(ANIM_TYPES) do
        lastAnimations[t] = nil
        lastNames[t] = nil
    end
    saveState()
    requestApply({restoreDefaults = true})
    onStateChanged()
    setStatus("All slots reset to default animations")
end)

onEntryClick = function(e)
    if e.kind == "anim" then
        task.spawn(function()
            if e.checking then return end
            e.checking = true
            -- проверяем, что анимация реально грузится; ID из каталога исправляем на настоящий
            local okId, fixed, changed, why = Resolver.ensure(e.type, e.data)
            e.checking = false
            if not okId then
                setStatus("Can't apply " .. e.name .. ": " .. tostring(why), "error")
                Notify(e.name, tostring(why), "Error", Theme.Danger, 4, "error")
                return
            end
            if changed then
                e.data = fixed
                if Animations[e.type] and Animations[e.type][e.name] ~= nil then
                    Animations[e.type][e.name] = fixed
                    saveDatabase()
                end
            end
            local ok, reason = setAnimation(e.type, e.data, e.name)
            if ok then
                NotifyAnim(e.type, e.name, 2.5)
                setStatus("Applied " .. e.name .. "  ·  " .. TYPE_LABEL[e.type] .. (changed and "  (ID fixed)" or ""))
                onStateChanged()
            elseif reason ~= "busy" then
                setStatus("Could not apply " .. e.name .. " (" .. tostring(reason) .. ")", "error")
                Notify(e.name, tostring(reason), "Error", Theme.Danger, 4, "error")
            end
        end)
    elseif e.kind == "emote" then
        if PlayEmote(e.data) then
            setStatus("Playing emote " .. e.name, "info")
            Notify(e.name, "Playing emote", "Emote", TypeColor.Emote, 2.5)
        else
            setStatus("Could not play emote " .. e.name, "error")
            Notify(e.name, "Could not play emote", "Error", Theme.Danger, 3, "error")
        end
    end
end

-- =====================================================================
--                           TAB: CREATOR
-- =====================================================================
local CreatorPage = makePage("Creator")

UI.AddPanel = Panel({Size = UDim2.new(0.5, -5, 1, 0), Parent = CreatorPage}, {Pad(12, 12, 12, 12), List(nil, 8)})
Label({Text = "Add animation", Font = Enum.Font.GothamBold, TextSize = 15, Size = UDim2.new(1, 0, 0, 18), LayoutOrder = 1, Parent = UI.AddPanel})

UI.TypeGrid = New("Frame", {Size = UDim2.new(1, 0, 0, 58), BackgroundTransparency = 1, LayoutOrder = 2, Parent = UI.AddPanel}, {
    New("UIGridLayout", {CellSize = UDim2.new(0.25, -5, 0, 26), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder}),
})
local creatorType = "Idle"
UI.TypeChips = {}

UI.NameBox = Input(UI.AddPanel, {PlaceholderText = "Animation name", LayoutOrder = 3})
UI.Id1Box = Input(UI.AddPanel, {PlaceholderText = "AnimID 1", LayoutOrder = 4})
local id2Holder
UI.Id2Box, id2Holder = Input(UI.AddPanel, {PlaceholderText = "AnimID 2 (Idle, optional)", LayoutOrder = 5})
Label({
    Text = "Catalog / bundle IDs are converted to real animation IDs automatically.",
    TextSize = 11, TextColor3 = Theme.Muted, TextWrapped = true, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 6, Parent = UI.AddPanel,
})
UI.CreateBtn = Button({Text = "Create animation", Size = UDim2.new(1, 0, 0, 34), LayoutOrder = 7, Parent = UI.AddPanel}, "accent")

local function setCreatorType(t)
    creatorType = t
    for tt, chip in pairs(UI.TypeChips) do
        local active = tt == t
        local color = TypeColor[tt]
        Tween(chip.button, 0.15, {
            BackgroundColor3 = active and color:Lerp(Theme.Panel2, 0.72) or Theme.Panel2,
            TextColor3 = active and Theme.Text or Theme.SubText,
        })
        Tween(chip.stroke, 0.15, {Color = active and color or Theme.Stroke, Transparency = active and 0 or 0.4})
    end
    id2Holder.Visible = t == "Idle"
end

for i, t in ipairs(ANIM_TYPES) do
    local b = New("TextButton", {
        AutoButtonColor = false, Text = TYPE_LABEL[t], Font = Enum.Font.GothamBold, TextSize = 12,
        TextColor3 = Theme.SubText, BackgroundColor3 = Theme.Panel2, LayoutOrder = i, Parent = UI.TypeGrid,
    }, {Corner(8)})
    local s = Stroke(Theme.Stroke, 1, 0.4)
    s.Parent = b
    UI.TypeChips[t] = {button = b, stroke = s}
    b.MouseButton1Click:Connect(function() setCreatorType(t) end)
end
setCreatorType("Idle")

-- правая часть: управление/удаление
UI.ManagePanel = Panel({Position = UDim2.new(0.5, 5, 0, 0), Size = UDim2.new(0.5, -5, 1, 0), Parent = CreatorPage}, {Pad(12, 12, 12, 12)})
Label({Text = "Manage animations", Font = Enum.Font.GothamBold, TextSize = 15, Size = UDim2.new(1, -80, 0, 18), Parent = UI.ManagePanel})
UI.ManageCount = Label({Text = "", TextSize = 11, TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -80, 0, 0), Size = UDim2.new(0, 80, 0, 18), Parent = UI.ManagePanel})
UI.ManageSearch = Input(UI.ManagePanel, {PlaceholderText = "Search to remove...", Position = UDim2.fromOffset(0, 26)})
UI.ManageScroll = Scroll({Position = UDim2.fromOffset(0, 66), Size = UDim2.new(1, 0, 1, -66), Parent = UI.ManagePanel}, {List(nil, 4)})
UI.ManageMore = Label({Text = "", TextSize = 11, TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 100000, Visible = false, Parent = UI.ManageScroll})

local MANAGE_LIMIT = 60
local manageRows = {}
local manageDirty = true

local function makeManageRow(item, order)
    local color = TypeColor[item.t]
    local row = New("Frame", {Size = UDim2.new(1, -4, 0, 32), BackgroundColor3 = Theme.Panel2, BorderSizePixel = 0, LayoutOrder = order, Parent = UI.ManageScroll}, {Corner(8)})
    Label({Text = item.name, Font = Enum.Font.GothamMedium, TextSize = 12, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -150, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, Parent = row})
    Label({
        Text = TYPE_LABEL[item.t], Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = color,
        TextXAlignment = Enum.TextXAlignment.Center, BackgroundTransparency = 0.82, BackgroundColor3 = color,
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -70, 0.5, 0), Size = UDim2.fromOffset(60, 18), Parent = row,
    }, {Round()})
    local del = Button({Text = "Delete", TextSize = 11, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -5, 0.5, 0), Size = UDim2.fromOffset(58, 24), Parent = row}, "danger")
    withConfirm(del, "Sure?", function()
        if Animations[item.t] then Animations[item.t][item.name] = nil end
        saveDatabase()
        removeEntry("anim", item.t, item.name)
        applyFilter(false)
        updateSidebar()
        refreshManageList()
        setStatus("Removed " .. item.name .. " (" .. TYPE_LABEL[item.t] .. ")", "warn")
    end)
    table.insert(manageRows, row)
end

refreshManageList = function()
    manageDirty = false
    for _, r in ipairs(manageRows) do r:Destroy() end
    table.clear(manageRows)
    local q = Util.trim(UI.ManageSearch.Text):lower()
    local items, total = {}, 0
    for _, t in ipairs(ANIM_TYPES) do
        local db = Animations[t]
        if type(db) == "table" then
            for name in pairs(db) do
                if type(name) == "string" then
                    total += 1
                    if q == "" or (name .. " " .. TYPE_LABEL[t]):lower():find(q, 1, true) then
                        table.insert(items, {t = t, name = name})
                    end
                end
            end
        end
    end
    table.sort(items, function(a, b)
        if a.t ~= b.t then return TYPE_ORDER[a.t] < TYPE_ORDER[b.t] end
        return a.name:lower() < b.name:lower()
    end)
    UI.ManageCount.Text = total .. " total"
    for i = 1, math.min(#items, MANAGE_LIMIT) do makeManageRow(items[i], i) end
    UI.ManageMore.Visible = #items > MANAGE_LIMIT or #items == 0
    UI.ManageMore.Text = (#items == 0) and "Nothing found" or ("+" .. (#items - MANAGE_LIMIT) .. " more — refine your search")
end

do
    local token = 0
    UI.ManageSearch:GetPropertyChangedSignal("Text"):Connect(function()
        token += 1
        local my = token
        task.delay(0.2, function()
            if my == token then refreshManageList() end
        end)
    end)
end
tabCallbacks.Creator = function()
    if manageDirty then refreshManageList() end
end

local creating = false
UI.CreateBtn.MouseButton1Click:Connect(function()
    if creating then return end
    local name = Util.trim(UI.NameBox.Text)
    local raw1, raw2 = Util.trim(UI.Id1Box.Text), Util.trim(UI.Id2Box.Text)
    if name == "" then setStatus("Enter an animation name", "error") return end
    if not Util.cleanId(raw1) then setStatus("Enter a valid AnimID", "error") return end
    creating = true
    UI.CreateBtn.Text = "Checking..."
    task.spawn(function()
        local t = creatorType
        local data = (t == "Idle") and {raw1, Util.cleanId(raw2) and raw2 or raw1} or raw1
        local ok, fixed, changed, reason = Resolver.ensure(t, data)
        if not ok then
            setStatus("Not added: " .. tostring(reason), "error")
            Notify(name, tostring(reason), "Error", Theme.Danger, 4, "error")
            UI.CreateBtn.Text = "Create animation"
            creating = false
            return
        end
        data = fixed
        if changed then setStatus("Catalog ID converted to the real animation ID", "info") end
        Animations[t] = Animations[t] or {}
        local existed = Animations[t][name] ~= nil
        Animations[t][name] = data
        saveDatabase()
        createEntry("anim", t, name, data)
        reorderEntries()
        applyFilter(false)
        updateSidebar()
        refreshManageList()
        UI.NameBox.Text, UI.Id1Box.Text, UI.Id2Box.Text = "", "", ""
        setStatus((existed and "Updated " or "Added ") .. name .. " (" .. TYPE_LABEL[t] .. ")")
        UI.CreateBtn.Text = "Create animation"
        creating = false
    end)
end)

-- =====================================================================
--                           TAB: CONFIGS
-- =====================================================================
local ConfigsPage = makePage("Configs")
local selectedConfig = nil

-- левая колонка: список
UI.CfgLeft = Panel({Size = UDim2.new(0.42, -5, 1, 0), Parent = ConfigsPage}, {Pad(12, 12, 12, 12)})
Label({Text = "Configs", Font = Enum.Font.GothamBold, TextSize = 15, Size = UDim2.new(1, -80, 0, 18), Parent = UI.CfgLeft})
UI.CfgCount = Label({Text = "", TextSize = 11, TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -80, 0, 0), Size = UDim2.new(0, 80, 0, 18), Parent = UI.CfgLeft})
UI.CfgNameBox = Input(UI.CfgLeft, {PlaceholderText = "New config name", Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, -78, 0, 32)})
UI.CfgSaveBtn = Button({Text = "Save", Position = UDim2.new(1, -70, 0, 26), Size = UDim2.new(0, 70, 0, 32), Parent = UI.CfgLeft}, "accent")
UI.CfgScroll = Scroll({Position = UDim2.fromOffset(0, 66), Size = UDim2.new(1, 0, 1, -66 - 40), Parent = UI.CfgLeft}, {List(nil, 6), Pad(2, 3, 2, 2)})
UI.CfgEmpty = Label({
    Text = "No configs yet.\nPick animations and press Save.", TextSize = 12, TextColor3 = Theme.Muted, TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(0, 80), Size = UDim2.new(1, 0, 0, 40), Visible = false, Parent = UI.CfgLeft,
})
UI.ImportBox = Input(UI.CfgLeft, {PlaceholderText = "Paste config code...", Position = UDim2.new(0, 0, 1, -32), Size = UDim2.new(1, -78, 0, 32)})
UI.ImportBtn = Button({Text = "Import", TextSize = 12, Position = UDim2.new(1, -70, 1, -32), Size = UDim2.new(0, 70, 0, 32), Parent = UI.CfgLeft}, "ghost")

-- правая колонка: детали выбранного конфига
UI.CfgRight = Panel({Position = UDim2.new(0.42, 5, 0, 0), Size = UDim2.new(0.58, -5, 1, 0), Parent = ConfigsPage})
UI.CfgDetailsEmpty = Label({
    Text = "Select a config on the left\nor save your current animations as a new one.", TextSize = 12, TextColor3 = Theme.Muted,
    TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), Parent = UI.CfgRight,
})
UI.CfgDetails = Scroll({Size = UDim2.fromScale(1, 1), Visible = false, Parent = UI.CfgRight}, {Pad(12, 12, 12, 12), List(nil, 8)})

UI.CfgHeader = New("Frame", {Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, LayoutOrder = 1, Parent = UI.CfgDetails})
UI.CfgTitle = New("TextBox", {
    BackgroundTransparency = 1, Size = UDim2.new(1, -44, 0, 22), Font = Enum.Font.GothamBold, TextSize = 16,
    TextColor3 = Theme.Text, Text = "", ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left,
    PlaceholderText = "Config name", PlaceholderColor3 = Theme.Muted, ClipsDescendants = true, Parent = UI.CfgHeader,
})
UI.CfgMeta = Label({Text = "", TextSize = 11, TextColor3 = Theme.SubText, RichText = true, Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, -44, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, Parent = UI.CfgHeader})
UI.CfgStar = Button({Text = "☆", TextSize = 18, Position = UDim2.new(1, -34, 0, 4), Size = UDim2.fromOffset(34, 32), Parent = UI.CfgHeader}, "ghost")

UI.CfgSlots = New("Frame", {Size = UDim2.new(1, 0, 0, 8 * 22 + 7 * 2), BackgroundTransparency = 1, LayoutOrder = 2, Parent = UI.CfgDetails}, {List(nil, 2)})
UI.CfgSlotRows = {}
for i, t in ipairs(ANIM_TYPES) do
    local row = New("Frame", {Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = Theme.Panel2, BackgroundTransparency = 0.4, LayoutOrder = i, Parent = UI.CfgSlots}, {Corner(6)})
    New("Frame", {Size = UDim2.fromOffset(3, 10), Position = UDim2.new(0, 7, 0.5, -5), BackgroundColor3 = TypeColor[t], BorderSizePixel = 0, Parent = row}, {Round()})
    Label({Text = TYPE_LABEL[t], Font = Enum.Font.GothamBold, TextSize = 11, Position = UDim2.fromOffset(17, 0), Size = UDim2.new(0, 70, 1, 0), Parent = row})
    local nameL = Label({Text = "", TextSize = 11, Position = UDim2.fromOffset(90, 0), Size = UDim2.new(1, -206, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, Parent = row})
    local idL = Label({Text = "", TextSize = 10, TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -112, 0, 0), Size = UDim2.new(0, 104, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, Parent = row})
    UI.CfgSlotRows[t] = {name = nameL, id = idL}
end

UI.CfgActions = New("Frame", {Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = 3, Parent = UI.CfgDetails}, {List(Enum.FillDirection.Horizontal, 6)})
UI.CfgLoadBtn = Button({Text = "Load", Size = UDim2.new(0.31, -5, 1, 0), LayoutOrder = 1, Parent = UI.CfgActions}, "accent")
UI.CfgOverBtn = Button({Text = "Overwrite", TextSize = 12, Size = UDim2.new(0.23, -5, 1, 0), LayoutOrder = 2, Parent = UI.CfgActions}, "ghost")
UI.CfgExportBtn = Button({Text = "Export", TextSize = 12, Size = UDim2.new(0.23, -5, 1, 0), LayoutOrder = 3, Parent = UI.CfgActions}, "ghost")
UI.CfgDeleteBtn = Button({Text = "Delete", TextSize = 12, Size = UDim2.new(0.23, -5, 1, 0), LayoutOrder = 4, Parent = UI.CfgActions}, "danger")

local cfgCards = {}

local function fmtTime(t)
    local ok, s = pcall(os.date, "%d.%m.%y %H:%M", t)
    return ok and s or "?"
end

local function refreshConfigDetails()
    local cfg = selectedConfig and Configs.list[selectedConfig]
    UI.CfgDetails.Visible = cfg ~= nil
    UI.CfgDetailsEmpty.Visible = cfg == nil
    if not cfg then return end
    UI.CfgTitle.Text = selectedConfig
    local meta = string.format("%d/8 slots  ·  updated %s", Util.countSlots(cfg.anims), fmtTime(cfg.updated))
    if Configs.isCurrent(selectedConfig) then meta = meta .. '  ·  <font color="#48D68C">active</font>' end
    UI.CfgMeta.Text = meta
    local isAuto = Configs.autoload == selectedConfig
    UI.CfgStar.Text = isAuto and "★" or "☆"
    UI.CfgStar.TextColor3 = isAuto and Theme.Warn or Theme.SubText
    for _, t in ipairs(ANIM_TYPES) do
        local v = cfg.anims[t]
        local row = UI.CfgSlotRows[t]
        if v ~= nil then
            row.name.Text = cfg.names[t] or resolveName(t, v) or "Custom"
            row.name.TextColor3 = Theme.Text
            row.id.Text = type(v) == "table" and (v[1] .. (v[2] ~= v[1] and (" / " .. v[2]) or "")) or tostring(v)
        else
            row.name.Text = "Default"
            row.name.TextColor3 = Theme.Muted
            row.id.Text = ""
        end
    end
end

local function selectConfig(name)
    selectedConfig = name
    for n, card in pairs(cfgCards) do
        local active = n == name
        Tween(card.stroke, 0.15, {Color = active and Theme.Accent or Theme.Stroke, Transparency = active and 0 or 0.6})
        Tween(card.button, 0.15, {BackgroundColor3 = active and Theme.Accent:Lerp(Theme.Panel2, 0.82) or Theme.Panel2})
    end
    refreshConfigDetails()
end

refreshConfigList = function()
    for _, card in pairs(cfgCards) do card.button:Destroy() end
    table.clear(cfgCards)
    if selectedConfig and not Configs.list[selectedConfig] then selectedConfig = nil end
    local names = Configs.sortedNames()
    for i, name in ipairs(names) do
        local cfg = Configs.list[name]
        local btn = New("TextButton", {
            AutoButtonColor = false, Text = "", BackgroundColor3 = Theme.Panel2, Size = UDim2.new(1, 0, 0, 46),
            LayoutOrder = i, Parent = UI.CfgScroll,
        }, {Corner(8)})
        local stroke = Stroke(Theme.Stroke, 1, 0.6)
        stroke.Parent = btn
        Label({Text = name, Font = Enum.Font.GothamBold, TextSize = 13, Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -40, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd, Parent = btn})
        local sub = string.format("%d/8 slots  ·  %s", Util.countSlots(cfg.anims), fmtTime(cfg.updated))
        if Configs.isCurrent(name) then sub = sub .. '  ·  <font color="#48D68C">active</font>' end
        Label({Text = sub, TextSize = 11, TextColor3 = Theme.SubText, RichText = true, Position = UDim2.fromOffset(12, 24), Size = UDim2.new(1, -40, 0, 14), TextTruncate = Enum.TextTruncate.AtEnd, Parent = btn})
        if Configs.autoload == name then
            Label({Text = "★", TextSize = 16, TextColor3 = Theme.Warn, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(1, -32, 0, 0), Size = UDim2.new(0, 28, 1, 0), Parent = btn})
        end
        btn.MouseButton1Click:Connect(function() selectConfig(name) end)
        cfgCards[name] = {button = btn, stroke = stroke}
    end
    UI.CfgCount.Text = #names .. " saved"
    UI.CfgEmpty.Visible = #names == 0
    selectConfig(selectedConfig)
end

local pendingOverwrite, pendingToken = nil, 0
UI.CfgSaveBtn.MouseButton1Click:Connect(function()
    local name = Configs.sanitize(UI.CfgNameBox.Text)
    if name == "" then name = Configs.uniqueName("Config " .. (Configs.count() + 1)) end
    if Configs.list[name] and pendingOverwrite ~= name then
        pendingOverwrite = name
        pendingToken += 1
        local my = pendingToken
        UI.CfgSaveBtn.Text = "Replace?"
        setStatus("'" .. name .. "' already exists — press again to overwrite", "warn")
        task.delay(2.5, function()
            if pendingToken == my then
                pendingOverwrite = nil
                UI.CfgSaveBtn.Text = "Save"
            end
        end)
        return
    end
    pendingOverwrite = nil
    pendingToken += 1
    UI.CfgSaveBtn.Text = "Save"
    local ok, how, finalName = Configs.saveCurrent(name)
    if not ok then setStatus(how, "error") return end
    UI.CfgNameBox.Text = ""
    refreshConfigList()
    selectConfig(finalName)
    setStatus(string.format("Config '%s' %s  ·  %d/8 slots", finalName, how, Util.countSlots(Configs.list[finalName].anims)))
end)

UI.CfgLoadBtn.MouseButton1Click:Connect(function()
    if not selectedConfig then return end
    if Configs.apply(selectedConfig) then
        onStateChanged()
        NotifyAnim("Config", selectedConfig, 2.5)
        setStatus("Loaded config '" .. selectedConfig .. "'")
    else
        setStatus("Could not load config", "error")
    end
end)

withConfirm(UI.CfgOverBtn, "Sure?", function()
    if not selectedConfig then return end
    local ok, how, finalName = Configs.saveCurrent(selectedConfig)
    if ok then
        refreshConfigList()
        setStatus("Config '" .. finalName .. "' overwritten with current animations")
    else
        setStatus(how, "error")
    end
end)

UI.CfgExportBtn.MouseButton1Click:Connect(function()
    if not selectedConfig then return end
    local code = Configs.export(selectedConfig)
    if not code then setStatus("Export failed", "error") return end
    if setclip and pcall(setclip, code) then
        setStatus("Config code copied to clipboard", "info")
    else
        UI.ImportBox.Text = code
        setStatus("Clipboard unavailable — code placed into the import field", "warn")
    end
end)

withConfirm(UI.CfgDeleteBtn, "Sure?", function()
    if not selectedConfig then return end
    local name = selectedConfig
    Configs.delete(name)
    selectedConfig = nil
    refreshConfigList()
    setStatus("Deleted config '" .. name .. "'", "warn")
end)

UI.CfgStar.MouseButton1Click:Connect(function()
    if not selectedConfig then return end
    local on = Configs.toggleAutoload(selectedConfig)
    refreshConfigList()
    setStatus(on and ("Autoload: '" .. selectedConfig .. "' will apply on every inject") or "Autoload disabled", "info")
end)

UI.CfgTitle.FocusLost:Connect(function()
    if not selectedConfig then return end
    local ok, res = Configs.rename(selectedConfig, UI.CfgTitle.Text)
    if ok then
        if res ~= selectedConfig then
            selectedConfig = res
            refreshConfigList()
            setStatus("Renamed to '" .. res .. "'")
        end
    else
        UI.CfgTitle.Text = selectedConfig
        setStatus(res, "error")
    end
end)

UI.ImportBtn.MouseButton1Click:Connect(function()
    local text = UI.ImportBox.Text
    if Util.trim(text) == "" and getclipboard then
        local ok, clip = pcall(getclipboard)
        if ok and type(clip) == "string" then text = clip end
    end
    local ok, res = Configs.import(text)
    if ok then
        UI.ImportBox.Text = ""
        refreshConfigList()
        selectConfig(res)
        setStatus("Imported config '" .. res .. "'")
    else
        setStatus(res, "error")
    end
end)

UI.SideSave.MouseButton1Click:Connect(function()
    selectTab("Configs")
    task.wait(0.05)
    pcall(function() UI.CfgNameBox:CaptureFocus() end)
end)

tabCallbacks.Configs = function() refreshConfigList() end

-- =====================================================================
--                            TAB: THEMES
-- =====================================================================
local ThemesPage = makePage("Themes")
UI.ThemeCards = {}
local refreshThemeCards

local function selectThemePreset(name)
    ThemeState.preset = name
    applyTheme()
    saveTheme()
    setStatus("Theme: " .. name, "info")
end

-- левая колонка: пресеты
UI.PresetPanel = Panel({Size = UDim2.new(0.5, -5, 1, 0), Parent = ThemesPage}, {Pad(12, 12, 12, 12)})
Label({Text = "Presets", Font = Enum.Font.GothamBold, TextSize = 15, Size = UDim2.new(1, -80, 0, 18), Parent = UI.PresetPanel})
Label({
    Text = (#THEME_PRESETS + 1) .. " themes", TextSize = 11, TextColor3 = Theme.Muted, TextXAlignment = Enum.TextXAlignment.Right,
    Position = UDim2.new(1, -80, 0, 0), Size = UDim2.new(0, 80, 0, 18), Parent = UI.PresetPanel,
})
UI.PresetScroll = Scroll({Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 1, -26), Parent = UI.PresetPanel}, {
    Pad(2, 2, 2, 2),
    New("UIGridLayout", {CellSize = UDim2.new(0.5, -4, 0, 38), CellPadding = UDim2.fromOffset(8, 6), SortOrder = Enum.SortOrder.LayoutOrder}),
})

local function makeThemeCard(name, c1, c2, order)
    local btn = New("TextButton", {AutoButtonColor = false, Text = "", BackgroundColor3 = Theme.Panel2, LayoutOrder = order, Parent = UI.PresetScroll}, {Corner(8)})
    local st = Stroke(nil, 1, 0.5)
    st.Parent = btn
    local sw = New("Frame", {Position = UDim2.new(0, 8, 0.5, -10), Size = UDim2.fromOffset(34, 20), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = btn}, {Corner(6)})
    local g = New("UIGradient", {Color = ColorSequence.new(c1, c2), Parent = sw})
    Label({Text = name, Font = Enum.Font.GothamBold, TextSize = 12, Position = UDim2.fromOffset(50, 0), Size = UDim2.new(1, -72, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, Parent = btn})
    local check = New("Frame", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(8, 8),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Visible = false, Parent = btn,
    }, {Round()})
    themedGradient(0).Parent = check
    btn.MouseEnter:Connect(function()
        if ThemeState.preset ~= name then Tween(btn, 0.12, {BackgroundColor3 = Theme.Hover}) end
    end)
    btn.MouseLeave:Connect(function() refreshThemeCards() end)
    btn.MouseButton1Click:Connect(function() selectThemePreset(name) end)
    UI.ThemeCards[name] = {button = btn, stroke = st, grad = g, check = check}
end

for i, p in ipairs(THEME_PRESETS) do makeThemeCard(p.name, p.c1, p.c2, i) end
makeThemeCard("Custom", ThemeState.custom1, ThemeState.custom2, #THEME_PRESETS + 1)

refreshThemeCards = function()
    for name, card in pairs(UI.ThemeCards) do
        local active = name == ThemeState.preset
        card.stroke.Color = active and Theme.Accent or Theme.Stroke
        card.stroke.Transparency = active and 0 or 0.5
        card.button.BackgroundColor3 = active and Theme.Accent:Lerp(Theme.Panel2, 0.84) or Theme.Panel2
        card.check.Visible = active
    end
    UI.ThemeCards.Custom.grad.Color = ColorSequence.new(ThemeState.custom1, ThemeState.custom2)
end

-- правая колонка: свой градиент
UI.CustomPanel = Panel({Position = UDim2.new(0.5, 5, 0, 0), Size = UDim2.new(0.5, -5, 1, 0), Parent = ThemesPage}, {Pad(12, 12, 12, 12)})
Label({Text = "Custom theme", Font = Enum.Font.GothamBold, TextSize = 15, Size = UDim2.new(1, -70, 0, 18), Parent = UI.CustomPanel})
UI.SwapBtn = Button({Text = "Swap", TextSize = 11, Position = UDim2.new(1, -58, 0, -2), Size = UDim2.fromOffset(58, 22), Parent = UI.CustomPanel}, "ghost")
UI.CustomPreview = New("Frame", {Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = UI.CustomPanel}, {Corner(8)})
UI.CustomPreviewGrad = New("UIGradient", {Parent = UI.CustomPreview})
UI.CustomPreviewText = Label({Text = "Custom preview", Font = Enum.Font.GothamBold, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), Parent = UI.CustomPreview})
Label({
    Text = "Drag the sliders or type a HEX color — applies instantly.", TextSize = 11, TextColor3 = Theme.Muted,
    TextWrapped = true, Position = UDim2.fromOffset(0, 270), Size = UDim2.new(1, 0, 0, 26), Parent = UI.CustomPanel,
})

local function updateCustomPreview()
    UI.CustomPreviewGrad.Color = ColorSequence.new(ThemeState.custom1, ThemeState.custom2)
    UI.CustomPreviewText.TextColor3 = ON_ACCENT
end
updateCustomPreview()

local themeApplyQueued, themeSaveToken = false, 0
local function onCustomChanged()
    ThemeState.preset = "Custom"
    updateCustomPreview()
    if UI.ThemeCards.Custom then UI.ThemeCards.Custom.grad.Color = ColorSequence.new(ThemeState.custom1, ThemeState.custom2) end
    if not themeApplyQueued then
        themeApplyQueued = true
        task.delay(0.06, function()
            themeApplyQueued = false
            applyTheme()
        end)
    end
    themeSaveToken += 1
    local my = themeSaveToken
    task.delay(0.6, function()
        if my == themeSaveToken then saveTheme() end
    end)
end

-- слайдеры (один общий обработчик перетаскивания)
local HUE_SEQ = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromHSV(0, 1, 1)),
    ColorSequenceKeypoint.new(1 / 6, Color3.fromHSV(1 / 6, 1, 1)),
    ColorSequenceKeypoint.new(2 / 6, Color3.fromHSV(2 / 6, 1, 1)),
    ColorSequenceKeypoint.new(3 / 6, Color3.fromHSV(3 / 6, 1, 1)),
    ColorSequenceKeypoint.new(4 / 6, Color3.fromHSV(4 / 6, 1, 1)),
    ColorSequenceKeypoint.new(5 / 6, Color3.fromHSV(5 / 6, 1, 1)),
    ColorSequenceKeypoint.new(1, Color3.fromHSV(1, 1, 1)),
})
local activeSlider = nil
track(UserInputService.InputChanged:Connect(function(input)
    if activeSlider and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        activeSlider.update(input.Position.X)
    end
end))
track(UserInputService.InputEnded:Connect(function(input)
    if activeSlider and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
        activeSlider = nil
    end
end))

local function makeSlider(parent, y, letter, onChange)
    local row = New("Frame", {Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, Parent = parent})
    Label({Text = letter, Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = Theme.SubText, Size = UDim2.new(0, 14, 1, 0), Parent = row})
    local bar = New("TextButton", {
        AutoButtonColor = false, Text = "", Position = UDim2.new(0, 22, 0.5, -5), Size = UDim2.new(1, -30, 0, 10),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = row,
    }, {Round()})
    local grad = New("UIGradient", {Parent = bar})
    Stroke(Color3.new(0, 0, 0), 1, 0.6).Parent = bar
    local knob = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(14, 14),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = bar,
    }, {Round(), Stroke(Theme.Bg, 2, 0)})
    local s = {value = 0, grad = grad}
    function s.set(v)
        s.value = math.clamp(v, 0, 1)
        knob.Position = UDim2.new(s.value, 0, 0.5, 0)
    end
    function s.update(x)
        local w = bar.AbsoluteSize.X
        if w <= 0 then return end
        s.set((x - bar.AbsolutePosition.X) / w)
        onChange(s.value)
    end
    bar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            activeSlider = s
            s.update(input.Position.X)
        end
    end)
    return s
end

local function makeColorEditor(y, title, key)
    local p = UI.CustomPanel
    local swatch = New("Frame", {Position = UDim2.fromOffset(0, y), Size = UDim2.fromOffset(24, 24), BackgroundColor3 = ThemeState[key], BorderSizePixel = 0, Parent = p}, {Corner(6), Stroke(Color3.new(1, 1, 1), 1, 0.8)})
    Label({Text = title, Font = Enum.Font.GothamBold, TextSize = 12, Position = UDim2.fromOffset(32, y), Size = UDim2.new(1, -130, 0, 24), Parent = p})
    local hexBox = Input(p, {PlaceholderText = "#RRGGBB", Position = UDim2.new(1, -92, 0, y), Size = UDim2.new(0, 92, 0, 24)})
    hexBox.TextSize = 12
    local ed = {h = 0, s = 0, v = 1}
    local hS, sS, vS
    local function visuals()
        local c = ThemeState[key]
        swatch.BackgroundColor3 = c
        if not hexBox:IsFocused() then hexBox.Text = hexOf(c) end
        sS.grad.Color = ColorSequence.new(Color3.fromHSV(ed.h, 0, ed.v), Color3.fromHSV(ed.h, 1, ed.v))
        vS.grad.Color = ColorSequence.new(Color3.new(0, 0, 0), Color3.fromHSV(ed.h, ed.s, 1))
    end
    local function fromSliders()
        ThemeState[key] = Color3.fromHSV(ed.h, ed.s, ed.v)
        visuals()
        onCustomChanged()
    end
    hS = makeSlider(p, y + 32, "H", function(v) ed.h = v; fromSliders() end)
    sS = makeSlider(p, y + 52, "S", function(v) ed.s = v; fromSliders() end)
    vS = makeSlider(p, y + 72, "V", function(v) ed.v = v; fromSliders() end)
    hS.grad.Color = HUE_SEQ
    function ed.load()
        local h, s, v = ThemeState[key]:ToHSV()
        ed.h, ed.s, ed.v = h, s, v
        hS.set(h); sS.set(s); vS.set(v)
        visuals()
    end
    hexBox.FocusLost:Connect(function()
        local c = parseHex(hexBox.Text)
        if c then
            ThemeState[key] = c
            ed.load()
            onCustomChanged()
        else
            hexBox.Text = hexOf(ThemeState[key])
        end
    end)
    ed.load()
    return ed
end

UI.ColorEd1 = makeColorEditor(72, "Gradient color 1", "custom1")
UI.ColorEd2 = makeColorEditor(172, "Gradient color 2", "custom2")

UI.SwapBtn.MouseButton1Click:Connect(function()
    ThemeState.custom1, ThemeState.custom2 = ThemeState.custom2, ThemeState.custom1
    UI.ColorEd1.load()
    UI.ColorEd2.load()
    onCustomChanged()
end)


-- что ещё перекрасить при смене темы
table.insert(Themed.hooks, function()
    for n, b in pairs(UI.TabButtons) do
        b.TextColor3 = (n == currentTab) and Theme.OnAccent or Theme.SubText
    end
    UI.SideRows.All.stroke.Color = Theme.Accent
    UI.SideRows.All.bar.BackgroundColor3 = Theme.Accent
    for _, e in ipairs(AnimEntries) do
        e.active = nil
        styleEntry(e)
    end
    setCreatorType(creatorType)
    selectConfig(selectedConfig)
    refreshThemeCards()
end)

onStateChanged = function()
    for _, e in ipairs(AnimEntries) do styleEntry(e) end
    updateSidebar()
    if currentTab == "Configs" then refreshConfigList() end
end

-- =====================================================================
--                     КНОПКА ОТКРЫТИЯ + ПОКАЗ / СКРЫТИЕ
-- =====================================================================
local function openBaseScale() return math.clamp(baseScale, 0.8, 1.1) end
local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled

UI.OpenHolder = New("Frame", {
    Name = "OpenButton", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 56, 0.5, 0),
    Size = UDim2.fromOffset(58, 58), BackgroundTransparency = 1, ZIndex = 20, Parent = gui,
})
UI.OpenScale = New("UIScale", {Scale = openBaseScale(), Parent = UI.OpenHolder})
-- сама кнопка: тёмное "стекло" как у окна
UI.OpenBtn = New("TextButton", {
    Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.Panel, AutoButtonColor = false, Text = "",
    ZIndex = 21, Parent = UI.OpenHolder,
}, {
    Corner(18),
    New("UIGradient", {Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(160, 160, 180)), Rotation = 90}),
})
-- обводка градиентом темы (медленно вращается)
UI.OpenStroke = New("UIStroke", {
    Color = Color3.new(1, 1, 1), Thickness = 1.6, Transparency = 0.05,
    ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = UI.OpenBtn,
})
UI.OpenStrokeGrad = themedGradient(0)
UI.OpenStrokeGrad.Parent = UI.OpenStroke
-- блик сверху
New("Frame", {
    Position = UDim2.fromOffset(2, 2), Size = UDim2.new(1, -4, 0.55, 0), BackgroundColor3 = Color3.new(1, 1, 1),
    BackgroundTransparency = 0, BorderSizePixel = 0, ZIndex = 22, Parent = UI.OpenBtn,
}, {
    Corner(16),
    New("UIGradient", {Rotation = 90, Transparency = NumberSequence.new(0.9, 1)}),
})
-- логотип
do
    local _, outer = makeMark(UI.OpenBtn, 32, {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, -3), ZIndex = 23})
    UI.OpenMark = outer
end
-- индикатор "меню открыто" (как в доке)
UI.OpenIndicator = New("Frame", {
    AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -6), Size = UDim2.fromOffset(18, 3),
    BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 24, Parent = UI.OpenBtn,
}, {Round()})
themedGradient(0).Parent = UI.OpenIndicator

-- подсказка справа
UI.OpenTip = New("Frame", {
    AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(1, 6, 0.5, 0), Size = UDim2.fromOffset(118, 30),
    BackgroundColor3 = Theme.Panel, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 25, Visible = false, Parent = UI.OpenHolder,
}, {Corner(9)})
UI.OpenTipStroke = Stroke(nil, 1, 1)
UI.OpenTipStroke.Parent = UI.OpenTip
UI.OpenTipTitle = Label({Text = "BALT", Font = Enum.Font.GothamBlack, TextSize = 12, TextTransparency = 1, Position = UDim2.fromOffset(11, 0), Size = UDim2.new(0, 44, 1, 0), ZIndex = 26, Parent = UI.OpenTip})
UI.OpenTipKey = Label({
    Text = "RShift", Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = Theme.SubText, TextTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Center, BackgroundColor3 = Theme.Panel2, BackgroundTransparency = 1,
    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -7, 0.5, 0), Size = UDim2.fromOffset(52, 18), ZIndex = 26, Parent = UI.OpenTip,
}, {Corner(5)})

local tipToken = 0
local function showTip(show)
    if touchOnly then return end
    tipToken += 1
    local my = tipToken
    if show then UI.OpenTip.Visible = true end
    local t = 0.18
    Tween(UI.OpenTip, t, {BackgroundTransparency = show and 0.05 or 1, Position = UDim2.new(1, show and 12 or 6, 0.5, 0)})
    Tween(UI.OpenTipStroke, t, {Transparency = show and 0.2 or 1})
    Tween(UI.OpenTipTitle, t, {TextTransparency = show and 0 or 1})
    Tween(UI.OpenTipKey, t, {TextTransparency = show and 0 or 1, BackgroundTransparency = show and 0 or 1})
    if not show then
        task.delay(t, function()
            if tipToken == my then UI.OpenTip.Visible = false end
        end)
    end
end

local windowOpen = true
local winTween
local markRot = 45
local function setWindowOpen(open)
    windowOpen = open
    if winTween then winTween:Cancel() end
    Tween(UI.OpenIndicator, 0.3, {Size = UDim2.fromOffset(open and 18 or 6, 3), BackgroundTransparency = open and 0 or 0.4}, Enum.EasingStyle.Back)
    if open then
        UI.Root.Visible = true
        UI.RootScale.Scale = baseScale * 0.9
        winTween = Tween(UI.RootScale, 0.32, {Scale = baseScale}, Enum.EasingStyle.Back)
    else
        winTween = Tween(UI.RootScale, 0.15, {Scale = baseScale * 0.85}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        winTween.Completed:Connect(function(state)
            if state == Enum.PlaybackState.Completed and not windowOpen then UI.Root.Visible = false end
        end)
    end
end
local function toggleWindow()
    setWindowOpen(not windowOpen)
    markRot += 90
    Tween(UI.OpenMark, 0.55, {Rotation = markRot}, Enum.EasingStyle.Back)
end

local openHover = false
UI.OpenBtn.MouseEnter:Connect(function()
    openHover = true
    Tween(UI.OpenScale, 0.25, {Scale = openBaseScale() * 1.06}, Enum.EasingStyle.Back)
    Tween(UI.OpenStroke, 0.2, {Thickness = 2.2})
    showTip(true)
end)
UI.OpenBtn.MouseLeave:Connect(function()
    openHover = false
    Tween(UI.OpenScale, 0.25, {Scale = openBaseScale()})
    Tween(UI.OpenStroke, 0.2, {Thickness = 1.6})
    showTip(false)
end)
UI.OpenBtn.MouseButton1Down:Connect(function()
    Tween(UI.OpenScale, 0.1, {Scale = openBaseScale() * 0.93})
end)
UI.OpenBtn.MouseButton1Up:Connect(function()
    Tween(UI.OpenScale, 0.3, {Scale = openBaseScale() * (openHover and 1.06 or 1)}, Enum.EasingStyle.Back)
end)

makeDraggable(UI.OpenBtn, UI.OpenHolder, toggleWindow)
makeDraggable(UI.TopBar, UI.Root)
UI.HideBtn.MouseButton1Click:Connect(function() setWindowOpen(false) end)

track(UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode == Enum.KeyCode.RightShift then toggleWindow() end
end))

-- медленное вращение градиента обводки: бесконечный твин считает движок,
-- скрипту не нужно ничего делать каждый кадр
UI.OpenStrokeGrad.Rotation = 0
TweenService:Create(UI.OpenStrokeGrad, TweenInfo.new(6, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), {Rotation = 360}):Play()

track(camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
    baseScale = computeScale()
    if windowOpen then UI.RootScale.Scale = baseScale end
    UI.OpenScale.Scale = openBaseScale()
    UI.ToastScale.Scale = math.clamp(baseScale, 0.8, 1.05)
end))

-- =====================================================================
--                    НАПОЛНЕНИЕ СПИСКА + ОНЛАЙН-БАЗА
-- =====================================================================
local function buildAnimList()
    -- снимок базы, чтобы онлайн-обновление не ломало обход таблиц
    local snapshot = {}
    for _, t in ipairs(ANIM_TYPES) do
        local db = Animations[t]
        if type(db) == "table" then
            for name, data in pairs(db) do
                if type(name) == "string" and Util.allowedName(name) then
                    table.insert(snapshot, {t, name, data})
                end
            end
        end
    end
    for i, item in ipairs(snapshot) do
        if not running then return end
        createEntry("anim", item[1], item[2], item[3])
        if i % 40 == 0 then
            reorderEntries()
            applyFilter(false)
            RunService.Heartbeat:Wait()
        end
    end
    for _, em in ipairs(EMOTES) do createEntry("emote", "Emote", em[1], em[2]) end
    reorderEntries()
    applyFilter(false)
    updateSidebar()
end

local function compareAnimData(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) == "table" then
        if #a ~= #b then return false end
        for i = 1, #a do
            if tostring(a[i]) ~= tostring(b[i]) then return false end
        end
        return true
    end
    return tostring(a) == tostring(b)
end

local function LoadAndUpdateAnimations()
    local okGet, result = pcall(function()
        return game:HttpGet("https://raw.githubusercontent.com/Gazer-Ha/Gaze-stuff/refs/heads/main/Gaze%20Anim%20Database")
    end)
    if not okGet or type(result) ~= "string" or not loadstring then
        setStatus("Online database unavailable", "warn")
        return
    end
    local fn = loadstring(result)
    local okRun, online = false, nil
    if fn then okRun, online = pcall(fn) end
    if not okRun or type(online) ~= "table" then
        setStatus("Online database unavailable", "warn")
        return
    end

    local changed = {}
    local newCount, updCount = 0, 0
    for animType, typeAnims in pairs(online) do
        if SLOTS[animType] and type(typeAnims) == "table" then
            local fileType = fileAnimations[animType] or {}
            for animName, animData in pairs(typeAnims) do
                if type(animName) == "string" then
                    local fileData = fileType[animName]
                    if fileData == nil then
                        newCount += 1
                        table.insert(changed, {animType, animName, animData})
                    elseif not compareAnimData(animData, fileData) then
                        updCount += 1
                        table.insert(changed, {animType, animName, animData})
                    end
                end
            end
        end
    end

    if #changed == 0 then
        setStatus("Animation database is up to date", "info")
        return
    end
    for _, c in ipairs(changed) do
        Animations[c[1]] = Animations[c[1]] or {}
        Animations[c[1]][c[2]] = c[3]
        if Util.allowedName(c[2]) then createEntry("anim", c[1], c[2], c[3]) end
    end
    saveDatabase()
    fileAnimations = Util.copy(Animations)
    reorderEntries()
    applyFilter(false)
    onStateChanged()
    manageDirty = true
    if currentTab == "Creator" then refreshManageList() end
    setStatus(string.format("Database updated  ·  %d new, %d changed", newCount, updCount), "info")
end

-- старт
selectTab("Animation")
setCategory("All")
refreshThemeCards()
updateSidebar()
setWindowOpen(true)

task.spawn(function()
    buildAnimList()
    setStatus(string.format("Loaded in %.2f s  ·  %d animations", os.clock() - st, #AnimEntries))
    LoadAndUpdateAnimations()
end)

end)

if not BaltOk then
    warn("[Balt] " .. tostring(BaltErr))
end
