local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local WS = workspace
local LP = Players.LocalPlayer

local CFG = {
	KillAura = false,
	Radius = 32,
	Delay = 0.06,
	HitPlayers = true,
	HitNPCs = true,
	TeamCheck = true,
	UseMultiplier = true,
	Multiplier = 3500,
	MaxMultiplier = 3500,
	UseTool = true,
	UseClick = true,
	UseRemotes = true,
	PayloadHum = true,
	PayloadRoot = false,
	PayloadModel = false,
	ToggleKey = Enum.KeyCode.K,
}

local ATTACK_KEYS = {
	"attack", "hit", "damage", "combat", "slash", "swing", "strike",
	"melee", "dmg", "hurt", "punch", "basic", "weapon", "enemy", "boss",
}

local WEAPON_KEYS = {
	"sword", "blade", "katana", "weapon", "axe", "spear", "dagger",
	"scythe", "staff", "claw", "hammer", "wand", "bow", "gun",
}

local Remotes = {}
local Cache = {}
local CacheTime = 0
local LastHit = 0
local Hooked = false

local function log(msg)
	pcall(function()
		print("[DB] " .. tostring(msg))
	end)
end

local function nameMatch(name)
	if type(name) ~= "string" then
		return false
	end
	local n = string.lower(name)
	for _, k in ipairs(ATTACK_KEYS) do
		if string.find(n, k, 1, true) then
			return true
		end
	end
	return false
end

