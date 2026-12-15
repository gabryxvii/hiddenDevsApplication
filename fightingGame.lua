-- Discord: gabryxvii_ | Roblox: Gabry103
--[[ 
	IMPORTANT LINKS
	Game link: https://www.roblox.com/games/86962201967541/Battlegrounds-test 
	Clip of the game: https://drive.google.com/file/d/1FlmhmmrU2i6HdqwLp8a3gAD-BPCp3cbu/view?usp=drive_link

	This module handles server authoritative combat using an OOP structure where each player gets an isolated CombatManager instance.
	Combat styles are data driven inside combatStylesConfig so new combat styles only require adding a config  entry and matching asset folders in ReplicatedStorage, resulting faster to develop.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local Anims = ReplicatedStorage.Anims
local Sounds = ReplicatedStorage.Sounds
local VFX = ReplicatedStorage.VFX
local Events = ReplicatedStorage.Events

type CombatStatus = "Idle" | "Attacking" | "Blocking" | "Dashing" | "Stunned"

type AttackStat = {
	dmg: number,
	cd: number,
	comboCD: number?,
	guardBreak: boolean,
	HitboxSize: Vector3,
	KnockBack: number,
	CombatSpeed: number,
	WalkSpeed: number,
}

type StunStat = {
	stunTime: number,
	enemyWalkSpeed: number,
}

type StyleStats = {
	m1: AttackStat,
	m2: AttackStat,
	Skill1: AttackStat,
	Skill2: AttackStat,
	Skill3: AttackStat,
	block: { WalkSpeed: number },
	stun: StunStat,
}

type TypeCombatStyles = {
	Stats: StyleStats,
	Animations: { [string]: Animation },
	VFX: { [string]: Instance },
	Sounds: { [string]: Sound },
}

local combatStylesConfig: { [string]: TypeCombatStyles } = {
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
		Animations = {},
		Sounds = {},
		VFX = {},
	},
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
		Animations = {},
		Sounds = {},
		VFX = {},
	},
}

local CombatManager = {}
CombatManager.__index = CombatManager

export type CombatObject = typeof(setmetatable({} :: {
	Plr: Player,
	Char: Model,
	Hum: Humanoid,
	Root: BasePart,
	AnimsTable: { [string]: AnimationTrack },
	SoundsTable: { [string]: Sound },
	Style: string,
	Status: CombatStatus,
	Cooldowns: { [string]: boolean? },
	inCombat: boolean,
	isBlocking: boolean,
	ComboIndex: number,
	LastM1Time: number,
	StunTick: number,
	LastWalkSpeed: number,
	charConnection: RBXScriptConnection?,
}, CombatManager))

local allPlayers: { [Player]: CombatObject } = {}
local cdChangeStyle: number = 15
local debounceChangeStyle: { [Player]: boolean? } = {}

local m1Event = Events.m1
local m2Event = Events.m2
local blockEvent = Events.block
local skillEvents: { [string]: RemoteEvent } = {
	Skill1 = Events.Skill1,
	Skill2 = Events.Skill2,
	Skill3 = Events.Skill3,
}
local playStance = Events.playStance

function CombatManager.new(plr: Player, styleName: string): CombatObject?
	local styleData = combatStylesConfig[styleName]
	if not styleData then return nil end

	local self = setmetatable({}, CombatManager) :: CombatObject

	self.Plr = plr
	self.Char = plr.Character or plr.CharacterAdded:Wait() -- wait  until the character spawns so humanoid references is not nil
	self.Hum = self.Char:WaitForChild("Humanoid") :: Humanoid
	self.Root = self.Char:WaitForChild("HumanoidRootPart") :: BasePart

	self.AnimsTable = {}
	self.SoundsTable = {}
	self.Style = styleName

	self.Status = "Idle"
	self.Cooldowns = {}
	self.inCombat = false
	self.isBlocking = false
	self.ComboIndex = 0
	self.LastM1Time = 0
	self.StunTick = 0
	self.LastWalkSpeed = 16

	self.charConnection = plr.CharacterAdded:Connect(function()
		self:load_Animations_and_Sounds()    -- reload tracks and sounds on every respawn because the old Animator and RootPart get destroyed
	end)

	if plr.Character then
		task.defer(function()
			self:load_Animations_and_Sounds() -- defer loading so the constructor returns and registers the player in allPlayers first
		end)
	end

	allPlayers[plr] = self
	return self
end

