local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local datetime = require("@lune/datetime")
require("./test-viewport-capture")

local requestHandler
local guid = 0
roblox.implementMethod("HttpService", "JSONEncode", function(_, value)
	return serde.encode("json", value)
end)
roblox.implementMethod("HttpService", "JSONDecode", function(_, value)
	return serde.decode("json", value)
end)
roblox.implementMethod("HttpService", "GenerateGUID", function()
	guid += 1
	return "test-session-" .. guid
end)
roblox.implementMethod("HttpService", "RequestAsync", function(_, options)
	return requestHandler(options)
end)

local roots = roblox.deserializeModel(fs.readFile("dist/RobloxStudioBridge.rbxm"))
local pluginModel = roots[1]
assert(#roots == 1 and pluginModel.ClassName == "Script" and pluginModel.Name == "RobloxStudioBridge",
	"Expected one RobloxStudioBridge entry Script")
assert(pluginModel.Source:match("%S"), "The packaged plugin has an empty entry Script")
assert(pluginModel.Source == fs.readFile("plugin/src/init.server.lua"), "Packaged entry Script differs from source")
local pluginSources = pluginModel:GetDescendants()
table.insert(pluginSources, pluginModel)
for _, object in ipairs(pluginSources) do
	if object:IsA("LuaSourceContainer") then
		luau.compile(object.Source)
	end
end

local function fixture(fixedTime)
	local game = roblox.Instance.new("DataModel")
	game.PlaceId = 0
	local modules = {}
	local threads = {}
	local waits = {}
	local tasks = {
		spawn = function(callback)
			local thread = coroutine.create(callback)
			table.insert(threads, thread)
			local ok, err = coroutine.resume(thread)
			assert(ok, err)
		end,
		wait = function(delay)
			table.insert(waits, delay)
			coroutine.yield()
		end,
	}
	local function loadModule(module)
		if not modules[module] then
			modules[module] = luau.load(module.Source, {
				debugName = module.Name,
				environment = {
					game = game,
					workspace = game:GetService("Workspace"),
					script = module,
					require = loadModule,
					task = tasks,
					os = if fixedTime then { date = function(format) return os.date(format, fixedTime) end } else os,
					settings = function() return { Studio = {} } end,
					DateTime = {
						now = function() return { UnixTimestampMillis = datetime.now().unixTimestampMillis } end,
						fromIsoDate = function(value)
							return { UnixTimestampMillis = datetime.fromRfc3339(value).unixTimestampMillis }
						end,
					},
					Instance = roblox.Instance,
					Vector3 = roblox.Vector3,
					Vector2 = roblox.Vector2,
					CFrame = roblox.CFrame,
					Color3 = roblox.Color3,
					Enum = roblox.Enum,
					UDim2 = roblox.UDim2,
					UDim = roblox.UDim,
					OverlapParams = { new = function() return {} end },
				},
			})()
		end
		return modules[module]
	end
	return {
		game = game,
		threads = threads,
		waits = waits,
		load = function(name) return loadModule(pluginModel.Bridge[name]) end,
	}
end

local passed = 0
local function test(name, callback)
	callback()
	passed += 1
	print("PASS " .. name)
end

local function scene(name, instances)
	return {
		mapName = name,
		style = "modern",
		layout = { grounding = { mode = "manual", groundY = 17, clearance = 0.1 } },
		instances = instances,
	}
end

test("nested parents resolve even when children are declared first", function()
	local f = fixture()
	local result = f.load("SceneApplier").apply(scene("Nested", {
		{ className = "Part", name = "Wall", parentPath = "$MAP_ROOT/Buildings/Cabin", properties = {} },
		{ className = "Model", name = "Cabin", parentPath = "$MAP_ROOT/Buildings", properties = {} },
		{ className = "Folder", name = "Buildings", properties = {} },
	}), false)
	local root = f.load("InstanceSerializer").resolve(result.mapRootPath)
	assert(root.Buildings.Cabin.Wall:IsA("Part"))
end)