local function scanRemotes()
	local found = {}
	pcall(function()
		for _, obj in ipairs(RS:GetDescendants()) do
			if obj:IsA("RemoteEvent") or obj:IsA("UnreliableRemoteEvent") or obj:IsA("RemoteFunction") then
				if nameMatch(obj.Name) then
					table.insert(found, obj)
				end
			end
		end
	end)
	Remotes = found
	log("remotes = " .. tostring(#found))
	for _, r in ipairs(found) do
		log(r:GetFullName())
	end
	return #found
end

local function scaleNumber(v)
	if type(v) ~= "number" then
		return nil
	end
	if v < 1 or v > 2000000 then
		return nil
	end
	if v ~= math.floor(v) then
		return nil
	end
	local out = v * CFG.Multiplier
	local cap = v * CFG.MaxMultiplier
	if out > cap then
		out = cap
	end
	return out
end

local function scaleArgs(args, remoteName)
	if not CFG.UseMultiplier then
		return args
	end
	if not nameMatch(remoteName) then
		return args
	end
	for i = 1, #args do
		local v = args[i]
		local scaled = scaleNumber(v)
		if scaled then
			args[i] = scaled
		elseif type(v) == "table" then
			for k, x in pairs(v) do
				local s = scaleNumber(x)
				if s then
					v[k] = s
				end
			end
		end
	end
	return args
end

local function startHook()
	if Hooked then
		return
	end
	local ok = pcall(function()
		local old
		old = hookmetamethod(game, "__namecall", function(self, ...)
			local method = getnamecallmethod()
			if method == "FireServer" or method == "InvokeServer" then
				if not checkcaller() then
					local args = { ... }
					scaleArgs(args, self.Name)
					return old(self, table.unpack(args))
				end
			end
			return old(self, ...)
		end)
	end)
	Hooked = ok
	log("hook = " .. tostring(ok))
end

local function getChar()
	local c = LP.Character
	if not c then
		return nil
	end
	local h = c:FindFirstChildOfClass("Humanoid")
	if not h or h.Health <= 0 then
		return nil
	end
	local root = c:FindFirstChild("HumanoidRootPart") or c.PrimaryPart
	if not root then
		return nil
	end
	return c, h, root
end

local function tryEquip()
	local c = LP.Character
	if not c then
		return nil
	end
	local equipped = c:FindFirstChildOfClass("Tool")
	if equipped then
		return equipped
	end
	local bp = LP:FindFirstChild("Backpack")
	if not bp then
		return nil
	end
	for _, tool in ipairs(bp:GetChildren()) do
		if tool:IsA("Tool") then
			local n = string.lower(tool.Name)
			for _, w in ipairs(WEAPON_KEYS) do
				if string.find(n, w, 1, true) then
					local ok = pcall(function()
						tool.Parent = c
					end)
					if ok then
						return tool
					end
				end
			end
		end
	end
	return nil
end

local function doAttack(target, targetRoot, targetHum)
	local tool = tryEquip()
	if CFG.UseTool and tool then
		pcall(function()
			tool:Activate()
		end)
	end
	if CFG.UseClick then
		pcall(function()
			mouse1click()
		end)
		pcall(function()
			mouse1press()
			task.wait(0.01)
			mouse1release()
		end)
	end
	if CFG.UseRemotes and #Remotes > 0 then
		for _, r in ipairs(Remotes) do
			if r:IsA("RemoteEvent") or r:IsA("UnreliableRemoteEvent") then
				if CFG.PayloadHum and targetHum then
					pcall(function()
						r:FireServer(targetHum)
					end)
				end
				if CFG.PayloadRoot and targetRoot then
					pcall(function()
						r:FireServer(targetRoot)
					end)
				end
				if CFG.PayloadModel and target then
					pcall(function()
						r:FireServer(target)
					end)
				end
			end
		end
	end
end

local function collectHumans(container, depth, out)
	if depth > 3 then
		return
	end
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Humanoid") then
			local model = child.Parent
			if model and model:IsA("Model") then
				table.insert(out, child)
			end
		elseif child:IsA("Model") or child:IsA("Folder") or child:IsA("Workspace") then
			collectHumans(child, depth + 1, out)
		end
	end
end

local function refreshCache()
	Cache = {}
	pcall(function()
		collectHumans(WS, 0, Cache)
	end)
	CacheTime = os.clock()
end

local function isTargetOk(hum, myTeam, myRoot)
	if hum.Health <= 0 then
		return false
	end
	local model = hum.Parent
	if not model then
		return false
	end
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if not root then
		return false
	end
	local plr = Players:GetPlayerFromCharacter(model)
	if plr then
		if not CFG.HitPlayers then
			return false
		end
		if CFG.TeamCheck and plr.Team and myTeam then
			if plr.Team == myTeam or (plr.Team.Name and myTeam.Name and plr.Team.Name == myTeam.Name) then
				return false
			end
		end
	elseif not CFG.HitNPCs then
		return false
	end
	local dist = (root.Position - myRoot.Position).Magnitude
	if dist > CFG.Radius then
		return false
	end
	return true, dist, root
end

RunService.Heartbeat:Connect(function()
	if not CFG.KillAura then
		return
	end
	local now = os.clock()
	if now - LastHit < CFG.Delay then
		return
	end
	local char, hum, myRoot = getChar()
	if not char or not hum or not myRoot then
		return
	end
	if now - CacheTime > 0.6 then
		refreshCache()
	end
	local bestHum, bestRoot, bestDist
	for _, h in ipairs(Cache) do
		if h ~= hum and h.Parent ~= char and h.Health > 0 then
			local ok, dist, root = isTargetOk(h, LP.Team, myRoot)
			if ok and (not bestDist or dist < bestDist) then
				bestHum, bestRoot, bestDist = h, root, dist
			end
		end
	end
	if bestHum then
		LastHit = now
		doAttack(bestHum.Parent, bestRoot, bestHum)
	end
end)

local function getParent()
	local ok, hui = pcall(function()
		return gethui()
	end)
	if ok and hui then
		return hui
	end
	local ok2, cg = pcall(function()
		return game:GetService("CoreGui")
	end)
	if ok2 and cg then
		return cg
	end
	return LP:WaitForChild("PlayerGui")
end

local function corner(obj, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = obj
	return c
end

local function stroke(obj, color)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = 1
	s.Transparency = 0.4
	s.Parent = obj
	return s
end

local gui = Instance.new("ScreenGui")
gui.Name = "PhuMod_" .. tostring(math.random(1000, 9999))
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = getParent()

local main = Instance.new("Frame")
main.Size = UDim2.new(0, 268, 0, 0)
main.AutomaticSize = Enum.AutomaticSize.Y
main.Position = UDim2.new(0, 40, 0, 120)
main.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
main.BorderSizePixel = 0
main.Active = true
main.Visible = true
main.Parent = gui
corner(main, 10)
stroke(main, Color3.fromRGB(80, 220, 160))

local title = Instance.new("TextButton")
title.Size = UDim2.new(1, 0, 0, 34)
title.BackgroundColor3 = Color3.fromRGB(26, 26, 32)
title.BorderSizePixel = 0
title.Text = "  PHÚ MOD  |  DEMON BLADE VNG"
title.TextColor3 = Color3.fromRGB(120, 240, 190)
title.TextSize = 12
title.Font = Enum.Font.GothamBold
title.TextXAlignment = Enum.TextXAlignment.Left
title.AutoButtonColor = false
title.Parent = main
corner(title, 10)


local dock = Instance.new("TextButton")
dock.Name = "PhuModDock"
dock.Size = UDim2.new(0, 54, 0, 54)
dock.Position = UDim2.new(0, 14, 0, 200)
dock.BackgroundColor3 = Color3.fromRGB(20, 150, 110)
dock.BackgroundTransparency = 0.15
dock.BorderSizePixel = 0
dock.Text = "P"
dock.TextColor3 = Color3.fromRGB(255, 255, 255)
dock.TextSize = 22
dock.Font = Enum.Font.GothamBold
dock.AutoButtonColor = false
dock.Active = true
dock.Parent = gui
corner(dock, 27)
stroke(dock, Color3.fromRGB(120, 240, 190))

local dockDragging = false
local dockMoved = false
local dockStart = nil
local dockStartPos = nil

dock.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dockDragging = true
		dockMoved = false
		dockStart = input.Position
		dockStartPos = dock.Position
	end
end)

dock.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dockDragging = false
		if not dockMoved then
			main.Visible = not main.Visible
		end
	end
end)

UIS.InputChanged:Connect(function(input)
	if not dockDragging then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		local d = input.Position - dockStart
		if math.abs(d.X) > 4 or math.abs(d.Y) > 4 then
			dockMoved = true
		end
		dock.Position = UDim2.new(dockStartPos.X.Scale, dockStartPos.X.Offset + d.X, dockStartPos.Y.Scale, dockStartPos.Y.Offset + d.Y)
	end
end)

local body = Instance.new("Frame")
body.Size = UDim2.new(1, -16, 0, 0)
body.Position = UDim2.new(0, 8, 0, 38)
body.AutomaticSize = Enum.AutomaticSize.Y
body.BackgroundTransparency = 1
body.Parent = main

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 8)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = body

