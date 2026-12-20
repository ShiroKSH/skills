local Studio = settings().Studio
local MapStarters = require(script.Parent.MapStarters)
local SceneApplier = require(script.Parent.SceneApplier)

local Ui = {}
Ui.__index = Ui

local function makeText(parent, name, text, position, size)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Text = text
	label.Position = position
	label.Size = size
	label.BackgroundTransparency = 1
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Font = Enum.Font.SourceSans
	label.TextSize = 14
	label.Parent = parent
	return label
end

local function makeBox(parent, name, text, position, size)
	local box = Instance.new("TextBox")
	box.Name = name
	box.Text = text
	box.Position = position
	box.Size = size
	box.ClearTextOnFocus = false
	box.Font = Enum.Font.Code
	box.TextSize = 13
	box.BorderSizePixel = 0
	box.Parent = parent
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 6)
	padding.PaddingRight = UDim.new(0, 6)
	padding.Parent = box
	return box
end

local function makeButton(parent, name, text, position, size)
	local button = Instance.new("TextButton")
	button.Name = name
	button.Text = text
	button.Position = position
	button.Size = size
	button.Font = Enum.Font.SourceSansSemibold
	button.TextSize = 14
	button.BorderSizePixel = 0
	button.Parent = parent
	return button
end

function Ui.new(plugin, toolbarButton)
	local self = setmetatable({}, Ui)
	self.plugin = plugin
	self.toolbarButton = toolbarButton
	self.logs = {}
	self.connectCallbacks = {}
	self.disconnectCallbacks = {}
	self.undoCallbacks = {}
	local info = DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 360, 520, 280, 410)
	self.widget = plugin:CreateDockWidgetPluginGui("RobloxStudioBridge", info)
	self.widget.Title = "Roblox Studio Bridge 0.2.3"

	self.root = Instance.new("Frame")
	self.root.Name = "Root"
	self.root.Size = UDim2.fromScale(1, 1)
	self.root.BorderSizePixel = 0
	self.root.Parent = self.widget
	local bridgeTab = makeButton(self.root, "BridgeTab", "Connection", UDim2.fromOffset(12, 8), UDim2.new(0.5, -16, 0, 30))
	local mapTab = makeButton(self.root, "MapTab", "Map builder", UDim2.new(0.5, 4, 0, 8), UDim2.new(0.5, -16, 0, 30))
	local body = Instance.new("ScrollingFrame")
	body.Name = "Pages"
	body.Position = UDim2.fromOffset(0, 44)
	body.Size = UDim2.new(1, 0, 1, -44)
	body.ScrollBarThickness = 5
	body.ScrollingDirection = Enum.ScrollingDirection.Y
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.Parent = self.root
	local root = Instance.new("Frame")
	root.Name = "Bridge"
	root.BackgroundTransparency = 1
	root.Parent = body
	local maps = root:Clone()
	maps.Name = "Maps"
	maps.Visible = false
	maps.Parent = body
	-- A shared Studio dock can be shorter than the widget's requested minimum.
	local function resizePages()
		local height = math.max(366, body.AbsoluteSize.Y)
		body.CanvasSize = UDim2.fromOffset(0, height)
		root.Size = UDim2.new(1, 0, 0, height)
		maps.Size = root.Size
	end
	body:GetPropertyChangedSignal("AbsoluteSize"):Connect(resizePages)
	resizePages()
	bridgeTab:SetAttribute("SelectedTab", true)
	local function showMaps(enabled)
		if enabled and not maps:FindFirstChild("Preview") then
			self:setupMaps(maps)
		end
		root.Visible = not enabled
		maps.Visible = enabled
		body.CanvasPosition = Vector2.zero
		bridgeTab:SetAttribute("SelectedTab", not enabled)
		mapTab:SetAttribute("SelectedTab", enabled)
		self:applyTheme()
	end
	bridgeTab.Activated:Connect(function() showMaps(false) end)
	mapTab.Activated:Connect(function() showMaps(true) end)
	self.statusLabel = makeText(root, "Status", "Disconnected", UDim2.fromOffset(12, 10), UDim2.new(1, -24, 0, 26))
	makeText(root, "HostLabel", "Host", UDim2.fromOffset(12, 44), UDim2.new(1, -112, 0, 20))
	makeText(root, "PortLabel", "Port", UDim2.new(1, -82, 0, 44), UDim2.fromOffset(70, 20))
	self.hostBox = makeBox(root, "HostBox", plugin:GetSetting("host") or "127.0.0.1", UDim2.fromOffset(12, 68), UDim2.new(1, -104, 0, 28))
	self.portBox = makeBox(root, "PortBox", tostring(plugin:GetSetting("port") or 3765), UDim2.new(1, -82, 0, 68), UDim2.fromOffset(70, 28))
	makeText(root, "TokenLabel", "Token", UDim2.fromOffset(12, 104), UDim2.new(1, -24, 0, 20))
	self.tokenBox = makeBox(root, "TokenBox", "", UDim2.fromOffset(12, 128), UDim2.new(1, -24, 0, 28))
	self.connectionButton = makeButton(root, "Connection", "Connect", UDim2.fromOffset(12, 168), UDim2.new(0.5, -18, 0, 30))
	self.undoButton = makeButton(root, "Undo", "Undo", UDim2.new(0.5, 6, 0, 168), UDim2.new(0.5, -18, 0, 30))
	self.capturePermissionButton = makeButton(root, "CapturePermission", "Allow viewport capture", UDim2.fromOffset(12, 206), UDim2.new(1, -24, 0, 30))
	makeText(root, "Activity", "Activity", UDim2.fromOffset(12, 248), UDim2.new(1, -24, 0, 20))
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "LogScroll"
	scroll.Position = UDim2.fromOffset(12, 274)
	scroll.Size = UDim2.new(1, -24, 1, -286)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 4
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = root
	self.logScroll = scroll
	self.logBox = makeText(scroll, "LogBox", "", UDim2.new(), UDim2.new(1, -10, 0, 0))
	self.logBox.AutomaticSize = Enum.AutomaticSize.Y
	self.logBox.TextYAlignment = Enum.TextYAlignment.Top
	self.logBox.TextWrapped = true
	self.logBox.Font = Enum.Font.Code
	self.logBox.TextSize = 12

	self.connectionButton.MouseButton1Click:Connect(function()
		if self.connectionActive then
			for _, callback in ipairs(self.disconnectCallbacks) do
				callback()
			end
			return
		end
		local options = self:getConnectionOptions()
		for _, callback in ipairs(self.connectCallbacks) do
			if callback(options) then
				plugin:SetSetting("host", options.host)
				plugin:SetSetting("port", tonumber(options.port))
				self.tokenBox.Text = ""
			end
		end
	end)
	self.undoButton.MouseButton1Click:Connect(function()
		for _, callback in ipairs(self.undoCallbacks) do
			callback()
		end
	end)
	self.capturePermissionButton.MouseButton1Click:Connect(function()
		if self.requestingCapturePermission then return end
		self.requestingCapturePermission = true
		local ok, allowed = pcall(function()
			return game:GetService("StudioCaptureService"):RequestScreenshotPermissionAsync()
		end)
		self.requestingCapturePermission = false
		if self.destroyed then return end
		self:log(ok and (allowed and "Viewport capture permission granted" or "Viewport capture permission unavailable") or tostring(allowed))
	end)
	self.widget:GetPropertyChangedSignal("Enabled"):Connect(function()
		toolbarButton:SetActive(self.widget.Enabled)
	end)
	self.themeConnection = Studio.ThemeChanged:Connect(function()
		self:applyTheme()
	end)
	self:applyTheme()
	return self
