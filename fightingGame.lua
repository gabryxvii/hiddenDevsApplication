-- Discord: gabryxvii_ | Roblox: Gabry103
--[[ 
	-- IMPORTANT LINKS --
	Game link: https://www.roblox.com/games/86962201967541/Battlegrounds-test 
	Clip of the game: https://drive.google.com/file/d/1FlmhmmrU2i6HdqwLp8a3gAD-BPCp3cbu/view?usp=drive_link

	How does it work?
	-- STRUCTURE
	Each style is written inside combatStyleConfig, all of them have their values that can be modified. This structure allows to insert rapidly basic styles and animations are retrieved from ReplicatedStorage.Anims and each style has it's folder 
	with their animation name to keep it organized.
	This script uses OOP, the player is an object of the class CombatManager and it has several variables for the combat system and uses method for all the attacks, blocks, stun, knockback and animations and sounds.
	The constructor is called upon a player joining for the creation of the object into the class. Furthermore,  and it calls a function that loads all the animations  and create the sounds into the char.
	To ensure that the function is applied there's  a connection when the player's character appears. The Object is cleared when the player leaves.

	-- Functions/methods
	load_Animations_and_Sounds() method, firstly destroys and clear sounds and animations table in case the character respawns then procedes retrieve the style and insert 
	the animation track of each animation into the the index's AnimsTable. After that, it creates all the sounds in to the character and it adds it into the SoundsTable with the name as index.
	Lastly, it fires a remote event to play the stance. This was done to ensure it would play.

	automaticInserterOf_Anims_Sounds() populates each style's in combatStyleConfig ANIM/SOUNDS from ReplicatedStorage, this speeds up the process of a new style creation. It's called once into the Start function (which is called by a server script), 
	which also deals with the creation and destruction of player objects when player joins and leave , therefore it prevents memory leak by destroying the unused player's object who has left.
	Furthermore, through the Remote Function getFightingStyles it automatically sends to the client all the styles so they can be showed without needing to update all the style changes from the client side. 
	This is done to allow the player to change the fighting style. Indeed the method ChangeStyle(), overwrite the Style variable with the new one and calls load_Animations_and_Sounds()

	-- COMBAT (Attacks, Hitbox, Knockback, Stun, Block)
	About the combat, the script execute the functions based on the fired remote event given from the client's input.
	For any attack, it runs a basic if checks to prevent from hitting while being hit. Also, the style has to be retrieved first from the object variable so the proper stats.animation,sound can be used.
	Specifically, the M1 has a combo system and by a formula it prevents from increasing after the 3th (so 4 hit, since it starts from 0). It's done through a modulo operator which gives the remainder of dividing self.ComboIndex by 4 and it adds + 1 [0: (0 % 4) + 1 -> 0 + 1 = 1 ... 4:(4%4)+1 ->0+1=1 
	On the attacks functions, variables are set such as the status (="Attacking") and cooldown are applied in the plr's object table called cooldown where the index is the specific attack and the value is boolean or nil.
	Then sounds and animations are played through a method from the player's object, in the sound method it checks if the sound exist in the player's table (SoundsTable),
	in the animation method it checks if the attack exist and it plays the animation based on the speed's stats. Also, it uses a marker signal called "Hit" so far for each attacks and when it's reached it plays the PerformHitbox method.

	For the attacks, a remote event is fired so it shows the cooldown to the client

	The Block method checks if the user is pressing the button, if true then it checks the style and set status to Blocking, gets slowed down and then plays the block animation while disallowing the run through a remote Event.
	If it's not pressing the key then it resets the animation and status is back to "Idle" and can run again.

	The method retrieves the stats to get the size of the attacks, then it get's the position and it cast a hitbox, and for each part that has been hit the script ensure that it's a player and it applies a debounce through a table (hitHum) to prevent from getting hit
	multiple times per attack frame,
	Furthermore, it checks if the target has blocked the attack and if it did then it plays the blocking sound and the damage is not applied. However, if the attack is a guardBreak or the hit was received behind then it will land and it will apply the damage 
	based on the statistics and also plays the sound.
	Lastly, it applies a stun for each hit and knockback if the attack is M2 or the 4th M1 hit.
	The stun it's based on the style's statistic and it prevents the player from doing everything (No attacks,blocks and dash) while being
	slowed down, when the time passes then the target retrieve his back to "Idle" Status and is not slowed down anymore.
	StunTick increases per hit and it prevents from getting infinitely stunned.
	ApplyKnockback method creates an attachment and a linear velocity and by this it sets its VectorVelocity based on where the attacker is facing at and it tilt slighly upwards the enemy to prevent from collidin with the floor which would reduce the knockback.

]]

