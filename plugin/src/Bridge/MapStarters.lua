local Serializer = require(script.Parent.InstanceSerializer)
local Safety = require(script.Parent.Safety)

local MapStarters = {}

local slate = Color3.fromRGB(46, 61, 77)
local chalk = Color3.fromRGB(232, 224, 192)
local blue = Color3.fromRGB(33, 146, 171)
local coral = Color3.fromRGB(218, 82, 58)
local amber = Color3.fromRGB(255, 190, 64)
local oak = Color3.fromRGB(164, 111, 69)

local function skyRun(part, spawn)
	part("Launch", "Deck", 0, 1, 36, 18, 2, 14, slate)
	spawn("Launch", 0, 2, 36, blue)
	local route = { { -4, 23 }, { -9, 14 }, { -5, 5 }, { 5, -5 }, { 9, -14 }, { 4, -23 } }
	for i, point in ipairs(route) do
		local x, z = point[1], point[2]
		local width = (i == 3 or i == 4) and 12 or 8
		local top = 2 + i * 1.5
		local group = "Island" .. i
		part(group, "Keel", x, top - 2, z, width - 2, 2, 5, slate, "Metal")
		part(group, "Platform", x, top - 0.5, z, width, 1, 7, width == 12 and blue or chalk)
		part(group, "Direction", x, top + 0.05, z - 2.5, 4, 0.1, 0.6, amber, "Neon")
	end
	part("Finish", "Deck", 0, 11.5, -36, 18, 2, 14, coral)
	for _, x in ipairs({ -6, 6 }) do
		part("Finish", "Column" .. x, x, 17.5, -36, 1.5, 10, 1.5, slate, "Metal")
	end
	part("Finish", "Beacon", 0, 23.25, -36, 13.5, 1.5, 1.5, amber, "Neon")
end

local function arena(part, spawn)
	part("Court", "Floor", 0, 1, 0, 80, 2, 72, slate)
	part("Crossing", "UpperDeck", 0, 9, 0, 32, 2, 10, chalk)
	for _, sign in ipairs({ -1, 1 }) do
		local side = sign == 1 and "South" or "North"
		local color = sign == 1 and coral or blue
		spawn(side, 0, 2, sign * 28, color, sign == -1)
		part(side, "BackWall", 0, 6, sign * 35, 80, 8, 2, color)
		part(side, "SideWall", sign * 39, 4, 0, 2, 4, 68, chalk)
		part(side, "Shield", 0, 4, sign * 21, 12, 4, 2, color)
		for _, x in ipairs({ -20, 20 }) do
			part(side, "Cover" .. x, x, 4.5, sign * 16, 10, 5, 3, chalk)
			part(side, "Flank" .. x, x + sign * 3.5, 4.5, sign * 11, 3, 5, 7, color)
		end
		local approach = sign == 1 and "East" or "West"
		part(approach, "Pier", sign * 13, 5, 0, 3, 6, 10, color)
		for step = 1, 8 do
			part(approach, "Stair" .. step, sign * (33 - step * 2), 2 + step / 2, 0, 2, step, 10, color)
		end
	end
end

local function harbor(part, spawn)
	part("Quay", "Promenade", 0, 1.5, -19, 84, 3, 38, chalk, "Cobblestone")
	part("Marina", "Water", 0, 0.5, 19, 84, 1, 38, blue, "Glass")
	part("Marina", "Pier", 0, 2.5, 18, 12, 1, 36, oak, "WoodPlanks")
	spawn("Marina", 0, 3, 30, amber)
	for _, sign in ipairs({ -1, 1 }) do
		part("Marina", "Jetty" .. sign, sign * 19, 2.5, 16, 26, 1, 8, oak, "WoodPlanks")
		for _, z in ipairs({ 3, 10, 22, 34 }) do
			part("Marina", ("Bollard%d_%d"):format(sign, z), sign * 6.5, 3, z, 1, 4, 1, slate, "Metal")
		end
		local group = sign == 1 and "FishMarket" or "FruitMarket"
		local x = sign * 14
		for _, dx in ipairs({ -7, 7 }) do
			for _, dz in ipairs({ -5, 5 }) do
				part(group, ("Post%d_%d"):format(dx, dz), x + dx, 8, -20 + dz, 1, 10, 1, oak, "Wood")
			end
		end
		part(group, "Counter", x, 4.5, -16, 12, 3, 2, oak, "WoodPlanks")
		for strip = -4, 4 do
			local color = sign == 1 and blue or coral
			part(group, "Awning" .. strip, x + 2 * strip, 13.5, -20, 2, 1, 15, strip % 2 == 0 and color or chalk, "Fabric")
		end
	end
	for tier = 1, 4 do
		part("Lighthouse", "Band" .. tier, 32, tier * 6, -29, 10, 6, 10, tier % 2 == 0 and coral or chalk)
	end
	part("Lighthouse", "Gallery", 32, 27.5, -29, 13, 1, 13, slate, "Metal")
	part("Lighthouse", "Lantern", 32, 30.5, -29, 7, 5, 7, amber, "Neon")
	part("Lighthouse", "Cap", 32, 34, -29, 11, 2, 11, slate, "Metal")
