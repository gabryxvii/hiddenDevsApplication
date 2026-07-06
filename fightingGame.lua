-- Discord: gabryxvii_ | Roblox: Gabry103
--[[ 
	-- IMPORTANT LINKS --
	Game link: https://www.roblox.com/games/86962201967541/Battlegrounds-test 
	(Note: It may break if some skill animations are not fully uploaded or valid yet. Rejoining resolves most asset-loading issues.)
	Clip of functionality: https://drive.google.com/file/d/1FlmhmmrU2i6HdqwLp8a3gAD-BPCp3cbu/view?usp=drive_link
	
	====================================================================================================
	ARCHITECTURE & LOGIC OVERVIEW:
	
	1. SCALABILITY: This system is built around a centralized configuration dictionary (combatStylesConfig). 
	   Adding new fighting styles only requires adding a new table entry and placing the corresponding assets 
	   in ReplicatedStorage. The script automatically parses and handles the rest.
	   
	2. OOP PARADIGM: The script uses Object-Oriented Programming (OOP). Each player is instantiated as a 
	   CombatManager object. This encapsulates their individual state (cooldowns, current combo, status, etc.) 
	   preventing cross-contamination between players and making state management highly organized.
	   
	3. CLIENT-SERVER MODEL: The server handles the source of truth for logic (hitboxes, state checking, damage) 
	   and receives input triggers via RemoteEvents. It immediately validates the player's state (Status, cooldowns) 
	   to prevent exploiters from spoofing attacks or bypassing cooldowns.
	   
	4. MEMORY MANAGEMENT: Dedicated :Destroy() method ensures that when a player leaves or resets, all 
	   RBXScriptConnections, cloned sounds, and loaded AnimationTracks are properly garbage-collected to prevent memory leaks.
	====================================================================================================
]]

--============= [ SERVICES ] =============--
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

--============= [ ASSETS & FOLDERS ] =============--
local Anims = ReplicatedStorage.Anims
local Sounds = ReplicatedStorage.Sounds
local VFX = ReplicatedStorage.VFX
local Events = ReplicatedStorage.Events

--[[
	Dictionary containing all statistics and placeholders for assets.
	Acts as the single source of truth for balancing and combat data.
]]
local combatStylesConfig = {
	Boxing = {
		Stats = {
			m1 = {dmg = 7, cd = 0.5, comboCD = 3, guardBreak = false, HitboxSize = Vector3.new(4,4,4), KnockBack = 75, CombatSpeed = 3, WalkSpeed = 6},
			m2 = {dmg = 12, cd = 3, guardBreak = true, HitboxSize = Vector3.new(4,4,4), KnockBack = 75, CombatSpeed = 3, WalkSpeed = 6},
			Skill1 = {dmg = 5, cd = 5, guardBreak = false, HitboxSize = Vector3.new(4,4,4), KnockBack = 0, CombatSpeed = 4, WalkSpeed = 6},
			Skill2 = {dmg = 10, cd = 15, guardBreak = false, HitboxSize = Vector3.new(4,4,4), KnockBack = 0, CombatSpeed = 4, WalkSpeed = 6},
			Skill3 = {dmg = 12, cd = 25, guardBreak = true, HitboxSize = Vector3.new(4,4,4), KnockBack = 0, CombatSpeed = 4, WalkSpeed = 6},
			block = {WalkSpeed = 6},
			stun = {stunTime = 0.65, enemyWalkSpeed = 6}
		},
		Animations = {}, Sounds = {}, VFX = {},
	} ::typeCombatStyles,
	Karate = {
		Stats = {
			m1 = {dmg = 10, cd = 0.85, comboCD = 3, guardBreak = false, HitboxSize = Vector3.new(4,4,4.75), KnockBack = 75, CombatSpeed = 1, WalkSpeed = 6},
			m2 = {dmg = 12, cd = 3, guardBreak = true, HitboxSize = Vector3.new(4,4,4.75), KnockBack = 75, CombatSpeed = 1.25, WalkSpeed = 6},
			Skill1 = {dmg = 5, cd = 5, guardBreak = false, HitboxSize = Vector3.new(4,4,4.75), KnockBack = 0, CombatSpeed = 1.25, WalkSpeed = 6},
			Skill2 = {dmg = 10, cd = 15, guardBreak = false, HitboxSize = Vector3.new(4,4,4.75), KnockBack = 0, CombatSpeed = 1.25, WalkSpeed = 6},
			Skill3 = {dmg = 12, cd = 25, guardBreak = true, HitboxSize = Vector3.new(4,4,4.75), KnockBack = 0, CombatSpeed = 1.25, WalkSpeed = 6},
			block = {WalkSpeed = 6},
			stun = {stunTime = 0.85, enemyWalkSpeed = 6}
		},
		Animations = {}, Sounds = {}, VFX = {},
	} ::typeCombatStyles,
}