local pad = Instance.new("UIPadding")
pad.PaddingBottom = UDim.new(0, 10)
pad.Parent = body

local function makeButton(text, color)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 30)
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Text = text
	b.TextColor3 = Color3.fromRGB(240, 240, 240)
	b.TextSize = 13
	b.Font = Enum.Font.GothamMedium
	b.AutoButtonColor = true
	b.Parent = body
	corner(b, 7)
	return b
end

local function makeSlider(label, min, max, value, isInt, onChange)
	local holder = Instance.new("Frame")
	holder.Size = UDim2.new(1, 0, 0, 38)
	holder.BackgroundTransparency = 1
	holder.Parent = body

	local txt = Instance.new("TextLabel")
	txt.Size = UDim2.new(1, -70, 0, 16)
	txt.BackgroundTransparency = 1
	txt.Text = label
	txt.TextColor3 = Color3.fromRGB(190, 190, 200)
	txt.TextSize = 12
	txt.Font = Enum.Font.Gotham
	txt.TextXAlignment = Enum.TextXAlignment.Left
	txt.Parent = holder

	local val = Instance.new("TextLabel")
	val.Size = UDim2.new(0, 64, 0, 16)
	val.Position = UDim2.new(1, -64, 0, 0)
	val.BackgroundTransparency = 1
	val.Text = tostring(value)
	val.TextColor3 = Color3.fromRGB(120, 240, 190)
	val.TextSize = 12
	val.Font = Enum.Font.GothamBold
	val.TextXAlignment = Enum.TextXAlignment.Right
	val.Parent = holder

	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, 0, 0, 10)
	bar.Position = UDim2.new(0, 0, 0, 22)
	bar.BackgroundColor3 = Color3.fromRGB(34, 34, 42)
	bar.BorderSizePixel = 0
	bar.Parent = holder
	corner(bar, 5)

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new((value - min) / (max - min), 0, 1, 0)
	fill.BackgroundColor3 = Color3.fromRGB(70, 210, 150)
	fill.BorderSizePixel = 0
	fill.Parent = bar
	corner(fill, 5)

	local dragging = false
	local function setFromX(x)
		local abs = bar.AbsolutePosition.X
		local w = bar.AbsoluteSize.X
		if w <= 0 then
			return
		end
		local a = (x - abs) / w
		if a < 0 then
			a = 0
		end
		if a > 1 then
			a = 1
		end
		local v = min + (max - min) * a
		if isInt then
			v = math.floor(v + 0.5)
		end
		fill.Size = UDim2.new(a, 0, 1, 0)
		val.Text = tostring(v)
		onChange(v)
	end

	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setFromX(input.Position.X)
		end
	end)
	bar.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	UIS.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			setFromX(input.Position.X)
		end
	end)
	return holder
