-- FRIEND ESCAPE (client script for an executor; not tested in-game)
local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")

if not game:IsLoaded() then game.Loaded:Wait() end
local me = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.FriendEscapeStop then env.FriendEscapeStop() end

local COOLDOWN, MAX_HOPS, WINDOW = 45, 5, 600 -- loop protection (seconds / hops)
local FILE = "friend_escape_" .. me.UserId .. ".json"
local canSave = (writefile and readfile and isfile) ~= nil

local data = {
	toggles = {detect=false, hop=false, lowest=true, notify=true, exclude=true},
	visited = {}, hops = {}, pending = nil, lastServer = "None", lastResult = "None", lastFriend = "None",
}
if canSave then
	pcall(function()
		if isfile(FILE) then
			for k, v in pairs(HttpService:JSONDecode(readfile(FILE))) do data[k] = v end
		end
	end)
end
local function save()
	if canSave then pcall(function() writefile(FILE, HttpService:JSONEncode(data)) end) end
end
local T = data.toggles

local alive, busy = true, false
local connections, detected, count = {}, {}, 0
local labels = {}

local function connect(signal, fn)
	table.insert(connections, signal:Connect(fn))
end
local function set(key, value)
	local l = labels[key]
	if l then
		local text = l.title .. ": " .. tostring(value)
		if l.label.Text ~= text then l.label.Text = text end
	end
end
local function notify(text)
	if T.notify then
		pcall(function()
			StarterGui:SetCore("SendNotification", {Title="Friend Escape", Text=text, Duration=6})
		end)
	end
end
local function result(text)
	data.lastResult = text
	save()
	set("result", text)
end

-- GUI -------------------------------------------------------------
local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function round(o) make("UICorner", {CornerRadius=UDim.new(0, 8)}, o) end

local gui = make("ScreenGui", {Name="FriendEscape", ResetOnSpawn=false})
local parented = pcall(function() gui.Parent = gethui and gethui() or game:GetService("CoreGui") end)
if not parented then gui.Parent = me:WaitForChild("PlayerGui") end

local window = make("Frame", {Size=UDim2.fromOffset(280, 320), Position=UDim2.new(0, 20, 0, 40),
	BackgroundColor3=Color3.fromRGB(20, 22, 30), ClipsDescendants=true}, gui)
round(window)
local bar = make("TextLabel", {Size=UDim2.new(1, 0, 0, 40), BackgroundTransparency=1, Active=true,
	Text="  FRIEND ESCAPE", TextXAlignment=Enum.TextXAlignment.Left, Font=Enum.Font.GothamBold,
	TextSize=15, TextColor3=Color3.fromRGB(0, 220, 255)}, window)
local body = make("ScrollingFrame", {Position=UDim2.fromOffset(8, 44), Size=UDim2.new(1, -16, 1, -52),
	BackgroundTransparency=1, BorderSizePixel=0, ScrollBarThickness=4,
	AutomaticCanvasSize=Enum.AutomaticSize.Y, CanvasSize=UDim2.new()}, window)
make("UIListLayout", {Padding=UDim.new(0, 5), SortOrder=Enum.SortOrder.LayoutOrder}, body)

local function button(parent, text, size, pos)
	local b = make("TextButton", {Text=text, Size=size, Position=pos or UDim2.new(),
		AutoButtonColor=false, BackgroundColor3=Color3.fromRGB(45, 48, 62),
		TextColor3=Color3.new(1, 1, 1), Font=Enum.Font.GothamMedium, TextSize=13}, parent)
	round(b)
	local scale = make("UIScale", {}, b)
	b.Activated:Connect(function()
		scale.Scale = 0.94
		TweenService:Create(scale, TweenInfo.new(0.15), {Scale=1}):Play()
	end)
	return b
end