-- Services
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

--
local Anims = ReplicatedStorage.Anims
local Sounds = ReplicatedStorage.Sounds
local VFX = ReplicatedStorage.VFX
local Events = ReplicatedStorage.Events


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

-- Class
local CombatManager = {}
CombatManager.__index = CombatManager

-- Variables
local allPlayers = {}
local cdChangeStyle = 15
local debounceChangeStyle = {}

-- Remote Events
local m1Event = Events.m1
local m2Event = Events.m2
local blockEvent = Events.block
local skillEvents = {
	Skill1 = Events.Skill1,
	Skill2 = Events.Skill2,
	Skill3 = Events.Skill3,
}
local playStance = Events.playStance

function CombatManager.new(plr : Player, styleName : string)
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

	local animator = self.Hum:WaitForChild("Animator")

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

function CombatManager:PlayAnim(name : string, atkType : string, keyFrame : string) : AnimationTrack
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

function CombatManager:StopAnim(name : string)
	if self.AnimsTable[name] then
		self.AnimsTable[name]:Stop()
	end
end

function CombatManager:StopAllAttacks()
	for name, track in pairs(self.AnimsTable) do
		if name ~= "stance" and track.IsPlaying then
			track:Stop()
		end
	end
end

function CombatManager:PlaySound(name)
	if self.SoundsTable[name] then
		self.SoundsTable[name]:Play()
	end
end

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

function CombatManager:Stun(stunStats : number)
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

function CombatManager:ApplyKnockback(targetRoot : Part, force : number)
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

function CombatManager:Block(isPressing : boolean?)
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

function CombatManager:ExecuteSkill(skill : string)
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

function CombatManager:ChangeStyle(newStyle : string)
	if not combatStylesConfig[newStyle] or debounceChangeStyle[self.Plr] then return end

	debounceChangeStyle[self.Plr] = true
	self:StopAllAttacks()

	self.Style = newStyle
	self:load_Animations_and_Sounds()
	self.Status = "Idle"

	if self.AnimsTable["stance"] then self.AnimsTable["stance"]:Play() end

	task.delay(cdChangeStyle, function() debounceChangeStyle[self.Plr] = false end)
end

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

m1Event.OnServerEvent:Connect(function(plr : Player)
	if allPlayers[plr] then allPlayers[plr]:M1() end
end)

m2Event.OnServerEvent:Connect(function(plr : Player)
	if allPlayers[plr] then allPlayers[plr]:M2() end
end)

blockEvent.OnServerEvent:Connect(function(plr : Player, isPressing : boolean)
	if allPlayers[plr] then allPlayers[plr]:Block(isPressing) end
end)

for name, event in pairs(skillEvents) do
	event.OnServerEvent:Connect(function(plr)
		if allPlayers[plr] then allPlayers[plr]:ExecuteSkill(name) end
	end)
end

Events.changeStyle.OnServerEvent:Connect(function(plr : Player, style : string)
	if allPlayers[plr] then allPlayers[plr]:ChangeStyle(style) end
end)

Events.getFightingStyles.OnServerInvoke = function() : {string}
	local names = {}
	for name, _ in pairs(combatStylesConfig) do
		table.insert(names, name)
	end
	return names
end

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
