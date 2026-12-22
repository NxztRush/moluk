-- Moluk Mo Hub v8.1 - Categorized Mobile-First UI + Berlin Response Survival + Vehicle & Player Toolkit
-- Single-file Luau script: Maid lifecycle, reactive State, optional JSON Config,
-- horizontal Category Filter Chips, collapsible Accordion Cards, Berlin Response Auto-Respawn/Auto-Heal/Live Scanner.

local function safeService(name)
	local ok, svc = pcall(function() return game:GetService(name) end)
	return ok and svc or nil
end

local Players           = safeService("Players")
local RunService        = safeService("RunService")
local UserInputService  = safeService("UserInputService")
local TweenService      = safeService("TweenService")
local Lighting          = safeService("Lighting")
local HttpService       = safeService("HttpService")
local ReplicatedStorage = safeService("ReplicatedStorage")
local CoreGui           = safeService("CoreGui")
local VirtualUser       = safeService("VirtualUser")
local LogService        = safeService("LogService")

-- ============================================================================
-- 0. RELOAD CLEANUP GUARD
-- ============================================================================
local env = (type(getgenv) == "function" and getgenv()) or _G
if env and type(env.MolukMoHubCleanup) == "function" then
	pcall(env.MolukMoHubCleanup)
	env.MolukMoHubCleanup = nil
end
if type(env) == "table" then
	for k, v in pairs(env) do
		if type(k) == "string" and string.match(k, "^_cf4_") and type(v) == "function" then
			pcall(v)
			env[k] = nil
		end
	end
end

local HUB_VERSION   = "v9.4"
local CONFIG_FILE   = "MolukMoHub_v81_config.json"
local GITHUB_REPO   = "NxztRush/moluk"
local GH_TOKEN_FILE = "MolukMoHub_gh_token.txt"

-- ============================================================================
-- 1. GAME CONFIG (GROUND TRUTH: VERIFIED AERO PATHS FROM LIVE 256-REMOTE DUMP)
-- ============================================================================
local GAME_CONFIG = {
	BerlinResponse = {
		BuildNote = "AeroRemoteServices verified from user live 256-remote dump; Osiris coords stay nil until saved/scanned",
		RespawnRemotePath = nil, -- custom override (nil = use verified AeroRemotes.Respawn)
		HealRemotePath    = nil, -- custom override (nil = use verified AeroRemotes.HealSelf)
		OsirisRevivePos   = nil, -- { x, y, z } nil = unset until saved at Osiris-Krankenhaus or auto-found
		AeroRemotes = {
			HealSelf        = "Aero.AeroRemoteServices.MedicService.HealSelf",
			Revive          = "Aero.AeroRemoteServices.MedicService.Revive",
			GetDowned       = "Aero.AeroRemoteServices.MedicService.GetDowned",
			DeathStateEvent = "Aero.AeroRemoteServices.DeathService.DeathStateChanged",
			DeathGetState   = "Aero.AeroRemoteServices.DeathService.GetState",
			Respawn         = "Aero.AeroRemoteServices.DeathService.Respawn",
			CallMedic       = "Aero.AeroRemoteServices.DeathService.CallMedic",
			InstantRepair   = "Aero.AeroRemoteServices.MechanicService.InstantRepair",
			RefuelAnywhere  = "Aero.AeroRemoteServices.VehicleService.TryFullRefuelAnywhere",
			VehicleLock     = "Aero.AeroRemoteServices.VehicleService.VehicleLock",
			ShowTeamUI      = "Aero.AeroRemoteServices.TeamService.ShowTeamUI",
			JailBuyFree     = "Aero.AeroRemoteServices.JailService.BuyFree",
		},
		RespawnButtonKeywords = { "respawn", "wiederbeleb", "neu start", "spawn", "revive" },
		HealToolKeywords      = { "med", "bandag", "verband", "heal", "erste hilfe", "kit", "aid" },
		HealPromptKeywords    = { "heal", "heilen", "med", "hospital", "krankenhaus", "erste hilfe", "revive", "behandl", "osiris", "arzt" },
		OsirisSearchKeywords  = { "osiris", "krankenhaus", "hospital", "notaufnahme", "behandl", "arzt", "sanitäter", "revive", "wiederbeleb" },
		DownedAttributes      = { "Downed", "IsDowned", "Knocked", "Unconscious", "Ragdoll", "AmBoden", "Incapacitated" },
		ScanKeywords          = { "heal", "med", "bandag", "verband", "respawn", "revive", "down", "spawn", "health", "hospital", "krankenhaus", "osiris" },
	},
}

local function randId(len)
	local chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
	local out = table.create(len)
	for i = 1, len do
		local idx = math.random(1, #chars)
		out[i] = string.sub(chars, idx, idx)
	end
	return table.concat(out)
end

local function create(className, props)
	local ok, inst = pcall(function() return Instance.new(className) end)
	if not ok or not inst then return nil end
	local parent = nil
	for k, v in pairs(props or {}) do
		if k == "Parent" then
			parent = v
		else
			pcall(function() inst[k] = v end)
		end
	end
	if parent then
		pcall(function() inst.Parent = parent end)
	end
	return inst
end

local function isPress(input)
	if not input then return false end
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

local function isMove(input)
	if not input then return false end
	return input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch
end

local function formatDuration(sec)
	local total = math.max(0, math.floor(sec))
	local h = math.floor(total / 3600)
	local m = math.floor((total % 3600) / 60)
	local s = total % 60
	return string.format("%02d:%02d:%02d", h, m, s)
end

local function matchesAnyKeyword(text, keywords)
	if type(text) ~= "string" or text == "" then return false end
	local lower = string.lower(text)
	for _, kw in ipairs(keywords) do
		if string.find(lower, kw, 1, true) then
			return true
		end
	end
	return false
end

local function resolveInstancePath(root, dotPath)
	if not root or type(dotPath) ~= "string" or dotPath == "" then return nil end
	local cur = root
	for seg in string.gmatch(dotPath, "[^%.]+") do
		if seg ~= root.Name then
			cur = cur:FindFirstChild(seg)
			if not cur then return nil end
		end
	end
	return cur
end

local function fireGuiButton(btn)
	if not btn then return false end
	local fired = false
	if type(getconnections) == "function" then
		for _, sigName in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Up" }) do
			local ok, conns = pcall(function() return getconnections(btn[sigName]) end)
			if ok and type(conns) == "table" then
				for _, c in ipairs(conns) do
					local fn = c.Function or c.Fire
					if type(fn) == "function" then
						pcall(fn)
						fired = true
					elseif type(c.Fire) == "function" then
						pcall(function() c:Fire() end)
						fired = true
					end
				end
			end
		end
	end
	return fired
end

-- ============================================================================
-- 2. MAID (LIFECYCLE & RESOURCE TRACKER)
-- ============================================================================
local Maid = {}
Maid.__index = Maid

function Maid.new()
	return setmetatable({ _tasks = {} }, Maid)
end

function Maid:add(taskItem)
	if taskItem ~= nil then
		table.insert(self._tasks, taskItem)
	end
	return taskItem
end

function Maid:clean()
	for i = #self._tasks, 1, -1 do
		local t = self._tasks[i]
		self._tasks[i] = nil
		local kind = typeof(t)
		if kind == "RBXScriptConnection" then
			pcall(function() t:Disconnect() end)
		elseif kind == "Instance" then
			pcall(function() t:Destroy() end)
		elseif type(t) == "function" then
			pcall(t)
		elseif type(t) == "table" and type(t.clean) == "function" then
			pcall(function() t:clean() end)
		end
	end
end

-- ============================================================================
-- 3. THEME & DESIGN TOKENS
-- ============================================================================
local Theme = {
	BgDeep      = Color3.fromRGB(12, 11, 17),
	BgSurface   = Color3.fromRGB(20, 18, 28),
	BgCard      = Color3.fromRGB(27, 24, 38),
	BgCardAlt   = Color3.fromRGB(36, 32, 50),
	Border      = Color3.fromRGB(66, 58, 88),
	Accent      = Color3.fromRGB(168, 108, 224),
	AccentCyan  = Color3.fromRGB(72, 198, 232),
	AccentSoft  = Color3.fromRGB(64, 44, 92),
	TextMain    = Color3.fromRGB(246, 244, 252),
	TextMuted   = Color3.fromRGB(154, 148, 174),
	Green       = Color3.fromRGB(68, 214, 134),
	GreenDark   = Color3.fromRGB(26, 78, 52),
	Amber       = Color3.fromRGB(244, 188, 66),
	Rose        = Color3.fromRGB(238, 94, 120),
	RoseDark    = Color3.fromRGB(86, 30, 44),
}

local SKIN_PRESETS = {
	{ name = "Off",     color = nil,                           material = nil },
	{ name = "Plum",    color = Color3.fromRGB(168, 108, 224), material = Enum.Material.SmoothPlastic },
	{ name = "Cyan",    color = Color3.fromRGB(56, 214, 238),  material = Enum.Material.Neon },
	{ name = "Gold",    color = Color3.fromRGB(244, 194, 66),  material = Enum.Material.Metal },
	{ name = "Stealth", color = Color3.fromRGB(26, 26, 31),    material = Enum.Material.Fabric },
}

local CROSSHAIR_STYLES    = { "Off", "Dot", "Cross", "Circle", "Tactical" }
local CAR_FLY_MODES       = { "Physics", "Velocity" }
local AUTO_HEAL_MODES     = { "Berlin HealSelf", "Heal Prompt", "Medkit Tool", "Custom Remote" }
local OSIRIS_TRAVEL_MODES = { "Direct TP", "Auto-Fly" }
local ESP_COLOR_MODES     = { "Team", "Custom", "Health" }
local ESP_COLOR_PRESETS   = {
	{ name = "Plum",  color = Color3.fromRGB(168, 108, 224) },
	{ name = "Cyan",  color = Color3.fromRGB(56, 214, 238) },
	{ name = "Green", color = Color3.fromRGB(68, 214, 134) },
	{ name = "Amber", color = Color3.fromRGB(244, 188, 66) },
	{ name = "Rose",  color = Color3.fromRGB(238, 94, 120) },
	{ name = "White", color = Color3.fromRGB(245, 245, 250) },
}

local BONES_R15 = {
	{ "Head", "UpperTorso" },
	{ "UpperTorso", "LowerTorso" },
	{ "UpperTorso", "LeftUpperArm" },
	{ "LeftUpperArm", "LeftLowerArm" },
	{ "LeftLowerArm", "LeftHand" },
	{ "UpperTorso", "RightUpperArm" },
	{ "RightUpperArm", "RightLowerArm" },
	{ "RightLowerArm", "RightHand" },
	{ "LowerTorso", "LeftUpperLeg" },
	{ "LeftUpperLeg", "LeftLowerLeg" },
	{ "LeftLowerLeg", "LeftFoot" },
	{ "LowerTorso", "RightUpperLeg" },
	{ "RightUpperLeg", "RightLowerLeg" },
	{ "RightLowerLeg", "RightFoot" },
}

local BONES_R6 = {
	{ "Head", "Torso" },
	{ "Torso", "Left Arm" },
	{ "Torso", "Right Arm" },
	{ "Torso", "Left Leg" },
	{ "Torso", "Right Leg" },
}

-- ============================================================================
-- 4. REACTIVE STATE & OPTIONAL CONFIG STORE
-- ============================================================================
local DEFAULTS = {
	-- Berlin Response: Osiris-Krankenhaus & Survival
	OsirisAutoRevive       = false,
	OsirisTravelMode       = 2, -- 1 = Direct TP, 2 = Auto-Fly
	OsirisDownedHP         = 15,
	OsirisFlySpeed         = 120,
	OsirisCruiseHeight     = 65,
	OsirisReturnAfterRevive = false,
	AutoRespawnEnabled     = false,
	ReturnToDeathSpot      = true,
	RespawnReturnDelay     = 1.2,
	AutoResetLowHP         = false,
	AutoResetThreshold     = 12,
	AutoHealEnabled        = false,
	AutoHealMode           = 1, -- 1 = Berlin HealSelf, 2 = Heal Prompt, 3 = Medkit Tool, 4 = Custom Remote
	AutoHealThreshold      = 55,
	AutoHealCooldown       = 2.0,

	-- Visuals & Camera
	ESPEnabled          = false,
	ESPSkeleton         = true,
	ESPSkeletonWidth    = 2,
	ESPBoxes            = true,
	ESPNames            = true,
	ESPTeamTag          = true,
	ESPDistance         = true,
	ESPHealthBar        = true,
	ESPTeamCheck        = false,
	ESPIgnorePolice     = false,
	ESPColorMode        = 1, -- 1 = Team, 2 = Custom, 3 = Health
	ESPColorPreset      = 2, -- 2 = Cyan
	ESPMaxDist          = 900,
	CrosshairIndex      = 3,
	CrosshairSize       = 18,
	DynamicSpread       = true,
	SteadyCam           = false,
	CameraFOVEnabled    = false,
	CameraFOV           = 85,
	Fullbright          = false,
	FreecamEnabled      = false,
	FreecamSpeed        = 65,
	SkinEnabled         = false,
	SkinIndex           = 1,
	SkinHighlight       = false,

	-- Vehicle
	CarFlyEnabled       = false,
	CarFlyMode          = 1, -- 1 = Physics, 2 = Velocity
	CarFlyPadVisible    = true,
	CarFlySpeed         = 95,
	CarFlyBoostMult     = 1.6,
	CarFlyPitchGain     = 1.25,
	CarFlyHoverGlide    = 0.88,
	CarFlyAutoBank      = true,
	CarNoclip           = false,
	CarAutoFlip         = false,
	CarBoostForce       = 65,
	CarFlingPower       = 18000,
	CarFlingDuration    = 1.4,
	CarRamFlingEnabled  = false,

	-- Player
	WalkSpeedEnabled    = false,
	WalkSpeed           = 24,
	JumpPowerEnabled    = false,
	JumpPower           = 65,
	InfiniteJump        = false,
	PlayerNoclip        = false,
	PlayerFlyEnabled    = false,
	PlayerFlySpeed      = 65,
	PlayerFlingPower    = 12000,
	PlayerFlingDuration = 1.2,
	TouchFlingEnabled   = false,
	TouchFlingPower     = 8500,
	AntiAFK             = true,
	LowGFX              = false,
}

local ACTIVE_MODULE_KEYS = {
	"OsirisAutoRevive", "AutoRespawnEnabled", "AutoResetLowHP", "AutoHealEnabled",
	"ESPEnabled", "CameraFOVEnabled", "Fullbright", "FreecamEnabled", "SteadyCam", "SkinEnabled",
	"CarFlyEnabled", "CarNoclip", "CarAutoFlip", "CarRamFlingEnabled",
	"WalkSpeedEnabled", "JumpPowerEnabled", "InfiniteJump", "PlayerNoclip", "PlayerFlyEnabled", "TouchFlingEnabled", "LowGFX",
}

local function createStateStore(defaults)
	local values = {}
	local listeners = {}
	local anyListeners = {}
	for k, v in pairs(defaults) do values[k] = v end

	local store = {}
	function store.get(key) return values[key] end
	function store.all()
		local copy = {}
		for k, v in pairs(values) do copy[k] = v end
		return copy
	end
	function store.on(key, fn)
		if not listeners[key] then listeners[key] = {} end
		table.insert(listeners[key], fn)
	end
	function store.onAny(fn)
		table.insert(anyListeners, fn)
	end
	function store.set(key, val, silent)
		if values[key] == val then return end
		values[key] = val
		if not silent then
			if listeners[key] then
				for _, fn in ipairs(listeners[key]) do pcall(fn, val) end
			end
			for _, fn in ipairs(anyListeners) do pcall(fn, key, val) end
		end
	end
	function store.resetAll()
		for k, v in pairs(defaults) do store.set(k, v, false) end
	end
	return store
end

local function canUseFS()
	return type(writefile) == "function"
		and type(readfile) == "function"
		and type(isfile) == "function"
		and HttpService ~= nil
end

local function saveConfig(store)
	if not canUseFS() then return false, "Executor hat kein writefile" end
	local ok, err = pcall(function()
		local payload = {
			version = HUB_VERSION,
			data = store.all(),
			berlin = {
				RespawnRemotePath = GAME_CONFIG.BerlinResponse.RespawnRemotePath,
				HealRemotePath    = GAME_CONFIG.BerlinResponse.HealRemotePath,
				OsirisRevivePos   = GAME_CONFIG.BerlinResponse.OsirisRevivePos,
			},
		}
		writefile(CONFIG_FILE, HttpService:JSONEncode(payload))
	end)
	return ok, ok and "Config gespeichert" or tostring(err)
end

local function loadConfig(store)
	if not canUseFS() then return false, "Executor hat kein readfile" end
	local exists = false
	pcall(function() exists = isfile(CONFIG_FILE) end)
	if not exists then return false, "Keine Config-Datei gefunden" end
	local ok, err = pcall(function()
		local decoded = HttpService:JSONDecode(readfile(CONFIG_FILE))
		if type(decoded) == "table" and type(decoded.data) == "table" then
			for k, v in pairs(decoded.data) do
				if DEFAULTS[k] ~= nil and type(v) == type(DEFAULTS[k]) then
					store.set(k, v, false)
				end
			end
		end
		if type(decoded) == "table" and type(decoded.berlin) == "table" then
			if type(decoded.berlin.RespawnRemotePath) == "string" then
				GAME_CONFIG.BerlinResponse.RespawnRemotePath = decoded.berlin.RespawnRemotePath
			end
			if type(decoded.berlin.HealRemotePath) == "string" then
				GAME_CONFIG.BerlinResponse.HealRemotePath = decoded.berlin.HealRemotePath
			end
			if type(decoded.berlin.OsirisRevivePos) == "table"
				and type(decoded.berlin.OsirisRevivePos.x) == "number"
				and type(decoded.berlin.OsirisRevivePos.y) == "number"
				and type(decoded.berlin.OsirisRevivePos.z) == "number"
			then
				GAME_CONFIG.BerlinResponse.OsirisRevivePos = {
					x = decoded.berlin.OsirisRevivePos.x,
					y = decoded.berlin.OsirisRevivePos.y,
					z = decoded.berlin.OsirisRevivePos.z,
				}
			end
		end
	end)
	return ok, ok and "Config geladen" or tostring(err)
end

-- ============================================================================
-- 4B. DELTA-SAFE TOP-LEVEL MODULE BUILDERS (KEEPS EVERY FUNCTION < 100 LOCALS)
-- ============================================================================
local function resolveParentGui(lp)
	-- Delta Mobile & modern executors prefer gethui() so game PlayerGui resets never wipe the hub
	local okHui, hui = pcall(function() return type(gethui) == "function" and gethui() or nil end)
	if okHui and hui then return hui end
	if CoreGui then
		local okCg = pcall(function() return CoreGui.Name end)
		if okCg then return CoreGui end
	end
	if lp then
		local pg = nil
		pcall(function() pg = lp:FindFirstChildOfClass("PlayerGui") or lp:WaitForChild("PlayerGui", 6) end)
		if pg then return pg end
	end
	return CoreGui
end

local function createOverlays(gui, maid, S, isMobileLayout, getViewport)
	-- Toast Notifications
	local toastFrame = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, isMobileLayout and 54 or 18),
		Size = UDim2.fromOffset(290, 36),
		BackgroundColor3 = Theme.BgCard,
		BackgroundTransparency = 0.06,
		Visible = false,
		ZIndex = 240,
		Parent = gui,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = toastFrame })
	local toastStroke = create("UIStroke", { Color = Theme.Accent, Thickness = 1.2, Transparency = 0.2, Parent = toastFrame })
	local toastLbl = create("TextLabel", {
		Size = UDim2.new(1, -24, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = Theme.TextMain,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 241,
		Parent = toastFrame,
	})

	local toastSerial = 0
	local function showToast(msg, color)
		toastSerial = toastSerial + 1
		local myId = toastSerial
		toastLbl.Text = tostring(msg)
		toastStroke.Color = color or Theme.Accent
		toastFrame.Visible = true
		task.delay(2.4, function()
			if toastSerial == myId and toastFrame and toastFrame.Parent then
				toastFrame.Visible = false
			end
		end)
	end

	-- Custom Crosshair Overlay
	local chRoot = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(120, 120),
		BackgroundTransparency = 1,
		Visible = true,
		ZIndex = 90,
		Parent = gui,
	})
	local chDot = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(5, 5), BackgroundColor3 = Theme.TextMain, ZIndex = 92, Parent = chRoot })
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = chDot })
	local chTop   = create("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0.5, -8), Size = UDim2.fromOffset(2, 12), BackgroundColor3 = Theme.TextMain, ZIndex = 92, Parent = chRoot })
	local chBot   = create("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.5, 8),  Size = UDim2.fromOffset(2, 12), BackgroundColor3 = Theme.TextMain, ZIndex = 92, Parent = chRoot })
	local chLeft  = create("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(0.5, -8, 0.5, 0), Size = UDim2.fromOffset(12, 2), BackgroundColor3 = Theme.TextMain, ZIndex = 92, Parent = chRoot })
	local chRight = create("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0.5, 8, 0.5, 0),  Size = UDim2.fromOffset(12, 2), BackgroundColor3 = Theme.TextMain, ZIndex = 92, Parent = chRoot })
	local chRing  = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(34, 34), BackgroundTransparency = 1, ZIndex = 91, Parent = chRoot })
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = chRing })
	create("UIStroke", { Color = Theme.Accent, Thickness = 1.6, Transparency = 0.25, Parent = chRing })

	-- Shared Multi-Touch Flight Pad
	local padState = { locked = false, joyVec = Vector2.zero, vertManual = 0, boostActive = false }
	local joyWin = create("Frame", {
		Size = UDim2.fromOffset(212, 200),
		Position = UDim2.new(0, 16, 1, -222),
		BackgroundColor3 = Theme.BgSurface,
		BackgroundTransparency = 0.08,
		Visible = S.get("CarFlyPadVisible"),
		ZIndex = 175,
		Parent = gui,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 18), Parent = joyWin })
	create("UIStroke", { Color = Theme.Accent, Thickness = 1.2, Transparency = 0.35, Parent = joyWin })

	local joyHeader = create("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, Active = true, ZIndex = 176, Parent = joyWin })
	create("TextLabel", { Size = UDim2.new(1, -72, 1, 0), Position = UDim2.fromOffset(12, 0), BackgroundTransparency = 1, Text = "Flight Pad", TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 177, Parent = joyHeader })
	local joyLockBtn  = create("TextButton", { Size = UDim2.fromOffset(28, 28), Position = UDim2.new(1, -60, 0, 2), BackgroundTransparency = 1, Text = "🔓", TextColor3 = Theme.TextMuted, Font = Enum.Font.GothamBold, TextSize = 13, ZIndex = 178, Parent = joyHeader })
	local joyCloseBtn = create("TextButton", { Size = UDim2.fromOffset(28, 28), Position = UDim2.new(1, -30, 0, 2), BackgroundTransparency = 1, Text = "×", TextColor3 = Theme.TextMuted, Font = Enum.Font.GothamBold, TextSize = 18, ZIndex = 178, Parent = joyHeader })

	local padRing = create("Frame", { Size = UDim2.fromOffset(126, 126), Position = UDim2.fromOffset(12, 42), BackgroundColor3 = Theme.BgCard, Active = true, ZIndex = 176, Parent = joyWin })
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = padRing })
	create("UIStroke", { Color = Theme.Border, Thickness = 1.2, Transparency = 0.3, Parent = padRing })
	local padKnob = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(50, 50), BackgroundColor3 = Theme.Accent, ZIndex = 178, Parent = padRing })
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = padKnob })
	create("UIStroke", { Color = Theme.TextMain, Thickness = 1.2, Transparency = 0.25, Parent = padKnob })
	local padHit = create("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, AutoButtonColor = false, Active = true, Text = "", ZIndex = 179, Parent = padRing })

	local upBtn = create("TextButton", { Size = UDim2.fromOffset(54, 46), Position = UDim2.fromOffset(146, 42), BackgroundColor3 = Theme.BgCardAlt, AutoButtonColor = false, Text = "▲", TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBlack, TextSize = 15, ZIndex = 177, Parent = joyWin })
	create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = upBtn })
	create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.35, Parent = upBtn })
	local downBtn = create("TextButton", { Size = UDim2.fromOffset(54, 46), Position = UDim2.fromOffset(146, 94), BackgroundColor3 = Theme.BgCardAlt, AutoButtonColor = false, Text = "▼", TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBlack, TextSize = 15, ZIndex = 177, Parent = joyWin })
	create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = downBtn })
	create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.35, Parent = downBtn })
	local boostBtn = create("TextButton", { Size = UDim2.fromOffset(54, 40), Position = UDim2.fromOffset(146, 146), BackgroundColor3 = Theme.BgCardAlt, AutoButtonColor = false, Text = "⚡", TextColor3 = Theme.TextMuted, Font = Enum.Font.GothamBlack, TextSize = 15, ZIndex = 177, Parent = joyWin })
	create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = boostBtn })
	create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.35, Parent = boostBtn })

	local padActiveInput, upActiveInput, downActiveInput, joyDragInput = nil, nil, nil, nil
	local joyDragOffset, padRadius = Vector2.zero, 38
	local function resetPad()
		padActiveInput = nil; padState.joyVec = Vector2.zero; padKnob.Position = UDim2.fromScale(0.5, 0.5)
	end
	local function updatePadFromScreen(pos)
		local center = padRing.AbsolutePosition + (padRing.AbsoluteSize * 0.5)
		local delta = Vector2.new(pos.X - center.X, pos.Y - center.Y)
		if delta.Magnitude > padRadius then delta = delta.Unit * padRadius end
		padKnob.Position = UDim2.fromOffset(padRing.AbsoluteSize.X * 0.5 + delta.X, padRing.AbsoluteSize.Y * 0.5 + delta.Y)
		padState.joyVec = Vector2.new(math.clamp(delta.X / padRadius, -1, 1), math.clamp(-delta.Y / padRadius, -1, 1))
	end

	padHit.InputBegan:Connect(function(i)
		if padActiveInput == nil and isPress(i) then padActiveInput = i; updatePadFromScreen(i.Position) end
	end)
	upBtn.InputBegan:Connect(function(i)
		if upActiveInput == nil and isPress(i) then upActiveInput = i; padState.vertManual = 1; upBtn.BackgroundColor3 = Theme.AccentSoft end
	end)
	downBtn.InputBegan:Connect(function(i)
		if downActiveInput == nil and isPress(i) then downActiveInput = i; padState.vertManual = -1; downBtn.BackgroundColor3 = Theme.AccentSoft end
	end)
	boostBtn.MouseButton1Click:Connect(function()
		padState.boostActive = not padState.boostActive
		boostBtn.BackgroundColor3 = padState.boostActive and Theme.GreenDark or Theme.BgCardAlt
		boostBtn.TextColor3 = padState.boostActive and Theme.Green or Theme.TextMuted
	end)
	joyLockBtn.MouseButton1Click:Connect(function()
		padState.locked = not padState.locked
		joyLockBtn.Text = padState.locked and "🔒" or "🔓"
		joyLockBtn.TextColor3 = padState.locked and Theme.Accent or Theme.TextMuted
	end)
	joyCloseBtn.MouseButton1Click:Connect(function() S.set("CarFlyPadVisible", false) end)
	S.on("CarFlyPadVisible", function(on) joyWin.Visible = on; if not on then resetPad() end end)

	joyHeader.InputBegan:Connect(function(i)
		if not padState.locked and joyDragInput == nil and isPress(i) then
			joyDragInput = i
			joyDragOffset = Vector2.new(i.Position.X - joyWin.AbsolutePosition.X, i.Position.Y - joyWin.AbsolutePosition.Y)
		end
	end)
	maid:add(UserInputService.InputChanged:Connect(function(i)
		if not isMove(i) then return end
		if padActiveInput ~= nil and i == padActiveInput then
			updatePadFromScreen(i.Position)
		elseif joyDragInput ~= nil and i == joyDragInput and joyWin.Visible then
			local curVp = getViewport()
			local tx = math.clamp(i.Position.X - joyDragOffset.X, 6, math.max(6, curVp.X - joyWin.AbsoluteSize.X - 6))
			local ty = math.clamp(i.Position.Y - joyDragOffset.Y, 6, math.max(6, curVp.Y - joyWin.AbsoluteSize.Y - 6))
			joyWin.Position = UDim2.fromOffset(tx, ty)
		end
	end))
	maid:add(UserInputService.InputEnded:Connect(function(i)
		if padActiveInput ~= nil and i == padActiveInput then resetPad() end
		if joyDragInput ~= nil and i == joyDragInput then joyDragInput = nil end
		if upActiveInput ~= nil and i == upActiveInput then
			upActiveInput = nil; if padState.vertManual == 1 then padState.vertManual = 0 end; upBtn.BackgroundColor3 = Theme.BgCardAlt
		end
		if downActiveInput ~= nil and i == downActiveInput then
			downActiveInput = nil; if padState.vertManual == -1 then padState.vertManual = 0 end; downBtn.BackgroundColor3 = Theme.BgCardAlt
		end
	end))
	maid:add(UserInputService.WindowFocusReleased:Connect(function()
		resetPad(); joyDragInput = nil; upActiveInput = nil; downActiveInput = nil; padState.vertManual = 0
		upBtn.BackgroundColor3 = Theme.BgCardAlt; downBtn.BackgroundColor3 = Theme.BgCardAlt
	end))

	-- Edge Floating Action Button (FAB)
	local fab = create("TextButton", {
		Size = UDim2.fromOffset(54, 54),
		Position = UDim2.new(1, -68, 0.32, 0),
		BackgroundColor3 = Theme.BgSurface,
		AutoButtonColor = false,
		Text = "⋈",
		TextColor3 = Theme.TextMain,
		Font = Enum.Font.GothamBlack,
		TextSize = 22,
		Visible = false,
		ZIndex = 220,
		Parent = gui,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fab })
	create("UIStroke", { Color = Theme.Accent, Thickness = 1.6, Transparency = 0.15, Parent = fab })
	local fabDot = create("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -4, 0, 4),
		Size = UDim2.fromOffset(11, 11),
		BackgroundColor3 = Theme.Green,
		ZIndex = 222,
		Parent = fab,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fabDot })

	return {
		showToast = showToast,
		pad = padState,
		fab = fab,
		fabDot = fabDot,
		ch = { root = chRoot, dot = chDot, top = chTop, bot = chBot, left = chLeft, right = chRight, ring = chRing },
	}
