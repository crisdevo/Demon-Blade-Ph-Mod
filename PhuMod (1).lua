local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local WS = workspace
local LP = Players.LocalPlayer

local VERSION = "v3"
local IS_TOUCH = false
pcall(function()
	IS_TOUCH = UIS.TouchEnabled and not UIS.KeyboardEnabled
end)

local CFG = {
	KillAura = false,
	Radius = 45,
	Delay = 0.05,
	HitPlayers = true,
	HitNPCs = true,
	TeamCheck = true,
	AimCam = true,
	UseButton = true,
	UseTouch = true,
	UseTool = true,
	UseReplay = true,
	UseMultiplier = true,
	Multiplier = 3500,
	MaxMultiplier = 3500,
	ScaleAll = false,
	UseTakeDamage = false,
	UseClick = false,
	MaxDepth = 4,
	ToggleKey = Enum.KeyCode.K,
}

if not IS_TOUCH then
	CFG.UseClick = true
end

local LOGS = {}
local LOG_LABEL = nil
local LEARN_BTN = nil
local FALLBACK = nil

local SPAM_KEYS = {
	"position", "ping", "update", "character", "camera", "move", "rotate",
	"sync", "heartbeat", "idle", "replicate", "walk", "cframe", "velocity",
}
local STATS = {}
local RECORD = false

local function addLog(msg)
	local s = tostring(msg)
	if #s > 130 then
		s = string.sub(s, 1, 130) .. "..."
	end
	table.insert(LOGS, s)
	while #LOGS > 17 do
		table.remove(LOGS, 1)
	end
	pcall(function()
		print("[PhuMod] " .. s)
	end)
	if LOG_LABEL then
		pcall(function()
			LOG_LABEL.Text = table.concat(LOGS, "\n")
		end)
	end
end