local minimized = false
local minB = button(bar, "–", UDim2.fromOffset(34, 32), UDim2.new(1, -76, 0, 4))
local closeB = button(bar, "X", UDim2.fromOffset(34, 32), UDim2.new(1, -38, 0, 4))
minB.Activated:Connect(function()
	minimized = not minimized
	minB.Text = minimized and "+" or "–"
	body.Visible = not minimized
	TweenService:Create(window, TweenInfo.new(0.2),
		{Size=UDim2.fromOffset(280, minimized and 40 or 320)}):Play()
end)

local dragInput, dragStart, startPos
connect(bar.InputBegan, function(i)
	if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
		dragInput, dragStart, startPos = i, i.Position, window.Position
	end
end)
connect(UIS.InputChanged, function(i)
	if dragInput and (i == dragInput or i.UserInputType == Enum.UserInputType.MouseMovement) then
		local d = i.Position - dragStart
		window.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
			startPos.Y.Scale, startPos.Y.Offset + d.Y)
	end
end)
connect(UIS.InputEnded, function(i)
	if i == dragInput or i.UserInputType == Enum.UserInputType.MouseButton1 then dragInput = nil end
end)

-- Server search and teleport --------------------------------------
local function httpGet(url)
	local req = request or http_request
	if req then
		local r = req({Url=url, Method="GET"})
		assert(r.StatusCode == 200, "HTTP " .. tostring(r.StatusCode))
		return r.Body
	end
	return game:HttpGet(url)
end

local function findServers()
	local list, cursor = {}, nil
	for _ = 1, 3 do
		local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&excludeFullGames=true&limit=100"):format(game.PlaceId)
		if cursor then url = url .. "&cursor=" .. HttpService:UrlEncode(cursor) end
		local ok, page = pcall(function() return HttpService:JSONDecode(httpGet(url)) end)
		if not ok then
			if #list > 0 then break end
			return nil, tostring(page)
		end
		for _, s in ipairs(page.data or {}) do
			if s.id ~= game.JobId and s.playing and s.maxPlayers and s.playing < s.maxPlayers
				and not (T.exclude and table.find(data.visited, s.id)) then
				table.insert(list, s)
			end
		end
		cursor = page.nextPageCursor
		if #list >= 3 or type(cursor) ~= "string" then break end
		task.wait(1)
	end
	if T.lowest then
		table.sort(list, function(a, b) return a.playing < b.playing end)
	else
		for i = #list, 2, -1 do
			local j = math.random(i)
			list[i], list[j] = list[j], list[i]
		end
	end
	return list
end

local failure
connect(TeleportService.TeleportInitFailed, function(player, res, message)
	if player == me then failure = res.Name .. " " .. tostring(message) end
end)

local function friendHere()
	for _, p in ipairs(Players:GetPlayers()) do
		if detected[p.UserId] then return true end
	end
	return false
end
local function wanted()
	return alive and T.detect and T.hop and friendHere()
end