type CombatStatus = "Idle" | "Attacking" | "Blocking" | "Dashing" | "Stunned"

type typeCombatStyles = {
	Stats: { [string]: any },
	Animations: { [string]: string },
	VFX: { [string]: any },
	Sounds: { [string]: Sound? },
}

--============= [ CLASS SETUP ] =============--
local CombatManager = {}
CombatManager.__index = CombatManager

--============= [ STATE VARIABLES ] =============--
local allPlayers = {}
local cdChangeStyle = 15
local debounceChangeStyle = {}

--============= [ REMOTE EVENTS ] =============--
local m1Event = Events.m1
local m2Event = Events.m2
local blockEvent = Events.block
local skillEvents = {
	Skill1 = Events.Skill1,
	Skill2 = Events.Skill2,
	Skill3 = Events.Skill3,
}
local playStance = Events.playStance


--[[
	@description Constructor method for the CombatManager class.
	@logic Initializes the player's object, setting up fundamental variables,
		   state tracking, and listening to CharacterAdded to refresh data on respawn.
	@param plr (Player) The player joining the game.
	@param styleName (string) The initial combat style assigned to the player.
	@return self (table) The created CombatManager object.
]]
function CombatManager.new(plr, styleName)
	local styleData = combatStylesConfig[styleName]
	if not styleData then return nil end

	local self = setmetatable({}, CombatManager)

	self.Plr = plr
	self.Char = plr.Character or plr.CharacterAdded:Wait()
	self.Hum = self.Char:WaitForChild("Humanoid")
	self.Root = self.Char:WaitForChild("HumanoidRootPart")

	self.AnimsTable = {}
	self.SoundsTable = {}
	self.Style = styleName

	self.Status = "Idle" :: CombatStatus
	self.Cooldowns = {}
	self.inCombat = false
	self.ComboIndex = 0
	self.LastM1Time = 0
	self.StunTick = 0
	self.LastWalkSpeed = 16

	self.charConnection = plr.CharacterAdded:Connect(function(char)
		self:load_Animations_and_Sounds()
	end)

	if plr.Character then
		task.defer(function()
			self:load_Animations_and_Sounds()
		end)
	end

	allPlayers[plr] = self
	return self
end