local function showStats()
	LOGS = {}
	local list = {}
	for name, s in pairs(STATS) do
		table.insert(list, { name = name, count = s.count, args = s.args })
	end
	table.sort(list, function(a, b)
		return a.count > b.count
	end)
	addLog("---- REMOTE DA GOI ----")
	local n = 0
	for _, it in ipairs(list) do
		n = n + 1
		if n > 12 then
			break
		end
		addLog(it.name .. " x" .. tostring(it.count) .. " : " .. it.args)
	end
	addLog("tong: " .. tostring(#list))
end

local ATTACK_KEYS = {
	"attack", "hit", "damage", "dmg", "combat", "slash", "swing", "strike",
	"melee", "hurt", "punch", "basic", "enemy", "boss", "kill", "deal",
	"slam", "skill", "cast", "ability", "weaponhit", "takedamage", "danh",
}

local BUTTON_KEYS = {
	"attack", "danh", "hit", "slash", "strike", "combo", "punch", "swing",
	"skill", "basic", "auto", "fight", "melee",
}

local WEAPON_KEYS = {
	"sword", "blade", "katana", "weapon", "axe", "spear", "dagger",
	"scythe", "staff", "claw", "hammer", "wand", "bow", "gun", "kiem",
}

local Remotes = {}
local Buttons = {}
local ButtonsTime = 0
local Cache = {}
local CacheTime = 0
local LastHit = 0
local LastEquip = 0
local Hooked = false
local TEMPLATE = nil
local learning = false

local function nameMatch(name, keys)
	if type(name) ~= "string" then
		return false
	end
	local n = string.lower(name)
	for _, k in ipairs(keys) do
		if string.find(n, k, 1, true) then
			return true
		end
	end
	return false
end

local function desc(v)
	local t = typeof(v)
	if t == "Instance" then
		return v.Name
	end
	if t == "number" then
		if v == math.floor(v) and math.abs(v) < 1e12 then
			return tostring(v)
		end
		return string.format("%.2f", v)
	end
	if t == "Vector3" then
		return "V3"
	end
	if t == "CFrame" then
		return "CF"
	end
	if t == "table" then
		return "{}"
	end
	return tostring(v)
end

local function descArgs(args)
	local out = {}
	for i = 1, #args do
		out[i] = desc(args[i])
	end
	return table.concat(out, ",")
end

local function scaleNum(v)
	if type(v) ~= "number" then
		return nil
	end
	if v ~= v then
		return nil
	end
	if v <= 0 or v > 5000 then
		return nil
	end
	local out = v * CFG.Multiplier
	if out > CFG.MaxMultiplier * 1000 then
		out = CFG.MaxMultiplier * 1000
	end
	return out
end

local function scaleDeep(v)
	if type(v) == "number" then
		local s = scaleNum(v)
		if s then
			return s
		end
		return v
	end
	if typeof(v) == "table" then
		local t = {}
		for k, x in pairs(v) do
			t[k] = scaleDeep(x)
		end
		return t
	end
	return v
end

local function shouldScale(remoteName)
	if not CFG.UseMultiplier then
		return false
	end
	if CFG.ScaleAll then
		return true
	end
	if TEMPLATE and remoteName == TEMPLATE.shortName then
		return true
	end
	return nameMatch(remoteName, ATTACK_KEYS)
end

local function scaleArgs(args, remoteName)
	if not shouldScale(remoteName) then
		return args
	end
	for i = 1, #args do
		local v = args[i]
		local s = scaleNum(v)
		if s then
			args[i] = s
		elseif typeof(v) == "table" then
			args[i] = scaleDeep(v)
		end
	end
	return args
end

local function snapshot(v)
	local t = typeof(v)
	if t == "Instance" then
		return v
	end
	if typeof(v) == "table" then
		local o = {}
		for k, x in pairs(v) do
			o[k] = snapshot(x)
		end
		return o
	end
	return v
end

local function scanRemotes()
	local found = {}
	pcall(function()
		for _, obj in ipairs(RS:GetDescendants()) do
			if obj:IsA("RemoteEvent") or obj:IsA("UnreliableRemoteEvent") or obj:IsA("RemoteFunction") then
				table.insert(found, obj)
			end
		end
	end)
	Remotes = found
	addLog("RS remotes: " .. tostring(#found))
	return #found
end

local function scanButtons()
	local found = {}
	pcall(function()
		local pg = LP:FindFirstChild("PlayerGui")
		if not pg then
			return
		end
		for _, obj in ipairs(pg:GetDescendants()) do
			local isBtn = false
			pcall(function()
				isBtn = obj:IsA("GuiButton")
			end)
			if isBtn and obj.Visible then
				local label = tostring(obj.Name) .. " " .. tostring(obj.Text or "")
				if nameMatch(label, BUTTON_KEYS) then
					table.insert(found, obj)
				end
			end
		end
	end)
	Buttons = found
	ButtonsTime = os.clock()
	return #found
end

local function fireSignal(sig)
	local fired = 0
	pcall(function()
		local conns = getconnections(sig)
		for _, c in ipairs(conns) do
			if c.Enabled then
				local ok = pcall(function()
					c:Fire()
				end)
				if ok then
					fired = fired + 1
				end
			end
		end
	end)
	return fired
end

local function fireButton(btn)
	if fireSignal(btn.MouseButton1Click) > 0 then
		return true
	end
	if fireSignal(btn.Activated) > 0 then
		return true
	end
	if fireSignal(btn.MouseButton1Down) > 0 then
		return true
	end
	if fireSignal(btn.InputBegan) > 0 then
		return true
	end
	return false
end

local function pressGameButtons()
	local now = os.clock()
	if now - ButtonsTime > 3 then
		scanButtons()
	end
	local n = 0
	for _, b in ipairs(Buttons) do
		if b.Parent and b.Visible then
			if fireButton(b) then
				n = n + 1
			end
		end
	end
	return n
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
				local args = { ... }
				local isSelf = false
				pcall(function()
					isSelf = checkcaller()
				end)
				if not isSelf then
					local okType = false
					pcall(function()
						okType = self:IsA("RemoteEvent") or self:IsA("RemoteFunction") or self:IsA("UnreliableRemoteEvent")
					end)
					if okType then
						local nm = self.Name
						if RECORD then
							local s = STATS[nm]
							if not s then
								STATS[nm] = { count = 1, args = descArgs(args) }
							else
								s.count = s.count + 1
								s.args = descArgs(args)
							end
						end
						if learning then
							if nameMatch(nm, ATTACK_KEYS) then
								TEMPLATE = {
									remote = self,
									shortName = nm,
									kind = method,
									args = snapshot(args),
								}
								learning = false
								addLog("BAT: " .. nm .. " [" .. method .. "]")
								addLog("args: " .. descArgs(args))
								if LEARN_BTN then
									LEARN_BTN.Text = "HOC LAI (" .. nm .. ")"
								end
							elseif not nameMatch(nm, SPAM_KEYS) then
								FALLBACK = {
									remote = self,
									shortName = nm,
									kind = method,
									args = snapshot(args),
								}
							end
						end
						scaleArgs(args, nm)
					end
				end
				return old(self, table.unpack(args))
			end
			return old(self, ...)
		end)
	end)
	Hooked = ok
	addLog("hook: " .. tostring(ok))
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
	local now = os.clock()
	if now - LastEquip < 1.0 then
		return nil
	end
	LastEquip = now
	local bp = LP:FindFirstChild("Backpack")
	if not bp then
		return nil
	end
	local pick = nil
	for _, tool in ipairs(bp:GetChildren()) do
		if tool:IsA("Tool") then
			if nameMatch(tool.Name, WEAPON_KEYS) then
				pick = tool
				break
			end
		end
	end
	if not pick then
		for _, tool in ipairs(bp:GetChildren()) do
			if tool:IsA("Tool") then
				pick = tool
				break
			end
		end
	end
	if pick then
		pcall(function()
			pick.Parent = c
		end)
	end
	return pick
end

local TOUCH_PARTS = { "HumanoidRootPart", "Head", "UpperTorso", "Torso", "Hitbox", "HitBox", "HeadHitbox", "Root" }

local function forceTouch(targetModel, myChar)
	local myParts = {}
	pcall(function()
		local tool = myChar:FindFirstChildOfClass("Tool")
		if tool then
			for _, d in ipairs(tool:GetDescendants()) do
				if d:IsA("BasePart") then
					table.insert(myParts, d)
				end
			end
		end
		if #myParts == 0 then
			for _, d in ipairs(myChar:GetDescendants()) do
				if d:IsA("BasePart") then
					table.insert(myParts, d)
				end
			end
		end
	end)
	if #myParts == 0 then
		return 0
	end
	local hitParts = {}
	pcall(function()
		for _, nm in ipairs(TOUCH_PARTS) do
			local p = targetModel:FindFirstChild(nm, true)
			if p and p:IsA("BasePart") and not p:IsDescendantOf(myChar) then
				table.insert(hitParts, p)
			end
		end
		if #hitParts == 0 then
			for _, d in ipairs(targetModel:GetDescendants()) do
				if d:IsA("BasePart") then
					table.insert(hitParts, d)
				end
			end
		end
	end)
	if #hitParts == 0 then
		return 0
	end
	local n = 0
	local maxMy = math.min(#myParts, 3)
	local maxHit = math.min(#hitParts, 6)
	for i = 1, maxMy do
		for j = 1, maxHit do
			pcall(function()
				firetouchinterest(myParts[i], hitParts[j], 0)
			end)
			pcall(function()
				firetouchinterest(hitParts[j], myParts[i], 0)
			end)
			pcall(function()
				firetouchinterest(myParts[i], hitParts[j], 1)
			end)
			pcall(function()
				firetouchinterest(hitParts[j], myParts[i], 1)
			end)
			n = n + 1
		end
	end
	return n
end

local function aimAt(pos)
	pcall(function()
		local cam = WS.CurrentCamera
		if not cam or not pos then
			return
		end
		local from = cam.CFrame.Position
		if (pos - from).Magnitude < 0.5 then
			return
		end
		cam.CFrame = CFrame.lookAt(from, pos)
	end)
end

local function mapArg(v, targetModel, targetHum, targetRoot)
	if typeof(v) ~= "Instance" then
		return v
	end
	local inSelf = false
	pcall(function()
		local c = LP.Character
		if c and (v == c or v:IsDescendantOf(c)) then
			inSelf = true
		end
	end)
	if inSelf then
		return v
	end
	if v:IsA("Humanoid") then
		return targetHum
	end
	if v:IsA("BasePart") then
		local p = nil
		pcall(function()
			p = targetModel:FindFirstChild(v.Name, true)
		end)
		if p and p:IsA("BasePart") then
			return p
		end
		return targetRoot
	end
	if v:IsA("Model") then
		return targetModel
	end
	return v
end

local function buildArgs(tpl, targetModel, targetHum, targetRoot)
	local out = {}
	for i = 1, #tpl.args do
		local v = tpl.args[i]
		local t = typeof(v)
		if t == "Instance" then
			out[i] = mapArg(v, targetModel, targetHum, targetRoot)
		elseif type(v) == "number" then
			local s = scaleNum(v)
			if s then
				out[i] = s
			else
				out[i] = v
			end
		elseif typeof(v) == "table" then
			if CFG.UseMultiplier then
				out[i] = scaleDeep(v)
			else
				out[i] = v
			end
		else
			out[i] = v
		end
	end
	return out
end

local function fireTemplate(targetModel, targetHum, targetRoot)
	if not TEMPLATE or not TEMPLATE.remote then
		return false
	end
	local r = TEMPLATE.remote
	if not r or not r.Parent then
		TEMPLATE = nil
		return false
	end
	local args = buildArgs(TEMPLATE, targetModel, targetHum, targetRoot)
	local ok = pcall(function()
		if TEMPLATE.kind == "InvokeServer" then
			r:InvokeServer(table.unpack(args))
		else
			r:FireServer(table.unpack(args))
		end
	end)
	return ok
end

local function doAttack(targetModel, targetHum, targetRoot)
	if CFG.AimCam then
		local head = nil
		pcall(function()
			head = targetModel:FindFirstChild("Head") or targetRoot
		end)
		if head then
			aimAt(head.Position)
		end
	end
	if CFG.UseButton then
		pressGameButtons()
	end
	if CFG.UseTouch then
		local c = LP.Character
		if c then
			forceTouch(targetModel, c)
		end
	end
	if CFG.UseTool then
		local tool = tryEquip()
		if tool then
			pcall(function()
				tool:Activate()
			end)
		end
	end
	if CFG.UseReplay and TEMPLATE then
		fireTemplate(targetModel, targetHum, targetRoot)
	end
	if CFG.UseTakeDamage and targetHum then
		pcall(function()
			targetHum:TakeDamage(CFG.Multiplier)
		end)
	end
	if CFG.UseClick and not IS_TOUCH then
		pcall(function()
			mouse1click()
		end)
	end
end

local function collectHumans(container, depth, out)
	if depth > CFG.MaxDepth then
		return
	end
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Humanoid") then
			local model = child.Parent
			if model and model:IsA("Model") then
				table.insert(out, child)
			end
		elseif child:IsA("Model") or child:IsA("Folder") or child:IsA("Workspace") or child:IsA("Actor") then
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
			if plr.Team == myTeam then
				return false
			end
			if plr.Team.Name and myTeam.Name and plr.Team.Name == myTeam.Name then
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

local function findNearest()
	local char, hum, myRoot = getChar()
	if not char or not hum or not myRoot then
		return nil
	end
	local now = os.clock()
	if now - CacheTime > 0.5 then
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
	return bestHum, bestRoot, bestDist
end

RunService.Heartbeat:Connect(function()
	if not CFG.KillAura then
		return
	end
	local now = os.clock()
	if now - LastHit < CFG.Delay then
		return
	end
	local bestHum, bestRoot = findNearest()
	if bestHum then
		LastHit = now
		doAttack(bestHum.Parent, bestHum, bestRoot)
	end
end)

local function safeParent(obj)
	local makers = {
		function()
			return gethui()
		end,
		function()
			return game:GetService("CoreGui")
		end,
		function()
			return LP:WaitForChild("PlayerGui", 5)
		end,
	}
	for _, mk in ipairs(makers) do
		local ok, parent = pcall(mk)
		if ok and parent then
			local ok2 = pcall(function()
				obj.Parent = parent
			end)
			if ok2 and obj.Parent then
				return true
			end
		end
	end
	return false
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
gui.DisplayOrder = 999
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

if not safeParent(gui) then
	addLog("KHONG tao duoc GUI")
	return
end

local main = Instance.new("Frame")
main.Size = UDim2.new(0, 292, 0, 470)
main.Position = UDim2.new(0, 20, 0, 70)
main.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
main.BackgroundTransparency = 0.05
main.BorderSizePixel = 0
main.Active = true
main.Visible = true
main.Parent = gui
corner(main, 10)
stroke(main, Color3.fromRGB(80, 220, 160))

local title = Instance.new("TextButton")
title.Size = UDim2.new(1, 0, 0, 30)
title.BackgroundColor3 = Color3.fromRGB(26, 26, 32)
title.BorderSizePixel = 0
title.Text = "  PHU MOD " .. VERSION .. "  |  DEMON BLADE"
title.TextColor3 = Color3.fromRGB(120, 240, 190)
title.TextSize = 11
title.Font = Enum.Font.GothamBold
title.TextXAlignment = Enum.TextXAlignment.Left
title.AutoButtonColor = false
title.Parent = main
corner(title, 10)

local dock = Instance.new("TextButton")
dock.Name = "PhuModDock"
dock.Size = UDim2.new(0, 50, 0, 50)
dock.Position = UDim2.new(0, 8, 0, 96)
dock.BackgroundColor3 = Color3.fromRGB(18, 140, 104)
dock.BackgroundTransparency = 0.2
dock.BorderSizePixel = 0
dock.Text = "P"
dock.TextColor3 = Color3.fromRGB(255, 255, 255)
dock.TextSize = 20
dock.Font = Enum.Font.GothamBold
dock.AutoButtonColor = false
dock.Active = true
dock.Parent = gui
corner(dock, 25)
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

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, -14, 1, -38)
scroll.Position = UDim2.new(0, 7, 0, 34)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 3
scroll.ScrollBarImageColor3 = Color3.fromRGB(70, 210, 150)
scroll.CanvasSize = UDim2.new(0, 0, 0, 815)
scroll.ScrollingDirection = Enum.ScrollingDirection.Y
scroll.Parent = main

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 5)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = scroll

local pad = Instance.new("UIPadding")
pad.PaddingBottom = UDim.new(0, 8)
pad.PaddingLeft = UDim.new(0, 2)
pad.PaddingRight = UDim.new(0, 2)
pad.Parent = scroll

local function makeButton(text, color, height)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, height or 28)
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Text = text
	b.TextColor3 = Color3.fromRGB(240, 240, 240)
	b.TextSize = 11
	b.Font = Enum.Font.GothamMedium
	b.AutoButtonColor = true
	b.Parent = scroll
	corner(b, 7)
	return b
end

local function makeSlider(label, min, max, value, isInt, onChange)
	local holder = Instance.new("Frame")
	holder.Size = UDim2.new(1, 0, 0, 34)
	holder.BackgroundTransparency = 1
	holder.Parent = scroll

	local txt = Instance.new("TextLabel")
	txt.Size = UDim2.new(1, -64, 0, 14)
	txt.BackgroundTransparency = 1
	txt.Text = label
	txt.TextColor3 = Color3.fromRGB(190, 190, 200)
	txt.TextSize = 11
	txt.Font = Enum.Font.Gotham
	txt.TextXAlignment = Enum.TextXAlignment.Left
	txt.Parent = holder

	local val = Instance.new("TextLabel")
	val.Size = UDim2.new(0, 60, 0, 14)
	val.Position = UDim2.new(1, -60, 0, 0)
	val.BackgroundTransparency = 1
	val.Text = tostring(value)
	val.TextColor3 = Color3.fromRGB(120, 240, 190)
	val.TextSize = 11
	val.Font = Enum.Font.GothamBold
	val.TextXAlignment = Enum.TextXAlignment.Right
	val.Parent = holder

	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, 0, 0, 12)
	bar.Position = UDim2.new(0, 0, 0, 18)
	bar.BackgroundColor3 = Color3.fromRGB(34, 34, 42)
	bar.BorderSizePixel = 0
	bar.Parent = holder
	corner(bar, 6)

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new((value - min) / (max - min), 0, 1, 0)
	fill.BackgroundColor3 = Color3.fromRGB(70, 210, 150)
	fill.BorderSizePixel = 0
	fill.Parent = bar
	corner(fill, 6)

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