end

local function createESPModule(lp, gui, maid, S)
	local espRoot = create("Frame", {
		Name = "_mh_esp_layer",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = false,
		ZIndex = 70,
		Parent = gui,
	})
	local espPool = {}
	local espMetaAccum = 0

	local function resolveESPColor(plr, hum)
		local mode = S.get("ESPColorMode")
		if mode == 1 then
			return (plr.Team and plr.Team.TeamColor and plr.Team.TeamColor.Color) or Theme.Accent
		elseif mode == 2 then
			local preset = ESP_COLOR_PRESETS[S.get("ESPColorPreset")] or ESP_COLOR_PRESETS[2]
			return preset.color
		else
			local pct = hum and (math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)) or 1
			if pct > 0.6 then return Theme.Green elseif pct > 0.3 then return Theme.Amber else return Theme.Rose end
		end
	end

	local function setLine2D(line, a, b, thickness, col)
		local dx, dy = b.X - a.X, b.Y - a.Y
		local len = math.sqrt(dx * dx + dy * dy)
		if len < 1 then line.Visible = false; return end
		line.Position = UDim2.fromOffset((a.X + b.X) * 0.5, (a.Y + b.Y) * 0.5)
		line.Size = UDim2.fromOffset(math.floor(len + 0.5), thickness)
		line.Rotation = math.deg(math.atan2(dy, dx))
		line.BackgroundColor3 = col
		line.Visible = true
	end

	local function clearESPForPlayer(plr)
		local e = espPool[plr]
		if not e then return end
		if e.highlight then pcall(function() e.highlight:Destroy() end) end
		if e.billboard then pcall(function() e.billboard:Destroy() end) end
		if e.lines then
			for _, ln in ipairs(e.lines) do pcall(function() ln:Destroy() end) end
		end
		espPool[plr] = nil
	end

	local function clearAllESP()
		for plr in pairs(espPool) do clearESPForPlayer(plr) end
	end
	maid:add(clearAllESP)
	maid:add(Players.PlayerRemoving:Connect(clearESPForPlayer))
	S.on("ESPEnabled", function(on) if not on then clearAllESP() end end)

	local function ensureESPEntry(plr)
		local entry = espPool[plr]
		if entry then return entry end
		local lines = table.create(#BONES_R15)
		for i = 1, #BONES_R15 do
			lines[i] = create("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(0, 2),
				BackgroundColor3 = Theme.AccentCyan,
				BorderSizePixel = 0,
				Visible = false,
				ZIndex = 72,
				Parent = espRoot,
			})
		end
		entry = { lines = lines, highlight = nil, billboard = nil, label = nil, hpBg = nil, hpFill = nil }
		espPool[plr] = entry
		return entry
	end

	return function(cam, myHrp, dtSafe)
		if not S.get("ESPEnabled") or not cam then
			if next(espPool) ~= nil then clearAllESP() end
			return
		end
		espMetaAccum = espMetaAccum + dtSafe
		local doMeta = (espMetaAccum >= 0.08)
		if doMeta then espMetaAccum = 0 end

		local maxDist = S.get("ESPMaxDist")
		local showSkel = S.get("ESPSkeleton")
		local skelW = S.get("ESPSkeletonWidth")
		local showBox = S.get("ESPBoxes")
		local showName = S.get("ESPNames")
		local showTeamTag = S.get("ESPTeamTag")
		local showDist = S.get("ESPDistance")
		local showHP = S.get("ESPHealthBar")
		local teamCheck = S.get("ESPTeamCheck")
		local ignorePol = S.get("ESPIgnorePolice")

		local seen = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= lp then
				seen[plr] = true
				local skip = false
				if teamCheck and lp.Team and plr.Team and plr.Team == lp.Team then skip = true end
				if ignorePol and plr.Team and string.find(string.lower(plr.Team.Name), "pol", 1, true) then skip = true end

				local tChar = plr.Character
				local tRoot = tChar and tChar:FindFirstChild("HumanoidRootPart")
				local tHead = tChar and tChar:FindFirstChild("Head")
				local tHum = tChar and tChar:FindFirstChildOfClass("Humanoid")
				local dist = (myHrp and tRoot) and (tRoot.Position - myHrp.Position).Magnitude or 0

				if skip or not tChar or not tRoot or not tHum or tHum.Health <= 0 or dist > maxDist then
					clearESPForPlayer(plr)
				else
					local entry = ensureESPEntry(plr)
					local col = resolveESPColor(plr, tHum)

					if showSkel then
						local bones = tChar:FindFirstChild("UpperTorso") and BONES_R15 or BONES_R6
						local usedCount = 0
						for idx, pair in ipairs(bones) do
							local pA = tChar:FindFirstChild(pair[1])
							local pB = tChar:FindFirstChild(pair[2])
							local ln = entry.lines[idx]
							if ln and pA and pB and pA:IsA("BasePart") and pB:IsA("BasePart") then
								local vA, onA = cam:WorldToViewportPoint(pA.Position)
								local vB, onB = cam:WorldToViewportPoint(pB.Position)
								if (onA or onB) and vA.Z > 0 and vB.Z > 0 then
									setLine2D(ln, vA, vB, skelW, col)
								else
									ln.Visible = false
								end
							elseif ln then
								ln.Visible = false
							end
							usedCount = idx
						end
						for idx = usedCount + 1, #entry.lines do entry.lines[idx].Visible = false end
					else
						for _, ln in ipairs(entry.lines) do ln.Visible = false end
					end

					if doMeta then
						if showBox then
							if not entry.highlight or entry.highlight.Parent ~= tChar then
								if entry.highlight then pcall(function() entry.highlight:Destroy() end) end
								entry.highlight = create("Highlight", {
									Name = "_mh_esp_hl", FillTransparency = 0.85, OutlineTransparency = 0.1,
									FillColor = col, OutlineColor = col, Parent = tChar,
								})
							else
								entry.highlight.FillColor = col; entry.highlight.OutlineColor = col
							end
						elseif entry.highlight then
							pcall(function() entry.highlight:Destroy() end); entry.highlight = nil
						end

						if showName or showDist or showHP then
							local adornee = tHead or tRoot
							if not entry.billboard or entry.billboard.Adornee ~= adornee then
								if entry.billboard then pcall(function() entry.billboard:Destroy() end) end
								entry.billboard = create("BillboardGui", {
									Name = "_mh_esp_bb", Adornee = adornee, Size = UDim2.fromOffset(190, 38),
									StudsOffset = Vector3.new(0, 2.5, 0), AlwaysOnTop = true, Parent = gui,
								})
								entry.label = create("TextLabel", {
									Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 0),
									BackgroundTransparency = 1, TextStrokeTransparency = 0.3, TextColor3 = col,
									Font = Enum.Font.GothamBold, TextSize = 11, Parent = entry.billboard,
								})
								entry.hpBg = create("Frame", {
									AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 22),
									Size = UDim2.fromOffset(66, 5), BackgroundColor3 = Theme.BgDeep, BorderSizePixel = 0, Parent = entry.billboard,
								})
								create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = entry.hpBg })
								entry.hpFill = create("Frame", {
									Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.Green, BorderSizePixel = 0, Parent = entry.hpBg,
								})
								create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = entry.hpFill })
							end
							local parts = {}
							if showTeamTag and plr.Team then table.insert(parts, "[" .. plr.Team.Name .. "]") end
							if showName then table.insert(parts, plr.DisplayName) end
							if showDist and myHrp then table.insert(parts, math.floor(dist) .. "m") end
							if entry.label then
								entry.label.Visible = (#parts > 0)
								entry.label.Text = table.concat(parts, " ")
								entry.label.TextColor3 = col
							end
							if entry.hpBg and entry.hpFill then
								entry.hpBg.Visible = showHP
								if showHP then
									local pct = math.clamp(tHum.Health / math.max(tHum.MaxHealth, 1), 0, 1)
									entry.hpFill.Size = UDim2.fromScale(pct, 1)
									entry.hpFill.BackgroundColor3 = (pct > 0.6 and Theme.Green) or (pct > 0.3 and Theme.Amber) or Theme.Rose
								end
							end
						elseif entry.billboard then
							pcall(function() entry.billboard:Destroy() end)
							entry.billboard = nil; entry.label = nil; entry.hpBg = nil; entry.hpFill = nil
						end
					end
				end
			end
		end
		for plr in pairs(espPool) do
			if not seen[plr] then clearESPForPlayer(plr) end
		end
	end
end

local function createBerlinRemotes(lp, maid, showToast)
	local aero = GAME_CONFIG.BerlinResponse.AeroRemotes
	local serverDowned = false
	local lastStateRaw = "none"
	local lastPoll = 0

	local function getRem(path)
		if not ReplicatedStorage or not path then return nil end
		return resolveInstancePath(ReplicatedStorage, path)
	end

	local function parseDownedValue(...)
		local n = select("#", ...)
		if n == 0 then return nil end
		local first = select(1, ...)
		-- Ignore events broadcast for other players
		if typeof(first) == "Instance" and first:IsA("Player") and first ~= lp then
			return nil
		end
		for i = 1, n do
			local v = select(i, ...)
			if type(v) == "boolean" then
				return v
			elseif type(v) == "string" then
				local low = string.lower(v)
				if low == "downed" or low == "dead" or low == "knocked" or low == "unconscious" or low == "dying" then
					return true
				elseif low == "alive" or low == "normal" or low == "revived" or low == "none" then
					return false
				end
			elseif type(v) == "table" then
				if v.Downed == true or v.IsDowned == true or v.Dead == true or v.IsDead == true then
					return true
				elseif v.Downed == false and (v.Dead == false or v.Dead == nil) then
					return false
				end
			end
		end
		return nil
	end

	-- Listen to real-time DeathService.DeathStateChanged from Berlin Response server
	local deathEvt = getRem(aero.DeathStateEvent)
	if deathEvt and deathEvt:IsA("RemoteEvent") then
		maid:add(deathEvt.OnClientEvent:Connect(function(...)
			local parsed = parseDownedValue(...)
			if parsed ~= nil then
				serverDowned = parsed
				lastStateRaw = tostring(select(1, ...))
			end
		end))
	end

	maid:add(lp.CharacterAdded:Connect(function()
		serverDowned = false
		lastStateRaw = "respawned"
	end))

	local function pollServerDowned()
		local now = os.clock()
		if (now - lastPoll) < 1.5 then return end
		lastPoll = now
		local getStateRem = getRem(aero.DeathGetState)
		if getStateRem and getStateRem:IsA("RemoteFunction") then
			task.spawn(function()
				local ok, res = pcall(function() return getStateRem:InvokeServer() end)
				if ok and res ~= nil then
					local parsed = parseDownedValue(res)
					if parsed ~= nil then
						serverDowned = parsed
						lastStateRaw = tostring(res)
					end
				end
			end)
		end
	end

	local function invokeWithFallback(path, label, verbose, argVariants)
		local rem = getRem(path)
		if not rem then
			if verbose then showToast(label .. ": Remote nicht gefunden", Theme.Amber) end
			return false
		end
		if rem:IsA("RemoteFunction") then
			task.spawn(function()
				local variants = argVariants or { {} }
				local lastRes = nil
				for _, args in ipairs(variants) do
					local ok, res, extra = pcall(function()
						if #args == 0 then return rem:InvokeServer()
						elseif #args == 1 then return rem:InvokeServer(args[1])
						else return rem:InvokeServer(args[1], args[2]) end
					end)
					lastRes = ok and (tostring(res) .. (extra ~= nil and (" / " .. tostring(extra)) or "")) or ("ERR: " .. tostring(res))
					if ok and res ~= false and res ~= nil then break end
				end
				if verbose then
					showToast(label .. " -> " .. tostring(lastRes or "OK"), Theme.Green)
				end
			end)
			return true
		elseif rem:IsA("RemoteEvent") then
			local ok, err = pcall(function() rem:FireServer() end)
			if verbose then
				showToast(ok and (label .. " ausgelöst") or (label .. " Fehler: " .. tostring(err)), ok and Theme.Green or Theme.Amber)
			end
			return ok
		end
		return false
	end

	local function runDiagnostics()
		local lines = { "=== Berlin Response Remote Diag ===" }
		local checks = {
			{ "DeathService.GetState()", aero.DeathGetState, {} },
			{ "MedicService.GetDowned()", aero.GetDowned, {} },
			{ "MedicService.HealSelf()", aero.HealSelf, {} },
			{ "MedicService.Revive(lp)", aero.Revive, { lp } },
		}
		for _, c in ipairs(checks) do
			local rem = getRem(c[2])
			if rem and rem:IsA("RemoteFunction") then
				local ok, r1, r2 = pcall(function()
					if #c[3] == 1 then return rem:InvokeServer(c[3][1]) else return rem:InvokeServer() end
				end)
				table.insert(lines, c[1] .. " => " .. (ok and (tostring(r1) .. (r2 ~= nil and (" | " .. tostring(r2)) or "")) or ("ERR: " .. tostring(r1))))
			else
				table.insert(lines, c[1] .. " => NOT FOUND")
			end
		end
		table.insert(lines, "serverDowned=" .. tostring(serverDowned) .. " (" .. lastStateRaw .. ")")
		return table.concat(lines, "\n")
	end

	return {
		isServerDowned    = function() return serverDowned end,
		pollServerDowned  = pollServerDowned,
		runDiagnostics    = runDiagnostics,
		healSelf          = function(v) return invokeWithFallback(aero.HealSelf, "HealSelf", v, { {}, { lp } }) end,
		revive            = function(v) return invokeWithFallback(aero.Revive, "Revive", v, { { lp }, {} }) end,
		respawn           = function(v) return invokeWithFallback(aero.Respawn, "Respawn", v, { {}, { true } }) end,
		callMedic         = function(v) return invokeWithFallback(aero.CallMedic, "CallMedic", v, { {} }) end,
		instantRepair     = function(v) return invokeWithFallback(aero.InstantRepair, "InstantRepair", v, { {} }) end,
		refuelAnywhere    = function(v) return invokeWithFallback(aero.RefuelAnywhere, "Refuel", v, { {} }) end,
		toggleVehicleLock = function(v) return invokeWithFallback(aero.VehicleLock, "VehicleLock", v) end,
		openTeamUI        = function(v) return invokeWithFallback(aero.ShowTeamUI, "TeamUI", v) end,
		jailBuyFree       = function(v) return invokeWithFallback(aero.JailBuyFree, "JailBuyFree", v, { {} }) end,
	}
end

local function createDiagnosticsUploader(maid, showToast)
	local recentLogs = {}
	if LogService then
		maid:add(LogService.MessageOut:Connect(function(msg, msgType)
			if msgType == Enum.MessageType.MessageError or msgType == Enum.MessageType.MessageWarning then
				local tag = (msgType == Enum.MessageType.MessageError) and "[ERR] " or "[WARN] "
				table.insert(recentLogs, tag .. tostring(msg))
				if #recentLogs > 40 then table.remove(recentLogs, 1) end
			end
		end))
	end

	local function loadToken()
		if type(isfile) == "function" and type(readfile) == "function" then
			local ok, exists = pcall(isfile, GH_TOKEN_FILE)
			if ok and exists then
				local okR, txt = pcall(readfile, GH_TOKEN_FILE)
				if okR and type(txt) == "string" then
					return string.gsub(txt, "%s+", "")
				end
			end
		end
		return ""
	end

	local function saveToken(tok)
		local clean = string.gsub(tostring(tok or ""), "%s+", "")
		if type(writefile) == "function" then
			pcall(writefile, GH_TOKEN_FILE, clean)
		end
		return clean
	end

	local function uploadToGitHub(title, bodyText, tokenOverride)
		local fullBody = bodyText .. "\n\n### Recent Console Errors/Warnings (" .. #recentLogs .. ")\n```\n" .. table.concat(recentLogs, "\n") .. "\n```"
		if type(writefile) == "function" then
			pcall(writefile, "MolukMoHub_debug.txt", fullBody)
		end

		local tok = (tokenOverride and string.gsub(tokenOverride, "%s+", "") ~= "") and string.gsub(tokenOverride, "%s+", "") or loadToken()
		if tok == "" then
			showToast("Kein GitHub-Token — lokal als MolukMoHub_debug.txt gespeichert", Theme.Amber)
			return false, "No GitHub token set"
		end

		local req = (type(request) == "function" and request)
			or (type(http_request) == "function" and http_request)
			or (type(http) == "table" and type(http.request) == "function" and http.request)
			or (type(syn) == "table" and type(syn.request) == "function" and syn.request)
		if not req or not HttpService then
			showToast("Executor hat kein request() — lokal gespeichert", Theme.Amber)
			return false, "No HTTP request function"
		end

		local ok, resp = pcall(function()
			return req({
				Url = "https://api.github.com/repos/" .. GITHUB_REPO .. "/issues",
				Method = "POST",
				Headers = {
					["Authorization"] = "Bearer " .. tok,
					["Accept"] = "application/vnd.github+json",
					["Content-Type"] = "application/json",
					["User-Agent"] = "MolukMoHub-" .. HUB_VERSION,
				},
				Body = HttpService:JSONEncode({
					title = title,
					body = fullBody,
				}),
			})
		end)

		if ok and type(resp) == "table" and (resp.StatusCode == 201 or resp.StatusCode == 200) then
			local issueNum = "?"
			pcall(function()
				local dec = HttpService:JSONDecode(resp.Body)
				if dec and dec.number then issueNum = tostring(dec.number) end
			end)
			showToast("Debug-Log an GitHub gesendet! (Issue #" .. issueNum .. ")", Theme.Green)
			return true, "Issue #" .. issueNum
		else
			local code = (type(resp) == "table" and resp.StatusCode) or tostring(resp)
			showToast("GitHub Upload Fehler (" .. tostring(code) .. ") — lokal gespeichert", Theme.Amber)
			return false, tostring(code)
		end
	end

	return {
		loadToken = loadToken,
		saveToken = saveToken,
		upload    = uploadToGitHub,
		getLogs   = function() return recentLogs end,
	}
end

local function createGetCarModule(lp, showToast)
	local lastModel, lastSeat = nil, nil

	local function trackSeated(vModel, vSeat)
		if vModel and vModel.Parent and vSeat and vSeat.Parent then
			lastModel = vModel
			lastSeat = vSeat
		end
	end

	local function matchesOwner(inst)
		if not inst then return false end
		local myName = string.lower(lp.Name)
		local myId = tostring(lp.UserId)
		if string.find(string.lower(inst.Name), myName, 1, true) then return true end
		for _, attr in ipairs({ "Owner", "OwnerName", "OwnerId", "Player", "UserId", "Driver" }) do
			local v = inst:GetAttribute(attr)
			if v ~= nil then
				local sv = string.lower(tostring(v))
				if sv == myName or sv == myId then return true end
			end
		end
		for _, child in ipairs(inst:GetChildren()) do
			if child:IsA("StringValue") or child:IsA("IntValue") or child:IsA("NumberValue") or child:IsA("ObjectValue") then
				if matchesAnyKeyword(child.Name, { "owner", "player", "driver" }) then
					local val = child.Value
					if val == lp or (val ~= nil and (string.lower(tostring(val)) == myName or tostring(val) == myId)) then
						return true
					end
				end
			end
		end
		return false
	end

	local function findCar(allowNearestFallback)
		if lastModel and lastModel.Parent and lastSeat and lastSeat.Parent then
			return lastModel, lastSeat
		end
		local hrp = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
		local nearestModel, nearestSeat, nearestDist = nil, nil, math.huge
		for _, inst in ipairs(workspace:GetDescendants()) do
			if inst:IsA("VehicleSeat") then
				local mdl = inst:FindFirstAncestorOfClass("Model")
				if mdl then
					if matchesOwner(mdl) or matchesOwner(inst) then
						lastModel = mdl; lastSeat = inst
						return mdl, inst
					end
					if allowNearestFallback and not inst.Occupant and hrp then
						local d = (inst.Position - hrp.Position).Magnitude
						if d < nearestDist then
							nearestDist = d; nearestModel = mdl; nearestSeat = inst
						end
					end
				end
			end
		end
		if allowNearestFallback and nearestModel and nearestSeat then
			return nearestModel, nearestSeat
		end
		return nil, nil
	end

	local function tpToCar(allowNearest)
		local char = lp.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp or not hum then showToast("Kein Character gefunden", Theme.Amber); return end
		local mdl, seat = findCar(allowNearest)
		if not mdl or not seat then
			showToast("Kein eigenes Auto gefunden — setz dich 1x kurz rein", Theme.Amber)
			return
		end
		pcall(function()
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			hrp.CFrame = seat.CFrame + Vector3.new(0, 3.5, 0)
		end)
		task.delay(0.15, function()
			if seat and seat.Parent and not seat.Occupant and hum and hum.Parent then
				pcall(function() seat:Sit(hum) end)
			end
		end)
		showToast("Zum Auto teleportiert (" .. mdl.Name .. ")", Theme.Green)
	end

	local function bringCarToMe()
		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp then showToast("Kein Character gefunden", Theme.Amber); return end
		local mdl, seat = findCar(false)
		if not mdl or not seat then
			showToast("Kein eigenes Auto gefunden — setz dich 1x kurz rein", Theme.Amber)
			return
		end
		local root = seat.AssemblyRootPart or mdl.PrimaryPart or seat
		if root.Anchored then
			showToast("Auto ist verankert — nutze 'TP to My Car'", Theme.Amber)
			return
		end
		local fwd = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
		fwd = fwd.Magnitude > 1e-4 and fwd.Unit or Vector3.new(0, 0, -1)
		local destPos = hrp.Position + fwd * 11 + Vector3.new(0, 2.5, 0)
		local destCF = CFrame.lookAt(destPos, destPos + fwd)
		pcall(function()
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			mdl:PivotTo(destCF)
		end)
		showToast("Auto hergeholt (" .. mdl.Name .. ")", Theme.Green)
	end

	return {
		trackSeated  = trackSeated,
		tpToMyCar    = function() tpToCar(false) end,
		tpToNearest  = function() tpToCar(true) end,
		bringCarToMe = bringCarToMe,
	}
end

-- ============================================================================
-- 5. BOOTSTRAP
-- ============================================================================
local function boot()
	if not Players or not RunService or not UserInputService then return end
	local lp = Players.LocalPlayer
	if not lp then
		local t0 = os.clock()
		while not lp and (os.clock() - t0) < 12 do
			task.wait(0.1)
			lp = Players.LocalPlayer
		end
	end
	if not lp then return end

	local parentGui = resolveParentGui(lp)
	if not parentGui then return end

	local maid = Maid.new()
	local S = createStateStore(DEFAULTS)
	local startClock = os.clock()
	local running = true

	local isTouch = false
	pcall(function() isTouch = UserInputService.TouchEnabled or false end)

	local function getViewport()
		local vp = Vector2.new(1280, 720)
		pcall(function()
			local cam = workspace.CurrentCamera
			if cam and cam.ViewportSize.X > 100 then vp = cam.ViewportSize end
		end)
		return vp
	end

	local vp = getViewport()
	local isMobileLayout = isTouch or (vp.X < 840)

	local gui = maid:add(create("ScreenGui", {
		Name = "MH81_" .. randId(8),
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 155,
		Parent = parentGui,
	}))
	if not gui then return end

	-- ========================================================================
	-- 6-9. OVERLAYS (TOAST, CROSSHAIR, FLIGHT PAD, FAB) VIA TOP-LEVEL MODULE
	-- ========================================================================
	local ov = createOverlays(gui, maid, S, isMobileLayout, getViewport)
	local showToast = ov.showToast
	local fab = ov.fab
	local fabDot = ov.fabDot

	-- ========================================================================
	-- 10. MAIN ADAPTIVE WINDOW + HEADER STATUS PILLS
	-- ========================================================================
	local winW = isMobileLayout and math.clamp(vp.X - 20, 346, 640) or math.clamp(vp.X - 150, 680, 900)
	local winH = isMobileLayout and math.clamp(vp.Y - 56, 320, 500) or math.clamp(vp.Y - 110, 420, 580)

	local win = create("Frame", {
		Size = UDim2.fromOffset(winW, winH),
		Position = UDim2.fromOffset(math.max(10, math.floor((vp.X - winW) * 0.5)), math.max(16, math.floor((vp.Y - winH) * 0.5))),
		BackgroundColor3 = Theme.BgDeep,
		ClipsDescendants = true,
		ZIndex = 140,
		Parent = gui,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 20), Parent = win })
	create("UIStroke", { Color = Theme.Border, Thickness = 1.3, Transparency = 0.2, Parent = win })

	local headerH = 54
	local header = create("Frame", {
		Size = UDim2.new(1, 0, 0, headerH),
		BackgroundColor3 = Theme.BgSurface,
		BorderSizePixel = 0,
		Active = true,
		ZIndex = 142,
		Parent = win,
	})
	local btnSidebar = create("TextButton", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0),
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = Theme.BgCard,
		Text = "☰",
		TextColor3 = Theme.Accent,
		Font = Enum.Font.GothamBlack,
		TextSize = 16,
		ZIndex = 145,
		Parent = header,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = btnSidebar })
	create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.35, Parent = btnSidebar })
	create("TextLabel", { Size = UDim2.new(0.40, 0, 0, 20), Position = UDim2.fromOffset(48, 8), BackgroundTransparency = 1, Text = "Moluk Hub " .. HUB_VERSION, TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBold, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 144, Parent = header })
	local headerSub = create("TextLabel", { Size = UDim2.new(0.42, 0, 0, 15), Position = UDim2.fromOffset(48, 29), BackgroundTransparency = 1, Text = "Berlin • Osiris & Survival", TextColor3 = Theme.TextMuted, Font = Enum.Font.Gotham, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 144, Parent = header })

	-- Header Live HP + Active Modules Pill
	local statusPill = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -58, 0.5, 0),
		Size = UDim2.fromOffset(isMobileLayout and 126 or 154, 30),
		BackgroundColor3 = Theme.BgCard,
		ZIndex = 144,
		Parent = header,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = statusPill })
	local statusStroke = create("UIStroke", { Color = Theme.Green, Thickness = 1, Transparency = 0.4, Parent = statusPill })
	local statusLbl = create("TextLabel", {
		Size = UDim2.new(1, -14, 1, 0),
		Position = UDim2.fromOffset(7, 0),
		BackgroundTransparency = 1,
		Text = "HP -- • 0 aktiv",
		TextColor3 = Theme.TextMain,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 145,
		Parent = statusPill,
	})

	local btnMin = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(38, 34),
		BackgroundColor3 = Theme.BgCard,
		Text = "—",
		TextColor3 = Theme.TextMain,
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		ZIndex = 145,
		Parent = header,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = btnMin })
	create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.35, Parent = btnMin })

	-- Left Categorized Sidebar (Always Left, Scrollable, Collapsible via ☰)
	local railW = isMobileLayout and 126 or 176
	local sidebarOpen = true
	local navBar = create("ScrollingFrame", {
		Size = UDim2.new(0, railW, 1, -headerH),
		Position = UDim2.fromOffset(0, headerH),
		BackgroundColor3 = Theme.BgSurface,
		BorderSizePixel = 0,
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = Theme.Accent,
		CanvasSize = UDim2.fromOffset(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 143,
		Parent = win,
	})
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Top,
		Padding = UDim.new(0, 3),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = navBar,
	})
	create("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 14),
		PaddingLeft = UDim.new(0, 7),
		PaddingRight = UDim.new(0, 7),
		Parent = navBar,
	})

	-- Right Workspace (Top Global Search + Top-Right Sub-Tabs + Content)
	local rightPane = create("Frame", {
		Size = UDim2.new(1, -(railW + 12), 1, -(headerH + 10)),
		Position = UDim2.fromOffset(railW + 6, headerH + 5),
		BackgroundTransparency = 1,
		ZIndex = 141,
		Parent = win,
	})

	local searchH = 34
	local searchWrap = create("Frame", {
		Size = UDim2.new(1, -4, 0, searchH),
		Position = UDim2.fromOffset(2, 0),
		BackgroundColor3 = Theme.BgSurface,
		ZIndex = 144,
		Parent = rightPane,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = searchWrap })
	create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.4, Parent = searchWrap })
	create("TextLabel", {
		Size = UDim2.fromOffset(24, searchH),
		Position = UDim2.fromOffset(8, 0),
		BackgroundTransparency = 1,
		Text = "⌕",
		TextColor3 = Theme.Accent,
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		ZIndex = 145,
		Parent = searchWrap,
	})
	local searchBox = create("TextBox", {
		Size = UDim2.new(1, -66, 1, 0),
		Position = UDim2.fromOffset(32, 0),
		BackgroundTransparency = 1,
		Text = "",
		PlaceholderText = "Option suchen (z.B. fly, fling, esp, osiris)...",
		PlaceholderColor3 = Theme.TextMuted,
		TextColor3 = Theme.TextMain,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 145,
		Parent = searchWrap,
	})
	local searchClearBtn = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		Text = "×",
		TextColor3 = Theme.TextMuted,
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		Visible = false,
		ZIndex = 146,
		Parent = searchWrap,
	})

	local pagesRoot = create("Frame", {
		Size = UDim2.new(1, 0, 1, -(searchH + 6)),
		Position = UDim2.fromOffset(0, searchH + 6),
		BackgroundTransparency = 1,
		ZIndex = 141,
		Parent = rightPane,
	})

	local function syncSidebarLayout()
		navBar.Visible = sidebarOpen
		local leftOff = sidebarOpen and (railW + 6) or 6
		rightPane.Position = UDim2.fromOffset(leftOff, headerH + 5)
		rightPane.Size = UDim2.new(1, -(leftOff + 6), 1, -(headerH + 10))
	end
	btnSidebar.MouseButton1Click:Connect(function()
		sidebarOpen = not sidebarOpen
		syncSidebarLayout()
	end)

	-- Minimize + Draggable Edge-Snap FAB
	local function setMinimized(min)
		win.Visible = not min
		fab.Visible = min
	end
	btnMin.MouseButton1Click:Connect(function() setMinimized(true) end)

	do
		local fabDragInput, fabStartPos, fabOffset, fabMoved = nil, Vector2.zero, Vector2.zero, false
		fab.InputBegan:Connect(function(i)
			if fabDragInput == nil and isPress(i) then
				fabDragInput = i; fabStartPos = Vector2.new(i.Position.X, i.Position.Y)
				fabOffset = Vector2.new(i.Position.X - fab.AbsolutePosition.X, i.Position.Y - fab.AbsolutePosition.Y)
				fabMoved = false
			end
		end)
		maid:add(UserInputService.InputChanged:Connect(function(i)
			if fabDragInput ~= nil and i == fabDragInput and isMove(i) then
				if (Vector2.new(i.Position.X, i.Position.Y) - fabStartPos).Magnitude > 7 then fabMoved = true end
				local curVp = getViewport()
				fab.Position = UDim2.fromOffset(
					math.clamp(i.Position.X - fabOffset.X, 6, math.max(6, curVp.X - fab.AbsoluteSize.X - 6)),
					math.clamp(i.Position.Y - fabOffset.Y, 12, math.max(12, curVp.Y - fab.AbsoluteSize.Y - 12))
				)
			end
		end))
		maid:add(UserInputService.InputEnded:Connect(function(i)
			if fabDragInput ~= nil and i == fabDragInput then
				fabDragInput = nil
				if not fabMoved then
					setMinimized(false)
				else
					local curVp = getViewport()
					local cx = fab.AbsolutePosition.X + fab.AbsoluteSize.X * 0.5
					local tx = (cx < curVp.X * 0.5) and 10 or math.max(10, curVp.X - fab.AbsoluteSize.X - 10)
					local targetPos = UDim2.fromOffset(tx, fab.AbsolutePosition.Y)
					if TweenService then
						pcall(function() TweenService:Create(fab, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = targetPos }):Play() end)
					else
						fab.Position = targetPos
					end
				end
			end
		end))
	end

	-- Window Dragging
	do
		local winDragInput, winDragOffset = nil, Vector2.zero
		header.InputBegan:Connect(function(i)
			if winDragInput == nil and isPress(i) then
				winDragInput = i
				winDragOffset = Vector2.new(i.Position.X - win.AbsolutePosition.X, i.Position.Y - win.AbsolutePosition.Y)
			end
		end)
		maid:add(UserInputService.InputChanged:Connect(function(i)
			if winDragInput ~= nil and i == winDragInput and isMove(i) and win.Visible then
				local curVp = getViewport()
				win.Position = UDim2.fromOffset(
					math.clamp(i.Position.X - winDragOffset.X, 4, math.max(4, curVp.X - win.AbsoluteSize.X - 4)),
					math.clamp(i.Position.Y - winDragOffset.Y, 4, math.max(4, curVp.Y - win.AbsoluteSize.Y - 4))
				)
			end
		end))
		maid:add(UserInputService.InputEnded:Connect(function(i)
			if winDragInput ~= nil and i == winDragInput then winDragInput = nil end
		end))
	end

	maid:add(UserInputService.InputBegan:Connect(function(i, gp)
		if gp then return end
		if i.KeyCode == Enum.KeyCode.RightShift then setMinimized(win.Visible) end
	end))

	-- ========================================================================
	-- 11. CATEGORIZED UI KIT (FILTER CHIPS + COLLAPSIBLE ACCORDION CARDS)
	-- ========================================================================
	local activeSliderStop = nil

	local function makeCategorizedPage()
		local root = create("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = 142,
			Parent = pagesRoot,
		})

		-- Horizontal Category Filter Chip Bar
		local chipBar = create("ScrollingFrame", {
			Size = UDim2.new(1, 0, 0, 36),
			Position = UDim2.fromOffset(0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 0,
			ScrollingDirection = Enum.ScrollingDirection.X,
			CanvasSize = UDim2.fromOffset(0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.X,
			ZIndex = 143,
			Parent = root,
		})
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = chipBar,
		})
		create("UIPadding", { PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 6), Parent = chipBar })

		-- Vertical Scrollable Category Cards Area
		local scroll = create("ScrollingFrame", {
			Size = UDim2.new(1, 0, 1, -40),
			Position = UDim2.fromOffset(0, 40),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.Accent,
			CanvasSize = UDim2.fromOffset(0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = 142,
			Parent = root,
		})
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			Padding = UDim.new(0, 10),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = scroll,
		})
		create("UIPadding", {
			PaddingTop = UDim.new(0, 2),
			PaddingBottom = UDim.new(0, 16),
			PaddingLeft = UDim.new(0, 2),
			PaddingRight = UDim.new(0, 6),
			Parent = scroll,
		})

		local pageObj = {
			root = root,
			scroll = scroll,
			chipBar = chipBar,
			chips = {},
			categories = {},
			selectedFilter = "Alle",
		}

		local function applyFilter(filterName)
			pageObj.selectedFilter = filterName
			for _, ch in ipairs(pageObj.chips) do
				local on = (ch.name == filterName)
				ch.btn.BackgroundColor3 = on and Theme.Accent or Theme.BgCard
				ch.btn.TextColor3 = on and Theme.TextMain or Theme.TextMuted
				ch.stroke.Color = on and Theme.Accent or Theme.Border
			end
			for _, cat in ipairs(pageObj.categories) do
				cat.card.Visible = (filterName == "Alle") or (cat.name == filterName)
			end
		end

		local function addChip(name)
			local btn = create("TextButton", {
				Size = UDim2.fromOffset(math.max(62, #name * 8 + 24), 30),
				BackgroundColor3 = Theme.BgCard,
				AutoButtonColor = false,
				Text = name,
				TextColor3 = Theme.TextMuted,
				Font = Enum.Font.GothamBold,
				TextSize = 11,
				ZIndex = 144,
				Parent = chipBar,
			})
			create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = btn })
			local st = create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.35, Parent = btn })
			table.insert(pageObj.chips, { name = name, btn = btn, stroke = st })
			btn.MouseButton1Click:Connect(function() applyFilter(name) end)
		end

		addChip("Alle")

		function pageObj:addCategory(name, trackedKeys, startCollapsed)
			addChip(name)

			local card = create("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundColor3 = Theme.BgSurface,
				ZIndex = 143,
				Parent = scroll,
			})
			create("UICorner", { CornerRadius = UDim.new(0, 16), Parent = card })
			create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.4, Parent = card })
			create("UIListLayout", {
				FillDirection = Enum.FillDirection.Vertical,
				Padding = UDim.new(0, 0),
				SortOrder = Enum.SortOrder.LayoutOrder,
				Parent = card,
			})

			local catHeader = create("TextButton", {
				Size = UDim2.new(1, 0, 0, 42),
				BackgroundTransparency = 1,
				AutoButtonColor = false,
				Text = "",
				LayoutOrder = 1,
				ZIndex = 144,
				Parent = card,
			})
			create("TextLabel", {
				Size = UDim2.new(1, -110, 1, 0),
				Position = UDim2.fromOffset(14, 0),
				BackgroundTransparency = 1,
				Text = name,
				TextColor3 = Theme.TextMain,
				Font = Enum.Font.GothamBlack,
				TextSize = 13,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 145,
				Parent = catHeader,
			})

			local badge = create("TextLabel", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -36, 0.5, 0),
				Size = UDim2.fromOffset(62, 22),
				BackgroundColor3 = Theme.BgCardAlt,
				Text = "0 aktiv",
				TextColor3 = Theme.TextMuted,
				Font = Enum.Font.GothamBold,
				TextSize = 10,
				Visible = (trackedKeys ~= nil and #trackedKeys > 0),
				ZIndex = 145,
				Parent = catHeader,
			})
			create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = badge })

			local chevron = create("TextLabel", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -10, 0.5, 0),
				Size = UDim2.fromOffset(22, 22),
				BackgroundTransparency = 1,
				Text = startCollapsed and "▸" or "▾",
				TextColor3 = Theme.Accent,
				Font = Enum.Font.GothamBold,
				TextSize = 15,
				ZIndex = 145,
				Parent = catHeader,
			})

			local body = create("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Visible = not startCollapsed,
				LayoutOrder = 2,
				ZIndex = 144,
				Parent = card,
			})
			create("UIListLayout", {
				FillDirection = Enum.FillDirection.Vertical,
				Padding = UDim.new(0, 7),
				SortOrder = Enum.SortOrder.LayoutOrder,
				Parent = body,
			})
			create("UIPadding", {
				PaddingTop = UDim.new(0, 2),
				PaddingBottom = UDim.new(0, 10),
				PaddingLeft = UDim.new(0, 10),
				PaddingRight = UDim.new(0, 10),
				Parent = body,
			})

			local collapsed = startCollapsed and true or false
			catHeader.MouseButton1Click:Connect(function()
				collapsed = not collapsed
				body.Visible = not collapsed
				chevron.Text = collapsed and "▸" or "▾"
			end)

			if trackedKeys and #trackedKeys > 0 then
				local function updateBadge()
					local count = 0
					for _, k in ipairs(trackedKeys) do
						if S.get(k) == true then count = count + 1 end
					end
					badge.Text = count .. " aktiv"
					badge.BackgroundColor3 = count > 0 and Theme.GreenDark or Theme.BgCardAlt
					badge.TextColor3 = count > 0 and Theme.Green or Theme.TextMuted
				end
				updateBadge()
				for _, k in ipairs(trackedKeys) do S.on(k, updateBadge) end
			end

			table.insert(pageObj.categories, { name = name, card = card, body = body })
			applyFilter(pageObj.selectedFilter)
			return body, scroll
		end

		return pageObj
	end

	local function addToggle(container, title, subtitle, key)
		local row = create("Frame", { Size = UDim2.new(1, 0, 0, 56), BackgroundColor3 = Theme.BgCard, ZIndex = 145, Parent = container })
		create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = row })
		create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.55, Parent = row })

		create("TextLabel", { Size = UDim2.new(1, -80, 0, 19), Position = UDim2.fromOffset(12, 9), BackgroundTransparency = 1, Text = title, TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBold, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 146, Parent = row })
		create("TextLabel", { Size = UDim2.new(1, -80, 0, 15), Position = UDim2.fromOffset(12, 30), BackgroundTransparency = 1, Text = subtitle, TextColor3 = Theme.TextMuted, Font = Enum.Font.Gotham, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 146, Parent = row })

		local pill = create("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(54, 30), BackgroundColor3 = Theme.BgCardAlt, AutoButtonColor = false, Text = "", ZIndex = 147, Parent = row })
		create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = pill })
		local stroke = create("UIStroke", { Color = Theme.Border, Thickness = 1.1, Transparency = 0.35, Parent = pill })
		local knob = create("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(24, 24), BackgroundColor3 = Theme.TextMuted, ZIndex = 148, Parent = pill })
		create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })

		local function render(on, instant)
			local tPos = on and UDim2.new(1, -27, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
			local tBg  = on and Theme.Accent or Theme.BgCardAlt
			local tKnb = on and Theme.TextMain or Theme.TextMuted
			stroke.Color = on and Theme.Accent or Theme.Border
			if TweenService and not instant then
				local ti = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
				pcall(function()
					TweenService:Create(pill, ti, { BackgroundColor3 = tBg }):Play()
					TweenService:Create(knob, ti, { Position = tPos, BackgroundColor3 = tKnb }):Play()
				end)
			else
				pill.BackgroundColor3 = tBg; knob.Position = tPos; knob.BackgroundColor3 = tKnb
			end
		end
		render(S.get(key), true)
		S.on(key, function(val) render(val, false) end)
		pill.MouseButton1Click:Connect(function() S.set(key, not S.get(key)) end)
		return row
	end

	local function addSlider(container, scrollParent, title, key, minV, maxV, step, suffix)
		local row = create("Frame", { Size = UDim2.new(1, 0, 0, 78), BackgroundColor3 = Theme.BgCard, ZIndex = 145, Parent = container })
		create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = row })
		create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.55, Parent = row })

		create("TextLabel", { Size = UDim2.new(0.62, 0, 0, 19), Position = UDim2.fromOffset(12, 8), BackgroundTransparency = 1, Text = title, TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 146, Parent = row })
		local valLbl = create("TextLabel", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 8), Size = UDim2.fromOffset(78, 19), BackgroundTransparency = 1, Text = tostring(S.get(key)) .. (suffix or ""), TextColor3 = Theme.Accent, Font = Enum.Font.GothamBlack, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 146, Parent = row })

		local minusBtn = create("TextButton", { Position = UDim2.fromOffset(10, 38), Size = UDim2.fromOffset(30, 30), BackgroundColor3 = Theme.BgCardAlt, Text = "−", TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBlack, TextSize = 15, ZIndex = 148, Parent = row })
		create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = minusBtn })
		local plusBtn = create("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 38), Size = UDim2.fromOffset(30, 30), BackgroundColor3 = Theme.BgCardAlt, Text = "+", TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBlack, TextSize = 15, ZIndex = 148, Parent = row })
		create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = plusBtn })

		local trackFrame = create("Frame", { Position = UDim2.fromOffset(50, 49), Size = UDim2.new(1, -100, 0, 8), BackgroundColor3 = Theme.BgCardAlt, ZIndex = 146, Parent = row })
		create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = trackFrame })
		local fillFrame = create("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Theme.Accent, ZIndex = 147, Parent = trackFrame })
		create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fillFrame })
		local knob = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(22, 22), BackgroundColor3 = Theme.TextMain, ZIndex = 148, Parent = trackFrame })
		create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })
		local hitBtn = create("TextButton", { Position = UDim2.fromOffset(44, 33), Size = UDim2.new(1, -88, 0, 40), BackgroundTransparency = 1, AutoButtonColor = false, Text = "", ZIndex = 149, Parent = row })

		local function quantize(v)
			local q = math.clamp(math.floor(v / step + 0.5) * step, minV, maxV)
			if step < 1 then q = math.floor(q * 100 + 0.5) / 100 end
			return q
		end
		local function render(val)
			local norm = math.clamp((val - minV) / math.max(maxV - minV, 0.001), 0, 1)
			fillFrame.Size = UDim2.new(norm, 0, 1, 0)
			knob.Position = UDim2.new(norm, 0, 0.5, 0)
			valLbl.Text = tostring(val) .. (suffix or "")
		end
		render(S.get(key))
		S.on(key, render)

		minusBtn.MouseButton1Click:Connect(function() S.set(key, quantize(S.get(key) - step)) end)
		plusBtn.MouseButton1Click:Connect(function() S.set(key, quantize(S.get(key) + step)) end)

		local activeInput = nil
		local function stopDrag()
			if activeInput ~= nil then
				activeInput = nil
				scrollParent.ScrollingEnabled = true
				if activeSliderStop == stopDrag then activeSliderStop = nil end
			end
		end
		local function applyX(screenX)
			local rel = math.clamp((screenX - trackFrame.AbsolutePosition.X) / math.max(trackFrame.AbsoluteSize.X, 1), 0, 1)
			S.set(key, quantize(minV + (maxV - minV) * rel))
		end

		hitBtn.InputBegan:Connect(function(i)
			if activeInput == nil and isPress(i) then
				if activeSliderStop and activeSliderStop ~= stopDrag then activeSliderStop() end
				activeInput = i; activeSliderStop = stopDrag; scrollParent.ScrollingEnabled = false; applyX(i.Position.X)
			end
		end)
		maid:add(UserInputService.InputChanged:Connect(function(i)
			if activeInput ~= nil and i == activeInput and isMove(i) then applyX(i.Position.X) end
		end))
		maid:add(UserInputService.InputEnded:Connect(function(i) if activeInput ~= nil and i == activeInput then stopDrag() end end))
		maid:add(UserInputService.WindowFocusReleased:Connect(stopDrag))
		return row
	end

	local function addSegmented(container, title, key, labels)
		local row = create("Frame", { Size = UDim2.new(1, 0, 0, 74), BackgroundColor3 = Theme.BgCard, ZIndex = 145, Parent = container })
		create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = row })
		create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.55, Parent = row })
		create("TextLabel", { Size = UDim2.new(1, -20, 0, 18), Position = UDim2.fromOffset(12, 8), BackgroundTransparency = 1, Text = title, TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 146, Parent = row })

		local bar = create("Frame", { Position = UDim2.fromOffset(10, 34), Size = UDim2.new(1, -20, 0, 30), BackgroundTransparency = 1, ZIndex = 146, Parent = row })
		local btns = {}
		local count = #labels
		for idx, lbl in ipairs(labels) do
			local b = create("TextButton", {
				Size = UDim2.new(1 / count, -4, 1, 0),
				Position = UDim2.new((idx - 1) / count, 2, 0, 0),
				BackgroundColor3 = Theme.BgCardAlt,
				Text = lbl,
				TextColor3 = Theme.TextMuted,
				Font = Enum.Font.GothamBold,
				TextSize = 10,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 147,
				Parent = bar,
			})
			create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = b })
			local st = create("UIStroke", { Color = Theme.Border, Thickness = 1, Transparency = 0.45, Parent = b })
			btns[idx] = { btn = b, stroke = st }
			b.MouseButton1Click:Connect(function() S.set(key, idx) end)
		end
		local function render(curIdx)
			for i, item in ipairs(btns) do
				local on = (i == curIdx)
				item.btn.BackgroundColor3 = on and Theme.AccentSoft or Theme.BgCardAlt
				item.btn.TextColor3 = on and Theme.TextMain or Theme.TextMuted
				item.stroke.Color = on and Theme.Accent or Theme.Border
			end
		end
		render(S.get(key))
		S.on(key, render)
		return row
	end

	local function addActionButton(container, title, bgColor, onClick)
		local btn = create("TextButton", {
			Size = UDim2.new(1, 0, 0, 40),
			BackgroundColor3 = bgColor or Theme.BgCardAlt,
			Text = title,
			TextColor3 = Theme.TextMain,
			Font = Enum.Font.GothamBold,
			TextSize = 12,
			ZIndex = 146,
			Parent = container,
		})
		create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = btn })
		create("UIStroke", { Color = Theme.Accent, Thickness = 1, Transparency = 0.5, Parent = btn })
		btn.MouseButton1Click:Connect(function() pcall(onClick) end)
		return btn
	end

	-- ========================================================================
	-- 12. GROUPED LEFT SIDEBAR (CATEGORY HEADERS + TABS) & GLOBAL SEARCH
	-- ========================================================================
	local homePage        = makeCategorizedPage()
	local berlinPage      = makeCategorizedPage()
	local mapPage         = makeCategorizedPage()
	local visualsPage     = makeCategorizedPage()
	local vehiclePage     = makeCategorizedPage()
	local carFlingPage    = makeCategorizedPage()
	local playerPage      = makeCategorizedPage()
	local playerFlingPage = makeCategorizedPage()

	local navLayout = {
		{
			group = "GENERAL",
			items = {
				{ id = "Home", icon = "⌂", label = "Dashboard", sub = "Profil, Stats & Config", page = homePage },
			},
		},
		{
			group = "BERLIN RESPONSE",
			items = {
				{ id = "Berlin", icon = "✚", label = "Osiris & Heal", sub = "Osiris Auto-Revive, Respawn & Heal", page = berlinPage },
				{ id = "Map",    icon = "⌖", label = "Map & Scanner", sub = "Map-Orte & Live-Scanner",          page = mapPage },
			},
		},
		{
			group = "VISUALS",
			items = {
				{ id = "Visuals", icon = "◎", label = "ESP & Camera", sub = "Player/Team ESP, FOV, Crosshair & Skins", page = visualsPage },
			},
		},
		{
			group = "VEHICLE",
			items = {
				{ id = "Vehicle",  icon = "✈", label = "Car Fly & Utils", sub = "Dual-Mode Car Fly, Noclip & Boost", page = vehiclePage },
				{ id = "CarFling", icon = "✦", label = "Car Fling",       sub = "Targeted Car Fling & Ram Fling",    page = carFlingPage },
			},
		},
		{
			group = "PLAYER",
			items = {
				{ id = "Player",      icon = "⚡", label = "Movement & Fly", sub = "Speed, Jump, Noclip, Fly & GFX",  page = playerPage },
				{ id = "PlayerFling", icon = "☄", label = "Player Fling",   sub = "Target Fling & Touch Fling",       page = playerFlingPage },
			},
		},
	}

	local tabs = {}
	for _, g in ipairs(navLayout) do
		for _, item in ipairs(g.items) do table.insert(tabs, item) end
	end

	local navBtns = {}
	local activeTabId = "Berlin"
	local function selectTab(id)
		activeTabId = id
		for _, t in ipairs(tabs) do
			local on = (t.id == id)
			t.page.root.Visible = on
			local ref = navBtns[t.id]
			if ref then
				ref.btn.BackgroundColor3 = on and Theme.AccentSoft or Theme.BgSurface
				ref.btn.BackgroundTransparency = on and 0.12 or 1
				ref.lbl.TextColor3 = on and Theme.TextMain or Theme.TextMuted
				ref.ico.TextColor3 = on and Theme.Accent or Theme.TextMuted
				ref.bar.Visible = on
			end
			if on then headerSub.Text = t.label .. " • " .. t.sub end
		end
	end

	local navOrder = 0
	for gIdx, g in ipairs(navLayout) do
		navOrder = navOrder + 1
		local grpLbl = create("TextLabel", {
			Size = UDim2.new(1, 0, 0, gIdx == 1 and 18 or 24),
			BackgroundTransparency = 1,
			Text = g.group,
			TextColor3 = Theme.Accent,
			Font = Enum.Font.GothamBlack,
			TextSize = 9,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Bottom,
			LayoutOrder = navOrder,
			ZIndex = 144,
			Parent = navBar,
		})
		create("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingBottom = UDim.new(0, 2), Parent = grpLbl })

		for _, t in ipairs(g.items) do
			navOrder = navOrder + 1
			local b = create("TextButton", {
				Size = UDim2.new(1, 0, 0, 34),
				BackgroundColor3 = Theme.BgSurface,
				BackgroundTransparency = 1,
				AutoButtonColor = false,
				Text = "",
				LayoutOrder = navOrder,
				ZIndex = 144,
				Parent = navBar,
			})
			create("UICorner", { CornerRadius = UDim.new(0, 9), Parent = b })
			local bar = create("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 2, 0.5, 0),
				Size = UDim2.fromOffset(3, 18),
				BackgroundColor3 = Theme.Accent,
				Visible = false,
				ZIndex = 146,
				Parent = b,
			})
			create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = bar })
			local ico = create("TextLabel", {
				Size = UDim2.fromOffset(20, 20),
				Position = UDim2.fromOffset(8, 7),
				BackgroundTransparency = 1,
				Text = t.icon,
				TextColor3 = Theme.TextMuted,
				Font = Enum.Font.GothamBold,
				TextSize = 13,
				ZIndex = 145,
				Parent = b,
			})
			local lbl = create("TextLabel", {
				Size = UDim2.new(1, -34, 1, 0),
				Position = UDim2.fromOffset(30, 0),
				BackgroundTransparency = 1,
				Text = t.label,
				TextColor3 = Theme.TextMuted,
				Font = Enum.Font.GothamBold,
				TextSize = isMobileLayout and 11 or 12,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 145,
				Parent = b,
			})
			navBtns[t.id] = { btn = b, ico = ico, lbl = lbl, bar = bar }
			b.MouseButton1Click:Connect(function() selectTab(t.id) end)
		end
	end

	-- Global Search across all tabs & categories
	local function applyGlobalSearch(rawQuery)
		local q = string.lower(string.gsub(rawQuery or "", "^%s*(.-)%s*$", "%1"))
		searchClearBtn.Visible = (q ~= "")
		local firstMatchedTab = nil
		for _, t in ipairs(tabs) do
			local tabMatched = false
			for _, cat in ipairs(t.page.categories) do
				if q == "" then
					cat.card.Visible = (t.page.selectedFilter == "Alle") or (t.page.selectedFilter == cat.name)
					for _, child in ipairs(cat.body:GetChildren()) do
						if child:IsA("GuiObject") then child.Visible = true end
					end
				else
					local catHit = string.find(string.lower(cat.name), q, 1, true) ~= nil
					local anyRowHit = false
					for _, child in ipairs(cat.body:GetChildren()) do
						if child:IsA("GuiObject") then
							local rowText = ""
							if child:IsA("TextButton") or child:IsA("TextLabel") then
								rowText = child.Text
							else
								for _, d in ipairs(child:GetDescendants()) do
									if d:IsA("TextLabel") or d:IsA("TextButton") then
										rowText = rowText .. " " .. d.Text
									end
								end
							end
							local hit = catHit or (string.find(string.lower(rowText), q, 1, true) ~= nil)
							child.Visible = hit
							if hit then anyRowHit = true end
						end
					end
					cat.card.Visible = anyRowHit
					if anyRowHit then
						cat.body.Visible = true
						tabMatched = true
					end
				end
			end
			if tabMatched and not firstMatchedTab then firstMatchedTab = t.id end
		end
		if q ~= "" and firstMatchedTab and firstMatchedTab ~= activeTabId then
			selectTab(firstMatchedTab)
		end
	end
	searchBox:GetPropertyChangedSignal("Text"):Connect(function() applyGlobalSearch(searchBox.Text) end)
	searchClearBtn.MouseButton1Click:Connect(function() searchBox.Text = ""; applyGlobalSearch("") end)

	-- ========================================================================
	-- 13. POPULATE CATEGORIES & CONTROLS
	-- ========================================================================
	-- --- HOME ---
	local statsLine = nil
	do
		local homeProfileCat = homePage:addCategory("Profil & Live-Status", nil, false)
		local profileBox = create("Frame", { Size = UDim2.new(1, 0, 0, 68), BackgroundColor3 = Theme.BgCard, ZIndex = 145, Parent = homeProfileCat })
		create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = profileBox })
		local avatarBg = create("Frame", { Size = UDim2.fromOffset(48, 48), Position = UDim2.fromOffset(10, 10), BackgroundColor3 = Theme.BgCardAlt, ZIndex = 146, Parent = profileBox })
		create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = avatarBg })
		local avatarImg = create("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Crop, Image = "", ZIndex = 147, Parent = avatarBg })
		create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = avatarImg })
		task.spawn(function()
			local ok, thumb = pcall(function() return Players:GetUserThumbnailAsync(lp.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150) end)
			if ok and thumb and avatarImg and avatarImg.Parent then avatarImg.Image = thumb end
		end)
		create("TextLabel", { Size = UDim2.new(1, -72, 0, 20), Position = UDim2.fromOffset(66, 12), BackgroundTransparency = 1, Text = lp.DisplayName .. " (@" .. lp.Name .. ")", TextColor3 = Theme.TextMain, Font = Enum.Font.GothamBold, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 146, Parent = profileBox })
		statsLine = create("TextLabel", { Size = UDim2.new(1, -72, 0, 16), Position = UDim2.fromOffset(66, 36), BackgroundTransparency = 1, Text = "Uptime 00:00:00  •  FPS 60  •  " .. (isMobileLayout and "Mobile" or "Desktop"), TextColor3 = Theme.TextMuted, Font = Enum.Font.GothamMedium, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 146, Parent = profileBox })

		local homeConfigCat = homePage:addCategory("Config & Session", nil, false)
		addActionButton(homeConfigCat, "Save Config", Theme.BgCardAlt, function()
			local ok, msg = saveConfig(S); showToast(msg, ok and Theme.Green or Theme.Amber)
		end)
		addActionButton(homeConfigCat, "Load Config", Theme.BgCardAlt, function()
			local ok, msg = loadConfig(S); showToast(msg, ok and Theme.Green or Theme.Amber)
		end)
		addActionButton(homeConfigCat, "Disable All Modules (Panic)", Theme.RoseDark, function()
			S.resetAll(); showToast("Alle Module deaktiviert & wiederhergestellt", Theme.Rose)
		end)
	end

	-- --- BERLIN RESPONSE ---
	local berlinOsirisCat, berlinScroll = berlinPage:addCategory("Osiris-Krankenhaus", { "OsirisAutoRevive", "OsirisReturnAfterRevive" }, false)
	local osirisStatusLbl = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundColor3 = Theme.BgCard,
		Text = "Osiris-Ziel: UNSET (noch nicht gespeichert/gesucht)\nStatus: Idle — speichere deine Position am Osiris oder tippe auf Suchen.",
		TextColor3 = Theme.TextMuted,
		Font = Enum.Font.Code,
		TextSize = 11,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 146,
		Parent = berlinOsirisCat,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = osirisStatusLbl })
	create("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), Parent = osirisStatusLbl })
	addToggle(berlinOsirisCat, "Auto-Revive am Osiris (Downed)", "Bringt dich automatisch zum Osiris-Krankenhaus wenn am Boden", "OsirisAutoRevive")
	addSegmented(berlinOsirisCat, "Reise-Modus zum Osiris", "OsirisTravelMode", OSIRIS_TRAVEL_MODES)
	addToggle(berlinOsirisCat, "Nach Revive zurückkehren", "Teleportiert dich nach Heilung zurück zur alten Position", "OsirisReturnAfterRevive")
	addSlider(berlinOsirisCat, berlinScroll, "Downed HP-Schwelle", "OsirisDownedHP", 1, 35, 1, " HP")
	addSlider(berlinOsirisCat, berlinScroll, "Auto-Fly Speed", "OsirisFlySpeed", 40, 250, 5, " s/s")
	addSlider(berlinOsirisCat, berlinScroll, "Cruise-Flughöhe", "OsirisCruiseHeight", 25, 150, 5, " st")

	local berlinRespawnCat = berlinPage:addCategory("Auto-Respawn", { "AutoRespawnEnabled", "ReturnToDeathSpot", "AutoResetLowHP" }, false)
	addToggle(berlinRespawnCat, "Auto-Respawn (UI / Remote)", "Klickt sichtbaren Respawn-Button automatisch bei Tod", "AutoRespawnEnabled")
	addToggle(berlinRespawnCat, "Return-to-Death-Spot", "Teleportiert nach Respawn zurück zur letzten Position", "ReturnToDeathSpot")
	addSlider(berlinRespawnCat, berlinScroll, "Return Delay", "RespawnReturnDelay", 0.5, 4.0, 0.1, " s")
	addToggle(berlinRespawnCat, "Auto-Reset bei Low-HP", "Löst Reset aus, wenn HP unter Schwelle fällt", "AutoResetLowHP")
	addSlider(berlinRespawnCat, berlinScroll, "Auto-Reset Schwelle", "AutoResetThreshold", 5, 30, 1, "%")

	local berlinHealCat = berlinPage:addCategory("Auto-Heal", { "AutoHealEnabled" }, false)
	addToggle(berlinHealCat, "Auto-Heal aktivieren", "Heilt automatisch unter eingestellter HP-Schwelle", "AutoHealEnabled")
	addSegmented(berlinHealCat, "Heal-Methode", "AutoHealMode", AUTO_HEAL_MODES)
	addSlider(berlinHealCat, berlinScroll, "HP-Schwellenwert", "AutoHealThreshold", 10, 90, 5, "%")
	addSlider(berlinHealCat, berlinScroll, "Heal Cooldown", "AutoHealCooldown", 0.5, 10.0, 0.5, " s")

	local berlinScanCat = mapPage:addCategory("Live-Build-Scanner", nil, false)
	local scanStatusLbl = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 96),
		BackgroundColor3 = Theme.BgCard,
		Text = "Noch nicht gescannt.\nTippe auf 'Scan Berlin Response', um echte Remotes, Respawn-Buttons, Medkit-Tools und Heal-Prompts auf diesem Build auszulesen.",
		TextColor3 = Theme.TextMuted,
		Font = Enum.Font.Code,
		TextSize = 11,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 146,
		Parent = berlinScanCat,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = scanStatusLbl })
	create("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), Parent = scanStatusLbl })

	local mapLocCat = mapPage:addCategory("Map Locations (Live)", nil, false)
	local mapLocList = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 145,
		Parent = mapLocCat,
	})
	create("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, 5), Parent = mapLocList })
	local mapLocHint = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = Theme.BgCard,
		Text = "Tippe auf 'Map-Orte scannen', um echte Orte in Workspace zu finden.",
		TextColor3 = Theme.TextMuted,
		Font = Enum.Font.Gotham,
		TextSize = 11,
		TextWrapped = true,
		ZIndex = 146,
		Parent = mapLocList,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = mapLocHint })

	-- --- CAR FLING PAGE ---
	local carFlingTargetCat, carFlingScroll = carFlingPage:addCategory("Target Car Fling", nil, false)
	local carFlingTargetLbl = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = Theme.BgCard,
		Text = "Selected Target: None (pick a player below or in Player Fling)",
		TextColor3 = Theme.AccentCyan,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 146,
		Parent = carFlingTargetCat,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = carFlingTargetLbl })
	addSlider(carFlingTargetCat, carFlingScroll, "Car Fling Power", "CarFlingPower", 3000, 30000, 1000, "")
	addSlider(carFlingTargetCat, carFlingScroll, "Car Fling Duration", "CarFlingDuration", 0.5, 2.5, 0.1, " s")

	local carRamCat = carFlingPage:addCategory("Ram Fling", { "CarRamFlingEnabled" }, false)
	addToggle(carRamCat, "Drive-By Ram Fling", "Applies spin impulse on vehicle contact while driving", "CarRamFlingEnabled")

	-- --- PLAYER FLING PAGE ---
	local plrFlingTargetCat, plrFlingScroll = playerFlingPage:addCategory("Target Fling", nil, false)
	local plrFlingTargetLbl = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = Theme.BgCard,
		Text = "Selected Target: None",
		TextColor3 = Theme.AccentCyan,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 146,
		Parent = plrFlingTargetCat,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = plrFlingTargetLbl })
	addSlider(plrFlingTargetCat, plrFlingScroll, "Player Fling Power", "PlayerFlingPower", 2000, 25000, 500, "")
	addSlider(plrFlingTargetCat, plrFlingScroll, "Player Fling Duration", "PlayerFlingDuration", 0.4, 2.5, 0.1, " s")

	local plrFlingPickerCat = playerFlingPage:addCategory("Player Target List", nil, false)
	local targetListBox = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 145,
		Parent = plrFlingPickerCat,
	})
	create("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, 4), Parent = targetListBox })

	local plrTouchFlingCat = playerFlingPage:addCategory("Touch Fling", { "TouchFlingEnabled" }, false)
	addToggle(plrTouchFlingCat, "Touch Fling (Walk-Into)", "Pulses angular spin when colliding on foot", "TouchFlingEnabled")
	addSlider(plrTouchFlingCat, plrFlingScroll, "Touch Fling Power", "TouchFlingPower", 1500, 20000, 500, "")

	-- --- VISUALS ---
	do
		local visEspCat, visScroll = visualsPage:addCategory("Player & Team ESP", { "ESPEnabled", "ESPSkeleton", "ESPBoxes", "ESPNames", "ESPTeamTag", "ESPHealthBar" }, false)
		addToggle(visEspCat, "Player / Team ESP", "Skelette, Namen, Team-Farben & Highlights", "ESPEnabled")
		addToggle(visEspCat, "Skelette (R15 & R6)", "Zeichnet 2D-Knochenlinien (Mobile-sicher)", "ESPSkeleton")
		addSlider(visEspCat, visScroll, "Skelett-Dicke", "ESPSkeletonWidth", 1, 4, 1, " px")
		addToggle(visEspCat, "Highlight / Umriss", "Farbiger Umriss um Spieler", "ESPBoxes")
		addToggle(visEspCat, "Spielernamen", "DisplayName über dem Kopf", "ESPNames")
		addToggle(visEspCat, "Team-Name anzeigen", "Zeigt [Team] vor dem Namen", "ESPTeamTag")
		addToggle(visEspCat, "Distanz anzeigen", "Entfernung in Metern", "ESPDistance")
		addToggle(visEspCat, "HP-Balken", "Farbige Lebensleiste über dem Kopf", "ESPHealthBar")
		addSegmented(visEspCat, "Farbmodus", "ESPColorMode", ESP_COLOR_MODES)
		local espColorLabels = {}
		for i, p in ipairs(ESP_COLOR_PRESETS) do espColorLabels[i] = p.name end
		addSegmented(visEspCat, "Custom-Farbe", "ESPColorPreset", espColorLabels)
		addToggle(visEspCat, "Eigenes Team ausblenden", "Eigene Teammitglieder ignorieren", "ESPTeamCheck")
		addToggle(visEspCat, "Polizei ausblenden", "Polizei-Teams ignorieren", "ESPIgnorePolice")
		addSlider(visEspCat, visScroll, "ESP Max Distanz", "ESPMaxDist", 100, 1800, 50, "m")

		local visCamCat = visualsPage:addCategory("Camera & World", { "CameraFOVEnabled", "Fullbright", "FreecamEnabled", "SteadyCam" }, false)
		addToggle(visCamCat, "Camera FOV Changer", "Sichtfeld lokal erweitern", "CameraFOVEnabled")
		addSlider(visCamCat, visScroll, "Camera FOV", "CameraFOV", 70, 120, 1, "°")
		addToggle(visCamCat, "Fullbright / No-Fog", "Entfernt Dunkelheit & Nebel lokal", "Fullbright")
		addToggle(visCamCat, "Freecam", "Freie Kamera (Flight Pad / WASD)", "FreecamEnabled")
		addSlider(visCamCat, visScroll, "Freecam Speed", "FreecamSpeed", 15, 220, 5, " s/s")
		addToggle(visCamCat, "Steady Cam", "Dämpft plötzlichen Kamera-Jitter", "SteadyCam")

		local visCrossCat = visualsPage:addCategory("Crosshair", { "DynamicSpread" }, true)
		addSegmented(visCrossCat, "Crosshair Style", "CrosshairIndex", CROSSHAIR_STYLES)
		addSlider(visCrossCat, visScroll, "Crosshair Size", "CrosshairSize", 6, 44, 2, " px")
		addToggle(visCrossCat, "Dynamic Spread", "Fadenkreuz öffnet sich bei Bewegung", "DynamicSpread")

		local visSkinCat = visualsPage:addCategory("Tool Skins", { "SkinEnabled", "SkinHighlight" }, true)
		addToggle(visSkinCat, "Tool Skins", "Client-Skins auf ausgerüstete Tools", "SkinEnabled")
		local skinLabels = {}
		for i, p in ipairs(SKIN_PRESETS) do skinLabels[i] = p.name end
		addSegmented(visSkinCat, "Skin Preset", "SkinIndex", skinLabels)
		addToggle(visSkinCat, "Skin Highlight", "Outline-Glow am Tool", "SkinHighlight")
	end

	-- --- VEHICLE ---
	local vehActCat = nil
	do
		local vehFlyCat, vehScroll = vehiclePage:addCategory("Car Fly", { "CarFlyEnabled", "CarFlyPadVisible", "CarFlyAutoBank" }, false)
		addToggle(vehFlyCat, "Car Fly", "Hover • Pitch • Space/E Hoch • Ctrl/Q Runter", "CarFlyEnabled")
		addSegmented(vehFlyCat, "Car Fly Mode", "CarFlyMode", CAR_FLY_MODES)
		addToggle(vehFlyCat, "Flight Pad anzeigen", "Multi-Touch Stick + ▲/▼ + ⚡ Boost", "CarFlyPadVisible")
		addToggle(vehFlyCat, "Auto-Level & Bank", "Hält Fahrzeug gerade und neigt in Kurven", "CarFlyAutoBank")
		addSlider(vehFlyCat, vehScroll, "Fly Speed", "CarFlySpeed", 20, 300, 5, " s/s")
		addSlider(vehFlyCat, vehScroll, "Boost Multiplier", "CarFlyBoostMult", 1.0, 2.5, 0.1, "x")
		addSlider(vehFlyCat, vehScroll, "Cam Pitch Gain", "CarFlyPitchGain", 0.4, 2.5, 0.05, "x")
		addSlider(vehFlyCat, vehScroll, "Hover Glide", "CarFlyHoverGlide", 0.5, 0.99, 0.01, "")

		local vehUtilCat = vehiclePage:addCategory("Utilities", { "CarNoclip", "CarAutoFlip" }, false)
		addToggle(vehUtilCat, "Vehicle Noclip", "Deaktiviert Kollision des Fahrzeugs", "CarNoclip")
		addToggle(vehUtilCat, "Passive Auto-Flip", "Richtet umgekippte Fahrzeuge automatisch auf", "CarAutoFlip")
		addSlider(vehUtilCat, vehScroll, "Boost Impulse", "CarBoostForce", 20, 180, 5, " s/s")

		vehActCat = vehiclePage:addCategory("Quick Actions", nil, false)
	end

	-- --- PLAYER ---
	do
		local plrMoveCat, plrScroll = playerPage:addCategory("Movement", { "WalkSpeedEnabled", "JumpPowerEnabled", "InfiniteJump", "PlayerNoclip" }, false)
		addToggle(plrMoveCat, "WalkSpeed Override", "Eigene Laufgeschwindigkeit", "WalkSpeedEnabled")
		addSlider(plrMoveCat, plrScroll, "WalkSpeed", "WalkSpeed", 16, 120, 1, "")
		addToggle(plrMoveCat, "JumpPower Override", "Eigene Sprungkraft", "JumpPowerEnabled")
		addSlider(plrMoveCat, plrScroll, "JumpPower", "JumpPower", 50, 180, 2, "")
		addToggle(plrMoveCat, "Infinite Jump", "Mehrfach in der Luft springen", "InfiniteJump")
		addToggle(plrMoveCat, "Player Noclip", "Durch Wände laufen", "PlayerNoclip")

		local plrFlyCat = playerPage:addCategory("Player Fly", { "PlayerFlyEnabled" }, false)
		addToggle(plrFlyCat, "Player Fly", "Charakter-Flug über Flight Pad / WASD", "PlayerFlyEnabled")
		addSlider(plrFlyCat, plrScroll, "Player Fly Speed", "PlayerFlySpeed", 20, 200, 5, " s/s")

		local plrSessCat = playerPage:addCategory("Session & Perf", { "AntiAFK", "LowGFX" }, false)
		addToggle(plrSessCat, "Anti-AFK", "Verhindert 20-Minuten-Idle-Kick", "AntiAFK")
		addToggle(plrSessCat, "Mobile Low-GFX Boost", "Reduziert Schatten & Partikel für mehr FPS", "LowGFX")
	end

	-- ========================================================================
	-- 14. BERLIN RESPONSE MODULE (VERIFIED AERO REMOTES + AUTO-RESPAWN/HEAL)
	-- ========================================================================
	local berlinRem = createBerlinRemotes(lp, maid, showToast)
	do
		local diagUp = createDiagnosticsUploader(maid, showToast)
		local tokBox = create("TextBox", {
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundColor3 = Theme.BgCard,
			Text = diagUp.loadToken(),
			PlaceholderText = "GitHub Token (nur lokal auf Handy gespeichert)",
			PlaceholderColor3 = Theme.TextMuted,
			TextColor3 = Theme.TextMain,
			Font = Enum.Font.Code,
			TextSize = 11,
			ClearTextOnFocus = false,
			ZIndex = 146,
			Parent = berlinScanCat,
		})
		create("UICorner", { CornerRadius = UDim.new(0, 9), Parent = tokBox })
		create("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), Parent = tokBox })
		tokBox.FocusLost:Connect(function()
			diagUp.saveToken(tokBox.Text)
			if tokBox.Text ~= "" then showToast("GitHub-Token lokal gespeichert", Theme.Green) end
		end)
		addActionButton(berlinScanCat, "Diagnose + Errors -> GitHub senden", Theme.GreenDark, function()
			task.spawn(function()
				local diag = berlinRem.runDiagnostics()
				scanStatusLbl.Text = diag
				diagUp.upload("Delta Debug Log (" .. HUB_VERSION .. ")", diag, tokBox.Text)
			end)
		end)
	end
	local lastSafeCF = nil
	local pendingDeathReturn = false
	local lastRespawnTry = 0
	local lastHealTry = 0
	local warnedUnsetRemote = false
	local lastScanResults = { healRemotes = {}, respawnRemotes = {}, buttons = {}, tools = {}, prompts = {} }

	local function triggerManualReset()
		if berlinRem.respawn(true) then return end
		local char = lp.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then
			pcall(function() hum.Health = 0 end)
		end
	end

	addActionButton(berlinRespawnCat, "Respawn jetzt (DeathService)", Theme.AccentSoft, function()
		triggerManualReset()
	end)
	addActionButton(berlinRespawnCat, "Call Medic (DeathService)", Theme.BgCardAlt, function()
		berlinRem.callMedic(true)
	end)
	addActionButton(berlinHealCat, "HealSelf jetzt (MedicService)", Theme.AccentSoft, function()
		berlinRem.healSelf(true)
	end)
	addActionButton(berlinHealCat, "Revive jetzt (MedicService)", Theme.BgCardAlt, function()
		berlinRem.revive(true)
	end)
	addActionButton(berlinHealCat, "Open Team UI / Jail BuyFree", Theme.BgCardAlt, function()
		berlinRem.openTeamUI(true)
	end)
	addActionButton(berlinHealCat, "Jail: Buy Free (JailService)", Theme.BgCardAlt, function()
		berlinRem.jailBuyFree(true)
	end)

	local function tryRespawnAction()
		local now = os.clock()
		if (now - lastRespawnTry) < 1.2 then return end
		lastRespawnTry = now

		-- 1. Try custom RespawnRemotePath if overridden, else verified DeathService.Respawn
		local rPath = GAME_CONFIG.BerlinResponse.RespawnRemotePath
		if rPath and ReplicatedStorage then
			local rem = resolveInstancePath(ReplicatedStorage, rPath)
			if rem then
				if rem:IsA("RemoteEvent") then
					pcall(function() rem:FireServer() end)
					return
				elseif rem:IsA("RemoteFunction") then
					task.spawn(function() pcall(function() rem:InvokeServer() end) end)
					return
				end
			end
		elseif berlinRem.respawn(false) then
			return
		end

		-- 2. Scan PlayerGui for visible Respawn button matching keywords
		local pg = lp:FindFirstChildOfClass("PlayerGui")
		if not pg then return end
		for _, inst in ipairs(pg:GetDescendants()) do
			if (inst:IsA("TextButton") or inst:IsA("ImageButton")) and inst.Visible and inst ~= gui and not inst:IsDescendantOf(gui) then
				local txt = inst:IsA("TextButton") and inst.Text or ""
				if matchesAnyKeyword(txt, GAME_CONFIG.BerlinResponse.RespawnButtonKeywords)
					or matchesAnyKeyword(inst.Name, GAME_CONFIG.BerlinResponse.RespawnButtonKeywords)
				then
					if fireGuiButton(inst) then
						showToast("Auto-Respawn Button ausgelöst: " .. (txt ~= "" and txt or inst.Name), Theme.AccentCyan)
						return
					end
				end
			end
		end
	end

	local function tryHealAction(char, hum, hrp)
		local now = os.clock()
		if (now - lastHealTry) < S.get("AutoHealCooldown") then return end

		local mode = S.get("AutoHealMode")
		if mode == 1 then
			-- Verified Berlin Response MedicService.HealSelf
			if berlinRem.healSelf(false) then
				lastHealTry = now
				return
			end
		elseif mode == 2 then
			-- Nearby Heal ProximityPrompt
			if type(fireproximityprompt) ~= "function" or not hrp then return end
			for _, inst in ipairs(workspace:GetDescendants()) do
				if inst:IsA("ProximityPrompt") and inst.Enabled then
					local part = inst.Parent and inst.Parent:IsA("BasePart") and inst.Parent or (inst.Parent and inst.Parent:FindFirstChildWhichIsA("BasePart"))
					if part and (part.Position - hrp.Position).Magnitude <= 18 then
						if matchesAnyKeyword(inst.ActionText, GAME_CONFIG.BerlinResponse.HealPromptKeywords)
							or matchesAnyKeyword(inst.ObjectText, GAME_CONFIG.BerlinResponse.HealPromptKeywords)
							or matchesAnyKeyword(inst.Parent and inst.Parent.Name or "", GAME_CONFIG.BerlinResponse.HealPromptKeywords)
						then
							lastHealTry = now
							pcall(function() fireproximityprompt(inst) end)
							showToast("Heal-Prompt ausgelöst", Theme.Green)
							return
						end
					end
				end
			end
		elseif mode == 3 then
			-- Medkit / Bandage Tool activation
			local prevTool = char:FindFirstChildOfClass("Tool")
			local healTool = nil
			if prevTool and matchesAnyKeyword(prevTool.Name, GAME_CONFIG.BerlinResponse.HealToolKeywords) then
				healTool = prevTool
			else
				local bp = lp:FindFirstChildOfClass("Backpack")
				if bp then
					for _, t in ipairs(bp:GetChildren()) do
						if t:IsA("Tool") and matchesAnyKeyword(t.Name, GAME_CONFIG.BerlinResponse.HealToolKeywords) then
							healTool = t; break
						end
					end
				end
			end
			if healTool then
				lastHealTry = now
				pcall(function()
					if healTool.Parent ~= char then hum:EquipTool(healTool) end
					healTool:Activate()
				end)
				if prevTool and prevTool ~= healTool then
					task.delay(0.65, function()
						if prevTool and prevTool.Parent == lp:FindFirstChildOfClass("Backpack") and hum and hum.Parent then
							pcall(function() hum:EquipTool(prevTool) end)
						end
					end)
				end
			end
		elseif mode == 4 then
			-- Custom Remote (must be bound via Scanner first)
			local hPath = GAME_CONFIG.BerlinResponse.HealRemotePath
			if not hPath then
				if not warnedUnsetRemote then
					warnedUnsetRemote = true
					showToast("HealRemotePath ungesetzt — erst Live-Scanner nutzen", Theme.Amber)
				end
				return
			end
			local rem = ReplicatedStorage and resolveInstancePath(ReplicatedStorage, hPath)
			if rem then
				lastHealTry = now
				if rem:IsA("RemoteEvent") then
					pcall(function() rem:FireServer() end)
				elseif rem:IsA("RemoteFunction") then
					task.spawn(function() pcall(function() rem:InvokeServer() end) end)
				end
			end
		end
	end

	local function runBerlinScanner()
		local res = { healRemotes = {}, respawnRemotes = {}, buttons = {}, tools = {}, prompts = {} }
		local kws = GAME_CONFIG.BerlinResponse.ScanKeywords

		if ReplicatedStorage then
			for _, inst in ipairs(ReplicatedStorage:GetDescendants()) do
				if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction") then
					local full = inst:GetFullName()
					local isVehicleSvc = string.find(full, "VehicleService", 1, true) ~= nil
					if matchesAnyKeyword(inst.Name, GAME_CONFIG.BerlinResponse.HealToolKeywords) or matchesAnyKeyword(full, { "MedicService", "heal", "med", "health" }) then
						table.insert(res.healRemotes, full)
					elseif not isVehicleSvc and (matchesAnyKeyword(inst.Name, GAME_CONFIG.BerlinResponse.RespawnButtonKeywords) or matchesAnyKeyword(full, { "respawn", "revive", "spawn" })) then
						table.insert(res.respawnRemotes, full)
					end
				end
			end
		end

		local pg = lp:FindFirstChildOfClass("PlayerGui")
		if pg then
			for _, inst in ipairs(pg:GetDescendants()) do
				if (inst:IsA("TextButton") or inst:IsA("ImageButton")) and not inst:IsDescendantOf(gui) then
					local txt = inst:IsA("TextButton") and inst.Text or ""
					if matchesAnyKeyword(txt, kws) or matchesAnyKeyword(inst.Name, kws) then
						table.insert(res.buttons, inst:GetFullName() .. (txt ~= "" and (" [" .. txt .. "]") or ""))
					end
				end
			end
		end

		local bp = lp:FindFirstChildOfClass("Backpack")
		if bp then
			for _, t in ipairs(bp:GetChildren()) do
				if t:IsA("Tool") and matchesAnyKeyword(t.Name, kws) then table.insert(res.tools, t.Name) end
			end
		end

		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		for _, inst in ipairs(workspace:GetDescendants()) do
			if inst:IsA("ProximityPrompt") and (matchesAnyKeyword(inst.ActionText, kws) or matchesAnyKeyword(inst.ObjectText, kws)) then
				local distTxt = ""
				if hrp and inst.Parent and inst.Parent:IsA("BasePart") then
					distTxt = string.format(" (%.0fm)", (inst.Parent.Position - hrp.Position).Magnitude)
				end
				table.insert(res.prompts, (inst.ActionText ~= "" and inst.ActionText or inst.Name) .. distTxt)
			end
		end

		lastScanResults = res
		local firstPrompt = res.prompts[1] or "keiner"
		local summary = string.format(
			"Heal-Remotes: %d | Respawn-Remotes: %d | Prompts: %d\nPrompt #1: %s\nBound Heal: %s\nBound Respawn: %s",
			#res.healRemotes, #res.respawnRemotes, #res.prompts,
			firstPrompt,
			tostring(GAME_CONFIG.BerlinResponse.HealRemotePath or "UNSET"),
			tostring(GAME_CONFIG.BerlinResponse.RespawnRemotePath or "UNSET")
		)
		scanStatusLbl.Text = summary

		if type(setclipboard) == "function" then
			local report = table.concat({
				"=== Berlin Response Scan ===",
				"Heal Remotes: " .. table.concat(res.healRemotes, ", "),
				"Respawn Remotes: " .. table.concat(res.respawnRemotes, ", "),
				"UI Buttons: " .. table.concat(res.buttons, ", "),
				"Tools: " .. table.concat(res.tools, ", "),
				"Prompts: " .. table.concat(res.prompts, ", "),
			}, "\n")
			pcall(setclipboard, report)
			showToast("Scan fertig (Report in Zwischenablage)", Theme.Green)
		else
			showToast("Scan fertig — Ergebnis im Scanner-Feld", Theme.Green)
		end
	end

	addActionButton(berlinScanCat, "Debug: Heal/Revive/State Antwort testen", Theme.BgCardAlt, function()
		task.spawn(function()
			local diag = berlinRem.runDiagnostics()
			scanStatusLbl.Text = diag
			if type(setclipboard) == "function" then pcall(setclipboard, diag) end
			showToast("Diagnostik fertig (auch in Zwischenablage)", Theme.AccentCyan)
		end)
	end)
	addActionButton(berlinScanCat, "Scan Berlin Response (Remotes / UI / Tools)", Theme.AccentSoft, runBerlinScanner)
	addActionButton(berlinScanCat, "Bind gefundenen Heal-Remote", Theme.BgCardAlt, function()
		local first = lastScanResults.healRemotes[1]
		if not first then showToast("Kein Heal-Remote im Scan gefunden", Theme.Amber); return end
		GAME_CONFIG.BerlinResponse.HealRemotePath = first
		warnedUnsetRemote = false
		showToast("Heal-Remote gebunden: " .. first, Theme.Green)
		runBerlinScanner()
	end)
	addActionButton(berlinScanCat, "Bind gefundenen Respawn-Remote", Theme.BgCardAlt, function()
		local first = lastScanResults.respawnRemotes[1]
		if not first then showToast("Kein Respawn-Remote im Scan gefunden", Theme.Amber); return end
		GAME_CONFIG.BerlinResponse.RespawnRemotePath = first
		showToast("Respawn-Remote gebunden: " .. first, Theme.Green)
		runBerlinScanner()
	end)

	-- ========================================================================
	-- 15. SHARED FLIGHT INPUT & VEHICLE / PLAYER / VISUALS LOGIC
	-- ========================================================================
	local function readFlightInput(hum)
		local cam = workspace.CurrentCamera
		if not cam then return Vector3.zero, 0, 0, 0, false, Vector3.new(0, 0, -1) end
		local cf = cam.CFrame
		local fwdFlat = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
		fwdFlat = fwdFlat.Magnitude > 1e-4 and fwdFlat.Unit or Vector3.new(0, 0, -1)
		local rightFlat = Vector3.new(cf.RightVector.X, 0, cf.RightVector.Z)
		rightFlat = rightFlat.Magnitude > 1e-4 and rightFlat.Unit or Vector3.new(1, 0, 0)

		local typing = UserInputService:GetFocusedTextBox() ~= nil
		local fwdIn, rightIn, manualUp = 0, 0, ov.pad.vertManual
		if ov.pad.joyVec.Magnitude > 0.05 then
			fwdIn = ov.pad.joyVec.Y; rightIn = ov.pad.joyVec.X
		elseif not typing then
			if UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up) then fwdIn = fwdIn + 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down) then fwdIn = fwdIn - 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then rightIn = rightIn + 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left) then rightIn = rightIn - 1 end
		end

		local moveDir = Vector3.zero
		if math.abs(fwdIn) > 0.01 or math.abs(rightIn) > 0.01 then
			moveDir = fwdFlat * fwdIn + rightFlat * rightIn
			if moveDir.Magnitude > 1 then moveDir = moveDir.Unit end
		elseif hum and hum.MoveDirection.Magnitude > 0.05 then
			moveDir = hum.MoveDirection; fwdIn = moveDir:Dot(fwdFlat); rightIn = moveDir:Dot(rightFlat)
		end

		if manualUp == 0 and not typing then
			if UserInputService:IsKeyDown(Enum.KeyCode.Space) or UserInputService:IsKeyDown(Enum.KeyCode.E) then
				manualUp = 1
			elseif UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.Q) then
				manualUp = -1
			end
		end
		local boosting = ov.pad.boostActive or ((not typing) and UserInputService:IsKeyDown(Enum.KeyCode.LeftShift))
		return moveDir, fwdIn, rightIn, manualUp, boosting, fwdFlat
	end

	-- Vehicle Helpers
	local function getVehicle()
		local char = lp.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local seat = hum and hum.SeatPart
		if not seat or not seat:IsA("BasePart") then return nil, nil, nil, hum end
		local model = seat:FindFirstAncestorOfClass("Model")
		local root = seat.AssemblyRootPart
			or (model and (model.PrimaryPart or model:FindFirstChild("Chassis") or model:FindFirstChild("Hull")))
			or seat
		return model, root, seat, hum
	end

	-- ========================================================================
	-- 15B. OSIRIS-KRANKENHAUS AUTO-REVIVE ENGINE (TP + 3-PHASE AUTO-FLY)
	-- ========================================================================
	local osirisState = {
		phase = "Idle", -- "Idle", "Climb", "Cruise", "Land", "Reviving"
		targetPos = nil,
		targetLabel = "UNSET",
		originCF = nil,
		cruiseY = 0,
		reviveStart = 0,
		lastReviveTry = 0,
		autoCooldownUntil = 0,
		rigRoot = nil,
		rigAtt = nil,
		rigLV = nil,
		rigAO = nil,
		rigSeatOffset = CFrame.identity,
		noclipSnap = {},
	}

	local function updateOsirisStatusUI()
		local saved = GAME_CONFIG.BerlinResponse.OsirisRevivePos
		local locTxt = "UNSET"
		if saved then
			locTxt = string.format("Gespeichert (%.0f, %.0f, %.0f)", saved.x, saved.y, saved.z)
		elseif osirisState.targetPos then
			locTxt = string.format("Auto-Found: %s (%.0f, %.0f, %.0f)", osirisState.targetLabel, osirisState.targetPos.X, osirisState.targetPos.Y, osirisState.targetPos.Z)
		end
		osirisStatusLbl.Text = string.format("Osiris-Ziel: %s\nStatus: %s", locTxt, osirisState.phase)
	end

	local function destroyOsirisRig()
		if osirisState.rigLV then pcall(function() osirisState.rigLV:Destroy() end); osirisState.rigLV = nil end
		if osirisState.rigAO then pcall(function() osirisState.rigAO:Destroy() end); osirisState.rigAO = nil end
		if osirisState.rigAtt then pcall(function() osirisState.rigAtt:Destroy() end); osirisState.rigAtt = nil end
		osirisState.rigRoot = nil
		for part, orig in pairs(osirisState.noclipSnap) do
			if part and part.Parent then pcall(function() part.CanCollide = orig end) end
		end
		table.clear(osirisState.noclipSnap)
	end
	maid:add(destroyOsirisRig)

	local function cancelOsirisJourney(reason)
		destroyOsirisRig()
		osirisState.phase = "Idle"
		updateOsirisStatusUI()
		if reason then showToast(reason, Theme.Amber) end
	end
	S.on("OsirisAutoRevive", function(on)
		if not on and osirisState.phase ~= "Idle" then cancelOsirisJourney(nil) end
	end)

	local function findOsirisTarget(forceRescan)
		local saved = GAME_CONFIG.BerlinResponse.OsirisRevivePos
		if saved and not forceRescan then
			local pos = Vector3.new(saved.x, saved.y, saved.z)
			osirisState.targetPos = pos
			osirisState.targetLabel = "Saved"
			updateOsirisStatusUI()
			return pos
		end

		-- Priority 1: ProximityPrompt matching heal/osiris/revive keywords (even if far away)
		local bestPos, bestLabel, bestScore = nil, nil, 0
		for _, inst in ipairs(workspace:GetDescendants()) do
			if inst:IsA("ProximityPrompt") then
				local parent = inst.Parent
				local part = (parent and parent:IsA("BasePart") and parent) or (parent and parent:FindFirstChildWhichIsA("BasePart"))
				if part then
					local full = inst:GetFullName()
					local score = 0
					if matchesAnyKeyword(full, { "osiris" }) then score = score + 10 end
					if matchesAnyKeyword(full, { "krankenhaus", "hospital", "notaufnahme" }) then score = score + 6 end
					if matchesAnyKeyword(inst.ActionText, GAME_CONFIG.BerlinResponse.HealPromptKeywords)
						or matchesAnyKeyword(inst.ObjectText, GAME_CONFIG.BerlinResponse.HealPromptKeywords)
					then
						score = score + 8
					end
					if score > bestScore then
						bestScore = score
						bestPos = part.Position
						bestLabel = (inst.ActionText ~= "" and inst.ActionText) or parent.Name
					end
				end
			elseif (inst:IsA("Model") or inst:IsA("BasePart")) and bestScore < 10 then
				if matchesAnyKeyword(inst.Name, { "osiris", "krankenhaus", "hospital", "notaufnahme" }) then
					local pos = nil
					if inst:IsA("BasePart") then
						pos = inst.Position
					else
						local ok, piv = pcall(function() return inst:GetPivot() end)
						if ok and piv then pos = piv.Position end
					end
					if pos and 5 > bestScore then
						bestScore = 5
						bestPos = pos
						bestLabel = inst.Name
					end
				end
			end
		end

		if bestPos then
			osirisState.targetPos = bestPos
			osirisState.targetLabel = bestLabel or "Osiris"
			updateOsirisStatusUI()
			return bestPos
		end
		updateOsirisStatusUI()
		return nil
	end

	local function isCharacterDowned(char, hum)
		if berlinRem.isServerDowned() then return true end
		if not char or not hum then return false end
		for _, attr in ipairs(GAME_CONFIG.BerlinResponse.DownedAttributes) do
			if char:GetAttribute(attr) == true or lp:GetAttribute(attr) == true then
				return true
			end
		end
		if hum.Health > 0 and hum.Health <= S.get("OsirisDownedHP") then
			return true
		end
		if hum.PlatformStand and not hum.SeatPart and hum.Health < hum.MaxHealth * 0.5 then
			return true
		end
		return false
	end

	local function tryOsirisSelfRevive(hrp)
		local firedAny = false
		-- 0. Verified Berlin Response MedicService Revive + HealSelf
		if berlinRem.revive(false) then firedAny = true end
		if berlinRem.healSelf(false) then firedAny = true end
		if hrp then
			-- 1. Nearby ProximityPrompts (<= 22 studs)
			if type(fireproximityprompt) == "function" then
				for _, inst in ipairs(workspace:GetDescendants()) do
					if inst:IsA("ProximityPrompt") and inst.Enabled then
						local parent = inst.Parent
						local part = (parent and parent:IsA("BasePart") and parent) or (parent and parent:FindFirstChildWhichIsA("BasePart"))
						if part and (part.Position - hrp.Position).Magnitude <= 22 then
							if matchesAnyKeyword(inst.ActionText, GAME_CONFIG.BerlinResponse.HealPromptKeywords)
								or matchesAnyKeyword(inst.ObjectText, GAME_CONFIG.BerlinResponse.HealPromptKeywords)
								or matchesAnyKeyword(inst:GetFullName(), GAME_CONFIG.BerlinResponse.OsirisSearchKeywords)
							then
								pcall(function() fireproximityprompt(inst) end)
								firedAny = true
							end
						end
					end
				end
			end

			-- 2. Nearby ClickDetectors (<= 22 studs)
			if type(fireclickdetector) == "function" then
				for _, inst in ipairs(workspace:GetDescendants()) do
					if inst:IsA("ClickDetector") then
						local parent = inst.Parent
						local part = (parent and parent:IsA("BasePart") and parent) or (parent and parent:FindFirstChildWhichIsA("BasePart"))
						if part and (part.Position - hrp.Position).Magnitude <= 22 then
							if matchesAnyKeyword(inst:GetFullName(), GAME_CONFIG.BerlinResponse.OsirisSearchKeywords) then
								pcall(function() fireclickdetector(inst) end)
								firedAny = true
							end
						end
					end
				end
			end
		end

		-- 3. Visible PlayerGui revive/heal buttons
		local pg = lp:FindFirstChildOfClass("PlayerGui")
		if pg then
			for _, inst in ipairs(pg:GetDescendants()) do
				if (inst:IsA("TextButton") or inst:IsA("ImageButton")) and inst.Visible and inst ~= gui and not inst:IsDescendantOf(gui) then
					local txt = inst:IsA("TextButton") and inst.Text or ""
					if matchesAnyKeyword(txt, GAME_CONFIG.BerlinResponse.HealPromptKeywords)
						or matchesAnyKeyword(txt, GAME_CONFIG.BerlinResponse.RespawnButtonKeywords)
					then
						if fireGuiButton(inst) then firedAny = true end
					end
				end
			end
		end

		-- 4. Bound custom HealRemotePath (if user explicitly bound one)
		local hPath = GAME_CONFIG.BerlinResponse.HealRemotePath
		if hPath and ReplicatedStorage then
			local rem = resolveInstancePath(ReplicatedStorage, hPath)
			if rem and rem:IsA("RemoteEvent") then
				pcall(function() rem:FireServer() end)
				firedAny = true
			end
		end
		return firedAny
	end

	local function teleportToOsiris(targetPos)
		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local vModel, vRoot = getVehicle()
		local destCF = CFrame.new(targetPos + Vector3.new(0, 3.2, 0))
		if vModel and vRoot and not vRoot.Anchored then
			pcall(function()
				vRoot.AssemblyLinearVelocity = Vector3.zero
				vRoot.AssemblyAngularVelocity = Vector3.zero
				vModel:PivotTo(destCF)
			end)
			return true
		elseif hrp and not hrp.Anchored then
			pcall(function()
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
				hrp.CFrame = destCF
			end)
			return true
		end
		return false
	end

	local function startOsirisJourney(manualTrigger)
		if osirisState.phase ~= "Idle" then
			if manualTrigger then cancelOsirisJourney("Osiris-Anflug abgebrochen") end
			return
		end
		local targetPos = findOsirisTarget(false)
		if not targetPos then
			showToast("Osiris-Ziel ungesetzt — erst am Krankenhaus speichern oder suchen", Theme.Amber)
			return
		end

		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local _, vRoot = getVehicle()
		local activeRoot = (vRoot and not vRoot.Anchored) and vRoot or hrp
		if not activeRoot then return end

		osirisState.originCF = activeRoot.CFrame
		osirisState.reviveStart = 0
		osirisState.lastReviveTry = 0

		if S.get("OsirisTravelMode") == 1 then
			if teleportToOsiris(targetPos) then
				osirisState.phase = "Reviving"
				osirisState.reviveStart = os.clock()
				updateOsirisStatusUI()
				showToast("Zum Osiris-Krankenhaus teleportiert — starte Self-Revive", Theme.AccentCyan)
			end
		else
			osirisState.cruiseY = math.max(activeRoot.Position.Y, targetPos.Y) + S.get("OsirisCruiseHeight")
			osirisState.phase = "Climb"
			updateOsirisStatusUI()
			showToast("Auto-Fly zum Osiris-Krankenhaus gestartet", Theme.AccentCyan)
		end
	end

	local function ensureOsirisFlyRig(root, seat, noclipModel)
		if noclipModel then
			for _, p in ipairs(noclipModel:GetDescendants()) do
				if p:IsA("BasePart") then
					if osirisState.noclipSnap[p] == nil then osirisState.noclipSnap[p] = p.CanCollide end
					p.CanCollide = false
				end
			end
		end
		if osirisState.rigRoot == root and osirisState.rigLV and osirisState.rigLV.Parent == root and osirisState.rigAO and osirisState.rigAO.Parent == root then
			return true
		end
		destroyOsirisRig()
		local att = create("Attachment", { Name = "_mh_os_att", Parent = root })
		local lv = att and create("LinearVelocity", {
			Name = "_mh_os_lv", Attachment0 = att,
			VelocityConstraintMode = Enum.VelocityConstraintMode.Vector,
			RelativeTo = Enum.ActuatorRelativeTo.World,
			ForceLimitMode = Enum.ForceLimitMode.Magnitude,
			MaxForce = 1e7, VectorVelocity = Vector3.zero, Parent = root,
		})
		local ao = att and create("AlignOrientation", {
			Name = "_mh_os_ao", Attachment0 = att,
			Mode = Enum.OrientationAlignmentMode.OneAttachment,
			RigidityEnabled = false, MaxTorque = 1e7, Responsiveness = 22,
			CFrame = root.CFrame, Parent = root,
		})
		if not att or not lv or not ao then destroyOsirisRig(); return false end
		osirisState.rigRoot = root; osirisState.rigAtt = att; osirisState.rigLV = lv; osirisState.rigAO = ao
		osirisState.rigSeatOffset = seat and (seat.CFrame.Rotation:Inverse() * root.CFrame.Rotation) or CFrame.identity
		return true
	end

	local function stepOsirisJourney(char, hum, hrp, vModel, vRoot, vSeat)
		local now = os.clock()
		if osirisState.phase == "Idle" then
			if S.get("OsirisAutoRevive") and now >= osirisState.autoCooldownUntil and isCharacterDowned(char, hum) then
				osirisState.autoCooldownUntil = now + 6
				startOsirisJourney(false)
			end
			return false
		end

		local targetPos = osirisState.targetPos
		if not targetPos or not char or not hrp then
			cancelOsirisJourney(nil)
			return false
		end

		if osirisState.phase == "Reviving" then
			if not isCharacterDowned(char, hum) and hum and hum.Health > S.get("OsirisDownedHP") then
				osirisState.phase = "Idle"
				osirisState.autoCooldownUntil = now + 4
				updateOsirisStatusUI()
				showToast("Self-Revive erfolgreich!", Theme.Green)
				if S.get("OsirisReturnAfterRevive") and osirisState.originCF then
					local retCF = osirisState.originCF + Vector3.new(0, 3, 0)
					if vModel and vRoot and not vRoot.Anchored then
						pcall(function() vModel:PivotTo(retCF) end)
					else
						pcall(function() hrp.CFrame = retCF end)
					end
					showToast("Zurück zur Ausgangsposition", Theme.AccentCyan)
				end
				return false
			end
			if (now - osirisState.reviveStart) > 9.0 then
				cancelOsirisJourney("Revive-Timeout — ggf. Prompt manuell drücken")
				return false
			end
			if (now - osirisState.lastReviveTry) >= 0.55 then
				osirisState.lastReviveTry = now
				tryOsirisSelfRevive(hrp)
			end
			return false
		end

		-- Active Auto-Fly phases: Climb -> Cruise -> Land
		local useVehicle = (vModel ~= nil and vRoot ~= nil and not vRoot.Anchored)
		local flyRoot = useVehicle and vRoot or hrp
		local noclipTarget = useVehicle and vModel or char
		if not flyRoot or flyRoot.Anchored then
			cancelOsirisJourney("Auto-Fly abgebrochen (Root anchored)")
			return false
		end
		if not ensureOsirisFlyRig(flyRoot, useVehicle and vSeat or nil, noclipTarget) then
			cancelOsirisJourney("Auto-Fly Rig Fehler")
			return false
		end

		local spd = S.get("OsirisFlySpeed")
		local curPos = flyRoot.Position
		local destPos = targetPos + Vector3.new(0, 3.2, 0)

		if osirisState.phase == "Climb" then
			local dy = osirisState.cruiseY - curPos.Y
			if dy <= 4 then
				osirisState.phase = "Cruise"
				updateOsirisStatusUI()
			else
				osirisState.rigLV.VectorVelocity = Vector3.new(0, math.min(spd, math.max(25, dy * 3)), 0)
			end
		elseif osirisState.phase == "Cruise" then
			local horiz = Vector3.new(destPos.X - curPos.X, 0, destPos.Z - curPos.Z)
			local dist = horiz.Magnitude
			if dist <= 10 then
				osirisState.phase = "Land"
				updateOsirisStatusUI()
			else
				local dir = horiz.Unit
				local moveSpd = math.min(spd, math.max(20, dist * 2.5))
				local yCorr = math.clamp((osirisState.cruiseY - curPos.Y) * 2.5, -40, 40)
				osirisState.rigLV.VectorVelocity = Vector3.new(dir.X * moveSpd, yCorr, dir.Z * moveSpd)
				local yaw = math.atan2(-dir.X, -dir.Z)
				osirisState.rigAO.CFrame = CFrame.Angles(0, yaw, 0) * osirisState.rigSeatOffset
			end
		elseif osirisState.phase == "Land" then
			local delta = destPos - curPos
			local dist = delta.Magnitude
			if dist <= 6 then
				pcall(function()
					flyRoot.AssemblyLinearVelocity = Vector3.zero
					flyRoot.AssemblyAngularVelocity = Vector3.zero
				end)
				destroyOsirisRig()
				osirisState.phase = "Reviving"
				osirisState.reviveStart = now
				osirisState.lastReviveTry = 0
				updateOsirisStatusUI()
				showToast("Am Osiris-Krankenhaus gelandet — starte Self-Revive", Theme.Green)
			else
				local landSpd = math.min(spd * 0.75, math.max(12, dist * 2.2))
				osirisState.rigLV.VectorVelocity = delta.Unit * landSpd
			end
		end
		return true
	end

	addActionButton(berlinOsirisCat, "Jetzt zum Osiris-Krankenhaus (TP / Fly + Revive)", Theme.AccentSoft, function()
		startOsirisJourney(true)
	end)
	addActionButton(berlinOsirisCat, "Hier als Osiris-Revive-Punkt speichern", Theme.BgCardAlt, function()
		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp then showToast("Kein Character gefunden", Theme.Amber); return end
		local p = hrp.Position
		GAME_CONFIG.BerlinResponse.OsirisRevivePos = { x = p.X, y = p.Y, z = p.Z }
		osirisState.targetPos = p
		osirisState.targetLabel = "Saved"
		updateOsirisStatusUI()
		showToast(string.format("Osiris-Punkt gespeichert (%.0f, %.0f, %.0f)", p.X, p.Y, p.Z), Theme.Green)
	end)
	addActionButton(berlinOsirisCat, "Osiris-Krankenhaus auf Map suchen", Theme.BgCardAlt, function()
		local pos = findOsirisTarget(true)
		if pos then
			showToast(string.format("Osiris gefunden: %s (%.0f, %.0f, %.0f)", osirisState.targetLabel, pos.X, pos.Y, pos.Z), Theme.Green)
		else
			showToast("Kein Osiris-Objekt gefunden — bitte dort 1x speichern", Theme.Amber)
		end
	end)

	local carRig = { root = nil, seat = nil, att = nil, lv = nil, ao = nil, seatOffset = CFrame.identity, curVel = Vector3.zero, curYaw = 0, hasYaw = false }
	local function destroyCarRig()
		if carRig.lv then pcall(function() carRig.lv:Destroy() end); carRig.lv = nil end
		if carRig.ao then pcall(function() carRig.ao:Destroy() end); carRig.ao = nil end
		if carRig.att then pcall(function() carRig.att:Destroy() end); carRig.att = nil end
		carRig.root = nil; carRig.seat = nil; carRig.curVel = Vector3.zero; carRig.hasYaw = false
	end
	maid:add(destroyCarRig)

	local function ensureCarRig(root, seat)
		if carRig.root == root and carRig.seat == seat and carRig.att and carRig.att.Parent == root and carRig.lv and carRig.lv.Parent == root and carRig.ao and carRig.ao.Parent == root then
			return true
		end
		destroyCarRig()
		local att = create("Attachment", { Name = "_mh_att_" .. randId(4), Parent = root })
		if not att then return false end
		local lv = create("LinearVelocity", { Name = "_mh_lv_" .. randId(4), Attachment0 = att, VelocityConstraintMode = Enum.VelocityConstraintMode.Vector, RelativeTo = Enum.ActuatorRelativeTo.World, ForceLimitMode = Enum.ForceLimitMode.Magnitude, MaxForce = 1e7, VectorVelocity = root.AssemblyLinearVelocity, Parent = root })
		local ao = create("AlignOrientation", { Name = "_mh_ao_" .. randId(4), Attachment0 = att, Mode = Enum.OrientationAlignmentMode.OneAttachment, RigidityEnabled = false, MaxTorque = 1e7, Responsiveness = 22, CFrame = root.CFrame, Parent = root })
		if not lv or not ao then destroyCarRig(); return false end
		carRig.root = root; carRig.seat = seat; carRig.att = att; carRig.lv = lv; carRig.ao = ao
		carRig.seatOffset = seat.CFrame.Rotation:Inverse() * root.CFrame.Rotation
		carRig.curVel = root.AssemblyLinearVelocity
		local look = seat.CFrame.LookVector
		carRig.curYaw = math.atan2(-look.X, -look.Z)
		carRig.hasYaw = true
		return true
	end
	S.on("CarFlyEnabled", function(on) if not on then destroyCarRig() end end)
	S.on("CarFlyMode", function() destroyCarRig() end)

	local carNoclipSnap = {}
	local function restoreCarNoclip()
		for part, orig in pairs(carNoclipSnap) do
			if part and part.Parent then pcall(function() part.CanCollide = orig end) end
		end
		table.clear(carNoclipSnap)
	end
	maid:add(restoreCarNoclip)
	S.on("CarNoclip", function(on) if not on then restoreCarNoclip() end end)

	local function flipVehicleUpright()
		local _, root, seat = getVehicle()
		if not root or root.Anchored then return end
		local ref = seat or root
		local fwd = Vector3.new(ref.CFrame.LookVector.X, 0, ref.CFrame.LookVector.Z)
		fwd = fwd.Magnitude > 1e-4 and fwd.Unit or Vector3.new(0, 0, -1)
		local offset = seat and (seat.CFrame.Rotation:Inverse() * root.CFrame.Rotation) or CFrame.identity
		local yaw = math.atan2(-fwd.X, -fwd.Z)
		pcall(function()
			root.AssemblyAngularVelocity = Vector3.zero
			root.CFrame = CFrame.new(root.Position + Vector3.new(0, 1.4, 0)) * CFrame.Angles(0, yaw, 0) * offset
		end)
	end

	do
		local getCar = createGetCarModule(lp, showToast)
		maid:add(RunService.Heartbeat:Connect(function()
			local vM, _, vS = getVehicle()
			if vM and vS then getCar.trackSeated(vM, vS) end
		end))
		addActionButton(vehActCat, "TP to My Car (Auto-Sit)", Theme.AccentSoft, getCar.tpToMyCar)
		addActionButton(vehActCat, "Bring My Car to Me", Theme.AccentSoft, getCar.bringCarToMe)
		addActionButton(vehActCat, "TP to Nearest Free Car", Theme.BgCardAlt, getCar.tpToNearest)
	end
	addActionButton(vehActCat, "Instant Vehicle Repair (MechanicService)", Theme.AccentSoft, function()
		berlinRem.instantRepair(true)
	end)
	addActionButton(vehActCat, "Full Refuel Anywhere (VehicleService)", Theme.BgCardAlt, function()
		berlinRem.refuelAnywhere(true)
	end)
	addActionButton(vehActCat, "Toggle Vehicle Lock (VehicleService)", Theme.BgCardAlt, function()
		berlinRem.toggleVehicleLock(true)
	end)
	addActionButton(vehActCat, "Forward Boost Impulse", Theme.BgCardAlt, function()
		local _, root, seat = getVehicle()
		if not root or root.Anchored then showToast("Kein Fahrzeug aktiv", Theme.Amber); return end
		local dir = (seat or root).CFrame.LookVector
		pcall(function() root.AssemblyLinearVelocity = root.AssemblyLinearVelocity + dir * S.get("CarBoostForce") end)
	end)
	addActionButton(vehActCat, "Instant Handbrake (Stop)", Theme.BgCardAlt, function()
		local _, root = getVehicle()
		if not root or root.Anchored then return end
		pcall(function() root.AssemblyLinearVelocity = Vector3.zero; root.AssemblyAngularVelocity = Vector3.zero end)
	end)
	addActionButton(vehActCat, "Fahrzeug gerade ausrichten (Anti-Flip)", Theme.BgCardAlt, flipVehicleUpright)

	-- Player Helpers
	local origWalkSpeed, origJumpPower = nil, nil
	local playerNoclipSnap = {}
	local function restorePlayerNoclip()
		for part, orig in pairs(playerNoclipSnap) do
			if part and part.Parent then pcall(function() part.CanCollide = orig end) end
		end
		table.clear(playerNoclipSnap)
	end
	maid:add(restorePlayerNoclip)
	S.on("PlayerNoclip", function(on) if not on then restorePlayerNoclip() end end)

	local pFly = { root = nil, att = nil, lv = nil, ao = nil, curVel = Vector3.zero }
	local function destroyPlayerFly()
		if pFly.lv then pcall(function() pFly.lv:Destroy() end); pFly.lv = nil end
		if pFly.ao then pcall(function() pFly.ao:Destroy() end); pFly.ao = nil end
		if pFly.att then pcall(function() pFly.att:Destroy() end); pFly.att = nil end
		pFly.root = nil; pFly.curVel = Vector3.zero
	end
	maid:add(destroyPlayerFly)
	S.on("PlayerFlyEnabled", function(on) if not on then destroyPlayerFly() end end)

	maid:add(UserInputService.JumpRequest:Connect(function()
		if not S.get("InfiniteJump") then return end
		local char = lp.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 and not hum.SeatPart then
			pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
		end
	end))

	maid:add(lp.Idled:Connect(function()
		if not S.get("AntiAFK") then return end
		if VirtualUser then
			pcall(function() VirtualUser:CaptureController(); VirtualUser:ClickButton2(Vector2.zero) end)
		end
	end))

	local lowGfxSnap = {}
	local function applyLowGFX(on)
		if on then
			if Lighting then
				if lowGfxSnap._shadows == nil then lowGfxSnap._shadows = Lighting.GlobalShadows end
				pcall(function() Lighting.GlobalShadows = false end)
			end
			for _, inst in ipairs(workspace:GetDescendants()) do
				if inst:IsA("ParticleEmitter") or inst:IsA("Trail") or inst:IsA("Smoke") or inst:IsA("Fire") or inst:IsA("Sparkles") then
					if lowGfxSnap[inst] == nil then lowGfxSnap[inst] = inst.Enabled end
					pcall(function() inst.Enabled = false end)
				end
			end
		else
			if Lighting and lowGfxSnap._shadows ~= nil then pcall(function() Lighting.GlobalShadows = lowGfxSnap._shadows end) end
			for inst, orig in pairs(lowGfxSnap) do
				if typeof(inst) == "Instance" and inst.Parent then pcall(function() inst.Enabled = orig end) end
			end
			table.clear(lowGfxSnap)
		end
	end
	maid:add(function() applyLowGFX(false) end)
	S.on("LowGFX", applyLowGFX)

	-- Visuals Helpers (FOV, Fullbright, Freecam, Skins)
	local origCamFOV = nil
	local function restoreCamFOV()
		local cam = workspace.CurrentCamera
		if cam and origCamFOV then pcall(function() cam.FieldOfView = origCamFOV end) end
		origCamFOV = nil
	end
	maid:add(restoreCamFOV)
	S.on("CameraFOVEnabled", function(on) if not on then restoreCamFOV() end end)

	local origLighting = nil
	local function applyFullbright(on)
		if not Lighting then return end
		if on then
			if not origLighting then
				origLighting = { Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime, FogEnd = Lighting.FogEnd, GlobalShadows = Lighting.GlobalShadows, Ambient = Lighting.Ambient }
			end
			pcall(function()
				Lighting.Brightness = 2; Lighting.ClockTime = 14; Lighting.FogEnd = 1e5
				Lighting.GlobalShadows = false; Lighting.Ambient = Color3.fromRGB(165, 165, 165)
			end)
		elseif origLighting then
			pcall(function()
				Lighting.Brightness = origLighting.Brightness; Lighting.ClockTime = origLighting.ClockTime
				Lighting.FogEnd = origLighting.FogEnd; Lighting.GlobalShadows = origLighting.GlobalShadows
				Lighting.Ambient = origLighting.Ambient
			end)
			origLighting = nil
		end
	end
	maid:add(function() applyFullbright(false) end)
	S.on("Fullbright", applyFullbright)

	local freecamActive, freecamCF, origCamType = false, CFrame.identity, nil
	local function setFreecam(on)
		local cam = workspace.CurrentCamera
		if not cam then return end
		if on and not freecamActive then
			freecamActive = true; origCamType = cam.CameraType; freecamCF = cam.CFrame
			pcall(function() cam.CameraType = Enum.CameraType.Scriptable end)
		elseif not on and freecamActive then
			freecamActive = false
			pcall(function() cam.CameraType = origCamType or Enum.CameraType.Custom end)
		end
	end
	maid:add(function() setFreecam(false) end)
	S.on("FreecamEnabled", setFreecam)

	local skinSnapshot = {}
	local function applyWeaponSkins()
		local char = lp.Character
		if not char then return end
		local preset = SKIN_PRESETS[S.get("SkinIndex")] or SKIN_PRESETS[1]
		local active = S.get("SkinEnabled") and (preset.color ~= nil)
		for _, tool in ipairs(char:GetChildren()) do
			if tool:IsA("Tool") then
				for _, part in ipairs(tool:GetDescendants()) do
					if part:IsA("BasePart") then
						if not skinSnapshot[part] then skinSnapshot[part] = { Color = part.Color, Material = part.Material } end
						if active then
							part.Color = preset.color
							if preset.material then part.Material = preset.material end
						else
							local snap = skinSnapshot[part]
							if snap then part.Color = snap.Color; part.Material = snap.Material end
						end
					end
				end
				local hl = tool:FindFirstChild("_mh_skin_hl")
				if active and S.get("SkinHighlight") then
					if not hl then
						create("Highlight", { Name = "_mh_skin_hl", FillTransparency = 0.72, OutlineTransparency = 0.15, FillColor = preset.color, OutlineColor = Theme.TextMain, Parent = tool })
					else
						hl.FillColor = preset.color
					end
				elseif hl then
					hl:Destroy()
				end
			end
		end
	end
	maid:add(function()
		for part, snap in pairs(skinSnapshot) do
			if part and part.Parent then pcall(function() part.Color = snap.Color; part.Material = snap.Material end) end
		end
		table.clear(skinSnapshot)
	end)
	S.on("SkinEnabled", applyWeaponSkins)
	S.on("SkinIndex", applyWeaponSkins)
	S.on("SkinHighlight", applyWeaponSkins)

	-- ========================================================================
	-- 15C. PLAYER FLING, CAR FLING & MAP LOCATIONS SCANNER
	-- ========================================================================
	local selectedFlingTarget = nil
	local flingState = {
		active = false,
		mode = "None", -- "Player" | "Car"
		target = nil,
		endTime = 0,
		originCF = nil,
		originStartTargetPos = nil,
	}

	local function updateTargetLabels()
		local nameTxt = "None"
		if selectedFlingTarget and selectedFlingTarget.Parent == Players then
			local teamTag = selectedFlingTarget.Team and (" [" .. selectedFlingTarget.Team.Name .. "]") or ""
			nameTxt = selectedFlingTarget.DisplayName .. teamTag
		else
			selectedFlingTarget = nil
		end
		plrFlingTargetLbl.Text = "Selected Target: " .. nameTxt
		carFlingTargetLbl.Text = "Selected Target: " .. nameTxt
	end

	local function rebuildPlayerTargetList()
		for _, child in ipairs(targetListBox:GetChildren()) do
			if child:IsA("GuiObject") then child:Destroy() end
		end
		local count = 0
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= lp then
				count = count + 1
				local teamTag = plr.Team and (" [" .. plr.Team.Name .. "]") or ""
				local isSel = (selectedFlingTarget == plr)
				local b = create("TextButton", {
					Size = UDim2.new(1, 0, 0, 34),
					BackgroundColor3 = isSel and Theme.AccentSoft or Theme.BgCard,
					Text = "  " .. plr.DisplayName .. teamTag,
					TextColor3 = isSel and Theme.TextMain or Theme.TextMuted,
					Font = Enum.Font.GothamBold,
					TextSize = 11,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 146,
					Parent = targetListBox,
				})
				create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = b })
				create("UIStroke", { Color = isSel and Theme.Accent or Theme.Border, Thickness = 1, Transparency = 0.45, Parent = b })
				b.MouseButton1Click:Connect(function()
					selectedFlingTarget = plr
					updateTargetLabels()
					rebuildPlayerTargetList()
				end)
			end
		end
		if count == 0 then
			local empty = create("TextLabel", {
				Size = UDim2.new(1, 0, 0, 30),
				BackgroundColor3 = Theme.BgCard,
				Text = "Keine anderen Spieler auf dem Server",
				TextColor3 = Theme.TextMuted,
				Font = Enum.Font.Gotham,
				TextSize = 11,
				ZIndex = 146,
				Parent = targetListBox,
			})
			create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = empty })
		end
		updateTargetLabels()
	end

	rebuildPlayerTargetList()
	maid:add(Players.PlayerAdded:Connect(function() task.defer(rebuildPlayerTargetList) end))
	maid:add(Players.PlayerRemoving:Connect(function(plr)
		if selectedFlingTarget == plr then selectedFlingTarget = nil end
		task.defer(rebuildPlayerTargetList)
	end))

	local function stopFling(restoreOrigin, toastMsg)
		if not flingState.active then return end
		local mode = flingState.mode
		local orig = flingState.originCF
		flingState.active = false
		flingState.mode = "None"
		flingState.target = nil

		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local vModel, vRoot = getVehicle()

		if mode == "Car" and vModel and vRoot and not vRoot.Anchored then
			pcall(function()
				vRoot.AssemblyLinearVelocity = Vector3.zero
				vRoot.AssemblyAngularVelocity = Vector3.zero
				if restoreOrigin and orig then
					local look = Vector3.new(orig.LookVector.X, 0, orig.LookVector.Z)
					look = look.Magnitude > 1e-4 and look.Unit or Vector3.new(0, 0, -1)
					vModel:PivotTo(CFrame.lookAt(orig.Position + Vector3.new(0, 2.2, 0), orig.Position + Vector3.new(0, 2.2, 0) + look))
				end
			end)
		elseif hrp and not hrp.Anchored then
			pcall(function()
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
				if restoreOrigin and orig then
					hrp.CFrame = orig + Vector3.new(0, 2.2, 0)
				end
			end)
		end
		if toastMsg then showToast(toastMsg, Theme.AccentCyan) end
	end
	maid:add(function() stopFling(true, nil) end)

	local function resolveNearestPlayer(myPos)
		local best, bestDist = nil, math.huge
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= lp then
				local r = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
				if r then
					local d = (r.Position - myPos).Magnitude
					if d < bestDist then bestDist = d; best = plr end
				end
			end
		end
		return best
	end

	local function startFling(mode)
		if flingState.active then
			stopFling(true, "Fling abgebrochen & Position wiederhergestellt")
			return
		end
		local char = lp.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp then showToast("Kein Character gefunden", Theme.Amber); return end

		local targetPlr = (selectedFlingTarget and selectedFlingTarget.Parent == Players) and selectedFlingTarget or resolveNearestPlayer(hrp.Position)
		if not targetPlr or not targetPlr.Character or not targetPlr.Character:FindFirstChild("HumanoidRootPart") then
			showToast("Kein gültiges Ziel gefunden", Theme.Amber)
			return
		end

		if mode == "Car" then
			local vModel, vRoot = getVehicle()
			if not vModel or not vRoot or vRoot.Anchored then
				showToast("Setz dich zuerst in ein Fahrzeug für Car Fling", Theme.Amber)
				return
			end
			flingState.originCF = vRoot.CFrame
			flingState.endTime = os.clock() + S.get("CarFlingDuration")
		else
			flingState.originCF = hrp.CFrame
			flingState.endTime = os.clock() + S.get("PlayerFlingDuration")
		end

		flingState.active = true
		flingState.mode = mode
		flingState.target = targetPlr
		flingState.originStartTargetPos = targetPlr.Character.HumanoidRootPart.Position
		showToast(mode .. " Fling gestartet: " .. targetPlr.DisplayName, Theme.Accent)
	end

	local function stepFling(char, hum, hrp, vModel, vRoot)
		if not flingState.active then return false end
		local now = os.clock()
		local tPlr = flingState.target
		local tChar = tPlr and tPlr.Character
		local tHrp = tChar and tChar:FindFirstChild("HumanoidRootPart")
		local tHum = tChar and tChar:FindFirstChildOfClass("Humanoid")

		if now >= flingState.endTime or not tHrp or not tHum or tHum.Health <= 0 then
			stopFling(true, "Fling beendet — zurück zur Ausgangsposition")
			return false
		end

		-- Stop early once target has clearly been launched
		if flingState.originStartTargetPos and (tHrp.Position - flingState.originStartTargetPos).Magnitude > 85 then
			stopFling(true, "Ziel geflingt — zurück zur Ausgangsposition")
			return false
		end

		local tVel = tHrp.AssemblyLinearVelocity
		if tVel.Magnitude > 120 then tVel = tVel.Unit * 120 end
		local aimPos = tHrp.Position + tVel * 0.08

		if flingState.mode == "Car" then
			if not vModel or not vRoot or vRoot.Anchored then
				stopFling(true, "Car Fling abgebrochen (kein Fahrzeug)")
				return false
			end
			local pwr = S.get("CarFlingPower")
			local jitter = Vector3.new(math.random(-2, 2), math.random(-1, 1), math.random(-2, 2))
			pcall(function()
				vModel:PivotTo(CFrame.new(aimPos + jitter * 0.5))
				vRoot.AssemblyLinearVelocity = Vector3.new(pwr * 0.04, pwr * 0.03, pwr * 0.04)
				vRoot.AssemblyAngularVelocity = Vector3.new(pwr, pwr, pwr)
			end)
			return true
		else
			if not hrp or hrp.Anchored then
				stopFling(true, nil)
				return false
			end
			local pwr = S.get("PlayerFlingPower")
			local offset = Vector3.new(math.random(-15, 15) * 0.1, math.random(-5, 10) * 0.1, math.random(-15, 15) * 0.1)
			pcall(function()
				hrp.CFrame = CFrame.new(aimPos + offset)
				hrp.AssemblyLinearVelocity = Vector3.new(0, 60, 0)
				hrp.AssemblyAngularVelocity = Vector3.new(pwr, pwr, pwr)
			end)
			return true
		end
	end

	-- Bind Fling Buttons
	addActionButton(plrFlingTargetCat, "Fling Selected Player (Start / Stop)", Theme.AccentSoft, function() startFling("Player") end)
	addActionButton(plrFlingPickerCat, "Refresh Player List", Theme.BgCardAlt, rebuildPlayerTargetList)
	addActionButton(carFlingTargetCat, "Car Fling Selected Player (Start / Stop)", Theme.AccentSoft, function() startFling("Car") end)
	addActionButton(carFlingTargetCat, "Use Nearest Player as Target", Theme.BgCardAlt, function()
		local hrp = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		selectedFlingTarget = resolveNearestPlayer(hrp.Position)
		rebuildPlayerTargetList()
		if selectedFlingTarget then showToast("Target: " .. selectedFlingTarget.DisplayName, Theme.AccentCyan) end
	end)

	-- Map Locations Scanner (Berlin Response — zero invented coordinates)
	local MAP_LOCATION_KEYWORDS = {
		{ label = "Osiris-Krankenhaus", kw = { "osiris", "krankenhaus", "hospital" } },
		{ label = "Karat-Schmuck",      kw = { "karat", "schmuck", "juwel", "jewel" } },
		{ label = "ATOM-Tankstelle",    kw = { "atom", "tankstelle", "gas" } },
		{ label = "Autohaus",           kw = { "autohaus", "dealer", "carshop" } },
		{ label = "Feuerwehr",          kw = { "feuerwehr", "fire" } },
		{ label = "Polizeistation",     kw = { "polizei", "police" } },
	}

	local function scanMapLocations()
		for _, child in ipairs(mapLocList:GetChildren()) do
			if child:IsA("GuiObject") then child:Destroy() end
		end
		local hrp = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
		local foundAny = false
		for _, spec in ipairs(MAP_LOCATION_KEYWORDS) do
			local hitPos, hitName = nil, nil
			for _, inst in ipairs(workspace:GetDescendants()) do
				if (inst:IsA("Model") or inst:IsA("BasePart")) and matchesAnyKeyword(inst.Name, spec.kw) then
					if inst:IsA("BasePart") then
						hitPos = inst.Position; hitName = inst.Name; break
					else
						local ok, piv = pcall(function() return inst:GetPivot() end)
						if ok and piv then hitPos = piv.Position; hitName = inst.Name; break end
					end
				end
			end
			if hitPos then
				foundAny = true
				local distTxt = hrp and string.format(" (%.0fm)", (hitPos - hrp.Position).Magnitude) or ""
				addActionButton(mapLocList, "TP → " .. spec.label .. distTxt .. " [" .. hitName .. "]", Theme.BgCard, function()
					if teleportToOsiris(hitPos) then
						showToast("Teleportiert zu " .. spec.label, Theme.Green)
					end
				end)
			end
		end
		if not foundAny then
			local none = create("TextLabel", {
				Size = UDim2.new(1, 0, 0, 34),
				BackgroundColor3 = Theme.BgCard,
				Text = "Keine bekannten Orts-Modelle direkt benannt — speichere eigene Waypoints.",
				TextColor3 = Theme.TextMuted,
				Font = Enum.Font.Gotham,
				TextSize = 11,
				TextWrapped = true,
				ZIndex = 146,
				Parent = mapLocList,
			})
			create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = none })
		end
		showToast(foundAny and "Map-Orte gescannt" or "Keine direkten Ortsnamen gefunden", foundAny and Theme.Green or Theme.Amber)
	end
	addActionButton(mapLocCat, "Map-Orte in Workspace scannen", Theme.AccentSoft, scanMapLocations)

	-- Auto-discover Osiris-Krankenhaus revive prompt/location once on boot
	task.delay(1.5, function()
		if running then pcall(function() findOsirisTarget(false) end) end
	end)

	-- Character Lifecycle Binding (Skins + Return-to-Death-Spot)
	local function bindCharacter(char)
		if not char then return end
		applyWeaponSkins()
		maid:add(char.ChildAdded:Connect(function(child)
			if child:IsA("Tool") then task.defer(applyWeaponSkins) end
		end))
		maid:add(char.ChildRemoved:Connect(function(child)
			if child:IsA("Tool") then
				local hl = child:FindFirstChild("_mh_skin_hl")
				if hl then pcall(function() hl:Destroy() end) end
			end
		end))

		local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 5)
		if hum then
			maid:add(hum.Died:Connect(function()
				if S.get("ReturnToDeathSpot") and lastSafeCF then
					pendingDeathReturn = true
				end
			end))
		end

		if pendingDeathReturn and S.get("ReturnToDeathSpot") and lastSafeCF then
			pendingDeathReturn = false
			local targetCF = lastSafeCF
			task.spawn(function()
				local hrp = char:WaitForChild("HumanoidRootPart", 6)
				task.wait(S.get("RespawnReturnDelay"))
				if hrp and hrp.Parent and S.get("ReturnToDeathSpot") then
					pcall(function() hrp.CFrame = targetCF + Vector3.new(0, 2.5, 0) end)
					showToast("Zurück zur letzten Position teleportiert", Theme.AccentCyan)
				end
			end)
		end
	end
	if lp.Character then bindCharacter(lp.Character) end
	maid:add(lp.CharacterAdded:Connect(bindCharacter))

	-- ========================================================================
	-- 16. MAIN PHYSICS & SURVIVAL LOOP (HEARTBEAT)
	-- ========================================================================
	local lastFlipTime = 0
	maid:add(RunService.Heartbeat:Connect(function(dt)
		pcall(function()
			local dtSafe = math.clamp(dt or 0.016, 1 / 240, 0.05)
			local cam = workspace.CurrentCamera
			local char = lp.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local hrp = char and char:FindFirstChild("HumanoidRootPart")

			-- Track safe position & Berlin Response Survival (now also triggers automatically when DOWNED!)
			if S.get("AutoRespawnEnabled") or S.get("OsirisAutoRevive") or S.get("AutoHealEnabled") then
				berlinRem.pollServerDowned()
			end
			if hum and hrp then
				local maxHp = math.max(hum.MaxHealth, 1)
				local hpPct = (hum.Health / maxHp) * 100
				local downed = isCharacterDowned(char, hum)
				if hum.Health > 0 and not downed and hrp.Position.Y > -200 then
					lastSafeCF = hrp.CFrame
				end
				if hum.Health <= 0 or downed then
					if S.get("ReturnToDeathSpot") and lastSafeCF then
						pendingDeathReturn = true
					end
					if S.get("AutoRespawnEnabled") then tryRespawnAction() end
					if S.get("AutoHealEnabled") and not S.get("AutoRespawnEnabled") then
						tryHealAction(char, hum, hrp)
					end
				else
					if S.get("AutoResetLowHP") and hpPct <= S.get("AutoResetThreshold") then
						triggerManualReset()
					elseif S.get("AutoHealEnabled") and hpPct <= S.get("AutoHealThreshold") then
						tryHealAction(char, hum, hrp)
					end
				end
			elseif S.get("AutoRespawnEnabled") then
				tryRespawnAction()
			end

			-- WalkSpeed / JumpPower
			if hum and hum.Health > 0 then
				if S.get("WalkSpeedEnabled") then
					if not origWalkSpeed then origWalkSpeed = hum.WalkSpeed end
					hum.WalkSpeed = S.get("WalkSpeed")
				elseif origWalkSpeed then
					hum.WalkSpeed = origWalkSpeed; origWalkSpeed = nil
				end
				if S.get("JumpPowerEnabled") then
					if not origJumpPower then origJumpPower = hum.JumpPower end
					hum.UseJumpPower = true; hum.JumpPower = S.get("JumpPower")
				elseif origJumpPower then
					hum.JumpPower = origJumpPower; origJumpPower = nil
				end
			end

			-- Vehicle Noclip & Auto-Flip
			local vModel, vRoot, vSeat = getVehicle()

			-- Osiris-Krankenhaus Autopilot / Auto-Revive & Active Fling (take priority while active)
			local flingBusy = stepFling(char, hum, hrp, vModel, vRoot)
			local osirisFlying = (not flingBusy) and stepOsirisJourney(char, hum, hrp, vModel, vRoot, vSeat) or flingBusy

			-- Passive Touch Fling (on foot) & Car Ram Fling (while driving)
			if not osirisFlying then
				if S.get("TouchFlingEnabled") and hrp and hum and not hum.SeatPart and hrp.AssemblyLinearVelocity.Magnitude > 2 then
					local pwr = S.get("TouchFlingPower")
					local savedVel = hrp.AssemblyLinearVelocity
					pcall(function()
						hrp.AssemblyAngularVelocity = Vector3.new(pwr * 0.25, pwr, pwr * 0.25)
						hrp.AssemblyLinearVelocity = savedVel
					end)
				end
				if S.get("CarRamFlingEnabled") and vRoot and not vRoot.Anchored and vRoot.AssemblyLinearVelocity.Magnitude > 12 then
					local pwr = S.get("CarFlingPower")
					pcall(function()
						vRoot.AssemblyAngularVelocity = Vector3.new(vRoot.AssemblyAngularVelocity.X, pwr * 0.35, vRoot.AssemblyAngularVelocity.Z)
					end)
				end
			end

			if not osirisFlying then
				if S.get("CarNoclip") and vModel then
					for _, p in ipairs(vModel:GetDescendants()) do
						if p:IsA("BasePart") then
							if carNoclipSnap[p] == nil then carNoclipSnap[p] = p.CanCollide end
							p.CanCollide = false
						end
					end
				elseif next(carNoclipSnap) ~= nil then
					restoreCarNoclip()
				end
			end

			if not osirisFlying and S.get("CarAutoFlip") and vRoot and not vRoot.Anchored and not S.get("CarFlyEnabled") then
				if vRoot.CFrame.UpVector.Y < 0.25 and (os.clock() - lastFlipTime) > 1.2 then
					lastFlipTime = os.clock(); flipVehicleUpright()
				end
			end

			-- Dual-Mode Car Fly
			if not osirisFlying and S.get("CarFlyEnabled") and cam and vRoot and vSeat and not vRoot.Anchored then
				local moveDir, fwdIn, rightIn, manualUp, boosting, fwdFlat = readFlightInput(hum)
				local speed = S.get("CarFlySpeed") * (boosting and S.get("CarFlyBoostMult") or 1)
				local vertVel = 0
				if manualUp ~= 0 then
					vertVel = manualUp * speed * 0.85
				elseif math.abs(fwdIn) > 0.05 then
					vertVel = math.clamp(cam.CFrame.LookVector.Y * S.get("CarFlyPitchGain"), -1, 1) * speed * math.clamp(fwdIn, -1, 1)
				end
				local targetVel = Vector3.new(moveDir.X * speed, vertVel, moveDir.Z * speed)
				local isMoving = (moveDir.Magnitude > 0.05) or (manualUp ~= 0)
				local stopRate = 1.5 + (1 - S.get("CarFlyHoverGlide")) * 30
				local alpha = 1 - math.exp(-(isMoving and 9.5 or stopRate) * dtSafe)

				if S.get("CarFlyMode") == 1 then
					if ensureCarRig(vRoot, vSeat) then
						carRig.curVel = carRig.curVel:Lerp(targetVel, alpha)
						if not isMoving and carRig.curVel.Magnitude < 0.25 then carRig.curVel = Vector3.zero end
						carRig.lv.VectorVelocity = carRig.curVel
						local camYaw = math.atan2(-fwdFlat.X, -fwdFlat.Z)
						if isMoving then
							local diff = (camYaw - carRig.curYaw + math.pi) % (2 * math.pi) - math.pi
							carRig.curYaw = carRig.curYaw + diff * (1 - math.exp(-8 * dtSafe))
						end
						local pAng, rAng = 0, 0
						if S.get("CarFlyAutoBank") then
							pAng = math.rad(22) * math.clamp(carRig.curVel.Y / math.max(speed, 1), -1, 1)
							rAng = -math.rad(18) * math.clamp(rightIn, -1, 1)
						end
						carRig.ao.CFrame = CFrame.fromOrientation(pAng, carRig.curYaw, rAng) * carRig.seatOffset
					end
				else
					if carRig.root then destroyCarRig() end
					local gravComp = workspace.Gravity * dtSafe
					vRoot.AssemblyLinearVelocity = vRoot.AssemblyLinearVelocity:Lerp(targetVel + Vector3.new(0, gravComp, 0), alpha)
					local ang = vRoot.AssemblyAngularVelocity
					local yawRate = ang.Y * 0.4
					if isMoving then
						local camYaw = math.atan2(-fwdFlat.X, -fwdFlat.Z)
						local _, curYaw, _ = vSeat.CFrame:ToOrientation()
						local diff = (camYaw - curYaw + math.pi) % (2 * math.pi) - math.pi
						yawRate = math.clamp(diff * 3.0, -3.2, 3.2)
					end
					vRoot.AssemblyAngularVelocity = Vector3.new(ang.X * 0.15, yawRate, ang.Z * 0.15)
				end
			elseif carRig.root then
				destroyCarRig()
			end

			-- Player Fly
			if not osirisFlying and S.get("PlayerFlyEnabled") and cam and hrp and hum and not hum.SeatPart and not S.get("FreecamEnabled") then
				if pFly.root ~= hrp or not pFly.lv or pFly.lv.Parent ~= hrp then
					destroyPlayerFly()
					local att = create("Attachment", { Name = "_mh_pf_att", Parent = hrp })
					local lv = att and create("LinearVelocity", { Name = "_mh_pf_lv", Attachment0 = att, VelocityConstraintMode = Enum.VelocityConstraintMode.Vector, RelativeTo = Enum.ActuatorRelativeTo.World, ForceLimitMode = Enum.ForceLimitMode.Magnitude, MaxForce = 1e6, VectorVelocity = Vector3.zero, Parent = hrp })
					local ao = att and create("AlignOrientation", { Name = "_mh_pf_ao", Attachment0 = att, Mode = Enum.OrientationAlignmentMode.OneAttachment, MaxTorque = 1e6, Responsiveness = 25, CFrame = hrp.CFrame, Parent = hrp })
					if att and lv and ao then
						pFly.root = hrp; pFly.att = att; pFly.lv = lv; pFly.ao = ao; pFly.curVel = hrp.AssemblyLinearVelocity
					else
						destroyPlayerFly()
					end
				end
				if pFly.lv and pFly.ao then
					local moveDir, fwdIn, _, manualUp, boosting, fwdFlat = readFlightInput(hum)
					local spd = S.get("PlayerFlySpeed") * (boosting and 1.6 or 1)
					local vVel = (manualUp ~= 0) and (manualUp * spd * 0.85) or (math.abs(fwdIn) > 0.05 and (cam.CFrame.LookVector.Y * spd * fwdIn) or 0)
					pFly.curVel = pFly.curVel:Lerp(Vector3.new(moveDir.X * spd, vVel, moveDir.Z * spd), 1 - math.exp(-10 * dtSafe))
					pFly.lv.VectorVelocity = pFly.curVel
					pFly.ao.CFrame = CFrame.lookAt(Vector3.zero, fwdFlat)
				end
			elseif pFly.root then
				destroyPlayerFly()
			end
		end)
	end))

	maid:add(RunService.Stepped:Connect(function()
		if not S.get("PlayerNoclip") then return end
		local char = lp.Character
		if not char then return end
		for _, p in ipairs(char:GetDescendants()) do
			if p:IsA("BasePart") then
				if playerNoclipSnap[p] == nil then playerNoclipSnap[p] = p.CanCollide end
				p.CanCollide = false
			end
		end
	end))

	-- ========================================================================
	-- 17. POOLED PLAYER & TEAM ESP (VIA TOP-LEVEL MODULE)
	-- ========================================================================
	local updateESP = createESPModule(lp, gui, maid, S)

	-- ========================================================================
	-- 18. RENDER LOOP (HEADER HP PILL, ESP, CAMERA, CROSSHAIR, STATS)
	-- ========================================================================
	local lastCamLook = nil
	local fpsAccum, fpsFrames, currentFPS = 0, 0, 60

	local function countActiveModules()
		local n = 0
		for _, k in ipairs(ACTIVE_MODULE_KEYS) do
			if S.get(k) == true then n = n + 1 end
		end
		return n
	end

	maid:add(RunService.RenderStepped:Connect(function(dt)
		pcall(function()
			local dtSafe = math.clamp(dt or 0.016, 1 / 240, 0.05)
			local cam = workspace.CurrentCamera
			local char = lp.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local hrp = char and char:FindFirstChild("HumanoidRootPart")

			updateESP(cam, hrp, dtSafe)

			fpsAccum = fpsAccum + dtSafe
			fpsFrames = fpsFrames + 1
			if fpsAccum >= 0.35 then
				currentFPS = math.floor(fpsFrames / fpsAccum + 0.5)
				fpsAccum = 0; fpsFrames = 0
				local activeCnt = countActiveModules()
				local hpText = "HP --"
				local hpCol = Theme.TextMuted
				if hum then
					local hp = math.max(0, math.floor(hum.Health + 0.5))
					local pct = hp / math.max(hum.MaxHealth, 1)
					hpText = "HP " .. hp
					hpCol = (pct > 0.6 and Theme.Green) or (pct > 0.3 and Theme.Amber) or Theme.Rose
				end
				statusLbl.Text = string.format("%s • %d aktiv", hpText, activeCnt)
				statusStroke.Color = hpCol
				fabDot.BackgroundColor3 = hpCol
				statsLine.Text = string.format("Uptime %s  •  %d FPS  •  %s", formatDuration(os.clock() - startClock), currentFPS, isMobileLayout and "Mobile" or "Desktop")
			end

			if cam and S.get("CameraFOVEnabled") then
				if not origCamFOV then origCamFOV = cam.FieldOfView end
				cam.FieldOfView = S.get("CameraFOV")
			end

			if cam and freecamActive then
				local _, fwdIn, rightIn, manualUp, boosting = readFlightInput(nil)
				local spd = S.get("FreecamSpeed") * (boosting and 2.0 or 1.0)
				local camRot = cam.CFrame.Rotation
				local moveVec = camRot.LookVector * fwdIn + camRot.RightVector * rightIn + Vector3.new(0, manualUp, 0)
				if moveVec.Magnitude > 1 then moveVec = moveVec.Unit end
				freecamCF = CFrame.new(freecamCF.Position + moveVec * spd * dtSafe) * camRot
				cam.CFrame = freecamCF
			elseif cam and S.get("SteadyCam") then
				local curLook = cam.CFrame.LookVector
				if lastCamLook then
					local ang = lastCamLook:Angle(curLook)
					if ang > 0.0005 and ang < 0.06 then
						local smoothLook = lastCamLook:Lerp(curLook, 1 - math.exp(-18 * dtSafe)).Unit
						cam.CFrame = CFrame.lookAt(cam.CFrame.Position, cam.CFrame.Position + smoothLook)
						curLook = smoothLook
					end
				end
				lastCamLook = curLook
			else
				lastCamLook = nil
			end

			local style = CROSSHAIR_STYLES[S.get("CrosshairIndex")] or "Off"
			local ch = ov.ch
			ch.root.Visible = (style ~= "Off")
			if style ~= "Off" then
				local spd = hrp and hrp.AssemblyLinearVelocity.Magnitude or 0
				local spread = S.get("DynamicSpread") and math.clamp(spd * 0.45, 0, 14) or 0
				local sz = S.get("CrosshairSize")
				local gap = math.floor(sz * 0.45 + spread)
				local len = math.max(6, math.floor(sz * 0.65))
				ch.dot.Visible = (style == "Dot" or style == "Tactical")
				local arms = (style == "Cross" or style == "Tactical")
				ch.top.Visible = arms; ch.bot.Visible = arms; ch.left.Visible = arms; ch.right.Visible = arms
				ch.top.Size = UDim2.fromOffset(2, len); ch.top.Position = UDim2.new(0.5, 0, 0.5, -gap)
				ch.bot.Size = UDim2.fromOffset(2, len); ch.bot.Position = UDim2.new(0.5, 0, 0.5, gap)
				ch.left.Size = UDim2.fromOffset(len, 2); ch.left.Position = UDim2.new(0.5, -gap, 0.5, 0)
				ch.right.Size = UDim2.fromOffset(len, 2); ch.right.Position = UDim2.new(0.5, gap, 0.5, 0)
				local ringSize = math.max(18, math.floor(sz * 1.9 + spread * 1.4))
				ch.ring.Visible = (style == "Circle" or style == "Tactical")
				ch.ring.Size = UDim2.fromOffset(ringSize, ringSize)
			end
		end)
	end))

	selectTab("Berlin")
	showToast("Moluk Hub " .. HUB_VERSION .. " • Berlin Response bereit", Theme.Accent)

	local cleanupKey = "_cf4_" .. randId(6)
	local function cleanup()
		running = false
		if activeSliderStop then pcall(activeSliderStop) end
		if origWalkSpeed or origJumpPower then
			local char = lp.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum then
				if origWalkSpeed then pcall(function() hum.WalkSpeed = origWalkSpeed end) end
				if origJumpPower then pcall(function() hum.JumpPower = origJumpPower end) end
			end
		end
		maid:clean()
	end
	env.MolukMoHubCleanup = cleanup
	env[cleanupKey] = cleanup
end

task.spawn(function()
	local ok, err = pcall(boot)
	if not ok then
		warn("[MolukHub " .. HUB_VERSION .. "] Boot-Fehler:", tostring(err))
	end
end)
