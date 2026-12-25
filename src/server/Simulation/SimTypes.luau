--!strict
-- Types internes de la simulation (aucune logique ici).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Combat3v3.Types)
local Rng = require(ReplicatedStorage.Combat3v3.Util.Rng)

export type Ability = {
	Id: string,
	Slot: number,
	Def: Types.AbilityDef,
	Element: string,
	Tags: { [string]: boolean },
	Kind: string,
	IsUltimate: boolean,
	IsMelee: boolean,
	IsArea: boolean,
	MinRange: number,
	MaxRange: number,
	Energy: number,
	ImpactAt: number, -- premier instant dangereux
	LastStepAt: number, -- fin de la partie active (début de la récupération)
	ExpectedPower: number,
	Radius: number,
	SafeDistance: number,
	Weight: number,
	ArmorLevel: number,
	ThreatKind: string,
	Reaction: string,
	Controls: boolean,
	HealPower: number,
	ShieldPower: number,
}

export type StatusInstance = {
	Id: string,
	Category: string,
	SourceId: number,
	SourceTeam: number,
	Until: number,
	Magnitude: number,
	Stacks: number,
	NextTick: number,
}

export type Mods = {
	Speed: number,
	Attack: number,
	DamageTaken: number,
	HealTaken: number,
	ActionSpeed: number,
	CannotMove: boolean,
	CannotAct: boolean,
	CannotCast: boolean,
	Unstoppable: boolean,
	Invulnerable: boolean,
	Stealth: boolean,
}

export type Shield = { Amount: number, Until: number, SourceId: number }

export type Action = {
	Id: number,
	Ability: Ability,
	TargetId: number,
	Clock: number,
	Rate: number,
	NextStep: number,
	Aim: vector,
	AimYaw: number,
	Connected: boolean,
	Hits: number,
	Counter: boolean,
	ThreatId: number,
	Buffed: boolean, -- l'attaquant était amélioré par un allié au lancement
	Holding: boolean, -- figée par un duel de puissance
	Data: { [string]: any },
}

export type Motion = {
	Kind: string, -- "Dash" | "Leap" | "Dodge" | "Move"
	From: vector,
	Dir: vector,
	Distance: number,
	Speed: number,
	Traveled: number,
	Elapsed: number,
	Duration: number,
	Height: number,
	TargetId: number,
	StopAt: number,
	Homing: boolean,
	Air: boolean,
	Through: boolean,
	Width: number,
	Hit: Types.HitSpec?,
	HitSet: { [number]: boolean },
	Clash: number,
	ActionId: number,
	To: vector,
}

export type Move = {
	Mode: string, -- "Hold" | "Point" | "Fighter" | "Behind" | "Orbit" | "Interpose"
	Id: number,
	AllyId: number,
	Point: vector,
	Distance: number,
	Speed: number, -- facteur de la vitesse du mob
	Side: number,
	Curve: number,
}

export type Goal = {
	Kind: string,
	TargetId: number,
	AllyId: number,
	Ability: Ability?,
	Aim: vector?,
	Since: number,
	Until: number,
	Score: number,
	ThreatId: number,
}

export type Planned = { Kind: string, At: number, ThreatId: number, Ability: Ability?, TargetId: number }

export type Brain = {
	NextThink: number,
	Goal: Goal,
	TargetId: number,
	TargetSince: number,
	Noticed: { [number]: number }, -- menace -> instant où elle est perçue
	Handled: { [number]: boolean },
	Planned: Planned?,
	Fatigue: number,
	LastAttackAt: number,
	LastSlot: number,
	Uses: { [number]: number }, -- dernière utilisation par capacité
	Side: number,
	SideUntil: number,
	OrbitDrift: number,
	UltReadyAt: number,
	RetreatUntil: number,
	GuardUntil: number,
	LastPos: vector,
	StuckFor: number,
	Grudge: { [number]: number },
	ChainCount: number,
	OpeningStyle: string,
}

export type ComboState = {
	Count: number,
	Juggle: number,
	LastHitAt: number,
	StartedAt: number,
	Damage: number,
	Contributors: { [number]: number }, -- attaquant -> dernier coup
	LastDirs: { [number]: vector },
	Team: boolean,
}

