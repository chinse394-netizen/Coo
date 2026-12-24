local run = function(func)
	local suc, err = pcall(function()
		if setthreadidentity then setthreadidentity(8) end
		if setidentity then setidentity(8) end
		func()
	end)
	if not suc and err then
		-- BedWars changes client-only controllers frequently.  A feature which
		-- depends on a removed controller must stay disabled instead of flooding
		-- the in-game console and preventing unrelated features from loading.
		if shared.VapeDeveloper then
			warn('[Vape] Disabled incompatible BedWars feature: '..tostring(err))
		end
	end
end
local cloneref = cloneref or function(obj)
	return obj
end
local vapeEvents = setmetatable({}, {
	__index = function(self, index)
		self[index] = Instance.new('BindableEvent')
		return self[index]
	end
})

local playersService = cloneref(game:GetService('Players'))
local replicatedStorage = cloneref(game:GetService('ReplicatedStorage'))
local runService = cloneref(game:GetService('RunService'))
local captureService = cloneref(game:GetService('CaptureService'))
local inputService = cloneref(game:GetService('UserInputService'))
local tweenService = cloneref(game:GetService('TweenService'))
local httpService = cloneref(game:GetService('HttpService'))
local textChatService = cloneref(game:GetService('TextChatService'))

local collectionService = cloneref(game:GetService('CollectionService'))
local proximityPromptService = cloneref(game:GetService('ProximityPromptService'))
local contextActionService = cloneref(game:GetService('ContextActionService'))
local guiService = cloneref(game:GetService('GuiService'))
local coreGui = cloneref(game:GetService('CoreGui'))
local starterGui = cloneref(game:GetService('StarterGui'))
local lightingService = cloneref(game:GetService('Lighting'))
local isnetworkowner = identifyexecutor and table.find({'Volcano', 'Nihon'}, ({identifyexecutor()})[1]) and isnetworkowner or function()
	return true
end
local gameCamera = workspace.CurrentCamera
local lplr = playersService.LocalPlayer
local assetfunction = getcustomasset

local vape = shared.vape
local entitylib = vape.Libraries.entity
local targetinfo = vape.Libraries.targetinfo
local sessioninfo = vape.Libraries.sessioninfo
local uipallet = vape.Libraries.uipallet
local tween = vape.Libraries.tween
local color = vape.Libraries.color
local whitelist = vape.Libraries.whitelist
local prediction = vape.Libraries.prediction
local getfontsize = vape.Libraries.getfontsize
local getcustomasset = vape.Libraries.getcustomasset

local store = {
	attackReach = 0,
	attackReachUpdate = tick(),
	damageBlockFail = tick(),
	hand = {},
	inventory = {
		inventory = {
			items = {},
			armor = {}
		},
		hotbar = {}
	},
	inventories = {},
	matchState = 0,
	queueType = 'bedwars_test',
	tools = {}
}
local Reach = {}
local HitBoxes = {}
local InfiniteFly = {}
local TrapDisabler
local AntiFallPart
local bedwars, remotes, sides, oldinvrender, oldSwing = {}, {}, {}

local function addBlur(parent)
	local blur = Instance.new('ImageLabel')
	blur.Name = 'Blur'
	blur.Size = UDim2.new(1, 89, 1, 52)
	blur.Position = UDim2.fromOffset(-48, -31)
	blur.BackgroundTransparency = 1
	blur.Image = getcustomasset('newvape/assets/new/blur.png')
	blur.ScaleType = Enum.ScaleType.Slice
	blur.SliceCenter = Rect.new(52, 31, 261, 502)
	blur.Parent = parent
	return blur
end

local function collection(tags, module, customadd, customremove)
	tags = typeof(tags) ~= 'table' and {tags} or tags
	local objs, connections = {}, {}

	for _, tag in tags do
		table.insert(connections, collectionService:GetInstanceAddedSignal(tag):Connect(function(v)
			if customadd then
				customadd(objs, v, tag)
				return
			end
			table.insert(objs, v)
		end))
		table.insert(connections, collectionService:GetInstanceRemovedSignal(tag):Connect(function(v)
			if customremove then
				customremove(objs, v, tag)
				return
			end
			v = table.find(objs, v)
			if v then
				table.remove(objs, v)
			end
		end))

		for _, v in collectionService:GetTagged(tag) do
			if customadd then
				customadd(objs, v, tag)
				continue
			end
			table.insert(objs, v)
		end
	end

	local cleanFunc = function(self)
		for _, v in connections do
			v:Disconnect()
		end
		table.clear(connections)
		table.clear(objs)
		table.clear(self)
	end
	if module then
		module:Clean(cleanFunc)
	end
	return objs, cleanFunc
end

local function getBestArmor(slot)
	local closest, mag = nil, 0

	for _, item in store.inventory.inventory.items do
		local meta = item and bedwars.ItemMeta[item.itemType] or {}

		if meta.armor and meta.armor.slot == slot then
			local newmag = (meta.armor.damageReductionMultiplier or 0)

			if newmag > mag then
				closest, mag = item, newmag
			end
		end
	end

	return closest
end

local function getBow()
	local bestBow, bestBowSlot, bestBowDamage = nil, nil, 0
	for slot, item in store.inventory.inventory.items do
		local bowMeta = bedwars.ItemMeta[item.itemType].projectileSource
		if bowMeta and table.find(bowMeta.ammoItemTypes, 'arrow') then
			local bowDamage = bedwars.ProjectileMeta[bowMeta.projectileType('arrow')].combat.damage or 0
			if bowDamage > bestBowDamage then
				bestBow, bestBowSlot, bestBowDamage = item, slot, bowDamage
			end
		end
	end
	return bestBow, bestBowSlot
end

local function getItem(itemName, inv)
	for slot, item in (inv or store.inventory.inventory.items) do
		if item.itemType == itemName then
			return item, slot
		end
	end
	return nil
end

local function getRoactRender(func)
	return debug.getupvalue(debug.getupvalue(debug.getupvalue(func, 3).render, 2).render, 1)
end

local function getSword()
	local bestSword, bestSwordSlot, bestSwordDamage = nil, nil, 0
	for slot, item in store.inventory.inventory.items do
		local swordMeta = bedwars.ItemMeta[item.itemType].sword
		if swordMeta then
			local swordDamage = swordMeta.damage or 0
			if swordDamage > bestSwordDamage then
				bestSword, bestSwordSlot, bestSwordDamage = item, slot, swordDamage
			end
		end
	end
	return bestSword, bestSwordSlot
end

local function getTool(breakType)
	local bestTool, bestToolSlot, bestToolDamage = nil, nil, 0
	for slot, item in store.inventory.inventory.items do
		local toolMeta = bedwars.ItemMeta[item.itemType].breakBlock
		if toolMeta then
			local toolDamage = toolMeta[breakType] or 0
			if toolDamage > bestToolDamage then
				bestTool, bestToolSlot, bestToolDamage = item, slot, toolDamage
			end
		end
	end
	return bestTool, bestToolSlot
end

local function getWool()
	for _, wool in (inv or store.inventory.inventory.items) do
		if wool.itemType:find('wool') then
			return wool and wool.itemType, wool and wool.amount
		end
	end
end

local function getStrength(plr)
	if not plr.Player then
		return 0
	end

	local strength = 0
	for _, v in (store.inventories[plr.Player] or {items = {}}).items do
		local itemmeta = bedwars.ItemMeta[v.itemType]
		if itemmeta and itemmeta.sword and itemmeta.sword.damage > strength then
			strength = itemmeta.sword.damage
		end
	end

	return strength
end

local function getPlacedBlock(pos)
	if not pos then
		return
	end
	local roundedPosition = bedwars.BlockController:getBlockPosition(pos)
	return bedwars.BlockController:getStore():getBlockAt(roundedPosition), roundedPosition
end

local function getBlocksInPoints(s, e)
	local blocks, list = bedwars.BlockController:getStore(), {}
	for x = s.X, e.X do
		for y = s.Y, e.Y do
			for z = s.Z, e.Z do
				local vec = Vector3.new(x, y, z)
				if blocks:getBlockAt(vec) then
					table.insert(list, vec * 3)
				end
			end
		end
	end
	return list
end

local function getNearGround(range)
	range = Vector3.new(3, 3, 3) * (range or 10)
	local localPosition, mag, closest = entitylib.character.RootPart.Position, 60
	local blocks = getBlocksInPoints(bedwars.BlockController:getBlockPosition(localPosition - range), bedwars.BlockController:getBlockPosition(localPosition + range))

	for _, v in blocks do
		if not getPlacedBlock(v + Vector3.new(0, 3, 0)) then
			local newmag = (localPosition - v).Magnitude
			if newmag < mag then
				mag, closest = newmag, v + Vector3.new(0, 3, 0)
			end
		end
	end

	table.clear(blocks)
	return closest
end

local function getShieldAttribute(char)
	local returned = 0
	for name, val in char:GetAttributes() do
		if name:find('Shield') and type(val) == 'number' and val > 0 then
			returned += val
		end
	end
	return returned
end

local function getSpeed()
	local multi, increase, modifiers = 0, true, bedwars.SprintController:getMovementStatusModifier():getModifiers()

	for v in modifiers do
		local val = v.constantSpeedMultiplier and v.constantSpeedMultiplier or 0
		if val and val > math.max(multi, 1) then
			increase = false
			multi = val - (0.06 * math.round(val))
		end
	end

	for v in modifiers do
		multi += math.max((v.moveSpeedMultiplier or 0) - 1, 0)
	end

	if multi > 0 and increase then
		multi += 0.16 + (0.02 * math.round(multi))
	end

	return 20 * (multi + 1)
end

local function getTableSize(tab)
	local ind = 0
	for _ in tab do
		ind += 1
	end
	return ind
end

local function getFunctionRange(func)
	if not func then return nil end
	local last = false
	for _, v in debug.getconstants(func) do
		if v == 'maxActivationDistance' then
			last = true
		elseif last then
			return v and typeof(v) == 'number' and v or nil
		end
	end
	return nil
end

local function getHotbar(tool)
	for i, v in (store.inventory.hotbar or {}) do
		if v.item and v.item.tool == tool then
			return i - 1
		end
	end
	return nil
end

local function hotbarSwitch(slot)
	if slot and store.inventory.hotbarSlot ~= slot then
		bedwars.Store:dispatch({
			type = 'InventorySelectHotbarSlot',
			slot = slot
		})
		vapeEvents.InventoryChanged.Event:Wait()
		return true
	end
	return false
end

local function isFriend(plr, recolor)
	if vape.Categories.Friends.Options['Use friends'].Enabled then
		local friend = table.find(vape.Categories.Friends.ListEnabled, plr.Name) and true
		if recolor then
			friend = friend and vape.Categories.Friends.Options['Recolor visuals'].Enabled
		end
		return friend
	end
	return nil
end

local function isTarget(plr)
	return table.find(vape.Categories.Targets.ListEnabled, plr.Name) and true
end

local function notif(...) return
	vape:CreateNotification(...)
end

local function removeTags(str)
	str = str:gsub('<br%s*/>', '\n')
	return (str:gsub('<[^<>]->', ''))
end

local function roundPos(vec)
	return Vector3.new(math.round(vec.X / 3) * 3, math.round(vec.Y / 3) * 3, math.round(vec.Z / 3) * 3)
end

-- The server takes at most 300 item swaps (SetInvItem) a minute; past that it drops them
-- and you stay holding the wrong item. Remember when we swapped so modules can stay under it.
local swapTimes = {}
local function swapsLastMinute()
	local clock = os.clock()
	while swapTimes[1] and clock - swapTimes[1] > 61 do
		table.remove(swapTimes, 1)
	end
	return #swapTimes
end

local function switchItem(tool, delayTime)
	delayTime = delayTime or 0.05
	local check = lplr.Character and lplr.Character:FindFirstChild('HandInvItem') or nil
	if check and check.Value ~= tool and tool.Parent ~= nil then
		table.insert(swapTimes, os.clock())
		task.spawn(function()
			bedwars.Client:Get(remotes.EquipItem):CallServerAsync({hand = tool})
		end)
		check.Value = tool
		if delayTime > 0 then
			task.wait(delayTime)
		end
		return true
	end
end

local function waitForChildOfType(obj, name, timeout, prop)
	local check, returned = tick() + timeout
	repeat
		returned = prop and obj[name] or obj:FindFirstChildOfClass(name)
		if returned and returned.Name ~= 'UpperTorso' or check < tick() then
			break
		end
		task.wait()
	until false
	return returned
end

local frictionTable, oldfrict = {}, {}
local frictionConnection
local frictionState

local function modifyVelocity(v)
	if v:IsA('BasePart') and v.Name ~= 'HumanoidRootPart' and not oldfrict[v] then
		oldfrict[v] = v.CustomPhysicalProperties or 'none'
		v.CustomPhysicalProperties = PhysicalProperties.new(0.0001, 0.2, 0.5, 1, 1)
	end
end

local function getScaffoldBlockForModule(limitItem)
	if limitItem.Enabled then
		if store.hand.toolType == 'block' then
			return store.hand.tool.Name
		end
		return nil
	else
		local wool = getWool()
		if wool then
			return wool
		else
			for _, item in store.inventory.inventory.items do
				if bedwars.ItemMeta[item.itemType].block then
					return item.itemType
				end
			end
		end
	end
	return nil
end

local function updateVelocity(force)
	local newState = getTableSize(frictionTable) > 0
	if frictionState ~= newState or force then
		if frictionConnection then
			frictionConnection:Disconnect()
		end
		if newState then
			if entitylib.isAlive then
				for _, v in entitylib.character.Character:GetDescendants() do
					modifyVelocity(v)
				end
				frictionConnection = entitylib.character.Character.DescendantAdded:Connect(modifyVelocity)
			end
		else
			for i, v in oldfrict do
				i.CustomPhysicalProperties = v ~= 'none' and v or nil
			end
			table.clear(oldfrict)
		end
	end
	frictionState = newState
end

local kitorder = {
	hannah = 5,
	spirit_assassin = 4,
	dasher = 3,
	jade = 2,
	regent = 1
}

local sortmethods = {
	Damage = function(a, b)
		return a.Entity.Character:GetAttribute('LastDamageTakenTime') < b.Entity.Character:GetAttribute('LastDamageTakenTime')
	end,
	Threat = function(a, b)
		return getStrength(a.Entity) > getStrength(b.Entity)
	end,
	Kit = function(a, b)
		return (a.Entity.Player and kitorder[a.Entity.Player:GetAttribute('PlayingAsKit')] or 0) > (b.Entity.Player and kitorder[b.Entity.Player:GetAttribute('PlayingAsKit')] or 0)
	end,
	Health = function(a, b)
		return a.Entity.Health < b.Entity.Health
	end,
	Angle = function(a, b)
		local selfrootpos = entitylib.character.RootPart.Position
		local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)
		local angle = math.acos(localfacing:Dot(((a.Entity.RootPart.Position - selfrootpos) * Vector3.new(1, 0, 1)).Unit))
		local angle2 = math.acos(localfacing:Dot(((b.Entity.RootPart.Position - selfrootpos) * Vector3.new(1, 0, 1)).Unit))
		return angle < angle2
	end
}
-- Real movement speed of every entity, measured from its position each frame. Replicated
-- velocity is often zero or stale for other players, and NPCs the game moves by CFrame
-- report none at all, so leading a shot with it aims where the target was.
local measuredVel = setmetatable({}, {__mode = 'k'})
local measuredPos = setmetatable({}, {__mode = 'k'})
local measuredTime = setmetatable({}, {__mode = 'k'})
vape:Clean(runService.RenderStepped:Connect(function()
	local now = tick()
	for _, ent in entitylib.List do
		local key = ent.Character
		local root = ent.RootPart
		if key and root then
			local pos = root.Position
			local prevPos = measuredPos[key]
			local prevTime = measuredTime[key]
			if prevPos and prevTime then
				local dt = now - prevTime
				if dt > 0 and dt < 0.3 then
					local inst = (pos - prevPos) / dt
					-- A huge jump is a teleport or respawn, not movement, so start fresh.
					if inst.Magnitude > 150 then
						measuredVel[key] = nil
					else
						local cur = measuredVel[key]
						measuredVel[key] = cur and cur:Lerp(inst, 0.35) or inst
					end
				end
			end
			measuredPos[key] = pos
			measuredTime[key] = now
		end
	end
end))
local function getMeasuredVelocity(ent)
	local v = ent.Character and measuredVel[ent.Character]
	if v then
		return v
	end
	return ent.RootPart and ent.RootPart.AssemblyLinearVelocity or Vector3.zero
end
-- Replicated velocity when it shows movement (keeps player hit timing exactly as tuned),
-- measured velocity when it reads still, which covers NPCs the game moves by CFrame.
local function getHitVelocity(ent)
	local rep = ent.RootPart and ent.RootPart.AssemblyLinearVelocity or Vector3.zero
	if Vector3.new(rep.X, 0, rep.Z).Magnitude > 0.5 then
		return rep
	end
	return getMeasuredVelocity(ent)
end
-- Shared aim helpers used by SilentAim and ProjectileAimbot. They live at file level
-- (not inside one module) so every module in this file can see them.
local splashParams = RaycastParams.new()
splashParams.FilterType = Enum.RaycastFilterType.Include
local function splashAimPoint(root, hip)
	local map = workspace:FindFirstChild('Map')
	if not map or not root then return nil end
	if math.abs(root.AssemblyLinearVelocity.Y) > 2 then return nil end
	splashParams.FilterDescendantsInstances = {map}
	local hit = workspace:Raycast(root.Position, Vector3.new(0, -((hip or 2) + root.Size.Y / 2 + 0.6), 0), splashParams)
	if hit then
		return Vector3.new(root.Position.X, hit.Position.Y + 0.5, root.Position.Z)
	end
	return nil
end
local function balloonGravity(balloons, char)
	local lift = balloons >= 4 and 1.2 or balloons >= 3 and 1.1 or balloons >= 2 and 0.975 or 0.85
	local root = char and char.PrimaryPart
	local vy = root and root.AssemblyLinearVelocity.Y or 0
	return workspace.Gravity * (1 - lift) + 0.1731 * vy * math.abs(vy)
end
local function getSortList(priority)
	local methods = {}
	for _, v in ipairs(priority or {}) do
		table.insert(methods, v)
	end
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	return methods
end
-- sortmethods has no 'Distance' or 'Cursor' entry. 'Cursor' is EntityMouse's own default
-- ordering (closest to the cursor), so it maps to nil. 'Distance' needs a real comparator.
local function aimDistanceSort(a, b)
	if not a.Entity or not a.Entity.RootPart then return false end
	if not b.Entity or not b.Entity.RootPart then return true end
	local selfpos = entitylib.character.RootPart.Position
	return (a.Entity.RootPart.Position - selfpos).Magnitude < (b.Entity.RootPart.Position - selfpos).Magnitude
end
local function aimSortMethod(name)
	if name == 'Distance' then
		return aimDistanceSort
	end
	return sortmethods[name]
end
local function isFirstPerson()
	local head = lplr.Character and lplr.Character:FindFirstChild('Head')
	if not head then
		return false
	end
	return (head.Position - gameCamera.CFrame.Position).Magnitude < 2
end
local shotTagService = game:GetService('CollectionService')
local shotBodyParts = {
	Head = true, UpperTorso = true, LowerTorso = true, Torso = true,
	LeftUpperArm = true, RightUpperArm = true, LeftLowerArm = true, RightLowerArm = true,
	LeftHand = true, RightHand = true, LeftUpperLeg = true, RightUpperLeg = true,
	LeftLowerLeg = true, RightLowerLeg = true, LeftFoot = true, RightFoot = true,
	['Left Arm'] = true, ['Right Arm'] = true, ['Left Leg'] = true, ['Right Leg'] = true
}
local function partTakesProjectiles(part)
	return part:IsA('BasePart')
		and part:GetAttribute('IgnoreProjectileCollision') ~= true
		and not shotTagService:HasTag(part, 'ProjectilesIgnore')
		and not shotTagService:HasTag(part, 'ProjectilesIgnored')
end
-- Feeds target motion to the prediction library. Your prediction library has no
-- Observe, so this stays idle until one exists (it returns early each frame).
local function watchTargets()
	local aim = vape.Libraries.aimlib or prediction
	return runService.Heartbeat:Connect(function()
		if not entitylib.isAlive or not aim.Observe then return end
		local here = entitylib.character.RootPart.Position
		for _, ent in entitylib.List do
			local root = ent.RootPart
			if root and root.Parent and (root.Position - here).Magnitude < 250 then
				local vel = root.AssemblyLinearVelocity
				local air = (ent.Humanoid and ent.Humanoid.FloorMaterial == Enum.Material.Air) or math.abs(vel.Y) > 2
				pcall(aim.Observe, root, root.Position, vel, air, workspace.Gravity, here, ent.HipHeight, ent.Jumping and 42.6 or nil)
			end
		end
	end)
end
-- The aim modules call these two prediction functions. Your libraries/prediction.lua
-- does not define them (the call was nil and the pcall around it hid the failure).
if not prediction.IsTrajectoryClear then
	prediction.IsTrajectoryClear = function(from2, vel, grav, fly_t, cast, foe, ignored)
		local ray_cast = RaycastParams.new()
		ray_cast.FilterType = cast.FilterType
		ray_cast.FilterDescendantsInstances = cast.FilterDescendantsInstances
		ray_cast.IgnoreWater = cast.IgnoreWater
		ray_cast.CollisionGroup = cast.CollisionGroup
		ray_cast.RespectCanCollide = cast.RespectCanCollide
		local last_pos = from2
		for step = 1, 10 do
			local t2 = fly_t * (step / 10)
			local pos = from2 + vel * t2 + Vector3.new(0, -grav * 0.5 * t2 * t2, 0)
			local dir = pos - last_pos
			local hit = workspace:Raycast(last_pos, dir, ray_cast)
			local ignored_hits = 0
			while hit do
				ignored_hits += 1
				if ignored_hits > 64 then
					return false, hit
				end
				if foe and hit.Instance:IsDescendantOf(foe) then
					return true
				end
				if not ignored or not ignored(hit.Instance) then
					return false, hit
				end
				ray_cast:AddToFilter(hit.Instance)
				hit = workspace:Raycast(last_pos, dir, ray_cast)
			end
			last_pos = pos
		end
		return true
	end
end

local function getBlockDistance(a)
	local pos = (entitylib.isAlive and (entitylib.character.RootPart.Position - Vector3.new(0, 1, 0)) or Vector3.zero)
	return (pos - Vector3.new(a.Position.X, pos.Y, a.Position.Z)).Magnitude
end

local breakmethods = {
	Health = function(a, b)
		return getBlockHits(a, b)
	end,
	Distance = function(a, b)
		return getBlockDistance(a) + getBlockHits(a, b) * 0.01
	end
}
run(function()
	local oldstart = entitylib.start
	local function customEntity(ent)
		if ent:HasTag('inventory-entity') and not ent:HasTag('Monster') then
			return
		end

		entitylib.addEntity(ent, nil, ent:HasTag('Drone') and function(self)
			local droneplr = playersService:GetPlayerByUserId(self.Character:GetAttribute('PlayerUserId'))
			return not droneplr or lplr:GetAttribute('Team') ~= droneplr:GetAttribute('Team')
		end or function(self)
			return lplr:GetAttribute('Team') ~= self.Character:GetAttribute('Team')
		end)
	end

	entitylib.start = function()
		oldstart()
		if entitylib.Running then
			for _, ent in collectionService:GetTagged('entity') do
				customEntity(ent)
			end
			table.insert(entitylib.Connections, collectionService:GetInstanceAddedSignal('entity'):Connect(customEntity))
			table.insert(entitylib.Connections, collectionService:GetInstanceRemovedSignal('entity'):Connect(function(ent)
				entitylib.removeEntity(ent)
			end))
		end
	end

	entitylib.addPlayer = function(plr)
		if plr.Character then
			entitylib.refreshEntity(plr.Character, plr)
		end
		entitylib.PlayerConnections[plr] = {
			plr.CharacterAdded:Connect(function(char)
				entitylib.refreshEntity(char, plr)
			end),
			plr.CharacterRemoving:Connect(function(char)
				entitylib.removeEntity(char, plr == lplr)
			end),
			plr:GetAttributeChangedSignal('Team'):Connect(function()
				for _, v in entitylib.List do
					if v.Targetable ~= entitylib.targetCheck(v) then
						entitylib.refreshEntity(v.Character, v.Player)
					end
				end

				if plr == lplr then
					entitylib.start()
				else
					entitylib.refreshEntity(plr.Character, plr)
				end
			end)
		}
	end

	entitylib.addEntity = function(char, plr, teamfunc)
		if not char then return end
		entitylib.EntityThreads[char] = task.spawn(function()
			local hum, humrootpart, head
			if plr then
				hum = waitForChildOfType(char, 'Humanoid', 10)
				humrootpart = hum and waitForChildOfType(hum, 'RootPart', workspace.StreamingEnabled and 9e9 or 10, true)
				head = char:WaitForChild('Head', 10) or humrootpart
			else
				hum = {HipHeight = 0.5}
				humrootpart = waitForChildOfType(char, 'PrimaryPart', 10, true)
				head = humrootpart
			end
			-- Other players' gear values are named 'Public...' on our client. The old names never
			-- show up, so waiting on them here held every enemy out of the list for ~20 seconds
			-- after they spawned. Now we just keep the names and hook them without blocking.
			local updateobjects = plr and plr ~= lplr and {'ArmorInvItem_0', 'ArmorInvItem_1', 'ArmorInvItem_2', 'HandInvItem'} or {}

			if hum and humrootpart then
				local entity = {
					Connections = {},
					Character = char,
					Health = (char:GetAttribute('Health') or 100) + getShieldAttribute(char),
					Head = head,
					Humanoid = hum,
					HumanoidRootPart = humrootpart,
					HipHeight = hum.HipHeight + (humrootpart.Size.Y / 2) + (hum.RigType == Enum.HumanoidRigType.R6 and 2 or 0),
					Jumps = 0,
					JumpTick = tick(),
					Jumping = false,
					LandTick = tick(),
					MaxHealth = char:GetAttribute('MaxHealth') or 100,
					NPC = plr == nil,
					Player = plr,
					RootPart = humrootpart,
					TeamCheck = teamfunc
				}

				if plr == lplr then
					entity.AirTime = tick()
					entitylib.character = entity
					entitylib.isAlive = true
					entitylib.Events.LocalAdded:Fire(entity)
					table.insert(entity.Connections, char.AttributeChanged:Connect(function(attr)
						vapeEvents.AttributeChanged:Fire(attr)
					end))
				else
					entity.Targetable = entitylib.targetCheck(entity)

					for _, v in entitylib.getUpdateConnections(entity) do
						table.insert(entity.Connections, v:Connect(function()
							entity.Health = (char:GetAttribute('Health') or 100) + getShieldAttribute(char)
							entity.MaxHealth = char:GetAttribute('MaxHealth') or 100
							entitylib.Events.EntityUpdated:Fire(entity)
						end))
					end

					for _, name in updateobjects do
						task.spawn(function()
							local v = char:FindFirstChild('Public'..name) or char:FindFirstChild(name) or char:WaitForChild('Public'..name, 10)
							if not v or not char.Parent then return end
							table.insert(entity.Connections, v:GetPropertyChangedSignal('Value'):Connect(function()
								task.delay(0.1, function()
									if bedwars.getInventory then
										store.inventories[plr] = bedwars.getInventory(plr)
										entitylib.Events.EntityUpdated:Fire(entity)
									end
								end)
							end))
						end)
					end

					if plr then
						local anim = char:FindFirstChild('Animate')
						if anim then
							pcall(function()
								anim = anim.jump:FindFirstChildWhichIsA('Animation').AnimationId
								table.insert(entity.Connections, hum.Animator.AnimationPlayed:Connect(function(playedanim)
									if playedanim.Animation.AnimationId == anim then
										entity.JumpTick = tick()
										entity.Jumps += 1
										entity.LandTick = tick() + 1
										entity.Jumping = entity.Jumps > 1
									end
								end))
							end)
						end

						task.delay(0.1, function()
							if bedwars.getInventory then
								store.inventories[plr] = bedwars.getInventory(plr)
							end
						end)
					end
					table.insert(entitylib.List, entity)
					entitylib.Events.EntityAdded:Fire(entity)
				end

				table.insert(entity.Connections, char.ChildRemoved:Connect(function(part)
					if part == humrootpart or part == hum or part == head then
						if part == humrootpart and hum.RootPart then
							humrootpart = hum.RootPart
							entity.RootPart = hum.RootPart
							entity.HumanoidRootPart = hum.RootPart
							return
						end
						entitylib.removeEntity(char, plr == lplr)
					end
				end))
			end
			entitylib.EntityThreads[char] = nil
		end)
	end

	entitylib.getUpdateConnections = function(ent)
		local char = ent.Character
		local tab = {
			char:GetAttributeChangedSignal('Health'),
			char:GetAttributeChangedSignal('MaxHealth'),
			{
				Connect = function()
					ent.Friend = ent.Player and isFriend(ent.Player) or nil
					ent.Target = ent.Player and isTarget(ent.Player) or nil
					return {Disconnect = function() end}
				end
			}
		}

		if ent.Player then
			table.insert(tab, ent.Player:GetAttributeChangedSignal('PlayingAsKit'))
		end

		for name, val in char:GetAttributes() do
			if name:find('Shield') and type(val) == 'number' then
				table.insert(tab, char:GetAttributeChangedSignal(name))
			end
		end

		return tab
	end

	entitylib.targetCheck = function(ent)
		if ent.TeamCheck then
			return ent:TeamCheck()
		end
		if ent.NPC then return true end
		if isFriend(ent.Player) then return false end
		if not select(2, whitelist:get(ent.Player)) then return false end
		return lplr:GetAttribute('Team') ~= ent.Player:GetAttribute('Team')
	end
	vape:Clean(entitylib.Events.LocalAdded:Connect(updateVelocity))
end)

run(function()
	local Recorder
	local hiddenModules = {}
	local guiVisible
	local recording = false

	local function hideVisuals()
		table.clear(hiddenModules)
		guiVisible = vape.gui and vape.gui.Enabled
		for _, module in vape.Modules do
			if module ~= Recorder and module.Enabled and module.Category == 'Render' then
				table.insert(hiddenModules, module)
				module:Toggle()
			end
		end
		if vape.gui then vape.gui.Enabled = false end
	end

	local function restoreVisuals()
		for _, module in hiddenModules do
			if module and not module.Enabled then module:Toggle() end
		end
		table.clear(hiddenModules)
		if vape.gui and guiVisible ~= nil then vape.gui.Enabled = guiVisible end
		guiVisible = nil
	end

	Recorder = vape.Categories.Utility:CreateModule({
		Name = 'Recorder',
		Function = function(callback)
			if callback then
				if recording then return end
				recording = true
				hideVisuals()
				local ok, started = pcall(function()
					return captureService:StartVideoCaptureAsync(function(result, video)
					recording = false
					restoreVisuals()
					if video and (result == Enum.VideoCaptureResult.Success or result == Enum.VideoCaptureResult.TimeLimitReached) then
						captureService:PromptSaveCapturesToGallery({video}, function() end)
					end
					end, {})
				end)
				if not ok or started ~= Enum.VideoCaptureStartedResult.Success then
					recording = false
					restoreVisuals()
				end
			else
				if recording then captureService:StopVideoCapture() else restoreVisuals() end
			end
		end,
		Tooltip = 'Hides cheat visuals and the client interface while recording.'
	})
end)
entitylib.start()
local function safeGetProto(func, index)
    if not func then return nil end
    local success, proto = pcall(debug.getupvalue, func, index)
    if success then
        return proto
    else
        --warn("function:", func, "index:", index,", WM - proto") 
        return nil
    end
end

run(function()
	local KnitInit, Knit
	repeat
		KnitInit, Knit = pcall(function()
			return debug.getupvalue(require(lplr.PlayerScripts.TS.knit).setup, 9)
		end)
		if KnitInit then break end
		task.wait()
	until KnitInit

	if not debug.getupvalue(Knit.Start, 1) then
		repeat task.wait() until debug.getupvalue(Knit.Start, 1)
	end

	-- Controllers and their private upvalues are not part of BedWars' public
	-- API. Keep optional integrations optional when an update rearranges one.
	local function getController(name)
		return Knit.Controllers and Knit.Controllers[name]
	end
	local function getMethod(controller, name)
		return controller and controller[name]
	end
	local function getOptionalProto(controller, method, index)
		return safeGetProto(getMethod(controller, method), index)
	end

	local Flamework = require(replicatedStorage['rbxts_include']['node_modules']['@flamework'].core.out).Flamework
	local InventoryUtil = require(replicatedStorage.TS.inventory['inventory-util']).InventoryUtil
	local Client = require(replicatedStorage.TS.remotes).default.Client
	local OldGet, OldBreak = Client.Get

	bedwars = setmetatable({
		SharedConstants = require(replicatedStorage.TS['shared-constants']),		
		AbilityController = Flamework.resolveDependency('@easy-games/game-core:client/controllers/ability/ability-controller@AbilityController'),
		AnimationType = require(replicatedStorage.TS.animation['animation-type']).AnimationType,
		AnimationUtil = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out['shared'].util['animation-util']).AnimationUtil,
		AppController = (function()
			local success, result = pcall(function()
				return require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out.client.controllers['app-controller']).AppController
			end)
			return success and result or nil
		end)(),
		BedBreakEffectMeta = require(replicatedStorage.TS.locker['bed-break-effect']['bed-break-effect-meta']).BedBreakEffectMeta,
		BedwarsKitMeta = require(replicatedStorage.TS.games.bedwars.kit['bedwars-kit-meta']).BedwarsKitMeta,
		BlockBreaker = getMethod(getController('BlockBreakController'), 'blockBreaker'),
		BlockController = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['block-engine'].out).BlockEngine,
		BlockEngine = require(lplr.PlayerScripts.TS.lib['block-engine']['client-block-engine']).ClientBlockEngine,
		BlockPlacer = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['block-engine'].out.client.placement['block-placer']).BlockPlacer,
		BowConstantsTable = getOptionalProto(getController('ProjectileController'), 'enableBeam', 8),
		ClickHold = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out.client.ui.lib.util['click-hold']).ClickHold,
		Client = Client,
		ClientConstructor = require(replicatedStorage['rbxts_include']['node_modules']['@rbxts'].net.out.client),
		ClientDamageBlock = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['block-engine'].out.shared.remotes).BlockEngineRemotes.Client,
		CombatConstant = require(replicatedStorage.TS.combat['combat-constant']).CombatConstant,
		DamageIndicator = getMethod(getController('DamageIndicatorController'), 'spawnDamageIndicator'),
		DefaultKillEffect = require(lplr.PlayerScripts.TS.controllers.global.locker['kill-effect'].effects['default-kill-effect']),
		EmoteType = require(replicatedStorage.TS.locker.emote['emote-type']).EmoteType,
		GameAnimationUtil = require(replicatedStorage.TS.animation['animation-util']).GameAnimationUtil,
		getIcon = function(item, showinv)
			local itemmeta = bedwars.ItemMeta[item.itemType]
			return itemmeta and showinv and itemmeta.image or ''
		end,
		getInventory = function(plr)
			local suc, res = pcall(function()
				return InventoryUtil.getInventory(plr)
			end)
			return suc and res or {
				items = {},
				armor = {}
			}
		end,
		HudAliveCount = require(lplr.PlayerScripts.TS.controllers.global['top-bar'].ui.game['hud-alive-player-counts']).HudAlivePlayerCounts,
		ItemMeta = safeGetProto(require(replicatedStorage.TS.item['item-meta']).getItemMeta, 1) or {},
		KillEffectMeta = require(replicatedStorage.TS.locker['kill-effect']['kill-effect-meta']).KillEffectMeta,
		KillFeedController = Flamework.resolveDependency('client/controllers/game/kill-feed/kill-feed-controller@KillFeedController'),
		Knit = Knit,
		KnockbackUtil = require(replicatedStorage.TS.damage['knockback-util']).KnockbackUtil,
		MageKitUtil = require(replicatedStorage.TS.games.bedwars.kit.kits.mage['mage-kit-util']).MageKitUtil,
		NametagController = Knit.Controllers.NametagController,
		PartyController = Flamework.resolveDependency('@easy-games/lobby:client/controllers/party-controller@PartyController'),
		ProjectileMeta = require(replicatedStorage.TS.projectile['projectile-meta']).ProjectileMeta,
		QueryUtil = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out).GameQueryUtil,
		QueueCard = require(lplr.PlayerScripts.TS.controllers.global.queue.ui['queue-card']).QueueCard,
		QueueMeta = require(replicatedStorage.TS.game['queue-meta']).QueueMeta,
		Roact = require(replicatedStorage['rbxts_include']['node_modules']['@rbxts']['roact'].src),
		RuntimeLib = require(replicatedStorage['rbxts_include'].RuntimeLib),
		SoundList = require(replicatedStorage.TS.sound['game-sound']).GameSound,
		SoundManager = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out).SoundManager,
		Store = require(lplr.PlayerScripts.TS.ui.store).ClientStore,
		TeamUpgradeMeta = safeGetProto(require(replicatedStorage.TS.games.bedwars['team-upgrade']['team-upgrade-meta']).getTeamUpgradeMetaForQueue, 6) or {},
		UILayers = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out).UILayers,
		VisualizerUtils = require(lplr.PlayerScripts.TS.lib.visualizer['visualizer-utils']).VisualizerUtils,
		WeldTable = require(replicatedStorage.TS.util['weld-util']).WeldUtil,
		WinEffectMeta = require(replicatedStorage.TS.locker['win-effect']['win-effect-meta']).WinEffectMeta,
		ZapNetworking = require(lplr.PlayerScripts.TS.lib.network)
	}, {
		__index = function(self, ind)
			rawset(self, ind, Knit.Controllers[ind])
			return rawget(self, ind)
		end
	})

	local remoteNames = {
		AfkStatus = getOptionalProto(getController('AfkController'), 'KnitStart', 1),
		AttackEntity = getMethod(getController('SwordController'), 'sendServerRequest'),
		BeePickup = getMethod(getController('BeeNetController'), 'trigger'),
		CannonAim = getOptionalProto(getController('CannonController'), 'startAiming', 5),
		CannonLaunch = getMethod(getController('CannonHandController'), 'launchSelf'),
		ConsumeBattery = getOptionalProto(getController('BatteryController'), 'onKitLocalActivated', 1),
		ConsumeItem = getOptionalProto(getController('ConsumeController'), 'onEnable', 1),
		ConsumeSoul = getMethod(getController('GrimReaperController'), 'consumeSoul'),
		ConsumeTreeOrb = getOptionalProto(getController('EldertreeController'), 'createTreeOrbInteraction', 1),
		DepositPinata = safeGetProto(getOptionalProto(getController('PiggyBankController'), 'KnitStart', 2), 5),
		DragonBreath = getOptionalProto(getController('VoidDragonController'), 'onKitLocalActivated', 5),
		DragonEndFly = getOptionalProto(getController('VoidDragonController'), 'flapWings', 1),
		DragonFly = getMethod(getController('VoidDragonController'), 'flapWings'),
		DropItem = getMethod(getController('ItemDropController'), 'dropItemInHand'),
		EquipItem = safeGetProto(require(replicatedStorage.TS.entity.entities['inventory-entity']).InventoryEntity.equipItem, 3),
		FireProjectile = getOptionalProto(getController('ProjectileController'), 'launchProjectileWithValues', 2),
		GroundHit = getMethod(getController('FallDamageController'), 'KnitStart'),
		GuitarHeal = getMethod(getController('GuitarController'), 'performHeal'),
		HannahKill = getOptionalProto(getController('HannahController'), 'registerExecuteInteractions', 1),
		HarvestCrop = safeGetProto(getOptionalProto(getController('CropController'), 'KnitStart', 4), 1),
		KaliyahPunch = getOptionalProto(getController('DragonSlayerController'), 'onKitLocalActivated', 1),
		MageSelect = getOptionalProto(getController('MageController'), 'registerTomeInteraction', 1),
		MinerDig = getOptionalProto(getController('MinerController'), 'setupMinerPrompts', 1),
		PickupItem = getMethod(getController('ItemDropController'), 'checkForPickup'),
		PickupMetal = getOptionalProto(getController('HiddenMetalController'), 'onKitLocalActivated', 4),
		ReportPlayer = require(lplr.PlayerScripts.TS.controllers.global.report['report-controller']).default.reportPlayer,
		ResetCharacter = getOptionalProto(getController('ResetController'), 'createBindable', 1),
		SummonerClawAttack = getMethod(getController('SummonerClawHandController'), 'attack'),
		WarlockTarget = getOptionalProto(getController('WarlockStaffController'), 'KnitStart', 2)
	}


	local function dumpRemote(tab)
		local ind
		for i, v in tab do
			if v == 'Client' then
				ind = i
				break
			end
		end
		return ind and tab[ind + 1] or ''
	end

	-- Real remote names from the current game client, used when reading them from the game's code fails
	local remoteFallbacks = {
		BeePickup = 'PickUpBee',
		CannonLaunch = 'LaunchSelfFromCannon',
		ConsumeBattery = 'ConsumeBattery',
		ConsumeSoul = 'ConsumeGrimReaperSoul',
		ConsumeTreeOrb = 'ConsumeTreeOrb',
		DepositPinata = 'DepositCoins',
		DragonBreath = 'DragonBreath',
		DragonEndFly = 'VoidDragonEndFlying',
		DragonFly = 'DragonFlap',
		FireProjectile = 'ProjectileFire',
		GuitarHeal = 'PlayGuitar',
		HannahKill = 'HannahPromptTrigger',
		HarvestCrop = 'CropHarvest',
		MinerDig = 'DestroyPetrifiedPlayer',
		PickupMetal = 'CollectCollectableEntity',
		SummonerClawAttack = 'SummonerClawAttackRequest',
		WarlockTarget = 'WarlockLinkTarget',
		EquipItem = 'SetInvItem'
	}

	for i, v in remoteNames do
		local remote = ''
		if v and type(v) == 'function' then
			remote = dumpRemote(debug.getconstants(v))
		end
		if remote == '' and remoteFallbacks[i] then
			remote = remoteFallbacks[i]
		end
		if remote == '' then
			notif('Vape', 'Failed to grab remote ('..i..')', 10, 'alert')
		end
		remotes[i] = remote
	end
	-- Holding items goes through SetInvItem in the current game; reading it from the game's code
	-- gives the wrong name, so item swaps (KillauraV2 sword swap, Fast hits) never reached the server
	remotes.EquipItem = 'SetInvItem'

	OldBreak = bedwars.BlockController.isBlockBreakable

	Client.Get = function(self, remoteName)
		local unavailable = {
			instance = nil,
			SendToServer = function() end,
			CallServer = function() return nil end,
			CallServerAsync = function() return nil end
		}
		if not remoteName or remoteName == '' then
			return unavailable
		end
		local call = OldGet(self, remoteName)
		if not call then
			return unavailable
		end

		if remoteName == remotes.AttackEntity then
			return {
				instance = call.instance,
				SendToServer = function(_, attackTable, ...)
					local suc, plr = pcall(function()
						return playersService:GetPlayerFromCharacter(attackTable.entityInstance)
					end)

					local selfpos = attackTable.validate.selfPosition.value
					local targetpos = attackTable.validate.targetPosition.value
					store.attackReach = ((selfpos - targetpos).Magnitude * 100) // 1 / 100
					store.attackReachUpdate = tick() + 1

					if Reach.Enabled or HitBoxes.Enabled then
						attackTable.validate.raycast = attackTable.validate.raycast or {}
						attackTable.validate.selfPosition.value += CFrame.lookAt(selfpos, targetpos).LookVector * math.max((selfpos - targetpos).Magnitude - 14.399, 0)
					end

					if suc and plr then
						if not select(2, whitelist:get(plr)) then return end
					end

					return call:SendToServer(attackTable, ...)
				end
			}
		elseif remoteName == 'StepOnSnapTrap' and TrapDisabler.Enabled then
			return {SendToServer = function() end}
		end

		return call
	end

	bedwars.BlockController.isBlockBreakable = function(self, breakTable, plr)
		local obj = bedwars.BlockController:getStore():getBlockAt(breakTable.blockPosition)

		if obj and obj.Name == 'bed' then
			for _, plr in playersService:GetPlayers() do
				if obj:GetAttribute('Team'..(plr:GetAttribute('Team') or 0)..'NoBreak') and not select(2, whitelist:get(plr)) then
					return false
				end
			end
		end

		return OldBreak(self, breakTable, plr)
	end

	local cache, blockhealthbar = {}, {blockHealth = -1, breakingBlockPosition = Vector3.zero}
	store.blockPlacer = bedwars.BlockPlacer.new(bedwars.BlockEngine, 'wool_white')

	local function getBlockHealth(block, blockpos)
		local blockdata = bedwars.BlockController:getStore():getBlockData(blockpos)
		return (blockdata and (blockdata:GetAttribute('1') or blockdata:GetAttribute('Health')) or block:GetAttribute('Health'))
	end

	getBlockHits = function(block, blockpos)
		if not block then return 0 end
		local breaktype = bedwars.ItemMeta[block.Name].block.breakType
		local tool = store.tools[breaktype]
		tool = tool and bedwars.ItemMeta[tool.itemType].breakBlock[breaktype] or 2
		return getBlockHealth(block, bedwars.BlockController:getBlockPosition(blockpos)) / tool
	end

	--[[
		Pathfinding using a luau version of dijkstra's algorithm
		Source: https://stackoverflow.com/questions/39355587/speeding-up-dijkstras-algorithm-to-solve-a-3d-maze
	]]
	local function calculatePath(target, blockpos, solidonly, breakmethod)
		local heap = {}
		local function push(cost, node)
			local index = #heap + 1
			heap[index] = {cost, node}

			while index > 1 do
				local parent = index // 2
				if heap[parent][1] <= heap[index][1] then break end
				heap[parent], heap[index] = heap[index], heap[parent]
				index = parent
			end
		end

		local function pop()
			local size = #heap
			if size == 0 then return end
			local root = heap[1]

			heap[1], heap[size], size = heap[size], nil, size - 1
			local index = 1

			while true do
				local left, right, smallest = index * 2, (index * 2) + 1, index
				if left <= size and heap[left][1] < heap[smallest][1] then smallest = left end
				if right <= size and heap[right][1] < heap[smallest][1] then smallest = right end
				if smallest == index then break end

				heap[index], heap[smallest] = heap[smallest], heap[index]
				index = smallest
			end

			return root[1], root[2]
		end

		local visited, distances, exposed, path = {}, {[blockpos] = 0}, {}, {}
		local gaps, sources = {[blockpos] = 0}, {[blockpos] = blockpos}
		push(0, blockpos)

		for _ = 1, 10000 do
			local cost, node = pop()
			if not node then break end
			if visited[node] then continue end
			visited[node] = true
			local current, source = getPlacedBlock(node), sources[node]

			for _, side in sides do
				side = node + side
				if visited[side] then continue end

				local block = getPlacedBlock(side)
				if not block then
					if current then
						local cells = exposed[node]
						if cells then
							table.insert(cells, side)
						else
							exposed[node] = {side}
						end
					end

					local gap = current and 1 or (gaps[node] + 1)
					if not solidonly and gap <= 2 and (side - blockpos).Magnitude <= 15 and cost < (distances[side] or math.huge) then
						distances[side] = cost
						gaps[side] = gap
						sources[side] = source
						push(cost, side)
					end
					continue
				end

				if block:GetAttribute('NoBreak') or block == target then continue end

				local curdist = cost + (breakmethod or getBlockHits)(block, side)
				if curdist < (distances[side] or math.huge) then
					distances[side] = curdist
					gaps[side] = 0
					sources[side] = side
					path[side] = source
					push(curdist, side)
				end
			end
		end

		local origin = entitylib.character.RootPart.Position
		local candidates = {}
		for node, cells in exposed do
			table.insert(candidates, {distances[node], node, cells})
		end
		table.sort(candidates, function(a, b)
			if a[1] == b[1] then
				return (a[2] - origin).Magnitude < (b[2] - origin).Magnitude
			end
			return a[1] < b[1]
		end)

		local routes = {}
		local function isOpen(cell)
			if routes[cell] ~= nil then
				return routes[cell]
			end
			local queue, seen, open = {cell}, {[cell] = true}, true

			for _ = 1, 400 do
				local current = table.remove(queue)
				if not current then
					open = false
					break
				end
				if (current - blockpos).Magnitude > 15 then break end

				for _, side in sides do
					side = current + side
					if seen[side] or getPlacedBlock(side) then continue end
					seen[side] = true
					table.insert(queue, side)
				end
			end

			for reached in seen do
				routes[reached] = open
			end
			return open
		end

		--[[
			Sampling a line every stud rounds each point to a cell and can report a block
			the line never enters, so the grid is walked one crossing at a time instead.
		]]
		local function boundary(index, component, delta)
			if delta == 0 then
				return 0, math.huge, math.huge
			end
			local step = delta > 0 and 1 or -1
			return step, ((((index + (step * 0.5)) * 3) - component) / delta), (3 / math.abs(delta))
		end

		local sightlines = {}
		local function canSee(cell)
			if sightlines[cell] ~= nil then
				return sightlines[cell]
			end
			local start, direction = bedwars.BlockController:getBlockPosition(origin), cell - origin
			local x, y, z, clear = start.X, start.Y, start.Z, true

			local stepx, nextx, deltax = boundary(x, origin.X, direction.X)
			local stepy, nexty, deltay = boundary(y, origin.Y, direction.Y)
			local stepz, nextz, deltaz = boundary(z, origin.Z, direction.Z)

			for _ = 1, 100 do
				if nextx > 1 and nexty > 1 and nextz > 1 then break end

				if nextx <= nexty and nextx <= nextz then
					x, nextx = x + stepx, nextx + deltax
				elseif nexty <= nextz then
					y, nexty = y + stepy, nexty + deltay
				else
					z, nextz = z + stepz, nextz + deltaz
				end

				if getPlacedBlock(Vector3.new(x, y, z) * 3) then
					clear = false
					break
				end
			end

			sightlines[cell] = clear
			return clear
		end

		local pos, cost = nil, nil
		for _, candidate in candidates do
			if (candidate[2] - origin).Magnitude > 30 then continue end
			local bed = not solidonly and getPlacedBlock(candidate[2]) == target

			for _, cell in candidate[3] do
				if isOpen(cell) and (not bed or canSee(cell)) then
					pos, cost = candidate[2], candidate[1]
					break
				end
			end

			if pos then break end
		end

		if not pos then
			for _, candidate in candidates do
				if solidonly or getPlacedBlock(candidate[2]) ~= target then
					pos, cost = candidate[2], candidate[1]
					break
				end
			end
		end

		if pos then
			cache[blockpos] = {
				pos,
				cost,
				path
			}
			return pos, cost, path
		end

		return
	end

	bedwars.placeBlock = function(pos, item)
		if getItem(item) then
			store.blockPlacer.blockType = item
			return store.blockPlacer:placeBlock(bedwars.BlockController:getBlockPosition(pos))
		end
	end

	bedwars.breakBlock = function(block, effects, anim, customHealthbar, autotool, wallcheck, method)
		if lplr:GetAttribute('DenyBlockBreak') or not entitylib.isAlive or InfiniteFly.Enabled then return end
		local handler = bedwars.BlockController:getHandlerRegistry():getHandler(block.Name)
		local cost, pos, target, path = math.huge

		for _, v in (handler and handler:getContainedPositions(block) or {block.Position / 3}) do
			local dpos, dcost, dpath = calculatePath(block, v * 3, not wallcheck, method or nil)
			if dpos and dcost < cost then
				cost, pos, target, path = dcost, dpos, v * 3, dpath
			end
		end

		if pos then
			if (entitylib.character.RootPart.Position - pos).Magnitude > 30 then return end
			local dblock, dpos = getPlacedBlock(pos)
			if not dblock then return end

			if (workspace:GetServerTimeNow() - bedwars.SwordController.lastAttack) > 0.4 then
				local breaktype = bedwars.ItemMeta[dblock.Name].block.breakType
				local tool = store.tools[breaktype]
				if tool then
					if autotool then
						local hotbar = getHotbar(tool.tool)
						if hotbar then
							hotbarSwitch(hotbar)
						end
					else
						switchItem(tool.tool)
					end
				end
			end

			if blockhealthbar.blockHealth == -1 or dpos ~= blockhealthbar.breakingBlockPosition then
				blockhealthbar.blockHealth = getBlockHealth(dblock, dpos)
				blockhealthbar.breakingBlockPosition = dpos
			end

			bedwars.ClientDamageBlock:Get('DamageBlock'):CallServerAsync({
				blockRef = {blockPosition = dpos},
				hitPosition = pos,
				hitNormal = Vector3.FromNormalId(Enum.NormalId.Top)
			}):andThen(function(result)
				if result then
					if result == 'cancelled' then
						store.damageBlockFail = tick() + 1
						return
					end

					if effects then
						local blockdmg = (blockhealthbar.blockHealth - (result == 'destroyed' and 0 or getBlockHealth(dblock, dpos)))
						customHealthbar = customHealthbar or bedwars.BlockBreaker.updateHealthbar
						customHealthbar(bedwars.BlockBreaker, {blockPosition = dpos}, blockhealthbar.blockHealth, dblock:GetAttribute('MaxHealth'), blockdmg, dblock)
						blockhealthbar.blockHealth = math.max(blockhealthbar.blockHealth - blockdmg, 0)

						if blockhealthbar.blockHealth <= 0 then
							bedwars.BlockBreaker.breakEffect:playBreak(dblock.Name, dpos, lplr)
							if bedwars.BlockBreaker.healthbarMaid then bedwars.BlockBreaker.healthbarMaid:DoCleaning() end
							blockhealthbar.breakingBlockPosition = Vector3.zero
						else
							bedwars.BlockBreaker.breakEffect:playHit(dblock.Name, dpos, lplr)
						end
					end

					if anim then
						local animation = bedwars.AnimationUtil:playAnimation(lplr, bedwars.BlockController:getAnimationController():getAssetId(1))
						bedwars.ViewmodelController:playAnimation(15)
						task.wait(0.3)
						animation:Stop()
						animation:Destroy()
					end
				end
			end)

			if effects then
				return pos, path, target
			end
		end
	end

	for _, v in Enum.NormalId:GetEnumItems() do
		table.insert(sides, Vector3.FromNormalId(v) * 3)
	end

	local function updateStore(new, old)
		if new.Bedwars ~= old.Bedwars then
			store.equippedKit = new.Bedwars.kit ~= 'none' and new.Bedwars.kit or ''
		end

		if new.Game ~= old.Game then
			store.matchState = new.Game.matchState
			store.queueType = new.Game.queueType or 'bedwars_test'
		end

		if new.Inventory ~= old.Inventory then
			local newinv = (new.Inventory and new.Inventory.observedInventory or {inventory = {}})
			local oldinv = (old.Inventory and old.Inventory.observedInventory or {inventory = {}})
			store.inventory = newinv

			if newinv ~= oldinv then
				vapeEvents.InventoryChanged:Fire()
			end

			if newinv.inventory.items ~= oldinv.inventory.items then
				vapeEvents.InventoryAmountChanged:Fire()
				store.tools.sword = getSword()
				for _, v in {'stone', 'wood', 'wool'} do
					store.tools[v] = getTool(v)
				end
			end

			if newinv.inventory.hand ~= oldinv.inventory.hand then
				local currentHand, toolType = new.Inventory.observedInventory.inventory.hand, ''
				if currentHand then
					local handData = bedwars.ItemMeta[currentHand.itemType]
					toolType = handData.sword and 'sword' or handData.block and 'block' or currentHand.itemType:find('bow') and 'bow'
				end

				store.hand = {
					tool = currentHand and currentHand.tool,
					amount = currentHand and currentHand.amount or 0,
					toolType = toolType
				}
			end
		end
	end

	local storeChanged = bedwars.Store.changed:connect(updateStore)
	updateStore(bedwars.Store:getState(), {})

	for _, event in {'MatchEndEvent', 'BedwarsBedBreak', 'BalloonPopped', 'AngelProgress', 'GrapplingHookFunctions'} do
		if not vape.Connections then return end
		bedwars.Client:WaitFor(event):andThen(function(connection)
			vape:Clean(connection:Connect(function(...)
				vapeEvents[event]:Fire(...)
			end))
		end)
	end

	if bedwars.ZapNetworking.EntityDeathEventZap then
		vape:Clean(bedwars.ZapNetworking.EntityDeathEventZap.On(function(deathTable)
			vapeEvents.EntityDeathEvent:Fire(deathTable)
		end))
	end

	vape:Clean(bedwars.ZapNetworking.EntityDamageEventZap.On(function(...)
		vapeEvents.EntityDamageEvent:Fire({
			entityInstance = ...,
			damage = select(2, ...),
			damageType = select(3, ...),
			fromPosition = select(4, ...),
			fromEntity = select(5, ...),
			knockbackMultiplier = select(6, ...),
			knockbackId = select(7, ...),
			disableDamageHighlight = select(13, ...)
		})
	end))

	for _, event in {'PlaceBlockEvent', 'BreakBlockEvent'} do
		vape:Clean(bedwars.ZapNetworking[event..'Zap'].On(function(...)
			local data = {
				blockRef = {
					blockPosition = ...,
				},
				player = select(5, ...)
			}
			for i, v in cache do
				if ((data.blockRef.blockPosition * 3) - v[1]).Magnitude <= 30 then
					table.clear(v[3])
					table.clear(v)
					cache[i] = nil
				end
			end
			vapeEvents[event]:Fire(data)
		end))
	end

	store.blocks = collection('block', gui)
	store.shop = collection({'BedwarsItemShop', 'TeamUpgradeShopkeeper'}, gui, function(tab, obj)
		table.insert(tab, {
			Id = obj.Name,
			RootPart = obj,
			Shop = obj:HasTag('BedwarsItemShop'),
			Upgrades = obj:HasTag('TeamUpgradeShopkeeper')
		})
	end)
	store.enchant = collection({'enchant-table', 'broken-enchant-table'}, gui, nil, function(tab, obj, tag)
		if obj:HasTag('enchant-table') and tag == 'broken-enchant-table' then return end
		obj = table.find(tab, obj)
		if obj then
			table.remove(tab, obj)
		end
	end)

	local kills = sessioninfo:AddItem('Kills')
	local beds = sessioninfo:AddItem('Beds')
	local wins = sessioninfo:AddItem('Wins')
	local games = sessioninfo:AddItem('Games')

	local mapname = 'Unknown'
	sessioninfo:AddItem('Map', 0, function()
		return mapname
	end, false)

	task.delay(1, function()
		games:Increment()
	end)

	task.spawn(function()
		pcall(function()
			repeat task.wait() until store.matchState ~= 0 or vape.Loaded == nil
			if vape.Loaded == nil then return end
			local map = workspace:WaitForChild('Map', 5):WaitForChild('Worlds', 5):GetChildren()[1]
			mapname = map.Name
			mapname = string.gsub(string.split(mapname, '_')[2] or mapname, '-', '') or 'Blank'
			store.map = map
		end)
	end)

	vape:Clean(vapeEvents.BedwarsBedBreak.Event:Connect(function(bedTable)
		if bedTable.player and bedTable.player.UserId == lplr.UserId then
			beds:Increment()
		end
	end))

	vape:Clean(vapeEvents.MatchEndEvent.Event:Connect(function(winTable)
		if (bedwars.Store:getState().Game.myTeam or {}).id == winTable.winningTeamId or lplr.Neutral then
			wins:Increment()
		end
	end))

	vape:Clean(vapeEvents.EntityDeathEvent.Event:Connect(function(deathTable)
		local killer = playersService:GetPlayerFromCharacter(deathTable.fromEntity)
		local killed = playersService:GetPlayerFromCharacter(deathTable.entityInstance)
		if not killed or not killer then return end

		if killed ~= lplr and killer == lplr then
			kills:Increment()
		end
	end))

	task.spawn(function()
		repeat
			if entitylib.isAlive then
				entitylib.character.AirTime = entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air and tick() or entitylib.character.AirTime
			end

			for _, v in entitylib.List do
				v.LandTick = math.abs(v.RootPart.Velocity.Y) < 0.1 and v.LandTick or tick()
				if (tick() - v.LandTick) > 0.2 and v.Jumps ~= 0 then
					v.Jumps = 0
					v.Jumping = false
				end
			end
			task.wait()
		until vape.Loaded == nil
	end)

	pcall(function()
		if getthreadidentity and setthreadidentity then
			local old = getthreadidentity()
			setthreadidentity(2)

			bedwars.Shop = require(replicatedStorage.TS.games.bedwars.shop['bedwars-shop']).BedwarsShop
			bedwars.ShopItems = debug.getupvalue(debug.getupvalue(bedwars.Shop.getShopItem, 1), 2)
			bedwars.Shop.getShopItem('iron_sword', lplr)

			setthreadidentity(old)
			store.shopLoaded = true
		else
			task.spawn(function()
				repeat
					task.wait(0.1)
				until vape.Loaded == nil or not bedwars.AppController or bedwars.AppController:isAppOpen('BedwarsItemShopApp')

				bedwars.Shop = require(replicatedStorage.TS.games.bedwars.shop['bedwars-shop']).BedwarsShop
				bedwars.ShopItems = debug.getupvalue(debug.getupvalue(bedwars.Shop.getShopItem, 1), 2)
				store.shopLoaded = true
			end)
		end
	end)

	vape:Clean(function()
		Client.Get = OldGet
		bedwars.BlockController.isBlockBreakable = OldBreak
		store.blockPlacer:disable()
		for _, v in vapeEvents do
			v:Destroy()
		end
		for _, v in cache do
			table.clear(v[3])
			table.clear(v)
		end
		table.clear(store.blockPlacer)
		table.clear(vapeEvents)
		table.clear(bedwars)
		table.clear(store)
		table.clear(cache)
		table.clear(sides)
		table.clear(remotes)
		storeChanged:disconnect()
		storeChanged = nil
	end)
end)

for _, v in {'AntiRagdoll', 'TriggerBot', 'SilentAim', 'AutoRejoin', 'Rejoin', 'Disabler', 'Timer', 'ServerHop', 'MouseTP', 'MurderMystery'} do
	vape:Remove(v)
end
run(function()
	-- LagSwitch: makes us lag spike over and over. Each spike holds everything we send
	-- (movement and hits) and freezes everyone on our screen, then it all goes out at once.
	-- The short gap between spikes lets the server hear from us, so it doesn't drop us.
	local LagSwitch
	local SpikeLength
	local GapLength
	local frozen = {}
	local spiking = false
	local runId = 0

	local function setSending(on)
		if not setfflag then
			return false
		end
		return (pcall(function()
			setfflag('PhysicsSenderMaxBandwidthBps', on and '38760' or '0')
			setfflag('DataSenderRate', on and '60' or '-1')
		end))
	end

	local function release()
		spiking = false
		setSending(true)
		for root, data in frozen do
			-- Put them where they really are now, so standing players don't stay stuck
			if root.Parent then
				pcall(function()
					root.CFrame = data.real
				end)
			end
			for track, speed in data.tracks do
				pcall(track.AdjustSpeed, track, speed)
			end
		end
		table.clear(frozen)
	end

	local function freezeAll()
		if not spiking then
			return
		end
		for _, ent in entitylib.List do
			local root = ent.RootPart
			if root and root.Parent and ent.Player ~= lplr then
				local data = frozen[root]
				if not data then
					data = {hold = root.CFrame, real = root.CFrame, tracks = {}}
					frozen[root] = data
					local animator = ent.Humanoid and typeof(ent.Humanoid) == 'Instance' and ent.Humanoid:FindFirstChildOfClass('Animator')
					if animator then
						for _, track in animator:GetPlayingAnimationTracks() do
							data.tracks[track] = track.Speed
							track:AdjustSpeed(0)
						end
					end
				elseif (root.Position - data.hold.Position).Magnitude > 0.05 then
					-- A new position came in from the server: remember it, then hold them again
					data.real = root.CFrame
				end
				root.CFrame = data.hold
				root.AssemblyLinearVelocity = Vector3.zero
			end
		end
	end

	LagSwitch = vape.Categories.Utility:CreateModule({
		Name = 'LagSwitch',
		Function = function(callback)
			runId += 1
			if callback then
				local myRun = runId
				local teleporting = false
				if not setSending(true) then
					notif('LagSwitch', 'Your executor has no working setfflag, so you will not really lag', 6, 'alert')
				end
				LagSwitch:Clean(lplr.OnTeleport:Connect(function()
					teleporting = true
					release()
				end))
				LagSwitch:Clean(runService.PreSimulation:Connect(freezeAll))
				LagSwitch:Clean(runService.RenderStepped:Connect(freezeAll))
				while LagSwitch.Enabled and runId == myRun and not teleporting do
					spiking = true
					setSending(false)
					task.wait(SpikeLength.Value)
					-- Turned off (or on again) mid-spike: that toggle already cleaned up
					if runId ~= myRun then
						return
					end
					release()
					task.wait(GapLength.Value)
				end
			else
				release()
			end
		end,
		Tooltip = 'Makes you lag spike. Your movement and hits are held, then sent all at once.\nTurn off to go back to normal instantly.'
	})
	SpikeLength = LagSwitch:CreateSlider({
		Name = 'Spike length',
		Min = 0.1,
		Max = 2,
		Default = 0.5,
		Decimal = 100,
		Tooltip = 'Seconds each lag spike lasts. Longer is more likely to disconnect you or pull you back.'
	})
	GapLength = LagSwitch:CreateSlider({
		Name = 'Time between spikes',
		Min = 0.1,
		Max = 2,
		Default = 0.2,
		Decimal = 100
	})
end)
run(function()
	local AimAssist
	local Targets
	local Sort
	local AimSpeed
	local Distance
	local AngleSlider
	local StrafeIncrease
	local KillauraTarget
	local ClickAim
	
	AimAssist = vape.Categories.Combat:CreateModule({
		Name = 'AimAssist',
		Function = function(callback)
			if callback then
				AimAssist:Clean(runService.Heartbeat:Connect(function(dt)
					if entitylib.isAlive and store.hand.toolType == 'sword' and ((not ClickAim.Enabled) or (tick() - bedwars.SwordController.lastSwing) < 0.4) then
						local ent = not KillauraTarget.Enabled and entitylib.EntityPosition({
							Range = Distance.Value,
							Part = 'RootPart',
							Wallcheck = Targets.Walls.Enabled,
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Sort = sortmethods[Sort.Value]
						}) or store.KillauraTarget
	
						if ent then
							local delta = (ent.RootPart.Position - entitylib.character.RootPart.Position)
							local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)
							local flatDelta = delta * Vector3.new(1, 0, 1)
							if flatDelta.Magnitude <= 0 then return end
							local angle = math.acos(math.clamp(localfacing:Dot(flatDelta.Unit), -1, 1))
							if angle >= (math.rad(AngleSlider.Value) / 2) then return end
							targetinfo.Targets[ent] = tick() + 1
							gameCamera.CFrame = gameCamera.CFrame:Lerp(CFrame.lookAt(gameCamera.CFrame.p, ent.RootPart.Position), (AimSpeed.Value + (StrafeIncrease.Enabled and (inputService:IsKeyDown(Enum.KeyCode.A) or inputService:IsKeyDown(Enum.KeyCode.D)) and 10 or 0)) * dt)
						end
					end
				end))
			end
		end,
		Tooltip = 'Smoothly aims to closest valid target with sword'
	})
	Targets = AimAssist:CreateTargets({
		Players = true,
		Walls = true
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	Sort = AimAssist:CreateDropdown({
		Name = 'Target Mode',
		List = methods
	})
	AimSpeed = AimAssist:CreateSlider({
		Name = 'Aim Speed',
		Min = 1,
		Max = 20,
		Default = 6
	})
	Distance = AimAssist:CreateSlider({
		Name = 'Distance',
		Min = 1,
		Max = 30,
		Default = 30,
		Suffx = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AngleSlider = AimAssist:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 70
	})
	ClickAim = AimAssist:CreateToggle({
		Name = 'Click Aim',
		Default = true
	})
	KillauraTarget = AimAssist:CreateToggle({
		Name = 'Use killaura target'
	})
	StrafeIncrease = AimAssist:CreateToggle({Name = 'Strafe increase'})
end)
	
run(function()
	local old
	
	AutoCharge = vape.Categories.Combat:CreateModule({
	    Name = 'AutoCharge',
	    Function = function(callback)
	        debug.setconstant(bedwars.SwordController.attackEntity, 58, callback and 'damage' or 'multiHitCheckDurationSec')
	        if callback then
	            local chargeSwingTime = 0
	            local canSwing
	
	            old = bedwars.SwordController.sendServerRequest
	            bedwars.SwordController.sendServerRequest = function(self, ...)
	                if (os.clock() - chargeSwingTime) < AutoChargeTime.Value then return end
	                self.lastSwingServerTimeDelta = 0.5
	                chargeSwingTime = os.clock()
	                canSwing = true
	
	                local item = self:getHandItem()
	                if item and item.tool then
	                    self:playSwordEffect(bedwars.ItemMeta[item.tool.Name], false)
	                end
	
	                return old(self, ...)
	            end
	
	            oldSwing = bedwars.SwordController.playSwordEffect
	            bedwars.SwordController.playSwordEffect = function(...)
	                if not canSwing then return end
	                canSwing = false
	                return oldSwing(...)
	            end
	        else
	            if old then
	                bedwars.SwordController.sendServerRequest = old
	                old = nil
	            end
	
	            if oldSwing then
	                bedwars.SwordController.playSwordEffect = oldSwing
	                oldSwing = nil
	            end
	        end
	    end,
	    Tooltip = 'Allows you to get charged hits while spam clicking.'
	})
	AutoChargeTime = AutoCharge:CreateSlider({
	    Name = 'Charge Time',
	    Min = 0,
	    Max = 0.5,
	    Default = 0.4,
	    Decimal = 100
	})
end)
	
run(function()
	local AutoClicker
	local CPS
	local BlockCPS = {}
	local Thread

	local function AutoClick()
		if Thread then
			task.cancel(Thread)
		end

		Thread = task.spawn(function()
			repeat
					if not bedwars.AppController or not bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then
					local blockPlacer = bedwars.BlockPlacementController.blockPlacer
					if store.hand.toolType == 'block' and blockPlacer then
						if (workspace:GetServerTimeNow() - bedwars.BlockCpsController.lastPlaceTimestamp) >= ((1 / 12) * 0.5) then
							local mouseinfo = blockPlacer.clientManager:getBlockSelector():getMouseInfo(0)
							if mouseinfo and mouseinfo.placementPosition == mouseinfo.placementPosition then
								task.spawn(blockPlacer.placeBlock, blockPlacer, mouseinfo.placementPosition)
							end
						end
					elseif store.hand.toolType == 'sword' then
						bedwars.SwordController:swingSwordAtMouse(0.39)
					end
				end

				task.wait(1 / (store.hand.toolType == 'block' and BlockCPS or CPS).GetRandomValue())
			until not AutoClicker.Enabled
		end)
	end

	AutoClicker = vape.Categories.Combat:CreateModule({
		Name = 'AutoClicker',
		Function = function(callback)
			if callback then
				AutoClicker:Clean(inputService.InputBegan:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 then
						AutoClick()
					end
				end))

				AutoClicker:Clean(inputService.InputEnded:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 and Thread then
						task.cancel(Thread)
						Thread = nil
					end
				end))

				if inputService.TouchEnabled then
					pcall(function()
						AutoClicker:Clean(lplr.PlayerGui.MobileUI['2'].MouseButton1Down:Connect(AutoClick))
						AutoClicker:Clean(lplr.PlayerGui.MobileUI['2'].MouseButton1Up:Connect(function()
							if Thread then
								task.cancel(Thread)
								Thread = nil
							end
						end))
					end)
				end
			else
				if Thread then
					task.cancel(Thread)
					Thread = nil
				end
			end
		end,
		Tooltip = 'Hold attack button to automatically click'
	})
	CPS = AutoClicker:CreateTwoSlider({
		Name = 'CPS',
		Min = 1,
		Max = 9,
		DefaultMin = 7,
		DefaultMax = 7
	})
	AutoClicker:CreateToggle({
		Name = 'Place Blocks',
		Default = true,
		Function = function(callback)
			if BlockCPS.Object then
				BlockCPS.Object.Visible = callback
			end
		end
	})
	BlockCPS = AutoClicker:CreateTwoSlider({
		Name = 'Block CPS',
		Min = 1,
		Max = 12,
		DefaultMin = 12,
		DefaultMax = 12,
		Darker = true
	})
end)
	
run(function()
	local old
	
	vape.Categories.Combat:CreateModule({
		Name = 'NoClickDelay',
		Function = function(callback)
			if callback then
				old = bedwars.SwordController.isClickingTooFast
				bedwars.SwordController.isClickingTooFast = function(self)
					self.lastSwing = os.clock()
					return false
				end
			else
				bedwars.SwordController.isClickingTooFast = old
			end
		end,
		Tooltip = 'Remove the CPS cap'
	})
end)
	
run(function()
	local BlockReach
	local BlockRange
	local BreakReach
	local BreakRange
	local SwordReach
	local SwordRange
	
	local old
	
	Reach = vape.Categories.Combat:CreateModule({
		Name = 'Reach',
		Tooltip = 'Allows you to place, attack, and break further',
		Function = function(callback)
		if bedwars.CombatConstant then bedwars.CombatConstant.RAYCAST_SWORD_CHARACTER_DISTANCE = callback and SwordReach.Enabled and SwordRange.Value + 2 or 14.4 end
			if callback then
				old = bedwars.BlockSelector.getMouseInfo
				bedwars.BlockSelector.getMouseInfo = function(...)
					local Self, Select, Args = ...
					if not Args then
						Args = {}
					end
					if Select == 0 then
						Args.range = BlockReach.Enabled and BlockRange.Value or 24
					elseif Select == 1 then
						Args.range = BreakReach.Enabled and BreakRange.Value or 18
					end
					return old(Self, Select, Args)
				end
			else
				bedwars.BlockSelector.getMouseInfo = old
				old = nil
			end
		end,
	})
	SwordReach = Reach:CreateToggle({
		Name = 'Sword Reach',
		Function = function(callback)
			if bedwars.CombatConstant then bedwars.CombatConstant.RAYCAST_SWORD_CHARACTER_DISTANCE = Reach.Enabled and callback and SwordRange.Value + 2 or 14.4 end
			pcall(function()
				SwordRange.Object.Visible = callback
			end)
		end,
		Default = true
	})
	SwordRange = Reach:CreateSlider({
		Name = 'Sword Range',
		Min = 1,
		Max = 18,
		Default = 18,
		Decimal = 5,
		Darker = true,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end,
		Function = function(val)
			if bedwars.CombatConstant then bedwars.CombatConstant.RAYCAST_SWORD_CHARACTER_DISTANCE = Reach.Enabled and SwordReach.Enabled and val or 14.4 end
		end
	})
	BlockReach = Reach:CreateToggle({
		Name = 'Placement Reach',
		Function = function(callback)
			BlockRange.Object.Visible = callback
		end
	})
	BlockRange = Reach:CreateSlider({
		Name = 'Placement Range',
		Min = 1,
		Max = 60,
		Default = 18,
		Darker = true,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end,
		Visible = false
	})
	BreakReach = Reach:CreateToggle({
		Name = 'Break Reach',
		Function = function(callback)
			BreakRange.Object.Visible = callback
		end
	})
	BreakRange = Reach:CreateSlider({
		Name = 'Break Range',
		Min = 1,
		Max = 30,
		Default = 30,
		Decimal = 5,
		Darker = true,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end,
		Visible = false
	})
	Reach:CreateButton({
		Name = 'Reset to default reach',
		Tooltip = 'Resets every range back to default',
		Function = function()
			BreakRange:SetValue(18)
			BlockRange:SetValue(24)
			SwordRange:SetValue(12.4)
		end
	})
end)

run(function()
    local ShopQuickBuy -- coded by seven
    local HoldDelay
    local CPS
    
    local holding = false
    local clickThread
	local purchaseInFlight = false
	local purchaseStartedAt = 0
	local nextPurchaseAt = 0
    
    local function getShopId()
        if not entitylib.isAlive then return nil end
        local localPosition = entitylib.character.RootPart.Position
        local id
        for _, v in store.shop do
            if v.Shop and (v.RootPart.Position - localPosition).Magnitude <= 20 then
                id = v.Id
            end
        end
        return id
    end
    
    local function getHoveredItem()
        local mousepos = (inputService:GetMouseLocation() - guiService:GetGuiInset())
        for _, v in lplr.PlayerGui:GetGuiObjectsAtPosition(mousepos.X, mousepos.Y) do
            local obj = v
            while obj and obj ~= lplr.PlayerGui do
                local itemType = obj.Name:match('^(.+)_ShopItemCard$')
                if itemType then
                    return itemType
                end
                obj = obj.Parent
            end
        end
    end
    
    local function canBuy(item)
        if item.ignoredByKit and table.find(item.ignoredByKit, store.equippedKit or '') then return false end
        if item.lockedByForge or item.disabled then return false end
        if item.require and item.require.teamUpgrade then
            if (bedwars.Store:getState().Bedwars.teamUpgrades[item.require.teamUpgrade.upgradeId] or -1) < item.require.teamUpgrade.lowestTierIndex then
                return false
            end
        end
        local currency = getItem(item.currency)
        return (currency and currency.amount or 0) >= item.price
    end
    
    local function purchase(itemType, shopId)
		if purchaseInFlight or tick() < nextPurchaseAt then return end
    
        local item = bedwars.Shop.getShopItem(itemType, lplr, {shopId = shopId})
        if not item or not canBuy(item) then return end
    
		purchaseInFlight = true
		purchaseStartedAt = tick()
		local callSucceeded, purchasePromise = pcall(function()
			return bedwars.Client:Get('BedwarsPurchaseItem'):CallServerAsync({
				shopItem = item,
				shopId = shopId
			})
		end)
		if not callSucceeded or not purchasePromise then
			purchaseInFlight = false
			return
		end

		purchasePromise:andThen(function(suc)
			purchaseInFlight = false
			nextPurchaseAt = tick() + 0.2
            if not suc then return end
			local soundManager = bedwars.SoundManager
			local soundList = bedwars.SoundList
			if soundManager and soundManager.playSound and soundList and soundList.BEDWARS_PURCHASE_ITEM then
				soundManager:playSound(soundList.BEDWARS_PURCHASE_ITEM)
			end
		end):catch(function()
			purchaseInFlight = false
			nextPurchaseAt = tick() + 0.2
        end)
    end
    
    local function startClicking(itemType)
        if clickThread then
            task.cancel(clickThread)
        end
        clickThread = task.spawn(function()
            repeat
				if purchaseInFlight and (tick() - purchaseStartedAt) > 4 then
					purchaseInFlight = false
				end
	                local shopId = bedwars.AppController and bedwars.AppController:isAppOpen('BedwarsItemShopApp') and store.shopLoaded and getShopId()
                if shopId then
                    purchase(itemType, shopId)
                end
                task.wait(1 / CPS.Value)
            until not holding
            clickThread = nil
        end)
    end
    
    ShopQuickBuy = vape.Categories.Combat:CreateModule({
        Name = 'Shop Clicker',
        Function = function(callback)
            if callback then
                ShopQuickBuy:Clean(inputService.InputBegan:Connect(function(input)
                    if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
	                    if not bedwars.AppController or not bedwars.AppController:isAppOpen('BedwarsItemShopApp') then return end
    
                    local itemType = getHoveredItem()
                    if not itemType then return end
    
                    holding = true
                    task.delay(HoldDelay.Value, function()
                        if holding and getHoveredItem() == itemType then
                            startClicking(itemType)
                        end
                    end)
                end))
    
                ShopQuickBuy:Clean(inputService.InputEnded:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1 then
                        holding = false
                    end
                end))
            else
                holding = false
                if clickThread then
                    task.cancel(clickThread)
                    clickThread = nil
                end
            end
        end,
        Tooltip = 'Hold on a shop item to rapidly buy it.'
    })
    HoldDelay = ShopQuickBuy:CreateSlider({
        Name = 'Hold Delay',
        Min = 0,
        Max = 1,
        Default = 0.15,
        Decimal = 20,
        Suffix = 'seconds'
    })
    CPS = ShopQuickBuy:CreateSlider({
        Name = 'CPS',
        Min = 1,
        Max = 20,
        Default = 20,
        Darker = true
    })
end)

				run(function()
					local SilentAura
					local ExtendedRange
					local ExtendedRangeSlider
					local WallCheck
					local TargetMode
					local Prediction
					local HitRate
					local MaxAngle
					local silentAttackRemote
					local lastHitTime = 0
					local loopToken = 0
					local BASE_RANGE = 13.8
				
					task.spawn(function()
						silentAttackRemote = bedwars.Client:Get(remotes.AttackEntity)
					end)
				
					local _saT4HitCount = {}
					local _saT4HitTick = {}
				
					local function fireSilentAttack(attackData)
						if not silentAttackRemote then return end
						local _atkPlr = playersService:GetPlayerFromCharacter(attackData.entityInstance)
						if _atkPlr and whitelist and whitelist.get then
							local success, _, protected = pcall(whitelist.get, whitelist, _atkPlr)
							if success and protected then return end
						end
						local selfpos = attackData.validate.selfPosition.value
						local targetpos = attackData.validate.targetPosition.value
						local actualDistance = (selfpos - targetpos).Magnitude
						if actualDistance > 14.4 and actualDistance <= 30 then
							local direction = (targetpos - selfpos).Unit
							local moveDistance = math.min(actualDistance - 14.3, 8)
							attackData.validate.selfPosition.value = selfpos + (direction * moveDistance)
							local pullDistance = math.min(actualDistance - 14.3, 4)
							attackData.validate.targetPosition.value = targetpos - (direction * pullDistance)
							attackData.validate.raycast = attackData.validate.raycast or {}
							attackData.validate.raycast.cameraPosition = attackData.validate.raycast.cameraPosition or {}
							attackData.validate.raycast.cursorDirection = attackData.validate.raycast.cursorDirection or {}
							local extendedOrigin = selfpos + (direction * math.min(actualDistance - 12, 15))
							attackData.validate.raycast.cameraPosition.value = extendedOrigin
							attackData.validate.raycast.cursorDirection.value = direction
						end
						return silentAttackRemote:SendToServer(attackData)
					end
				
					local function getMaxRange()
						local base = BASE_RANGE
						if ExtendedRange and ExtendedRange.Enabled and ExtendedRangeSlider then
							base = base + ExtendedRangeSlider.Value
						end
						return base
					end
				
					local function canHitWithHitreg()
						local currentTime = tick()
						local hitreg = (HitRate and HitRate.Value or 34) + (math.random(-3, 3) / 10)
						local delayBetweenHits = 10 / math.max(hitreg, 1)
						if currentTime - lastHitTime >= delayBetweenHits then
							lastHitTime = currentTime
							return true
						end
						return false
					end
				
					local function getSilentTargetPosition(ent, dist)
						local root = ent.RootPart
						local targetPos = root.Position
						local velocity = root.AssemblyLinearVelocity or root.Velocity or Vector3.zero
						local predictionAmount = Prediction and Prediction.Value or 0
				
						if predictionAmount > 0 then
							targetPos += velocity * math.clamp((dist / 55) * predictionAmount, 0, 0.18)
						end
				
						return targetPos
					end
				
					local function gatherSilentTargets(selfpos, maxRange)
						local targets = {}
						local allEnts = entitylib.List
						for i = 1, #allEnts do
							local ent = allEnts[i]
							if not ent.RootPart then continue end
							if not ent.Targetable then continue end
							if not ent.Health or ent.Health <= 0 then continue end
							local dist = (ent.RootPart.Position - selfpos).Magnitude
							if dist <= maxRange then
								if WallCheck and WallCheck.Enabled and entitylib.Wallcheck(selfpos, ent.RootPart.Position, true) then continue end
								
								-- Angle check
								if MaxAngle and MaxAngle.Value < 360 then
									local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)
									local delta = (ent.RootPart.Position - selfpos)
									local flatDelta = delta * Vector3.new(1, 0, 1)
								if flatDelta.Magnitude <= 0 then continue end
								local angle = math.acos(math.clamp(localfacing:Dot(flatDelta.Unit), -1, 1))
									if angle > (math.rad(MaxAngle.Value) / 2) then continue end
								end
								
								local health = ent.Health or 100
								local velocity = ent.RootPart.AssemblyLinearVelocity or ent.RootPart.Velocity or Vector3.zero
								table.insert(targets, {
									ent = ent,
									dist = dist,
									health = health,
									score = (dist * 1.35) + (health * 0.18) + math.min(velocity.Magnitude, 28) * 0.08
								})
							end
						end
						table.sort(targets, function(a, b)
							local mode = TargetMode and TargetMode.Value or 'Smart'
							if mode == 'Health' then
								return a.health == b.health and a.dist < b.dist or a.health < b.health
							end
							if mode == 'Distance' then
								return a.dist < b.dist
							end
							return a.score < b.score
						end)
						return targets
					end
				
					local function cleanupSilentAura()
						loopToken += 1
						lastHitTime = 0
						store.KillauraTarget = nil
						pcall(function()
							if bedwars.SwordController then
								bedwars.SwordController.disableSwingState = false
								bedwars.SwordController.lastAttack = 0
							end
						end)
					end
				
					SilentAura = vape.Categories.Combat:CreateModule({
						Name = 'SilentAura',
						Function = function(callback)
							cleanupSilentAura()
							if not callback then return end
							local activeToken = loopToken
							task.spawn(function()
								repeat
									task.wait(1 / 60)
									if not SilentAura.Enabled then break end
									if activeToken ~= loopToken then break end
				
									if (tick() - bedwars.SwordController.lastSwing) > 0.2 then continue end
				
									local ok, open = pcall(function() return bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) end)
									if ok and open then continue end
				
					if tick() - (store.silasAbilityTime or 0) < 2.2 then continue end
					if tick() - (store.terraStompTime or 0) < 0.7 then continue end
					if tick() - (store.terraKickTime or 0) < 0.5 then continue end
				
									if store.hand.toolType ~= 'sword' then continue end
									if bedwars.DaoController and bedwars.DaoController.chargingMaid then continue end
				
									local sword = store.hand
									if not sword or not sword.tool then continue end
									local meta = bedwars.ItemMeta[sword.tool.Name]
									if not meta or not meta.sword then continue end
				
									if not entitylib.isAlive then continue end
									local selfpos = entitylib.character.RootPart.Position
				
									local maxRange = getMaxRange()
									local targets = gatherSilentTargets(selfpos, maxRange)
									if #targets == 0 then continue end
				
									if not canHitWithHitreg() then continue end
				
									local ent = targets[1].ent
									if not ent.RootPart then continue end
				
									local targetPos = getSilentTargetPosition(ent, targets[1].dist)
									local camPos = gameCamera.CFrame.Position
									local dir = (targetPos - camPos).Unit
				
									fireSilentAttack({
										weapon = sword.tool,
										entityInstance = ent.Character,
										chargedAttack = {chargeRatio = 0},
										validate = {
											raycast = {
												cameraPosition = {value = camPos},
												cursorDirection = {value = dir}
											},
											targetPosition = {value = targetPos},
											selfPosition = {value = selfpos}
										}
									})
								until not SilentAura.Enabled or activeToken ~= loopToken
							end)
						end
					})
				
					WallCheck = SilentAura:CreateToggle({
						Name = 'Wall Check',
						Tooltip = 'Stops SilentAura from attacking targets behind walls.'
					})
				
					TargetMode = SilentAura:CreateDropdown({
						Name = 'Target Mode',
						List = {'Smart', 'Distance', 'Health'},
						Tooltip = 'Smart balances distance, health and movement speed.'
					})
				
					Prediction = SilentAura:CreateSlider({
						Name = 'Prediction',
						Min = 0,
						Max = 1,
						Default = 0.35,
						Decimal = 100,
						Suffix = 'x'
					})
				
					HitRate = SilentAura:CreateSlider({
						Name = 'Hit Rate',
						Min = 28,
						Max = 38,
						Default = 34,
						Decimal = 10,
						Suffix = 'hz'
					})
				
					ExtendedRange = SilentAura:CreateToggle({
						Name = 'Extended Range',
						Function = function(callback)
							if ExtendedRangeSlider then
								ExtendedRangeSlider.Object.Visible = callback
							end
						end
					})
				
					ExtendedRangeSlider = SilentAura:CreateSlider({
						Name = 'Extend Range',
						Min = 1,
						Max = 3,
						Default = 1,
						Darker = true,
						Visible = false,
						Suffix = function(val)
							return val == 1 and 'stud' or 'studs'
						end
					})
				
					MaxAngle = SilentAura:CreateSlider({
						Name = 'Max Angle',
						Min = 1,
						Max = 360,
						Default = 360,
						Tooltip = 'Maximum angle to attack targets. 360 = all directions.'
					})
				end)
										
run(function()
	local Sprint
	local old
	
	Sprint = vape.Categories.Combat:CreateModule({
		Name = 'Sprint',
		Function = function(callback)
			if callback then
				if inputService.TouchEnabled then 
					pcall(function() 
						lplr.PlayerGui.MobileUI['4'].Visible = false 
					end) 
				end
				old = bedwars.SprintController.stopSprinting
				bedwars.SprintController.stopSprinting = function(...)
					local call = old(...)
					bedwars.SprintController:startSprinting()
					return call
				end
				Sprint:Clean(entitylib.Events.LocalAdded:Connect(function() 
					task.delay(0.1, function() 
						bedwars.SprintController:stopSprinting() 
					end) 
				end))
				bedwars.SprintController:stopSprinting()
			else
				if inputService.TouchEnabled then 
					pcall(function() 
						lplr.PlayerGui.MobileUI['4'].Visible = true 
					end) 
				end
				bedwars.SprintController.stopSprinting = old
				bedwars.SprintController:stopSprinting()
			end
		end,
		Tooltip = 'Sets your sprinting to true.'
	})
end)
run(function()
	local TriggerBot
	local CPS
	local rayParams = RaycastParams.new()
	local BowCheck
	TriggerBot = vape.Categories.Combat:CreateModule({
		Name = 'TriggerBot',
		Function = function(callback)
			if callback then
				repeat
					local doAttack
				if not bedwars.AppController or not bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then
						if entitylib.isAlive and store.hand.toolType == 'sword' and bedwars.DaoController.chargingMaid == nil then
							local attackRange = bedwars.ItemMeta[store.hand.tool.Name].sword.attackRange
							rayParams.FilterDescendantsInstances = {lplr.Character}
	
							local unit = lplr:GetMouse().UnitRay
							local localPos = entitylib.character.RootPart.Position
							local rayRange = (attackRange or 14.4)
							local ray = bedwars.QueryUtil:raycast(unit.Origin, unit.Direction * 200, rayParams)
							if ray and (localPos - ray.Instance.Position).Magnitude <= rayRange then
								local limit = (attackRange)
								for _, ent in entitylib.List do
									doAttack = ent.Targetable and ray.Instance:IsDescendantOf(ent.Character) and (localPos - ent.RootPart.Position).Magnitude <= rayRange
									if doAttack then
										break
									end
								end
							end
	
							doAttack = doAttack or bedwars.SwordController:getTargetInRegion(attackRange or 3.8 * 3, 0)
							if doAttack then
								bedwars.SwordController:swingSwordAtMouse()
							end
						end
						if BowCheck.Enabled then
							if store.hand.toolType == 'bow'  then
								local attackRange = 23
								rayParams.FilterDescendantsInstances = {lplr.Character}
		
								local unit = lplr:GetMouse().UnitRay
								local localPos = entitylib.character.RootPart.Position
								local rayRange = (attackRange)
								local ray = bedwars.QueryUtil:raycast(unit.Origin, unit.Direction * 200, rayParams)
								if ray and (localPos - ray.Instance.Position).Magnitude <= rayRange then
									local limit = (attackRange)
									for _, ent in entitylib.List do
										doAttack = ent.Targetable and ray.Instance:IsDescendantOf(ent.Character) and (localPos - ent.RootPart.Position).Magnitude <= rayRange
										if doAttack then
											break
										end
									end
								end
		
								doAttack = doAttack or bedwars.SwordController:getTargetInRegion(attackRange or 3.8 * 3, 0)
								if doAttack then
									mouse1click()
								end
							end
						end
					end
	
					task.wait(doAttack and 1 / CPS.GetRandomValue() or 0.016)
				until not TriggerBot.Enabled
			end
		end,
		Tooltip = 'Automatically swings when hovering over a entity'
	})
	CPS = TriggerBot:CreateTwoSlider({
		Name = 'CPS',
		Min = 1,
		Max = 9,
		DefaultMin = 7,
		DefaultMax = 7
	})
	BowCheck = TriggerBot:CreateToggle({Name='Bow Check'})
end)
	
run(function()
	local Velocity
	local Horizontal
	local Vertical
	local Chance
	local TargetCheck
	local rand, old = Random.new()
	
	Velocity = vape.Categories.Combat:CreateModule({
		Name = 'Velocity',
		Function = function(callback)
			if callback then
				old = bedwars.KnockbackUtil.applyKnockback
				bedwars.KnockbackUtil.applyKnockback = function(root, mass, dir, knockback, ...)
					if rand:NextNumber(0, 100) > Chance.Value then return end
					local check = (not TargetCheck.Enabled) or entitylib.EntityPosition({
						Range = 50,
						Part = 'RootPart',
						Players = true
					})
	
					if check then
						knockback = knockback or {}
						if Horizontal.Value == 0 and Vertical.Value == 0 then return end
						knockback.horizontal = (knockback.horizontal or 1) * (Horizontal.Value / 100)
						knockback.vertical = (knockback.vertical or 1) * (Vertical.Value / 100)
					end
					
					return old(root, mass, dir, knockback, ...)
				end
			else
				bedwars.KnockbackUtil.applyKnockback = old
			end
		end,
		Tooltip = 'Reduces knockback taken'
	})
	Horizontal = Velocity:CreateSlider({
		Name = 'Horizontal',
		Min = 0,
		Max = 100,
		Default = 0,
		Suffix = '%'
	})
	Vertical = Velocity:CreateSlider({
		Name = 'Vertical',
		Min = 0,
		Max = 100,
		Default = 0,
		Suffix = '%'
	})
	Chance = Velocity:CreateSlider({
		Name = 'Chance',
		Min = 0,
		Max = 100,
		Default = 100,
		Suffix = '%'
	})
	TargetCheck = Velocity:CreateToggle({Name = 'Only when targeting'})
end)
	
local AntiFallDirection
run(function()
	local AntiFall
	local Mode
	local Material
	local Color
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true

	local function getLowGround()
		local mag = math.huge
		for _, pos in bedwars.BlockController:getStore():getAllBlockPositions() do
			pos = pos * 3
			if pos.Y < mag and not getPlacedBlock(pos + Vector3.new(0, 3, 0)) then
				mag = pos.Y
			end
		end
		return mag
	end

	AntiFall = vape.Categories.Blatant:CreateModule({
		Name = 'AntiFall',
		Function = function(callback)
			if callback then
				repeat task.wait() until store.matchState ~= 0 or (not AntiFall.Enabled)
				if not AntiFall.Enabled then return end

				local pos, debounce = getLowGround(), tick()
				if pos ~= math.huge then
					AntiFallPart = Instance.new('Part')
					AntiFallPart.Size = Vector3.new(10000, 1, 10000)
					AntiFallPart.Transparency = 1 - Color.Opacity
					AntiFallPart.Material = Enum.Material[Material.Value]
					AntiFallPart.Color = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
					AntiFallPart.Position = Vector3.new(0, pos - 2, 0)
					AntiFallPart.CanCollide = Mode.Value == 'Collide'
					AntiFallPart.Anchored = true
					AntiFallPart.CanQuery = false
					AntiFallPart.Parent = workspace
					AntiFall:Clean(AntiFallPart)
					AntiFall:Clean(AntiFallPart.Touched:Connect(function(touched)
						if touched.Parent == lplr.Character and entitylib.isAlive and debounce < tick() then
							debounce = tick() + 0.1
							if Mode.Value == 'Normal' then
								local top = getNearGround()
								if top then
									local lastTeleport = lplr:GetAttribute('LastTeleported')
									local connection
									connection = runService.PreSimulation:Connect(function()
										if vape.Modules.Fly.Enabled or vape.Modules.InfiniteFly.Enabled or vape.Modules.LongJump.Enabled then
											connection:Disconnect()
											AntiFallDirection = nil
											return
										end

										if entitylib.isAlive and lplr:GetAttribute('LastTeleported') == lastTeleport then
											local delta = ((top - entitylib.character.RootPart.Position) * Vector3.new(1, 0, 1))
											local root = entitylib.character.RootPart
											AntiFallDirection = delta.Unit == delta.Unit and delta.Unit or Vector3.zero
											root.Velocity *= Vector3.new(1, 0, 1)
											rayCheck.FilterDescendantsInstances = {gameCamera, lplr.Character}
											rayCheck.CollisionGroup = root.CollisionGroup

											local ray = workspace:Raycast(root.Position, AntiFallDirection, rayCheck)
											if ray then
					for _ = 1, 14 do
													local dpos = roundPos(ray.Position + ray.Normal * 1.5) + Vector3.new(0, 3, 0)
													if not getPlacedBlock(dpos) then
														top = Vector3.new(top.X, pos.Y, top.Z)
														break
													end
												end
											end

											root.CFrame += Vector3.new(0, top.Y - root.Position.Y, 0)
											if not frictionTable.Speed then
												root.AssemblyLinearVelocity = (AntiFallDirection * getSpeed()) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
											end

											if delta.Magnitude < 1 then
												connection:Disconnect()
												AntiFallDirection = nil
											end
										else
											connection:Disconnect()
											AntiFallDirection = nil
										end
									end)
									AntiFall:Clean(connection)
								end
							elseif Mode.Value == 'Velocity' then
								entitylib.character.RootPart.Velocity = Vector3.new(entitylib.character.RootPart.Velocity.X, 100, entitylib.character.RootPart.Velocity.Z)
							end
						end
					end))
				end
			else
				AntiFallDirection = nil
			end
		end,
		Tooltip = 'Help\'s you with your Parkinson\'s\nPrevents you from falling into the void.'
	})
	Mode = AntiFall:CreateDropdown({
		Name = 'Move Mode',
		List = {'Normal', 'Collide', 'Velocity'},
		Function = function(val)
			if AntiFallPart then
				AntiFallPart.CanCollide = val == 'Collide'
			end
		end,
	Tooltip = 'Normal - Smoothly moves you towards the nearest safe point\nVelocity - Launches you upward after touching\nCollide - Allows you to walk on the part'
	})
	local materials = {'ForceField'}
	for _, v in Enum.Material:GetEnumItems() do
		if v.Name ~= 'ForceField' then
			table.insert(materials, v.Name)
		end
	end
	Material = AntiFall:CreateDropdown({
		Name = 'Material',
		List = materials,
		Function = function(val)
			if AntiFallPart then
				AntiFallPart.Material = Enum.Material[val]
			end
		end
	})
	Color = AntiFall:CreateColorSlider({
		Name = 'Color',
		DefaultOpacity = 0.5,
		Function = function(h, s, v, o)
			if AntiFallPart then
				AntiFallPart.Color = Color3.fromHSV(h, s, v)
				AntiFallPart.Transparency = 1 - o
			end
		end
	})
end)

run(function()
	local AutoDodge
	local BuiltIn
	local DodgeRange
	local ReactTime
	local HitRadius
	local DodgeSpeed
	local VoidDepth

	-- This was missing before, so every dodge crashed right as it started
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true
	local nextScan = 0
	local dodgeDir = nil
	local dodgeUntil = 0
	-- Parts spawned since AutoDodge turned on, with the time they appeared. Projectiles are
	-- always spawned, so watching new parts is enough and avoids sweeping the whole map.
	local watched = {}

	-- Yours and your team's arrows can't hurt you. Traps and turrets have no shooter, so keep those
	local function isHarmless(model)
		local id = model and model:GetAttribute('ProjectileShooter')
		if not id then
			return model ~= nil and playersService:GetPlayerFromCharacter(model) ~= nil
		end
		if id == lplr.UserId then
			return true
		end
		local shooter = playersService:GetPlayerByUserId(id)
		local team = lplr:GetAttribute('Team')
		return shooter ~= nil and team ~= nil and shooter:GetAttribute('Team') == team
	end

	-- Follows the arrow's curve against you standing still and against you walking on, since good
	-- players lead their shots. Returns seconds until it reaches you and where it passes
	local function getThreat(position, velocity, gravity, myPos, walking, radius, react)
		local bestTime, bestPoint
		for _, moving in {Vector3.zero, walking} do
			local t = 0
			while t <= react and (not bestTime or t < bestTime) do
				local point = position + velocity * t - Vector3.new(0, gravity * t * t / 2, 0)
				local offset = point - (myPos + moving * t)
				if math.abs(offset.Y) < 5 and Vector3.new(offset.X, 0, offset.Z).Magnitude < radius then
					bestTime, bestPoint = t, point - moving * t
					break
				end
				t += 0.01
			end
		end
		return bestTime, bestPoint
	end

	-- Ground all the way along the step (with room to spare) and no wall in it
	local function isSafe(from, dir)
		if workspace:Raycast(from, dir * 5, rayCheck) then
			return false
		end
		for _, distance in {3, 6, 9} do
			if not workspace:Raycast(from + dir * distance, Vector3.new(0, -VoidDepth.Value, 0), rayCheck) then
				return false
			end
		end
		return true
	end

	-- Sideways to the shot, on whichever side already takes you away from it
	local function pickSide(velocity, point, root)
		local flat = Vector3.new(velocity.X, 0, velocity.Z)
		if flat.Magnitude < 0.1 then
			flat = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		end
		flat = flat.Unit
		local side = Vector3.new(-flat.Z, 0, flat.X)
		local lean = side:Dot(root.Position - point)
		if math.abs(lean) < 0.5 then
			-- Dead center: carry on the way you're already going
			lean = side:Dot(root.AssemblyLinearVelocity)
		end
		if lean < 0 then
			side = -side
		end
		if isSafe(root.Position, side) then
			return side
		end
		return isSafe(root.Position, -side) and -side or nil
	end

	local function stop(root)
		if dodgeDir and root then
			-- Don't let the push carry you on after the arrow is gone
			local vel = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(0, vel.Y, 0)
		end
		dodgeDir = nil
	end

	AutoDodge = vape.Categories.Blatant:CreateModule({
		Name = 'AutoDodge',
		Function = function(callback)
			if callback then
				nextScan = 0
				dodgeDir = nil
				dodgeUntil = 0
				table.clear(watched)
				AutoDodge:Clean(workspace.DescendantAdded:Connect(function(obj)
					if obj:IsA('BasePart') then
						watched[obj] = os.clock()
					end
				end))
				AutoDodge:Clean(runService.PreSimulation:Connect(function()
					if not entitylib.isAlive then
						dodgeDir = nil
						return
					end
					local root = entitylib.character.RootPart
					if not root then return end
					local myPos = root.Position
					local now = os.clock()
					rayCheck.FilterDescendantsInstances = {gameCamera, lplr.Character}

					-- Scan on a throttle so it never lags the game
					if now >= nextScan then
						nextScan = now + 0.025
						local range = BuiltIn.Enabled and 250 or DodgeRange.Value
						local react = BuiltIn.Enabled and 0.7 or ReactTime.Value
						local radius = BuiltIn.Enabled and 4.5 or HitRadius.Value
						local walking = entitylib.character.Humanoid.MoveDirection * entitylib.character.Humanoid.WalkSpeed
						local bestTime, bestPoint, bestVelocity
						for obj, addedAt in watched do
							-- Projectiles live a few seconds at most, so forget old or removed parts
							if now - addedAt > 6 or not obj.Parent then
								watched[obj] = nil
								continue
							end
							local vel = obj.AssemblyLinearVelocity
							local rel = myPos - obj.Position
							-- Only fast parts in range that are heading toward you
							if vel.Magnitude < 40 or rel.Magnitude > range or vel:Dot(rel) <= 0 then continue end
							local model = obj:FindFirstAncestorOfClass('Model')
							if isHarmless(model) then
								watched[obj] = nil
								continue
							end
							local meta = model and bedwars.ProjectileMeta[model.Name]
							local t, point = getThreat(obj.Position, vel, meta and meta.gravitationalAcceleration or 35, myPos, walking, radius, react)
							-- A wall in the way already stops it
							if t and (not bestTime or t < bestTime) and not workspace:Raycast(obj.Position, (myPos - obj.Position) * 0.9, rayCheck) then
								bestTime, bestPoint, bestVelocity = t, point, vel
							end
						end
						if bestTime then
							-- Keep the side you started with, or two arrows make you shake in place
							local dir = dodgeDir and isSafe(myPos, dodgeDir) and dodgeDir or pickSide(bestVelocity, bestPoint, root)
							if dir then
								dodgeDir = dir
								dodgeUntil = now + 0.12
							end
						end
					end

					-- Push sideways, but stop at once if the ground ahead runs out
					if dodgeDir then
						if now < dodgeUntil and isSafe(myPos, dodgeDir) then
							root.AssemblyLinearVelocity = (dodgeDir * DodgeSpeed.Value) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
						else
							stop(root)
						end
					end
				end))
			else
				dodgeDir = nil
				table.clear(watched)
			end
		end,
		Tooltip = 'auto sidesteps incoming arrows n projectiles\nchecks for ground first so it never dodges u into the void'
	})
	BuiltIn = AutoDodge:CreateToggle({
		Name = 'Built-in settings',
		Default = true,
		Tooltip = 'Uses tested range, react time and hit radius instead of the sliders. Dodge speed and void depth still use yours'
	})
	DodgeRange = AutoDodge:CreateSlider({
		Name = 'Detect range',
		Min = 20,
		Max = 250,
		Default = 140
	})
	ReactTime = AutoDodge:CreateSlider({
		Name = 'React time',
		Min = 0.1,
		Max = 1,
		Default = 0.5,
		Decimal = 100
	})
	HitRadius = AutoDodge:CreateSlider({
		Name = 'Hit radius',
		Min = 2,
		Max = 14,
		Default = 6
	})
	DodgeSpeed = AutoDodge:CreateSlider({
		Name = 'Dodge speed',
		Min = 10,
		Max = 90,
		Default = 45
	})
	VoidDepth = AutoDodge:CreateSlider({
		Name = 'Void check depth',
		Min = 10,
		Max = 120,
		Default = 60
	})
end)

run(function()
	local FastBreak
	local Time
	
	FastBreak = vape.Categories.Blatant:CreateModule({
		Name = 'FastBreak',
		Function = function(callback)
			if callback then
				repeat
					bedwars.BlockBreakController.blockBreaker:setCooldown(Time.Value)
					task.wait(0.1)
				until not FastBreak.Enabled
			else
				bedwars.BlockBreakController.blockBreaker:setCooldown(0.3)
			end
		end,
		Tooltip = 'Decreases block hit cooldown'
	})
	Time = FastBreak:CreateSlider({
		Name = 'Break speed',
		Min = 0,
		Max = 0.3,
		Default = 0.25,
		Decimal = 100,
		Suffix = 'seconds'
	})
end)
	
local Fly
local LongJump
run(function()
	local Value
	local VerticalValue
	local WallCheck
	local PopBalloons
	local TP
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true
	local up, down, old = 0, 0

	Fly = vape.Categories.Blatant:CreateModule({
		Name = 'Fly',
		Function = function(callback)
			frictionTable.Fly = callback or nil
			updateVelocity()
			if callback then
				up, down, old = 0, 0, bedwars.BalloonController.deflateBalloon
				bedwars.BalloonController.deflateBalloon = function() end
				local tpTick, tpToggle, oldy = tick(), true

				if lplr.Character and (lplr.Character:GetAttribute('InflatedBalloons') or 0) == 0 and getItem('balloon') then
					bedwars.BalloonController:inflateBalloon()
				end
				Fly:Clean(vapeEvents.AttributeChanged.Event:Connect(function(changed)
					if changed == 'InflatedBalloons' and (lplr.Character:GetAttribute('InflatedBalloons') or 0) == 0 and getItem('balloon') then
						bedwars.BalloonController:inflateBalloon()
					end
				end))
				Fly:Clean(runService.PreSimulation:Connect(function(dt)
					if entitylib.isAlive and not InfiniteFly.Enabled and isnetworkowner(entitylib.character.RootPart) then
						local flyAllowed = (lplr.Character:GetAttribute('InflatedBalloons') and lplr.Character:GetAttribute('InflatedBalloons') > 0) or store.matchState == 2
						local mass = (1.5 + (flyAllowed and 6 or 0) * (tick() % 0.4 < 0.2 and -1 or 1)) + ((up + down) * VerticalValue.Value)
						local root, moveDirection = entitylib.character.RootPart, entitylib.character.Humanoid.MoveDirection
						local velo = getSpeed()
						local destination = (moveDirection * math.max(Value.Value - velo, 0) * dt)
						rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera, AntiFallPart}
						rayCheck.CollisionGroup = root.CollisionGroup

						if WallCheck.Enabled then
							local ray = workspace:Raycast(root.Position, destination, rayCheck)
							if ray then
								destination = ((ray.Position + ray.Normal) - root.Position)
							end
						end

						if not flyAllowed then
							if tpToggle then
								local airleft = (tick() - entitylib.character.AirTime)
								if airleft > 2 then
									if not oldy then
										local ray = workspace:Raycast(root.Position, Vector3.new(0, -1000, 0), rayCheck)
										if ray and TP.Enabled then
											tpToggle = false
											oldy = root.Position.Y
											tpTick = tick() + 0.11
											root.CFrame = CFrame.lookAlong(Vector3.new(root.Position.X, ray.Position.Y + entitylib.character.HipHeight, root.Position.Z), root.CFrame.LookVector)
										end
									end
								end
							else
								if oldy then
									if tpTick < tick() then
										local newpos = Vector3.new(root.Position.X, oldy, root.Position.Z)
										root.CFrame = CFrame.lookAlong(newpos, root.CFrame.LookVector)
										tpToggle = true
										oldy = nil
									else
										mass = 0
									end
								end
							end
						end

						root.CFrame += destination
						root.AssemblyLinearVelocity = (moveDirection * velo) + Vector3.new(0, mass, 0)
					end
				end))
				Fly:Clean(inputService.InputBegan:Connect(function(input)
					if not inputService:GetFocusedTextBox() then
						if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
							up = 1
						elseif input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.ButtonL2 then
							down = -1
						end
					end
				end))
				Fly:Clean(inputService.InputEnded:Connect(function(input)
					if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
						up = 0
					elseif input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.ButtonL2 then
						down = 0
					end
				end))
				if inputService.TouchEnabled then
					pcall(function()
						local jumpButton = lplr.PlayerGui.TouchGui.TouchControlFrame.JumpButton
						Fly:Clean(jumpButton:GetPropertyChangedSignal('ImageRectOffset'):Connect(function()
							up = jumpButton.ImageRectOffset.X == 146 and 1 or 0
						end))
					end)
				end
			else
				bedwars.BalloonController.deflateBalloon = old
				if PopBalloons.Enabled and entitylib.isAlive and (lplr.Character:GetAttribute('InflatedBalloons') or 0) > 0 then
					for _ = 1, 3 do
						bedwars.BalloonController:deflateBalloon()
					end
				end
			end
		end,
		ExtraText = function()
			return 'Heatseeker'
		end,
		Tooltip = 'Makes you go zoom.'
	})
	Value = Fly:CreateSlider({
		Name = 'Speed',
		Min = 1,
		Max = 23,
		Default = 23,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	VerticalValue = Fly:CreateSlider({
		Name = 'Vertical Speed',
		Min = 1,
		Max = 150,
		Default = 50,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	WallCheck = Fly:CreateToggle({
		Name = 'Wall Check',
		Default = true
	})
	PopBalloons = Fly:CreateToggle({
		Name = 'Pop Balloons',
		Default = true
	})
	TP = Fly:CreateToggle({
		Name = 'TP Down',
		Default = true
	})
end)
	
run(function()
	local SilentAim
	local Targets
	local TargetPart
	local SortMethod
	local Range
	local FOV
	local SAFOVCircle
	local RandomHeadPercent
	local RandomTorsoPercent
	local OtherProjectiles
	local Blacklist
	local AutoCharge
	local skidChargePercent
	local updateRandomizeVisibility
	local PingComp
	local PredictionScale
	-- When on, the tuning sliders are ignored and fixed values are used, so every user's
	-- aim behaves the same no matter what is saved in their own config.
	local BuiltIn
	local function builtIn()
		return BuiltIn and BuiltIn.Enabled
	end
	-- When false the aim uses the speed of the shot the game sent (your real draw).
	-- When true it assumes a fully charged arrow, which the server only gives if the draw time is sent too.
	local AUTOCHARGE_CHANGES_SPEED = false
	-- SilentAim uses the aerov4 aim library when it loaded. It tracks target movement and lag.
	local usingAimlib = vape.Libraries.aimlib ~= nil
	local prediction = vape.Libraries.aimlib or prediction
	local projectileRemoteName = 'ProjectileFire'
	local owlRemoteName

	local rayCheck = RaycastParams.new()
	rayCheck.FilterType = Enum.RaycastFilterType.Include
	rayCheck.FilterDescendantsInstances = {workspace:FindFirstChild('Map')}

	local namecall
	local namecallHooked = false
	local lockedRandomPart
	local _saVelHistory = {}
	local _saVelStamp = {}
	-- Per-frame measured speed of each nearby player (replicated velocity is unreliable)
	local trackedVel = setmetatable({}, {__mode = 'k'})
	local trackedPos = setmetatable({}, {__mode = 'k'})
	local fovConn

	local function getMousePosition()
		if inputService.TouchEnabled then
			return gameCamera.ViewportSize / 2
		end
		return inputService:GetMouseLocation()
	end

	local function getClosestPart(char, mousePos)
		local magnitude, part = 9e9, nil
		for _, v in char:GetChildren() do
			if v:IsA('BasePart') then
				local position, vis = gameCamera:WorldToViewportPoint(v.Position)
				if vis then
					local mag = (mousePos - Vector2.new(position.X, position.Y)).Magnitude
					if mag < magnitude then
						magnitude = mag
						part = v
					end
				end
			end
		end
		return part
	end

	local function pickRandomPart(char)
		local roll = math.random(1, 100)
		local head = char:FindFirstChild('Head')
		local torso = char:FindFirstChild('HumanoidRootPart') or char.PrimaryPart
		if head and roll <= RandomHeadPercent.Value then
			return head
		elseif torso and roll <= (RandomHeadPercent.Value + RandomTorsoPercent.Value) then
			return torso
		end
		return torso or head
	end

	local shotTool, shotProj
	local function getTargetPart(plr)
		local val = TargetPart.Value
		if val == 'Dynamic' then
			local tool = (typeof(shotTool) == 'Instance' and shotTool) or (store.hand and store.hand.tool)
			local itemType = tostring(tool and tool.Name or ''):lower()
			if (itemType:find('headhunter') or tostring(shotProj or ''):find('headhunter')) and plr.Character and plr.Character:FindFirstChild('Head') then
				return plr.Character.Head
			end
			return plr.RootPart
		elseif val == 'Head' then
			return (plr.Character and plr.Character:FindFirstChild('Head')) or plr.RootPart
		elseif val == 'Closest' then
			return (plr.Character and getClosestPart(plr.Character, getMousePosition())) or plr.RootPart
		elseif val == 'Randomize' then
			if lockedRandomPart and lockedRandomPart.Parent ~= plr.Character then
				lockedRandomPart = nil
			end
			if plr.Character and (not lockedRandomPart or not lockedRandomPart.Parent) then
				lockedRandomPart = pickRandomPart(plr.Character)
			end
			return lockedRandomPart or plr.RootPart
		end
		return plr.RootPart
	end

	local function isBlacklisted(projType)
		local key = (projType == 'glue_trap' or projType == 'glue_projectile') and 'gloop' or projType
		if Blacklist and table.find(Blacklist.ListEnabled or Blacklist.Value or {}, key) then
			return true
		end
		return false
	end

	local fovDrawing
	local function isHoldingProjectile()
		local tool = store.hand and store.hand.tool
		local itemType = tool and tool.Name or ''
		local itemMeta = bedwars.ItemMeta and bedwars.ItemMeta[itemType]
		if not (itemMeta and itemMeta.projectileSource) then return false end
		local src = itemMeta.projectileSource
		local isArrow = src.ammoItemTypes and table.find(src.ammoItemTypes, 'arrow')
		local isHeadhunter = itemType:find('headhunter')
		if isArrow or isHeadhunter then return true end
		if OtherProjectiles and OtherProjectiles.Enabled then
			local projectileType = src.projectileType and (type(src.projectileType) == 'function' and src.projectileType('arrow') or src.projectileType) or ''
			for _, black in ipairs(Blacklist and Blacklist.ListEnabled or {}) do
				if tostring(projectileType):find(black) then return false end
			end
			return true
		end
		return false
	end
	local function runFOVCircle(state)
		if fovConn then fovConn:Disconnect() fovConn = nil end
		if fovDrawing then fovDrawing:Destroy() fovDrawing = nil end
		if not state then return end
		fovDrawing = Instance.new('Frame')
		fovDrawing.Name = 'SAFOVCircle'
		fovDrawing.BackgroundTransparency = 1
		fovDrawing.AnchorPoint = Vector2.new(0.5, 0.5)
		fovDrawing.Visible = false
		local stroke = Instance.new('UIStroke')
		stroke.Thickness = 1
		stroke.Color = Color3.fromRGB(255, 255, 255)
		stroke.Parent = fovDrawing
		local corner = Instance.new('UICorner')
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = fovDrawing
		fovDrawing.Parent = vape.gui
		fovConn = runService.RenderStepped:Connect(function()
			-- Measure every nearby player's real speed each frame, so the aim has an accurate
			-- recent speed whenever you fire, no matter how spaced out your shots are.
			local nowT = tick()
			for _, ent in entitylib.List do
				if ent.Character and ent.RootPart then
					local prev = trackedPos[ent.Character]
					local pos = ent.RootPart.Position
					local dt = prev and (nowT - prev.t) or 0
					if prev and dt > 0 and dt < 0.3 then
						local inst = (pos - prev.pos) / dt
						local cur = trackedVel[ent.Character]
						trackedVel[ent.Character] = cur and cur:Lerp(inst, 0.35) or inst
					end
					trackedPos[ent.Character] = {pos = pos, t = nowT}
				end
			end
			if not fovDrawing or not FOV or not FOV.Value then return end
			local shouldShow = SilentAim and SilentAim.Enabled and SAFOVCircle and SAFOVCircle.Enabled and isHoldingProjectile()
			fovDrawing.Visible = shouldShow
			if shouldShow then
				local mousePos
				if inputService.TouchEnabled then
					mousePos = gameCamera.ViewportSize / 2
				else
					local mp = inputService:GetMouseLocation()
					mousePos = Vector2.new(mp.X, mp.Y)
				end
				fovDrawing.Position = UDim2.fromOffset(mousePos.X, mousePos.Y)
				fovDrawing.Size = UDim2.fromOffset(FOV.Value * 2, FOV.Value * 2)
			end
		end)
	end

	-- Up to 3 targets inside the FOV, best first (same filters and order as EntityMouse).
	local function getSilentCandidates()
		local list = {}
		if not entitylib.isAlive then return list end
		local mouse = getMousePosition()
		local fov = FOV.Value
		local players = Targets.Players.Enabled
		local npcs = (Targets.NPCs and Targets.NPCs.Enabled) or false
		for _, v in entitylib.List do
			if not players and v.Player then continue end
			if not npcs and v.NPC then continue end
			if not v.Targetable or not v.RootPart then continue end
			local position, vis = gameCamera:WorldToViewportPoint(v.RootPart.Position)
			if not vis then continue end
			local mag = (mouse - Vector2.new(position.X, position.Y)).Magnitude
			if mag > fov then continue end
			if entitylib.isVulnerable(v) then
				table.insert(list, {Entity = v, Magnitude = v.Target and -1 or mag})
			end
		end
		if #list > 1 then
			local sorter = aimSortMethod(SortMethod.Value or 'Cursor')
			local ok = sorter and pcall(table.sort, list, sorter)
			if not ok then
				table.sort(list, function(a, b)
					return a.Magnitude < b.Magnitude
				end)
			end
		end
		local out = {}
		for i = 1, math.min(3, #list) do
			out[i] = list[i].Entity
		end
		return out
	end

	local function solveSilent(args)
		local origin, velocity, projType = args[4], args[6], args[3]
		shotTool, shotProj = args[1], projType
		if typeof(origin) ~= 'Vector3' then
			origin = args[5]
		end
		if typeof(origin) ~= 'Vector3' or typeof(velocity) ~= 'Vector3' or type(projType) ~= 'string' then
			return
		end

		if (not OtherProjectiles.Enabled) and not projType:find('arrow') then
			return
		end
		if isBlacklisted(projType) then return end

		local meta = bedwars.ProjectileMeta[projType]
		if not meta then return end

		local projSpeed = velocity.Magnitude
		if projSpeed <= 0 then return end

		if AUTOCHARGE_CHANGES_SPEED and AutoCharge and AutoCharge.Enabled then
			local sourceTool = args[1]
			local itemMeta = sourceTool and bedwars.ItemMeta[sourceTool.Name]
			local sourceMeta = itemMeta and itemMeta.projectileSource
			local overrides

			if meta.getProjectileOverridesFunction then
				pcall(function()
					overrides = meta.getProjectileOverridesFunction(lplr)
				end)
			end

			overrides = type(overrides) == 'table' and overrides or {}

			local baseSpeed = tonumber(overrides.launchVelocityOverride) or tonumber(meta.launchVelocity) or projSpeed
			local minScalar = tonumber(sourceMeta and sourceMeta.minStrengthScalar) or 1
			local chargeRatio = math.clamp(skidChargePercent.Value / 100, 0, 1)

			projSpeed = baseSpeed * (minScalar + (1 - minScalar) * chargeRatio)
		end

		local gravity = tonumber(meta.gravitationalAcceleration)
		if gravity == nil then gravity = 196.2 end
		if gravity < 1 then gravity = 0 end

		-- Try the best few targets in order. If the best one can't be hit (out of range or no
		-- clear path), aim at the next one instead of letting the shot fly out unaimed.
		local function solveFor(plr)

			local targetBodyPart = getTargetPart(plr)
			if not targetBodyPart then return end

			local dist = (targetBodyPart.Position - origin).Magnitude
			if dist > (builtIn() and 500 or Range.Value) then return end

			local playerGravity = workspace.Gravity
			local balloons = plr.Character and plr.Character:GetAttribute('InflatedBalloons')
			if balloons and balloons > 0 then
				playerGravity = balloonGravity(balloons, plr.Character)
			end
			if plr.Character and plr.Character.PrimaryPart and plr.Character.PrimaryPart:FindFirstChild('rbxassetid://8200754399') then
				playerGravity = 6
			end

			local pearl = projType == 'telepearl'
			local _velKey = tostring(plr)
			-- Use the per-frame measured speed tracked in the render loop. Measuring only at shot
			-- time was wrong when shots were spaced out, which is why it hit well in a spray but
			-- missed on single shots. Fall back to the replicated velocity if we have none yet.
			local rawVel
			if pearl then
				rawVel = Vector3.zero
			else
				rawVel = (plr.Character and trackedVel[plr.Character]) or plr.RootPart.AssemblyLinearVelocity or Vector3.zero
			end
			-- Keep the last few velocity samples and average them. One raw frame spikes hard when
			-- the target changes direction, which threw the lead off and made arrows miss wide.
			local _now = tick()
			local hist = _saVelHistory[_velKey]
			if type(hist) ~= 'table' then
				hist = {}
				_saVelHistory[_velKey] = hist
			end
			table.insert(hist, {t = _now, v = rawVel})
			while hist[1] and _now - hist[1].t > 0.22 do
				table.remove(hist, 1)
			end
			local _sum = Vector3.zero
			for _, sample in hist do
				_sum += sample.v
			end
			local smoothVel = #hist > 0 and (_sum / #hist) or rawVel

			local aimTarget = targetBodyPart.Position
			if tostring(projType):find('fireball') then
				aimTarget = splashAimPoint(plr.RootPart, plr.HipHeight) or aimTarget
			end
			local _map = workspace:FindFirstChild('Map')
			if _map then rayCheck.FilterDescendantsInstances = {_map} end
			-- The server's projectile lifetime decides whether a long shot can still land. The
			-- shorter client-side prediction lifetime (and a flat 120-stud cap) rejected far shots.
			local lifetime = tonumber(meta.lifetimeSec) or tonumber(meta.predictionLifetimeSec) or 5
			-- args[4] is already the spawn position the server simulates from (the bow offset is
			-- applied before the remote is called), so aim straight from it.
			local spawnPos = origin
			local airFlag = (plr.Humanoid and plr.Humanoid.FloorMaterial == Enum.Material.Air) or math.abs(rawVel.Y) > 0.01
			local velUsed = smoothVel * ((builtIn() and 100 or PredictionScale.Value) / 100)
			-- On the ground the target is not really gaining or losing height, so drop the vertical
			-- lead. The small up-and-down noise in their velocity was nudging the aim off. Keep the
			-- full lead while they are in the air, where they really do move up and down.
			if not airFlag then
				velUsed = Vector3.new(velUsed.X, 0, velUsed.Z)
			end
			-- What we see of the target is already behind where the server has it, and the shot
			-- also takes time to reach the server. Lead the target sideways by that amount.
			local pingLead = 0
			local pingOk, ping = pcall(function()
				return lplr:GetNetworkPing()
			end)
			if pingOk and type(ping) == 'number' then
				if usingAimlib then
					-- aimlib already leads by our ping inside its solver; 100% = just that, the slider only adds or removes on top
					pingLead = math.clamp(ping * (((builtIn() and 100 or PingComp.Value) - 100) / 100), -0.15, 0.35)
				else
					pingLead = math.clamp(ping * ((builtIn() and 100 or PingComp.Value) / 100), 0, 0.35)
				end
			end
			local leadOffset = Vector3.new(velUsed.X, 0, velUsed.Z) * pingLead
			local function aimAt(point, arc)
				local c1, i1, f1 = prediction.SolveTrajectory(spawnPos, projSpeed, gravity, point + leadOffset, velUsed, playerGravity, plr.HipHeight, plr.Jumping and 42.6 or nil, rayCheck, airFlag, plr.RootPart.Position + leadOffset, plr.RootPart, nil, true, arc)
				if not c1 then return nil end
				return c1, f1, spawnPos, i1
			end
			local headOnly = tostring(projType):lower():find('headhunter', 1, true) ~= nil
				or (typeof(args[1]) == 'Instance' and args[1].Name:lower():find('headhunter', 1, true) ~= nil)
				-- Head target mode should actually only aim at the head, not fall back to the body
				or TargetPart.Value == 'Head'
			local body = plr.Character
			local preferred = targetBodyPart
			if not preferred:IsA('BasePart') or not shotBodyParts[preferred.Name] then
				preferred = body and (body:FindFirstChild('UpperTorso') or body:FindFirstChild('Torso') or body:FindFirstChild('Head'))
			end
			local names = headOnly and {'Head'} or {
				'Head', 'UpperTorso', 'Torso',
				'LeftUpperArm', 'RightUpperArm',
				'LeftLowerArm', 'RightLowerArm',
				'LeftHand', 'RightHand',
				'Left Arm', 'Right Arm'
			}
			local parts, seen = {}, {}
			local function addPart(part)
				if part and not seen[part] and partTakesProjectiles(part) then
					seen[part] = true
					table.insert(parts, part)
				end
			end
			if headOnly then
				addPart(body and body:FindFirstChild('Head'))
			else
				if preferred and table.find(names, preferred.Name) then
					addPart(preferred)
				end
				for _, name in names do
					addPart(body and body:FindFirstChild(name))
				end
			end
			local calc, flightTime, impact
			local checks, solves = 0, 0
			local fallbackCalc, fallbackTime, fallbackImpact
			local function tryPoint(point)
				-- Arc 1 is the flat shot, tried first. Arc 2 is the high lob, needed for long range
				-- where a slow arrow can't reach flat (and for coming down over a block edge).
				for arc = 1, 2 do
					if checks >= 220 or solves >= 44 then return false end
					checks += 1
					solves += 1
					local c, f, shotStart, i = aimAt(point, arc)
					if c and f and f > 0 and f <= lifetime then
						local delta = c - spawnPos
						if delta.Magnitude > 0.01 then
							if prediction.IsTrajectoryClear(shotStart, delta.Unit * projSpeed, gravity, f, rayCheck) then
								calc, flightTime, impact = c, f, i
								return true
							end
							if not fallbackCalc then
								fallbackCalc, fallbackTime, fallbackImpact = c, f, i
							end
						end
					end
				end
				return false
			end
			for _, part in parts do
				if tryPoint(part.Position) then break end
			end
			if not calc then
				local passes = {
					{{0, 0}, {-0.46, 0}, {0.46, 0}, {0, -0.46}, {0, 0.46}},
					{{-0.46, -0.46}, {-0.46, 0.46}, {0.46, -0.46}, {0.46, 0.46}},
					{{-0.23, 0}, {0.23, 0}, {0, -0.23}, {0, 0.23},
					 {-0.23, -0.46}, {0.23, -0.46}, {-0.23, 0.46}, {0.23, 0.46},
					 {-0.46, -0.23}, {-0.46, 0.23}, {0.46, -0.23}, {0.46, 0.23}}
				}
				for _, offsets in passes do
					if calc or checks >= 220 or solves >= 44 then break end
					for _, part in parts do
						if calc or checks >= 220 or solves >= 44 then break end
						local direction = part.CFrame:PointToObjectSpace(spawnPos)
						local faceX = math.abs(direction.X / math.max(part.Size.X, 0.01))
							> math.abs(direction.Z / math.max(part.Size.Z, 0.01))
						local face = (faceX and direction.X or direction.Z) >= 0 and 0.48 or -0.48
						for _, offset in offsets do
							local localPoint = faceX
								and Vector3.new(part.Size.X * face, part.Size.Y * offset[2], part.Size.Z * offset[1])
								or Vector3.new(part.Size.X * offset[1], part.Size.Y * offset[2], part.Size.Z * face)
							if tryPoint(part.CFrame:PointToWorldSpace(localPoint)) then break end
							if checks >= 220 or solves >= 44 then break end
						end
					end
				end
			end
			-- No fully clear arc: still aim at the target rather than leave the shot unaimed.
			if not calc and fallbackCalc then
				calc, flightTime, impact = fallbackCalc, fallbackTime, fallbackImpact
			end
			if not calc or not flightTime then return end

			if targetinfo and targetinfo.Targets then
				targetinfo.Targets[plr] = tick() + 1
			end

			-- Tell aimlib we shot at them, so it can measure our real delay and spread from the result
			if usingAimlib then
				pcall(prediction.trackShot, plr.RootPart)
				pcall(function()
					local push = meta.knockback
					local dir = bedwars.KnockbackUtil.getDirection(plr.RootPart.Position, origin)
					if dir.Magnitude > 0 and not (push and push.disabled) then
						prediction.expectkb(plr.RootPart, workspace:GetServerTimeNow() + flightTime, bedwars.KnockbackUtil.calculateKnockbackVelocity(dir, 1, push), push)
					end
				end)
			end

			return (calc - spawnPos).Unit * projSpeed
		end
		for _, plr in getSilentCandidates() do
			local result = solveFor(plr)
			if result then return result end
		end
	end

	SilentAim = vape.Categories.Combat:CreateModule({
		Name = 'SilentAim',
		Function = function(callback)
			if callback then
				if SAFOVCircle and SAFOVCircle.Enabled then
					runFOVCircle(true)
				end
				SilentAim:Clean(watchTargets())
				-- Feed aimlib our hits and every knockback, so its prediction learns like catsix's does
				if usingAimlib then
					SilentAim:Clean(vapeEvents.EntityDamageEvent.Event:Connect(function(damageTable)
						local character = damageTable.entityInstance
						if typeof(character) ~= 'Instance' then
							return
						end
						local root = character:IsA('Model') and character.PrimaryPart or character:IsA('BasePart') and character or nil
						if not root then
							return
						end
						local push = damageTable.knockbackMultiplier
						if not (push and push.disabled) then
							pcall(function()
								local impulse
								if damageTable.fromPosition then
									local dir = bedwars.KnockbackUtil.getDirection(root.Position, damageTable.fromPosition)
									if dir.Magnitude > 0 then
										impulse = bedwars.KnockbackUtil.calculateKnockbackVelocity(dir, 1, push)
									end
								end
								prediction.markKnockback(character, push, impulse)
							end)
						end
						local from = damageTable.fromEntity
						if from == lplr.Character or from == lplr then
							pcall(prediction.reportHit, root)
						end
					end))
				end
				if not namecallHooked then
					if not (hookmetamethod and newcclosure and getnamecallmethod) then
						notif('SilentAim', 'Your executor does not support native namecall hooks.', 5, 'warning')
						SilentAim:Toggle()
						return
					end
					local fireOk, fireRemote = pcall(function()
						return bedwars.Client:Get(remotes.FireProjectile).instance
					end)
					if fireOk and fireRemote then
						projectileRemoteName = fireRemote.Name
					end
					-- The owl shoots through its own remote, so grab its name to catch it in the hook too
					local owlOk, owlRemote = pcall(function()
						return bedwars.Client:Get('OwlFireProjectile').instance
					end)
					if owlOk and owlRemote then
						owlRemoteName = owlRemote.Name
					end
					namecallHooked = true
					namecall = hookmetamethod(game, '__namecall', newcclosure(function(...)
						local method = getnamecallmethod()
						if not SilentAim.Enabled or (checkcaller and checkcaller()) or (method ~= 'InvokeServer' and method ~= 'FireServer') then
							return namecall(...)
						end
						local remote = ...
						if method == 'InvokeServer' and typeof(remote) == 'Instance' and remote.Name == projectileRemoteName then
							local args = table.pack(select(2, ...))
							local ok, newVelocity = pcall(solveSilent, args)
							if ok and typeof(newVelocity) == 'Vector3' then
								args[6] = newVelocity
								-- Draw time stays as the game sent it. The aerov4 SilentAim never changed it either.
							end
							local self = ...
							return self.InvokeServer(self, table.unpack(args, 1, args.n))
						end
						-- Owl: fired through its own remote with a table {fromPosition, direction, initialVelocity}.
						-- Re-aim it with the same solver, using the owl's bullet origin as the start point.
						if owlRemoteName and method == 'FireServer' and typeof(remote) == 'Instance' and remote.Name == owlRemoteName then
							local data = select(2, ...)
							if type(data) == 'table' and typeof(data.fromPosition) == 'Vector3' and typeof(data.initialVelocity) == 'Vector3' then
								local fake = {}
								fake[3] = 'owl_projectile'
								fake[4] = data.fromPosition
								fake[6] = data.initialVelocity
								local ok, newVelocity = pcall(solveSilent, fake)
								if ok and typeof(newVelocity) == 'Vector3' then
									data.direction = newVelocity
									data.initialVelocity = newVelocity
								end
							end
							return namecall(...)
						end
						return namecall(...)
					end))
				end
			else
				lockedRandomPart = nil
				table.clear(_saVelHistory)
				table.clear(_saVelStamp)
				runFOVCircle(false)
			end
		end,
		Tooltip = 'hooks the projectile remote n sends diff args so it hits em where u aim on ur screen'
	})
	-- AutoShoot asks this for the direction of its shots while SilentAim is on.
	SilentAim.SolveShot = solveSilent

	Targets = SilentAim:CreateTargets({
		Players = true,
		NPCs = true,
		Walls = true
	})

	TargetPart = SilentAim:CreateDropdown({
		Name = 'Part',
		List = {'Dynamic', 'RootPart', 'Head', 'Closest', 'Randomize'},
		Default = 'Dynamic',
		Function = function()
			lockedRandomPart = nil
			if updateRandomizeVisibility and RandomHeadPercent and RandomTorsoPercent then
				updateRandomizeVisibility()
			end
		end
	})

	SortMethod = SilentAim:CreateDropdown({
		Name = 'Sort Method',
		List = getSortList({'Distance', 'Damage', 'Cursor'}),
		Default = 'Cursor',
	})
	-- This GUI's Dropdown ignores Default, so select the intended default.
	SortMethod:SetValue('Cursor')

	Range = SilentAim:CreateSlider({
		Name = 'Range',
		Min = 10,
		Max = 500,
		Default = 300,
	})

	FOV = SilentAim:CreateSlider({
		Name = 'FOV',
		Min = 1,
		Max = 1000,
		Default = 300,
	})

	PredictionScale = SilentAim:CreateSlider({
		Name = 'Prediction',
		Min = 0,
		Max = 200,
		Default = 100,
		Suffix = '%',
		Tooltip = 'How much of the target\'s movement to lead.\nLower it if you over-lead far targets that change direction.'
	})

	PingComp = SilentAim:CreateSlider({
		Name = 'Ping compensation',
		Min = 0,
		Max = 300,
		Default = 100,
		Suffix = '%',
		Tooltip = 'Ping lead. 100% = the aim library\'s own ping lead.\nRaise it if shots land behind them, lower it if they land in front.'
	})

	BuiltIn = SilentAim:CreateToggle({
		Name = 'Built-in settings',
		Default = true,
		Tooltip = 'Uses tuned prediction, ping comp and max range so it aims the same for everyone.\nTurn off to use the Prediction, Ping and Range sliders instead.'
	})

	SAFOVCircle = SilentAim:CreateToggle({
		Name = 'FOV Circle',
		Function = function(call)
			if SilentAim.Enabled then
				runFOVCircle(call)
			end
		end
	})

	RandomHeadPercent = SilentAim:CreateSlider({
		Name = 'Head Chance',
		Min = 0,
		Max = 100,
		Default = 50,
		Darker = true,
		Visible = false
	})

	RandomTorsoPercent = SilentAim:CreateSlider({
		Name = 'Torso Chance',
		Min = 0,
		Max = 100,
		Default = 50,
		Darker = true,
		Visible = false,
		Function = function(val)
			if RandomHeadPercent and (RandomHeadPercent.Value + val) > 100 then
				notif('SilentAim', 'head or torso chance is more than 100% so root part will never be picked..', 3)
			end
		end
	})

	function updateRandomizeVisibility()
		local vis = (TargetPart.Value == 'Randomize')
		RandomHeadPercent.Object.Visible = vis
		RandomTorsoPercent.Object.Visible = vis
	end
	if TargetPart.AddHook then
		TargetPart:AddHook(updateRandomizeVisibility)
	end
	updateRandomizeVisibility()

	OtherProjectiles = SilentAim:CreateToggle({
		Name = 'Other Projectiles',
		Default = true,
		Function = function(call)
			if Blacklist then Blacklist.Object.Visible = call end
		end
	})
	Blacklist = SilentAim:CreateTextList({
		Name = 'Blacklist',
		Darker = true,
		Default = {'telepearl'},
		Visible = OtherProjectiles.Enabled
	})
	AutoCharge = SilentAim:CreateToggle({
		Name = 'AutoCharge',
		Default = true,
		Function = function(v)
			if skidChargePercent and skidChargePercent.Object then skidChargePercent.Object.Visible = v end
		end
	})
	skidChargePercent = SilentAim:CreateSlider({
		Name = 'Charge Percent',
		Min = 1,
		Max = 100,
		Default = 100,
	})
end)
run(function()
	local Mode
	local Expand
	local objects, set = {}
	
	local function createHitbox(ent)
		if ent.Targetable and ent.Player then
			local hitbox = Instance.new('Part')
			hitbox.Size = Vector3.new(3, 6, 3) + Vector3.one * (Expand.Value / 5)
			hitbox.Position = ent.RootPart.Position
			hitbox.CanCollide = false
			hitbox.Massless = true
			hitbox.Transparency = 1
			hitbox.Parent = ent.Character
			local weld = Instance.new('Motor6D')
			weld.Part0 = hitbox
			weld.Part1 = ent.RootPart
			weld.Parent = hitbox
			objects[ent] = hitbox
		end
	end
	
	HitBoxes = vape.Categories.Blatant:CreateModule({
		Name = 'HitBoxes',
		Function = function(callback)
			if callback then
				if Mode.Value == 'Sword' then
					debug.setconstant(bedwars.SwordController.swingSwordInRegion, 6, (Expand.Value / 3))
					set = true
				else
					HitBoxes:Clean(entitylib.Events.EntityAdded:Connect(createHitbox))
					HitBoxes:Clean(entitylib.Events.EntityRemoved:Connect(function(ent)
						if objects[ent] then
							objects[ent]:Destroy()
							objects[ent] = nil
						end
					end))
					for _, ent in entitylib.List do
						createHitbox(ent)
					end
				end
			else
				if set then
					debug.setconstant(bedwars.SwordController.swingSwordInRegion, 6, 3.8)
					set = nil
				end
				for _, part in objects do
					part:Destroy()
				end
				table.clear(objects)
			end
		end,
		Tooltip = 'Expands attack hitbox'
	})
	Mode = HitBoxes:CreateDropdown({
		Name = 'Mode',
		List = {'Sword', 'Player'},
		Function = function()
			if HitBoxes.Enabled then
				HitBoxes:Toggle()
				HitBoxes:Toggle()
			end
		end,
		Tooltip = 'Sword - Increases the range around you to hit entities\nPlayer - Increases the players hitbox'
	})
	Expand = HitBoxes:CreateSlider({
		Name = 'Expand amount',
		Min = 0,
		Max = 14.4,
		Default = 14.4,
		Decimal = 10,
		Function = function(val)
			if HitBoxes.Enabled then
				if Mode.Value == 'Sword' then
					debug.setconstant(bedwars.SwordController.swingSwordInRegion, 6, (val / 3))
				else
					for _, part in objects do
						part.Size = Vector3.new(3, 6, 3) + Vector3.one * (val / 5)
					end
				end
			end
		end,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
end)
	
run(function()
	vape.Categories.Blatant:CreateModule({
		Name = 'KeepSprint',
		Function = function(callback)
			debug.setconstant(bedwars.SprintController.startSprinting, 5, callback and 'blockSprinting' or 'blockSprint')
			bedwars.SprintController:stopSprinting()
		end,
		Tooltip = 'Lets you sprint with a speed potion.'
	})
end)
	
local Attacking
run(function()
	local Killaura
	local Targets
	local Sort
	local SwingRange
	local AttackRange
	local ChargeTime
	local UpdateRate
	local AngleSlider
	local MaxTargets
	local Mouse
	local Swing
	local GUI
	local BoxSwingColor
	local BoxAttackColor
	local ParticleTexture
	local ParticleColor1
	local ParticleColor2
	local ParticleSize
	local Face
	local Animation
	local AnimationMode
	local AnimationSpeed
	local AnimationTween
	local Limit
	local LegitAura
	local Particles, Boxes = {}, {}
	local anims, AnimDelay, AnimTween, armC0 = vape.Libraries.auraanims, tick()
	local AttackRemote = {FireServer = function() end}
	local killauraHitfixApplied = false
	task.spawn(function()
		AttackRemote = bedwars.Client:Get(remotes.AttackEntity).instance
	end)

	local function getAttackData()
		if Mouse.Enabled then
			if not inputService:IsMouseButtonPressed(0) then return false end
		end

		if GUI.Enabled then
			if bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then return false end
		end

		local sword = Limit.Enabled and store.hand or store.tools.sword
		if not sword or not sword.tool then return false end

		local meta = bedwars.ItemMeta[sword.tool.Name]
		if Limit.Enabled then
			if store.hand.toolType ~= 'sword' or bedwars.DaoController.chargingMaid then return false end
		end

		if LegitAura.Enabled then
			if (tick() - bedwars.SwordController.lastSwing) > 0.2 then return false end
		end

		return sword, meta
	end

	Killaura = vape.Categories.Blatant:CreateModule({
		Name = 'Killaura',
		Function = function(callback)
			if callback then
				pcall(function()
					debug.setconstant(bedwars.SwordController.attackEntity, 58, 'damage')
					killauraHitfixApplied = true
				end)
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = Limit.Enabled
					end)
				end

				if Animation.Enabled and not (identifyexecutor and table.find({'Argon', 'Delta'}, ({identifyexecutor()})[1])) then
					local fake = {
						Controllers = {
							ViewmodelController = {
								isVisible = function()
									return not Attacking
								end,
								playAnimation = function(...)
									if not Attacking then
										bedwars.ViewmodelController:playAnimation(select(2, ...))
									end
								end
							}
						}
					}
					debug.setupvalue(oldSwing or bedwars.SwordController.playSwordEffect, 6, fake)
					debug.setupvalue(bedwars.ScytheController.playLocalAnimation, 3, fake)

					task.spawn(function()
						local started = false
						repeat
							if Attacking then
								if not armC0 then
									armC0 = gameCamera.Viewmodel.RightHand.RightWrist.C0
								end
								local first = not started
								started = true

								if AnimationMode.Value == 'Random' then
									anims.Random = {{CFrame = CFrame.Angles(math.rad(math.random(1, 360)), math.rad(math.random(1, 360)), math.rad(math.random(1, 360))), Time = 0.12}}
								end

								for _, v in anims[AnimationMode.Value] do
									AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(first and (AnimationTween.Enabled and 0.001 or 0.1) or v.Time / AnimationSpeed.Value, Enum.EasingStyle.Linear), {
										C0 = armC0 * v.CFrame
									})
									AnimTween:Play()
									AnimTween.Completed:Wait()
									first = false
									if (not Killaura.Enabled) or (not Attacking) then break end
								end
							elseif started then
								started = false
								AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
									C0 = armC0
								})
								AnimTween:Play()
							end

							if not started then
								task.wait(1 / UpdateRate.Value)
							end
						until (not Killaura.Enabled) or (not Animation.Enabled)
					end)
				end

				repeat
					local attacked, sword, meta = {}, getAttackData()
					Attacking = false
					store.KillauraTarget = nil
					if sword then
						local plrs = entitylib.AllPosition({
							Range = SwingRange.Value,
							Wallcheck = Targets.Walls.Enabled or nil,
							Part = 'RootPart',
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Limit = MaxTargets.Value,
							Sort = sortmethods[Sort.Value]
						})

						if #plrs > 0 then
							switchItem(sword.tool, 0)
							local selfpos = entitylib.character.RootPart.Position
							local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)

							for _, v in plrs do
								local delta = (v.RootPart.Position - selfpos)
								local angle = math.acos(localfacing:Dot((delta * Vector3.new(1, 0, 1)).Unit))
								if angle > (math.rad(AngleSlider.Value) / 2) then continue end

								table.insert(attacked, {
									Entity = v,
									Check = delta.Magnitude > AttackRange.Value and BoxSwingColor or BoxAttackColor
								})
								targetinfo.Targets[v] = tick() + 1

								if not Attacking then
									Attacking = true
									store.KillauraTarget = v
									if not Swing.Enabled and AnimDelay < tick() and not LegitAura.Enabled then
										AnimDelay = tick() + (meta.sword.respectAttackSpeedForEffects and meta.sword.attackSpeed or 0.11)
										bedwars.SwordController:playSwordEffect(meta, false)
										if meta.displayName:find(' Scythe') then
											bedwars.ScytheController:playLocalAnimation()
										end

										if vape.ThreadFix then
											setthreadidentity(8)
										end
									end
								end

								if delta.Magnitude > AttackRange.Value then continue end

								local actualRoot = v.Character.PrimaryPart
								if actualRoot then
									local dir = CFrame.lookAt(selfpos, actualRoot.Position).LookVector
									local pos = selfpos + dir * math.max(delta.Magnitude - 14.399, 0)
									bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
									store.attackReach = (delta.Magnitude * 100) // 1 / 100
									store.attackReachUpdate = tick() + 1

									AttackRemote:FireServer({
										weapon = sword.tool,
										chargedAttack = {chargeRatio = 0},
										entityInstance = v.Character,
										validate = {
											raycast = {
												cameraPosition = {value = pos},
												cursorDirection = {value = dir}
											},
											targetPosition = {value = actualRoot.Position},
											selfPosition = {value = pos}
										}
									})
									if vape.Libraries.diagnostics then vape.Libraries.diagnostics.count('SwordHit') end
								end
							end
						end
					end

					for i, v in Boxes do
						v.Adornee = attacked[i] and attacked[i].Entity.RootPart or nil
						if v.Adornee then
							v.Color3 = Color3.fromHSV(attacked[i].Check.Hue, attacked[i].Check.Sat, attacked[i].Check.Value)
							v.Transparency = 1 - attacked[i].Check.Opacity
						end
					end

					for i, v in Particles do
						v.Position = attacked[i] and attacked[i].Entity.RootPart.Position or Vector3.new(9e9, 9e9, 9e9)
						v.Parent = attacked[i] and gameCamera or nil
					end

					if Face.Enabled and attacked[1] then
						local vec = attacked[1].Entity.RootPart.Position * Vector3.new(1, 0, 1)
						entitylib.character.RootPart.CFrame = CFrame.lookAt(entitylib.character.RootPart.Position, Vector3.new(vec.X, entitylib.character.RootPart.Position.Y + 0.001, vec.Z))
					end

					task.wait(#attacked > 0 and #attacked * 0.02 or 1 / UpdateRate.Value)
				until not Killaura.Enabled
			else
				if killauraHitfixApplied then
					pcall(function()
						debug.setconstant(bedwars.SwordController.attackEntity, 58, 'multiHitCheckDurationSec')
					end)
					killauraHitfixApplied = false
				end
				store.KillauraTarget = nil
				for _, v in Boxes do
					v.Adornee = nil
				end
				for _, v in Particles do
					v.Parent = nil
				end
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = true
					end)
				end
				debug.setupvalue(oldSwing or bedwars.SwordController.playSwordEffect, 6, bedwars.Knit)
				debug.setupvalue(bedwars.ScytheController.playLocalAnimation, 3, bedwars.Knit)
				Attacking = false
				if armC0 then
					AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
						C0 = armC0
					})
					AnimTween:Play()
				end
			end
		end,
		Tooltip = 'Attack players around you\nwithout aiming at them.'
	})
	Targets = Killaura:CreateTargets({
		Players = true,
		NPCs = true
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	SwingRange = Killaura:CreateSlider({
		Name = 'Swing range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AttackRange = Killaura:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AngleSlider = Killaura:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 360
	})
	UpdateRate = Killaura:CreateSlider({
		Name = 'Update rate',
		Min = 1,
		Max = 120,
		Default = 60,
		Suffix = 'hz'
	})
	MaxTargets = Killaura:CreateSlider({
		Name = 'Max targets',
		Min = 1,
		Max = 5,
		Default = 5
	})
	Sort = Killaura:CreateDropdown({
		Name = 'Target Mode',
		List = methods
	})
	Mouse = Killaura:CreateToggle({Name = 'Require mouse down'})
	Swing = Killaura:CreateToggle({Name = 'No Swing'})
	GUI = Killaura:CreateToggle({Name = 'GUI check'})
	Killaura:CreateToggle({
		Name = 'Show target',
		Function = function(callback)
			BoxSwingColor.Object.Visible = callback
			BoxAttackColor.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local box = Instance.new('BoxHandleAdornment')
					box.Adornee = nil
					box.AlwaysOnTop = true
					box.Size = Vector3.new(3, 5, 3)
					box.CFrame = CFrame.new(0, -0.5, 0)
					box.ZIndex = 0
					box.Parent = vape.gui
					Boxes[i] = box
				end
			else
				for _, v in Boxes do
					v:Destroy()
				end
				table.clear(Boxes)
			end
		end
	})
	BoxSwingColor = Killaura:CreateColorSlider({
		Name = 'Target Color',
		Darker = true,
		DefaultHue = 0.6,
		DefaultOpacity = 0.5,
		Visible = false
	})
	BoxAttackColor = Killaura:CreateColorSlider({
		Name = 'Attack Color',
		Darker = true,
		DefaultOpacity = 0.5,
		Visible = false
	})
	Killaura:CreateToggle({
		Name = 'Target particles',
		Function = function(callback)
			ParticleTexture.Object.Visible = callback
			ParticleColor1.Object.Visible = callback
			ParticleColor2.Object.Visible = callback
			ParticleSize.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local part = Instance.new('Part')
					part.Size = Vector3.new(2, 4, 2)
					part.Anchored = true
					part.CanCollide = false
					part.Transparency = 1
					part.CanQuery = false
					part.Parent = Killaura.Enabled and gameCamera or nil
					local particles = Instance.new('ParticleEmitter')
					particles.Brightness = 1.5
					particles.Size = NumberSequence.new(ParticleSize.Value)
					particles.Shape = Enum.ParticleEmitterShape.Sphere
					particles.Texture = ParticleTexture.Value
					particles.Transparency = NumberSequence.new(0)
					particles.Lifetime = NumberRange.new(0.4)
					particles.Speed = NumberRange.new(16)
					particles.Rate = 128
					particles.Drag = 16
					particles.ShapePartial = 1
					particles.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
						ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
					})
					particles.Parent = part
					Particles[i] = part
				end
			else
				for _, v in Particles do
					v:Destroy()
				end
				table.clear(Particles)
			end
		end
	})
	ParticleTexture = Killaura:CreateTextBox({
		Name = 'Texture',
		Default = 'rbxassetid://14736249347',
		Function = function()
			for _, v in Particles do
				v.ParticleEmitter.Texture = ParticleTexture.Value
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor1 = Killaura:CreateColorSlider({
		Name = 'Color Begin',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor2 = Killaura:CreateColorSlider({
		Name = 'Color End',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleSize = Killaura:CreateSlider({
		Name = 'Size',
		Min = 0,
		Max = 1,
		Default = 0.2,
		Decimal = 100,
		Function = function(val)
			for _, v in Particles do
				v.ParticleEmitter.Size = NumberSequence.new(val)
			end
		end,
		Darker = true,
		Visible = false
	})
	Face = Killaura:CreateToggle({Name = 'Face target'})
	Animation = Killaura:CreateToggle({
		Name = 'Custom Animation',
		Function = function(callback)
			AnimationMode.Object.Visible = callback
			AnimationTween.Object.Visible = callback
			AnimationSpeed.Object.Visible = callback
			if Killaura.Enabled then
				Killaura:Toggle()
				Killaura:Toggle()
			end
		end
	})
	local animnames = {}
	for i in anims do
		table.insert(animnames, i)
	end
	AnimationMode = Killaura:CreateDropdown({
		Name = 'Animation Mode',
		List = animnames,
		Darker = true,
		Visible = false
	})
	AnimationSpeed = Killaura:CreateSlider({
		Name = 'Animation Speed',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10,
		Darker = true,
		Visible = false
	})
	AnimationTween = Killaura:CreateToggle({
		Name = 'No Tween',
		Darker = true,
		Visible = false
	})
	Limit = Killaura:CreateToggle({
		Name = 'Limit to items',
		Function = function(callback)
			if inputService.TouchEnabled and Killaura.Enabled then
				pcall(function()
					lplr.PlayerGui.MobileUI['2'].Visible = callback
				end)
			end
		end,
		Tooltip = 'Only attacks when the sword is held'
	})
	LegitAura = Killaura:CreateToggle({
		Name = 'Swing only',
		Tooltip = 'Only attacks while swinging manually'
	})
end)

																																				
local Attacking
run(function()
	local Killaura
	local Targets
	local Sort
	local SwingRange
	local AttackRange
	local ChargeTime
	local UpdateRate
	local AngleSlider
	local MaxTargets
	local Mouse
	local Swing
	local GUI
	local BoxSwingColor
	local BoxAttackColor
	local ParticleTexture
	local ParticleColor1
	local ParticleColor2
	local ParticleSize
	local Face
	local Animation
	local AnimationMode
	local AnimationSpeed
	local AnimationTween
	local Limit
	local LegitAura
	local Particles, Boxes = {}, {}
	local anims, AnimDelay, AnimTween, armC0 = vape.Libraries.auraanims, tick()
	local swordEffectFunction, swordEffectController
	local scytheAnimationFunction, scytheAnimationController
	local animationHooksInstalled = false
	local AttackRemote = {FireServer = function() end}
	task.spawn(function()
		AttackRemote = bedwars.Client:Get(remotes.AttackEntity).instance
	end)

	local function getAttackData()
		if Mouse.Enabled then
			if not inputService:IsMouseButtonPressed(0) then return false end
		end

		if GUI.Enabled then
			if bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then return false end
		end

		local sword = Limit.Enabled and store.hand or store.tools.sword
		if not sword or not sword.tool then return false end

		local meta = bedwars.ItemMeta[sword.tool.Name]
		if not meta or not meta.sword then return false end

		if Limit.Enabled then
			if store.hand.toolType ~= 'sword' or bedwars.DaoController.chargingMaid then return false end
		end

		if LegitAura.Enabled then
			if (tick() - bedwars.SwordController.lastSwing) > 0.2 then return false end
		end

		return sword, meta
	end

	Killaura = vape.Categories.Blatant:CreateModule({
		Name = 'KillauraOLD',
		Function = function(callback)
			if callback then
				local nextServerAttack = 0
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = Limit.Enabled
					end)
				end

				if Animation.Enabled and not (identifyexecutor and table.find({'Argon', 'Delta'}, ({identifyexecutor()})[1])) then
					local fake = {
						Controllers = {
							ViewmodelController = {
								isVisible = function()
									return not Attacking
								end,
								playAnimation = function(...)
									if not Attacking then
										bedwars.ViewmodelController:playAnimation(select(2, ...))
									end
								end
							}
						}
					}
					-- Save the live controller upvalues.  Restoring to bedwars.Knit is not
					-- reliable: the game can use a different controller after an update.
					swordEffectFunction = oldSwing or bedwars.SwordController.playSwordEffect
					scytheAnimationFunction = bedwars.ScytheController.playLocalAnimation
					local _, currentSwordEffectController = debug.getupvalue(swordEffectFunction, 6)
					local _, currentScytheAnimationController = debug.getupvalue(scytheAnimationFunction, 3)
					swordEffectController = currentSwordEffectController
					scytheAnimationController = currentScytheAnimationController
					debug.setupvalue(swordEffectFunction, 6, fake)
					debug.setupvalue(scytheAnimationFunction, 3, fake)
					animationHooksInstalled = true

					task.spawn(function()
						local started = false
						repeat
							if Attacking then
								if not armC0 then
									armC0 = gameCamera.Viewmodel.RightHand.RightWrist.C0
								end
								local first = not started
								started = true

								if AnimationMode.Value == 'Random' then
									anims.Random = {{CFrame = CFrame.Angles(math.rad(math.random(1, 360)), math.rad(math.random(1, 360)), math.rad(math.random(1, 360))), Time = 0.12}}
								end

								for _, v in anims[AnimationMode.Value] do
									AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(first and (AnimationTween.Enabled and 0.001 or 0.1) or v.Time / AnimationSpeed.Value, Enum.EasingStyle.Linear), {
										C0 = armC0 * v.CFrame
									})
									AnimTween:Play()
									AnimTween.Completed:Wait()
									first = false
									if (not Killaura.Enabled) or (not Attacking) then break end
								end
							elseif started then
								started = false
								AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
									C0 = armC0
								})
								AnimTween:Play()
							end

							if not started then
								task.wait(1 / UpdateRate.Value)
							end
						until (not Killaura.Enabled) or (not Animation.Enabled)
					end)
				end

				repeat
					local attacked, sword, meta = {}, getAttackData()
					Attacking = false
					store.KillauraTarget = nil
					if sword then
						local plrs = entitylib.AllPosition({
							Range = SwingRange.Value,
							Wallcheck = Targets.Walls.Enabled or nil,
							Part = 'RootPart',
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Limit = MaxTargets.Value,
							Sort = sortmethods[Sort.Value]
						})

						if #plrs > 0 then
							switchItem(sword.tool, 0)
							local selfpos = entitylib.character.RootPart.Position
							local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)

							for _, v in plrs do
								if not Killaura.Enabled then break end
								local delta = (v.RootPart.Position - selfpos)
								local flatDelta = delta * Vector3.new(1, 0, 1)
								if flatDelta.Magnitude <= 0 then continue end
								local angle = math.acos(math.clamp(localfacing:Dot(flatDelta.Unit), -1, 1))
								if angle > (math.rad(AngleSlider.Value) / 2) then continue end

								table.insert(attacked, {
									Entity = v,
									Check = delta.Magnitude > AttackRange.Value and BoxSwingColor or BoxAttackColor
								})
								targetinfo.Targets[v] = tick() + 1

								if not Attacking then
									Attacking = true
									store.KillauraTarget = v
									if not Swing.Enabled and AnimDelay < tick() and not LegitAura.Enabled then
										-- This affects only the local visual effect.  Keep it at the
										-- normal 34-per-10-second cadence so it cannot burst/double.
										local swingDelay = math.max(
											meta.sword.respectAttackSpeedForEffects and meta.sword.attackSpeed or 0,
											10 / 34
										)
										AnimDelay = tick() + swingDelay
										bedwars.SwordController:playSwordEffect(meta, false)
										if meta.displayName:find(' Scythe') then
											bedwars.ScytheController:playLocalAnimation()
										end

										if vape.ThreadFix then
											setthreadidentity(8)
										end
									end
								end

								if delta.Magnitude > AttackRange.Value then continue end

								local actualRoot = v.Character and v.Character.PrimaryPart
								local now = tick()
								local attackCooldown = math.max(tonumber(meta.sword.attackSpeed) or 0, 10 / 34)
								if actualRoot and now >= nextServerAttack then
									nextServerAttack = now + attackCooldown
									local dir = CFrame.lookAt(selfpos, actualRoot.Position).LookVector
									local pos = selfpos + dir * math.max(delta.Magnitude - 14.399, 0)
									bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
									store.attackReach = (delta.Magnitude * 100) // 1 / 100
									store.attackReachUpdate = tick() + 1

									AttackRemote:FireServer({
										weapon = sword.tool,
										chargedAttack = {chargeRatio = 0},
										entityInstance = v.Character,
										validate = {
											raycast = {
												cameraPosition = {value = pos},
												cursorDirection = {value = dir}
											},
											targetPosition = {value = actualRoot.Position},
											selfPosition = {value = pos}
										}
									})
								end
							end
						end
					end

					for i, v in Boxes do
						v.Adornee = attacked[i] and attacked[i].Entity.RootPart or nil
						if v.Adornee then
							v.Color3 = Color3.fromHSV(attacked[i].Check.Hue, attacked[i].Check.Sat, attacked[i].Check.Value)
							v.Transparency = 1 - attacked[i].Check.Opacity
						end
					end

					for i, v in Particles do
						v.Position = attacked[i] and attacked[i].Entity.RootPart.Position or Vector3.new(9e9, 9e9, 9e9)
						v.Parent = attacked[i] and gameCamera or nil
					end

					if Face.Enabled and attacked[1] then
						local vec = attacked[1].Entity.RootPart.Position * Vector3.new(1, 0, 1)
						entitylib.character.RootPart.CFrame = CFrame.lookAt(entitylib.character.RootPart.Position, Vector3.new(vec.X, entitylib.character.RootPart.Position.Y + 0.001, vec.Z))
					end

					task.wait(1 / math.clamp(UpdateRate.Value, 1, 120))
				until not Killaura.Enabled
			else
				-- Stop the running attack/animation tasks before restoring normal input.
				Attacking = false
				if AnimTween then
					AnimTween:Cancel()
				end
				store.KillauraTarget = nil
				for _, v in Boxes do
					v.Adornee = nil
				end
				for _, v in Particles do
					v.Parent = nil
				end
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = true
					end)
				end
				if animationHooksInstalled and swordEffectFunction then
					pcall(debug.setupvalue, swordEffectFunction, 6, swordEffectController)
				end
				if animationHooksInstalled and scytheAnimationFunction then
					pcall(debug.setupvalue, scytheAnimationFunction, 3, scytheAnimationController)
				end
				swordEffectFunction, swordEffectController = nil, nil
				scytheAnimationFunction, scytheAnimationController = nil, nil
				animationHooksInstalled = false
				if armC0 then
					AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
						C0 = armC0
					})
					AnimTween:Play()
				end
			end
		end,
		Tooltip = 'Attack players around you\nwithout aiming at them.'
	})
	Targets = Killaura:CreateTargets({
		Players = true,
		NPCs = true
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	SwingRange = Killaura:CreateSlider({
		Name = 'Swing range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AttackRange = Killaura:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AngleSlider = Killaura:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 360
	})
	UpdateRate = Killaura:CreateSlider({
		Name = 'Update rate',
		Min = 1,
		Max = 120,
		Default = 60,
		Suffix = 'hz'
	})
	MaxTargets = Killaura:CreateSlider({
		Name = 'Max targets',
		Min = 1,
		Max = 5,
		Default = 5
	})
	Sort = Killaura:CreateDropdown({
		Name = 'Target Mode',
		List = methods
	})
	Mouse = Killaura:CreateToggle({Name = 'Require mouse down'})
	Swing = Killaura:CreateToggle({Name = 'No Swing'})
	GUI = Killaura:CreateToggle({Name = 'GUI check'})
	Killaura:CreateToggle({
		Name = 'Show target',
		Function = function(callback)
			BoxSwingColor.Object.Visible = callback
			BoxAttackColor.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local box = Instance.new('BoxHandleAdornment')
					box.Adornee = nil
					box.AlwaysOnTop = true
					box.Size = Vector3.new(3, 5, 3)
					box.CFrame = CFrame.new(0, -0.5, 0)
					box.ZIndex = 0
					box.Parent = vape.gui
					Boxes[i] = box
				end
			else
				for _, v in Boxes do
					v:Destroy()
				end
				table.clear(Boxes)
			end
		end
	})
	BoxSwingColor = Killaura:CreateColorSlider({
		Name = 'Target Color',
		Darker = true,
		DefaultHue = 0.6,
		DefaultOpacity = 0.5,
		Visible = false
	})
	BoxAttackColor = Killaura:CreateColorSlider({
		Name = 'Attack Color',
		Darker = true,
		DefaultOpacity = 0.5,
		Visible = false
	})
	Killaura:CreateToggle({
		Name = 'Target particles',
		Function = function(callback)
			ParticleTexture.Object.Visible = callback
			ParticleColor1.Object.Visible = callback
			ParticleColor2.Object.Visible = callback
			ParticleSize.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local part = Instance.new('Part')
					part.Size = Vector3.new(2, 4, 2)
					part.Anchored = true
					part.CanCollide = false
					part.Transparency = 1
					part.CanQuery = false
					part.Parent = Killaura.Enabled and gameCamera or nil
					local particles = Instance.new('ParticleEmitter')
					particles.Brightness = 1.5
					particles.Size = NumberSequence.new(ParticleSize.Value)
					particles.Shape = Enum.ParticleEmitterShape.Sphere
					particles.Texture = ParticleTexture.Value
					particles.Transparency = NumberSequence.new(0)
					particles.Lifetime = NumberRange.new(0.4)
					particles.Speed = NumberRange.new(16)
					particles.Rate = 128
					particles.Drag = 16
					particles.ShapePartial = 1
					particles.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
						ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
					})
					particles.Parent = part
					Particles[i] = part
				end
			else
				for _, v in Particles do
					v:Destroy()
				end
				table.clear(Particles)
			end
		end
	})
	ParticleTexture = Killaura:CreateTextBox({
		Name = 'Texture',
		Default = 'rbxassetid://14736249347',
		Function = function()
			for _, v in Particles do
				v.ParticleEmitter.Texture = ParticleTexture.Value
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor1 = Killaura:CreateColorSlider({
		Name = 'Color Begin',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor2 = Killaura:CreateColorSlider({
		Name = 'Color End',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleSize = Killaura:CreateSlider({
		Name = 'Size',
		Min = 0,
		Max = 1,
		Default = 0.2,
		Decimal = 100,
		Function = function(val)
			for _, v in Particles do
				v.ParticleEmitter.Size = NumberSequence.new(val)
			end
		end,
		Darker = true,
		Visible = false
	})
	Face = Killaura:CreateToggle({Name = 'Face target'})
	Animation = Killaura:CreateToggle({
		Name = 'Custom Animation',
		Function = function(callback)
			AnimationMode.Object.Visible = callback
			AnimationTween.Object.Visible = callback
			AnimationSpeed.Object.Visible = callback
			if Killaura.Enabled then
				Killaura:Toggle()
				Killaura:Toggle()
			end
		end
	})
	local animnames = {}
	for i in anims do
		table.insert(animnames, i)
	end
	AnimationMode = Killaura:CreateDropdown({
		Name = 'Animation Mode',
		List = animnames,
		Darker = true,
		Visible = false
	})
	AnimationSpeed = Killaura:CreateSlider({
		Name = 'Animation Speed',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10,
		Darker = true,
		Visible = false
	})
	AnimationTween = Killaura:CreateToggle({
		Name = 'No Tween',
		Darker = true,
		Visible = false
	})
	Limit = Killaura:CreateToggle({
		Name = 'Limit to items',
		Function = function(callback)
			if inputService.TouchEnabled and Killaura.Enabled then
				pcall(function()
					lplr.PlayerGui.MobileUI['2'].Visible = callback
				end)
			end
		end,
		Tooltip = 'Only attacks when the sword is held'
	})
	LegitAura = Killaura:CreateToggle({
		Name = 'Swing only',
		Tooltip = 'Only attacks while swinging manually'
	})
end)
																																													
local Attacking
run(function()
	local Killaura
	local Targets
	local Sort
	local SwingRange
	local AttackRange
	local ChargeTime
	local UpdateRate
	local AngleSlider
	local MaxTargets
	local Mouse
	local Swing
	local GUI
	local BoxSwingColor
	local BoxAttackColor
	local ParticleTexture
	local ParticleColor1
	local ParticleColor2
	local ParticleSize
	local Face
	local Animation
	local AnimationMode
	local AnimationSpeed
	local AnimationTween
	local Limit
	local LegitAura
	local Particles, Boxes = {}, {}
	local anims, AnimDelay, AnimTween, armC0 = vape.Libraries.auraanims, tick()
	local swordEffectFunction, swordEffectController
	local scytheAnimationFunction, scytheAnimationController
	local animationHooksInstalled = false
	local AttackRemote = {FireServer = function() end}
	task.spawn(function()
		AttackRemote = bedwars.Client:Get(remotes.AttackEntity).instance
	end)

	local function getAttackData()
		if Mouse.Enabled then
			if not inputService:IsMouseButtonPressed(0) then return false end
		end

		if GUI.Enabled then
			if bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then return false end
		end

		local sword = Limit.Enabled and store.hand or store.tools.sword
		if not sword or not sword.tool then return false end

		local meta = bedwars.ItemMeta[sword.tool.Name]
		if not meta or not meta.sword then return false end

		if Limit.Enabled then
			if store.hand.toolType ~= 'sword' or bedwars.DaoController.chargingMaid then return false end
		end

		if LegitAura.Enabled then
			if (tick() - bedwars.SwordController.lastSwing) > 0.2 then return false end
		end

		return sword, meta
	end

	Killaura = vape.Categories.Blatant:CreateModule({
		Name = 'KillauraDEBUG',
		Function = function(callback)
			if callback then
				local nextServerAttack = 0
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = Limit.Enabled
					end)
				end

				if Animation.Enabled and not (identifyexecutor and table.find({'Argon', 'Delta'}, ({identifyexecutor()})[1])) then
					local fake = {
						Controllers = {
							ViewmodelController = {
								isVisible = function()
									return not Attacking
								end,
								playAnimation = function(...)
									if not Attacking then
										bedwars.ViewmodelController:playAnimation(select(2, ...))
									end
								end
							}
						}
					}
					-- Save the live controller upvalues.  Restoring to bedwars.Knit is not
					-- reliable: the game can use a different controller after an update.
					swordEffectFunction = oldSwing or bedwars.SwordController.playSwordEffect
					scytheAnimationFunction = bedwars.ScytheController.playLocalAnimation
					local _, currentSwordEffectController = debug.getupvalue(swordEffectFunction, 6)
					local _, currentScytheAnimationController = debug.getupvalue(scytheAnimationFunction, 3)
					swordEffectController = currentSwordEffectController
					scytheAnimationController = currentScytheAnimationController
					debug.setupvalue(swordEffectFunction, 6, fake)
					debug.setupvalue(scytheAnimationFunction, 3, fake)
					animationHooksInstalled = true

					task.spawn(function()
						local started = false
						repeat
							if Attacking then
								if not armC0 then
									armC0 = gameCamera.Viewmodel.RightHand.RightWrist.C0
								end
								local first = not started
								started = true

								if AnimationMode.Value == 'Random' then
									anims.Random = {{CFrame = CFrame.Angles(math.rad(math.random(1, 360)), math.rad(math.random(1, 360)), math.rad(math.random(1, 360))), Time = 0.12}}
								end

								for _, v in anims[AnimationMode.Value] do
									AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(first and (AnimationTween.Enabled and 0.001 or 0.1) or v.Time / AnimationSpeed.Value, Enum.EasingStyle.Linear), {
										C0 = armC0 * v.CFrame
									})
									AnimTween:Play()
									AnimTween.Completed:Wait()
									first = false
									if (not Killaura.Enabled) or (not Attacking) then break end
								end
							elseif started then
								started = false
								AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
									C0 = armC0
								})
								AnimTween:Play()
							end

							if not started then
								task.wait(1 / UpdateRate.Value)
							end
						until (not Killaura.Enabled) or (not Animation.Enabled)
					end)
				end

				repeat
					local attacked, sword, meta = {}, getAttackData()
					Attacking = false
					store.KillauraTarget = nil
					if sword then
						local plrs = entitylib.AllPosition({
							Range = SwingRange.Value,
							Wallcheck = Targets.Walls.Enabled or nil,
							Part = 'RootPart',
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Limit = MaxTargets.Value,
							Sort = sortmethods[Sort.Value]
						})

						if #plrs > 0 then
							switchItem(sword.tool, 0)
							local selfpos = entitylib.character.RootPart.Position
							local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)

							for _, v in plrs do
								if not Killaura.Enabled then break end
								local delta = (v.RootPart.Position - selfpos)
								local flatDelta = delta * Vector3.new(1, 0, 1)
								if flatDelta.Magnitude <= 0 then continue end
								local angle = math.acos(math.clamp(localfacing:Dot(flatDelta.Unit), -1, 1))
								if angle > (math.rad(AngleSlider.Value) / 2) then continue end

								table.insert(attacked, {
									Entity = v,
									Check = delta.Magnitude > AttackRange.Value and BoxSwingColor or BoxAttackColor
								})
								targetinfo.Targets[v] = tick() + 1

								if not Attacking then
									Attacking = true
									store.KillauraTarget = v
									if not Swing.Enabled and AnimDelay < tick() and not LegitAura.Enabled then
										-- This affects only the local visual effect.  Keep it at the
										-- normal 34-per-10-second cadence so it cannot burst/double.
										local swingDelay = math.max(
											meta.sword.respectAttackSpeedForEffects and meta.sword.attackSpeed or 0,
											10 / 34
										)
										AnimDelay = tick() + swingDelay
										bedwars.SwordController:playSwordEffect(meta, false)
										if meta.displayName:find(' Scythe') then
											bedwars.ScytheController:playLocalAnimation()
										end

										if vape.ThreadFix then
											setthreadidentity(8)
										end
									end
								end

								if delta.Magnitude > AttackRange.Value then continue end

								local actualRoot = v.Character and v.Character.PrimaryPart
								local now = tick()
								local attackCooldown = math.max(
									tonumber(meta.sword.attackSpeed) or 0,
									1 / math.clamp(UpdateRate.Value, 1, 120)
								)
								if actualRoot and now >= nextServerAttack then
									nextServerAttack = now + attackCooldown
									local dir = CFrame.lookAt(selfpos, actualRoot.Position).LookVector
									local pos = selfpos + dir * math.max(delta.Magnitude - 14.399, 0)
									bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
									store.attackReach = (delta.Magnitude * 100) // 1 / 100
									store.attackReachUpdate = tick() + 1

									AttackRemote:FireServer({
										weapon = sword.tool,
										chargedAttack = {chargeRatio = 0},
										entityInstance = v.Character,
										validate = {
											raycast = {
												cameraPosition = {value = pos},
												cursorDirection = {value = dir}
											},
											targetPosition = {value = actualRoot.Position},
											selfPosition = {value = pos}
										}
									})
								end
							end
						end
					end

					for i, v in Boxes do
						v.Adornee = attacked[i] and attacked[i].Entity.RootPart or nil
						if v.Adornee then
							v.Color3 = Color3.fromHSV(attacked[i].Check.Hue, attacked[i].Check.Sat, attacked[i].Check.Value)
							v.Transparency = 1 - attacked[i].Check.Opacity
						end
					end

					for i, v in Particles do
						v.Position = attacked[i] and attacked[i].Entity.RootPart.Position or Vector3.new(9e9, 9e9, 9e9)
						v.Parent = attacked[i] and gameCamera or nil
					end

					if Face.Enabled and attacked[1] then
						local vec = attacked[1].Entity.RootPart.Position * Vector3.new(1, 0, 1)
						entitylib.character.RootPart.CFrame = CFrame.lookAt(entitylib.character.RootPart.Position, Vector3.new(vec.X, entitylib.character.RootPart.Position.Y + 0.001, vec.Z))
					end

					task.wait(1 / math.clamp(UpdateRate.Value, 1, 120))
				until not Killaura.Enabled
			else
				-- Stop the running attack/animation tasks before restoring normal input.
				Attacking = false
				if AnimTween then
					AnimTween:Cancel()
				end
				store.KillauraTarget = nil
				for _, v in Boxes do
					v.Adornee = nil
				end
				for _, v in Particles do
					v.Parent = nil
				end
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = true
					end)
				end
				if animationHooksInstalled and swordEffectFunction then
					pcall(debug.setupvalue, swordEffectFunction, 6, swordEffectController)
				end
				if animationHooksInstalled and scytheAnimationFunction then
					pcall(debug.setupvalue, scytheAnimationFunction, 3, scytheAnimationController)
				end
				swordEffectFunction, swordEffectController = nil, nil
				scytheAnimationFunction, scytheAnimationController = nil, nil
				animationHooksInstalled = false
				if armC0 then
					AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
						C0 = armC0
					})
					AnimTween:Play()
				end
			end
		end,
		Tooltip = 'Attack players around you\nwithout aiming at them.'
	})
	Targets = Killaura:CreateTargets({
		Players = true,
		NPCs = true
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	SwingRange = Killaura:CreateSlider({
		Name = 'Swing range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AttackRange = Killaura:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AngleSlider = Killaura:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 360
	})
	UpdateRate = Killaura:CreateSlider({
		Name = 'Update rate',
		Min = 1,
		Max = 120,
		Default = 60,
		Suffix = 'hz'
	})
	MaxTargets = Killaura:CreateSlider({
		Name = 'Max targets',
		Min = 1,
		Max = 5,
		Default = 5
	})
	Sort = Killaura:CreateDropdown({
		Name = 'Target Mode',
		List = methods
	})
	Mouse = Killaura:CreateToggle({Name = 'Require mouse down'})
	Swing = Killaura:CreateToggle({Name = 'No Swing'})
	GUI = Killaura:CreateToggle({Name = 'GUI check'})
	Killaura:CreateToggle({
		Name = 'Show target',
		Function = function(callback)
			BoxSwingColor.Object.Visible = callback
			BoxAttackColor.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local box = Instance.new('BoxHandleAdornment')
					box.Adornee = nil
					box.AlwaysOnTop = true
					box.Size = Vector3.new(3, 5, 3)
					box.CFrame = CFrame.new(0, -0.5, 0)
					box.ZIndex = 0
					box.Parent = vape.gui
					Boxes[i] = box
				end
			else
				for _, v in Boxes do
					v:Destroy()
				end
				table.clear(Boxes)
			end
		end
	})
	BoxSwingColor = Killaura:CreateColorSlider({
		Name = 'Target Color',
		Darker = true,
		DefaultHue = 0.6,
		DefaultOpacity = 0.5,
		Visible = false
	})
	BoxAttackColor = Killaura:CreateColorSlider({
		Name = 'Attack Color',
		Darker = true,
		DefaultOpacity = 0.5,
		Visible = false
	})
	Killaura:CreateToggle({
		Name = 'Target particles',
		Function = function(callback)
			ParticleTexture.Object.Visible = callback
			ParticleColor1.Object.Visible = callback
			ParticleColor2.Object.Visible = callback
			ParticleSize.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local part = Instance.new('Part')
					part.Size = Vector3.new(2, 4, 2)
					part.Anchored = true
					part.CanCollide = false
					part.Transparency = 1
					part.CanQuery = false
					part.Parent = Killaura.Enabled and gameCamera or nil
					local particles = Instance.new('ParticleEmitter')
					particles.Brightness = 1.5
					particles.Size = NumberSequence.new(ParticleSize.Value)
					particles.Shape = Enum.ParticleEmitterShape.Sphere
					particles.Texture = ParticleTexture.Value
					particles.Transparency = NumberSequence.new(0)
					particles.Lifetime = NumberRange.new(0.4)
					particles.Speed = NumberRange.new(16)
					particles.Rate = 128
					particles.Drag = 16
					particles.ShapePartial = 1
					particles.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
						ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
					})
					particles.Parent = part
					Particles[i] = part
				end
			else
				for _, v in Particles do
					v:Destroy()
				end
				table.clear(Particles)
			end
		end
	})
	ParticleTexture = Killaura:CreateTextBox({
		Name = 'Texture',
		Default = 'rbxassetid://14736249347',
		Function = function()
			for _, v in Particles do
				v.ParticleEmitter.Texture = ParticleTexture.Value
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor1 = Killaura:CreateColorSlider({
		Name = 'Color Begin',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor2 = Killaura:CreateColorSlider({
		Name = 'Color End',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleSize = Killaura:CreateSlider({
		Name = 'Size',
		Min = 0,
		Max = 1,
		Default = 0.2,
		Decimal = 100,
		Function = function(val)
			for _, v in Particles do
				v.ParticleEmitter.Size = NumberSequence.new(val)
			end
		end,
		Darker = true,
		Visible = false
	})
	Face = Killaura:CreateToggle({Name = 'Face target'})
	Animation = Killaura:CreateToggle({
		Name = 'Custom Animation',
		Function = function(callback)
			AnimationMode.Object.Visible = callback
			AnimationTween.Object.Visible = callback
			AnimationSpeed.Object.Visible = callback
			if Killaura.Enabled then
				Killaura:Toggle()
				Killaura:Toggle()
			end
		end
	})
	local animnames = {}
	for i in anims do
		table.insert(animnames, i)
	end
	AnimationMode = Killaura:CreateDropdown({
		Name = 'Animation Mode',
		List = animnames,
		Darker = true,
		Visible = false
	})
	AnimationSpeed = Killaura:CreateSlider({
		Name = 'Animation Speed',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10,
		Darker = true,
		Visible = false
	})
	AnimationTween = Killaura:CreateToggle({
		Name = 'No Tween',
		Darker = true,
		Visible = false
	})
	Limit = Killaura:CreateToggle({
		Name = 'Limit to items',
		Function = function(callback)
			if inputService.TouchEnabled and Killaura.Enabled then
				pcall(function()
					lplr.PlayerGui.MobileUI['2'].Visible = callback
				end)
			end
		end,
		Tooltip = 'Only attacks when the sword is held'
	})
	LegitAura = Killaura:CreateToggle({
		Name = 'Swing only',
		Tooltip = 'Only attacks while swinging manually'
	})
end)

run(function()
	local Value
	local CameraDir
	local start
	local JumpTick, JumpSpeed, Direction = tick(), 0
	local projectileRemote = {InvokeServer = function() end}
	task.spawn(function()
		projectileRemote = bedwars.Client:Get(remotes.FireProjectile).instance
	end)
	
	local function launchProjectile(item, pos, proj, speed, dir)
		if not pos then return end
	
		pos = pos - dir * 0.1
		local shootPosition = (CFrame.lookAlong(pos, Vector3.new(0, -speed, 0)) * CFrame.new(Vector3.new(-bedwars.BowConstantsTable.RelX, -bedwars.BowConstantsTable.RelY, -bedwars.BowConstantsTable.RelZ)))
		switchItem(item.tool, 0)
		task.wait(0.1)
		bedwars.ProjectileController:createLocalProjectile(bedwars.ProjectileMeta[proj], proj, proj, shootPosition.Position, '', shootPosition.LookVector * speed, {drawDurationSeconds = 1})
		if projectileRemote:InvokeServer(item.tool, proj, proj, shootPosition.Position, pos, shootPosition.LookVector * speed, httpService:GenerateGUID(true), {drawDurationSeconds = 1}, workspace:GetServerTimeNow() - 0.045) then
			local shoot = bedwars.ItemMeta[item.itemType].projectileSource.launchSound
			shoot = shoot and shoot[math.random(1, #shoot)] or nil
			if shoot then
				bedwars.SoundManager:playSound(shoot)
			end
		end
	end
	
	local LongJumpMethods = {
		cannon = function(_, pos, dir)
			pos = pos - Vector3.new(0, (entitylib.character.HipHeight + (entitylib.character.RootPart.Size.Y / 2)) - 3, 0)
			local rounded = Vector3.new(math.round(pos.X / 3) * 3, math.round(pos.Y / 3) * 3, math.round(pos.Z / 3) * 3)
			bedwars.placeBlock(rounded, 'cannon', false)
	
			task.delay(0, function()
				local block, blockpos = getPlacedBlock(rounded)
				if block and block.Name == 'cannon' and (entitylib.character.RootPart.Position - block.Position).Magnitude < 20 then
					local breaktype = bedwars.ItemMeta[block.Name].block.breakType
					local tool = store.tools[breaktype]
					if tool then
						switchItem(tool.tool)
					end
	
					bedwars.Client:Get(remotes.CannonAim):SendToServer({
						cannonBlockPos = blockpos,
						lookVector = dir
					})
	
					local broken = 0.1
					if bedwars.BlockController:calculateBlockDamage(lplr, {blockPosition = blockpos}) < block:GetAttribute('Health') then
						broken = 0.4
						bedwars.breakBlock(block, true, true)
					end
	
					task.delay(broken, function()
						for _ = 1, 3 do
							local call = bedwars.Client:Get(remotes.CannonLaunch):CallServer({cannonBlockPos = blockpos})
							if call then
								bedwars.breakBlock(block, true, true)
								JumpSpeed = 5.25 * Value.Value
								JumpTick = tick() + 2.3
								Direction = Vector3.new(dir.X, 0, dir.Z).Unit
								break
							end
							task.wait(0.1)
						end
					end)
				end
			end)
		end,
		cat = function(_, _, dir)
			LongJump:Clean(vapeEvents.CatPounce.Event:Connect(function()
				JumpSpeed = 4 * Value.Value
				JumpTick = tick() + 2.5
				Direction = Vector3.new(dir.X, 0, dir.Z).Unit
				entitylib.character.RootPart.Velocity = Vector3.zero
			end))
	
			if not bedwars.AbilityController:canUseAbility('CAT_POUNCE') then
				repeat task.wait() until bedwars.AbilityController:canUseAbility('CAT_POUNCE') or not LongJump.Enabled
			end
	
			if bedwars.AbilityController:canUseAbility('CAT_POUNCE') and LongJump.Enabled then
				bedwars.AbilityController:useAbility('CAT_POUNCE')
			end
		end,
		fireball = function(item, pos, dir)
			launchProjectile(item, pos, 'fireball', 60, dir)
		end,
		grappling_hook = function(item, pos, dir)
			launchProjectile(item, pos, 'grappling_hook_projectile', 140, dir)
		end,
		jade_hammer = function(item, _, dir)
			if not bedwars.AbilityController:canUseAbility(item.itemType..'_jump') then
				repeat task.wait() until bedwars.AbilityController:canUseAbility(item.itemType..'_jump') or not LongJump.Enabled
			end
	
			if bedwars.AbilityController:canUseAbility(item.itemType..'_jump') and LongJump.Enabled then
				bedwars.AbilityController:useAbility(item.itemType..'_jump')
				JumpSpeed = 1.4 * Value.Value
				JumpTick = tick() + 2.5
				Direction = Vector3.new(dir.X, 0, dir.Z).Unit
			end
		end,
		tnt = function(item, pos, dir)
			pos = pos - Vector3.new(0, (entitylib.character.HipHeight + (entitylib.character.RootPart.Size.Y / 2)) - 3, 0)
			local rounded = Vector3.new(math.round(pos.X / 3) * 3, math.round(pos.Y / 3) * 3, math.round(pos.Z / 3) * 3)
			start = Vector3.new(rounded.X, start.Y, rounded.Z) + (dir * (item.itemType == 'pirate_gunpowder_barrel' and 2.6 or 0.2))
			bedwars.placeBlock(rounded, item.itemType, false)
		end,
		wood_dao = function(item, pos, dir)
			if (lplr.Character:GetAttribute('CanDashNext') or 0) > workspace:GetServerTimeNow() or not bedwars.AbilityController:canUseAbility('dash') then
				repeat task.wait() until (lplr.Character:GetAttribute('CanDashNext') or 0) < workspace:GetServerTimeNow() and bedwars.AbilityController:canUseAbility('dash') or not LongJump.Enabled
			end
	
			if LongJump.Enabled then
				bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
				switchItem(item.tool, 0.1)
				replicatedStorage['events-@easy-games/game-core:shared/game-core-networking@getEvents.Events'].useAbility:FireServer('dash', {
					direction = dir,
					origin = pos,
					weapon = item.itemType
				})
				JumpSpeed = 4.5 * Value.Value
				JumpTick = tick() + 2.4
				Direction = Vector3.new(dir.X, 0, dir.Z).Unit
			end
		end
	}
	for _, v in {'stone_dao', 'iron_dao', 'diamond_dao', 'emerald_dao'} do
		LongJumpMethods[v] = LongJumpMethods.wood_dao
	end
	LongJumpMethods.void_axe = LongJumpMethods.jade_hammer
	LongJumpMethods.siege_tnt = LongJumpMethods.tnt
	LongJumpMethods.pirate_gunpowder_barrel = LongJumpMethods.tnt
	
	LongJump = vape.Categories.Blatant:CreateModule({
		Name = 'LongJump',
		Function = function(callback)
			frictionTable.LongJump = callback or nil
			updateVelocity()
			if callback then
				LongJump:Clean(vapeEvents.EntityDamageEvent.Event:Connect(function(damageTable)
					if damageTable.entityInstance == lplr.Character and damageTable.fromEntity == lplr.Character and (not damageTable.knockbackMultiplier or not damageTable.knockbackMultiplier.disabled) then
						local knockbackBoost = bedwars.KnockbackUtil.calculateKnockbackVelocity(Vector3.one, 1, {
							vertical = 0,
							horizontal = (damageTable.knockbackMultiplier and damageTable.knockbackMultiplier.horizontal or 1)
						}).Magnitude * 1.1
	
						if knockbackBoost >= JumpSpeed then
							local pos = damageTable.fromPosition and Vector3.new(damageTable.fromPosition.X, damageTable.fromPosition.Y, damageTable.fromPosition.Z) or damageTable.fromEntity and damageTable.fromEntity.PrimaryPart.Position
							if not pos then return end
							local vec = (entitylib.character.RootPart.Position - pos)
							JumpSpeed = knockbackBoost
							JumpTick = tick() + 2.5
							Direction = Vector3.new(vec.X, 0, vec.Z).Unit
						end
					end
				end))
				LongJump:Clean(vapeEvents.GrapplingHookFunctions.Event:Connect(function(dataTable)
					if dataTable.hookFunction == 'PLAYER_IN_TRANSIT' then
						local vec = entitylib.character.RootPart.CFrame.LookVector
						JumpSpeed = 2.5 * Value.Value
						JumpTick = tick() + 2.5
						Direction = Vector3.new(vec.X, 0, vec.Z).Unit
					end
				end))
	
				start = entitylib.isAlive and entitylib.character.RootPart.Position or nil
				LongJump:Clean(runService.PreSimulation:Connect(function(dt)
					local root = entitylib.isAlive and entitylib.character.RootPart or nil
	
					if root and isnetworkowner(root) then
						if JumpTick > tick() then
							root.AssemblyLinearVelocity = Direction * (getSpeed() + ((JumpTick - tick()) > 1.1 and JumpSpeed or 0)) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
							if entitylib.character.Humanoid.FloorMaterial == Enum.Material.Air and not start then
								root.AssemblyLinearVelocity += Vector3.new(0, dt * (workspace.Gravity - 23), 0)
							else
								root.AssemblyLinearVelocity = Vector3.new(root.AssemblyLinearVelocity.X, 15, root.AssemblyLinearVelocity.Z)
							end
							start = nil
						else
							if start then
								root.CFrame = CFrame.lookAlong(start, root.CFrame.LookVector)
							end
							root.AssemblyLinearVelocity = Vector3.zero
							JumpSpeed = 0
						end
					else
						start = nil
					end
				end))
	
				if store.hand and LongJumpMethods[store.hand.tool.Name] then
					task.spawn(LongJumpMethods[store.hand.tool.Name], getItem(store.hand.tool.Name), start, (CameraDir.Enabled and gameCamera or entitylib.character.RootPart).CFrame.LookVector)
					return
				end
	
				for i, v in LongJumpMethods do
					local item = getItem(i)
					if item or store.equippedKit == i then
						task.spawn(v, item, start, (CameraDir.Enabled and gameCamera or entitylib.character.RootPart).CFrame.LookVector)
						break
					end
				end
			else
				JumpTick = tick()
				Direction = nil
				JumpSpeed = 0
			end
		end,
		ExtraText = function()
			return 'Heatseeker'
		end,
		Tooltip = 'Lets you jump farther'
	})
	Value = LongJump:CreateSlider({
		Name = 'Speed',
		Min = 1,
		Max = 37,
		Default = 37,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	CameraDir = LongJump:CreateToggle({
		Name = 'Camera Direction'
	})
end)
	
run(function()
    local NoFall

    NoFall = vape.Categories.Blatant:CreateModule({
        Name = 'Render NoFall',
        Function = function(callback)
            if callback then
                NoFall:Clean(runService.Heartbeat:Connect(function(dt)
                    if entitylib.isAlive and bedwars.Knit.Controllers.MatchController:getMatchState() == 1 then
                        local root = entitylib.character.RootPart
                        local v = root.Velocity

                        if root.Velocity.Y < -35 and not vape.Modules.Fly.Enabled then
                            root.Velocity = Vector3.new(0,2.5,0)
                            entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Landed)
                            runService.PreRender:Wait()
                            root.Velocity = v
                        end
                    end
                end))

                NoFall:Clean(entitylib.Events.LocalAdded:Connect(function(char)
                    local animator = char.Humanoid:WaitForChild('Animator', 1)
                    if animator and NoFall.Enabled and not vape.Modules.Fly.Enabled then
                        task.wait(.5)
                        NoFall:Toggle()
                        NoFall:Toggle()
                    end
                end))
            end
        end,
        Tooltip = 'Take no fall damage.'
    })
end)

run(function()
	local old
	
	vape.Categories.Blatant:CreateModule({
		Name = 'NoSlowdown',
		Function = function(callback)
			local modifier = bedwars.SprintController:getMovementStatusModifier()
			if callback then
				old = modifier.addModifier
				modifier.addModifier = function(self, tab)
					if tab.moveSpeedMultiplier then
						tab.moveSpeedMultiplier = math.max(tab.moveSpeedMultiplier, 1)
					end
					return old(self, tab)
				end
	
				for i in modifier.modifiers do
					if (i.moveSpeedMultiplier or 1) < 1 then
						modifier:removeModifier(i)
					end
				end
			else
				modifier.addModifier = old
				old = nil
			end
		end,
		Tooltip = 'Prevents slowing down when using items.'
	})
end)
run(function()
	local AntiGloop

	-- The game puts the gloop slow in a list on your side. Take out only that one, so potions,
	-- kits and other slows still work like normal
	local function clearSlow(character)
		local slow = character:GetAttribute('GlueSlow')
		if not slow then return end
		local status = bedwars.SprintController:getMovementStatusModifier()
		for modifier in status:getModifiers() do
			if modifier.moveSpeedMultiplier == slow and modifier.blockSprint == false then
				status:removeModifier(modifier)
			end
		end
	end

	local function watch(character)
		if not character then return end
		AntiGloop:Clean(character:GetAttributeChangedSignal('GlueSlow'):Connect(function()
			-- Runs after the game's own code has added the slow
			task.defer(clearSlow, character)
		end))
		clearSlow(character)
	end

	AntiGloop = vape.Categories.Blatant:CreateModule({
		Name = 'AntiGloop',
		Function = function(callback)
			if callback then
				AntiGloop:Clean(lplr.CharacterAdded:Connect(watch))
				watch(lplr.Character)
			end
		end,
		Tooltip = 'Gloop no longer slows you down'
	})
end)
local Attacking
run(function()
	local Killaura
	local Targets
	local Sort
	local SwingRange
	local AttackRange
	local ChargeTime
	local UpdateRate
	local AttackRate
	local AngleSlider
	local MaxTargets
	local Mouse
	local Swing
	local GUI
	local BoxSwingColor
	local BoxAttackColor
	local ParticleTexture
	local ParticleColor1
	local ParticleColor2
	local ParticleSize
	local Face
	local Animation
	local AnimationMode
	local AnimationSpeed
	local AnimationTween
	local Limit
	local LegitAura
	local Particles, Boxes = {}, {}
	local anims, AnimDelay, AnimTween, armC0 = vape.Libraries.auraanims, tick()
	local swordEffectFunction, swordEffectController
	local scytheAnimationFunction, scytheAnimationController
	local animationHooksInstalled = false
	local AttackRemote = {FireServer = function() end}
	task.spawn(function()
		AttackRemote = bedwars.Client:Get(remotes.AttackEntity).instance
	end)

	local function getAttackData()
		if Mouse.Enabled then
			if not inputService:IsMouseButtonPressed(0) then return false end
		end

		if GUI.Enabled then
			if bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then return false end
		end

		local sword = Limit.Enabled and store.hand or store.tools.sword
		if not sword or not sword.tool then return false end

		local meta = bedwars.ItemMeta[sword.tool.Name]
		if not meta or not meta.sword then return false end

		if Limit.Enabled then
			if store.hand.toolType ~= 'sword' or bedwars.DaoController.chargingMaid then return false end
		end

		if LegitAura.Enabled then
			if (tick() - bedwars.SwordController.lastSwing) > 0.2 then return false end
		end

		return sword, meta
	end

	Killaura = vape.Categories.Blatant:CreateModule({
		Name = 'KillauraOLD',
		Function = function(callback)
			if callback then
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = Limit.Enabled
					end)
				end

				if Animation.Enabled and not (identifyexecutor and table.find({'Argon', 'Delta'}, ({identifyexecutor()})[1])) then
					local fake = {
						Controllers = {
							ViewmodelController = {
								isVisible = function()
									return not Attacking
								end,
								playAnimation = function(...)
									if not Attacking then
										bedwars.ViewmodelController:playAnimation(select(2, ...))
									end
								end
							}
						}
					}
					-- Save the live controller upvalues.  Restoring to bedwars.Knit is not
					-- reliable: the game can use a different controller after an update.
					swordEffectFunction = oldSwing or bedwars.SwordController.playSwordEffect
					scytheAnimationFunction = bedwars.ScytheController.playLocalAnimation
					local _, currentSwordEffectController = debug.getupvalue(swordEffectFunction, 6)
					local _, currentScytheAnimationController = debug.getupvalue(scytheAnimationFunction, 3)
					swordEffectController = currentSwordEffectController
					scytheAnimationController = currentScytheAnimationController
					debug.setupvalue(swordEffectFunction, 6, fake)
					debug.setupvalue(scytheAnimationFunction, 3, fake)
					animationHooksInstalled = true

					task.spawn(function()
						local started = false
						repeat
							if Attacking then
								if not armC0 then
									armC0 = gameCamera.Viewmodel.RightHand.RightWrist.C0
								end
								local first = not started
								started = true

								if AnimationMode.Value == 'Random' then
									anims.Random = {{CFrame = CFrame.Angles(math.rad(math.random(1, 360)), math.rad(math.random(1, 360)), math.rad(math.random(1, 360))), Time = 0.12}}
								end

								for _, v in anims[AnimationMode.Value] do
									AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(first and (AnimationTween.Enabled and 0.001 or 0.1) or v.Time / AnimationSpeed.Value, Enum.EasingStyle.Linear), {
										C0 = armC0 * v.CFrame
									})
									AnimTween:Play()
									AnimTween.Completed:Wait()
									first = false
									if (not Killaura.Enabled) or (not Attacking) then break end
								end
							elseif started then
								started = false
								AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
									C0 = armC0
								})
								AnimTween:Play()
							end

							if not started then
								task.wait(1 / UpdateRate.Value)
							end
						until (not Killaura.Enabled) or (not Animation.Enabled)
					end)
				end

				-- Preserve OLD's hit validation, but serialize its remote requests.  The
				-- previous loop fired once for every valid target during a scan, causing
				-- bursts that eventually tripped the server rate limit.
				local nextAttackRequest = 0
				repeat
					local attacked, sword, meta = {}, getAttackData()
					Attacking = false
					store.KillauraTarget = nil
					if sword then
						local plrs = entitylib.AllPosition({
							Range = SwingRange.Value,
							Wallcheck = Targets.Walls.Enabled or nil,
							Part = 'RootPart',
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Limit = MaxTargets.Value,
							Sort = sortmethods[Sort.Value]
						})

						if #plrs > 0 then
							switchItem(sword.tool, 0)
							local selfpos = entitylib.character.RootPart.Position
							local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)

							for _, v in plrs do
								if not Killaura.Enabled then break end
								local delta = (v.RootPart.Position - selfpos)
								local flatDelta = delta * Vector3.new(1, 0, 1)
								if flatDelta.Magnitude <= 0 then continue end
								local angle = math.acos(math.clamp(localfacing:Dot(flatDelta.Unit), -1, 1))
								if angle > (math.rad(AngleSlider.Value) / 2) then continue end

								table.insert(attacked, {
									Entity = v,
									Check = delta.Magnitude > AttackRange.Value and BoxSwingColor or BoxAttackColor
								})
								targetinfo.Targets[v] = tick() + 1

								if not Attacking then
									Attacking = true
									store.KillauraTarget = v
									if not Swing.Enabled and AnimDelay < tick() and not LegitAura.Enabled then
										-- This affects only the local visual effect.  Keep it at the
										-- normal 34-per-10-second cadence so it cannot burst/double.
										local swingDelay = math.max(
											meta.sword.respectAttackSpeedForEffects and meta.sword.attackSpeed or 0,
											10 / 34
										)
										AnimDelay = tick() + swingDelay
										bedwars.SwordController:playSwordEffect(meta, false)
										if meta.displayName:find(' Scythe') then
											bedwars.ScytheController:playLocalAnimation()
										end

										if vape.ThreadFix then
											setthreadidentity(8)
										end
									end
								end

								if delta.Magnitude > AttackRange.Value then continue end

								local actualRoot = v.Character and v.Character.PrimaryPart
								local now = tick()
								if actualRoot and now >= nextAttackRequest then
									local requestInterval = math.max(
										meta.sword and meta.sword.attackSpeed or 0,
										10 / AttackRate.Value
									)
									nextAttackRequest = now + requestInterval
									local dir = CFrame.lookAt(selfpos, actualRoot.Position).LookVector
									local pos = selfpos + dir * math.max(delta.Magnitude - 14.399, 0)
									bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
									store.attackReach = (delta.Magnitude * 100) // 1 / 100
									store.attackReachUpdate = tick() + 1

									AttackRemote:FireServer({
										weapon = sword.tool,
										chargedAttack = {chargeRatio = 0},
										entityInstance = v.Character,
										validate = {
											raycast = {
												cameraPosition = {value = pos},
												cursorDirection = {value = dir}
											},
											targetPosition = {value = actualRoot.Position},
											selfPosition = {value = pos}
										}
									})
								end
							end
						end
					end

					for i, v in Boxes do
						v.Adornee = attacked[i] and attacked[i].Entity.RootPart or nil
						if v.Adornee then
							v.Color3 = Color3.fromHSV(attacked[i].Check.Hue, attacked[i].Check.Sat, attacked[i].Check.Value)
							v.Transparency = 1 - attacked[i].Check.Opacity
						end
					end

					for i, v in Particles do
						v.Position = attacked[i] and attacked[i].Entity.RootPart.Position or Vector3.new(9e9, 9e9, 9e9)
						v.Parent = attacked[i] and gameCamera or nil
					end

					if Face.Enabled and attacked[1] then
						local vec = attacked[1].Entity.RootPart.Position * Vector3.new(1, 0, 1)
						entitylib.character.RootPart.CFrame = CFrame.lookAt(entitylib.character.RootPart.Position, Vector3.new(vec.X, entitylib.character.RootPart.Position.Y + 0.001, vec.Z))
					end

					-- Target scans must not slow down with multiple players; the shared
					-- request timer above is the only attack-rate limiter.
					task.wait(1 / math.clamp(UpdateRate.Value, 1, 120))
				until not Killaura.Enabled
			else
				-- Stop the running attack/animation tasks before restoring normal input.
				Attacking = false
				if AnimTween then
					AnimTween:Cancel()
				end
				store.KillauraTarget = nil
				for _, v in Boxes do
					v.Adornee = nil
				end
				for _, v in Particles do
					v.Parent = nil
				end
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = true
					end)
				end
				if animationHooksInstalled and swordEffectFunction then
					pcall(debug.setupvalue, swordEffectFunction, 6, swordEffectController)
				end
				if animationHooksInstalled and scytheAnimationFunction then
					pcall(debug.setupvalue, scytheAnimationFunction, 3, scytheAnimationController)
				end
				swordEffectFunction, swordEffectController = nil, nil
				scytheAnimationFunction, scytheAnimationController = nil, nil
				animationHooksInstalled = false
				if armC0 then
					AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
						C0 = armC0
					})
					AnimTween:Play()
				end
			end
		end,
		Tooltip = 'Attack players around you\nwithout aiming at them.'
	})
	Targets = Killaura:CreateTargets({
		Players = true,
		NPCs = true
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	SwingRange = Killaura:CreateSlider({
		Name = 'Swing range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AttackRange = Killaura:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AngleSlider = Killaura:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 360
	})
	UpdateRate = Killaura:CreateSlider({
		Name = 'Update rate',
		Min = 1,
		Max = 120,
		Default = 60,
		Suffix = 'hz'
	})
	AttackRate = Killaura:CreateSlider({
		Name = 'Attack attempts per 10s',
		Min = 1,
		Max = 35,
		Default = 34,
		Suffix = ' hits',
		Tooltip = 'Shared request cap. 34 is the safer default; 35 is available for testing.'
	})
	MaxTargets = Killaura:CreateSlider({
		Name = 'Max targets',
		Min = 1,
		Max = 5,
		Default = 5
	})
	Sort = Killaura:CreateDropdown({
		Name = 'Target Mode',
		List = methods
	})
	Mouse = Killaura:CreateToggle({Name = 'Require mouse down'})
	Swing = Killaura:CreateToggle({Name = 'No Swing'})
	GUI = Killaura:CreateToggle({Name = 'GUI check'})
	Killaura:CreateToggle({
		Name = 'Show target',
		Function = function(callback)
			BoxSwingColor.Object.Visible = callback
			BoxAttackColor.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local box = Instance.new('BoxHandleAdornment')
					box.Adornee = nil
					box.AlwaysOnTop = true
					box.Size = Vector3.new(3, 5, 3)
					box.CFrame = CFrame.new(0, -0.5, 0)
					box.ZIndex = 0
					box.Parent = vape.gui
					Boxes[i] = box
				end
			else
				for _, v in Boxes do
					v:Destroy()
				end
				table.clear(Boxes)
			end
		end
	})
	BoxSwingColor = Killaura:CreateColorSlider({
		Name = 'Target Color',
		Darker = true,
		DefaultHue = 0.6,
		DefaultOpacity = 0.5,
		Visible = false
	})
	BoxAttackColor = Killaura:CreateColorSlider({
		Name = 'Attack Color',
		Darker = true,
		DefaultOpacity = 0.5,
		Visible = false
	})
	Killaura:CreateToggle({
		Name = 'Target particles',
		Function = function(callback)
			ParticleTexture.Object.Visible = callback
			ParticleColor1.Object.Visible = callback
			ParticleColor2.Object.Visible = callback
			ParticleSize.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local part = Instance.new('Part')
					part.Size = Vector3.new(2, 4, 2)
					part.Anchored = true
					part.CanCollide = false
					part.Transparency = 1
					part.CanQuery = false
					part.Parent = Killaura.Enabled and gameCamera or nil
					local particles = Instance.new('ParticleEmitter')
					particles.Brightness = 1.5
					particles.Size = NumberSequence.new(ParticleSize.Value)
					particles.Shape = Enum.ParticleEmitterShape.Sphere
					particles.Texture = ParticleTexture.Value
					particles.Transparency = NumberSequence.new(0)
					particles.Lifetime = NumberRange.new(0.4)
					particles.Speed = NumberRange.new(16)
					particles.Rate = 128
					particles.Drag = 16
					particles.ShapePartial = 1
					particles.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
						ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
					})
					particles.Parent = part
					Particles[i] = part
				end
			else
				for _, v in Particles do
					v:Destroy()
				end
				table.clear(Particles)
			end
		end
	})
	ParticleTexture = Killaura:CreateTextBox({
		Name = 'Texture',
		Default = 'rbxassetid://14736249347',
		Function = function()
			for _, v in Particles do
				v.ParticleEmitter.Texture = ParticleTexture.Value
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor1 = Killaura:CreateColorSlider({
		Name = 'Color Begin',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor2 = Killaura:CreateColorSlider({
		Name = 'Color End',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleSize = Killaura:CreateSlider({
		Name = 'Size',
		Min = 0,
		Max = 1,
		Default = 0.2,
		Decimal = 100,
		Function = function(val)
			for _, v in Particles do
				v.ParticleEmitter.Size = NumberSequence.new(val)
			end
		end,
		Darker = true,
		Visible = false
	})
	Face = Killaura:CreateToggle({Name = 'Face target'})
	Animation = Killaura:CreateToggle({
		Name = 'Custom Animation',
		Function = function(callback)
			AnimationMode.Object.Visible = callback
			AnimationTween.Object.Visible = callback
			AnimationSpeed.Object.Visible = callback
			if Killaura.Enabled then
				Killaura:Toggle()
				Killaura:Toggle()
			end
		end
	})
	local animnames = {}
	for i in anims do
		table.insert(animnames, i)
	end
	AnimationMode = Killaura:CreateDropdown({
		Name = 'Animation Mode',
		List = animnames,
		Darker = true,
		Visible = false
	})
	AnimationSpeed = Killaura:CreateSlider({
		Name = 'Animation Speed',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10,
		Darker = true,
		Visible = false
	})
	AnimationTween = Killaura:CreateToggle({
		Name = 'No Tween',
		Darker = true,
		Visible = false
	})
	Limit = Killaura:CreateToggle({
		Name = 'Limit to items',
		Function = function(callback)
			if inputService.TouchEnabled and Killaura.Enabled then
				pcall(function()
					lplr.PlayerGui.MobileUI['2'].Visible = callback
				end)
			end
		end,
		Tooltip = 'Only attacks when the sword is held'
	})
	LegitAura = Killaura:CreateToggle({
		Name = 'Swing only',
		Tooltip = 'Only attacks while swinging manually'
	})
end)

							
run(function()
	-- ProjectileAimbot, ported from catsix. Hooks the game's own launch math so the shot
	-- really flies at the target (you see it aim), instead of only changing what we send.
	local ProjectileAimbot
	local TargetPart
	local Targets
	local Sort
	local FOV
	local Distance
	local CircleColor
	local CircleTransparency
	local CircleThickness
	local CircleFilled
	local CircleObject
	local Horizontal
	local Vertical
	local AutoCharge
	local Aim = {}
	local OtherProjectiles
	local UseUmeko
	local Potions
	local Blacklist
	local MiloCheck
	local BuiltIn = {}
	local Old, Hook
	-- Predictions v2 (catsix's library). Plain prediction has no IsTrajectoryClear, so the
	-- wall check errored on every shot and the aimbot silently fell back to normal aim.
	local Prediction = vape.Libraries.predictionv2 or vape.Libraries.aimlib or prediction
	local function TrajectoryClear(...)
		if Prediction.IsTrajectoryClear then
			return Prediction.IsTrajectoryClear(...)
		end
		return true
	end
	-- Built-in settings win over the saved ones: a half charged arrow is slow and misses
	local function FullCharge()
		return BuiltIn.Enabled or AutoCharge.Enabled
	end
	local ObserveTick = setmetatable({}, {__mode = 'k'})
	-- The server rewinds targets to the moment you shot, so leading by the whole ping
	-- overshoots runners. Half the round trip covers how far behind our view of them is.
	local LatencyRead = 0
	local function UpdateLatency()
		if not Prediction.setLatency or os.clock() - LatencyRead < 0.5 then
			return
		end
		LatencyRead = os.clock()
		local ok, ms = pcall(function()
			return game:GetService('Stats').Network.ServerStatsItem['Data Ping']:GetValue()
		end)
		if ok and type(ms) == 'number' and ms > 0 then
			Prediction.setLatency(math.clamp(ms / 2000, 0, 0.15))
		end
	end
	local ArcCheck = RaycastParams.new()
	ArcCheck.FilterType = Enum.RaycastFilterType.Exclude
	-- Ground check for the target's fall, map blocks only (catsix's store.airRay)
	local AirRay = RaycastParams.new()
	AirRay.FilterType = Enum.RaycastFilterType.Include

	local TargetLimbs = {
		Torso = {'UpperTorso', 'LowerTorso'},
		['Left arm'] = {'LeftUpperArm', 'LeftLowerArm', 'LeftHand'},
		['Right arm'] = {'RightUpperArm', 'RightLowerArm', 'RightHand'},
		['Left leg'] = {'LeftUpperLeg', 'LeftLowerLeg', 'LeftFoot'},
		['Right leg'] = {'RightUpperLeg', 'RightLowerLeg', 'RightFoot'}
	}
	local LimbOrder = {'Head', 'Torso', 'Left arm', 'Right arm', 'Left leg', 'Right leg'}
	local RandomLimb = setmetatable({}, {__mode = 'k'})

	local function IsHeadshotProjectile(ItemType)
		return ItemType and (ItemType:find('headhunter', 1, true) or ItemType:find('tactical', 1, true) or store.equippedKit == 'archer')
	end

	local function IsDisguised(Ent)
		if not Ent.Player then
			return false
		end
		local ok, model = pcall(function()
			return bedwars.BlockDisguiseController:getPlayerBlockModel(Ent.Player)
		end)
		return ok and model ~= nil
	end

	local function GetTargetPart(Ent, Mode)
		if Mode == 'Random' and Ent.Character then
			local Pick = RandomLimb[Ent.Character]
			if not Pick or tick() > Pick.Clock then
				Pick = {Value = LimbOrder[math.random(1, #LimbOrder)], Clock = tick() + 1}
				RandomLimb[Ent.Character] = Pick
			end
			Mode = Pick.Value
		end
		if Mode == 'Head' then
			return (Ent.Character and Ent.Character:FindFirstChild('Head')) or Ent.Head or Ent.RootPart
		end
		local Limbs = TargetLimbs[Mode]
		if Limbs and Ent.Character then
			for _, v in Limbs do
				local Part = Ent.Character:FindFirstChild(v)
				if Part then
					return Part
				end
			end
		end
		return Ent.RootPart
	end

	local function GetMouseOrigin()
		return inputService.TouchEnabled and gameCamera.ViewportSize / 2 or inputService:GetMouseLocation()
	end

	-- Targets inside the FOV, best first. Coo's entity library has no per-candidate check,
	-- so this does catsix's EntityMouse + Check: try each in order until one can be hit.
	local function GetCandidates()
		local list = {}
		if not entitylib.isAlive then
			return list
		end
		local mouse = GetMouseOrigin()
		local selfPos = entitylib.character.RootPart.Position
		for _, v in entitylib.List do
			if not Targets.Players.Enabled and v.Player then continue end
			if not Targets.NPCs.Enabled and v.NPC then continue end
			if not v.Targetable or not v.RootPart or not v.Character then continue end
			local worldDist = (v.RootPart.Position - selfPos).Magnitude
			if worldDist > Distance.Value then continue end
			local position, vis = gameCamera:WorldToViewportPoint(v.RootPart.Position)
			if not vis then continue end
			local mag = (mouse - Vector2.new(position.X, position.Y)).Magnitude
			if mag > FOV.Value then continue end
			if entitylib.isVulnerable(v) then
				table.insert(list, {Entity = v, Magnitude = v.Target and -1 or mag, World = v.Target and -1 or worldDist})
			end
		end
		if #list > 1 then
			if Sort.Value == 'Distance' then
				-- Closest to you in the world
				table.sort(list, function(a, b)
					return a.World < b.World
				end)
			else
				-- Cursor (and any fallback): closest to your crosshair on screen
				local sorter = Sort.Value ~= 'Cursor' and sortmethods[Sort.Value]
				local ok = sorter and pcall(table.sort, list, sorter)
				if not ok then
					table.sort(list, function(a, b)
						return a.Magnitude < b.Magnitude
					end)
				end
			end
		end
		return list
	end

	ProjectileAimbot = vape.Categories.Blatant:CreateModule({
		Name = 'ProjectileAimbot',
		Function = function(callback)
			if CircleObject then
				CircleObject.Visible = callback
			end

			if callback then
				local function UpdateCircle()
					if CircleObject then
						CircleObject.Position = GetMouseOrigin()
					end
				end

				ProjectileAimbot:Clean(runService.RenderStepped:Connect(UpdateCircle))

				-- Feed the library like catsix does: watch every target (30 times a second while
				-- moving, 5 while still), and report our hits and knockback, so it learns.
				if Prediction.Observe then
					ProjectileAimbot:Clean(runService.Heartbeat:Connect(function()
						UpdateLatency()
						local LocalPosition = entitylib.isAlive and entitylib.character.RootPart.Position or nil
						local Gravity, Now = workspace.Gravity, tick()
						for _, v in entitylib.List do
							if v.Targetable and v.RootPart and v.Humanoid then
								-- Same measured speed the aim uses, so v2 learns from real movement
								local Velocity = getMeasuredVelocity(v)
								local Moving = Velocity.Magnitude > 1
								if (Now - (ObserveTick[v] or 0)) >= (Moving and 1 / 30 or 0.2) then
									ObserveTick[v] = Now
									pcall(Prediction.Observe, v.RootPart, v.RootPart.Position, Velocity, v.Humanoid.FloorMaterial == Enum.Material.Air or math.abs(Velocity.Y) > 0.5, Gravity, Moving and LocalPosition or nil, v.HipHeight, v.Jumping and 42.6 or nil)
								end
							end
						end
					end))
				end
				ProjectileAimbot:Clean(vapeEvents.EntityDamageEvent.Event:Connect(function(DamageTable)
					local Character = DamageTable.entityInstance
					if typeof(Character) ~= 'Instance' then
						return
					end
					local Root = Character:IsA('Model') and Character.PrimaryPart or Character:IsA('BasePart') and Character or nil
					if not Root then
						return
					end
					local Push = DamageTable.knockbackMultiplier
					if Prediction.markKnockback and not (Push and Push.disabled) then
						pcall(function()
							local Impulse
							if DamageTable.fromPosition then
								local Dir = bedwars.KnockbackUtil.getDirection(Root.Position, DamageTable.fromPosition)
								if Dir.Magnitude > 0 then
									Impulse = bedwars.KnockbackUtil.calculateKnockbackVelocity(Dir, 1, Push)
								end
							end
							Prediction.markKnockback(Character, Push, Impulse)
						end)
					end
					local From = DamageTable.fromEntity
					if Prediction.reportHit and (From == lplr.Character or From == lplr) then
						pcall(Prediction.reportHit, Root)
					end
				end))
				ProjectileAimbot:Clean(gameCamera:GetPropertyChangedSignal('ViewportSize'):Connect(function()
					UpdateCircle()
				end))
				if Hook then
					return
				end

				local function AimLaunchValues(self, LaunchData, WorldMeta, Origin, ShootPosition)
					local LaunchPosition = ShootPosition or self:getLaunchPosition(Origin)
					if not LaunchPosition then
						return
					end

					if LaunchData.projectile:find('splash_potion') then
						if not Potions.Enabled then
							return
						end
					elseif (not OtherProjectiles.Enabled) and not LaunchData.projectile:find('arrow') and not (UseUmeko.Enabled and LaunchData.projectile:find('^ninja_chakram')) then
						return
					end

					if table.find(Blacklist.ListEnabled or {}, ((LaunchData.projectile == 'glue_trap' or LaunchData.projectile == 'glue_projectile') and 'gloop' or LaunchData.projectile)) then
						return
					end

					local ProjectileMeta = LaunchData:getProjectileMeta()
					-- Kit overrides change speed and lifetime; apply them like the game does,
					-- or kits with faster/slower shots get aimed with the wrong numbers.
					local Overrides
					if ProjectileMeta.getProjectileOverridesFunction then
						pcall(function()
							Overrides = ProjectileMeta.getProjectileOverridesFunction(LaunchData.player)
						end)
					end
					local BaseSpeed = (Overrides and Overrides.launchVelocityOverride) or ProjectileMeta.launchVelocity or 100
					local FullLifetime = (Overrides and Overrides.lifetimeOverride) or ProjectileMeta.lifetimeSec
					local PredictLifetime = (Overrides and Overrides.predictionLifetimeOverride) or ProjectileMeta.predictionLifetimeSec
					local Lifetime = (WorldMeta and PredictLifetime or FullLifetime) or 3
					local Gravity = (ProjectileMeta.gravitationalAcceleration or 196.2) * LaunchData.gravityMultiplier
					local ProjectileSpeed = BaseSpeed * ((FullCharge() or not Aim.Enabled) and 1 or LaunchData.velocityMultiplier)
					local OffsetPosition = LaunchPosition + (LaunchData.projectile == 'owl_projectile' and Vector3.zero or LaunchData.fromPositionOffset)
					local Tool = store.hand and store.hand.tool
					local PartName = TargetPart.Value == 'Dynamic' and (IsHeadshotProjectile(Tool and Tool.Name) and 'Head' or 'RootPart') or TargetPart.Value
					local Filtered = false
					local HorizontalScale = BuiltIn.Enabled and 1 or Horizontal.Value
					local VerticalScale = BuiltIn.Enabled and 1 or Vertical.Value
					if store.map then
						AirRay.FilterDescendantsInstances = {store.map}
					end

					local function GetLaunchValues(Ent, PartName)
						local Balloons = Ent.Character:GetAttribute('InflatedBalloons')
						local PlayerGravity = workspace.Gravity

						if Balloons and Balloons > 0 then
							PlayerGravity = (workspace.Gravity * (1 - ((Balloons >= 4 and 1.2 or Balloons >= 3 and 1 or 0.975))))
						end

						if Ent.Character.PrimaryPart and Ent.Character.PrimaryPart:FindFirstChild('rbxassetid://8200754399') then
							PlayerGravity = 6
						end

						if Ent.Player and Ent.Player:GetAttribute('IsOwlTarget') then
							for _, v in collectionService:GetTagged('Owl') do
								if v:GetAttribute('Target') == Ent.Player.UserId and v:GetAttribute('Status') == 2 then
									PlayerGravity = 0
								end
							end
						end

						local AimPart = GetTargetPart(Ent, PartName)
						-- Lead with the target's measured speed. The replicated one is often zero or
						-- stale for other players and always zero for NPCs moved by CFrame, and v2
						-- only trusts the speed it's given when it matches what it sees, so a bad
						-- value made it throw away the lead it should have used.
						local Measured = getMeasuredVelocity(Ent)
						local Velocity = LaunchData.projectile == 'telepearl' and Vector3.zero or Measured
						local Airborne = (Ent.Humanoid and Ent.Humanoid.FloorMaterial == Enum.Material.Air) or math.abs(Measured.Y) > 0.5
						local AimPosition, _, TravelTime = Prediction.SolveTrajectory(OffsetPosition, ProjectileSpeed, Gravity, AimPart.Position, Velocity, PlayerGravity, Ent.HipHeight, Ent.Jumping and 42.6 or nil, AirRay, Airborne, Ent.RootPart.Position, Ent.RootPart, nil, true)
						if AimPosition and TravelTime and (HorizontalScale ~= 1 or VerticalScale ~= 1) then
							local Rise = (Velocity.Y * TravelTime) - (PlayerGravity * TravelTime * TravelTime * 0.5)
							local Lead = Vector3.new(Velocity.X * TravelTime * (HorizontalScale - 1), Rise * (VerticalScale - 1), Velocity.Z * TravelTime * (HorizontalScale - 1))
							local AdjustedPosition, _, AdjustedTime = Prediction.SolveTrajectory(OffsetPosition, ProjectileSpeed, Gravity, AimPart.Position + Lead, Velocity, PlayerGravity, Ent.HipHeight, Ent.Jumping and 42.6 or nil, AirRay, Airborne, Ent.RootPart.Position, Ent.RootPart, nil, true)
							if AdjustedPosition then
								AimPosition, TravelTime = AdjustedPosition, AdjustedTime or TravelTime
							end
						end

						if not AimPosition or not TravelTime or TravelTime > Lifetime then
							return nil
						end

						local LaunchVelocity = (AimPosition - OffsetPosition).Unit * ProjectileSpeed
						local Blocked = false
						if Targets.Walls.Enabled or BuiltIn.Enabled then
							if not Filtered then
								local IgnoreList = {gameCamera, lplr.Character}
								for _, v in entitylib.List do
									if v.Character then
										table.insert(IgnoreList, v.Character)
									end
								end
								ArcCheck.FilterDescendantsInstances = IgnoreList
								Filtered = true
							end

							if not TrajectoryClear(OffsetPosition, LaunchVelocity, Gravity, TravelTime, ArcCheck) then
								if Targets.Walls.Enabled then
									return nil
								end
								Blocked = true
							end
						end

						return {
							initialVelocity = LaunchVelocity,
							positionFrom = OffsetPosition,
							deltaT = Lifetime,
							gravitationalAcceleration = Gravity,
							drawDurationSeconds = FullCharge() and 5 or LaunchData.drawDurationSeconds
						}, Blocked
					end

					local function Use(Candidate, Values)
						-- Only real shots teach the library; WorldMeta is the aim preview, not a shot
						if not WorldMeta and Prediction.trackShot then
							pcall(Prediction.trackShot, Candidate.RootPart)
						end
						if targetinfo and targetinfo.Targets then
							targetinfo.Targets[Candidate] = tick() + 1
						end
						return Values
					end

					-- Same limits as catsix: at most 10 targets, and stop after 1.5ms once one was tried
					local Attempts, Started = 0, os.clock()
					local BlockedTarget, BlockedValues
					for _, entry in GetCandidates() do
						local Candidate = entry.Entity
						if MiloCheck.Enabled and IsDisguised(Candidate) then
							continue
						end
						if Attempts >= 10 or (Attempts > 0 and (os.clock() - Started) > 0.0015) then
							break
						end
						Attempts += 1
						-- First choice blocked: try the head, then the body, before moving on
						local Tried = {}
						for _, Name in {PartName, 'Head', 'RootPart'} do
							if Tried[Name] then continue end
							Tried[Name] = true
							local Values, Blocked = GetLaunchValues(Candidate, Name)
							if Values and not Blocked then
								return Use(Candidate, Values)
							end
							if Values and not BlockedValues then
								BlockedTarget, BlockedValues = Candidate, Values
							end
						end
					end

					-- Nobody has a clear path, so aim at the best target anyway
					if BlockedValues then
						return Use(BlockedTarget, BlockedValues)
					end
				end

				Old = bedwars.ProjectileController.calculateImportantLaunchValues
				Hook = function(self, LaunchData, WorldMeta, Origin, ShootPosition, ...)
					if ProjectileAimbot.Enabled then
						local Success, Values = pcall(AimLaunchValues, self, LaunchData, WorldMeta, Origin, ShootPosition)
						if Success and Values then
							return Values
						end
					end

					return Old(self, LaunchData, WorldMeta, Origin, ShootPosition, ...)
				end
				bedwars.ProjectileController.calculateImportantLaunchValues = Hook
			elseif Hook and bedwars.ProjectileController.calculateImportantLaunchValues == Hook then
				bedwars.ProjectileController.calculateImportantLaunchValues = Old
				Old, Hook = nil, nil
			end
		end,
		Tooltip = 'Silently adjusts your aim towards the enemy'
	})

	BuiltIn = ProjectileAimbot:CreateToggle({
		Name = 'Built-in settings',
		Default = true,
		Tooltip = 'Always shoots at full charge, uses normal prediction and picks targets you can really hit first. Turn off to use your own Auto Charge and prediction settings.'
	})
	Targets = ProjectileAimbot:CreateTargets({
		Players = true,
		Walls = true
	})
	-- Cursor first, so it's the default: aims at whoever is closest to your crosshair
	local Methods = {'Cursor', 'Distance', 'Damage'}
	for name in sortmethods do
		if not table.find(Methods, name) then
			table.insert(Methods, name)
		end
	end
	Sort = ProjectileAimbot:CreateDropdown({
		Name = 'Target mode',
		List = Methods,
		Default = 'Cursor',
		Tooltip = 'Cursor: closest to your crosshair. Distance: closest to you.'
	})
	TargetPart = ProjectileAimbot:CreateDropdown({
		Name = 'Part',
		List = {'RootPart', 'Head', 'Torso', 'Left arm', 'Right arm', 'Left leg', 'Right leg', 'Random', 'Dynamic'},
		Tooltip = 'Dynamic aims at the head with headshot-capable bows, including tactical bows and Archer, and at the body with everything else'
	})
	FOV = ProjectileAimbot:CreateSlider({
		Name = 'FOV',
		Min = 1,
		Max = 1000,
		Function = function(val)
			if CircleObject then
				CircleObject.Radius = val
			end
		end,
		Default = 1000
	})
	Distance = ProjectileAimbot:CreateSlider({
		Name = 'Distance',
		Min = 1,
		Max = 1000,
		Default = 1000,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'Maximum enemy distance from you'
	})
	ProjectileAimbot:CreateToggle({
		Name = 'Range Circle',
		Function = function(callback)
			if callback then
				CircleObject = Drawing.new('Circle')
				CircleObject.Filled = CircleFilled.Enabled
				CircleObject.Color = Color3.fromHSV(CircleColor.Hue, CircleColor.Sat, CircleColor.Value)
				CircleObject.Position = GetMouseOrigin()
				CircleObject.Radius = FOV.Value
				CircleObject.NumSides = 100
				CircleObject.Thickness = CircleThickness.Value
				CircleObject.Transparency = 1 - CircleTransparency.Value
				CircleObject.Visible = ProjectileAimbot.Enabled
			else
				pcall(function()
					CircleObject.Visible = false
					CircleObject:Remove()
				end)
				CircleObject = nil
			end
			CircleColor.Object.Visible = callback
			CircleTransparency.Object.Visible = callback
			CircleThickness.Object.Visible = callback
			CircleFilled.Object.Visible = callback
		end
	})
	CircleColor = ProjectileAimbot:CreateColorSlider({
		Name = 'Circle Color',
		Function = function(hue, sat, val)
			if CircleObject then
				CircleObject.Color = Color3.fromHSV(hue, sat, val)
			end
		end,
		Darker = true,
		Visible = false
	})
	CircleTransparency = ProjectileAimbot:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Decimal = 10,
		Function = function(val)
			if CircleObject then
				CircleObject.Transparency = 1 - val
			end
		end,
		Darker = true,
		Default = 0.5,
		Visible = false
	})
	CircleThickness = ProjectileAimbot:CreateSlider({
		Name = 'Thickness',
		Min = 1,
		Max = 10,
		Decimal = 10,
		Function = function(val)
			if CircleObject then
				CircleObject.Thickness = val
			end
		end,
		Darker = true,
		Default = 1,
		Visible = false,
		Tooltip = 'How wide the circle\'s outline is, has no effect while Circle Filled is on'
	})
	CircleFilled = ProjectileAimbot:CreateToggle({
		Name = 'Circle Filled',
		Function = function(callback)
			if CircleObject then
				CircleObject.Filled = callback
			end
		end,
		Darker = true,
		Visible = false
	})
	Horizontal = ProjectileAimbot:CreateSlider({
		Name = 'Horizontal prediction',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 100,
		Tooltip = 'Scales how far ahead of the target you aim sideways'
	})
	Vertical = ProjectileAimbot:CreateSlider({
		Name = 'Vertical prediction',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 100,
		Tooltip = 'Scales how far ahead of the target you aim while it rises or falls'
	})
	AutoCharge = ProjectileAimbot:CreateToggle({
		Name = 'Auto Charge',
		Function = function(callback)
			if Aim.Object then
				Aim.Object.Visible = callback
			end
		end,
		Default = true,
		Tooltip = 'Fully charges your bow, Allowing your projectile to deal more damage'
	})
	Aim = ProjectileAimbot:CreateToggle({
		Name = 'Aim change',
		Default = true,
		Darker = true,
		Tooltip = 'Changes your trajectory to match charge percentage.'
	})
	OtherProjectiles = ProjectileAimbot:CreateToggle({
		Name = 'Other Projectiles',
		Default = true,
		Tooltip = 'Aims everything that is not an arrow or a splash potion'
	})
	UseUmeko = ProjectileAimbot:CreateToggle({
		Name = 'Use umeko',
		Tooltip = 'Aims umeko\'s chakram even with Other Projectiles off'
	})
	Potions = ProjectileAimbot:CreateToggle({
		Name = 'Shoot pots',
		Default = true,
		Tooltip = 'Aims heal, poison and sleep splash potions, separate from Other Projectiles'
	})
	Blacklist = ProjectileAimbot:CreateTextList({
		Name = 'Blacklist',
		Default = {'telepearl'}
	})
	MiloCheck = ProjectileAimbot:CreateToggle({
		Name = 'Milo check',
		Default = true,
		Tooltip = 'Skips Milo players while they are disguised as a block'
	})
end)
	
run(function()
	local Mode
	local Value
	local WallCheck
	local AutoJump
	local AlwaysJump
	local rayCheck = cloneRaycast()
	rayCheck.RespectCanCollide = true
	
	Speed = vape.Categories.Blatant:CreateModule({
		Name = 'Speed',
		Function = function(callback)
			frictionTable.Speed = callback or nil
			updateVelocity()
			pcall(function()
				debug.setconstant(bedwars.WindWalkerController.updateSpeed, 7, callback and 'constantSpeedMultiplier' or 'moveSpeedMultiplier')
			end)
	
			if callback then
				Speed:Clean(runService.PreSimulation:Connect(function(dt)
					bedwars.StatefulEntityKnockbackController.lastImpulseTime = callback and math.huge or time()
					if entitylib.isAlive then
						if not (Fly and Fly.Enabled) and not (LongJump and LongJump.Enabled) then
							bedwars.SprintController:setSpeed(Mode.Value == 'CFrame' and 20 or Value.Value)
							if Mode.Value == 'CFrame' then
								local state = entitylib.character.Humanoid:GetState()
								if state == Enum.HumanoidStateType.Climbing then return end
			
								local root, velo = entitylib.character.RootPart, getSpeed()
								local moveDirection = AntiFallDirection or entitylib.character.Humanoid.MoveDirection
								local destination = (moveDirection * math.max(Value.Value - velo, 0) * dt)
			
								if WallCheck.Enabled then
									rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
									rayCheck.CollisionGroup = root.CollisionGroup
									local ray = workspace:Raycast(root.Position, destination, rayCheck)
									if ray then
										destination = ((ray.Position + ray.Normal) - root.Position)
									end
								end
			
								root.CFrame += destination
								root.AssemblyLinearVelocity = (moveDirection * velo) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
								if AutoJump.Enabled and (state == Enum.HumanoidStateType.Running or state == Enum.HumanoidStateType.Landed) and moveDirection ~= Vector3.zero and (Attacking or AlwaysJump.Enabled) then
									entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
								end
							end
						end
					end
				end))
			else
				bedwars.SprintController:setSpeed(bedwars.SprintController:isSprinting() and 20 or 14)
			end
		end,
		ExtraText = function()
			return 'Heatseeker'
		end,
		Tooltip = 'Increases your movement with various methods.'
	})
	Mode = Speed:CreateDropdown({
		Name = 'Method',
		List = {'Bedwars', 'CFrame'},
		Default = 'CFrame'
	})
	Value = Speed:CreateSlider({
		Name = 'Speed',
		Min = 1,
		Max = 23,
		Default = 23,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	WallCheck = Speed:CreateToggle({
		Name = 'Wall Check',
		Default = true
	})
	AutoJump = Speed:CreateToggle({
		Name = 'AutoJump',
		Function = function(callback)
			AlwaysJump.Object.Visible = callback
		end
	})
	AlwaysJump = Speed:CreateToggle({
		Name = 'Always Jump',
		Visible = false,
		Darker = true
	})
end)
	
run(function()
	local BedESP
	local Reference = {}
	local Folder = Instance.new('Folder')
	Folder.Parent = vape.gui
	
	local function Added(bed)
		if not BedESP.Enabled then return end
		local BedFolder = Instance.new('Folder')
		BedFolder.Parent = Folder
		Reference[bed] = BedFolder
		local parts = bed:GetChildren()
		table.sort(parts, function(a, b)
			return a.Name > b.Name
		end)
	
		for _, part in parts do
			if part:IsA('BasePart') and part.Name ~= 'Blanket' then
				local handle = Instance.new('BoxHandleAdornment')
				handle.Size = part.Size + Vector3.new(.01, .01, .01)
				handle.AlwaysOnTop = true
				handle.ZIndex = 2
				handle.Visible = true
				handle.Adornee = part
				handle.Color3 = part.Color
				if part.Name == 'Legs' then
					handle.Color3 = Color3.fromRGB(167, 112, 64)
					handle.Size = part.Size + Vector3.new(.01, -1, .01)
					handle.CFrame = CFrame.new(0, -0.4, 0)
					handle.ZIndex = 0
				end
				handle.Parent = BedFolder
			end
		end
	
		table.clear(parts)
	end
	
	BedESP = vape.Categories.Render:CreateModule({
		Name = 'BedESP',
		Function = function(callback)
			if callback then
				BedESP:Clean(collectionService:GetInstanceAddedSignal('bed'):Connect(function(bed)
					task.delay(0.2, Added, bed)
				end))
				BedESP:Clean(collectionService:GetInstanceRemovedSignal('bed'):Connect(function(bed)
					if Reference[bed] then
						Reference[bed]:Destroy()
						Reference[bed] = nil
					end
				end))
				for _, bed in collectionService:GetTagged('bed') do
					Added(bed)
				end
			else
				Folder:ClearAllChildren()
				table.clear(Reference)
			end
		end,
		Tooltip = 'Render Beds through walls'
	})
end)
	
run(function()
	local Health
	
	Health = vape.Categories.Render:CreateModule({
		Name = 'Health',
		Function = function(callback)
			if callback then
				local label = Instance.new('TextLabel')
				label.Size = UDim2.fromOffset(100, 20)
				label.Position = UDim2.new(0.5, 6, 0.5, 30)
				label.BackgroundTransparency = 1
				label.AnchorPoint = Vector2.new(0.5, 0)
				label.Text = entitylib.isAlive and math.round(lplr.Character:GetAttribute('Health'))..' ❤️' or ''
				label.TextColor3 = entitylib.isAlive and Color3.fromHSV((lplr.Character:GetAttribute('Health') / lplr.Character:GetAttribute('MaxHealth')) / 2.8, 0.86, 1) or Color3.new()
				label.TextSize = 18
				label.Font = Enum.Font.Arial
				label.Parent = vape.gui
				Health:Clean(label)
				Health:Clean(vapeEvents.AttributeChanged.Event:Connect(function()
					label.Text = entitylib.isAlive and math.round(lplr.Character:GetAttribute('Health'))..' ❤️' or ''
					label.TextColor3 = entitylib.isAlive and Color3.fromHSV((lplr.Character:GetAttribute('Health') / lplr.Character:GetAttribute('MaxHealth')) / 2.8, 0.86, 1) or Color3.new()
				end))
			end
		end,
		Tooltip = 'Displays your health in the center of your screen.'
	})
end)
	
run(function()
	local KitESP
	local Background
	local Color = {}
	local Reference = {}
	local Folder = Instance.new('Folder')
	Folder.Parent = vape.gui
	
	local ESPKits = {
		alchemist = {'alchemist_ingedients', 'wild_flower'},
		beekeeper = {'bee', 'bee'},
		bigman = {'treeOrb', 'natures_essence_1'},
		ghost_catcher = {'ghost', 'ghost_orb'},
		metal_detector = {'hidden-metal', 'iron'},
		sheep_herder = {'SheepModel', 'purple_hay_bale'},
		sorcerer = {'alchemy_crystal', 'wild_flower'},
		star_collector = {'stars', 'crit_star'}
	}
	
	local function Added(v, icon)
		local billboard = Instance.new('BillboardGui')
		billboard.Parent = Folder
		billboard.Name = icon
		billboard.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
		billboard.Size = UDim2.fromOffset(36, 36)
		billboard.AlwaysOnTop = true
		billboard.ClipsDescendants = false
		billboard.Adornee = v
		local blur = addBlur(billboard)
		blur.Visible = Background.Enabled
		local image = Instance.new('ImageLabel')
		image.Size = UDim2.fromOffset(36, 36)
		image.Position = UDim2.fromScale(0.5, 0.5)
		image.AnchorPoint = Vector2.new(0.5, 0.5)
		image.BackgroundColor3 = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		image.BackgroundTransparency = 1 - (Background.Enabled and Color.Opacity or 0)
		image.BorderSizePixel = 0
		image.Image = bedwars.getIcon({itemType = icon}, true)
		image.Parent = billboard
		local uicorner = Instance.new('UICorner')
		uicorner.CornerRadius = UDim.new(0, 4)
		uicorner.Parent = image
		Reference[v] = billboard
	end
	
	local function addKit(tag, icon)
		KitESP:Clean(collectionService:GetInstanceAddedSignal(tag):Connect(function(v)
			Added(v.PrimaryPart, icon)
		end))
		KitESP:Clean(collectionService:GetInstanceRemovedSignal(tag):Connect(function(v)
			if Reference[v.PrimaryPart] then
				Reference[v.PrimaryPart]:Destroy()
				Reference[v.PrimaryPart] = nil
			end
		end))
		for _, v in collectionService:GetTagged(tag) do
			Added(v.PrimaryPart, icon)
		end
	end
	
	KitESP = vape.Categories.Render:CreateModule({
		Name = 'KitESP',
		Function = function(callback)
			if callback then
				repeat task.wait() until store.equippedKit ~= '' or (not KitESP.Enabled)
				local kit = KitESP.Enabled and ESPKits[store.equippedKit] or nil
				if kit then
					addKit(kit[1], kit[2])
				end
			else
				Folder:ClearAllChildren()
				table.clear(Reference)
			end
		end,
		Tooltip = 'ESP for certain kit related objects'
	})
	Background = KitESP:CreateToggle({
		Name = 'Background',
		Function = function(callback)
			if Color.Object then Color.Object.Visible = callback end
			for _, v in Reference do
				v.ImageLabel.BackgroundTransparency = 1 - (callback and Color.Opacity or 0)
				v.Blur.Visible = callback
			end
		end,
		Default = true
	})
	Color = KitESP:CreateColorSlider({
		Name = 'Background Color',
		DefaultValue = 0,
		DefaultOpacity = 0.5,
		Function = function(hue, sat, val, opacity)
			for _, v in Reference do
				v.ImageLabel.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
				v.ImageLabel.BackgroundTransparency = 1 - opacity
			end
		end,
		Darker = true
	})
end)
	
run(function()
	local NameTags
	local Targets
	local Color
	local Background
	local DisplayName
	local Health
	local Distance
	local Rank
	local Enchant
	local Equipment
	local DrawingToggle
	local Scale
	local FontOption
	local Teammates
	local DistanceCheck
	local DistanceLimit
	local Strings, Sizes, Reference = {}, {}, {}
	local Folder = Instance.new('Folder')
	Folder.Parent = vape.gui
	local methodused

	local function getCachedAsyncValue(cache, player)
		local entry = cache and cache[player]
		if not entry or type(entry.async) ~= 'function' then
			return nil
		end

		local success, value = pcall(entry.async, entry)
		return success and value or nil
	end
	
	local Added = {
		Normal = function(ent)
			if not Targets.Players.Enabled and ent.Player then return end
			if not Targets.NPCs.Enabled and ent.NPC then return end
			if Teammates.Enabled and (not ent.Targetable) and (not ent.Friend) then return end
	
			local nametag = Instance.new('TextLabel')
			Strings[ent] = ent.Player and whitelist:tag(ent.Player, true, true)..(DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name) or ent.Character.Name
	
			if Health.Enabled then
				local healthColor = Color3.fromHSV(math.clamp(ent.Health / ent.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
				Strings[ent] = Strings[ent]..' <font color="rgb('..tostring(math.floor(healthColor.R * 255))..','..tostring(math.floor(healthColor.G * 255))..','..tostring(math.floor(healthColor.B * 255))..')">'..math.round(ent.Health)..'</font>'
			end
	
			if Distance.Enabled then
				Strings[ent] = '<font color="rgb(85, 255, 85)">[</font><font color="rgb(255, 255, 255)">%s</font><font color="rgb(85, 255, 85)">]</font> '..Strings[ent]
			end

		nametag.TextSize = 14 * Scale.Value
		nametag.FontFace = FontOption.Value
		local textSize = getfontsize(removeTags(Strings[ent]), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
	
			if Equipment.Enabled then
				for i, v in {'Hand', 'Helmet', 'Chestplate', 'Boots', 'Kit'} do
					local Icon = Instance.new('ImageLabel')
					Icon.Name = v
					Icon.Size = UDim2.fromOffset(30, 30)
					Icon.Position = UDim2.fromOffset(-60 + (i * 30), -30)
					Icon.BackgroundTransparency = 1
					Icon.Image = ''
					Icon.Parent = nametag
				end
			end
	
			task.spawn(function()
				if Rank.Enabled and ent.Player then
					-- The rank loads from the server a moment after the tag is made, so keep
					-- checking until it resolves instead of giving up on the first (empty) read
					local rank, rankMeta
					for _ = 1, 40 do
						rank = getCachedAsyncValue(store.rank, ent.Player)
						rankMeta = rank and bedwars.RankMeta and bedwars.RankMeta[rank]
						if rankMeta and rankMeta.image then break end
						task.wait(0.1)
					end
					if not rankMeta or not rankMeta.image then return end
					if not nametag or not nametag.Parent then return end
					local Icon = Instance.new('ImageLabel')
					Icon.Name = 'RankIcon'
					Icon.Size = UDim2.fromOffset(30, 30)
					Icon.Position = UDim2.fromOffset(textSize.X + 10, -4)
					Icon.BackgroundTransparency = 1
					Icon.Image = rankMeta.image
					Icon.Parent = nametag
				end
			end)
	
			task.spawn(function()
				if Enchant.Enabled and ent.Player then
				local enchant = getCachedAsyncValue(store.enchants, ent.Player)
				if not enchant then return end
					local Icon = Instance.new('ImageLabel')
					Icon.Name = 'EnchantIcon'
					Icon.Size = UDim2.fromOffset(30, 30)
					Icon.Position = UDim2.fromOffset(-30, -4)
					Icon.BackgroundTransparency = 1
				Icon.Image = enchant
					Icon.Parent = nametag
				end
			end)
	
			nametag.Name = ent.Player and ent.Player.Name or ent.Character.Name
		nametag.Size = UDim2.fromOffset(textSize.X + 8, textSize.Y + 7)
			nametag.AnchorPoint = Vector2.new(0.5, 1)
			nametag.BackgroundColor3 = Color3.new()
			nametag.BackgroundTransparency = Background.Value
			nametag.BorderSizePixel = 0
			nametag.Visible = false
			nametag.Text = Strings[ent]
			nametag.TextColor3 = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			nametag.RichText = true
			nametag.Parent = Folder
			Reference[ent] = nametag
		end,
		Drawing = function(ent)
			if not Targets.Players.Enabled and ent.Player then return end
			if not Targets.NPCs.Enabled and ent.NPC then return end
			if Teammates.Enabled and (not ent.Targetable) and (not ent.Friend) then return end
	
			local nametag = {}
			nametag.BG = Drawing.new('Square')
			nametag.BG.Filled = true
			nametag.BG.Transparency = 1 - Background.Value
			nametag.BG.Color = Color3.new()
			nametag.BG.ZIndex = 1
			nametag.Text = Drawing.new('Text')
			nametag.Text.Size = 15 * Scale.Value
			nametag.Text.Font = 0
			nametag.Text.ZIndex = 2
			Strings[ent] = ent.Player and whitelist:tag(ent.Player, true)..(DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name) or ent.Character.Name
	
			if Health.Enabled then
				Strings[ent] = Strings[ent]..' '..math.round(ent.Health)
			end
	
			if Distance.Enabled then
				Strings[ent] = '[%s] '..Strings[ent]
			end
	
			nametag.Text.Text = Strings[ent]
			nametag.Text.Color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
			Reference[ent] = nametag
		end
	}
	
	local Removed = {
		Normal = function(ent)
			local v = Reference[ent]
			if v then
				Reference[ent] = nil
				Strings[ent] = nil
				Sizes[ent] = nil
				v:Destroy()
			end
		end,
		Drawing = function(ent)
			local v = Reference[ent]
			if v then
				Reference[ent] = nil
				Strings[ent] = nil
				Sizes[ent] = nil
				for _, obj in v do
					pcall(function()
						obj.Visible = false
						obj:Remove()
					end)
				end
			end
		end
	}
	
	local Updated = {
		Normal = function(ent)
			local nametag = Reference[ent]
			if nametag then
				Sizes[ent] = nil
				Strings[ent] = ent.Player and whitelist:tag(ent.Player, true, true)..(DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name) or ent.Character.Name
	
				if Health.Enabled then
					local healthColor = Color3.fromHSV(math.clamp(ent.Health / ent.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
					Strings[ent] = Strings[ent]..' <font color="rgb('..tostring(math.floor(healthColor.R * 255))..','..tostring(math.floor(healthColor.G * 255))..','..tostring(math.floor(healthColor.B * 255))..')">'..math.round(ent.Health)..'</font>'
				end
	
				if Distance.Enabled then
					Strings[ent] = '<font color="rgb(85, 255, 85)">[</font><font color="rgb(255, 255, 255)">%s</font><font color="rgb(85, 255, 85)">]</font> '..Strings[ent]
				end
	
				if Equipment.Enabled and ent.Player then
					-- Read worn gear straight off the character by slot (0 helmet, 1 chest, 2 boots).
					-- The inventory list packs worn pieces together, so reading it by position
					-- showed the wrong armor when someone wasn't wearing a full set.
					local char = ent.Character
					local function gear(name)
						local v = char and (char:FindFirstChild('Public'..name) or char:FindFirstChild(name))
						local item = v and v.Value
						return {itemType = item and item.Name or ''}
					end
					local kit = ent.Player:GetAttribute('PlayingAsKits')
					local kitMeta = kit and kit ~= 'none' and bedwars.BedwarsKitMeta[kit]
					nametag.Hand.Image = bedwars.getIcon(gear('HandInvItem'), true)
					nametag.Helmet.Image = bedwars.getIcon(gear('ArmorInvItem_0'), true)
					nametag.Chestplate.Image = bedwars.getIcon(gear('ArmorInvItem_1'), true)
					nametag.Boots.Image = bedwars.getIcon(gear('ArmorInvItem_2'), true)
					nametag.Kit.Image = kitMeta and kitMeta.renderImage or ''
				end
				
				if Enchant.Enabled and nametag:FindFirstChild('EnchantIcon') then
				nametag.EnchantIcon.Image = getCachedAsyncValue(store.enchants, ent.Player) or ''
				end
	
				local size = getfontsize(removeTags(Strings[ent]), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
				nametag.Size = UDim2.fromOffset(size.X + 8, size.Y + 7)
				nametag.Text = Strings[ent]
			end
		end,
		Drawing = function(ent)
			local nametag = Reference[ent]
			if nametag then
				if vape.ThreadFix then
					setthreadidentity(8)
				end
				Sizes[ent] = nil
				Strings[ent] = ent.Player and whitelist:tag(ent.Player, true)..(DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name) or ent.Character.Name
	
				if Health.Enabled then
					Strings[ent] = Strings[ent]..' '..math.round(ent.Health)
				end
	
				if Distance.Enabled then
					Strings[ent] = '[%s] '..Strings[ent]
					nametag.Text.Text = entitylib.isAlive and string.format(Strings[ent], math.floor((entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude)) or Strings[ent]
				else
					nametag.Text.Text = Strings[ent]
				end
	
				nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
				nametag.Text.Color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			end
		end
	}
	
	local ColorFunc = {
		Normal = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			for i, v in Reference do
				v.TextColor3 = entitylib.getEntityColor(i) or color
			end
		end,
		Drawing = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			for i, v in Reference do
				v.Text.Color = entitylib.getEntityColor(i) or color
			end
		end
	}
	
	local Loop = {
		Normal = function()
			for ent, nametag in Reference do
				if DistanceCheck.Enabled then
					local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude or math.huge
					if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
						nametag.Visible = false
						continue
					end
				end
	
				local headPos, headVis = gameCamera:WorldToViewportPoint(ent.RootPart.Position + Vector3.new(0, ent.HipHeight + 1, 0))
				nametag.Visible = headVis
				if not headVis then
					continue
				end
	
				if Distance.Enabled then
					local mag = entitylib.isAlive and math.floor((entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude) or 0
					if Sizes[ent] ~= mag then
						nametag.Text = string.format(Strings[ent], mag)
						local ize = getfontsize(removeTags(nametag.Text), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
						nametag.Size = UDim2.fromOffset(ize.X + 8, ize.Y + 7)
						Sizes[ent] = mag
					end
				end
				nametag.Position = UDim2.fromOffset(headPos.X, headPos.Y)
			end
		end,
		Drawing = function()
			for ent, nametag in Reference do
				if DistanceCheck.Enabled then
					local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude or math.huge
					if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
						nametag.Text.Visible = false
						nametag.BG.Visible = false
						continue
					end
				end
	
				local headPos, headVis = gameCamera:WorldToViewportPoint(ent.RootPart.Position + Vector3.new(0, ent.HipHeight + 1, 0))
				nametag.Text.Visible = headVis
				nametag.BG.Visible = headVis
				if not headVis then
					continue
				end
	
				if Distance.Enabled then
					local mag = entitylib.isAlive and math.floor((entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude) or 0
					if Sizes[ent] ~= mag then
						nametag.Text.Text = string.format(Strings[ent], mag)
						nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
						Sizes[ent] = mag
					end
				end
				nametag.BG.Position = Vector2.new(headPos.X - (nametag.BG.Size.X / 2), headPos.Y - nametag.BG.Size.Y)
				nametag.Text.Position = nametag.BG.Position + Vector2.new(4, 3)
			end
		end
	}
	
	NameTags = vape.Categories.Render:CreateModule({
		Name = 'NameTags',
		Function = function(callback)
			if callback then
				methodused = DrawingToggle.Enabled and 'Drawing' or 'Normal'
				if Removed[methodused] then
					NameTags:Clean(entitylib.Events.EntityRemoved:Connect(Removed[methodused]))
				end
				if Added[methodused] then
					for _, v in entitylib.List do
						if Reference[v] then
							Removed[methodused](v)
						end
						Added[methodused](v)
					end
					NameTags:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
						if Reference[ent] then
							Removed[methodused](ent)
						end
						Added[methodused](ent)
					end))
				end
				if Updated[methodused] then
					NameTags:Clean(entitylib.Events.EntityUpdated:Connect(Updated[methodused]))
					for _, v in entitylib.List do
						Updated[methodused](v)
					end
				end
				if ColorFunc[methodused] then
					NameTags:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
						ColorFunc[methodused](Color.Hue, Color.Sat, Color.Value)
					end))
				end
			if Loop[methodused] then
				-- Position on every rendered frame with no throttle, so the tag sticks to the
				-- player smoothly instead of updating at 20Hz and jittering as you move.
				NameTags:Clean(runService.RenderStepped:Connect(function()
					Loop[methodused]()
				end))
				end
			else
				if Removed[methodused] then
					for i in Reference do
						Removed[methodused](i)
					end
				end
			end
		end,
		Tooltip = 'Renders nametags on entities through walls.'
	})
	Targets = NameTags:CreateTargets({
		Players = true,
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	FontOption = NameTags:CreateFont({
		Name = 'Font',
		Blacklist = 'Arial',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Color = NameTags:CreateColorSlider({
		Name = 'Player Color',
		Function = function(hue, sat, val)
			if NameTags.Enabled and ColorFunc[methodused] then
				ColorFunc[methodused](hue, sat, val)
			end
		end
	})
	Scale = NameTags:CreateSlider({
		Name = 'Scale',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = 1,
		Min = 0.1,
		Max = 1.5,
		Decimal = 10
	})
	Background = NameTags:CreateSlider({
		Name = 'Transparency',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = 0.5,
		Min = 0,
		Max = 1,
		Decimal = 10
	})
	Health = NameTags:CreateToggle({
		Name = 'Health',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Distance = NameTags:CreateToggle({
		Name = 'Distance',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Equipment = NameTags:CreateToggle({
		Name = 'Equipment',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Enchant = NameTags:CreateToggle({
		Name = 'Show Enchant',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Rank = NameTags:CreateToggle({
		Name = 'Show Rank',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	DisplayName = NameTags:CreateToggle({
		Name = 'Use Displayname',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = true
	})
	Teammates = NameTags:CreateToggle({
		Name = 'Priority Only',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = true
	})
	DrawingToggle = NameTags:CreateToggle({
		Name = 'Drawing',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
	})
	DistanceCheck = NameTags:CreateToggle({
		Name = 'Distance Check',
		Function = function(callback)
			DistanceLimit.Object.Visible = callback
		end
	})
	DistanceLimit = NameTags:CreateTwoSlider({
		Name = 'Player Distance',
		Min = 0,
		Max = 256,
		DefaultMin = 0,
		DefaultMax = 64,
		Darker = true,
		Visible = false
	})
end)

run(function()
	local NameTags
	local Targets
	local Color
	local Background
	local DisplayName
	local Health
	local Distance
	local Rank
	local Enchant
	local Equipment
	local DrawingToggle
	local Scale
	local FontOption
	local Teammates
	local DistanceCheck
	local DistanceLimit
	local Strings, Sizes, Reference = {}, {}, {}
	local Folder = Instance.new('Folder')
	Folder.Parent = vape.gui
	local methodused
	
	-- BedWars may leave a defeated character tagged as an entity for a short time.
	-- Do not keep rendering its last screen position while we wait for EntityRemoved.
	local function isNametagActive(ent)
		return ent
			and ent.Character and ent.Character.Parent
			and ent.RootPart and ent.RootPart.Parent
			and (ent.Health == nil or ent.Health > 0)
	end

	local function getNametagWorldPosition(ent)
		local head = ent and ent.Character and ent.Character:FindFirstChild('Head')
		if head then
			return head.Position + Vector3.new(0, 0.35, 0)
		end
		return ent.RootPart.Position + Vector3.new(0, ent.HipHeight + 1, 0)
	end

		local function getCachedAsyncValue(cache, player)
			local entry = cache and cache[player]
			if not entry or type(entry.async) ~= 'function' then
				return nil
			end

			local success, value = pcall(entry.async, entry)
			return success and value or nil
		end
	
	local Added = {
		Normal = function(ent)
			if not isNametagActive(ent) then return end
			if not Targets.Players.Enabled and ent.Player then return end
			if not Targets.NPCs.Enabled and ent.NPC then return end
			if Teammates.Enabled and (not ent.Targetable) and (not ent.Friend) then return end
	
			local nametag = Instance.new('TextLabel')
			Strings[ent] = ent.Player and whitelist:tag(ent.Player, true, true)..(DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name) or ent.Character.Name
	
			if Health.Enabled then
				local healthColor = Color3.fromHSV(math.clamp(ent.Health / ent.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
				Strings[ent] = Strings[ent]..' <font color="rgb('..tostring(math.floor(healthColor.R * 255))..','..tostring(math.floor(healthColor.G * 255))..','..tostring(math.floor(healthColor.B * 255))..')">'..math.round(ent.Health)..'</font>'
			end
	
			if Distance.Enabled then
				Strings[ent] = '<font color="rgb(85, 255, 85)">[</font><font color="rgb(255, 255, 255)">%s</font><font color="rgb(85, 255, 85)">]</font> '..Strings[ent]
			end

			nametag.TextSize = 14 * Scale.Value
			nametag.FontFace = FontOption.Value
			local textSize = getfontsize(removeTags(Strings[ent]), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
	
			if Equipment.Enabled then
				for i, v in {'Hand', 'Helmet', 'Chestplate', 'Boots', 'Kit'} do
					local Icon = Instance.new('ImageLabel')
					Icon.Name = v
					Icon.Size = UDim2.fromOffset(30, 30)
					Icon.Position = UDim2.fromOffset(-60 + (i * 30), -30)
					Icon.BackgroundTransparency = 1
					Icon.Image = ''
					Icon.Parent = nametag
				end
			end
	
			task.spawn(function()
				if Rank.Enabled and ent.Player then
					-- The rank loads from the server a moment after the tag is made, so keep
					-- checking until it resolves instead of giving up on the first (empty) read
					local rank, rankMeta
					for _ = 1, 40 do
						rank = getCachedAsyncValue(store.rank, ent.Player)
						rankMeta = rank and bedwars.RankMeta and bedwars.RankMeta[rank]
						if rankMeta and rankMeta.image then break end
						task.wait(0.1)
					end
					if not rankMeta or not rankMeta.image then return end
					if not nametag or not nametag.Parent then return end
					local Icon = Instance.new('ImageLabel')
					Icon.Name = 'RankIcon'
					Icon.Size = UDim2.fromOffset(30, 30)
					Icon.Position = UDim2.fromOffset(textSize.X + 10, -4)
					Icon.BackgroundTransparency = 1
					Icon.Image = rankMeta.image
					Icon.Parent = nametag
				end
			end)
	
			task.spawn(function()
				if Enchant.Enabled and ent.Player then
					local enchant = getCachedAsyncValue(store.enchants, ent.Player)
					if not enchant then return end
					local Icon = Instance.new('ImageLabel')
					Icon.Name = 'EnchantIcon'
					Icon.Size = UDim2.fromOffset(30, 30)
					Icon.Position = UDim2.fromOffset(-30, -4)
					Icon.BackgroundTransparency = 1
					Icon.Image = enchant
					Icon.Parent = nametag
				end
			end)
	
			nametag.Name = ent.Player and ent.Player.Name or ent.Character.Name
			nametag.Size = UDim2.fromOffset(textSize.X + 8, textSize.Y + 7)
			nametag.AnchorPoint = Vector2.new(0.5, 1)
			nametag.BackgroundColor3 = Color3.new()
			nametag.BackgroundTransparency = Background.Value
			nametag.BorderSizePixel = 0
			nametag.Visible = false
			nametag.Text = Strings[ent]
			nametag.TextColor3 = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			nametag.RichText = true
			nametag.Parent = Folder
			Reference[ent] = nametag
		end,
		Drawing = function(ent)
			if not isNametagActive(ent) then return end
			if not Targets.Players.Enabled and ent.Player then return end
			if not Targets.NPCs.Enabled and ent.NPC then return end
			if Teammates.Enabled and (not ent.Targetable) and (not ent.Friend) then return end
	
			local nametag = {}
			nametag.BG = Drawing.new('Square')
			nametag.BG.Filled = true
			nametag.BG.Transparency = 1 - Background.Value
			nametag.BG.Color = Color3.new()
			nametag.BG.ZIndex = 1
			nametag.Text = Drawing.new('Text')
			nametag.Text.Size = 15 * Scale.Value
			nametag.Text.Font = 0
			nametag.Text.ZIndex = 2
			Strings[ent] = ent.Player and whitelist:tag(ent.Player, true)..(DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name) or ent.Character.Name
	
			if Health.Enabled then
				Strings[ent] = Strings[ent]..' '..math.round(ent.Health)
			end
	
			if Distance.Enabled then
				Strings[ent] = '[%s] '..Strings[ent]
			end
	
			nametag.Text.Text = Strings[ent]
			nametag.Text.Color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
			Reference[ent] = nametag
		end
	}
	
	local Removed = {
		Normal = function(ent)
			local v = Reference[ent]
			if v then
				Reference[ent] = nil
				Strings[ent] = nil
				Sizes[ent] = nil
				v:Destroy()
			end
		end,
		Drawing = function(ent)
			local v = Reference[ent]
			if v then
				Reference[ent] = nil
				Strings[ent] = nil
				Sizes[ent] = nil
				for _, obj in v do
					pcall(function()
						obj.Visible = false
						obj:Remove()
					end)
				end
			end
		end
	}
	
	local Updated = {
		Normal = function(ent)
			local nametag = Reference[ent]
			if not nametag and isNametagActive(ent) then
				Added.Normal(ent)
				nametag = Reference[ent]
			end
			if nametag then
				Sizes[ent] = nil
				Strings[ent] = ent.Player and whitelist:tag(ent.Player, true, true)..(DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name) or ent.Character.Name
	
				if Health.Enabled then
					local healthColor = Color3.fromHSV(math.clamp(ent.Health / ent.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
					Strings[ent] = Strings[ent]..' <font color="rgb('..tostring(math.floor(healthColor.R * 255))..','..tostring(math.floor(healthColor.G * 255))..','..tostring(math.floor(healthColor.B * 255))..')">'..math.round(ent.Health)..'</font>'
				end
	
				if Distance.Enabled then
					Strings[ent] = '<font color="rgb(85, 255, 85)">[</font><font color="rgb(255, 255, 255)">%s</font><font color="rgb(85, 255, 85)">]</font> '..Strings[ent]
				end
	
				if Equipment.Enabled and ent.Player then
					-- Read worn gear straight off the character by slot (0 helmet, 1 chest, 2 boots).
					-- The inventory list packs worn pieces together, so reading it by position
					-- showed the wrong armor when someone wasn't wearing a full set.
					local char = ent.Character
					local function gear(name)
						local v = char and (char:FindFirstChild('Public'..name) or char:FindFirstChild(name))
						local item = v and v.Value
						return {itemType = item and item.Name or ''}
					end
					local kit = ent.Player:GetAttribute('PlayingAsKits')
					local kitMeta = kit and kit ~= 'none' and bedwars.BedwarsKitMeta[kit]
					nametag.Hand.Image = bedwars.getIcon(gear('HandInvItem'), true)
					nametag.Helmet.Image = bedwars.getIcon(gear('ArmorInvItem_0'), true)
					nametag.Chestplate.Image = bedwars.getIcon(gear('ArmorInvItem_1'), true)
					nametag.Boots.Image = bedwars.getIcon(gear('ArmorInvItem_2'), true)
					nametag.Kit.Image = kitMeta and kitMeta.renderImage or ''
				end
				
				if Enchant.Enabled and nametag:FindFirstChild('EnchantIcon') then
						nametag.EnchantIcon.Image = getCachedAsyncValue(store.enchants, ent.Player) or ''
				end
	
				local size = getfontsize(removeTags(Strings[ent]), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
				nametag.Size = UDim2.fromOffset(size.X + 8, size.Y + 7)
				nametag.Text = Strings[ent]
			end
		end,
		Drawing = function(ent)
			local nametag = Reference[ent]
			if not nametag and isNametagActive(ent) then
				Added.Drawing(ent)
				nametag = Reference[ent]
			end
			if nametag then
				if vape.ThreadFix then
					setthreadidentity(8)
				end
				Sizes[ent] = nil
				Strings[ent] = ent.Player and whitelist:tag(ent.Player, true)..(DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name) or ent.Character.Name
	
				if Health.Enabled then
					Strings[ent] = Strings[ent]..' '..math.round(ent.Health)
				end
	
				if Distance.Enabled then
					Strings[ent] = '[%s] '..Strings[ent]
					nametag.Text.Text = entitylib.isAlive and string.format(Strings[ent], math.floor((entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude)) or Strings[ent]
				else
					nametag.Text.Text = Strings[ent]
				end
	
				nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
				nametag.Text.Color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			end
		end
	}
	
	local ColorFunc = {
		Normal = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			for i, v in Reference do
				v.TextColor3 = entitylib.getEntityColor(i) or color
			end
		end,
		Drawing = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			for i, v in Reference do
				v.Text.Color = entitylib.getEntityColor(i) or color
			end
		end
	}
	
	local Loop = {
		Normal = function()
			for ent, nametag in Reference do
				if not isNametagActive(ent) then
					Removed.Normal(ent)
					continue
				end
				if DistanceCheck.Enabled then
					local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude or math.huge
					if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
						nametag.Visible = false
						continue
					end
				end
	
				local headPos, headVis = gameCamera:WorldToViewportPoint(getNametagWorldPosition(ent))
				nametag.Visible = headVis
				if not headVis then
					continue
				end
	
				if Distance.Enabled then
					local mag = entitylib.isAlive and math.floor((entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude) or 0
					if Sizes[ent] ~= mag then
						nametag.Text = string.format(Strings[ent], mag)
						local ize = getfontsize(removeTags(nametag.Text), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
						nametag.Size = UDim2.fromOffset(ize.X + 8, ize.Y + 7)
						Sizes[ent] = mag
					end
				end
				nametag.Position = UDim2.fromOffset(headPos.X, headPos.Y)
			end
		end,
		Drawing = function()
			for ent, nametag in Reference do
				if not isNametagActive(ent) then
					Removed.Drawing(ent)
					continue
				end
				if DistanceCheck.Enabled then
					local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude or math.huge
					if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
						nametag.Text.Visible = false
						nametag.BG.Visible = false
						continue
					end
				end
	
				local headPos, headVis = gameCamera:WorldToViewportPoint(getNametagWorldPosition(ent))
				nametag.Text.Visible = headVis
				nametag.BG.Visible = headVis
				if not headVis then
					continue
				end
	
				if Distance.Enabled then
					local mag = entitylib.isAlive and math.floor((entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude) or 0
					if Sizes[ent] ~= mag then
						nametag.Text.Text = string.format(Strings[ent], mag)
						nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
						Sizes[ent] = mag
					end
				end
				nametag.BG.Position = Vector2.new(headPos.X - (nametag.BG.Size.X / 2), headPos.Y - nametag.BG.Size.Y)
				nametag.Text.Position = nametag.BG.Position + Vector2.new(4, 3)
			end
		end
	}
	
	NameTags = vape.Categories.Render:CreateModule({
		Name = 'NameTagsTestNew',
		Function = function(callback)
			if callback then
				methodused = DrawingToggle.Enabled and 'Drawing' or 'Normal'
				if Removed[methodused] then
					NameTags:Clean(entitylib.Events.EntityRemoved:Connect(Removed[methodused]))
				end
				if Added[methodused] then
					for _, v in entitylib.List do
						if Reference[v] then
							Removed[methodused](v)
						end
						Added[methodused](v)
					end
					NameTags:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
						if Reference[ent] then
							Removed[methodused](ent)
						end
						Added[methodused](ent)
					end))
				end
				if Updated[methodused] then
					NameTags:Clean(entitylib.Events.EntityUpdated:Connect(Updated[methodused]))
					for _, v in entitylib.List do
						Updated[methodused](v)
					end
				end
				if ColorFunc[methodused] then
					NameTags:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
						ColorFunc[methodused](Color.Hue, Color.Sat, Color.Value)
					end))
				end
			if Loop[methodused] then
				-- Position on every rendered frame with no throttle, so the tag sticks to the
				-- player smoothly instead of updating at 20Hz and jittering as you move.
				NameTags:Clean(runService.RenderStepped:Connect(function()
					Loop[methodused]()
				end))
				end
			else
				if Removed[methodused] then
					for i in Reference do
						Removed[methodused](i)
					end
				end
			end
		end,
		Tooltip = 'Renders nametags on entities through walls.'
	})
	Targets = NameTags:CreateTargets({
		Players = true,
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	FontOption = NameTags:CreateFont({
		Name = 'Font',
		Blacklist = 'Arial',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Color = NameTags:CreateColorSlider({
		Name = 'Player Color',
		Function = function(hue, sat, val)
			if NameTags.Enabled and ColorFunc[methodused] then
				ColorFunc[methodused](hue, sat, val)
			end
		end
	})
	Scale = NameTags:CreateSlider({
		Name = 'Scale',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = 1,
		Min = 0.1,
		Max = 1.5,
		Decimal = 10
	})
	Background = NameTags:CreateSlider({
		Name = 'Transparency',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = 0.5,
		Min = 0,
		Max = 1,
		Decimal = 10
	})
	Health = NameTags:CreateToggle({
		Name = 'Health',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Distance = NameTags:CreateToggle({
		Name = 'Distance',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Equipment = NameTags:CreateToggle({
		Name = 'Equipment',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Enchant = NameTags:CreateToggle({
		Name = 'Show Enchant',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Rank = NameTags:CreateToggle({
		Name = 'Show Rank',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	DisplayName = NameTags:CreateToggle({
		Name = 'Use Displayname',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = true
	})
	Teammates = NameTags:CreateToggle({
		Name = 'Priority Only',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = true
	})
	DrawingToggle = NameTags:CreateToggle({
		Name = 'Drawing',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
	})
	DistanceCheck = NameTags:CreateToggle({
		Name = 'Distance Check',
		Function = function(callback)
			DistanceLimit.Object.Visible = callback
		end
	})
	DistanceLimit = NameTags:CreateTwoSlider({
		Name = 'Player Distance',
		Min = 0,
		Max = 256,
		DefaultMin = 0,
		DefaultMax = 64,
		Darker = true,
		Visible = false
	})
end)


run(function()
	local StorageESP
	local List
	local Background
	local Color = {}
	local Reference = {}
	local Folder = Instance.new('Folder')
	Folder.Parent = vape.gui
	
	local function nearStorageItem(item)
		for _, v in List.ListEnabled do
			if item:find(v) then return v end
		end
	end
	
	local function refreshAdornee(v)
		local chest = v.Adornee:FindFirstChild('ChestFolderValue')
		chest = chest and chest.Value or nil
		if not chest then
			v.Enabled = false
			return
		end
	
		local chestitems = chest and chest:GetChildren() or {}
		for _, obj in v.Frame:GetChildren() do
			if obj:IsA('ImageLabel') and obj.Name ~= 'Blur' then
				obj:Destroy()
			end
		end
	
		v.Enabled = false
		local alreadygot = {}
		for _, item in chestitems do
			if not alreadygot[item.Name] and (table.find(List.ListEnabled, item.Name) or nearStorageItem(item.Name)) then
				alreadygot[item.Name] = true
				v.Enabled = true
				local blockimage = Instance.new('ImageLabel')
				blockimage.Size = UDim2.fromOffset(32, 32)
				blockimage.BackgroundTransparency = 1
				blockimage.Image = bedwars.getIcon({itemType = item.Name}, true)
				blockimage.Parent = v.Frame
			end
		end
		table.clear(chestitems)
	end
	
	local function Added(v)
		local chest = v:WaitForChild('ChestFolderValue', 3)
		if not (chest and StorageESP.Enabled) then return end
		chest = chest.Value
		local billboard = Instance.new('BillboardGui')
		billboard.Parent = Folder
		billboard.Name = 'chest'
		billboard.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
		billboard.Size = UDim2.fromOffset(36, 36)
		billboard.AlwaysOnTop = true
		billboard.ClipsDescendants = false
		billboard.Adornee = v
		local blur = addBlur(billboard)
		blur.Visible = Background.Enabled
		local frame = Instance.new('Frame')
		frame.Size = UDim2.fromScale(1, 1)
		frame.BackgroundColor3 = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		frame.BackgroundTransparency = 1 - (Background.Enabled and Color.Opacity or 0)
		frame.Parent = billboard
		local layout = Instance.new('UIListLayout')
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.Padding = UDim.new(0, 4)
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout:GetPropertyChangedSignal('AbsoluteContentSize'):Connect(function()
			billboard.Size = UDim2.fromOffset(math.max(layout.AbsoluteContentSize.X + 4, 36), 36)
		end)
		layout.Parent = frame
		local corner = Instance.new('UICorner')
		corner.CornerRadius = UDim.new(0, 4)
		corner.Parent = frame
		Reference[v] = billboard
		StorageESP:Clean(chest.ChildAdded:Connect(function(item)
			if table.find(List.ListEnabled, item.Name) or nearStorageItem(item.Name) then
				refreshAdornee(billboard)
			end
		end))
		StorageESP:Clean(chest.ChildRemoved:Connect(function(item)
			if table.find(List.ListEnabled, item.Name) or nearStorageItem(item.Name) then
				refreshAdornee(billboard)
			end
		end))
		task.spawn(refreshAdornee, billboard)
	end
	
	StorageESP = vape.Categories.Render:CreateModule({
		Name = 'StorageESP',
		Function = function(callback)
			if callback then
				StorageESP:Clean(collectionService:GetInstanceAddedSignal('chest'):Connect(Added))
				for _, v in collectionService:GetTagged('chest') do
					task.spawn(Added, v)
				end
			else
				table.clear(Reference)
				Folder:ClearAllChildren()
			end
		end,
		Tooltip = 'Displays items in chests'
	})
	List = StorageESP:CreateTextList({
		Name = 'Item',
		Function = function()
			for _, v in Reference do
				task.spawn(refreshAdornee, v)
			end
		end
	})
	Background = StorageESP:CreateToggle({
		Name = 'Background',
		Function = function(callback)
			if Color.Object then Color.Object.Visible = callback end
			for _, v in Reference do
				v.Frame.BackgroundTransparency = 1 - (callback and Color.Opacity or 0)
				v.Blur.Visible = callback
			end
		end,
		Default = true
	})
	Color = StorageESP:CreateColorSlider({
		Name = 'Background Color',
		DefaultValue = 0,
		DefaultOpacity = 0.5,
		Function = function(hue, sat, val, opacity)
			for _, v in Reference do
				v.Frame.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
				v.Frame.BackgroundTransparency = 1 - opacity
			end
		end,
		Darker = true
	})
end)
	
run(function()
	local AutoBalloon
	
	AutoBalloon = vape.Categories.Utility:CreateModule({
		Name = 'AutoBalloon',
		Function = function(callback)
			if callback then
				repeat task.wait() until store.matchState ~= 0 or (not AutoBalloon.Enabled)
				if not AutoBalloon.Enabled then return end
	
				local lowestpoint = math.huge
				for _, v in store.blocks do
					local point = (v.Position.Y - (v.Size.Y / 2)) - 50
					if point < lowestpoint then 
						lowestpoint = point 
					end
				end
	
				repeat
					if entitylib.isAlive then
						if entitylib.character.RootPart.Position.Y < lowestpoint and (lplr.Character:GetAttribute('InflatedBalloons') or 0) < 3 then
							local balloon = getItem('balloon')
							if balloon then
								for _ = 1, 3 do 
									bedwars.BalloonController:inflateBalloon() 
								end
							end
							task.wait(0.1)
						end
					end
					task.wait(0.1)
				until not AutoBalloon.Enabled
			end
		end,
		Tooltip = 'Inflates when you fall into the void'
	})
end)
	
run(function()
	local AutoKit
	local Legit
	local Toggles = {}
	
	local function kitCollection(id, func, range, specific)
		local objs = type(id) == 'table' and id or collection(id, AutoKit)
		repeat
			if entitylib.isAlive then
				local localPosition = entitylib.character.RootPart.Position
				for _, v in objs do
					if InfiniteFly.Enabled or not AutoKit.Enabled then break end
					local part = not v:IsA('Model') and v or v.PrimaryPart
					if part and (part.Position - localPosition).Magnitude <= (not Legit.Enabled and specific and math.huge or range) then
						func(v)
					end
				end
			end
			task.wait(0.1)
		until not AutoKit.Enabled
	end
	
	local AutoKitFunctions = {
		blood_assassin = function()
				local hitPlayers = {} 
				
				AutoKit:Clean(vapeEvents.EntityDamageEvent.Event:Connect(function(damageTable)
					if not entitylib.isAlive then return end
					
					local attacker = playersService:GetPlayerFromCharacter(damageTable.fromEntity)
					local victim = playersService:GetPlayerFromCharacter(damageTable.entityInstance)
				
					if attacker == lplr and victim and victim ~= lplr then
						hitPlayers[victim] = true
						
						local storeState = bedwars.Store:getState()
						local activeContract = storeState.Kit.activeContract
						local availableContracts = storeState.Kit.availableContracts or {}
						
						if not activeContract then
							for _, contract in availableContracts do
								if contract.target == victim then
									bedwars.Client:Get('BloodAssassinSelectContract'):SendToServer({
										contractId = contract.id
									})
									break
								end
							end
						end
					end
				end))
				
				repeat
					if entitylib.isAlive then
						local storeState = bedwars.Store:getState()
						local activeContract = storeState.Kit.activeContract
						local availableContracts = storeState.Kit.availableContracts or {}
						
						if not activeContract and #availableContracts > 0 then
							local bestContract = nil
							local highestDifficulty = 0
							
							for _, contract in availableContracts do
								if hitPlayers[contract.target] then
									if contract.difficulty > highestDifficulty then
										bestContract = contract
										highestDifficulty = contract.difficulty
									end
								end
							end
							
							if bestContract then
								bedwars.Client:Get('BloodAssassinSelectContract'):SendToServer({
									contractId = bestContract.id
								})
								task.wait(0.5)
							end
						end
					else
						table.clear(hitPlayers)
					end
					task.wait(1)
				until not AutoKit.Enabled
				
				table.clear(hitPlayers)
		end,
		battery = function()
			repeat
				if entitylib.isAlive then
					local localPosition = entitylib.character.RootPart.Position
					for i, v in bedwars.BatteryEffectsController.liveBatteries do
						if (v.position - localPosition).Magnitude <= 10 then
							local BatteryInfo = bedwars.BatteryEffectsController:getBatteryInfo(i)
							if not BatteryInfo or BatteryInfo.activateTime >= workspace:GetServerTimeNow() or BatteryInfo.consumeTime + 0.1 >= workspace:GetServerTimeNow() then continue end
							BatteryInfo.consumeTime = workspace:GetServerTimeNow()
							bedwars.Client:Get(remotes.ConsumeBattery):SendToServer({batteryId = i})
						end
					end
				end
				task.wait(0.1)
			until not AutoKit.Enabled
		end,
		beekeeper = function()
			kitCollection('bee', function(v)
				bedwars.Client:Get(remotes.BeePickup):SendToServer({beeId = v:GetAttribute('BeeId')})
			end, 18, false)
		end,
		bigman = function()
			kitCollection('treeOrb', function(v)
				if bedwars.Client:Get(remotes.ConsumeTreeOrb):CallServer({treeOrbSecret = v:GetAttribute('TreeOrbSecret')}) then
					v:Destroy()
				end
			end, 12, false)
		end,
		block_kicker = function()
			local old = bedwars.BlockKickerKitController.getKickBlockProjectileOriginPosition
			bedwars.BlockKickerKitController.getKickBlockProjectileOriginPosition = function(...)
				local origin, dir = select(2, ...)
				local plr = entitylib.EntityMouse({
					Part = 'RootPart',
					Range = 1000,
					Origin = origin,
					Players = true,
					Wallcheck = true
				})
	
				if plr then
					local calc = prediction.SolveTrajectory(origin, 100, 20, plr.RootPart.Position, plr.RootPart.Velocity, workspace.Gravity, plr.HipHeight, plr.Jumping and 42.6 or nil)
	
					if calc and debug.getstack and debug.setstack then
						pcall(function()
							for i, v in debug.getstack(2) do
								if v == dir then
									debug.setstack(2, i, CFrame.lookAt(origin, calc).LookVector)
								end
							end
						end)
					end
				end
	
				return old(...)
			end
	
			AutoKit:Clean(function()
				bedwars.BlockKickerKitController.getKickBlockProjectileOriginPosition = old
			end)
		end,
		cat = function()
			local old = bedwars.CatController.leap
			bedwars.CatController.leap = function(...)
				vapeEvents.CatPounce:Fire()
				return old(...)
			end
	
			AutoKit:Clean(function()
				bedwars.CatController.leap = old
			end)
		end,
		davey = function()
			local old = bedwars.CannonHandController.launchSelf
			bedwars.CannonHandController.launchSelf = function(...)
				local res = {old(...)}
				local self, block = ...
	
				if block:GetAttribute('PlacedByUserId') == lplr.UserId and (block.Position - entitylib.character.RootPart.Position).Magnitude < 30 then
					task.spawn(bedwars.breakBlock, block, false, nil, true)
				end
	
				return unpack(res)
			end
	
			AutoKit:Clean(function()
				bedwars.CannonHandController.launchSelf = old
			end)
		end,
		dragon_slayer = function()
			-- The punch is an ability now: the game picks the marked target itself
			repeat
				if entitylib.isAlive and bedwars.AbilityController:canUseAbility('dragon_slayer_punch', {disableBlockedAbilityAlert = true}) then
					bedwars.AbilityController:useAbility('dragon_slayer_punch')
				end
				task.wait(0.1)
			until not AutoKit.Enabled
		end,
		farmer_cletus = function()
			kitCollection('HarvestableCrop', function(v)
				if bedwars.Client:Get(remotes.HarvestCrop):CallServer({position = bedwars.BlockController:getBlockPosition(v.Position)}) then
					bedwars.GameAnimationUtil:playAnimation(lplr.Character, bedwars.AnimationType.PUNCH)
					bedwars.SoundManager:playSound(bedwars.SoundList.CROP_HARVEST)
				end
			end, 10, false)
		end,
		fisherman = function()
			local old = bedwars.FishingMinigameController.startMinigame
			bedwars.FishingMinigameController.startMinigame = function(_, _, result)
				result({win = true})
			end
	
			AutoKit:Clean(function()
				bedwars.FishingMinigameController.startMinigame = old
			end)
		end,
		gingerbread_man = function()
			local old = bedwars.LaunchPadController.attemptLaunch
			bedwars.LaunchPadController.attemptLaunch = function(...)
				local res = {old(...)}
				local self, block = ...
	
				if (workspace:GetServerTimeNow() - self.lastLaunch) < 0.4 then
					if block:GetAttribute('PlacedByUserId') == lplr.UserId and (block.Position - entitylib.character.RootPart.Position).Magnitude < 30 then
						task.spawn(bedwars.breakBlock, block, false, nil, true)
					end
				end
	
				return unpack(res)
			end
	
			AutoKit:Clean(function()
				bedwars.LaunchPadController.attemptLaunch = old
			end)
		end,
		hannah = function()
			kitCollection('HannahExecuteInteraction', function(v)
				local billboard = bedwars.Client:Get(remotes.HannahKill):CallServer({
					user = lplr,
					victimEntity = v
				}) and v:FindFirstChild('Hannah Execution Icon')
	
				if billboard then
					billboard:Destroy()
				end
			end, 30, true)
		end,
		jailor = function()
			kitCollection('jailor_soul', function(v)
				bedwars.CollectableEntityController:collectEntity(lplr, v, v.Name)
			end, 20, false)
		end,
		grim_reaper = function()
			kitCollection(bedwars.GrimReaperController.soulsByPosition, function(v)
				if entitylib.isAlive and lplr.Character:GetAttribute('Health') <= (lplr.Character:GetAttribute('MaxHealth') / 4) and (not lplr.Character:GetAttribute('GrimReaperChannel')) then
					bedwars.Client:Get(remotes.ConsumeSoul):CallServer({
						secret = v:GetAttribute('GrimReaperSoulSecret')
					})
				end
			end, 120, false)
		end,
		melody = function()
			repeat
				local mag, hp, ent = 30, math.huge
				if entitylib.isAlive then
					local localPosition = entitylib.character.RootPart.Position
					for _, v in entitylib.List do
						if v.Player and v.Player:GetAttribute('Team') == lplr:GetAttribute('Team') then
							local newmag = (localPosition - v.RootPart.Position).Magnitude
							if newmag <= mag and v.Health < hp and v.Health < v.MaxHealth then
								mag, hp, ent = newmag, v.Health, v
							end
						end
					end
				end
	
				if ent and getItem('guitar') then
					bedwars.Client:Get(remotes.GuitarHeal):SendToServer({
						healTarget = ent.Character
					})
				end
	
				task.wait(0.1)
			until not AutoKit.Enabled
		end,
		metal_detector = function()
			kitCollection('hidden-metal', function(v)
				bedwars.Client:Get(remotes.PickupMetal):SendToServer({
					id = v:GetAttribute('Id')
				})
			end, 20, false)
		end,
		miner = function()
			kitCollection('petrified-player', function(v)
				bedwars.Client:Get(remotes.MinerDig):SendToServer({
					petrifyId = v:GetAttribute('PetrifyId') or v:GetAttribute('Id')
				})
			end, 6, true)
		end,
		pinata = function()
			notif('AutoKit','please note lucia now has a range check now.',6,"warning")
			-- Pinatas are tagged 'piggy-bank' now; only feed ours
			kitCollection('piggy-bank', function(v)
				local owner = v:GetAttribute('PlacedByUserId')
				if getItem('candy') and (owner == nil or owner == lplr.UserId) then
					bedwars.Client:Get(remotes.DepositPinata ~= '' and remotes.DepositPinata or 'DepositCoins'):CallServer(v)
				end
			end, 6, true)
		end,
		spirit_assassin = function()
			kitCollection('EvelynnSoul', function(v)
				bedwars.SpiritAssassinController:useSpirit(lplr, v)
			end, 120, true)
		end,
		star_collector = function()
			kitCollection('stars', function(v)
				bedwars.StarCollectorController:collectEntity(lplr, v, v.Name)
			end, 20, false)
		end,
		summoner = function()
			repeat
				local plr = entitylib.EntityPosition({
					Range = 31,
					Part = 'RootPart',
					Players = true,
					Sort = sortmethods.Health
				})
	
				if plr and (not Legit.Enabled or (lplr.Character:GetAttribute('Health') or 0) > 0) then
					local localPosition = entitylib.character.RootPart.Position
					local shootDir = CFrame.lookAt(localPosition, plr.RootPart.Position).LookVector
					localPosition += shootDir * math.max((localPosition - plr.RootPart.Position).Magnitude - 16, 0)
	
					bedwars.Client:Get(remotes.SummonerClawAttack):SendToServer({
						position = localPosition,
						direction = shootDir,
						clientTime = workspace:GetServerTimeNow()
					})
				end
	
				task.wait(0.1)
			until not AutoKit.Enabled
		end,
		void_dragon = function()
			local oldflap = bedwars.VoidDragonController.flapWings
			local flapped
	
			bedwars.VoidDragonController.flapWings = function(self)
				if not flapped and bedwars.Client:Get(remotes.DragonFly):CallServer({player = lplr}) then
					local modifier = bedwars.SprintController:getMovementStatusModifier():addModifier({
						blockSprint = true,
						constantSpeedMultiplier = 2
					})
					self.SpeedMaid:GiveTask(modifier)
					self.SpeedMaid:GiveTask(function()
						flapped = false
					end)
					flapped = true
				end
			end
	
			AutoKit:Clean(function()
				bedwars.VoidDragonController.flapWings = oldflap
			end)
	
			repeat
				if bedwars.VoidDragonController.inDragonForm then
					local plr = entitylib.EntityPosition({
						Range = 30,
						Part = 'RootPart',
						Players = true
					})
	
					if plr then
						bedwars.Client:Get(remotes.DragonBreath):SendToServer({
							player = lplr,
							targetPoint = plr.RootPart.Position
						})
					end
				end
				task.wait(0.1)
			until not AutoKit.Enabled
		end,
		warlock = function()
			local lastTarget
			repeat
				if store.hand.tool and store.hand.tool.Name == 'warlock_staff' then
					local plr = entitylib.EntityPosition({
						Range = 30,
						Part = 'RootPart',
						Players = true,
						NPCs = true
					})
	
					if plr and plr.Character ~= lastTarget then
						if not bedwars.Client:Get(remotes.WarlockTarget):CallServer({
							target = plr.Character
						}) then
							plr = nil
						end
					end
	
					lastTarget = plr and plr.Character
				else
					lastTarget = nil
				end
	
				task.wait(0.1)
			until not AutoKit.Enabled
		end,
		wizard = function()
			repeat
				local ability = lplr:GetAttribute('WizardAbility')
				if ability and bedwars.AbilityController:canUseAbility(ability, {disableBlockedAbilityAlert = true}) then
					local plr = entitylib.EntityPosition({
						Range = 50,
						Part = 'RootPart',
						Players = true,
						Sort = sortmethods.Health
					})
	
					if plr then
						bedwars.AbilityController:useAbility(ability, newproxy(true), {target = plr.RootPart.Position})
					end
				end
	
				task.wait(0.1)
			until not AutoKit.Enabled
		end
	}
	
	AutoKit = vape.Categories.Utility:CreateModule({
		Name = 'AutoKit',
		Function = function(callback)
			if callback then
				repeat task.wait() until store.equippedKit ~= '' and store.matchState ~= 0 or (not AutoKit.Enabled)
				local kit = store.equippedKit
				if AutoKit.Enabled and AutoKitFunctions[kit] and Toggles[kit] and Toggles[kit].Enabled then
					-- Errors in one kit shouldn't kill the module silently
					local ok, err = pcall(AutoKitFunctions[kit])
					if not ok and AutoKit.Enabled then
						notif('AutoKit', kit..' failed: '..tostring(err), 8, 'alert')
					end
				end
			end
		end,
		Tooltip = 'Automatically uses kit abilities.'
	})
	Legit = AutoKit:CreateToggle({Name = 'Legit Range'})
	local sortTable = {}
	for i in AutoKitFunctions do
		table.insert(sortTable, i)
	end
	-- Use the kit's in-game name, or its id if the game no longer lists it
	local function kitName(id)
		local meta = bedwars.BedwarsKitMeta[id]
		return meta and meta.name or id
	end
	table.sort(sortTable, function(a, b)
		return kitName(a) < kitName(b)
	end)
	for _, v in sortTable do
		Toggles[v] = AutoKit:CreateToggle({
			Name = kitName(v),
			Default = true
		})
	end
end)
	
run(function()
	local AutoPearl
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true
	local projectileRemote = {InvokeServer = function() end}
	task.spawn(function()
		projectileRemote = bedwars.Client:Get(remotes.FireProjectile).instance
	end)
	
	-- The game uses 8-character shot ids, so match that.
	local idChars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
	local function pearlId(len)
		local out = table.create(len)
		for i = 1, len do
			local n = math.random(1, #idChars)
			out[i] = idChars:sub(n, n)
		end
		return table.concat(out)
	end

	local function aimPearl(pos, spot, meta)
		return prediction.SolveTrajectory(pos, meta.launchVelocity, meta.gravitationalAcceleration, spot, Vector3.zero, workspace.Gravity, 0, 0)
	end

	-- Returns true if the server accepted the throw.
	local function firePearl(spot, item)
		local meta = bedwars.ProjectileMeta.telepearl
		if not meta or not entitylib.isAlive then return false end
		if not aimPearl(entitylib.character.RootPart.Position, spot, meta) then return false end

		-- Remember what we were holding so we can really go back to it afterwards.
		local handValue = lplr.Character and lplr.Character:FindFirstChild('HandInvItem')
		local previous = handValue and handValue.Value
		switchItem(item.tool, 0)

		-- Hold the pearl for at least our ping. Throwing sooner means the server still sees
		-- the old item in our hand and throws the pearl away.
		local ping = 0.08
		pcall(function()
			ping = lplr:GetNetworkPing()
		end)
		task.wait(math.max(0.06, ping + 0.03))
		if not entitylib.isAlive then return false end

		-- We kept falling while holding, so aim again from where we are now.
		local pos = entitylib.character.RootPart.Position
		local calc = aimPearl(pos, spot, meta)
		local accepted = false
		if calc then
			local dir = CFrame.lookAt(pos, calc).LookVector * meta.launchVelocity
			pcall(function()
				bedwars.ProjectileController:createLocalProjectile(meta, 'telepearl', 'telepearl', pos, nil, dir, {drawDurationSeconds = 1})
			end)
			local ok, result = pcall(function()
				return projectileRemote:InvokeServer(item.tool, 'telepearl', 'telepearl', pos, pos, dir, pearlId(8), {shotId = pearlId(8), drawDurationSec = 1}, workspace:GetServerTimeNow() - 0.045)
			end)
			accepted = ok and (result == true or (type(result) == 'table' and result.accepted == true))
		end

		if previous and previous ~= item.tool and previous.Parent then
			switchItem(previous, 0)
		end
		return accepted
	end
	
	AutoPearl = vape.Categories.Utility:CreateModule({
		Name = 'AutoPearl',
		Function = function(callback)
			if callback then
				-- Tries this fall, and when the next try is allowed. A rejected throw gets
				-- retried instead of giving up for the rest of the fall.
				local tries, nextTry = 0, 0
				repeat
					if entitylib.isAlive then
						local root = entitylib.character.RootPart
						local pearl = getItem('telepearl')
						rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera, AntiFallPart}
						rayCheck.CollisionGroup = root.CollisionGroup

						-- Falling fast with nothing under us for 200 studs means we're going into the void.
						if pearl and root.AssemblyLinearVelocity.Y < -70 and not workspace:Raycast(root.Position, Vector3.new(0, -200, 0), rayCheck) then
							if tries < 3 and os.clock() >= nextTry then
								local ground = getNearGround(20)
								if ground then
									tries += 1
									nextTry = os.clock() + 0.35
									if firePearl(ground, pearl) then
										-- Landed a throw; don't throw again this fall.
										tries = 3
									end
								end
							end
						else
							tries = 0
						end
					end
					task.wait(0.05)
				until not AutoPearl.Enabled
			end
		end,
		Tooltip = 'Automatically throws a pearl onto nearby ground after\nfalling a certain distance.'
	})
end)
	run(function()
	local AutoFreiya
	local Range
	local Stacks
	
	AutoFreiya = vape.Categories.Minigames:CreateModule({
		Name = 'AutoFreiya',
		Function = function(callback)
			if callback then
				repeat
					if entitylib.isAlive and store.equippedKit == 'ice_queen' and bedwars.AbilityController:canUseAbility('ice_queen', {disableBlockedAbilityAlert = true}) then
						local origin = entitylib.character.RootPart.Position
						for _, v in entitylib.List do
							if v.Targetable and (v.Character:GetAttribute('IceQueenStacks') or 0) >= Stacks.Value and (v.RootPart.Position - origin).Magnitude <= Range.Value then
								bedwars.AbilityController:useAbility('ice_queen')
								break
							end
						end
					end
					task.wait(0.1)
				until not AutoFreiya.Enabled
			end
		end,
		Tooltip = 'Automatically detonates ice stacks once enemies are frozen enough'
	})
	Range = AutoFreiya:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 60,
		Default = 40,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end
	})
	Stacks = AutoFreiya:CreateSlider({
		Name = 'Stacks',
		Min = 1,
		Max = 10,
		Default = 3,
		Tooltip = 'Ice stacks an enemy needs before detonating'
	})
end)
run(function()
	local AutoPlay
	local Random
	
	local function isEveryoneDead()
		return #bedwars.Store:getState().Party.members <= 0
	end
	
	local function joinQueue()
		if not bedwars.Store:getState().Game.customMatch and bedwars.Store:getState().Party.leader.userId == lplr.UserId and bedwars.Store:getState().Party.queueState == 0 then
			if Random.Enabled then
				local listofmodes = {}
				for i, v in bedwars.QueueMeta do
					if not v.disabled and not v.voiceChatOnly and not v.rankCategory then 
						table.insert(listofmodes, i) 
					end
				end
				bedwars.QueueController:joinQueue(listofmodes[math.random(1, #listofmodes)])
			else
				bedwars.QueueController:joinQueue(store.queueType)
			end
		end
	end
	
	AutoPlay = vape.Categories.Utility:CreateModule({
		Name = 'AutoPlay',
		Function = function(callback)
			if callback then
				AutoPlay:Clean(vapeEvents.EntityDeathEvent.Event:Connect(function(deathTable)
					if deathTable.finalKill and deathTable.entityInstance == lplr.Character and isEveryoneDead() and store.matchState ~= 2 then
						joinQueue()
					end
				end))
				AutoPlay:Clean(vapeEvents.MatchEndEvent.Event:Connect(joinQueue))
			end
		end,
		Tooltip = 'Automatically queues after the match ends.'
	})
	Random = AutoPlay:CreateToggle({
		Name = 'Random',
		Tooltip = 'Chooses a random mode'
	})
end)
run(function()
	local shooting, old = false
	local AutoShootInterval
	local AutoShootSwitchSpeed
	local AutoShootRange
	local AutoShootFOV
	local AutoShootWaitDelay
	local AutoShootAfterDelay
	local AutoShootCooldown
	local AutoShootCharge
	local AutoShootNotify
	local lastAutoShootTime = 0
	local autoShootEnabled = false
	local KillauraTargetCheck
	local FirstPersonCheck
	local projectileRemote
	local nextShotAt = {}
	local lastTargetEntity
	local rayCheck = RaycastParams.new()
	rayCheck.FilterType = Enum.RaycastFilterType.Include
	_G.autoShootLock = _G.autoShootLock or false
	local cachedBows = {}
	local cachedSwordSlot = nil
	local cachedHasArrows = false
	local lastInventoryUpdate = 0
	local INVENTORY_CACHE_TIME = 0.5
	local lastTargetCheck = 0
	local lastTargetResult = false
	local TARGET_CHECK_INTERVAL = 0.15
	local math_acos = math.acos
	local math_rad = math.rad
	local tick = tick
	
	local function updateInventoryCache()
		local now = tick()
		if now - lastInventoryUpdate < INVENTORY_CACHE_TIME then
			return
		end
		lastInventoryUpdate = now
		
		local arrowItem = getItem('arrow')
		cachedHasArrows = arrowItem and arrowItem.amount > 0
		
		table.clear(cachedBows)
		cachedSwordSlot = nil
		
		local hotbar = store.inventory.hotbar
		for i = 1, #hotbar do
			local v = hotbar[i]
			if v.item and v.item.itemType then
				local itemMeta = bedwars.ItemMeta[v.item.itemType]
				if itemMeta then
					if itemMeta.projectileSource then
						local projectileSource = itemMeta.projectileSource
						if projectileSource.ammoItemTypes and table.find(projectileSource.ammoItemTypes, 'arrow') then
							local projType = type(projectileSource.projectileType) == 'function' and projectileSource.projectileType('arrow') or projectileSource.projectileType
							table.insert(cachedBows, {
								slot = i - 1,
								tool = v.item.tool,
								itemType = v.item.itemType,
								proj = projType,
								meta = projType and bedwars.ProjectileMeta[projType] or nil,
								source = projectileSource
							})
						end
					end
					if itemMeta.sword and not cachedSwordSlot then
						cachedSwordSlot = i - 1
					end
				end
			end
		end
	end
	
	local function hasArrows()
		updateInventoryCache()
		return cachedHasArrows
	end
	
	local function getBows()
		updateInventoryCache()
		return cachedBows
	end
	
	local function getSwordSlot()
		updateInventoryCache()
		return cachedSwordSlot
	end

	-- Do not use hotbarSwitch here: it waits forever if the game does not emit an
	-- inventory event after a slot dispatch.  Polling the store gives AutoShoot a
	-- bounded failure path instead of leaving its lock held forever.
	local function switchToSlot(slot)
		if slot == nil then return false end
		if store.inventory.hotbarSlot == slot then return true end
		bedwars.Store:dispatch({
			type = 'InventorySelectHotbarSlot',
			slot = slot
		})

		local timeout = tick() + 0.25
		repeat
			task.wait()
		until store.inventory.hotbarSlot == slot or tick() >= timeout
		return store.inventory.hotbarSlot == slot
	end

	local lastNotify = 0
	local function reportFail(reason)
		if not AutoShootNotify.Enabled then return end
		if tick() - lastNotify < 3 then return end
		lastNotify = tick()
		notif('AutoShoot', 'Shot not sent: ' .. reason, 5, 'warning')
	end

	local function getProjectileRemote()
		if projectileRemote then return projectileRemote end
		local ok, remote = pcall(function()
			return bedwars.Client:Get(remotes.FireProjectile).instance
		end)
		if not (ok and remote) then
			-- remotes.FireProjectile is read out of the game's code and can come back empty.
			-- The remote's own name is fixed (profiles/packages.json), so fall back to it.
			ok, remote = pcall(function()
				return bedwars.Client:Get('ProjectileFire').instance
			end)
		end
		if ok and remote then
			projectileRemote = remote
		end
		return projectileRemote
	end

	-- Fires the bow straight through the game's projectile remote. This needs no mouse
	-- input: the old version used the executor's mouse1click, which is missing or inert on
	-- some executors, so it equipped the bow and then did nothing.
	-- Direction: SilentAim's own solver while SilentAim is enabled, otherwise a trajectory
	-- solve aimed at the target.
	-- Returns: sent (the remote call went out), note (why something is off, if anything).
	local function shootAtTarget(bow, target)
		local root = entitylib.isAlive and entitylib.character.RootPart
		local targetRoot = target and target.RootPart
		if not root or not targetRoot or not targetRoot.Parent then
			return false, 'the target is gone'
		end
		if not bow.meta or not bow.proj then
			return false, 'no projectile data for ' .. tostring(bow.itemType)
		end
		local remote = getProjectileRemote()
		if not remote then
			return false, 'projectile remote not found'
		end

		-- Start the shot where the game itself would: its launch position for this weapon,
		-- plus the weapon's spawn offset (the built-in Projectile Aimbot builds positionFrom
		-- the same way).
		local launchPos = root.Position + Vector3.new(0, 1.5, 0)
		pcall(function()
			local native = bedwars.ProjectileController:getLaunchPosition(bow.tool)
			if typeof(native) == 'Vector3' then
				launchPos = native
			end
		end)
		local spawnOffset = bow.source and bow.source.fromPositionOffset
		local origin = launchPos + (typeof(spawnOffset) == 'Vector3' and spawnOffset or Vector3.zero)
		local speed = bow.meta.launchVelocity or 100
		local gravity = bow.meta.gravitationalAcceleration or 196.2
		local velocity

		local silentAim = vape.Modules and vape.Modules.SilentAim
		if silentAim and silentAim.Enabled and silentAim.SolveShot then
			local rough = (targetRoot.Position - origin).Unit * speed
			local solved, result = pcall(silentAim.SolveShot, table.pack(bow.tool, bow.proj, bow.proj, origin, launchPos, rough))
			if solved and typeof(result) == 'Vector3' then
				velocity = result
			end
		end

		if not velocity then
			-- SilentAim is off, or it has nothing inside its FOV: aim at our own target.
			rayCheck.FilterDescendantsInstances = {workspace:FindFirstChild('Map')}
			local aim = prediction.SolveTrajectory(origin, speed, gravity, targetRoot.Position, targetRoot.AssemblyLinearVelocity, workspace.Gravity, target.HipHeight or 2, target.Jumping and 42.6 or nil, rayCheck)
			if not aim then
				return false, 'could not solve an aim at the target'
			end
			velocity = CFrame.lookAt(origin, aim).LookVector * speed
		end

		local id = httpService:GenerateGUID(true)
		local charge = AutoShootCharge.Value
		pcall(function()
			bedwars.ProjectileController:createLocalProjectile(bow.meta, bow.proj, bow.proj, origin, id, velocity, {drawDurationSeconds = charge})
		end)
		local ok, accepted = pcall(function()
			return remote:InvokeServer(bow.tool, bow.proj, bow.proj, origin, launchPos, velocity, id, {drawDurationSeconds = charge, shotId = httpService:GenerateGUID(false)}, workspace:GetServerTimeNow() - 0.045)
		end)
		if not ok then
			return false, 'the projectile remote errored'
		end
		if not accepted then
			return true, string.format('the server did not accept the shot (bow in hand: %s). Try a longer Switch Delay or Bow Cooldown.', tostring(store.hand and store.hand.tool == bow.tool))
		end
		return true
	end

	local function fireBows(switchDelay, returnToSword, target)
		_G.autoShootLock = true
		local originalSlot = store.inventory.hotbarSlot
		-- Copy the list: the inventory cache can be rebuilt while this yields.
		local bows = table.clone(getBows())
		local ok, err = xpcall(function()
			for _, bow in bows do
				if not entitylib.isAlive then break end
				-- Only equip a bow when there is something to shoot at and it is ready again.
				if target and target.RootPart and bow.meta and (nextShotAt[bow.tool] or 0) <= tick() then
					if switchToSlot(bow.slot) then
						-- Wait until the game reports this bow as the held item, then the extra
						-- Switch Delay, so the server has it equipped before the shot arrives.
						local deadline = tick() + 0.6
						while not (store.hand and store.hand.tool == bow.tool) and tick() < deadline do
							task.wait()
						end
						task.wait(switchDelay)
						local sent, note = shootAtTarget(bow, target)
						if sent then
							nextShotAt[bow.tool] = tick() + AutoShootCooldown.Value
						end
						if note then
							reportFail(note)
						end
						-- Stay on the bow briefly before switching away.
						task.wait(AutoShootAfterDelay.Value)
					end
				end
			end

			local restoreSlot = returnToSword and getSwordSlot() or originalSlot
			switchToSlot(restoreSlot or originalSlot)
		end, debug.traceback)
		_G.autoShootLock = false
		if not ok then
			warn('[AutoShoot] ' .. tostring(err))
			reportFail('script error, see the console')
		end
		return ok
	end
	
	local function hasValidTarget()
		if KillauraTargetCheck.Enabled then
			return store.KillauraTarget ~= nil
		end
		
		local now = tick()
		if now - lastTargetCheck < TARGET_CHECK_INTERVAL then
			return lastTargetResult
		end
		lastTargetCheck = now
		
		if not entitylib.isAlive then 
			lastTargetResult = false; lastTargetEntity = nil
			return false 
		end
		
		local myPos = entitylib.character.RootPart.Position
		local myLook = entitylib.character.RootPart.CFrame.LookVector
		local rangeSquared = AutoShootRange.Value * AutoShootRange.Value
		local fovRad = math_rad(AutoShootFOV.Value)
		local myTeam = lplr:GetAttribute('Team')
		
		for _, entity in entitylib.List do
			if entity.Player == lplr then continue end
			if not entity.Character then continue end
			
			local rootPart = entity.RootPart
			if not rootPart then continue end
			
			if entity.Player then
				if myTeam == entity.Player:GetAttribute('Team') then
					continue
				end
			else
				if not entity.Targetable then
					continue
				end
			end
			
			local pos = rootPart.Position
			local dx = pos.X - myPos.X
			local dy = pos.Y - myPos.Y
			local dz = pos.Z - myPos.Z
			local distanceSquared = dx * dx + dy * dy + dz * dz
			
			if distanceSquared > rangeSquared then continue end
			
			local distance = math.sqrt(distanceSquared)
			if distance < 0.01 then 
				lastTargetResult = true; lastTargetEntity = entity
				return true 
			end
			
			local toTargetX = dx / distance
			local toTargetY = dy / distance
			local toTargetZ = dz / distance
			local dot = myLook.X * toTargetX + myLook.Y * toTargetY + myLook.Z * toTargetZ
			local angle = math_acos(math.max(-1, math.min(1, dot)))
			
			if angle <= fovRad then
				lastTargetResult = true; lastTargetEntity = entity
				return true
			end
		end
		
		lastTargetResult = false; lastTargetEntity = nil
		return false
	end
	
	local function getTarget()
		if KillauraTargetCheck.Enabled then
			return store.KillauraTarget
		end
		if hasValidTarget() then
			return lastTargetEntity
		end
		return nil
	end

	local AutoShoot = vape.Categories.Utility:CreateModule({
		Name = 'AutoShoot',
		Function = function(callback)
			if callback then
				autoShootEnabled = true
				
				lastInventoryUpdate = 0
				updateInventoryCache()
				
				old = bedwars.ProjectileController.createLocalProjectile
				bedwars.ProjectileController.createLocalProjectile = function(...)
					local source, data, proj = ...
					if source and proj and (proj == 'arrow' or bedwars.ProjectileMeta[proj] and bedwars.ProjectileMeta[proj].combat) and not _G.autoShootLock then
						task.spawn(function()
							if not hasArrows() then
								return
							end
							
							if FirstPersonCheck.Enabled and not isFirstPerson() then
								return
							end
							
							if KillauraTargetCheck.Enabled then
								if not store.KillauraTarget then
									return
								end
							else
								if not hasValidTarget() then
									return
								end
							end
							
							local bows = getBows()
							if #bows > 0 then
								task.wait(AutoShootWaitDelay.Value)
								fireBows(AutoShootSwitchSpeed.Value, false, getTarget())
							end
						end)
					end
					return old(...)
				end
				
				task.spawn(function()
					repeat
						task.wait(0.15) 
						if autoShootEnabled and not _G.autoShootLock then
							if not hasArrows() then
								continue
							end
							
							if FirstPersonCheck.Enabled and not isFirstPerson() then
								continue
							end
							
							local hasTarget = false
							if KillauraTargetCheck.Enabled then
								hasTarget = store.KillauraTarget ~= nil
							else
								hasTarget = hasValidTarget()
							end
							
							if not hasTarget then
								continue
							end
							
							local currentTime = tick()
							if (currentTime - lastAutoShootTime) >= AutoShootInterval.Value then
								local bows = getBows()
								
								if #bows > 0 then
									lastAutoShootTime = currentTime
									fireBows(AutoShootSwitchSpeed.Value, true, getTarget())
								end
							end
						end
					until not autoShootEnabled
				end)
			else
				autoShootEnabled = false
				if old then
					bedwars.ProjectileController.createLocalProjectile = old
				end
				_G.autoShootLock = false
				table.clear(nextShotAt)
				lastTargetEntity = nil
				
				table.clear(cachedBows)
				cachedSwordSlot = nil
				cachedHasArrows = false
				lastInventoryUpdate = 0
			end
		end,
		Tooltip = 'Automatically switches to bows and shoots them'
	})
	
	AutoShootInterval = AutoShoot:CreateSlider({
		Name = 'Shoot Interval',
		Min = 0.1,
		Max = 3,
		Default = 0.5,
		Decimal = 10,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end,
		Tooltip = 'How often to auto-shoot bows'
	})
	
	AutoShootSwitchSpeed = AutoShoot:CreateSlider({
		Name = 'Switch Delay',
		Min = 0,
		Max = 1.5,
		Default = 0.25,
		Decimal = 100,
		Suffix = 's',
		Tooltip = 'Wait after the bow is in your hand before shooting.\nRaise it if the server rejects shots.'
	})

	AutoShootAfterDelay = AutoShoot:CreateSlider({
		Name = 'Switch Back Delay',
		Min = 0,
		Max = 1,
		Default = 0.15,
		Decimal = 100,
		Suffix = 's',
		Tooltip = 'How long to keep the bow out after shooting\nbefore switching away.'
	})

	AutoShootCooldown = AutoShoot:CreateSlider({
		Name = 'Bow Cooldown',
		Min = 0.1,
		Max = 3,
		Default = 1.1,
		Decimal = 10,
		Suffix = 's',
		Tooltip = 'Minimum time before the same bow shoots again.\nCrossbows usually need about 1.4.'
	})

	AutoShootCharge = AutoShoot:CreateSlider({
		Name = 'Charge Sent',
		Min = 0.1,
		Max = 5,
		Default = 1,
		Decimal = 10,
		Suffix = 's',
		Tooltip = 'Draw time reported to the server with each shot.'
	})

	AutoShootNotify = AutoShoot:CreateToggle({
		Name = 'Show failures',
		Default = true,
		Tooltip = 'Show a notification when a shot cannot be sent.'
	})
	
	AutoShootWaitDelay = AutoShoot:CreateSlider({
		Name = 'Wait Delay',
		Min = 0,
		Max = 1,
		Default = 0,
		Decimal = 100,
		Suffix = 's',
		Tooltip = 'Delay before shooting (helps prevent ghosting)'
	})
	
	AutoShootRange = AutoShoot:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 30,
		Default = 20,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'Maximum range to auto-shoot'
	})
	
	AutoShootFOV = AutoShoot:CreateSlider({
		Name = 'FOV',
		Min = 1,
		Max = 180,
		Default = 90,
		Tooltip = 'Field of view for target detection (1-180 degrees)'
	})
	
	KillauraTargetCheck = AutoShoot:CreateToggle({
		Name = 'Require Killaura Target',
		Default = false,
		Tooltip = 'Only auto-shoot when Killaura has a target (overrides Range/FOV)'
	})
	
	FirstPersonCheck = AutoShoot:CreateToggle({
		Name = 'First Person Only',
		Default = false,
		Tooltip = 'Only works in first person mode'
	})
	
	vape:Clean(vapeEvents.InventoryChanged.Event:Connect(function()
		lastInventoryUpdate = 0
	end))
end)
	
	
run(function()
	local AutoToxic
	local GG
	local Toggles, Lists, said, dead = {}, {}, {}
	
	local function sendMessage(name, obj, default)
		local tab = Lists[name].ListEnabled
		local custommsg = #tab > 0 and tab[math.random(1, #tab)] or default
		if not custommsg then return end
		if #tab > 1 and custommsg == said[name] then
			repeat 
				task.wait() 
				custommsg = tab[math.random(1, #tab)] 
			until custommsg ~= said[name]
		end
		said[name] = custommsg
	
		custommsg = custommsg and custommsg:gsub('<obj>', obj or '') or ''
		if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
			textChatService.ChatInputBarConfiguration.TargetTextChannel:SendAsync(custommsg)
		else
			replicatedStorage.DefaultChatSystemChatEvents.SayMessageRequest:FireServer(custommsg, 'All')
		end
	end
	
	AutoToxic = vape.Categories.Utility:CreateModule({
		Name = 'AutoToxic',
		Function = function(callback)
			if callback then
				AutoToxic:Clean(vapeEvents.BedwarsBedBreak.Event:Connect(function(bedTable)
					if Toggles.BedDestroyed.Enabled and bedTable.brokenBedTeam.id == lplr:GetAttribute('Team') then
						sendMessage('BedDestroyed', (bedTable.player.DisplayName or bedTable.player.Name), 'how dare you >:( | <obj>')
					elseif Toggles.Bed.Enabled and bedTable.player.UserId == lplr.UserId then
						local team = bedwars.QueueMeta[store.queueType].teams[tonumber(bedTable.brokenBedTeam.id)]
						sendMessage('Bed', team and team.displayName:lower() or 'white', 'nice bed lul | <obj>')
					end
				end))
				AutoToxic:Clean(vapeEvents.EntityDeathEvent.Event:Connect(function(deathTable)
					if deathTable.finalKill then
						local killer = playersService:GetPlayerFromCharacter(deathTable.fromEntity)
						local killed = playersService:GetPlayerFromCharacter(deathTable.entityInstance)
						if not killed or not killer then return end
						if killed == lplr then
							if (not dead) and killer ~= lplr and Toggles.Death.Enabled then
								dead = true
								sendMessage('Death', (killer.DisplayName or killer.Name), 'my gaming chair subscription expired :( | <obj>')
							end
						elseif killer == lplr and Toggles.Kill.Enabled then
							sendMessage('Kill', (killed.DisplayName or killed.Name), 'vxp on top | <obj>')
						end
					end
				end))
				AutoToxic:Clean(vapeEvents.MatchEndEvent.Event:Connect(function(winstuff)
					if GG.Enabled then
						if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
							textChatService.ChatInputBarConfiguration.TargetTextChannel:SendAsync('gg')
						else
							replicatedStorage.DefaultChatSystemChatEvents.SayMessageRequest:FireServer('gg', 'All')
						end
					end
					
					local myTeam = bedwars.Store:getState().Game.myTeam
					if myTeam and myTeam.id == winstuff.winningTeamId or lplr.Neutral then
						if Toggles.Win.Enabled then 
							sendMessage('Win', nil, 'yall garbage') 
						end
					end
				end))
			end
		end,
		Tooltip = 'Says a message after a certain action'
	})
	GG = AutoToxic:CreateToggle({
		Name = 'AutoGG',
		Default = true
	})
	for _, v in {'Kill', 'Death', 'Bed', 'BedDestroyed', 'Win'} do
		Toggles[v] = AutoToxic:CreateToggle({
			Name = v..' ',
			Function = function(callback)
				if Lists[v] then
					Lists[v].Object.Visible = callback
				end
			end
		})
		Lists[v] = AutoToxic:CreateTextList({
			Name = v,
			Darker = true,
			Visible = false
		})
	end
end)
	
run(function()
	local AutoVoidDrop
	local OwlCheck
	
	AutoVoidDrop = vape.Categories.Utility:CreateModule({
		Name = 'AutoVoidDrop',
		Function = function(callback)
			if callback then
				repeat task.wait() until store.matchState ~= 0 or (not AutoVoidDrop.Enabled)
				if not AutoVoidDrop.Enabled then return end
	
				local lowestpoint = math.huge
				for _, v in store.blocks do
					local point = (v.Position.Y - (v.Size.Y / 2)) - 50
					if point < lowestpoint then
						lowestpoint = point
					end
				end
	
				repeat
					if entitylib.isAlive then
						local root = entitylib.character.RootPart
						if root.Position.Y < lowestpoint and (lplr.Character:GetAttribute('InflatedBalloons') or 0) <= 0 and not getItem('balloon') then
							if not OwlCheck.Enabled or not root:FindFirstChild('OwlLiftForce') then
								for _, item in {'iron', 'diamond', 'emerald', 'gold'} do
									item = getItem(item)
									if item then
										item = bedwars.Client:Get(remotes.DropItem):CallServer({
											item = item.tool,
											amount = item.amount
										})
	
										if item then
											item:SetAttribute('ClientDropTime', tick() + 100)
										end
									end
								end
							end
						end
					end
	
					task.wait(0.1)
				until not AutoVoidDrop.Enabled
			end
		end,
		Tooltip = 'Drops resources when you fall into the void'
	})
	OwlCheck = AutoVoidDrop:CreateToggle({
		Name = 'Owl check',
		Default = true,
		Tooltip = 'Refuses to drop items if being picked up by an owl'
	})
end)
	
run(function()
	local MissileTP
	
	MissileTP = vape.Categories.Utility:CreateModule({
		Name = 'MissileTP',
		Function = function(callback)
			if callback then
				MissileTP:Toggle()
				local plr = entitylib.EntityMouse({
					Range = 1000,
					Players = true,
					Part = 'RootPart'
				})
	
				if getItem('guided_missile') and plr then
					local projectile = bedwars.RuntimeLib.await(bedwars.GuidedProjectileController.fireGuidedProjectile:CallServerAsync('guided_missile'))
					if projectile then
						local projectilemodel = projectile.model
						if not projectilemodel.PrimaryPart then
							projectilemodel:GetPropertyChangedSignal('PrimaryPart'):Wait()
						end
	
						local bodyforce = Instance.new('BodyForce')
						bodyforce.Force = Vector3.new(0, projectilemodel.PrimaryPart.AssemblyMass * workspace.Gravity, 0)
						bodyforce.Name = 'AntiGravity'
						bodyforce.Parent = projectilemodel.PrimaryPart
	
						repeat
							projectile.model:SetPrimaryPartCFrame(CFrame.lookAlong(plr.RootPart.CFrame.p, gameCamera.CFrame.LookVector))
							task.wait(0.1)
						until not projectile.model or not projectile.model.Parent
					else
						notif('MissileTP', 'Missile on cooldown.', 3)
					end
				end
			end
		end,
		Tooltip = 'Spawns and teleports a missile to a player\nnear your mouse.'
	})
end)
	
run(function()
	local PickupRange
	local Range
	local Network
	local Lower

	-- Only pull drops this close with Network TP.
	-- Pulling every drop on the map made you own and send all of them.
	local NETWORK_RANGE = 20
	-- Seconds to wait before asking for the same drop again.
	local RETRY_DELAY = 0.5
	-- Most pickup requests sent each tick.
	local MAX_PER_TICK = 6

	PickupRange = vape.Categories.Utility:CreateModule({
		Name = 'PickupRange',
		Function = function(callback)
			if callback then
				local items = collection('ItemDrop', PickupRange)
				local nextTry = setmetatable({}, {__mode = 'k'})
				repeat
					if entitylib.isAlive and entitylib.character.Humanoid.Health > 0 then
						local localPosition = entitylib.character.RootPart.Position
						local now = tick()
						local sent = 0
						for _, v in items do
							if sent >= MAX_PER_TICK then
								break
							end
							if not v.Parent then
								continue
							end
							if now - (v:GetAttribute('ClientDropTime') or 0) < 2 then
								continue
							end
							if (nextTry[v] or 0) > now then
								continue
							end

							-- Read the real distance before moving the drop.
							local distance = (localPosition - v.Position).Magnitude
							local teleported = false

							if Network.Enabled and distance <= NETWORK_RANGE and isnetworkowner(v) then
								v.CFrame = CFrame.new(localPosition - Vector3.new(0, 3, 0))
								teleported = true
							end

							if teleported or distance <= Range.Value then
								if not teleported and Lower.Enabled and (localPosition.Y - v.Position.Y) < (entitylib.character.HipHeight - 1) then
									continue
								end

								nextTry[v] = now + RETRY_DELAY
								sent += 1
								local item = v
								task.spawn(function()
									bedwars.Client:Get(remotes.PickupItem):CallServerAsync({
										itemDrop = item
									}):andThen(function(suc)
										if suc and bedwars.SoundList then
											bedwars.SoundManager:playSound(bedwars.SoundList.PICKUP_ITEM_DROP)
											local meta = bedwars.ItemMeta[item.Name]
											local sound = meta and meta.pickUpOverlaySound
											if sound then
												bedwars.SoundManager:playSound(sound, {
													position = item.Position,
													volumeMultiplier = 0.9
												})
											end
										end
									end)
								end)
							end
						end
					end
					task.wait(0.1)
				until not PickupRange.Enabled
			end
		end,
		Tooltip = 'Picks up items from a farther distance'
	})
	Range = PickupRange:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 10,
		Default = 10,
		Suffix = function(val) 
			return val == 1 and 'stud' or 'studs' 
		end
	})
	Network = PickupRange:CreateToggle({
		Name = 'Network TP',
		Default = true
	})
	Lower = PickupRange:CreateToggle({Name = 'Feet Check'})
end)
	
run(function()
	local BlinkPickup
	local Diamonds
	local Emeralds
	local BlinkDelay
	local MaxDistance
	local Pause
	local TryFirst
	local PullOwned
	local PullRange
	local HoldCamera

	-- Drops this close are already picked up by the game's own pickup check.
	local NORMAL_REACH = 6
	-- Seconds before asking again for a drop the server refused (full stack, too far...).
	local REFUSED_RETRY = 4

	-- Sends the same pickup request the game sends and waits for the server's answer.
	local function requestPickup(item)
		local remoteName = (type(remotes.PickupItem) == 'string' and remotes.PickupItem ~= '') and remotes.PickupItem or 'PickupItemDrop'
		local done, accepted = false, false
		local sent = pcall(function()
			bedwars.Client:Get(remoteName):CallServerAsync({
				itemDrop = item
			}):andThen(function(suc)
				accepted = suc and true or false
				done = true
			end, function()
				done = true
			end)
		end)
		if not sent then
			return false
		end
		local deadline = tick() + 0.8
		while not done and tick() < deadline do
			task.wait()
		end
		return accepted
	end

	-- Same readiness rules the game's own pickup check uses.
	local function wanted(item)
		if not item.Parent then
			return false
		end
		local name = item.Name
		if not ((name == 'diamond' and Diamonds.Enabled) or (name == 'emerald' and Emeralds.Enabled)) then
			return false
		end
		local ready = item:GetAttribute('PickupReadyTime')
		if ready == nil or ready >= workspace:GetServerTimeNow() then
			return false
		end
		if tick() - (item:GetAttribute('ClientDropTime') or 0) < 2 then
			return false
		end
		return true
	end

	BlinkPickup = vape.Categories.Utility:CreateModule({
		Name = 'BlinkPickup',
		Function = function(callback)
			if not callback then
				return
			end
			local items = collection('ItemDrop', BlinkPickup)
			local nextTry = setmetatable({}, {__mode = 'k'})
			local refusedInARow = 0
			local bestAccepted = 0

			repeat
				task.wait(Pause.Value)
				if not entitylib.isAlive or entitylib.character.Humanoid.Health <= 0 then
					continue
				end
				if lplr:GetAttribute('BlockItemPickup') == true then
					continue
				end

				local root = entitylib.character.RootPart
				local origin = root.Position
				local now = tick()
				local target, targetDistance = nil, math.huge
				for _, v in items do
					if (nextTry[v] or 0) <= now and wanted(v) then
						local distance = (v.Position - origin).Magnitude
						if distance > NORMAL_REACH and distance <= MaxDistance.Value and distance < targetDistance then
							target, targetDistance = v, distance
						end
					end
				end
				if not target then
					continue
				end
				nextTry[target] = now + 1

				-- 0) If this client already controls the drop's physics, bring the drop to us
				--    instead of moving ourselves. Only drops we own can be moved this way.
				local accepted = false
				if PullOwned.Enabled and targetDistance <= PullRange.Value and isnetworkowner and isnetworkowner(target) then
					target.CFrame = CFrame.new(origin - Vector3.new(0, 3, 0))
					task.wait(0.08)
					if target.Parent then
						accepted = requestPickup(target)
					else
						accepted = true
					end
				end

				-- 1) Ask from where we are. If the server takes it, nobody ever sees a teleport.
				if not accepted and TryFirst.Enabled then
					accepted = requestPickup(target)
					if accepted and targetDistance > bestAccepted then
						bestAccepted = targetDistance
						if targetDistance > 10 then
							notif('BlinkPickup', string.format('The server accepted a pickup from %d studs away.', targetDistance), 4)
						end
					end
				end

				-- 2) Otherwise hop to it long enough for the server to see us there, ask, and
				--    hop straight back. The server (and so other players) do see this hop.
				if not accepted and target.Parent then
					local home = root.CFrame
					local velocity = root.AssemblyLinearVelocity
					-- Hold the view where it is, so on this screen nothing seems to move.
					local camType, camCFrame = gameCamera.CameraType, gameCamera.CFrame
					local camHold
					if HoldCamera.Enabled then
						gameCamera.CameraType = Enum.CameraType.Scriptable
						camHold = runService.RenderStepped:Connect(function()
							gameCamera.CFrame = camCFrame
						end)
					end
					pcall(function()
						root.CFrame = CFrame.new(target.Position + Vector3.new(0, 2, 0)) * home.Rotation
						root.AssemblyLinearVelocity = Vector3.zero
						task.wait(BlinkDelay.Value)
						-- Everything piled at this spot is taken in the same hop (up to 5 at once,
						-- the same most the game's own pickup sends together).
						local batch = {target}
						for _, v in items do
							if #batch >= 5 then
								break
							end
							if v ~= target and wanted(v) and (nextTry[v] or 0) <= tick() and (v.Position - target.Position).Magnitude <= NORMAL_REACH - 1 then
								table.insert(batch, v)
							end
						end
						local pending = #batch
						for _, v in batch do
							nextTry[v] = tick() + 1
							task.spawn(function()
								local got = requestPickup(v)
								if v == target then
									accepted = got
								end
								pending -= 1
							end)
						end
						local deadline = tick() + 1.5
						while pending > 0 and tick() < deadline do
							task.wait()
						end
					end)
					if camHold then
						camHold:Disconnect()
						gameCamera.CameraType = camType
					end
					if root.Parent then
						root.CFrame = home
						root.AssemblyLinearVelocity = velocity
					end
				end

				if accepted then
					refusedInARow = 0
					if bedwars.SoundList and bedwars.SoundManager then
						pcall(function()
							bedwars.SoundManager:playSound(bedwars.SoundList.PICKUP_ITEM_DROP)
						end)
					end
				else
					refusedInARow += 1
					nextTry[target] = tick() + REFUSED_RETRY
					if refusedInARow >= 3 then
						refusedInARow = 0
						notif('BlinkPickup', 'The server keeps refusing these pickups (full stack, or too far). Pausing for a moment.', 4, 'warning')
						task.wait(3)
					end
				end
			until not BlinkPickup.Enabled
		end,
		Tooltip = 'Collects far diamonds and emeralds: asks the server\nfrom where you stand, and hops to the drop if it says no.'
	})
	Diamonds = BlinkPickup:CreateToggle({
		Name = 'Diamonds',
		Default = true
	})
	Emeralds = BlinkPickup:CreateToggle({
		Name = 'Emeralds',
		Default = true
	})
	HoldCamera = BlinkPickup:CreateToggle({
		Name = 'Hold my camera',
		Default = true,
		Tooltip = 'Keeps your view still during the hop so you do not\nsee yourself move. Other players still see it.'
	})
	PullOwned = BlinkPickup:CreateToggle({
		Name = 'Pull drops you control',
		Default = true,
		Tooltip = 'Moves the drop to you instead of moving you.\nOnly works on drops your client controls, which are\nusually the ones near you.'
	})
	PullRange = BlinkPickup:CreateSlider({
		Name = 'Pull range',
		Min = 5,
		Max = 200,
		Default = 25,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	TryFirst = BlinkPickup:CreateToggle({
		Name = 'Ask without moving first',
		Default = true,
		Tooltip = 'Try the pickup from where you are before hopping.\nShows how far the server really lets you reach.'
	})
	BlinkDelay = BlinkPickup:CreateSlider({
		Name = 'Hop time',
		Min = 0.03,
		Max = 0.5,
		Default = 0.12,
		Decimal = 100,
		Suffix = 's',
		Tooltip = 'How long you stay at the drop before asking.\nToo short and the server has not seen you there yet.\nLonger is more visible to other players.'
	})
	MaxDistance = BlinkPickup:CreateSlider({
		Name = 'Max distance',
		Min = 20,
		Max = 2000,
		Default = 600,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Pause = BlinkPickup:CreateSlider({
		Name = 'Pause between',
		Min = 0.1,
		Max = 2,
		Default = 0.3,
		Decimal = 100,
		Suffix = 's'
	})
end)
	
run(function()
	local RavenTP
	
	RavenTP = vape.Categories.Utility:CreateModule({
		Name = 'RavenTP',
		Function = function(callback)
			if callback then
				RavenTP:Toggle()
				local plr = entitylib.EntityMouse({
					Range = 1000,
					Players = true,
					Part = 'RootPart'
				})
	
				if getItem('raven') and plr then
					bedwars.Client:Get(remotes.SpawnRaven):CallServerAsync():andThen(function(projectile)
						if projectile then
							local bodyforce = Instance.new('BodyForce')
							bodyforce.Force = Vector3.new(0, projectile.PrimaryPart.AssemblyMass * workspace.Gravity, 0)
							bodyforce.Parent = projectile.PrimaryPart
	
							if plr then
								task.spawn(function()
									for _ = 1, 20 do
										if plr.RootPart and projectile then
											projectile:SetPrimaryPartCFrame(CFrame.lookAlong(plr.RootPart.Position, gameCamera.CFrame.LookVector))
										end
										task.wait(0.05)
									end
								end)
								task.wait(0.3)
								bedwars.RavenController:detonateRaven()
							end
						end
					end)
				end
			end
		end,
		Tooltip = 'Spawns and teleports a raven to a player\nnear your mouse.'
	})
end)
	
run(function()
	local Scaffold
	local Expand
	local Tower
	local Downwards
	local Diagonal
	local LimitItem
	local Mouse
	local adjacent, lastpos, label = {}, Vector3.zero
	
	for x = -3, 3, 3 do
		for y = -3, 3, 3 do
			for z = -3, 3, 3 do
				local vec = Vector3.new(x, y, z)
				if vec ~= Vector3.zero then
					table.insert(adjacent, vec)
				end
			end
		end
	end
	
	local function nearCorner(poscheck, pos)
		local startpos = poscheck - Vector3.new(3, 3, 3)
		local endpos = poscheck + Vector3.new(3, 3, 3)
		local check = poscheck + (pos - poscheck).Unit * 100
		return Vector3.new(math.clamp(check.X, startpos.X, endpos.X), math.clamp(check.Y, startpos.Y, endpos.Y), math.clamp(check.Z, startpos.Z, endpos.Z))
	end
	
	local function blockProximity(pos)
		local mag, returned = 60
		local tab = getBlocksInPoints(bedwars.BlockController:getBlockPosition(pos - Vector3.new(21, 21, 21)), bedwars.BlockController:getBlockPosition(pos + Vector3.new(21, 21, 21)))
		for _, v in tab do
			local blockpos = nearCorner(v, pos)
			local newmag = (pos - blockpos).Magnitude
			if newmag < mag then
				mag, returned = newmag, blockpos
			end
		end
		table.clear(tab)
		return returned
	end
	
	local function checkAdjacent(pos)
		for _, v in adjacent do
			if getPlacedBlock(pos + v) then
				return true
			end
		end
		return false
	end
	-- Block to scaffold with: the held block, or (without Limit to items) wool first, then any block
	local function getScaffoldBlock()
		if store.hand and store.hand.toolType == 'block' and store.hand.tool then
			local held = getItem(store.hand.tool.Name)
			return store.hand.tool.Name, held and held.amount or 0
		end
		if LimitItem and LimitItem.Enabled then
			return nil, 0
		end
		local wool, amount = getWool()
		if wool then
			return wool, amount
		end
		for _, item in store.inventory.inventory.items do
			local meta = bedwars.ItemMeta[item.itemType]
			if meta and meta.block then
				return item.itemType, item.amount
			end
		end
		return nil, 0
	end
	
	Scaffold = vape.Categories.Utility:CreateModule({
		Name = 'Scaffold',
		Function = function(callback)
			if label then
				label.Visible = callback
			end
	
			if callback then
				repeat
					if entitylib.isAlive then
						local wool, amount = getScaffoldBlock()
	
						if Mouse.Enabled then
							if not inputService:IsMouseButtonPressed(0) then
								wool = nil
							end
						end
	
						if label then
							amount = amount or 0
							label.Text = amount..' <font color="rgb(170, 170, 170)">(Scaffold)</font>'
							label.TextColor3 = Color3.fromHSV((amount / 128) / 2.8, 0.86, 1)
						end
	
						if wool then
							local root = entitylib.character.RootPart
							if Tower.Enabled and inputService:IsKeyDown(Enum.KeyCode.Space) and (not inputService:GetFocusedTextBox()) then
								root.Velocity = Vector3.new(root.Velocity.X, 38, root.Velocity.Z)
							end
	
							for i = Expand.Value, 1, -1 do
								local currentpos = roundPos(root.Position - Vector3.new(0, entitylib.character.HipHeight + (Downwards.Enabled and inputService:IsKeyDown(Enum.KeyCode.LeftShift) and 4.5 or 1.5), 0) + entitylib.character.Humanoid.MoveDirection * (i * 3))
								if Diagonal.Enabled then
									if math.abs(math.round(math.deg(math.atan2(-entitylib.character.Humanoid.MoveDirection.X, -entitylib.character.Humanoid.MoveDirection.Z)) / 45) * 45) % 90 == 45 then
										local dt = (lastpos - currentpos)
										if ((dt.X == 0 and dt.Z ~= 0) or (dt.X ~= 0 and dt.Z == 0)) and ((lastpos - root.Position) * Vector3.new(1, 0, 1)).Magnitude < 2.5 then
											currentpos = lastpos
										end
									end
								end
	
								local block, blockpos = getPlacedBlock(currentpos)
								if not block then
									blockpos = checkAdjacent(blockpos * 3) and blockpos * 3 or blockProximity(currentpos)
									if blockpos then
										task.spawn(bedwars.placeBlock, blockpos, wool, false)
									end
								end
								lastpos = currentpos
							end
						end
					end
	
					task.wait(0.03)
				until not Scaffold.Enabled
			else
				Label = nil
			end
		end,
		Tooltip = 'Helps you make bridges/scaffold walk.'
	})
	Expand = Scaffold:CreateSlider({
		Name = 'Expand',
		Min = 1,
		Max = 6
	})
	Tower = Scaffold:CreateToggle({
		Name = 'Tower',
		Default = true
	})
	Downwards = Scaffold:CreateToggle({
		Name = 'Downwards',
		Default = true
	})
	Diagonal = Scaffold:CreateToggle({
		Name = 'Diagonal',
		Default = true
	})
	LimitItem = Scaffold:CreateToggle({Name = 'Limit to items'})
	Mouse = Scaffold:CreateToggle({Name = 'Require mouse down'})
	Count = Scaffold:CreateToggle({
		Name = 'Block Count',
		Function = function(callback)
			if callback then
				label = Instance.new('TextLabel')
				label.Size = UDim2.fromOffset(100, 20)
				label.Position = UDim2.new(0.5, 6, 0.5, 60)
				label.BackgroundTransparency = 1
				label.AnchorPoint = Vector2.new(0.5, 0)
				label.Text = '0'
				label.TextColor3 = Color3.new(0, 1, 0)
				label.TextSize = 18
				label.RichText = true
				label.Font = Enum.Font.Arial
				label.Visible = Scaffold.Enabled
				label.Parent = vape.gui
			else
				label:Destroy()
				label = nil
			end
		end
	})
end)
	
run(function()
	local ShopTierBypass
	-- The game builds the shop fresh each time and hands back copies, so there is no master
	-- list to change. The shop list comes from getShop, and single buys go through getShopItem.
	-- We wrap both and strip the tier flag off every item, so each tier shows as its own buyable
	-- item (e.g. diamond pickaxe without owning iron first) instead of one slot that upgrades.
	local origGetShop
	local origGetItem

	local function strip(item)
		if type(item) == 'table' then
			item.tiered = nil
			item.nextTier = nil
		end
		return item
	end

	ShopTierBypass = vape.Categories.Utility:CreateModule({
		Name = 'ShopTierBypass',
		Function = function(callback)
			if callback then
				repeat task.wait() until store.shopLoaded or not ShopTierBypass.Enabled
				if ShopTierBypass.Enabled and bedwars.Shop then
					-- Hook the single-buy lookup first, so the list hook below can use the real one
					if not origGetItem and type(bedwars.Shop.getShopItem) == 'function' then
						origGetItem = bedwars.Shop.getShopItem
						bedwars.Shop.getShopItem = function(...)
							return strip(origGetItem(...))
						end
					end
					if not origGetShop and type(bedwars.Shop.getShop) == 'function' then
						origGetShop = bedwars.Shop.getShop
						bedwars.Shop.getShop = function(...)
							local list = origGetShop(...)
							if type(list) == 'table' then
								-- What is already in the shop list
								local seen = {}
								for _, item in list do
									if type(item) == 'table' and item.itemType then
										seen[item.itemType] = true
									end
								end
								-- For every item that upgrades (pickaxe, armor, etc.), pull in each
								-- higher tier as its own item, so you can buy diamond without owning iron
								local extra = {}
								for _, item in list do
									if type(item) == 'table' then
										local nextType = item.nextTier
										while nextType and not seen[nextType] do
											seen[nextType] = true
											local ok, tierItem = pcall(origGetItem, nextType, lplr)
											if not ok or type(tierItem) ~= 'table' then
												break
											end
											local following = tierItem.nextTier
											strip(tierItem)
											table.insert(extra, tierItem)
											nextType = following
										end
									end
								end
								for _, item in list do
									strip(item)
								end
								for _, item in extra do
									table.insert(list, item)
								end
							end
							return list
						end
					end
				end
			else
				if origGetShop then
					bedwars.Shop.getShop = origGetShop
					origGetShop = nil
				end
				if origGetItem then
					bedwars.Shop.getShopItem = origGetItem
					origGetItem = nil
				end
			end
		end,
		Tooltip = 'Lets you buy things like armor early.'
	})
end)
	
run(function()
	local StaffDetector
	local Mode
	local Clans
	local Party
	local Profile
	local Users
	local AlertDuration
	local ClosetDetect

	local blacklistedclans = {'gg', 'gg2', 'DV', 'DV2'}
	local blacklisteduserids = {1502104539, 3826146717, 4531785383, 1049767300, 4926350670, 653085195, 184655415, 2752307430, 5087196317, 5744061325, 1536265275}

	local blacklistedusernames = {}
	local apiModNames = {}

	local teamNameMap = { [1] = 'Blue', [2] = 'Orange', [3] = 'Pink', [4] = 'Yellow' }
	local joined = {}
	local detectedPlayers = {}
	local processing = {}

		local listsLoaded = false
		task.spawn(function()
			listsLoaded = true
		end)

	getgenv()._aerov4_staffCounts = {spec=0, closet=0, mod=0, impossible=0}
	local function refreshStaffCounts()
		local c = {spec=0, closet=0, mod=0, impossible=0}
		for _, data in pairs(detectedPlayers) do
			local ct = data.checktype
			if ct == 'spectator' then c.spec += 1
			elseif ct == 'closet' then c.closet += 1
			elseif ct == 'impossible_join' then c.impossible += 1
			else c.mod += 1 end
		end
		getgenv()._aerov4_staffCounts = c
		vapeEvents.StaffCountUpdate:Fire()
	end

	local function staffFunction(plr, checktype)
		if detectedPlayers[plr.UserId] then return end
		if not vape.Loaded then repeat task.wait() until vape.Loaded end
		local duration = AlertDuration.Value
		local playerName = plr.Name
		local playerId = plr.UserId
		detectedPlayers[playerId] = {name=playerName, checktype=checktype, detectedTime=tick()}
		notif('StaffDetector', 'Staff Detected (' .. checktype .. '): ' .. playerName .. ' (' .. playerId .. ')', duration, 'alert')
		whitelist.customtags[playerName] = {{text='GAME STAFF', color=Color3.new(1,0,0)}}
		local isClanCheck = checktype:find('clan')
		if Party.Enabled and not isClanCheck then pcall(bedwars.PartyController.leaveParty) end
		local modeValue = Mode.Value
		if modeValue == 'Uninject' then
			task.spawn(function() vape:Uninject() end)
			game:GetService('StarterGui'):SetCore('SendNotification', {Title='StaffDetector',Text='Staff Detected ('..checktype..')\n'..playerName..' ('..playerId..')',Duration=duration})
		elseif modeValue == 'Requeue' then
			pcall(bedwars.QueueController.leaveQueue)
			bedwars.QueueController:joinQueue(store.queueType)
		elseif modeValue == 'Profile' then
			vape.Save = function() end
			if vape.Profile ~= Profile.Value then vape:Load(true, Profile.Value) end
		elseif modeValue == 'AutoConfig' then
			local safe = {AutoClicker=true,Reach=true,Sprint=true,HitFix=true,StaffDetector=true}
			vape.Save = function() end
			for i, v in vape.Modules do
				if not (safe[i] or v.Category == 'Render') then
					if v.Enabled then v:Toggle() end
					v:SetBind('')
				end
			end
		end
		refreshStaffCounts()
	end

	local function closetFunction(plr)
		if detectedPlayers[plr.UserId] then return end
		if not vape.Loaded then repeat task.wait() until vape.Loaded end
		local teamNum = tonumber(plr:GetAttribute('Team'))
		local team = teamNum and teamNameMap[teamNum] or 'Unknown'
		detectedPlayers[plr.UserId] = {name=plr.Name, checktype='closet', detectedTime=tick()}
		notif('StaffDetector', 'KNOWN CLOSETCHEATER: ' .. plr.Name .. ' | Team: ' .. team, AlertDuration.Value, 'alert')
		whitelist.customtags[plr.Name] = {{text='CHEATER', color=Color3.fromRGB(255,140,0)}}
		refreshStaffCounts()
	end

	local function checkCloset(plr)
		if not ClosetDetect or not ClosetDetect.Enabled then return false end
		if plr == lplr then return false end
		if blacklistedusernames[plr.Name:lower()] then
			task.spawn(function()
				local waited = 0
				while not plr:GetAttribute('Team') and waited < 10 do
					task.wait(0.5) waited += 0.5
				end
				closetFunction(plr)
			end)
			return true
		end
		return false
	end

	local function playerAdded(plr)
		joined[plr.UserId] = plr.Name
		if plr == lplr then return end
		if processing[plr.UserId] then return end
		processing[plr.UserId] = true

		if not listsLoaded then
			local t = tick()
			repeat task.wait(0.1) until listsLoaded or (tick()-t > 3)
		end

		if checkCloset(plr) then processing[plr.UserId] = nil return end

		if table.find(blacklisteduserids, plr.UserId) or (Users and table.find(Users.ListEnabled, tostring(plr.UserId))) then
			staffFunction(plr, 'blacklisted_user')
			processing[plr.UserId] = nil
			return
		end

		if apiModNames[plr.Name:lower()] then
			staffFunction(plr, 'known_mod')
			processing[plr.UserId] = nil
			return
		end

		local function spectatorFunction(plr)
			if detectedPlayers[plr.UserId] then return end
			if not vape.Loaded then repeat task.wait() until vape.Loaded end
			detectedPlayers[plr.UserId] = {name=plr.Name, checktype='spectator', detectedTime=tick()}
			notif('StaffDetector', 'Spectator: '..plr.Name..' ('..tostring(plr.UserId)..') [Has friend in server]', AlertDuration.Value, 'warning')
			refreshStaffCounts()
		end

		local function checkJoin()
			if not plr:GetAttribute('Team') and plr:GetAttribute('Spectator') then
				local hasFriend = false
				for _, sp in ipairs(playersService:GetPlayers()) do
					if sp ~= plr then
						local ok, res = pcall(function() return plr:IsFriendsWith(sp.UserId) end)
						if ok and res then hasFriend = true break end
					end
				end
				if hasFriend then spectatorFunction(plr) else staffFunction(plr, 'impossible_join') end
				return true
			end
			return false
		end

		local spectatorConnection
		spectatorConnection = plr:GetAttributeChangedSignal('Spectator'):Connect(function()
			if checkJoin() then spectatorConnection:Disconnect() processing[plr.UserId] = nil end
		end)
		StaffDetector:Clean(spectatorConnection)

		if checkJoin() then processing[plr.UserId] = nil return end

		if Clans.Enabled then
			local function checkClanTag()
				local clanTag = plr:GetAttribute('ClanTag')
				if clanTag and table.find(blacklistedclans, clanTag) then
					staffFunction(plr, 'blacklisted_clan_' .. clanTag:lower())
				end
			end
			if plr:GetAttribute('ClanTag') then
				checkClanTag()
			else
				local clanConnection
				clanConnection = plr:GetAttributeChangedSignal('ClanTag'):Connect(function()
					clanConnection:Disconnect()
					checkClanTag()
				end)
				StaffDetector:Clean(clanConnection)
				task.delay(5, function() if clanConnection then clanConnection:Disconnect() end end)
			end
		end

		processing[plr.UserId] = nil
	end

	local function playerRemoving(plr)
		local userId = plr.UserId
		joined[userId] = nil
		processing[userId] = nil
		if detectedPlayers[userId] then
			local data = detectedPlayers[userId]
			notif('StaffDetector', data.name .. ' (' .. data.checktype .. ') has left the server', AlertDuration.Value, 'warning')
			if whitelist.customtags[data.name] then whitelist.customtags[data.name] = nil end
			detectedPlayers[userId] = nil
			refreshStaffCounts()
		end
	end

	StaffDetector = vape.Categories.Utility:CreateModule({
		Name = 'StaffDetector',
		Function = function(callback)
			if callback then
				StaffDetector:Clean(playersService.PlayerAdded:Connect(playerAdded))
				StaffDetector:Clean(playersService.PlayerRemoving:Connect(playerRemoving))
				for _, v in playersService:GetPlayers() do task.spawn(playerAdded, v) end
			else
				table.clear(joined) table.clear(processing) table.clear(detectedPlayers)
				refreshStaffCounts()
			end
		end,
		Tooltip = 'Detects people with a staff rank ingame'
	})

	Mode = StaffDetector:CreateDropdown({Name='Mode',List={'Uninject','Profile','Requeue','AutoConfig','Notify'},Function=function(val) if Profile.Object then Profile.Object.Visible = val=='Profile' end end})
	AlertDuration = StaffDetector:CreateSlider({Name='Alert Duration',Min=5,Max=120,Default=60,Suffix='s',Tooltip='How long the alert notification stays on screen'})
	Clans = StaffDetector:CreateToggle({Name='Blacklist clans',Default=true})
	Party = StaffDetector:CreateToggle({Name='Leave party'})
	ClosetDetect = StaffDetector:CreateToggle({Name='Known Cheaters',Default=true,Tooltip='Alerts when a known closet cheater joins your game'})
	Profile = StaffDetector:CreateTextBox({Name='Profile',Default='default',Darker=true,Visible=false})
	Users = StaffDetector:CreateTextList({Name='Users',Placeholder='player (userid)',Function=function() end})
	task.defer(function() if Profile and Profile.Object then Profile.Object.Visible = (Mode.Value=='Profile') end end)
end)

	
run(function()
	TrapDisabler = vape.Categories.Utility:CreateModule({
		Name = 'TrapDisabler',
		Tooltip = 'Disables Snap Traps'
	})
end)
	
run(function()
	vape.Categories.World:CreateModule({
		Name = 'Anti-AFK',
		Function = function(callback)
			if callback then
				for _, v in getconnections(lplr.Idled) do
					v:Disconnect()
				end
	
				for _, v in getconnections(runService.Heartbeat) do
					if type(v.Function) == 'function' and table.find(debug.getconstants(v.Function), remotes.AfkStatus) then
						v:Disconnect()
					end
				end
	
				bedwars.Client:Get(remotes.AfkStatus):SendToServer({
					afk = false
				})
			end
		end,
		Tooltip = 'Lets you stay ingame without getting kicked'
	})
end)
	
run(function()
	local AutoSuffocate
	local Range
	local LimitItem
	
	local function fixPosition(pos)
		return bedwars.BlockController:getBlockPosition(pos) * 3
	end
	
	AutoSuffocate = vape.Categories.World:CreateModule({
		Name = 'AutoSuffocate',
		Function = function(callback)
			if callback then
				repeat
					local item = store.hand.toolType == 'block' and store.hand.tool.Name or not LimitItem.Enabled and getWool()
	
					if item then
						local plrs = entitylib.AllPosition({
							Part = 'RootPart',
							Range = Range.Value,
							Players = true
						})
	
						for _, ent in plrs do
							local needPlaced = {}
	
							for _, side in Enum.NormalId:GetEnumItems() do
								side = Vector3.fromNormalId(side)
								if side.Y ~= 0 then continue end
	
								side = fixPosition(ent.RootPart.Position + side * 2)
								if not getPlacedBlock(side) then
									table.insert(needPlaced, side)
								end
							end
	
							if #needPlaced < 3 then
								table.insert(needPlaced, fixPosition(ent.Head.Position))
								table.insert(needPlaced, fixPosition(ent.RootPart.Position - Vector3.new(0, 1, 0)))
	
								for _, pos in needPlaced do
									if not getPlacedBlock(pos) then
										task.spawn(bedwars.placeBlock, pos, item)
										break
									end
								end
							end
						end
					end
	
					task.wait(0.09)
				until not AutoSuffocate.Enabled
			end
		end,
		Tooltip = 'Places blocks on nearby confined entities'
	})
	Range = AutoSuffocate:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 20,
		Default = 20,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	LimitItem = AutoSuffocate:CreateToggle({
		Name = 'Limit to Items',
		Default = true
	})
end)
	
run(function()
	local AutoTool
	local old, event
	
	local function switchHotbarItem(block)
		if block and not block:GetAttribute('NoBreak') and not block:GetAttribute('Team'..(lplr:GetAttribute('Team') or 0)..'NoBreak') then
			local tool, slot = store.tools[bedwars.ItemMeta[block.Name].block.breakType], nil
			if tool then
				for i, v in store.inventory.hotbar do
					if v.item and v.item.itemType == tool.itemType then slot = i - 1 break end
				end
	
				if hotbarSwitch(slot) then
					if inputService:IsMouseButtonPressed(0) then 
						event:Fire() 
					end
					return true
				end
			end
		end
	end
	
	AutoTool = vape.Categories.World:CreateModule({
		Name = 'AutoTool',
		Function = function(callback)
			if callback then
				event = Instance.new('BindableEvent')
				AutoTool:Clean(event)
				AutoTool:Clean(event.Event:Connect(function()
					contextActionService:CallFunction('block-break', Enum.UserInputState.Begin, newproxy(true))
				end))
				old = bedwars.BlockBreaker.hitBlock
				bedwars.BlockBreaker.hitBlock = function(self, maid, raycastparams, ...)
					local block = self.clientManager:getBlockSelector():getMouseInfo(1, {ray = raycastparams})
					if switchHotbarItem(block and block.target and block.target.blockInstance or nil) then return end
					return old(self, maid, raycastparams, ...)
				end
			else
				bedwars.BlockBreaker.hitBlock = old
				old = nil
			end
		end,
		Tooltip = 'Automatically selects the correct tool'
	})
end)
run(function()
    local BedProtector
    local PlaceRange
    local Blacklist
    local Mode
    local Smart
    local Switch
    local Layers
    local PlaceHz
    local AutoPatch
    local AutoPatchRange
    local ProtectedLayers
    local PlacementSpeed

    local function getBedNear()
        local best, bestDist = nil, math.huge
        for _, v in collectionService:GetTagged('bed') do
            if not v:GetAttribute('Team' .. (lplr:GetAttribute('Team') or -1) .. 'NoBreak') then continue end
            local d = entitylib.isAlive and (entitylib.character.RootPart.Position - v.Position).Magnitude or math.huge
            if d < bestDist then
                best, bestDist = v, d
            end
        end
        return best
    end

    local function getBlocks()
        local blocks = {}
        for _, item in store.inventory.inventory.items do
            local block = bedwars.ItemMeta[item.itemType].block
            if
                block and not table.find(Blacklist.ListEnabled, item.itemType:find('wool') and 'wool' or item.itemType)
            then
                table.insert(blocks, { item.itemType, block.health, item.tool })
            end
        end
        table.sort(blocks, function(a, b)
            return a[2] > b[2]
        end)
        return blocks
    end

    local function getPyramid(size, grid)
        local positions = {}
        for h = size, 0, -1 do
            for w = h, 0, -1 do
                table.insert(positions, Vector3.new(w, (size - h), ((h + 1) - w)) * grid)
                table.insert(positions, Vector3.new(w * -1, (size - h), ((h + 1) - w)) * grid)
                table.insert(positions, Vector3.new(w, (size - h), (h - w) * -1) * grid)
                table.insert(positions, Vector3.new(w * -1, (size - h), (h - w) * -1) * grid)
            end
        end
        return positions
    end

    local function isEnemy(player)
        if not player then return false end
        local myTeam = lplr:GetAttribute('Team')
        return player:GetAttribute('Team') ~= myTeam
    end

    local function isWithinProtectedLayers(worldPos, bed)
        if not bed then return false end
        local relPos = bed.CFrame:PointToObjectSpace(worldPos)
        local gx = math.floor(relPos.X / 3 + 0.5)
        local gy = math.floor(relPos.Y / 3 + 0.5)
        local gz = math.floor(relPos.Z / 3 + 0.5)
        local maxLayer = ProtectedLayers.Value
        for layer = 1, maxLayer do
            for _, pos in getPyramid(layer, 3) do
                local px = math.floor(pos.X / 3 + 0.5)
                local py = math.floor(pos.Y / 3 + 0.5)
                local pz = math.floor(pos.Z / 3 + 0.5)
                if px == gx and py == gy and pz == gz then
                    return true
                end
            end
        end
        return false
    end

    BedProtector = vape.Categories.World:CreateModule({
        Name = 'Draco X2',
        Function = function(callback)
            if callback then
                BedProtector:Clean(vapeEvents.BreakBlockEvent.Event:Connect(function(data)
                    if not BedProtector.Enabled then return end
                    if not AutoPatch.Enabled then return end
                    if not entitylib.isAlive then return end
                    if not isEnemy(data.player) then return end

                    local worldPos = data.blockRef.blockPosition * 3
                    local bed = getBedNear()
                    if not bed then return end
                    if (entitylib.character.RootPart.Position - worldPos).Magnitude > AutoPatchRange.Value then return end
                    if not isWithinProtectedLayers(worldPos, bed) then return end
                    if getPlacedBlock(worldPos) then return end

                    local blocks = getBlocks()
                    if #blocks == 0 then return end
                    local block = blocks[1]

                    task.spawn(function()
                        if PlacementSpeed.Value > 0 then
                            task.wait(PlacementSpeed.Value / 1000)
                        end

                        if getPlacedBlock(worldPos) then return end

                        local old = store.hand and store.hand.tool and getHotbar(store.hand.tool) or nil
                        local switched = false

                        if Switch.Enabled then
                            local hotbar = getHotbar(block[3])
                            if hotbar and hotbarSwitch(hotbar) then
                                switched = true
                                task.wait()
                            end
                        end

                        bedwars.placeBlock(worldPos, block[1], false)

                        if switched and old then
                            task.wait()
                            hotbarSwitch(old)
                        end
                    end)
                end))

                repeat
                    local bed = getBedNear()
                    if bed then
                        for i, block in getBlocks() do
                            if i > Layers.Value then
                                break
                            end
                            local switch, old = Switch.Enabled, store.hand and store.hand.tool and getHotbar(store.hand.tool) or nil
                            local hotbar = nil

                            if switch then
                                hotbar = getHotbar(block[3])
                            end

                            for _, pos in getPyramid(i, 3) do
                                if not BedProtector.Enabled then
                                    break
                                end
                                pos = (bed.CFrame * CFrame.new(pos)).Position
                                if getPlacedBlock(pos) then
                                    continue
                                end
                                if entitylib.isAlive and (entitylib.character.RootPart.Position - pos).Magnitude > PlaceRange.Value then
                                    continue
                                end
                                if hotbar and hotbarSwitch(hotbar) then
                                    task.wait()
                                end
                                task.spawn(bedwars.placeBlock, pos, block[1], false)
                                task.wait(1 / PlaceHz.Value)
                            end

                            if switch and old and hotbarSwitch(old) then
                                task.wait()
                            end
                        end
                    else
                        if Mode.Value == 'On Key' then
                            notif('Draco X2', 'Unable to locate bed', 5)
                            BedProtector:Toggle()
                        end
                    end
                    task.wait(0.5)
                    if Mode.Value == 'On Key' then
                        BedProtector:Toggle()
                        break
                    end
                until not BedProtector.Enabled
            end
        end,
        Tooltip = 'Automatically places and defends blocks around the bed.'
    })

    Mode = BedProtector:CreateDropdown({
        Name = 'Mode',
        List = {'Toggle', 'On Key'},
        Default = 'Toggle',
        Function = function(val)
            if Smart then
                Smart.Object.Visible = val == 'Toggle'
            end
        end,
    })
    Blacklist = BedProtector:CreateTextList({
        Name = 'Blacklist',
        Default = {'siege_tnt', 'tnt'},
    })
    PlaceRange = BedProtector:CreateSlider({
        Name = 'Place Range',
        Min = 1,
        Max = 40,
        Default = 15,
    })
    Layers = BedProtector:CreateSlider({
        Name = 'Layers',
        Min = 1,
        Max = 8,
        Default = 3,
        Suffix = function(v) return v == 1 and 'layer' or 'layers' end,
        Tooltip = 'How many pyramid layers to build around the bed; set to 1 to only build the closest layer'
    })
    PlaceHz = BedProtector:CreateSlider({
        Name = 'Place Hz',
        Min = 1,
        Max = 20,
        Default = 10,
        Suffix = 'hz',
        Tooltip = 'How many blocks to place per second; higher = faster'
    })
    Switch = BedProtector:CreateToggle({Name = 'Auto Switch'})
    Smart = BedProtector:CreateToggle({Name = 'Smart', Default = true})
    AutoPatch = BedProtector:CreateToggle({
        Name = 'AutoPatch',
        Default = false,
        Tooltip = 'When enabled, automatically replaces blocks broken by enemies within the protected layers'
    })
    AutoPatchRange = BedProtector:CreateSlider({
        Name = 'AutoPatch Range',
        Min = 1,
        Max = 40,
        Default = 15,
        Suffix = 'studs',
        Tooltip = 'How far from your character AutoPatch will replace broken blocks'
    })
    ProtectedLayers = BedProtector:CreateSlider({
        Name = 'Protected Layers',
        Min = 1,
        Max = 8,
        Default = 2,
        Suffix = function(v) return v == 1 and 'layer' or 'layers' end,
        Tooltip = 'How many pyramid layers AutoPatch will monitor and rebuild when broken by enemies'
    })
    PlacementSpeed = BedProtector:CreateSlider({
        Name = 'Placement Speed',
        Min = 0,
        Max = 500,
        Default = 100,
        Suffix = 'ms',
        Tooltip = 'Delay in milliseconds before AutoPatch places a replacement block; 0 for instant'
    })
end)
run(function()
	local BlockIn
	local SpeedSlider
	local DelaySlider
	local AutoSwitch
	local HandCheck
	local StrongestOnly
	local CpsConstants = nil
	local originalCPS = 12
	local placing = false
	local buildThread = nil
	
	local facesOnly = {
		Vector3.new(3, 0, 0),   
		Vector3.new(-3, 0, 0), 
		Vector3.new(0, 3, 0),   
		Vector3.new(0, -3, 0),  
		Vector3.new(0, 0, 3),   
		Vector3.new(0, 0, -3) 
	}
	
	local function checkFaceAdjacent(pos)
		for _, v in facesOnly do
			if getPlacedBlock(pos + v) then
				return true
			end
		end
		return false
	end
	
	local function hasFaceBelowOrSide(pos)
		if getPlacedBlock(pos - Vector3.new(0, 3, 0)) then
			return true
		end
		
		for _, v in facesOnly do
			if v.Y == 0 and getPlacedBlock(pos + v) then
				return true
			end
		end
		
		return false
	end
	
	local function canPlaceAtPosition(blockpos)
		if not checkFaceAdjacent(blockpos) then
			return false
		end
		
		local checkBelow = blockpos - Vector3.new(0, 3, 0)
		local hasSupport = false
		
		for i = 1, 10 do
			if getPlacedBlock(checkBelow) then
				hasSupport = true
				break
			end
			checkBelow = checkBelow - Vector3.new(0, 3, 0)
		end
		
		return hasSupport or hasFaceBelowOrSide(blockpos)
	end
	
	local function initCPS()
		pcall(function()
			CpsConstants = require(replicatedStorage.TS['shared-constants']).CpsConstants
		end)
		
		if not CpsConstants then
			pcall(function()
				CpsConstants = bedwars.CpsConstants
			end)
		end
		
		if CpsConstants then
			originalCPS = CpsConstants.BLOCK_PLACE_CPS
		end
	end
	
	local function setCPS(value)
		if CpsConstants then
			CpsConstants.BLOCK_PLACE_CPS = value
		end
	end
	
	local function getBlocks()
		local blocks = {}
		
		for _, item in pairs(store.inventory.inventory.items) do
			if bedwars.ItemMeta[item.itemType] and bedwars.ItemMeta[item.itemType].block then
				local meta = bedwars.ItemMeta[item.itemType]
				table.insert(blocks, {
					itemType = item.itemType,
					health = meta.block.health or 0,
					tool = item.tool
				})
			end
		end
		
		table.sort(blocks, function(a, b)
			return a.health > b.health
		end)
		
		return blocks
	end
	
	local function getHotbarSlotForBlock(blockTool)
		for i, v in pairs(store.inventory.hotbar) do
			if v.item and v.item.tool == blockTool then
				return i - 1
			end
		end
		return nil
	end
	
	local function hasBlockAt(pos)
		local block, blockpos = getPlacedBlock(pos)
		return block ~= nil
	end
	
	local function getScaffoldBlock()
		if HandCheck.Enabled then
			if store.hand and store.hand.toolType == 'block' then
				return store.hand.tool.Name
			end
			return nil
		else
			local blocks = getBlocks()
			if #blocks == 0 then
				return nil
			end
			
			if StrongestOnly.Enabled then
				return blocks[1].itemType
			else
				local weakestInHotbar = nil
				local weakestHealth = math.huge
				
				for _, block in ipairs(blocks) do
					local slot = getHotbarSlotForBlock(block.tool)
					if slot then
						if block.health < weakestHealth then
							weakestHealth = block.health
							weakestInHotbar = block
						end
					end
				end
				
				if weakestInHotbar then
					return weakestInHotbar.itemType
				else
					return blocks[1].itemType
				end
			end
		end
	end
	
	local function findGaps(origin)
		local gaps = {}
		
		local offsets = {
			Vector3.new(3, 0, 0),
			Vector3.new(-3, 0, 0),
			Vector3.new(0, 3, 0),
			Vector3.new(0, -3, 0),
			Vector3.new(0, 0, 3),
			Vector3.new(0, 0, -3),
			Vector3.new(3, 3, 0),
			Vector3.new(-3, 3, 0),
			Vector3.new(0, 3, 3),
			Vector3.new(0, 3, -3),
			Vector3.new(0, 6, 0),
		}
		
		for _, offset in ipairs(offsets) do
			local pos = origin + offset
			
			if not hasBlockAt(pos) then
				table.insert(gaps, pos)
			end
		end
		
		return gaps
	end
	
	local function hasMovedSignificantly(startPos, currentPos)
		local distance = (startPos - currentPos).Magnitude
		return distance > 2
	end
	
	local function executeBlockIn()
		if placing then return end
		placing = true
		
		buildThread = task.spawn(function()
			while BlockIn.Enabled and placing do
				if not entitylib.isAlive then
					notif('BlockIn', 'Not alive', 2)
					placing = false
					BlockIn:Toggle()
					return
				end
				
				local blockToUse = getScaffoldBlock()
				
				if not blockToUse then
					task.wait(0.1)
					continue
				end
				
				setCPS(SpeedSlider.Value)
				
				local startOrigin = entitylib.character.RootPart.Position
				
				local gaps = findGaps(startOrigin)
				
				if #gaps == 0 then
					if AutoSwitch.Enabled and not HandCheck.Enabled then
						pcall(function()
							hotbarSwitch(store.inventory.hotbarSlot)
						end)
					end
					
					setCPS(originalCPS)
					placing = false
					
					task.wait(0.1)
					if BlockIn.Enabled then
						BlockIn:Toggle()
					end
					return
				end
				
				local originalSlot = store.inventory.hotbarSlot
				local delay = DelaySlider.Value / 1000
				
				local function restoreSlot()
					if AutoSwitch.Enabled and not HandCheck.Enabled and originalSlot then
						pcall(function()
							hotbarSwitch(originalSlot)
						end)
					end
				end
				
				if AutoSwitch.Enabled and not HandCheck.Enabled then
					local blocks = getBlocks()
					if #blocks > 0 then
						local targetBlock = nil
						
						if StrongestOnly.Enabled then
							targetBlock = blocks[1]
						else
							local weakestInHotbar = nil
							local weakestHealth = math.huge
							
							for _, block in ipairs(blocks) do
								local slot = getHotbarSlotForBlock(block.tool)
								if slot then
									if block.health < weakestHealth then
										weakestHealth = block.health
										weakestInHotbar = block
									end
								end
							end
							
							targetBlock = weakestInHotbar or blocks[1]
						end
						
						if targetBlock then
							local slot = getHotbarSlotForBlock(targetBlock.tool)
							if slot then
								hotbarSwitch(slot)
								task.wait(0.05)
							end
						end
					end
				end
				
				for i, pos in ipairs(gaps) do
					if not BlockIn.Enabled or not placing then 
						break 
					end
					
					local currentBlock = getScaffoldBlock()
					if not currentBlock then
						break
					end
					
					if not entitylib.isAlive then
						break
					end
					
					local currentPos = entitylib.character.RootPart.Position
					if hasMovedSignificantly(startOrigin, currentPos) then

					end
					
					if not hasBlockAt(pos) then
						if hasFaceBelowOrSide(pos) then
							if canPlaceAtPosition(pos) then
								pcall(bedwars.placeBlock, pos, currentBlock, false)
							end
						else
							local nearestBlock = blockProximity(pos)
							if nearestBlock and canPlaceAtPosition(nearestBlock) then
								pcall(bedwars.placeBlock, nearestBlock, currentBlock, false)
							end
						end
					end
					
					if i < #gaps then
						task.wait(delay)
					end
				end
				
				restoreSlot()
				task.wait(0.1)
			end
			
			restoreSlot()
			setCPS(originalCPS)
			placing = false
		end)
	end
	
	BlockIn = vape.Categories.Utility:CreateModule({
		Name = 'BlockIn',
		Function = function(callback)
			if callback then
				initCPS()
				executeBlockIn()
			else
				placing = false
				if buildThread then
					pcall(function()
						task.cancel(buildThread)
					end)
					buildThread = nil
				end
				setCPS(originalCPS)
			end
		end,
		Tooltip = 'Surrounds you with blocks (real-time gap detection)'
	})
	
	SpeedSlider = BlockIn:CreateSlider({
		Name = 'Speed',
		Min = 1,
		Max = 12,
		Default = 12,
		Suffix = ' CPS',
		Function = function(val)
			if BlockIn.Enabled then
				setCPS(val)
			end
		end,
		Tooltip = 'Block placement speed'
	})
	
	DelaySlider = BlockIn:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 200,
		Default = 50,
		Suffix = 'ms',
		Function = function(val)
		end,
		Tooltip = 'Delay between blocks'
	})
	
	AutoSwitch = BlockIn:CreateToggle({
		Name = 'Auto Switch',
		Default = true,
		Function = function(val)
		end,
		Tooltip = 'Auto switch to blocks'
	})
	
	HandCheck = BlockIn:CreateToggle({
		Name = 'Hand Check',
		Default = false,
		Function = function(val)
		end,
		Tooltip = 'Only build when holding block'
	})
	
	StrongestOnly = BlockIn:CreateToggle({
		Name = 'Strongest Only',
		Default = false,
		Function = function(val)
		end,
		Tooltip = 'Use strongest block only (obsidian)'
	})
end)
	
run(function()
	local ChestSteal
	local Range
	local Open
	local Skywars
	local Delays = {}
	
	local function lootChest(chest)
		chest = chest and chest.Value or nil
		local chestitems = chest and chest:GetChildren() or {}
		if #chestitems > 1 and (Delays[chest] or 0) < tick() then
			Delays[chest] = tick() + 0.2
			bedwars.Client:GetNamespace('Inventory'):Get('SetObservedChest'):SendToServer(chest)
	
			for _, v in chestitems do
				if v:IsA('Accessory') then
					task.spawn(function()
						pcall(function()
							bedwars.Client:GetNamespace('Inventory'):Get('ChestGetItem'):CallServer(chest, v)
						end)
					end)
				end
			end
	
			bedwars.Client:GetNamespace('Inventory'):Get('SetObservedChest'):SendToServer(nil)
		end
	end
	
	ChestSteal = vape.Categories.World:CreateModule({
		Name = 'ChestSteal',
		Function = function(callback)
			if callback then
				local chests = collection('chest', ChestSteal)
				repeat task.wait() until store.queueType ~= 'bedwars_test'
				if (not Skywars.Enabled) or store.queueType:find('skywars') then
					repeat
						if entitylib.isAlive and store.matchState ~= 2 then
							if Open.Enabled then
								if bedwars.AppController and bedwars.AppController:isAppOpen('ChestApp') then
									lootChest(lplr.Character:FindFirstChild('ObservedChestFolder'))
								end
							else
								local localPosition = entitylib.character.RootPart.Position
								for _, v in chests do
									if (localPosition - v.Position).Magnitude <= Range.Value then
										lootChest(v:FindFirstChild('ChestFolderValue'))
									end
								end
							end
						end
						task.wait(0.1)
					until not ChestSteal.Enabled
				end
			end
		end,
		Tooltip = 'Grabs items from near chests.'
	})
	Range = ChestSteal:CreateSlider({
		Name = 'Range',
		Min = 0,
		Max = 18,
		Default = 18,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Open = ChestSteal:CreateToggle({Name = 'GUI Check'})
	Skywars = ChestSteal:CreateToggle({
		Name = 'Only Skywars',
		Function = function()
			if ChestSteal.Enabled then
				ChestSteal:Toggle()
				ChestSteal:Toggle()
			end
		end,
		Default = true
	})
end)
	
run(function()
	local Schematica
	local File
	local Mode
	local Transparency
	local parts, guidata, poschecklist = {}, {}, {}
	local point1, point2
	
	for x = -3, 3, 3 do
		for y = -3, 3, 3 do
			for z = -3, 3, 3 do
				if Vector3.new(x, y, z) ~= Vector3.zero then
					table.insert(poschecklist, Vector3.new(x, y, z))
				end
			end
		end
	end
	
	local function checkAdjacent(pos)
		for _, v in poschecklist do
			if getPlacedBlock(pos + v) then return true end
		end
		return false
	end
	
	local function getPlacedBlocksInPoints(s, e)
		local list, blocks = {}, bedwars.BlockController:getStore()
		for x = (e.X > s.X and s.X or e.X), (e.X > s.X and e.X or s.X) do
			for y = (e.Y > s.Y and s.Y or e.Y), (e.Y > s.Y and e.Y or s.Y) do
				for z = (e.Z > s.Z and s.Z or e.Z), (e.Z > s.Z and e.Z or s.Z) do
					local vec = Vector3.new(x, y, z)
					local block = blocks:getBlockAt(vec)
					if block and block:GetAttribute('PlacedByUserId') == lplr.UserId then
						list[vec] = block
					end
				end
			end
		end
		return list
	end
	
	local function loadMaterials()
		for _, v in guidata do 
			v:Destroy() 
		end
		local suc, read = pcall(function() 
			return isfile(File.Value) and httpService:JSONDecode(readfile(File.Value)) 
		end)
	
		if suc and read then
			local items = {}
			for _, v in read do 
				items[v[2]] = (items[v[2]] or 0) + 1 
			end
			
			for i, v in items do
				local holder = Instance.new('Frame')
				holder.Size = UDim2.new(1, 0, 0, 32)
				holder.BackgroundTransparency = 1
				holder.Parent = Schematica.Children
				local icon = Instance.new('ImageLabel')
				icon.Size = UDim2.fromOffset(24, 24)
				icon.Position = UDim2.fromOffset(4, 4)
				icon.BackgroundTransparency = 1
				icon.Image = bedwars.getIcon({itemType = i}, true)
				icon.Parent = holder
				local text = Instance.new('TextLabel')
				text.Size = UDim2.fromOffset(100, 32)
				text.Position = UDim2.fromOffset(32, 0)
				text.BackgroundTransparency = 1
				text.Text = (bedwars.ItemMeta[i] and bedwars.ItemMeta[i].displayName or i)..': '..v
				text.TextXAlignment = Enum.TextXAlignment.Left
				text.TextColor3 = uipallet.Text
				text.TextSize = 14
				text.FontFace = uipallet.Font
				text.Parent = holder
				table.insert(guidata, holder)
			end
			table.clear(read)
			table.clear(items)
		end
	end
	
	local function save()
		if point1 and point2 then
			local tab = getPlacedBlocksInPoints(point1, point2)
			local savetab = {}
			point1 = point1 * 3
			for i, v in tab do
				i = bedwars.BlockController:getBlockPosition(CFrame.lookAlong(point1, entitylib.character.RootPart.CFrame.LookVector):PointToObjectSpace(i * 3)) * 3
				table.insert(savetab, {
					{
						x = i.X, 
						y = i.Y, 
						z = i.Z
					}, 
					v.Name
				})
			end
			point1, point2 = nil, nil
			writefile(File.Value, httpService:JSONEncode(savetab))
			notif('Schematica', 'Saved '..getTableSize(tab)..' blocks', 5)
			loadMaterials()
			table.clear(tab)
			table.clear(savetab)
		else
			local mouseinfo = bedwars.BlockBreaker.clientManager:getBlockSelector():getMouseInfo(0)
			if mouseinfo and mouseinfo.target then
				if point1 then
					point2 = mouseinfo.target.blockRef.blockPosition
					notif('Schematica', 'Selected position 2, toggle again near position 1 to save it', 3)
				else
					point1 = mouseinfo.target.blockRef.blockPosition
					notif('Schematica', 'Selected position 1', 3)
				end
			end
		end
	end
	
	local function load(read)
		local mouseinfo = bedwars.BlockBreaker.clientManager:getBlockSelector():getMouseInfo(0)
		if mouseinfo and mouseinfo.target then
			local position = CFrame.new(mouseinfo.placementPosition * 3) * CFrame.Angles(0, math.rad(math.round(math.deg(math.atan2(-entitylib.character.RootPart.CFrame.LookVector.X, -entitylib.character.RootPart.CFrame.LookVector.Z)) / 45) * 45), 0)
	
			for _, v in read do
				local blockpos = bedwars.BlockController:getBlockPosition((position * CFrame.new(v[1].x, v[1].y, v[1].z)).p) * 3
				if parts[blockpos] then continue end
				local handler = bedwars.BlockController:getHandlerRegistry():getHandler(v[2]:find('wool') and getWool() or v[2])
				if handler then
					local part = handler:place(blockpos / 3, 0)
					part.Transparency = Transparency.Value
					part.CanCollide = false
					part.Anchored = true
					part.Parent = workspace
					parts[blockpos] = part
				end
			end
			table.clear(read)
	
			repeat
				if entitylib.isAlive then
					local localPosition = entitylib.character.RootPart.Position
					for i, v in parts do
						if (i - localPosition).Magnitude < 60 and checkAdjacent(i) then
							if not Schematica.Enabled then break end
							if not getItem(v.Name) then continue end
							bedwars.placeBlock(i, v.Name, false)
							task.delay(0.1, function()
								local block = getPlacedBlock(i)
								if block then
									v:Destroy()
									parts[i] = nil
								end
							end)
						end
					end
				end
				task.wait()
			until getTableSize(parts) <= 0
	
			if getTableSize(parts) <= 0 and Schematica.Enabled then
				notif('Schematica', 'Finished building', 5)
				Schematica:Toggle()
			end
		end
	end
	
	Schematica = vape.Categories.World:CreateModule({
		Name = 'Schematica',
		Function = function(callback)
			if callback then
				if not File.Value:find('.json') then
					notif('Schematica', 'Invalid file', 3)
					Schematica:Toggle()
					return
				end
	
				if Mode.Value == 'Save' then
					save()
					Schematica:Toggle()
				else
					local suc, read = pcall(function() 
						return isfile(File.Value) and httpService:JSONDecode(readfile(File.Value)) 
					end)
	
					if suc and read then
						load(read)
					else
						notif('Schematica', 'Missing / corrupted file', 3)
						Schematica:Toggle()
					end
				end
			else
				for _, v in parts do 
					v:Destroy() 
				end
				table.clear(parts)
			end
		end,
		Tooltip = 'Save and load placements of buildings'
	})
	File = Schematica:CreateTextBox({
		Name = 'File',
		Function = function()
			loadMaterials()
			point1, point2 = nil, nil
		end
	})
	Mode = Schematica:CreateDropdown({
		Name = 'Mode',
		List = {'Load', 'Save'}
	})
	Transparency = Schematica:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Default = 0.7,
		Decimal = 10,
		Function = function(val)
			for _, v in parts do 
				v.Transparency = val 
			end
		end
	})
end)
	
run(function()
	local ArmorSwitch
	local Mode
	local Targets
	local Range
	
	ArmorSwitch = vape.Categories.Inventory:CreateModule({
		Name = 'ArmorSwitch',
		Function = function(callback)
			if callback then
				if Mode.Value == 'Toggle' then
					repeat
						local state = entitylib.EntityPosition({
							Part = 'RootPart',
							Range = Range.Value,
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Wallcheck = Targets.Walls.Enabled
						}) and true or false
	
						for i = 0, 2 do
							if (store.inventory.inventory.armor[i + 1] ~= 'empty') ~= state and ArmorSwitch.Enabled then
								bedwars.Store:dispatch({
									type = 'InventorySetArmorItem',
									item = store.inventory.inventory.armor[i + 1] == 'empty' and state and getBestArmor(i) or nil,
									armorSlot = i
								})
								vapeEvents.InventoryChanged.Event:Wait()
							end
						end
						task.wait(0.1)
					until not ArmorSwitch.Enabled
				else
					ArmorSwitch:Toggle()
					for i = 0, 2 do
						bedwars.Store:dispatch({
							type = 'InventorySetArmorItem',
							item = store.inventory.inventory.armor[i + 1] == 'empty' and getBestArmor(i) or nil,
							armorSlot = i
						})
						vapeEvents.InventoryChanged.Event:Wait()
					end
				end
			end
		end,
		Tooltip = 'Puts on / takes off armor when toggled for baiting.'
	})
	Mode = ArmorSwitch:CreateDropdown({
		Name = 'Mode',
		List = {'Toggle', 'On Key'}
	})
	Targets = ArmorSwitch:CreateTargets({
		Players = true,
		NPCs = true
	})
	Range = ArmorSwitch:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 30,
		Default = 30,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
end)
	
run(function()
	local AutoBank
	local UIToggle
	local UI
	local Chests
	local Items = {}
	
	local function addItem(itemType, shop)
		local item = Instance.new('ImageLabel')
		item.Image = bedwars.getIcon({itemType = itemType}, true)
		item.Size = UDim2.fromOffset(32, 32)
		item.Name = itemType
		item.BackgroundTransparency = 1
		item.LayoutOrder = #UI:GetChildren()
		item.Parent = UI
		local itemtext = Instance.new('TextLabel')
		itemtext.Name = 'Amount'
		itemtext.Size = UDim2.fromScale(1, 1)
		itemtext.BackgroundTransparency = 1
		itemtext.Text = ''
		itemtext.TextColor3 = Color3.new(1, 1, 1)
		itemtext.TextSize = 16
		itemtext.TextStrokeTransparency = 0.3
		itemtext.Font = Enum.Font.Arial
		itemtext.Parent = item
		Items[itemType] = {Object = itemtext, Type = shop}
	end
	
	local function refreshBank(echest)
		for i, v in Items do
			local item = echest:FindFirstChild(i)
			v.Object.Text = item and item:GetAttribute('Amount') or ''
		end
	end
	
	local function nearChest()
		if entitylib.isAlive then
			local pos = entitylib.character.RootPart.Position
			for _, chest in Chests do
				if (chest.Position - pos).Magnitude < 20 then
					return true
				end
			end
		end
	end
	
	local function handleState()
		local chest = replicatedStorage.Inventories:FindFirstChild(lplr.Name..'_personal')
		if not chest then return end
	
		local mapCF = workspace.MapCFrames:FindFirstChild((lplr:GetAttribute('Team') or 1)..'_spawn')
		if mapCF and (entitylib.character.RootPart.Position - mapCF.Value.Position).Magnitude < 80 then
			for _, v in chest:GetChildren() do
				local item = Items[v.Name]
				if item then
					task.spawn(function()
						bedwars.Client:GetNamespace('Inventory'):Get('ChestGetItem'):CallServer(chest, v)
						refreshBank(chest)
					end)
				end
			end
		else
			for _, v in store.inventory.inventory.items do
				local item = Items[v.itemType]
				if item then
					task.spawn(function()
						bedwars.Client:GetNamespace('Inventory'):Get('ChestGiveItem'):CallServer(chest, v.tool)
						refreshBank(chest)
					end)
				end
			end
		end
	end
	
	AutoBank = vape.Categories.Inventory:CreateModule({
		Name = 'AutoBank',
		Function = function(callback)
			if callback then
				Chests = collection('personal-chest', AutoBank)
				UI = Instance.new('Frame')
				UI.Size = UDim2.new(1, 0, 0, 32)
				UI.Position = UDim2.fromOffset(0, -240)
				UI.BackgroundTransparency = 1
				UI.Visible = UIToggle.Enabled
				UI.Parent = vape.gui
				AutoBank:Clean(UI)
				local Sort = Instance.new('UIListLayout')
				Sort.FillDirection = Enum.FillDirection.Horizontal
				Sort.HorizontalAlignment = Enum.HorizontalAlignment.Center
				Sort.SortOrder = Enum.SortOrder.LayoutOrder
				Sort.Parent = UI
				addItem('iron', true)
				addItem('gold', true)
				addItem('diamond', false)
				addItem('emerald', true)
				addItem('void_crystal', true)
	
				repeat
					local hotbar = lplr.PlayerGui:FindFirstChild('hotbar')
					hotbar = hotbar and hotbar['1']:FindFirstChild('HotbarHealthbarContainer')
					if hotbar then
						UI.Position = UDim2.fromOffset(0, (hotbar.AbsolutePosition.Y + guiService:GetGuiInset().Y) - 40)
					end
	
					local newState = nearChest()
					if newState then
						handleState()
					end
	
					task.wait(0.1)
				until (not AutoBank.Enabled)
			else
				table.clear(Items)
			end
		end,
		Tooltip = 'Automatically puts resources in ender chest'
	})
	UIToggle = AutoBank:CreateToggle({
		Name = 'UI',
		Function = function(callback)
			if AutoBank.Enabled then
				UI.Visible = callback
			end
		end,
		Default = true
	})
end)
	
run(function()
	local AutoBuy
	local Sword
	local Armor
	local Upgrades
	local TierCheck
	local BedwarsCheck
	local GUI
	local SmartCheck
	local Custom = {}
	local CustomPost = {}
	local UpgradeToggles = {}
	local Functions, id = {}
	local Callbacks = {Custom, Functions, CustomPost}
	local npctick = tick()
	
	local swords = {
		'wood_sword',
		'stone_sword',
		'iron_sword',
		'diamond_sword',
		'emerald_sword'
	}
	
	local armors = {
		'none',
		'leather_chestplate',
		'iron_chestplate',
		'diamond_chestplate',
		'emerald_chestplate'
	}
	
	local axes = {
		'none',
		'wood_axe',
		'stone_axe',
		'iron_axe',
		'diamond_axe'
	}
	
	local pickaxes = {
		'none',
		'wood_pickaxe',
		'stone_pickaxe',
		'iron_pickaxe',
		'diamond_pickaxe'
	}
	
	local function getShopNPC()
		local shop, items, upgrades, newid = nil, false, false, nil
		if entitylib.isAlive then
			local localPosition = entitylib.character.RootPart.Position
			for _, v in store.shop do
				if (v.RootPart.Position - localPosition).Magnitude <= 20 then
					shop = v.Upgrades or v.Shop or nil
					upgrades = upgrades or v.Upgrades
					items = items or v.Shop
					newid = v.Shop and v.Id or newid
				end
			end
		end
		return shop, items, upgrades, newid
	end
	
	local function canBuy(item, currencytable, amount)
		amount = amount or 1
		if not currencytable[item.currency] then
			local currency = getItem(item.currency)
			currencytable[item.currency] = currency and currency.amount or 0
		end
		if item.ignoredByKit and table.find(item.ignoredByKit, store.equippedKit or '') then return false end
		if item.lockedByForge or item.disabled then return false end
		if item.require and item.require.teamUpgrade then
			if (bedwars.Store:getState().Bedwars.teamUpgrades[item.require.teamUpgrade.upgradeId] or -1) < item.require.teamUpgrade.lowestTierIndex then
				return false
			end
		end
		return currencytable[item.currency] >= (item.price * amount)
	end
	
	local function buyItem(item, currencytable)
		if not id then return end
		notif('AutoBuy', 'Bought '..bedwars.ItemMeta[item.itemType].displayName, 3)
		bedwars.Client:Get('BedwarsPurchaseItem'):CallServerAsync({
			shopItem = item,
			shopId = id
		}):andThen(function(suc)
			if suc then
				bedwars.SoundManager:playSound(bedwars.SoundList.BEDWARS_PURCHASE_ITEM)
				bedwars.Store:dispatch({
					type = 'BedwarsAddItemPurchased',
					itemType = item.itemType
				})
				bedwars.BedwarsShopController.alreadyPurchasedMap[item.itemType] = true
			end
		end)
		currencytable[item.currency] -= item.price
	end
	
	local function buyUpgrade(upgradeType, currencytable)
		if not Upgrades.Enabled then return end
		local upgrade = bedwars.TeamUpgradeMeta[upgradeType]
		local currentUpgrades = bedwars.Store:getState().Bedwars.teamUpgrades[lplr:GetAttribute('Team')] or {}
		local currentTier = (currentUpgrades[upgradeType] or 0) + 1
		local bought = false
	
		for i = currentTier, #upgrade.tiers do
			local tier = upgrade.tiers[i]
			if tier.availableOnlyInQueue and not table.find(tier.availableOnlyInQueue, store.queueType) then continue end
	
			if canBuy({currency = 'diamond', price = tier.cost}, currencytable) then
				notif('AutoBuy', 'Bought '..(upgrade.name == 'Armor' and 'Protection' or upgrade.name)..' '..i, 3)
				bedwars.Client:Get('RequestPurchaseTeamUpgrade'):CallServerAsync(upgradeType)
				currencytable.diamond -= tier.cost
				bought = true
			else
				break
			end
		end
	
		return bought
	end
	
	local function buyTool(tool, tools, currencytable)
		local bought, buyable = false
		tool = tool and table.find(tools, tool.itemType) and table.find(tools, tool.itemType) + 1 or math.huge
	
		for i = tool, #tools do
			local v = bedwars.Shop.getShopItem(tools[i], lplr)
			if canBuy(v, currencytable) then
				if SmartCheck.Enabled and bedwars.ItemMeta[tools[i]].breakBlock and i > 2 then
					if Armor.Enabled then
						local currentarmor = store.inventory.inventory.armor[2]
						currentarmor = currentarmor and currentarmor ~= 'empty' and currentarmor.itemType or 'none'
						if (table.find(armors, currentarmor) or 3) < 3 then break end
					end
					if Sword.Enabled then
						if store.tools.sword and (table.find(swords, store.tools.sword.itemType) or 2) < 2 then break end
					end
				end
				bought = true
				buyable = v
			end
			if TierCheck.Enabled and v.nextTier then break end
		end
	
		if buyable then
			buyItem(buyable, currencytable)
		end
	
		return bought
	end
	
	AutoBuy = vape.Categories.Inventory:CreateModule({
		Name = 'AutoBuy',
		Function = function(callback)
			if callback then
				repeat task.wait() until store.queueType ~= 'bedwars_test'
				if BedwarsCheck.Enabled and not store.queueType:find('bedwars') then return end
	
				local lastupgrades
				AutoBuy:Clean(vapeEvents.InventoryAmountChanged.Event:Connect(function()
					if (npctick - tick()) > 1 then npctick = tick() end
				end))
	
				repeat
					local npc, shop, upgrades, newid = getShopNPC()
					id = newid
					if GUI.Enabled then
						if not (bedwars.AppController and (bedwars.AppController:isAppOpen('BedwarsItemShopApp') or bedwars.AppController:isAppOpen('TeamUpgradeApp'))) then
							npc = nil
						end
					end
	
					if npc and lastupgrades ~= upgrades then
						if (npctick - tick()) > 1 then npctick = tick() end
						lastupgrades = upgrades
					end
	
					if npc and npctick <= tick() and store.matchState ~= 2 and store.shopLoaded then
						local currencytable = {}
						local waitcheck
						for _, tab in Callbacks do
							for _, callback in tab do
								if callback(currencytable, shop, upgrades) then
									waitcheck = true
								end
							end
						end
						npctick = tick() + (waitcheck and 0.4 or math.huge)
					end
	
					task.wait(0.1)
				until not AutoBuy.Enabled
			else
				npctick = tick()
			end
		end,
		Tooltip = 'Automatically buys items when you go near the shop'
	})
	Sword = AutoBuy:CreateToggle({
		Name = 'Buy Sword',
		Function = function(callback)
			npctick = tick()
			Functions[2] = callback and function(currencytable, shop)
				if not shop then return end
	
				if store.equippedKit == 'dasher' then
					swords = {
						[1] = 'wood_dao',
						[2] = 'stone_dao',
						[3] = 'iron_dao',
						[4] = 'diamond_dao',
						[5] = 'emerald_dao'
					}
				elseif store.equippedKit == 'ice_queen' then
					swords[5] = 'ice_sword'
				elseif store.equippedKit == 'ember' then
					swords[5] = 'infernal_saber'
				elseif store.equippedKit == 'lumen' then
					swords[5] = 'light_sword'
				end
	
				return buyTool(store.tools.sword, swords, currencytable)
			end or nil
		end
	})
	Armor = AutoBuy:CreateToggle({
		Name = 'Buy Armor',
		Function = function(callback)
			npctick = tick()
			Functions[1] = callback and function(currencytable, shop)
				if not shop then return end
				local currentarmor = store.inventory.inventory.armor[2] ~= 'empty' and store.inventory.inventory.armor[2] or getBestArmor(1)
				currentarmor = currentarmor and currentarmor.itemType or 'none'
				return buyTool({itemType = currentarmor}, armors, currencytable)
			end or nil
		end,
		Default = true
	})
	AutoBuy:CreateToggle({
		Name = 'Buy Axe',
		Function = function(callback)
			npctick = tick()
			Functions[3] = callback and function(currencytable, shop)
				if not shop then return end
				return buyTool(store.tools.wood or {itemType = 'none'}, axes, currencytable)
			end or nil
		end
	})
	AutoBuy:CreateToggle({
		Name = 'Buy Pickaxe',
		Function = function(callback)
			npctick = tick()
			Functions[4] = callback and function(currencytable, shop)
				if not shop then return end
				return buyTool(store.tools.stone, pickaxes, currencytable)
			end or nil
		end
	})
	Upgrades = AutoBuy:CreateToggle({
		Name = 'Buy Upgrades',
		Function = function(callback)
			for _, v in UpgradeToggles do
				v.Object.Visible = callback
			end
		end,
		Default = true
	})
	local count = 0
	for i, v in bedwars.TeamUpgradeMeta do
		local toggleCount = count
		table.insert(UpgradeToggles, AutoBuy:CreateToggle({
			Name = 'Buy '..(v.name == 'Armor' and 'Protection' or v.name),
			Function = function(callback)
				npctick = tick()
				Functions[5 + toggleCount + (v.name == 'Armor' and 20 or 0)] = callback and function(currencytable, shop, upgrades)
					if not upgrades then return end
					if v.disabledInQueue and table.find(v.disabledInQueue, store.queueType) then return end
					return buyUpgrade(i, currencytable)
				end or nil
			end,
			Darker = true,
			Default = (i == 'ARMOR' or i == 'DAMAGE')
		}))
		count += 1
	end
	TierCheck = AutoBuy:CreateToggle({Name = 'Tier Check'})
	BedwarsCheck = AutoBuy:CreateToggle({
		Name = 'Only Bedwars',
		Function = function()
			if AutoBuy.Enabled then
				AutoBuy:Toggle()
				AutoBuy:Toggle()
			end
		end,
		Default = true
	})
	GUI = AutoBuy:CreateToggle({Name = 'GUI check'})
	SmartCheck = AutoBuy:CreateToggle({
		Name = 'Smart check',
		Default = true,
		Tooltip = 'Buys iron armor before iron axe'
	})
	AutoBuy:CreateTextList({
		Name = 'Item',
		Placeholder = 'priority/item/amount/after',
		Function = function(list)
			table.clear(Custom)
			table.clear(CustomPost)
			for _, entry in list do
				local tab = entry:split('/')
				local ind = tonumber(tab[1])
				if ind then
					(tab[4] and CustomPost or Custom)[ind] = function(currencytable, shop)
						if not shop then return end
	
						local v = bedwars.Shop.getShopItem(tab[2], lplr)
						if v then
							local item = getItem(tab[2] == 'wool_white' and bedwars.Shop.getTeamWool(lplr:GetAttribute('Team')) or tab[2])
							item = (item and tonumber(tab[3]) - item.amount or tonumber(tab[3])) // v.amount
							if item > 0 and canBuy(v, currencytable, item) then
								for _ = 1, item do
									buyItem(v, currencytable)
								end
								return true
							end
						end
					end
				end
			end
		end
	})
end)
	
run(function()
	local AutoConsume
	local Health
	local SpeedPotion
	local Apple
	local ShieldPotion
	
	local function consumeCheck(attribute)
		if entitylib.isAlive then
			if SpeedPotion.Enabled and (not attribute or attribute == 'StatusEffect_speed') then
				local speedpotion = getItem('speed_potion')
				if speedpotion and (not lplr.Character:GetAttribute('StatusEffect_speed')) then
					for _ = 1, 4 do
						if bedwars.Client:Get(remotes.ConsumeItem):CallServer({item = speedpotion.tool}) then break end
					end
				end
			end
	
			if Apple.Enabled and (not attribute or attribute:find('Health')) then
				if (lplr.Character:GetAttribute('Health') / lplr.Character:GetAttribute('MaxHealth')) <= (Health.Value / 100) then
					local apple = getItem('orange') or (not lplr.Character:GetAttribute('StatusEffect_golden_apple') and getItem('golden_apple')) or getItem('apple')
					
					if apple then
						bedwars.Client:Get(remotes.ConsumeItem):CallServerAsync({
							item = apple.tool
						})
					end
				end
			end
	
			if ShieldPotion.Enabled and (not attribute or attribute:find('Shield')) then
				if (lplr.Character:GetAttribute('Shield_POTION') or 0) == 0 then
					local shield = getItem('big_shield') or getItem('mini_shield')
	
					if shield then
						bedwars.Client:Get(remotes.ConsumeItem):CallServerAsync({
							item = shield.tool
						})
					end
				end
			end
		end
	end
	
	AutoConsume = vape.Categories.Inventory:CreateModule({
		Name = 'AutoConsume',
		Function = function(callback)
			if callback then
				AutoConsume:Clean(vapeEvents.InventoryAmountChanged.Event:Connect(consumeCheck))
				AutoConsume:Clean(vapeEvents.AttributeChanged.Event:Connect(function(attribute)
					if attribute:find('Shield') or attribute:find('Health') or attribute == 'StatusEffect_speed' then
						consumeCheck(attribute)
					end
				end))
				consumeCheck()
			end
		end,
		Tooltip = 'Automatically heals for you when health or shield is under threshold.'
	})
	Health = AutoConsume:CreateSlider({
		Name = 'Health Percent',
		Min = 1,
		Max = 99,
		Default = 70,
		Suffix = '%'
	})
	SpeedPotion = AutoConsume:CreateToggle({
		Name = 'Speed Potions',
		Default = true
	})
	Apple = AutoConsume:CreateToggle({
		Name = 'Apple',
		Default = true
	})
	ShieldPotion = AutoConsume:CreateToggle({
		Name = 'Shield Potions',
		Default = true
	})
end)
	
run(function()
	local AutoHotbar
	local Mode
	local Clear
	local List
	local Active
	
	local function CreateWindow(self)
		local selectedslot = 1
		local window = Instance.new('Frame')
		window.Name = 'HotbarGUI'
		window.Size = UDim2.fromOffset(660, 465)
		window.Position = UDim2.fromScale(0.5, 0.5)
		window.BackgroundColor3 = uipallet.Main
		window.AnchorPoint = Vector2.new(0.5, 0.5)
		window.Visible = false
		window.Parent = vape.gui.ScaledGui
		local title = Instance.new('TextLabel')
		title.Name = 'Title'
		title.Size = UDim2.new(1, -10, 0, 20)
		title.Position = UDim2.fromOffset(math.abs(title.Size.X.Offset), 12)
		title.BackgroundTransparency = 1
		title.Text = 'AutoHotbar'
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = uipallet.Text
		title.TextSize = 13
		title.FontFace = uipallet.Font
		title.Parent = window
		local divider = Instance.new('Frame')
		divider.Name = 'Divider'
		divider.Size = UDim2.new(1, 0, 0, 1)
		divider.Position = UDim2.fromOffset(0, 40)
		divider.BackgroundColor3 = color.Light(uipallet.Main, 0.04)
		divider.BorderSizePixel = 0
		divider.Parent = window
		addBlur(window)
		local modal = Instance.new('TextButton')
		modal.Text = ''
		modal.BackgroundTransparency = 1
		modal.Modal = true
		modal.Parent = window
		local corner = Instance.new('UICorner')
		corner.CornerRadius = UDim.new(0, 5)
		corner.Parent = window
		local close = Instance.new('ImageButton')
		close.Name = 'Close'
		close.Size = UDim2.fromOffset(24, 24)
		close.Position = UDim2.new(1, -35, 0, 9)
		close.BackgroundColor3 = Color3.new(1, 1, 1)
		close.BackgroundTransparency = 1
		close.Image = getcustomasset('newvape/assets/new/close.png')
		close.ImageColor3 = color.Light(uipallet.Text, 0.2)
		close.ImageTransparency = 0.5
		close.AutoButtonColor = false
		close.Parent = window
		close.MouseEnter:Connect(function()
			close.ImageTransparency = 0.3
			tween:Tween(close, TweenInfo.new(0.2), {
				BackgroundTransparency = 0.6
			})
		end)
		close.MouseLeave:Connect(function()
			close.ImageTransparency = 0.5
			tween:Tween(close, TweenInfo.new(0.2), {
				BackgroundTransparency = 1
			})
		end)
		close.MouseButton1Click:Connect(function()
			window.Visible = false
			vape.gui.ScaledGui.ClickGui.Visible = true
		end)
		local closecorner = Instance.new('UICorner')
		closecorner.CornerRadius = UDim.new(1, 0)
		closecorner.Parent = close
		local bigslot = Instance.new('Frame')
		bigslot.Size = UDim2.fromOffset(110, 111)
		bigslot.Position = UDim2.fromOffset(11, 71)
		bigslot.BackgroundColor3 = color.Dark(uipallet.Main, 0.02)
		bigslot.Parent = window
		local bigslotcorner = Instance.new('UICorner')
		bigslotcorner.CornerRadius = UDim.new(0, 4)
		bigslotcorner.Parent = bigslot
		local bigslotstroke = Instance.new('UIStroke')
		bigslotstroke.Color = color.Light(uipallet.Main, 0.034)
		bigslotstroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		bigslotstroke.Parent = bigslot
		local slotnum = Instance.new('TextLabel')
		slotnum.Size = UDim2.fromOffset(80, 20)
		slotnum.Position = UDim2.fromOffset(25, 200)
		slotnum.BackgroundTransparency = 1
		slotnum.Text = 'SLOT 1'
		slotnum.TextColor3 = color.Dark(uipallet.Text, 0.1)
		slotnum.TextSize = 12
		slotnum.FontFace = uipallet.Font
		slotnum.Parent = window
		for i = 1, 9 do
			local slotbkg = Instance.new('TextButton')
			slotbkg.Name = 'Slot'..i
			slotbkg.Size = UDim2.fromOffset(51, 52)
			slotbkg.Position = UDim2.fromOffset(89 + (i * 55), 382)
			slotbkg.BackgroundColor3 = color.Dark(uipallet.Main, 0.02)
			slotbkg.Text = ''
			slotbkg.AutoButtonColor = false
			slotbkg.Parent = window
			local slotimage = Instance.new('ImageLabel')
			slotimage.Size = UDim2.fromOffset(32, 32)
			slotimage.Position = UDim2.new(0.5, -16, 0.5, -16)
			slotimage.BackgroundTransparency = 1
			slotimage.Image = ''
			slotimage.Parent = slotbkg
			local slotcorner = Instance.new('UICorner')
			slotcorner.CornerRadius = UDim.new(0, 4)
			slotcorner.Parent = slotbkg
			local slotstroke = Instance.new('UIStroke')
			slotstroke.Color = color.Light(uipallet.Main, 0.04)
			slotstroke.Thickness = 2
			slotstroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			slotstroke.Enabled = i == selectedslot
			slotstroke.Parent = slotbkg
			slotbkg.MouseEnter:Connect(function()
				slotbkg.BackgroundColor3 = color.Light(uipallet.Main, 0.034)
			end)
			slotbkg.MouseLeave:Connect(function()
				slotbkg.BackgroundColor3 = color.Dark(uipallet.Main, 0.02)
			end)
			slotbkg.MouseButton1Click:Connect(function()
				window['Slot'..selectedslot].UIStroke.Enabled = false
				selectedslot = i
				slotstroke.Enabled = true
				slotnum.Text = 'SLOT '..selectedslot
			end)
			slotbkg.MouseButton2Click:Connect(function()
				local obj = self.Hotbars[self.Selected]
				if obj then
					window['Slot'..i].ImageLabel.Image = ''
					obj.Hotbar[tostring(i)] = nil
					obj.Object['Slot'..i].Image = '	'
				end
			end)
		end
		local searchbkg = Instance.new('Frame')
		searchbkg.Size = UDim2.fromOffset(496, 31)
		searchbkg.Position = UDim2.fromOffset(142, 80)
		searchbkg.BackgroundColor3 = color.Light(uipallet.Main, 0.034)
		searchbkg.Parent = window
		local search = Instance.new('TextBox')
		search.Size = UDim2.new(1, -10, 0, 31)
		search.Position = UDim2.fromOffset(10, 0)
		search.BackgroundTransparency = 1
		search.Text = ''
		search.PlaceholderText = ''
		search.TextXAlignment = Enum.TextXAlignment.Left
		search.TextColor3 = uipallet.Text
		search.TextSize = 12
		search.FontFace = uipallet.Font
		search.ClearTextOnFocus = false
		search.Parent = searchbkg
		local searchcorner = Instance.new('UICorner')
		searchcorner.CornerRadius = UDim.new(0, 4)
		searchcorner.Parent = searchbkg
		local searchicon = Instance.new('ImageLabel')
		searchicon.Size = UDim2.fromOffset(14, 14)
		searchicon.Position = UDim2.new(1, -26, 0, 8)
		searchicon.BackgroundTransparency = 1
		searchicon.Image = getcustomasset('newvape/assets/new/search.png')
		searchicon.ImageColor3 = color.Light(uipallet.Main, 0.37)
		searchicon.Parent = searchbkg
		local children = Instance.new('ScrollingFrame')
		children.Name = 'Children'
		children.Size = UDim2.fromOffset(500, 240)
		children.Position = UDim2.fromOffset(144, 122)
		children.BackgroundTransparency = 1
		children.BorderSizePixel = 0
		children.ScrollBarThickness = 2
		children.ScrollBarImageTransparency = 0.75
		children.CanvasSize = UDim2.new()
		children.Parent = window
		local windowlist = Instance.new('UIGridLayout')
		windowlist.SortOrder = Enum.SortOrder.LayoutOrder
		windowlist.FillDirectionMaxCells = 9
		windowlist.CellSize = UDim2.fromOffset(51, 52)
		windowlist.CellPadding = UDim2.fromOffset(4, 3)
		windowlist.Parent = children
		windowlist:GetPropertyChangedSignal('AbsoluteContentSize'):Connect(function()
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			children.CanvasSize = UDim2.fromOffset(0, windowlist.AbsoluteContentSize.Y / vape.guiscale.Scale)
		end)
		table.insert(vape.Windows, window)
	
		local function createitem(id, image)
			local slotbkg = Instance.new('TextButton')
			slotbkg.BackgroundColor3 = color.Light(uipallet.Main, 0.02)
			slotbkg.Text = ''
			slotbkg.AutoButtonColor = false
			slotbkg.Parent = children
			local slotimage = Instance.new('ImageLabel')
			slotimage.Size = UDim2.fromOffset(32, 32)
			slotimage.Position = UDim2.new(0.5, -16, 0.5, -16)
			slotimage.BackgroundTransparency = 1
			slotimage.Image = image
			slotimage.Parent = slotbkg
			local slotcorner = Instance.new('UICorner')
			slotcorner.CornerRadius = UDim.new(0, 4)
			slotcorner.Parent = slotbkg
			slotbkg.MouseEnter:Connect(function()
				slotbkg.BackgroundColor3 = color.Light(uipallet.Main, 0.04)
			end)
			slotbkg.MouseLeave:Connect(function()
				slotbkg.BackgroundColor3 = color.Light(uipallet.Main, 0.02)
			end)
			slotbkg.MouseButton1Click:Connect(function()
				local obj = self.Hotbars[self.Selected]
				if obj then
					window['Slot'..selectedslot].ImageLabel.Image = image
					obj.Hotbar[tostring(selectedslot)] = id
					obj.Object['Slot'..selectedslot].Image = image
				end
			end)
		end
	
		local function indexSearch(text)
			for _, v in children:GetChildren() do
				if v:IsA('TextButton') then
					v:ClearAllChildren()
					v:Destroy()
				end
			end
	
			if text == '' then
				for _, v in {'diamond_sword', 'diamond_pickaxe', 'diamond_axe', 'shears', 'wood_bow', 'wool_white', 'fireball', 'apple', 'iron', 'gold', 'diamond', 'emerald'} do
					createitem(v, bedwars.ItemMeta[v].image)
				end
				return
			end
	
			for i, v in bedwars.ItemMeta do
				if text:lower() == i:lower():sub(1, text:len()) then
					if not v.image then continue end
					createitem(i, v.image)
				end
			end
		end
	
		search:GetPropertyChangedSignal('Text'):Connect(function()
			indexSearch(search.Text)
		end)
		indexSearch('')
	
		return window
	end
	
	vape.Components.HotbarList = function(optionsettings, children, api)
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		local optionapi = {
			Type = 'HotbarList',
			Hotbars = {},
			Selected = 1
		}
		local hotbarlist = Instance.new('TextButton')
		hotbarlist.Name = 'HotbarList'
		hotbarlist.Size = UDim2.fromOffset(220, 40)
		hotbarlist.BackgroundColor3 = optionsettings.Darker and (children.BackgroundColor3 == color.Dark(uipallet.Main, 0.02) and color.Dark(uipallet.Main, 0.04) or color.Dark(uipallet.Main, 0.02)) or children.BackgroundColor3
		hotbarlist.Text = ''
		hotbarlist.BorderSizePixel = 0
		hotbarlist.AutoButtonColor = false
		hotbarlist.Parent = children
		local textbkg = Instance.new('Frame')
		textbkg.Name = 'BKG'
		textbkg.Size = UDim2.new(1, -20, 0, 31)
		textbkg.Position = UDim2.fromOffset(10, 4)
		textbkg.BackgroundColor3 = color.Light(uipallet.Main, 0.034)
		textbkg.Parent = hotbarlist
		local textbkgcorner = Instance.new('UICorner')
		textbkgcorner.CornerRadius = UDim.new(0, 4)
		textbkgcorner.Parent = textbkg
		local textbutton = Instance.new('TextButton')
		textbutton.Name = 'HotbarList'
		textbutton.Size = UDim2.new(1, -2, 1, -2)
		textbutton.Position = UDim2.fromOffset(1, 1)
		textbutton.BackgroundColor3 = uipallet.Main
		textbutton.Text = ''
		textbutton.AutoButtonColor = false
		textbutton.Parent = textbkg
		textbutton.MouseEnter:Connect(function()
			tween:Tween(textbkg, TweenInfo.new(0.2), {
				BackgroundColor3 = color.Light(uipallet.Main, 0.14)
			})
		end)
		textbutton.MouseLeave:Connect(function()
			tween:Tween(textbkg, TweenInfo.new(0.2), {
				BackgroundColor3 = color.Light(uipallet.Main, 0.034)
			})
		end)
		local textbuttoncorner = Instance.new('UICorner')
		textbuttoncorner.CornerRadius = UDim.new(0, 4)
		textbuttoncorner.Parent = textbutton
		local textbuttonicon = Instance.new('ImageLabel')
		textbuttonicon.Size = UDim2.fromOffset(12, 12)
		textbuttonicon.Position = UDim2.fromScale(0.5, 0.5)
		textbuttonicon.AnchorPoint = Vector2.new(0.5, 0.5)
		textbuttonicon.BackgroundTransparency = 1
		textbuttonicon.Image = getcustomasset('newvape/assets/new/add.png')
		textbuttonicon.ImageColor3 = Color3.fromHSV(0.46, 0.96, 0.52)
		textbuttonicon.Parent = textbutton
		local childrenlist = Instance.new('Frame')
		childrenlist.Size = UDim2.new(1, 0, 1, -40)
		childrenlist.Position = UDim2.fromOffset(0, 40)
		childrenlist.BackgroundTransparency = 1
		childrenlist.Parent = hotbarlist
		local windowlist = Instance.new('UIListLayout')
		windowlist.SortOrder = Enum.SortOrder.LayoutOrder
		windowlist.HorizontalAlignment = Enum.HorizontalAlignment.Center
		windowlist.Padding = UDim.new(0, 3)
		windowlist.Parent = childrenlist
		windowlist:GetPropertyChangedSignal('AbsoluteContentSize'):Connect(function()
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			hotbarlist.Size = UDim2.fromOffset(220, math.min(43 + windowlist.AbsoluteContentSize.Y / vape.guiscale.Scale, 603))
		end)
		textbutton.MouseButton1Click:Connect(function()
			optionapi:AddHotbar()
		end)
		optionapi.Window = CreateWindow(optionapi)
	
		function optionapi:Save(savetab)
			local hotbars = {}
			for _, v in self.Hotbars do
				table.insert(hotbars, v.Hotbar)
			end
			savetab.HotbarList = {
				Selected = self.Selected,
				Hotbars = hotbars
			}
		end
	
		function optionapi:Load(savetab)
			for _, v in self.Hotbars do
				v.Object:ClearAllChildren()
				v.Object:Destroy()
				table.clear(v.Hotbar)
			end
			table.clear(self.Hotbars)
			for _, v in savetab.Hotbars do
				self:AddHotbar(v)
			end
			self.Selected = savetab.Selected or 1
		end
	
		function optionapi:AddHotbar(data)
			local hotbardata = {Hotbar = data or {}}
			table.insert(self.Hotbars, hotbardata)
			local hotbar = Instance.new('TextButton')
			hotbar.Size = UDim2.fromOffset(200, 27)
			hotbar.BackgroundColor3 = table.find(self.Hotbars, hotbardata) == self.Selected and color.Light(uipallet.Main, 0.034) or uipallet.Main
			hotbar.Text = ''
			hotbar.AutoButtonColor = false
			hotbar.Parent = childrenlist
			hotbardata.Object = hotbar
			local hotbarcorner = Instance.new('UICorner')
			hotbarcorner.CornerRadius = UDim.new(0, 4)
			hotbarcorner.Parent = hotbar
			for i = 1, 9 do
				local slot = Instance.new('ImageLabel')
				slot.Name = 'Slot'..i
				slot.Size = UDim2.fromOffset(17, 18)
				slot.Position = UDim2.fromOffset(-7 + (i * 18), 5)
				slot.BackgroundColor3 = color.Dark(uipallet.Main, 0.02)
				slot.Image = hotbardata.Hotbar[tostring(i)] and bedwars.getIcon({itemType = hotbardata.Hotbar[tostring(i)]}, true) or ''
				slot.BorderSizePixel = 0
				slot.Parent = hotbar
			end
			hotbar.MouseButton1Click:Connect(function()
				local ind = table.find(optionapi.Hotbars, hotbardata)
				if ind == optionapi.Selected then
					vape.gui.ScaledGui.ClickGui.Visible = false
					optionapi.Window.Visible = true
					for i = 1, 9 do
						optionapi.Window['Slot'..i].ImageLabel.Image = hotbardata.Hotbar[tostring(i)] and bedwars.getIcon({itemType = hotbardata.Hotbar[tostring(i)]}, true) or ''
					end
				else
					if optionapi.Hotbars[optionapi.Selected] then
						optionapi.Hotbars[optionapi.Selected].Object.BackgroundColor3 = uipallet.Main
					end
					hotbar.BackgroundColor3 = color.Light(uipallet.Main, 0.034)
					optionapi.Selected = ind
				end
			end)
			local close = Instance.new('ImageButton')
			close.Name = 'Close'
			close.Size = UDim2.fromOffset(16, 16)
			close.Position = UDim2.new(1, -23, 0, 6)
			close.BackgroundColor3 = Color3.new(1, 1, 1)
			close.BackgroundTransparency = 1
			close.Image = getcustomasset('newvape/assets/new/closemini.png')
			close.ImageColor3 = color.Light(uipallet.Text, 0.2)
			close.ImageTransparency = 0.5
			close.AutoButtonColor = false
			close.Parent = hotbar
			local closecorner = Instance.new('UICorner')
			closecorner.CornerRadius = UDim.new(1, 0)
			closecorner.Parent = close
			close.MouseEnter:Connect(function()
				close.ImageTransparency = 0.3
				tween:Tween(close, TweenInfo.new(0.2), {
					BackgroundTransparency = 0.6
				})
			end)
			close.MouseLeave:Connect(function()
				close.ImageTransparency = 0.5
				tween:Tween(close, TweenInfo.new(0.2), {
					BackgroundTransparency = 1
				})
			end)
			close.MouseButton1Click:Connect(function()
				local ind = table.find(self.Hotbars, hotbardata)
				local obj = self.Hotbars[self.Selected]
				local obj2 = self.Hotbars[ind]
				if obj and obj2 then
					obj2.Object:ClearAllChildren()
					obj2.Object:Destroy()
					table.remove(self.Hotbars, ind)
					ind = table.find(self.Hotbars, obj)
					self.Selected = table.find(self.Hotbars, obj) or 1
				end
			end)
		end
	
		api.Options.HotbarList = optionapi
	
		return optionapi
	end
	
	local function getBlock()
		local clone = table.clone(store.inventory.inventory.items)
		table.sort(clone, function(a, b)
			return a.amount < b.amount
		end)
	
		for _, item in clone do
			local block = bedwars.ItemMeta[item.itemType].block
			if block and not block.seeThrough then
				return item
			end
		end
	end
	
	local function getCustomItem(v)
		if v == 'diamond_sword' then
			local sword = store.tools.sword
			v = sword and sword.itemType or 'wood_sword'
		elseif v == 'diamond_pickaxe' then
			local pickaxe = store.tools.stone
			v = pickaxe and pickaxe.itemType or 'wood_pickaxe'
		elseif v == 'diamond_axe' then
			local axe = store.tools.wood
			v = axe and axe.itemType or 'wood_axe'
		elseif v == 'wood_bow' then
			local bow = getBow()
			v = bow and bow.itemType or 'wood_bow'
		elseif v == 'wool_white' then
			local block = getBlock()
			v = block and block.itemType or 'wool_white'
		end
	
		return v
	end
	
	local function findItemInTable(tab, item)
		for slot, v in tab do
			if item.itemType == getCustomItem(v) then
				return tonumber(slot)
			end
		end
	end
	
	local function findInHotbar(item)
		for i, v in store.inventory.hotbar do
			if v.item and v.item.itemType == item.itemType then
				return i - 1, v.item
			end
		end
	end
	
	local function findInInventory(item)
		for _, v in store.inventory.inventory.items do
			if v.itemType == item.itemType then
				return v
			end
		end
	end
	
	local function dispatch(...)
		bedwars.Store:dispatch(...)
		vapeEvents.InventoryChanged.Event:Wait()
	end
	
	local function sortCallback()
		if Active then return end
		Active = true
		local items = (List.Hotbars[List.Selected] and List.Hotbars[List.Selected].Hotbar or {})
	
		for _, v in store.inventory.inventory.items do
			local slot = findItemInTable(items, v)
			if slot then
				local olditem = store.inventory.hotbar[slot]
				if olditem.item and olditem.item.itemType == v.itemType then continue end
				if olditem.item then
					dispatch({
						type = 'InventoryRemoveFromHotbar',
						slot = slot - 1
					})
				end
	
				local newslot = findInHotbar(v)
				if newslot then
					dispatch({
						type = 'InventoryRemoveFromHotbar',
						slot = newslot
					})
					if olditem.item then
						dispatch({
							type = 'InventoryAddToHotbar',
							item = findInInventory(olditem.item),
							slot = newslot
						})
					end
				end
	
				dispatch({
					type = 'InventoryAddToHotbar',
					item = findInInventory(v),
					slot = slot - 1
				})
			elseif Clear.Enabled then
				local newslot = findInHotbar(v)
				if newslot then
				   	dispatch({
						type = 'InventoryRemoveFromHotbar',
						slot = newslot
					})
				end
			end
		end
	
		Active = false
	end
	
	AutoHotbar = vape.Categories.Inventory:CreateModule({
		Name = 'AutoHotbar',
		Function = function(callback)
			if callback then
				task.spawn(sortCallback)
				if Mode.Value == 'On Key' then
					AutoHotbar:Toggle()
					return
				end
	
				AutoHotbar:Clean(vapeEvents.InventoryAmountChanged.Event:Connect(sortCallback))
			end
		end,
		Tooltip = 'Automatically arranges hotbar to your liking.'
	})
	Mode = AutoHotbar:CreateDropdown({
		Name = 'Activation',
		List = {'Toggle', 'On Key'},
		Function = function()
			if AutoHotbar.Enabled then
				AutoHotbar:Toggle()
				AutoHotbar:Toggle()
			end
		end
	})
	Clear = AutoHotbar:CreateToggle({Name = 'Clear Hotbar'})
	List = AutoHotbar:CreateHotbarList({})
end)
	
run(function()
	local Value
	local oldclickhold, oldshowprogress
	
	local FastConsume = vape.Categories.Inventory:CreateModule({
		Name = 'FastConsume',
		Function = function(callback)
			if callback then
				oldclickhold = bedwars.ClickHold.startClick
				oldshowprogress = bedwars.ClickHold.showProgress
				bedwars.ClickHold.startClick = function(self)
					self.startedClickTime = tick()
					local handle = self:showProgress()
					local clicktime = self.startedClickTime
					bedwars.RuntimeLib.Promise.defer(function()
						task.wait(self.durationSeconds * (Value.Value / 40))
						if handle == self.handle and clicktime == self.startedClickTime and self.closeOnComplete then
							self:hideProgress()
							if self.onComplete then self.onComplete() end
							if self.onPartialComplete then self.onPartialComplete(1) end
							self.startedClickTime = -1
						end
					end)
				end
	
				bedwars.ClickHold.showProgress = function(self)
					local roact = debug.getupvalue(oldshowprogress, 1)
					local countdown = roact.mount(roact.createElement('ScreenGui', {}, { roact.createElement('Frame', {
						[roact.Ref] = self.wrapperRef,
						Size = UDim2.new(),
						Position = UDim2.fromScale(0.5, 0.55),
						AnchorPoint = Vector2.new(0.5, 0),
						BackgroundColor3 = Color3.fromRGB(0, 0, 0),
						BackgroundTransparency = 0.8
					}, { roact.createElement('Frame', {
						[roact.Ref] = self.progressRef,
						Size = UDim2.fromScale(0, 1),
						BackgroundColor3 = Color3.new(1, 1, 1),
						BackgroundTransparency = 0.5
					}) }) }), lplr:FindFirstChild('PlayerGui'))
	
					self.handle = countdown
					local sizetween = tweenService:Create(self.wrapperRef:getValue(), TweenInfo.new(0.1), {
						Size = UDim2.fromScale(0.11, 0.005)
					})
					local countdowntween = tweenService:Create(self.progressRef:getValue(), TweenInfo.new(self.durationSeconds * (Value.Value / 100), Enum.EasingStyle.Linear), {
						Size = UDim2.fromScale(1, 1)
					})
	
					sizetween:Play()
					countdowntween:Play()
					table.insert(self.tweens, countdowntween)
					table.insert(self.tweens, sizetween)
					
					return countdown
				end
			else
				bedwars.ClickHold.startClick = oldclickhold
				bedwars.ClickHold.showProgress = oldshowprogress
				oldclickhold = nil
				oldshowprogress = nil
			end
		end,
		Tooltip = 'Use/Consume items quicker.'
	})
	Value = FastConsume:CreateSlider({
		Name = 'Multiplier',
		Min = 0,
		Max = 100
	})
end)
	
run(function()
	local FastDrop
	
	FastDrop = vape.Categories.Inventory:CreateModule({
		Name = 'FastDrop',
		Function = function(callback)
			if callback then
				repeat
					if entitylib.isAlive and (not store.inventory.opened) and (inputService:IsKeyDown(Enum.KeyCode.H) or inputService:IsKeyDown(Enum.KeyCode.Backspace)) and inputService:GetFocusedTextBox() == nil then
						task.spawn(bedwars.ItemDropController.dropItemInHand)
						task.wait()
					else
						task.wait(0.1)
					end
				until not FastDrop.Enabled
			end
		end,
		Tooltip = 'Drops items fast when you hold Q'
	})
end)
	
run(function()
	local BedPlates
	local Background
	local Color
	local LayerCounter
	local LayerColor
	local Reference = {}
	local Folder = Instance.new('Folder')
	Folder.Parent = vape.gui
	
	local function getBlockLayerHealth(block)
		local meta = bedwars.ItemMeta[block]
		return meta and meta.block and meta.block.health or 0
	end
	
	local function getLayerColor()
		return LayerColor and Color3.fromHSV(LayerColor.Hue, LayerColor.Sat, LayerColor.Value) or Color3.new(1, 1, 1)
	end
	
	local function scanSide(self, start, tab)
		for _, side in sides do
			local layers = {}
			for i = 1, 15 do
				local block = getPlacedBlock(start + (side * i))
				if not block or block == self or block.Name == 'bed' then
					break
				end
				if not block:GetAttribute('NoBreak') then
					layers[block.Name] = (layers[block.Name] or 0) + 1
				end
			end
	
			for block, amount in layers do
				tab[block] = math.max(tab[block] or 0, amount)
			end
		end
	end
	
	local function refreshAdornee(v)
		for _, obj in v.Frame:GetChildren() do
			if obj:IsA('ImageLabel') and obj.Name ~= 'Blur' then
				obj:Destroy()
			end
		end
	
		local start = v.Adornee.Position
		local layers = {}
		local alreadygot = {}
		scanSide(v.Adornee, start, layers)
		scanSide(v.Adornee, start + Vector3.new(0, 0, 3), layers)
		for block, amount in layers do
			table.insert(alreadygot, {block, amount})
		end
		table.sort(alreadygot, function(a, b)
			local healthA, healthB = getBlockLayerHealth(a[1]), getBlockLayerHealth(b[1])
			return healthA == healthB and a[1] < b[1] or healthA > healthB
		end)
		v.Enabled = #alreadygot > 0
	
		for _, blockData in alreadygot do
			local block, amount = blockData[1], blockData[2]
			local blockimage = Instance.new('ImageLabel')
			blockimage.Size = UDim2.fromOffset(32, 32)
			blockimage.BackgroundTransparency = 1
			blockimage.Image = bedwars.getIcon({itemType = block}, true)
			blockimage.Parent = v.Frame
			if amount > 1 and (not LayerCounter or LayerCounter.Enabled) then
				local amounttext = Instance.new('TextLabel')
				amounttext.Name = 'Amount'
				amounttext.Size = UDim2.fromScale(1, 1)
				amounttext.BackgroundTransparency = 1
				amounttext.Text = tostring(amount)
				amounttext.TextColor3 = getLayerColor()
				amounttext.TextSize = 16
				amounttext.TextStrokeTransparency = 0.3
				amounttext.Font = Enum.Font.Arial
				amounttext.Parent = blockimage
			end
		end
	end
	
	local function refreshAll()
		for _, v in Reference do
			refreshAdornee(v)
		end
	end
	
	local function updateLayerTextColor()
		local textColor = getLayerColor()
		for _, v in Reference do
			for _, obj in v.Frame:GetDescendants() do
				if obj:IsA('TextLabel') and obj.Name == 'Amount' then
					obj.TextColor3 = textColor
				end
			end
		end
	end
	
	local function Added(v)
		local billboard = Instance.new('BillboardGui')
		billboard.Parent = Folder
		billboard.Name = 'bed'
		billboard.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
		billboard.Size = UDim2.fromOffset(36, 36)
		billboard.AlwaysOnTop = true
		billboard.ClipsDescendants = false
		billboard.Adornee = v
		local blur = addBlur(billboard)
		blur.Visible = Background.Enabled
		local frame = Instance.new('Frame')
		frame.Size = UDim2.fromScale(1, 1)
		frame.BackgroundColor3 = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		frame.BackgroundTransparency = 1 - (Background.Enabled and Color.Opacity or 0)
		frame.Parent = billboard
		local layout = Instance.new('UIListLayout')
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.Padding = UDim.new(0, 4)
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout:GetPropertyChangedSignal('AbsoluteContentSize'):Connect(function()
			billboard.Size = UDim2.fromOffset(math.max(layout.AbsoluteContentSize.X + 4, 36), 36)
		end)
		layout.Parent = frame
		local corner = Instance.new('UICorner')
		corner.CornerRadius = UDim.new(0, 4)
		corner.Parent = frame
		Reference[v] = billboard
		refreshAdornee(billboard)
	end
	
	local function refreshNear(data)
		data = data.blockRef.blockPosition * 3
		for i, v in Reference do
			if (data - i.Position).Magnitude <= 30 then
				refreshAdornee(v)
			end
		end
	end
	
	BedPlates = vape.Categories.Minigames:CreateModule({
		Name = 'BedPlates',
		Function = function(callback)
			if callback then
				for _, v in collectionService:GetTagged('bed') do
					task.spawn(Added, v)
				end
				BedPlates:Clean(vapeEvents.PlaceBlockEvent.Event:Connect(refreshNear))
				BedPlates:Clean(vapeEvents.BreakBlockEvent.Event:Connect(refreshNear))
				BedPlates:Clean(collectionService:GetInstanceAddedSignal('bed'):Connect(Added))
				BedPlates:Clean(collectionService:GetInstanceRemovedSignal('bed'):Connect(function(v)
					if Reference[v] then
						Reference[v]:Destroy()
						Reference[v]:ClearAllChildren()
						Reference[v] = nil
					end
				end))
			else
				table.clear(Reference)
				Folder:ClearAllChildren()
			end
		end,
		Tooltip = 'Displays blocks over the bed'
	})
	Background = BedPlates:CreateToggle({
		Name = 'Background',
		Function = function(callback)
			if Color and Color.Object then
				Color.Object.Visible = callback
			end
			for _, v in Reference do
				v.Frame.BackgroundTransparency = 1 - (callback and Color.Opacity or 0)
				v.Blur.Visible = callback
			end
		end,
		Default = true
	})
	Color = BedPlates:CreateColorSlider({
		Name = 'Background Color',
		DefaultValue = 0,
		DefaultOpacity = 0.5,
		Function = function(hue, sat, val, opacity)
			for _, v in Reference do
				v.Frame.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
				v.Frame.BackgroundTransparency = 1 - opacity
			end
		end,
		Darker = true
	})
	LayerCounter = BedPlates:CreateToggle({
		Name = 'Layer Counter',
		Function = function(callback)
			if LayerColor and LayerColor.Object then
				LayerColor.Object.Visible = callback
			end
			refreshAll()
		end,
		Default = true
	})
	LayerColor = BedPlates:CreateColorSlider({
		Name = 'Counter Text Color',
		Function = function()
			updateLayerTextColor()
		end,
		DefaultSat = 0,
		DefaultValue = 1
	})
end)
	
run(function()
	local Breaker
	local Range
	local BreakSpeed
	local UpdateRate
	local Bed
	local LuckyBlock
	local IronOre
	local Tesla
	local Hive
	local Pinata
	local Crops
	local Effect
	local CustomHealth = {}
	local Animation
	local SelfBreak
	local InstantBreak
	local LimitItem
	local AutoTool
	local MouseDown
	local Snow
	local YetiBreaker
	local RagnarBreaker
	local ShowPath
	local BreakClosest
	local BlockHighlight
	local BreakerHighlightColor
	local BreakerAngle
	local blockHighlightInstance
	local frozenBlockPositions = {}
	local parts = {}
	local lastTier4Break = 0
	local tierTeamIds = { tier99 = {}, tier4 = {} }
	local lastTierCacheUpdate = 0
	local hit = 0
	local cachedTeammates = {}
	local cachedTeammatesTime = 0
	local breakabilityCache = {}
	local BREAK_CACHE_TTL = 0.5

	local function cachedIsBreakable(v)
		local now = tick()
		local cached = breakabilityCache[v]
		if cached and (now - cached.t) < BREAK_CACHE_TTL then
			return cached.v
		end
		local blockPos = bedwars.BlockController:getBlockPosition(v.Position)
		local ok, result = pcall(bedwars.BlockController.isBlockBreakable, bedwars.BlockController, {blockPosition = blockPos}, lplr)
		local val = ok and result
		breakabilityCache[v] = {v = val, t = now}
		return val
	end

	local function updateTierTeamCache()
		local now = tick()
		if now - lastTierCacheUpdate < 3 then return end 
		lastTierCacheUpdate = now
		
		table.clear(tierTeamIds.tier99)
		table.clear(tierTeamIds.tier4)

		for _, player in playersService:GetPlayers() do
			local tier = 0
			if false then
				local teamId = player.Character and (player.Character:GetAttribute('Team') or player.Character:GetAttribute('TeamId'))
				if teamId then
					tierTeamIds.tier99[tonumber(teamId)] = true
				end
			elseif tier == 4 then
				local teamId = player.Character and (player.Character:GetAttribute('Team') or player.Character:GetAttribute('TeamId'))
				if teamId then
					tierTeamIds.tier4[tonumber(teamId)] = true
				end
			end
		end
	end

	local function getPlacerTier(block)
		if not block then return 0 end
		
		updateTierTeamCache()
		
		local blockTeamId = block:GetAttribute('Team') or block:GetAttribute('TeamId')
		if blockTeamId then
			blockTeamId = tonumber(blockTeamId)
			if blockTeamId then
				if tierTeamIds.tier99[blockTeamId] then
					return 99
				elseif tierTeamIds.tier4[blockTeamId] then
					return 4
				end
			end
		end

		local userId = block:GetAttribute('PlacedByUserId')
		if userId then
			local success, player = pcall(playersService.GetPlayerByUserId, playersService, userId)
			if success and player then
				return 0
			end
		end
		
		return 0
	end

	local function customHealthbar(self, blockRef, health, maxHealth, changeHealth, block)
		if block:GetAttribute('NoHealthbar') then return end
		if not self.healthbarPart or not self.healthbarBlockRef or self.healthbarBlockRef.blockPosition ~= blockRef.blockPosition then
			self.healthbarMaid:DoCleaning()
			self.healthbarBlockRef = blockRef
			local create = bedwars.Roact.createElement
			local percent = math.clamp(health / maxHealth, 0, 1)
			local cleanCheck = true
			local part = Instance.new('Part')
			part.Size = Vector3.one
			part.CFrame = CFrame.new(bedwars.BlockController:getWorldPosition(blockRef.blockPosition))
			part.Transparency = 1
			part.Anchored = true
			part.CanCollide = false
			part.Parent = workspace
			self.healthbarPart = part
			bedwars.QueryUtil:setQueryIgnored(self.healthbarPart, true)

			local mounted = bedwars.Roact.mount(create('BillboardGui', {
				Size = UDim2.fromOffset(249, 102),
				StudsOffset = Vector3.new(0, 2.5, 0),
				Adornee = part,
				MaxDistance = 40,
				AlwaysOnTop = true
			}, {
				create('Frame', {
					Size = UDim2.fromOffset(160, 50),
					Position = UDim2.fromOffset(44, 32),
					BackgroundColor3 = Color3.new(),
					BackgroundTransparency = 0.5
				}, {
					create('UICorner', {CornerRadius = UDim.new(0, 5)}),
					create('ImageLabel', {
						Size = UDim2.new(1, 89, 1, 52),
						Position = UDim2.fromOffset(-48, -31),
						BackgroundTransparency = 1,
						Image = getcustomasset('newvape/assets/new/blur.png'),
						ScaleType = Enum.ScaleType.Slice,
						SliceCenter = Rect.new(52, 31, 261, 502)
					}),
					create('TextLabel', {
						Size = UDim2.fromOffset(145, 14),
						Position = UDim2.fromOffset(13, 12),
						BackgroundTransparency = 1,
						Text = bedwars.ItemMeta[block.Name].displayName or block.Name,
						TextXAlignment = Enum.TextXAlignment.Left,
						TextYAlignment = Enum.TextYAlignment.Top,
						TextColor3 = Color3.new(),
						TextScaled = true,
						Font = Enum.Font.Arial
					}),
					create('TextLabel', {
						Size = UDim2.fromOffset(145, 14),
						Position = UDim2.fromOffset(12, 11),
						BackgroundTransparency = 1,
						Text = bedwars.ItemMeta[block.Name].displayName or block.Name,
						TextXAlignment = Enum.TextXAlignment.Left,
						TextYAlignment = Enum.TextYAlignment.Top,
						TextColor3 = color.Dark(uipallet.Text, 0.16),
						TextScaled = true,
						Font = Enum.Font.Arial
					}),
					create('Frame', {
						Size = UDim2.fromOffset(138, 4),
						Position = UDim2.fromOffset(12, 32),
						BackgroundColor3 = uipallet.Main
					}, {
						create('UICorner', {CornerRadius = UDim.new(1, 0)}),
						create('Frame', {
							[bedwars.Roact.Ref] = self.healthbarProgressRef,
							Size = UDim2.fromScale(percent, 1),
							BackgroundColor3 = Color3.fromHSV(math.clamp(percent / 2.5, 0, 1), 0.89, 0.75)
						}, {create('UICorner', {CornerRadius = UDim.new(1, 0)})})
					})
				})
			}), part)

			self.healthbarMaid:GiveTask(function()
				cleanCheck = false
				self.healthbarBlockRef = nil
				bedwars.Roact.unmount(mounted)
				if self.healthbarPart then
					self.healthbarPart:Destroy()
				end
				self.healthbarPart = nil
			end)

			bedwars.RuntimeLib.Promise.delay(5):andThen(function()
				if cleanCheck then
					self.healthbarMaid:DoCleaning()
				end
			end)
		end

		local newpercent = math.clamp((health - changeHealth) / maxHealth, 0, 1)
		tweenService:Create(self.healthbarProgressRef:getValue(), TweenInfo.new(0.3), {
			Size = UDim2.fromScale(newpercent, 1), BackgroundColor3 = Color3.fromHSV(math.clamp(newpercent / 2.5, 0, 1), 0.89, 0.75)
		}):Play()
	end

	local function rebuildTeammateCache()
		local now = tick()
		if now - cachedTeammatesTime < 2 then return end
		cachedTeammatesTime = now
		table.clear(cachedTeammates)
		local localTeam = lplr.Team
		if not localTeam then return end
		for _, player in playersService:GetPlayers() do
			if player.Team == localTeam then
				cachedTeammates[player.UserId] = true
			end
		end
	end

	local function isSameTeam(userId)
		if not userId then return false end
		rebuildTeammateCache()
		return cachedTeammates[userId] == true
	end

	local function passesChecks(v)
		local placerTier = 0
		local myTier = 0

		if false then
			return false  
		end

		if placerTier == 4 and myTier == 0 then
			if tick() - lastTier4Break < (1.65 + math.random() * 0.7) then
				return false 
			end
			lastTier4Break = tick() 
		end

		if not SelfBreak.Enabled then
			if v.Name == 'bed' then
				local myTeam = lplr.Character and (lplr.Character:GetAttribute('Team') or lplr.Character:GetAttribute('TeamId'))
				local bedTeam = v:GetAttribute('Team') or v:GetAttribute('TeamId')
				if not myTeam or not bedTeam or tonumber(bedTeam) == tonumber(myTeam) then 
					return false 
				end
			end

			local blockTeam = v:GetAttribute('Team') or v:GetAttribute('TeamId')
			local myTeam = lplr.Character and (lplr.Character:GetAttribute('Team') or lplr.Character:GetAttribute('TeamId'))
			
			if blockTeam and myTeam and tonumber(blockTeam) == tonumber(myTeam) then
				return false
			end

			if v:GetAttribute('PlacedByUserId') == lplr.UserId then 
				return false 
			end
			
			if isSameTeam(v:GetAttribute('PlacedByUserId')) then 
				return false 
			end
		end

		if (v:GetAttribute('BedShieldEndTime') or 0) > workspace:GetServerTimeNow() then 
			return false 
		end
		
		if LimitItem.Enabled and not (store.hand.tool and bedwars.ItemMeta[store.hand.tool.Name].breakBlock) then 
			return false 
		end
		
		return true
	end

	local function wrappedHealthbar(self, blockRef, health, maxHealth, changeHealth, block)
		if BlockHighlight and BlockHighlight.Enabled and blockHighlightInstance then
			blockHighlightInstance.Size = block.Size + Vector3.new(0.01, 0.01, 0.01)
			blockHighlightInstance.Adornee = block
		end
		if CustomHealth.Enabled then
			customHealthbar(self, blockRef, health, maxHealth, changeHealth, block)
		end
	end

	-- Updated doBreak: respect BreakSpeed when BreakClosest is enabled (unless InstantBreak is explicitly on)
	local function doBreak(v, isPathBlock)
		hit += 1
		if RagnarBreaker and RagnarBreaker.Enabled then
			if store.equippedKit == 'berserker' and bedwars.AbilityController and bedwars.AbilityController:canUseAbility("berserker_rage") then
				replicatedStorage:WaitForChild("events-@easy-games/game-core:shared/game-core-networking@getEvents.Events"):WaitForChild("useAbility"):FireServer("berserker_rage")
			end
		end

		if BreakClosest and BreakClosest.Enabled then
			bedwars.breakClosestMode = true
		end

		-- compute explicit instant flag; keep original logic but allow BreakClosest to disable it unless InstantBreak is on
		local instantFlag = ((InstantBreak and InstantBreak.Enabled) or (AutoTool and AutoTool.Enabled)) and (LimitItem and LimitItem.Enabled)

		if BreakClosest and BreakClosest.Enabled and not (InstantBreak and InstantBreak.Enabled) then
			instantFlag = false
		end

		local target, path, endpos = bedwars.breakBlock(v, Effect and Effect.Enabled, Animation and Animation.Enabled, wrappedHealthbar, instantFlag)
		bedwars.breakClosestMode = false
		if path and ShowPath and ShowPath.Enabled then
			local placerTier = 0
			if false then
				task.wait(0.65 + math.random() * 0.4)  
			end
			local currentnode = target
			for _, part in parts do
				part.Position = currentnode or Vector3.zero
				if currentnode then
					part.BoxHandleAdornment.Color3 = currentnode == endpos and Color3.new(1, 0.2, 0.2) or currentnode == target and Color3.new(0.2, 0.2, 1) or Color3.new(0.2, 1, 0.2)
				end
				currentnode = path[currentnode]
			end
		end
		task.wait(isPathBlock and 0 or ((InstantBreak and InstantBreak.Enabled) and (store.damageBlockFail > tick() and 4.5 or 0) or BreakSpeed.Value))
		return true
	end

	local function doBreakDirect(block)
		if not block or not block.Parent then return end
		local blockPos = bedwars.BlockController:getBlockPosition(block.Position)
		pcall(function()
			bedwars.ClientDamageBlock:Get('DamageBlock'):CallServerAsync({
				blockRef = {blockPosition = blockPos},
				hitPosition = block.Position,
				hitNormal = Vector3.FromNormalId(Enum.NormalId.Top)
			})
		end)
		task.wait(BreakSpeed.Value)
	end

	local function findPathBlock(targetPos, playerPos)
		local dir = (targetPos - playerPos)
		local distance = dir.Magnitude
		if distance < 3 then return nil end
		dir = dir.Unit
		local checked = {}
		local step = 3
		for i = step, distance - step, step do
			local checkPos = roundPos(playerPos + dir * i)
			local key = checkPos.X .. ',' .. checkPos.Y .. ',' .. checkPos.Z
			if checked[key] then continue end
			checked[key] = true
			if (checkPos - targetPos).Magnitude < 2.5 then continue end
			if (checkPos - playerPos).Magnitude < 3 then continue end
			local block = getPlacedBlock(checkPos)
			if block then
				local ok, canBreak = pcall(bedwars.BlockController.isBlockBreakable, bedwars.BlockController, {blockPosition = checkPos / 3}, lplr)
				if ok and canBreak and passesChecks(block) then
					return block
				end
			end
		end
		return nil
	end

	local function isYetiBlock(block)
		if not block then return false end
		local pos = block.Position / 3
		local key = math.round(pos.X) .. ',' .. math.round(pos.Y) .. ',' .. math.round(pos.Z)
		return frozenBlockPositions[key] == true
	end

	local function hookFreezeController()
		local FreezeCtrl = (bedwars.KnitClient and bedwars.KnitClient.Controllers and bedwars.KnitClient.Controllers.FreezeBlocksController)
			or (bedwars.Knit and bedwars.Knit.Controllers and bedwars.Knit.Controllers.FreezeBlocksController)
		if not FreezeCtrl or not FreezeCtrl.freezeBlocks then return end
		local oldFreeze = FreezeCtrl.freezeBlocks
		FreezeCtrl.freezeBlocks = function(self, position, frozenBlocks, ...)
			table.clear(frozenBlockPositions)
			if type(frozenBlocks) == 'table' then
				for _, v in frozenBlocks do
					local pos
					if typeof(v) == 'Vector3' then
						pos = v
					elseif type(v) == 'table' then
						pos = v.position or v.blockPosition or v.pos
					elseif typeof(v) == 'Instance' and v:IsA('BasePart') then
						pos = v.Position / 3
					end
					if pos then
						local key = math.round(pos.X) .. ',' .. math.round(pos.Y) .. ',' .. math.round(pos.Z)
						frozenBlockPositions[key] = true
					end
				end
			end
			task.delay(8, function() table.clear(frozenBlockPositions) end)
			return oldFreeze(self, position, frozenBlocks, ...)
		end
		Breaker:Clean(function()
			pcall(function() FreezeCtrl.freezeBlocks = oldFreeze end)
		end)
	end

	local function findYetiPathBlock(bedPos, playerPos)
		local dir = (bedPos - playerPos)
		local distance = dir.Magnitude
		if distance < 3 then return nil end
		dir = dir.Unit
		local step = 3
		local bestYeti, bestDist = nil, math.huge
		for i = step, distance - step, step do
			local checkPos = roundPos(playerPos + dir * i)
			if (checkPos - bedPos).Magnitude < 4 then continue end
			local block = getPlacedBlock(checkPos)
			if block and isYetiBlock(block) then
				local nextStepPos = roundPos(checkPos + dir * step)
				local nextBlock = getPlacedBlock(nextStepPos)
				if not nextBlock then continue end
				local dist = (checkPos - bedPos).Magnitude
				if dist < bestDist and bedwars.BlockController:isBlockBreakable({blockPosition = checkPos / 3}, lplr) and passesChecks(block) then
					bestYeti = block
					bestDist = dist
				end
			end
		end
		return bestYeti
	end

	local function attemptBreak(tab, localPosition, skipBreakCheck)
		if not tab then return false end
		if MouseDown and MouseDown.Enabled and not inputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then return false end
		local best, bestDist = nil, math.huge
		for _, v in tab do
			local dist = (v.Position - localPosition).Magnitude
			if dist >= Range.Value or dist >= bestDist then continue end
			if not skipBreakCheck and v.Name ~= 'bed' then
				if not cachedIsBreakable(v) then continue end
			end
			if not passesChecks(v) then continue end
			best = v
			bestDist = dist
		end
		if not best then return false end
		return doBreak(best)
	end

	local function attemptBreakNamed(names, localPosition)
		if names == nil then
			names = {}
		end
		if MouseDown and MouseDown.Enabled and not inputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then return false end
		local best, bestDist = nil, math.huge
		for _, v in store.blocks do
			if v and v:IsA('BasePart') and table.find(names, v.Name) then
				local dist = (v.Position - localPosition).Magnitude
				if dist < Range.Value and dist < bestDist then
					if cachedIsBreakable(v) and passesChecks(v) then
						if true then
							best = v
							bestDist = dist
						end
					end
				end
			end
		end
		if best then return doBreak(best) end
		return false
	end

	Breaker = vape.Categories.Minigames:CreateModule({
		Name = 'Breaker',
		Function = function(callback)
			if callback then
				if ShowPath and ShowPath.Enabled then
					for _ = 1, 8 do
						local part = Instance.new('Part')
						part.Anchored = true
						part.CanQuery = false
						part.CanCollide = false
						part.Transparency = 1
						part.Parent = gameCamera
						local highlight = Instance.new('BoxHandleAdornment')
						highlight.Size = Vector3.one
						highlight.AlwaysOnTop = true
						highlight.ZIndex = 1
						highlight.Transparency = 0.5
						highlight.Adornee = part
						highlight.Parent = part
						table.insert(parts, part)
					end
				end

				if BlockHighlight and BlockHighlight.Enabled then
					blockHighlightInstance = Instance.new('BoxHandleAdornment')
					blockHighlightInstance.AlwaysOnTop = true
					blockHighlightInstance.ZIndex = 10
					blockHighlightInstance.Transparency = 0.3
					blockHighlightInstance.Color3 = BreakerHighlightColor and Color3.fromHSV(BreakerHighlightColor.Hue, BreakerHighlightColor.Sat, BreakerHighlightColor.Value) or Color3.fromRGB(255, 255, 0)
					blockHighlightInstance.Parent = gameCamera
				end
				
				task.spawn(hookFreezeController)
				local beds = collection('bed', Breaker)
				local luckyblock = collection('LuckyBlock', Breaker)
				local ironores = collection('iron_ore_mesh_block', Breaker)

				local trackedSpecial = {tesla_trap={}, beehive={}, pinata={}, carrot={}, melon={}, pumpkin={}, snow_pile={}} 
				local _trackedNames = {tesla_trap = true, beehive = true, pinata = true, carrot = true, melon = true, pumpkin = true, snow_pile = true}

			local function trackAdd(obj)
				if not _trackedNames[obj.Name] then return end
				local t = trackedSpecial[obj.Name]
				if not t then return end
				if obj:IsA('BasePart') then
					table.insert(t, obj)
				elseif obj:IsA('Model') then
					local part = obj.PrimaryPart or obj:FindFirstChildWhichIsA('BasePart')
					if part then table.insert(t, part) end
				end
			end

			local function trackRemove(obj)
				if not _trackedNames[obj.Name] then return end
				local t = trackedSpecial[obj.Name]
				if t then
					if obj:IsA('BasePart') then
						local i = table.find(t, obj)
						if i then table.remove(t, i) end
					elseif obj:IsA('Model') then
						local part = obj.PrimaryPart or obj:FindFirstChildWhichIsA('BasePart')
						if part then
							local i = table.find(t, part)
							if i then table.remove(t, i) end
						end
					end
				end
				breakabilityCache[obj] = nil
			end

			for _, obj in workspace:GetDescendants() do trackAdd(obj) end
			Breaker:Clean(workspace.DescendantAdded:Connect(trackAdd))
			Breaker:Clean(workspace.DescendantRemoving:Connect(trackRemove))

				local lockedPathBlock = nil
				repeat
					task.wait(1 / math.clamp(UpdateRate.Value, 1, 60))
					if not Breaker.Enabled then break end
					if entitylib.isAlive then
						local localPosition = entitylib.character.RootPart.Position

						if Bed.Enabled and YetiBreaker and YetiBreaker.Enabled then
							local foundYeti = false
							for _, bed in beds do
								if foundYeti then break end
								if (bed.Position - localPosition).Magnitude < Range.Value then
									local yetiBlock = findYetiPathBlock(bed.Position, localPosition)
									if yetiBlock then
										doBreak(yetiBlock)
										foundYeti = true
									end
								end
							end
							if foundYeti then continue end
						end

						local best, bestDist = nil, math.huge
						local _blockPosArg = {}
						local function eval(tab, skip)
							if not tab then return end
							for _, v in tab do
								if not v or not v.Parent then continue end
								local dist = (v.Position - localPosition).Magnitude
								if dist >= Range.Value or dist >= bestDist then continue end
								if not skip and v.Name ~= 'bed' then
									if not cachedIsBreakable(v) then continue end
								end
								if not passesChecks(v) then continue end
								if BreakerAngle and BreakerAngle.Value < 360 then
									local hrp = entitylib.character and entitylib.character.RootPart
									if hrp then
										local toBlock = (v.Position - hrp.Position).Unit
										local dot = hrp.CFrame.LookVector:Dot(toBlock)
										local angleToBlock = math.deg(math.acos(math.clamp(dot, -1, 1)))
										if angleToBlock > BreakerAngle.Value / 2 then continue end
									end
								end
								best = v
								bestDist = dist
							end
						end
						eval(Bed.Enabled and beds, true)
						if not best then
							eval(LuckyBlock.Enabled and luckyblock, true)
							eval(IronOre.Enabled and ironores, true)
							eval(Tesla and Tesla.Enabled and trackedSpecial.tesla_trap, true)
							eval(Snow and Snow.Enabled and trackedSpecial.snow_pile, true)
							eval(Hive and Hive.Enabled and trackedSpecial.beehive)
							eval(Pinata and Pinata.Enabled and trackedSpecial.pinata, true)
							if Crops and Crops.Enabled then
								eval(trackedSpecial.carrot, true)
								eval(trackedSpecial.melon, true)
								eval(trackedSpecial.pumpkin, true)
							end
						end
					
						if best then
							if not MouseDown or not MouseDown.Enabled or inputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
								if BreakClosest and BreakClosest.Enabled then
									local underBlock = getPlacedBlock(roundPos(localPosition - Vector3.new(0, 3, 0)))
									if underBlock and underBlock ~= best and passesChecks(underBlock) then
										local bpos = bedwars.BlockController:getBlockPosition(underBlock.Position)
										local ok, canBreak = pcall(bedwars.BlockController.isBlockBreakable, bedwars.BlockController, {blockPosition = bpos}, lplr)
										if ok and canBreak then
											doBreak(underBlock, true)
											continue
										end
									end
									local pathBlock = findPathBlock(best.Position, localPosition)
									if pathBlock then
										doBreak(pathBlock, true)
									else
										doBreak(best, false)
									end
								else
									doBreak(best, false)
								end
								continue
							end
						end

						if BlockHighlight and BlockHighlight.Enabled and blockHighlightInstance then
							blockHighlightInstance.Adornee = nil
						end
						for _, v in parts do
							v.Position = Vector3.zero
						end
					end
				until not Breaker.Enabled
			else
				table.clear(breakabilityCache)
				if blockHighlightInstance then
					blockHighlightInstance:Destroy()
					blockHighlightInstance = nil
				end
				for _, v in parts do
					v:ClearAllChildren()
					v:Destroy()
				end
				table.clear(parts)
			end
		end,
		Tooltip = 'Break blocks around you automatically'
	})

	Range = Breaker:CreateSlider({
		Name = 'Break range',
		Min = 1,
		Max = 30,
		Default = 30,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	BreakSpeed = Breaker:CreateSlider({
		Name = 'Break speed',
		Min = 0,
		Max = 0.3,
		Default = 0.25,
		Decimal = 100,
		Suffix = 'seconds'
	})
	UpdateRate = Breaker:CreateSlider({
		Name = 'Update rate',
		Min = 1,
		Max = 120,
		Default = 60,
		Suffix = 'hz'
	})
	Bed = Breaker:CreateToggle({
		Name = 'Break Bed',
		Default = true
	})
	LuckyBlock = Breaker:CreateToggle({
		Name = 'Break Lucky Block',
		Default = true
	})
	IronOre = Breaker:CreateToggle({
		Name = 'Break Iron Ore',
		Default = true
	})
	Snow = Breaker:CreateToggle({
		Name = 'Break Snow',
		Default = false
	})
	Tesla = Breaker:CreateToggle({
		Name = 'Break Tesla',
		Default = true
	})
	Hive = Breaker:CreateToggle({
		Name = 'Break Hive',
		Default = true
	})
	Pinata = Breaker:CreateToggle({
		Name = 'Break Pinata',
		Default = false
	})
	Crops = Breaker:CreateToggle({
		Name = 'Break Crops',
		Default = false,
		Tooltip = 'Breaks pumpkin, carrot and watermelon crops '
	})
	Effect = Breaker:CreateToggle({
		Name = 'Show Healthbar & Effects',
		Function = function(callback)
			if CustomHealth.Object then
				CustomHealth.Object.Visible = callback
			end
		end,
		Default = true
	})
	CustomHealth = Breaker:CreateToggle({
		Name = 'Custom Healthbar',
		Default = true,
		Darker = true
	})
	Animation = Breaker:CreateToggle({Name = 'Animation'})
	SelfBreak = Breaker:CreateToggle({Name = 'Self Break'})
	InstantBreak = Breaker:CreateToggle({Name = 'Instant Break'})
	AutoTool = Breaker:CreateToggle({
		Name = 'Auto Tool',
		Tooltip = 'Automatically switches to the best tool for breaking blocks'
	})
	LimitItem = Breaker:CreateToggle({
		Name = 'Limit to items',
		Tooltip = 'Only breaks when tools are held'
	})
	MouseDown = Breaker:CreateToggle({
		Name = 'Require Mouse Down',
		Tooltip = 'Only breaks blocks when holding left click'
	})
	YetiBreaker = Breaker:CreateToggle({
		Name = 'Yeti Breaker',
		Tooltip = 'Focuses on frozen blocks'
	})
	RagnarBreaker = Breaker:CreateToggle({
		Name = 'Ragnar',
		Tooltip = 'pops the ragnar ability whenever nuking'
	})
	BreakClosest = Breaker:CreateToggle({
		Name = 'Break Closest',
		Default = false,
		Tooltip = 'Prioritizes breaking blocks closest to your character instead of the optimal path'
	})
	ShowPath = Breaker:CreateToggle({
		Name = 'Show Path',
		Default = true,
		Tooltip = 'Show the path boxes when breaking blocks'
	})
	BlockHighlight = Breaker:CreateToggle({
		Name = 'Block Highlight',
		Default = false,
		Tooltip = 'Highlights the block currently being broken',
		Function = function(callback)
			if BreakerHighlightColor and BreakerHighlightColor.Object then
				BreakerHighlightColor.Object.Visible = callback
			end
			if callback then
				if Breaker.Enabled then
					blockHighlightInstance = Instance.new('BoxHandleAdornment')
					blockHighlightInstance.AlwaysOnTop = true
					blockHighlightInstance.ZIndex = 10
					blockHighlightInstance.Transparency = 0.3
					blockHighlightInstance.Color3 = BreakerHighlightColor and Color3.fromHSV(BreakerHighlightColor.Hue, BreakerHighlightColor.Sat, BreakerHighlightColor.Value) 
					blockHighlightInstance.Parent = gameCamera
				end
			else
				table.clear(breakabilityCache)
				if blockHighlightInstance then
					blockHighlightInstance:Destroy()
					blockHighlightInstance = nil
				end
			end
		end
	})
	BreakerHighlightColor = Breaker:CreateColorSlider({
		Name = 'Highlight Color',
		Darker = true,
		DefaultHue = 0.167,
		DefaultOpacity = 0.2,
		Visible = false,
		Tooltip = 'Color of the block highlight',
		Function = function(hue, sat, val)
			if blockHighlightInstance then
				blockHighlightInstance.Color3 = Color3.fromHSV(hue, sat, val)
			end
		end
	})

	BreakerAngle = Breaker:CreateSlider({
		Name = 'Break Angle',
		Min = 0,
		Max = 360,
		Default = 360,
		Tooltip = 'only break blocks within this angle of your look direction 360 = all directions'
	})

	task.defer(function()
		if CustomHealth and CustomHealth.Object then
			CustomHealth.Object.Visible = Effect.Enabled
		end
	end)
end)

	
run(function()
	local BedBreakEffect
	local Mode
	local List
	local NameToId = {}
	
	BedBreakEffect = vape.Legit:CreateModule({
		Name = 'Bed Break Effect',
		Function = function(callback)
			if callback then
	            BedBreakEffect:Clean(vapeEvents.BedwarsBedBreak.Event:Connect(function(data)
	                firesignal(bedwars.Client:Get('BedBreakEffectTriggered').instance.OnClientEvent, {
	                    player = data.player,
	                    position = data.bedBlockPosition * 3,
	                    effectType = NameToId[List.Value],
	                    teamId = data.brokenBedTeam.id,
	                    centerBedPosition = data.bedBlockPosition * 3
	                })
	            end))
	        end
		end,
		Tooltip = 'Custom bed break effects'
	})
	local BreakEffectName = {}
	for i, v in (bedwars.BedBreakEffectMeta or {}) do
		table.insert(BreakEffectName, v.name)
		NameToId[v.name] = i
	end
	table.sort(BreakEffectName)
	List = BedBreakEffect:CreateDropdown({
		Name = 'Effect',
		List = BreakEffectName
	})
end)
	
run(function()
	vape.Legit:CreateModule({
		Name = 'Clean Kit',
		Function = function(callback)
			if callback then
				bedwars.WindWalkerController.spawnOrb = function() end
				local zephyreffect = lplr.PlayerGui:FindFirstChild('WindWalkerEffect', true)
				if zephyreffect then 
					zephyreffect.Visible = false 
				end
			end
		end,
		Tooltip = 'Removes zephyr status indicator'
	})
end)
	
run(function()
	local old
	local Image
	
	local Crosshair = vape.Legit:CreateModule({
		Name = 'Crosshair',
		Function = function(callback)
			if callback then
				old = debug.getconstant(bedwars.ViewmodelController.showCrosshair, 25)
				debug.setconstant(bedwars.ViewmodelController.showCrosshair, 25, Image.Value)
				debug.setconstant(bedwars.ViewmodelController.showCrosshair, 37, Image.Value)
			else
				debug.setconstant(bedwars.ViewmodelController.showCrosshair, 25, old)
				debug.setconstant(bedwars.ViewmodelController.showCrosshair, 37, old)
				old = nil
			end
	
			if bedwars.ViewmodelController.crosshair then
				bedwars.ViewmodelController:hideCrosshair()
				bedwars.ViewmodelController:showCrosshair()
			end
		end,
		Tooltip = 'Custom first person crosshair depending on the image choosen.'
	})
	Image = Crosshair:CreateTextBox({
		Name = 'Image',
		Placeholder = 'image id (roblox)',
		Function = function(enter)
			if enter and Crosshair.Enabled then
				Crosshair:Toggle()
				Crosshair:Toggle()
			end
		end
	})
end)
	
run(function()
	local DamageIndicator
	local FontOption
	local Color
	local Size
	local Anchor
	local Stroke
	local suc, tab = pcall(function()
		return debug.getupvalue(bedwars.DamageIndicator, 2)
	end)
	tab = suc and tab or {}
	local oldvalues, oldfont = {}
	
	DamageIndicator = vape.Legit:CreateModule({
		Name = 'Damage Indicator',
		Function = function(callback)
			if callback then
				oldvalues = table.clone(tab)
				oldfont = debug.getconstant(bedwars.DamageIndicator, 86)
				debug.setconstant(bedwars.DamageIndicator, 86, Enum.Font[FontOption.Value])
				debug.setconstant(bedwars.DamageIndicator, 119, Stroke.Enabled and 'Thickness' or 'Enabled')
				tab.strokeThickness = Stroke.Enabled and 1 or false
				tab.textSize = Size.Value
				tab.blowUpSize = Size.Value
				tab.blowUpDuration = 0
				tab.baseColor = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
				tab.blowUpCompleteDuration = 0
				tab.anchoredDuration = Anchor.Value
			else
				for i, v in oldvalues do
					tab[i] = v
				end
				debug.setconstant(bedwars.DamageIndicator, 86, oldfont)
				debug.setconstant(bedwars.DamageIndicator, 119, 'Thickness')
			end
		end,
		Tooltip = 'Customize the damage indicator'
	})
	local fontitems = {'GothamBlack'}
	for _, v in Enum.Font:GetEnumItems() do
		if v.Name ~= 'GothamBlack' then
			table.insert(fontitems, v.Name)
		end
	end
	FontOption = DamageIndicator:CreateDropdown({
		Name = 'Font',
		List = fontitems,
		Function = function(val)
			if DamageIndicator.Enabled then
				debug.setconstant(bedwars.DamageIndicator, 86, Enum.Font[val])
			end
		end
	})
	Color = DamageIndicator:CreateColorSlider({
		Name = 'Color',
		DefaultHue = 0,
		Function = function(hue, sat, val)
			if DamageIndicator.Enabled then
				tab.baseColor = Color3.fromHSV(hue, sat, val)
			end
		end
	})
	Size = DamageIndicator:CreateSlider({
		Name = 'Size',
		Min = 1,
		Max = 32,
		Default = 32,
		Function = function(val)
			if DamageIndicator.Enabled then
				tab.textSize = val
				tab.blowUpSize = val
			end
		end
	})
	Anchor = DamageIndicator:CreateSlider({
		Name = 'Anchor',
		Min = 0,
		Max = 1,
		Decimal = 10,
		Function = function(val)
			if DamageIndicator.Enabled then
				tab.anchoredDuration = val
			end
		end
	})
	Stroke = DamageIndicator:CreateToggle({
		Name = 'Stroke',
		Function = function(callback)
			if DamageIndicator.Enabled then
				debug.setconstant(bedwars.DamageIndicator, 119, callback and 'Thickness' or 'Enabled')
				tab.strokeThickness = callback and 1 or false
			end
		end
	})
end)
	
run(function()
	local FOV
	local Value
	local old, old2
	
	FOV = vape.Legit:CreateModule({
		Name = 'FOV',
		Function = function(callback)
			if callback then
				old = bedwars.FovController.setFOV
				old2 = bedwars.FovController.getFOV
				bedwars.FovController.setFOV = function(self) 
					return old(self, Value.Value) 
				end
				bedwars.FovController.getFOV = function() 
					return Value.Value 
				end
			else
				bedwars.FovController.setFOV = old
				bedwars.FovController.getFOV = old2
			end
			
			bedwars.FovController:setFOV(bedwars.Store:getState().Settings.fov)
		end,
		Tooltip = 'Adjusts camera vision'
	})
	Value = FOV:CreateSlider({
		Name = 'FOV',
		Min = 30,
		Max = 120
	})
end)
	
run(function()
	--[[
		FPS Booster (rewrite)
		- Lifts the FPS cap (setfpscap) so FPS is not stuck at 60. This is the big one.
		- Scans the map ONCE and spreads the work over frames (no freeze when you turn it on).
		- One DescendantAdded hook that just queues new parts (no stutter when blocks get placed).
		- Every change is saved and fully undone when you turn it off.
	]]
	local FPSBoost
	local Kill, Visualizer
	local UnlockFPS, FPSCap
	local Particles, PostProcessing, Shadows, MeshDetail, WorldTextures, FlatMaterials
	local Accessories, FreezeAnimations, Clouds, Lights, Water, Reflections, Nametags, Explosions, CompatibilityLighting, HitregBoost
	local LowTextures, Highlights, Atmosphere
	local RenderDistance, Distance
	-- Render distance: positions are stored once in plain Lua arrays so the
	-- distance check is pure math (very cheap). Roblox properties are only
	-- written when a part flips between near and far.
	local distParts, distPos, distHidden, distCount, distIndex = {}, {}, {}, 0, 1
	local distLastCompact = 0
	local DIST_MAX_PARTS = 12000
	local DIST_CHUNK = 2500
	local effects, util = {}, {}
	local oldAddNametag
	local oldFpsCap
	local saved = {}
	local savedTracks = setmetatable({}, {__mode = 'k'})
	local queue, queueHead, queueTail = {}, 1, 0
	local reapplyPending = false
	local measuredFPS, worstFrameMs, peakFrameMs, frames, sampleStart = 0, 0, 0, 0, os.clock()
	local CHUNK = 300
	local extraText = 'scanning'
	local effectClasses = {
		ParticleEmitter = true,
		Trail = true,
		Beam = true,
		Fire = true,
		Smoke = true,
		Sparkles = true
	}

	-- Saved values live in one table per property (saved[prop][object] = old).
	-- The old way made a new table for every block, which built up memory and
	-- caused the garbage collector to drop FPS. No closures here either.
	local function getProp(object, prop) return object[prop] end
	local function setProp(object, prop, value) object[prop] = value end

	local function killauraRunning()
		for _, module in vape.Modules do
			if module.Name == 'KillauraV2' then return module.Enabled end
		end
		return false
	end

	local function set(object, prop, value)
		local ok, old = pcall(getProp, object, prop)
		if not ok or old == nil or old == value then return end -- already fine: nothing to save
		local propTable = saved[prop]
		if not propTable then
			propTable = setmetatable({}, {__mode = 'k'})
			saved[prop] = propTable
		end
		if propTable[object] == nil then propTable[object] = old end
		pcall(setProp, object, prop, value)
	end

	local function restoreAll()
		for prop, propTable in saved do
			for object, value in propTable do
				pcall(setProp, object, prop, value)
			end
		end
		table.clear(saved)
		for track, speed in savedTracks do
			pcall(function() track:AdjustSpeed(speed) end)
		end
		table.clear(savedTracks)
	end

	-- Walk up the tree once instead of looping every player for every part.
	local function getCharacterInfo(object)
		local node = object
		while node and node ~= workspace do
			if node.ClassName == 'Model' then
				local player = playersService:GetPlayerFromCharacter(node)
				if player then return true, player == lplr end
			end
			node = node.Parent
		end
		return false, false
	end

	-- Only these classes matter. Everything else is skipped right away (cheap).
	local relevantClasses = {
		ParticleEmitter = true, Trail = true, Beam = true, Fire = true, Smoke = true, Sparkles = true,
		Explosion = true, Clouds = true, PointLight = true, SpotLight = true, SurfaceLight = true,
		Highlight = true, SurfaceAppearance = true, Part = true, MeshPart = true, UnionOperation = true,
		WedgePart = true, CornerWedgePart = true, TrussPart = true, Decal = true, Texture = true,
		BillboardGui = true, Humanoid = true
	}

	local function processObject(object)
		local className = object.ClassName
		if not relevantClasses[className] then return end
		if effectClasses[className] then
			if Particles.Enabled then set(object, 'Enabled', false) end
			return
		elseif className == 'Explosion' then
			if Explosions.Enabled then set(object, 'Visible', false) end
			return
		elseif className == 'Clouds' then
			if Clouds.Enabled then set(object, 'Enabled', false) end
			return
		elseif object:IsA('Light') then
			if Lights.Enabled then set(object, 'Enabled', false) end
			return
		elseif className == 'Highlight' then
			-- Highlights are one of the most expensive things Roblox draws.
			if Highlights.Enabled then set(object, 'Enabled', false) end
			return
		elseif className == 'SurfaceAppearance' then
			-- Keeps the base color texture but drops the extra PBR detail maps.
			if LowTextures.Enabled then
				set(object, 'NormalMap', '')
				set(object, 'RoughnessMap', '')
				set(object, 'MetalnessMap', '')
			end
			return
		end

		local isBasePart = object:IsA('BasePart')
		local isOverlay = className == 'Decal' or className == 'Texture'
		local isBillboard = className == 'BillboardGui'
		local isHumanoid = className == 'Humanoid'
		if not (isBasePart or isOverlay or isBillboard or isHumanoid) then return end

		local isCharacter, isLocal = getCharacterInfo(object)
		if isBasePart then
			if isCharacter then
				if Accessories.Enabled and not isLocal and object.Parent and object.Parent.ClassName == 'Accessory' then
					set(object, 'LocalTransparencyModifier', 1)
				end
				return
			end
			-- (No per-part CastShadow: GlobalShadows off already kills shadows, and
			-- saving it for every block was the main cause of the FPS drops.)
			if Reflections.Enabled then set(object, 'Reflectance', 0) end
			if RenderDistance.Enabled and object.Anchored and distCount < DIST_MAX_PARTS then
				distCount += 1
				distParts[distCount] = object
				distPos[distCount] = object.Position
			end
			-- Smooth only plain parts. Parts with a MaterialVariant (BedWars blocks) get
			-- their color from it, so changing them would turn them white.
			if FlatMaterials.Enabled and object.MaterialVariant == '' and object.Material ~= Enum.Material.SmoothPlastic
				and object.Material ~= Enum.Material.Neon and object.Material ~= Enum.Material.Glass and object.Material ~= Enum.Material.ForceField then
				set(object, 'Material', Enum.Material.SmoothPlastic)
			end
			if className == 'MeshPart' then
				if WorldTextures.Enabled then set(object, 'TextureID', '') end
				if MeshDetail.Enabled then set(object, 'RenderFidelity', Enum.RenderFidelity.Performance) end
			end
		elseif isOverlay then
			if WorldTextures.Enabled and not isCharacter then set(object, 'Transparency', 1) end
		elseif isBillboard then
			if Nametags.Enabled and not isLocal then set(object, 'Enabled', false) end
		elseif isHumanoid then
			if FreezeAnimations.Enabled and isCharacter and not isLocal and not (HitregBoost.Enabled and killauraRunning()) then
				local animator = object:FindFirstChildOfClass('Animator')
				if animator then
					for _, track in animator:GetPlayingAnimationTracks() do
						if savedTracks[track] == nil then
							local ok, speed = pcall(function() return track.Speed end)
							if ok then savedTracks[track] = speed end
						end
						pcall(function() track:AdjustSpeed(0) end)
					end
				end
			end
		end
	end

	-- ColorCorrection is almost free and keeps the game's colors right, so leave it on.
	local heavyPostEffects = {BloomEffect = true, BlurEffect = true, SunRaysEffect = true, DepthOfFieldEffect = true}
	local function processLighting(object)
		if PostProcessing.Enabled and heavyPostEffects[object.ClassName] then
			set(object, 'Enabled', false)
		end
	end

	local function applyGlobal()
		local terrain = workspace.Terrain
		if Shadows.Enabled then
			set(lightingService, 'GlobalShadows', false)
			set(lightingService, 'ShadowSoftness', 0)
		end
		if MeshDetail.Enabled then
			set(terrain, 'Decoration', false)
			local ok, rendering = pcall(function() return settings().Rendering end)
			if ok and rendering then
				set(rendering, 'QualityLevel', Enum.QualityLevel.Level01)
			end
		end
		if LowTextures.Enabled then
			-- Lowest quality level also makes Roblox load lower-res textures.
			local ok, rendering = pcall(function() return settings().Rendering end)
			if ok and rendering then
				set(rendering, 'QualityLevel', Enum.QualityLevel.Level01)
			end
			-- NOTE: do NOT touch MaterialService.Use2022Materials. BedWars blocks get
			-- their color from MaterialVariants, and turning it off makes the map white.
		end
		if Atmosphere.Enabled then
			for _, object in lightingService:GetChildren() do
				if object.ClassName == 'Atmosphere' then
					set(object, 'Haze', 0)
					set(object, 'Glare', 0)
				end
			end
		end
		if Water.Enabled then
			set(terrain, 'WaterWaveSize', 0)
			set(terrain, 'WaterWaveSpeed', 0)
			set(terrain, 'WaterReflectance', 0)
		end
		if Reflections.Enabled then
			set(lightingService, 'EnvironmentSpecularScale', 0)
		end
		if CompatibilityLighting.Enabled then
			set(lightingService, 'Technology', Enum.Technology.Compatibility)
		end
		for _, object in lightingService:GetChildren() do
			processLighting(object)
		end
	end

	local function queueObject(object)
		-- Drop anything we never change before it even hits the queue.
		if not relevantClasses[object.ClassName] then return end
		queueTail += 1
		queue[queueTail] = object
	end

	local function clearDistance()
		table.clear(distParts)
		table.clear(distPos)
		table.clear(distHidden)
		distCount, distIndex = 0, 1
	end

	local function compactDistance(now)
		if now - distLastCompact < 15 then return end
		distLastCompact = now
		local writeIndex = 0
		for readIndex = 1, distCount do
			local part = distParts[readIndex]
			if part and part.Parent then
				writeIndex += 1
				distParts[writeIndex] = part
				distPos[writeIndex] = part.Position
				distHidden[writeIndex] = distHidden[readIndex]
			end
		end
		for index = writeIndex + 1, distCount do
			distParts[index] = nil
			distPos[index] = nil
			distHidden[index] = nil
		end
		distCount = writeIndex
		if distIndex > distCount then distIndex = 1 end
	end

	local function getSaved(object, prop, fallback)
		local propTable = saved[prop]
		local value = propTable and propTable[object]
		if value == nil then return fallback end
		return value
	end

	local function setHidden(part, hidden)
		if hidden then
			set(part, 'LocalTransparencyModifier', 1)
		else
			pcall(setProp, part, 'LocalTransparencyModifier', getSaved(part, 'LocalTransparencyModifier', 0))
		end
		-- Textures/decals on the part would float in the air otherwise.
		for _, child in part:GetChildren() do
			local className = child.ClassName
			if className == 'Texture' or className == 'Decal' then
				if hidden then
					set(child, 'LocalTransparencyModifier', 1)
				else
					pcall(setProp, child, 'LocalTransparencyModifier', getSaved(child, 'LocalTransparencyModifier', 0))
				end
			end
		end
	end

	-- Only check distances 20 times a second, not every frame. At 500 FPS the
	-- old way did 25x more work than needed. Camera moves slowly vs. the distance.
	local lastDistanceCheck = 0
	local DIST_INTERVAL = 0.05

	local function updateDistance(now)
		if not RenderDistance.Enabled or distCount == 0 then return end
		compactDistance(now)
		if distCount == 0 then return end
		if now - lastDistanceCheck < DIST_INTERVAL then return end
		lastDistanceCheck = now
		local camera = workspace.CurrentCamera
		if not camera then return end
		local origin = camera.CFrame.Position
		local maxDistance = Distance.Value
		for _ = 1, math.min(DIST_CHUNK, distCount) do
			if distIndex > distCount then distIndex = 1 end
			local i = distIndex
			distIndex += 1
			local far = (distPos[i] - origin).Magnitude > maxDistance
			if far ~= (distHidden[i] == true) then
				local part = distParts[i]
				if part.Parent then
					distHidden[i] = far or nil
					setHidden(part, far)
				end
			end
		end
	end

	local function rescan()
		table.clear(queue)
		queueHead, queueTail = 1, 0
		clearDistance()
		for _, object in workspace:GetDescendants() do
			queueObject(object)
		end
	end

	local function applyFpsCap()
		if not setfpscap then return end
		if FPSBoost.Enabled and UnlockFPS.Enabled then
			if oldFpsCap == nil then
				local ok, cap = pcall(function() return getfpscap and getfpscap() end)
				oldFpsCap = (ok and cap) or 60
			end
			local cap = FPSCap.Value
			-- Phones and iPads can't show more than 120 FPS. Uncapping past that only
			-- heats the device up, and then it slows down (less FPS, not more).
			if inputService.TouchEnabled and not inputService.KeyboardEnabled then
				cap = math.min(cap, 120)
			end
			pcall(setfpscap, cap)
		elseif oldFpsCap ~= nil then
			pcall(setfpscap, oldFpsCap)
			oldFpsCap = nil
		end
	end

	-- Toggle changes: undo everything, then redo with the new settings (batched, once per frame max).
	local function reapply()
		if not FPSBoost or not FPSBoost.Enabled or reapplyPending then return end
		reapplyPending = true
		task.defer(function()
			reapplyPending = false
			if not FPSBoost.Enabled then return end
			restoreAll()
			applyGlobal()
			rescan()
		end)
	end

	FPSBoost = vape.Categories.Utility:CreateModule({
		Name = 'FPSBooster',
		Function = function(callback)
			if callback then
				if UnlockFPS.Enabled and not setfpscap then
					vape:CreateNotification('FPS Booster', 'Your executor has no setfpscap, so the FPS cap cannot be lifted.', 6, 'warning')
				end
				applyFpsCap()

				-- ONE per-frame connection does everything (FPS counter, distance, queue).
				FPSBoost:Clean(runService.Heartbeat:Connect(function(deltaTime)
					local now = os.clock()
					frames += 1
					if deltaTime > worstFrameMs then worstFrameMs = deltaTime end
					local elapsed = now - sampleStart
					if elapsed >= 1 then
						measuredFPS = math.floor(frames / elapsed)
						peakFrameMs = worstFrameMs * 1000
						-- Build the label once a second, not every frame (less garbage).
						extraText = measuredFPS .. ' FPS | peak ' .. math.floor(peakFrameMs) .. 'ms'
						worstFrameMs = 0
						frames, sampleStart = 0, now
					end

					if HitregBoost.Enabled and killauraRunning() then return end
					updateDistance(now)
					if queueHead > queueTail then return end
					local workChunk = HitregBoost.Enabled and killauraRunning() and math.max(50, math.floor(CHUNK / 4)) or CHUNK
					local stop = math.min(queueHead + workChunk - 1, queueTail)
					for i = queueHead, stop do
						local object = queue[i]
						queue[i] = nil
						if object and object.Parent then
							processObject(object)
						end
					end
					queueHead = stop + 1
					if queueHead > queueTail then
						queueHead, queueTail = 1, 0
					end
				end))

				FPSBoost:Clean(workspace.DescendantAdded:Connect(queueObject))
				FPSBoost:Clean(lightingService.ChildAdded:Connect(processLighting))

				applyGlobal()
				rescan()

				if Kill.Enabled then
					for i, v in bedwars.KillEffectController.killEffects do
						if not i:find('Custom') then
							effects[i] = v
							bedwars.KillEffectController.killEffects[i] = {
								new = function()
									return {
										onKill = function() end,
										isPlayDefaultKillEffect = function()
											return true
										end
									}
								end
							}
						end
					end
				end

				if Visualizer.Enabled then
					for i, v in bedwars.VisualizerUtils do
						util[i] = v
						bedwars.VisualizerUtils[i] = function() end
					end
				end

				if Nametags.Enabled then
					repeat task.wait() until store.matchState ~= 0 or not FPSBoost.Enabled
					if not FPSBoost.Enabled or not bedwars.AppController then return end
					if oldAddNametag == nil then
						oldAddNametag = bedwars.NametagController.addGameNametag
					end
					bedwars.NametagController.addGameNametag = function() end
					for _, v in bedwars.AppController:getOpenApps() do
						if tostring(v):find('Nametag') then
							bedwars.AppController:closeApp(tostring(v))
						end
					end
				end
			else
				table.clear(queue)
				queueHead, queueTail = 1, 0
				reapplyPending = false
				clearDistance()
				restoreAll()
				applyFpsCap()
				for i, v in effects do
					bedwars.KillEffectController.killEffects[i] = v
				end
				for i, v in util do
					bedwars.VisualizerUtils[i] = v
				end
				table.clear(effects)
				table.clear(util)
				if oldAddNametag ~= nil then
					bedwars.NametagController.addGameNametag = oldAddNametag
					oldAddNametag = nil
				end
			end
		end,
		ExtraText = function()
			return extraText
		end,
		Tooltip = 'Lifts the FPS cap and lowers local graphics. Real FPS depends on your PC.'
	})
	UnlockFPS = FPSBoost:CreateToggle({
		Name = 'Unlock FPS',
		Function = function()
			if FPSBoost.Enabled then applyFpsCap() end
		end,
		Default = true,
		Tooltip = 'Lifts the Roblox FPS cap with setfpscap. This is what actually raises FPS past 60.'
	})
	FPSCap = FPSBoost:CreateSlider({
		Name = 'FPS Cap',
		Min = 60,
		Max = 1000,
		Default = 1000,
		Function = function()
			if FPSBoost.Enabled then applyFpsCap() end
		end
	})
	HitregBoost = FPSBoost:CreateToggle({
		Name = 'Hitreg Boost',
		Default = true,
		Tooltip = 'Reduces FPS Booster scene work while KillauraV2 is active.'
	})
	Kill = FPSBoost:CreateToggle({
		Name = 'Kill Effects',
		Function = function()
			if FPSBoost.Enabled then
				FPSBoost:Toggle()
				FPSBoost:Toggle()
			end
		end,
		Default = true
	})
	Visualizer = FPSBoost:CreateToggle({
		Name = 'Visualizer',
		Function = function()
			if FPSBoost.Enabled then
				FPSBoost:Toggle()
				FPSBoost:Toggle()
			end
		end,
		Default = true
	})
	Particles = FPSBoost:CreateToggle({Name = 'Disable particles and trails', Function = reapply, Default = true, Tooltip = 'Turns off particles, trails, beams, fire, smoke and sparkles.'})
	PostProcessing = FPSBoost:CreateToggle({Name = 'Disable post-processing', Function = reapply, Default = true, Tooltip = 'Turns off bloom, blur, sun rays and color effects.'})
	Shadows = FPSBoost:CreateToggle({Name = 'Reduce shadows', Function = reapply, Default = true, Tooltip = 'Turns off global shadows and map part shadows.'})
	MeshDetail = FPSBoost:CreateToggle({Name = 'Render quality', Function = reapply, Default = true, Tooltip = 'Lowest render quality, no grass, low-detail meshes.'})
	RenderDistance = FPSBoost:CreateToggle({Name = 'Render distance', Function = reapply, Default = true, Tooltip = 'Hides map parts that are far from your camera. Biggest FPS boost. Players are never hidden.'})
	Distance = FPSBoost:CreateSlider({Name = 'Distance', Min = 100, Max = 1500, Default = 350, Tooltip = 'How far you can see map parts (studs). Lower = more FPS.'})
	LowTextures = FPSBoost:CreateToggle({Name = 'Low-res textures', Function = reapply, Default = true, Tooltip = 'Keeps textures but makes them lower quality. Map still looks normal.'})
	Highlights = FPSBoost:CreateToggle({Name = 'Highlights', Function = reapply, Default = true, Tooltip = 'Turns off Highlight glows (very heavy to draw).'})
	Atmosphere = FPSBoost:CreateToggle({Name = 'Atmosphere', Function = reapply, Default = true, Tooltip = 'Removes fog haze and glare.'})
	WorldTextures = FPSBoost:CreateToggle({Name = 'Remove textures', Function = reapply, Default = false, Tooltip = 'Max FPS: removes map textures and decals. Makes the map look plain.'})
	FlatMaterials = FPSBoost:CreateToggle({Name = 'Smooth materials', Function = reapply, Default = true, Tooltip = 'Makes plain map parts smooth. Keeps their color. Blocks are not touched.'})
	Accessories = FPSBoost:CreateToggle({Name = 'Accessories', Function = reapply, Default = true, Tooltip = 'Hides other players\' accessories.'})
	Clouds = FPSBoost:CreateToggle({Name = 'Clouds', Function = reapply, Default = true, Tooltip = 'Turns off clouds.'})
	Lights = FPSBoost:CreateToggle({Name = 'Lights', Function = reapply, Default = true, Tooltip = 'Turns off point, spot and surface lights.'})
	Water = FPSBoost:CreateToggle({Name = 'Water', Function = reapply, Default = true, Tooltip = 'Removes water waves and reflections.'})
	Reflections = FPSBoost:CreateToggle({Name = 'Reflections', Function = reapply, Default = true, Tooltip = 'Turns off shiny reflections.'})
	Explosions = FPSBoost:CreateToggle({Name = 'Explosions', Function = reapply, Default = true, Tooltip = 'Hides explosion visuals.'})
	CompatibilityLighting = FPSBoost:CreateToggle({Name = 'Simple lighting', Function = reapply, Default = false, Tooltip = 'Cheapest Roblox lighting. Off by default: can make the map look too bright and washed out.'})
	Nametags = FPSBoost:CreateToggle({
		Name = 'Nametags',
		Function = function()
			if FPSBoost.Enabled then
				FPSBoost:Toggle()
				FPSBoost:Toggle()
			end
		end,
		Default = false,
		Tooltip = 'Hides other players\' nametags. Off by default because it looks weird.'
	})
	FreezeAnimations = FPSBoost:CreateToggle({Name = 'Freeze animations', Function = reapply, Default = false, Tooltip = 'Freezes other players\' animations. Off by default: barely helps FPS and looks weird.'})
end)
	
run(function()
	local HitColor
	local Color
	local done = {}
	
	HitColor = vape.Legit:CreateModule({
		Name = 'Hit Color',
		Function = function(callback)
			if callback then 
				repeat
					for i, v in entitylib.List do 
						local highlight = v.Character and v.Character:FindFirstChild('_DamageHighlight_')
						if highlight then 
							if not table.find(done, highlight) then 
								table.insert(done, highlight) 
							end
							highlight.FillColor = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
							highlight.FillTransparency = Color.Opacity
						end
					end
					task.wait(0.1)
				until not HitColor.Enabled
			else
				for i, v in done do 
					v.FillColor = Color3.new(1, 0, 0)
					v.FillTransparency = 0.4
				end
				table.clear(done)
			end
		end,
		Tooltip = 'Customize the hit highlight options'
	})
	Color = HitColor:CreateColorSlider({
		Name = 'Color',
		DefaultOpacity = 0.4
	})
end)
	
run(function()
	vape.Legit:CreateModule({
		Name = 'HitFix',
		Function = function(callback)
			debug.setconstant(bedwars.SwordController.swingSwordAtMouse, 23, callback and 'raycast' or 'Raycast')
			debug.setupvalue(bedwars.SwordController.swingSwordAtMouse, 4, callback and bedwars.QueryUtil or workspace)
		end,
		Tooltip = 'Changes the raycast function to the correct one'
	})
end)
	
run(function()
	local Interface
	local HotbarOpenInventory = require(lplr.PlayerScripts.TS.controllers.global.hotbar.ui['hotbar-open-inventory']).HotbarOpenInventory
	local HotbarHealthbar = require(lplr.PlayerScripts.TS.controllers.global.hotbar.ui.healthbar['hotbar-healthbar']).HotbarHealthbar
	local HotbarApp = getRoactRender(require(lplr.PlayerScripts.TS.controllers.global.hotbar.ui['hotbar-app']).HotbarApp.render)
	local old, new = {}, {}
	
	vape:Clean(function()
		for _, v in new do
			table.clear(v)
		end
		for _, v in old do
			table.clear(v)
		end
		table.clear(new)
		table.clear(old)
	end)
	
	local function modifyconstant(func, ind, val)
		if not func then return end
		if not old[func] then old[func] = {} end
		if not new[func] then new[func] = {} end
		if not old[func][ind] then
			old[func][ind] = debug.getconstant(func, ind)
		end
		if typeof(old[func][ind]) ~= typeof(val) then return end
		new[func][ind] = val
	
		if Interface.Enabled then
			if val then
				debug.setconstant(func, ind, val)
			else
				debug.setconstant(func, ind, old[func][ind])
				old[func][ind] = nil
			end
		end
	end
	
	Interface = vape.Legit:CreateModule({
		Name = 'Interface',
		Function = function(callback)
			for i, v in (callback and new or old) do
				for i2, v2 in v do
					debug.setconstant(i, i2, v2)
				end
			end
		end,
		Tooltip = 'Customize bedwars UI'
	})
	local fontitems = {'LuckiestGuy'}
	for _, v in Enum.Font:GetEnumItems() do
		if v.Name ~= 'LuckiestGuy' then
			table.insert(fontitems, v.Name)
		end
	end
	Interface:CreateDropdown({
		Name = 'Health Font',
		List = fontitems,
		Function = function(val)
			modifyconstant(HotbarHealthbar.render, 77, val)
		end
	})
	Interface:CreateColorSlider({
		Name = 'Health Color',
		Function = function(hue, sat, val)
			modifyconstant(HotbarHealthbar.render, 16, tonumber(Color3.fromHSV(hue, sat, val):ToHex(), 16))
			if Interface.Enabled then
				local hotbar = lplr.PlayerGui:FindFirstChild('hotbar')
				hotbar = hotbar and hotbar:FindFirstChild('HealthbarProgressWrapper', true)
				if hotbar then
					hotbar['1'].BackgroundColor3 = Color3.fromHSV(hue, sat, val)
				end
			end
		end
	})
	Interface:CreateColorSlider({
		Name = 'Hotbar Color',
		DefaultOpacity = 0.8,
		Function = function(hue, sat, val, opacity)
			local func = oldinvrender or HotbarOpenInventory.render
			modifyconstant(debug.getupvalue(HotbarApp, 23).render, 51, tonumber(Color3.fromHSV(hue, sat, val):ToHex(), 16))
			modifyconstant(debug.getupvalue(HotbarApp, 23).render, 58, tonumber(Color3.fromHSV(hue, sat, math.clamp(val > 0.5 and val - 0.2 or val + 0.2, 0, 1)):ToHex(), 16))
			modifyconstant(debug.getupvalue(HotbarApp, 23).render, 54, 1 - opacity)
			modifyconstant(debug.getupvalue(HotbarApp, 23).render, 55, math.clamp(1.2 - opacity, 0, 1))
			modifyconstant(func, 31, tonumber(Color3.fromHSV(hue, sat, val):ToHex(), 16))
			modifyconstant(func, 32, math.clamp(1.2 - opacity, 0, 1))
			modifyconstant(func, 34, tonumber(Color3.fromHSV(hue, sat, math.clamp(val > 0.5 and val - 0.2 or val + 0.2, 0, 1)):ToHex(), 16))
		end
	})
end)
	
run(function()
	local KillEffect
	local Mode
	local List
	local NameToId = {}
	
	local killeffects = {
		Gravity = function(_, _, char, _)
			char:BreakJoints()
			local highlight = char:FindFirstChildWhichIsA('Highlight')
			local nametag = char:FindFirstChild('Nametag', true)
			if highlight then
				highlight:Destroy()
			end
			if nametag then
				nametag:Destroy()
			end
	
			task.spawn(function()
				local partvelo = {}
				for _, v in char:GetDescendants() do
					if v:IsA('BasePart') then
						partvelo[v.Name] = v.Velocity
					end
				end
				char.Archivable = true
				local clone = char:Clone()
				clone.Humanoid.Health = 100
				clone.Parent = workspace
				game:GetService('Debris'):AddItem(clone, 30)
				char:Destroy()
				task.wait(0.01)
				clone.Humanoid:ChangeState(Enum.HumanoidStateType.Dead)
				clone:BreakJoints()
				task.wait(0.01)
				for _, v in clone:GetDescendants() do
					if v:IsA('BasePart') then
						local bodyforce = Instance.new('BodyForce')
						bodyforce.Force = Vector3.new(0, (workspace.Gravity - 10) * v:GetMass(), 0)
						bodyforce.Parent = v
						v.CanCollide = true
						v.Velocity = partvelo[v.Name] or Vector3.zero
					end
				end
			end)
		end,
		Lightning = function(_, _, char, _)
			char:BreakJoints()
			local highlight = char:FindFirstChildWhichIsA('Highlight')
			if highlight then
				highlight:Destroy()
			end
			local startpos = 1125
			local startcf = char.PrimaryPart.CFrame.p - Vector3.new(0, 8, 0)
			local newpos = Vector3.new((math.random(1, 10) - 5) * 2, startpos, (math.random(1, 10) - 5) * 2)
	
			for i = startpos - 75, 0, -75 do
				local newpos2 = Vector3.new((math.random(1, 10) - 5) * 2, i, (math.random(1, 10) - 5) * 2)
				if i == 0 then
					newpos2 = Vector3.zero
				end
				local part = Instance.new('Part')
				part.Size = Vector3.new(1.5, 1.5, 77)
				part.Material = Enum.Material.SmoothPlastic
				part.Anchored = true
				part.Material = Enum.Material.Neon
				part.CanCollide = false
				part.CFrame = CFrame.new(startcf + newpos + ((newpos2 - newpos) * 0.5), startcf + newpos2)
				part.Parent = workspace
				local part2 = part:Clone()
				part2.Size = Vector3.new(3, 3, 78)
				part2.Color = Color3.new(0.7, 0.7, 0.7)
				part2.Transparency = 0.7
				part2.Material = Enum.Material.SmoothPlastic
				part2.Parent = workspace
				game:GetService('Debris'):AddItem(part, 0.5)
				game:GetService('Debris'):AddItem(part2, 0.5)
				bedwars.QueryUtil:setQueryIgnored(part, true)
				bedwars.QueryUtil:setQueryIgnored(part2, true)
				if i == 0 then
					local soundpart = Instance.new('Part')
					soundpart.Transparency = 1
					soundpart.Anchored = true
					soundpart.Size = Vector3.zero
					soundpart.Position = startcf
					soundpart.Parent = workspace
					bedwars.QueryUtil:setQueryIgnored(soundpart, true)
					local sound = Instance.new('Sound')
					sound.SoundId = 'rbxassetid://6993372814'
					sound.Volume = 2
					sound.Pitch = 0.5 + (math.random(1, 3) / 10)
					sound.Parent = soundpart
					sound:Play()
					sound.Ended:Connect(function()
						soundpart:Destroy()
					end)
				end
				newpos = newpos2
			end
		end,
		Delete = function(_, _, char, _)
			char:Destroy()
		end
	}
	
	KillEffect = vape.Legit:CreateModule({
		Name = 'Kill Effect',
		Function = function(callback)
			if callback then
				for i, v in killeffects do
					bedwars.KillEffectController.killEffects['Custom'..i] = {
						new = function()
							return {
								onKill = v,
								isPlayDefaultKillEffect = function()
									return false
								end
							}
						end
					}
				end
				KillEffect:Clean(lplr:GetAttributeChangedSignal('KillEffectType'):Connect(function()
					lplr:SetAttribute('KillEffectType', Mode.Value == 'Bedwars' and NameToId[List.Value] or 'Custom'..Mode.Value)
				end))
				lplr:SetAttribute('KillEffectType', Mode.Value == 'Bedwars' and NameToId[List.Value] or 'Custom'..Mode.Value)
			else
				for i in killeffects do
					bedwars.KillEffectController.killEffects['Custom'..i] = nil
				end
				lplr:SetAttribute('KillEffectType', 'default')
			end
		end,
		Tooltip = 'Custom final kill effects'
	})
	local modes = {'Bedwars'}
	for i in killeffects do
		table.insert(modes, i)
	end
	Mode = KillEffect:CreateDropdown({
		Name = 'Mode',
		List = modes,
		Function = function(val)
			List.Object.Visible = val == 'Bedwars'
			if KillEffect.Enabled then
				lplr:SetAttribute('KillEffectType', val == 'Bedwars' and NameToId[List.Value] or 'Custom'..val)
			end
		end
	})
	local KillEffectName = {}
	for i, v in (bedwars.KillEffectMeta or {}) do
		table.insert(KillEffectName, v.name)
		NameToId[v.name] = i
	end
	table.sort(KillEffectName)
	List = KillEffect:CreateDropdown({
		Name = 'Bedwars',
		List = KillEffectName,
		Function = function(val)
			if KillEffect.Enabled then
				lplr:SetAttribute('KillEffectType', NameToId[val])
			end
		end,
		Darker = true
	})
end)
	
run(function()
	local ReachDisplay
	local label
	
	ReachDisplay = vape.Legit:CreateModule({
		Name = 'Reach Display',
		Function = function(callback)
			if callback then
				repeat
					label.Text = (store.attackReachUpdate > tick() and store.attackReach or '0.00')..' studs'
					task.wait(0.4)
				until not ReachDisplay.Enabled
			end
		end,
		Size = UDim2.fromOffset(100, 41)
	})
	ReachDisplay:CreateFont({
		Name = 'Font',
		Blacklist = 'Gotham',
		Function = function(val)
			label.FontFace = val
		end
	})
	ReachDisplay:CreateColorSlider({
		Name = 'Color',
		DefaultValue = 0,
		DefaultOpacity = 0.5,
		Function = function(hue, sat, val, opacity)
			label.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
			label.BackgroundTransparency = 1 - opacity
		end
	})
	label = Instance.new('TextLabel')
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 0.5
	label.TextSize = 15
	label.Font = Enum.Font.Gotham
	label.Text = '0.00 studs'
	label.TextColor3 = Color3.new(1, 1, 1)
	label.BackgroundColor3 = Color3.new()
	label.Parent = ReachDisplay.Children
	local corner = Instance.new('UICorner')
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = label
end)
	
run(function()
	local SongBeats
	local List
	local FOV
	local FOVValue = {}
	local Volume
	local alreadypicked = {}
	local beattick = tick()
	local oldfov, songobj, songbpm, songtween
	
	local function choosesong()
		local list = List.ListEnabled
		if #alreadypicked >= #list then 
			table.clear(alreadypicked) 
		end
	
		if #list <= 0 then
			notif('SongBeats', 'no songs', 10)
			SongBeats:Toggle()
			return
		end
	
		local chosensong = list[math.random(1, #list)]
		if #list > 1 and table.find(alreadypicked, chosensong) then
			repeat 
				task.wait() 
				chosensong = list[math.random(1, #list)] 
			until not table.find(alreadypicked, chosensong) or not SongBeats.Enabled
		end
		if not SongBeats.Enabled then return end
	
		local split = chosensong:split('/')
		if not isfile(split[1]) then
			notif('SongBeats', 'Missing song ('..split[1]..')', 10)
			SongBeats:Toggle()
			return
		end
	
		songobj.SoundId = assetfunction(split[1])
		repeat task.wait() until songobj.IsLoaded or not SongBeats.Enabled
		if SongBeats.Enabled then
			beattick = tick() + (tonumber(split[3]) or 0)
			songbpm = 60 / (tonumber(split[2]) or 50)
			songobj:Play()
		end
	end
	
	SongBeats = vape.Legit:CreateModule({
		Name = 'Song Beats',
		Function = function(callback)
			if callback then
				songobj = Instance.new('Sound')
				songobj.Volume = Volume.Value / 100
				songobj.Parent = workspace
				repeat
					if not songobj.Playing then choosesong() end
					if beattick < tick() and SongBeats.Enabled and FOV.Enabled then
						beattick = tick() + songbpm
						oldfov = math.min(bedwars.FovController:getFOV() * (bedwars.SprintController.sprinting and 1.1 or 1), 120)
						gameCamera.FieldOfView = oldfov - FOVValue.Value
						songtween = tweenService:Create(gameCamera, TweenInfo.new(math.min(songbpm, 0.2), Enum.EasingStyle.Linear), {FieldOfView = oldfov})
						songtween:Play()
					end
					task.wait()
				until not SongBeats.Enabled
			else
				if songobj then
					songobj:Destroy()
				end
				if songtween then
					songtween:Cancel()
				end
				if oldfov then
					gameCamera.FieldOfView = oldfov
				end
				table.clear(alreadypicked)
			end
		end,
		Tooltip = 'Built in mp3 player'
	})
	List = SongBeats:CreateTextList({
		Name = 'Songs',
		Placeholder = 'filepath/bpm/start'
	})
	FOV = SongBeats:CreateToggle({
		Name = 'Beat FOV',
		Function = function(callback)
			if FOVValue.Object then
				FOVValue.Object.Visible = callback
			end
			if SongBeats.Enabled then
				SongBeats:Toggle()
				SongBeats:Toggle()
			end
		end,
		Default = true
	})
	FOVValue = SongBeats:CreateSlider({
		Name = 'Adjustment',
		Min = 1,
		Max = 30,
		Default = 5,
		Darker = true
	})
	Volume = SongBeats:CreateSlider({
		Name = 'Volume',
		Function = function(val)
			if songobj then 
				songobj.Volume = val / 100 
			end
		end,
		Min = 1,
		Max = 100,
		Default = 100,
		Suffix = '%'
	})
end)
	
run(function()
	local SoundChanger
	local List
	local soundlist = {}
	local old
	
	SoundChanger = vape.Legit:CreateModule({
		Name = 'SoundChanger',
		Function = function(callback)
			if callback then
				old = bedwars.SoundManager.playSound
				bedwars.SoundManager.playSound = function(self, id, ...)
					if soundlist[id] then
						id = soundlist[id]
					end
	
					return old(self, id, ...)
				end
			else
				bedwars.SoundManager.playSound = old
				old = nil
			end
		end,
		Tooltip = 'Change ingame sounds to custom ones.'
	})
	List = SoundChanger:CreateTextList({
		Name = 'Sounds',
		Placeholder = '(DAMAGE_1/ben.mp3)',
		Function = function()
			table.clear(soundlist)
			for _, entry in List.ListEnabled do
				local split = entry:split('/')
				local id = bedwars.SoundList[split[1]]
				if id and #split > 1 then
					soundlist[id] = split[2]:find('rbxasset') and split[2] or isfile(split[2]) and assetfunction(split[2]) or ''
				end
			end
		end
	})
end)
	
run(function()
	local UICleanup
	local OpenInv
	local KillFeed
	local OldTabList
	local HotbarApp = getRoactRender(require(lplr.PlayerScripts.TS.controllers.global.hotbar.ui['hotbar-app']).HotbarApp.render)
	local HotbarOpenInventory = require(lplr.PlayerScripts.TS.controllers.global.hotbar.ui['hotbar-open-inventory']).HotbarOpenInventory
	local old, new = {}, {}
	local oldkillfeed
	
	vape:Clean(function()
		for _, v in new do
			table.clear(v)
		end
		for _, v in old do
			table.clear(v)
		end
		table.clear(new)
		table.clear(old)
	end)
	
	local function modifyconstant(func, ind, val)
		if not old[func] then old[func] = {} end
		if not new[func] then new[func] = {} end
		if not old[func][ind] then
			local typing = type(old[func][ind])
			if typing == 'function' or typing == 'userdata' then return end
			old[func][ind] = debug.getconstant(func, ind)
		end
		if typeof(old[func][ind]) ~= typeof(val) and val ~= nil then return end
	
		new[func][ind] = val
		if UICleanup.Enabled then
			if val then
				debug.setconstant(func, ind, val)
			else
				debug.setconstant(func, ind, old[func][ind])
				old[func][ind] = nil
			end
		end
	end
	
	UICleanup = vape.Legit:CreateModule({
		Name = 'UI Cleanup',
		Function = function(callback)
			for i, v in (callback and new or old) do
				for i2, v2 in v do
					debug.setconstant(i, i2, v2)
				end
			end
			if callback then
				if OpenInv.Enabled then
					oldinvrender = HotbarOpenInventory.render
					HotbarOpenInventory.render = function()
						return bedwars.Roact.createElement('TextButton', {Visible = false}, {})
					end
				end
	
				if KillFeed.Enabled then
					oldkillfeed = bedwars.KillFeedController.addToKillFeed
					bedwars.KillFeedController.addToKillFeed = function() end
				end
	
				if OldTabList.Enabled then
					starterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, true)
				end
			else
				if oldinvrender then
					HotbarOpenInventory.render = oldinvrender
					oldinvrender = nil
				end
	
				if KillFeed.Enabled then
					bedwars.KillFeedController.addToKillFeed = oldkillfeed
					oldkillfeed = nil
				end
	
				if OldTabList.Enabled then
					starterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
				end
			end
		end,
		Tooltip = 'Cleans up the UI for kits & main'
	})
	UICleanup:CreateToggle({
		Name = 'Resize Health',
		Function = function(callback)
			modifyconstant(HotbarApp, 60, callback and 1 or nil)
			modifyconstant(debug.getupvalue(HotbarApp, 15).render, 30, callback and 1 or nil)
			modifyconstant(debug.getupvalue(HotbarApp, 23).tweenPosition, 16, callback and 0 or nil)
		end,
		Default = true
	})
	UICleanup:CreateToggle({
		Name = 'No Hotbar Numbers',
		Function = function(callback)
			local func = oldinvrender or HotbarOpenInventory.render
			modifyconstant(debug.getupvalue(HotbarApp, 23).render, 90, callback and 0 or nil)
			modifyconstant(func, 71, callback and 0 or nil)
		end,
		Default = true
	})
	OpenInv = UICleanup:CreateToggle({
		Name = 'No Inventory Button',
		Function = function(callback)
			modifyconstant(HotbarApp, 78, callback and 0 or nil)
			if UICleanup.Enabled then
				if callback then
					oldinvrender = HotbarOpenInventory.render
					HotbarOpenInventory.render = function()
						return bedwars.Roact.createElement('TextButton', {Visible = false}, {})
					end
				else
					HotbarOpenInventory.render = oldinvrender
					oldinvrender = nil
				end
			end
		end,
		Default = true
	})
	KillFeed = UICleanup:CreateToggle({
		Name = 'No Kill Feed',
		Function = function(callback)
			if UICleanup.Enabled then
				if callback then
					oldkillfeed = bedwars.KillFeedController.addToKillFeed
					bedwars.KillFeedController.addToKillFeed = function() end
				else
					bedwars.KillFeedController.addToKillFeed = oldkillfeed
					oldkillfeed = nil
				end
			end
		end,
		Default = true
	})
	OldTabList = UICleanup:CreateToggle({
		Name = 'Old Player List',
		Function = function(callback)
			if UICleanup.Enabled then
				starterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, callback)
			end
		end,
		Default = true
	})
	UICleanup:CreateToggle({
		Name = 'Fix Queue Card',
		Function = function(callback)
			modifyconstant(bedwars.QueueCard.render, 15, callback and 0.1 or nil)
		end,
		Default = true
	})
end)
	
run(function()
	local Viewmodel
	local Depth
	local Horizontal
	local Vertical
	local NoBob
	local Rots = {}
	local old, oldc1
	
	Viewmodel = vape.Legit:CreateModule({
		Name = 'Viewmodel',
		Function = function(callback)
			local viewmodel = gameCamera:FindFirstChild('Viewmodel')
			if callback then
				old = bedwars.ViewmodelController.playAnimation
				oldc1 = viewmodel and viewmodel.RightHand.RightWrist.C1 or CFrame.identity
				if NoBob.Enabled then
					bedwars.ViewmodelController.playAnimation = function(self, animtype, ...)
						if bedwars.AnimationType and animtype == bedwars.AnimationType.FP_WALK then return end
						return old(self, animtype, ...)
					end
				end
	
				bedwars.InventoryViewmodelController:handleStore(bedwars.Store:getState())
				if viewmodel then
					gameCamera.Viewmodel.RightHand.RightWrist.C1 = oldc1 * CFrame.Angles(math.rad(Rots[1].Value), math.rad(Rots[2].Value), math.rad(Rots[3].Value))
				end
				lplr.PlayerScripts.TS.controllers.global.viewmodel['viewmodel-controller']:SetAttribute('ConstantManager_DEPTH_OFFSET', -Depth.Value)
				lplr.PlayerScripts.TS.controllers.global.viewmodel['viewmodel-controller']:SetAttribute('ConstantManager_HORIZONTAL_OFFSET', Horizontal.Value)
				lplr.PlayerScripts.TS.controllers.global.viewmodel['viewmodel-controller']:SetAttribute('ConstantManager_VERTICAL_OFFSET', Vertical.Value)
			else
				bedwars.ViewmodelController.playAnimation = old
				if viewmodel then
					viewmodel.RightHand.RightWrist.C1 = oldc1
				end
	
				bedwars.InventoryViewmodelController:handleStore(bedwars.Store:getState())
				lplr.PlayerScripts.TS.controllers.global.viewmodel['viewmodel-controller']:SetAttribute('ConstantManager_DEPTH_OFFSET', 0)
				lplr.PlayerScripts.TS.controllers.global.viewmodel['viewmodel-controller']:SetAttribute('ConstantManager_HORIZONTAL_OFFSET', 0)
				lplr.PlayerScripts.TS.controllers.global.viewmodel['viewmodel-controller']:SetAttribute('ConstantManager_VERTICAL_OFFSET', 0)
				old = nil
			end
		end,
		Tooltip = 'Changes the viewmodel animations'
	})
	Depth = Viewmodel:CreateSlider({
		Name = 'Depth',
		Min = 0,
		Max = 2,
		Default = 0.8,
		Decimal = 10,
		Function = function(val)
			if Viewmodel.Enabled then
				lplr.PlayerScripts.TS.controllers.global.viewmodel['viewmodel-controller']:SetAttribute('ConstantManager_DEPTH_OFFSET', -val)
			end
		end
	})
	Horizontal = Viewmodel:CreateSlider({
		Name = 'Horizontal',
		Min = 0,
		Max = 2,
		Default = 0.8,
		Decimal = 10,
		Function = function(val)
			if Viewmodel.Enabled then
				lplr.PlayerScripts.TS.controllers.global.viewmodel['viewmodel-controller']:SetAttribute('ConstantManager_HORIZONTAL_OFFSET', val)
			end
		end
	})
	Vertical = Viewmodel:CreateSlider({
		Name = 'Vertical',
		Min = -0.2,
		Max = 2,
		Default = -0.2,
		Decimal = 10,
		Function = function(val)
			if Viewmodel.Enabled then
				lplr.PlayerScripts.TS.controllers.global.viewmodel['viewmodel-controller']:SetAttribute('ConstantManager_VERTICAL_OFFSET', val)
			end
		end
	})
	for _, name in {'Rotation X', 'Rotation Y', 'Rotation Z'} do
		table.insert(Rots, Viewmodel:CreateSlider({
			Name = name,
			Min = 0,
			Max = 360,
			Function = function(val)
				if Viewmodel.Enabled then
					gameCamera.Viewmodel.RightHand.RightWrist.C1 = oldc1 * CFrame.Angles(math.rad(Rots[1].Value), math.rad(Rots[2].Value), math.rad(Rots[3].Value))
				end
			end
		}))
	end
	NoBob = Viewmodel:CreateToggle({
		Name = 'No Bobbing',
		Default = true,
		Function = function()
			if Viewmodel.Enabled then
				Viewmodel:Toggle()
				Viewmodel:Toggle()
			end
		end
	})
end)
	
run(function()
	local WinEffect
	local List
	local NameToId = {}
	
	WinEffect = vape.Legit:CreateModule({
		Name = 'WinEffect',
		Function = function(callback)
			if callback then
				WinEffect:Clean(vapeEvents.MatchEndEvent.Event:Connect(function()
					for i, v in getconnections(bedwars.Client:Get('WinEffectTriggered').instance.OnClientEvent) do
						if v.Function then
							v.Function({
								winEffectType = NameToId[List.Value],
								winningPlayer = lplr
							})
						end
					end
				end))
			end
		end,
		Tooltip = 'Allows you to select any clientside win effect'
	})
	local WinEffectName = {}
	for i, v in (bedwars.WinEffectMeta or {}) do
		table.insert(WinEffectName, v.name)
		NameToId[v.name] = i
	end
	table.sort(WinEffectName)
	List = WinEffect:CreateDropdown({
		Name = 'Effects',
		List = WinEffectName
	})
end)

run(function()
	local AutoDavey
	local Switch
	local Break
	local Jump
	local LimitItem
	
	local old, oldAim
	
	local function canBreak()
		if not LimitItem.Enabled then return true end
		local itemmeta = store.hand.tool and bedwars.ItemMeta[store.hand.tool.Name]
		return itemmeta ~= nil and itemmeta.breakBlock ~= nil
	end
	
	local function breakCannon(block)
		local deadline = tick() + 0.6 + (store.ping.total or 0)
	
		repeat
			if not AutoDavey.Enabled or not entitylib.isAlive or not canBreak() then return end
			if (block.Position - entitylib.character.RootPart.Position).Magnitude > 30 then return end
			bedwars.breakBlock(block, true, true, nil, Switch.Enabled)
			task.wait(0.1)
		until not block.Parent or tick() > deadline
	end
	
	AutoDavey = vape.Categories.Minigames:CreateModule({
		Name = 'AutoDavey',
		Function = function(callback)
			if callback then
				oldAim = bedwars.CannonController.startAiming
				bedwars.CannonController.startAiming = function(self, block, ...)
					local call = oldAim(self, block, ...)
	
					if Break.Enabled and block and block.Parent and entitylib.isAlive and canBreak() and getBlockHits(block, block.Position) > 1 then
						task.spawn(breakCannon, block)
					end
	
					return call
				end
	
				old = bedwars.CannonHandController.launchSelf
				bedwars.CannonHandController.launchSelf = function(self, block, ...)
					if Break.Enabled and block and block.Parent and entitylib.isAlive and (block.Position - entitylib.character.RootPart.Position).Magnitude <= 30 and canBreak() then
						task.spawn(breakCannon, block)
					end
	
					local call = old(self, block, ...)
	
					if Jump.Enabled and entitylib.isAlive then
						entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
					end
					return call
				end
			else
				bedwars.CannonHandController.launchSelf = old
				bedwars.CannonController.startAiming = oldAim
			end
		end,
		Tooltip = 'Automatically breaks cannon/jump on launch'
	})
	Jump = AutoDavey:CreateToggle({Name = 'Jump on impact'})
	
	Break = AutoDavey:CreateToggle({Name = 'Break on impact'})
	
	Switch = AutoDavey:CreateToggle({Name = 'Legit switch'})
	
	LimitItem = AutoDavey:CreateToggle({
		Name = 'Limit to items',
		Tooltip = 'Only breaks when tools are held'
	})
end) 

run(function()
    local HitFix
	local PingBased
	local Options
    HitFix = vape.Categories.Blatant:CreateModule({
        Name = 'HitFix',
        Function = function(callback)
            local function getPing()
                local stats = game:GetService("Stats")
                local ping = stats.Network.ServerStatsItem["Data Ping"]:GetValueString()
                return tonumber(ping:match("%d+")) or 50
            end

            local function getDelay()
                local ping = getPing()

                if PingBased.Enabled then
                    if Options.Value == "Blatant" then
                        return math.clamp(0.08 + (ping / 1000), 0.08, 0.14)
                    else
                        return math.clamp(0.11 + (ping / 1200), 0.11, 0.15)
                    end
                end

                return Options.Value == "Blatant" and 0.1 or 0.13
            end

            if callback then
                pcall(function()
                    if bedwars.SwordController and bedwars.SwordController.swingSwordAtMouse then
                        local func = bedwars.SwordController.swingSwordAtMouse

                        if Options.Value == "Blatant" then
                            debug.setconstant(func, 23, "raycast")
                            debug.setupvalue(func, 4, bedwars.QueryUtil)
                        end

                        for i, v in ipairs(debug.getconstants(func)) do
                            if typeof(v) == "number" and (v == 0.15 or v == 0.1) then
                                debug.setconstant(func, i, getDelay())
                            end
                        end
                    end
                end)
            else
                pcall(function()
                    if bedwars.SwordController and bedwars.SwordController.swingSwordAtMouse then
                        local func = bedwars.SwordController.swingSwordAtMouse

                        debug.setconstant(func, 23, "Raycast")
                        debug.setupvalue(func, 4, workspace)

                        for i, v in ipairs(debug.getconstants(func)) do
                            if typeof(v) == "number" then
                                if v < 0.15 then
                                    debug.setconstant(func, i, 0.15)
                                end
                            end
                        end
                    end
                end)
            end
        end,
        Tooltip = 'Improves hit registration and decreases the chances of a ghost hit'
    })

    Options = HitFix:CreateDropdown({
        Name = "Mode",
        List = {"Blatant", "Legit"},
    })

    PingBased = HitFix:CreateToggle({
        Name = "Ping Based",
        Default = false,
    })
end)
run(function()
	local WhiteHits
	local hookedHighlights = {}
	WhiteHits =  vape.Categories.Blatant:CreateModule({
		Name = "WhiteHits",
		Function = function(callback)
			if callback then
				local function hookHighlight(v)
					local highlight = v.Character and v.Character:FindFirstChild('_DamageHighlight_')
					if highlight and not hookedHighlights[highlight] then
						highlight.FillTransparency = 1
						hookedHighlights[highlight] = highlight:GetPropertyChangedSignal("FillTransparency"):Connect(function()
							if WhiteHits.Enabled then
								highlight.FillTransparency = 1
							end
						end)
					end
				end
				for _, v in entitylib.List do
					hookHighlight(v)
				end
				WhiteHits:Clean(entitylib.Events.EntityAdded:Connect(hookHighlight))
				WhiteHits:Clean(entitylib.Events.EntityRemoved:Connect(function(v)
					local highlight = v.Character and v.Character:FindFirstChild('_DamageHighlight_')
					if highlight and hookedHighlights[highlight] then
						hookedHighlights[highlight]:Disconnect()
						hookedHighlights[highlight] = nil
					end
				end))
			else
				for _, conn in pairs(hookedHighlights) do
					if typeof(conn) == "RBXScriptConnection" then
						conn:Disconnect()
					end
				end
				table.clear(hookedHighlights)
			end
		end
	})
end)																																																				
run(function()
	local BCR
	local Value
	local old
	local inf = math.huge or 9e9
	BCR = vape.Categories.Blatant:CreateModule({
		Name = "BlockCPSRemover",
		Function = function(callback)
			if callback then
				old = bedwars.SharedConstants.CpsConstants['BLOCK_PLACE_CPS']
				bedwars.SharedConstants.CpsConstants['BLOCK_PLACE_CPS'] = Value.Value == 0 and inf or Value.Value
			else
				bedwars.SharedConstants.CpsConstants['BLOCK_PLACE_CPS'] = old
				old = nil
			end
		end,
	})
	Value = BCR:CreateSlider({
		Name = "CPS",
		Suffix = "s",
		Tooltip = "Changes the limit to the CPS cap(0 = remove)",
		Default = 0,
		Min = 0,
		Max = 100,
		Function = function()
			if BCR.Enabled then
				bedwars.SharedConstants.CpsConstants['BLOCK_PLACE_CPS'] = Value.Value == 0 and inf or Value.Value
			else
				if old == nil then old = 12 end
				bedwars.SharedConstants.CpsConstants['BLOCK_PLACE_CPS'] = old
				old = nil
			end
		end,
		
	})
end)
run(function()
	local Shaders
	local Lighting = lightingService
	local old = {
		Technology = nil,
		GlobalShadows = nil,
		SS = nil, -- HITLER,
		Bright = nil,
		EC = nil,
		EDS =  nil,
		CT = nil,
		ODA = nil,
		ESS = nil,
	}
	Shaders = vape.Legit:CreateModule({
		Name = "Shaders",
		Function = function(callback)
			if callback then
				pcall(function()
					local RS = replicatedStorage
					local folder = Instance.new("Folder")
					folder.Name = "LightingStuffThingys"
					folder.Parent = RS

					for _, v in ipairs(Lighting:GetChildren()) do
						v.Parent = folder
					end
				end)
				pcall(function()
					old.Technology = Lighting.Technology
					old.GlobalShadows = Lighting.GlobalShadows
					old.SS = Lighting.ShadowSoftness
					old.Bright = Lighting.Brightness
					old.EC = Lighting.ExposureCompensation
					old.EDS = Lighting.EnvironmentDiffuseScale
					old.ESS = Lighting.EnvironmentSpecularScale
					old.CT = Lighting.ClockTime
					old.ODA = Lighting.OutdoorAmbient
					Lighting.GlobalShadows = true
					Lighting.ShadowSoftness = 0.7
					Lighting.Brightness = 1.5
					Lighting.ExposureCompensation = -0.15
					Lighting.EnvironmentDiffuseScale = 0.6
					Lighting.EnvironmentSpecularScale = 0.4
					Lighting.ClockTime = 14
					Lighting.OutdoorAmbient = Color3.fromRGB(160, 160, 160)
					Lighting.Technology = Enum.Technology.Future
				end)

				local Bloom = Instance.new("BloomEffect")
				Bloom.Intensity = 0.45
				Bloom.Size = 32
				Bloom.Threshold = 0.9
				Bloom.Parent = Lighting

				local Color = Instance.new("ColorCorrectionEffect")
				Color.Brightness = 0.05
				Color.Contrast = -0.05
				Color.Saturation = 0.12
				Color.TintColor = Color3.fromRGB(255, 242, 230)
				Color.Parent = Lighting

				local DoF = Instance.new("DepthOfFieldEffect")
				DoF.FarIntensity = 0.15
				DoF.NearIntensity = 0
				DoF.FocusDistance = 60
				DoF.InFocusRadius = 50
				DoF.Parent = Lighting

				local Blur = Instance.new("BlurEffect")
				Blur.Size = 2
				Blur.Parent = Lighting

				local Atmosphere = Instance.new("Atmosphere")
				Atmosphere.Density = 0.35
				Atmosphere.Offset = 0.25
				Atmosphere.Glare = 0
				Atmosphere.Haze = 1.2
				Atmosphere.Color = Color3.fromRGB(245, 235, 225)
				Atmosphere.Parent = Lighting
			else
				pcall(function()
					for _, v in ipairs(lightingService:GetChildren()) do
						if v then
							v:Destroy()
						end
					end
					task.wait(0.025)
					local RS = replicatedStorage
					local folder = RS:FindFirstChild("LightingStuffThingys")
					if not folder then return end
					local children = folder:GetChildren()

					for _, v in ipairs(children) do
						v.Parent = Lighting
					end

					folder:Destroy()
				end)
				pcall(function()
					Lighting.Technology = old.Technology
					Lighting.GlobalShadows = old.GlobalShadows
					Lighting.ShadowSoftness = old.SS
					Lighting.Brightness = old.Bright
					Lighting.ExposureCompensation = old.EC
					Lighting.EnvironmentDiffuseScale = old.EDS
					Lighting.EnvironmentSpecularScale = old.ESS
					Lighting.ClockTime = old.CT
					Lighting.OutdoorAmbient = old.ODA
					task.wait(.025)
					old.Technology = nil
					old.GlobalShadows = nil
					old.SS = nil
					old.Bright = nil
					old.EC = nil
					old.EDS = nil
					old.ESS = nil
					old.CT = nil
					old.ODA = nil
				end)
			end
		end
	})
end)

run(function()
	local MouseTP
	local mode
	local pos
	local function getNearestPlayer()
		local character = lplr.Character
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		if not hrp then return nil end

		local nearestPlayer = nil
		local shortestDistance = math.huge or (2^1024-1)
		local myPos = hrp.Position

		for _, player in ipairs(playersService:GetPlayers()) do
			if player ~= lplr then
				local char = player.Character
				local root = char and char:FindFirstChild("HumanoidRootPart")
				local hum = char and char:FindFirstChildOfClass("Humanoid")

				if root and hum and hum.Health > 0 then
					local dist = (root.Position - myPos).Magnitude
					if dist < shortestDistance then
						nearestPlayer = player
					end
				end
			end
		end

		return nearestPlayer
	end
	local function Elektra(type)
		if type == "Mouse" then
			local rayCheck = RaycastParams.new()
			rayCheck.RespectCanCollide = true
			local ray = cloneref(lplr:GetMouse()).UnitRay
			rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
			ray = workspace:Raycast(ray.Origin, ray.Direction * 10000, rayCheck)
			position = ray and ray.Position + Vector3.new(0, entitylib.character.HipHeight or 2, 0)
			if not position then
				notif('MouseTP', 'No position found.', 5)
				MouseTP:Toggle(false)
				return
			end
			
			if bedwars.AbilityController:canUseAbility('ELECTRIC_DASH') then
				local info = TweenInfo.new(0.72,Enum.EasingStyle.Linear,Enum.EasingDirection.Out)
				local tween = tweenService:Create(entitylib.character.RootPart,info,{CFrame = CFrame.lookAlong(position, entitylib.character.RootPart.CFrame.LookVector)})
				tween:Play()
				task.wait(0.69)
				bedwars.AbilityController:useAbility('ELECTRIC_DASH')
				MouseTP:Toggle(false)
			end
		else
			local FoundedPLR = getNearestPlayer()
			if FoundedPLR then
				local position = FoundedPLR.Character.HumanoidRootPart.Position + Vector3.new(0, entitylib.character.HipHeight or 2, 0)
				if not position then
					notif('MouseTP', 'No position found.', 5)
					MouseTP:Toggle(false)
					return
				end
				
				if bedwars.AbilityController:canUseAbility('ELECTRIC_DASH') then
					local info = TweenInfo.new(0.72,Enum.EasingStyle.Linear,Enum.EasingDirection.Out)
					local tween = tweenService:Create(entitylib.character.RootPart,info,{CFrame = CFrame.lookAlong(position, entitylib.character.RootPart.CFrame.LookVector)})
					tween:Play()
					task.wait(0.69)
					bedwars.AbilityController:useAbility('ELECTRIC_DASH')
					MouseTP:Toggle(false)
				end
			end
		end
	end
	
	local function Davey(type)
		if type == "Mouse" then
			local Cannon = getItem("cannon")
			local ray = cloneref(lplr:GetMouse()).UnitRay
			local rayCheck = RaycastParams.new()
			rayCheck.RespectCanCollide = true
			rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
			ray = workspace:Raycast(ray.Origin, ray.Direction * 10000, rayCheck)
			position = ray and ray.Position + Vector3.new(0, entitylib.character.HipHeight or 2, 0)

			if not position then
				notif('MouseTP', 'No position found.', 5,"warning")
				MouseTP:Toggle(false)
				return
			end

				
			if not Cannon then
				notif('MouseTP', 'No cannon found.', 5,"warning")
				MouseTP:Toggle(false)
				return
			end

			if not entitylib.isAlive then
				notif('MouseTP', 'Cannot locate where i am at?', 5,"warning")
				MouseTP:Toggle(false)
				return
			end
			local pos = entitylib.character.RootPart.Position
			pos = pos - Vector3.new(0, (entitylib.character.HipHeight + (entitylib.character.RootPart.Size.Y / 2)) - 3, 0)
			local rounded = Vector3.new(math.round(pos.X / 3) * 3, math.round(pos.Y / 3) * 3, math.round(pos.Z / 3) * 3)
			bedwars.placeBlock(rounded, 'cannon', false)
			local block, blockpos = getPlacedBlock(rounded)
			if block then
				if block.Name == "cannon" then
					if (entitylib.character.RootPart.Position - block.Position).Magnitude < 20 then
						bedwars.Client:Get(remotes.CannonAim):SendToServer({
							cannonBlockPos = blockpos,
							lookVector = position
						})
						local broken = 0.1
						if bedwars.BlockController:calculateBlockDamage(lplr, {blockPosition = blockpos}) < block:GetAttribute('Health') then
							broken = 0.4
							bedwars.breakBlock(block, true, true)
						end
			
						task.delay(broken, function()
							for _ = 1, 3 do
								local call = bedwars.Client:Get(remotes.CannonLaunch):CallServer({cannonBlockPos = blockpos})
								if humanoid:GetState() ~= Enum.HumanoidStateType.Jumping then
									humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
								end
								if call then
									bedwars.breakBlock(block, true, true)
									break
								end
								task.wait(0.1)
							end
						end)
						MouseTP:Toggle(false)
					end
				end
			end
		else
			local Cannon = getItem("cannon")
			local FoundedPLR = getNearestPlayer()
			if FoundedPLR then
				local position = FoundedPLR.Character.HumanoidRootPart.Position + Vector3.new(0, entitylib.character.HipHeight or 2, 0)
				local old = nil
				if not position then
					notif('MouseTP', 'No position found.', 5)
					MouseTP:Toggle(false)
					return
				end
				if not Cannon then
					notif('MouseTP', 'No cannon found.', 5,"warning")
					MouseTP:Toggle(false)
					return
				end

				if not entitylib.isAlive then
					notif('MouseTP', 'Cannot locate where i am at?', 5,"warning")
					MouseTP:Toggle(false)
					return
				end
				local pos = entitylib.character.RootPart.Position
				pos = pos - Vector3.new(0, (entitylib.character.HipHeight + (entitylib.character.RootPart.Size.Y / 2)) - 3, 0)
				local rounded = Vector3.new(math.round(pos.X / 3) * 3, math.round(pos.Y / 3) * 3, math.round(pos.Z / 3) * 3)
				bedwars.placeBlock(rounded, 'cannon', false)
				local block, blockpos = getPlacedBlock(rounded)
				if block then
					if block.Name == "cannon" then
						if (entitylib.character.RootPart.Position - block.Position).Magnitude < 20 then
							bedwars.Client:Get(remotes.CannonAim):SendToServer({
								cannonBlockPos = blockpos,
								lookVector = position
							})
							local broken = 0.1
							if bedwars.BlockController:calculateBlockDamage(lplr, {blockPosition = blockpos}) < block:GetAttribute('Health') then
								broken = 0.4
								bedwars.breakBlock(block, true, true)
							end
				
							task.delay(broken, function()
								for _ = 1, 3 do
									local call = bedwars.Client:Get(remotes.CannonLaunch):CallServer({cannonBlockPos = blockpos})
									if humanoid:GetState() ~= Enum.HumanoidStateType.Jumping then
										humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
									end
									if call then
										bedwars.breakBlock(block, true, true)
										break
									end
									task.wait(0.1)
								end
							end)
							MouseTP:Toggle(false)
						end
					end
				end
			end
		end
	end

	local function Yuzi(type)
		if type == "Mouse" then
			local old = nil
			local rayCheck = RaycastParams.new()
			rayCheck.RespectCanCollide = true
			local ray = cloneref(lplr:GetMouse()).UnitRay
			rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
			ray = workspace:Raycast(ray.Origin, ray.Direction * 10000, rayCheck)
			position = ray and ray.Position + Vector3.new(0, entitylib.character.HipHeight or 2, 0)
			if not position then
				notif('MouseTP', 'No position found.', 5)
				MouseTP:Toggle(false)
				return
			end
			
			if bedwars.AbilityController:canUseAbility('dash') then
				old = bedwars.YuziController.dashForward
				bedwars.YuziController.dashForward = function(v1,v2)
					local arg = nil
					if v1 then
						arg = v1
					else
						arg = v2
					end
					if entitylib.isAlive then
						entitylib.character.RootPart.CFrame = CFrame.lookAt(entitylib.character.RootPart.Position,entitylib.character.RootPart.Position + arg * Vector3.new(1, 0, 1))
						entitylib.character.Humanoid.JumpHeight = 0.5
						entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
						entitylib.character.RootPart:ApplyImpulse(CFrame.lookAlong(position, entitylib.character.RootPart.CFrame.LookVector))
						bedwars.JumpHeightController:setJumpHeight(cloneref(game:GetService("StarterPlayer")).CharacterJumpHeight)
						bedwars.SoundManager:playSound(bedwars.SoundList.DAO_SLASH)
						local any_playAnimation_result1 = bedwars.GameAnimationUtil:playAnimation(lplr, bedwars.AnimationType.DAO_DASH)
						if any_playAnimation_result1 ~= nil then
							any_playAnimation_result1:AdjustSpeed(2.5)
						end
					end
				end
				bedwars.AbilityController:useAbility('dash',nil,{
					direction = gameCamera.CFrame.LookVector,
					origin = entitylib.character.RootPart.Position,
					weapon = store.hand.tool.Name.itemType,
				})
				task.wait(0.15)
				bedwars.YuziController.dashForward = old
				old = nil
				MouseTP:Toggle(false)
			end
		else
			local FoundedPLR = getNearestPlayer()
			if FoundedPLR then
				local position = FoundedPLR.Character.HumanoidRootPart.Position + Vector3.new(0, entitylib.character.HipHeight or 2, 0)
				local old = nil
				if not position then
					notif('MouseTP', 'No position found.', 5)
					MouseTP:Toggle(false)
					return
				end
				
				if bedwars.AbilityController:canUseAbility('dash') then
					old = bedwars.YuziController.dashForward
					bedwars.YuziController.dashForward = function(v1,v2)
						local arg = nil
						if v1 then
							arg = v1
						else
							arg = v2
						end
						if entitylib.isAlive then
							entitylib.character.RootPart.CFrame = CFrame.lookAt(entitylib.character.RootPart.Position,entitylib.character.RootPart.Position + arg * Vector3.new(1, 0, 1))
							entitylib.character.Humanoid.JumpHeight = 0.5
							entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
							entitylib.character.RootPart:ApplyImpulse(CFrame.lookAlong(position, entitylib.character.RootPart.CFrame.LookVector))
							bedwars.JumpHeightController:setJumpHeight(cloneref(game:GetService("StarterPlayer")).CharacterJumpHeight)
							bedwars.SoundManager:playSound(bedwars.SoundList.DAO_SLASH)
							local any_playAnimation_result1 = bedwars.GameAnimationUtil:playAnimation(lplr, bedwars.AnimationType.DAO_DASH)
							if any_playAnimation_result1 ~= nil then
								any_playAnimation_result1:AdjustSpeed(2.5)
							end
						end
					end
					bedwars.AbilityController:useAbility('dash',nil,{
						direction = gameCamera.CFrame.LookVector,
						origin = entitylib.character.RootPart.Position,
						weapon = store.hand.tool.Name.itemType,
					})
					task.wait(0.15)
					bedwars.YuziController.dashForward = old
					old = nil
					MouseTP:Toggle(false)
				end
			end
		end
	end

	local function Zar(type)
		notif('MouseTP', 'Comming soon!', 8,'warning')
		MouseTP:Toggle(false)
		return
	end

	local function Mouse(type)
		if type == "Mouse" then
			local position
			local rayCheck = RaycastParams.new()
			rayCheck.RespectCanCollide = true
			local ray = cloneref(lplr:GetMouse()).UnitRay
			rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
			ray = workspace:Raycast(ray.Origin, ray.Direction * 10000, rayCheck)
			position = ray and ray.Position + Vector3.new(0, entitylib.character.HipHeight or 2, 0)
			entitylib.character.RootPart.CFrame = CFrame.lookAlong(position, entitylib.character.RootPart.CFrame.LookVector)
		
			if not position then
				notif('MouseTP', 'No position found.', 5)
				MouseTP:Toggle(false)
				return
			end
		else
			local FoundedPLR = getNearestPlayer()
			if FoundedPLR then
				local position = FoundedPLR.Character.HumanoidRootPart.Position + Vector3.new(0, entitylib.character.HipHeight or 2, 0)
				entitylib.character.RootPart.CFrame = CFrame.lookAlong(position, entitylib.character.RootPart.CFrame.LookVector)
				if not position then
					notif('MouseTP', 'No player found.', 5)
					MouseTP:Toggle(false)
					return
				end
			end
		end
		MouseTP:Toggle(false)
	end

	MouseTP = vape.Categories.Utility:CreateModule({
		Name = 'MouseTP',
		Function = function(callback)
			if not callback then return end
			if callback then
				if mode.Value == "Mouse" then
					Mouse(pos.Value)
				elseif mode.Value == "Kits" then
					if store.equippedKit == "elektra" then
						Elektra(pos.Value)
					elseif store.equippedKit == "davey" then
						Davey(pos.Value)
					elseif store.equippedKit == "dasher" then
						Yuzi(pos.Value)
					elseif store.equippedKit == "gun_blade" then
						Zar(pos.Value)
					else
						vape:CreateNotification("MouseTP", "Current kit is not supported for MouseTP", 4.5, "warning")
						MouseTP:Toggle(false)
						return
					end
				else
					Mouse()
				end
			end
		end,
	})
	mode = MouseTP:CreateDropdown({
		Name = "Mode",
		List = {'Mouse','Kits'}
	})
	pos =  MouseTP:CreateDropdown({
		Name = "Position",
		List = {'Cloeset Player', 'Mouse'}
	})
end)

run(function()
    local KitDisplay

    local function getKitMeta(player)
    	local kit = player:GetAttribute('PlayingAsKits') or player:GetAttribute('PlayingAsKit') or 'none'
    	return bedwars.BedwarsKitMeta[kit] or bedwars.BedwarsKitMeta.none
    end

    local function getPlayerFromDraft(render, name)
    	local id = render and render:match('id=(%d+)')
    	if id then
    		local player = playersService:GetPlayerByUserId(tonumber(id))
    		if player then
    			return player
    		end
    	end

    	for _, v in playersService:GetPlayers() do
    		if render and render:find('id=' .. v.UserId, 1, true) then
    			return v
    		end

    		if name and (v.Name == name or v.DisplayName == name or v:GetAttribute('DisguiseDisplayName') == name) then
    			return v
    		end

    		local displayName
    		pcall(function()
    			displayName = bedwars.StreamerModeController:getDisplayName(v)
    		end)
    		if name and displayName == name then
    			return v
    		end
    	end
    	return nil
    end

    local waitForChild = function(start, ...)
    	local parent = start
    	for _, v in {...} do
    		parent = parent and parent:WaitForChild(v, 5)
    		if not parent then
    			break
    		end
    	end
    	return parent
    end

    local function getPlayerName(card)
    	local textbar = card and card:FindFirstChild('TextBackgroundBar')
    	local label = textbar and textbar:FindFirstChild('PlayerName') or card and card:FindFirstChild('PlayerName', true)
    	return label and label.Text or ''
    end

    local function getDraftCard(container)
    	if not container then
    		return
    	end
    	return container.Name == 'MatchDraftPlayerCard' and container or container:FindFirstChild('MatchDraftPlayerCard', true)
    end

    local function callback5v5(v, plr)
    	if not v then
    		return
    	end
    	local render = v:FindFirstChild('PlayerRender', true)
    	local player = plr or getPlayerFromDraft(render and render.Image or '', getPlayerName(v))

    	if player then
    		local kitImage = getKitMeta(player)
    		local roact = v:FindFirstChild('KitImage')

    		if not roact then
    			roact = Instance.new('ImageLabel', v)
    			roact.BackgroundTransparency = 1
    			roact.AnchorPoint = Vector2.new(1, 0.5)
    			roact.Position = UDim2.fromScale(1.05, 0.5)
    			roact.Name = 'KitImage'
    			roact.Size = UDim2.fromScale(1.5, 1.5)
    			roact.ZIndex = 1
    			roact.ImageTransparency = 0.4
    			roact.SliceCenter = Rect.new(0, 0, 0, 0)
    			roact.SliceScale = 1
    			roact.ScaleType = Enum.ScaleType.Crop

    			KitDisplay:Clean(roact)

    			local ratio = Instance.new('UIAspectRatioConstraint', roact)
    			ratio.Name = '1'
    			ratio.AspectRatio = 1
    			ratio.AspectType = Enum.AspectType.FitWithinMaxSize
    			ratio.DominantAxis = Enum.DominantAxis.Width
    		end

    		roact.Image = kitImage.renderImage
    		roact.Position = UDim2.fromScale(1.05, 0)
    		tweenService:Create(roact, TweenInfo.new(0.2, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out), {Position = UDim2.fromScale(1.05, 0.4)}):Play()

    		local function update()
    			kitImage = getKitMeta(player)
    			roact.Image = kitImage.renderImage
    		end

    		KitDisplay:Clean(player:GetAttributeChangedSignal('PlayingAsKits'):Connect(update))
    		KitDisplay:Clean(player:GetAttributeChangedSignal('PlayingAsKit'):Connect(update))
    	end
    end

    local function callbacksquad(v)
    	if not v then
    		return
    	end
    	local render = v:FindFirstChild('PlayerRender', true)
    	local player = render and getPlayerFromDraft(render.Image, '') or nil

    	if player then
    		local kitImage = getKitMeta(player)
    		local Roact = v:FindFirstChild('Kitcvrender')

    		if not Roact then
    			local base = v:FindFirstChild('3') or v:WaitForChild('3', 5)
    			if not base then
    				return
    			end
    			Roact = base:Clone()
    			Roact.Parent = v
    			Roact.Name = 'Kitcvrender'
    			KitDisplay:Clean(Roact)
    		end

    		Roact.Image = kitImage.renderImage

    		KitDisplay:Clean(render:GetPropertyChangedSignal('Image'):Connect(function()
    			local newplayer = getPlayerFromDraft(render.Image, '')
    			if newplayer then
    				player = newplayer
    				kitImage = getKitMeta(player)
    				Roact.Image = kitImage.renderImage
    			end
    		end))

    		local function update()
    			kitImage = getKitMeta(player)
    			Roact.Image = kitImage.renderImage
    		end

    		KitDisplay:Clean(player:GetAttributeChangedSignal('PlayingAsKits'):Connect(update))
    		KitDisplay:Clean(player:GetAttributeChangedSignal('PlayingAsKit'):Connect(update))
    	end
    end

    local function setup5v5(DraftApp)
    	local Background = DraftApp:FindFirstChild('DraftAppBackground')
    	local BodyContainer = Background and Background:FindFirstChild('1') and Background['1']:FindFirstChild('BodyContainer')
    	local hooked = false

    	for i = 1, 2 do
    		local dtc = BodyContainer and BodyContainer:FindFirstChild('Team' .. i .. 'Column')
    		if dtc then
    			hooked = true
    			KitDisplay:Clean(dtc.ChildAdded:Connect(function(child)
    				task.delay(0.2, function()
    					if KitDisplay.Enabled then
    						callback5v5(getDraftCard(child))
    					end
    				end)
    			end))

    			for _, v in dtc:GetChildren() do
    				if v:IsA('Frame') then
    					callback5v5(getDraftCard(v))
    				end
    			end
    		end
    	end

    	if not hooked then
    		for _, label in DraftApp:GetDescendants() do
    			if label:IsA('TextLabel') and label.Name == 'PlayerName' then
    				local container = label.Parent
    				for _ = 1, 3 do
    					container = container and container.Parent
    				end
    				if container then
    					callback5v5(getDraftCard(container))
    				end
    			end
    		end

    		KitDisplay:Clean(DraftApp.DescendantAdded:Connect(function(child)
    			if child:IsA('TextLabel') and child.Name == 'PlayerName' then
    				task.delay(0.2, function()
    					local container = child.Parent
    					for _ = 1, 3 do
    						container = container and container.Parent
    					end
    					if KitDisplay.Enabled and container then
    						callback5v5(getDraftCard(container))
    					end
    				end)
    			end
    		end))
    	end

    	return hooked
    end

    local function setupSquad(DraftApp)
    	local Background = DraftApp:FindFirstChild('DraftAppBackground')
    	local BodyContainer = Background and Background:FindFirstChild('1') and Background['1']:FindFirstChild('BodyContainer')
    	local TeamsColumn = BodyContainer and BodyContainer:FindFirstChild('TeamsColumn')
    	if not TeamsColumn then
    		return
    	end

    	for _, v: Instance in TeamsColumn:GetChildren() do
    		if v:IsA('Frame') then
    			local plrframe = waitForChild(v, '1', '2', '4')
    			if plrframe then
    				for _, plr in plrframe:GetChildren() do
    					callbacksquad(plr)
    				end

    				KitDisplay:Clean(plrframe.ChildAdded:Connect(function(plr)
    					KitDisplay:Toggle()
    					KitDisplay:Toggle()
    				end))
    			end
    		end
    	end
    end

    KitDisplay = vape.Categories.Render:CreateModule({
    	Name = 'Kit Display',
    	Function = function(call)
    		if call then
    			local DraftApp = lplr.PlayerGui:WaitForChild('MatchDraftApp', 9e9)
    			setup5v5(DraftApp)
    			setupSquad(DraftApp)
    		end
    	end,
    	Tooltip = 'Allows you to see the other opponent kits'
    })
end)
run(function()
    local LegacyAnimation

    local function isFirstPerson()
        local char = lplr.Character
        if not char then return false end
        local head = char:FindFirstChild('Head')
        if not head then return false end
        return head.LocalTransparencyModifier == 1
    end

    LegacyAnimation = vape.Categories.Render:CreateModule({
        Name = 'LegacyAnimation',
        Function = function(callback)
            if callback then
                local frameCounter = 0
                workspace:SetAttribute('RbxLegacyAnimationBlending', not isFirstPerson())
                LegacyAnimation:Clean(runService.Heartbeat:Connect(function()
                    frameCounter = frameCounter + 1
                    if frameCounter % 6 == 0 then
                        workspace:SetAttribute('RbxLegacyAnimationBlending', not isFirstPerson())
                    end
                end))
            else
                workspace:SetAttribute('RbxLegacyAnimationBlending', false)
            end
        end,
        Tooltip = 'Enables legacy animation blending in 3rd person only'
    })
end)

run(function()
	local AutoHonor
	local Delay
	local honoredusers = {}
	local maxhonors = 2
	
	local function getTeammates()
		local teammates = {}
		local nonteammates = {}
		local myTeam = lplr.Team
		
		for i, plr in playersService:GetPlayers() do
			if plr ~= lplr then
				if plr.Team == myTeam then
					table.insert(teammates, plr)
				else
					table.insert(nonteammates, plr)
				end
			end
		end
		return teammates, nonteammates
	end
	
	local function honorPlayers()
		if #honoredusers >= maxhonors then return end
		if not bedwars.HonorController then return end
		
		local teammates, nonteammates = getTeammates()
		
		if #teammates > 0 and #honoredusers < maxhonors then
			local randomTeammate = teammates[math.random(1, #teammates)]
			if not honoredusers[randomTeammate.UserId] then
				task.wait(Delay.Value)
				bedwars.HonorController:honorPlayer(randomTeammate.UserId)
				honoredusers[randomTeammate.UserId] = true
			end
		end
		
		if #nonteammates > 0 and #honoredusers < maxhonors then
			local randomEnemy = nonteammates[math.random(1, #nonteammates)]
			if not honoredusers[randomEnemy.UserId] then
				task.wait(Delay.Value)
				bedwars.HonorController:honorPlayer(randomEnemy.UserId)
				honoredusers[randomEnemy.UserId] = true
			end
		end
	end
	
	AutoHonor = vape.Categories.Minigames:CreateModule({
		Name = "AutoHonor",
		Function = function(callback)
			if callback then
				AutoHonor:Clean(vapeEvents.EntityDeathEvent.Event:Connect(function(deathTable)
					if deathTable.finalKill and deathTable.entityInstance == lplr.Character and isEveryoneDead() and store.matchState ~= 2 then
						pcall(honorPlayers)
					end
				end))
				AutoHonor:Clean(vapeEvents.MatchEndEvent.Event:Connect(function(...)
					pcall(honorPlayers)
				end))
			else
				table.clear(honoredusers)
			end
		end
	})
	Delay = AutoHonor:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Default = 0.05
	})
end)

run(function()
	-- SkinChanger, ported from catsix. Client-side only: reskins the items you hold.
	local ReplicatedStorage = replicatedStorage
	local LocalPlayer = lplr
	local VapeEvents = vapeEvents
	-- Coo's bedwars table doesn't carry these, so load them straight from the game
	local ItemSkinType, getItemSkinMeta, AudioManager = {}, function() return nil end, nil
	pcall(function()
		ItemSkinType = require(replicatedStorage.TS.games.bedwars['item-skin']['item-skin-types']).ItemSkinType or {}
	end)
	pcall(function()
		getItemSkinMeta = require(replicatedStorage.TS.games.bedwars['item-skin']['item-skin-meta']).getItemSkinMeta or getItemSkinMeta
	end)
	pcall(function()
		AudioManager = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out).AudioManager
	end)
	local SkinChanger
	local Options = {}
	local Skins, Families, Groups, Order = {}, {}, {}, {}
	local Names, Extras = {}, {}
	local Sounds = {}
	local Applied = setmetatable({}, {__mode = "k"})
	local Originals = setmetatable({}, {__mode = "k"})
	local Watching, LastHand, Queued
	local Tiers: {[string]: boolean} = {leather = true, chainmail = true, wood = true, stone = true, gold = true, iron = true, diamond = true, emerald = true}
	local KitPrefixes: {[string]: boolean} = {tactical = true, flower = true, falconer = true, life = true, feather = true}
	local Fallback = {}
	
	for _, v: string in ItemSkinType do
	    local Meta = getItemSkinMeta(v)
	    local Item = Meta and Meta.itemType and bedwars.ItemMeta[Meta.itemType]
	    if Item and not (Item.block and not Item.image) then
	        local Label: string = `_{v}_`
	        for Segment: string in Meta.itemType:gmatch("[^_]+") do
	            Label = Label:gsub(`_{Segment}_`, "_")
	        end
	        Label = Label:gsub("^_+", ""):gsub("_+$", "")
	        Label = (tostring(Label ~= "" and Label or v):gsub("_", " "):gsub("%a+", function(Word: string)
	            return `{Word:sub(1, 1):upper()}{Word:sub(2)}`
	        end))
	
	        Skins[Meta.itemType] = Skins[Meta.itemType] or {}
	        Skins[Meta.itemType][Label] = v
	    end
	end
	
	for ItemType: string in Skins do
	    local Family: string = ItemType:gsub("_%d+$", "")
	    local Tier, Base = Family:match("^([^_]+)_(.+)$")
	    Family = Tier and Tiers[Tier] and Base or Family
	    local Kit, Rest = Family:match("^([^_]+)_(.+)$")
	    Family = Kit and KitPrefixes[Kit] and Rest or Family
	    Family = Family:gsub("_left$", "")
	    Family = Family:gsub("_helmet$", "_armor"):gsub("_chestplate$", "_armor"):gsub("_leggings$", "_armor"):gsub("_boots$", "_armor")
	    if not Groups[Family] then
	        Groups[Family] = {}
	        table.insert(Order, Family)
	    end
	    Families[ItemType] = Family
	    table.insert(Groups[Family], ItemType)
	end
	
	for Family: string, Members: {string} in Groups do
	    table.sort(Members)
	    Fallback[Family] = {}
	    for _, ItemType: string in Members do
	        for Label: string, Skin: string in Skins[ItemType] do
	            Fallback[Family][Label] = Fallback[Family][Label] or Skin
	        end
	    end
	
	    Names[Family] = (tostring(#Members > 1 and Family or Members[1]):gsub("_", " "):gsub("%a+", function(Word: string)
	        return `{Word:sub(1, 1):upper()}{Word:sub(2)}`
	    end))
	end
	table.sort(Order, function(A: string, B: string)
	    return Names[A] < Names[B]
	end)
	
	for _, v: string in {"lobby_kaida_claw", "bear_claws", "summoner_claw_1", "summoner_claw_2", "summoner_claw_3", "summoner_claw_4"} do
	    if ReplicatedStorage.Items:FindFirstChild(v) then
	        local Label: string = (tostring((v:gsub("^lobby_", ""))):gsub("_", " "):gsub("%a+", function(Word: string)
	            return `{Word:sub(1, 1):upper()}{Word:sub(2)}`
	        end))
	        Extras[Label] = v
	    end
	end
	
	local function SetToolSkin(Tool: Instance?, Skin: string?)
	    if typeof(Tool) ~= "Instance" then return end
	
	    if Skin then
	        if not Originals[Tool] then
	            Originals[Tool] = {Value = Tool:GetAttribute("ItemSkin")}
	        end
	        if Tool:GetAttribute("ItemSkin") ~= Skin then
	            Tool:SetAttribute("ItemSkin", Skin)
	        end
	    elseif Originals[Tool] then
	        local Original = Originals[Tool]
	        Originals[Tool] = nil
	        Tool:SetAttribute("ItemSkin", Original.Value)
	    end
	end
	
	local function GetLabel(ItemType: string): string?
	    local Family = SkinChanger.Enabled and Families[ItemType]
	    local Option = Family and Options[Family]
	    return Option and Option.Value or nil
	end
	
	local function GetSkin(ItemType: string): string?
	    local Label = GetLabel(ItemType)
	    if not Label or Extras[Label] then return nil end
	
	    return Skins[ItemType][Label] or Fallback[Families[ItemType]][Label]
	end
	
	local function GetModel(ItemType: string): string?
	    local Label = GetLabel(ItemType)
	    return Label and (Extras[Label] or GetSkin(ItemType)) or nil
	end
	
	local function ApplyModel(Accessory: Instance)
	    local Model: string? = GetModel(Accessory.Name)
	    if not Model then return end
	
	    local Handle: Instance? = Accessory:FindFirstChild("Handle")
	    local Template: Instance? = ReplicatedStorage.Items:FindFirstChild(Model)
	    if not Handle or not Template or Applied[Accessory] then return end
	
	    local Grip: Instance? = Handle:FindFirstChild("RightGripAttachment")
	    local TemplateGrip: Instance? = Template.Handle:FindFirstChild("RightGripAttachment")
	    local Record = {
	        Model = Model,
	        Parts = {},
	        Size = Handle.Size,
	        Grip = Grip and Grip.CFrame or nil
	    }
	    Applied[Accessory] = Record
	
	    for _, v: Instance in Handle:GetChildren() do
	        if v:IsA("BasePart") and v:GetAttribute("SkinHidden") == nil then
	            v:SetAttribute("SkinHidden", v.Transparency)
	            v.Transparency = 1
	        end
	    end
	
	    if Handle:IsA("MeshPart") and Template.Handle:IsA("MeshPart") then
	        Handle:ApplyMesh(Template.Handle)
	    end
	    Handle.Size = Template.Handle.Size
	    if Grip and TemplateGrip then
	        Grip.CFrame = TemplateGrip.CFrame
	    end
	
	    for _, v: Instance in Template.Handle:GetChildren() do
	        if v:IsA("BasePart") then
	            local Part: BasePart = v:Clone()
	            Part.CanCollide = false
	            Part.CanTouch = false
	            Part.CanQuery = false
	            Part.Massless = true
	            Part.CFrame = Handle.CFrame * (Template.Handle.CFrame:Inverse() * v.CFrame)
	            Part.Parent = Handle
	
	            local Weld: WeldConstraint = Instance.new("WeldConstraint")
	            Weld.Part0 = Handle
	            Weld.Part1 = Part
	            Weld.Parent = Part
	            table.insert(Record.Parts, Part)
	        end
	    end
	end
	
	local function ApplySounds()
	    for ItemType: string in Skins do
	        local Meta = bedwars.ItemMeta[ItemType]
	        if Meta and Meta.sword then
	            local Skin = GetSkin(ItemType)
	            local SkinMeta = Skin and getItemSkinMeta(Skin)
	            local Sword = SkinMeta and SkinMeta.sword
	            if Sword and (Sword.swingSounds or Sword.hitSounds) then
	                if not Sounds[ItemType] then
	                    Sounds[ItemType] = {swing = Meta.sword.swingSounds, hit = Meta.sword.hitSounds}
	                end
	                Meta.sword.swingSounds = Sword.swingSounds or Sounds[ItemType].swing
	                Meta.sword.hitSounds = Sword.hitSounds or Sounds[ItemType].hit
	            elseif Sounds[ItemType] then
	                Meta.sword.swingSounds = Sounds[ItemType].swing
	                Meta.sword.hitSounds = Sounds[ItemType].hit
	                Sounds[ItemType] = nil
	            end
	        end
	    end
	end
	
	local function ApplySkins()
	    local Inventory = store.inventory.inventory
	    local HandSkin: string? = Inventory.hand and Inventory.hand.itemSkin
	    local Changed: boolean = false
	    for _, v: any in Inventory.items do
	        local Skin = GetSkin(v.itemType)
	        SetToolSkin(v.tool, Skin)
	        if (v.itemSkin or "") ~= (Skin or "") then
	            v.itemSkin = Skin
	            Changed = true
	        end
	    end
	    if Inventory.hand then
	        local Skin = GetSkin(Inventory.hand.itemType)
	        SetToolSkin(Inventory.hand.tool, Skin)
	        if (Inventory.hand.itemSkin or "") ~= (Skin or "") then
	            Inventory.hand.itemSkin = Skin or ""
	            Changed = true
	        end
	    end
	
	    local Hand = Inventory.hand and Inventory.hand.itemType
	    if not Changed and Hand == LastHand then return end
	
	    local HandChanged: boolean = Hand ~= LastHand or ((Inventory.hand and Inventory.hand.itemSkin) or "") ~= (HandSkin or "")
	    LastHand = Hand
	    if HandChanged then
	        bedwars.InventoryViewmodelController:handleStore(bedwars.Store:getState())
	    end
	    if not LocalPlayer.Character then return end
	
	    for _, v: Instance in LocalPlayer.Character:GetChildren() do
	        if not v:IsA("Accessory") then continue end
	
	        local Record = Applied[v]
	        if Record then
	            if Record.Model == GetModel(v.Name) then continue end
	
	            local Handle: Instance? = v:FindFirstChild("Handle")
	            local Template: Instance? = ReplicatedStorage.Items:FindFirstChild(v.Name)
	            for _, Part: BasePart in Record.Parts do
	                Part:Destroy()
	            end
	
	            for _, Child: Instance in Handle and Handle:GetChildren() or {} do
	                local Transparency: number? = Child:GetAttribute("SkinHidden")
	                if Transparency then
	                    Child.Transparency = Transparency
	                    Child:SetAttribute("SkinHidden", nil)
	                end
	            end
	            Applied[v] = nil
	
	            if Handle then
	                if Template and Handle:IsA("MeshPart") and Template.Handle:IsA("MeshPart") then
	                    Handle:ApplyMesh(Template.Handle)
	                end
	                Handle.Size = Record.Size
	
	                local Grip: Instance? = Handle:FindFirstChild("RightGripAttachment")
	                if Grip and Record.Grip then
	                    Grip.CFrame = Record.Grip
	                end
	            end
	        end
	
	        ApplyModel(v)
	    end
	end
	
	local function QueueSkins()
	    if Queued then return end
	
	    Queued = true
	    task.defer(function()
	        Queued = false
	        ApplySkins()
	    end)
	end
	
	SkinChanger = vape.Categories.Render:CreateModule({
	    Name = "SkinChanger",
	    Function = function(Callback: boolean)
	        if Callback then
	            SkinChanger:Clean(VapeEvents.InventoryChanged.Event:Connect(QueueSkins))
	            SkinChanger:Clean(VapeEvents.InventoryAmountChanged.Event:Connect(QueueSkins))
	            SkinChanger:Clean(VapeEvents.EntityDamageEvent.Event:Connect(function(DamageTable)
	                if DamageTable.fromEntity ~= LocalPlayer.Character or DamageTable.damageType ~= 0 then return end
	
	                local Item = store.hand and store.hand.toolType == "sword" and store.hand or store.tools.sword
	                local Tool = Item and Item.tool
	                local Skin = Tool and Originals[Tool] and Tool:GetAttribute("ItemSkin")
	                local Meta = Skin and getItemSkinMeta(Skin)
	                local Hits = Meta and Meta.sword and Meta.sword.hitSounds
	                if Hits and #Hits > 0 and AudioManager then
	                    local Root = DamageTable.entityInstance and DamageTable.entityInstance.PrimaryPart
	                    AudioManager:playAudio(Hits[math.random(1, #Hits)], {position = Root and Root.Position})
	                end
	            end))
	            SkinChanger:Clean(LocalPlayer.CharacterAdded:Connect(function(Character: Model)
	                LastHand = nil
	                if Watching then
	                    Watching:Disconnect()
	                end
	                Watching = Character.ChildAdded:Connect(function(Child: Instance)
	                    if Child:IsA("Accessory") and Child:WaitForChild("Handle", 3) and SkinChanger.Enabled then
	                        ApplyModel(Child)
	                    end
	                end)
	
	                task.spawn(function()
	                    for _ = 1, 10 do
	                        task.wait(0.4)
	                        if not SkinChanger.Enabled then return end
	                        ApplySkins()
	                    end
	                end)
	            end))
	
	            if LocalPlayer.Character then
	                if Watching then
	                    Watching:Disconnect()
	                end
	                Watching = LocalPlayer.Character.ChildAdded:Connect(function(Child: Instance)
	                    if Child:IsA("Accessory") and Child:WaitForChild("Handle", 3) and SkinChanger.Enabled then
	                        ApplyModel(Child)
	                    end
	                end)
	            end
	        elseif Watching then
	            Watching:Disconnect()
	            Watching = nil
	        end
	        ApplySounds()
	        ApplySkins()
	    end,
	    Tooltip = "Reskins the items and blocks you hold with their sounds, only you can see it. Killaura, ProjectileAura, AutoShoot and LongJump play the skin's launch sounds too"
	})
	
	for _, Family: string in Order do
	    local List, Seen = {}, {}
	    for _, ItemType: string in Groups[Family] do
	        for SkinName: string in Skins[ItemType] do
	            if not Seen[SkinName] then
	                Seen[SkinName] = true
	                table.insert(List, SkinName)
	            end
	        end
	    end
	
	    local Melee: boolean = false
	    for _, ItemType: string in Groups[Family] do
	        local Meta = bedwars.ItemMeta[ItemType]
	        if Meta and Meta.sword then
	            Melee = true
	            break
	        end
	    end
	
	    if Melee then
	        for SkinName: string in Extras do
	            table.insert(List, SkinName)
	        end
	    end
	
	    table.sort(List)
	    table.insert(List, 1, "None")
	    Options[Family] = SkinChanger:CreateDropdown({
	        Name = Names[Family],
	        List = List,
	        Function = function()
	            if SkinChanger.Enabled then
	                ApplySounds()
	                ApplySkins()
	            end
	        end
	    })
	end
end)

run(function()
	local KitSkins
	local Players = playersService
	local RunService = runService
	local LocalPlayer = Players.LocalPlayer
	local RS = replicatedStorage

	local CURRENT_ITEM_SKIN = "Victorious Lyla"
	local CURRENT_SKIN_TYPE = "Nightmare"

	local ok1, ItemType = pcall(function()
		return require(RS.TS.item["item-type"]).ItemType
	end)
	if not ok1 then ItemType = {} end

	local ok2, ItemSkinType = pcall(function()
		return require(RS.TS.games.bedwars["item-skin"]["item-skin-types"]).ItemSkinType
	end)
	if not ok2 then ItemSkinType = {} end

	local KitSkinCtrl
	pcall(function()
		local KC = require(RS.rbxts_include.node_modules["@easy-games"].knit.src).KnitClient
		KitSkinCtrl = bedwars.KitSkinController
	end)

	local BOW_ROT = CFrame.Angles(0, math.rad(-90), 0)
	local CROSSBOW_ROT = CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(-360), 0)
	local LUNAR_CROSSBOW_ROT = CFrame.new(0, 0, 0) * CFrame.Angles(0, -190, math.rad(-180))
	local VICTORIOUS_ARCHER_BOW_ROT = CFrame.new(0, 0, 0) * CFrame.Angles(0, -52, math.rad(90))
	local VICTORIOUS_ARCHER_CROSSBOW_ROT = CFrame.new(0, 0, 0) * CFrame.Angles(0, -190, math.rad(-180))
	local VICTORIOUS_ARCHER_HEADHUNTER_ROT = CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(180), 0)
	local HEADHUNTER_ROT = CFrame.new(0.4, 0, 0) * CFrame.Angles(0, math.rad(360), 0)
	local AXE_ROT = CFrame.new(0, 0, -0.4) * CFrame.Angles(0, math.rad(90), 0)
	local PICKAXE_ROT = CFrame.new(0, 0, -0.1) * CFrame.Angles(0, math.rad(110), 0)
	local LASSO_ROT = CFrame.Angles(0, math.rad(90), 0)
	local STAFF_ROT = CFrame.Angles(0, math.rad(90), 0)
	local SWORD_ROT = CFrame.new(0, -1.7, 0) * CFrame.Angles(0, math.rad(-180), 0)
	local HEARTBEAM_SWORD_ROT = CFrame.new(0, -1.2, 0) * CFrame.Angles(0, math.rad(0), 0)
	local LIFE_BOW_ROT = CFrame.Angles(0, math.rad(-20), 0)
	local DAO_ROT = CFrame.new(0, -1.7, 0) * CFrame.Angles(0, math.rad(-180), 0)
	local VIC_ROT = CFrame.new(0, -1.9, 0) * CFrame.Angles(0, math.rad(360), 0)
	local HEXED_DAO_ROT = CFrame.new(0, 0, 0) * CFrame.Angles(0, 160, math.rad(-180))
	local SNOW_DAO_ROT = CFrame.new(-0.2, -0.9, 0) * CFrame.Angles(0, math.rad(-180), 0)
	local HARPOON_ROT = CFrame.new(0, -1.4, -0.15) * CFrame.Angles(0, math.rad(180), 0)
	local TRIDENT_ROT = CFrame.new(0, 0.5, 0.05) * CFrame.Angles(0, math.rad(180), 0)
	local LYLA_BOW_ROT = CFrame.new(0, 0, 0) * CFrame.Angles(30, -30, 183.56)
	local LYLA_CROSSBOW_ROT = CFrame.Angles(math.rad(0), math.rad(180), math.rad(0))
	local LYLA_HEADHUNTER_ROT = CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(0), 0)

	local CANNON_HAND_SCALE = 0.34
	local CANNON_PLACED_OFFSET = CFrame.new(0, -1.0, 0)
	local CANNON_TOOL_NAME = "cannon"

	local CANNON_SKIN_NAMES = {
		["Victorious Cannon"] = {
			Gold = "cannon_gold_victorious",
			Platinum = "cannon_platinum_victorious",
			Diamond = "cannon_diamond_victorious",
			Emerald = "cannon_emerald_victorious",
			Nightmare = "cannon_nightmare_victorious",
		},
		["Ghost Cannon"] = { Default = "cannon_ghost" },
		["Deep Sea Cannon"] = { Default = "cannon_deepsea" },
	}

	local CANNON_SOUND_NAMES = {
		Gold = "CANNON_FIRE_VICTORIOUS_NIGHTMARE",
		Platinum = "CANNON_FIRE_VICTORIOUS_NIGHTMARE",
		Diamond = "CANNON_FIRE_VICTORIOUS_DIAMOND",
		Emerald = "CANNON_FIRE_VICTORIOUS_EMERALD",
		Nightmare = "CANNON_FIRE_VICTORIOUS_NIGHTMARE",
	}

	local SKIN_OFFSETS = {
		["nightmare_victorious_flower_bow"] = LYLA_BOW_ROT,
		["emerald_victorious_flower_bow"] = LYLA_BOW_ROT,
		["diamond_victorious_flower_bow"] = LYLA_BOW_ROT,
		["platinum_victorious_flower_bow"] = LYLA_BOW_ROT,
		["gold_victorious_flower_bow"] = LYLA_BOW_ROT,
		["nightmare_victorious_flower_crossbow"] = LYLA_CROSSBOW_ROT,
		["emerald_victorious_flower_crossbow"] = LYLA_CROSSBOW_ROT,
		["diamond_victorious_flower_crossbow"] = LYLA_CROSSBOW_ROT,
		["platinum_victorious_flower_crossbow"] = LYLA_CROSSBOW_ROT,
		["gold_victorious_flower_crossbow"] = LYLA_CROSSBOW_ROT,
		["nightmare_victorious_flower_headhunter"] = LYLA_HEADHUNTER_ROT,
		["emerald_victorious_flower_headhunter"] = LYLA_HEADHUNTER_ROT,
		["diamond_victorious_flower_headhunter"] = LYLA_HEADHUNTER_ROT,
		["platinum_victorious_flower_headhunter"] = LYLA_HEADHUNTER_ROT,
		["gold_victorious_flower_headhunter"] = LYLA_HEADHUNTER_ROT,
		["tactical_headhunter_victorious_nightmare"] = VICTORIOUS_ARCHER_HEADHUNTER_ROT,
		["tactical_headhunter_victorious_emerald"] = VICTORIOUS_ARCHER_HEADHUNTER_ROT,
		["tactical_headhunter_victorious_diamond"] = VICTORIOUS_ARCHER_HEADHUNTER_ROT,
		["tactical_headhunter_victorious_platinum"] = VICTORIOUS_ARCHER_HEADHUNTER_ROT,
		["tactical_headhunter_victorious_gold"] = VICTORIOUS_ARCHER_HEADHUNTER_ROT,
		["flower_bow_frost_queen"] = BOW_ROT,
		["tactical_crossbow_lunar_dragon"] = LUNAR_CROSSBOW_ROT,
		["life_bow_mummy"] = LIFE_BOW_ROT,
		["flower_headhunter_frost_queen"] = HEADHUNTER_ROT,
		["wood_sword_darkvalentine"] = SWORD_ROT,
		["stone_sword_darkvalentine"] = SWORD_ROT,
		["iron_sword_darkvalentine"] = SWORD_ROT,
		["diamond_sword_darkvalentine"] = SWORD_ROT,
		["emerald_sword_darkvalentine"] = SWORD_ROT,
		["wood_sword_heartbeam"] = HEARTBEAM_SWORD_ROT,
		["stone_sword_heartbeam"] = HEARTBEAM_SWORD_ROT,
		["iron_sword_heartbeam"] = HEARTBEAM_SWORD_ROT,
		["diamond_sword_heartbeam"] = HEARTBEAM_SWORD_ROT,
		["emerald_sword_heartbeam"] = HEARTBEAM_SWORD_ROT,
		["wood_bow_victorious_nightmare"] = VICTORIOUS_ARCHER_BOW_ROT,
		["wood_bow_victorious_emerald"] = VICTORIOUS_ARCHER_BOW_ROT,
		["wood_bow_victorious_diamond"] = VICTORIOUS_ARCHER_BOW_ROT,
		["wood_bow_victorious_platinum"] = VICTORIOUS_ARCHER_BOW_ROT,
		["wood_bow_victorious_gold"] = VICTORIOUS_ARCHER_BOW_ROT,
		["tactical_crossbow_victorious_nightmare"] = VICTORIOUS_ARCHER_CROSSBOW_ROT,
		["tactical_crossbow_victorious_emerald"] = VICTORIOUS_ARCHER_CROSSBOW_ROT,
		["tactical_crossbow_victorious_diamond"] = VICTORIOUS_ARCHER_CROSSBOW_ROT,
		["tactical_crossbow_victorious_platinum"] = VICTORIOUS_ARCHER_CROSSBOW_ROT,
		["tactical_crossbow_victorious_gold"] = VICTORIOUS_ARCHER_CROSSBOW_ROT,
		["life_crossbow_mummy"] = CROSSBOW_ROT,
		["life_headhunter_mummy"] = HEADHUNTER_ROT,
		["victorious_gold_triton"] = TRIDENT_ROT,
		["victorious_platinum_triton"] = TRIDENT_ROT,
		["victorious_diamond_triton"] = TRIDENT_ROT,
		["victorious_emerald_triton"] = TRIDENT_ROT,
		["victorious_nightmare_triton"] = TRIDENT_ROT,
		["demon_triton"] = HARPOON_ROT,
		["lasso_mummy"] = LASSO_ROT,
		["lasso_wrangler_reindeer_lassy"] = LASSO_ROT,
		["lasso_lifeguard"] = LASSO_ROT,
		["wood_axe_darkvalentine"] = AXE_ROT,
		["stone_axe_darkvalentine"] = AXE_ROT,
		["iron_axe_darkvalentine"] = AXE_ROT,
		["diamond_axe_darkvalentine"] = AXE_ROT,
		["wood_axe_valentine"] = AXE_ROT,
		["stone_axe_valentine"] = AXE_ROT,
		["iron_axe_valentine"] = AXE_ROT,
		["diamond_axe_valentine"] = AXE_ROT,
		["wood_pickaxe_darkvalentine"] = PICKAXE_ROT,
		["stone_pickaxe_darkvalentine"] = PICKAXE_ROT,
		["iron_pickaxe_darkvalentine"] = PICKAXE_ROT,
		["diamond_pickaxe_darkvalentine"] = PICKAXE_ROT,
		["wood_pickaxe_valentine"] = PICKAXE_ROT,
		["stone_pickaxe_valentine"] = PICKAXE_ROT,
		["iron_pickaxe_valentine"] = PICKAXE_ROT,
		["diamond_pickaxe_valentine"] = PICKAXE_ROT,
		["gold_victorious_wizard_staff"] = STAFF_ROT,
		["gold_victorious_wizard_staff_2"] = STAFF_ROT,
		["gold_victorious_wizard_staff_3"] = STAFF_ROT,
		["platinum_victorious_wizard_staff"] = STAFF_ROT,
		["platinum_victorious_wizard_staff_2"] = STAFF_ROT,
		["platinum_victorious_wizard_staff_3"] = STAFF_ROT,
		["diamond_victorious_wizard_staff"] = STAFF_ROT,
		["diamond_victorious_wizard_staff_2"] = STAFF_ROT,
		["diamond_victorious_wizard_staff_3"] = STAFF_ROT,
		["emerald_victorious_wizard_staff"] = STAFF_ROT,
		["emerald_victorious_wizard_staff_2"] = STAFF_ROT,
		["emerald_victorious_wizard_staff_3"] = STAFF_ROT,
		["nightmare_victorious_wizard_staff"] = STAFF_ROT,
		["nightmare_victorious_wizard_staff_2"] = STAFF_ROT,
		["nightmare_victorious_wizard_staff_3"] = STAFF_ROT,
		["wood_dao_victorious"] = VIC_ROT,
		["stone_dao_victorious"] = VIC_ROT,
		["iron_dao_victorious"] = VIC_ROT,
		["diamond_dao_victorious"] = VIC_ROT,
		["emerald_dao_victorious"] = VIC_ROT,
		["wood_dao_cursed"] = HEXED_DAO_ROT,
		["stone_dao_cursed"] = HEXED_DAO_ROT,
		["iron_dao_cursed"] = HEXED_DAO_ROT,
		["diamond_dao_cursed"] = HEXED_DAO_ROT,
		["emerald_dao_cursed"] = HEXED_DAO_ROT,
		["wood_dao_tiger"] = DAO_ROT,
		["stone_dao_tiger"] = DAO_ROT,
		["iron_dao_tiger"] = DAO_ROT,
		["diamond_dao_tiger"] = DAO_ROT,
		["emerald_dao_tiger"] = DAO_ROT,
		["wood_dao_snow_rabbit"] = SNOW_DAO_ROT,
		["stone_dao_snow_rabbit"] = SNOW_DAO_ROT,
		["iron_dao_snow_rabbit"] = SNOW_DAO_ROT,
		["diamond_dao_snow_rabbit"] = SNOW_DAO_ROT,
		["emerald_dao_snow_rabbit"] = SNOW_DAO_ROT,
	}

	local KIT_SKIN_MAP = {
		["Victorious Lyla"] = { Gold = "gold_victorious_lyla", Platinum = "platinum_victorious_lyla", Diamond = "diamond_victorious_lyla", Emerald = "emerald_victorious_lyla", Nightmare = "nightmare_victorious_lyla" },
		["Frost Queen Lyla"] = { Default = "flower_bee_frost_queen" },
		["Victorious Archer"] = { Gold = "archer_victorious_gold", Platinum = "archer_victorious_platinum", Diamond = "archer_victorious_diamond", Emerald = "archer_victorious_emerald", Nightmare = "archer_victorious_nightmare" },
		["Lunar Dragon Archer"] = { Default = "archer_lunar_dragon" },
		["Victorious Yuzi"] = { Default = "yuzi_victorious" },
		["Hexed Yuzi"] = { Default = "dasher_cursed" },
		["Tiger Yuzi"] = { Default = "dasher_tiger" },
		["Snow Rabbit Yuzi"] = { Default = "dasher_snow_rabbit" },
		["Victorious Zeno"] = { Gold = "gold_victorious_wizard", Platinum = "platinum_victorious_wizard", Diamond = "diamond_victorious_wizard", Emerald = "emerald_victorious_wizard", Nightmare = "nightmare_victorious_wizard" },
		["Victorious Triton"] = { Gold = "victorious_gold_triton", Platinum = "victorious_platinum_triton", Diamond = "victorious_diamond_triton", Emerald = "victorious_emerald_triton", Nightmare = "victorious_nightmare_triton" },
		["Demon Triton"] = { Default = "demon_triton" },
		["Mummy Life Bow"] = { Default = "mummy_nazar" },
		["Mummy Lasso"] = { Default = "cowgirl_mummy" },
		["Victorious Cannon"] = { Gold = "gold_victorious_davey", Platinum = "platinum_victorious_davey", Diamond = "diamond_victorious_davey", Emerald = "emerald_victorious_davey", Nightmare = "nightmare_victorious_davey" },
		["Ghost Cannon"] = { Default = "davey_ghost" },
		["Deep Sea Cannon"] = { Default = "davey_deepsea" },
	}

	local STORE_SKIN_MAP = {
		["Balloon Swords"] = function() return { { ItemType.WOOD_SWORD, ItemSkinType.BALLOON_WOOD_SWORD }, { ItemType.STONE_SWORD, ItemSkinType.BALLOON_STONE_SWORD }, { ItemType.IRON_SWORD, ItemSkinType.BALLOON_IRON_SWORD }, { ItemType.DIAMOND_SWORD, ItemSkinType.BALLOON_DIAMOND_SWORD }, { ItemType.EMERALD_SWORD, ItemSkinType.BALLOON_EMERALD_SWORD } } end,
		["Banana Swords"] = function() return { { ItemType.WOOD_SWORD, ItemSkinType.BANANA_WOOD_SWORD }, { ItemType.STONE_SWORD, ItemSkinType.BANANA_STONE_SWORD }, { ItemType.IRON_SWORD, ItemSkinType.BANANA_IRON_SWORD }, { ItemType.DIAMOND_SWORD, ItemSkinType.BANANA_DIAMOND_SWORD }, { ItemType.EMERALD_SWORD, ItemSkinType.BANANA_EMERALD_SWORD } } end,
		["Valentine Pack"] = function() return { 
			{ ItemType.WOOD_SWORD, ItemSkinType.VALENTINE_WOOD_SWORD }, { ItemType.STONE_SWORD, ItemSkinType.VALENTINE_STONE_SWORD }, { ItemType.IRON_SWORD, ItemSkinType.VALENTINE_IRON_SWORD }, { ItemType.DIAMOND_SWORD, ItemSkinType.VALENTINE_DIAMOND_SWORD }, { ItemType.EMERALD_SWORD, ItemSkinType.VALENTINE_EMERALD_SWORD },
			{ ItemType.WOOD_PICKAXE, ItemSkinType.VALENTINE_WOOD_PICKAXE }, { ItemType.STONE_PICKAXE, ItemSkinType.VALENTINE_STONE_PICKAXE }, { ItemType.IRON_PICKAXE, ItemSkinType.VALENTINE_IRON_PICKAXE }, { ItemType.DIAMOND_PICKAXE, ItemSkinType.VALENTINE_DIAMOND_PICKAXE },
			{ ItemType.WOOD_AXE, ItemSkinType.VALENTINE_WOOD_AXE }, { ItemType.STONE_AXE, ItemSkinType.VALENTINE_STONE_AXE }, { ItemType.IRON_AXE, ItemSkinType.VALENTINE_IRON_AXE }, { ItemType.DIAMOND_AXE, ItemSkinType.VALENTINE_DIAMOND_AXE }
		} end,
		["Darkheart Pack"] = function() return { 
			{ ItemType.WOOD_SWORD, ItemSkinType.DARKVALENTINE_WOOD_SWORD }, { ItemType.STONE_SWORD, ItemSkinType.DARKVALENTINE_STONE_SWORD }, { ItemType.IRON_SWORD, ItemSkinType.DARKVALENTINE_IRON_SWORD }, { ItemType.DIAMOND_SWORD, ItemSkinType.DARKVALENTINE_DIAMOND_SWORD }, { ItemType.EMERALD_SWORD, ItemSkinType.DARKVALENTINE_EMERALD_SWORD },
			{ ItemType.WOOD_PICKAXE, ItemSkinType.DARKVALENTINE_WOOD_PICKAXE }, { ItemType.STONE_PICKAXE, ItemSkinType.DARKVALENTINE_STONE_PICKAXE }, { ItemType.IRON_PICKAXE, ItemSkinType.DARKVALENTINE_IRON_PICKAXE }, { ItemType.DIAMOND_PICKAXE, ItemSkinType.DARKVALENTINE_DIAMOND_PICKAXE },
			{ ItemType.WOOD_AXE, ItemSkinType.DARKVALENTINE_WOOD_AXE }, { ItemType.STONE_AXE, ItemSkinType.DARKVALENTINE_STONE_AXE }, { ItemType.IRON_AXE, ItemSkinType.DARKVALENTINE_IRON_AXE }, { ItemType.DIAMOND_AXE, ItemSkinType.DARKVALENTINE_DIAMOND_AXE }
		} end,
		["Heartbeam Swords"] = function() return { { ItemType.WOOD_SWORD, ItemSkinType.HEARTBEAM_WOOD_SWORD }, { ItemType.STONE_SWORD, ItemSkinType.HEARTBEAM_STONE_SWORD }, { ItemType.IRON_SWORD, ItemSkinType.HEARTBEAM_IRON_SWORD }, { ItemType.DIAMOND_SWORD, ItemSkinType.HEARTBEAM_DIAMOND_SWORD }, { ItemType.EMERALD_SWORD, ItemSkinType.HEARTBEAM_EMERALD_SWORD } } end,
		["Mummy Life Bow"] = function() return { { ItemType.LIFE_BOW, ItemSkinType.LIFE_BOW_MUMMY }, { ItemType.LIFE_CROSSBOW, ItemSkinType.LIFE_CROSSBOW_MUMMY }, { ItemType.LIFE_HEADHUNTER, ItemSkinType.LIFE_HEADHUNTER_MUMMY } } end,
		["Mummy Lasso"] = function() return { { ItemType.LASSO, ItemSkinType.LASSO_MUMMY } } end,
	}

	local function yuziDaoMap(suffix)
		return {
			wood_dao = "wood_dao_" .. suffix,
			stone_dao = "stone_dao_" .. suffix,
			iron_dao = "iron_dao_" .. suffix,
			diamond_dao = "diamond_dao_" .. suffix,
			emerald_dao = "emerald_dao_" .. suffix,
		}
	end

	local SKIN_DATA = {
		["Victorious Lyla"] = function(t)
			local lt = t:lower()
			return {
				flower_bow = lt .. "_victorious_flower_bow",
				flower_crossbow = lt .. "_victorious_flower_crossbow",
				flower_headhunter = lt .. "_victorious_flower_headhunter",
			}
		end,
		["Frost Queen Lyla"] = function()
			return {
				flower_bow = "flower_bow_frost_queen",
				flower_crossbow = "flower_crossbow_frost_queen",
				flower_headhunter = "flower_headhunter_frost_queen",
			}
		end,
		["Victorious Archer"] = function(t)
			local lt = t:lower()
			return {
				wood_bow = "wood_bow_victorious_" .. lt,
				tactical_crossbow = "tactical_crossbow_victorious_" .. lt,
				tactical_headhunter = "tactical_headhunter_victorious_" .. lt,
			}
		end,
		["Lunar Dragon Archer"] = function()
			return {
				wood_bow = "wood_bow_lunar_dragon",
				tactical_crossbow = "tactical_crossbow_lunar_dragon",
				tactical_headhunter = "tactical_headhunter_lunar_dragon",
			}
		end,
		["Victorious Triton"] = function(t)
			return { harpoon = "victorious_" .. t:lower() .. "_triton" }
		end,
		["Demon Triton"] = function() return { harpoon = "demon_triton" } end,
		["Victorious Yuzi"] = function() return yuziDaoMap("victorious") end,
		["Hexed Yuzi"] = function() return yuziDaoMap("cursed") end,
		["Tiger Yuzi"] = function() return yuziDaoMap("tiger") end,
		["Snow Rabbit Yuzi"] = function() return yuziDaoMap("snow_rabbit") end,
		["Victorious Zeno"] = function(t)
			local lt = t:lower()
			return {
				wizard_staff = lt .. "_victorious_wizard_staff",
				wizard_staff_2 = lt .. "_victorious_wizard_staff_2",
				wizard_staff_3 = lt .. "_victorious_wizard_staff_3",
			}
		end,
		["Balloon Swords"] = function() return { wood_sword = "balloon_wood_sword", stone_sword = "balloon_stone_sword", iron_sword = "balloon_iron_sword", diamond_sword = "balloon_diamond_sword", emerald_sword = "balloon_emerald_sword" } end,
		["Banana Swords"] = function() return { wood_sword = "banana_wood_sword", stone_sword = "banana_stone_sword", iron_sword = "banana_iron_sword", diamond_sword = "banana_diamond_sword", emerald_sword = "banana_emerald_sword" } end,
		["Valentine Pack"] = function() return { 
			wood_sword = "wood_sword_valentine", stone_sword = "stone_sword_valentine", iron_sword = "iron_sword_valentine", diamond_sword = "diamond_sword_valentine", emerald_sword = "emerald_sword_valentine",
			wood_pickaxe = "wood_pickaxe_valentine", stone_pickaxe = "stone_pickaxe_valentine", iron_pickaxe = "iron_pickaxe_valentine", diamond_pickaxe = "diamond_pickaxe_valentine",
			wood_axe = "wood_axe_valentine", stone_axe = "stone_axe_valentine", iron_axe = "iron_axe_valentine", diamond_axe = "diamond_axe_valentine"
		} end,
		["Darkheart Pack"] = function() return { 
			wood_sword = "wood_sword_darkvalentine", stone_sword = "stone_sword_darkvalentine", iron_sword = "iron_sword_darkvalentine", diamond_sword = "diamond_sword_darkvalentine", emerald_sword = "emerald_sword_darkvalentine",
			wood_pickaxe = "wood_pickaxe_darkvalentine", stone_pickaxe = "stone_pickaxe_darkvalentine", iron_pickaxe = "iron_pickaxe_darkvalentine", diamond_pickaxe = "diamond_pickaxe_darkvalentine",
			wood_axe = "wood_axe_darkvalentine", stone_axe = "stone_axe_darkvalentine", iron_axe = "iron_axe_darkvalentine", diamond_axe = "diamond_axe_darkvalentine"
		} end,
		["Heartbeam Swords"] = function() return { wood_sword = "wood_sword_heartbeam", stone_sword = "stone_sword_heartbeam", iron_sword = "iron_sword_heartbeam", diamond_sword = "diamond_sword_heartbeam", emerald_sword = "emerald_sword_heartbeam" } end,
		["Mummy Lasso"] = function() return { lasso = "lasso_mummy" } end,
		["Mummy Life Bow"] = function() return { life_bow = "life_bow_mummy", life_crossbow = "life_crossbow_mummy", life_headhunter = "life_headhunter_mummy" } end,
	}

	local TIERED_SKINS = {
		["Victorious Lyla"] = true,
		["Victorious Archer"] = true,
		["Victorious Zeno"] = true,
		["Victorious Triton"] = true,
		["Victorious Cannon"] = true,
	}

	local function normalizeName(s)
		return s:lower():gsub("[_%s%-]", "")
	end

	local function isCannonSkin()
		return CANNON_SKIN_NAMES[CURRENT_ITEM_SKIN] ~= nil
	end

	local function getCurrentCannonSkinName()
		local tbl = CANNON_SKIN_NAMES[CURRENT_ITEM_SKIN]
		if not tbl then return nil end
		return tbl[CURRENT_SKIN_TYPE] or tbl.Default
	end

	local function getCannonSkinSource(skinName)
		local assets = RS:FindFirstChild("Assets")
		if not assets then return nil end
		local blocks = assets:FindFirstChild("Blocks")
		if not blocks then return nil end
		return blocks:FindFirstChild(skinName)
	end

	local function keepOriginalInvisible(tool)
		local conn
		conn = RunService.RenderStepped:Connect(function()
			if not tool or not tool.Parent then
				conn:Disconnect()
				return
			end
			for _, d in ipairs(tool:GetDescendants()) do
				if d:IsA("BasePart") and not d:IsDescendantOf(tool:FindFirstChild("LOCAL_ITEM_RESKIN") or game) then
					d.LocalTransparencyModifier = 1
					d.Transparency = 1
				elseif (d:IsA("Decal") or d:IsA("Texture")) and not d:IsDescendantOf(tool:FindFirstChild("LOCAL_ITEM_RESKIN") or game) then
					d.Transparency = 1
				end
			end
		end)
		table.insert(connections, conn)
	end

	local function getCurrentMappings()
		local fn = SKIN_DATA[CURRENT_ITEM_SKIN]
		if not fn then return {} end
		return fn(CURRENT_SKIN_TYPE) or {}
	end

	local function getKitSkinValue()
		local m = KIT_SKIN_MAP[CURRENT_ITEM_SKIN]
		if not m then return nil end
		return m[CURRENT_SKIN_TYPE] or m.Default
	end

	local function getStoreSkins()
		local fn = STORE_SKIN_MAP[CURRENT_ITEM_SKIN]
		if not fn then return {} end
		return fn() or {}
	end

	local tagged = setmetatable({}, { __mode = "k" })
	local connections = {}
	local oldGetKitSkin = nil
	local savedStoreSkins = {}

	local cannonTagged = setmetatable({}, { __mode = "k" })
	local cannonConnections = {}
	local cannonRenderConns = {}
	local oldFireCannon, oldLaunchSelf
	local soundsHooked = false

	local function firstBasePart(root)
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("BasePart") then return d end
		end
	end

	local function makeInvisible(root)
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = 1
				d.Transparency = 1
			elseif d:IsA("Decal") or d:IsA("Texture") then
				d.Transparency = 1
			end
		end
	end

	local function restoreVisibility(root)
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = 0
				d.Transparency = 0
			elseif d:IsA("Decal") or d:IsA("Texture") then
				d.Transparency = 0
			end
		end
	end

	local function setNoCollide(model)
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") then
				d.CanCollide = false
				d.CanTouch = false
				d.CanQuery = false
				d.Massless = true
				d.Anchored = false
			end
		end
	end

	local function weldAllTo(anchor, container)
		for _, d in ipairs(container:GetDescendants()) do
			if d:IsA("BasePart") and d ~= anchor then
				local wc = Instance.new("WeldConstraint")
				wc.Part0 = anchor
				wc.Part1 = d
				wc.Parent = anchor
			end
		end
	end

	local function attachReskin(tool, skinName)
		if not tool or tagged[tool] then return end
		tagged[tool] = true

		local origHandle = tool:FindFirstChild("Handle")
		if not (origHandle and origHandle:IsA("BasePart")) then
			origHandle = firstBasePart(tool)
		end
		if not origHandle then tagged[tool] = nil; return end

		local itemsFolder = RS:FindFirstChild("Items")
		if not itemsFolder then tagged[tool] = nil; return end
		local source = itemsFolder:FindFirstChild(skinName)
		if not source then tagged[tool] = nil; return end

		makeInvisible(tool)

		local clone = source:Clone()
		clone.Name = "LOCAL_ITEM_RESKIN"
		for _, d in ipairs(clone:GetDescendants()) do
			if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("ModuleScript") then
				pcall(d.Destroy, d)
			end
		end

		setNoCollide(clone)
		clone.Parent = tool

		local cloneAnchor = clone:FindFirstChild("Handle")
		if not (cloneAnchor and cloneAnchor:IsA("BasePart")) then
			if clone:IsA("Model") then
				if not clone.PrimaryPart then
					local p = firstBasePart(clone)
					if p then pcall(function() clone.PrimaryPart = p end) end
				end
				cloneAnchor = clone.PrimaryPart
			end
			cloneAnchor = cloneAnchor or firstBasePart(clone)
		end

		if not cloneAnchor then
			clone:Destroy(); restoreVisibility(tool); tagged[tool] = nil; return
		end

		pcall(function() cloneAnchor.CFrame = origHandle.CFrame end)
		weldAllTo(cloneAnchor, clone)

		local w = Instance.new("Weld")
		w.Part0 = origHandle
		w.Part1 = cloneAnchor
		w.C0 = SKIN_OFFSETS[skinName] or CFrame.identity
		w.C1 = CFrame.identity
		w.Parent = cloneAnchor
	end

	local function weldAllToPrimary(model)
		local primary = model.PrimaryPart
		if not primary then return end
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") and d ~= primary then
				local wc = Instance.new("WeldConstraint")
				wc.Part0 = primary
				wc.Part1 = d
				wc.Parent = primary
			end
		end
	end

	local function attachCannonReskin(targetRoot, posOffset, heldScale)
		if not targetRoot or cannonTagged[targetRoot] then return end
		cannonTagged[targetRoot] = true

		local targetPart = targetRoot:FindFirstChild("Handle")
		if not (targetPart and targetPart:IsA("BasePart")) then
			targetPart = firstBasePart(targetRoot)
		end
		if not targetPart then cannonTagged[targetRoot] = nil; return end

		local skinName = getCurrentCannonSkinName()
		if not skinName then cannonTagged[targetRoot] = nil; return end
		local source = getCannonSkinSource(skinName)
		if not source then cannonTagged[targetRoot] = nil; return end

		makeInvisible(targetRoot)

		local clone = source:Clone()
		clone.Name = "LOCAL_CANNON_RESKIN"
		for _, d in ipairs(clone:GetDescendants()) do
			if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("ModuleScript") then
				pcall(d.Destroy, d)
			end
		end

		if not clone:IsA("Model") then
			setNoCollide(clone)
			clone.Parent = targetRoot
			return
		end

		if not clone.PrimaryPart then
			local p = firstBasePart(clone)
			if p then pcall(function() clone.PrimaryPart = p end) end
		end
		if not clone.PrimaryPart then
			clone:Destroy(); cannonTagged[targetRoot] = nil; return
		end

		if heldScale and heldScale ~= 1 then
			pcall(function() clone:ScaleTo(heldScale) end)
		end

		setNoCollide(clone)
		clone.Parent = targetRoot

		local offset = posOffset or CFrame.identity
		pcall(function() clone:PivotTo(targetPart.CFrame * offset) end)

		weldAllToPrimary(clone)

		local wc = Instance.new("WeldConstraint")
		wc.Part0 = targetPart
		wc.Part1 = clone.PrimaryPart
		wc.Parent = clone.PrimaryPart
	end

	local function hookCannonThirdPerson(character)
		local function onChildAdded(child)
			if not (child:IsA("Tool") and child.Name == CANNON_TOOL_NAME) then return end
			task.wait()

			local handle = child:FindFirstChild("Handle") or firstBasePart(child)
			if not handle then return end

			local existing = child:FindFirstChild("LOCAL_CANNON_RESKIN")
			if existing then existing:Destroy(); cannonTagged[child] = nil end

			attachCannonReskin(child, CFrame.identity, CANNON_HAND_SCALE)

			local start = time()
			local conn
			conn = RunService.RenderStepped:Connect(function()
				if not child.Parent then conn:Disconnect(); return end
				makeInvisible(child)
				if time() - start > 3 then conn:Disconnect() end
			end)
			table.insert(cannonRenderConns, conn)
		end

		for _, c in ipairs(character:GetChildren()) do onChildAdded(c) end
		local conn = character.ChildAdded:Connect(onChildAdded)
		table.insert(cannonConnections, conn)
	end

	local function hookCannonViewmodel()
		local cam = workspace.CurrentCamera
		if not cam then return end
		local function hookVM(vm)
			for _, child in ipairs(vm:GetChildren()) do
				if child.Name == CANNON_TOOL_NAME then
					attachCannonReskin(child, CFrame.identity, CANNON_HAND_SCALE)
				end
			end
			local conn = vm.ChildAdded:Connect(function(child)
				if child.Name == CANNON_TOOL_NAME then
					task.wait()
					attachCannonReskin(child, CFrame.identity, CANNON_HAND_SCALE)
				end
			end)
			table.insert(cannonConnections, conn)
		end
		local vm = cam:FindFirstChild("Viewmodel")
		if vm then hookVM(vm) end
		local conn = cam.ChildAdded:Connect(function(child)
			if child.Name == "Viewmodel" then task.wait(); hookVM(child) end
		end)
		table.insert(cannonConnections, conn)
	end

	local function hookCannonContainer(container)
		if not container then return end
		for _, child in ipairs(container:GetChildren()) do
			if child.Name == CANNON_TOOL_NAME then
				attachCannonReskin(child, CFrame.identity, CANNON_HAND_SCALE)
			end
		end
		local conn = container.ChildAdded:Connect(function(child)
			if child.Name == CANNON_TOOL_NAME then
				task.wait()
				attachCannonReskin(child, CFrame.identity, CANNON_HAND_SCALE)
			end
		end)
		table.insert(cannonConnections, conn)
	end

	local function hookCannonBlocksFolder(blocksFolder)
		for _, child in ipairs(blocksFolder:GetChildren()) do
			if child.Name == CANNON_TOOL_NAME then
				attachCannonReskin(child, CANNON_PLACED_OFFSET, 1)
			end
		end
		local conn = blocksFolder.ChildAdded:Connect(function(child)
			if child.Name == CANNON_TOOL_NAME then
				task.wait()
				attachCannonReskin(child, CANNON_PLACED_OFFSET, 1)
			end
		end)
		table.insert(cannonConnections, conn)
	end

	local function hookAllWorldCannons()
		local map = workspace:FindFirstChild("Map")
		if not map then return end
		local worlds = map:FindFirstChild("Worlds")
		if not worlds then return end
		for _, world in ipairs(worlds:GetChildren()) do
			local blocks = world:FindFirstChild("Blocks")
			if blocks then hookCannonBlocksFolder(blocks) end
		end
		local conn = worlds.ChildAdded:Connect(function(world)
			task.wait()
			local blocks = world:FindFirstChild("Blocks")
			if blocks then hookCannonBlocksFolder(blocks) end
		end)
		table.insert(cannonConnections, conn)
	end

	local function hookCannonSounds()
		if soundsHooked then return end
		if not (bedwars and bedwars.CannonHandController) then return end
		soundsHooked = true
		oldFireCannon = bedwars.CannonHandController.fireCannon
		oldLaunchSelf = bedwars.CannonHandController.launchSelf

		local function replaceSound()
			-- SoundPool is no longer always parented directly to Workspace.  Its
			-- absence must not prevent the original cannon action from running.
			local soundPool = workspace:FindFirstChild("SoundPool", true)
			if soundPool then
				for _, v in ipairs(soundPool:GetChildren()) do
					if v:IsA("Sound") and v.SoundId == "rbxassetid://7121064180" then v:Destroy() end
				end
			end
			local key = CANNON_SOUND_NAMES[CURRENT_SKIN_TYPE] or CANNON_SOUND_NAMES.Nightmare
			if bedwars.SoundManager and bedwars.SoundList and bedwars.SoundList[key] then
				bedwars.SoundManager:playSound(bedwars.SoundList[key])
			end
		end

		bedwars.CannonHandController.fireCannon = function(...)
			pcall(replaceSound)
			return oldFireCannon(...)
		end
		bedwars.CannonHandController.launchSelf = function(...)
			pcall(replaceSound)
			return oldLaunchSelf(...)
		end
	end

	local function unhookCannonSounds()
		if soundsHooked and bedwars and bedwars.CannonHandController then
			if oldFireCannon then bedwars.CannonHandController.fireCannon = oldFireCannon end
			if oldLaunchSelf then bedwars.CannonHandController.launchSelf = oldLaunchSelf end
		end
		oldFireCannon = nil; oldLaunchSelf = nil; soundsHooked = false
	end

	local function cleanupCannons()
		for _, c in pairs(cannonConnections) do pcall(function() c:Disconnect() end) end
		for _, c in pairs(cannonRenderConns) do pcall(function() c:Disconnect() end) end
		table.clear(cannonConnections)
		table.clear(cannonRenderConns)

		for root in pairs(cannonTagged) do
			if root and root.Parent then
				local r = root:FindFirstChild("LOCAL_CANNON_RESKIN")
				if r then r:Destroy() end
				restoreVisibility(root)
			end
		end
		table.clear(cannonTagged)

		local map = workspace:FindFirstChild("Map")
		if map then
			local worlds = map:FindFirstChild("Worlds")
			if worlds then
				for _, world in ipairs(worlds:GetChildren()) do
					local blocks = world:FindFirstChild("Blocks")
					if blocks then
						for _, child in ipairs(blocks:GetChildren()) do
							if child.Name == CANNON_TOOL_NAME then
								local r = child:FindFirstChild("LOCAL_CANNON_RESKIN")
								if r then r:Destroy() end
								restoreVisibility(child)
							end
						end
					end
				end
			end
		end

		unhookCannonSounds()
	end

	local function applyKitSkinHook()
		if not KitSkinCtrl then return end
		local val = getKitSkinValue()
		if not val then return end
		if not oldGetKitSkin then oldGetKitSkin = KitSkinCtrl.getKitSkin end
		KitSkinCtrl.getKitSkin = function(self, char)
			if char == LocalPlayer.Character then return val end
			return oldGetKitSkin(self, char)
		end
	end

	local function removeKitSkinHook()
		if KitSkinCtrl and oldGetKitSkin then
			KitSkinCtrl.getKitSkin = oldGetKitSkin
			oldGetKitSkin = nil
		end
	end

	local function applyStoreSkins()
		if not (bedwars and bedwars.Store) then return end
		local skins = getStoreSkins()
		savedStoreSkins = {}
		local state = bedwars.Store:getState()
		for _, pair in ipairs(skins) do
			if pair[1] and pair[2] then
				local prev = state.Locker and state.Locker.selectedItemSkins and state.Locker.selectedItemSkins[pair[1]]
				table.insert(savedStoreSkins, { pair[1], prev })
				pcall(function() bedwars.Store:dispatch({ type = "LockerSetItemSkin", itemType = pair[1], itemSkin = pair[2] }) end)
			end
		end
	end

	local function clearStoreSkins()
		if not (bedwars and bedwars.Store) then return end
		for _, saved in ipairs(savedStoreSkins) do
			pcall(function() bedwars.Store:dispatch({ type = "LockerSetItemSkin", itemType = saved[1], itemSkin = saved[2] }) end)
		end
		savedStoreSkins = {}
	end

	local function tryApply(child)
		if isCannonSkin() then return end
		local mappings = getCurrentMappings()

		local skinName = mappings[child.Name:lower()]

		if not skinName then
			local childNorm = normalizeName(child.Name)
			for k, v in pairs(mappings) do
				if normalizeName(k) == childNorm then skinName = v; break end
			end
		end

		if not skinName then return end
		task.wait()
		if child.Parent then attachReskin(child, skinName) end
	end

	local function hookViewmodel()
		local cam = workspace.CurrentCamera
		if not cam then return end
		local function hookVM(vm)
			for _, child in ipairs(vm:GetChildren()) do tryApply(child) end
			table.insert(connections, vm.ChildAdded:Connect(tryApply))
		end
		local vm = cam:FindFirstChild("Viewmodel")
		if vm then hookVM(vm) end
		table.insert(connections, cam.ChildAdded:Connect(function(child)
			if child.Name == "Viewmodel" then task.wait(); hookVM(child) end
		end))
	end

	local function hookContainer(container)
		if not container then return end
		for _, child in ipairs(container:GetChildren()) do tryApply(child) end
		table.insert(connections, container.ChildAdded:Connect(tryApply))
	end

	local function onCharacterAdded(character)
		task.wait(0.2)
		applyKitSkinHook()
		if isCannonSkin() then
			hookCannonContainer(LocalPlayer.Backpack)
			hookCannonContainer(character)
			hookCannonThirdPerson(character)
		else
			hookContainer(LocalPlayer.Backpack)
			hookContainer(character)
		end
	end

	local function cleanup()
		for _, c in pairs(connections) do pcall(function() c:Disconnect() end) end
		table.clear(connections)
		for root in pairs(tagged) do
			if root and root.Parent then
				local r = root:FindFirstChild("LOCAL_ITEM_RESKIN")
				if r then r:Destroy() end
				restoreVisibility(root)
			end
		end
		table.clear(tagged)
		removeKitSkinHook()
		clearStoreSkins()
		cleanupCannons()
	end

	local skinNames = {}
	for name in pairs(SKIN_DATA) do table.insert(skinNames, name) end
	for name in pairs(CANNON_SKIN_NAMES) do table.insert(skinNames, name) end
	table.sort(skinNames)

	local SkinTypeDropdown

	KitSkins = vape.Categories.Render:CreateModule({
		Name = "KitSkins",
		Function = function(enabled)
			if enabled then
				if isCannonSkin() then
					hookCannonViewmodel()
					hookAllWorldCannons()
					hookCannonSounds()
					applyKitSkinHook()
					if LocalPlayer.Character then
						hookCannonContainer(LocalPlayer.Backpack)
						hookCannonContainer(LocalPlayer.Character)
						hookCannonThirdPerson(LocalPlayer.Character)
					end
				else
					hookViewmodel()
					applyKitSkinHook()
					applyStoreSkins()
					if LocalPlayer.Character then onCharacterAdded(LocalPlayer.Character) end
				end
				table.insert(connections, LocalPlayer.CharacterAdded:Connect(onCharacterAdded))
			else
				cleanup()
			end
		end,
		Tooltip = "Client-sided item skin changer",
	})

	KitSkins:CreateDropdown({
		Name = "Item Skin",
		List = skinNames,
		Default = CURRENT_ITEM_SKIN,
		Function = function(val)
			CURRENT_ITEM_SKIN = val
			if SkinTypeDropdown and SkinTypeDropdown.Object then
				SkinTypeDropdown.Object.Visible = TIERED_SKINS[val] == true
			end
			if KitSkins.Enabled then KitSkins:Toggle(); KitSkins:Toggle() end
		end,
	})

	SkinTypeDropdown = KitSkins:CreateDropdown({
		Name = "Skin Type",
		List = { "Gold", "Platinum", "Diamond", "Emerald", "Nightmare", "Default" },
		Default = CURRENT_SKIN_TYPE,
		Function = function(val)
			CURRENT_SKIN_TYPE = val
			if KitSkins.Enabled then KitSkins:Toggle(); KitSkins:Toggle() end
		end,
	})

	task.defer(function()
		if SkinTypeDropdown and SkinTypeDropdown.Object then
			SkinTypeDropdown.Object.Visible = TIERED_SKINS[CURRENT_ITEM_SKIN] == true
		end
		if SkinTypeDropdown and SkinTypeDropdown.Set then
			SkinTypeDropdown:Set(CURRENT_SKIN_TYPE)
		end
	end)
end)
	
run(function()
	local AutoAdetunde
	local AdetundeUtil, AdetundeUpgradeMeta
	pcall(function()
		AdetundeUtil = require(replicatedStorage.TS.games.bedwars.items['frosty-hammer']['frosty-hammer-util']).FrostyHammerUtil
		AdetundeUpgradeMeta = require(replicatedStorage.TS.games.bedwars.items['frosty-hammer']['frosty-hammer-upgrades']).FrostyHammerUpgradeMeta
	end)
	
	AutoAdetunde = vape.Categories.Kits:CreateModule({
		Name = 'AutoAdetunde',
		Function = function(callback)
			if callback then
				repeat
					local crystal = getItem('frost_crystal')
					if crystal then
						for i, v in (AdetundeUtil and AdetundeUtil.getUpgradesFromHammer(lplr) or {}) do
							local new = getItem('frost_crystal')
							if not new then
								break
							end
	
							crystal = new
	
							local nextUpgrade = AutoAdetunde.Options['Buy ' .. i].Enabled and AdetundeUpgradeMeta[i].tiers[v + 1] or nil
							if nextUpgrade then
								if crystal.amount >= nextUpgrade.price then
									bedwars.Client:Get('UpgradeFrostyHammer'):CallServer(i)
									task.wait(0.1)
								end
							end
						end
					end
					task.wait(0.5)
				until not AutoAdetunde.Enabled
			end
		end,
		Tooltip = 'Automatically upgrades ur frosty hammer'
	})
	
	for i in (AdetundeUpgradeMeta or {}) do
		AutoAdetunde:CreateToggle({
			Name = 'Buy ' .. i,
			Default = true,
		})
	end
end)
run(function()
    local AutoBuildUp
    local LimitItem
    
    -- These used to come from other modules, where AutoBuildUp couldn't see them, so the
    -- first call crashed its loop and it stopped working. It has its own copies now.
    local facesOnly = {
        Vector3.new(3, 0, 0),
        Vector3.new(-3, 0, 0),
        Vector3.new(0, 3, 0),
        Vector3.new(0, -3, 0),
        Vector3.new(0, 0, 3),
        Vector3.new(0, 0, -3)
    }

    local function checkFaceAdjacent(pos)
        for _, v in facesOnly do
            if getPlacedBlock(pos + v) then
                return true
            end
        end
        return false
    end

    local function hasFaceBelowOrSide(pos)
        if getPlacedBlock(pos - Vector3.new(0, 3, 0)) then
            return true
        end
        for _, v in facesOnly do
            if v.Y == 0 and getPlacedBlock(pos + v) then
                return true
            end
        end
        return false
    end

    local function nearCorner(poscheck, pos)
        local startpos = poscheck - Vector3.new(3, 3, 3)
        local endpos = poscheck + Vector3.new(3, 3, 3)
        local check = poscheck + (pos - poscheck).Unit * 100
        return Vector3.new(math.clamp(check.X, startpos.X, endpos.X), math.clamp(check.Y, startpos.Y, endpos.Y), math.clamp(check.Z, startpos.Z, endpos.Z))
    end

    local function blockProximity(pos)
        local mag, returned = 60
        local tab = getBlocksInPoints(bedwars.BlockController:getBlockPosition(pos - Vector3.new(21, 21, 21)), bedwars.BlockController:getBlockPosition(pos + Vector3.new(21, 21, 21)))
        for _, v in tab do
            local blockpos = nearCorner(v, pos)
            local newmag = (pos - blockpos).Magnitude
            if newmag < mag then
                mag, returned = newmag, blockpos
            end
        end
        table.clear(tab)
        return returned
    end

    local function getScaffoldBlock()
        -- Limit to items needs a held block; with nothing in hand there's nothing to place.
        if LimitItem.Enabled and not store.hand then
            return nil
        end
        return getScaffoldBlockForModule(LimitItem)
    end

    local function canPlaceAtPosition(blockpos)
        if not checkFaceAdjacent(blockpos) then
            return false
        end
        
        local checkBelow = blockpos - Vector3.new(0, 3, 0)
        local hasSupport = false
        
        for i = 1, 10 do
            if getPlacedBlock(checkBelow) then
                hasSupport = true
                break
            end
            checkBelow = checkBelow - Vector3.new(0, 3, 0)
        end
        
        return hasSupport or hasFaceBelowOrSide(blockpos)
    end
    
    AutoBuildUp = vape.Categories.World:CreateModule({
        Name = 'AutoBuildUp',
        Function = function(callback)
            
            if callback then
                repeat
                    if entitylib.isAlive then
                        local wool = getScaffoldBlock()
                        
                        if wool then
                            local root = entitylib.character.RootPart
                            
                            -- Holding jump on any input (space, mobile button, controller) counts.
                            local hum = entitylib.character.Humanoid
                            local jumping = inputService:IsKeyDown(Enum.KeyCode.Space) or (hum and hum.Jump)
                            if jumping and (not inputService:GetFocusedTextBox()) then
                                local currentpos = roundPos(root.Position - Vector3.new(0, entitylib.character.HipHeight + 1.5, 0))
                                
                                local block, blockpos = getPlacedBlock(currentpos)
                                if not block then
                                    blockpos = blockpos * 3
                                    
                                    if hasFaceBelowOrSide(blockpos) then
                                        if canPlaceAtPosition(blockpos) then
                                            task.spawn(bedwars.placeBlock, blockpos, wool, false)
                                        end
                                    else
                                        local nearestBlock = blockProximity(currentpos)
                                        if nearestBlock and canPlaceAtPosition(nearestBlock) then
                                            task.spawn(bedwars.placeBlock, nearestBlock, wool, false)
                                        end
                                    end
                                end
                            end
                        end
                    end
                    
                    task.wait(0.03)
                until not AutoBuildUp.Enabled
            end
        end,
        Tooltip = 'Automatically places blocks under you ONLY when jumping (no corner connections)'
    })
    
    LimitItem = AutoBuildUp:CreateToggle({
        Name = 'Limit to items',
        Default = false,
        Tooltip = 'Only place blocks when holding a block item'
    })
end)
	
run(function()
	local StaffHUD
	local ShowSpec
	local ShowCloset
	local ShowMod
	local ShowImpossible

	local STAFF_GROUP_ID = 5774246
	local STAFF_MIN_RANK = 100

	local closetIds = {1502104539,3826146717,4531785383,1049767300,4926350670,653085195,184655415,2752307430,5087196317,5744061325,1536265275}

	local rowDefs = {
		{key='spec',       label='Spec',       color=Color3.fromRGB(100,180,255), order=1},
		{key='closet',     label='Closet',     color=Color3.fromRGB(255,140,0),   order=2},
		{key='mod',        label='Mod',        color=Color3.fromRGB(255,60,60),   order=3},
		{key='impossible', label='Impossible', color=Color3.fromRGB(200,50,255),  order=4},
	}

	local tracked  = {}
	local counts   = {spec=0, closet=0, mod=0, impossible=0}
	local watchers = {}

		local apiClosetNames = {}
		local apiModNames = {}
		local listsLoaded = false

		local function loadLists()
			task.spawn(function()
				listsLoaded = true
			end)
		end

	local gui = Instance.new('ScreenGui')
	gui.Name = 'StaffHUD'
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 15
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = vape.gui
	gui.Enabled = false

	local frame = Instance.new('Frame')
	frame.Name = 'Container'
	frame.Parent = gui
	frame.BackgroundColor3 = Color3.fromRGB(15,15,15)
	frame.BackgroundTransparency = 0.3
	frame.BorderSizePixel = 0
	frame.AnchorPoint = Vector2.new(1,1)
	frame.Position = UDim2.new(1,-8,1,-8)
	frame.Size = UDim2.new(0,110,0,14)
	frame.AutomaticSize = Enum.AutomaticSize.Y

	local uicorner = Instance.new('UICorner')
	uicorner.CornerRadius = UDim.new(0,6)
	uicorner.Parent = frame

	local pad = Instance.new('UIPadding')
	pad.PaddingLeft=UDim.new(0,6) pad.PaddingRight=UDim.new(0,6)
	pad.PaddingTop=UDim.new(0,4)  pad.PaddingBottom=UDim.new(0,4)
	pad.Parent = frame

	local layout = Instance.new('UIListLayout')
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0,2)
	layout.Parent = frame

	local rowObjects = {}
	for _, r in rowDefs do
		local lbl = Instance.new('TextLabel')
		lbl.Name = r.key
		lbl.Parent = frame
		lbl.BackgroundTransparency = 1
		lbl.Size = UDim2.new(1,0,0,13)
		lbl.TextColor3 = r.color
		lbl.TextSize = 11
		lbl.Font = Enum.Font.GothamBold
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.TextStrokeTransparency = 0.4
		lbl.TextStrokeColor3 = Color3.new(0,0,0)
		lbl.LayoutOrder = r.order
		lbl.Visible = false
		rowObjects[r.key] = lbl
	end

	local function updateDisplay()
		if not StaffHUD or not StaffHUD.Enabled then gui.Enabled = false return end
		local toggleMap = {spec=ShowSpec,closet=ShowCloset,mod=ShowMod,impossible=ShowImpossible}
		local anyVisible = false
		for _, r in rowDefs do
			local show = toggleMap[r.key] and toggleMap[r.key].Enabled
			rowObjects[r.key].Text = r.label .. ': ' .. (counts[r.key] or 0)
			rowObjects[r.key].Visible = show
			if show then anyVisible = true end
		end
		gui.Enabled = anyVisible
	end

	local function setTracked(userId, newCat)
		local old = tracked[userId]
		if old == newCat then return end
		if old then counts[old] = math.max(0,(counts[old] or 1)-1) end
		if newCat then
			tracked[userId] = newCat
			counts[newCat] = (counts[newCat] or 0) + 1
		else
			tracked[userId] = nil
		end
		updateDisplay()
	end

	local function removePlayer(userId)
		setTracked(userId, nil)
		if watchers[userId] then
			for _, c in ipairs(watchers[userId]) do pcall(function() c:Disconnect() end) end
			watchers[userId] = nil
		end
	end

	local function hasFriendInServer(plr)
		for _, other in ipairs(playersService:GetPlayers()) do
			if other ~= plr then
				local ok, res = pcall(function() return plr:IsFriendsWith(other.UserId) end)
				if ok and res then return true end
			end
		end
		return false
	end

	local function recheckSpec(plr)
		if not StaffHUD or not StaffHUD.Enabled then return end
		local cat = tracked[plr.UserId]
		if cat == 'closet' or cat == 'mod' then return end
		if plr:GetAttribute('Spectator') == true then
			task.spawn(function()
				local hasFriend = hasFriendInServer(plr)
				setTracked(plr.UserId, hasFriend and 'spec' or 'impossible')
			end)
		else
			if cat == 'spec' or cat == 'impossible' then
				setTracked(plr.UserId, nil)
			end
		end
	end

	local function watchPlayer(plr)
		if plr == lplr or watchers[plr.UserId] then return end
		local conns = {}
		table.insert(conns, plr:GetAttributeChangedSignal('Spectator'):Connect(function() recheckSpec(plr) end))
		table.insert(conns, plr:GetAttributeChangedSignal('Team'):Connect(function() recheckSpec(plr) end))
		watchers[plr.UserId] = conns
	end

	local function classifyPlayer(plr)
		if plr == lplr then return end
		local lowerName = plr.Name:lower()

		if table.find(closetIds, plr.UserId) or apiClosetNames[lowerName] then
			setTracked(plr.UserId, 'closet')
			watchPlayer(plr)
			return
		end

		if apiModNames[lowerName] then
			setTracked(plr.UserId, 'mod')
			watchPlayer(plr)
			return
		end

		watchPlayer(plr)
		recheckSpec(plr)
	end

	local function cleanAll()
		for _, conns in pairs(watchers) do
			for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
		end
		table.clear(watchers)
		table.clear(tracked)
		counts = {spec=0, closet=0, mod=0, impossible=0}
	end

	StaffHUD = vape.Categories.Utility:CreateModule({
		Name = 'StaffHUD',
		Function = function(callback)
			if callback then
				cleanAll()
				loadLists()
				task.spawn(function()
					local t = tick()
					repeat task.wait(0.1) until listsLoaded or (tick() - t > 5)
					for _, plr in ipairs(playersService:GetPlayers()) do
						classifyPlayer(plr)
					end
				end)
				StaffHUD:Clean(playersService.PlayerAdded:Connect(function(plr)
					classifyPlayer(plr)
				end))
				StaffHUD:Clean(playersService.PlayerRemoving:Connect(function(plr)
					removePlayer(plr.UserId)
				end))
				updateDisplay()
			else
				cleanAll()
				table.clear(apiClosetNames)
				table.clear(apiModNames)
				listsLoaded = false
				gui.Enabled = false
			end
		end,
		Tooltip = 'Live corner counter: Spectators, Closet Cheaters, Mods and Impossible Joins'
	})

	ShowSpec       = StaffHUD:CreateToggle({Name='Spectators',      Default=true, Function=function() updateDisplay() end})
	ShowCloset     = StaffHUD:CreateToggle({Name='Closet Cheaters', Default=true, Function=function() updateDisplay() end})
	ShowMod        = StaffHUD:CreateToggle({Name='Mods',            Default=true, Function=function() updateDisplay() end})
	ShowImpossible = StaffHUD:CreateToggle({Name='Impossible Joins',Default=true, Function=function() updateDisplay() end})

	vape:Clean(function()
		cleanAll()
		pcall(function() gui:Destroy() end)
	end)
end)
	
run(function()
	local AutoBuilder
	local Animation
	local Blacklist
	local BedCheck
	local Limit
	
	local function getBedNear(pos)
		local bed, lastmag = nil, math.huge
		local localPosition = pos or Vector3.zero
		for _, v in collectionService:GetTagged('bed') do
			local mag = (localPosition - v.Position).Magnitude
			if mag < lastmag and v:GetAttribute('Team' .. (lplr:GetAttribute('Team') or -1) .. 'NoBreak') then
				bed = v
				lastmag = mag
			end
		end
		return bed, lastmag
	end
	
	AutoBuilder = vape.Categories.Kits:CreateModule({
		Name = 'AutoBuilder',
		Function = function(callback)
			if callback then
				repeat
					task.wait()
				until store.matchState ~= 0 and store.equippedKit == 'builder' or not AutoBuilder.Enabled
				if not AutoBuilder.Enabled then
					return
				end
	
				local bed = getBedNear(entitylib.character.RootPart.Position)
				local blocks = collection('block', AutoBuilder, function(tab, obj)
					task.delay(0, function()
						if obj and not obj:GetAttribute('NoBreak') and obj:GetAttribute('PlacedByUserId') ~= nil then
							table.insert(tab, obj)
						end
					end)
				end)
				repeat
					if entitylib.isAlive and (not Limit.Enabled and getItem('hammer') or Limit.Enabled and store.hand.tool and store.hand.tool.Name == 'hammer') then
						bed = getBedNear(entitylib.character.RootPart.Position)
	
						for _, v in blocks do
							if not BedCheck.Enabled or (bed.Position - v.Position).Magnitude <= 30 then
								local name = v.Name
								if name:find('wool_') then
									name = 'wool'
								end
								if not table.find(Blacklist.ListEnabled, name) and not v:FindFirstChild('BuilderFortify') then
									bedwars.Client:Get('FortifyBlock'):SendToServer(({getPlacedBlock(v.Position)})[2])
									if Animation.Enabled then
										bedwars.GameAnimationUtil:playAnimation(lplr, bedwars.GameAnimationUtil:getAssetId(bedwars.AnimationType.BUILDER_HAMMER_HIT), {
											fadeInTime = 0.02
										})
										bedwars.SoundManager:playSound(bedwars.SoundList.FORTIFY_BLOCK,lplr.Character.HumanoidRootPart.Position)
									end
								end
							end
						end
					end
					task.wait(0.1)
				until not AutoBuilder.Enabled
			end
		end
	})
	
	BedCheck = AutoBuilder:CreateToggle({
		Name = 'Bed Check',
		Tooltip = 'Checks if the block is near your bed'
	})
	Animation = AutoBuilder:CreateToggle({
		Name = 'Animation',
		Default = true,
		Tooltip = 'Plays builder visuals (sfx and anim)'
	})
	Limit = AutoBuilder:CreateToggle({
		Name = 'Limit to items',
		Default = true
	})
	Blacklist = AutoBuilder:CreateTextList({
		Name = 'Blacklists',
		Placeholder = 'block',
		Default = {'cannon', 'wool'}
	})
end)

run(function()
	local AutoCaitlyn
	local Mode
	local Range
	local MinHP
	local TargetPriorities
	local activeSession
	
	local function getEntity(value)
		return typeof(value) == 'Instance' and entitylib.getEntity(value) or nil
	end
	
	local function getContract(contracts, ent)
		for _, v in contracts do
			if v.target == ent.Player or v.target and v.target.Name == ent.Player.Name then
				return v
			end
		end
		return nil
	end
	
	local function getValidTargets(wallcheck)
		local targets = {}
		for _, ent in entitylib.AllPosition({
			Part = 'RootPart',
			Players = true,
			Range = Range.Value,
			Wallcheck = wallcheck
		}) do
			if not (ent.Player.Team and ent.Player.Team.Name == 'Spectators') then
				targets[ent.Player] = ent
				targets[ent.Character] = ent
			end
		end
		return targets
	end
	
	local function hasBed(session, plr)
		local suc, team = pcall(bedwars.TeamController and bedwars.TeamController.getPlayerTeam, bedwars.TeamController, plr)
		local teamId = suc and team and team.id or plr:GetAttribute('Team')
		if teamId == nil then
			return true
		end
	
		local cached = session.beds[teamId]
		if cached and cached[2] > tick() then
			return cached[1]
		end
	
		suc, team = pcall(bedwars.BedwarsController and bedwars.BedwarsController.getTeamBed, bedwars.BedwarsController, teamId)
		local result = not suc or team and team.Parent ~= nil
		session.beds[teamId] = {result, tick() + 1}
		return result
	end
	
	local function getScore(session, contract, targets)
		local ent = targets[contract.target]
		if not ent then
			return nil
		end
	
		local health = ent.Humanoid.Health
		local distance = (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude
		local score = 30 + ((tonumber(contract.rewardValue) or 0) * 35)
		score += (1 - math.clamp(health / math.max(ent.Humanoid.MaxHealth, 1), 0, 1)) * 35
		score += math.max(1 - (distance / Range.Value), 0) * 20
	
		if health <= MinHP.Value then
			score += 20
		end
		if (session.threats[ent.Player] or 0) > tick() then
			score += 30
		end
		if ent.Character:GetAttribute('BleedSource') == lplr.UserId then
			score += 25
		end
		if not hasBed(session, ent.Player) then
			score += 20
		end
	
		local reward = contract.rewardExplanation
		if type(reward) == 'table' then
			score += (reward.assassin and 10 or 0) + (reward.kitClass and 8 or 0) + (reward.gear and 6 or 0)
		end
		return score, ent
	end
	
	local function getPriorityContract(session, contracts)
		local bounty = false
		for _, v in contracts do
			if v.rewardValue ~= nil or v.rewardUpgrade ~= nil then
				bounty = true
				break
			end
		end
		if not bounty then
			return nil, false
		end
	
		local targets = getValidTargets(true)
		local current, currentScore
		if session.priorityId ~= nil then
			for _, v in contracts do
				if v.id == session.priorityId then
					current, currentScore = v, getScore(session, v, targets)
					break
				end
			end
		end
	
		local best, bestScore
		for _, v in contracts do
			local score = getScore(session, v, targets)
			if score and (not bestScore or score > bestScore) then
				best, bestScore = v, score
			end
		end
	
		if current and currentScore and best ~= current and bestScore < currentScore + 15 then
			best = current
		end
	
		session.priorityId = best and best.id or nil
		return best, true
	end
	
	local function getNormalContract(session, contracts)
		local hit = session.lastHit
		if hit and hit[2] > tick() then
			local ent = getValidTargets(false)[hit[1].Player]
			if ent == hit[1] then
				if Mode.Value == 'On Low' and ent.Humanoid.Health >= MinHP.Value then
					return nil
				end
				return getContract(contracts, ent)
			end
		end
	
		session.lastHit = nil
		return nil
	end
	
	local function selectContract(session, contract)
		if contract and not (session.pendingId == contract.id and session.pendingUntil > tick()) then
			bedwars.Client:Get('BloodAssassinSelectContract'):SendToServer({
				contractId = contract.id
			})
			session.pendingId = contract.id
			session.pendingUntil = tick() + 1
		end
	end
	
	local function updateCaitlyn(session)
		if not entitylib.isAlive or store.matchState ~= 1 or store.equippedKit ~= 'blood_assassin' then
			session.lastHit = nil
			session.pendingId = nil
			session.priorityId = nil
			return
		end
	
		local kit = bedwars.Store:getState().Kit
		if not kit or kit.activeContract then
			session.pendingId = nil
			session.priorityId = kit and kit.activeContract and kit.activeContract.id or nil
			return
		end
	
		if session.pendingId and session.pendingUntil > tick() then
			return
		end
		session.pendingId = nil
	
		local contracts = kit.availableContracts
		if not contracts or #contracts == 0 then
			return
		end
	
		local contract
		if TargetPriorities.Enabled then
			local available
			contract, available = getPriorityContract(session, contracts)
			if not available then
				contract = getNormalContract(session, contracts)
			end
		else
			session.priorityId = nil
			contract = getNormalContract(session, contracts)
		end
		selectContract(session, contract)
	end
	
	AutoCaitlyn = vape.Categories.Kits:CreateModule({
		Name = 'AutoCaitlyn',
		Function = function(callback)
			if callback then
				local session = {
					beds = {},
					nextUpdate = 0,
					pendingUntil = 0,
					threats = {}
				}
				activeSession = session
	
				AutoCaitlyn:Clean(vapeEvents.EntityDamageEvent.Event:Connect(function(damageTable)
					if activeSession ~= session then
						return
					end
	
					local source = getEntity(damageTable.fromEntity)
					if damageTable.entityInstance == lplr.Character and source and source.Player then
						session.threats[source.Player] = tick() + 3
					elseif damageTable.fromEntity == lplr.Character or damageTable.fromEntity == lplr then
						local victim = getEntity(damageTable.entityInstance)
						if victim then
							session.lastHit = {victim, tick() + 1}
						end
					end
				end))
	
				AutoCaitlyn:Clean(vapeEvents.BedwarsBedBreak.Event:Connect(function()
					table.clear(session.beds)
				end))
	
				AutoCaitlyn:Clean(entitylib.Events.LocalAdded:Connect(function()
					session.lastHit = nil
					session.pendingId = nil
				end))
	
				if entitylib.Events.LocalRemoved then
	
					AutoCaitlyn:Clean(entitylib.Events.LocalRemoved:Connect(function()
						session.lastHit = nil
						session.pendingId = nil
						session.priorityId = nil
					end))
	
				end
	
				repeat
					if tick() >= session.nextUpdate then
						session.nextUpdate = tick() + 0.2
						updateCaitlyn(session)
					end
					task.wait(0.05)
				until not AutoCaitlyn.Enabled or activeSession ~= session
	
				if activeSession == session then
					activeSession = nil
				end
			else
				activeSession = nil
			end
		end,
		Tooltip = 'Automatically assigns a player\'s contract when a specific action happens'
	})
	
	Mode = AutoCaitlyn:CreateDropdown({
		Name = 'Contract mode',
		List = {'On Hit', 'On Low'},
		Tooltip = 'On Hit - Contracts them whenever u start hitting them\nOn Low - When they\'re low',
		Function = function(val)
			if MinHP then
				MinHP.Object.Visible = val == 'On Low'
			end
		end,
		Default = 'On Low'
	})
	MinHP = AutoCaitlyn:CreateSlider({
		Name = 'Minimum Health',
		Tooltip = 'How low they have to be before contracting',
		Min = 1,
		Max = 100,
		Default = 30,
		Darker = true,
		Visible = false
	})
	Range = AutoCaitlyn:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 50,
		Default = 50,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end
	})
	TargetPriorities = AutoCaitlyn:CreateToggle({
		Name = 'Target Priorities',
		Function = function()
			if activeSession then
				activeSession.priorityId = nil
			end
		end
	})
end)

run(function()
	local AutoElder
	local Streamer
	local Range
	local Animation
	local Delay
	
	local Legit = (bedwars.EldertreeController and bedwars.EldertreeController.createTreeOrbInteraction and getFunctionRange(bedwars.EldertreeController.createTreeOrbInteraction)) or 10
	
	AutoElder = vape.Categories.Kits:CreateModule({
		Name = 'AutoElder',
		Function = function(call)
			if call then
				AutoElder:Clean(proximityPromptService.PromptShown:Connect(function(prompt)
					if Streamer.Enabled and prompt.Name == 'treeOrb' then
						task.delay(0.1, prompt.InputHoldBegin, prompt)
					end
				end))
	
				repeat
					if not Streamer.Enabled and entitylib.isAlive then
						local localPosition = entitylib.character.RootPart.Position
						for i, v in collectionService:GetTagged('treeOrb') do
							if tick() > (Delay[v] or 0) and (localPosition - v.Spirit.Position).Magnitude <= Range.Value then
								if Delay.Value > 0 then
									task.wait(Delay.Value)
								end
	
								if (localPosition - v.Spirit.Position).Magnitude <= Range.Value then
									if Animation.Enabled then
										bedwars.GameAnimationUtil:playAnimation(lplr.Character, bedwars.AnimationType.PUNCH)
										bedwars.ViewmodelController:playAnimation(bedwars.AnimationType.FP_USE_ITEM)
										bedwars.SoundManager:playSound(bedwars.SoundList.CROP_HARVEST)
									end
									if bedwars.Client:Get('ConsumeTreeOrb'):CallServer({treeOrbSecret = v:GetAttribute('TreeOrbSecret')}) then
										v:Destroy()
									end
									Delay[v] = tick() + 1
								end
							end
						end
					end
					task.wait(0.1)
				until not AutoElder.Enabled
			end
		end,
		Tooltip = 'Automatically collects tree orbs'
	})
	
	Streamer = AutoElder:CreateToggle({
		Name = 'Streamer mode',
		Tooltip = 'Useful for when ur screensharing',
		Function = function(call)
			pcall(function()
				Delay.Object.Visible = not call
				Range.Object.Visible = not call
				Animation.Object.Visible = not call
			end)
		end
	})
	Animation = AutoElder:CreateToggle({
		Name = 'Animation',
		Default = true,
		Tooltip = 'Plays the collect animation'
	})
	Range = AutoElder:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 20,
		Default = 12,
		Suffix = function(val)
			return val > 1 and 'studs' or 'stud'
		end
	})
	AutoElder:CreateButton({
		Name = 'Sync to legit range',
		Function = function()
			Range:SetValue(Legit)
		end
	})
	Delay = AutoElder:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 1,
		Suffix = function(val)
			return val > 1 and 'secs' or 'sec'
		end,
		Default = 0.2,
		Decimal = 100
	})
end)

run(function()
	local AutoEmber
	local Targets
	local Range
	local Delay
	local Limit
	
	AutoEmber = vape.Categories.Kits:CreateModule({
		Name = 'AutoEmber',
		Function = function(call)
			if call then
				local clock = os.clock()
				repeat
					if entitylib.isAlive then
						local tool = getItem('infernal_saber')
						if tool and (not Limit.Enabled or store.hand.tool and store.hand.tool == tool) and entitylib.EntityPosition({
							Range = Range.Value,
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
						}) then
							if Delay.Value <= 0 or (os.clock() - clock) >= Delay.Value then
								bedwars.Client:Get('HellBladeRelease'):SendToServer({
									chargeTime = 1,
									weapon = tool,
									player = lplr,
								})
								clock = os.clock()
							end
						end
					end
					task.wait()
				until not AutoEmber.Enabled
			end
		end
	})
	
	Targets = AutoEmber:CreateTargets({
		Players = true,
		NPCs = false
	})
	Delay = AutoEmber:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 1,
		Default = 0.1,
		Decimal = 100
	})
	Range = AutoEmber:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 22,
		Default = 22,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end
	})
	Limit = AutoEmber:CreateToggle({Name = 'Limit to item'})
	
end)

run(function()
	local AutoGingerbread
	local Range
	local Delay
	local Break
	local Jump
	local Switch
	local OwnOnly
	local SuccessfulOnly
	
	local old
	local hook
	
	local function canUseBlock(block)
		if not entitylib.isAlive or typeof(block) ~= 'Instance' or not block:IsA('BasePart') then
			return false
		end
	
		if store.equippedKit ~= 'gingerbread_man' then
			return false
		end
	
		if OwnOnly.Enabled and block:GetAttribute('PlacedByUserId') ~= lplr.UserId then
			return false
		end
	
		return (block.Position - entitylib.character.RootPart.Position).Magnitude <= Range.Value
	end
	
	AutoGingerbread = vape.Categories.Kits:CreateModule({
		Name = 'AutoGingerbreadMan',
		Function = function(callback)
			if callback then
				if not bedwars.LaunchPadController then return end
				local original = bedwars.LaunchPadController.attemptLaunch
				old = original
				hook = function(...)
					local controller, block = ...
					local lastLaunch = controller and controller.lastLaunch or 0
	
					if AutoGingerbread.Enabled and (not SuccessfulOnly.Enabled or (controller and controller.lastLaunch and (controller.lastLaunch ~= lastLaunch or workspace:GetServerTimeNow() - controller.lastLaunch < 0.5))) then
						if Break.Enabled and canUseBlock(block) then
							task.delay(Delay.Value, function()
								if AutoGingerbread.Enabled and block.Parent then
									bedwars.breakBlock(block, false, nil, true, nil, Switch.Enabled)
								end
							end)
						end
	
						if Jump.Enabled and entitylib.isAlive then
							lplr.Character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
						end
					end
	
					return original(...)
				end
				bedwars.LaunchPadController.attemptLaunch = hook
			elseif old then
				if bedwars.LaunchPadController and bedwars.LaunchPadController.attemptLaunch == hook then
					bedwars.LaunchPadController.attemptLaunch = old
				end
				old = nil
				hook = nil
			end
		end,
		Tooltip = 'Automatically handles Gingerbread Man launch pads.'
	})
	
	Break = AutoGingerbread:CreateToggle({
		Name = 'Break launch pad',
		Default = true,
		Function = function(call)
			pcall(function()
				Range.Object.Visible = call
				Delay.Object.Visible = call
				Switch.Object.Visible = call
				OwnOnly.Object.Visible = call
			end)
		end
	})
	Jump = AutoGingerbread:CreateToggle({Name = 'Jump after launch'})
	Switch = AutoGingerbread:CreateToggle({
		Name = 'Legit switch',
		Darker = true
	})
	OwnOnly = AutoGingerbread:CreateToggle({
		Name = 'Own pads only',
		Default = true,
		Darker = true
	})
	SuccessfulOnly = AutoGingerbread:CreateToggle({
		Name = 'Successful launch only',
		Default = true
	})
	Range = AutoGingerbread:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 30,
		Default = 30,
		Darker = true,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end
	})
	Delay = AutoGingerbread:CreateSlider({
		Name = 'Break delay',
		Min = 0,
		Max = 1,
		Default = 0.05,
		Decimal = 100,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'sec' or 'secs'
		end
	})
	
end)

run(function()
	local AutoHannah
	local Range
	
	AutoHannah = vape.Categories.Kits:CreateModule({
		Name = 'AutoHannah',
		Function = function(callback)
			if callback then
				local objs = collection('HannahExecuteInteraction', AutoHannah)
				repeat
					if entitylib.isAlive and store.equippedKit == 'hannah' then
						local localPosition = entitylib.character.RootPart.Position
						for _, v in objs do
							if not AutoHannah.Enabled then
								break
							end
	
							local part = not v:IsA('Model') and v or v.PrimaryPart
							if part and (part.Position - localPosition).Magnitude <= Range.Value then
								local billboard = bedwars.Client:Get('HannahPromptTrigger'):CallServer({
									user = lplr,
									victimEntity = v,
								}) and v:FindFirstChild('Hannah Execution Icon')
	
								if billboard then
									billboard:Destroy()
								end
							end
						end
					end
					task.wait(0.1)
				until not AutoHannah.Enabled
			end
		end,
		Tooltip = 'Automatically executes low health players with Hannah.'
	})
	
	AutoHannah:CreateTargets({Players = true}) -- cosmetic settings lmao
	Range = AutoHannah:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 30,
		Default = 30,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	AutoHannah:CreateDropdown({
		Name = 'Target mode', 
		List = methods,
		Default = 'Health'
	})
	AutoHannah:CreateToggle({
		Name = 'Only killaura target',
		Tooltip = 'Only executes targets that are being attacked by killaura'
	})
end)

run(function()
	local AutoHephaestus
	local lastRepair = 0
	
	AutoHephaestus = vape.Categories.Kits:CreateModule({
		Name = 'AutoHephaestus',
		Function = function(callback)
			if callback then
				AutoHephaestus:Clean(runService.Heartbeat:Connect(function()
					if tick() >= lastRepair and store.equippedKit == 'tinker' and (bedwars.TinkerKitController and bedwars.TinkerKitController.mounted) and bedwars.AbilityController:canUseAbility('tinker_self_repair') and (workspace:GetServerTimeNow() - bedwars.SwordController.lastAttack) > 1 then
						lastRepair = tick() + 0.5
						bedwars.AbilityController:useAbility('tinker_self_repair')
					end
				end))
			end
		end,
		Tooltip = 'Automatically repairs your Tinker machine whenever the self repair ability is available'
	})
	
end)

run(function()
	local AutoKaliyah
	local Range
	local Delay
	local NoSlow
	
	local Legit = (bedwars.DragonSlayerController.onKitLocalActivated and getFunctionRange(bedwars.DragonSlayerController.onKitLocalActivated)) or 14.4
	local modifier, oldAddModifier, newAddModifier
	local noSlowUntil = 0
	
	local function hookModifier()
		if newAddModifier then return end
		modifier = bedwars.SprintController:getMovementStatusModifier()
		oldAddModifier = modifier and modifier.addModifier
		if typeof(oldAddModifier) ~= 'function' then
			modifier, oldAddModifier = nil, nil
			return
		end
		newAddModifier = function(self, tab)
			if AutoKaliyah.Enabled and NoSlow.Enabled and tick() < noSlowUntil and type(tab) == 'table' and tab.moveSpeedMultiplier == 0 then
				tab.moveSpeedMultiplier = 1
			end
			return oldAddModifier(self, tab)
		end
		modifier.addModifier = newAddModifier
		AutoKaliyah:Clean(function()
			if modifier and modifier.addModifier == newAddModifier then
				modifier.addModifier = oldAddModifier
			end
			modifier, oldAddModifier, newAddModifier = nil, nil, nil
			noSlowUntil = 0
		end)
	end
	
	local function func(v)
		if NoSlow.Enabled then
			hookModifier()
			noSlowUntil = math.max(noSlowUntil, tick() + Delay.Value + 0.1)
		end
	
		task.wait(Delay.Value)
		bedwars.DragonSlayerController:deleteEmblem(v)
		bedwars.DragonSlayerController:playPunchAnimation(Vector3.zero)
	
		bedwars.Client:Get('RequestDragonPunch'):SendToServer({
			target = v
		})
	end
	
	AutoKaliyah = vape.Categories.Kits:CreateModule({
		Name = 'AutoKaliyah',
		Function = function(call)
			if call then
				local objs = collection('KaliyahPunchInteraction', AutoKaliyah)
	
				repeat
					if entitylib.isAlive then
						local localPosition = entitylib.character.RootPart.Position
						for _, v in objs do
							if not AutoKaliyah.Enabled then
								break
							end
	
							local part = not v:IsA('Model') and v or v.PrimaryPart
							if part and (part.Position - localPosition).Magnitude <= Range.Value then
								func(v)
							end
						end
					end
					task.wait(0.1)
				until not AutoKaliyah.Enabled
			end
		end,
		Tooltip = 'Automatically uses the "punch" ability from kaliyah'
	})
	
	NoSlow = AutoKaliyah:CreateToggle({
		Name = 'No Slow',
		Tooltip = 'Prevents you from being slowed down after using the "Punch" ability',
		Default = true
	})
	Range = AutoKaliyah:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 20,
		Default = 18,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end
	})
	AutoKaliyah:CreateButton({
		Name = 'Sync to legit range',
		Function = function()
			Range:SetValue(Legit)
		end
	})
	Delay = AutoKaliyah:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 1,
		Default = 0.1,
		Decimal = 100
	})
	
end)

run(function()
	local AutoLani
	local Delay
	local UseEnemy
	local Enemy
	local Player
	
	local Request = {Fire = function(self, ...) end}
	pcall(function()
		Request = bedwars.Client:Get('PaladinAbilityRequest')
	end)
	
	AutoLani = vape.Categories.Minigames:CreateModule({
		Name = 'AutoLani',
		Function = function(callback)
			if callback then
				local oldstart = 0
	
				repeat
					local start = (lplr:GetAttribute('PaladinStartTime') or 0)
					if oldstart and oldstart ~= start then
						local player = UseEnemy.Enabled and playersService:FindFirstChild(Enemy.Value) or not UseEnemy.Enabled and playersService:FindFirstChild(Player.Value) or nil
	
						if player then
							task.delay(Delay.Value, function()
								if AutoLani.Enabled and player.Parent == playersService then
									Request:SendToServer({target = player})
								end
							end)
						end
					end
					oldstart = start
					task.wait(0.1)
				until not AutoLani.Enabled
			end
		end,
		Tooltip = 'Automatically uses the "scepter of light" ability'
	})
	
	local friends, enemies = {'None'}, {'None'}
	local teamConnections = {}
	
	local function rebuildPlayers()
		table.clear(friends)
		table.clear(enemies)
		table.insert(friends, 'None')
		table.insert(enemies, 'None')
		for _, plr in playersService:GetPlayers() do
			if plr:GetAttribute('Team') == lplr:GetAttribute('Team') then
				table.insert(friends, plr.Name)
			elseif plr.Team and plr.Team.Name ~= 'Spectators' then
				table.insert(enemies, plr.Name)
			end
		end
		Player:Change(friends)
		Enemy:Change(enemies)
	end
	
	local function addConnection(plr)
		if teamConnections[plr] then
			teamConnections[plr]:Disconnect()
		end
		teamConnections[plr] = plr:GetAttributeChangedSignal('Team'):Connect(rebuildPlayers)
		rebuildPlayers()
	end
	
	Player = AutoLani:CreateDropdown({
		Name = 'Selected Player',
		List = {},
		Tooltip = 'Player to use the ability on'
	})
	Enemy = AutoLani:CreateDropdown({
		Name = 'Selected Enemy',
		List = {},
		Tooltip = 'Target to use the ability on',
		Visible = false
	})
	UseEnemy = AutoLani:CreateToggle({
		Name = 'Use enemy',
		Function = function(call)
			Enemy.Object.Visible = call
			Player.Object.Visible = not call
		end,
		Tooltip = 'Uses the ability on other people instead of your teammates'
	})
	for _, v in playersService:GetPlayers() do
		addConnection(v)
	end
	vape:Clean(playersService.PlayerAdded:Connect(addConnection))
	vape:Clean(playersService.PlayerRemoving:Connect(function(plr)
		if teamConnections[plr] then
			teamConnections[plr]:Disconnect()
			teamConnections[plr] = nil
		end
		rebuildPlayers()
	end))
	vape:Clean(function()
		for _, connection in teamConnections do
			connection:Disconnect()
		end
		table.clear(teamConnections)
	end)
	Delay = AutoLani:CreateSlider({
		Name = 'Delay',
		Min = 1,
		Max = 20,
		Default = 5,
		Suffix = function(val)
			return val <= 1 and 'sec' or 'secs'
		end,
		Decimal = 10,
		Tooltip = 'Delay between triggers'
	})
	
end)

run(function()
	local AutoMarina
	local Range
	
	AutoMarina = vape.Categories.Kits:CreateModule({
		Name = 'AutoMarina',
		Function = function(call)
			if call then
				local jellies = collection('jellyfish', AutoMarina, function(tab, obj)
					task.delay(0, function()
						if obj:GetAttribute('PlacedByUserId') == lplr.UserId then
							table.insert(tab, obj)
						end
					end)
				end)
				repeat
					if entitylib.isAlive and bedwars.AbilityController:canUseAbility('electrify_jellyfish') then
						for _, v in jellies do
							if v.PrimaryPart then
								if entitylib.EntityPosition({
									Origin = v.PrimaryPart.Position,
									Range = Range.Value,
									Part = 'RootPart',
									Players = true
								}) then
									bedwars.AbilityController:useAbility('electrify_jellyfish')
									break
								end
							end
						end
					end
					task.wait(0.1)
				until not AutoMarina.Enabled
			end
		end,
		Tooltip = 'Automatically uses "electrify" ability when enemies are near jellies.'
	})
	
	Range = AutoMarina:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 65,
		Default = 50,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end,
	})
end)

run(function()
	local AutoMartin
	local Targets
	local Range
	
	AutoMartin = vape.Categories.Kits:CreateModule({
	    Name = 'AutoMartin',
	    Function = function(callback)
	        if callback then
	            repeat
	                local ent = entitylib.EntityPosition({
	                    Range = Range.Value,
	                    Part = 'RootPart',
	                    Wallcheck = Targets.Walls.Enabled,
	                    Players = Targets.Players.Enabled,
	                    NPCs = Targets.NPCs.Enabled,
	                    Sort = sortmethods.Distance,
	                })
	                if ent and bedwars.AbilityController:canUseAbility('cactus_fire') then
	                    bedwars.AbilityController:useAbility('cactus_fire')
	                end
	                task.wait(0.1)
	            until not AutoMartin.Enabled
	        end
	    end,
	    Tooltip = 'Automatically uses "Wild growth" ability when within range.'
	})
	
	Targets = AutoMartin:CreateTargets({
		Players = true,
		Walls = true
	})
	Range = AutoMartin:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 22,
		Default = 22,
		Suffix = function(val)
			return val <= 0 and 'stud' or 'studs'
		end
	})
end)

run(function()
	local AutoMelody
	local Range
	local SelfHeal
	local TeammateHeal
	
	AutoMelody = vape.Categories.Kits:CreateModule({
		Name = 'AutoMelody',
		Function = function(callback)
			if callback then
				repeat
					local mag, hp, ent = Range.Value, math.huge, nil
					if entitylib.isAlive then
						local localPosition = entitylib.character.RootPart.Position
						for _, v in entitylib.List do
							if v.Player and (SelfHeal.Enabled or v.Player ~= lplr) and (TeammateHeal.Enabled and v.Player:GetAttribute('Team') == lplr:GetAttribute('Team') or not TeammateHeal.Enabled and SelfHeal.Enabled and v.Player == lplr) then
								local newmag = (localPosition - v.RootPart.Position).Magnitude
								if newmag <= mag and v.Health < hp and v.Health < v.MaxHealth then
									mag, hp, ent = newmag, v.Health, v
								end
							end
						end
					end
	
					if ent and getItem('guitar') then
						bedwars.Client:Get('GuitarHeal'):SendToServer({
							healTarget = ent.Character
						})
					end
	
					task.wait(0.1)
				until not AutoMelody.Enabled
			end
		end,
		Tooltip = 'Automatically uses the guitar to heal ur teammates/urself'
	})
	
	SelfHeal = AutoMelody:CreateToggle({
		Name = 'Self Heal',
		Default = true
	})
	TeammateHeal = AutoMelody:CreateToggle({
		Name = 'Teammate Heal',
		Default = true
	})
	Range = AutoMelody:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 30,
		Default = 30,
		Decimal = 4
	})
end)

run(function()
	local AutoMetal
	local Limit
	local StreamerMode
	local Duration
	local Range
	local Animation
	
	local Legit = (bedwars.HiddenMetalController and bedwars.HiddenMetalController.onKitLocalActivated and getFunctionRange(bedwars.HiddenMetalController.onKitLocalActivated)) or 0
	local Delay = {}
	
	AutoMetal = vape.Categories.Kits:CreateModule({
		Name = 'AutoMetal',
		Function = function(call)
			if call then
				AutoMetal:Clean(proximityPromptService.PromptShown:Connect(function(prompt)
					if StreamerMode.Enabled then
						if prompt.Name == 'hidden-metal-prompt' and (not Limit.Enabled or store.hand.tool and store.hand.tool.Name == 'metal_detector') then
							task.wait(0.1)
							prompt:InputHoldBegin()
						end
					end
				end))
	
				repeat
					if not StreamerMode.Enabled and entitylib.isAlive then
						local localPosition = entitylib.character.RootPart.Position
						for i, v in collectionService:GetTagged('hidden-metal') do
							if tick() > (Delay[v] or 0) and (localPosition - v.Part.Position).Magnitude <= Range.Value and (not Limit.Enabled or store.hand.tool and store.hand.tool.Name == 'metal_detector') then
								if Duration.Value > 0 then
									task.wait(Duration.Value)
								end
	
								if (localPosition - v.Part.Position).Magnitude <= Range.Value then
									if Animation.Enabled then
										bedwars.GameAnimationUtil:playAnimation(lplr.Character, bedwars.AnimationType.SHOVEL_DIG)
										bedwars.SoundManager:playSound(bedwars.SoundList.SNAP_TRAP_CONSUME_MARK)
									end
									bedwars.Client:Get('CollectCollectableEntity'):SendToServer({
										id = v:GetAttribute('Id')
									})
									Delay[v] = tick() + 1
								end
							end
						end
					end
					task.wait(0.1)
				until not AutoMetal.Enabled
			end
		end,
		Tooltip = 'Automatically uses the metal kit'
	})
	
	Limit = AutoMetal:CreateToggle({Name = 'Limit to item'})
	StreamerMode = AutoMetal:CreateToggle({
		Name = 'Streamer mode',
		Function = function(call)
			pcall(function()
				Duration.Object.Visible = not call
				Range.Object.Visible = not call
				Animation.Object.Visible = not call
			end)
		end,
		Tooltip = 'Actually does the metal prompt thing for you'
	})
	Animation = AutoMetal:CreateToggle({
		Name = 'Animation',
		Default = true,
		Tooltip = 'Plays the metal collect animation'
	})
	Range = AutoMetal:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 20,
		Default = Legit,
		Suffix = function(val)
			return val > 1 and 'studs' or 'stud'
		end
	})
	AutoMetal:CreateButton({
		Name = 'Sync to legit range',
		Function = function()
			Range:SetValue(Legit)
		end
	})
	Duration = AutoMetal:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 1,
		Suffix = function(val)
			return val > 1 and 'secs' or 'sec'
		end,
		Default = 0.2,
		Decimal = 5
	})
end)

run(function()
	local AutoMiner
	local Delay
	local Animation
	local Range
	
	local Legit = (bedwars.MinerController and bedwars.MinerController.setupMinerPrompts and getFunctionRange(bedwars.MinerController.setupMinerPrompts)) or 0
	
	AutoMiner = vape.Categories.Kits:CreateModule({
	    Name = 'AutoMiner',
	    Function = function(callback)
	        if callback then
	            local souls = collection('petrified-player', AutoMiner)
	            local cooldown = 0
	            repeat
	                if entitylib.isAlive and (tick() - cooldown) >= Delay.Value then
	                    local localPosition = entitylib.character.RootPart.Position
	                    for _, v in souls do
	                    	local soulPos = v.PrimaryPart and v.PrimaryPart.Position or (v:IsA('BasePart') and v.Position or v:GetPivot().Position)
	                        if (localPosition - soulPos).Magnitude <= Range.Value then
	                            bedwars.GameAnimationUtil:playAnimation(lplr.Character, bedwars.AnimationType.MINER_MINE_STONE)
	                            task.delay(Delay.Value, function()
	                                if AutoMiner.Enabled and v.Parent then
	                                    bedwars.Client:Get('DestroyPetrifiedPlayer'):SendToServer({
	                                        petrifyId = v:GetAttribute('Id')
	                                    })
	                                end
	                            end)
	                            cooldown = tick()
	                            break
	                        end
	                    end
	                end
	                task.wait(0.1)
	            until not AutoMiner.Enabled
	        end
	    end
	})
	
	Range = AutoMiner:CreateSlider({
	    Name = 'Range',
	    Min = 1,
	    Max = 30,
	    Default = 12,
	    Suffix = function(val)
	        return val <= 1 and 'stud' or 'studs'
	    end
	})
	AutoMiner:CreateButton({
		Name = 'Sync to legit range',
		Function = function()
			Range:SetValue(Legit)
		end
	})
	Delay = AutoMiner:CreateSlider({
	    Name = 'Delay',
	    Min = 0,
	    Max = 2,
	    Default = 0.1,
	    Suffix = 'seconds',
	    Decimal = 10
	})
	Animation = AutoMiner:CreateToggle({Name = 'Animation', Default = true})
	
end)

run(function()
	local AutoNoelle
	local Notify
	local FrostySlime
	local HealSlime
	local StickySlime
	local VoidSlime
	local Limit
	
	local function getSlimes()
		local slimes = {}
		local folder = workspace:FindFirstChild('SlimeModelFolder')
		if not folder then return {} end
		for _, v in folder:GetChildren() do
			local data = v:FindFirstChild('SlimeData')
			data = data and data.Value or nil
	
			if data and data.Tamer.Value == lplr.UserId then
				table.insert(slimes, {
					Data = data, 
					RootPart = v, 
					Name = v.Name:gsub(`_{lplr.Name}`, ''):gsub('Slime', ' Slime')
				})
			end
		end
		return slimes
	end
	
	local function getPlayer(name)
		for _, v in playersService:GetPlayers() do
			if (`{v.DisplayName} ({v.Name})`) == name then
				return v
			end
		end
		return
	end
	
	AutoNoelle = vape.Categories.Kits:CreateModule({
		Name = 'AutoNoelle',
		Function = function(call)
			if call then
				repeat
					if entitylib.isAlive and (not Limit.Enabled or store.hand.tool and store.hand.tool.Name == 'slime_tamer_flute') then
						local slimes = getSlimes()
	
						for _, v in slimes do
							local dropdown = AutoNoelle.Options[`{v.Name} Target`]
							if dropdown then
								local player = getPlayer(dropdown.Value)
								if player and v.Data.Following.Value ~= player.UserId then
									bedwars.Client:Get('RequestMoveSlime'):CallServerAsync({
										slimeId = v.Data:GetAttribute('Id'),
										targetPlayerUserId = player.UserId,
									}):andThen(function(suc)
										if suc then
											v.Data.Following.Value = player.UserId
											if Notify.Enabled then
												notif('AutoNoelle', `Directed {v.Name} to {player.DisplayName} ({player.Name})`, 5, 'info')
											end
										end
									end)
								end
							end
						end
					end
					task.wait(0.5)
				until not AutoNoelle.Enabled
			end
		end,
		Tooltip = 'Automatically directs the slimes to the selected player\'s'
	})
	
	local friends = { 'None' }
	
	local function addConnection(plr)
		if plr:GetAttribute('Team') == lplr:GetAttribute('Team') then
			table.insert(friends, `{plr.DisplayName} ({plr.Name})`)
			FrostySlime:Change(friends)
			HealSlime:Change(friends)
			StickySlime:Change(friends)
			VoidSlime:Change(friends)
		end
	
		vape:Clean(plr:GetAttributeChangedSignal('Team'):Connect(function()
			if plr:GetAttribute('Team') == lplr:GetAttribute('Team') then
				table.insert(friends, `{plr.DisplayName} ({plr.Name})`)
				FrostySlime:Change(friends)
				HealSlime:Change(friends)
				StickySlime:Change(friends)
				VoidSlime:Change(friends)
			end
		end))
	end
	
	Notify = AutoNoelle:CreateToggle({ Name = 'Notify on direct' })
	Limit = AutoNoelle:CreateToggle({ Name = 'Limit to item' })
	FrostySlime = AutoNoelle:CreateDropdown({
		Name = 'Frosty Slime Target',
		List = {},
		Tooltip = 'Player to direct frost slimes to',
	})
	HealSlime = AutoNoelle:CreateDropdown({
		Name = 'Heal Slime Target',
		List = {},
		Tooltip = 'Player to direct heal slimes to',
	})
	StickySlime = AutoNoelle:CreateDropdown({
		Name = 'Sticky Slime Target',
		List = {},
		Tooltip = 'Player to direct sticky slimes to',
	})
	VoidSlime = AutoNoelle:CreateDropdown({
		Name = 'Void Slime Target',
		List = {},
		Tooltip = 'Player to direct void slimes to',
	})
	
	for _, v in playersService:GetPlayers() do
		addConnection(v)
	end
	vape:Clean(playersService.PlayerAdded:Connect(addConnection))
end)

run(function()
	local AutoNyx
	local Targets
	
	AutoNyx = vape.Categories.Kits:CreateModule({
		Name = 'AutoNyx',
		Function = function(call)
			if call then
				AutoNyx:Clean(vapeEvents.EntityDamageEvent.Event:Connect(function(damageTable)
					if damageTable.damageType == 0 and damageTable.fromEntity and damageTable.fromEntity.Name == lplr.Name and entitylib.EntityPosition({
						Range = 14.4,
						Part = 'RootPart',
						Players = Targets.Players.Enabled,
						NPCs = Targets.NPCs.Enabled,
					}) and bedwars.AbilityController:canUseAbility('midnight') then
						bedwars.AbilityController:useAbility('midnight')
					end
				end))
			end
		end,
		Tooltip = 'Automatically uses the "midnight" ability when meleeing a target'
	})
	
	Targets = AutoNyx:CreateTargets({
		Players = true,
		NPCs = false
	})
end)

run(function()
	local AutoPyro
	
	local list = {'Range', 'Heat', 'Power'}
	
	AutoPyro = vape.Categories.Kits:CreateModule({
		Name = 'AutoPyro',
		Function = function(callback)
			if callback then
				repeat
					local flamethrower = getItem('flamethrower')
					if flamethrower then
						for _, v in list do
							if not AutoPyro.Options['Buy ' .. v].Enabled then
								table.remove(list, table.find(list, v))
							end
						end
	
						for _, v in list do
							v = v:lower()
							local value = flamethrower.tool:GetAttribute(v) or -1
							if value < 3 then
								local nextUpgrade = bedwars.PyroUpgradeMeta and bedwars.PyroUpgradeMeta[v].tiers[value + 2]
								if nextUpgrade then
									local currency = getItem(nextUpgrade.currency)
									if currency and currency.amount >= nextUpgrade.price then
										bedwars.Client:Get('UpgradeFlamethrower'):CallServer(v)
										task.wait(0.1)
									end
								end
							end
						end
					end
					task.wait(0.1)
				until not AutoPyro.Enabled
			end
		end,
		Tooltip = 'Automatically upgrades flamethrower'
	})
	
	for _, i in list do
		AutoPyro:CreateToggle({
			Name = 'Buy ' .. i,
			Default = true
		})
	end
end)

run(function()
	local AutoRamil
	local Range
	local Sorts
	local Targets
	local UseTornando
	local TonradoRange
	
	AutoRamil = vape.Categories.Kits:CreateModule({
		Name = 'AutoRamil',
		Function = function(callback)
			if callback then
				repeat
					if entitylib.isAlive and store.equippedKit == 'airbender' then
						local localPosition = entitylib.character.RootPart.Position
						local ent = entitylib.EntityPosition({
							Origin = localPosition,
							Range = (UseTornando.Enabled and TonradoRange.Value > Range.Value and TonradoRange.Value or Range.Value),
							Wallcheck = Targets.Walls.Enabled,
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Sort = sortmethods[Sorts.Value],
						})
	
						if ent then
							if (localPosition - ent.RootPart.Position).Magnitude <= Range.Value and bedwars.AbilityController:canUseAbility('airbender_tornado') then
								bedwars.AbilityController:useAbility('airbender_tornado')
							end
	
							if UseTornando.Enabled and (localPosition - ent.RootPart.Position).Magnitude <= TonradoRange.Value and bedwars.AbilityController:canUseAbility('airbender_moving_tornado') then
								bedwars.AbilityController:useAbility('airbender_moving_tornado')
							end
						end
					end
					task.wait()
				until not AutoRamil.Enabled
			end
		end,
		Tooltip = 'Automatically use ramil abilities on certain conditions.'
	})
	
	Targets = AutoRamil:CreateTargets({
		Players = true,
		NPCs = false
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	Sorts = AutoRamil:CreateDropdown({
		Name = 'Target Mode',
		List = methods,
		Default = 'Distance'
	})
	Range = AutoRamil:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 25,
		Default = 25,
		Suffix = function(val)
			return val >= 1 and 'studs' or 'stud'
		end
	})
	UseTornando = AutoRamil:CreateToggle({
		Name = 'Use Moving Tornado',
		Function = function(call)
			pcall(function()
				TonradoRange.Object.Visible = call
			end)
		end
	})
	TonradoRange = AutoRamil:CreateSlider({
		Name = 'Tornado Range',
		Min = 1,
		Max = 35,
		Default = 25,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val >= 1 and 'studs' or 'stud'
		end
	})
end)

run(function()
	local AutoSheep
	local Delay
	local Range
	
	local tameSheep = {SendToServer = function(self, ...) end}
	pcall(function()
		tameSheep = bedwars.Client:GetNamespace('SheepHerder'):Get('TameSheep')
	end)
	
	AutoSheep = vape.Categories.Minigames:CreateModule({
		Name = 'AutoSheepHerder',
		Function = function(callback)
			if callback then
				repeat
					if entitylib.isAlive then
						local localPosition = entitylib.character.RootPart.Position
						local model = workspace:FindFirstChild('SheepModel') or workspace
	
						for _, v in model:GetChildren() do
							if v.PrimaryPart and (localPosition - v.PrimaryPart.Position).Magnitude <= Range.Value then
								if Delay.Value > 0 then
									task.wait(Delay.Value)
								end
								tameSheep:SendToServer(v.SheepData.Value)
							end
						end
					end
					task.wait(0.1)
				until not AutoSheep.Enabled
			end
		end,
		Tooltip = 'Automatically tames sheep within range.'
	})
	
	Range = AutoSheep:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 20,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end,
		Default = 20
	})
	Delay = AutoSheep:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 1,
		Default = 0.1,
		Decimal = 100
	})
end)

run(function()
	local AutoStar
	local Streamer
	local Range
	local Animation
	local Delay
	
	AutoStar = vape.Categories.Kits:CreateModule({
		Name = 'AutoStarCollector',
		Function = function(callback)
			if callback then
				AutoStar:Clean(proximityPromptService.PromptShown:Connect(function(prompt)
					if Streamer.Enabled then
						if prompt.Name == 'stars_ProximityPrompt' then
							task.wait(0.1)
							prompt:InputHoldBegin()
						end
					end
				end))
	
				repeat
					if not Streamer.Enabled and entitylib.isAlive then
						local localPosition = entitylib.character.RootPart.Position
						for i, v in collectionService:GetTagged('stars') do
							if tick() > (Delay[v] or 0) and v.PrimaryPart and (localPosition - v.PrimaryPart.Position).Magnitude <= Range.Value then
								if Delay.Value > 0 then
									task.wait(Delay.Value)
								end
	
								if (localPosition - v.PrimaryPart.Position).Magnitude <= Range.Value then
									if Animation.Enabled then
										bedwars.GameAnimationUtil:playAnimation(lplr.Character, bedwars.AnimationType.PUNCH)
										bedwars.ViewmodelController:playAnimation(bedwars.AnimationType.FP_USE_ITEM)
									end
									bedwars.StarCollectorController:collectEntity(lplr, v, v.Name)
									Delay[v] = tick() + 1
								end
							end
						end
					end
					task.wait(0.1)
				until not AutoStar.Enabled
			end
		end,
		Tooltip = 'Automatically collects stars'
	})
	
	Streamer = AutoStar:CreateToggle({
		Name = 'Streamer mode',
		Function = function(call)
			pcall(function()
				Delay.Object.Visible = not call
				Range.Object.Visible = not call
				Animation.Object.Visible = not call
			end)
		end,
		Tooltip = 'Useful for when ur screensharing'
	})
	Animation = AutoStar:CreateToggle({
		Name = 'Animation',
		Default = true,
		Tooltip = 'Plays the collect animation'
	})
	Range = AutoStar:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 20,
		Default = 12,
		Suffix = function(val)
			return val > 1 and 'studs' or 'stud'
		end
	})
	Delay = AutoStar:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 1,
		Suffix = function(val)
			return val > 1 and 'secs' or 'sec'
		end,
		Default = 0.2,
		Decimal = 100
	})
end)

run(function()
	local AutoTaliyah
	local Smart
	local Sell
	local SellAt
	local Buy
	local BuyAt
	local MaxEggs
	local KeepIron
	local KeepEmerald
	local Nests
	local Plant
	local Harvest
	local Fight
	local Reserve
	local Advice
	local Timers
	local label

	local home
	local bedBroken = false
	local started
	local history = {}
	local planted = {}
	-- Every egg of yours in the world, planted by hand or by us, and when it went down
	local myEggs = {}
	-- Real growth time. The server picks 50-60s once per match, so learn it from the first egg
	local growTime = 60
	local priceChangedAt
	local priceGap
	local plantFails = 0
	local stillSince = 0
	local soldCount = 0
	local earned = {iron = 0, emerald = 0}
	local lastNotif = {}
	local harvested = setmetatable({}, {__mode = 'k'})
	local ownedNests = {}
	local retryNest = 0
	local purchasing = false
	local purchaseStarted = 0
	local nextPurchase = 0

	local nests = {
		{item = 'iron_chicken_nest', name = 'Iron Nest', currency = 'iron', price = 60},
		{item = 'diamond_chicken_nest', name = 'Diamond Nest', currency = 'emerald', price = 2},
		{item = 'emerald_chicken_nest', name = 'Emerald Nest', currency = 'emerald', price = 4},
		{item = 'void_chicken_incubator', name = 'Void Incubator', currency = 'emerald', price = 6}
	}

	local function getAmount(itemType)
		local total = 0
		for _, item in store.inventory.inventory.items do
			if item.itemType == itemType then
				total += item.amount or 1
			end
		end
		return total
	end

	-- Same defaults the game uses before the first price change
	local function getPrice()
		return workspace:GetAttribute('ChickenPrice') or 30, workspace:GetAttribute('ChickenCurrency') or 'iron'
	end

	-- The game turns every 100 points of price into 1 emerald
	local function getWorth()
		local price, currency = getPrice()
		return currency == 'emerald' and price * 100 or price
	end

	-- Best rules from simulating the game's price formula: fill up on eggs, sell only near the top
	local function sellAt()
		return Smart.Enabled and 0.8 or SellAt.Value / 100
	end

	local function buyAt()
		return Smart.Enabled and 0.6 or BuyAt.Value / 100
	end

	local function maxEggs()
		return Smart.Enabled and 20 or MaxEggs.Value
	end

	local function tell(key, text)
		if os.clock() - (lastNotif[key] or -100) > 25 then
			lastNotif[key] = os.clock()
			notif('AutoTaliyah', text, 6)
		end
	end

	local function recordPrice()
		if priceChangedAt then
			-- Keep the shortest gap seen: a price that rolls the same number twice looks like a long gap
			local gap = os.clock() - priceChangedAt
			if gap > 2 then
				priceGap = math.min(priceGap or gap, gap)
			end
		end
		priceChangedAt = os.clock()
		table.insert(history, getWorth())
		if #history > 30 then
			table.remove(history, 1)
		end
	end

	-- 0 = as cheap as it gets right now, 1 = as high as it gets. The game rolls prices in a range
	-- that grows as the match goes on, and the highest price seen shows how far it has grown.
	-- Returns nil while there are too few prices to tell.
	local function getRating()
		local worth, highest = getWorth(), 0
		for _, v in history do
			highest = math.max(highest, v)
		end
		highest = math.max(highest, worth)
		if highest > 39 and #history < 3 then
			return nil
		end
		local step = math.clamp(math.ceil((highest - 39) / 50), 0, 40)
		local base = 14 + 10 * step
		local low = base / 2
		local high = base + math.min(25 + 40 * step, 1200)
		return math.clamp((worth - low) / (high - low), 0, 1)
	end

	local function getShopId()
		local position = entitylib.character.RootPart.Position
		for _, v in store.shop do
			if v.Shop and v.Id and v.RootPart and (v.RootPart.Position - position).Magnitude <= 20 then
				return v.Id
			end
		end
	end

	-- The shop takes the item's name now; the old version sent the whole item table
	local function purchase(itemType, shopId, callback)
		if purchasing and os.clock() - purchaseStarted > 4 then
			purchasing = false
		end
		if purchasing or os.clock() < nextPurchase then return end
		purchasing = true
		purchaseStarted = os.clock()
		local function done(success)
			purchasing = false
			nextPurchase = os.clock() + 0.25
			if callback then
				callback(success)
			end
		end
		local ok, promise = pcall(function()
			return bedwars.Client:Get('BedwarsPurchaseItem'):CallServerAsync({
				itemType = itemType,
				shopId = shopId
			})
		end)
		if ok and promise then
			promise:andThen(function(success)
				done(success and true or false)
			end):catch(function()
				done(false)
			end)
		else
			done(false)
		end
	end

	local function nextNest()
		for _, nest in nests do
			local bought = ownedNests[nest.item]
			pcall(function()
				bought = bought or bedwars.BedwarsShopController.alreadyPurchasedMap[nest.item]
			end)
			if not bought then
				return nest
			end
		end
	end

	local function keepFor(currency)
		return currency == 'emerald' and KeepEmerald.Value or KeepIron.Value
	end

	local function findHome()
		local team = lplr:GetAttribute('Team')
		if not team then return end
		for _, bed in collectionService:GetTagged('bed') do
			if bed:GetAttribute('Team'..team..'NoBreak') then
				home = bed.Position
				return
			end
		end
	end

	local function isHome(position)
		return home and (position - home).Magnitude <= 60
	end

	local function trackEgg(block)
		if block.Name ~= 'chicken_egg_block' or myEggs[block] then return end
		task.defer(function()
			-- The owner can be set just after the block shows up
			if block:GetAttribute('PlacedByUserId') == nil then
				task.wait(0.3)
			end
			if AutoTaliyah.Enabled and block.Parent and block:GetAttribute('PlacedByUserId') == lplr.UserId then
				myEggs[block] = {Placed = os.clock()}
				plantFails = 0
			end
		end)
	end

	local function removeEgg(block)
		local egg = myEggs[block]
		if egg then
			if egg.Gui then
				egg.Gui:Destroy()
			end
			myEggs[block] = nil
		end
	end

	-- Returns how many are still growing and the seconds until the next one is done
	local function countGrowing(ready)
		local count, soonest = 0, nil
		for block, egg in myEggs do
			if not block.Parent then
				removeEgg(block)
				continue
			end
			if not table.find(ready, block) then
				count += 1
				if not egg.Old then
					local left = math.max(growTime - (os.clock() - egg.Placed), 0)
					soonest = math.min(soonest or left, left)
				end
			end
		end
		return count, soonest
	end

	local function updateTimers(ready)
		for block, egg in myEggs do
			if not Timers.Enabled then
				if egg.Gui then
					egg.Gui:Destroy()
					egg.Gui = nil
				end
				continue
			end
			if not egg.Gui then
				egg.Gui = Instance.new('BillboardGui')
				egg.Gui.Size = UDim2.fromOffset(70, 22)
				egg.Gui.StudsOffsetWorldSpace = Vector3.new(0, 2.5, 0)
				egg.Gui.AlwaysOnTop = true
				egg.Gui.Adornee = block
				local text = Instance.new('TextLabel')
				text.Name = 'Timer'
				text.Size = UDim2.fromScale(1, 1)
				text.BackgroundTransparency = 1
				text.Font = Enum.Font.GothamBold
				text.TextSize = 14
				text.TextStrokeTransparency = 0.3
				text.Parent = egg.Gui
				egg.Gui.Parent = vape.gui
			end
			local done = table.find(ready, block)
			egg.Gui.Timer.Text = done and 'READY' or egg.Old and '...' or math.ceil(math.max(growTime - (os.clock() - egg.Placed), 0))..'s'
			egg.Gui.Timer.TextColor3 = done and Color3.fromRGB(90, 255, 120) or Color3.new(1, 1, 1)
		end
	end

	-- An enemy next to your bed while you are away
	local function isRaided(position)
		if not home or (position - home).Magnitude < 50 then return false end
		for _, v in entitylib.List do
			if v.Player and v.Targetable and v.RootPart and (v.RootPart.Position - home).Magnitude < 35 then
				return true
			end
		end
		return false
	end

	-- Flat spot in reach, closest to your bed so eggs stay behind the defense. Never your own spot,
	-- the blocks right around the bed, or another egg. In harvest range (10), so standing still does it all
	local function findSpot()
		local position = entitylib.character.RootPart.Position
		local best, bestDistance
		for x = -4, 4 do
			for z = -4, 4 do
				if math.abs(x) <= 1 and math.abs(z) <= 1 then continue end
				for y = -2, 1 do
					local spot = roundPos(position + Vector3.new(x * 3, y * 3, z * 3))
					local distance = (spot - position).Magnitude
					local bedDistance = (spot - home).Magnitude
					if distance > 9.5 or bedDistance < 7 or os.clock() - (planted[spot] or -100) < 5 or (bestDistance and bedDistance >= bestDistance) then continue end
					local under = getPlacedBlock(spot - Vector3.new(0, 3, 0))
					if not under or under.Name == 'bed' or under.Name == 'chicken_egg_block' then continue end
					if getPlacedBlock(spot) or getPlacedBlock(spot + Vector3.new(0, 3, 0)) then continue end
					best, bestDistance = spot, bedDistance
				end
			end
		end
		return best
	end

	local function plantEgg()
		local spot = findSpot()
		if not spot then return end
		planted[spot] = os.clock()
		plantFails += 1
		-- Only take the egg out if planting without holding it isn't getting through
		if plantFails > 4 then
			local egg = getItem('chicken_egg')
			if egg and egg.tool then
				switchItem(egg.tool, 0.1)
			end
		end
		store.blockPlacer.blockType = 'chicken_egg_block'
		task.spawn(function()
			pcall(function()
				store.blockPlacer:placeBlock(bedwars.BlockController:getBlockPosition(spot))
			end)
		end)
	end

	local function getReady()
		local list = {}
		for _, v in collectionService:GetTagged('HarvestableCrop') do
			if v.Name == 'chicken_egg_block' and v:GetAttribute('PlacedByUserId') == lplr.UserId then
				table.insert(list, v)
			end
		end
		return list
	end

	-- Same arm move and chicken sound the game plays when you harvest by hand
	local function playGrab()
		pcall(function()
			bedwars.GameAnimationUtil:playAnimation(lplr, bedwars.AnimationType.PUNCH)
		end)
		pcall(function()
			-- First person hides your body, so move the hand you can see too
			bedwars.ViewmodelController:playAnimation(bedwars.AnimationType.FP_USE_ITEM)
		end)
		pcall(function()
			require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out).AudioManager:playAudio(bedwars.SoundList.CHICKEN_ATTACK_1)
		end)
	end

	local function countFighting()
		local count = 0
		for _, v in collectionService:GetTagged('Monster') do
			if v:GetAttribute('PlacedByUserId') == lplr.UserId then
				count += 1
			end
		end
		return count
	end

	-- What to do right now, most important first (written for ranked squads)
	local function getAdvice(state)
		if state.enemy then
			if state.health < 0.4 then
				return 'LOW HP: back off to your team'
			end
			return state.fighting < 4 and state.chickens > 0 and 'ENEMY CLOSE: fight next to your chickens' or 'ENEMY CLOSE: fight with your team'
		end
		if state.raided and not bedBroken then
			return 'ENEMY AT YOUR BASE: go back, save the bed and eggs'
		end
		if bedBroken then
			if state.chickens > 0 then
				return 'BED GONE: go sell all '..state.chickens..' chickens, buy armor'
			end
			return 'BED GONE: stay with your team, do not fight alone'
		end
		if state.ready > 0 then
			return state.ready..' EGGS READY: walk next to them at base'
		end
		if state.chickens > 0 and state.rating and state.rating >= sellAt() then
			return state.shop and 'PRICE HIGH: stay here, selling' or 'PRICE HIGH: run to the shop, sell '..state.chickens
		end
		if state.eggs > 0 then
			return state.home and 'Stand on open ground here, planting eggs' or 'Go back to base to plant '..state.eggs..' eggs'
		end
		if state.elapsed < 60 then
			return 'START: get iron, help cover the bed with wool'
		end
		if state.rating and state.rating <= buyAt() and state.growing < maxEggs() then
			return state.shop and 'EGGS CHEAP: stay here, buying' or 'EGGS CHEAP: go to the shop and buy'
		end
		if state.nest and getAmount(state.nest.currency) >= state.nest.price then
			return 'Buy the '..state.nest.name..' ('..state.nest.price..' '..state.nest.currency..') at the shop'
		end
		if state.chickens >= 6 then
			return 'HOLD: put chickens in your personal chest so you do not lose them'
		end
		if state.soonest and state.soonest < 15 then
			return 'Egg ready in '..math.ceil(state.soonest)..'s, head to base'
		end
		if state.elapsed < 300 then
			return 'Guard base while eggs grow, teammates get diamonds and emeralds'
		end
		return 'Get emeralds with a teammate, be back when eggs are ready'
	end

	AutoTaliyah = vape.Categories.Kits:CreateModule({
		Name = 'AutoTaliyah',
		Tooltip = 'Buys eggs when cheap, plants and harvests them, sells chickens when the price is high and tells you what to do next',
		Function = function(callback)
			if callback then
				table.clear(history)
				recordPrice()
				-- Turned on partway through a price, so don't time this first one
				priceChangedAt = nil
				AutoTaliyah:Clean(workspace:GetAttributeChangedSignal('ChickenPrice'):Connect(recordPrice))
				AutoTaliyah:Clean(vapeEvents.BedwarsBedBreak.Event:Connect(function(bedTable)
					if bedTable.brokenBedTeam and tostring(bedTable.brokenBedTeam.id) == tostring(lplr:GetAttribute('Team')) then
						bedBroken = true
					end
				end))

				for _, tag in {'block', 'HarvestableCrop'} do
					AutoTaliyah:Clean(collectionService:GetInstanceAddedSignal(tag):Connect(function(block)
						trackEgg(block)
						-- Turned ready: remember how long it really took
						local egg = tag == 'HarvestableCrop' and myEggs[block]
						if egg and not egg.Old then
							local took = os.clock() - egg.Placed
							if took > 45 and took < 65 then
								growTime = took
							end
						end
					end))
				end
				for _, block in store.blocks do
					if block.Name == 'chicken_egg_block' and block:GetAttribute('PlacedByUserId') == lplr.UserId then
						-- Planted before we turned on, so its timer is unknown
						myEggs[block] = {Placed = os.clock(), Old = true}
					end
				end

				label = Instance.new('TextLabel')
				label.Size = UDim2.fromOffset(350, 92)
				label.Position = UDim2.new(0.5, -175, 0, 90)
				label.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
				label.BackgroundTransparency = 0.25
				label.TextColor3 = Color3.new(1, 1, 1)
				label.Font = Enum.Font.GothamMedium
				label.TextSize = 14
				label.TextWrapped = true
				label.Text = ''
				label.Visible = false
				label.Parent = vape.gui
				local corner = Instance.new('UICorner')
				corner.CornerRadius = UDim.new(0, 8)
				corner.Parent = label
				pcall(function()
					-- Lets you drag the box while your mouse is free
					Instance.new('UIDragDetector').Parent = label
				end)
				AutoTaliyah:Clean(label)

				repeat
					local active = entitylib.isAlive and store.equippedKit == 'taliyah' and store.matchState == 1
					if active then
						local ok, err = pcall(function()
							started = started or os.clock()
							if not home then
								findHome()
							end
							local position = entitylib.character.RootPart.Position
							local humanoid = entitylib.character.Humanoid
							local price, currency = getPrice()
							local rating = getRating()
							local eggs, chickens = getAmount('chicken_egg'), getAmount('chicken_deploy')
							local ready = getReady()
							local growing, soonest = countGrowing(ready)
							local raided = isRaided(position)
							local fighting = countFighting()
							local shopId = getShopId()
							local nest = nextNest()
							local enemy = entitylib.EntityPosition({Range = 35, Part = 'RootPart', Players = true})
							local health = humanoid.Health / math.max(humanoid.MaxHealth, 1)

							-- KillauraV2's Fast hits throws chickens too; only let it when it's worth it
							store.keepChickens = not (Fight.Enabled and enemy and fighting < 4 and (chickens > Reserve.Value or health < 0.4))

							updateTimers(ready)
							if humanoid.MoveDirection.Magnitude > 0.1 then
								stillSince = os.clock()
							end
							if raided and growing + #ready > 0 then
								tell('raid', 'Enemy at your base! Your eggs and bed are in danger')
							end
							if chickens > 0 and rating and rating >= sellAt() and not shopId then
								tell('sell', 'Price is HIGH ('..price..' '..currency..'). Go sell '..chickens..' chickens')
							end
							if #ready > 0 and not isHome(position) then
								tell('ready', #ready..' eggs are ready at base')
							end

							if Harvest.Enabled then
								for _, v in ready do
									if (v.Position - position).Magnitude <= 10 and os.clock() - (harvested[v] or 0) > 1 then
										harvested[v] = os.clock()
										task.spawn(function()
											playGrab()
											pcall(function()
												bedwars.Client:Get(remotes.HarvestCrop):CallServer({
													position = bedwars.BlockController:getBlockPosition(v.Position)
												})
											end)
										end)
									end
								end
							end

							-- Waits until you stand still, so it doesn't drop eggs while you run around
							if Plant.Enabled and eggs > 0 and not enemy and not bedBroken and isHome(position) and os.clock() - stillSince > 0.5 then
								plantEgg()
							end

							if shopId then
								local canSell = chickens > 0 and (bedBroken or rating and rating >= sellAt())
								-- The Iron Nest barely helps by itself, so wait until the Diamond one is in reach
								local nestReady = nest and (nest.item ~= 'iron_chicken_nest' or getAmount('emerald') >= 2 or os.clock() - started > 240)
								-- The last two cost a lot; keep the same again for eggs or they leave you broke
								if nest and nest.price >= 4 and nest.currency == 'emerald' and getAmount('emerald') < nest.price * 2 then
									nestReady = false
								end
								local wantEggs = not bedBroken and rating and rating <= buyAt() and eggs + growing < maxEggs()
								if Sell.Enabled and canSell then
									purchase('chicken_shop_item', shopId, function(success)
										if success then
											soldCount += 1
											earned[currency] = (earned[currency] or 0) + price
										end
									end)
								elseif Nests.Enabled and nestReady and not bedBroken and os.clock() > retryNest and getAmount(nest.currency) - keepFor(nest.currency) >= nest.price then
									purchase(nest.item, shopId, function(success)
										if success then
											ownedNests[nest.item] = true
											pcall(function()
												bedwars.Store:dispatch({
													type = 'BedwarsAddItemPurchased',
													itemType = nest.item
												})
											end)
											notif('AutoTaliyah', 'Bought '..nest.name, 4)
										else
											retryNest = os.clock() + 10
										end
									end)
								elseif Buy.Enabled and wantEggs and getAmount(currency) - keepFor(currency) >= price then
									purchase('chicken_egg', shopId)
								end
							end

							label.Visible = Advice.Enabled
							if Advice.Enabled then
								local verdict = not rating and 'learning prices' or rating >= sellAt() and 'SELL' or rating <= buyAt() and 'BUY' or 'WAIT'
								local nextPrice = priceGap and #history >= 3 and math.ceil(math.max(priceGap - (os.clock() - priceChangedAt), 0))
								label.Text = getAdvice({
									enemy = enemy,
									health = health,
									fighting = fighting,
									chickens = chickens,
									eggs = eggs,
									growing = growing,
									soonest = soonest,
									raided = raided,
									ready = #ready,
									rating = rating,
									shop = shopId,
									home = isHome(position),
									nest = nest,
									elapsed = os.clock() - started
								})..'\n1 chicken = '..price..' '..currency..' ('..verdict..')'..(nextPrice and '  new price in ~'..nextPrice..'s' or '')..'\nEggs '..eggs..'  Growing '..growing..'  Ready '..#ready..'  Chickens '..chickens..'\nSold '..soldCount..' for '..earned.emerald..' emerald, '..earned.iron..' iron'
							end
						end)
						if not ok and shared.VapeDeveloper then
							warn('[AutoTaliyah] '..tostring(err))
						end
					else
						label.Visible = false
						store.keepChickens = nil
					end
					task.wait(0.2)
				until not AutoTaliyah.Enabled
			else
				for block in myEggs do
					removeEgg(block)
				end
				store.keepChickens = nil
			end
		end
	})
	Smart = AutoTaliyah:CreateToggle({
		Name = 'Smart settings',
		Default = true,
		Tooltip = 'Uses the best tested prices (buy below 60%, sell above 80%, up to 20 eggs) and ignores those three sliders. Iron and emeralds to keep still use yours'
	})
	Sell = AutoTaliyah:CreateToggle({
		Name = 'Auto sell',
		Default = true,
		Tooltip = 'Sells chickens when you are near the shop and the price is high'
	})
	SellAt = AutoTaliyah:CreateSlider({
		Name = 'Sell above',
		Min = 0,
		Max = 100,
		Default = 60,
		Suffix = '%',
		Tooltip = '0% is the lowest price possible right now, 100% is the highest'
	})
	Buy = AutoTaliyah:CreateToggle({
		Name = 'Auto buy eggs',
		Default = true,
		Tooltip = 'Buys eggs when you are near the shop and the price is low'
	})
	BuyAt = AutoTaliyah:CreateSlider({
		Name = 'Buy below',
		Min = 0,
		Max = 100,
		Default = 40,
		Suffix = '%'
	})
	MaxEggs = AutoTaliyah:CreateSlider({
		Name = 'Max eggs',
		Min = 1,
		Max = 20,
		Default = 8,
		Tooltip = 'Most eggs to hold and grow at once'
	})
	KeepIron = AutoTaliyah:CreateSlider({
		Name = 'Iron to keep',
		Min = 0,
		Max = 200,
		Default = 40,
		Tooltip = 'Never spends below this, so you can still buy wool and armor'
	})
	KeepEmerald = AutoTaliyah:CreateSlider({
		Name = 'Emeralds to keep',
		Min = 0,
		Max = 40,
		Default = 0
	})
	Nests = AutoTaliyah:CreateToggle({
		Name = 'Auto buy nests',
		Default = true,
		Tooltip = 'Better nests give a bigger chance of twin chickens'
	})
	Plant = AutoTaliyah:CreateToggle({
		Name = 'Auto plant',
		Default = true,
		Tooltip = 'Stand still near your bed and it plants your eggs, as close to the bed as it can reach'
	})
	Harvest = AutoTaliyah:CreateToggle({
		Name = 'Auto harvest',
		Default = true
	})
	Fight = AutoTaliyah:CreateToggle({
		Name = 'Fight with chickens',
		Default = true,
		Tooltip = 'Lets KillauraV2 Fast hits throw spare chickens at enemies. Off keeps them all for selling'
	})
	Reserve = AutoTaliyah:CreateSlider({
		Name = 'Chickens to save',
		Min = 0,
		Max = 20,
		Default = 3,
		Tooltip = 'Never throws below this many, unless you are low on health'
	})
	Timers = AutoTaliyah:CreateToggle({
		Name = 'Egg timers',
		Default = true,
		Tooltip = 'Shows how long each egg has left, through walls'
	})
	Advice = AutoTaliyah:CreateToggle({
		Name = 'Tell me what to do',
		Default = true
	})
end)

run(function()
	local AutoTriton
	local Legit
	local Back
	local BackDelay
	local Limit
	
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true
	rayCheck.FilterType = Enum.RaycastFilterType.Include
	local projectileRemote = {InvokeServer = function(self, ...) end}
	task.spawn(function()
		projectileRemote = bedwars.Client:Get('ProjectileFire').instance
	end)
	
	local function firePearl(pos, spot, item)
		local hotbar, old = getHotbar(item.tool), store.hand
	
		switchItem(item.tool)
		if Legit.Enabled and hotbar then
			hotbarSwitch(hotbar)
		end
	
		local meta = bedwars.ProjectileMeta.harpoon_projectile
		local calc = prediction.SolveTrajectory(pos, meta.launchVelocity, meta.gravitationalAcceleration, spot, Vector3.zero, workspace.Gravity, 0, 0)
		local landed = false
	
		if calc then
			local dir = CFrame.lookAt(pos, calc).LookVector * meta.launchVelocity
			local projectile = bedwars.ProjectileController:createLocalProjectile(meta, 'harpoon_projectile', 'harpoon_projectile', pos, nil, dir, {drawDurationSeconds = 1})
			local res = projectileRemote:InvokeServer(
				item.tool,
				'harpoon_projectile',
				'harpoon_projectile',
				pos,
				pos,
				dir,
				httpService:GenerateGUID(true),
				{ 
	                drawDurationSeconds = 1, 
	                shotId = httpService:GenerateGUID(false) 
	            },
				workspace:GetServerTimeNow() - 0.045
			)
			task.spawn(function()
				local timeout = tick() + 10
				repeat
					task.wait()
				until not AutoTriton.Enabled or not projectile or not projectile.Parent or tick() >= timeout
				landed = true
			end)
			if res then
				pcall(function()
					res.Parent = replicatedStorage
				end)
			end
		else
			landed = true
		end
	
	    repeat
	        task.wait() 
	    until landed or not AutoTriton.Enabled
		if Back.Enabled and old and old.tool then
			task.wait(BackDelay:GetRandomValue())
			switchItem(old.tool)
			if Legit.Enabled and getHotbar(old.tool) then
				hotbarSwitch(getHotbar(old.tool))
			end
		end
	end
	
	local function findNearGround(origin)
		for _, v in {Vector3.new(1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(-1, 0, 0), Vector3.new(0, 0, -1)} do
			for i = 1, 24 do
				local ray = workspace:Raycast((origin.Position + (Vector3.yAxis * 3)) + (v * i), Vector3.new(0, -60, 0), rayCheck)
				if ray then
					return ray.Position
				end
			end
		end
		return nil
	end
	
	AutoTriton = vape.Categories.Kits:CreateModule({
		Name = 'AutoTriton',
		Function = function(callback)
			if callback then
				local check, lasty
				repeat
					if entitylib.isAlive and (not Limit.Enabled or store.hand.tool and store.hand.tool.Name == 'harpoon') then
						local root = entitylib.character.RootPart
						local pearl = getItem('harpoon')
						rayCheck.FilterDescendantsInstances = {store.map}
						rayCheck.CollisionGroup = root.CollisionGroup
	
						if entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air then
							lasty = root.CFrame
						end
	
						if pearl and root.Velocity.Y < -60 and not workspace:Raycast(root.Position, Vector3.new(0, -200, 0), rayCheck) then
							if not check then
								check = true
								local ground = findNearGround(root.CFrame + Vector3.new(0, 40, 0)) or findNearGround(lasty and lasty + Vector3.new(0, 5, 0) or root.CFrame)
								if ground then
									firePearl(root.Position, ground, pearl)
								end
							end
						else
							check = false
						end
					end
					task.wait(0.1)
				until not AutoTriton.Enabled
			end
		end,
		Tooltip = 'Automatically throws triton trident onto nearby ground after\nfalling a certain distance.'
	})
	
	Legit = AutoTriton:CreateToggle({
		Name = 'Legit Switch',
		Tooltip = 'Visualizes the switching clientside',
		Default = true
	})
	Back = AutoTriton:CreateToggle({
		Name = 'Switch back',
		Default = true,
		Function = function(callback)
			if BackDelay then
				BackDelay.Object.Visible = callback
			end
		end,
		Tooltip = 'Switches back to the last slot before pearl'
	})
	BackDelay = AutoTriton:CreateTwoSlider({
		Name = 'Switch Back Delay',
		Min = 0,
		Max = 2,
		DefaultMin = 0.1,
		DefaultMax = 0.2,
		Darker = true
	})
	Limit = AutoTriton:CreateToggle({
		Name = 'Limit to item',
		Tooltip = 'Only throws pearl when holding a pearl'
	})
	
end)

run(function()
	local AutoUma
	local Range
	local Limit
	local Animation
	local AutoSummon
	local HealSpirit
	local AttackSpirit
	local TargetItemDrops
	local Diamond
	local Emerald
	
	local function getAttackData()
		if Limit.Enabled then
			local tool = (store.hand.tool and store.hand.tool.Name == 'spirit_staff') and store.hand.tool or nil
			return tool, tool and getHotbar(tool) or nil
		end
		for i, v in store.inventory.inventory.items do
			if v.itemType == 'spirit_staff' then
				switchItem(v, 0)
				return v, i
			end
		end
		return
	end
	
	local function getDrops(localPosition, ItemDrops)
		local drop, lastmag = nil, Range.Value + 1
		for i, v in ItemDrops do
			if v.Name == 'emerald' and Emerald.Enabled or v.Name == 'diamond' and Diamond.Enabled then
				local magnitude = (localPosition - v.Position).Magnitude
				if magnitude <= lastmag and not entitylib.Wallcheck(localPosition, v.Position, {gameCamera, lplr.Character, v}) then
					drop, lastmag = v, magnitude
				end
			end
		end
		return drop
	end
	
	AutoUma = vape.Categories.Kits:CreateModule({
		Name = 'AutoUma',
		Function = function(call)
			if call then
				local items = collection('ItemDrop', AutoUma)
				repeat
					local staff = getAttackData()
					if staff then
						if TargetItemDrops.Enabled then
							local attackSpirits = (lplr:GetAttribute('ReadySummonedAttackSpirits') or 0)
							local healSpirits = (lplr:GetAttribute('ReadySummonedHealSpirits') or 0)
	
							if AutoSummon.Enabled then
								if AttackSpirit.Enabled and attackSpirits < 1 and getItem('summon_stone') then
									bedwars.AbilityController:useAbility('summon_attack_spirit')
								end
	
								if HealSpirit.Enabled and healSpirits < 1 and getItem('summon_stone') then
									bedwars.AbilityController:useAbility('summon_heal_spirit')
								end
							end
	
							if (healSpirits + attackSpirits) > 0 then
								local localPosition = entitylib.character.RootPart.Position
								local drop = getDrops(localPosition, items)
	
								if drop then
									local shootpos = localPosition + Vector3.new(0, 2, 0)
									local dir = CFrame.lookAt(localPosition, drop.Position + Vector3.new(0, (localPosition - drop.Position).Magnitude / 5, 0)).LookVector * 100
	
									bedwars.Client:Get('ProjectileFire').instance:InvokeServer(
										staff,
										nil,
										attackSpirits > 0 and 'attack_spirit' or 'heal_spirit',
										shootpos,
										localPosition,
										dir,
										httpService:GenerateGUID(),
										{
											drawDurationSeconds = 1,
											shotId = httpService:GenerateGUID(false),
										},
										workspace:GetServerTimeNow() - 0.045
									)
	
									if Animation.Enabled then
										bedwars.GameAnimationUtil:playAnimation(lplr.Character, bedwars.AnimationType.WIZARD_BALL_CAST)
										bedwars.SoundManager:playSound(bedwars.SoundList.SPIRIT_SUMMONER_CHANGE_AFFINITY, {})
									end
	
									task.wait(1.5)
								end
							end
						end
					end
					task.wait(0.1)
				until not AutoUma.Enabled
			end
		end,
		Tooltip = 'Automatically throw spirits at item drops and opponents.'
	})
	
	Range = AutoUma:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 80,
		Default = 50,
		Decimal = 5,
		Suffix = function(val)
			return val >= 2 and 'studs' or 'stud'
		end
	})
	Animation = AutoUma:CreateToggle({
		Name = 'Animation',
		Default = true
	})
	Limit = AutoUma:CreateToggle({
		Name = 'Limit to item',
		Default = true
	})
	AutoSummon = AutoUma:CreateToggle({
		Name = 'Auto Summon',
		Function = function(call)
			pcall(function()
				AttackSpirit.Object.Visible = call
				HealSpirit.Object.Visible = call
			end)
		end,
		Tooltip = 'Automattically summons spirit for you'
	})
	HealSpirit = AutoUma:CreateToggle({
		Name = 'Use heal spirit',
		Default = true,
		Visible = false,
		Darker = true
	})
	AttackSpirit = AutoUma:CreateToggle({
		Name = 'Use attack spirit',
		Default = true,
		Visible = false,
		Darker = true
	})
	TargetItemDrops = AutoUma:CreateToggle({
		Name = 'Target item drops',
		Default = true,
		Function = function(call)
			pcall(function()
				Emerald.Object.Visible = call
				Diamond.Object.Visible = call
			end)
		end
	})
	Emerald = AutoUma:CreateToggle({
		Name = 'Emerald',
		Darker = true,
		Default = true
	})
	Diamond = AutoUma:CreateToggle({
		Name = 'Diamond',
		Darker = true,
		Default = true
	})
end)

run(function()
	local AutoWhisper
	local Heal
	local Threshold
	local Fly
	local Level
	
	AutoWhisper = vape.Categories.Kits:CreateModule({
		Name = 'AutoWhisper',
		Function = function(callback)
			if callback then
				local lowestpoint = math.huge
				repeat
					task.wait()
				until store.matchState ~= 0 or not AutoWhisper.Enabled
				if not AutoWhisper.Enabled then
					return
				end
	
				for _, v in store.blocks do
					local point = (v.Position.Y - (v.Size.Y / 2)) - 50
					if point < lowestpoint then
						lowestpoint = point
					end
				end
	
				repeat
					local liftReady = Fly.Enabled and (workspace:GetServerTimeNow() - (lplr:GetAttribute('OwlLiftReadyTime') or 0)) > 0
					local healReady = Heal.Enabled and (workspace:GetServerTimeNow() - (lplr:GetAttribute('OwlHealReadyTime') or 0)) > 0
	
					if liftReady or healReady then
						for _, v in collectionService:GetTagged('Owl') do
							if v:GetAttribute('Owner') == lplr.UserId then
								local plr = playersService:GetPlayerByUserId(v:GetAttribute('Target'))
								local char = plr and plr.Character
								local root = char and char:FindFirstChild('HumanoidRootPart')
								if char and root then
									if liftReady and root.Velocity.Y < -10 then
										if root.Position.Y < lowestpoint then
											bedwars.AbilityController:useAbility('OWL_LIFT')
										end
									end
									local health = char:GetAttribute('Health')
									local maxHealth = char:GetAttribute('MaxHealth')
									if healReady and (Threshold.Value >= 100 or type(health) == 'number' and type(maxHealth) == 'number' and maxHealth > 0 and (health / maxHealth) <= (Threshold.Value / 100)) then
										bedwars.AbilityController:useAbility('OWL_HEAL')
									end
								end
								break
							end
						end
					end
					task.wait(0.1)
				until not AutoWhisper.Enabled
			end
		end,
		Tooltip = 'Automatically uses whisper abilities'
	})
	
	Heal = AutoWhisper:CreateToggle({
		Name = 'Heal',
		Default = true,
		Function = function(call)
			if Threshold then
				Threshold.Object.Visible = call
			end
		end
	})
	Threshold = AutoWhisper:CreateSlider({
		Name = 'Health',
		Min = 1,
		Max = 100,
		Default = 99,
		Suffix = '%',
		Darker = true
	})
	Fly = AutoWhisper:CreateToggle({
		Name = 'Fly',
		Default = true,
		Function = function(call)
			if Level then
				Level.Object.Visible = call
			end
		end
	})
	Level = AutoWhisper:CreateSlider({
		Name = 'Level',
		Min = 1,
		Max = 100,
		Default = 100,
		Suffix = function(val)
			return val <= 1 and 'stud' or 'studs'
		end
	})
	
end)
run(function()
	local FishermanSpy
	local Teammates
	
	FishermanSpy = vape.Categories.Kits:CreateModule({
		Name = 'FishermanSpy',
		Function = function(call)
			if call then
				FishermanSpy:Clean(bedwars.Client:Get('FishCaught').instance.OnClientEvent:Connect(function(data)
					if data.dropData and data.dropData.drops and data.catchingPlayer then
						local text = {}
						for _, v in data.dropData.drops do
							local itemDisplay = bedwars.ItemMeta[v.itemType] and bedwars.ItemMeta[v.itemType].displayName or v.itemType
							table.insert(text, `{v.amount} {itemDisplay:lower()}{v.amount >= 2 and 's' or ''}`)
						end
	
						if #text > 0 and (not Teammates.Enabled or lplr.Team ~= data.catchingPlayer.Team) then
							notif('FishermanSpy', `{data.catchingPlayer.Name} caught {table.concat(text, ', ')}`, 20, 'info')
						end
					end
				end))
			end
		end
	})
	
	Teammates = FishermanSpy:CreateToggle({
		Name = 'Ignore teammate',
		Default = true
	})
end)

run(function()
	local AutoPickpocket
	local Targets
	local Range
	
	local Legit = (bedwars.MimicController and getFunctionRange(bedwars.MimicController.onKitLocalActivated)) or 25
	local mimicPickPocket
	pcall(function()
		mimicPickPocket = bedwars.Client:Get('MimicBlockPickPocketPlayer')
	end)
	
	AutoPickpocket = vape.Categories.Minigames:CreateModule({
	    Name = 'AutoPickpocket',
	    Function = function(callback)
	        if callback then
	            local list = {}
	            for _, v in {'MIMIC_PICKPOCKET_1', 'MIMIC_PICKPOCKET_2', 'MIMIC_PICKPOCKET_3'} do
	            	local sound = bedwars.SoundList[v]
	            	if sound then
	            		table.insert(list, sound)
	            	end
	            end
	            repeat
	                if entitylib.isAlive then
	                    local localPosition = entitylib.character.RootPart.Position
	                    local plrs = entitylib.AllPosition({
	                        Range = Range.Value,
	                        Origin = localPosition,
	                        Wallcheck = Targets.Walls.Enabled or nil,
	                        Part = 'RootPart',
	                        Players = true,
	                        Sort = sortmethods.Distance
	                    })
	                    for _, v in plrs do
	                        if mimicPickPocket and mimicPickPocket:CallServer(v.Player) then
	                            if #list > 0 then
	                            	bedwars.SoundManager:playSound(list[Random.new(os.clock())(1, #list)], {
	                            		playbackSpeedMultiplier = 1.27,
	                            		position = localPosition
	                            	})
	                            end
	                        end
	                    end
	                end
	                task.wait(0.1)
	            until not AutoPickpocket.Enabled
	        end
	    end,
	    Tooltip = 'Automatically pickpockets with milo kit.'
	})
	
	Targets = AutoPickpocket:CreateTargets({Players = true, Walls = true})
	Range = AutoPickpocket:CreateSlider({
	    Name = 'Range',
	    Min = 1,
	    Max = 30,
	    Default = Legit,
	    Suffix = function(val)
	        return val <= 1 and 'stud' or 'studs'
	    end
	})
	AutoPickpocket:CreateButton({
		Name = 'Sync to legit range',
		Function = function()
			Range:SetValue(Legit)
		end
	})
end)

run(function()
	local TeslaPatch
	local Cover
	local CoverLayers
	local AutoSwitch
	local TeamBreaks
	local Mine
	local Range
	local Layers
	local Delay
	local Blacklist
	local holes = {}
	-- Blocks you or a teammate took out, left alone for a bit when Skip team breaks is on
	local opened = {}
	-- Spots the server kept refusing, skipped for a while
	local refused = {}
	-- Set while a block is in your hand
	local burst
	local nextBurst = 0

	-- Every coil stores who placed it, so enemy coils are never counted
	local function isTeamCoil(coil)
		local owner = coil:GetAttribute('PlacedByUserId')
		if owner == lplr.UserId then
			return Mine.Enabled
		end
		local player = owner and playersService:GetPlayerByUserId(owner)
		local team = lplr:GetAttribute('Team')
		return player ~= nil and team ~= nil and player:GetAttribute('Team') == team
	end

	-- A coil is 2 blocks tall, so measure from whichever half is closer
	local function isNearTeamCoil(cell)
		for _, coil in collectionService:GetTagged('tesla-trap') do
			if isTeamCoil(coil) then
				local offset = cell - bedwars.BlockController:getBlockPosition(coil.Position)
				local side = math.max(math.abs(offset.X), math.abs(offset.Z))
				local height = math.max(-offset.Y, offset.Y - 1, 0)
				if side == 0 and height == 0 then
					return false
				end
				if math.max(side, height) <= math.max(Layers.Value, Cover.Enabled and CoverLayers.Value or 0) then
					return true
				end
			end
		end
		return false
	end

	-- Queues every open spot around both halves of the coil: all 4 sides, the top and underneath.
	-- 1 layer closes it off fully (9 blocks on flat ground), each extra layer wraps around that
	local function queueCover(origin)
		local size = CoverLayers.Value
		for _, coil in collectionService:GetTagged('tesla-trap') do
			if (coil.Position - origin).Magnitude > Range.Value + 12 or not isTeamCoil(coil) then continue end
			local base = bedwars.BlockController:getBlockPosition(coil.Position)
			for x = -size, size do
				for y = -1, size + 1 do
					for z = -size, size do
						local away = math.abs(x) + math.abs(z) + math.max(-y, y - 1, 0)
						if away == 0 or away > size then continue end
						-- Only straight below the coil, so it doesn't dig out a floor under the walls
						if y < 0 and (x ~= 0 or z ~= 0) then continue end
						local cell = base + Vector3.new(x, y, z)
						if holes[cell] or os.clock() - (opened[cell] or -100) < 15 or os.clock() < (refused[cell] or 0) or getPlacedBlock(cell * 3) then continue end
						holes[cell] = {Broken = os.clock(), Tried = 0, Fails = 0, Cover = true}
					end
				end
			end
		end
	end

	-- Strongest plain block you have. Only plain building blocks have greedyMesh; wall builders,
	-- traps and machines don't
	local function getBlock()
		local best, bestHealth
		for _, item in store.inventory.inventory.items do
			local meta = bedwars.ItemMeta[item.itemType]
			local block = meta and meta.block
			if block and block.health and block.greedyMesh and not block.collectionServiceTags and not block.maxPlaced and not table.find(Blacklist.ListEnabled, item.itemType) then
				if not bestHealth or block.health > bestHealth then
					best, bestHealth = item, block.health
				end
			end
		end
		return best
	end

	-- The server takes 300 item swaps a minute in total, so leave plenty for Killaura
	local function canSwap()
		local count = 0
		for _, v in swapTimes do
			if os.clock() - v < 60 then
				count += 1
			end
		end
		return count < 200
	end

	-- Clicking (bow, pearl, sword, breaking) or Killaura fighting: your hand is off limits
	local function isBusy()
		return inputService:IsMouseButtonPressed(0) or store.KillauraTarget ~= nil
	end

	local function selectSlot(slot)
		table.insert(swapTimes, os.clock())
		bedwars.Store:dispatch({
			type = 'InventorySelectHotbarSlot',
			slot = slot
		})
	end

	-- Switches the real hotbar slot when it can. Only swapping the hand makes the game put the old
	-- item back after every placed block
	local function startBurst(item)
		local hand = lplr.Character and lplr.Character:FindFirstChild('HandInvItem')
		if not hand or not item.tool or not canSwap() then return end
		local slot = getHotbar(item.tool)
		burst = {
			Started = os.clock(),
			Tool = item.tool,
			Item = item.itemType,
			Slot = slot,
			OldSlot = store.inventory.hotbarSlot,
			OldTool = hand.Value
		}
		if hand.Value == item.tool then return end
		if slot then
			selectSlot(slot)
			local timeout = os.clock() + 0.3
			repeat
				task.wait(0.05)
			until hand.Value == item.tool or os.clock() > timeout
		else
			switchItem(item.tool, 0.1)
		end
	end

	local function endBurst()
		local old = burst
		burst = nil
		if not old then return end
		nextBurst = os.clock() + 1.5
		if old.OldTool == old.Tool then return end
		if old.Slot then
			-- A different slot now means you picked something yourself, so leave it
			if store.inventory.hotbarSlot == old.Slot and old.OldSlot then
				selectSlot(old.OldSlot)
			end
		else
			local hand = lplr.Character and lplr.Character:FindFirstChild('HandInvItem')
			if hand and hand.Value == old.Tool and old.OldTool then
				switchItem(old.OldTool, 0)
			end
		end
	end

	local function pickedOther()
		if burst.Slot then
			return store.inventory.hotbarSlot ~= burst.Slot
		end
		local hand = lplr.Character and lplr.Character:FindFirstChild('HandInvItem')
		return not hand or hand.Value ~= burst.Tool
	end

	-- The server won't place a block inside you
	local function isInsideMe(position)
		local offset = position - entitylib.character.RootPart.Position
		return math.abs(offset.X) < 2.6 and math.abs(offset.Z) < 2.6 and math.abs(offset.Y) < 4.4
	end

	TeslaPatch = vape.Categories.World:CreateModule({
		Name = 'TeslaPatch',
		Tooltip = "Covers your team's Tesla Coils in blocks and puts them back when they break",
		Function = function(callback)
			if callback then
				TeslaPatch:Clean(vapeEvents.BreakBlockEvent.Event:Connect(function(data)
					local cell = data.blockRef.blockPosition
					local player = data.player
					if TeamBreaks.Enabled and typeof(player) == 'Instance' and (player == lplr or player:GetAttribute('Team') == lplr:GetAttribute('Team')) then
						opened[cell] = os.clock()
						holes[cell] = nil
						return
					end
					if isNearTeamCoil(cell) then
						refused[cell] = nil
						holes[cell] = {Broken = os.clock(), Tried = 0, Fails = 0}
					end
				end))

				local nextCover = 0
				repeat
					if entitylib.isAlive and Cover.Enabled and os.clock() > nextCover then
						nextCover = os.clock() + 0.25
						queueCover(entitylib.character.RootPart.Position)
					end
					if entitylib.isAlive and next(holes) then
						local origin = entitylib.character.RootPart.Position
						local closest, closestDistance
						for cell, hole in holes do
							local position = cell * 3
							if os.clock() - hole.Broken > 30 or not isNearTeamCoil(cell) then
								holes[cell] = nil
							elseif (hole.Held or 0) >= 3 then
								-- Held the block and it still won't go in, so stop bothering you with it
								refused[cell] = os.clock() + 20
								holes[cell] = nil
							elseif getPlacedBlock(position) then
								-- Give a fresh break a moment to clear before calling it filled
								if hole.Cover or os.clock() - hole.Broken > 0.5 then
									holes[cell] = nil
								end
							else
								local distance = (position - origin).Magnitude
								if distance <= Range.Value and (hole.Cover or os.clock() - hole.Broken >= Delay.Value / 1000) and os.clock() - hole.Tried > 0.4 and not isInsideMe(position) then
									if not closestDistance or distance < closestDistance then
										closest, closestDistance = cell, distance
									end
								end
							end
						end

						if burst and (isBusy() or pickedOther() or os.clock() - burst.Started > 1) then
							endBurst()
						end

						local item = closest and getBlock()
						if item then
							if AutoSwitch.Enabled and not burst and not isBusy() and os.clock() > nextBurst then
								startBurst(item)
							end
							local hole = holes[closest]
							local held = burst ~= nil
							-- Without the block in hand, only try a few times per hole
							if hole and (held or hole.Fails < 3) then
								hole.Tried = os.clock()
								hole.Fails += 1
								if held then
									hole.Held = (hole.Held or 0) + 1
								end
								lastPlace = os.clock()
								task.spawn(function()
									pcall(bedwars.placeBlock, closest * 3, held and burst.Item or item.itemType)
								end)
							end
						end
					end
					-- Done: give your item back right away
					if burst and os.clock() - math.max(lastPlace, burst.Started) > 0.2 then
						endBurst()
					end
					task.wait(0.05)
				until not TeslaPatch.Enabled
			else
				endBurst()
				table.clear(holes)
				table.clear(refused)
				table.clear(opened)
			end
		end
	})
	Cover = TeslaPatch:CreateToggle({
		Name = 'Cover coil',
		Default = true,
		Tooltip = 'Builds blocks around the whole coil. Off only replaces blocks that break'
	})
	CoverLayers = TeslaPatch:CreateSlider({
		Name = 'Cover layers',
		Min = 1,
		Max = 3,
		Default = 1,
		Tooltip = '1 fully closes the coil with 9 blocks. More layers need a lot more blocks'
	})
	AutoSwitch = TeslaPatch:CreateToggle({
		Name = 'Auto switch',
		Default = true,
		Tooltip = 'Takes the block out for 1 second at most, then goes back to what you had. Never while you are clicking or fighting'
	})
	TeamBreaks = TeslaPatch:CreateToggle({
		Name = 'Skip team breaks',
		Tooltip = 'Leaves a block open for 15 seconds when you or a teammate breaks it. Off patches every break right away'
	})
	Mine = TeslaPatch:CreateToggle({
		Name = 'My coils too',
		Default = true,
		Tooltip = "Off only patches your teammates' coils, not your own"
	})
	Range = TeslaPatch:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 18,
		Default = 15,
		Suffix = 'studs'
	})
	Layers = TeslaPatch:CreateSlider({
		Name = 'Layers',
		Min = 1,
		Max = 4,
		Default = 2,
		Tooltip = 'How many blocks out from the coil to patch'
	})
	Delay = TeslaPatch:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 500,
		Default = 0,
		Suffix = 'ms',
		Tooltip = 'Wait after a block breaks before replacing it'
	})
	Blacklist = TeslaPatch:CreateTextList({
		Name = 'Blacklist',
		Default = {'tnt', 'siege_tnt'},
		Placeholder = 'block name'
	})
end)

run(function()
    local HiveProtector
    local HiveProtectRange
    local HiveLayers
    local HiveSwitch
    local HiveTeam
    local HiveAutoPatch
    local HiveProtectedLayers
    local HivePlacementSpeed

    local function getProtectedHives()
        local result = {}
        local myId = lplr.UserId
        local myTeam = lplr:GetAttribute('Team')
        for _, v in collectionService:GetTagged('beehive') do
            local placedById = v:GetAttribute('PlacedByUserId')
            if placedById == myId then
                table.insert(result, v)
            elseif HiveTeam.Enabled and myTeam then
                local ok, owner = pcall(game.Players.GetPlayerByUserId, game.Players, placedById)
                if ok and owner and owner:GetAttribute('Team') == myTeam then
                    table.insert(result, v)
                end
            end
        end
        return result
    end

    local function isNearHive(worldPos)
        for _, hive in getProtectedHives() do
            if (worldPos - hive.Position).Magnitude <= HiveProtectRange.Value then
                local relPos = hive.CFrame:PointToObjectSpace(worldPos)
                local gx = math.floor(relPos.X / 3 + 0.5)
                local gy = math.floor(relPos.Y / 3 + 0.5)
                local gz = math.floor(relPos.Z / 3 + 0.5)
                for layer = 1, HiveProtectedLayers.Value do
                    for _, pos in getPyramid(layer, 3) do
                        local px = math.floor(pos.X / 3 + 0.5)
                        local py = math.floor(pos.Y / 3 + 0.5)
                        local pz = math.floor(pos.Z / 3 + 0.5)
                        if px == gx and py == gy and pz == gz then
                            return hive
                        end
                    end
                end
            end
        end
        return nil
    end

    HiveProtector = vape.Categories.Kits:CreateModule({
        Name = 'Hive Protector',
        Function = function(callback)
            if callback then
                HiveProtector:Clean(vapeEvents.BreakBlockEvent.Event:Connect(function(data)
                    if not HiveProtector.Enabled then return end
                    if not HiveAutoPatch.Enabled then return end
                    if not entitylib.isAlive then return end
                    if not isEnemy(data.player) then return end

                    local worldPos = data.blockRef.blockPosition * 3
                    if getPlacedBlock(worldPos) then return end
                    if not isNearHive(worldPos) then return end

                    local blocks = getBlocks()
                    if #blocks == 0 then return end
                    local block = blocks[1]

                    task.spawn(function()
                        if HivePlacementSpeed.Value > 0 then
                            task.wait(HivePlacementSpeed.Value / 1000)
                        end
                        if getPlacedBlock(worldPos) then return end
                        if (entitylib.character.RootPart.Position - worldPos).Magnitude > HiveProtectRange.Value then return end

                        local old = store.hand and store.hand.tool and getHotbar(store.hand.tool) or nil
                        local switched = false
                        if HiveSwitch.Enabled then
                            local hotbar = getHotbar(block[3])
                            if hotbar and hotbarSwitch(hotbar) then
                                switched = true
                                task.wait()
                            end
                        end
                        bedwars.placeBlock(worldPos, block[1], false)
                        if switched and old then
                            task.wait()
                            hotbarSwitch(old)
                        end
                    end)
                end))

                repeat
                    if entitylib.isAlive then
                        for _, hive in getProtectedHives() do
                            for i, block in getBlocks() do
                                if i > HiveLayers.Value then break end

                                local switch = HiveSwitch.Enabled
                                local old = store.hand and store.hand.tool and getHotbar(store.hand.tool) or nil
                                local hotbar = nil
                                if switch then hotbar = getHotbar(block[3]) end

                                for _, pos in getPyramid(i, 3) do
                                    if not HiveProtector.Enabled then break end
                                    pos = (hive.CFrame * CFrame.new(pos)).Position
                                    if getPlacedBlock(pos) then continue end
                                    if (entitylib.character.RootPart.Position - pos).Magnitude > HiveProtectRange.Value then continue end
                                    if hotbar and hotbarSwitch(hotbar) then task.wait() end
                                    task.spawn(bedwars.placeBlock, pos, block[1], false)
                                    task.wait(0.1)
                                end

                                if switch and old and hotbarSwitch(old) then task.wait() end
                            end
                        end
                    end
                    task.wait(0.5)
                until not HiveProtector.Enabled
            end
        end,
        Tooltip = 'Automatically places and defends blocks around your beehive(s)'
    })
    HiveProtectRange = HiveProtector:CreateSlider({
        Name = 'Place Range',
        Min = 1,
        Max = 30,
        Default = 15,
    })
    HiveLayers = HiveProtector:CreateSlider({
        Name = 'Layers',
        Min = 1,
        Max = 8,
        Default = 3,
        Suffix = function(v) return v == 1 and 'layer' or 'layers' end,
        Tooltip = 'How many pyramid layers to build around each hive'
    })
    HiveSwitch = HiveProtector:CreateToggle({Name = 'Auto Switch'})
    HiveTeam = HiveProtector:CreateToggle({
        Name = 'Team hives',
        Tooltip = 'Also protect beehives placed by your teammates'
    })
    HiveAutoPatch = HiveProtector:CreateToggle({
        Name = 'AutoPatch',
        Default = false,
        Tooltip = 'Instantly re-places blocks broken by enemies in the protected zone around your hive(s)'
    })
    HiveProtectedLayers = HiveProtector:CreateSlider({
        Name = 'Protected Layers',
        Min = 1,
        Max = 8,
        Default = 2,
        Suffix = function(v) return v == 1 and 'layer' or 'layers' end,
        Tooltip = 'How many layers around each hive AutoPatch monitors and rebuilds'
    })
    HivePlacementSpeed = HiveProtector:CreateSlider({
        Name = 'Placement Speed',
        Min = 0,
        Max = 500,
        Default = 100,
        Suffix = 'ms',
        Tooltip = 'Delay before AutoPatch places a replacement block; 0 for instant'
    })
end)

run(function()
    local KingDraco
    local RangeSetting, SpeedSetting, TickRate, BreakMode
    local ToolSwitch, ItemLimit, BreakSelf, QuickBreak, BaseOre, BreakerFallback, DebugMode
    local EffectsOn, HealthDisplay, Anim, PathOverlay

    local hp = {gui = nil, fill = nil, block = nil, current = -1, max = -1}
    local targetGlow, bedGlow
    local pathParts = {}
    local losFilter
    local debugLog = {}
    local MAX_LOG = 200

    local function dbg(msg)
        warn(msg)
        table.insert(debugLog, os.clock() .. ' ' .. msg)
        if #debugLog > MAX_LOG then table.remove(debugLog, 1) end
    end

    local function refreshFilter()
        if not losFilter then
            losFilter = RaycastParams.new()
            losFilter.FilterType = Enum.RaycastFilterType.Include
            losFilter.RespectCanCollide = false
        end
        local list = {}
        for _, b in store.blocks do
            if b and b.Parent then table.insert(list, b) end
        end
        losFilter.FilterDescendantsInstances = list
    end

    local function isVisible(worldPos)
        local eye = gameCamera.CFrame.Position
        for _, off in {
            Vector3.zero,
            Vector3.new(1.35, 0, 0), Vector3.new(-1.35, 0, 0),
            Vector3.new(0, 1.35, 0), Vector3.new(0, -1.35, 0),
            Vector3.new(0, 0, 1.35), Vector3.new(0, 0, -1.35)
        } do
            local probe = worldPos + off
            local ray = probe - eye
            local hit = workspace:Raycast(eye, ray, losFilter)
            if not hit then return true end
            if (hit.Position - eye).Magnitude >= ray.Magnitude - 1.5 then return true end
            if hit.Instance and (hit.Instance.Position - worldPos).Magnitude < 2.5 then return true end
        end
        return false
    end

    local function isBedVisible(bed)
        local handler = bedwars.BlockController:getHandlerRegistry():getHandler(bed.Name)
        local positions = handler and handler:getContainedPositions(bed) or {bed.Position / 3}
        for _, gridPos in positions do
            if isVisible(gridPos * 3) then return true end
        end
        return false
    end

    local function eligible(block)
        if (block:GetAttribute('BedShieldEndTime') or 0) > workspace:GetServerTimeNow() then return false end
        if not BreakSelf.Enabled then
            local myTeam = lplr.Character and (lplr.Character:GetAttribute('Team') or lplr.Character:GetAttribute('TeamId'))
            if block.Name == 'bed' and myTeam and tonumber(block:GetAttribute('TeamId')) == tonumber(myTeam) then return false end
            local bTeam = block:GetAttribute('Team') or block:GetAttribute('TeamId')
            if bTeam and myTeam and tonumber(bTeam) == tonumber(myTeam) then return false end
            if block:GetAttribute('PlacedByUserId') == lplr.UserId then return false end
        end
        if ItemLimit.Enabled then
            local handMeta = store.hand.tool and bedwars.ItemMeta[store.hand.tool.Name]
            if not (handMeta and handMeta.breakBlock) then return false end
        end
        return true
    end

    local function equipFor(block)
        if not ToolSwitch.Enabled then return end
        if (workspace:GetServerTimeNow() - bedwars.SwordController.lastAttack) <= 0.4 then return end
        local meta = bedwars.ItemMeta[block.Name]
        if not meta or not meta.block then return end
        local tool = store.tools[meta.block.breakType]
        if not tool then return end
        local slot = getHotbar(tool.tool)
        if slot and store.inventory.hotbarSlot ~= slot then
            bedwars.Store:dispatch({
                type = 'InventorySelectHotbarSlot',
                slot = slot
            })
        end
    end

    local function readHP(block, gridPos)
        local data = bedwars.BlockController:getStore():getBlockData(gridPos)
        return data and (data:GetAttribute('1') or data:GetAttribute('Health')) or block:GetAttribute('Health') or block:GetAttribute('MaxHealth') or 0
    end

    local function spawnBar(block)
        if hp.gui then hp.gui:Destroy() end

        local bb = Instance.new('BillboardGui')
        bb.Size = UDim2.fromOffset(120, 22)
        bb.StudsOffset = Vector3.new(0, 3, 0)
        bb.AlwaysOnTop = true
        bb.MaxDistance = 40
        bb.Adornee = block

        local label = Instance.new('TextLabel')
        label.Size = UDim2.new(1, 0, 0, 13)
        label.BackgroundTransparency = 1
        label.Text = (bedwars.ItemMeta[block.Name] and bedwars.ItemMeta[block.Name].displayName) or block.Name
        label.TextColor3 = Color3.new(1, 1, 1)
        label.TextStrokeTransparency = 0.3
        label.TextStrokeColor3 = Color3.new()
        label.TextSize = 12
        label.Font = Enum.Font.GothamBold
        label.Parent = bb

        local track = Instance.new('Frame')
        track.Size = UDim2.new(1, 0, 0, 5)
        track.Position = UDim2.new(0, 0, 0, 15)
        track.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
        track.BackgroundTransparency = 0.15
        track.BorderSizePixel = 0
        track.Parent = bb
        local tc = Instance.new('UICorner')
        tc.CornerRadius = UDim.new(1, 0)
        tc.Parent = track
        local ts = Instance.new('UIStroke')
        ts.Thickness = 1
        ts.Color = Color3.fromRGB(55, 55, 55)
        ts.Parent = track

        local fill = Instance.new('Frame')
        fill.Size = UDim2.fromScale(1, 1)
        fill.BackgroundColor3 = Color3.fromRGB(80, 220, 80)
        fill.BorderSizePixel = 0
        fill.Parent = track
        local fc = Instance.new('UICorner')
        fc.CornerRadius = UDim.new(1, 0)
        fc.Parent = fill

        bb.Parent = gameCamera
        hp.gui = bb
        hp.fill = fill
        hp.block = block
        hp.current = -1
        hp.max = -1
    end

    local function tweenBar(pct)
        if not hp.fill or not hp.fill.Parent then return end
        local c = math.clamp(pct, 0, 1)
        tweenService:Create(hp.fill, TweenInfo.new(0.15, Enum.EasingStyle.Quad), {
            Size = UDim2.fromScale(c, 1),
            BackgroundColor3 = Color3.fromHSV(c / 3, 0.85, 0.9)
        }):Play()
    end

    local function killBar()
        if hp.gui then
            hp.gui:Destroy()
            hp.gui = nil
            hp.fill = nil
            hp.block = nil
            hp.current = -1
        end
    end

    local function strike(block)
        if lplr:GetAttribute('DenyBlockBreak') or not entitylib.isAlive or InfiniteFly.Enabled then return false end

        local gridPos = bedwars.BlockController:getBlockPosition(block.Position)
        equipFor(block)

        local curHP = readHP(block, gridPos)
        local maxHP = block:GetAttribute('MaxHealth') or curHP
        if HealthDisplay.Enabled and hp.block ~= block then
            spawnBar(block)
        end
        if hp.block == block and hp.current == -1 then
            hp.current = curHP
            hp.max = maxHP
        end

        local dir = entitylib.character.RootPart.Position - block.Position
        local ax, ay, az = math.abs(dir.X), math.abs(dir.Y), math.abs(dir.Z)
        local hitNormal
        if ay >= ax and ay >= az then
            hitNormal = Vector3.new(0, dir.Y > 0 and 1 or -1, 0)
        elseif ax >= az then
            hitNormal = Vector3.new(dir.X > 0 and 1 or -1, 0, 0)
        else
            hitNormal = Vector3.new(0, 0, dir.Z > 0 and 1 or -1)
        end

        bedwars.ClientDamageBlock:Get('DamageBlock'):CallServerAsync({
            blockRef = {blockPosition = gridPos},
            hitPosition = block.Position + hitNormal * 1.5,
            hitNormal = hitNormal
        }):andThen(function(result)
            if not result then return end
            if result == 'cancelled' then
                store.damageBlockFail = tick() + 0.3
                return
            end

            if EffectsOn.Enabled then
                local afterHP = readHP(block, gridPos)
                local dmg = hp.current - (result == 'destroyed' and 0 or afterHP)
                hp.current = math.max(hp.current - dmg, 0)

                if hp.max > 0 then
                    tweenBar(hp.current / hp.max)
                end

                if hp.current <= 0 then
                    pcall(function() bedwars.BlockBreaker.breakEffect:playBreak(block.Name, gridPos, lplr) end)
                    killBar()
                else
                    pcall(function() bedwars.BlockBreaker.breakEffect:playHit(block.Name, gridPos, lplr) end)
                end
            end

            if Anim.Enabled then
                task.spawn(function()
                    local a = bedwars.AnimationUtil:playAnimation(lplr, bedwars.BlockController:getAnimationController():getAssetId(1))
                    bedwars.ViewmodelController:playAnimation(15)
                    task.wait(0.3)
                    if a then a:Stop() a:Destroy() end
                end)
            end
        end)
        return true
    end

    local function planAttack(bed, origin)
        local handler = bedwars.BlockController:getHandlerRegistry():getHandler(bed.Name)
        local contained = handler and handler:getContainedPositions(bed) or {bed.Position / 3}
        local best = {entry = nil, cost = math.huge, route = nil, anchor = nil}
        local useDistance = BreakMode and BreakMode.Value == 'Distance'

        for _, cp in contained do
            local anchor = cp * 3
            local seen = {}
            local frontier = {{0, anchor}}
            local costs = {}
            costs[anchor] = 0
            local prev = {}

            for _ = 1, 5000 do
                local pick, pickI = nil, nil
                for i, f in frontier do
                    if not seen[f[2]] and (not pick or f[1] < pick[1]) then
                        pick, pickI = f, i
                    end
                end
                if not pick then break end
                seen[pick[2]] = true

                local exposed = false
                for _, dir in sides do
                    local nb
                    local h, nc
                    local np = pick[2] + dir
                    if seen[np] then continue end
                    nb = getPlacedBlock(np)
                    if not nb or nb:GetAttribute('NoBreak') or nb == bed then
                        if not nb then exposed = true end
                        continue
                    end
                    h = useDistance and (origin - Vector3.new(np.X, origin.Y, np.Z)).Magnitude or getBlockHits(nb, np)
                    nc = pick[1] + h
                    if nc < (costs[np] or math.huge) then
                        costs[np] = nc
                        prev[np] = pick[2]
                        table.insert(frontier, {nc, np})
                    end
                end

                if exposed and pick[2] ~= anchor and pick[1] < best.cost then
                    if isVisible(pick[2]) then
                        local route = {}
                        local cur = pick[2]
                        while cur and cur ~= anchor do
                            table.insert(route, cur)
                            cur = prev[cur]
                        end
                        best.entry = pick[2]
                        best.cost = pick[1]
                        best.route = route
                        best.anchor = anchor
                    end
                end
            end
        end

        return best.entry, best.route, best.anchor, best.cost
    end

    local function getRouteCost(positions, origin)
        local useDistance = BreakMode and BreakMode.Value == 'Distance'
        local total = 0
        for _, pos in positions do
            local block = getPlacedBlock(pos)
            if block and not block:GetAttribute('NoBreak') then
                if useDistance and origin then
                    total = total + (origin - Vector3.new(pos.X, origin.Y, pos.Z)).Magnitude
                else
                    total = total + getBlockHits(block, pos)
                end
            end
        end
        return total
    end

    local function drawPath(route, entry, anchor)
        local need = (route and #route or 0) + 2
        while #pathParts < need do
            local p = Instance.new('Part')
            p.Anchored = true
            p.CanQuery = false
            p.CanCollide = false
            p.Transparency = 1
            p.Size = Vector3.new(3, 3, 3)
            p.Parent = gameCamera
            local box = Instance.new('SelectionBox')
            box.Name = 'Box'
            box.LineThickness = 0.04
            box.SurfaceTransparency = 0.75
            box.Adornee = p
            box.Parent = p
            table.insert(pathParts, p)
        end

        local idx = 1
        if entry and idx <= #pathParts then
            pathParts[idx].Position = entry
            pathParts[idx].Box.Color3 = Color3.fromRGB(255, 50, 50)
            pathParts[idx].Box.SurfaceColor3 = Color3.fromRGB(255, 50, 50)
            idx = idx + 1
        end
        if route then
            for _, pos in route do
                if pos == entry then continue end
                if idx > #pathParts then break end
                pathParts[idx].Position = pos
                pathParts[idx].Box.Color3 = Color3.fromRGB(50, 255, 50)
                pathParts[idx].Box.SurfaceColor3 = Color3.fromRGB(50, 255, 50)
                idx = idx + 1
            end
        end
        if anchor and idx <= #pathParts then
            pathParts[idx].Position = anchor
            pathParts[idx].Box.Color3 = Color3.fromRGB(50, 80, 255)
            pathParts[idx].Box.SurfaceColor3 = Color3.fromRGB(50, 80, 255)
            idx = idx + 1
        end
        for i = idx, #pathParts do
            pathParts[i].Position = Vector3.new(0, -9999, 0)
        end
    end

    local function clearPath()
        for _, p in pathParts do
            p.Position = Vector3.new(0, -9999, 0)
        end
    end

    local f4Conn

    local function fullCleanup()
        store._lockedDefenseBlock = nil
        store._routePositions = nil
        store._routeAnchor = nil
        killBar()
        for _, p in pathParts do p:ClearAllChildren() p:Destroy() end
        table.clear(pathParts)
        if targetGlow then targetGlow:Destroy() targetGlow = nil end
        if bedGlow then bedGlow:Destroy() bedGlow = nil end
        if f4Conn then f4Conn:Disconnect() f4Conn = nil end
        table.clear(debugLog)
    end

    KingDraco = vape.Categories.Minigames:CreateModule({
        Name = 'KingDraco',
        Function = function(callback)
            if callback then
                targetGlow = Instance.new('Highlight')
                targetGlow.FillTransparency = 0.75
                targetGlow.OutlineTransparency = 0
                targetGlow.FillColor = Color3.fromRGB(255, 80, 80)
                targetGlow.OutlineColor = Color3.fromRGB(255, 200, 200)
                targetGlow.Parent = gameCamera

                bedGlow = Instance.new('Highlight')
                bedGlow.FillTransparency = 0.85
                bedGlow.OutlineTransparency = 0.3
                bedGlow.FillColor = Color3.fromRGB(80, 80, 255)
                bedGlow.OutlineColor = Color3.fromRGB(180, 180, 255)
                bedGlow.Parent = gameCamera

                f4Conn = inputService.InputBegan:Connect(function(input, gpe)
                    if gpe then return end
                    if input.KeyCode == Enum.KeyCode.F4 and DebugMode and DebugMode.Enabled then
                        local text = table.concat(debugLog, '\n')
                        if setclipboard then
                            setclipboard(text)
                            notif('KingDraco', 'Debug log copied (' .. #debugLog .. ' lines)', 3, 'info')
                        end
                    end
                end)

                local beds = collection('bed', KingDraco)
                local ironores = collection('iron_ore_mesh_block', KingDraco)

                local lastBedVis = false

                repeat
                    local origin, bestBed, bestDist, bedVis, freshEntry, freshRoute, freshAnchor, freshCost, useStored
                    if not KingDraco.Enabled then break end
                    if not entitylib.isAlive then
                        clearPath()
                        killBar()
                        targetGlow.Adornee = nil
                        bedGlow.Adornee = nil
                        store._routePositions = nil
                        store._routeAnchor = nil
                        store._lockedDefenseBlock = nil
                        task.wait(0.1)
                        continue
                    end

                    origin = entitylib.character.RootPart.Position
                    refreshFilter()

                    bestBed, bestDist = nil, math.huge
                    for _, b in beds do
                        local d
                        if not b or not b.Parent then continue end
                        if not eligible(b) then continue end
                        d = (b.Position - origin).Magnitude
                        if d < RangeSetting.Value and d < bestDist then
                            bestBed, bestDist = b, d
                        end
                    end

                    if not bestBed then
                        store._lockedDefenseBlock = nil
                        store._routePositions = nil
                        store._routeAnchor = nil
                        clearPath()
                        killBar()
                        bedGlow.Adornee = nil
                        if BaseOre and BaseOre.Enabled and store.hand.tool and bedwars.ItemMeta[store.hand.tool.Name] and bedwars.ItemMeta[store.hand.tool.Name].breakBlock then
                            local myTeam = lplr:GetAttribute('Team')
                            local myBed
                            if myTeam then
                                for _, b in beds do
                                    if b and b.Parent and tonumber(b:GetAttribute('TeamId')) == tonumber(myTeam) then
                                        myBed = b
                                        break
                                    end
                                end
                            end
                            if myBed then
                                local baseOres = {}
                                for _, ore in ironores do
                                    if (ore.Position - myBed.Position).Magnitude <= 40 then
                                        table.insert(baseOres, ore)
                                    end
                                end
                                for _, ore in baseOres do
                                    if (ore.Position - origin).Magnitude < RangeSetting.Value and bedwars.BlockController:isBlockBreakable({blockPosition = ore.Position / 3}, lplr) then
                                        bedwars.breakBlock(ore, EffectsOn.Enabled, Anim.Enabled, nil, false)
                                        if DebugMode and DebugMode.Enabled then dbg('[KD] break base ore') end
                                        task.wait(QuickBreak.Enabled and 0 or SpeedSetting.Value)
                                        break
                                    end
                                end
                            end
                        end
                        targetGlow.Adornee = nil
                        task.wait(0.1)
                        continue
                    end

                    bedGlow.Adornee = bestBed

                    bedVis = isBedVisible(bestBed)
                    if bedVis and not lastBedVis then
                        store.damageBlockFail = 0
                    end
                    lastBedVis = bedVis
                    if DebugMode and DebugMode.Enabled then
                        local dist = (bestBed.Position - origin).Magnitude
                        dbg('[KD] bed=' .. bestBed.Name .. ' dist=' .. math.floor(dist) .. ' visible=' .. tostring(bedVis) .. ' failCD=' .. tostring(store.damageBlockFail > tick()))
                    end

                    if bedVis and store.damageBlockFail <= tick() then
                        store._routePositions = nil
                        store._routeAnchor = nil
                        store._lockedDefenseBlock = nil
                        targetGlow.Adornee = bestBed
                        if PathOverlay.Enabled then clearPath() end
                        strike(bestBed)
                        if DebugMode and DebugMode.Enabled then dbg('[KD] strike bed (visible)') end
                        task.wait(QuickBreak.Enabled and 0 or 0.25)
                        continue
                    end

                    if BreakerFallback and BreakerFallback.Enabled and bedVis then
                        if not ItemLimit.Enabled or (store.hand.tool and bedwars.ItemMeta[store.hand.tool.Name] and bedwars.ItemMeta[store.hand.tool.Name].breakBlock) then
                            targetGlow.Adornee = bestBed
                            if PathOverlay.Enabled then clearPath() end
                            bedwars.breakBlock(bestBed, EffectsOn.Enabled, Anim.Enabled, nil, ToolSwitch.Enabled)
                            if DebugMode and DebugMode.Enabled then dbg('[KD] breaker bed') end
                            task.wait(QuickBreak.Enabled and 0 or 0.25)
                            continue
                        end
                    end

                    if store._routePositions then
                        local advanced = {}
                        for _, pos in store._routePositions do
                            local blk = getPlacedBlock(pos)
                            if blk and not blk:GetAttribute('NoBreak') then
                                table.insert(advanced, pos)
                            end
                        end
                        if #advanced == 0 then
                            store._routePositions = nil
                            store._routeAnchor = nil
                            store._lockedDefenseBlock = nil
                        else
                            store._routePositions = advanced
                        end
                    end

                    freshEntry, freshRoute, freshAnchor, freshCost = planAttack(bestBed, origin)

                    useStored = false
                    if store._routePositions and #store._routePositions > 0 then
                        local storedCost = getRouteCost(store._routePositions, origin)
                        local firstBlock = getPlacedBlock(store._routePositions[1])
                        local damaged = false
                        if firstBlock then
                            local blockData = bedwars.BlockController:getStore():getBlockData(bedwars.BlockController:getBlockPosition(store._routePositions[1]))
                            local curHp = blockData and (blockData:GetAttribute('1') or blockData:GetAttribute('Health')) or firstBlock:GetAttribute('Health')
                            local maxHp = firstBlock:GetAttribute('MaxHealth') or curHp
                            if maxHp > 0 and curHp < maxHp then
                                damaged = true
                            end
                        end
                        if freshRoute then
                            if damaged then
                                useStored = storedCost <= freshCost * 1.5
                            else
                                useStored = storedCost <= freshCost
                            end
                        else
                            useStored = true
                        end
                        if DebugMode and DebugMode.Enabled then
                            local hpStr = ''
                            if firstBlock then
                                local blockData = bedwars.BlockController:getStore():getBlockData(bedwars.BlockController:getBlockPosition(store._routePositions[1]))
                                local curHp = blockData and (blockData:GetAttribute('1') or blockData:GetAttribute('Health')) or firstBlock:GetAttribute('Health')
                                local maxHp = firstBlock:GetAttribute('MaxHealth') or curHp
                                hpStr = ' hp=' .. string.format('%.0f/%.0f', curHp, maxHp)
                            end
                            dbg('[KD] route compare: stored=' .. string.format('%.1f', storedCost) .. ' (' .. #store._routePositions .. ' blocks)' .. hpStr .. (damaged and ' [damaged]' or '') .. ' fresh=' .. (freshRoute and string.format('%.1f', freshCost) or 'none') .. ' -> ' .. (useStored and 'keep' or 'switch'))
                        end
                    end

                    if useStored then
                        local hitPos = store._routePositions[1]
                        local hitBlock = getPlacedBlock(hitPos)
                        if hitBlock and isVisible(hitPos) and (hitPos - origin).Magnitude <= RangeSetting.Value then
                            store._lockedDefenseBlock = hitBlock
                            targetGlow.Adornee = hitBlock
                            if PathOverlay.Enabled then drawPath(store._routePositions, hitPos, store._routeAnchor) end
                            equipFor(hitBlock)
                            strike(hitBlock)
                            if DebugMode and DebugMode.Enabled then dbg('[KD] strike stored route (' .. hitBlock.Name .. ')') end
                            task.wait(QuickBreak.Enabled and 0 or SpeedSetting.Value)
                            continue
                        end
                    end

                    if freshEntry then
                        local entryBlock = getPlacedBlock(freshEntry)
                        if DebugMode and DebugMode.Enabled then
                            dbg('[KD] defense: ' .. tostring(entryBlock and entryBlock.Name) .. ' entryVis=' .. tostring(entryBlock and isVisible(freshEntry)))
                        end
                        if entryBlock and isVisible(freshEntry) then
                            store._routePositions = freshRoute
                            store._routeAnchor = freshAnchor
                            store._lockedDefenseBlock = entryBlock
                            targetGlow.Adornee = entryBlock
                            if PathOverlay.Enabled then drawPath(freshRoute, freshEntry, freshAnchor) end
                            equipFor(entryBlock)
                            strike(entryBlock)
                            if DebugMode and DebugMode.Enabled then dbg('[KD] strike fresh route (' .. entryBlock.Name .. ')') end
                            task.wait(QuickBreak.Enabled and 0 or SpeedSetting.Value)
                            continue
                        end
                    elseif bedVis then
                        targetGlow.Adornee = bestBed
                        strike(bestBed)
                        if DebugMode and DebugMode.Enabled then dbg('[KD] strike bed (no defense found)') end
                        task.wait(QuickBreak.Enabled and 0 or 0.25)
                        continue
                    else
                        if BaseOre and BaseOre.Enabled and store.hand.tool and bedwars.ItemMeta[store.hand.tool.Name] and bedwars.ItemMeta[store.hand.tool.Name].breakBlock then
                            local myTeam = lplr:GetAttribute('Team')
                            local myBed
                            if myTeam then
                                for _, b in beds do
                                    if b and b.Parent and tonumber(b:GetAttribute('TeamId')) == tonumber(myTeam) then
                                        myBed = b
                                        break
                                    end
                                end
                            end
                            if myBed then
                                local baseOres = {}
                                for _, ore in ironores do
                                    if (ore.Position - myBed.Position).Magnitude <= 40 then
                                        table.insert(baseOres, ore)
                                    end
                                end
                                for _, ore in baseOres do
                                    if (ore.Position - origin).Magnitude < RangeSetting.Value and bedwars.BlockController:isBlockBreakable({blockPosition = ore.Position / 3}, lplr) then
                                        bedwars.breakBlock(ore, EffectsOn.Enabled, Anim.Enabled, nil, false)
                                        if DebugMode and DebugMode.Enabled then dbg('[KD] break base ore') end
                                        task.wait(QuickBreak.Enabled and 0 or SpeedSetting.Value)
                                        break
                                    end
                                end
                            end
                        end
                        if DebugMode and DebugMode.Enabled then dbg('[KD] no action') end
                    end

                    targetGlow.Adornee = nil
                    clearPath()
                    killBar()
                    task.wait(1 / TickRate.Value)
                until not KingDraco.Enabled
            else
                fullCleanup()
            end
        end,
        Tooltip = 'Camera-aware bed breaker — only breaks blocks visible from your camera, never through walls'
    })

    RangeSetting = KingDraco:CreateSlider({
        Name = 'Range',
        Min = 1, Max = 30, Default = 30,
        Suffix = function(val) return val == 1 and 'stud' or 'studs' end
    })
    SpeedSetting = KingDraco:CreateSlider({
        Name = 'Break delay',
        Min = 0, Max = 0.3, Default = 0.25, Decimal = 100,
        Suffix = 'seconds'
    })
    TickRate = KingDraco:CreateSlider({
        Name = 'Tick rate',
        Min = 1, Max = 120, Default = 60,
        Suffix = 'hz'
    })
    BreakMode = KingDraco:CreateDropdown({
        Name = 'Break mode',
        List = {'Health', 'Distance'},
        Default = 'Health',
        Tooltip = 'Health = fewest hits first, Distance = closest blocks first'
    })
    EffectsOn = KingDraco:CreateToggle({Name = 'Effects', Default = true})
    HealthDisplay = KingDraco:CreateToggle({Name = 'Health display', Default = true, Darker = true})
    Anim = KingDraco:CreateToggle({Name = 'Break animation'})
    PathOverlay = KingDraco:CreateToggle({
        Name = 'Path overlay',
        Default = true,
        Tooltip = 'Shows the planned break path: red = entry, green = route, blue = bed'
    })
    ToolSwitch = KingDraco:CreateToggle({
        Name = 'Auto tool',
        Default = true,
        Tooltip = 'Equips the best tool for each block type before breaking'
    })
    BreakSelf = KingDraco:CreateToggle({Name = 'Self break'})
    QuickBreak = KingDraco:CreateToggle({Name = 'Instant break'})
    BaseOre = KingDraco:CreateToggle({
        Name = 'Base ore',
        Tooltip = 'Mines iron ore near your own bed when idle'
    })
    ItemLimit = KingDraco:CreateToggle({
        Name = 'Limit to items',
        Tooltip = 'Only breaks when holding a tool'
    })
    BreakerFallback = KingDraco:CreateToggle({
        Name = 'Breaker',
        Default = true,
        Tooltip = 'When server cancels bed strike, use Breaker to pathfind through defense. Uses Auto tool and Limit to items'
    })
    DebugMode = KingDraco:CreateToggle({
        Name = 'Debug',
        Tooltip = 'Prints debug info to console (F9). Press F4 to copy log to clipboard'
    })
end)

run(function()
    local ProximityMaxDistance
    local MaxDistance
    local oldDistances = {}
    local addedConnection
    local removedConnection
    local trackedPrompts = {}
    
    ProximityMaxDistance = vape.Categories.Utility:CreateModule({
        Name = "ProximityExtender",
        Function = function(callback)
            
            if callback then
                table.clear(oldDistances)
                table.clear(trackedPrompts)
                
                local function applyToPrompt(prompt)
                    if not prompt:IsA("ProximityPrompt") then return end
                    if trackedPrompts[prompt] then return end 
                    
                    trackedPrompts[prompt] = true
                    oldDistances[prompt] = prompt.MaxActivationDistance
                    prompt.MaxActivationDistance = MaxDistance.Value
                end
                
                local function scanForPrompts(parent)
                    for _, obj in ipairs(parent:GetDescendants()) do
                        if obj:IsA("ProximityPrompt") then
                            applyToPrompt(obj)
                        end
                    end
                end
                
                scanForPrompts(workspace)
                
                addedConnection = workspace.DescendantAdded:Connect(function(obj)
                    if obj:IsA("ProximityPrompt") then
                        applyToPrompt(obj)
                    end
                end)
                
                removedConnection = workspace.DescendantRemoving:Connect(function(obj)
                    if obj:IsA("ProximityPrompt") then
                        oldDistances[obj] = nil
                        trackedPrompts[obj] = nil
                    end
                end)
                
                MaxDistance.Function = function(value)
                    for prompt in pairs(trackedPrompts) do
                        if prompt and prompt.Parent then
                            prompt.MaxActivationDistance = value
                        end
                    end
                end
            else
                if addedConnection then
                    addedConnection:Disconnect()
                    addedConnection = nil
                end
                
                if removedConnection then
                    removedConnection:Disconnect()
                    removedConnection = nil
                end
                
                for prompt, dist in pairs(oldDistances) do
                    if prompt and prompt.Parent then
                        pcall(function()
                            prompt.MaxActivationDistance = dist
                        end)
                    end
                end
                
                table.clear(oldDistances)
                table.clear(trackedPrompts)
                MaxDistance.Function = function() end
            end
        end,
        Tooltip = "Increases the MaxActivationDistance for all ProximityPrompts in the game"
    })
    
    MaxDistance = ProximityMaxDistance:CreateSlider({
        Name = 'Max Distance',
        Min = 10,
        Max = 20,
        Default = 20,
        Tooltip = 'Control the distance it extends'
    })
end)

run(function()
	local a = {Enabled = false}
	a = vape.Categories.World:CreateModule({
		Name = "Leave Party",
		Function = function(call)
			if call then
				a:Toggle(false)
				game:GetService("ReplicatedStorage"):WaitForChild("events-@easy-games/lobby:shared/event/lobby-events@getEvents.Events"):WaitForChild("leaveParty"):FireServer()
			end
		end
	})
end)

run(function()
    local BedAssist = {Enabled = false}
    local bedassistrange = {Value = 30}
    local bedassistsmoothness = {Value = 6}
    local bedassistangle = {Value = 70}
    local bedassistfirstperson = {Enabled = false}
    local bedassistshopcheck = {Enabled = false}
	local bedassisthandcheck = {Enabled = false}
	local bedassistlowestblock = {Enabled = false}
	local function getBedAimSpeed(speedVal, dt)
		local baseSpeed = 0.01
		local multiplier = 1.35
		local speed = baseSpeed * (multiplier ^ speedVal)
		return math.min(speed, 0.95) * (dt * 60)
	end

	local function checkHand()
		return isHoldingPickaxe() or isHoldingItem({'axe'})
	end

    local function getBedPlacerTier(bed)
        if not bed then return 0 end
        local userId = bed:GetAttribute('PlacedByUserId')
        if not userId then return 0 end

        local success, player = pcall(function()
            return playersService:GetPlayerByUserId(userId)
        end)

        if success and player then
            return getAccountTier(player)
        end
        return 0
    end

    local function shouldAimAtBed(bed)
        if not bed then return false end
        local tier = getBedPlacerTier(bed)
        local myTier = getAccountTier(lplr)

        if tier == 99 and myTier <= 4 then
            return false 
        end

        if tier == 4 and myTier == 0 then
            if tick() % 2.3 > 1.1 then
                return false
            end
        end

        return true
    end

    local camera = gameCamera

    local beds = {}
    local Connections = {}

    local function isFirstPerson()
        if not (lplr.Character and lplr.Character:FindFirstChild("Head")) then return false end
        return (lplr.Character.Head.Position - camera.CFrame.Position).Magnitude < 2
    end

    local function getClosestEnemyBed(playerPos)
        local closestBed = nil
        local closestDistance = bedassistrange.Value
        local lowestY = math.huge

        for _, bed in pairs(beds) do
            if not bed.Parent then continue end

            if tostring(bed:GetAttribute("TeamId")) == tostring(lplr:GetAttribute("Team")) then
                continue
            end

            if bed:GetAttribute("BedShieldEndTime") and bed:GetAttribute("BedShieldEndTime") > workspace:GetServerTimeNow() then
                continue
            end

            if not shouldAimAtBed(bed) then
                continue
            end

            local distance = (playerPos - bed.Position).Magnitude
            if distance > bedassistrange.Value then continue end

            local delta = (bed.Position - playerPos)
            local localfacing = (lplr.Character and lplr.Character:FindFirstChild("HumanoidRootPart") and lplr.Character.HumanoidRootPart.CFrame.LookVector * Vector3.new(1, 0, 1)) or Vector3.new(1, 0, 0)
            local flatDelta = delta * Vector3.new(1, 0, 1)
								if flatDelta.Magnitude <= 0 then continue end
								local angle = math.acos(math.clamp(localfacing:Dot(flatDelta.Unit), -1, 1))

            if angle <= math.rad(bedassistangle.Value) / 2 then
                if bedassistlowestblock.Enabled then
                    if bed.Position.Y < lowestY then
                        lowestY = bed.Position.Y
                        closestBed = bed
                    end
                else
                    if distance < closestDistance then
                        closestDistance = distance
                        closestBed = bed
                    end
                end
            end
        end

        return closestBed
    end


    BedAssist = vape.Categories.Utility:CreateModule({
        Name = "BedAssist",
        Function = function(callback)
            if callback then
                beds = collectionService:GetTagged("bed")
                local connection
                connection = runService.Heartbeat:Connect(function(dt)
                    if not BedAssist.Enabled then
                        connection:Disconnect()
                        camera.CameraType = Enum.CameraType.Custom
                        return
                    end
                    if not entitylib.isAlive then
                        return
                    end
					if bedassisthandcheck.Enabled and not checkHand() then 
						return
					end
                    if bedassistfirstperson.Enabled and not isFirstPerson() then
                        return
                    end
                    if bedassistshopcheck.Enabled then
                        local isShop = lplr:FindFirstChild("PlayerGui") and lplr.PlayerGui:FindFirstChild("ItemShop")
                        if isShop then return end
                    end

                    local playerPos = entitylib.LocalPosition or entitylib.character.HumanoidRootPart.Position
                    local closestBed = getClosestEnemyBed(playerPos)

                    if closestBed then
                        local bedPos = closestBed.Position
                        local currentCFrame = camera.CFrame
                        local targetCFrame = CFrame.lookAt(currentCFrame.Position, bedPos)
                        local lerpAmount = bedassistsmoothness.Value / 15
                        camera.CFrame = currentCFrame:Lerp(targetCFrame, math.min(getBedAimSpeed(bedassistsmoothness.Value, dt), 0.95))
                    end
                end)
                table.insert(Connections, connection)
            else
                for _, v in pairs(Connections) do
                    pcall(function()
                        v:Disconnect()
                    end)
                end
                Connections = {}
                table.clear(beds)
                camera.CameraType = Enum.CameraType.Custom
            end
        end,
        Tooltip = "Smoothly aims your camera at the closest enemy bed within range."
    })

    bedassistrange = BedAssist:CreateSlider({
        Name = "Assist Range",
        Min = 10,
        Max = 100,
        Function = function(val) end,
        Default = 30,
        Suffix = function(val) 
            return val == 1 and "stud" or "studs" 
        end
    })

    bedassistsmoothness = BedAssist:CreateSlider({
        Name = "Aim Speed",
        Min = 1,
        Max = 20,
        Function = function(val) end,
        Default = 6
    })

    bedassistangle = BedAssist:CreateSlider({
        Name = "Max Angle",
        Min = 10,
        Max = 360,
        Function = function(val) end,
        Default = 70
    })

    bedassistfirstperson = BedAssist:CreateToggle({
        Name = "First Person Only",
        Function = function() end,
        Default = false,
        Tooltip = "Only activates in first-person mode."
    })

    bedassistshopcheck = BedAssist:CreateToggle({
        Name = "Shop Check",
        Function = function() end,
        Default = false,
        Tooltip = "Disables aiming when in the shop menu."
    })

	bedassisthandcheck = BedAssist:CreateToggle({
		Name = "Hand Check",
		Function = function() end,
		Default = true,
		Tooltip = "Checks if you are holding a pickaxe"
	})

	bedassistlowestblock = BedAssist:CreateToggle({
		Name = "Target Lowest Block",
		Function = function() end,
		Default = false,
		Tooltip = "Targets the enemy bed at the lowest Y position instead of the closest"
	})

    table.insert(Connections, collectionService:GetInstanceAddedSignal("bed"):Connect(function(bed)
        table.insert(beds, bed)
    end))

    table.insert(Connections, collectionService:GetInstanceRemovedSignal("bed"):Connect(function(bed)
        local i = table.find(beds, bed)
        if i then
            table.remove(beds, i)
        end
    end))
end)

run(function()
	local DRBedAlarm
	local DetectionRange
	local RepeatNotifications
	local NotificationDelay
	local UseDisplayName
	local NotifyKits
	local TepearlCheck
	local TepearlRange
	local HighlightEnemies
	local HighlightColor
	local PlayAlarmSound
	local UseCustomSound
	local AlarmSoundId
	local AlarmVolume
	local customAlarmSound = nil
	local AlarmActive = false
	local PlayersNearBed = {}
	local LastNotificationTime = {}
	local CachedBed = nil
	local CachedBedPosition = nil
	local LastBedCheck = 0
	local PearlCache = {} 
	local LastPearlCheck = {}
	local ActiveHighlights = {}
	local LastAlarmSoundTick = 0
	
	local function getKitName(kitId)
		if bedwars.BedwarsKitMeta[kitId] then
			return bedwars.BedwarsKitMeta[kitId].name
		end
		return kitId:gsub("_", " "):gsub("^%l", string.upper)
	end
	
	local function getOwnBed()
		local currentTime = tick()
		
		if CachedBed and CachedBed.Parent and (currentTime - LastBedCheck) < 2 then
			return CachedBed, CachedBedPosition
		end
		
		if not entitylib.isAlive then 
			CachedBed = nil
			CachedBedPosition = nil
			return nil 
		end
		
		local playerTeam = lplr:GetAttribute('Team')
		if not playerTeam then 
			CachedBed = nil
			CachedBedPosition = nil
			return nil 
		end
		
		local tagged = collectionService:GetTagged('bed')
		for _, bed in ipairs(tagged) do
			if bed:GetAttribute('Team'..playerTeam..'NoBreak') then
				CachedBed = bed
				CachedBedPosition = bed.Position
				LastBedCheck = currentTime
				return bed, CachedBedPosition
			end
		end
		
		CachedBed = nil
		CachedBedPosition = nil
		return nil
	end
	
	local function getPlayerName(ent)
		if not ent.Player then return ent.Character.Name end
		return UseDisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name
	end
	
	local function getPlayerKit(ent)
		if not ent.Player then return nil end
		local kit = ent.Player:GetAttribute('PlayingAsKits')
		if kit and kit ~= 'none' then
			return getKitName(kit)
		end
		return nil
	end
	
	local function isHoldingPearl(ent, currentTime)
		if not ent.Player then return false end
		
		local lastCheck = LastPearlCheck[ent] or 0
		if (currentTime - lastCheck) < 0.5 and PearlCache[ent] ~= nil then
			return PearlCache[ent]
		end
		
		local inventory = store.inventories[ent.Player]
		if not inventory then 
			PearlCache[ent] = false
			LastPearlCheck[ent] = currentTime
			return false 
		end
		
		local handItem = inventory.hand
		
		if handItem and handItem.itemType then
			local itemType = handItem.itemType:lower()
			local hasPearl = itemType == 'telepearl' or itemType == 'teleport_pearl' or itemType:find('pearl', 1, true)
			PearlCache[ent] = hasPearl
			LastPearlCheck[ent] = currentTime
			return hasPearl
		end
		
		PearlCache[ent] = false
		LastPearlCheck[ent] = currentTime
		return false
	end
	
	local function createHighlight(ent)
		if not HighlightEnemies.Enabled then return end
		if ActiveHighlights[ent] then return end
		
		local character = ent.Character
		if not character then return end
		
		local highlight = Instance.new("Highlight")
		highlight.Name = "DRBedAlarmHighlight"
		highlight.Adornee = character
		local hue, sat, val = HighlightColor.Hue, HighlightColor.Sat, HighlightColor.Value
		local color = Color3.fromHSV(hue, sat, val)
		highlight.FillColor = color
		highlight.OutlineColor = color
		highlight.FillTransparency = 0.5
		highlight.OutlineTransparency = 0
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		highlight.Parent = character
		
		ActiveHighlights[ent] = highlight
	end
	
	local function removeHighlight(ent)
		if ActiveHighlights[ent] then
			ActiveHighlights[ent]:Destroy()
			ActiveHighlights[ent] = nil
		end
	end
	
	local function playAlarm(bedPosition, entPosition)
		if not PlayAlarmSound.Enabled then return end
		if os.time() < AlarmSoundTick then return end
		AlarmSoundTick = os.time() + 1.2

		if UseCustomSound and UseCustomSound.Enabled and AlarmSoundId and AlarmSoundId.Value and AlarmSoundId.Value ~= '' then
			pcall(function()
				if not customAlarmSound or not customAlarmSound.Parent then
					customAlarmSound = Instance.new('Sound')
					customAlarmSound.Parent = workspace
				end
				customAlarmSound.SoundId = 'rbxassetid://' .. AlarmSoundId.Value
				customAlarmSound.Volume = AlarmVolume.Value
				customAlarmSound:Play()
			end)
			return
		end

		local distance = entPosition and (bedPosition - entPosition).Magnitude or 0
		local soundId = distance >= 30 and bedwars.SoundList.BED_ALARM_TRIGGERED_FAR or bedwars.SoundList.BED_ALARM
		pcall(function()
			bedwars.SoundManager:playSound(soundId, {
				volumeMultiplier = AlarmVolume.Value
			})
		end)
	end
	
	local function stopAlarm()
	end
	
	local function createNotification(ent, hasPearl)
		local playerName = getPlayerName(ent)
		local message = playerName..' is near your bed!'
		
		if hasPearl then
			message = playerName..' is near your bed WITH A PEARL!'
		end
		
		if NotifyKits.Enabled then
			local kit = getPlayerKit(ent)
			if kit then
				if hasPearl then
					message = playerName..' is near your bed WITH A PEARL! (Kit: '..kit..')'
				else
					message = playerName..' is near your bed! (Kit: '..kit..')'
				end
			end
		end
		
		notif('Bed Alarm', message, 3)
	end
	
	local lastCheckTime = 0
	local function checkPlayers()
		if not DRBedAlarm.Enabled then return end
		if not entitylib.isAlive then return end
		
		local currentTime = tick()
		
		if (currentTime - lastCheckTime) < 0.1 then
			return
		end
		lastCheckTime = currentTime
		
		local bed, bedPosition = getOwnBed()
		if not bed or not bedPosition then return end
		
		local currentPlayersNear = {}
		local normalRange = DetectionRange.Value
		local pearlRangeEnabled = TepearlCheck.Enabled
		local pearlRange = pearlRangeEnabled and TepearlRange.Value or normalRange
		
		local normalRangeSq = normalRange * normalRange
		local pearlRangeSq = pearlRange * pearlRange
		
		local anyoneNear = false
		local lastNearEnt = nil
		
		for _, ent in ipairs(entitylib.List) do
			if not ent.Targetable then continue end
			if not ent.Player then continue end
			if getAccountTier(ent.Player) >= 4 and getAccountTier(ent.Player) < 99 and getAccountTier(lplr) == 0 then continue end


			local distanceVector = ent.RootPart.Position - bedPosition
			local distanceSq = distanceVector.X * distanceVector.X + distanceVector.Y * distanceVector.Y + distanceVector.Z * distanceVector.Z
			
			local hasPearl = false
			local inRange = false
			
			if pearlRangeEnabled and distanceSq <= pearlRangeSq then
				hasPearl = isHoldingPearl(ent, currentTime)
				if hasPearl then
					inRange = true
				end
			end
			
			if not inRange and distanceSq <= normalRangeSq then
				inRange = true
			end
			
			if inRange then
				currentPlayersNear[ent] = true
				anyoneNear = true
				lastNearEnt = ent
				
				createHighlight(ent)
				
				local shouldNotify = false
				
				if not PlayersNearBed[ent] then
					shouldNotify = true
				elseif RepeatNotifications.Enabled then
					local lastTime = LastNotificationTime[ent] or 0
					if currentTime - lastTime >= NotificationDelay.Value then
						shouldNotify = true
					end
				end
				
				if shouldNotify then
					createNotification(ent, hasPearl)
					LastNotificationTime[ent] = currentTime
					if PlayAlarmSound.Enabled and tick() - LastAlarmSoundTick >= NotificationDelay.Value then
						LastAlarmSoundTick = tick()
						local distance = (bedPosition - ent.RootPart.Position).Magnitude
						local soundId = distance >= 30 and bedwars.SoundList.BED_ALARM_TRIGGERED_FAR or bedwars.SoundList.BED_ALARM
						pcall(function()
							bedwars.SoundManager:playSound(soundId, {
								volumeMultiplier = AlarmVolume.Value
							})
						end)
					end
				end
			else
				removeHighlight(ent)
			end
		end
		
		for ent, _ in pairs(ActiveHighlights) do
			if not currentPlayersNear[ent] then
				removeHighlight(ent)
			end
		end
		
		PlayersNearBed = currentPlayersNear
	end
	
	DRBedAlarm = vape.Categories.Utility:CreateModule({
		Name = 'DRBedAlarm',
		Function = function(callback)
			if callback then
				local bed = getOwnBed()
				if not bed then
					notif('DRBedAlarm', 'Cannot locate your bed!', 3)
					DRBedAlarm:Toggle()
					return
				end
				
				AlarmActive = true
				PlayersNearBed = {}
				LastNotificationTime = {}
				PearlCache = {}
				LastPearlCheck = {}
				ActiveHighlights = {}
				lastCheckTime = 0
				
				DRBedAlarm:Clean(task.spawn(function()
					while DRBedAlarm.Enabled do
						checkPlayers()
						task.wait(0.1)
					end
				end))
			else
				AlarmActive = false
				
				stopAlarm()
				AlarmSoundTick = 0
				
				for ent, highlight in pairs(ActiveHighlights) do
					if highlight then
						highlight:Destroy()
					end
				end
				
				table.clear(PlayersNearBed)
				table.clear(LastNotificationTime)
				table.clear(PearlCache)
				table.clear(LastPearlCheck)
				table.clear(ActiveHighlights)
				CachedBed = nil
				CachedBedPosition = nil
			end
		end,
		Tooltip = 'Alerts you when enemies are near your bed'
	})
	
	DetectionRange = DRBedAlarm:CreateSlider({
		Name = 'Detection Range',
		Function = function() end,
		Default = 30,
		Min = 10,
		Max = 100,
		Tooltip = 'Distance in studs to detect players near bed'
	})
	
	TepearlCheck = DRBedAlarm:CreateToggle({
		Name = 'Telepearl Check',
		Function = function(callback)
			if TepearlRange and TepearlRange.Object then
				TepearlRange.Object.Visible = callback
			end
		end,
		Default = false,
		Tooltip = 'Extended detection range for players holding pearls'
	})
	
	TepearlRange = DRBedAlarm:CreateSlider({
		Name = 'Pearl Range',
		Function = function() end,
		Default = 250,
		Min = 100,
		Max = 500,
		Visible = false,
		Tooltip = 'Detection range for players with pearls'
	})
	
	RepeatNotifications = DRBedAlarm:CreateToggle({
		Name = 'Repeat Notifications',
		Function = function(callback)
			if NotificationDelay and NotificationDelay.Object then
				NotificationDelay.Object.Visible = callback
			end
		end,
		Default = false,
		Tooltip = 'Continue notifying while players remain near bed'
	})
	
	NotificationDelay = DRBedAlarm:CreateSlider({
		Name = 'Notification Delay',
		Function = function() end,
		Default = 5,
		Min = 1,
		Max = 10,
		Visible = false,
		Tooltip = 'Seconds between repeat notifications'
	})
	
	UseDisplayName = DRBedAlarm:CreateToggle({
		Name = 'Show Display Name',
		Function = function() end,
		Default = true,
		Tooltip = 'Show player display names instead of usernames'
	})
	
	NotifyKits = DRBedAlarm:CreateToggle({
		Name = 'Notify Kits',
		Function = function() end,
		Default = true,
		Tooltip = 'Include player kit in notification'
	})
	
	HighlightEnemies = DRBedAlarm:CreateToggle({
		Name = 'Highlight Enemies',
		Function = function(callback)
			if HighlightColor and HighlightColor.Object then
				HighlightColor.Object.Visible = callback
			end
			
			if not callback then
				for ent, highlight in pairs(ActiveHighlights) do
					if highlight then
						highlight:Destroy()
					end
				end
				table.clear(ActiveHighlights)
			end
		end,
		Default = false,
		Tooltip = 'Highlight enemies near your bed through walls'
	})
	
	HighlightColor = DRBedAlarm:CreateColorSlider({
		Name = 'Highlight Color',
		Function = function(hue, sat, val)
			local newColor = Color3.fromHSV(hue, sat, val)
			for ent, highlight in pairs(ActiveHighlights) do
				if highlight then
					highlight.FillColor = newColor
					highlight.OutlineColor = newColor
				end
			end
		end,
		Default = 1,
		Visible = false,
		Tooltip = 'Color of the enemy highlight'
	})
	
	PlayAlarmSound = DRBedAlarm:CreateToggle({
		Name = 'Play Alarm Sound',
		Function = function(callback)
			if AlarmVolume and AlarmVolume.Object then
				AlarmVolume.Object.Visible = callback
			end
			if UseCustomSound and UseCustomSound.Object then
				UseCustomSound.Object.Visible = callback
			end
			if not callback then
				stopAlarm()
				if customAlarmSound and customAlarmSound.Parent then
					customAlarmSound:Stop()
				end
			end
		end,
		Default = false,
		Tooltip = 'Play alarm sound when enemies are near bed'
	})
	
	AlarmVolume = DRBedAlarm:CreateSlider({
		Name = 'Alarm Volume',
		Function = function() end,
		Default = 1.5,
		Min = 0.1,
		Max = 3,
		Decimal = 5,
		Visible = false,
		Tooltip = 'Volume multiplier for the alarm sound'
	})

	UseCustomSound = DRBedAlarm:CreateToggle({
		Name = 'Use Custom Sound',
		Function = function(callback)
			if AlarmSoundId and AlarmSoundId.Object then
				AlarmSoundId.Object.Visible = callback
			end
			if not callback and customAlarmSound and customAlarmSound.Parent then
				customAlarmSound:Stop()
			end
		end,
		Default = false,
		Visible = false,
		Tooltip = 'Use a custom Roblox sound ID instead of the default alarm'
	})

	AlarmSoundId = DRBedAlarm:CreateTextBox({
		Name = 'Custom Sound ID',
		Default = '131961136',
		Visible = false,
		Tooltip = 'Enter a Roblox asset sound ID to play yo shit'
	})
end)

run(function()
	local InfKrystal
	local UPDATE_INTERVAL = 0.016
	local lastUpdateTime = 0
	local renderStepName = 'InfiniteKrystalMovement'

	InfKrystal = vape.Categories.Kits:CreateModule({
		Name = 'InfKrystal',
		Tooltip = 'Infinite Krystal movement',
		Function = function(callback)
			if callback then
				lastUpdateTime = 0

				runService:BindToRenderStep(
					renderStepName,
					Enum.RenderPriority.Character.Value + 2,
					function()
						local currentTime = tick()

						if currentTime - lastUpdateTime < UPDATE_INTERVAL then
							return
						end

						lastUpdateTime = currentTime

						pcall(function()
							bedwars.GlacialSkaterController:updateMomentum(100, "newValue")
						end)
					end
				)
			else
				runService:UnbindFromRenderStep(renderStepName)

				pcall(function()
					bedwars.GlacialSkaterController:updateMomentum(0, "newValue")
				end)
			end
		end
	})
end)

run(function()
	local LootESP
	local IronToggle
	local DiamondToggle
	local EmeraldToggle
	local Reference = {}
	local Folder = Instance.new('Folder')
	Folder.Parent = vape.gui
	
	local CollectionService = collectionService
	
	local lootTypes = {
		iron = {
			keywords = {'iron'},
			color = Color3.fromRGB(200, 200, 200),
			icon = 'iron',
			displayName = 'IRON'
		},
		diamond = {
			keywords = {'diamond'},
			color = Color3.fromRGB(85, 200, 255),
			icon = 'diamond',
			displayName = 'DIAMOND'
		},
		emerald = {
			keywords = {'emerald'},
			color = Color3.fromRGB(0, 255, 100),
			icon = 'emerald',
			displayName = 'EMERALD'
		}
	}
	
	local function getLootType(itemName)
		local nameLower = itemName:lower()
		for lootType, config in pairs(lootTypes) do
			for _, keyword in ipairs(config.keywords) do
				if nameLower:find(keyword, 1, true) then 
					return lootType, config
				end
			end
		end
		return nil
	end
	
	local function isLootEnabled(lootType)
		if lootType == 'iron' then
			return IronToggle.Enabled
		elseif lootType == 'diamond' then
			return DiamondToggle.Enabled
		elseif lootType == 'emerald' then
			return EmeraldToggle.Enabled
		end
		return false
	end
	
	local function getProperIcon(lootType)
		local icon = bedwars.getIcon({itemType = lootType}, true)
		
		if not icon or icon == "" then
			return nil
		end
		
		return icon
	end
	
	local function Added(lootHandle, lootType, config)
		if not isLootEnabled(lootType) then return end
		if Reference[lootHandle] then return end 
		
		local billboard = Instance.new('BillboardGui')
		billboard.Parent = Folder
		billboard.Name = lootType
		billboard.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
		billboard.Size = UDim2.fromOffset(40, 40)
		billboard.AlwaysOnTop = true
		billboard.ClipsDescendants = false
		billboard.Adornee = lootHandle
		
		local blur = addBlur(billboard)
		blur.Visible = true 
		
		local iconImage = getProperIcon(config.icon)
		
		if iconImage then
			local image = Instance.new('ImageLabel')
			image.Size = UDim2.fromOffset(40, 40)
			image.Position = UDim2.fromScale(0.5, 0.5)
			image.AnchorPoint = Vector2.new(0.5, 0.5)
			image.BackgroundColor3 = Color3.new(0, 0, 0) 
			image.BackgroundTransparency = 0.3 
			image.BorderSizePixel = 0
			image.Image = iconImage
			image.Parent = billboard
			
			local uicorner = Instance.new('UICorner')
			uicorner.CornerRadius = UDim.new(0, 4)
			uicorner.Parent = image
		else
			local frame = Instance.new('Frame')
			frame.Size = UDim2.fromScale(1, 1)
			frame.BackgroundColor3 = Color3.new(0, 0, 0) 
			frame.BackgroundTransparency = 0.3 
			frame.BorderSizePixel = 0
			frame.Parent = billboard
			
			local uicorner = Instance.new('UICorner')
			uicorner.CornerRadius = UDim.new(0, 4)
			uicorner.Parent = frame
			
			local textLabel = Instance.new('TextLabel')
			textLabel.Size = UDim2.fromScale(1, 1)
			textLabel.Position = UDim2.fromScale(0.5, 0.5)
			textLabel.AnchorPoint = Vector2.new(0.5, 0.5)
			textLabel.BackgroundTransparency = 1
			textLabel.Text = config.displayName
			textLabel.TextColor3 = config.color
			textLabel.TextScaled = true
			textLabel.Font = Enum.Font.GothamBold
			textLabel.TextStrokeTransparency = 0.5
			textLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
			textLabel.Parent = frame
		end
		
		Reference[lootHandle] = billboard
	end
	
	local function Removed(lootHandle)
		if Reference[lootHandle] then
			Reference[lootHandle]:Destroy()
			Reference[lootHandle] = nil
		end
	end
	
	local function findExistingLoot()
		local tagged = CollectionService:GetTagged('ItemDrop')
		for _, drop in ipairs(tagged) do
			local handle = drop:FindFirstChild('Handle')
			if handle then
				local lootType, config = getLootType(drop.Name)
				if lootType and isLootEnabled(lootType) then
					if not Reference[handle] then
						Added(handle, lootType, config)
					end
				end
			end
		end
	end
	
	local function refreshLootType(lootType)
		if not LootESP.Enabled then return end
		
		local enabled = isLootEnabled(lootType)
		
		if not enabled then
			for handle, billboard in pairs(Reference) do
				if billboard.Name == lootType then
					billboard:Destroy()
					Reference[handle] = nil
				end
			end
		else
			local tagged = CollectionService:GetTagged('ItemDrop')
			for _, drop in ipairs(tagged) do
				local handle = drop:FindFirstChild('Handle')
				if handle then
					local dropLootType, config = getLootType(drop.Name)
					if dropLootType == lootType and not Reference[handle] then
						Added(handle, lootType, config)
					end
				end
			end
		end
	end
	
	LootESP = vape.Categories.Render:CreateModule({
		Name = 'LootESP',
		Function = function(callback)
			if callback then
				findExistingLoot()
				
				LootESP:Clean(CollectionService:GetInstanceAddedSignal('ItemDrop'):Connect(function(drop)
					if not LootESP.Enabled then return end
					
					task.defer(function()
						local handle = drop:FindFirstChild('Handle')
						if not handle then return end
						
						local lootType, config = getLootType(drop.Name)
						if lootType and isLootEnabled(lootType) then
							Added(handle, lootType, config)
						end
					end)
				end))
				
				LootESP:Clean(CollectionService:GetInstanceRemovedSignal('ItemDrop'):Connect(function(drop)
					local handle = drop:FindFirstChild('Handle')
					if handle then
						Removed(handle)
					end
				end))
				
			else
				for handle, billboard in pairs(Reference) do
					billboard:Destroy()
				end
				table.clear(Reference)
			end
		end,
		Tooltip = 'ESP for loot drops (iron, diamond, emerald)'
	})
	
	IronToggle = LootESP:CreateToggle({
		Name = 'Iron',
		Function = function(callback)
			refreshLootType('iron')
		end,
		Default = true
	})
	
	DiamondToggle = LootESP:CreateToggle({
		Name = 'Diamond',
		Function = function(callback)
			refreshLootType('diamond')
		end,
		Default = true
	})
	
	EmeraldToggle = LootESP:CreateToggle({
		Name = 'Emerald',
		Function = function(callback)
			refreshLootType('emerald')
		end,
		Default = true
	})
end)
run(function()
	local ViewMatchHistory
	ViewMatchHistory = vape.Categories.Utility:CreateModule({
		Name = "ViewMatchHistory",
		Function = function(callback)
			if callback then
				ViewMatchHistory:Toggle(false)
				local controller = bedwars.MatchHistoryController or bedwars.MatchHistroyController
				local app = bedwars.MatchHistoryApp or bedwars.MatchHistroyApp
				if not (controller and controller.requestMatchHistory and app and bedwars.AppController) then
					warn('[Vape] Match History is unavailable in this BedWars version.')
					return
				end
				controller:requestMatchHistory(lplr.Name):andThen(function(data)
					if data then
						bedwars.AppController:openApp({app = app, appId = 'MatchHistoryApp'}, data)
					end
				end):catch(function(err)
					warn('[Vape] Could not load match history: ' .. tostring(err))
				end)
			else
				return
			end
		end,
		Tooltip = 'View your recent match history'
	})								
end)
run(function()
    local Beekeeper
    local CollectionToggle
	local LimitToNet
	local maxBeehiveLevel = 10
    local maxedBeehives = {}
    local maxedNotificationSent = {}
    local CollectionDelay
    local DelaySlider
    local RangeSlider
    local ESPToggle
    local BeesESP
    local BeesNotify
    local BeesBackground
    local BeesColor
    local BeehiveESP
    local ShowOtherBeehives
    local BeehiveBackground
    local BeehiveColor
    local AutoDeposit
    local DepositDelay
    local DepositDelaySlider
    local DepositRange
    local ESPLimitToNet  
    local collectionRunning = false
    local depositRunning = false
    local BeesFolder = Instance.new('Folder')
    BeesFolder.Parent = vape.gui
    local BeehiveFolder = Instance.new('Folder')
    BeehiveFolder.Parent = vape.gui
    local BeesReference = {}
    local BeehiveReference = {}
    local lastNotification = 0
    local spawnQueue = {}
    local notificationCooldown = 1

    local function sendNotification(count)
        notif("Bee ESP", string.format("%d bees spawned", count), 3)
    end

    local function processSpawnQueue()
        if #spawnQueue > 0 then
            local currentTime = tick()
            if currentTime - lastNotification >= notificationCooldown then
                sendNotification(#spawnQueue)
                lastNotification = currentTime
                spawnQueue = {}
            else
                task.delay(notificationCooldown - (currentTime - lastNotification), function()
                    if #spawnQueue > 0 then
                        sendNotification(#spawnQueue)
                        spawnQueue = {}
                    end
                end)
            end
        end
    end

    local function getBeeIcon()
        return bedwars.getIcon({itemType = 'bee'}, true)
    end

    local function AddedBee(v)
        if BeesReference[v] then return end
        local model = v.Parent
        if model then
            if model.Name:find("TamedBee") or model:FindFirstChild("TamedBee") then
                return 
            end
            
            if model:GetAttribute("IsTamed") or model:GetAttribute("Tamed") then
                return 
            end
            
            for _, tag in pairs(collectionService:GetTags(model)) do
                if tag:lower():find("tamed") then
                    return 
                end
            end
        end
        
        local billboard = Instance.new('BillboardGui')
        billboard.Parent = BeesFolder
        billboard.Name = 'bee'
        billboard.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
        billboard.Size = UDim2.fromOffset(36, 36)
        billboard.AlwaysOnTop = true
        billboard.ClipsDescendants = false
        billboard.Adornee = v
        
        local blur = addBlur(billboard)
        blur.Visible = BeesBackground.Enabled
        
        local image = Instance.new('ImageLabel')
        image.Size = UDim2.fromOffset(36, 36)
        image.Position = UDim2.fromScale(0.5, 0.5)
        image.AnchorPoint = Vector2.new(0.5, 0.5)
        image.BackgroundColor3 = Color3.fromHSV(BeesColor.Hue, BeesColor.Sat, BeesColor.Value)
        image.BackgroundTransparency = 1 - (BeesBackground.Enabled and BeesColor.Opacity or 0)
        image.BorderSizePixel = 0
        image.Image = getBeeIcon()
        image.Parent = billboard
        
        local uicorner = Instance.new('UICorner')
        uicorner.CornerRadius = UDim.new(0, 4)
        uicorner.Parent = image
        
        BeesReference[v] = billboard
        
        if BeesNotify.Enabled then
            table.insert(spawnQueue, {item = 'bee', time = tick()})
            processSpawnQueue()
        end
    end

    local function RemovedBee(v)
        if BeesReference[v] then
            BeesReference[v]:Destroy()
            BeesReference[v] = nil
        end
    end

    local function isMyBeehive(beehive)
        if not beehive then return false end
        local placedBy = beehive:GetAttribute("PlacedByUserId")
        return placedBy and placedBy == lplr.UserId
    end
    
    local function getBeehiveOwnerName(beehive)
        if not beehive then return "Unknown" end
        local placedBy = beehive:GetAttribute("PlacedByUserId")
        if not placedBy then return "Unknown" end
        
        local player = game.Players:GetPlayerByUserId(placedBy)
        if player then
            return player.Name
        end
        
        return "Player"
    end

    local function AddedBeehive(beehive)
        local isOwn = isMyBeehive(beehive)
        
        if not isOwn and not (ShowOtherBeehives and ShowOtherBeehives.Enabled) then 
            return 
        end
        
        if BeehiveReference[beehive] then return end
        
        local level = beehive:GetAttribute("Level") or 0
        local isMaxed = level >= maxBeehiveLevel and isOwn
        
        if isMaxed and isOwn then
            maxedBeehives[beehive] = true
        end
        
        local ownerName = isOwn and nil or getBeehiveOwnerName(beehive)
        local hasOwnerName = ownerName ~= nil
        
        local billboard = Instance.new('BillboardGui')
        billboard.Parent = BeehiveFolder
        billboard.Name = 'beehive-esp'
        billboard.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
        billboard.Size = isMaxed and UDim2.fromOffset(90, 40) or (hasOwnerName and UDim2.fromOffset(120, 40) or UDim2.fromOffset(80, 30))
        billboard.AlwaysOnTop = true
        billboard.ClipsDescendants = false
        billboard.Adornee = beehive
        
        local blur = addBlur(billboard)
        blur.Visible = BeehiveBackground.Enabled
        
        local frame = Instance.new('Frame')
        frame.Size = UDim2.fromScale(1, 1)
        frame.BackgroundColor3 = isMaxed and Color3.fromRGB(255, 50, 50) or Color3.fromHSV(BeehiveColor.Hue, BeehiveColor.Sat, BeehiveColor.Value)
        frame.BackgroundTransparency = 1 - (BeehiveBackground.Enabled and (isMaxed and 0.5 or BeehiveColor.Opacity) or 0)
        frame.BorderSizePixel = 0
        frame.Parent = billboard
        
        local uicorner = Instance.new('UICorner')
        uicorner.CornerRadius = UDim.new(0, 6)
        uicorner.Parent = frame
        
        if hasOwnerName then
            local nameLabel = Instance.new('TextLabel')
            nameLabel.Name = 'OwnerName'
            nameLabel.Size = UDim2.new(1, 0, 0.4, 0)
            nameLabel.Position = UDim2.new(0, 0, 0, -20)
            nameLabel.BackgroundTransparency = 1
            nameLabel.Text = ownerName
            nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
            nameLabel.TextSize = 12
            nameLabel.Font = Enum.Font.GothamBold
            nameLabel.TextStrokeTransparency = 0.5
            nameLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
            nameLabel.Parent = billboard
        end
        
        local homeImage = Instance.new('TextLabel')
        homeImage.Size = UDim2.fromOffset(20, 20)
        homeImage.Position = UDim2.new(0, 5, 0.5, 0)
        homeImage.AnchorPoint = Vector2.new(0, 0.5)
        homeImage.BackgroundTransparency = 1
        homeImage.Text = isOwn and "🏠" or "🏘️"
        homeImage.TextSize = 16
        homeImage.Parent = frame
        
        local beeImage = Instance.new('ImageLabel')
        beeImage.Size = UDim2.fromOffset(18, 18)
        beeImage.Position = UDim2.new(0.5, -5, 0.5, 0)
        beeImage.AnchorPoint = Vector2.new(0, 0.5)
        beeImage.BackgroundTransparency = 1
        beeImage.Image = getBeeIcon()
        beeImage.Parent = frame
        
        local levelLabel = Instance.new('TextLabel')
        levelLabel.Name = 'Level'
        levelLabel.Size = UDim2.new(0, 25, 1, 0)
        levelLabel.Position = UDim2.new(1, -30, 0, 0)
        levelLabel.BackgroundTransparency = 1
        levelLabel.Text = tostring(level)
        levelLabel.TextColor3 = isMaxed and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(255, 255, 255)
        levelLabel.TextSize = 16
        levelLabel.Font = Enum.Font.GothamBold
        levelLabel.TextStrokeTransparency = 0.5
        levelLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
        levelLabel.Parent = frame
        
        if isMaxed and isOwn then
            local maxText = Instance.new('TextLabel')
            maxText.Name = 'MaxText'
            maxText.Size = UDim2.new(1, 0, 0.4, 0)
            maxText.Position = UDim2.new(0, 0, 0, hasOwnerName and -40 or -20)
            maxText.BackgroundTransparency = 1
            maxText.Text = "MAX"
            maxText.TextColor3 = Color3.fromRGB(255, 50, 50)
            maxText.TextSize = 12
            maxText.Font = Enum.Font.GothamBold
            maxText.TextStrokeTransparency = 0.5
            maxText.TextStrokeColor3 = Color3.new(0, 0, 0)
            maxText.Parent = billboard
        end
        
        BeehiveReference[beehive] = {
            billboard = billboard,
            levelLabel = levelLabel,
            beehive = beehive,
            isMaxed = isMaxed,
            isOwn = isOwn
        }
        
        local function updateLevel()
            local level = beehive:GetAttribute("Level") or 0
            local isMaxed = level >= maxBeehiveLevel and isOwn
            
            if isMaxed and isOwn then
                maxedBeehives[beehive] = true
                
                if not maxedNotificationSent[beehive] then
                    notif("Bee Keeper", "Beehive is full (MAX)", 3)
                    maxedNotificationSent[beehive] = true
                end
                
                if BeehiveReference[beehive] and BeehiveReference[beehive].billboard then
                    local maxText = BeehiveReference[beehive].billboard:FindFirstChild("MaxText")
                    if not maxText then
                        maxText = Instance.new('TextLabel')
                        maxText.Name = 'MaxText'
                        maxText.Size = UDim2.new(1, 0, 0.4, 0)
                        maxText.Position = UDim2.new(0, 0, 0, hasOwnerName and -40 or -20)
                        maxText.BackgroundTransparency = 1
                        maxText.Text = "MAX"
                        maxText.TextColor3 = Color3.fromRGB(255, 50, 50)
                        maxText.TextSize = 12
                        maxText.Font = Enum.Font.GothamBold
                        maxText.TextStrokeTransparency = 0.5
                        maxText.TextStrokeColor3 = Color3.new(0, 0, 0)
                        maxText.Parent = BeehiveReference[beehive].billboard
                    end
                    
                    local frame = BeehiveReference[beehive].billboard:FindFirstChild("Frame")
                    if frame then
                        frame.BackgroundColor3 = Color3.fromRGB(255, 50, 50)
                        frame.BackgroundTransparency = 1 - (BeehiveBackground.Enabled and 0.5 or 0)
                    end
                end
            else
                if isOwn then
                    maxedBeehives[beehive] = nil
                    maxedNotificationSent[beehive] = nil
                end
                
                if BeehiveReference[beehive] and BeehiveReference[beehive].billboard then
                    local maxText = BeehiveReference[beehive].billboard:FindFirstChild("MaxText")
                    if maxText then
                        maxText:Destroy()
                    end
                    
                    local frame = BeehiveReference[beehive].billboard:FindFirstChild("Frame")
                    if frame then
                        frame.BackgroundColor3 = Color3.fromHSV(BeehiveColor.Hue, BeehiveColor.Sat, BeehiveColor.Value)
                        frame.BackgroundTransparency = 1 - (BeehiveBackground.Enabled and BeehiveColor.Opacity or 0)
                    end
                end
            end
            
            if BeehiveReference[beehive] and BeehiveReference[beehive].levelLabel then
                BeehiveReference[beehive].levelLabel.Text = tostring(level)
            end
            
            if BeehiveReference[beehive] then
                BeehiveReference[beehive].isMaxed = isMaxed
            end
        end
        
        updateLevel()
        
        if isOwn then
            Beekeeper:Clean(beehive:GetAttributeChangedSignal("Level"):Connect(updateLevel))
        else
            Beekeeper:Clean(beehive:GetAttributeChangedSignal("Level"):Connect(function()
                local level = beehive:GetAttribute("Level") or 0
                if BeehiveReference[beehive] and BeehiveReference[beehive].levelLabel then
                    BeehiveReference[beehive].levelLabel.Text = tostring(level)
                end
            end))
        end
    end


    local function RemovedBeehive(beehive)
        if BeehiveReference[beehive] then
            BeehiveReference[beehive].billboard:Destroy()
            BeehiveReference[beehive] = nil
        end
    end

    local function setupBeesESP()
        for _, v in collectionService:GetTagged('bee') do
            if v:IsA("Model") and v.PrimaryPart then
                if not v.Name:find("TamedBee") and not v:FindFirstChild("TamedBee") then
                    AddedBee(v.PrimaryPart)
                end
            end
        end

        Beekeeper:Clean(collectionService:GetInstanceAddedSignal('bee'):Connect(function(v)
            if v:IsA("Model") and v.PrimaryPart then
                task.wait(0.1)
                if not v.Name:find("TamedBee") and not v:FindFirstChild("TamedBee") then
                    AddedBee(v.PrimaryPart)
                end
            end
        end))

        Beekeeper:Clean(collectionService:GetInstanceRemovedSignal('bee'):Connect(function(v)
            if v.PrimaryPart then
                RemovedBee(v.PrimaryPart)
            end
        end))
        

    end

    local function setupBeehiveESP()
        for _, beehive in collectionService:GetTagged('beehive') do
            AddedBeehive(beehive)
        end

        Beekeeper:Clean(collectionService:GetInstanceAddedSignal('beehive'):Connect(function(beehive)
            task.wait(0.1)
            AddedBeehive(beehive)
        end))

        Beekeeper:Clean(collectionService:GetInstanceRemovedSignal('beehive'):Connect(function(beehive)
            RemovedBeehive(beehive)
        end))
    end

    local function isHoldingBeeNet()
        if not store.hand or not store.hand.tool then return false end
        return store.hand.tool.Name == 'bee_net' or store.hand.tool.Name == 'bee-net'
    end

    local function startCollection()
        collectionRunning = true
        task.spawn(function()
            while collectionRunning and Beekeeper.Enabled and CollectionToggle.Enabled do
                if not entitylib.isAlive then 
                    task.wait(0.1) 
                    continue 
                end
                
                if LimitToNet.Enabled and not isHoldingBeeNet() then
                    task.wait(0.5)
                    continue
                end
                
                local localPosition = entitylib.character.RootPart.Position
                local range = RangeSlider.Value
                local beesFound = false
                
                for _, v in collectionService:GetTagged('bee') do
                    if not collectionRunning or not Beekeeper.Enabled or not CollectionToggle.Enabled then 
                        break 
                    end
                    
                    if LimitToNet.Enabled and not isHoldingBeeNet() then
                        break
                    end
                    
                    if v:IsA("Model") and v.PrimaryPart then
                        local beePos = v.PrimaryPart.Position
                        local distance = (localPosition - beePos).Magnitude
                        
                        if distance <= range then
                            beesFound = true
                            
                            if CollectionDelay.Enabled and DelaySlider.Value > 0 then
                                task.wait(DelaySlider.Value)
                            end
                            
                            if LimitToNet.Enabled and not isHoldingBeeNet() then
                                break
                            end
                            
                            local beeId = v:GetAttribute('BeeId')
                            if beeId then
                                bedwars.Client:Get(remotes.BeePickup):SendToServer({beeId = beeId})
                                task.wait(0.1)
                            end
                        end
                    end
                end
                
                if not beesFound then
                    task.wait(0.2)
                else
                    task.wait(0.1)
                end
            end
            collectionRunning = false
        end)
    end

    local function startDeposit()
        depositRunning = true
        task.spawn(function()
            while depositRunning and Beekeeper.Enabled and AutoDeposit.Enabled do
                if not entitylib.isAlive then 
                    task.wait(0.1) 
                    continue 
                end
                
                local currentTool = store.hand and store.hand.tool
                if not currentTool or currentTool.Name ~= 'bee' then
                    task.wait(0.1)
                    continue
                end
                
                local localPosition = entitylib.character.RootPart.Position
                local range = DepositRange.Value
                local depositedThisCycle = false
                
                local availableBeehives = {}
                for _, beehive in collectionService:GetTagged('beehive') do
                    if isMyBeehive(beehive) and not maxedBeehives[beehive] then
                        local beehivePos = beehive.Position
                        local distance = (localPosition - beehivePos).Magnitude
                        
                        if distance <= range then
                            table.insert(availableBeehives, {
                                beehive = beehive,
                                distance = distance
                            })
                        end
                    end
                end
                
                table.sort(availableBeehives, function(a, b)
                    return a.distance < b.distance
                end)
                
                for _, beehiveData in ipairs(availableBeehives) do
                    if not depositRunning or not Beekeeper.Enabled or not AutoDeposit.Enabled then 
                        break 
                    end
                    local beehive = beehiveData.beehive
                    if maxedBeehives[beehive] then
                        continue
                    end
                    
                    local prompt = beehive:FindFirstChildOfClass("ProximityPrompt")
                    
                    if prompt and prompt.Enabled then
                        if DepositDelay.Enabled and DepositDelaySlider.Value > 0 then
                            local originalDuration = prompt.HoldDuration
                            prompt.HoldDuration = DepositDelaySlider.Value
                            
                            if fireproximityprompt then
                                fireproximityprompt(prompt)
                            else
                                prompt:InputHoldBegin()
                                task.wait(DepositDelaySlider.Value)
                                prompt:InputHoldEnd()
                            end
                            
                            task.wait(DepositDelaySlider.Value + 0.1)
                            prompt.HoldDuration = originalDuration
                        else
                            if fireproximityprompt then
                                fireproximityprompt(prompt)
                            else
                                prompt:InputHoldBegin()
                                prompt:InputHoldEnd()
                            end
                            task.wait(0.1)
                        end
                        
                        depositedThisCycle = true
                        break 
                    end
                end
                
                if not depositedThisCycle and #availableBeehives > 0 then
                    local allMaxed = true
                    for _, beehiveData in ipairs(availableBeehives) do
                        if not maxedBeehives[beehiveData.beehive] then
                            allMaxed = false
                            break
                        end
                    end
                    
                    if allMaxed then
                        notif("Bee Keeper", "All nearby beehives are full", 3)
                    end
                end
                
                task.wait(depositedThisCycle and 0.3 or 0.2)
            end
            depositRunning = false
        end)
    end

    Beekeeper = vape.Categories.Kits:CreateModule({
        Name = 'AutoBeekeeper',
        Function = function(callback)
            if callback then
                if ESPToggle.Enabled then
                    if BeesESP.Enabled then
                        setupBeesESP()
                    end
                    if BeehiveESP.Enabled then
                        setupBeehiveESP()
                    end
                end
                
                if CollectionToggle.Enabled then
                    startCollection()
                end
                
                if AutoDeposit.Enabled then
                    startDeposit()
                end
                
                local _bkLastUpdate = 0
                Beekeeper:Clean(runService.Heartbeat:Connect(function()
                    if not ESPToggle.Enabled then return end
                    local _now = tick()
                    if _now - _bkLastUpdate < 0.2 then return end
                    _bkLastUpdate = _now
                    
                    for v, billboard in pairs(BeesReference) do
                        if not v or not v.Parent then
                            RemovedBee(v)
                            continue
                        end

                        local shouldShow = true

                        if ESPLimitToNet.Enabled and not isHoldingBeeNet() then
                            shouldShow = false
                        end

                        billboard.Enabled = shouldShow
                    end
                    
                    for beehive, ref in pairs(BeehiveReference) do
                        if not beehive or not beehive.Parent then
                            RemovedBeehive(beehive)
                            continue
                        end

                        local shouldShow = true

                        if ESPLimitToNet.Enabled and not isHoldingBeeNet() then
                            shouldShow = false
                        end

                        if ref.billboard then
                            ref.billboard.Enabled = shouldShow
                        end
                    end
                end))
            else
                collectionRunning = false
                depositRunning = false
                BeesFolder:ClearAllChildren()
                BeehiveFolder:ClearAllChildren()
                table.clear(BeesReference)
                table.clear(BeehiveReference)
                table.clear(spawnQueue)
                lastNotification = 0
            end
        end,
        Tooltip = 'Automatically collects bees and manages beehives'
    })
    
    CollectionToggle = Beekeeper:CreateToggle({
        Name = 'Auto Collect',
        Default = true,
        Tooltip = 'Automatically collect bees',
        Function = function(callback)
            if LimitToNet and LimitToNet.Object then LimitToNet.Object.Visible = callback end
            if CollectionDelay and CollectionDelay.Object then CollectionDelay.Object.Visible = callback end
            if DelaySlider and DelaySlider.Object then DelaySlider.Object.Visible = (callback and CollectionDelay.Enabled) end
            if RangeSlider and RangeSlider.Object then RangeSlider.Object.Visible = callback end
            
            if callback and Beekeeper.Enabled then
                startCollection()
            else
                collectionRunning = false
            end
        end
    })
    
    LimitToNet = Beekeeper:CreateToggle({
        Name = 'Limit to Net',
        Default = false,
        Tooltip = 'Only collect bees when holding bee net'
    })
    
    CollectionDelay = Beekeeper:CreateToggle({
        Name = 'Collection Delay',
        Default = false,
        Tooltip = 'Add delay before collecting bees',
        Function = function(callback)
            if DelaySlider and DelaySlider.Object then
                DelaySlider.Object.Visible = callback
            end
        end
    })
    
    DelaySlider = Beekeeper:CreateSlider({
        Name = 'Delay',
        Min = 0,
        Max = 2,
        Default = 0.5,
        Decimal = 10,
        Suffix = 's',
        Tooltip = 'Delay in seconds before collecting'
    })
    
    RangeSlider = Beekeeper:CreateSlider({
        Name = 'Range',
        Min = 1, 
        Max = 30,
        Default = 18,
        Decimal = 1,
        Suffix = ' studs',
        Tooltip = 'Control distance you want to collect bees'
    })
    
    ESPToggle = Beekeeper:CreateToggle({
        Name = 'ESP',
        Default = true,
        Tooltip = 'ESP for bees and beehives',
		Function = function(callback)
			if BeesESP and BeesESP.Object then BeesESP.Object.Visible = callback end
			if BeehiveESP and BeehiveESP.Object then BeehiveESP.Object.Visible = callback end
			if ESPLimitToNet and ESPLimitToNet.Object then ESPLimitToNet.Object.Visible = callback end

			if not callback then
				if BeesNotify and BeesNotify.Object then BeesNotify.Object.Visible = false end
				if BeesBackground and BeesBackground.Object then BeesBackground.Object.Visible = false end
				if BeesColor and BeesColor.Object then BeesColor.Object.Visible = false end
				if ShowOtherBeehives and ShowOtherBeehives.Object then ShowOtherBeehives.Object.Visible = false end
				if BeehiveBackground and BeehiveBackground.Object then BeehiveBackground.Object.Visible = false end
				if BeehiveColor and BeehiveColor.Object then BeehiveColor.Object.Visible = false end
			else
				if BeesESP and BeesESP.Enabled then
					if BeesNotify and BeesNotify.Object then BeesNotify.Object.Visible = true end
					if BeesBackground and BeesBackground.Object then BeesBackground.Object.Visible = true end
					if BeesColor and BeesColor.Object then BeesColor.Object.Visible = BeesBackground.Enabled end
				end
				if BeehiveESP and BeehiveESP.Enabled then
					if ShowOtherBeehives and ShowOtherBeehives.Object then ShowOtherBeehives.Object.Visible = true end
					if BeehiveBackground and BeehiveBackground.Object then BeehiveBackground.Object.Visible = true end
					if BeehiveColor and BeehiveColor.Object then BeehiveColor.Object.Visible = BeehiveBackground.Enabled end
				end
			end

			if Beekeeper.Enabled then
				if callback then
					if BeesESP.Enabled then setupBeesESP() end
					if BeehiveESP.Enabled then setupBeehiveESP() end
				else
					BeesFolder:ClearAllChildren()
					BeehiveFolder:ClearAllChildren()
					table.clear(BeesReference)
					table.clear(BeehiveReference)
				end
			end
		end
    })
    
    ESPLimitToNet = Beekeeper:CreateToggle({
        Name = 'Limit to Net',
        Default = false,
        Tooltip = 'Only show ESP when holding bee net'
    })
    
    BeesESP = Beekeeper:CreateToggle({
        Name = 'Bees',
        Default = false,
        Tooltip = 'Show bee locations',
        Function = function(callback)
            if BeesNotify and BeesNotify.Object then BeesNotify.Object.Visible = callback end
            if BeesBackground and BeesBackground.Object then BeesBackground.Object.Visible = callback end
            if BeesColor and BeesColor.Object then BeesColor.Object.Visible = callback end
            
            if Beekeeper.Enabled and ESPToggle.Enabled then
                if callback then setupBeesESP() else
                    BeesFolder:ClearAllChildren()
                    table.clear(BeesReference)
                end
            end
        end
    })
    
    BeesNotify = Beekeeper:CreateToggle({
        Name = 'Notify',
        Default = false,
        Tooltip = 'Get notifications when bees spawn'
    })
    
    BeesBackground = Beekeeper:CreateToggle({
        Name = 'Background',
        Default = true,
        Function = function(callback)
            if BeesColor and BeesColor.Object then BeesColor.Object.Visible = callback end
            for _, v in BeesReference do
                if v and v:FindFirstChild("ImageLabel") then
                    v.ImageLabel.BackgroundTransparency = 1 - (callback and BeesColor.Opacity or 0)
                    if v:FindFirstChild("Blur") then
                        v.Blur.Visible = callback
                    end
                end
            end
        end
    })
    
	BeesColor = Beekeeper:CreateColorSlider({
		Name = 'Background Color',
		DefaultValue = 0,
		DefaultOpacity = 0.5,
		Function = function(hue, sat, val, opacity)
			for _, v in BeesReference do
				if v and v:FindFirstChild("ImageLabel") then
					v.ImageLabel.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
					v.ImageLabel.BackgroundTransparency = 1 - opacity
				end
			end
		end,
		Darker = true
	})
    
    BeehiveESP = Beekeeper:CreateToggle({
        Name = 'Beehives',
        Default = false,
        Tooltip = 'Show your beehive locations with bee count',
        Function = function(callback)
            if ShowOtherBeehives and ShowOtherBeehives.Object then ShowOtherBeehives.Object.Visible = callback end
            if BeehiveBackground and BeehiveBackground.Object then BeehiveBackground.Object.Visible = callback end
            if BeehiveColor and BeehiveColor.Object then BeehiveColor.Object.Visible = callback end
            
            if Beekeeper.Enabled and ESPToggle.Enabled then
                if callback then setupBeehiveESP() else
                    BeehiveFolder:ClearAllChildren()
                    table.clear(BeehiveReference)
                end
            end
        end
    })
    
    ShowOtherBeehives = Beekeeper:CreateToggle({
        Name = 'Show Others',
        Default = false,
        Tooltip = 'Show other players\' beehives with their usernames',
        Function = function(callback)
            if Beekeeper.Enabled and ESPToggle.Enabled and BeehiveESP.Enabled then
                BeehiveFolder:ClearAllChildren()
                table.clear(BeehiveReference)
                setupBeehiveESP()
            end
        end
    })
    
    BeehiveBackground = Beekeeper:CreateToggle({
        Name = 'Beehive Background',
        Default = true,
        Function = function(callback)
            if BeehiveColor and BeehiveColor.Object then BeehiveColor.Object.Visible = callback end
            for _, ref in BeehiveReference do
                if ref and ref.billboard then
                    local frame = ref.billboard:FindFirstChild("Frame")
                    if frame then
                        if ref.isMaxed and ref.isOwn then
                            frame.BackgroundTransparency = 1 - (callback and 0.5 or 0)
                        else
                            frame.BackgroundTransparency = 1 - (callback and BeehiveColor.Opacity or 0)
                        end
                    end
                    if ref.billboard:FindFirstChild("Blur") then
                        ref.billboard.Blur.Visible = callback
                    end
                end
            end
        end
    })
    
    BeehiveColor = Beekeeper:CreateColorSlider({
        Name = 'Beehive Color',
        DefaultValue = 0,
        DefaultOpacity = 0.5,
        Function = function(hue, sat, val, opacity)
            for _, ref in BeehiveReference do
                if ref and ref.billboard then
                    local frame = ref.billboard:FindFirstChild("Frame")
                    if frame and not (ref.isMaxed and ref.isOwn) then
                        frame.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
                        frame.BackgroundTransparency = 1 - opacity
                    end
                end
            end
        end,
        Darker = true
    })
    
    AutoDeposit = Beekeeper:CreateToggle({
        Name = 'Auto Deposit',
        Default = false,
        Tooltip = 'Automatically deposit bees into your beehives',
		Function = function(callback)
			if DepositDelay and DepositDelay.Object then DepositDelay.Object.Visible = callback end
			if DepositDelaySlider and DepositDelaySlider.Object then DepositDelaySlider.Object.Visible = (callback and DepositDelay.Enabled) end
			if DepositRange and DepositRange.Object then DepositRange.Object.Visible = callback end
			
			if not callback then
				if DepositDelaySlider and DepositDelaySlider.Object then DepositDelaySlider.Object.Visible = false end
			end

			if callback and Beekeeper.Enabled then
				startDeposit()
			else
				depositRunning = false
			end
		end
    })
    
    DepositDelay = Beekeeper:CreateToggle({
        Name = 'Deposit Delay',
        Default = false,
        Tooltip = 'Add delay before depositing bees',
        Function = function(callback)
            if DepositDelaySlider and DepositDelaySlider.Object then
                DepositDelaySlider.Object.Visible = callback
            end
        end
    })
    
    DepositDelaySlider = Beekeeper:CreateSlider({
        Name = 'Deposit Delay',
        Min = 0,
        Max = 2,
        Default = 0.5,
        Decimal = 10,
        Suffix = 's',
        Tooltip = 'Delay in seconds before depositing'
    })
    
    DepositRange = Beekeeper:CreateSlider({
        Name = 'Deposit Range',
        Min = 1,
        Max = 15,
        Default = 10,
        Decimal = 1,
        Suffix = ' studs',
        Tooltip = 'Range to deposit bees into beehives'
    })
	task.defer(function()
		if DelaySlider and DelaySlider.Object then DelaySlider.Object.Visible = CollectionDelay.Enabled end
		if not ESPToggle.Enabled or not BeesESP.Enabled then
			if BeesNotify and BeesNotify.Object then BeesNotify.Object.Visible = false end
			if BeesBackground and BeesBackground.Object then BeesBackground.Object.Visible = false end
			if BeesColor and BeesColor.Object then BeesColor.Object.Visible = false end
		else
			if BeesColor and BeesColor.Object then BeesColor.Object.Visible = BeesBackground.Enabled end
		end

		if not ESPToggle.Enabled or not BeehiveESP.Enabled then
			if ShowOtherBeehives and ShowOtherBeehives.Object then ShowOtherBeehives.Object.Visible = false end
			if BeehiveBackground and BeehiveBackground.Object then BeehiveBackground.Object.Visible = false end
			if BeehiveColor and BeehiveColor.Object then BeehiveColor.Object.Visible = false end
		else
			if BeehiveColor and BeehiveColor.Object then BeehiveColor.Object.Visible = BeehiveBackground.Enabled end
		end

		if AutoDeposit and not AutoDeposit.Enabled then
			if DepositDelay and DepositDelay.Object then DepositDelay.Object.Visible = false end
			if DepositDelaySlider and DepositDelaySlider.Object then DepositDelaySlider.Object.Visible = false end
			if DepositRange and DepositRange.Object then DepositRange.Object.Visible = false end
		end

		if DepositDelaySlider and DepositDelaySlider.Object then
			DepositDelaySlider.Object.Visible = (AutoDeposit.Enabled and DepositDelay.Enabled)
		end
	end)
end)

run(function()
    local GeneratorESP
    DiamondToggle = nil
    EmeraldToggle = nil
    TeamGenToggle = nil
    ShowOwnTeamGen = nil
    ShowEnemyTeamGen = nil
    local UIStyle
    local CompactDiamondToggle
    local CompactEmeraldToggle
    local CollectionService = collectionService
    local RunService = runService
    local Reference = {}
    local Folder = Instance.new('Folder')
    Folder.Parent = vape.gui
    local CompactFolder = Instance.new('Folder')
    CompactFolder.Parent = vape.gui
    local teamColors = {
        [1] = {name = "Blue",   color = Color3.fromRGB(85, 150, 255)},
        [2] = {name = "Orange", color = Color3.fromRGB(255, 150, 50)},
        [3] = {name = "Pink",   color = Color3.fromRGB(255, 100, 200)},
        [4] = {name = "Yellow", color = Color3.fromRGB(255, 255, 50)}
    }

    local generatorTypes = {
        diamond = {
            keywords = {'diamond'},
            color = Color3.fromRGB(85, 200, 255),
            icon = 'diamond',
            displayName = 'Diamond',
            isTeamGen = false
        },
        emerald = {
            keywords = {'emerald'},
            color = Color3.fromRGB(0, 255, 100),
            icon = 'emerald',
            displayName = 'Emerald',
            isTeamGen = false
        }
    }

    local compactUI = Instance.new('ScreenGui')
    compactUI.Name = 'GeneratorCompactUI'
    compactUI.Parent = vape.gui
    compactUI.Enabled = false
    compactUI.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    compactUI.DisplayOrder = 10
    compactUI.ResetOnSpawn = false

    local mainFrame = Instance.new('Frame')
    mainFrame.Name = 'MainFrame'
    mainFrame.Parent = compactUI
    mainFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
    mainFrame.BackgroundTransparency = 0.3
    mainFrame.BorderSizePixel = 0
    mainFrame.Position = UDim2.new(1, -8, 1, -8)
    mainFrame.Size = UDim2.new(0, 120, 0, 100)
    mainFrame.AnchorPoint = Vector2.new(1, 1)

    local uicorner = Instance.new('UICorner')
    uicorner.CornerRadius = UDim.new(0, 8)
    uicorner.Parent = mainFrame

    local title = Instance.new('TextLabel')
    title.Name = 'Title'
    title.Parent = mainFrame
    title.BackgroundTransparency = 1
    title.Size = UDim2.new(1, 0, 0, 25)
    title.Position = UDim2.new(0, 0, 0, 5)
    title.Text = "GEN ESP"
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.TextSize = 14
    title.Font = Enum.Font.GothamBold
    title.TextStrokeTransparency = 0.5
    title.TextStrokeColor3 = Color3.new(0, 0, 0)

    local diamondFrame = Instance.new('Frame')
    diamondFrame.Name = 'DiamondFrame'
    diamondFrame.Parent = mainFrame
    diamondFrame.BackgroundTransparency = 1
    diamondFrame.Size = UDim2.new(1, -20, 0, 25)
    diamondFrame.Position = UDim2.new(0, 10, 0, 35)

    local diamondIcon = Instance.new('ImageLabel')
    diamondIcon.Name = 'DiamondIcon'
    diamondIcon.Parent = diamondFrame
    diamondIcon.BackgroundTransparency = 1
    diamondIcon.Size = UDim2.new(0, 18, 0, 18)
    diamondIcon.Position = UDim2.new(0, 0, 0.5, -9)
    diamondIcon.Image = bedwars.getIcon({itemType = 'diamond'}, true)

    local diamondTimer = Instance.new('TextLabel')
    diamondTimer.Name = 'DiamondTimer'
    diamondTimer.Parent = diamondFrame
    diamondTimer.BackgroundTransparency = 1
    diamondTimer.Size = UDim2.new(1, -25, 1, 0)
    diamondTimer.Position = UDim2.new(0, 25, 0, 0)
    diamondTimer.Text = "00"
    diamondTimer.TextColor3 = Color3.fromRGB(85, 200, 255)
    diamondTimer.TextSize = 18
    diamondTimer.Font = Enum.Font.GothamBold
    diamondTimer.TextXAlignment = Enum.TextXAlignment.Left

    local emeraldFrame = Instance.new('Frame')
    emeraldFrame.Name = 'EmeraldFrame'
    emeraldFrame.Parent = mainFrame
    emeraldFrame.BackgroundTransparency = 1
    emeraldFrame.Size = UDim2.new(1, -20, 0, 25)
    emeraldFrame.Position = UDim2.new(0, 10, 0, 65)

    local emeraldIcon = Instance.new('ImageLabel')
    emeraldIcon.Name = 'EmeraldIcon'
    emeraldIcon.Parent = emeraldFrame
    emeraldIcon.BackgroundTransparency = 1
    emeraldIcon.Size = UDim2.new(0, 18, 0, 18)
    emeraldIcon.Position = UDim2.new(0, 0, 0.5, -9)
    emeraldIcon.Image = bedwars.getIcon({itemType = 'emerald'}, true)

    local emeraldTimer = Instance.new('TextLabel')
    emeraldTimer.Name = 'EmeraldTimer'
    emeraldTimer.Parent = emeraldFrame
    emeraldTimer.BackgroundTransparency = 1
    emeraldTimer.Size = UDim2.new(1, -25, 1, 0)
    emeraldTimer.Position = UDim2.new(0, 25, 0, 0)
    emeraldTimer.Text = "00"
    emeraldTimer.TextColor3 = Color3.fromRGB(0, 255, 100)
    emeraldTimer.TextSize = 18
    emeraldTimer.Font = Enum.Font.GothamBold
    emeraldTimer.TextXAlignment = Enum.TextXAlignment.Left

    local diamondTimes = {}
    local emeraldTimes = {}

    local function getMyTeamId()
        local myTeam = lplr:GetAttribute('Team')
        if myTeam == nil then return nil end
        return tonumber(myTeam)
    end

    local function getGeneratorTeamId(generatorId)
        local teamNum = string.match(generatorId, "^(%d+)_generator")
        if teamNum then
            return tonumber(teamNum)
        end
        return nil
    end

    local function isTeamGenerator(generatorId)
        return string.match(generatorId, "^%d+_generator") ~= nil
    end

    local function getGeneratorType(generatorId)
        local idLower = string.lower(generatorId)

        if isTeamGenerator(generatorId) then
            return 'teamgen', {
                color = Color3.fromRGB(200, 200, 200),
                icon = 'iron',
                displayName = 'Team Gen',
                isTeamGen = true
            }
        end

        for genType, config in pairs(generatorTypes) do
            for _, keyword in ipairs(config.keywords) do
                if idLower:find(keyword) then
                    return genType, config
                end
            end
        end
        return nil, nil
    end

    local function isGeneratorEnabled(genType, teamId)
        if genType == 'diamond' then
            return DiamondToggle.Enabled
        elseif genType == 'emerald' then
            return EmeraldToggle.Enabled
        elseif genType == 'teamgen' then
            if not TeamGenToggle.Enabled then return false end
            local myTeamId = getMyTeamId()
            if not myTeamId or not teamId then return TeamGenToggle.Enabled end
            if teamId == myTeamId then
                return ShowOwnTeamGen.Enabled
            else
                return ShowEnemyTeamGen.Enabled
            end
        end
        return false
    end

    local function getProperIcon(iconType)
        local icon = bedwars.getIcon({itemType = iconType}, true)
        if not icon or icon == "" then return nil end
        return icon
    end

    local function getTierText(generatorAdornee)
        if not generatorAdornee then return nil end
        if generatorAdornee.Name ~= 'GeneratorAdornee' then return nil end
        local reactTree = generatorAdornee:FindFirstChild('RoactTree')
        if not reactTree then return nil end
        local teamApp = reactTree:FindFirstChild('TeamOreGeneratorApp')
        if not teamApp then return nil end
        local globalGen = teamApp:FindFirstChild('GlobalOreGenerator')
        if globalGen then
            for _, child in pairs(globalGen:GetDescendants()) do
                if child:IsA('TextLabel') then
                    local text = child.Text
                    if text:find("Tier") or text:match("^[IVX]+$") or text == "0" then
                        return child
                    end
                end
            end
        end
        local teamGenMain = teamApp:FindFirstChild('TeamGenMain')
        if teamGenMain then
            for _, child in pairs(teamGenMain:GetDescendants()) do
                if child:IsA('TextLabel') then
                    local text = child.Text
                    if text:find("Tier") or text:match("^[IVX]+$") or text == "0" then
                        return child
                    end
                end
            end
        end
        return nil
    end

    local function extractTierLevel(tierText)
        if not tierText or tierText == "" then return "0" end
        if tierText == "0" then return "0" end
        local tierMatch = tierText:match("Tier%s+([IVX]+)")
        if tierMatch then return tierMatch end
        if tierText:match("^[IVX]+$") then return tierText end
        local numTier = tierText:match("Tier%s+(%d+)")
        if numTier then
            local num = tonumber(numTier)
            if num == 0 then return "0"
            elseif num == 1 then return "I"
            elseif num == 2 then return "II"
            elseif num == 3 then return "III"
            end
        end
        return "0"
    end

    local function getCountdownText(generatorAdornee)
        if not generatorAdornee then return nil end
        if generatorAdornee.Name ~= 'GeneratorAdornee' then return nil end
        local reactTree = generatorAdornee:FindFirstChild('RoactTree')
        if not reactTree then return nil end
        local teamApp = reactTree:FindFirstChild('TeamOreGeneratorApp')
        if not teamApp then return nil end
        local globalGen = teamApp:FindFirstChild('GlobalOreGenerator')
        if not globalGen then return nil end
        local countdown = globalGen:FindFirstChild('Countdown')
        if not countdown then return nil end
        local textLabel = countdown:FindFirstChild('Text')
        if not textLabel then
            if countdown:IsA('TextLabel') then return countdown end
            return nil
        end
        return textLabel
    end

    local function extractSecondsFromText(text)
        if not text or text == "" then return 0 end
        local seconds = text:match("%[(%d+)%]")
        if seconds then return tonumber(seconds) or 0 end
        local justNumber = text:match("(%d+)")
        if justNumber then return tonumber(justNumber) or 0 end
        return 0
    end

    local function getResourceCount(position, resourceType)
        local count = 0
        for _, drop in pairs(CollectionService:GetTagged('ItemDrop')) do
            if drop:FindFirstChild('Handle') then
                local dropName = drop.Name:lower()
                if dropName:find(resourceType) then
                    local dist = (drop.Handle.Position - position).Magnitude
                    if dist <= 10 then
                        local amount = drop:GetAttribute('Amount') or 1
                        count = count + amount
                    end
                end
            end
        end
        return count
    end

    local CompactGenerators = {}

    local function rebuildCompactGenerators()
        table.clear(CompactGenerators)
        for _, obj in pairs(workspace:GetDescendants()) do
            if obj.Name == 'GeneratorAdornee' then
                local ok, generatorId = pcall(function() return obj:GetAttribute('Id') end)
                if ok and generatorId and type(generatorId) == 'string' and generatorId ~= '' then
                    local genType = getGeneratorType(generatorId)
                    if genType == 'diamond' or genType == 'emerald' then
                        table.insert(CompactGenerators, {obj = obj, genType = genType})
                    end
                end
            end
        end
    end

    local function updateCompactUI()
        if not GeneratorESP.Enabled or UIStyle.Value ~= 'Compact' then
            compactUI.Enabled = false
            return
        end
        compactUI.Enabled = true
        local bestDiamondTime = math.huge
        local bestEmeraldTime = math.huge
        for i = #CompactGenerators, 1, -1 do
            local entry = CompactGenerators[i]
            if not entry.obj or not entry.obj.Parent then
                table.remove(CompactGenerators, i)
                continue
            end
            local countdownText = getCountdownText(entry.obj)
            if countdownText and countdownText.Text then
                local timeLeft = extractSecondsFromText(countdownText.Text)
                if entry.genType == 'diamond' and timeLeft > 0 and timeLeft < bestDiamondTime then
                    bestDiamondTime = timeLeft
                elseif entry.genType == 'emerald' and timeLeft > 0 and timeLeft < bestEmeraldTime then
                    bestEmeraldTime = timeLeft
                end
            end
        end
        local showDiamond = CompactDiamondToggle and CompactDiamondToggle.Enabled
        local showEmerald = CompactEmeraldToggle and CompactEmeraldToggle.Enabled

        if not showDiamond and not showEmerald then
            compactUI.Enabled = false
            return
        end

        diamondFrame.Visible = showDiamond
        emeraldFrame.Visible = showEmerald

        if showDiamond then
            diamondFrame.Position = UDim2.new(0, 10, 0, 35)
        end
        if showEmerald then
            emeraldFrame.Position = UDim2.new(0, 10, 0, showDiamond and 65 or 35)
        end

        diamondTimes[1] = bestDiamondTime ~= math.huge and bestDiamondTime or 0
        emeraldTimes[1] = bestEmeraldTime ~= math.huge and bestEmeraldTime or 0
        if bestDiamondTime == math.huge then
            diamondTimer.Text = "00"
        else
            diamondTimer.Text = string.format("%02d", bestDiamondTime)
            if bestDiamondTime <= 5 then
                diamondTimer.TextColor3 = Color3.fromRGB(255, 50, 50)
            elseif bestDiamondTime <= 10 then
                diamondTimer.TextColor3 = Color3.fromRGB(255, 165, 0)
            else
                diamondTimer.TextColor3 = Color3.fromRGB(85, 200, 255)
            end
        end
        if bestEmeraldTime == math.huge then
            emeraldTimer.Text = "00"
        else
            emeraldTimer.Text = string.format("%02d", bestEmeraldTime)
            if bestEmeraldTime <= 5 then
                emeraldTimer.TextColor3 = Color3.fromRGB(255, 50, 50)
            elseif bestEmeraldTime <= 10 then
                emeraldTimer.TextColor3 = Color3.fromRGB(255, 165, 0)
            else
                emeraldTimer.TextColor3 = Color3.fromRGB(0, 255, 100)
            end
        end
    end

    local function clearAllESP()
        Folder:ClearAllChildren()
        table.clear(Reference)
        compactUI.Enabled = false
    end

    local function createESP(generatorAdornee, genType, config, position, teamId)
        if not isGeneratorEnabled(genType, teamId) then return end
        if Reference[generatorAdornee] then return end

        if UIStyle.Value == 'Compact' then
            Reference[generatorAdornee] = {
                genType = genType,
                position = position,
                teamId = teamId,
                isTeamGen = config.isTeamGen
            }
            return
        end

        local displayColor = config.color
        local teamName = nil
        if config.isTeamGen and teamId and teamColors[teamId] then
            displayColor = teamColors[teamId].color
            teamName = teamColors[teamId].name
        end

        local billboard = Instance.new('BillboardGui')
        billboard.Parent = Folder
        billboard.Name = 'generator-esp-' .. genType
        billboard.AlwaysOnTop = true
        billboard.ClipsDescendants = false
        billboard.Adornee = generatorAdornee

        if config.isTeamGen then
            billboard.Size = UDim2.fromOffset(180, 55)
            billboard.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
        else
            billboard.Size = UDim2.fromOffset(80, 30)
            billboard.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
        end

        local blur = addBlur(billboard)
        blur.Visible = true

        if config.isTeamGen and teamName then
            local dot = Instance.new('Frame')
            dot.Name = 'TeamDot'
            dot.Parent = billboard
            dot.Size = UDim2.fromOffset(8, 8)
            dot.Position = UDim2.new(0, 10, 0, 5)
            dot.BackgroundColor3 = displayColor
            dot.BorderSizePixel = 0
            local dotCorner = Instance.new('UICorner')
            dotCorner.CornerRadius = UDim.new(1, 0)
            dotCorner.Parent = dot

            local teamLabel = Instance.new('TextLabel')
            teamLabel.Name = 'TeamLabel'
            teamLabel.Parent = billboard
            teamLabel.BackgroundTransparency = 1
            teamLabel.Size = UDim2.new(1, 0, 0, 18)
            teamLabel.Position = UDim2.new(0, 0, 0, 0)
            teamLabel.Text = teamName
            teamLabel.TextColor3 = displayColor
            teamLabel.TextSize = 13
            teamLabel.Font = Enum.Font.GothamBold
            teamLabel.TextStrokeTransparency = 0.4
            teamLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
            teamLabel.TextXAlignment = Enum.TextXAlignment.Center
        end

        local frame = Instance.new('Frame')
        frame.Size = config.isTeamGen and UDim2.new(1, 0, 0, 35) or UDim2.fromScale(1, 1)
        frame.Position = config.isTeamGen and UDim2.new(0, 0, 0, 20) or UDim2.new(0, 0, 0, 0)
        frame.BackgroundColor3 = Color3.new(0, 0, 0)
        frame.BackgroundTransparency = 0.3
        frame.BorderSizePixel = 0
        frame.Parent = billboard

        if config.isTeamGen and teamId and teamColors[teamId] then
            local stripe = Instance.new('Frame')
            stripe.Name = 'TeamStripe'
            stripe.Parent = frame
            stripe.Size = UDim2.new(0, 3, 1, 0)
            stripe.Position = UDim2.new(0, 0, 0, 0)
            stripe.BackgroundColor3 = displayColor
            stripe.BorderSizePixel = 0
            local stripeCorner = Instance.new('UICorner')
            stripeCorner.CornerRadius = UDim.new(0, 3)
            stripeCorner.Parent = stripe
        end

        local uicorner2 = Instance.new('UICorner')
        uicorner2.CornerRadius = UDim.new(0, 6)
        uicorner2.Parent = frame

        if config.isTeamGen then
            local tierLabel = Instance.new('TextLabel')
            tierLabel.Name = 'Tier'
            tierLabel.Size = UDim2.new(0, 25, 1, 0)
            tierLabel.Position = UDim2.new(0, 8, 0, 0)
            tierLabel.BackgroundTransparency = 1
            tierLabel.Text = "0"
            tierLabel.TextColor3 = Color3.fromRGB(255, 255, 100)
            tierLabel.TextSize = 16
            tierLabel.Font = Enum.Font.GothamBold
            tierLabel.TextStrokeTransparency = 0.5
            tierLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
            tierLabel.Parent = frame

            local resources = {
                {name = 'iron',    color = Color3.fromRGB(200, 200, 200), icon = 'iron',    xOffset = 35},
                {name = 'diamond', color = Color3.fromRGB(85, 200, 255),  icon = 'diamond', xOffset = 85},
                {name = 'emerald', color = Color3.fromRGB(0, 255, 100),   icon = 'emerald', xOffset = 135}
            }

            local resourceLabels = {}
            for _, resource in ipairs(resources) do
                local iconImage = getProperIcon(resource.icon)
                if iconImage then
                    local image = Instance.new('ImageLabel')
                    image.Size = UDim2.fromOffset(18, 18)
                    image.Position = UDim2.new(0, resource.xOffset, 0.5, 0)
                    image.AnchorPoint = Vector2.new(0, 0.5)
                    image.BackgroundTransparency = 1
                    image.Image = iconImage
                    image.Parent = frame
                end
                local countLabel = Instance.new('TextLabel')
                countLabel.Name = resource.name .. '_count'
                countLabel.Size = UDim2.new(0, 25, 1, 0)
                countLabel.Position = UDim2.new(0, resource.xOffset + 20, 0, 0)
                countLabel.BackgroundTransparency = 1
                countLabel.Text = "0"
                countLabel.TextColor3 = resource.color
                countLabel.TextSize = 16
                countLabel.Font = Enum.Font.GothamBold
                countLabel.TextStrokeTransparency = 0.5
                countLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
                countLabel.TextXAlignment = Enum.TextXAlignment.Left
                countLabel.Parent = frame
                resourceLabels[resource.name] = countLabel
            end

            Reference[generatorAdornee] = {
                billboard = billboard,
                tierLabel = tierLabel,
                ironLabel = resourceLabels.iron,
                diamondLabel = resourceLabels.diamond,
                emeraldLabel = resourceLabels.emerald,
                genType = genType,
                position = position,
                teamId = teamId,
                isTeamGen = true
            }
        else
            local iconImage = getProperIcon(config.icon)
            if iconImage then
                local image = Instance.new('ImageLabel')
                image.Size = UDim2.fromOffset(20, 20)
                image.Position = UDim2.new(0, 5, 0.5, 0)
                image.AnchorPoint = Vector2.new(0, 0.5)
                image.BackgroundTransparency = 1
                image.Image = iconImage
                image.Parent = frame
            end
            local timerLabel = Instance.new('TextLabel')
            timerLabel.Name = 'Timer'
            timerLabel.Size = UDim2.new(0, 30, 1, 0)
            timerLabel.Position = UDim2.new(0.5, 0, 0, 0)
            timerLabel.AnchorPoint = Vector2.new(0.5, 0)
            timerLabel.BackgroundTransparency = 1
            timerLabel.Text = "00"
            timerLabel.TextColor3 = displayColor
            timerLabel.TextSize = 18
            timerLabel.Font = Enum.Font.GothamBold
            timerLabel.TextStrokeTransparency = 0.5
            timerLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
            timerLabel.Parent = frame
            local amountLabel = Instance.new('TextLabel')
            amountLabel.Name = 'Amount'
            amountLabel.Size = UDim2.new(0, 20, 1, 0)
            amountLabel.Position = UDim2.new(1, -20, 0, 0)
            amountLabel.BackgroundTransparency = 1
            amountLabel.Text = "0"
            amountLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
            amountLabel.TextSize = 16
            amountLabel.Font = Enum.Font.GothamBold
            amountLabel.TextStrokeTransparency = 0.5
            amountLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
            amountLabel.Parent = frame
            Reference[generatorAdornee] = {
                billboard = billboard,
                timerLabel = timerLabel,
                amountLabel = amountLabel,
                genType = genType,
                position = position,
                teamId = teamId,
                isTeamGen = false
            }
        end
    end

    local function updateESP(generatorAdornee)
        local ref = Reference[generatorAdornee]
        if not ref then return end
        if UIStyle.Value == 'Compact' then return end

        if ref.isTeamGen then
            if ref.tierLabel then
                local tierTextLabel = getTierText(generatorAdornee)
                if tierTextLabel and tierTextLabel.Text then
                    ref.tierLabel.Text = extractTierLevel(tierTextLabel.Text)
                else
                    ref.tierLabel.Text = "0"
                end
            end
            if ref.ironLabel then
                ref.ironLabel.Text = tostring(getResourceCount(ref.position, 'iron'))
            end
            if ref.diamondLabel then
                ref.diamondLabel.Text = tostring(getResourceCount(ref.position, 'diamond'))
            end
            if ref.emeraldLabel then
                ref.emeraldLabel.Text = tostring(getResourceCount(ref.position, 'emerald'))
            end
        else
            local countdownText = getCountdownText(generatorAdornee)
            if countdownText and countdownText.Text then
                local timeLeft = extractSecondsFromText(countdownText.Text)
                if ref.timerLabel then
                    ref.timerLabel.Text = string.format("%02d", timeLeft)
                    if timeLeft <= 5 then
                        ref.timerLabel.TextColor3 = Color3.fromRGB(255, 50, 50)
                    elseif timeLeft <= 10 then
                        ref.timerLabel.TextColor3 = Color3.fromRGB(255, 165, 0)
                    else
                        ref.timerLabel.TextColor3 = generatorTypes[ref.genType].color
                    end
                end
            else
                if ref.timerLabel then
                    ref.timerLabel.Text = "00"
                    ref.timerLabel.TextColor3 = Color3.fromRGB(150, 150, 150)
                end
            end
            if ref.amountLabel then
                ref.amountLabel.Text = tostring(getResourceCount(ref.position, ref.genType))
            end
        end
    end

    local function processGeneratorAdornee(obj)
        if obj.Name ~= 'GeneratorAdornee' then return end
        local ok, generatorId = pcall(function() return obj:GetAttribute('Id') end)
        if not ok then return end
        if generatorId == nil then return end
        if type(generatorId) ~= 'string' then return end
        if generatorId == '' then return end

        local position = obj:GetPivot().Position
        local genType, config = getGeneratorType(generatorId)
        if not genType or not config then return end

        local teamId = getGeneratorTeamId(generatorId)
        if isGeneratorEnabled(genType, teamId) then
            createESP(obj, genType, config, position, teamId)
        end
    end

    local function findAllGenerators()
        for _, obj in pairs(workspace:GetDescendants()) do
            pcall(processGeneratorAdornee, obj)
        end
    end

    local function refreshESP()
        clearAllESP()
        if GeneratorESP.Enabled then
            findAllGenerators()
        end
    end

    local updateTimer = 0

    GeneratorESP = vape.Categories.Render:CreateModule({
        Name = 'GeneratorESP',
        Function = function(callback)
            if callback then
                findAllGenerators()
                rebuildCompactGenerators()

                GeneratorESP:Clean(workspace.DescendantAdded:Connect(function(obj)
                    if not GeneratorESP.Enabled then return end
                    task.wait(0.2)
                    pcall(processGeneratorAdornee, obj)
                    if obj.Name == 'GeneratorAdornee' then
                        rebuildCompactGenerators()
                    end
                end))

                GeneratorESP:Clean(runService.Heartbeat:Connect(function(dt)
                    if not GeneratorESP.Enabled then return end
                    updateTimer = updateTimer + dt
                    if updateTimer < 0.2 then return end
                    updateTimer = 0
                    for generatorAdornee, ref in pairs(Reference) do
                        if generatorAdornee and generatorAdornee.Parent then
                            updateESP(generatorAdornee)
                        else
                            if ref.billboard then ref.billboard:Destroy() end
                            Reference[generatorAdornee] = nil
                        end
                    end
                    updateCompactUI()
                end))

                GeneratorESP:Clean(workspace.DescendantRemoving:Connect(function(obj)
                    if not GeneratorESP.Enabled then return end
                    if Reference[obj] then
                        if Reference[obj].billboard then Reference[obj].billboard:Destroy() end
                        Reference[obj] = nil
                    end
                end))
            else
                clearAllESP()
            end
        end,
        Tooltip = 'ESP for generators showing timer and item counts'
    })

    UIStyle = GeneratorESP:CreateDropdown({
        Name = 'UI Style',
        List = {'Original', 'Compact'},
        Default = 'Original',
        Function = function(val)
            local isOriginal = val == 'Original'
            if DiamondToggle then DiamondToggle.Object.Visible = isOriginal end
            if EmeraldToggle then EmeraldToggle.Object.Visible = isOriginal end
            if TeamGenToggle then TeamGenToggle.Object.Visible = isOriginal end
            if ShowOwnTeamGen then ShowOwnTeamGen.Object.Visible = isOriginal and TeamGenToggle.Enabled end
            if ShowEnemyTeamGen then ShowEnemyTeamGen.Object.Visible = isOriginal and TeamGenToggle.Enabled end
            if CompactDiamondToggle then CompactDiamondToggle.Object.Visible = not isOriginal end
            if CompactEmeraldToggle then CompactEmeraldToggle.Object.Visible = not isOriginal end
            refreshESP()
        end,
        Tooltip = 'Choose between original billboard ESP or compact side UI'
    })

    DiamondToggle = GeneratorESP:CreateToggle({
        Name = 'Diamond',
        Function = function() refreshESP() end,
        Default = false,
        Visible = true
    })

    EmeraldToggle = GeneratorESP:CreateToggle({
        Name = 'Emerald',
        Function = function() refreshESP() end,
        Default = false,
        Visible = true
    })

    CompactDiamondToggle = GeneratorESP:CreateToggle({
        Name = 'Compact Diamond',
        Default = false,
        Visible = false,
        Function = function()
            refreshESP()
        end
    })

    CompactEmeraldToggle = GeneratorESP:CreateToggle({
        Name = 'Compact Emerald',
        Default = false,
        Visible = false,
        Function = function()
            refreshESP()
        end
    })

    TeamGenToggle = GeneratorESP:CreateToggle({
        Name = 'Team Generators',
        Function = function(callback)
            if ShowOwnTeamGen then ShowOwnTeamGen.Object.Visible = callback end
            if ShowEnemyTeamGen then ShowEnemyTeamGen.Object.Visible = callback end
            refreshESP()
        end,
        Default = true
    })

    ShowOwnTeamGen = GeneratorESP:CreateToggle({
        Name = 'Show Own Team',
        Function = function() refreshESP() end,
        Default = false,
        Visible = true
    })

    ShowEnemyTeamGen = GeneratorESP:CreateToggle({
        Name = 'Show Enemy Teams',
        Function = function() refreshESP() end,
        Default = true,
        Visible = true
    })
end)

	
run(function()
    local HitregAdjuster
    local Hitreg
    local swordSpeed, swingSpeed, swingRestore

    HitregAdjuster = vape.Categories.Combat:CreateModule({
        Name = 'HitregAdjuster',
        Function = function(callback)
            if callback then
                local swordSwing = bedwars.SyncEvents and bedwars.SyncEvents.SwordSwing
                if not swordSwing then return end

                local connected = pcall(function()
                    swingSpeed = swordSwing:setPriority(150):connect(function(event)
                        swordSpeed = event.attackSpeed
                        event.attackSpeed = 10 / math.max(Hitreg.Value - 1, 1)
                    end)
                    swingRestore = swordSwing:setPriority(300):connect(function(event)
                        event.attackSpeed = swordSpeed
                    end)
                end)
                if not connected then
                    if swingSpeed then swingSpeed:Destroy() end
                    swingSpeed, swingRestore = nil, nil
                    return
                end

                HitregAdjuster:Clean(function()
                    if swingSpeed then swingSpeed:Destroy() end
                    if swingRestore then swingRestore:Destroy() end
                    swingSpeed, swingRestore = nil, nil
                end)
            end
        end,
        Tooltip = 'Swaps the games attack cooldown for a hit count of your own'
    })
    Hitreg = HitregAdjuster:CreateSlider({
        Name = 'Hitreg',
        Min = 1,
        Max = 36,
        Default = 35,
        Suffix = function(val)
            return val == 1 and 'hit / 10s' or 'hits / 10s'
        end,
        Tooltip = 'Spacing your manual and autoclicker hits fire at, 35 is the killaura spacing'
    })
end)

run(function()
    local AutoZeno
    local Targets
    local TargetMode
    local Limit
    local AutoShockWave
    local ShockwaveRange
    local UseStrike
    local UseStorm
    local Range
    local Delay

    local function getAttackData()
    	if Limit.Enabled then
    		local tool = (store.hand.tool and store.hand.tool.Name:find('wizard_staff')) and store.hand.tool or nil
    		return tool, tool and getHotbar(tool) or nil, tool and (tonumber(tool.Name:sub(#tool.Name, #tool.Name)) or 1) or nil
    	end

    	for i, v in store.inventory.inventory.items do
    		if v.itemType:find('wizard_staff') then
    			switchItem(v, 0)
    			return v, i, tonumber(v.itemType:sub(#v.itemType, #v.itemType)) or 1
    		end
    	end

    	return
    end

    AutoZeno = vape.Categories.Kits:CreateModule({
    	Name = 'Auto Zeno',
    	Function = function(call)
    		if call then
    			repeat
    				if entitylib.isAlive then
    					local staff, __, level = getAttackData()

    					if staff then
    						local localPosition = entitylib.character.RootPart.Position
    						local ent = entitylib.EntityPosition({
    							Origin = localPosition,
    							Range = (Range.Value < 6 and AutoShockWave.Enabled and 7) or Range.Value,
    							Part = 'RootPart',
    							Players = Targets.Players.Enabled,
    							NPCs = Targets.NPCs.Enabled,
    							Sort = sortmethods[TargetMode.Value],
    						})

    						if ent then
    							if AutoShockWave.Enabled and level > 2 then
    								if
    									bedwars.AbilityController:canUseAbility('SHOCKWAVE')
    									and (localPosition - ent.RootPart.Position).Magnitude <= ShockwaveRange.Value
    								then
    									bedwars.AbilityController:useAbility('SHOCKWAVE', newproxy(true), {
    										target = CFrame.lookAt(localPosition, ent.RootPart.Position).LookVector,
    									})
    									task.wait(Delay.Value)
    								end
    							end

    							if UseStrike.Enabled and bedwars.AbilityController:canUseAbility('LIGHTNING_STRIKE') then
    								bedwars.AbilityController:useAbility('LIGHTNING_STRIKE', newproxy(true), {
    									target = ent.RootPart.Position + ((ent.Humanoid.MoveDirection or Vector3.zero) * (1 + lplr:GetNetworkPing())),
    								})
    								task.wait(Delay.Value)
    							end

    							if UseStorm.Enabled and level > 1 then
    								if bedwars.AbilityController:canUseAbility('LIGHTNING_STORM') then
    									bedwars.AbilityController:useAbility('LIGHTNING_STORM', newproxy(true), {
    										target = ent.RootPart.Position + ((ent.Humanoid.MoveDirection or Vector3.zero) * (1 + lplr:GetNetworkPing())),
    									})
    									task.wait(Delay.Value)
    								end
    							end
    						end
    					end
    				end
    				task.wait(0.1)
    			until not AutoZeno.Enabled
    		end
    	end,
    	Tooltip = 'Automatically uses zeno\'s staff'
    })

    Targets = AutoZeno:CreateTargets({
    	Players = true,
    	NPCs = false,
    })
    local methods = {'Damage', 'Distance'}
    for i in sortmethods do
    	if not table.find(methods, i) then
    		table.insert(methods, i)
    	end
    end
    TargetMode = AutoZeno:CreateDropdown({
    	Name = 'Target Mode',
    	List = methods,
    	Default = 'Distance'
    })
    Limit = AutoZeno:CreateToggle({
    	Name = 'Limit to item',
    	Default = true
    })
    UseStrike = AutoZeno:CreateToggle({
    	Name = 'Use Lightning Strike',
    	Default = true
    })
    UseStorm = AutoZeno:CreateToggle({Name = 'Use Lightning Storm'})
    AutoShockWave = AutoZeno:CreateToggle({
    	Name = 'Auto Shockwave',
    	Function = function(call)
    		pcall(function()
    			ShockwaveRange.Object.Visible = call
    		end)
    	end,
    	Tooltip = 'Automatically uses the shockwave ability when a target is near',
    })
    ShockwaveRange = AutoZeno:CreateSlider({
    	Name = 'Shockwave Range',
    	Visible = false,
    	Darker = true,
    	Min = 1,
    	Max = 12,
    	Suffix = function(val)
    		return val > 1 and 'studs' or 'stud'
    	end,
    	Decimal = 5,
    	Default = 12
    })
    Range = AutoZeno:CreateSlider({
    	Name = 'Range',
    	Min = 1,
    	Max = 60,
    	Default = 35,
    	Suffix = function(val)
    		return val > 1 and 'studs' or 'stud'
    	end,
    	Decimal = 5
    })
    Delay = AutoZeno:CreateSlider({
    	Name = 'Delay',
    	Min = 0,
    	Max = 10,
    	Default = 0.5,
    	Decimal = 5,
    	Suffix = function(val)
    		return val > 1 and 'secs' or 'sec'
    	end
    })
end)

local Attacking
run(function()
	local Killaura
	local Targets
	local Sort
	local SwingRange
	local AttackRange
	local ChargeTime
	local UpdateRate
	local AngleSlider
	local MaxTargets
	local Mouse
	local Swing
	local GUI
	local BoxSwingColor
	local BoxAttackColor
	local ParticleTexture
	local ParticleColor1
	local ParticleColor2
	local ParticleSize
	local Face
	local Animation
	local AnimationMode
	local AnimationSpeed
	local AnimationTween
	local Limit
	local LegitAura
	local Particles, Boxes = {}, {}
	local anims, AnimDelay, AnimTween, armC0 = vape.Libraries.auraanims, tick()
	local swordEffectFunction, swordEffectController
	local scytheAnimationFunction, scytheAnimationController
	local animationHooksInstalled = false
	local AttackRemote = {FireServer = function() end}
	task.spawn(function()
		AttackRemote = bedwars.Client:Get(remotes.AttackEntity).instance
	end)

	local function getAttackData()
		if Mouse.Enabled then
			if not inputService:IsMouseButtonPressed(0) then return false end
		end

		if GUI.Enabled then
			if bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then return false end
		end

		local sword = Limit.Enabled and store.hand or store.tools.sword
		if not sword or not sword.tool then return false end

		local meta = bedwars.ItemMeta[sword.tool.Name]
		if not meta or not meta.sword then return false end

		if Limit.Enabled then
			if store.hand.toolType ~= 'sword' or bedwars.DaoController.chargingMaid then return false end
		end

		if LegitAura.Enabled then
			if (tick() - bedwars.SwordController.lastSwing) > 0.2 then return false end
		end

		return sword, meta
	end

	Killaura = vape.Categories.Blatant:CreateModule({
		Name = 'KillauraFavorite',
		Function = function(callback)
			if callback then
				local nextServerAttack = 0
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = Limit.Enabled
					end)
				end

				if Animation.Enabled and not (identifyexecutor and table.find({'Argon', 'Delta'}, ({identifyexecutor()})[1])) then
					local fake = {
						Controllers = {
							ViewmodelController = {
								isVisible = function()
									return not Attacking
								end,
								playAnimation = function(...)
									if not Attacking then
										bedwars.ViewmodelController:playAnimation(select(2, ...))
									end
								end
							}
						}
					}
					-- Save the live controller upvalues.  Restoring to bedwars.Knit is not
					-- reliable: the game can use a different controller after an update.
					swordEffectFunction = oldSwing or bedwars.SwordController.playSwordEffect
					scytheAnimationFunction = bedwars.ScytheController.playLocalAnimation
					local _, currentSwordEffectController = debug.getupvalue(swordEffectFunction, 6)
					local _, currentScytheAnimationController = debug.getupvalue(scytheAnimationFunction, 3)
					swordEffectController = currentSwordEffectController
					scytheAnimationController = currentScytheAnimationController
					debug.setupvalue(swordEffectFunction, 6, fake)
					debug.setupvalue(scytheAnimationFunction, 3, fake)
					animationHooksInstalled = true

					task.spawn(function()
						local started = false
						repeat
							if Attacking then
								if not armC0 then
									armC0 = gameCamera.Viewmodel.RightHand.RightWrist.C0
								end
								local first = not started
								started = true

								if AnimationMode.Value == 'Random' then
									anims.Random = {{CFrame = CFrame.Angles(math.rad(math.random(1, 360)), math.rad(math.random(1, 360)), math.rad(math.random(1, 360))), Time = 0.12}}
								end

								for _, v in anims[AnimationMode.Value] do
									AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(first and (AnimationTween.Enabled and 0.001 or 0.1) or v.Time / AnimationSpeed.Value, Enum.EasingStyle.Linear), {
										C0 = armC0 * v.CFrame
									})
									AnimTween:Play()
									AnimTween.Completed:Wait()
									first = false
									if (not Killaura.Enabled) or (not Attacking) then break end
								end
							elseif started then
								started = false
								AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
									C0 = armC0
								})
								AnimTween:Play()
							end

							if not started then
								task.wait(1 / UpdateRate.Value)
							end
						until (not Killaura.Enabled) or (not Animation.Enabled)
					end)
				end

				repeat
					local attacked, sword, meta = {}, getAttackData()
					Attacking = false
					store.KillauraTarget = nil
					if sword then
						local plrs = entitylib.AllPosition({
							Range = SwingRange.Value,
							Wallcheck = Targets.Walls.Enabled or nil,
							Part = 'RootPart',
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Limit = MaxTargets.Value,
							Sort = sortmethods[Sort.Value]
						})

						if #plrs > 0 then
							switchItem(sword.tool, 0)
							local selfpos = entitylib.character.RootPart.Position
							local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)

							for _, v in plrs do
								if not Killaura.Enabled then break end
								local delta = (v.RootPart.Position - selfpos)
								local flatDelta = delta * Vector3.new(1, 0, 1)
								if flatDelta.Magnitude <= 0 then continue end
								local angle = math.acos(math.clamp(localfacing:Dot(flatDelta.Unit), -1, 1))
								if angle > (math.rad(AngleSlider.Value) / 2) then continue end

								table.insert(attacked, {
									Entity = v,
									Check = delta.Magnitude > AttackRange.Value and BoxSwingColor or BoxAttackColor
								})
								targetinfo.Targets[v] = tick() + 1

								if not Attacking then
									Attacking = true
									store.KillauraTarget = v
									if not Swing.Enabled and AnimDelay < tick() and not LegitAura.Enabled then
										-- This affects only the local visual effect.  Keep it at the
										-- normal 34-per-10-second cadence so it cannot burst/double.
										local swingDelay = math.max(
											meta.sword.respectAttackSpeedForEffects and meta.sword.attackSpeed or 0,
											10 / 34
										)
										AnimDelay = tick() + swingDelay
										bedwars.SwordController:playSwordEffect(meta, false)
										if meta.displayName:find(' Scythe') then
											bedwars.ScytheController:playLocalAnimation()
										end

										if vape.ThreadFix then
											setthreadidentity(8)
										end
									end
								end

								if delta.Magnitude > AttackRange.Value then continue end

								local actualRoot = v.Character and v.Character.PrimaryPart
								local now = tick()
								local attackCooldown = math.max(tonumber(meta.sword.attackSpeed) or 0, 10 / 34)
								if actualRoot and now >= nextServerAttack then
									nextServerAttack = now + attackCooldown
									local dir = CFrame.lookAt(selfpos, actualRoot.Position).LookVector
									local pos = selfpos + dir * math.max(delta.Magnitude - 14.399, 0)
									bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
									store.attackReach = (delta.Magnitude * 100) // 1 / 100
									store.attackReachUpdate = tick() + 1

									AttackRemote:FireServer({
										weapon = sword.tool,
										chargedAttack = {chargeRatio = 0},
										entityInstance = v.Character,
										validate = {
											raycast = {
												cameraPosition = {value = pos},
												cursorDirection = {value = dir}
											},
											targetPosition = {value = actualRoot.Position},
											selfPosition = {value = pos}
										}
									})
								end
							end
						end
					end

					for i, v in Boxes do
						v.Adornee = attacked[i] and attacked[i].Entity.RootPart or nil
						if v.Adornee then
							v.Color3 = Color3.fromHSV(attacked[i].Check.Hue, attacked[i].Check.Sat, attacked[i].Check.Value)
							v.Transparency = 1 - attacked[i].Check.Opacity
						end
					end

					for i, v in Particles do
						v.Position = attacked[i] and attacked[i].Entity.RootPart.Position or Vector3.new(9e9, 9e9, 9e9)
						v.Parent = attacked[i] and gameCamera or nil
					end

					if Face.Enabled and attacked[1] then
						local vec = attacked[1].Entity.RootPart.Position * Vector3.new(1, 0, 1)
						entitylib.character.RootPart.CFrame = CFrame.lookAt(entitylib.character.RootPart.Position, Vector3.new(vec.X, entitylib.character.RootPart.Position.Y + 0.001, vec.Z))
					end

					task.wait(1 / math.clamp(UpdateRate.Value, 1, 120))
				until not Killaura.Enabled
			else
				-- Stop the running attack/animation tasks before restoring normal input.
				Attacking = false
				if AnimTween then
					AnimTween:Cancel()
				end
				store.KillauraTarget = nil
				for _, v in Boxes do
					v.Adornee = nil
				end
				for _, v in Particles do
					v.Parent = nil
				end
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = true
					end)
				end
				if animationHooksInstalled and swordEffectFunction then
					pcall(debug.setupvalue, swordEffectFunction, 6, swordEffectController)
				end
				if animationHooksInstalled and scytheAnimationFunction then
					pcall(debug.setupvalue, scytheAnimationFunction, 3, scytheAnimationController)
				end
				swordEffectFunction, swordEffectController = nil, nil
				scytheAnimationFunction, scytheAnimationController = nil, nil
				animationHooksInstalled = false
				if armC0 then
					AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
						C0 = armC0
					})
					AnimTween:Play()
				end
			end
		end,
		Tooltip = 'Attack players around you\nwithout aiming at them.'
	})
	Targets = Killaura:CreateTargets({
		Players = true,
		NPCs = true
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	SwingRange = Killaura:CreateSlider({
		Name = 'Swing range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AttackRange = Killaura:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AngleSlider = Killaura:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 360
	})
	UpdateRate = Killaura:CreateSlider({
		Name = 'Update rate',
		Min = 1,
		Max = 120,
		Default = 60,
		Suffix = 'hz'
	})
	MaxTargets = Killaura:CreateSlider({
		Name = 'Max targets',
		Min = 1,
		Max = 5,
		Default = 5
	})
	Sort = Killaura:CreateDropdown({
		Name = 'Target Mode',
		List = methods
	})
	Mouse = Killaura:CreateToggle({Name = 'Require mouse down'})
	Swing = Killaura:CreateToggle({Name = 'No Swing'})
	GUI = Killaura:CreateToggle({Name = 'GUI check'})
	Killaura:CreateToggle({
		Name = 'Show target',
		Function = function(callback)
			BoxSwingColor.Object.Visible = callback
			BoxAttackColor.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local box = Instance.new('BoxHandleAdornment')
					box.Adornee = nil
					box.AlwaysOnTop = true
					box.Size = Vector3.new(3, 5, 3)
					box.CFrame = CFrame.new(0, -0.5, 0)
					box.ZIndex = 0
					box.Parent = vape.gui
					Boxes[i] = box
				end
			else
				for _, v in Boxes do
					v:Destroy()
				end
				table.clear(Boxes)
			end
		end
	})
	BoxSwingColor = Killaura:CreateColorSlider({
		Name = 'Target Color',
		Darker = true,
		DefaultHue = 0.6,
		DefaultOpacity = 0.5,
		Visible = false
	})
	BoxAttackColor = Killaura:CreateColorSlider({
		Name = 'Attack Color',
		Darker = true,
		DefaultOpacity = 0.5,
		Visible = false
	})
	Killaura:CreateToggle({
		Name = 'Target particles',
		Function = function(callback)
			ParticleTexture.Object.Visible = callback
			ParticleColor1.Object.Visible = callback
			ParticleColor2.Object.Visible = callback
			ParticleSize.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local part = Instance.new('Part')
					part.Size = Vector3.new(2, 4, 2)
					part.Anchored = true
					part.CanCollide = false
					part.Transparency = 1
					part.CanQuery = false
					part.Parent = Killaura.Enabled and gameCamera or nil
					local particles = Instance.new('ParticleEmitter')
					particles.Brightness = 1.5
					particles.Size = NumberSequence.new(ParticleSize.Value)
					particles.Shape = Enum.ParticleEmitterShape.Sphere
					particles.Texture = ParticleTexture.Value
					particles.Transparency = NumberSequence.new(0)
					particles.Lifetime = NumberRange.new(0.4)
					particles.Speed = NumberRange.new(16)
					particles.Rate = 128
					particles.Drag = 16
					particles.ShapePartial = 1
					particles.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
						ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
					})
					particles.Parent = part
					Particles[i] = part
				end
			else
				for _, v in Particles do
					v:Destroy()
				end
				table.clear(Particles)
			end
		end
	})
	ParticleTexture = Killaura:CreateTextBox({
		Name = 'Texture',
		Default = 'rbxassetid://14736249347',
		Function = function()
			for _, v in Particles do
				v.ParticleEmitter.Texture = ParticleTexture.Value
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor1 = Killaura:CreateColorSlider({
		Name = 'Color Begin',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor2 = Killaura:CreateColorSlider({
		Name = 'Color End',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleSize = Killaura:CreateSlider({
		Name = 'Size',
		Min = 0,
		Max = 1,
		Default = 0.2,
		Decimal = 100,
		Function = function(val)
			for _, v in Particles do
				v.ParticleEmitter.Size = NumberSequence.new(val)
			end
		end,
		Darker = true,
		Visible = false
	})
	Face = Killaura:CreateToggle({Name = 'Face target'})
	Animation = Killaura:CreateToggle({
		Name = 'Custom Animation',
		Function = function(callback)
			AnimationMode.Object.Visible = callback
			AnimationTween.Object.Visible = callback
			AnimationSpeed.Object.Visible = callback
			if Killaura.Enabled then
				Killaura:Toggle()
				Killaura:Toggle()
			end
		end
	})
	local animnames = {}
	for i in anims do
		table.insert(animnames, i)
	end
	AnimationMode = Killaura:CreateDropdown({
		Name = 'Animation Mode',
		List = animnames,
		Darker = true,
		Visible = false
	})
	AnimationSpeed = Killaura:CreateSlider({
		Name = 'Animation Speed',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10,
		Darker = true,
		Visible = false
	})
	AnimationTween = Killaura:CreateToggle({
		Name = 'No Tween',
		Darker = true,
		Visible = false
	})
	Limit = Killaura:CreateToggle({
		Name = 'Limit to items',
		Function = function(callback)
			if inputService.TouchEnabled and Killaura.Enabled then
				pcall(function()
					lplr.PlayerGui.MobileUI['2'].Visible = callback
				end)
			end
		end,
		Tooltip = 'Only attacks when the sword is held'
	})
	LegitAura = Killaura:CreateToggle({
		Name = 'Swing only',
		Tooltip = 'Only attacks while swinging manually'
	})
end)

run(function()
	local FOV
	local Value
	local old, old2
	
	FOV = vape.Categories.World:CreateModule({
		Name = 'FOV',
		Function = function(callback)
			if callback then
				old = bedwars.FovController.setFOV
				old2 = bedwars.FovController.getFOV
				bedwars.FovController.setFOV = function(self) 
					return old(self, Value.Value) 
				end
				bedwars.FovController.getFOV = function() 
					return Value.Value 
				end
			else
				bedwars.FovController.setFOV = old
				bedwars.FovController.getFOV = old2
			end
			
			bedwars.FovController:setFOV(bedwars.Store:getState().Settings.fov)
		end,
		Tooltip = 'Adjusts camera vision'
	})
	Value = FOV:CreateSlider({
		Name = 'FOV',
		Min = 30,
		Max = 120
	})
end)

run(function()
    local LGKillaura, Targets, Sort, Range, UpdateRate, AngleSlider, MaxTargets
    local Mouse, Swing, GUI, BoxColor, ParticleTexture, ParticleColor1, ParticleColor2
    local ParticleSize, Face, Animation, AnimationMode, AnimationSpeed, AnimationTween
    local Limit, LegitAura, Sync
    local swordEffectFunction, swordEffectController
    local scytheAnimationFunction, scytheAnimationController
    local animationHooksInstalled = false
    local Particles, Boxes = {}, {}
    local anims, AnimDelay, AnimTween, armC0 = vape.Libraries.auraanims, tick()
    local AttackRemote = {FireServer = function() end}
 
    task.spawn(function()
        AttackRemote = bedwars.Client:Get(remotes.AttackEntity).instance
    end)
 
    local function calculateRange(range)
        return math.clamp(range, 1, 20) * 1.5
    end
 
    local function performAttack(sword, meta, target, selfpos)
        local delta = (target.RootPart.Position - selfpos)
        local dir = CFrame.lookAt(selfpos, target.RootPart.Position).LookVector
        local pos = selfpos + dir * math.max(delta.Magnitude - 2, 0)
 
        local attackData = {
            weapon = sword.tool,
            chargedAttack = {
                chargeRatio = 1
            },
            entityInstance = target.Character,
            validate = {
                raycast = {
                    cameraPosition = {value = pos},
                    cursorDirection = {value = dir}
                },
                targetPosition = {value = target.RootPart.Position},
                selfPosition = {value = pos}
            }
        }
 
        bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
        store.attackReach = delta.Magnitude
        store.attackReachUpdate = tick() + 1
 
        for i = 1, 1 do
            AttackRemote:FireServer(attackData)
            task.wait(0.21)
        end
    end
 
    local function getAttackData()
        if Mouse.Enabled and not inputService:IsMouseButtonPressed(0) then 
            return false 
        end
 
        if GUI.Enabled and bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then 
            return false 
        end
 
        local sword = Limit.Enabled and store.hand or store.tools.sword
        if not sword or not sword.tool then 
            return false 
        end
 
        local meta = bedwars.ItemMeta[sword.tool.Name]
        if Limit.Enabled and (store.hand.toolType ~= 'sword' or bedwars.DaoController.chargingMaid) then 
            return false 
        end
 
        if LegitAura.Enabled and (tick() - bedwars.SwordController.lastSwing) > 0.1 then 
            return false 
        end
 
        return sword, meta
    end
 
    local function playAttackAnimation(meta)
        if not Swing.Enabled and AnimDelay <= tick() and not LegitAura.Enabled then
            AnimDelay = tick() + (meta.sword.respectAttackSpeedForEffects and meta.sword.attackSpeed or (Sync.Enabled and 0.24 or 0.14))
            bedwars.SwordController:playSwordEffect(meta, 0)
 
            if meta.displayName:find(' Scythe') then
                bedwars.ScytheController:playLocalAnimation()
            end
        end
    end
 
    local function getTargets(range)
        return entitylib.AllPosition({
            Range = calculateRange(range),
            Wallcheck = Targets.Walls.Enabled or nil,
            Part = 'RootPart',
            Players = Targets.Players.Enabled,
            NPCs = Targets.NPCs.Enabled,
            Limit = MaxTargets.Value,
            Sort = sortmethods[Sort.Value]
        })
    end
 
    LGKillaura = vape.Categories.Utility:CreateModule({
        Name = 'GroveEsp',
        Function = function(callback)
            if callback then
                if inputService.TouchEnabled then
                    pcall(function()
                        lplr.PlayerGui.MobileUI['2'].Visible = Limit.Enabled
                    end)
                end
 
                if Animation.Enabled then
                    local fake = {
                        Controllers = {
                            ViewmodelController = {
                                isVisible = function()
                                    return not Attacking
                                end,
                                playAnimation = function(...)
                                    if not Attacking then
                                        bedwars.ViewmodelController:playAnimation(select(2, ...))
                                    end
                                end
                            }
                        }
                    }
                    swordEffectFunction = oldSwing or bedwars.SwordController.playSwordEffect
                    scytheAnimationFunction = bedwars.ScytheController.playLocalAnimation
                    local _, currentSwordEffectController = debug.getupvalue(swordEffectFunction, 6)
                    local _, currentScytheAnimationController = debug.getupvalue(scytheAnimationFunction, 3)
                    swordEffectController = currentSwordEffectController
                    scytheAnimationController = currentScytheAnimationController
                    debug.setupvalue(swordEffectFunction, 6, fake)
                    debug.setupvalue(scytheAnimationFunction, 3, fake)
                    animationHooksInstalled = true
 
                    task.spawn(function()
                        local started = false
                        repeat
                            if Attacking then
                                if not armC0 then
                                    armC0 = gameCamera.Viewmodel.RightHand.RightWrist.C0
                                end
 
                                local first = not started
                                started = true
 
                                if AnimationMode.Value == 'Random' then
                                    anims.Random = {{CFrame = CFrame.Angles(math.rad(math.random(1, 360)), math.rad(math.random(1, 360)), math.rad(math.random(1, 360))), Time = 0.12}}
                                end
 
                                for _, v in anims[AnimationMode.Value] do
                                    AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(first and (AnimationTween.Enabled and 0.001 or 0.1) or v.Time / AnimationSpeed.Value, Enum.EasingStyle.Linear), {
                                        C0 = armC0 * v.CFrame
                                    })
                                    AnimTween:Play()
                                    AnimTween.Completed:Wait()
                                    first = false
                                    if (not LGKillaura.Enabled) or (not Attacking) then break end
                                end
                            elseif started then
                                started = false
                                AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
                                    C0 = armC0
                                })
                                AnimTween:Play()
                            end
 
                            if not started then
                                task.wait(0.01)
                            end
                        until (not LGKillaura.Enabled) or (not Animation.Enabled)
                    end)
                end
 
                repeat
                    local attacked, sword, meta = {}, getAttackData()
                    Attacking = false
                    store.KillauraTarget = nil
 
                    if sword then
                        local plrs = getTargets(Range.Value)
                        if #plrs > 0 then
                            switchItem(sword.tool, 0)
                            local selfpos = entitylib.character.RootPart.Position
                            local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)
 
                            for _, v in plrs do
                                local delta = (v.RootPart.Position - selfpos)
                                if delta.Magnitude <= calculateRange(Range.Value) then
                                    local flatDelta = delta * Vector3.new(1, 0, 1)
								if flatDelta.Magnitude <= 0 then continue end
								local angle = math.acos(math.clamp(localfacing:Dot(flatDelta.Unit), -1, 1))
                                    if angle <= (math.rad(AngleSlider.Value) / 2) then
                                        table.insert(attacked, v)
                                        targetinfo.Targets[v] = tick() + 1
 
                                        if not Attacking then
                                            Attacking = true
                                            store.KillauraTarget = v
                                            playAttackAnimation(meta)
                                        end
 
                                        performAttack(sword, meta, v, selfpos)
                                    end
                                end
                            end
                        end
                    end
 
                    for i, v in Boxes do
                        v.Adornee = attacked[i] and attacked[i].RootPart or nil
                        if v.Adornee then
                            v.Color3 = Color3.fromHSV(BoxColor.Hue, BoxColor.Sat, BoxColor.Value)
                            v.Transparency = 1 - BoxColor.Opacity
                        end
                    end
 
                    for i, v in Particles do
                        v.Position = attacked[i] and attacked[i].RootPart.Position or Vector3.new(9e9, 9e9, 9e9)
                        v.Parent = attacked[i] and gameCamera or nil
                    end
 
                    if Face.Enabled and attacked[1] then
                        local vec = attacked[1].RootPart.Position * Vector3.new(1, 0, 1)
                        entitylib.character.RootPart.CFrame = CFrame.lookAt(entitylib.character.RootPart.Position, Vector3.new(vec.X, entitylib.character.RootPart.Position.Y, vec.Z))
                    end
 
                    task.wait(0.01)
                until not LGKillaura.Enabled
            else
                store.KillauraTarget = nil
                for _, v in Boxes do
                    v.Adornee = nil
                end
                for _, v in Particles do
                    v.Parent = nil
                end
                if inputService.TouchEnabled then
                    pcall(function()
                        lplr.PlayerGui.MobileUI['2'].Visible = true
                    end)
                end
                if AnimTween then
                    AnimTween:Cancel()
                    AnimTween = nil
                end
                if animationHooksInstalled and swordEffectFunction then
                    pcall(debug.setupvalue, swordEffectFunction, 6, swordEffectController)
                end
                if animationHooksInstalled and scytheAnimationFunction then
                    pcall(debug.setupvalue, scytheAnimationFunction, 3, scytheAnimationController)
                end
                swordEffectFunction, swordEffectController = nil, nil
                scytheAnimationFunction, scytheAnimationController = nil, nil
                animationHooksInstalled = false
                Attacking = false
                if armC0 then
                    AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
                        C0 = armC0
                    })
                    AnimTween:Play()
                end
            end
        end,
        Tooltip = 'Attack players around you\nwithout aiming at them.'
    })
 
    Targets = LGKillaura:CreateTargets({
        Players = true,
        NPCs = true,
        Walls = true
    })
 
    local methods = {'Damage', 'Distance'}
    for i in sortmethods do
        if not table.find(methods, i) then
            table.insert(methods, i)
        end
    end
 
    Range = LGKillaura:CreateSlider({
        Name = 'Attack range',
        Min = 1,
        Max = 20,
        Default = 18,
        Suffix = function(val)
            return val == 1 and 'stud' or 'studs'
        end
    })
 
    AngleSlider = LGKillaura:CreateSlider({
        Name = 'Max angle',
        Min = 1,
        Max = 360,
        Default = 360
    })
 
    UpdateRate = LGKillaura:CreateSlider({
        Name = 'Update rate',
        Min = 1,
        Max = 120,
        Default = 60,
        Suffix = 'hz'
    })
 
    MaxTargets = LGKillaura:CreateSlider({
        Name = 'Max targets',
        Min = 1,
        Max = 5,
        Default = 5
    })
 
    Sort = LGKillaura:CreateDropdown({
        Name = 'Target Mode',
        List = methods
    })
 
    Mouse = LGKillaura:CreateToggle({Name = 'Require mouse down'})
    Swing = LGKillaura:CreateToggle({Name = 'No Swing'})
    GUI = LGKillaura:CreateToggle({Name = 'GUI check'})
 
    LGKillaura:CreateToggle({
        Name = 'Show target',
        Function = function(callback)
            BoxColor.Object.Visible = callback
            if callback then
                for i = 1, 10 do
                    local box = Instance.new('BoxHandleAdornment')
                    box.Adornee = nil
                    box.AlwaysOnTop = true
                    box.Size = Vector3.new(3, 5, 3)
                    box.CFrame = CFrame.new(0, -0.5, 0)
                    box.ZIndex = 0
                    box.Parent = vape.gui
                    Boxes[i] = box
                end
            else
                for _, v in Boxes do
                    v:Destroy()
                end
                table.clear(Boxes)
            end
        end
    })
 
    BoxColor = LGKillaura:CreateColorSlider({
        Name = 'Attack Color',
        Darker = true,
        DefaultOpacity = 0.5,
        Visible = false
    })
 
    Face = LGKillaura:CreateToggle({Name = 'Face target'})
 
    Animation = LGKillaura:CreateToggle({
        Name = 'Custom Animation',
        Function = function(callback)
            AnimationMode.Object.Visible = callback
            AnimationTween.Object.Visible = callback
            AnimationSpeed.Object.Visible = callback
            if LGKillaura.Enabled then
                LGKillaura:Toggle()
                LGKillaura:Toggle()
            end
        end
    })
 
    local animnames = {}
    for i in anims do
        table.insert(animnames, i)
    end
 
    AnimationMode = LGKillaura:CreateDropdown({
        Name = 'Animation Mode',
        List = animnames,
        Darker = true,
        Visible = false
    })
 
    AnimationSpeed = LGKillaura:CreateSlider({
        Name = 'Animation Speed',
        Min = 0,
        Max = 2,
        Default = 1,
        Decimal = 10,
        Darker = true,
        Visible = false
    })
 
    AnimationTween = LGKillaura:CreateToggle({
        Name = 'No Tween',
        Darker = true,
        Visible = false
    })
 
    Limit = LGKillaura:CreateToggle({
        Name = 'Limit to items',
        Function = function(callback)
            if inputService.TouchEnabled and LGKillaura.Enabled then
                pcall(function()
                    lplr.PlayerGui.MobileUI['2'].Visible = callback
                end)
            end
        end,
        Tooltip = 'Only attacks when the sword is held'
    })
 
    LegitAura = LGKillaura:CreateToggle({
        Name = 'Swing only',
        Tooltip = 'Only attacks while swinging manually'
    })
 
    Sync = LGKillaura:CreateToggle({
        Name = 'Synced Animation',
        Tooltip = 'Plays animation with hit attempt'
    })
 
end)

local Attacking
run(function()
	local Killaura
	local Targets
	local Sort
	local SwingRange
	local AttackRange
	local ChargeTime
	local UpdateRate
	local AttackRate
	local AngleSlider
	local MaxTargets
	local Mouse
	local Swing
	local GUI
	local BoxSwingColor
	local BoxAttackColor
	local ParticleTexture
	local ParticleColor1
	local ParticleColor2
	local ParticleSize
	local Face
	local Animation
	local AnimationMode
	local AnimationSpeed
	local AnimationTween
	local Limit
	local LegitAura
	local Particles, Boxes = {}, {}
	local anims, AnimDelay, AnimTween, armC0 = vape.Libraries.auraanims, tick()
	local swordEffectFunction, swordEffectController
	local scytheAnimationFunction, scytheAnimationController
	local animationHooksInstalled = false
	local ATTACKS_PER_TEN_SECONDS = 35
	local AttackRemote = {FireServer = function() end}
	local nextRemoteRefresh = 0
	local function getAttackRemote()
		-- The game's remote can be replaced after a respawn or a controller reload.
		-- Keep the last known-good instance, but refresh it periodically so one stale
		-- reference cannot make the aura appear to stop.
		if tick() >= nextRemoteRefresh then
			nextRemoteRefresh = tick() + 2
			local ok, remote = pcall(function()
				return bedwars.Client:Get(remotes.AttackEntity).instance
			end)
			if ok and remote then
				AttackRemote = remote
			end
		end
		return AttackRemote
	end
	task.spawn(function()
		getAttackRemote()
	end)

	local function getAttackData()
		if Mouse.Enabled then
			if not inputService:IsMouseButtonPressed(0) then return false end
		end

		if GUI.Enabled then
			if bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then return false end
		end

		local sword = Limit.Enabled and store.hand or store.tools.sword
		if not sword or not sword.tool then return false end

		local meta = bedwars.ItemMeta[sword.tool.Name]
		if not meta or not meta.sword then return false end

		if Limit.Enabled then
			if not store.hand or store.hand.toolType ~= 'sword' or bedwars.DaoController.chargingMaid then return false end
		end

		if LegitAura.Enabled then
			if (tick() - bedwars.SwordController.lastSwing) > 0.2 then return false end
		end

		return sword, meta
	end

	Killaura = vape.Categories.Blatant:CreateModule({
		Name = 'KillauraL',
		Function = function(callback)
			if callback then
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = Limit.Enabled
					end)
				end

				if Animation.Enabled and not (identifyexecutor and table.find({'Argon', 'Delta'}, ({identifyexecutor()})[1])) then
					local fake = {
						Controllers = {
							ViewmodelController = {
								isVisible = function()
									return not Attacking
								end,
								playAnimation = function(...)
									if not Attacking then
										bedwars.ViewmodelController:playAnimation(select(2, ...))
									end
								end
							}
						}
					}
					-- Save the live controller upvalues.  Restoring to bedwars.Knit is not
					-- reliable: the game can use a different controller after an update.
					swordEffectFunction = oldSwing or bedwars.SwordController.playSwordEffect
					scytheAnimationFunction = bedwars.ScytheController.playLocalAnimation
					local _, currentSwordEffectController = debug.getupvalue(swordEffectFunction, 6)
					local _, currentScytheAnimationController = debug.getupvalue(scytheAnimationFunction, 3)
					swordEffectController = currentSwordEffectController
					scytheAnimationController = currentScytheAnimationController
					debug.setupvalue(swordEffectFunction, 6, fake)
					debug.setupvalue(scytheAnimationFunction, 3, fake)
					animationHooksInstalled = true

					task.spawn(function()
						local started = false
						repeat
							if Attacking then
								if not armC0 then
									armC0 = gameCamera.Viewmodel.RightHand.RightWrist.C0
								end
								local first = not started
								started = true

								if AnimationMode.Value == 'Random' then
									anims.Random = {{CFrame = CFrame.Angles(math.rad(math.random(1, 360)), math.rad(math.random(1, 360)), math.rad(math.random(1, 360))), Time = 0.12}}
								end

								for _, v in anims[AnimationMode.Value] do
									AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(first and (AnimationTween.Enabled and 0.001 or 0.1) or v.Time / AnimationSpeed.Value, Enum.EasingStyle.Linear), {
										C0 = armC0 * v.CFrame
									})
									AnimTween:Play()
									AnimTween.Completed:Wait()
									first = false
									if (not Killaura.Enabled) or (not Attacking) then break end
								end
							elseif started then
								started = false
								AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
									C0 = armC0
								})
								AnimTween:Play()
							end

							if not started then
								task.wait(1 / UpdateRate.Value)
							end
						until (not Killaura.Enabled) or (not Animation.Enabled)
					end)
				end

				-- Schedule attack attempts independently from target scanning.  This keeps
				-- the requested rate stable instead of letting frame/update timing drift it.
				local nextAttack = tick()
				repeat
					local attacked = {}
					local ok = pcall(function()
						local sword, meta = getAttackData()
						Attacking = false
						store.KillauraTarget = nil
						local root = entitylib.isAlive and entitylib.character and entitylib.character.RootPart
						if sword and root then
							local plrs = entitylib.AllPosition({
								Range = SwingRange.Value,
								Wallcheck = Targets.Walls.Enabled or nil,
								Part = 'RootPart',
								Players = Targets.Players.Enabled,
								NPCs = Targets.NPCs.Enabled,
								Limit = MaxTargets.Value,
								Sort = sortmethods[Sort.Value]
							})

							if #plrs > 0 then
								switchItem(sword.tool, 0)
								local selfpos = root.Position
								local flatFacing = root.CFrame.LookVector * Vector3.new(1, 0, 1)
								-- Looking up/down shortens the projected look vector.  Normalizing it
								-- avoids falsely failing the angle check and dropping nearby targets.
								local localfacing = flatFacing.Magnitude > 0 and flatFacing.Unit or nil

								for _, v in plrs do
									if not Killaura.Enabled then break end
									if not v.RootPart then continue end
									local delta = (v.RootPart.Position - selfpos)
									local flatDelta = delta * Vector3.new(1, 0, 1)
									if flatDelta.Magnitude <= 0 then continue end
									local angle = localfacing and math.acos(math.clamp(localfacing:Dot(flatDelta.Unit), -1, 1)) or 0
									if angle > (math.rad(AngleSlider.Value) / 2) then continue end

									table.insert(attacked, {
										Entity = v,
										Check = delta.Magnitude > AttackRange.Value and BoxSwingColor or BoxAttackColor
									})
									targetinfo.Targets[v] = tick() + 1

									if not Attacking then
										Attacking = true
										store.KillauraTarget = v
										if not Swing.Enabled and AnimDelay < tick() and not LegitAura.Enabled then
										AnimDelay = tick() + 10 / ATTACKS_PER_TEN_SECONDS
											bedwars.SwordController:playSwordEffect(meta, false)
											if meta.displayName:find(' Scythe') then
												bedwars.ScytheController:playLocalAnimation()
											end

											if vape.ThreadFix then
												setthreadidentity(8)
											end
										end
									end

									if delta.Magnitude > AttackRange.Value then continue end

									local actualRoot = (v.Character and v.Character.PrimaryPart) or v.RootPart
									local now = tick()
									if actualRoot and now >= nextAttack then
										local attackInterval = 10 / ATTACKS_PER_TEN_SECONDS
										nextAttack = now + attackInterval - math.min(0.008, attackInterval * 0.025)
										local dir = CFrame.lookAt(selfpos, actualRoot.Position).LookVector
										local pos = selfpos + dir * math.max(delta.Magnitude - 14.399, 0)
										bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
										store.attackReach = (delta.Magnitude * 100) // 1 / 100
										store.attackReachUpdate = tick() + 1

										local remote = getAttackRemote()
										remote:FireServer({
											weapon = sword.tool,
											chargedAttack = {chargeRatio = 0},
											entityInstance = v.Character,
											validate = {
												raycast = {
													cameraPosition = {value = pos},
													cursorDirection = {value = dir}
												},
												targetPosition = {value = actualRoot.Position},
												selfPosition = {value = pos}
											}
										})
									end
								end
							end
						end

						for i, v in Boxes do
							v.Adornee = attacked[i] and attacked[i].Entity.RootPart or nil
							if v.Adornee then
								v.Color3 = Color3.fromHSV(attacked[i].Check.Hue, attacked[i].Check.Sat, attacked[i].Check.Value)
								v.Transparency = 1 - attacked[i].Check.Opacity
							end
						end

						for i, v in Particles do
							local rootPart = attacked[i] and attacked[i].Entity.RootPart
							v.Position = rootPart and rootPart.Position or Vector3.new(9e9, 9e9, 9e9)
							v.Parent = rootPart and gameCamera or nil
						end

						local faceRoot = attacked[1] and attacked[1].Entity.RootPart
						if Face.Enabled and faceRoot and root then
							local vec = faceRoot.Position * Vector3.new(1, 0, 1)
							root.CFrame = CFrame.lookAt(root.Position, Vector3.new(vec.X, root.Position.Y + 0.001, vec.Z))
						end
					end)
					if not ok then
						Attacking = false
						store.KillauraTarget = nil
					end

					-- Keep the attack loop at the selected cadence even while targets are
					-- present.  The old target-count delay could override Update rate and
					-- leave sword swings waiting long enough to be dropped.
					task.wait(1 / math.clamp(UpdateRate.Value, 1, 120))
				until not Killaura.Enabled
			else
				-- Stop the running attack/animation tasks before restoring normal input.
				Attacking = false
				if AnimTween then
					AnimTween:Cancel()
				end
				store.KillauraTarget = nil
				for _, v in Boxes do
					v.Adornee = nil
				end
				for _, v in Particles do
					v.Parent = nil
				end
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = true
					end)
				end
				if animationHooksInstalled and swordEffectFunction then
					debug.setupvalue(swordEffectFunction, 6, swordEffectController)
				end
				if animationHooksInstalled and scytheAnimationFunction then
					debug.setupvalue(scytheAnimationFunction, 3, scytheAnimationController)
				end
				swordEffectFunction, swordEffectController = nil, nil
				scytheAnimationFunction, scytheAnimationController = nil, nil
				animationHooksInstalled = false
				if armC0 then
					AnimTween = tweenService:Create(gameCamera.Viewmodel.RightHand.RightWrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
						C0 = armC0
					})
					AnimTween:Play()
				end
			end
		end,
		Tooltip = 'Attack players around you\nwithout aiming at them.'
	})
	Targets = Killaura:CreateTargets({
		Players = true,
		NPCs = true
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	SwingRange = Killaura:CreateSlider({
		Name = 'Swing range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AttackRange = Killaura:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AngleSlider = Killaura:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 360
	})
	UpdateRate = Killaura:CreateSlider({
		Name = 'Update rate',
		Min = 1,
		Max = 120,
		Default = 60,
		Suffix = 'hz'
	})
	AttackRate = Killaura:CreateSlider({
		Name = 'Attack attempts per 10s',
		Min = 35,
		Max = 35,
		Default = 35,
		Suffix = ' hits'
	})
	MaxTargets = Killaura:CreateSlider({
		Name = 'Max targets',
		Min = 1,
		Max = 5,
		Default = 5
	})
	Sort = Killaura:CreateDropdown({
		Name = 'Target Mode',
		List = methods
	})
	Mouse = Killaura:CreateToggle({Name = 'Require mouse down'})
	Swing = Killaura:CreateToggle({Name = 'No Swing'})
	GUI = Killaura:CreateToggle({Name = 'GUI check'})
	Killaura:CreateToggle({
		Name = 'Show target',
		Function = function(callback)
			BoxSwingColor.Object.Visible = callback
			BoxAttackColor.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local box = Instance.new('BoxHandleAdornment')
					box.Adornee = nil
					box.AlwaysOnTop = true
					box.Size = Vector3.new(3, 5, 3)
					box.CFrame = CFrame.new(0, -0.5, 0)
					box.ZIndex = 0
					box.Parent = vape.gui
					Boxes[i] = box
				end
			else
				for _, v in Boxes do
					v:Destroy()
				end
				table.clear(Boxes)
			end
		end
	})
	BoxSwingColor = Killaura:CreateColorSlider({
		Name = 'Target Color',
		Darker = true,
		DefaultHue = 0.6,
		DefaultOpacity = 0.5,
		Visible = false
	})
	BoxAttackColor = Killaura:CreateColorSlider({
		Name = 'Attack Color',
		Darker = true,
		DefaultOpacity = 0.5,
		Visible = false
	})
	Killaura:CreateToggle({
		Name = 'Target particles',
		Function = function(callback)
			ParticleTexture.Object.Visible = callback
			ParticleColor1.Object.Visible = callback
			ParticleColor2.Object.Visible = callback
			ParticleSize.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local part = Instance.new('Part')
					part.Size = Vector3.new(2, 4, 2)
					part.Anchored = true
					part.CanCollide = false
					part.Transparency = 1
					part.CanQuery = false
					part.Parent = Killaura.Enabled and gameCamera or nil
					local particles = Instance.new('ParticleEmitter')
					particles.Brightness = 1.5
					particles.Size = NumberSequence.new(ParticleSize.Value)
					particles.Shape = Enum.ParticleEmitterShape.Sphere
					particles.Texture = ParticleTexture.Value
					particles.Transparency = NumberSequence.new(0)
					particles.Lifetime = NumberRange.new(0.4)
					particles.Speed = NumberRange.new(16)
					particles.Rate = 128
					particles.Drag = 16
					particles.ShapePartial = 1
					particles.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
						ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
					})
					particles.Parent = part
					Particles[i] = part
				end
			else
				for _, v in Particles do
					v:Destroy()
				end
				table.clear(Particles)
			end
		end
	})
	ParticleTexture = Killaura:CreateTextBox({
		Name = 'Texture',
		Default = 'rbxassetid://14736249347',
		Function = function()
			for _, v in Particles do
				v.ParticleEmitter.Texture = ParticleTexture.Value
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor1 = Killaura:CreateColorSlider({
		Name = 'Color Begin',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor2 = Killaura:CreateColorSlider({
		Name = 'Color End',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleSize = Killaura:CreateSlider({
		Name = 'Size',
		Min = 0,
		Max = 1,
		Default = 0.2,
		Decimal = 100,
		Function = function(val)
			for _, v in Particles do
				v.ParticleEmitter.Size = NumberSequence.new(val)
			end
		end,
		Darker = true,
		Visible = false
	})
	Face = Killaura:CreateToggle({Name = 'Face target'})
	Animation = Killaura:CreateToggle({
		Name = 'Custom Animation',
		Function = function(callback)
			AnimationMode.Object.Visible = callback
			AnimationTween.Object.Visible = callback
			AnimationSpeed.Object.Visible = callback
			if Killaura.Enabled then
				Killaura:Toggle()
				Killaura:Toggle()
			end
		end
	})
	local animnames = {}
	for i in anims do
		table.insert(animnames, i)
	end
	AnimationMode = Killaura:CreateDropdown({
		Name = 'Animation Mode',
		List = animnames,
		Darker = true,
		Visible = false
	})
	AnimationSpeed = Killaura:CreateSlider({
		Name = 'Animation Speed',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10,
		Darker = true,
		Visible = false
	})
	AnimationTween = Killaura:CreateToggle({
		Name = 'No Tween',
		Darker = true,
		Visible = false
	})
	Limit = Killaura:CreateToggle({
		Name = 'Limit to items',
		Function = function(callback)
			if inputService.TouchEnabled and Killaura.Enabled then
				pcall(function()
					lplr.PlayerGui.MobileUI['2'].Visible = callback
				end)
			end
		end,
		Tooltip = 'Only attacks when the sword is held'
	})
	LegitAura = Killaura:CreateToggle({
		Name = 'Swing only',
		Tooltip = 'Only attacks while swinging manually'
	})
end)  

local Attacking
run(function()
	local Killaura
	local Targets
	local Sort
	local SwingRange
	local AttackRange
	local UpdateRate
	local AttackRate
	local HitGap
	local UncapFPS
	local FastHits
	local FastSwapDelay
	-- When on, the timing sliders are ignored and the best tested values are used, so the
	-- aura runs the same for everyone. Range, angle, targets and sort still use your sliders.
	local KABuiltIn
	local function kaBuiltIn()
		return KABuiltIn and KABuiltIn.Enabled
	end
	local FastRange
	local FastDebug
	local SilentFace
	local LagComp
	local MoveFix
	local ResendMiss
	local oldFpsCap
	local AngleSlider
	local MaxTargets
	local Mouse
	local Swing
	local GUI
	local BoxSwingColor
	local BoxAttackColor
	local ParticleTexture
	local ParticleColor1
	local ParticleColor2
	local ParticleSize
	local Face
	local Animation
	local AnimationMode
	local AnimationSpeed
	local AnimationTween
	local Limit
	local LegitAura
	local Particles, Boxes = {}, {}
	local anims, AnimDelay, AnimTween, armC0 = vape.Libraries.auraanims, tick()
	local swordEffectFunction, swordEffectController
	local scytheAnimationFunction, scytheAnimationController
	local animationHooksInstalled = false
	local runId = 0
	local AttackRemote
	local armWrist

	-- Returns the viewmodel wrist joint, or nil when it does not exist.
	local function getWrist()
		local viewmodel = gameCamera.Viewmodel
		local hand = viewmodel and viewmodel:FindFirstChild('RightHand')
		return hand and hand:FindFirstChild('RightWrist') or nil
	end
	local function isFuryPotionInUse()
		local hand = store.hand
		local tool = hand and hand.tool
		local itemName = hand and (hand.itemType or hand.Name) or (tool and tool.Name)
		if type(itemName) ~= 'string' then
			return false
		end

		itemName = itemName:lower()
		return itemName:find('fury', 1, true) ~= nil and itemName:find('potion', 1, true) ~= nil
	end

	local function refreshAttackRemote()
		local ok, remote = pcall(function()
			return bedwars.Client:Get(remotes.AttackEntity).instance
		end)
		if ok and remote then
			AttackRemote = remote
		end
	end

	local function getAttackData()
		-- Avoid re-equipping a sword while the Fury Potion consume animation is active.
		if isFuryPotionInUse() then
			return false
		end

		if Mouse.Enabled then
			if not inputService:IsMouseButtonPressed(0) then return false end
		end

		if GUI.Enabled then
			if bedwars.AppController:isLayerOpen(bedwars.UILayers.MAIN) then return false end
		end

		local sword = Limit.Enabled and store.hand or store.tools.sword
		if not sword or not sword.tool then return false end

		local meta = bedwars.ItemMeta[sword.tool.Name]
		if not meta or not meta.sword then return false end

		if Limit.Enabled then
			if not store.hand or store.hand.toolType ~= 'sword' or bedwars.DaoController.chargingMaid then return false end
		end

		if LegitAura.Enabled then
			-- 0.2s closed the gate between normal clicks (under 5 a second) and skipped hits
			if (tick() - bedwars.SwordController.lastSwing) > 0.4 then return false end
		end

		return sword, meta
	end

	Killaura = vape.Categories.Blatant:CreateModule({
		Name = 'KillauraV2',
		Function = function(callback)
			if callback then
				runId += 1
				local myRun = runId
				-- Executor API: setfpscap / getfpscap. Not on every executor.
				if UncapFPS.Enabled and setfpscap then
					pcall(function()
						oldFpsCap = getfpscap and getfpscap() or nil
						setfpscap(1000)
					end)
				end
				refreshAttackRemote()
				task.spawn(function()
					repeat
						task.wait(2)
						if Killaura.Enabled then
							refreshAttackRemote()
						end
					until (not Killaura.Enabled) or runId ~= myRun
				end)
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = Limit.Enabled
					end)
				end

				if Animation.Enabled and not (identifyexecutor and table.find({'Argon', 'Delta'}, ({identifyexecutor()})[1])) then
					local fake = {
						Controllers = {
							ViewmodelController = {
								isVisible = function()
									return not Attacking
								end,
								playAnimation = function(...)
									if not Attacking then
										bedwars.ViewmodelController:playAnimation(select(2, ...))
									end
								end
							}
						}
					}
					swordEffectFunction = oldSwing or bedwars.SwordController.playSwordEffect
					scytheAnimationFunction = bedwars.ScytheController.playLocalAnimation
					pcall(function()
						local _, currentSwordEffectController = debug.getupvalue(swordEffectFunction, 6)
						local _, currentScytheAnimationController = debug.getupvalue(scytheAnimationFunction, 3)
						swordEffectController = currentSwordEffectController
						scytheAnimationController = currentScytheAnimationController
						animationHooksInstalled = true
						debug.setupvalue(swordEffectFunction, 6, fake)
						debug.setupvalue(scytheAnimationFunction, 3, fake)
					end)

					task.spawn(function()
						local started = false
						repeat
							local wrist = getWrist()
							if wrist and wrist ~= armWrist then
								armWrist = wrist
								armC0 = wrist.C0
							end
							if wrist and Attacking then
								local first = not started
								started = true

								if AnimationMode.Value == 'Random' then
									anims.Random = {{CFrame = CFrame.Angles(math.rad(math.random(1, 360)), math.rad(math.random(1, 360)), math.rad(math.random(1, 360))), Time = 0.12}}
								end

								local animationSpeed = math.max(AnimationSpeed.Value, 0.05)
								for _, v in anims[AnimationMode.Value] or {} do
									local tweenTime = first and (AnimationTween.Enabled and 0.001 or 0.1) or v.Time / animationSpeed
									AnimTween = tweenService:Create(wrist, TweenInfo.new(tweenTime, Enum.EasingStyle.Linear), {
										C0 = armC0 * v.CFrame
									})
									AnimTween:Play()
									-- Wait by time so a destroyed viewmodel cannot hang this thread.
									task.wait(tweenTime)
									first = false
									if (not Killaura.Enabled) or (not Attacking) or runId ~= myRun or not wrist.Parent then break end
								end
							elseif started then
								started = false
								if wrist and armC0 then
									AnimTween = tweenService:Create(wrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
										C0 = armC0
									})
									AnimTween:Play()
								end
							end

							if not started then
								task.wait(1 / math.max(kaBuiltIn() and 120 or UpdateRate.Value, 1))
							end
						until (not Killaura.Enabled) or (not Animation.Enabled) or runId ~= myRun
					end)
				end

				local nextAttack = 0
				-- Server time we expect the last hit to land.
				local predLast = 0
				-- When the 2nd SwordHit event for the current hit goes out.
				local secondAt = nil
				-- The hit we are waiting to see land (the target's damage stamp should move)
				local pendingHit = nil
				-- Targets whose damage stamp we've seen move after our hit, so a stamp that doesn't move means a miss
				local stampTrust = setmetatable({}, {__mode = 'k'})
				-- Last time you or the target were moving. Standing still uses the plain 36-hit way;
				-- moving tricks only turn on while moving (and for 0.4s after, so they don't flicker)
				local lastMoveAt = 0
				-- The server takes at most 300 SwordHit events a minute (the game's default limit).
				-- Count what we sent in the last minute so long fights never run out mid-fight.
				local sendTimes = {}
				local function sentLastMinute()
					local clock = os.clock()
					while sendTimes[1] and clock - sendTimes[1] > 61 do
						table.remove(sendTimes, 1)
					end
					return #sendTimes
				end
				-- Smoothed frame time and ping, used to send each hit early by the right amount.
				local frameDt = 1 / 60
				local pingAhead = 0.035
				local lastPingRead = 0
				local hbConn = runService.Heartbeat:Connect(function(dt)
					frameDt = frameDt * 0.9 + math.min(dt, 0.1) * 0.1
				end)

				-- Silent face: face the target only in what the server sees, put our real turn back before drawing
				local silentFacePart
				local savedRot

				-- Lag compensation (same numbers as catsix): where the server thinks we are and where the target really is
				local trailTimes, trailPositions = {}, {}
				local function trackTrail(position, now)
					local count = #trailTimes
					if count > 0 and now - trailTimes[count] > 0.25 then
						table.clear(trailTimes)
						table.clear(trailPositions)
					end
					table.insert(trailTimes, now)
					table.insert(trailPositions, position)
					while #trailTimes > 2 and now - trailTimes[2] >= 0.3 do
						table.remove(trailTimes, 1)
						table.remove(trailPositions, 1)
					end
				end
				local function trailAt(moment, fallback)
					local count = #trailTimes
					if count == 0 then
						return fallback
					end
					if moment <= trailTimes[1] then
						return trailPositions[1]
					end
					for i = count, 2, -1 do
						if trailTimes[i - 1] <= moment then
							local span = trailTimes[i] - trailTimes[i - 1]
							local alpha = span > 0 and (moment - trailTimes[i - 1]) / span or 1
							return trailPositions[i - 1]:Lerp(trailPositions[i], math.clamp(alpha, 0, 1))
						end
					end
					return trailPositions[count]
				end
				local function lagOffset(velocity, lag)
					local offset = velocity * lag
					return offset.Magnitude > 8 and offset.Unit * 8 or offset
				end

				local faceConn = runService.Heartbeat:Connect(function()
					local root = entitylib.isAlive and entitylib.character.RootPart
					if root then
						trackTrail(root.Position, os.clock())
					end
					if root and silentFacePart and silentFacePart.Parent then
						local flat = Vector3.new(silentFacePart.Position.X - root.Position.X, 0, silentFacePart.Position.Z - root.Position.Z)
						if flat.Magnitude > 0.1 then
							savedRot = root.CFrame - root.Position
							root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
						end
					end
				end)
				runService:BindToRenderStep('KillauraV2SilentFace', Enum.RenderPriority.First.Value, function()
					if savedRot then
						local root = entitylib.isAlive and entitylib.character.RootPart
						if root then
							root.CFrame = CFrame.new(root.Position) * savedRot
						end
						savedRot = nil
					end
				end)

				-- Fast hits state
				local lastReport = {}
				-- Shows why a fast-hit shot did or didn't go through (each message at most every 2s)
				local function fastReport(text)
					if FastDebug and FastDebug.Enabled and tick() - (lastReport[text] or 0) > 2 then
						lastReport[text] = tick()
						-- Also goes to the F9 console in case notifications are off
						warn('[Fast hits] '..text)
						notif('Fast hits', text, 3)
					end
				end
				local projReady = {}
				local swapping = false
				local swapStarted = 0
				-- After a Fast hits swap back to the sword, the server only sees the sword about
				-- one ping later. Sword hits sent before then ghost. Hold them until this time.
				local fastSwordReadyAt = 0
				local shotIndex = 0
				local hitRay = RaycastParams.new()
				hitRay.FilterType = Enum.RaycastFilterType.Exclude

				-- Every projectile we can throw between sword hits (crossbow, bow, fireball, snowball, gloop...)
				-- Take an item out with one server equip. Selecting the hotbar slot makes the game
				-- equip it (SetInvItem) and show it in hand; calling switchItem as well sent the same
				-- equip twice, so each fast hit used 4 of the server's ~300 equips a minute and the
				-- bow stopped coming out after about 67 fast hits. Flushing the store runs the game's
				-- equip right now; if the hand didn't change, fall back to switchItem.
				local function equipShown(tool, slot)
					if slot then
						bedwars.Store:dispatch({
							type = 'InventorySelectHotbarSlot',
							slot = slot
						})
						pcall(function()
							bedwars.Store:flush()
						end)
						local hand = lplr.Character and lplr.Character:FindFirstChild('HandInvItem')
						if hand and hand.Value == tool then
							table.insert(swapTimes, os.clock())
							return
						end
					end
					switchItem(tool, 0)
				end

				local function getFastShots()
					local list = {}
					for _, item in store.inventory.inventory.items do
						local itemMeta = bedwars.ItemMeta[item.itemType]
						local src = itemMeta and itemMeta.projectileSource
						-- Skip pearls, they would teleport you
						if src and item.tool and not item.itemType:find('pearl') and not (store.keepChickens and item.itemType == 'chicken_deploy') then
							-- Ammo is the first matching item we carry. Items with no ammo list (life bow,
							-- snowballs, fireballs) send nil, exactly like the game does. Sending the item's
							-- own name (e.g. 'life_bow') as ammo made the server throw the shot out (ghost).
							local ammo = nil
							local usable = true
							if src.ammoItemTypes and #src.ammoItemTypes > 0 then
								usable = false
								for _, other in store.inventory.inventory.items do
									if table.find(src.ammoItemTypes, other.itemType) then
										ammo = other.itemType
										usable = true
										break
									end
								end
							end
							if usable then
								-- Same as the game: the projectile type comes from the ammo (nil when there is none)
								local projType = src.projectileType
								if type(projType) == 'function' then
									local okType, result = pcall(projType, ammo)
									projType = okType and result or nil
								end
								local projMeta = projType and bedwars.ProjectileMeta[projType]
								if projMeta and type(projMeta.launchVelocity) == 'number' then
									table.insert(list, {item = item, tool = item.tool, ammo = ammo, proj = projType, meta = projMeta, src = src})
								end
							end
						end
					end
					return list
				end

				-- Short id like the game makes for its own shots
				local idChars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
				local function makeId(len)
					local out = table.create(len)
					for i = 1, len do
						local n = math.random(1, #idChars)
						out[i] = idChars:sub(n, n)
					end
					return table.concat(out)
				end

				local function getRemote(name)
					local ok, remote = pcall(function()
						return bedwars.Client:Get(name)
					end)
					return ok and remote or nil
				end

				-- Follow the shot ourselves and tell the server it hit the moment it reaches the target
				local function watchShot(id, origin, velocity, gravity, ent, lifetime)
					local character = ent.Character
					if not character or velocity.Magnitude <= 0 then
						return
					end
					local overlap = OverlapParams.new()
					overlap.FilterType = Enum.RaycastFilterType.Include
					overlap.FilterDescendantsInstances = {character}
					local steps = math.clamp(math.ceil(velocity.Magnitude / 170), 1, 16)
					local started = os.clock()
					local last = origin
					local watcher
					watcher = runService.Heartbeat:Connect(function()
						local elapsed = os.clock() - started
						if elapsed > (lifetime or 2) or not character.Parent then
							watcher:Disconnect()
							return
						end
						local position = origin + velocity * elapsed - Vector3.new(0, 0.5 * gravity * elapsed * elapsed, 0)
						for step = 1, steps do
							if #workspace:GetPartBoundsInBox(CFrame.new(last:Lerp(position, step / steps)), Vector3.new(3, 1, 3), overlap) > 0 then
								watcher:Disconnect()
								local hitRemote = getRemote('ProjectileHit')
								fastReport('Hit reported to the server')
								pcall(function()
									if hitRemote.SendToServer then
										hitRemote:SendToServer(id, character)
									else
										hitRemote.instance:FireServer(id, character)
									end
								end)
								return
							end
						end
						if workspace:Raycast(last, position - last, hitRay) then
							watcher:Disconnect()
							return
						end
						last = position
					end)
					Killaura:Clean(watcher)
				end

				-- Fire one shot at the target, built the same way as catsix's fast hits
				local function fireShot(shot, ent)
					local root = entitylib.character.RootPart
					local targetRoot = ent.RootPart
					local sendPosition = root.Position
					local rootPosition = targetRoot.Position
					local bowConst = type(bedwars.BowConstantsTable) == 'table' and bedwars.BowConstantsTable or {RelX = 0.8, RelY = -0.6, RelZ = 0}
					-- Launch from the bow offset in front of us, facing the target
					local shootPosition = (CFrame.new(sendPosition, rootPosition) * CFrame.new(Vector3.new(-(bowConst.RelX or 0), -(bowConst.RelY or 0), -(bowConst.RelZ or 0)))).Position
					local speed = shot.meta.launchVelocity
					local gravity = shot.meta.gravitationalAcceleration or 196.2
					-- Lead with the measured speed (works on players and NPCs), not the replicated one
					local targetVel = getMeasuredVelocity(ent)
					local inAir = (ent.Humanoid and ent.Humanoid.FloorMaterial == Enum.Material.Air) or math.abs(targetVel.Y) > 0.5
					local aimPosition, _, travelTime = prediction.SolveTrajectory(shootPosition, speed, gravity, rootPosition, targetVel, workspace.Gravity, ent.HipHeight, ent.Jumping and 42.6 or nil, nil, inAir, targetRoot.Position, targetRoot, nil, true)
					if not aimPosition or not travelTime then
						fastReport('Could not aim '..shot.item.itemType..' at the target')
						return false
					end
					-- Only shoot if nothing is in the way of the arc
					local ignore = {gameCamera, lplr.Character}
					for _, other in entitylib.List do
						if other.Character then
							table.insert(ignore, other.Character)
						end
					end
					hitRay.FilterDescendantsInstances = ignore
					if prediction.IsTrajectoryClear and not prediction.IsTrajectoryClear(shootPosition, aimPosition - shootPosition, gravity, travelTime, hitRay) then
						fastReport('Wall in the way of the '..shot.item.itemType..' shot')
						return false
					end
					local direction = CFrame.lookAt(shootPosition, aimPosition).LookVector
					local shotId = makeId(8)
					watchShot(shotId, shootPosition, direction * speed, gravity, ent, shot.meta.lifetimeSec)
					local fireRemote = getRemote('ProjectileFire') or getRemote(remotes.FireProjectile)
					if not fireRemote then
						fastReport('Projectile remote not found')
						return false
					end
					-- Draw it on our screen too (separate id so it can't double-report)
					pcall(function()
						bedwars.ProjectileController:createLocalProjectile(shot.meta, shot.proj, shot.proj, shootPosition, httpService:GenerateGUID(true), direction * speed, {drawDurationSeconds = 1})
					end)
					task.spawn(function()
						local ok, result = pcall(function()
							return fireRemote:CallServer(shot.tool, shot.ammo, shot.proj, shootPosition, sendPosition, direction * speed, shotId, {
								shotId = makeId(8),
								drawDurationSec = math.max(1, shot.src.maxStrengthChargeSec or 0)
							}, workspace:GetServerTimeNow() - (pingAhead * 2) / 10)
						end)
						local accepted = ok and (type(result) == 'table' and result.accepted or result == true)
						if accepted then
							fastReport('Shot accepted: '..shot.item.itemType)
						elseif not ok then
							fastReport('Shot errored: '..tostring(result))
						else
							local handValue = lplr.Character and lplr.Character:FindFirstChild('HandInvItem')
							local inHand = handValue and handValue.Value == shot.tool
							fastReport('Server rejected '..shot.item.itemType..' (holding it: '..tostring(inHand)..')')
						end
					end)
					return true
				end
				local lastTool
				local lastEquip = 0
				local lastErrorWarn = 0
				repeat
					local attacked = {}
					local ok, err = pcall(function()
						local sword, meta = getAttackData()
						Attacking = false
						store.KillauraTarget = nil
						local root = entitylib.isAlive and entitylib.character and entitylib.character.RootPart
						if sword and root then
							local plrs = entitylib.AllPosition({
								Range = SwingRange.Value,
								Wallcheck = Targets.Walls.Enabled or nil,
								Part = 'RootPart',
								Players = Targets.Players.Enabled,
								NPCs = Targets.NPCs.Enabled,
								Limit = MaxTargets.Value,
								Sort = sortmethods[Sort.Value]
							})

							if #plrs > 0 and not isFuryPotionInUse() then
								local handItem = lplr.Character and lplr.Character:FindFirstChild('HandInvItem')
								if swapping and os.clock() - swapStarted > 1 then
									-- A swap that never finished must not stop KillauraV2 for good
									swapping = false
								end
								-- Don't grab the sword back while Fast hits is holding a projectile (that undid the swap
								-- right away, so the shot went out while holding the sword and the server threw it away)
								if not swapping and (lastTool ~= sword.tool or (handItem and handItem.Value ~= sword.tool)) then
									-- Equip goes out before the hit on the same connection, so no need to wait for it
									switchItem(sword.tool, 0)
									lastTool = sword.tool
								end
								-- Stop if disabled or restarted while switchItem yielded.
								if runId ~= myRun or not Killaura.Enabled then return end
								local selfpos = root.Position

								for _, v in plrs do
									if not Killaura.Enabled then break end
									if not v.RootPart then continue end
									local delta = (v.RootPart.Position - selfpos)

									table.insert(attacked, {
										Entity = v,
										Check = delta.Magnitude > AttackRange.Value and BoxSwingColor or BoxAttackColor
									})
									targetinfo.Targets[v] = tick() + 1

									if not Attacking then
										Attacking = true
										store.KillauraTarget = v
									end

									-- Keep the remote within the range the currently equipped sword
									-- advertises. Drawing/target selection may extend farther, but firing
									-- beyond this point produces a local swing with no server damage.
									local reach = tonumber(meta.sword.attackRange) or 14.4
									local serverRange = math.min(AttackRange.Value, reach)
									local claimSelf, claimTarget, claimDir
									-- Only change what we send when someone is moving, so standing still stays exactly the same
									local selfVel = root.AssemblyLinearVelocity
									local otherVel = getHitVelocity(v)
									if Vector3.new(selfVel.X, 0, selfVel.Z).Magnitude > 2 or Vector3.new(otherVel.X, 0, otherVel.Z).Magnitude > 2 then
										lastMoveAt = os.clock()
									end
									local moving = os.clock() - lastMoveAt < 0.4
									if LagComp.Enabled or (MoveFix.Enabled and moving) then
										-- The server checks us from where it last saw us (70-110ms ago) against where the target really is,
										-- and allows a bit past the sword's reach
										local nowClock = os.clock()
										local selfLow = trailAt(nowClock - 0.07, selfpos)
										local selfHigh = trailAt(nowClock - 0.11, selfpos)
										local selfRef = trailAt(nowClock - 0.09, selfpos)
										local seen = ((v.Character and v.Character.PrimaryPart) or v.RootPart).Position
										local targetVel = otherVel
										local reference = seen - lagOffset(targetVel, 0.12)
										local serverDistance = math.max((seen - selfLow).Magnitude, (seen - selfHigh).Magnitude, (reference - selfLow).Magnitude, (reference - selfHigh).Magnitude)
										if serverDistance > math.min(AttackRange.Value, reach + 3.2) then continue end
										-- Claim to stand just inside reach of the target, on the line from where the server has us
										claimTarget = seen - lagOffset(targetVel, 0.05)
										local claimDelta = claimTarget - selfRef
										claimDir = claimDelta.Magnitude > 0.001 and claimDelta.Unit or Vector3.new(0, -1, 0)
										claimSelf = claimTarget - claimDir * math.min(claimDelta.Magnitude, reach - 1)
									elseif delta.Magnitude > serverRange then
										continue
									end

									local actualRoot = (v.Character and v.Character.PrimaryPart) or v.RootPart
									local now = os.clock()
									local handNow = lplr.Character and lplr.Character:FindFirstChild('HandInvItem')
									local holdingSword = (not handNow) or handNow.Value == sword.tool or (store.hand and store.hand.tool == sword.tool)
									local targetAlive = v.Character and v.Character.Parent and entitylib.isVulnerable(v)
									local serverNow = workspace:GetServerTimeNow()
									if AttackRemote and actualRoot and holdingSword and targetAlive and not swapping and os.clock() >= fastSwordReadyAt and not isFuryPotionInUse() then
										local function sendHit()
											return pcall(function()
												local currentPosition = claimTarget or actualRoot.Position
												local sendSelf = claimSelf or selfpos
												local currentDirection = claimDir or CFrame.lookAt(sendSelf, currentPosition).LookVector
												-- Keep the local sword controller's attack timestamp in sync
												-- with the remote request for faster client hit registration.
												bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
												table.insert(sendTimes, os.clock())
												AttackRemote:FireServer({
													weapon = sword.tool,
													chargedAttack = {chargeRatio = 0},
													entityInstance = v.Character,
													validate = {
														raycast = {
															cameraPosition = {value = sendSelf},
															cursorDirection = {value = currentDirection}
														},
														targetPosition = {value = currentPosition},
														selfPosition = {value = sendSelf}
													}
												})
											end)
										end
										-- The server stamps hits on its 1/60s frames, so plan in frames.
										local tickLen = 1 / 60
										-- Plan from our last hit. The target's last-damage stamp only counts when it is
										-- close to ours, so someone else hitting the same target doesn't slow us down.
										local lastHit = v.Character and tonumber(v.Character:GetAttribute('LastDamageTakenTime')) or 0
										-- Missed hit check: if our hit should be showing by now but the target's stamp never moved,
										-- it got rejected, so send the next one right away instead of waiting a whole sword cooldown
										if pendingHit then
											if pendingHit.char ~= v.Character then
												pendingHit = nil
											elseif lastHit > pendingHit.before + 0.001 then
												stampTrust[v.Character] = true
												pendingHit = nil
											elseif ResendMiss.Enabled and moving and stampTrust[v.Character] and not secondAt and sentLastMinute() < 285 and serverNow > pendingHit.due + pingAhead * 2 + 0.05 then
												-- Only while moving: standing still already gets every hit, and a resend there just delays the next one
												pendingHit = nil
												predLast = lastHit
											end
										end
										local base = predLast
										if lastHit > 0 and (predLast == 0 or math.abs(lastHit - predLast) <= tickLen * 3) then
											base = math.max(lastHit, predLast)
										end
										local swordSpeed = math.max(tonumber(meta.sword.attackSpeed) or 0, 10 / 34)
										-- The Adetunde frosty hammer swings at its own speed (0.35s, faster with its SPEED
										-- upgrade), not the 0.3s sword cooldown. Always time it to that when holding it.
										-- The game reads the upgrade and the hit counter off our player, not the hammer
										-- or character; reading the wrong place saw no upgrades and a 0 counter, which
										-- added the 1s first-swing wait to every hit.
										if sword.tool and sword.tool.Name == 'frosty_hammer' then
											local lvl = tonumber(lplr:GetAttribute('speed')) or 0
											local hammerSpeed = lvl == 1 and 0.32 or lvl == 2 and 0.28 or lvl == 3 and 0.25 or 0.35
											-- Same check as the game: only the first swing (counter exactly 0) winds up for 1s
											if lplr:GetAttribute('HammerHitCount') == 0 then
												hammerSpeed = 1
											end
											swordSpeed = hammerSpeed
										end
										local hitGap = ((kaBuiltIn() and 285 or HitGap.Value) / 1000) * (swordSpeed / 0.3)
										-- Frame we want the hit stamped on (285 ms = 17 frames). Aim to arrive half a frame
										-- before it, so the server handles it on exactly that frame and never a frame late.
										local gapTicks = math.max(math.floor(hitGap / tickLen + 0.001), 1)
										-- The server takes only 300 sword events a minute. A backup costs an extra event, so only
										-- add one while there is room; without a backup, wait 18 frames (the server always takes that).
										-- This keeps hitting at full speed in short fights and never runs into the limit in long ones.
										local lowRoom = sentLastMinute() >= 285
										-- Out of room for backups: a standing target still takes every hit at 17 frames
										-- without one, so only slow to 18 frames while they move. Before, every hit slowed
										-- to 18 once a long fight used up the room, about 5% fewer hits from then on.
										if lowRoom and moving then
											gapTicks += 1
										end
										local stampAt = base + gapTicks * tickLen
										local arriveAt = stampAt - tickLen * 0.5
										-- Read ping twice a second: half the round trip is the time a packet takes to reach the server.
										if now - lastPingRead > 0.5 then
											lastPingRead = now
											local okPing, pingMs = pcall(function()
												return game:GetService('Stats').Network.ServerStatsItem['Data Ping']:GetValue()
											end)
											if okPing and type(pingMs) == 'number' and pingMs > 0 then
												pingAhead = pingAhead * 0.7 + math.clamp(pingMs / 2000, 0, 0.25) * 0.3
											end
										end
										-- Send early by one-way ping plus half a frame, so low FPS does not make hits late.
										local ahead = pingAhead + frameDt / 2
										-- Backup event: arrives one frame after the 1st. If the 1st came in a hair early and
										-- got rejected, this one lands on the next frame and still counts.
										if secondAt and serverNow >= secondAt - ahead then
											secondAt = nil
											if not lowRoom then
												sendHit()
											end
										end
										if serverNow >= arriveAt - ahead then
											predLast = math.max(stampAt, serverNow + pingAhead)
											if not Swing.Enabled and not LegitAura.Enabled then
												bedwars.SwordController:playSwordEffect(meta, false)
												if type(meta.displayName) == 'string' and meta.displayName:find(' Scythe', 1, true) then
													bedwars.ScytheController:playLocalAnimation()
												end

												if vape.ThreadFix then
													setthreadidentity(8)
												end
											end
											local sent = sendHit()
											-- Queue the backup to arrive one server frame after the 1st.
											secondAt = sent and (math.max(arriveAt, serverNow + ahead) + tickLen) or nil
											if sent then
												pendingHit = {char = v.Character, before = lastHit, due = secondAt}
												store.attackReach = (delta.Magnitude * 100) // 1 / 100
												store.attackReachUpdate = tick() + 1
												else
													-- Failed remote: retry on the next loop.
													predLast = 0
													secondAt = nil
												end
											end
											-- Fast hits: once both sword events for this hit are out, swap to a projectile, fire, swap back
											if FastHits.Enabled and not secondAt and not swapping and delta.Magnitude <= FastRange.Value and swapsLastMinute() <= 270 then
												local nextSend = arriveAt - ahead
												local swapTime = (kaBuiltIn() and 77 or FastSwapDelay.Value) / 1000
												-- The real hold is at least our ping (see below), so only swap when that
												-- whole hold fits before the next sword hit. Otherwise the swap delays it.
												local pingFit = 0.05
												pcall(function()
													pingFit = lplr:GetNetworkPing()
												end)
												local realHold = math.max(swapTime, pingFit + 0.03)
												if nextSend - workspace:GetServerTimeNow() > realHold + 0.03 then
													local shots = getFastShots()
													if #shots == 0 then
														fastReport('No crossbow, bow, fireball, snowball or other projectile in your inventory')
													end
													-- Take the next item whose reload is over, so a slow crossbow doesn't block a ready snowball
													local clock = os.clock()
													local shot
													for _ = 1, #shots do
														shotIndex = shotIndex % #shots + 1
														if clock >= (projReady[shots[shotIndex].item.itemType] or 0) then
															shot = shots[shotIndex]
															break
														end
													end
													if shot then
														if clock - (projReady.lastShot or 0) >= 0.25 then
															projReady.lastShot = clock
															-- Each item's own reload time
															projReady[shot.item.itemType] = clock + (tonumber(shot.src.fireDelaySec) or 0.1)
															swapping = true
															swapStarted = clock
															local swordTool = sword.tool
															task.spawn(function()
																fastReport('Swapping to '..shot.item.itemType)
																local ok, err = pcall(function()
																	-- Really take the item out: select its hotbar slot so you see it in your hand,
																	-- hold it for the hold time, fire, then go back to the sword the same way
																	-- Swap on the server right away and show it in your hand (one equip)
																	equipShown(shot.tool, getHotbar(shot.tool))
																	-- Hold at least one ping before firing, or the server has not registered the
																	-- swap yet and still sees the sword, so it throws the projectile out (ghost shot)
																	local holdFor = swapTime
																	local pingNow = 0.05
																	pcall(function()
																		pingNow = lplr:GetNetworkPing()
																	end)
																	holdFor = math.max(swapTime, pingNow + 0.03)
																	task.wait(holdFor)
																	if entitylib.isAlive and v.RootPart and v.RootPart.Parent then
																		fireShot(shot, v)
																	end
																end)
																if not ok then
																	fastReport('Error: '..tostring(err))
																end
																pcall(function()
																	-- Sword back right away (this is what lets the next sword hit go out on time),
																	-- then select its slot so your hand shows the sword again
																	equipShown(swordTool, getHotbar(swordTool))
																end)
																-- The sword equip goes out before the next hit on the same connection, so
																-- the server has it in time. Waiting a ping here used to block the next
																-- sword hit and cost hits, so the sword is free again right away.
																swapping = false
															end)
														end
													end
												end
											end
									end
								end
							end
						end

						for i, v in Boxes do
							v.Adornee = attacked[i] and attacked[i].Entity.RootPart or nil
							if v.Adornee then
								v.Color3 = Color3.fromHSV(attacked[i].Check.Hue, attacked[i].Check.Sat, attacked[i].Check.Value)
								v.Transparency = 1 - attacked[i].Check.Opacity
							end
						end

						for i, v in Particles do
							local rootPart = attacked[i] and attacked[i].Entity.RootPart
							local newParent = rootPart and gameCamera or nil
							if rootPart then
								v.Position = rootPart.Position
							end
							if v.Parent ~= newParent then
								v.Parent = newParent
							end
						end

						local faceRoot = attacked[1] and attacked[1].Entity.RootPart
						silentFacePart = (SilentFace.Enabled or (MoveFix.Enabled and os.clock() - lastMoveAt < 0.4)) and not Face.Enabled and attacked[1] and attacked[1].Check == BoxAttackColor and faceRoot or nil
						if Face.Enabled and faceRoot and root then
							local vec = faceRoot.Position * Vector3.new(1, 0, 1)
							root.CFrame = CFrame.lookAt(root.Position, Vector3.new(vec.X, root.Position.Y + 0.001, vec.Z))
						end
					end)
					if not ok then
						Attacking = false
						store.KillauraTarget = nil
						if os.clock() - lastErrorWarn > 5 then
							lastErrorWarn = os.clock()
							warn('[KillauraV2] ' .. tostring(err))
						end
					end

					task.wait(1 / math.clamp((kaBuiltIn() and 120 or UpdateRate.Value) * 4, 240, 1000))
				until (not Killaura.Enabled) or runId ~= myRun
				hbConn:Disconnect()
				faceConn:Disconnect()
				runService:UnbindFromRenderStep('KillauraV2SilentFace')
				silentFacePart = nil
				if savedRot and entitylib.isAlive then
					local root = entitylib.character.RootPart
					root.CFrame = CFrame.new(root.Position) * savedRot
				end
				savedRot = nil
			else
				runId += 1
				if oldFpsCap and setfpscap then
					pcall(setfpscap, oldFpsCap)
				end
				oldFpsCap = nil
				Attacking = false
				if AnimTween then
					AnimTween:Cancel()
				end
				store.KillauraTarget = nil
				for _, v in Boxes do
					v.Adornee = nil
				end
				for _, v in Particles do
					v.Parent = nil
				end
				if inputService.TouchEnabled then
					pcall(function()
						lplr.PlayerGui.MobileUI['2'].Visible = true
					end)
				end
				if animationHooksInstalled and swordEffectFunction and swordEffectController then
					debug.setupvalue(swordEffectFunction, 6, swordEffectController)
				end
				if animationHooksInstalled and scytheAnimationFunction and scytheAnimationController then
					debug.setupvalue(scytheAnimationFunction, 3, scytheAnimationController)
				end
				swordEffectFunction, swordEffectController = nil, nil
				scytheAnimationFunction, scytheAnimationController = nil, nil
				animationHooksInstalled = false
				local wrist = getWrist()
				if wrist and armC0 then
					AnimTween = tweenService:Create(wrist, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
						C0 = armC0
					})
					AnimTween:Play()
				end
				armC0 = nil
				armWrist = nil
			end
		end,
		Tooltip = 'Attack players around you\nwithout aiming at them.'
	})
	Targets = Killaura:CreateTargets({
		Players = true,
		NPCs = true
	})
	local methods = {'Damage', 'Distance'}
	for i in sortmethods do
		if not table.find(methods, i) then
			table.insert(methods, i)
		end
	end
	SwingRange = Killaura:CreateSlider({
		Name = 'Swing range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AttackRange = Killaura:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AngleSlider = Killaura:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 360
	})
	UpdateRate = Killaura:CreateSlider({
		Name = 'Update rate',
		Min = 60,
		Max = 120,
		Default = 120,
		Suffix = 'hz'
	})
	AttackRate = Killaura:CreateSlider({
		Name = 'Attack attempts per 10s',
		Min = 20,
		Max = 600,
		Default = 35,
		Suffix = ' hits',
		Tooltip = 'Speed cap. Your sword cooldown sets the real max.'
	})
	HitGap = Killaura:CreateSlider({
		Name = 'Delay between hits (ms)',
		Min = 270,
		Max = 320,
		Default = 285,
		Suffix = 'ms',
		Tooltip = 'Time between hits for a 0.3s sword.\n284-299ms = every 17 server frames (fastest).\nPing and FPS are buffered for you.'
	})
	KABuiltIn = Killaura:CreateToggle({
		Name = 'Built-in settings',
		Default = true,
		Tooltip = 'Uses the best tested timing (285ms hits, 120hz updates, 77ms fast hits hold).\nYour range, angle, targets and sort are not changed.\nTurn off to use the timing sliders.'
	})
	UncapFPS = Killaura:CreateToggle({
		Name = 'Uncap FPS',
		Default = true,
		Tooltip = 'Sets the FPS cap to 1000 while on.\nMore FPS = hits leave closer to on time.'
	})
	FastHits = Killaura:CreateToggle({
		Name = 'Fast hits',
		Tooltip = 'Between sword hits, swaps to your crossbow, bow, fireball,\nsnowball, gloop or other projectile, fires it at the target\nand swaps back. Uses each item\'s own reload time.'
	})
	FastSwapDelay = Killaura:CreateSlider({
		Name = 'Fast hits hold time',
		Min = 30,
		Max = 150,
		Default = 50,
		Suffix = 'ms',
		Tooltip = 'How long you hold the bow (you can see it in your hand) before it fires and goes back to the sword.\nRaise it if the messages say the server rejected the shot.'
	})
	FastDebug = Killaura:CreateToggle({
		Name = 'Fast hits messages',
		Default = true,
		Tooltip = 'Shows on screen why a fast-hit shot did or did not go through.'
	})
	FastRange = Killaura:CreateSlider({
		Name = 'Fast hits range',
		Min = 5,
		Max = 40,
		Default = 20,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	MaxTargets = Killaura:CreateSlider({
		Name = 'Max targets',
		Min = 1,
		Max = 5,
		Default = 5
	})
	Sort = Killaura:CreateDropdown({
		Name = 'Target Mode',
		List = methods
	})
	Mouse = Killaura:CreateToggle({Name = 'Require mouse down'})
	Swing = Killaura:CreateToggle({Name = 'No Swing'})
	GUI = Killaura:CreateToggle({Name = 'GUI check'})
	Killaura:CreateToggle({
		Name = 'Show target',
		Function = function(callback)
			BoxSwingColor.Object.Visible = callback
			BoxAttackColor.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local box = Instance.new('BoxHandleAdornment')
					box.Adornee = nil
					box.AlwaysOnTop = true
					box.Size = Vector3.new(3, 5, 3)
					box.CFrame = CFrame.new(0, -0.5, 0)
					box.ZIndex = 0
					box.Parent = vape.gui
					Boxes[i] = box
				end
			else
				for _, v in Boxes do
					v:Destroy()
				end
				table.clear(Boxes)
			end
		end
	})
	BoxSwingColor = Killaura:CreateColorSlider({
		Name = 'Target Color',
		Darker = true,
		DefaultHue = 0.6,
		DefaultOpacity = 0.5,
		Visible = false
	})
	BoxAttackColor = Killaura:CreateColorSlider({
		Name = 'Attack Color',
		Darker = true,
		DefaultOpacity = 0.5,
		Visible = false
	})
	Killaura:CreateToggle({
		Name = 'Target particles',
		Function = function(callback)
			ParticleTexture.Object.Visible = callback
			ParticleColor1.Object.Visible = callback
			ParticleColor2.Object.Visible = callback
			ParticleSize.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local part = Instance.new('Part')
					part.Size = Vector3.new(2, 4, 2)
					part.Anchored = true
					part.CanCollide = false
					part.Transparency = 1
					part.CanQuery = false
					part.Parent = Killaura.Enabled and gameCamera or nil
					local particles = Instance.new('ParticleEmitter')
					particles.Brightness = 1.5
					particles.Size = NumberSequence.new(ParticleSize.Value)
					particles.Shape = Enum.ParticleEmitterShape.Sphere
					particles.Texture = ParticleTexture.Value
					particles.Transparency = NumberSequence.new(0)
					particles.Lifetime = NumberRange.new(0.4)
					particles.Speed = NumberRange.new(16)
					particles.Rate = 128
					particles.Drag = 16
					particles.ShapePartial = 1
					particles.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
						ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
					})
					particles.Parent = part
					Particles[i] = part
				end
			else
				for _, v in Particles do
					v:Destroy()
				end
				table.clear(Particles)
			end
		end
	})
	ParticleTexture = Killaura:CreateTextBox({
		Name = 'Texture',
		Default = 'rbxassetid://14736249347',
		Function = function()
			for _, v in Particles do
				v.ParticleEmitter.Texture = ParticleTexture.Value
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor1 = Killaura:CreateColorSlider({
		Name = 'Color Begin',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor2 = Killaura:CreateColorSlider({
		Name = 'Color End',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleSize = Killaura:CreateSlider({
		Name = 'Size',
		Min = 0,
		Max = 1,
		Default = 0.2,
		Decimal = 100,
		Function = function(val)
			for _, v in Particles do
				v.ParticleEmitter.Size = NumberSequence.new(val)
			end
		end,
		Darker = true,
		Visible = false
	})
	Face = Killaura:CreateToggle({Name = 'Face target'})
	MoveFix = Killaura:CreateToggle({
		Name = 'Moving hits fix',
		Default = true,
		Tooltip = 'Sends where the server sees you and the target, and faces the target\nfor the server only (your screen does not turn).'
	})
	ResendMiss = Killaura:CreateToggle({
		Name = 'Resend misses',
		Default = true,
		Tooltip = 'Resends right away when a hit does not show up on the target.'
	})
	LagComp = Killaura:CreateToggle({
		Name = 'Lag compensation (test)',
		Tooltip = 'Off = the timing that got 36 on the dummy.\nOn = sends where the server sees you and the target (like catsix).\nOnly turn on to test against moving players.'
	})
	SilentFace = Killaura:CreateToggle({
		Name = 'Silent face',
		Tooltip = 'Faces the target only for the server (not on your screen),\nso hits don\'t ghost while you move around.'
	})
	Animation = Killaura:CreateToggle({
		Name = 'Custom Animation',
		Function = function(callback)
			AnimationMode.Object.Visible = callback
			AnimationTween.Object.Visible = callback
			AnimationSpeed.Object.Visible = callback
			if Killaura.Enabled then
				Killaura:Toggle()
				Killaura:Toggle()
			end
		end
	})
	local animnames = {}
	for i in anims do
		table.insert(animnames, i)
	end
	AnimationMode = Killaura:CreateDropdown({
		Name = 'Animation Mode',
		List = animnames,
		Darker = true,
		Visible = false
	})
	AnimationSpeed = Killaura:CreateSlider({
		Name = 'Animation Speed',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10,
		Darker = true,
		Visible = false
	})
	AnimationTween = Killaura:CreateToggle({
		Name = 'No Tween',
		Darker = true,
		Visible = false
	})
	Limit = Killaura:CreateToggle({
		Name = 'Limit to items',
		Function = function(callback)
			if inputService.TouchEnabled and Killaura.Enabled then
				pcall(function()
					lplr.PlayerGui.MobileUI['2'].Visible = callback
				end)
			end
		end,
		Tooltip = 'Only attacks when the sword is held'
	})
	LegitAura = Killaura:CreateToggle({
		Name = 'Swing only',
		Tooltip = 'Only attacks while swinging manually'
	})

	task.defer(function()
		if not Killaura.Enabled then
			Killaura:Toggle()
		end
	end)
end)

run(function()
	local FastPickup
	local FastPickupDelay
	local PickupRemote = replicatedStorage:WaitForChild('rbxts_include'):WaitForChild('node_modules'):WaitForChild('@rbxts'):WaitForChild('net'):WaitForChild('out'):WaitForChild('_NetManaged'):WaitForChild('PickupItemDrop')

	FastPickup = vape.Categories.Blatant:CreateModule({
		Name = 'FastPickup',
		Tooltip = 'picks up items fast asl',
		Function = function(callback)
			if callback then
				local pending = setmetatable({}, {__mode = 'k'})
				local nextAttempt = setmetatable({}, {__mode = 'k'})
				local maxRequestsPerScan = 4
				FastPickup:Clean(task.spawn(function()
					while FastPickup.Enabled do
						if entitylib.isAlive then
							local now = tick()
							local sent = 0
							for _, drop in pairs(workspace:WaitForChild('ItemDropsCache'):GetChildren()) do
								if sent >= maxRequestsPerScan then break end
								if not drop.Parent or pending[drop] or (nextAttempt[drop] or 0) > now then
									continue
								end
								pending[drop] = true
								nextAttempt[drop] = now + math.max(FastPickupDelay.Value, 0.25)
								sent += 1
								task.spawn(function()
									if FastPickupDelay.Value > 0 then
										task.wait(FastPickupDelay.Value)
									end
									pcall(function()
										PickupRemote:InvokeServer({ itemDrop = drop })
									end)
									pending[drop] = nil
								end)
							end
						end
						task.wait(0.15)
					end
				end))
			end
		end,
	})

	FastPickupDelay = FastPickup:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 0.5,
		Default = 0,
		Decimal = 100,
		Suffix = 's',
	})
end)

run(function()
	local RegentCD
	local CD
	local lastDash = -math.huge
	local old = nil
	
	RegentCD = vape.Categories.Kits:CreateModule({
		Name = "RegentCooldown",
		Tooltip = "Custom cooldown for Void Regent axe",
		Function = function(callback)
			if callback then
				local old = bedwars.CooldownController.isOnCooldown
				if lastDash == nil then
					lastDash = -1
				end
				bedwars.CooldownController.isOnCooldown = function(self, id)
					if id == bedwars.CooldownIDS.VOID_AXE then
						local currentTime = tick()
						if lastDash < 0 or (currentTime - lastDash >= CD.Value) then
							lastDash = currentTime
							return false 
						else
							return true 
						end
					end
					return old(self, id)
				end
			else
				if old then
					bedwars.CooldownController.isOnCooldown = old
				end
			end
		end
	})

	CD = RegentCD:CreateSlider({
		Name = "Cooldown",
		Min = 0,
		Max = 7,
		Default = 0,
		Decimal = 1,
		Suffix = function(val)
			if val == 1 then
				return 'second'
			end
			return 'seconds'
		end,
	})
end)

run(function()
	local AutoXP
	local Radius
	local SpamJump
	local OpenChests
	local TakeLoot
	local PlayAgain
	local home
	local lastSafe
	local moveDir = Vector3.zero
	local nextTurn = 0
	local nextJump = 0
	local chestVisited = {}
	local busy = false
	local nextActive = 0
	local turnedThisLife = false

	-- Bedwars flags you AFK on the server until its AfkController sees a big camera turn, then sends
	-- AfkInfo {afk = false} once. Send it ourselves, straight to the remote, so the flag always clears.
	local function markActive()
		local sent = pcall(function()
			bedwars.Client:Get('AfkInfo'):SendToServer({afk = false})
		end)
		if not sent then
			pcall(function()
				replicatedStorage.rbxts_include.node_modules['@rbxts'].net.out._NetManaged.AfkInfo:FireServer({afk = false})
			end)
		end
	end

	-- One big camera turn (over 60 degrees) so the game's own AfkController also reports us active.
	local function turnCamera()
		pcall(function()
			gameCamera.CFrame = gameCamera.CFrame * CFrame.Angles(0, math.rad(90), 0)
		end)
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	-- Same queue logic as AutoPlay: only the party leader queues, and only when not already queued.
	local function joinQueue()
		local state = bedwars.Store:getState()
		if not state.Game.customMatch and state.Party.leader.userId == lplr.UserId and state.Party.queueState == 0 then
			bedwars.QueueController:joinQueue(store.queueType)
		end
	end

	-- Rays ignore every character and the camera, so a player standing nearby never counts as ground.
	local function refreshFilter()
		local ignore = {gameCamera}
		for _, plr in playersService:GetPlayers() do
			if plr.Character then
				table.insert(ignore, plr.Character)
			end
		end
		rayParams.FilterDescendantsInstances = ignore
	end

	-- Solid ground at most 6 studs below a point. Anything deeper is a drop, so it counts as void.
	local function groundAt(pos)
		return workspace:Raycast(pos, Vector3.new(0, -9, 0), rayParams) ~= nil
	end

	-- Ground under every point along a straight line, checked every 1.5 studs.
	local function lineSafe(fromPos, toPos)
		local flat = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
		local dist = flat.Magnitude
		if dist < 0.1 then
			return groundAt(fromPos)
		end
		local dir = flat.Unit
		for step = 1.5, dist, 1.5 do
			if not groundAt(fromPos + dir * step) then
				return false
			end
		end
		return groundAt(fromPos + dir * dist)
	end

	local function isSafe(root, dir, ahead)
		return lineSafe(root.Position, root.Position + dir * ahead)
	end

	-- Random direction with ground for the next 8 studs, leaning back toward home when too far out.
	local function pickDirection(root)
		local flatHome = home and Vector3.new(home.X - root.Position.X, 0, home.Z - root.Position.Z)
		if flatHome and flatHome.Magnitude > Radius.Value and isSafe(root, flatHome.Unit, 8) then
			return flatHome.Unit
		end
		for _ = 1, 20 do
			local angle = math.random() * math.pi * 2
			local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
			if isSafe(root, dir, 8) then
				return dir
			end
		end
		return Vector3.zero
	end

	-- Nearest chest not visited lately that we can walk to in a straight line without crossing void.
	local function findChest(chests, root)
		local best, bestDist = nil, 60
		for _, chestPart in chests do
			if chestPart.Parent and (chestVisited[chestPart] or 0) < tick() then
				local dist = (chestPart.Position - root.Position).Magnitude
				if dist < bestDist and math.abs(chestPart.Position.Y - root.Position.Y) < 6 then
					if lineSafe(root.Position, chestPart.Position) then
						best, bestDist = chestPart, dist
					else
						chestVisited[chestPart] = tick() + 15
					end
				end
			end
		end
		return best
	end

	-- Walk up to a chest, open it with its own "Open" prompt like pressing E, take the loot in Skywars, close it.
	local function visitChest(chestPart, humanoid, root)
		busy = true
		chestVisited[chestPart] = tick() + 20
		local started = tick()
		repeat
			local toChest = Vector3.new(chestPart.Position.X - root.Position.X, 0, chestPart.Position.Z - root.Position.Z)
			if toChest.Magnitude <= 4.5 then
				break
			end
			local stepTo = root.Position + toChest.Unit * math.min(toChest.Magnitude - 3, 4)
			if not lineSafe(root.Position, stepTo) then
				busy = false
				return
			end
			humanoid:MoveTo(stepTo)
			task.wait(0.1)
		until not AutoXP.Enabled or not entitylib.isAlive or tick() - started > 8
		humanoid:MoveTo(root.Position)
		if not AutoXP.Enabled or not entitylib.isAlive or (chestPart.Position - root.Position).Magnitude > 7 then
			busy = false
			return
		end

		local prompt = chestPart:FindFirstChildWhichIsA('ProximityPrompt', true)
		if prompt then
			if fireproximityprompt then
				pcall(fireproximityprompt, prompt)
			else
				pcall(function()
					prompt:InputHoldBegin()
					task.wait()
					prompt:InputHoldEnd()
				end)
			end
		end
		task.wait(0.4)

		local folder = chestPart:FindFirstChild('ChestFolderValue')
		local chest = folder and folder.Value
		if chest and TakeLoot.Enabled and tostring(store.queueType):find('skywars') then
			for _, item in chest:GetChildren() do
				if item:IsA('Accessory') then
					pcall(function()
						bedwars.Client:GetNamespace('Inventory'):Get('ChestGetItem'):CallServer(chest, item)
					end)
					task.wait(0.15)
				end
			end
		end
		task.wait(0.3)
		pcall(function()
			if bedwars.AppController:isAppOpen('ChestApp') then
				bedwars.AppController:closeApp('ChestApp')
			end
		end)
		pcall(function()
			bedwars.Client:GetNamespace('Inventory'):Get('SetObservedChest'):SendToServer(nil)
		end)
		busy = false
	end

	local function stopMoving()
		moveDir = Vector3.zero
		if entitylib.isAlive and entitylib.character.Humanoid and entitylib.character.RootPart then
			entitylib.character.Humanoid:MoveTo(entitylib.character.RootPart.Position)
		end
	end

	AutoXP = vape.Categories.Utility:CreateModule({
		Name = 'AutoXP',
		Function = function(callback)
			if callback then
				local chests = collection('chest', AutoXP)
				table.clear(chestVisited)
				home, lastSafe, busy = nil, nil, false
				turnedThisLife, nextActive = false, 0

				-- Roblox's own 20 minute idle kick: drop its handlers, and answer it with a fake click if it still fires.
				pcall(function()
					for _, conn in getconnections(lplr.Idled) do
						conn:Disable()
					end
				end)
				AutoXP:Clean(lplr.Idled:Connect(function()
					pcall(function()
						local virtualUser = game:GetService('VirtualUser')
						virtualUser:CaptureController()
						virtualUser:ClickButton2(Vector2.zero)
					end)
				end))

				-- New life: remember where we spawned as the area to stay around.
				AutoXP:Clean(lplr.CharacterAdded:Connect(function()
					home, lastSafe, busy = nil, nil, false
					nextTurn = 0
					turnedThisLife, nextActive = false, 0
				end))

				AutoXP:Clean(vapeEvents.MatchEndEvent.Event:Connect(function()
					stopMoving()
					if PlayAgain.Enabled then
						task.delay(3, joinQueue)
					end
				end))

				AutoXP:Clean(vapeEvents.EntityDeathEvent.Event:Connect(function(deathTable)
					if PlayAgain.Enabled and deathTable.finalKill and deathTable.entityInstance == lplr.Character and store.matchState ~= 2 then
						task.delay(2, joinQueue)
					end
				end))

				if PlayAgain.Enabled and store.matchState == 2 then
					task.delay(1, joinQueue)
				end

				repeat
					-- Tell the server we are active every 15s, and turn the camera once per life.
					if entitylib.isAlive and tick() >= nextActive then
						nextActive = tick() + 15
						if not turnedThisLife then
							turnedThisLife = true
							turnCamera()
						end
						markActive()
					end
					if entitylib.isAlive and store.matchState == 1 and not busy then
						local root = entitylib.character.RootPart
						local humanoid = entitylib.character.Humanoid
						local grounded = humanoid.FloorMaterial ~= Enum.Material.Air
						refreshFilter()
						if not home then
							home = root.Position
						end
						if grounded and groundAt(root.Position) then
							lastSafe = root.Position
						end

						local chestPart = OpenChests.Enabled and grounded and findChest(chests, root)
						if chestPart then
							task.spawn(visitChest, chestPart, humanoid, root)
						else
							-- New direction every 2-4s, or right away when the next 8 studs lose ground.
							if tick() >= nextTurn or (moveDir ~= Vector3.zero and not isSafe(root, moveDir, 8)) then
								moveDir = pickDirection(root)
								nextTurn = tick() + 2 + math.random() * 2
							end
							-- MoveTo (a walk target, like click-to-move) is not reset by the game's controls every frame the way Move is.
							if moveDir ~= Vector3.zero then
								humanoid:MoveTo(root.Position + moveDir * 4)
							elseif lastSafe then
								humanoid:MoveTo(lastSafe)
							end

							-- A jump carries about 12 studs, so only jump when all of that has ground under it.
							if SpamJump.Enabled and grounded and tick() >= nextJump and (moveDir == Vector3.zero or isSafe(root, moveDir, 12)) then
								humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
								nextJump = tick() + 0.4 + math.random() * 0.3
							end
						end
					end
					task.wait(0.1)
				until not AutoXP.Enabled
				stopMoving()
			else
				stopMoving()
			end
		end,
		Tooltip = 'AFK XP farm: walks around without falling in the void, spam jumps, walks up to chests and opens them, plays again.'
	})
	Radius = AutoXP:CreateSlider({
		Name = 'Roam radius',
		Min = 5,
		Max = 60,
		Default = 20,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	SpamJump = AutoXP:CreateToggle({
		Name = 'Spam jump',
		Default = true
	})
	OpenChests = AutoXP:CreateToggle({
		Name = 'Open chests',
		Default = true
	})
	TakeLoot = AutoXP:CreateToggle({
		Name = 'Take loot (Skywars)',
		Default = true,
		Tooltip = 'In Skywars, takes everything out of chests it opens.'
	})
	PlayAgain = AutoXP:CreateToggle({
		Name = 'Play again',
		Default = true
	})
end)

run(function()
	local AutoWin
	local UseModules
	local DodgeArrows
	local UseBow
	local Bridge
	local Clutch
	local Loot
	local RetreatHP
	local Aggro
	local PlayAgain
	local ShowInfo

	-- Modules AutoWin turns on while it runs, and turns back off when it stops
	local SUPPORT_MODULES = {'Sprint', 'SilentAim', 'ArmorSwitch', 'AutoConsume', 'NoSlowdown'}
	local BEDWARS_MODULES = {'AutoBuy', 'Breaker'}

	local enabledByUs = {}
	local profiles = {}
	local projectiles = {}
	local chestVisited = {}
	local state = 'Idle'
	local target
	local lastSafe
	local lastTargetPos
	local lootUntil = 0
	local busy = false
	local shooting = false
	local towerUntil = 0
	local centerPos
	local centerLocked = false
	local middleDone = false
	local wantHold
	local stuckPos
	local stuckSince = 0
	local pearlThrown = false
	local lastHealth = 100
	local nextActive = 0
	local nextShot = 0
	local nextStrafe = 0
	local strafeSide = 1
	local nextJump = 0
	local dodgeUntil = 0
	local dodgeDir = Vector3.zero
	local nextScan = 0
	local matchStart = 0
	local infoGui
	local infoLabel

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude

	local projectileRemote
	task.spawn(function()
		pcall(function()
			projectileRemote = bedwars.Client:Get(remotes.FireProjectile).instance
		end)
	end)

	local function isSkywars()
		return tostring(store.queueType):find('skywars') ~= nil
	end

	local function getModule(name)
		return vape.Modules[name]
	end

	local function setModule(name, on)
		local mod = getModule(name)
		if mod and mod.Enabled ~= on then
			pcall(function()
				mod:Toggle()
			end)
			return true
		end
		return false
	end

	-- Turn on a helper module and remember that we did it
	local function useModule(name)
		local mod = getModule(name)
		if mod and not mod.Enabled then
			if setModule(name, true) then
				enabledByUs[name] = true
			end
		end
	end

	local function releaseModules()
		for name in enabledByUs do
			setModule(name, false)
		end
		table.clear(enabledByUs)
	end

	local function startModules()
		if not UseModules.Enabled then
			return
		end
		local ka = getModule('KillauraV2')
		local oldKa = getModule('Killaura')
		if not (ka and ka.Enabled) and not (oldKa and oldKa.Enabled) then
			useModule(ka and 'KillauraV2' or 'Killaura')
		end
		for _, name in SUPPORT_MODULES do
			useModule(name)
		end
		if not isSkywars() then
			for _, name in BEDWARS_MODULES do
				useModule(name)
			end
		end
	end

	local function markActive()
		local sent = pcall(function()
			bedwars.Client:Get('AfkInfo'):SendToServer({afk = false})
		end)
		if not sent then
			pcall(function()
				replicatedStorage.rbxts_include.node_modules['@rbxts'].net.out._NetManaged.AfkInfo:FireServer({afk = false})
			end)
		end
	end

	local function joinQueue()
		local s = bedwars.Store:getState()
		if not s.Game.customMatch and s.Party.leader.userId == lplr.UserId and s.Party.queueState == 0 then
			bedwars.QueueController:joinQueue(store.queueType)
		end
	end

	local function refreshFilter()
		local ignore = {gameCamera}
		for _, plr in playersService:GetPlayers() do
			if plr.Character then
				table.insert(ignore, plr.Character)
			end
		end
		for proj in projectiles do
			table.insert(ignore, proj)
		end
		rayParams.FilterDescendantsInstances = ignore
		overlapParams.FilterDescendantsInstances = ignore
	end

	local function groundAt(pos, depth)
		return workspace:Raycast(pos, Vector3.new(0, -(depth or 9), 0), rayParams) ~= nil
	end

	local function lineSafe(fromPos, toPos)
		local flat = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
		local dist = flat.Magnitude
		if dist < 0.1 then
			return groundAt(fromPos)
		end
		local dir = flat.Unit
		for step = 1.5, dist, 1.5 do
			if not groundAt(fromPos + dir * step) then
				return false
			end
		end
		return groundAt(fromPos + dir * dist)
	end

	-- How many of the 4 sides around a spot drop into the void (0 = safe middle, 4 = on a pillar)
	local function edgeExposure(pos)
		local count = 0
		for _, dir in {Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis} do
			if not groundAt(pos + dir * 4, 20) then
				count += 1
			end
		end
		return count
	end

	local function countBlocks()
		local total = 0
		for _, item in store.inventory.inventory.items do
			local meta = bedwars.ItemMeta[item.itemType]
			if meta and meta.block then
				total += item.amount or 0
			end
		end
		return total
	end

	local ADJACENT = {Vector3.new(3, 0, 0), Vector3.new(-3, 0, 0), Vector3.new(0, 0, 3), Vector3.new(0, 0, -3), Vector3.new(0, 3, 0), Vector3.new(0, -3, 0)}

	local function getBlockType()
		local wool = getWool()
		if wool then
			return wool
		end
		for _, item in store.inventory.inventory.items do
			local meta = bedwars.ItemMeta[item.itemType]
			if meta and meta.block then
				return item.itemType
			end
		end
	end

	-- A grid cell counts as solid if it has a placed block or any solid map part in it
	local function solidAt(cell)
		if getPlacedBlock(cell) then
			return true
		end
		for _, part in workspace:GetPartBoundsInBox(CFrame.new(cell), Vector3.new(2.6, 2.6, 2.6), overlapParams) do
			if part.CanCollide and part.Transparency < 1 then
				return true
			end
		end
		return false
	end

	local function hasAdjacent(cell)
		for _, offset in ADJACENT do
			if solidAt(cell + offset) then
				return true
			end
		end
		return false
	end

	-- Hold an item: pick its hotbar slot like pressing the number key, or equip it directly if it isn't on the hotbar
	local function holdItem(item)
		if not item or not item.tool then
			return false
		end
		local slot = getHotbar(item.tool)
		if slot then
			if store.inventory.hotbarSlot ~= slot then
				bedwars.Store:dispatch({
					type = 'InventorySelectHotbarSlot',
					slot = slot
				})
			end
		elseif not store.hand or store.hand.tool ~= item.tool then
			switchItem(item.tool, 0)
		end
		return true
	end

	local function holdSword()
		local sword = getSword()
		if sword then
			holdItem(sword)
		end
	end

	local function holdBlock()
		local blockType = getBlockType()
		local item = blockType and getItem(blockType)
		if item then
			holdItem(item)
		end
	end

	-- Place one block in a grid cell. Only works next to an existing block, like a real player.
	local function placeCell(cell)
		if solidAt(cell) then
			return true
		end
		local blockType = getBlockType()
		if not blockType or not hasAdjacent(cell) then
			return false
		end
		wantHold = 'block'
		if not shooting then
			holdBlock()
		end
		task.spawn(bedwars.placeBlock, cell, blockType)
		return true
	end

	-- The grid cell right under our feet
	local function feetCell(root)
		return roundPos(root.Position - Vector3.new(0, entitylib.character.HipHeight + 1.5, 0))
	end

	-- Bridge one block forward along the main axis, and only walk onto blocks that are really there
	local function bridgeStep(humanoid, root, dir)
		local snap = math.abs(dir.X) >= math.abs(dir.Z) and Vector3.new(math.sign(dir.X), 0, 0) or Vector3.new(0, 0, math.sign(dir.Z))
		local under = feetCell(root)
		if not solidAt(under) and not groundAt(root.Position, 6) then
			placeCell(under)
			humanoid:MoveTo(root.Position)
			return true
		end
		local first = under + snap * 3
		local second = first + snap * 3
		if not placeCell(first) then
			humanoid:MoveTo(root.Position)
			return false
		end
		placeCell(second)
		if solidAt(first) then
			local goal = solidAt(second) and second or first
			humanoid:MoveTo(Vector3.new(goal.X, root.Position.Y, goal.Z))
		else
			humanoid:MoveTo(root.Position)
		end
		return true
	end

	-- Clutch: put a block under us, or build toward the spot under us from the nearest block
	local function clutchPlace(root)
		local under = feetCell(root)
		for _, cell in {under, under - Vector3.new(0, 3, 0)} do
			if solidAt(cell) or placeCell(cell) then
				return true
			end
		end
		local center = bedwars.BlockController:getBlockPosition(under)
		local list = getBlocksInPoints(center - Vector3.new(3, 3, 3), center + Vector3.new(3, 3, 3))
		local nearest, best = nil, math.huge
		for _, pos in list do
			local d = (pos - under).Magnitude
			if d < best then
				nearest, best = pos, d
			end
		end
		if nearest then
			local diff = under - nearest
			local ax, ay, az = math.abs(diff.X), math.abs(diff.Y), math.abs(diff.Z)
			local snap
			if ax >= ay and ax >= az then
				snap = Vector3.new(math.sign(diff.X), 0, 0)
			elseif az >= ay then
				snap = Vector3.new(0, 0, math.sign(diff.Z))
			else
				snap = Vector3.new(0, math.sign(diff.Y), 0)
			end
			placeCell(nearest + snap * 3)
			return true
		end
		return false
	end

	local function armorReduction(armor)
		local total = 0
		for _, item in (armor or {}) do
			local meta = type(item) == 'table' and bedwars.ItemMeta[item.itemType]
			if meta and meta.armor then
				total += meta.armor.damageReductionMultiplier or 0
			end
		end
		return math.clamp(total, 0, 0.85)
	end

	local function swordDamage(items)
		local best = 10
		for _, item in (items or {}) do
			local meta = bedwars.ItemMeta[item.itemType]
			if meta and meta.sword and (meta.sword.damage or 0) > best then
				best = meta.sword.damage
			end
		end
		return best
	end

	local function hasRanged(items)
		local bow, arrows = false, false
		for _, item in (items or {}) do
			local meta = bedwars.ItemMeta[item.itemType]
			if meta and meta.projectileSource and meta.projectileSource.ammoItemTypes and table.find(meta.projectileSource.ammoItemTypes, 'arrow') then
				bow = true
			end
			if item.itemType == 'arrow' then
				arrows = true
			end
		end
		return bow and arrows
	end

	local function hasItem(items, name)
		for _, item in (items or {}) do
			if item.itemType == name then
				return true
			end
		end
		return false
	end

	local function myEffectiveHealth()
		local char = entitylib.character
		return (char.Humanoid.Health) / (1 - armorReduction(store.inventory.inventory.armor))
	end

	-- Read every enemy: health, armor, sword, bow, blocks, how close to the void, who they're fighting
	local function scanPlayers(root)
		local myDamage = swordDamage(store.inventory.inventory.items)
		local myEff = myEffectiveHealth()
		local seen = {}

		for _, ent in entitylib.List do
			if ent.Player and ent.Targetable and ent.RootPart and ent.Health and ent.Health > 0 then
				seen[ent.Player] = true
				local inv = store.inventories[ent.Player] or {items = {}, armor = {}}
				local p = profiles[ent.Player] or {lastHealth = ent.Health, archerAt = 0, hurtAt = 0}
				profiles[ent.Player] = p

				local pos = ent.RootPart.Position
				local vel = ent.RootPart.AssemblyLinearVelocity
				local toMe = root.Position - pos

				if ent.Health < p.lastHealth then
					p.hurtAt = tick()
				end
				p.lastHealth = ent.Health
				p.ent = ent
				p.pos = pos
				p.vel = vel
				p.dist = toMe.Magnitude
				p.health = ent.Health
				p.maxHealth = ent.MaxHealth or 100
				p.armor = armorReduction(inv.armor)
				p.sword = swordDamage(inv.items)
				p.ranged = hasRanged(inv.items)
				p.pearl = hasItem(inv.items, 'telepearl')
				p.blocks = false
				for _, item in inv.items do
					local meta = bedwars.ItemMeta[item.itemType]
					if meta and meta.block and (item.amount or 0) > 4 then
						p.blocks = true
						break
					end
				end
				p.exposure = edgeExposure(pos)
				p.overVoid = not groundAt(pos, 30)
				p.rushing = toMe.Magnitude > 0 and vel:Dot(toMe.Unit) > 10
				p.archer = tick() - p.archerAt < 8

				-- Someone else is near them, so they're busy fighting (good time to third party)
				p.fighting = false
				for _, other in entitylib.List do
					if other ~= ent and other.Player and other.RootPart and other.Player ~= lplr and (other.RootPart.Position - pos).Magnitude < 12 and other.Player:GetAttribute('Team') ~= ent.Player:GetAttribute('Team') then
						p.fighting = true
						break
					end
				end

				local theirEff = p.health / (1 - p.armor)
				local win = (myDamage / theirEff) / math.max(p.sword / math.max(myEff, 1), 0.01)
				local bonus = 1
				local weak = {}
				if p.health / p.maxHealth < 0.5 then
					bonus += 0.6
					table.insert(weak, 'low hp')
				end
				if p.armor < 0.05 then
					table.insert(weak, 'no armor')
				end
				if p.sword < myDamage then
					table.insert(weak, 'weaker sword')
				end
				if p.exposure >= 2 or p.overVoid then
					bonus += 0.3 * p.exposure
					table.insert(weak, 'near void')
				end
				if p.fighting then
					bonus += 0.5
					table.insert(weak, 'busy fighting')
				end
				if tick() - p.hurtAt < 3 then
					bonus += 0.3
					table.insert(weak, 'just got hit')
				end
				if not p.pearl and not p.blocks then
					bonus += 0.2
					table.insert(weak, 'no clutch')
				end
				if not p.ranged then
					table.insert(weak, 'no bow')
				end

				p.win = win
				p.weak = weak
				p.score = win * bonus / (1 + p.dist / 40)
			end
		end

		for plr in profiles do
			if not seen[plr] then
				profiles[plr] = nil
			end
		end
	end

	local function pickTarget()
		local best, bestScore = nil, 0
		for _, p in profiles do
			local score = p.score or 0
			if p.ent == target then
				-- Stick with our target unless someone is clearly better
				score *= 1.3
			end
			if score > bestScore then
				best, bestScore = p.ent, score
			end
		end
		return best
	end

	local function nearestEnemyDist()
		local best = math.huge
		for _, p in profiles do
			if p.dist and p.dist < best then
				best = p.dist
			end
		end
		return best
	end

	-- Watch arrows and other projectiles that aren't ours
	local function watchProjectile(obj)
		task.defer(function()
			local shooter = obj.Parent and obj:GetAttribute('ProjectileShooter')
			if shooter and shooter ~= lplr.UserId then
				local pos = obj:IsA('Model') and obj:GetPivot().Position or obj.Position
				projectiles[obj] = {last = pos, time = tick(), vel = Vector3.zero}
				local plr = playersService:GetPlayerByUserId(shooter)
				if plr and profiles[plr] then
					profiles[plr].archerAt = tick()
				end
			end
		end)
	end

	-- Predict where each projectile passes us and step out of its line
	local function checkDodge(root)
		local myPos = root.Position
		local myVel = root.AssemblyLinearVelocity
		for obj, data in projectiles do
			if not obj.Parent then
				projectiles[obj] = nil
				continue
			end
			local pos = obj:IsA('Model') and obj:GetPivot().Position or obj.Position
			local dt = tick() - data.time
			if dt > 0 then
				data.vel = (pos - data.last) / dt
			end
			data.last = pos
			data.time = tick()

			local vel = data.vel
			local speed2 = vel:Dot(vel)
			if speed2 > 900 then
				local rel = myPos - pos
				local t = math.clamp(rel:Dot(vel - myVel) / speed2, 0, 1.2)
				local miss = (pos + vel * t) - (myPos + myVel * t)
				if t < 0.9 and miss.Magnitude < 5 and rel:Dot(vel) > 0 then
					local side = vel:Cross(Vector3.yAxis)
					side = side.Magnitude > 0 and side.Unit or Vector3.xAxis
					local flatMiss = Vector3.new(miss.X, 0, miss.Z)
					if flatMiss.Magnitude > 0.1 and side:Dot(flatMiss) > 0 then
						side = -side
					end
					if not lineSafe(myPos, myPos + side * 5) then
						side = -side
					end
					if lineSafe(myPos, myPos + side * 5) then
						dodgeDir = side
						dodgeUntil = tick() + 0.35
					end
				end
			end
		end
	end

	local function stepTo(humanoid, root, pos)
		humanoid:MoveTo(pos)
	end

	local function stopMoving()
		if entitylib.isAlive then
			entitylib.character.Humanoid:MoveTo(entitylib.character.RootPart.Position)
		end
	end

	local function jump(humanoid)
		if humanoid.FloorMaterial ~= Enum.Material.Air then
			humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
		end
	end

	-- Walk toward a spot. Bridges over gaps with our own blocks, towers up with jumps. Returns false if it can't get there.
	local function travelTo(humanoid, root, goal, stopDist)
		local flat = Vector3.new(goal.X - root.Position.X, 0, goal.Z - root.Position.Z)
		local dist = flat.Magnitude
		local up = goal.Y - root.Position.Y
		if dist <= (stopDist or 2) and up < 2.5 then
			stopMoving()
			return true
		end

		local dir = dist > 0.1 and flat.Unit or Vector3.zero
		local step = math.min(dist, 6)
		local nextPos = root.Position + dir * step
		local blocks = countBlocks()

		local walking = false
		if dist <= 0.1 or lineSafe(root.Position, nextPos) then
			walking = true
			stepTo(humanoid, root, nextPos)
		elseif Bridge.Enabled and blocks > 0 then
			if not bridgeStep(humanoid, root, dir) then
				return false
			end
		else
			stopMoving()
			return false
		end

		-- Stuck against a wall for a second while walking on ground: jump and tower up over it
		if not walking or not stuckPos or (root.Position - stuckPos).Magnitude > 1 then
			stuckPos, stuckSince = root.Position, tick()
		elseif tick() - stuckSince > 1 and humanoid.FloorMaterial ~= Enum.Material.Air then
			stuckSince = tick()
			if Bridge.Enabled and blocks > 0 then
				towerUntil = tick() + 0.7
			end
			jump(humanoid)
		end

		-- Goal is higher: jump, and tower up (block under us at the top of the jump) if we're right under it
		if up > 2.5 and humanoid.FloorMaterial ~= Enum.Material.Air then
			if dist < 4 and Bridge.Enabled and blocks > 0 then
				towerUntil = tick() + 0.7
			end
			jump(humanoid)
		end
		return true
	end

	local function getBestBow()
		local best, bestDamage = nil, -1
		for _, item in store.inventory.inventory.items do
			local meta = bedwars.ItemMeta[item.itemType]
			local src = meta and meta.projectileSource
			if src and src.ammoItemTypes and table.find(src.ammoItemTypes, 'arrow') then
				local projType = type(src.projectileType) == 'function' and src.projectileType('arrow') or src.projectileType
				local projMeta = projType and bedwars.ProjectileMeta[projType]
				local damage = projMeta and projMeta.combat and projMeta.combat.damage or 0
				if damage > bestDamage then
					best, bestDamage = {item = item, proj = projType, meta = projMeta}, damage
				end
			end
		end
		return best
	end

	-- Shoot one arrow at the target with our own trajectory solve, then go back to the sword
	local function shoot(ent)
		local bow = getBestBow()
		if not bow or not bow.meta or not getItem('arrow') or not projectileRemote then
			return
		end
		shooting = true
		task.spawn(function()
			pcall(function()
				local root = entitylib.character.RootPart
				local isCrossbow = bow.item.itemType:find('crossbow') ~= nil
				holdItem(bow.item)
				-- Hold it out and draw like a player would before letting go
				task.wait(isCrossbow and 0.2 or 0.7)
				if not entitylib.isAlive or not ent.RootPart or not ent.RootPart.Parent then
					return
				end
				local origin = root.Position + Vector3.new(0, 1.5, 0)
				local speed = bow.meta.launchVelocity or 100
				local gravity = bow.meta.gravitationalAcceleration or 196.2
				local aim = prediction.SolveTrajectory(origin, speed, gravity, ent.RootPart.Position, ent.RootPart.AssemblyLinearVelocity, workspace.Gravity, ent.HipHeight or 2, ent.Jumping and 42.6 or nil, rayParams)
				if aim then
					local velocity = CFrame.lookAt(origin, aim).LookVector * speed
					pcall(function()
						bedwars.ProjectileController:createLocalProjectile(bow.meta, bow.proj, bow.proj, origin, nil, velocity, {drawDurationSeconds = 1})
					end)
					projectileRemote:InvokeServer(bow.item.tool, bow.proj, bow.proj, origin, root.Position, velocity, httpService:GenerateGUID(true), {drawDurationSeconds = 1, shotId = httpService:GenerateGUID(false)}, workspace:GetServerTimeNow() - 0.045)
				end
				nextShot = tick() + (isCrossbow and 1.4 or 1.1)
			end)
			if entitylib.isAlive then
				holdSword()
			end
			shooting = false
		end)
	end

	local function throwPearl(root, spot)
		local pearl = getItem('telepearl')
		if not pearl or not projectileRemote or not spot then
			return false
		end
		local meta = bedwars.ProjectileMeta.telepearl
		local pos = root.Position
		local calc = prediction.SolveTrajectory(pos, meta.launchVelocity, meta.gravitationalAcceleration, spot, Vector3.zero, workspace.Gravity, 0, 0)
		if not calc then
			return false
		end
		holdItem(pearl)
		local dir = CFrame.lookAt(pos, calc).LookVector * meta.launchVelocity
		pcall(function()
			bedwars.ProjectileController:createLocalProjectile(meta, 'telepearl', 'telepearl', pos, nil, dir, {drawDurationSeconds = 1})
		end)
		task.spawn(function()
			projectileRemote:InvokeServer(pearl.tool, 'telepearl', 'telepearl', pos, pos, dir, httpService:GenerateGUID(true), {drawDurationSeconds = 1, shotId = httpService:GenerateGUID(false)}, workspace:GetServerTimeNow() - 0.045)
		end)
		task.delay(0.15, holdSword)
		return true
	end

	-- Falling with nothing under us: place blocks under us and walk back, pearl if that is not enough
	local function handleClutch(humanoid, root)
		local falling = humanoid.FloorMaterial == Enum.Material.Air and root.AssemblyLinearVelocity.Y < -10
		if not falling or groundAt(root.Position, 15) then
			if humanoid.FloorMaterial ~= Enum.Material.Air then
				pearlThrown = false
			end
			return false
		end

		state = 'Clutch'
		if countBlocks() > 0 then
			clutchPlace(root)
		end
		if lastSafe then
			stepTo(humanoid, root, lastSafe)
		end

		local dropped = lastSafe and (lastSafe.Y - root.Position.Y) or 0
		if not pearlThrown and (dropped > 8 or root.AssemblyLinearVelocity.Y < -60) then
			local spot = getNearGround(20) or lastSafe
			if throwPearl(root, spot) then
				pearlThrown = true
			end
		end
		return true
	end

	local function findChest(chests, root)
		local best, bestDist = nil, 70
		for _, chestPart in chests do
			if chestPart.Parent and (chestVisited[chestPart] or 0) < tick() then
				local dist = (chestPart.Position - root.Position).Magnitude
				if dist < bestDist and math.abs(chestPart.Position.Y - root.Position.Y) < 8 then
					if lineSafe(root.Position, chestPart.Position) then
						best, bestDist = chestPart, dist
					end
				end
			end
		end
		return best
	end

	-- Walk up to a chest, open it with its prompt, take everything
	local function lootChest(chestPart, humanoid, root)
		busy = true
		chestVisited[chestPart] = tick() + 45
		local started = tick()
		repeat
			if (chestPart.Position - root.Position).Magnitude <= 6 then
				break
			end
			if not travelTo(humanoid, root, chestPart.Position, 5) then
				break
			end
			task.wait(0.1)
		until not AutoWin.Enabled or not entitylib.isAlive or tick() - started > 10 or nearestEnemyDist() < 14
		stopMoving()

		if AutoWin.Enabled and entitylib.isAlive and (chestPart.Position - root.Position).Magnitude <= 7 then
			local prompt = chestPart:FindFirstChildWhichIsA('ProximityPrompt', true)
			if prompt then
				if fireproximityprompt then
					pcall(fireproximityprompt, prompt)
				else
					pcall(function()
						prompt:InputHoldBegin()
						task.wait()
						prompt:InputHoldEnd()
					end)
				end
			end
			task.wait(0.3)
			local folder = chestPart:FindFirstChild('ChestFolderValue')
			local chest = folder and folder.Value
			if chest then
				-- Take items one by one at a normal pace
				for _, item in chest:GetChildren() do
					if item:IsA('Accessory') and AutoWin.Enabled then
						pcall(function()
							bedwars.Client:GetNamespace('Inventory'):Get('ChestGetItem'):CallServer(chest, item)
						end)
						task.wait(0.15)
					end
				end
			end
			pcall(function()
				if bedwars.AppController:isAppOpen('ChestApp') then
					bedwars.AppController:closeApp('ChestApp')
				end
			end)
			pcall(function()
				bedwars.Client:GetNamespace('Inventory'):Get('SetObservedChest'):SendToServer(nil)
			end)
		end
		busy = false
	end

	local function findEnemyBed(root)
		local myTeam = lplr:GetAttribute('Team')
		local best, bestDist = nil, math.huge
		for _, bed in collectionService:GetTagged('bed') do
			if bed.Parent and not bed:GetAttribute('Team'..(myTeam or 0)..'NoBreak') then
				local part = bed:IsA('BasePart') and bed or bed:FindFirstChildWhichIsA('BasePart', true)
				if part then
					local dist = (part.Position - root.Position).Magnitude
					if dist < bestDist then
						best, bestDist = part, dist
					end
				end
			end
		end
		return best
	end

	-- Fight up close: chase, circle strafe, keep off the edge, jump reset when hit
	local function melee(humanoid, root, p)
		local tpos = p.pos + p.vel * 0.25
		local toT = Vector3.new(tpos.X - root.Position.X, 0, tpos.Z - root.Position.Z)
		local dist = toT.Magnitude

		if dist > 5 then
			local goal = tpos
			-- Zig-zag on the way in if they have a bow, so their shots miss
			if p.ranged and p.archer and dist > 12 then
				if tick() >= nextStrafe then
					strafeSide = -strafeSide
					nextStrafe = tick() + 0.4 + math.random() * 0.3
				end
				local zig = toT.Unit:Cross(Vector3.yAxis) * strafeSide * 4
				if lineSafe(root.Position, root.Position + toT.Unit * 4 + zig) then
					goal = root.Position + toT.Unit * 6 + zig
				end
			end
			if not travelTo(humanoid, root, goal, 3) and UseBow.Enabled and not shooting and tick() >= nextShot then
				shoot(p.ent)
			end
			return
		end

		if tick() >= nextStrafe then
			strafeSide = -strafeSide
			nextStrafe = tick() + 0.5 + math.random() * 0.4
		end
		local forward = dist > 0.1 and toT.Unit or Vector3.zero
		local side = forward:Cross(Vector3.yAxis) * strafeSide
		local spot = root.Position + forward * math.max(dist - 2.5, 0) + side * 2.5

		-- Don't strafe off our own edge; if we're closer to the void than them, circle the other way
		if not lineSafe(root.Position, spot) then
			strafeSide = -strafeSide
			spot = root.Position + forward * math.max(dist - 2.5, 0) - side * 2.5
			if not lineSafe(root.Position, spot) then
				spot = root.Position + forward * math.max(dist - 3, 0)
				if not lineSafe(root.Position, spot) then
					spot = lastSafe or root.Position
				end
			end
		end
		stepTo(humanoid, root, spot)
	end

	-- Low and losing: run away from them, shoot if we can
	local function retreat(humanoid, root, p)
		local away = Vector3.new(root.Position.X - p.pos.X, 0, root.Position.Z - p.pos.Z)
		away = away.Magnitude > 0.1 and away.Unit or Vector3.xAxis
		local bestDir
		for i = 0, 7 do
			local angle = (i % 2 == 0 and 1 or -1) * math.ceil(i / 2) * math.rad(30)
			local dir = CFrame.Angles(0, angle, 0):VectorToWorldSpace(away)
			if lineSafe(root.Position, root.Position + dir * 8) then
				bestDir = dir
				break
			end
		end
		if bestDir then
			stepTo(humanoid, root, root.Position + bestDir * 6)
		elseif lastSafe then
			stepTo(humanoid, root, lastSafe)
		end
		if UseBow.Enabled and not shooting and tick() >= nextShot and p.dist > 12 then
			shoot(p.ent)
		end
	end

	local function updateInfo()
		if not infoLabel then
			return
		end
		infoGui.Enabled = ShowInfo.Enabled and AutoWin.Enabled
		local text = 'AutoWin: '..state
		local p = target and target.Player and profiles[target.Player]
		if p then
			text = text..'\nTarget: '..target.Player.Name..' ('..math.floor(p.health)..' hp, '..math.floor(p.dist)..' studs)'
			text = text..'\nWin chance: '..string.format('%.1fx', p.win or 0)
			if #p.weak > 0 then
				text = text..'\nWeak: '..table.concat(p.weak, ', ')
			end
		end
		infoLabel.Text = text
	end

	local function makeInfo()
		infoGui = Instance.new('ScreenGui')
		infoGui.Name = 'AutoWinInfo'
		infoGui.ResetOnSpawn = false
		infoLabel = Instance.new('TextLabel')
		infoLabel.Size = UDim2.fromOffset(320, 80)
		infoLabel.Position = UDim2.new(0, 10, 0.5, 0)
		infoLabel.BackgroundTransparency = 0.5
		infoLabel.BackgroundColor3 = Color3.new(0, 0, 0)
		infoLabel.TextColor3 = Color3.new(1, 1, 1)
		infoLabel.TextXAlignment = Enum.TextXAlignment.Left
		infoLabel.TextYAlignment = Enum.TextYAlignment.Top
		infoLabel.Font = Enum.Font.GothamMedium
		infoLabel.TextSize = 13
		infoLabel.Text = ''
		infoLabel.Parent = infoGui
		local ok = pcall(function()
			infoGui.Parent = gethui and gethui() or coreGui
		end)
		if not ok then
			infoGui.Parent = lplr:WaitForChild('PlayerGui')
		end
	end

	local function think(chests)
		local char = entitylib.character
		local humanoid = char.Humanoid
		local root = char.RootPart
		local grounded = humanoid.FloorMaterial ~= Enum.Material.Air
		refreshFilter()
		wantHold = nil

		-- Keep sprinting (the game turns it off on spawn and when the match starts)
		if not bedwars.SprintController.sprinting then
			pcall(function()
				bedwars.SprintController:startSprinting()
			end)
		end

		-- Map middle = average of where every player is during the first seconds (islands sit in a ring around it)
		if not centerLocked then
			local sum, count = Vector3.zero, 0
			for _, ent in entitylib.List do
				if ent.RootPart then
					sum += ent.RootPart.Position
					count += 1
				end
			end
			sum += root.Position
			count += 1
			if count >= 3 then
				centerPos = sum / count
				if tick() - matchStart > 3 then
					centerLocked = true
				end
			end
		end

		-- Tower: at the top of a jump, drop a block under our feet
		if tick() < towerUntil and not grounded and root.AssemblyLinearVelocity.Y < 8 then
			local under = feetCell(root)
			if not solidAt(under) then
				placeCell(under)
			end
		end

		if grounded and groundAt(root.Position) then
			lastSafe = root.Position
		end

		-- Jump reset: jump right as we take a hit to take less knockback
		if humanoid.Health < lastHealth - 1 and grounded and edgeExposure(root.Position) < 3 then
			jump(humanoid)
		end
		lastHealth = humanoid.Health

		if tick() >= nextScan then
			nextScan = tick() + 0.25
			scanPlayers(root)
			local newTarget = pickTarget()
			if newTarget ~= target then
				-- Old target died: go grab their drops
				if target and target.Player and not profiles[target.Player] and lastTargetPos then
					lootUntil = tick() + 4
				end
				target = newTarget
			end
		end
		local p = target and target.Player and profiles[target.Player]
		if p then
			lastTargetPos = p.pos
		end

		-- Sword out whenever someone is close and we're not placing blocks or shooting
		if p and p.dist < 25 and not shooting then
			task.defer(function()
				if wantHold ~= 'block' and not shooting and entitylib.isAlive then
					holdSword()
				end
			end)
		end

		-- 1. Clutch
		if Clutch.Enabled and handleClutch(humanoid, root) then
			return
		end

		-- 2. Dodge
		if DodgeArrows.Enabled then
			checkDodge(root)
			if tick() < dodgeUntil then
				state = 'Dodge'
				stepTo(humanoid, root, root.Position + dodgeDir * 5)
				return
			end
		end

		if busy then
			return
		end

		local myHP = humanoid.Health / math.max(humanoid.MaxHealth, 1)
		local engageRange = Aggro.Value

		-- 3. Retreat
		if p and p.dist < 20 and myHP * 100 < RetreatHP.Value and (p.win or 0) < 1.2 and p.health > 25 then
			state = 'Retreat'
			retreat(humanoid, root, p)
			return
		end

		-- 4. Ranged: knock them off bridges or hit them when we can't reach
		if p and UseBow.Enabled and not shooting and tick() >= nextShot and p.dist > 16 and p.dist < 90 then
			local los = workspace:Raycast(root.Position + Vector3.new(0, 1.5, 0), p.pos - root.Position, rayParams) == nil
			if los and (p.overVoid or p.exposure >= 2 or p.dist > engageRange or not lineSafe(root.Position, p.pos)) then
				state = 'Ranged'
				shoot(p.ent)
			end
		end

		-- 5. Grab drops after a kill
		if tick() < lootUntil and lastTargetPos and (not p or p.dist > 15) then
			state = 'Drops'
			if not travelTo(humanoid, root, lastTargetPos, 1.5) then
				lootUntil = 0
			end
			return
		end

		-- 6. Melee / chase
		if p and p.dist < engageRange then
			state = 'Fight'
			melee(humanoid, root, p)
			return
		end

		-- 7. Loot chests (Skywars), skip it if someone is close
		if Loot.Enabled and isSkywars() and nearestEnemyDist() > 22 then
			local chestPart = findChest(chests, root)
			if chestPart then
				state = 'Loot'
				task.spawn(lootChest, chestPart, humanoid, root)
				return
			end
		end

		-- 8. Bedwars: break beds once we've had time to buy
		if not isSkywars() and tick() - matchStart > 25 then
			local bed = findEnemyBed(root)
			if bed and (not p or p.dist > 30) then
				state = 'Bed'
				travelTo(humanoid, root, bed.Position, 3)
				return
			end
		end

		-- 9. Skywars: bridge to the middle once our island is looted
		if isSkywars() and not middleDone then
			if centerPos then
				local flat = Vector3.new(centerPos.X - root.Position.X, 0, centerPos.Z - root.Position.Z).Magnitude
				if flat < 12 then
					middleDone = true
				elseif lineSafe(root.Position, centerPos) or countBlocks() >= math.min(flat / 3 + 2, 12) then
					state = 'To middle'
					if travelTo(humanoid, root, Vector3.new(centerPos.X, root.Position.Y, centerPos.Z), 8) then
						return
					end
				elseif not p then
					state = 'Waiting for blocks'
					stopMoving()
					return
				end
			end
		end

		-- 10. Hunt: go toward the best target even if far
		if p then
			state = 'Hunt'
			if not travelTo(humanoid, root, p.pos, 4) and UseBow.Enabled and not shooting and tick() >= nextShot then
				shoot(p.ent)
			end
			return
		end

		state = 'Idle'
		stopMoving()
	end

	AutoWin = vape.Categories.Utility:CreateModule({
		Name = 'AutoWin',
		Function = function(callback)
			if callback then
				local chests = collection('chest', AutoWin)
				table.clear(chestVisited)
				table.clear(profiles)
				table.clear(projectiles)
				target, lastSafe, busy, shooting = nil, nil, false, false
				centerPos, middleDone, centerLocked = nil, false, false
				matchStart = store.matchState == 1 and tick() - 30 or tick()
				nextActive = 0
				if not infoGui then
					makeInfo()
				end

				startModules()

				pcall(function()
					for _, conn in getconnections(lplr.Idled) do
						conn:Disable()
					end
				end)
				AutoWin:Clean(lplr.Idled:Connect(function()
					pcall(function()
						local virtualUser = game:GetService('VirtualUser')
						virtualUser:CaptureController()
						virtualUser:ClickButton2(Vector2.zero)
					end)
				end))

				AutoWin:Clean(workspace.DescendantAdded:Connect(function(obj)
					if obj:IsA('Model') or obj:IsA('BasePart') then
						watchProjectile(obj)
					end
				end))

				AutoWin:Clean(lplr.CharacterAdded:Connect(function()
					target, lastSafe, busy, shooting = nil, nil, false, false
					pearlThrown = false
					lastHealth = 100
				end))

				AutoWin:Clean(vapeEvents.MatchEndEvent.Event:Connect(function()
					stopMoving()
					if PlayAgain.Enabled then
						task.delay(3, joinQueue)
					end
				end))

				AutoWin:Clean(vapeEvents.EntityDeathEvent.Event:Connect(function(deathTable)
					if PlayAgain.Enabled and deathTable.finalKill and deathTable.entityInstance == lplr.Character and store.matchState ~= 2 then
						task.delay(2, joinQueue)
					end
				end))

				if PlayAgain.Enabled and store.matchState == 2 then
					task.delay(1, joinQueue)
				end

				local wasRunning = store.matchState == 1
				repeat
					if store.matchState == 1 and not wasRunning then
						matchStart = tick()
						table.clear(chestVisited)
						centerPos, middleDone, centerLocked = nil, false, false
					end
					wasRunning = store.matchState == 1

					if entitylib.isAlive and tick() >= nextActive then
						nextActive = tick() + 15
						markActive()
					end

					if entitylib.isAlive and store.matchState == 1 then
						local ok, err = pcall(think, chests)
						if not ok then
							warn('[AutoWin] '..tostring(err))
						end
					end
					updateInfo()
					task.wait(0.05)
				until not AutoWin.Enabled

				stopMoving()
				releaseModules()
				updateInfo()
			else
				stopMoving()
				releaseModules()
				if infoGui then
					infoGui.Enabled = false
				end
			end
		end,
		Tooltip = 'Plays the match for you: scans every player for weak spots, loots, fights, shoots, dodges arrows, bridges, clutches and plays again.'
	})
	UseModules = AutoWin:CreateToggle({
		Name = 'Use other modules',
		Default = true,
		Tooltip = 'Turns on KillauraV2, SilentAim, Sprint, ArmorSwitch, AutoConsume, NoSlowdown (and AutoBuy + Breaker in Bedwars) while it runs.'
	})
	Aggro = AutoWin:CreateSlider({
		Name = 'Fight range',
		Min = 10,
		Max = 60,
		Default = 30,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	RetreatHP = AutoWin:CreateSlider({
		Name = 'Retreat at HP',
		Min = 0,
		Max = 80,
		Default = 30,
		Suffix = '%'
	})
	DodgeArrows = AutoWin:CreateToggle({
		Name = 'Dodge arrows',
		Default = true
	})
	UseBow = AutoWin:CreateToggle({
		Name = 'Use bow',
		Default = true
	})
	Bridge = AutoWin:CreateToggle({
		Name = 'Bridge',
		Default = true,
		Tooltip = 'Places its own blocks to cross gaps and tower up.'
	})
	Clutch = AutoWin:CreateToggle({
		Name = 'Clutch',
		Default = true,
		Tooltip = 'Saves you from the void with blocks, then a telepearl.'
	})
	Loot = AutoWin:CreateToggle({
		Name = 'Loot chests (Skywars)',
		Default = true
	})
	PlayAgain = AutoWin:CreateToggle({
		Name = 'Play again',
		Default = true
	})
	ShowInfo = AutoWin:CreateToggle({
		Name = 'Show info',
		Default = true,
		Tooltip = 'Shows what the bot is doing and its target\'s weak spots.'
	})
end)

run(function()
	-- TPAura: hits a target from any distance by telling the server we are standing right next to it
	local TPAura
	local Targets
	local Range
	local HitDelay
	local Distance
	local Swap
	local Teleport
	local TpTime
	local GoBack
	local AttackRemote = {FireServer = function() end}
	task.spawn(function()
		AttackRemote = bedwars.Client:Get(remotes.AttackEntity).instance
	end)
	-- The server only takes 300 sword events a minute (going over flags you), so count ours
	local sentTimes = {}
	local function sentLastMinute()
		local clock = os.clock()
		while sentTimes[1] and clock - sentTimes[1] > 61 do
			table.remove(sentTimes, 1)
		end
		return #sentTimes
	end

	TPAura = vape.Categories.Blatant:CreateModule({
		Name = 'TPAura',
		Function = function(callback)
			if not callback then
				return
			end
			local nextHit = 0
			repeat
				local sword = store.tools.sword
				local root = entitylib.isAlive and entitylib.character.RootPart
				if sword and sword.tool and root and os.clock() >= nextHit and sentLastMinute() < 280 then
					local plrs = entitylib.AllPosition({
						Range = Range.Value,
						Wallcheck = Targets.Walls.Enabled or nil,
						Part = 'RootPart',
						Players = Targets.Players.Enabled,
						NPCs = Targets.NPCs.Enabled,
						Limit = 25
					})
					-- Closest target first
					local best, bestDist
					for _, v in plrs do
						if v.RootPart and v.Character and (v.Health or 1) > 0 then
							local dist = (v.RootPart.Position - root.Position).Magnitude
							if not bestDist or dist < bestDist then
								best = v
								bestDist = dist
							end
						end
					end
					if best then
						local targetPos = best.RootPart.Position
						-- Claim we stand a little in front of the target, on the side we are on
						local flat = Vector3.new(root.Position.X - targetPos.X, 0, root.Position.Z - targetPos.Z)
						local away = flat.Magnitude > 0.1 and flat.Unit or Vector3.new(0, 0, 1)
						local claimSelf = targetPos + away * Distance.Value
						-- At 0 claimed distance (our position = theirs) there is no direction between the
						-- two, and .Unit of that is NaN, so look the way we would be facing them instead
						local dir = Distance.Value > 0 and (targetPos - claimSelf).Unit or -away
						if Swap.Enabled then
							local hand = lplr.Character and lplr.Character:FindFirstChild('HandInvItem')
							if hand and hand.Value ~= sword.tool then
								switchItem(sword.tool, 0)
							end
						end
						local meta = bedwars.ItemMeta[sword.tool.Name]
						local speed = meta and meta.sword and tonumber(meta.sword.attackSpeed) or 0.3
						-- The server checks the claimed spot against where it really sees your character,
						-- so for far targets really move there, wait for the server to see it, hit, then come back
						local backTo
						if Teleport.Enabled and bestDist > 14 then
							backTo = root.CFrame
							root.CFrame = CFrame.lookAlong(claimSelf, -away)
							root.AssemblyLinearVelocity = Vector3.zero
							task.wait(TpTime.Value / 1000)
							if not (entitylib.isAlive and best.RootPart and best.RootPart.Parent) then
								if GoBack.Enabled then
									root.CFrame = backTo
								end
								nextHit = os.clock() + 0.1
								task.wait()
								continue
							end
							-- Use the spot we really stand on now, and where the target is now
							targetPos = best.RootPart.Position
							claimSelf = root.Position
							local toTarget = targetPos - claimSelf
							dir = toTarget.Magnitude > 0.01 and toTarget.Unit or -away
						end
						local ok = pcall(function()
							bedwars.SwordController.lastAttack = workspace:GetServerTimeNow()
							table.insert(sentTimes, os.clock())
							AttackRemote:FireServer({
								weapon = sword.tool,
								chargedAttack = {chargeRatio = 0},
								entityInstance = best.Character,
								validate = {
									raycast = {
										cameraPosition = {value = claimSelf},
										cursorDirection = {value = dir}
									},
									targetPosition = {value = targetPos},
									selfPosition = {value = claimSelf}
								}
							})
						end)
						if backTo and GoBack.Enabled then
							-- Stay a moment so the hit is checked while we are still there, then go back
							task.wait(0.05)
							if entitylib.isAlive then
								entitylib.character.RootPart.CFrame = backTo
								entitylib.character.RootPart.AssemblyLinearVelocity = Vector3.zero
							end
						end
						-- One hit per sword cooldown (plus the delay you set), so the server takes every one
						nextHit = os.clock() + math.max(speed, HitDelay.Value / 1000)
						if not ok then
							nextHit = os.clock() + 0.1
						end
					end
				end
				task.wait()
			until not TPAura.Enabled
		end,
		Tooltip = 'Hits the closest target from any range by sending the server\nthat you are standing right next to it.'
	})
	Targets = TPAura:CreateTargets({
		Players = true,
		NPCs = true
	})
	Range = TPAura:CreateSlider({
		Name = 'Range',
		Min = 10,
		Max = 1000,
		Default = 500,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	HitDelay = TPAura:CreateSlider({
		Name = 'Delay between hits',
		Min = 290,
		Max = 600,
		Default = 300,
		Suffix = 'ms',
		Tooltip = '300 is the fastest the server always takes.'
	})
	Distance = TPAura:CreateSlider({
		Name = 'Claimed distance',
		Min = 0,
		Max = 10,
		Default = 2,
		Decimal = 10,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far from the target we tell the server we are standing.\n0 = exactly their position.'
	})
	Swap = TPAura:CreateToggle({
		Name = 'Hold sword',
		Default = true,
		Tooltip = 'Swaps to your sword on the server before hitting.'
	})
	Teleport = TPAura:CreateToggle({
		Name = 'Teleport to target',
		Tooltip = 'Off: you never move, but the server rejects hits from far away.\nOn: moves you next to far targets for each hit so the hits land.'
	})
	TpTime = TPAura:CreateSlider({
		Name = 'Teleport wait',
		Min = 30,
		Max = 400,
		Default = 150,
		Suffix = 'ms',
		Tooltip = 'How long to wait at the target before hitting, so the server sees you there.\nRaise it if you have high ping.'
	})
	GoBack = TPAura:CreateToggle({
		Name = 'Go back',
		Default = true,
		Tooltip = 'Teleports you back where you were after each hit.'
	})
end)

run(function()
	-- Silent: hides every pop-up notification while on, including the enabled/disabled ones
	-- that show when you press a cheat's keybind. Turn it on before clipping so toggling
	-- cheats mid-clip never shows anything on screen.
	local Silent
	local original

	Silent = vape.Categories.Utility:CreateModule({
		Name = 'Silent',
		Function = function(callback)
			if callback then
				if not original then
					original = vape.CreateNotification
					vape.CreateNotification = function()
					end
				end
			else
				if original then
					vape.CreateNotification = original
					original = nil
				end
			end
		end,
		Tooltip = 'Hides all pop-up notifications, including the ones shown when you toggle a cheat.'
	})
end)

run(function()
	-- CleanVisuals: one toggle that turns off every visual cheat (nametags, ESP, chams, tracers,
	-- and so on) while on, and turns the same ones back on when off. Notifications are muted the
	-- whole time, so flipping it and toggling cheats mid-clip shows nothing on screen.
	local CleanVisuals
	local hidden = {}
	local origNotif

	CleanVisuals = vape.Categories.Utility:CreateModule({
		Name = 'CleanVisuals',
		Function = function(callback)
			if callback then
				if not origNotif then
					origNotif = vape.CreateNotification
					vape.CreateNotification = function()
					end
				end
				table.clear(hidden)
				-- Also hide on-screen HUDs that live outside the Render tab (StaffHUD, etc.)
				local extraNames = {StaffHUD = true}
				for _, module in vape.Modules do
					if module ~= CleanVisuals and module.Enabled and (module.Category == 'Render' or extraNames[module.Name]) then
						table.insert(hidden, module)
						module:Toggle()
					end
				end
			else
				for _, module in hidden do
					if module and not module.Enabled then
						module:Toggle()
					end
				end
				table.clear(hidden)
				if origNotif then
					vape.CreateNotification = origNotif
					origNotif = nil
				end
			end
		end,
		Tooltip = 'Turns off every visual cheat while on and back on when off, with no notifications.'
	})
end)

run(function()
	-- AntiSuffocate: if a block ends up where your head is (someone boxes you in, or you
	-- clutch into terrain), lifts you onto the nearest open spot so you don't take
	-- suffocation damage or get stuck inside the block.
	local AntiSuffocate
	local Cooldown

	local function cellBlocked(worldPos)
		return getPlacedBlock(worldPos) ~= nil
	end

	AntiSuffocate = vape.Categories.Utility:CreateModule({
		Name = 'AntiSuffocate',
		Function = function(callback)
			if callback then
				local nextCheck = 0
				AntiSuffocate:Clean(runService.Heartbeat:Connect(function()
					if os.clock() < nextCheck then
						return
					end
					if not entitylib.isAlive then
						return
					end
					local root = entitylib.character.RootPart
					if not root then
						return
					end
					local pos = root.Position
					-- A block sitting where your head or your middle is means you are stuck inside it
					if cellBlocked(pos + Vector3.new(0, 1.5, 0)) or cellBlocked(pos) then
						-- Step up until both the spot and the space above it are clear, then move there
						for step = 1, 12 do
							local target = pos + Vector3.new(0, 3 * step, 0)
							if not cellBlocked(target) and not cellBlocked(target + Vector3.new(0, 1.5, 0)) then
								root.CFrame = CFrame.new(target) * root.CFrame.Rotation
								root.AssemblyLinearVelocity = Vector3.zero
								break
							end
						end
						nextCheck = os.clock() + (Cooldown.Value / 1000)
					end
				end))
			end
		end,
		Tooltip = 'If a block traps your head, lifts you onto the nearest open spot so you do not suffocate.'
	})
	Cooldown = AntiSuffocate:CreateSlider({
		Name = 'Cooldown',
		Min = 0,
		Max = 1000,
		Default = 200,
		Suffix = 'ms',
		Tooltip = 'Wait time after moving you out, so it does not spam teleports.'
	})
end)

run(function()
	-- GhostKA: does only ghost hits (spams the attack faster than the hit cooldown, so the
	-- hits never register as damage). Made for farming frosty hammer crystals, where each
	-- swing counts. Hold the frosty hammer and turn it on near a target.
	local GhostKA
	local Targets
	local Range
	local HitsPerSecond
	local AttackRemote = {FireServer = function() end}
	task.spawn(function()
		AttackRemote = bedwars.Client:Get(remotes.AttackEntity).instance
	end)

	GhostKA = vape.Categories.Blatant:CreateModule({
		Name = 'GhostKA',
		Function = function(callback)
			if not callback then
				return
			end
			local nextHit = 0
			repeat
				local sword = store.tools.sword
				local root = entitylib.isAlive and entitylib.character.RootPart
				if sword and sword.tool and root and os.clock() >= nextHit then
					local plrs = entitylib.AllPosition({
						Range = Range.Value,
						Part = 'RootPart',
						Players = Targets.Players.Enabled,
						NPCs = Targets.NPCs.Enabled,
						Limit = 25
					})
					local best, bestDist
					for _, v in plrs do
						if v.RootPart and v.Character and (v.Health or 1) > 0 then
							local dist = (v.RootPart.Position - root.Position).Magnitude
							if not bestDist or dist < bestDist then
								best = v
								bestDist = dist
							end
						end
					end
					if best then
						local targetPos = best.RootPart.Position
						-- Claim we are standing far from the target so the server rejects the hit for
						-- range (no damage) but still logs it as an attack: that is a ghost hit
						local flat = Vector3.new(root.Position.X - targetPos.X, 0, root.Position.Z - targetPos.Z)
						local away = flat.Magnitude > 0.1 and flat.Unit or Vector3.new(0, 0, 1)
						local claimSelf = targetPos + away * 30
						local dir = (targetPos - claimSelf).Unit
						pcall(function()
							AttackRemote:FireServer({
								weapon = sword.tool,
								chargedAttack = {chargeRatio = 0},
								entityInstance = best.Character,
								validate = {
									raycast = {
										cameraPosition = {value = claimSelf},
										cursorDirection = {value = dir}
									},
									targetPosition = {value = targetPos},
									selfPosition = {value = claimSelf}
								}
							})
						end)
						-- No cooldown respect on purpose: that is what makes them ghost hits
						nextHit = os.clock() + (1 / math.max(HitsPerSecond.Value, 1))
					end
				end
				task.wait()
			until not GhostKA.Enabled
		end,
		Tooltip = 'Only ghost hits (spams the attack past the cooldown, no damage).\nFor farming frosty hammer crystals.'
	})
	Targets = GhostKA:CreateTargets({
		Players = true,
		NPCs = true
	})
	Range = GhostKA:CreateSlider({
		Name = 'Range',
		Min = 5,
		Max = 25,
		Default = 14,
		Decimal = 10,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	HitsPerSecond = GhostKA:CreateSlider({
		Name = 'Hits per second',
		Min = 1,
		Max = 60,
		Default = 20,
		Tooltip = 'The server only takes about 300 attacks a minute (5 a second) before it flags you.\nHigher farms faster but risks a kick.'
	})
end)