local auraBtn = makeButton("KILL AURA: OFF", Color3.fromRGB(40, 40, 48), 30)
local camBtn = makeButton("XOAY CAM VAO DICH: ON", Color3.fromRGB(36, 130, 96), 26)
local btnBtn = makeButton("NUT DANH GAME: ON", Color3.fromRGB(36, 130, 96), 26)
local touchBtn = makeButton("CHAM VAT LY (KHONG CAN BAM): ON", Color3.fromRGB(36, 130, 96), 26)
local toolBtn = makeButton("TOOL ACT: ON", Color3.fromRGB(36, 130, 96), 26)
local replayBtn = makeButton("PHAT LAI DON: OFF", Color3.fromRGB(40, 40, 48), 26)
local multBtn = makeButton("DAMAGE x3500: ON", Color3.fromRGB(36, 130, 96), 26)
local allBtn = makeButton("SCALE ALL REMOTES: OFF", Color3.fromRGB(40, 40, 48), 26)
local tdBtn = makeButton("TAKEDAMAGE: OFF", Color3.fromRGB(40, 40, 48), 26)
local learnBtn = makeButton("HOC DON DANH", Color3.fromRGB(34, 44, 62), 30)
LEARN_BTN = learnBtn
local recBtn = makeButton("GHI REMOTE: OFF", Color3.fromRGB(34, 44, 62), 28)
local listBtn = makeButton("LIET KE REMOTE", Color3.fromRGB(34, 50, 44), 28)
local testBtn = makeButton("TEST 1 DON", Color3.fromRGB(60, 40, 34), 28)
local hitBtn = makeButton("HIT: PLAYERS+NPC", Color3.fromRGB(40, 40, 48), 26)

