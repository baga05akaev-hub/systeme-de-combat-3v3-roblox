--!strict
--[[
	Joue les poses de PoseLibrary sur n'importe quel rig reconnu par RigMap.

	Couches, de bas en haut :
	  1. garde et course, calculées selon la vitesse et la direction réelles (les pieds suivent la distance) ;
	  2. clip en cours (attaque, réaction…), dont l'impact est calé sur l'instant du serveur ;
	  3. mouvements ajoutés : inclinaison dans les accélérations, recul sous les coups, regard.
	Le corps est ensuite replacé pour que le point le plus bas touche toujours le sol.
]]
local PoseLibrary = require(script.Parent.PoseLibrary)
local RigMap = require(script.Parent.RigMap)

local ProceduralAnimator = {}
ProceduralAnimator.__index = ProceduralAnimator

local JOINTS = { "Root", "Waist", "Neck", "RS", "RE", "RW", "LS", "LE", "LW", "RH", "RK", "RA", "LH", "LK", "LA", "Pos" }
local TARGET: { [string]: string } = {
	Root = "Root", Waist = "Waist", Neck = "Neck", RS = "RightShoulder", RE = "RightElbow", RW = "RightWrist",
	LS = "LeftShoulder", LE = "LeftElbow", LW = "LeftWrist", RH = "RightHip", RK = "RightKnee", RA = "RightAnkle",
	LH = "LeftHip", LK = "LeftKnee", LA = "LeftAnkle",
}
local INDEX: { [string]: number } = {}
for index, name in JOINTS do
	INDEX[name] = index
end
local COUNT = #JOINTS
local ROOT, WAIST, NECK, RS, RE, RW, LS, LE, LW = 1, 2, 3, 4, 5, 6, 7, 8, 9
local RH, RK, RA, LH, LK, LA, POS = 10, 11, 12, 13, 14, 15, 16
local ZERO = Vector3.zero
local DOWN = Vector3.new(0, -1, 0)

type Pose = { Vector3 }
type Key = { Time: number, Ease: string, Value: Vector3 }
type Compiled = { Clip: PoseLibrary.Clip, Tracks: { [number]: { Key } } }

---------------------------------------------------------------------------------------------------
-- Compilation des clips et des gardes
---------------------------------------------------------------------------------------------------
local function toVector(value: any): Vector3
	return Vector3.new(value[1] or 0, value[2] or 0, value[3] or 0)
end

local compiledClips: { [PoseLibrary.Clip]: Compiled } = {}
local function compile(clip: PoseLibrary.Clip): Compiled
	local known = compiledClips[clip]
	if known then
		return known
	end
	local tracks: { [number]: { Key } } = {}
	for _, key in clip.Keys do
		for name, value in key[3] do
			local index = INDEX[name]
			tracks[index] = tracks[index] or {}
			table.insert(tracks[index], { Time = key[1], Ease = key[2], Value = toVector(value) })
		end
	end
	local result: Compiled = { Clip = clip, Tracks = tracks }
	compiledClips[clip] = result
	return result
end

local function posesOf(definition: any): Pose
	local pose = table.create(COUNT, ZERO)
	for name, value in definition do
		pose[INDEX[name]] = toVector(value)
	end
	return pose
end

type Stance = { Idle: Pose, Run: Pose, Swing: number, Bounce: number }
local stances: { [string]: Stance } = {}
for style, data in PoseLibrary.Stances do
	stances[style] = { Idle = posesOf(data.Idle), Run = posesOf(data.Run), Swing = data.Swing, Bounce = data.Bounce }
end

local function ease(kind: string, t: number): number
	if kind == "In" then
		return t * t * t
	elseif kind == "Out" then
		local u = 1 - t
		return 1 - u * u * u
	elseif kind == "InOut" then
		return t * t * (3 - 2 * t)
	end
	return t
end

---------------------------------------------------------------------------------------------------
-- Objet
---------------------------------------------------------------------------------------------------
export type Playing = {
	Source: Compiled,
	StartAt: number,
	HitAt: number?,
	Rate: number,
	EndAt: number, -- fin imposée (boucles, poses tenues)
	Entry: Pose,
	FadeIn: number,
	FadeOut: number,
}