--============= [ ASSET LOADING METHODS ] =============--
--[[
	@description Caches animations and clones sounds directly into the player's character.
	@logic Called upon spawning/respawning. It explicitly clears previous tracks and sounds 
		   to prevent memory leaks. Sounds are parented to the HumanoidRootPart to ensure
		   3D spatial audio (so attacks aren't heard map-wide). It then requests the client 
		   to play the stance animation to circumvent server-sided Animator replication quirks.
]]
function CombatManager:load_Animations_and_Sounds()

	self:StopAllAttacks()
	for _, track in pairs(self.AnimsTable) do track:Destroy() end
	for _, sound in pairs(self.SoundsTable) do sound:Destroy() end
	table.clear(self.AnimsTable)
	table.clear(self.SoundsTable)

	local char = self.Plr.Character
	if not char then return end

	self.Char = char
	self.Hum = char:WaitForChild("Humanoid")
	self.Root = char:WaitForChild("HumanoidRootPart")
	self.Status = "Idle"

	local styleData = combatStylesConfig[self.Style]

	local animator = self.Hum:FindFirstChildOfClass("Animator")

	for name, anim in pairs(styleData.Animations) do
		self.AnimsTable[name] = animator:LoadAnimation(anim)
	end

	for name, soundTemplate in pairs(styleData.Sounds) do
		local newSound = soundTemplate:Clone()
		newSound.Parent = self.Root
		self.SoundsTable[name] = newSound
	end

	-- roblox is acting weird on playing the stance's style (Idle animation). So i'm going to fire an event to the client so the stance animation can be played
	playStance:FireClient(self.Plr,styleData.Animations["stance"].AnimationId)

end

--============= [ ANIMATION / SOUND METHODS ] =============--

--[[
	@description Plays an animation and ties hitbox execution to animation Keyframes.
	@logic If a keyFrame string is provided, we use :GetMarkerReachedSignal() to perform 
		   the hitbox exactly when the animation visually strikes. This ensures accurate synchronization 
		   between visuals and logic. Also handles state resetting when the animation ends.
]]
function CombatManager:PlayAnim(name, atkType, keyFrame)
	local track = self.AnimsTable[name]
	if not track then return end

	local styleData = combatStylesConfig[self.Style]
	local speed = atkType and styleData.Stats[atkType].CombatSpeed or 1

	if keyFrame then
		track:GetMarkerReachedSignal(keyFrame):Once(function()
			if self.Status == "Attacking" and atkType then
				local statistic = styleData.Stats[atkType]
				self:PerformHitbox(statistic.dmg, atkType, statistic.guardBreak)
			end
		end)
	end

	track:Play(0.1, 1, speed)

	if atkType then
		track.Stopped:Once(function()
			if self.Status == "Attacking" then
				self.Status = "Idle"
				self.Hum.WalkSpeed = self.LastWalkSpeed
			end
		end)
	end
	return track
end

--[[ Stops a specific animation safely if it exists in the cache. ]]
function CombatManager:StopAnim(name)
	if self.AnimsTable[name] then
		self.AnimsTable[name]:Stop()
	end
end

--[[ 
	@description Iterates through loaded animations and halts active combat tracks.
	@logic Crucial for interruptions (like getting stunned) where the player's active 
		   attack must be visually and logically canceled. 
]]
function CombatManager:StopAllAttacks()
	for name, track in pairs(self.AnimsTable) do
		if name ~= "stance" and track.IsPlaying then
			track:Stop()
		end
	end
end

--[[ Plays a cached sound effect safely. ]]
function CombatManager:PlaySound(name)
	if self.SoundsTable[name] then
		self.SoundsTable[name]:Play()
	end
end


--============= [ CORE COMBAT LOGIC METHODS ] =============--

--[[
	@description Casts a spatial hitbox to detect and process hits on enemy characters.
	@logic 
	- Spatial Query: Utilizes workspace:GetPartBoundsInBox optimized with OverlapParams to exclude the caster.
	- Multi-Hit Prevention: A hitHum dictionary ensures an enemy is only damaged once per swing.
	- Block Detection: Checks if the target's isBlocking state is true.
	- Directional Logic: Uses a Dot Product vector math check (dot < 0.2). If the attacker is hitting the target 
	  from behind, the block is bypassed, heavily rewarding positioning. 
	- Applying Effects: Dynamically applies damage, hitstun, and knockback based on the move's configuration.
]]
function CombatManager:PerformHitbox(dmg, atkType, isGuardBreak)
	local styleData = combatStylesConfig[self.Style]
	local statistics = styleData.Stats[atkType]
	local size = statistics.HitboxSize
	local pos = self.Root.CFrame * CFrame.new(0, 0, -size.Z/2)

	local params = OverlapParams.new()
	params.FilterDescendantsInstances = {self.Char}
	params.FilterType = Enum.RaycastFilterType.Exclude

	local hits = workspace:GetPartBoundsInBox(pos, size, params)
	local hitHum = {}

	for _, part in ipairs(hits) do
		local model = part:FindFirstAncestorOfClass("Model")
		local targetHum = model and model:FindFirstChild("Humanoid")

		if targetHum and not hitHum[targetHum] and targetHum.Health > 0 then
			hitHum[targetHum] = true
			local targetPlr = Players:GetPlayerFromCharacter(model)
			local targetObj = targetPlr and allPlayers[targetPlr]

			if targetObj and targetObj.isBlocking and not isGuardBreak then
				local dot = self.Root.CFrame.LookVector:Dot(targetObj.Root.CFrame.LookVector)
				if dot < 0.2 then
					targetObj:PlaySound("blockingSound")
					continue
				end
				targetObj:StopAnim("block")
				targetObj.isBlocking = false
			end

			targetHum:TakeDamage(dmg)
			self:PlaySound("punchSound")

			if targetObj then
				targetObj:Stun(styleData.Stats.stun)
			end

			if statistics.KnockBack > 0 and (atkType == "m2" or (atkType == "m1" and self.ComboIndex == 4)) then
				self:ApplyKnockback(model:FindFirstChild("HumanoidRootPart"), statistics.KnockBack)
			end
		end
	end


end

--[[
	@description Handles applying and clearing hitstun to a player.
	@logic Uses a StunTick epoch system. Every time a player is stunned, the ticket increments.
		   The delayed unstun task will only execute if its captured ticket matches the current ticket. 
		   This effectively prevents overlapping stun timers from prematurely unstunning a player who 
		   was caught in a combo. Also restricts client movement via RemoteEvents.
]]
function CombatManager:Stun(stunStats)
	self:StopAllAttacks()

	self.StunTick += 1
	local current = self.StunTick
	self.Status = "Stunned"
	self.isBlocking = false
	self.Hum.WalkSpeed = stunStats.enemyWalkSpeed

	Events.canDash:FireClient(self.Plr, false)
	Events.canRun:FireClient(self.Plr, false)

	task.delay(stunStats.stunTime, function()
		if self.StunTick == current and self.Status == "Stunned" then
			self.Status = "Idle"
			self.Hum.WalkSpeed = self.LastWalkSpeed
			Events.canDash:FireClient(self.Plr, true)
			Events.canRun:FireClient(self.Plr, true)
		end
	end)

end

--[[
	@description Pushes an enemy backward utilizing the physics engine.
	@logic Implements physic.
		   The force vector calculates the attacker's LookVector and adds a slight upward Y-axis 
		   modifier. This reduces ground friction friction, creating a smoother knockback arc.
		   Both the constraint and attachment are automatically cleaned up by Debris.
]]
function CombatManager:ApplyKnockback(targetRoot, force)
	if not targetRoot then return end
	local att = Instance.new("Attachment")
	att.Parent = targetRoot

	local vel = Instance.new("LinearVelocity")
	vel.MaxForce = 2500000
	vel.Attachment0 = att
	vel.VectorVelocity = (self.Root.CFrame.LookVector + Vector3.new(0, 0.25, 0)).Unit * force
	vel.Parent = targetRoot

	Debris:AddItem(vel, 0.2)
	Debris:AddItem(att, 0.2)
end

--============= [ ACTION METHODS (M1, M2, BLOCK, SKILLS) ] =============--

--[[
	@description Standard light attack sequence handler.
	@logic Evaluates state readiness, handles combo incrementation (resetting after 5s or wrapping 
		   via modulo math), triggers animations/sounds, applies speed penalties, and sends cooldown UI 
		   events to the client. Uses task.delay to natively lift the internal cooldown flag.
]]
function CombatManager:M1()
	if self.Status ~= "Idle" or self.Cooldowns["m1"] or self.isBlocking then return end

	local statistic = combatStylesConfig[self.Style].Stats.m1
	if os.clock() - self.LastM1Time >= 5 then self.ComboIndex = 0 end

	self.ComboIndex = (self.ComboIndex % 4) + 1
	self.Status = "Attacking"
	self.Cooldowns["m1"] = true
	self.LastM1Time = os.clock()
	self.Hum.WalkSpeed = statistic.WalkSpeed

	self:PlayAnim("m1_"..self.ComboIndex, "m1", "Hit")
	self:PlaySound("m1Swing")

	local cd = (self.ComboIndex == 4) and statistic.comboCD or statistic.cd
	m1Event:FireClient(self.Plr, cd)

	task.delay(cd, function() 
		self.Cooldowns["m1"] = nil 
	end)
end


--[[
	@description Heavy attack handler.
	@logic Operates similarly to M1, but uses independent cooldown tracking and applies guardBreak 
		   capabilities as dictated by the configuration table.
]]
function CombatManager:M2()
	if self.Status ~= "Idle" or self.Cooldowns["m2"] or self.isBlocking then return end

	local statistic = combatStylesConfig[self.Style].Stats.m2
	self.Status = "Attacking"
	self.Cooldowns["m2"] = true
	self.Hum.WalkSpeed = statistic.WalkSpeed

	self:PlayAnim("m2", "m2", "Hit")
	self:PlaySound("m2Swing")

	m2Event:FireClient(self.Plr, statistic.cd)

	task.delay(statistic.cd, function() 
		self.Cooldowns["m2"] = nil 
	end)
end

--[[ 
	@description Defensive action handler.
	@logic Handles the hold/release nature of blocking based on isPressing boolean. 
		   Slows player movement dynamically and communicates with the client to disable sprinting functionality.
]]
function CombatManager:Block(isPressing)
	if isPressing then
		if self.Status ~= "Idle" then return end

		local statistic = combatStylesConfig[self.Style].Stats.block
		self.Status = "Blocking"
		self:PlayAnim("block")
		self.Hum.WalkSpeed = statistic.WalkSpeed
		Events.canRun:FireClient(self.Plr, false)
	else
		if self.Status ~= "Blocking" then return end

		self:StopAnim("block")
		self.Status = "Idle"
		self.Hum.WalkSpeed = self.LastWalkSpeed
		Events.canRun:FireClient(self.Plr, true)
	end
end

--[[
	@description Modular skill execution handler.
	@logic Accepts the requested skill key as an argument, pulling its respective logic from the 
		   combat dictionary dynamically. This allows infinite scaling of skills without writing hardcoded 
		   functions for each specific ability.
]]
function CombatManager:ExecuteSkill(skill)
	if self.Status ~= "Idle" or self.Cooldowns[skill] or self.isBlocking then return end

	local statistic = combatStylesConfig[self.Style].Stats[skill]
	self.Status = "Attacking"
	self.Cooldowns[skill] = true

	skillEvents[skill]:FireClient(self.Plr, statistic.cd)
	self:PlayAnim(skill, skill, "Hit")

	task.delay(statistic.cd, function() 
		self.Cooldowns[skill] = nil 
	end)
end

--[[
	@description Allows players to transition between different loaded combat styles.
	@logic Safely cleans up the active style's tracks and sounds, updates the internal Style reference, 
		   and executes the asset loader again. Features a dedicated debounce to prevent rapid-switching abuse.
]]
function CombatManager:ChangeStyle(newStyle)
	if not combatStylesConfig[newStyle] or debounceChangeStyle[self.Plr] then return end

	debounceChangeStyle[self.Plr] = true
	self:StopAllAttacks()

	for _, track in pairs(self.AnimsTable) do track:Destroy() end
	for _, sound in pairs(self.SoundsTable) do sound:Destroy() end
	table.clear(self.AnimsTable)
	table.clear(self.SoundsTable)

	self.Style = newStyle
	self:load_Animations_and_Sounds()
	self.Status = "Idle"

	if self.AnimsTable["stance"] then self.AnimsTable["stance"]:Play() end

	task.delay(cdChangeStyle, function() debounceChangeStyle[self.Plr] = false end)
end

--[[
	@description Garbage collection method for the class instance.
	@logic Called upon PlayerRemoving. Essential in OOP to meticulously sever all RBXScriptConnections, 
		   halt all tracks, destroy cloned Instances, and clear tables, ensuring no references 
		   linger in memory after the player leaves.
]]
function CombatManager:Destroy()
	if self.charConnection then 
		self.charConnection:Disconnect() 
	end

	self:StopAllAttacks()
	for _, track in pairs(self.AnimsTable) do track:Destroy() end
	for _, sound in pairs(self.SoundsTable) do sound:Destroy() end
	table.clear(self.AnimsTable)
	table.clear(self.SoundsTable)
	table.clear(self.Cooldowns)

	allPlayers[self.Plr] = nil
end

--============= [ SERVER EVENT LISTENERS ] =============--
-- These listeners act as the bridge between client inputs and server logic. 
-- They perform a quick existence check in allPlayers before calling the respective method.

m1Event.OnServerEvent:Connect(function(plr)
	if allPlayers[plr] then allPlayers[plr]:M1() end
end)

m2Event.OnServerEvent:Connect(function(plr)
	if allPlayers[plr] then allPlayers[plr]:M2() end
end)

blockEvent.OnServerEvent:Connect(function(plr, isPressing)
	if allPlayers[plr] then allPlayers[plr]:Block(isPressing) end
end)

for name, event in pairs(skillEvents) do
	event.OnServerEvent:Connect(function(plr)
		if allPlayers[plr] then allPlayers[plr]:ExecuteSkill(name) end
	end)
end

Events.changeStyle.OnServerEvent:Connect(function(plr, style)
	if allPlayers[plr] then allPlayers[plr]:ChangeStyle(style) end
end)

Events.getFightingStyles.OnServerInvoke = function()
	local names = {}
	for name, _ in pairs(combatStylesConfig) do
		table.insert(names, name)
	end
	return names
end

--============= [ INITIALIZATION ] =============--

--[[
	@description Utility function that populates the config dictionary dynamically.
	@logic Iterates over ReplicatedStorage folders and matches them with combatStylesConfig keys. 
		   This prevents developers from needing to manually type out pathways for hundreds of assets, 
		   drastically improving the scalability of adding new styles.
]]
local function automaticInserterOf_Anims_Sounds_VFX()
	for styleName, data in pairs(combatStylesConfig) do
		local folders = {Animations = Anims, Sounds = Sounds, VFX = VFX}
		for key, rootFolder in pairs(folders) do
			local styleFolder = rootFolder:FindFirstChild(styleName)
			if styleFolder then
				for _, asset in ipairs(styleFolder:GetChildren()) do
					data[key][asset.Name] = asset
				end
			end
		end
	end
end

--[[
	@description Bootstraps the framework.
	@logic Executes the asset parser and sets up the fundamental PlayerAdded/Removing listeners 
		   that dictate the lifecycle of our CombatManager objects.
]] 
function CombatManager.Start()
	automaticInserterOf_Anims_Sounds_VFX()

	Players.PlayerAdded:Connect(function(plr)
		CombatManager.new(plr,"Boxing")
	end)

	Players.PlayerRemoving:Connect(function(plr)
		if allPlayers[plr] then
			allPlayers[plr]:Destroy() 
		end
	end)
end

return CombatManager