end

local function frameMap(camera, pixels, plan)
	if pixels.X <= 0 or pixels.Y <= 0 then return end
	local view = CFrame.lookAt(plan.center, plan.center - Vector3.new(1, 0.9, 1.3))
	local vertical = math.tan(math.rad(camera.FieldOfView / 2))
	local horizontal = vertical * pixels.X / pixels.Y
	local distance = 0
	-- Fit all eight corners, including those nearest the camera in a narrow dock.
	for _, x in ipairs({ -1, 1 }) do
		for _, y in ipairs({ -1, 1 }) do
			for _, z in ipairs({ -1, 1 }) do
				local p = view:VectorToObjectSpace(plan.size * Vector3.new(x, y, z) / 2)
				distance = math.max(distance, p.Z + math.max(math.abs(p.X) / horizontal, math.abs(p.Y) / vertical))
			end
		end
	end
	camera.CFrame = view * CFrame.new(0, 0, distance * 1.08)
end

function Ui:setupMaps(page)
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Preview"
	viewport.Position = UDim2.fromOffset(12, 42)
	viewport.Size = UDim2.new(1, -24, 1, -254)
	viewport.BackgroundColor3 = Color3.fromRGB(28, 38, 53)
	viewport.BorderSizePixel = 0
	viewport.Ambient = Color3.fromRGB(155, 168, 183)
	viewport.LightColor = Color3.fromRGB(255, 242, 218)
	viewport.LightDirection = Vector3.new(-0.25, -1, -0.5)
	viewport.Parent = page
	local camera = Instance.new("Camera")
	camera.FieldOfView = 35
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	local function row(y)
		return UDim2.new(0, 12, 1, y)
	end
	local summary = makeText(page, "Summary", "", row(-208), UDim2.new(1, -24, 0, 22))
	local inputs = {}
	for index, label in ipairs({ "Center X", "Base Y", "Center Z" }) do
		local x = (index - 1) / 3
		local offset = 12 - x * 18
		makeText(page, label, label, UDim2.new(x, offset, 1, -182), UDim2.new(1 / 3, -12, 0, 18))
		inputs[index] = makeBox(page, label .. "Box", index == 3 and "-64" or "0",
			UDim2.new(x, offset, 1, -162), UDim2.new(1 / 3, -12, 0, 26))
	end
	local aim = makeButton(page, "Aim", "Use view center", row(-128), UDim2.new(0.5, -16, 0, 28))
	local rotate = makeButton(page, "Rotate", "Rotate 90°", UDim2.new(0.5, 4, 1, -128), UDim2.new(0.5, -16, 0, 28))
	local build = makeButton(page, "Build", "Build in MapDrafts", row(-92), UDim2.new(1, -24, 0, 32))
	local feedback = makeText(page, "Feedback", "", row(-54), UDim2.new(1, -24, 0, 50))
	feedback.TextWrapped = true
	feedback.TextYAlignment = Enum.TextYAlignment.Top

	local selected, turns = 1, 0
	local buttons = {}
	local preview, plan
	local function refresh()
		for index, button in ipairs(buttons) do
			button:SetAttribute("SelectedTab", index == selected)
		end
		plan = MapStarters.plan(MapStarters.templates[selected], turns, Vector3.zero)
		local draft = SceneApplier.apply(plan.spec, true)
		if preview then preview:Destroy() end
		preview = MapStarters.preview(plan)
		preview.Parent = viewport
		frameMap(camera, viewport.AbsoluteSize, plan)
		summary.Text = ("%d x %d studs, %d parts, %d°"):format(plan.size.X, plan.size.Z, plan.partCount, turns * 90)
		feedback.Text = "Preview only. Build " .. draft.mapName .. " on a clear, flat surface."
		self:applyTheme()
	end
	for index, template in ipairs(MapStarters.templates) do
		local x = (index - 1) / #MapStarters.templates
		local button = makeButton(page, template.name, template.name, UDim2.new(x, 12 - x * 18, 0, 4), UDim2.new(1 / 3, -12, 0, 30))
		buttons[index] = button
		button.Activated:Connect(function()
			selected = index
			refresh()
		end)
	end
	viewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if plan then frameMap(camera, viewport.AbsoluteSize, plan) end
	end)
	rotate.Activated:Connect(function()
		turns = (turns + 1) % 4
		refresh()
	end)
	aim.Activated:Connect(function()
		local view = workspace.CurrentCamera
		if not view then return end
		local ray = view:ViewportPointToRay(view.ViewportSize.X / 2, view.ViewportSize.Y / 2)
		local hit = workspace:Raycast(ray.Origin, ray.Direction * 4096)
		if not hit or hit.Normal.Y < 0.95 then
			feedback.Text = "Aim at a flat surface in the Studio viewport and try again."
			return
		end
		inputs[1].Text = tostring(math.round(hit.Position.X))
		inputs[2].Text = tostring(math.ceil(hit.Position.Y * 10) / 10)
		inputs[3].Text = tostring(math.round(hit.Position.Z))
		feedback.Text = "Center updated. Check the coordinates before building."
	end)
	build.Activated:Connect(function()
		local x, y, z = tonumber(inputs[1].Text), tonumber(inputs[2].Text), tonumber(inputs[3].Text)
		if not (x and y and z) then
			feedback.Text = "Enter a number for each coordinate."
			return
		end
		local placement
		local ok, result = pcall(function()
			placement = MapStarters.plan(MapStarters.templates[selected], turns, Vector3.new(x, y, z))
			return self.buildMap(placement)
		end)
		if not ok then
			feedback.Text = tostring(result)
			return
		end
		self:log("Built " .. result.mapRootPath)
		local validation = result.validation
		if not validation.ok or #validation.warnings > 0 then
			local issue = validation.errors[1] or validation.warnings[1]
			self:log(issue)
			feedback.Text = "Built with issues. See Activity or use Studio Undo."
		else
			feedback.Text = "Built " .. placement.spec.mapName .. " in MapDrafts. Geometry checked. Use Studio Undo to revert."
		end
		local view = workspace.CurrentCamera
		if view then
			frameMap(view, view.ViewportSize, placement)
			view.Focus = CFrame.new(placement.center)
		end
	end)
	refresh()