end

MapStarters.templates = {
	{ name = "Sky Run", kind = "obby", draw = skyRun },
	{ name = "Arena", kind = "arena", draw = arena },
	{ name = "Harbor", kind = "hub", draw = harbor },
}

function MapStarters.plan(template, turns, origin)
	if not (math.abs(origin.X) <= 10000 and math.abs(origin.Y) <= 10000 and math.abs(origin.Z) <= 10000) then
		error("Use coordinates between -10000 and 10000 studs.", 0)
	end
	local groups = {}
	local instances = {}
	local rotation = CFrame.Angles(0, math.rad(90 * turns), 0)
	local minimum, maximum
	local partCount = 0

	local function part(group, name, x, y, z, width, height, depth, color, material)
		if not groups[group] then
			groups[group] = true
			table.insert(instances, { name = group, className = "Model" })
		end
		for _ = 1, turns do
			x, z = z, -x
		end
		local position = Vector3.new(x, y, z)
		local size = if turns % 2 == 0 then Vector3.new(width, height, depth) else Vector3.new(depth, height, width)
		local low, high = position - size / 2, position + size / 2
		minimum = if minimum then minimum:Min(low) else low
		maximum = if maximum then maximum:Max(high) else high
		local item = {
			name = group .. name,
			className = "Part",
			parentPath = "$MAP_ROOT/" .. group,
			properties = {
				Anchored = true,
				Position = Serializer.serialize(position + origin),
				Size = Serializer.serialize(size),
				Color = Serializer.serialize(color),
				Material = { type = "Enum", value = "Enum.Material." .. (material or "Concrete") },
			},
		}
		table.insert(instances, item)
		partCount += 1
		return item
	end

	local function spawn(group, x, surface, z, color, reverse)
		local item = part(group, "Spawn", x, surface + 0.5, z, 6, 1, 6, color, "SmoothPlastic")
		item.className = "SpawnLocation"
		item.properties.Neutral = true
		local position = Serializer.deserialize(item.properties.Position)
		item.properties.Position = nil
		item.properties.CFrame = Serializer.serialize(CFrame.new(position) * rotation * CFrame.Angles(0, reverse and math.pi or 0, 0))
	end

	template.draw(part, spawn)
	return {
		spec = {
			mapName = template.name,
			style = template.kind == "obby" and "obby" or "lowpoly",
			rootPath = Safety.GeneratedRoot,
			layout = { kind = template.kind, grounding = { mode = "manual", groundY = origin.Y, clearance = 0 } },
			instances = instances,
		},
		center = origin + (minimum + maximum) / 2,
		size = maximum - minimum,
		partCount = partCount,
	}
end

function MapStarters.getSpec(args)
	local origin = args.origin
	local rotation = args.rotation
	assert(type(origin) == "table" and #origin == 3 and type(origin[1]) == "number"
		and type(origin[2]) == "number" and type(origin[3]) == "number", "Expected [centerX, baseY, centerZ]")
	assert(rotation == 0 or rotation == 90 or rotation == 180 or rotation == 270, "Expected a quarter turn")
	for _, template in ipairs(MapStarters.templates) do
		if template.name == args.template then
			return MapStarters.plan(template, rotation / 90, Vector3.new(origin[1], origin[2], origin[3])).spec
		end
	end
	error("Unknown map template", 0)
end

function MapStarters.preview(plan)
	local model = Instance.new("Model")
	model.Name = plan.spec.mapName
	for _, item in ipairs(plan.spec.instances) do
		if item.properties then
			local part = Instance.new(item.className)
			part.Name = item.name
			Serializer.writeProperties(part, item.properties)
			part.Parent = model
		end
	end
	return model
end

return MapStarters