local function doHop()
	local now = os.time()
	for i = #data.hops, 1, -1 do
		if now - data.hops[i] > WINDOW then table.remove(data.hops, i) end
	end
	if #data.hops >= MAX_HOPS then
		result("Hop limit reached, wait 10 min")
		return notify(data.lastResult)
	end
	local wait = COOLDOWN - (now - (data.hops[#data.hops] or 0))
	if wait > 0 then
		result("Cooldown " .. wait .. "s")
		task.wait(wait)
	end
	if not wanted() then return result("Hop cancelled") end

	set("status", "Searching servers")
	local list, err = findServers()
	if not list then
		result("Search failed: " .. err)
		return notify("Server search failed. Toggle Auto Hop to retry.")
	end
	if #list == 0 then return result("No eligible server") end

	table.insert(data.hops, os.time())
	for i = 1, math.min(3, #list) do
		if not wanted() then return result("Hop cancelled") end
		local s = list[i]
		data.lastServer = s.id:sub(1, 8) .. " (" .. s.playing .. "/" .. s.maxPlayers .. ")"
		data.pending = s.id
		set("server", data.lastServer)
		result("Teleporting (try " .. i .. ")")
		notify("Switching to server " .. data.lastServer)
		failure = nil
		local ok, e = pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, s.id, me)
		end)
		if not ok then failure = tostring(e) end
		local started = os.clock()
		while alive and not failure and os.clock() - started < 20 do task.wait(0.5) end
		if not failure then return result("Unconfirmed: still in this server") end
		data.pending = nil
		result("Failed: " .. failure)
		task.wait(5)
	end
	notify("Teleport failed. " .. data.lastResult)
end

local function tryHop()
	if busy or not wanted() then return end
	busy = true
	task.spawn(function()
		local ok, e = pcall(doHop)
		if not ok then result("Error: " .. tostring(e)) end
		busy = false
		set("status", T.detect and "Monitoring" or "Idle")
	end)
end

-- Friend detection ------------------------------------------------
local function check(p)
	if p == me or not T.detect or detected[p.UserId] then return end
	local ok, isFriend = pcall(function() return me:IsFriendsWithAsync(p.UserId) end)
	if not ok then
		ok, isFriend = pcall(function() return me:IsFriendsWith(p.UserId) end)
	end
	if not (ok and isFriend) or detected[p.UserId] or not alive or not T.detect or not p.Parent then return end
	detected[p.UserId] = true
	count += 1
	data.lastFriend = p.Name
	save()
	set("friend", p.Name)
	set("count", count)
	notify(p.Name .. " is in your server")
	tryHop()
end
local function scan()
	for _, p in ipairs(Players:GetPlayers()) do task.spawn(check, p) end
end

-- Toggles and status ----------------------------------------------
local order = 0
for _, f in ipairs({{"detect", "Friend Detection"}, {"hop", "Auto Server Hop"},
	{"lowest", "Lowest Player Priority"}, {"notify", "Notifications"}, {"exclude", "Exclude Previous"}}) do
	local key, name = f[1], f[2]
	order += 1
	local b = button(body, "", UDim2.new(1, -6, 0, 40))
	b.LayoutOrder = order
	local function paint()
		b.Text = name .. ":  " .. (T[key] and "ON" or "OFF")
		b.BackgroundColor3 = T[key] and Color3.fromRGB(25, 130, 80) or Color3.fromRGB(120, 45, 55)
	end
	paint()
	b.Activated:Connect(function()
		T[key] = not T[key]
		paint()
		save()
		if key == "detect" then
			set("status", T.detect and "Monitoring" or "Idle")
			scan()
		elseif key == "hop" then
			tryHop()
		end
	end)
end

local function info(key, title, value)
	order += 1
	local l = make("TextLabel", {Size=UDim2.new(1, -6, 0, 30), LayoutOrder=order, BackgroundTransparency=1,
		TextWrapped=true, TextSize=12, Font=Enum.Font.Gotham, TextColor3=Color3.fromRGB(210, 215, 230),
		TextXAlignment=Enum.TextXAlignment.Left, Text=""}, body)
	labels[key] = {label=l, title=title}
	set(key, value)
end

if data.pending then
	data.lastResult = data.pending == game.JobId and "Success: joined selected server" or "Landed in a different server"
	data.pending = nil
end
table.insert(data.visited, game.JobId)
while #data.visited > 20 do table.remove(data.visited, 1) end
save()

info("players", "Players", #Players:GetPlayers() .. " / " .. Players.MaxPlayers)
info("status", "Monitoring", T.detect and "Monitoring" or "Idle")
info("friend", "Last friend", data.lastFriend)
info("server", "Last selected server", data.lastServer)
info("result", "Last teleport", data.lastResult)
info("count", "Friends detected", 0)
if not canSave then info("save", "Warning", "no file access, history resets each server") end

local function updateCount()
	task.defer(function() set("players", #Players:GetPlayers() .. " / " .. Players.MaxPlayers) end)
end
connect(Players.PlayerAdded, function(p) updateCount() check(p) end)
connect(Players.PlayerRemoving, updateCount)

env.FriendEscapeStop = function()
	alive = false
	for _, c in ipairs(connections) do c:Disconnect() end
	gui:Destroy()
end
closeB.Activated:Connect(env.FriendEscapeStop)

if data.lastResult:find("^Success") then notify("Server switch completed") end
scan()