local function onOff(v, label)
	if v then
		return label .. ": ON"
	end
	return label .. ": OFF"
end

local function paint()
	auraBtn.Text = onOff(CFG.KillAura, "KILL AURA")
	auraBtn.BackgroundColor3 = CFG.KillAura and Color3.fromRGB(36, 130, 96) or Color3.fromRGB(40, 40, 48)
	camBtn.Text = onOff(CFG.AimCam, "XOAY CAM VAO DICH")
	camBtn.BackgroundColor3 = CFG.AimCam and Color3.fromRGB(36, 130, 96) or Color3.fromRGB(40, 40, 48)
	btnBtn.Text = onOff(CFG.UseButton, "NUT DANH GAME")
	btnBtn.BackgroundColor3 = CFG.UseButton and Color3.fromRGB(36, 130, 96) or Color3.fromRGB(40, 40, 48)
	touchBtn.Text = onOff(CFG.UseTouch, "CHAM VAT LY (KHONG CAN BAM)")
	touchBtn.BackgroundColor3 = CFG.UseTouch and Color3.fromRGB(36, 130, 96) or Color3.fromRGB(40, 40, 48)
	toolBtn.Text = onOff(CFG.UseTool, "TOOL ACT")
	toolBtn.BackgroundColor3 = CFG.UseTool and Color3.fromRGB(36, 130, 96) or Color3.fromRGB(40, 40, 48)
	replayBtn.Text = onOff(CFG.UseReplay, "PHAT LAI DON")
	replayBtn.BackgroundColor3 = CFG.UseReplay and Color3.fromRGB(36, 130, 96) or Color3.fromRGB(40, 40, 48)
	multBtn.Text = "DAMAGE x" .. tostring(CFG.Multiplier) .. (CFG.UseMultiplier and ": ON" or ": OFF")
	multBtn.BackgroundColor3 = CFG.UseMultiplier and Color3.fromRGB(36, 130, 96) or Color3.fromRGB(40, 40, 48)
	allBtn.Text = onOff(CFG.ScaleAll, "SCALE ALL REMOTES")
	allBtn.BackgroundColor3 = CFG.ScaleAll and Color3.fromRGB(150, 110, 30) or Color3.fromRGB(40, 40, 48)
	tdBtn.Text = onOff(CFG.UseTakeDamage, "TAKEDAMAGE")
	tdBtn.BackgroundColor3 = CFG.UseTakeDamage and Color3.fromRGB(150, 110, 30) or Color3.fromRGB(40, 40, 48)
	recBtn.Text = onOff(RECORD, "GHI REMOTE")
	recBtn.BackgroundColor3 = RECORD and Color3.fromRGB(150, 110, 30) or Color3.fromRGB(34, 44, 62)
	if CFG.HitPlayers and CFG.HitNPCs then
		hitBtn.Text = "HIT: PLAYERS+NPC"
	elseif CFG.HitPlayers then
		hitBtn.Text = "HIT: PLAYERS ONLY"
	else
		hitBtn.Text = "HIT: NPC ONLY"
	end