export type Motion = {
	Speed: number, -- studs/s
	MoveYaw: number, -- direction du déplacement par rapport au regard (rad)
	Altitude: number,
	AccelForward: number,
	AccelSide: number,
	TurnRate: number, -- rad/s
	LookYaw: number, -- cible par rapport au regard (rad)
}

export type Animator = typeof(setmetatable(
	{} :: {
		Rig: RigMap.Rig,
		Weight: number, -- 0 : une animation publiée pilote le corps
		Body: CFrame, -- pose du corps entier, pour les rigs sans articulation Root
		Lift: number,
		_stance: Stance,
		_heavy: number,
		_playing: Playing?,
		_pose: Pose,
		_phase: number,
		_run: number,
		_clock: number,
		_seed: number,
		_lean: Vector3,
		_kick: Vector3,
		_kickSpeed: Vector3,
		_scale: number,
		_neck: number,
		_frames: { CFrame },
	},
	ProceduralAnimator
))

function ProceduralAnimator.new(rig: RigMap.Rig, style: string, weight: number): Animator
	local stance = stances[style] or stances.Fists
	local self = setmetatable({
		Rig = rig, Weight = 1, Body = CFrame.identity, Lift = 0,
		_stance = stance, _heavy = math.clamp((weight - 1) / 0.95, 0, 1), _playing = nil :: Playing?, _pose = table.clone(stance.Idle),
		_phase = math.random() * 6, _run = 0, _clock = math.random() * 10, _seed = math.random() * 6,
		_lean = ZERO, _kick = ZERO, _kickSpeed = ZERO, _scale = rig.HipHeight / 3, _neck = 0,
		_frames = table.create(COUNT, CFrame.identity),
	}, ProceduralAnimator)
	return self
end

--[[
	Lance un clip. "hitAt" est l'instant où son impact doit tomber : l'élan est étiré ou comprimé
	pour coïncider exactement avec le coup décidé par le serveur.
]]
function ProceduralAnimator.Play(
	self: Animator, clip: PoseLibrary.Clip, startAt: number, options: { HitAt: number?, Rate: number?, EndAt: number?, FadeIn: number?, FadeOut: number? }?
)
	local settings: any = options or {}
	local rate = settings.Rate or 1
	local finish = settings.EndAt
	if not finish then
		if clip.Loop or clip.Hold then
			finish = math.huge
		else
			local lead = if settings.HitAt and clip.Hit then settings.HitAt - startAt else (clip.Hit or 0) / rate
			finish = startAt + lead + (clip.Length - (clip.Hit or 0)) / rate
		end
	end
	self._playing = {
		Source = compile(clip), StartAt = startAt, HitAt = settings.HitAt, Rate = rate, EndAt = finish,
		Entry = table.clone(self._pose), FadeIn = settings.FadeIn or 0.1, FadeOut = settings.FadeOut or 0.18,
	}
	-- Une vrille complète (0 → 360°) ne doit pas se dérouler à l'envers au clip suivant.
	local entry = (self._playing :: Playing).Entry
	local root = entry[ROOT]
	entry[ROOT] = Vector3.new((root.X + 180) % 360 - 180, (root.Y + 180) % 360 - 180, root.Z)
end

function ProceduralAnimator.Stop(self: Animator, at: number, fadeOut: number?)
	local playing = self._playing
	if playing and playing.EndAt > at then
		playing.EndAt = at
		playing.FadeOut = fadeOut or 0.14
	end
end

function ProceduralAnimator.IsPlaying(self: Animator, clip: PoseLibrary.Clip): boolean
	local playing = self._playing
	return playing ~= nil and playing.Source.Clip == clip
end

-- Secousse du buste sous un coup. "direction" : dans les axes du corps ; force de 0 à 1.
function ProceduralAnimator.Kick(self: Animator, direction: Vector3, strength: number)
	self._kickSpeed += Vector3.new(direction.Z * 620, -direction.X * 420, direction.X * -360) * strength
end