test("missing and cyclic parents fail explicitly", function()
	local f = fixture()
	local ok, err = pcall(f.load("SceneApplier").apply, scene("Cycle", {
		{ className = "Part", name = "EarlierPart" },
		{ className = "Folder", name = "A", parentPath = "$MAP_ROOT/B" },
		{ className = "Folder", name = "B", parentPath = "$MAP_ROOT/A" },
	}), false)
	assert(not ok and string.find(tostring(err), "Missing or cyclic parent path", 1, true))
	assert(#f.game:GetService("Workspace").MapDrafts:GetChildren() == 0)
end)

test("CFrame wins over conflicting Position in grounded and ungrounded scenes", function()
	for _, mode in ipairs({ "manual", "none" }) do
		local f = fixture()
		local spec = scene("ConflictingPosition", {
			{ className = "Part", name = "Floor", properties = {
				Size = { type = "Vector3", value = { 4, 2, 4 } },
				Position = { type = "Vector3", value = { -100, -100, -100 } },
				CFrame = { type = "CFrame", value = { 9, -8, 4 } },
			} },
		})
		spec.layout.grounding.mode = mode
		local result = f.load("SceneApplier").apply(spec, false)
		local floor = f.load("InstanceSerializer").resolve(result.mapRootPath).Floor
		assert(math.abs(floor.CFrame.Position.X - 9) < 0.001)
		assert(math.abs(floor.CFrame.Position.Y - (mode == "manual" and 18.1 or -8)) < 0.001)
	end
end)

test("grounding CFrame parts preserves rotation and oriented bottom height", function()
	local f = fixture()
	local rotation = roblox.CFrame.Angles(0, 0, math.rad(30))
	local frame = roblox.CFrame.new(9, -8, 4) * rotation
	local result = f.load("SceneApplier").apply(scene("Rotated", {
		{ className = "Part", name = "Ramp", properties = {
			Anchored = true,
			Size = { type = "Vector3", value = { 12, 2, 4 } },
			CFrame = { type = "CFrame", value = { frame:GetComponents() } },
		} },
	}), false)
	local root = f.load("InstanceSerializer").resolve(result.mapRootPath)
	local ramp = root.Ramp
	local halfHeight = (math.abs(ramp.CFrame.RightVector.Y) * 12 + math.abs(ramp.CFrame.UpVector.Y) * 2) / 2
	assert(math.abs(ramp.CFrame.Position.Y - halfHeight - 17.1) < 0.001)
	assert((ramp.CFrame.RightVector - rotation.RightVector).Magnitude < 0.001)
	assert(math.abs(ramp.CFrame.Position.X - 9) < 0.001)
end)

test("starter previews stay out of Workspace and match each placed rotation", function()
	local f = fixture(946684800)
	local starters = f.load("MapStarters")
	local applier = f.load("SceneApplier")
	local resolve = f.load("InstanceSerializer").resolve
	local router = f.load("CommandRouter").new({ GetSetting = function() return false end }, { log = function() end })
	for index, template in ipairs(starters.templates) do
		for turns = 0, 3 do
			local center = roblox.Vector3.new(index * 120, 8, turns * 120)
			local before = #f.game:GetService("Workspace"):GetDescendants()
			local plan = starters.plan(template, turns, center)
			local preview = starters.preview(plan)
			local spec = router:handle("map_get_starter", {
				template = template.name, rotation = turns * 90, origin = { center.X, center.Y, center.Z },
			})
			assert(spec.rootPath == "Workspace/MapDrafts" and not spec.scripts and not spec.terrain)
			assert(#preview:GetChildren() == plan.partCount)
			assert(#f.game:GetService("Workspace"):GetDescendants() == before)
			local result = applier.apply(spec, false)
			local suffix = turns == 0 and "" or "_" .. (turns + 1)
			assert(result.mapRootPath == "Workspace/MapDrafts/" .. template.name .. "_20000101T000000Z" .. suffix)
			local root = resolve(result.mapRootPath)
			local parts = 0
			local minimum, maximum
			for _, object in ipairs(root:GetDescendants()) do
				if object:IsA("BasePart") then
					parts += 1
					local sample = preview:FindFirstChild(object.Name)
					assert(sample and object.Anchored and object.Parent:IsA("Model"))
					assert(sample.Size == object.Size and sample.Color == object.Color and sample.Material == object.Material)
					if object:IsA("SpawnLocation") then
						assert(sample.CFrame == object.CFrame)
					else
						assert(sample.Position == object.Position)
					end
					local position = object:IsA("SpawnLocation") and object.CFrame.Position or object.Position
					local low, high = position - object.Size / 2, position + object.Size / 2
					minimum = if minimum then minimum:Min(low) else low
					maximum = if maximum then maximum:Max(high) else high
				end
			end
			assert(parts == plan.partCount)
			assert((minimum.X + maximum.X) / 2 == center.X and (minimum.Z + maximum.Z) / 2 == center.Z)
			assert(minimum.Y == center.Y)
			if template.name == "Harbor" then
				local offsets = { { 32, -29 }, { -29, -32 }, { -32, 29 }, { 29, 32 } }
				local expected = offsets[turns + 1]
				assert(root.Lighthouse.LighthouseCap.Position == center + roblox.Vector3.new(expected[1], 34, expected[2]))
			end
			local validation = applier.validate({ rootPath = result.mapRootPath, strictGeometry = false })
			assert(validation.ok and validation.spawnCount == (template.name == "Arena" and 2 or 1))
			preview:Destroy()
		end
	end
end)

test("starter bounds rotate exactly and invalid requests never create a draft", function()
	local f = fixture()
	local starters = f.load("MapStarters")
	local origin = roblox.Vector3.new(12, 0, -20)
	local first = starters.plan(starters.templates[1], 0, origin)
	local turned = starters.plan(starters.templates[1], 1, origin)
	assert(turned.size.X == first.size.Z and turned.size.Z == first.size.X)
	assert(turned.center.Y == turned.size.Y / 2)
	for _, args in ipairs({
		{ template = "Unknown", rotation = 0, origin = { 0, 0, 0 } },
		{ template = "Arena", rotation = 45, origin = { 0, 0, 0 } },
		{ template = "Harbor", rotation = 90, origin = { 1, 2 } },
		{ template = "Sky Run", rotation = 0, origin = { 0, 0, 10001 } },
		{ template = "Sky Run", rotation = 0, origin = { math.huge, 0, 0 } },
	}) do
		assert(not pcall(starters.getSpec, args))
	end
	assert(not f.game:GetService("Workspace"):FindFirstChild("MapDrafts"))
end)

test("the panel checks placement, dry-runs the translated spec and handles Undo failures", function()
	local f = fixture()
	local router = f.load("CommandRouter")
	local starters = f.load("MapStarters")
	local plan = starters.plan(starters.templates[2], 1, roblox.Vector3.new(70, 0, 40))
	local editing, occupied, busy = false, true, true
	local calls = {}
	roblox.implementMethod("RunService", "IsEdit", function() return editing end)
	roblox.implementMethod("Workspace", "GetPartBoundsInBox", function(_, frame, size, params)
		assert(frame.Position == plan.center and params.MaxParts == 1)
		assert((size - plan.size).Magnitude < 0.05)
		return occupied and { { Name = "ExistingBuild" } } or {}
	end)
	roblox.implementMethod("ChangeHistoryService", "TryBeginRecording", function()
		if busy then return nil end
		table.insert(calls, "begin")
		return "test-build"
	end)
	local function blocked(reason)
		local ok, err = pcall(router.buildStarter, router, plan)
		assert(not ok and tostring(err):find(reason, 1, true), tostring(err))
		assert(not f.game:GetService("Workspace"):FindFirstChild("MapDrafts"))
	end
	blocked("playtest")
	editing = true
	blocked("occupied")
	occupied = false
	blocked("Undo is busy")
	busy = false
	local applier = f.load("SceneApplier")
	roblox.implementMethod("ChangeHistoryService", "FinishRecording", function(_, recording, operation)
		assert(recording == "test-build")
		table.insert(calls, operation.Name)
		if operation == roblox.Enum.FinishRecordingOperation.Commit then error("Commit rejected") end
	end)
	local apply = applier.apply
	local reject = true
	applier.apply = function(spec, dryRun)
		assert(spec == plan.spec)
		table.insert(calls, dryRun and "dry" or "apply")
		if reject then error("Invalid draft") end
		return apply(spec, dryRun)
	end
	applier.validate = function() return { ok = true } end
	blocked("Invalid draft")
	assert(table.concat(calls, ",") == "dry")
	reject = false
	table.clear(calls)
	local ok, err = pcall(router.buildStarter, router, plan)
	assert(not ok and tostring(err):find("Undo recording failed", 1, true), tostring(err))
	assert(table.concat(calls, ",") == "dry,begin,apply,Commit,Cancel", table.concat(calls, ","))
end)

local function transportFixture()
	local f = fixture()
	local ui = { logs = {}, status = "Disconnected" }
	function ui:setStatus(value) self.status = value end
	function ui:log(value) table.insert(self.logs, value) end
	local router = { calls = 0 }
	function router:handle()
		self.calls += 1
		return false
	end
	local transport = f.load("HttpTransport").new({}, router, ui)
	return f, transport, ui, router
end

local token = "test-only-token-not-a-credential"
local function success(body)
	return { Success = true, StatusCode = 200, Body = serde.encode("json", body or {}) }
end

test("transport validates hosts and integer ports without starting requests", function()
	local f, transport = transportFixture()
	for _, host in ipairs({ "example.com", "127.0.0.1.evil", "0.0.0.0" }) do
		assert(not transport:start({ host = host, port = 3765, token = token }))
	end
	for _, port in ipairs({ "bad", "3765.5", "65536" }) do
		assert(not transport:start({ host = "127.0.0.1", port = port, token = token }))
	end
	assert(#f.threads == 0)
end)

test("disconnect discards an in-flight poll before it can edit Studio", function()
	local f, transport, ui, router = transportFixture()
	requestHandler = function(options)
		assert(options.Method == "POST" and not string.find(options.Url, token, 1, true))
		local body = serde.decode("json", options.Body)
		assert(body.token == token)
		if string.find(options.Url, "/plugin/poll", 1, true) then
			coroutine.yield()
			return success({ command = { id = "late", name = "studio_create_instance" } })
		end
		return success()
	end
	assert(transport:start({ host = "127.0.0.1", port = 3765, token = token }))
	assert(ui.status == "Connected")
	transport:stop()
	assert(coroutine.resume(f.threads[1]))
	assert(router.calls == 0 and ui.status == "Disconnected")
end)

test("result delivery retries without re-executing an edit", function()
	local f, transport, ui, router = transportFixture()
	local polls, results = 0, 0
	requestHandler = function(options)
		if string.find(options.Url, "/plugin/poll", 1, true) then
			polls += 1
			if polls > 1 then coroutine.yield() end
			return success({ command = { id = "once", name = "studio_ping" } })
		elseif string.find(options.Url, "/plugin/result", 1, true) then
			results += 1
			local body = serde.decode("json", options.Body)
			assert(body.ok == true and body.result == false and body.error == nil)
			if results <= 4 then return { Success = false, StatusCode = 503, StatusMessage = "Unavailable" } end
		end
		return success()
	end
	transport:start({ host = "localhost", port = 3765, token = token })
	assert(router.calls == 1 and results == 1, tostring(router.calls) .. "/" .. tostring(results) .. " " .. table.concat(ui.logs, "; "))
	for _ = 1, 4 do assert(coroutine.resume(f.threads[1])) end
	assert(router.calls == 1 and results == 5)
	transport:stop()
	assert(coroutine.resume(f.threads[1]))
end)

test("place changes discard commands returned by an in-flight poll", function()
	local f, transport, ui, router = transportFixture()
	local originalClientId = transport.clientId
	requestHandler = function(options)
		if string.find(options.Url, "/plugin/poll", 1, true) then
			f.game.PlaceId = 123
			return success({ command = { id = "wrong-place", name = "studio_create_instance" } })
		end
		return success()
	end
	transport:start({ host = "127.0.0.1", port = 3765, token = token })
	assert(router.calls == 0 and transport.session == nil and ui.status == "Place changed")
	assert(transport.clientId ~= originalClientId)
	local registeredClientId
	requestHandler = function(options)
		if string.find(options.Url, "/plugin/register", 1, true) then
			registeredClientId = serde.decode("json", options.Body).clientId
		else
			transport:stop()
		end
		return success()
	end
	transport:start({ host = "127.0.0.1", port = 3765, token = token })
	assert(registeredClientId ~= originalClientId and registeredClientId == transport.clientId)
end)

test("grounding and zone failures leave no partial draft", function()
	for _, failure in ipairs({ "grounding", "zone" }) do
		local f = fixture()
		local spec = scene("BadInput", {})
		if failure == "grounding" then
			spec.instances = { { className = "Part", name = "BadFrame", properties = { CFrame = { type = "Unsupported", value = {} } } } }
		else
			spec.layout.grounding.mode = "none"
			spec.zones = { { name = "BadZone", kind = "spawn", position = { type = "Unsupported", value = {} }, size = { type = "Vector3", value = { 4, 1, 4 } } } }
		end
		local ok = pcall(f.load("SceneApplier").apply, spec, false)
		assert(not ok)
		assert(#f.game:GetService("Workspace").MapDrafts:GetChildren() == 0)
	end
end)

test("retrying the same spec after failed apply does not ground it twice", function()
	local f = fixture()
	local spec = scene("RetryGrounding", {
		{ className = "Part", name = "Floor", properties = {
			Size = { type = "Vector3", value = { 4, 2, 4 } },
			CFrame = { type = "CFrame", value = { 9, -8, 4 } },
		} },
		{ className = "Part", name = "Blocked", parentPath = "$MAP_ROOT/Missing" },
	})
	assert(not pcall(f.load("SceneApplier").apply, spec, false))
	table.remove(spec.instances, 2)
	local result = f.load("SceneApplier").apply(spec, false)
	local floor = f.load("InstanceSerializer").resolve(result.mapRootPath).Floor
	assert(math.abs(floor.CFrame.Position.Y - 18.1) < 0.001)
end)

test("a place changed while disconnected gets a new identity on reconnect", function()
	local f, transport, _, router = transportFixture()
	requestHandler = function(options)
		if string.find(options.Url, "/plugin/poll", 1, true) then coroutine.yield() end
		return success()
	end
	transport:start({ host = "127.0.0.1", port = 3765, token = token })
	local previousClientId = transport.clientId
	transport:stop()
	f.game.PlaceId = 456
	local registeredClientId
	requestHandler = function(options)
		if string.find(options.Url, "/plugin/register", 1, true) then
			registeredClientId = serde.decode("json", options.Body).clientId
		else
			transport:stop()
		end
		return success()
	end
	transport:start({ host = "127.0.0.1", port = 3765, token = token })
	assert(registeredClientId ~= previousClientId and registeredClientId == transport.clientId)
	assert(transport.clientPlaceId == 456)
	assert(coroutine.resume(f.threads[1]))
	assert(router.calls == 0)
end)

test("expired commands never reach the router", function()
	local _, transport, _, router = transportFixture()
	local sent
	requestHandler = function(options)
		if string.find(options.Url, "/plugin/poll", 1, true) then
			return success({ command = { id = "old", name = "studio_create_instance", expiresAt = "2020-01-01T00:00:00Z" } })
		elseif string.find(options.Url, "/plugin/result", 1, true) then
			sent = serde.decode("json", options.Body)
			transport:stop()
		end
		return success()
	end
	transport:start({ host = "127.0.0.1", port = 3765, token = token })
	assert(router.calls == 0 and sent.ok == false and string.find(sent.error, "expired"))
end)

test("a restarted bridge causes re-registration before polling again", function()
	local f, transport, ui = transportFixture()
	local registrations = 0
	requestHandler = function(options)
		if string.find(options.Url, "/plugin/register", 1, true) then
			registrations += 1
		elseif registrations == 1 then
			return { Success = false, StatusCode = 409, StatusMessage = "Register first" }
		else
			transport:stop()
		end
		return success()
	end
	transport:start({ host = "127.0.0.1", port = 3765, token = token })
	assert(ui.status == "Reconnecting" and registrations == 1)
	assert(coroutine.resume(f.threads[1]))
	assert(registrations == 2 and ui.status == "Disconnected")
end)

test("model exports reject managed containers and unrelated roots", function()
	local f = fixture()
	local serializer = f.load("InstanceSerializer")
	local exporter = f.load("ModelExporter")
	for _, path in ipairs({ "Workspace/MapDrafts", "Workspace/Builds", "Workspace/AI_Generated" }) do
		serializer.ensureFolder(path)
		local ok, err = pcall(exporter.export, { rootPath = path })
		assert(not ok and string.find(tostring(err), "specific map", 1, true))
	end
	assert(not pcall(exporter.export, { rootPath = "Workspace" }))
end)

print(string.format("%d plugin behavior tests passed", passed))