end

local auraBtn = makeButton("KILL AURA: OFF", Color3.fromRGB(40, 40, 48))
local multBtn = makeButton("DAMAGE x3500: ON", Color3.fromRGB(40, 40, 48))
local scanBtn = makeButton("SCAN REMOTES", Color3.fromRGB(34, 50, 44))

local function paint()
	if CFG.KillAura then
		auraBtn.Text = "KILL AURA: ON"
		auraBtn.BackgroundColor3 = Color3.fromRGB(36, 130, 96)
	else
		auraBtn.Text = "KILL AURA: OFF"
		auraBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
	end
	if CFG.UseMultiplier then
		multBtn.Text = "DAMAGE x" .. tostring(CFG.Multiplier) .. ": ON"
		multBtn.BackgroundColor3 = Color3.fromRGB(36, 130, 96)
	else
		multBtn.Text = "DAMAGE MULTI: OFF"
		multBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
	end
end

auraBtn.MouseButton1Click:Connect(function()
	CFG.KillAura = not CFG.KillAura
	paint()
end)
multBtn.MouseButton1Click:Connect(function()
	CFG.UseMultiplier = not CFG.UseMultiplier
	paint()
end)
scanBtn.MouseButton1Click:Connect(function()
	local n = scanRemotes()
	scanBtn.Text = "FOUND " .. tostring(n) .. " REMOTES"
	task.delay(2, function()
		scanBtn.Text = "SCAN REMOTES"
	end)
end)

makeSlider("RADIUS", 5, 120, CFG.Radius, true, function(v)
	CFG.Radius = v
end)
makeSlider("DAMAGE MULTIPLIER", 1, 3500, CFG.Multiplier, true, function(v)
	CFG.Multiplier = v
	paint()
end)
makeSlider("HIT DELAY (ms)", 10, 400, 60, true, function(v)
	CFG.Delay = v / 1000
end)

local draggingUI = false
local dragStart, startPos

title.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingUI = true
		dragStart = input.Position
		startPos = main.Position
	end
end)
title.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingUI = false
	end
end)
UIS.InputChanged:Connect(function(input)
	if draggingUI and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local d = input.Position - dragStart
		main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
	end
end)

UIS.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == CFG.ToggleKey then
		CFG.KillAura = not CFG.KillAura
		paint()
	end
	if input.KeyCode == Enum.KeyCode.RightShift then
		main.Visible = not main.Visible
	end
end)

paint()
scanRemotes()
startHook()
log("ready")
