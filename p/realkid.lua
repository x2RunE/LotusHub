local CONFIG = {
    URL  = "http://103.238.235.148:999/bfapi/post",
    NOTE = "realkid",

    SCAN_INTERVAL   = 5,
    REPOST_INTERVAL = 30,
    CASTLE_REPOST   = 10,
    CASTLE_RADIUS   = 1000,

    LOW_PLAYER_MAX   = 2,
    LOW_PLAYER_WAIT  = 20,    
    LOW_PLAYER_ELITE = false, 

    BATCH = true,
}

local HttpService = game:GetService("HttpService")
local Players     = game:GetService("Players")
local Lighting    = game:GetService("Lighting")
local RS          = game:GetService("ReplicatedStorage")
local Workspace   = game:GetService("Workspace")

local req = (syn and syn.request) or (http and http.request) or http_request or request
if not req then
    warn("[Reporter] This executor has no HTTP request function.")
    return
end

local genv = getgenv()
if genv.BFReporter and genv.BFReporter.running then
    genv.BFReporter.stop = true
end
genv.BFReporter = { running = true, stop = false }
local STATE = genv.BFReporter
local NOTE = (type(genv.ToolNote) == "string" and genv.ToolNote ~= "" and genv.ToolNote) or CONFIG.NOTE

local SEA = (function()
    local attr = Workspace:GetAttribute("MAP")
    if not attr then return nil end
    local digits = tostring(attr):match("%d+")
    return digits and tonumber(digits) or nil
end)()

local function isAlive(model)
    if not model then return false end
    local hum = model:FindFirstChildOfClass("Humanoid")
    return hum ~= nil and hum.Health > 0
end

local enemies = Workspace:FindFirstChild("Enemies")
local function enemiesFolder()
    if not enemies or not enemies.Parent then enemies = Workspace:FindFirstChild("Enemies") end
    return enemies
end

local function findAliveMob(name)
    local e = enemiesFolder()
    local hit = e and e:FindFirstChild(name)
    if hit and isAlive(hit) then return true end
    hit = RS:FindFirstChild(name)
    return hit ~= nil and isAlive(hit)
end

local RAID_CENTER = Vector3.new(-5545.9873046875, 314.0802307128906, -2964.34912109375)
local RAID_RADIUS_SQ = CONFIG.CASTLE_RADIUS * CONFIG.CASTLE_RADIUS

local function hasRaidMob(container)
    if not container then return false end
    for _, v in ipairs(container:GetChildren()) do
        if v:IsA("Model") then
            local hrp = v:FindFirstChild("HumanoidRootPart")
            if hrp then
                local d = hrp.Position - RAID_CENTER
                if (d.X * d.X + d.Y * d.Y + d.Z * d.Z) <= RAID_RADIUS_SQ
                   and not v:GetAttribute("IsBoss") and isAlive(v) then
                    return true
                end
            end
        end
    end
    return false
end

local function raidIsRunning()
    return hasRaidMob(enemiesFolder()) and hasRaidMob(RS)
end

local MOON_TEXTURES = {
    ["http://www.roblox.com/asset/?id=15493317929"] = "Blue Moon",
    ["http://www.roblox.com/asset/?id=9709149431"]  = "8/8",
    ["http://www.roblox.com/asset/?id=9709149052"]  = "7/8",
    ["http://www.roblox.com/asset/?id=9709143733"]  = "6/8",
    ["http://www.roblox.com/asset/?id=9709150401"]  = "5/8",
    ["http://www.roblox.com/asset/?id=9709135895"]  = "4/8",
    ["http://www.roblox.com/asset/?id=9709150086"]  = "2/8",
    ["http://www.roblox.com/asset/?id=9709139597"]  = "1/8",
    ["http://www.roblox.com/asset/?id=9709149680"]  = "0/8",
}

local function getMoon()
    if SEA ~= 3 then return "nil" end
    local sky = Lighting:FindFirstChild("Sky") or Lighting:FindFirstChild("Space_Skybox")
    if not sky then return "nil" end
    local tex = tostring(sky.MoonTextureId or ""):gsub("rbxassetid://", "http://www.roblox.com/asset/?id=")
    return MOON_TEXTURES[tex] or "nil"
end

local function getMoonPhase()
    local phase = Lighting:GetAttribute("MoonPhase")
    if not phase then return "Unknown" end
    if phase > 5 then return "Fake Moon" end
    if phase < 5 then return "Bad Moon" end
    if genv.isfmended then return "Ended" end
    return "Full Moon"
end

local NIGHT_START, NIGHT_END = 18, 6
local function isNight(clock) return (clock >= NIGHT_START) or (clock < NIGHT_END) end

local function getSecondsToNightStart()
    local now = Lighting.ClockTime
    if isNight(now) then return 0 end
    local delta = now < NIGHT_START and (NIGHT_START - now) or 0
    return math.floor((delta / 24) * 1200)
end