export type Fighter = {
	Id: number,
	Team: number,
	Slot: number,
	Setup: Types.FighterSetup,
	Name: string,
	Roles: { string },
	Role: string,
	RoleSet: { [string]: boolean },
	Element: string,
	Skill: number,
	Traits: { [string]: number },
	Weights: { [string]: number },
	LowHealthAggression: number,
	IsolationBonus: number,
	ClusterBonus: number,
	PreferredRange: number,
	SafeDistance: number,
	Fragility: number,

	MaxHealth: number,
	Health: number,
	Attack: number,
	Defense: number,
	BaseSpeed: number,
	CritChance: number,
	CritDamage: number,
	Weight: number,
	Radius: number,
	Height: number,
	Energy: number,
	Ultimate: number,
	MaxPoise: number,
	Poise: number,
	PoiseRegenAt: number,
	Guard: number,
	Shields: { Shield },

	Pos: vector,
	Vel: vector,
	Yaw: number,
	Knock: vector,
	Vy: number,
	Airborne: boolean,
	Float: number,
	Slamming: boolean,
	KnockTeam: number, -- équipe à l'origine de la projection en cours
	KnockBy: number,
	WallSlammed: boolean,

	State: string,
	StateSince: number,
	StateUntil: number,
	Alive: boolean,
	Untargetable: boolean,
	InvulnerableUntil: number,
	DodgeAt: number,
	GuardSince: number,
	CounterUntil: number,

	Action: Action?,
	Motion: Motion?,
	Move: Move,
	FaceId: number,
	FacePoint: vector?,

	Abilities: { Ability },
	Cooldowns: { [number]: number },
	MobilityReadyAt: number,
	StepReadyAt: number,
	Mobility: { Style: string, Distance: number, Duration: number, Cooldown: number },
	Passives: { { Id: string, Def: Types.PassiveDef, ReadyAt: number, Used: boolean, Count: number } },

	Statuses: { StatusInstance },
	Mods: Mods,
	ControlCount: number,
	ControlResetAt: number,
	DisabledTime: number,
	BurstReadyAt: number,
	SynergyAt: { [string]: number }, -- dernière synergie subie, par type
	HealFatigue: number,

	Combo: ComboState,
	Brain: Brain,
	PendingDeath: { By: number }?,
	Record: { [string]: number },
}

export type Threat = {
	Id: number,
	Team: number,
	SourceId: number,
	TargetId: number,
	Kind: string, -- "Melee" | "Charge" | "Projectile" | "Area" | "Barrage"
	Pos: vector,
	Radius: number,
	ImpactAt: number,
	Power: number,
	Unblockable: boolean,
	Expires: number,
}

export type Projectile = {
	Id: number,
	OwnerId: number,
	Team: number,
	Ability: Ability,
	Step: Types.Step,
	StepIndex: number,
	Pos: vector,
	Dir: vector,
	Speed: number,
	Radius: number,
	Until: number,
	Homing: number,
	TargetId: number,
	HitSet: { [number]: boolean },
	Power: number, -- multiplicateur (réduit après un duel ou une collision)
	Jumps: number,
	ThreatId: number,
	Frozen: boolean,
	Buffed: boolean,
}

export type Zone = {
	Id: number,
	OwnerId: number,
	Team: number,
	Ability: Ability,
	Step: Types.Step,
	Pos: vector,
	Radius: number,
	Until: number,
	NextTick: number,
}

export type PendingArea = {
	OwnerId: number,
	Team: number,
	Ability: Ability,
	Step: Types.Step,
	Pos: vector,
	Radius: number,
	At: number,
	Buffed: boolean,
	ActionId: number,
}

export type Struggle = {
	Id: number,
	A: Projectile,
	B: Projectile,
	Pos: vector,
	Until: number,
	Balance: number,
}

export type Opening = {
	TargetId: number,
	Kind: string,
	SourceId: number,
	Until: number,
}

export type Team = {
	Id: number,
	Members: { Fighter },
	Openings: { [number]: Opening },
	UltimateLockUntil: number,
	FocusId: number,
	FocusUntil: number,
	Peel: { [number]: { By: number, Until: number, AllyId: number } }, -- ennemi -> protecteur
}

export type Event = { K: string, T: number, [string]: any }

export type Sim = {
	Now: number,
	Tick: number,
	Dt: number,
	Rng: Rng.Rng,
	Arena: any,
	Fighters: { Fighter },
	Teams: { Team },
	Projectiles: { Projectile },
	Zones: { Zone },
	Pending: { PendingArea },
	Struggles: { Struggle },
	Threats: { [number]: Threat },
	Events: { Event },
	NextId: number,
	Phase: string,
	FightStart: number,
	PhaseUntil: number,
	Scale: number,
	Overtime: number,
	Result: Types.BattleResult?,
	Trigger: (sim: Sim, trigger: string, f: Fighter, info: { [string]: any }) -> (),
	Moments: { [string]: any },
	Counters: { [string]: number },
}

return {}