function CombatManager:load_Animations_and_Sounds()
	self:StopAllAttacks()
	for _, track in pairs(self.AnimsTable) do
		track:Destroy()  -- destroy previous tracks  before clearing to prevent memory leaks across respawns or style swaps. A way to ensure more
	end
	for _, sound in pairs(self.SoundsTable) do
		sound:Destroy()
	end
	table.clear(self.AnimsTable)
	table.clear(self.SoundsTable)

	local char = self.Plr.Character
	if not char then return end

	self.Char = char
	self.Hum = char:WaitForChild("Humanoid") :: Humanoid
	self.Root = char:WaitForChild("HumanoidRootPart") :: BasePart
	self.Status = "Idle"

	local styleData = combatStylesConfig[self.Style]
	local animator = self.Hum:WaitForChild("Animator") :: Animator

	for name, anim in pairs(styleData.Animations) do
		self.AnimsTable[name] = animator:LoadAnimation(anim) -- it stores the track so it's easily retrievable and :Stop or :Play can be used
	end

	for name, soundTemplate in pairs(styleData.Sounds) do
		local newSound = soundTemplate:Clone()
		newSound.Parent = self.Root -- parenting sounds to HumanoidRootPart turning it into 3D rather than global sound
		self.SoundsTable[name] = newSound
	end

	local stanceAnim = styleData.Animations["stance"]
	if stanceAnim then
		playStance:FireClient(self.Plr, stanceAnim.AnimationId) -- make the client to deal about the stance, as there could be some race-condition problems sometimes. When the client is ready it runs the animation
	end
end

function CombatManager:PlayAnim(name: string, atkType: string?, keyFrame: string?): AnimationTrack
	local track = self.AnimsTable[name]
	if not track then return nil end

	local styleData = combatStylesConfig[self.Style]
	local speed = atkType and styleData.Stats[atkType].CombatSpeed or 1

	if keyFrame then
		track:GetMarkerReachedSignal(keyFrame):Once(function() -- bind hitbox detection to the animation marker so damage syncs/match with the animation's strike
			if self.Status == "Attacking" and atkType then -- guard against hitting if the attacker got stunned before the active frames
				local statistic = styleData.Stats[atkType]
				self:PerformHitbox(statistic.dmg, atkType, statistic.guardBreak)
			end
		end)
	end

	track:Play(0.1, 1, speed)

	if atkType then
		track.Stopped:Once(function()
			if self.Status == "Attacking" then -- only reset to Idle if another state like Stunned has not already overridden the status
				self.Status = "Idle"
				self.Hum.WalkSpeed = self.LastWalkSpeed
			end
		end)
	end

	return track
end

function CombatManager:StopAnim(name: string)
	if self.AnimsTable[name] then
		self.AnimsTable[name]:Stop()
	end
end

function CombatManager:StopAllAttacks()
	for name, track in pairs(self.AnimsTable) do
		if name ~= "stance" and track.IsPlaying then -- keep the stance track untouched so the character returns to its fighting pose after an interrupt
			track:Stop()
		end
	end
end

function CombatManager:PlaySound(name: string)
	if self.SoundsTable[name] then
		self.SoundsTable[name]:Play()
	end
end

function CombatManager:PerformHitbox(dmg: number, atkType: string, isGuardBreak: boolean)
	local styleData = combatStylesConfig[self.Style]
	local statistics = styleData.Stats[atkType]
	local size = statistics.HitboxSize
	local pos = self.Root.CFrame * CFrame.new(0, 0, -size.Z / 2) -- offset the box forward by half its depth so the hitbox starts directly in front of the attacker

	local params = OverlapParams.new()
	params.FilterDescendantsInstances = {self.Char} -- exclude the attacker character to avoid hitting himself
	params.FilterType = Enum.RaycastFilterType.Exclude

	local hits = workspace:GetPartBoundsInBox(pos, size, params)
	local hitHum: { [Humanoid]: boolean } = {} -- store hit humanoids to prevent multiple hits on the same target

	for _, part in ipairs(hits) do
		local model = part:FindFirstAncestorOfClass("Model")
		local targetHum = model and model:FindFirstChildOfClass("Humanoid")

		if targetHum and not hitHum[targetHum] and targetHum.Health > 0 then -- track damaged humanoids per swing because a single character has multiple limb parts inside the box
			hitHum[targetHum] = true
			local targetPlr = Players:GetPlayerFromCharacter(model)
			local targetObj = targetPlr and allPlayers[targetPlr]

			if targetObj and targetObj.isBlocking and not isGuardBreak then
				local dot = self.Root.CFrame.LookVector:Dot(targetObj.Root.CFrame.LookVector)
				if dot < 0.2 then -- negative or  low dot product means characters face opposite directions, so a valid frontal block
					targetObj:PlaySound("blockingSound")
					continue
				end
				targetObj:StopAnim("block") -- positive dot product means the attack  came from behind, bypassing the guard
				targetObj.isBlocking = false
			end

			targetHum:TakeDamage(dmg)
			self:PlaySound("punchSound")

			if targetObj then
				targetObj:Stun(styleData.Stats.stun)
			end

			if statistics.KnockBack > 0 and (atkType == "m2" or (atkType == "m1" and self.ComboIndex == 4)) then -- only m1 4th hit and m2 can apply knockback
				local targetRoot = model:FindFirstChild("HumanoidRootPart") :: BasePart?
				if targetRoot then
					self:ApplyKnockback(targetRoot, statistics.KnockBack)
				end
			end
		end
	end