---------------------------------------------------------------------------------------------------
-- Couche 1 : garde et course
---------------------------------------------------------------------------------------------------
local function locomotion(self: Animator, dt: number, motion: Motion, out: Pose)
	local stance = self._stance
	local speed = motion.Speed
	local target = math.clamp((speed - 1.5) / 9, 0, 1)
	self._run += (target - self._run) * math.min(1, dt * 11)
	local run = self._run
	local heavy = self._heavy

	local back = math.cos(motion.MoveYaw) < -0.25
	local hipYaw = motion.MoveYaw
	if back then
		hipYaw += if hipYaw > 0 then -math.pi else math.pi
	end
	local hipDegrees = math.clamp(math.deg(hipYaw), -80, 80) * 0.8 * run

	local stride = (3.4 + 0.3 * math.min(speed, 34)) * self._scale
	self._phase += dt * speed / stride * math.pi * 2 * (if back then -1 else 1)
	self._clock += dt
	local phase = self._phase
	local swing = math.sin(phase)
	local amplitude = math.min(9 + speed * 1.35, 47) * (1 - heavy * 0.18) * run
	local lift = math.min(18 + speed * 2.3, 86) * (1 - heavy * 0.25) * run

	for index = 1, COUNT do
		out[index] = stance.Idle[index]:Lerp(stance.Run[index], run)
	end

	-- Respiration et appuis de la garde
	local calm = 1 - run
	local breath = math.sin(self._clock * 2.6 + self._seed)
	out[WAIST] += Vector3.new(breath * 1.9 * calm, math.sin(self._clock * 1.3) * 1.5 * calm, 0)
	out[RS] += Vector3.new(breath * 2.4 * calm, 0, breath * 1.2 * calm)
	out[LS] += Vector3.new(breath * 2.4 * calm, 0, -breath * 1.2 * calm)
	out[POS] += Vector3.new(0, stance.Bounce * math.abs(math.sin(self._clock * 5.2)) * calm, 0)

	if run > 0.01 then
		local swayBody = swing * (6 + heavy * 5) * run
		out[ROOT] += Vector3.new(0, hipDegrees - swayBody * 0.5, swing * heavy * 4 * run)
		out[WAIST] += Vector3.new(0, -hipDegrees * 0.75 + swayBody, 0)
		out[NECK] += Vector3.new(0, -hipDegrees * 0.2 - swayBody * 0.5, 0)
		out[RS] += Vector3.new(swing * stance.Swing * run, 0, 0)
		out[LS] += Vector3.new(-swing * stance.Swing * run, 0, 0)
		local other = -swing
		local kneeLeft = math.max(0, math.cos(phase + 0.35))
		local kneeRight = math.max(0, -math.cos(phase + 0.35))
		local leftHip, rightHip = amplitude * swing + 7 * run, amplitude * other + 7 * run
		local leftKnee, rightKnee = -(9 * run + lift * kneeLeft), -(9 * run + lift * kneeRight)
		out[LH] = out[LH] * calm + Vector3.new(leftHip, 0, -3 * run)
		out[RH] = out[RH] * calm + Vector3.new(rightHip, 0, 3 * run)
		out[LK] = out[LK] * calm + Vector3.new(leftKnee, 0, 0)
		out[RK] = out[RK] * calm + Vector3.new(rightKnee, 0, 0)
		out[LA] = out[LA] * calm + Vector3.new(-(leftHip + leftKnee) * 0.4 * run, 0, 0)
		out[RA] = out[RA] * calm + Vector3.new(-(rightHip + rightKnee) * 0.4 * run, 0, 0)
	end
end