local function send(payload)
    local ok, err = pcall(function()
        local response = req({
            Url = CONFIG.URL,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode(payload),
        })
        local code = response and (response.StatusCode or response.Status) or 0
        if code ~= 200 and code ~= 204 then
            warn("[Reporter] POST failed, HTTP " .. tostring(code))
        end
    end)
    if not ok then warn("[Reporter] Request error: " .. tostring(err)) end
end

local lastSent = {}
local function due(key, interval)
    local t = os.time()
    if lastSent[key] and (t - lastSent[key]) < interval then return false end
    lastSent[key] = t
    return true
end

local function base()
    return {
        JobId     = tostring(game.JobId),
        PlaceId   = game.PlaceId,
        Sea       = SEA,
        Players   = #Players:GetPlayers() .. "/" .. Players.MaxPlayers,
        ClockTime = math.floor(Lighting.ClockTime),
        IsNight   = isNight(Lighting.ClockTime),
        Note      = NOTE,
    }
end

local ELITE = { "Diablo", "Urban", "Deandre" }
local RARE_BOSS = {
    "rip_indra True Form", "Dough King", "Cake Prince",
    "Soul Reaper", "Cursed Captain", "Darkbeard", "Cake Queen"
}

-- 5 boss của Rainbow Haki, đều ở Sea 3. Trái: tên trong game, phải: tên gửi lên API.
-- Captain Elephant phải gửi là "Elephant": API thấy chữ "Captain" thì hiểu thành Cursed Captain (Sea 2) rồi từ chối.
-- Không tính là sự kiện khi xét server ít người, vì Stone và Captain Elephant gần như server nào cũng có.
local HAKI_BOSS = {
    { "Stone", "Stone" },
    { "Hydra Leader", "Hydra Leader" },
    { "Kilo Admiral", "Kilo Admiral" },
    { "Captain Elephant", "Elephant" },
    { "Beautiful Pirate", "Beautiful Pirate" },
}

local startedAt = os.clock()

local function collect()
    local out = {}
    local event = false -- server đang có sự kiện, kể cả khi chưa tới lượt post lại

    for i = 1, #ELITE do
        local name = ELITE[i]
        if findAliveMob(name) then
            event = event or CONFIG.LOW_PLAYER_ELITE
            if due("elite:" .. name, CONFIG.REPOST_INTERVAL) then
                local p = base(); p.Type = "Elite"; p.Elite = name
                out[#out + 1] = p
            end
        end
    end

    for i = 1, #RARE_BOSS do
        local name = RARE_BOSS[i]
        if findAliveMob(name) then
            event = true
            if due("boss:" .. name, CONFIG.REPOST_INTERVAL) then
                local p = base(); p.Type = "Rare Boss"; p["Rare Boss"] = name
                out[#out + 1] = p
            end
        end
    end

    if SEA == 3 then
        for i = 1, #HAKI_BOSS do
            local name, label = HAKI_BOSS[i][1], HAKI_BOSS[i][2]
            if findAliveMob(name) and due("haki:" .. name, CONFIG.REPOST_INTERVAL) then
                local p = base(); p.Type = "Rare Boss"; p["Rare Boss"] = label
                out[#out + 1] = p
            end
        end
    end

    if SEA == 3 and raidIsRunning() then
        event = true
        if due("castle", CONFIG.CASTLE_REPOST) then
            local p = base(); p.Type = "Castle"
            out[#out + 1] = p
        end
    end

    local map = Workspace:FindFirstChild("Map")
    if map and map:FindFirstChild("MysticIsland") then
        event = true
        if due("mirage", CONFIG.REPOST_INTERVAL) then
            local p = base(); p.Type = "Mirage"; p.timetonight = getSecondsToNightStart()
            out[#out + 1] = p
        end
    end

    if getMoon() == "8/8" and getMoonPhase() == "Full Moon" then
        event = true
        if due("moon", CONFIG.REPOST_INTERVAL) then
            local p = base(); p.Type = "Moon"; p.MoonPhase = "Full Moon"
            p.timetonight = getSecondsToNightStart()
            out[#out + 1] = p
        end
    end

    if not event and #Players:GetPlayers() <= CONFIG.LOW_PLAYER_MAX and map
       and os.clock() - startedAt >= CONFIG.LOW_PLAYER_WAIT and due("low", CONFIG.REPOST_INTERVAL) then
        local p = base(); p.Type = "Low Player"
        out[#out + 1] = p
    end

    return out
end

task.spawn(function()
    while true do
        task.wait(CONFIG.SCAN_INTERVAL)
        if STATE.stop then
            STATE.running = false
            break
        end

        local ok, found = pcall(collect)
        if ok then
            if #found > 0 then
                if CONFIG.BATCH then
                    send(found)
                else
                    for i = 1, #found do send(found[i]) end
                end
            end
        else
            warn("[Reporter] Scan error: " .. tostring(found))
        end
    end
end)