end

function CombatManager:Stun(stunStats: StunStat)
	self:StopAllAttacks()

	self.StunTick += 1 -- increment once per hit so earlier stun timers cant have  a newer stun
	local current = self.StunTick
	self.Status = "Stunned"
	self.isBlocking = false
	self.Hum.WalkSpeed = stunStats.enemyWalkSpeed

	Events.canDash:FireClient(self.Plr, false) -- while stun is active it fires an event to disable dashing and running
	Events.canRun:FireClient(self.Plr, false)

	task.delay(stunStats.stunTime, function()
		if self.StunTick == current and self.Status == "Stunned" then -- verify no newer hit re-freshed the stun before  restoring control..
			self.Status = "Idle"
			self.Hum.WalkSpeed = self.LastWalkSpeed
			Events.canDash:FireClient(self.Plr, true)
			Events.canRun:FireClient(self.Plr, true)
		end
	end)
end

function CombatManager:ApplyKnockback(targetRoot: BasePart, force: number)
	local att = Instance.new("Attachment")
	att.Parent = targetRoot

	local vel = Instance.new("LinearVelocity")
	vel.MaxForce = 2500000
	vel.Attachment0 = att
	vel.VectorVelocity = (self.Root.CFrame.LookVector + Vector3.new(0, 0.25, 0)).Unit * force -- added a slight upward vector so the floor does not acts as a friction, which would prevent from knockback happening or would limit it
	vel.Parent = targetRoot

	Debris:AddItem(vel, 0.2) -- use Debris so physics constraints clean up automatically even if the target dies mid knockback
	Debris:AddItem(att, 0.2)
end