---------------------------------------------------------------------------------------------------
-- Couche 2 : clip
---------------------------------------------------------------------------------------------------
local function sampleTrack(track: { Key }, time: number, entry: Vector3): Vector3
	local first = track[1]
	if time <= first.Time then
		return if first.Time <= 0 then first.Value else entry:Lerp(first.Value, ease(first.Ease, time / first.Time))
	end
	for index = 2, #track do
		local key = track[index]
		if time <= key.Time then
			local previous = track[index - 1]
			return previous.Value:Lerp(key.Value, ease(key.Ease, (time - previous.Time) / (key.Time - previous.Time)))
		end
	end
	return track[#track].Value
end

local LEG = { [RH] = true, [RK] = true, [RA] = true, [LH] = true, [LK] = true, [LA] = true }

local function applyClip(self: Animator, now: number, out: Pose): boolean
	local playing = self._playing
	if not playing then
		return false
	end
	local clip = playing.Source.Clip
	local weight = 1
	if now >= playing.EndAt then
		weight = 1 - (now - playing.EndAt) / playing.FadeOut
		if weight <= 0 then
			self._playing = nil
			return false
		end
		weight = weight * weight * (3 - 2 * weight)
	end
	local elapsed = math.max(0, math.min(now, playing.EndAt) - playing.StartAt)
	local time: number
	local hitAt = playing.HitAt
	if hitAt and clip.Hit and hitAt > playing.StartAt then
		local lead = hitAt - playing.StartAt
		time = if elapsed < lead then elapsed / lead * clip.Hit else clip.Hit + (elapsed - lead) * playing.Rate
	else
		time = elapsed * playing.Rate
	end
	if clip.Loop then
		time %= clip.Length
	else
		time = math.min(time, clip.Length)
	end
	local fade = math.min(1, elapsed / playing.FadeIn)
	fade = fade * fade * (3 - 2 * fade)
	local entry = playing.Entry
	for index = 1, COUNT do
		local track = playing.Source.Tracks[index]
		local value: Vector3
		if track and not (clip.Legs == "Run" and LEG[index]) then
			value = sampleTrack(track, time, entry[index])
			if clip.Loop or track[1].Time <= 0 then
				value = entry[index]:Lerp(value, fade)
			end
			if index == ROOT and weight < 1 then
				value = Vector3.new((value.X + 180) % 360 - 180, (value.Y + 180) % 360 - 180, value.Z)
			end
		else
			value = entry[index]:Lerp(out[index], fade)
		end
		out[index] = if weight >= 1 then value else out[index]:Lerp(value, weight)
	end
	return clip.Air == true
end

---------------------------------------------------------------------------------------------------
-- Couche 3 : inclinaison, recul, regard
---------------------------------------------------------------------------------------------------
local function applyExtras(self: Animator, dt: number, motion: Motion, out: Pose)
	local leanTarget = Vector3.new(
		math.clamp(-motion.AccelForward * 0.11, -13, 13),
		0,
		math.clamp(-motion.AccelSide * 0.1 + motion.TurnRate * motion.Speed * 0.09, -15, 15)
	)
	self._lean = self._lean:Lerp(leanTarget, math.min(1, dt * 9))
	out[ROOT] += self._lean

	-- Ressort amorti
	local step = math.min(dt, 1 / 30)
	self._kickSpeed += (self._kick * -210 - self._kickSpeed * 17) * step
	self._kick += self._kickSpeed * step
	local kick = self._kick
	if math.abs(kick.X) + math.abs(kick.Y) + math.abs(kick.Z) > 0.05 then
		kick = Vector3.new(math.clamp(kick.X, -38, 38), math.clamp(kick.Y, -34, 34), math.clamp(kick.Z, -26, 26))
		out[WAIST] += kick
		out[NECK] += kick * 0.7
	end

	local look = if self._playing then 0 else math.clamp(math.deg(motion.LookYaw), -46, 46)
	self._neck += (look - self._neck) * math.min(1, dt * 8)
	out[NECK] += Vector3.new(0, self._neck * 0.8, 0)
	out[WAIST] += Vector3.new(0, self._neck * 0.2, 0)
end

---------------------------------------------------------------------------------------------------
-- Calcul et application
---------------------------------------------------------------------------------------------------
local function angles(v: Vector3): CFrame
	return CFrame.fromEulerAnglesYXZ(math.rad(v.X), math.rad(v.Y), math.rad(v.Z))
end

-- Sans coude, genou ou taille (R6), leur mouvement est reporté sur l'articulation voisine.
local function adapt(rig: RigMap.Rig, pose: Pose)
	if not rig.HasElbows then
		pose[RS] += Vector3.new(pose[RE].X * 0.5, 0, 0)
		pose[LS] += Vector3.new(pose[LE].X * 0.5, 0, 0)
		pose[RH] += Vector3.new(pose[RK].X * 0.42, 0, 0)
		pose[LH] += Vector3.new(pose[LK].X * 0.42, 0, 0)
		pose[RK], pose[LK] = ZERO, ZERO
	end
	if not rig.HasWaist then
		local bend = pose[WAIST] * 0.75
		pose[ROOT] += bend
		pose[RH] -= Vector3.new(bend.X, bend.Y, 0)
		pose[LH] -= Vector3.new(bend.X, bend.Y, 0)
		pose[NECK] += pose[WAIST] * 0.1
		pose[WAIST] = ZERO
	end
end

-- Hauteur du point le plus bas du corps, pour une racine placée à sa hauteur de repos.
local function lowestPoint(rig: RigMap.Rig, frames: { CFrame }): number
	local root, hipDrop = frames[ROOT], rig.HipHeight - rig.UpperLeg - rig.LowerLeg - rig.FootHeight
	local pelvis = rig.HipHeight
	local low = pelvis - rig.Thickness * 0.5
	local hipBase = pelvis + root:VectorToWorldSpace(Vector3.new(0, -hipDrop, 0)).Y
	for side = 0, 1 do
		local hip = root * frames[if side == 0 then RH else LH]
		local knee = hip * frames[if side == 0 then RK else LK]
		local kneeY = hipBase + hip:VectorToWorldSpace(DOWN).Y * rig.UpperLeg
		local ankleY = kneeY + knee:VectorToWorldSpace(DOWN).Y * rig.LowerLeg
		low = math.min(low, kneeY - rig.Thickness * 0.22, ankleY - rig.FootHeight)
	end
	local spine = root * frames[WAIST]
	local torso = rig.Height - rig.HipHeight
	local up = spine:VectorToWorldSpace(Vector3.yAxis).Y
	return math.min(low, pelvis + up * torso * 0.55 - rig.Thickness * 0.5, pelvis + up * torso * 0.85 - rig.Thickness * 0.45)
end

function ProceduralAnimator.Update(self: Animator, dt: number, now: number, motion: Motion)
	local pose = self._pose
	local target = table.create(COUNT, ZERO)
	locomotion(self, dt, motion, target)
	local floating = applyClip(self, now, target)
	for index = 1, COUNT do
		pose[index] = target[index]
	end

	local final = table.clone(pose)
	applyExtras(self, dt, motion, final)
	local rig = self.Rig
	adapt(rig, final)
	local frames = self._frames
	for index = 1, POS - 1 do
		frames[index] = angles(final[index])
	end

	-- Appui au sol
	local offset = final[POS] * self._scale
	local lift = 0
	if rig.Kind == "Humanoid" and not floating then
		local needed = -lowestPoint(rig, frames)
		local air = math.clamp(motion.Altitude / 3, 0, 1)
		lift = math.max(needed * (1 - air), needed - motion.Altitude)
	end
	self.Lift = lift
	frames[POS] = CFrame.new(offset.X, offset.Y + lift, offset.Z)
	if rig.Kind ~= "Humanoid" then
		-- Modèle sans squelette connu : tout le mouvement passe par le corps entier.
		local hop = math.abs(math.sin(self._phase)) * self._run * 0.5 * self._scale
		local waddle = CFrame.Angles(0, 0, math.rad(math.sin(self._phase) * 6 * self._run))
		local bend = final[WAIST]
		self.Body = CFrame.new(offset.X, offset.Y + hop, offset.Z) * frames[ROOT] * waddle * angles(Vector3.new(bend.X * 0.55, bend.Y * 0.6, bend.Z * 0.5))
	elseif not rig.Joints.Root then
		self.Body = frames[POS] * frames[ROOT]
	else
		self.Body = CFrame.identity
	end
end

-- Écrit les articulations. À appeler dans PreSimulation, après l'Animator de Roblox.
function ProceduralAnimator.Apply(self: Animator)
	local weight = self.Weight
	if weight <= 0 then
		return
	end
	local frames = self._frames
	for index = 1, POS - 1 do
		local joint = self.Rig.Joints[TARGET[JOINTS[index]]]
		if joint then
			local frame = if index == ROOT then frames[POS] * frames[ROOT] else frames[index]
			local transform = joint.Inverse * frame * joint.Basis
			joint.Item.Transform = if weight >= 1 then transform else joint.Item.Transform:Lerp(transform, weight)
		end
	end
	for _, extra in self.Rig.ExtraLegs do
		local swing = CFrame.Angles(math.rad(32 * math.sin(self._phase + extra.Phase) * self._run), 0, 0)
		extra.Joint.Item.Transform = extra.Joint.Inverse * swing * extra.Joint.Basis
	end
end

return ProceduralAnimator