end

auraBtn.MouseButton1Click:Connect(function()
	CFG.KillAura = not CFG.KillAura
	paint()
	addLog("aura " .. tostring(CFG.KillAura))
end)
camBtn.MouseButton1Click:Connect(function()
	CFG.AimCam = not CFG.AimCam
	paint()
end)
btnBtn.MouseButton1Click:Connect(function()
	CFG.UseButton = not CFG.UseButton
	paint()
	addLog("nut danh " .. tostring(CFG.UseButton))
end)
touchBtn.MouseButton1Click:Connect(function()
	CFG.UseTouch = not CFG.UseTouch
	paint()
	addLog("cham vat ly " .. tostring(CFG.UseTouch))
end)
toolBtn.MouseButton1Click:Connect(function()
	CFG.UseTool = not CFG.UseTool
	paint()
end)
replayBtn.MouseButton1Click:Connect(function()
	CFG.UseReplay = not CFG.UseReplay
	paint()
end)
multBtn.MouseButton1Click:Connect(function()
	CFG.UseMultiplier = not CFG.UseMultiplier
	paint()
end)
allBtn.MouseButton1Click:Connect(function()
	CFG.ScaleAll = not CFG.ScaleAll
	paint()
	addLog("scale all " .. tostring(CFG.ScaleAll))
end)
tdBtn.MouseButton1Click:Connect(function()
	CFG.UseTakeDamage = not CFG.UseTakeDamage
	paint()
end)
hitBtn.MouseButton1Click:Connect(function()
	if CFG.HitPlayers and CFG.HitNPCs then
		CFG.HitPlayers = true
		CFG.HitNPCs = false
	elseif CFG.HitPlayers then
		CFG.HitPlayers = false
		CFG.HitNPCs = true
	else
		CFG.HitPlayers = true
		CFG.HitNPCs = true
	end
	paint()
end)
learnBtn.MouseButton1Click:Connect(function()
	if not learning then
		learning = true
		FALLBACK = nil
		learnBtn.Text = "DANG CHO... DANH 1 DON"
		addLog("danh 1 don trong game")
		task.delay(6, function()
			if learning then
				learning = false
				if not TEMPLATE and FALLBACK then
					TEMPLATE = FALLBACK
					addLog("lay tam: " .. FALLBACK.shortName)
					learnBtn.Text = "HOC LAI (" .. FALLBACK.shortName .. ")"
				else
					learnBtn.Text = "HOC DON DANH"
				end
			end
		end)
	else
		learning = false
		if FALLBACK and (not TEMPLATE or TEMPLATE.shortName ~= FALLBACK.shortName) then
			if not nameMatch(FALLBACK.shortName, ATTACK_KEYS) then
				TEMPLATE = FALLBACK
				addLog("lay tam: " .. FALLBACK.shortName)
			end
		end
		learnBtn.Text = "HOC DON DANH"
	end
end)
recBtn.MouseButton1Click:Connect(function()
	RECORD = not RECORD
	if RECORD then
		STATS = {}
		addLog("bat dau ghi remote")
	else
		showStats()
	end
	paint()
end)
listBtn.MouseButton1Click:Connect(function()
	scanRemotes()
	local n = scanButtons()
	addLog("nut danh tim thay: " .. tostring(n))
	for _, b in ipairs(Buttons) do
		addLog("btn " .. b.Name .. " / " .. tostring(b.Text))
	end
end)
testBtn.MouseButton1Click:Connect(function()
	local hum, root, dist = findNearest()
	if not hum then
		addLog("khong co muc tieu trong ban kinh")
		return
	end
	addLog("muc tieu: " .. hum.Parent.Name .. " d=" .. tostring(math.floor(dist)))
	doAttack(hum.Parent, hum, root)
	addLog("da danh thu 1 don")
end)