function CombatManager:M1()
	if self.Status ~= "Idle" or self.Cooldowns["m1"] or self.isBlocking then return end -- make sure the player isnt attacking or blocking

	local statistic = combatStylesConfig[self.Style].Stats.m1 
	if os.clock() - self.LastM1Time >= 5 then
		self.ComboIndex = 0 -- reset the combo chain if the player pauses too long between swings
	end

	self.ComboIndex = (self.ComboIndex % 4) + 1 -- modulo wraps the counter cleanly through 1 to 4 to match the four m1 animation names. A modulo operator gives the remainder of dividing self.ComboIndex by 4 and it adds + 1 [0: (0 % 4) + 1 -> 0 + 1 = 1 ... 4:(4%4)+1 ->0+1=1 
	self.Status = "Attacking"
	self.Cooldowns["m1"] = true -- set the cooldown to true to prevent spamming
	self.LastM1Time = os.clock()
	self.Hum.WalkSpeed = statistic.WalkSpeed

	self:PlayAnim("m1_" .. self.ComboIndex, "m1", "Hit")
	self:PlaySound("m1Swing")

	local cd = (self.ComboIndex == 4 and statistic.comboCD) or statistic.cd -- apply the longer cooldown only after the last hit
	m1Event:FireClient(self.Plr, cd) -- fires a remote to the client so the ui can show the cooldown

	task.delay(cd, function()
		self.Cooldowns["m1"] = nil
	end)
end

function CombatManager:M2() -- similar to M1 but without the combo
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

function CombatManager:Block(isPressing: boolean)
	if isPressing then
		if self.Status ~= "Idle" then return end -- prevent blocking if the player is already attacking, stunned

		local statistic = combatStylesConfig[self.Style].Stats.block
		self.Status = "Blocking"
		self.isBlocking = true    -- track guard state so PerformHitbox knows about frontal blocks
		self:PlayAnim("block")
		self.Hum.WalkSpeed = statistic.WalkSpeed
		Events.canRun:FireClient(self.Plr, false) 
	else
		if self.Status ~= "Blocking" then return end -- can't unblock if not blocking

		self:StopAnim("block")
		self.Status = "Idle"
		self.isBlocking = false
		self.Hum.WalkSpeed = self.LastWalkSpeed 
		Events.canRun:FireClient(self.Plr, true)
	end
end

function CombatManager:ExecuteSkill(skill: string)
	if self.Status ~= "Idle" or self.Cooldowns[skill] or self.isBlocking then return end 

	local statistic = combatStylesConfig[self.Style].Stats[skill]
	if not statistic then return end

	self.Status = "Attacking"
	self.Cooldowns[skill] = true

	skillEvents[skill]:FireClient(self.Plr, statistic.cd)
	self:PlayAnim(skill, skill, "Hit") -- skill is a string argument, and it's given through a for loop later. This was done to not repeat the function for each skill as they are similar

	task.delay(statistic.cd, function()
		self.Cooldowns[skill] = nil
	end)
end

function CombatManager:ChangeStyle(newStyle: string)
	if not combatStylesConfig[newStyle] or debounceChangeStyle[self.Plr] then return end

	debounceChangeStyle[self.Plr] = true   -- prevent players from spamming style swaps to reset combat states or reload assets rapidly
	self:StopAllAttacks()

	self.Style = newStyle
	self:load_Animations_and_Sounds()
	self.Status = "Idle"

	task.delay(cdChangeStyle, function()
		debounceChangeStyle[self.Plr] = nil
	end)
end

function CombatManager:Destroy()
	if self.charConnection then
		self.charConnection:Disconnect()   -- disconnect character listener on leave so  garbage collection can reclaim the player  object
	end

	self:StopAllAttacks()
	for _, track in pairs(self.AnimsTable) do
		track:Destroy()
	end
	for _, sound in pairs(self.SoundsTable) do
		sound:Destroy()
	end
	table.clear(self.AnimsTable)
	table.clear(self.SoundsTable)
	table.clear(self.Cooldowns)		

	allPlayers[self.Plr] = nil
	debounceChangeStyle[self.Plr] = nil -- ensuring everything is destroyed and cleared so no memory leak happening
end

m1Event.OnServerEvent:Connect(function(plr: Player)
	if allPlayers[plr] then
		allPlayers[plr]:M1()
	end
end)

m2Event.OnServerEvent:Connect(function(plr: Player)
	if allPlayers[plr] then
		allPlayers[plr]:M2()
	end
end)

blockEvent.OnServerEvent:Connect(function(plr: Player, isPressing: boolean)
	if allPlayers[plr] then
		allPlayers[plr]:Block(isPressing)
	end
end)

for name, event in pairs(skillEvents) do
	event.OnServerEvent:Connect(function(plr: Player)
		if allPlayers[plr] then
			allPlayers[plr]:ExecuteSkill(name)
		end
	end)
end

Events.changeStyle.OnServerEvent:Connect(function(plr: Player, style: string)
	if allPlayers[plr] then
		allPlayers[plr]:ChangeStyle(style)
	end
end)

Events.getFightingStyles.OnServerInvoke = function(): { string }
	local names: { string } = {}
	for name, _ in pairs(combatStylesConfig) do
		table.insert(names, name)  -- build the  style list automatically/dynamicaly from config so the client UI stays sycronized without hardcoding names
	end
	return names
end

local function automaticInserterOf_Anims_Sounds_VFX() 
	for styleName, data in pairs(combatStylesConfig) do
		local folders = { Animations = Anims, Sounds = Sounds, VFX = VFX }
		for key, rootFolder in pairs(folders) do -- used a foor loop to look inside of each folder
			local styleFolder = rootFolder:FindFirstChild(styleName)
			if styleFolder then
				for _, asset in ipairs(styleFolder:GetChildren()) do
					data[key][asset.Name] = asset -- populate combatStyleConfig each style with Anims and Sounds automatically, so it's easier to add new combat styles
				end
			end
		end
	end
end


function CombatManager.Start()
	automaticInserterOf_Anims_Sounds_VFX()

	for _, plr in ipairs(Players:GetPlayers()) do
		CombatManager.new(plr, "Boxing") -- done in case players joined before the module finished starting up may risk to not receive the style
	end

	Players.PlayerAdded:Connect(function(plr: Player)
		CombatManager.new(plr, "Boxing") -- giving Boxing as default
	end)

	Players.PlayerRemoving:Connect(function(plr: Player)
		if allPlayers[plr] then
			allPlayers[plr]:Destroy()
		end
	end)
end

return CombatManager