end

function Ui:onBuildMap(callback)
	self.buildMap = callback
end

function Ui:applyTheme()
	local theme = Studio.Theme
	self.root.BackgroundColor3 = theme:GetColor(Enum.StudioStyleGuideColor.MainBackground)
	for _, child in ipairs(self.root:GetDescendants()) do
		if child:IsA("TextLabel") then
			child.TextColor3 = theme:GetColor(Enum.StudioStyleGuideColor.MainText)
		elseif child:IsA("TextBox") then
			child.TextColor3 = theme:GetColor(Enum.StudioStyleGuideColor.MainText)
			child.BackgroundColor3 = theme:GetColor(Enum.StudioStyleGuideColor.InputFieldBackground)
			child.BorderColor3 = theme:GetColor(Enum.StudioStyleGuideColor.Border)
			child.BorderSizePixel = 1
		elseif child:IsA("TextButton") and child:GetAttribute("SelectedTab") then
			child.TextColor3 = Color3.new(1, 1, 1)
			child.BackgroundColor3 = Color3.fromRGB(18, 98, 143)
			child.BorderSizePixel = 0
		elseif child:IsA("TextButton") then
			child.TextColor3 = theme:GetColor(Enum.StudioStyleGuideColor.MainText)
			child.BackgroundColor3 = theme:GetColor(Enum.StudioStyleGuideColor.Button)
			child.BorderColor3 = theme:GetColor(Enum.StudioStyleGuideColor.Border)
			child.BorderSizePixel = 1
		end
	end