makeSlider("BAN KINH", 5, 150, CFG.Radius, true, function(v)
	CFG.Radius = v
end)
makeSlider("DAMAGE x", 1, 3500, CFG.Multiplier, true, function(v)
	CFG.Multiplier = v
	paint()
end)
makeSlider("TOC DO DANH (ms)", 10, 300, 50, true, function(v)
	CFG.Delay = v / 1000
end)

local logHolder = Instance.new("Frame")
logHolder.Size = UDim2.new(1, 0, 0, 160)
logHolder.BackgroundColor3 = Color3.fromRGB(10, 10, 14)
logHolder.BorderSizePixel = 0
logHolder.Parent = scroll
corner(logHolder, 8)

local logLabel = Instance.new("TextLabel")
logLabel.Size = UDim2.new(1, -10, 1, -10)
logLabel.Position = UDim2.new(0, 5, 0, 5)
logLabel.BackgroundTransparency = 1
logLabel.Text = ""
logLabel.TextColor3 = Color3.fromRGB(150, 230, 190)
logLabel.TextSize = 10
logLabel.Font = Enum.Font.Code
logLabel.TextXAlignment = Enum.TextXAlignment.Left
logLabel.TextYAlignment = Enum.TextYAlignment.Top
logLabel.TextWrapped = true
logLabel.Parent = logHolder
LOG_LABEL = logLabel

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
local nb = scanButtons()
startHook()
addLog("ready " .. VERSION)
addLog("touch=" .. tostring(IS_TOUCH) .. " btn=" .. tostring(nb))