end

function Ui:toggle()
	self.widget.Enabled = not self.widget.Enabled
end

function Ui:setStatus(status)
	self.statusLabel.Text = tostring(status)
	self.connectionActive = status == "Connected" or status == "Connecting" or status == "Reconnecting"
	self.connectionButton.Text = self.connectionActive and "Disconnect" or "Connect"
	for _, box in ipairs({ self.hostBox, self.portBox, self.tokenBox }) do
		box.TextEditable = not self.connectionActive
	end
end

function Ui:log(line)
	local scroll = self.logScroll
	local atBottom = scroll.CanvasPosition.Y + scroll.AbsoluteWindowSize.Y >= scroll.AbsoluteCanvasSize.Y - 20
	table.insert(self.logs, os.date("%H:%M:%S") .. " " .. tostring(line))
	while #self.logs > 100 do
		table.remove(self.logs, 1)
	end
	self.logBox.Text = table.concat(self.logs, "\n")
	if atBottom then
		task.defer(function()
			if not self.destroyed then
				scroll.CanvasPosition = Vector2.new(0, math.max(0, scroll.AbsoluteCanvasSize.Y - scroll.AbsoluteWindowSize.Y))
			end
		end)
	end
end

function Ui:getLogs(lines)
	local count = math.clamp(math.floor(tonumber(lines) or 100), 0, #self.logs)
	local output = {}
	for index = #self.logs - count + 1, #self.logs do
		table.insert(output, self.logs[index])
	end
	return output
end

function Ui:getConnectionOptions()
	return { host = self.hostBox.Text, port = self.portBox.Text, token = self.tokenBox.Text }
end

function Ui:onConnect(callback)
	table.insert(self.connectCallbacks, callback)
end

function Ui:onDisconnect(callback)
	table.insert(self.disconnectCallbacks, callback)
end

function Ui:onUndo(callback)
	table.insert(self.undoCallbacks, callback)
end

function Ui:destroy()
	self.destroyed = true
	self.themeConnection:Disconnect()
	self.widget:Destroy()
end

return Ui
