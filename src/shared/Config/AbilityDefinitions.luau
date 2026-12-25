--!nonstrict
--[[
	Capacités. Pour en ajouter une : copie un bloc, change son nom, puis cite ce nom
	dans la liste Abilities d'un mob. Aucun autre fichier n'est à modifier.

	Chronologie : tous les "At" sont comptés depuis le début de l'action.
	  Windup   = préparation visible (c'est là que l'adversaire peut réagir ou interrompre)
	  Duration = durée totale, récupération comprise (fenêtre de punition)
	  Armor    = ce que l'action encaisse sans être interrompue :
	             None (rien) < Light (petits coups) < Heavy (tout sauf projections/contrôles durs) < Full

	Étapes disponibles (champ Do) :
	  Strike      coup au contact                Dash    ruée (peut toucher sur son passage)
	  Projectile  projectile(s)                  Blink   téléportation
	  Area        explosion immédiate ou annoncée  Leap    bond
	  Zone        zone persistante               Beam    rayon instantané
	  Chain       éclair qui rebondit            Barrage enchaînement de frappes téléportées
	  Heal / Shield / Status / Energy            soutien
]]
local Types = require(script.Parent.Parent.Types)

local AbilityDefinitions: { [string]: Types.AbilityDef } = {}

---------------------------------------------------------------------------------------------------
-- GORATH · Tank · Terre
---------------------------------------------------------------------------------------------------
AbilityDefinitions.GraniteFists = {
	Name = "Poings de granit",
	Kind = "Basic", Element = "Inherit", Target = "Enemy",
	Range = { 0, 9 }, Cooldown = 0.9, Windup = 0.3, Duration = 1.15, Armor = "Light",
	Track = { From = 0, To = 0.7, Speed = 30, StopAt = 5.4 },
	Steps = {
		{ At = 0.3, Do = "Strike", Range = 8.5, Arc = 130, MaxTargets = 2,
			Hit = { Power = 0.56, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.74, Do = "Strike", Range = 9, Arc = 130, MaxTargets = 2,
			Hit = { Power = 0.82, Weight = "Medium", Reaction = "Stagger" } },
	},
	Clips = { { Clip = "PunchRight", At = 0, Hit = 0.3 }, { Clip = "PunchLeft", At = 0.42, Hit = 0.74 } },
	Tags = { "Melee" }, CancelInto = { "Launcher" },
	AI = { Weight = 0.9 },
}

AbilityDefinitions.TitanUppercut = {
	Name = "Uppercut du titan",
	Kind = "Heavy", Element = "Inherit", Target = "Enemy",
	Range = { 0, 9 }, Cooldown = 8, Energy = 15, Windup = 0.5, Duration = 1.1, Armor = "Heavy",
	Track = { From = 0, To = 0.42, Speed = 28, StopAt = 5 }, LockAim = 0.42,
	Steps = {
		{ At = 0.5, Do = "Strike", Range = 9, Arc = 110, MaxTargets = 2, Clash = 1.15,
			Hit = { Power = 0.95, Weight = "Heavy", Reaction = "Launch", Lift = 54, Force = 9 } },
	},
	Clips = { { Clip = "Uppercut", At = 0, Hit = 0.5 } },
	Tags = { "Melee", "Heavy", "Launcher", "Setup" },
	AI = { Weight = 1.05 },
}

AbilityDefinitions.ColossusCharge = {
	Name = "Charge du colosse",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 11, 38 }, Cooldown = 11, Energy = 20, Windup = 0.42, Duration = 1.35, Armor = "Heavy",
	LockAim = 0.4,
	Steps = {
		{ At = 0.42, Do = "Dash", Mode = "ToTarget", Speed = 88, Distance = 42, StopAt = 4.6, Width = 4.6, Clash = 1.2,
			Hit = { Power = 0.82, Weight = "Heavy", Reaction = "Knockback", Force = 68, Lift = 12, Direction = "Forward" } },
	},
	Clips = { { Clip = "ChargeReady", At = 0, Hit = 0.42 }, { Clip = "ShieldRush", At = 0.42, Loop = 1.0 } },
	Tags = { "Melee", "Heavy", "Engage", "Clash" },
	AI = { Weight = 1.05 },
}

AbilityDefinitions.Rampart = {
	Name = "Rempart vivant",
	Kind = "Defensive", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 15, Energy = 26, Windup = 0.25, Duration = 0.8, Armor = "Full",
	Steps = {
		{ At = 0.25, Do = "Status", Who = "Self", Statuses = {
			{ Id = "Guardian", Duration = 4.5 }, { Id = "DefenseUp", Duration = 4.5, Magnitude = 0.2 } } },
		{ At = 0.25, Do = "Shield", Who = "Allies", Radius = 22, Power = 1.5, Duration = 5 },
	},
	Clips = { { Clip = "GuardStance", At = 0, Hit = 0.25 } },
	Tags = { "Protect", "Shield" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.WarRoar = {
	Name = "Rugissement de guerre",
	Kind = "Active", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 12, Energy = 22, Windup = 0.4, Duration = 1.0, Armor = "Heavy",
	Conditions = { EnemiesWithin = { Radius = 19, Count = 1 }, SelfHealthAbove = 0.3 },
	Steps = {
		{ At = 0.4, Do = "Status", Who = "Enemies", Radius = 20, Statuses = {
			{ Id = "Taunt", Duration = 2.8 }, { Id = "Weaken", Duration = 4, Magnitude = 0.2 } } },
	},
	Clips = { { Clip = "Roar", At = 0, Hit = 0.4 } },
	Tags = { "Taunt", "Protect" },
	AI = { Weight = 0.95 },
}

AbilityDefinitions.TelluricJudgement = {
	Name = "Jugement tellurique",
	Kind = "Ultimate", Element = "Inherit", Target = "Enemy",
	Range = { 0, 42 }, Cooldown = 1, Windup = 0.6, Duration = 2.25, Armor = "Heavy",
	Steps = {
		{ At = 0.6, Do = "Leap", Mode = "ToTarget", Duration = 0.78, Height = 27, StopAt = 3 },
		{ At = 1.38, Do = "Area", Center = "Self", Radius = 19, Visual = "Quake",
			Hit = { Power = 2.8, Weight = "Ultimate", Reaction = "Launch", Lift = 58, Force = 22,
				Statuses = { { Id = "Slow", Duration = 3, Magnitude = 0.4 } } } },
		{ At = 1.4, Do = "Zone", Center = "Self", Radius = 16, Duration = 3.6, Every = 0.7, Visual = "Cracks",
			Enemy = { Power = 0.1, Statuses = { { Id = "Slow", Duration = 0.9, Magnitude = 0.3 } } } },
	},
	Clips = { { Clip = "UltimateCharge", At = 0, Hit = 0.6 }, { Clip = "LeapSmash", At = 0.6, Hit = 1.38 } },
	Tags = { "Melee", "AoE", "Ultimate", "Launcher", "Setup" },
	AI = { Weight = 1.25, MinTargets = 1 },
}

---------------------------------------------------------------------------------------------------
-- KAIEN · Attaquant · Vent
---------------------------------------------------------------------------------------------------
AbilityDefinitions.BladeDance = {
	Name = "Danse des lames",
	Kind = "Basic", Element = "Inherit", Target = "Enemy",
	Range = { 0, 11 }, Cooldown = 0.55, Windup = 0.15, Duration = 1.3, Armor = "None",
	Track = { From = 0, To = 0.92, Speed = 48, StopAt = 4.7 },
	Steps = {
		{ At = 0.15, Do = "Strike", Range = 7.8, Arc = 130, MaxTargets = 2,
			Hit = { Power = 0.31, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.37, Do = "Strike", Range = 7.8, Arc = 130, MaxTargets = 2,
			Hit = { Power = 0.31, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.62, Do = "Strike", Range = 8, Arc = 150, MaxTargets = 3,
			Hit = { Power = 0.38, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.96, Do = "Strike", Range = 8.4, Arc = 120, MaxTargets = 2,
			Hit = { Power = 0.72, Weight = "Medium", Reaction = "Knockback", Force = 40 } },
	},
	Clips = {
		{ Clip = "SlashA", At = 0, Hit = 0.15 }, { Clip = "SlashB", At = 0.24, Hit = 0.37 },
		{ Clip = "SlashC", At = 0.46, Hit = 0.62 }, { Clip = "SlashHeavy", At = 0.72, Hit = 0.96 },
	},
	Tags = { "Melee" }, CancelInto = { "Launcher", "AirFollowUp" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.RisingBlade = {
	Name = "Lame ascendante",
	Kind = "Heavy", Element = "Inherit", Target = "Enemy",
	Range = { 0, 10 }, Cooldown = 7.5, Energy = 15, Windup = 0.36, Duration = 0.85, Armor = "Light",
	Track = { From = 0, To = 0.32, Speed = 50, StopAt = 4.6 }, LockAim = 0.3,
	Steps = {
		{ At = 0.36, Do = "Strike", Range = 8.4, Arc = 120, MaxTargets = 2,
			Hit = { Power = 0.85, Weight = "Heavy", Reaction = "Launch", Lift = 52, Force = 6 } },
	},
	Clips = { { Clip = "SlashUp", At = 0, Hit = 0.36 } },
	Tags = { "Melee", "Heavy", "Launcher", "Setup" }, CancelInto = { "AirFollowUp" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.WindCrescent = {
	Name = "Croissant de vent",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 9, 40 }, Cooldown = 6.5, Energy = 18, Windup = 0.34, Duration = 0.8, Armor = "None",
	LockAim = 0.3,
	Steps = {
		{ At = 0.34, Do = "Projectile", Speed = 92, Radius = 2.8, Life = 0.6, Pierce = true, Clash = 1.1, Visual = "Crescent",
			Hit = { Power = 0.8, Weight = "Medium", Reaction = "Stagger" } },
	},
	Clips = { { Clip = "SlashWide", At = 0, Hit = 0.34 } },
	Tags = { "Ranged" },
	AI = { Weight = 0.85 },
}

AbilityDefinitions.SkyfallStrike = {
	Name = "Frappe céleste",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 0, 32 }, Cooldown = 5, Energy = 10, Windup = 0.08, Duration = 0.95, Armor = "Light",
	Conditions = { TargetAirborne = true },
	Steps = {
		{ At = 0.08, Do = "Leap", Mode = "ToTargetAir", Duration = 0.27, StopAt = 3.4 },
		{ At = 0.38, Do = "Strike", Range = 10, Arc = 360, MaxTargets = 1, Air = true,
			Hit = { Power = 1.12, Weight = "Heavy", Reaction = "Slam" } },
	},
	Clips = { { Clip = "AirSlam", At = 0, Hit = 0.38 } },
	Tags = { "Melee", "Heavy", "AirFollowUp" },
	AI = { Weight = 1.45 },
}

AbilityDefinitions.FlashDraw = {
	Name = "Iaido éclair",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 8, 31 }, Cooldown = 9, Energy = 24, Windup = 0.38, Duration = 1.0, Armor = "Light",
	LockAim = 0.34,
	Steps = {
		{ At = 0.38, Do = "Dash", Mode = "Through", Speed = 132, Distance = 36, Width = 3.6, IFrames = 0.2, Clash = 1.15,
			Hit = { Power = 1.15, Weight = "Heavy", Reaction = "Stagger" } },
	},
	Clips = { { Clip = "IaiReady", At = 0, Hit = 0.38 }, { Clip = "IaiSlash", At = 0.38, Hit = 0.5 } },
	Tags = { "Melee", "Heavy", "Engage", "Clash" },
	AI = { Weight = 1.05 },
}

AbilityDefinitions.ThousandCuts = {
	Name = "Mille coupures du zénith",
	Kind = "Ultimate", Element = "Inherit", Target = "Enemy",
	Range = { 0, 30 }, Cooldown = 1, Windup = 0.62, Duration = 2.75, Armor = "Heavy",
	Steps = {
		{ At = 0.62, Do = "Barrage", Mode = "Around", Count = 9, Interval = 0.13, Radius = 5.2,
			Hit = { Power = 0.33, Weight = "Light", Reaction = "Flinch" },
			Final = { Power = 1.25, Weight = "Ultimate", Reaction = "Knockback", Force = 80, Lift = 28 } },
	},
	Clips = { { Clip = "UltimateCharge", At = 0, Hit = 0.62 }, { Clip = "Flurry", At = 0.62, Loop = 1.78 }, { Clip = "SlashHeavy", At = 1.78, Hit = 2.05 } },
	Tags = { "Melee", "Ultimate" },
	AI = { Weight = 1.2 },
}

---------------------------------------------------------------------------------------------------
-- SÉRAPHINE · Soigneuse · Lumière
---------------------------------------------------------------------------------------------------
AbilityDefinitions.HolySpark = {
	Name = "Étincelle sacrée",
	Kind = "Basic", Element = "Inherit", Target = "Enemy",
	Range = { 5, 40 }, Cooldown = 1.2, Windup = 0.32, Duration = 0.7, Armor = "None",
	Steps = {
		{ At = 0.32, Do = "Projectile", Speed = 64, Radius = 1.4, Life = 1.1, Homing = 2.6, Visual = "Orb",
			Hit = { Power = 0.52, Weight = "Light", Reaction = "Flinch" } },
	},
	Clips = { { Clip = "CastQuick", At = 0, Hit = 0.32 } },
	Tags = { "Ranged" },
	AI = { Weight = 0.7 },
}

AbilityDefinitions.Prayer = {
	Name = "Prière",
	Kind = "Active", Element = "Inherit", Target = "Ally",
	Range = { 0, 38 }, Cooldown = 4.6, Energy = 20, Windup = 0.5, Duration = 0.9, Armor = "None",
	Steps = { { At = 0.5, Do = "Heal", Who = "Target", Power = 2.0 } },
	Clips = { { Clip = "CastHeal", At = 0, Hit = 0.5 } },
	Tags = { "Heal" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.Aegis = {
	Name = "Égide",
	Kind = "Defensive", Element = "Inherit", Target = "Ally",
	Range = { 0, 38 }, Cooldown = 9.5, Energy = 18, Windup = 0.18, Duration = 0.55, Armor = "None",
	Steps = { { At = 0.18, Do = "Shield", Who = "Target", Power = 1.9, Duration = 4 } },
	Clips = { { Clip = "CastQuick", At = 0, Hit = 0.18 } },
	Tags = { "Shield", "Save" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.Sanctuary = {
	Name = "Sanctuaire",
	Kind = "Active", Element = "Inherit", Target = "Ally",
	Range = { 0, 32 }, Cooldown = 16, Energy = 32, Windup = 0.6, Duration = 1.0, Armor = "None",
	Steps = {
		{ At = 0.6, Do = "Zone", Center = "Target", Radius = 11, Duration = 5, Every = 0.7, Visual = "Sanctuary",
			Ally = { Heal = 0.36 } },
	},
	Clips = { { Clip = "CastGround", At = 0, Hit = 0.6 } },
	Tags = { "Heal", "ZoneHeal" },
	AI = { Weight = 0.95 },
}

AbilityDefinitions.DawnRay = {
	Name = "Rayon de l'aube",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 6, 40 }, Cooldown = 10, Energy = 20, Windup = 0.6, Duration = 1.05, Armor = "None",
	LockAim = 0.45,
	Steps = {
		{ At = 0.6, Do = "Beam", Length = 46, Width = 3, Visual = "Ray",
			Hit = { Power = 0.95, Weight = "Heavy", Reaction = "Stagger",
				Statuses = { { Id = "Weaken", Duration = 3, Magnitude = 0.15 } } } },
	},
	Clips = { { Clip = "CastHeavy", At = 0, Hit = 0.6 } },
	Tags = { "Ranged", "Heavy" },
	AI = { Weight = 0.85, SafeDistance = 10 },
}

AbilityDefinitions.Repulse = {
	Name = "Répulsion",
	Kind = "Defensive", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 10, Energy = 14, Windup = 0.2, Duration = 0.6, Armor = "Light",
	Conditions = { EnemiesWithin = { Radius = 9.5, Count = 1 } },
	Steps = {
		{ At = 0.2, Do = "Area", Center = "Self", Radius = 11, Visual = "Nova",
			Hit = { Power = 0.45, Weight = "Medium", Reaction = "Knockback", Force = 60 } },
	},
	Clips = { { Clip = "CastBurst", At = 0, Hit = 0.2 } },
	Tags = { "Peel" },
	AI = { Weight = 1.1 },
}

AbilityDefinitions.EternalDawn = {
	Name = "Aube éternelle",
	Kind = "Ultimate", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 1, Windup = 0.95, Duration = 1.9, Armor = "Heavy",
	Steps = {
		{ At = 0.95, Do = "Heal", Who = "Allies", Radius = 90, Power = 2.9, Cleanse = true },
		{ At = 0.95, Do = "Status", Who = "Allies", Radius = 90, Statuses = { { Id = "Regen", Duration = 5 } } },
		{ At = 0.95, Do = "Area", Center = "Self", Radius = 14, Visual = "Dawn",
			Hit = { Power = 0.9, Weight = "Heavy", Reaction = "Knockback", Force = 58 } },
	},
	Clips = { { Clip = "UltimateCharge", At = 0, Hit = 0.95 }, { Clip = "CastBurst", At = 0.8, Hit = 0.95 } },
	Tags = { "Ultimate", "Heal", "GroupHeal" },
	AI = { Weight = 1.2 },
}

---------------------------------------------------------------------------------------------------
-- NYX · Assassin · Ombre
---------------------------------------------------------------------------------------------------
AbilityDefinitions.Lacerate = {
	Name = "Lacération",
	Kind = "Basic", Element = "Inherit", Target = "Enemy",
	Range = { 0, 10 }, Cooldown = 0.5, Windup = 0.11, Duration = 0.8, Armor = "None",
	Track = { From = 0, To = 0.44, Speed = 58, StopAt = 4.3 },
	Steps = {
		{ At = 0.11, Do = "Strike", Range = 7.2, Arc = 120, MaxTargets = 1,
			Hit = { Power = 0.33, Weight = "Light", Reaction = "Flinch", Backstab = 1.35 } },
		{ At = 0.27, Do = "Strike", Range = 7.2, Arc = 120, MaxTargets = 1,
			Hit = { Power = 0.33, Weight = "Light", Reaction = "Flinch", Backstab = 1.35 } },
		{ At = 0.47, Do = "Strike", Range = 7.6, Arc = 130, MaxTargets = 2,
			Hit = { Power = 0.5, Weight = "Medium", Reaction = "Flinch", Backstab = 1.35,
				Statuses = { { Id = "Bleed", Duration = 2.5 } } } },
	},
	Clips = { { Clip = "StabA", At = 0, Hit = 0.11 }, { Clip = "StabB", At = 0.17, Hit = 0.27 }, { Clip = "SlashB", At = 0.33, Hit = 0.47 } },
	Tags = { "Melee", "Backstab" }, CancelInto = { "Finisher" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.NightFang = {
	Name = "Croc nocturne",
	Kind = "Heavy", Element = "Inherit", Target = "Enemy",
	Range = { 0, 11 }, Cooldown = 6, Energy = 16, Windup = 0.32, Duration = 0.8, Armor = "None",
	Track = { From = 0, To = 0.28, Speed = 60, StopAt = 4.3 }, LockAim = 0.26,
	Steps = {
		{ At = 0.32, Do = "Strike", Range = 7.8, Arc = 90, MaxTargets = 1,
			Hit = { Power = 1.08, Weight = "Heavy", Reaction = "Stagger", Backstab = 1.4, Execute = 0.5 } },
	},
	Clips = { { Clip = "Thrust", At = 0, Hit = 0.32 } },
	Tags = { "Melee", "Heavy", "Backstab", "Finisher" },
	AI = { Weight = 1.05 },
}

AbilityDefinitions.ShadowStep = {
	Name = "Pas de l'ombre",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 7, 36 }, Cooldown = 8, Energy = 22, Windup = 0.22, Duration = 0.88, Armor = "None",
	Steps = {
		{ At = 0.22, Do = "Blink", Mode = "Behind", Distance = 4.6 },
		{ At = 0.42, Do = "Strike", Range = 8, Arc = 150, MaxTargets = 1,
			Hit = { Power = 0.92, Weight = "Heavy", Reaction = "Stagger", Backstab = 1.45,
				Statuses = { { Id = "Bleed", Duration = 3 } } } },
	},
	Clips = { { Clip = "Vanish", At = 0, Hit = 0.22 }, { Clip = "SlashHeavy", At = 0.24, Hit = 0.42 } },
	Tags = { "Melee", "Engage", "Backstab" }, CancelInto = { "Finisher" },
	AI = { Weight = 1.15 },
}

AbilityDefinitions.KunaiFan = {
	Name = "Éventail de kunai",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 8, 32 }, Cooldown = 6.5, Energy = 14, Windup = 0.24, Duration = 0.6, Armor = "None",
	Steps = {
		{ At = 0.24, Do = "Projectile", Count = 5, Spread = 30, Speed = 105, Radius = 1.1, Life = 0.42, Visual = "Kunai",
			Hit = { Power = 0.3, Weight = "Light", Reaction = "Flinch", Statuses = { { Id = "Bleed", Duration = 2 } } } },
	},
	Clips = { { Clip = "Throw", At = 0, Hit = 0.24 } },
	Tags = { "Ranged" },
	AI = { Weight = 0.8 },
}

AbilityDefinitions.SmokeVeil = {
	Name = "Voile de fumée",
	Kind = "Defensive", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 14, Energy = 18, Windup = 0.08, Duration = 0.5, Armor = "Light",
	Conditions = { EnemiesWithin = { Radius = 14, Count = 1 } },
	Steps = {
		{ At = 0.08, Do = "Status", Who = "Self", Statuses = { { Id = "Stealth", Duration = 1.7 } }, Fx = "Smoke" },
		{ At = 0.1, Do = "Dash", Mode = "Away", Speed = 76, Distance = 19, IFrames = 0.3 },
	},
	Clips = { { Clip = "Vanish", At = 0, Hit = 0.08 } },
	Tags = { "Escape" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.EclipseDance = {
	Name = "Danse de l'éclipse",
	Kind = "Ultimate", Element = "Inherit", Target = "Enemy",
	Range = { 0, 42 }, Cooldown = 1, Windup = 0.5, Duration = 2.6, Armor = "Heavy",
	Steps = {
		{ At = 0.5, Do = "Barrage", Mode = "EachEnemy", Count = 6, Interval = 0.22, Radius = 4.8,
			Hit = { Power = 0.52, Weight = "Medium", Reaction = "Stagger" },
			Final = { Power = 1.55, Weight = "Ultimate", Reaction = "Knockback", Force = 62, Lift = 20, Execute = 0.4 } },
	},
	Clips = { { Clip = "UltimateCharge", At = 0, Hit = 0.5 }, { Clip = "Flurry", At = 0.5, Loop = 1.82 }, { Clip = "Thrust", At = 1.82, Hit = 2.04 } },
	Tags = { "Melee", "Ultimate" },
	AI = { Weight = 1.2 },
}

---------------------------------------------------------------------------------------------------
-- IGNIS · Mage · Feu
---------------------------------------------------------------------------------------------------
AbilityDefinitions.FireBolt = {
	Name = "Trait de feu",
	Kind = "Basic", Element = "Inherit", Target = "Enemy",
	Range = { 5, 42 }, Cooldown = 0.95, Windup = 0.28, Duration = 0.62, Armor = "None",
	Steps = {
		{ At = 0.28, Do = "Projectile", Speed = 78, Radius = 1.3, Life = 0.8, Homing = 1.3, Visual = "Bolt",
			Hit = { Power = 0.54, Weight = "Light", Reaction = "Flinch",
				Statuses = { { Id = "Burn", Duration = 1.8, Chance = 0.5 } } } },
	},
	Clips = { { Clip = "CastQuick", At = 0, Hit = 0.28 } },
	Tags = { "Ranged" },
	AI = { Weight = 0.85 },
}

AbilityDefinitions.Fireball = {
	Name = "Boule de feu",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 9, 44 }, Cooldown = 5.5, Energy = 20, Windup = 0.58, Duration = 1.0, Armor = "None",
	Steps = {
		{ At = 0.58, Do = "Projectile", Speed = 62, Radius = 2.2, Life = 1.0, Homing = 0.7, Clash = 1.2, Visual = "Fireball",
			Hit = { Power = 0.85, Weight = "Heavy", Reaction = "Knockback", Force = 34, Lift = 14,
				Statuses = { { Id = "Burn", Duration = 3 } } },
			Explode = { Radius = 8, Hit = { Power = 0.55, Weight = "Medium", Reaction = "Stagger",
				Statuses = { { Id = "Burn", Duration = 3 } } } } },
	},
	Clips = { { Clip = "CastHeavy", At = 0, Hit = 0.58 } },
	Tags = { "Ranged", "Heavy", "AoE" },
	AI = { Weight = 1.05, SafeDistance = 9 },
}

AbilityDefinitions.MeteorRain = {
	Name = "Pluie de météores",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 8, 48 }, Cooldown = 14, Energy = 36, Windup = 0.75, Duration = 1.4, Armor = "Light",
	Steps = {
		{ At = 0.75, Do = "Area", Center = "Aim", Radius = 8, Delay = 0.95, Count = 4, Interval = 0.24, Scatter = 7.5, Visual = "Meteor",
			Hit = { Power = 0.8, Weight = "Heavy", Reaction = "Knockback", Force = 32, Lift = 22,
				Statuses = { { Id = "Burn", Duration = 3 } } } },
	},
	Clips = { { Clip = "CastChannel", At = 0, Hit = 0.75 } },
	Tags = { "Ranged", "AoE", "Zoning" },
	AI = { Weight = 1.05, SafeDistance = 13, MinTargets = 1 },
}

AbilityDefinitions.FlameRing = {
	Name = "Cercle de flammes",
	Kind = "Defensive", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 13, Energy = 22, Windup = 0.3, Duration = 0.75, Armor = "Light",
	Conditions = { EnemiesWithin = { Radius = 9.5, Count = 1 } },
	Steps = {
		{ At = 0.3, Do = "Area", Center = "Self", Radius = 10, Visual = "Nova",
			Hit = { Power = 0.4, Weight = "Medium", Reaction = "Knockback", Force = 46 } },
		{ At = 0.32, Do = "Zone", Center = "Self", Radius = 9.5, Duration = 3.6, Every = 0.5, Visual = "Flames",
			Enemy = { Power = 0.13, Statuses = { { Id = "Burn", Duration = 1.6 } } } },
	},
	Clips = { { Clip = "CastBurst", At = 0, Hit = 0.3 } },
	Tags = { "Peel", "Zoning" },
	AI = { Weight = 1.05 },
}

AbilityDefinitions.EmberLeap = {
	Name = "Saut de braise",
	Kind = "Movement", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 9, Energy = 12, Windup = 0.1, Duration = 0.6, Armor = "Light",
	Conditions = { EnemiesWithin = { Radius = 11, Count = 1 } },
	Steps = {
		{ At = 0.1, Do = "Area", Center = "Self", Radius = 7.5, Visual = "Nova",
			Hit = { Power = 0.35, Weight = "Medium", Reaction = "Stagger" } },
		{ At = 0.1, Do = "Dash", Mode = "Away", Speed = 72, Distance = 20, IFrames = 0.25, Height = 5 },
	},
	Clips = { { Clip = "Backflip", At = 0, Hit = 0.1 } },
	Tags = { "Escape", "Peel" },
	AI = { Weight = 1.05 },
}

AbilityDefinitions.BlackSun = {
	Name = "Soleil noir",
	Kind = "Ultimate", Element = "Inherit", Target = "Enemy",
	Range = { 6, 70 }, Cooldown = 1, Windup = 1.25, Duration = 2.2, Armor = "Heavy",
	Steps = {
		{ At = 1.25, Do = "Projectile", Speed = 42, Radius = 4.4, Life = 2.0, Homing = 0.8, Clash = 1.5, Visual = "BlackSun", Size = 9,
			Hit = { Power = 1.0, Weight = "Ultimate", Reaction = "Launch", Lift = 40, Force = 20 },
			Explode = { Radius = 16, Hit = { Power = 2.0, Weight = "Ultimate", Reaction = "Launch", Lift = 52, Force = 30,
				Statuses = { { Id = "Burn", Duration = 4 } } } } },
	},
	Clips = { { Clip = "UltimateCharge", At = 0, Hit = 1.1 }, { Clip = "CastHeavy", At = 0.85, Hit = 1.25 } },
	Tags = { "Ranged", "AoE", "Ultimate" },
	AI = { Weight = 1.25, SafeDistance = 13 },
}

---------------------------------------------------------------------------------------------------
-- LYRA · Support · Arcane
---------------------------------------------------------------------------------------------------
AbilityDefinitions.AstralShard = {
	Name = "Éclat astral",
	Kind = "Basic", Element = "Inherit", Target = "Enemy",
	Range = { 5, 38 }, Cooldown = 1.1, Windup = 0.28, Duration = 0.7, Armor = "None",
	Steps = {
		{ At = 0.28, Do = "Projectile", Count = 2, Interval = 0.12, Speed = 72, Radius = 1.2, Life = 0.85, Homing = 2.2, Visual = "Shard",
			Hit = { Power = 0.33, Weight = "Light", Reaction = "Flinch" } },
	},
	Clips = { { Clip = "CastQuick", At = 0, Hit = 0.28 } },
	Tags = { "Ranged" },
	AI = { Weight = 0.75 },
}

AbilityDefinitions.AstralBlessing = {
	Name = "Bénédiction astrale",
	Kind = "Active", Element = "Inherit", Target = "Ally",
	Range = { 0, 36 }, Cooldown = 12, Energy = 26, Windup = 0.4, Duration = 0.8, Armor = "None",
	Steps = {
		{ At = 0.4, Do = "Status", Who = "Allies", Radius = 22, Center = "Target", Statuses = {
			{ Id = "AttackUp", Duration = 6, Magnitude = 0.22 }, { Id = "Haste", Duration = 6, Magnitude = 0.22 } } },
	},
	Clips = { { Clip = "CastHeal", At = 0, Hit = 0.4 } },
	Tags = { "Buff" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.CelestialChains = {
	Name = "Chaînes célestes",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 5, 36 }, Cooldown = 9.5, Energy = 24, Windup = 0.42, Duration = 0.85, Armor = "None",
	Steps = {
		{ At = 0.42, Do = "Projectile", Speed = 88, Radius = 1.8, Life = 0.55, Homing = 0.8, Visual = "Chain",
			Hit = { Power = 0.4, Weight = "Medium", Reaction = "Flinch", Statuses = {
				{ Id = "Root", Duration = 1.7 }, { Id = "Vulnerable", Duration = 4, Magnitude = 0.16 } } } },
	},
	Clips = { { Clip = "Throw", At = 0, Hit = 0.42 } },
	Tags = { "Ranged", "Control", "Setup" },
	AI = { Weight = 1.1 },
}

AbilityDefinitions.GravityField = {
	Name = "Champ de gravité",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 6, 38 }, Cooldown = 15, Energy = 30, Windup = 0.55, Duration = 0.95, Armor = "None",
	Steps = {
		{ At = 0.55, Do = "Zone", Center = "Aim", Radius = 11, Duration = 3.4, Every = 0.4, Visual = "Gravity",
			Enemy = { Power = 0.06, Pull = 10, Statuses = { { Id = "Slow", Duration = 0.7, Magnitude = 0.4 } } } },
	},
	Clips = { { Clip = "CastGround", At = 0, Hit = 0.55 } },
	Tags = { "Ranged", "Control", "Zoning", "Setup", "AoE" },
	AI = { Weight = 1.0, MinTargets = 1 },
}

AbilityDefinitions.Distortion = {
	Name = "Distorsion",
	Kind = "Movement", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 9, Energy = 12, Windup = 0.08, Duration = 0.4, Armor = "Light",
	Conditions = { EnemiesWithin = { Radius = 10.5, Count = 1 } },
	Steps = {
		{ At = 0.08, Do = "Zone", Center = "Self", Radius = 7, Duration = 1.8, Every = 0.4, Visual = "Gravity",
			Enemy = { Statuses = { { Id = "Slow", Duration = 0.8, Magnitude = 0.4 } } } },
		{ At = 0.09, Do = "Blink", Mode = "Away", Distance = 21 },
	},
	Clips = { { Clip = "Vanish", At = 0, Hit = 0.09 } },
	Tags = { "Escape" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.TimeFracture = {
	Name = "Fracture temporelle",
	Kind = "Ultimate", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 1, Windup = 0.9, Duration = 1.7, Armor = "Heavy",
	Conditions = { EnemiesWithin = { Radius = 30, Count = 1 } },
	Steps = {
		{ At = 0.9, Do = "Area", Center = "Self", Radius = 30, Visual = "Time",
			Hit = { Power = 0.85, Weight = "Heavy", Reaction = "Flinch", Statuses = {
				{ Id = "TimeWarp", Duration = 4, Magnitude = 0.45 }, { Id = "Vulnerable", Duration = 4, Magnitude = 0.15 } } } },
		{ At = 0.9, Do = "Status", Who = "Allies", Radius = 90, Statuses = {
			{ Id = "Haste", Duration = 5, Magnitude = 0.3 }, { Id = "AttackUp", Duration = 5, Magnitude = 0.18 } } },
		{ At = 0.92, Do = "Energy", Who = "Allies", Radius = 90, Energy = 30 },
	},
	Clips = { { Clip = "UltimateCharge", At = 0, Hit = 0.9 }, { Clip = "CastBurst", At = 0.75, Hit = 0.9 } },
	Tags = { "Ultimate", "Control", "Buff", "Setup" },
	AI = { Weight = 1.2 },
}

---------------------------------------------------------------------------------------------------
-- RAIJIN · Attaquant / Assassin · Foudre
---------------------------------------------------------------------------------------------------
AbilityDefinitions.ThunderFists = {
	Name = "Poings foudroyants",
	Kind = "Basic", Element = "Inherit", Target = "Enemy",
	Range = { 0, 11 }, Cooldown = 0.5, Windup = 0.12, Duration = 1.15, Armor = "None",
	Track = { From = 0, To = 0.78, Speed = 54, StopAt = 4.5 },
	Steps = {
		{ At = 0.12, Do = "Strike", Range = 7.4, Arc = 110, MaxTargets = 1, Hit = { Power = 0.25, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.26, Do = "Strike", Range = 7.4, Arc = 110, MaxTargets = 1, Hit = { Power = 0.25, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.4, Do = "Strike", Range = 7.4, Arc = 110, MaxTargets = 1, Hit = { Power = 0.25, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.56, Do = "Strike", Range = 7.4, Arc = 110, MaxTargets = 1, Hit = { Power = 0.3, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.82, Do = "Strike", Range = 8.4, Arc = 130, MaxTargets = 2, Hit = { Power = 0.66, Weight = "Medium", Reaction = "Knockback", Force = 36 } },
	},
	Clips = {
		{ Clip = "Jab", At = 0, Hit = 0.12 }, { Clip = "Cross", At = 0.17, Hit = 0.26 }, { Clip = "Jab", At = 0.31, Hit = 0.4 },
		{ Clip = "Cross", At = 0.45, Hit = 0.56 }, { Clip = "Kick", At = 0.62, Hit = 0.82 },
	},
	Tags = { "Melee" }, CancelInto = { "AirFollowUp", "Heavy" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.ChainLightning = {
	Name = "Éclair rampant",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 6, 38 }, Cooldown = 7, Energy = 20, Windup = 0.38, Duration = 0.8, Armor = "None",
	Steps = {
		{ At = 0.38, Do = "Chain", Jumps = 3, JumpRange = 17, Falloff = 0.8, Interval = 0.09, Visual = "Lightning",
			Hit = { Power = 0.74, Weight = "Medium", Reaction = "Stagger" } },
	},
	Clips = { { Clip = "Throw", At = 0, Hit = 0.38 } },
	Tags = { "Ranged", "AoE" },
	AI = { Weight = 0.95 },
}

AbilityDefinitions.VoltRush = {
	Name = "Ruée voltaïque",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 8, 36 }, Cooldown = 7, Energy = 20, Windup = 0.26, Duration = 0.85, Armor = "Light",
	LockAim = 0.24,
	Steps = {
		{ At = 0.26, Do = "Dash", Mode = "ToTarget", Speed = 135, Distance = 40, StopAt = 4.4, Width = 3.8, Clash = 1.05,
			Hit = { Power = 0.86, Weight = "Heavy", Reaction = "Stagger", Statuses = { { Id = "Slow", Duration = 1.5, Magnitude = 0.25 } } } },
	},
	Clips = { { Clip = "DashPunch", At = 0, Hit = 0.42 } },
	Tags = { "Melee", "Engage", "Clash" }, CancelInto = { "Basic" },
	AI = { Weight = 1.05 },
}

AbilityDefinitions.StormHammer = {
	Name = "Marteau d'orage",
	Kind = "Heavy", Element = "Inherit", Target = "Enemy",
	Range = { 5, 27 }, Cooldown = 9, Energy = 22, Windup = 0.3, Duration = 1.25, Armor = "Light",
	Steps = {
		{ At = 0.3, Do = "Leap", Mode = "ToTarget", Duration = 0.44, Height = 13, StopAt = 3.6 },
		{ At = 0.74, Do = "Area", Center = "Self", Radius = 8.5, Visual = "Thunder",
			Hit = { Power = 0.92, Weight = "Heavy", Reaction = "Stagger", Statuses = { { Id = "Stun", Duration = 0.7 } } } },
	},
	Clips = { { Clip = "LeapSmash", At = 0.05, Hit = 0.74 } },
	Tags = { "Melee", "Heavy", "Engage", "AoE", "Setup" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.StormChase = {
	Name = "Poursuite d'orage",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 0, 34 }, Cooldown = 5.5, Energy = 10, Windup = 0.06, Duration = 0.9, Armor = "Light",
	Conditions = { TargetAirborne = true },
	Steps = {
		{ At = 0.06, Do = "Leap", Mode = "ToTargetAir", Duration = 0.22, StopAt = 3.4 },
		{ At = 0.3, Do = "Strike", Range = 10, Arc = 360, MaxTargets = 1, Air = true,
			Hit = { Power = 0.4, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.46, Do = "Strike", Range = 10, Arc = 360, MaxTargets = 1, Air = true,
			Hit = { Power = 0.82, Weight = "Heavy", Reaction = "Slam" } },
	},
	Clips = { { Clip = "Kick", At = 0.1, Hit = 0.3 }, { Clip = "AirSlam", At = 0.32, Hit = 0.46 } },
	Tags = { "Melee", "Heavy", "AirFollowUp" },
	AI = { Weight = 1.45 },
}

AbilityDefinitions.SkyWrath = {
	Name = "Colère du ciel",
	Kind = "Ultimate", Element = "Inherit", Target = "Enemy",
	Range = { 0, 60 }, Cooldown = 1, Windup = 0.8, Duration = 1.9, Armor = "Heavy",
	Steps = {
		{ At = 0.8, Do = "Status", Who = "Self", Statuses = {
			{ Id = "Haste", Duration = 6.5, Magnitude = 0.35 }, { Id = "AttackUp", Duration = 6.5, Magnitude = 0.18 } } },
		{ At = 0.85, Do = "Area", Center = "EachEnemy", Radius = 6.5, Delay = 0.42, Count = 8, Interval = 0.2, Visual = "Bolt",
			Hit = { Power = 0.58, Weight = "Heavy", Reaction = "Stagger" } },
	},
	Clips = { { Clip = "UltimateCharge", At = 0, Hit = 0.8 }, { Clip = "CastBurst", At = 0.65, Hit = 0.8 } },
	Tags = { "Ultimate", "AoE" },
	AI = { Weight = 1.2 },
}

---------------------------------------------------------------------------------------------------
-- ALDRIC · Tank / Soigneur · Acier
---------------------------------------------------------------------------------------------------
AbilityDefinitions.OathMace = {
	Name = "Masse du serment",
	Kind = "Basic", Element = "Inherit", Target = "Enemy",
	Range = { 0, 9.5 }, Cooldown = 0.8, Windup = 0.24, Duration = 1.28, Armor = "Light",
	Track = { From = 0, To = 0.9, Speed = 32, StopAt = 5.2 },
	Steps = {
		{ At = 0.24, Do = "Strike", Range = 8.5, Arc = 130, MaxTargets = 2, Hit = { Power = 0.42, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.58, Do = "Strike", Range = 8.5, Arc = 130, MaxTargets = 2, Hit = { Power = 0.42, Weight = "Light", Reaction = "Flinch" } },
		{ At = 0.95, Do = "Strike", Range = 9, Arc = 120, MaxTargets = 2, Hit = { Power = 0.72, Weight = "Medium", Reaction = "Stagger" } },
	},
	Clips = { { Clip = "HammerA", At = 0, Hit = 0.24 }, { Clip = "HammerB", At = 0.36, Hit = 0.58 }, { Clip = "HammerSlam", At = 0.68, Hit = 0.95 } },
	Tags = { "Melee" }, CancelInto = { "Heavy" },
	AI = { Weight = 0.95 },
}

AbilityDefinitions.ThrownShield = {
	Name = "Bouclier lancé",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 8, 36 }, Cooldown = 7.5, Energy = 16, Windup = 0.34, Duration = 0.8, Armor = "Light",
	Steps = {
		{ At = 0.34, Do = "Projectile", Speed = 84, Radius = 1.9, Life = 0.7, Homing = 1.8, Jumps = 2, JumpRange = 20, Clash = 1.1, Visual = "Shield",
			Hit = { Power = 0.62, Weight = "Medium", Reaction = "Stagger" } },
	},
	Clips = { { Clip = "Throw", At = 0, Hit = 0.34 } },
	Tags = { "Ranged" },
	AI = { Weight = 0.95 },
}

AbilityDefinitions.GuardianOath = {
	Name = "Serment du gardien",
	Kind = "Defensive", Element = "Inherit", Target = "Ally",
	Range = { 5, 40 }, Cooldown = 10, Energy = 18, Windup = 0.12, Duration = 0.75, Armor = "Heavy",
	Steps = {
		{ At = 0.12, Do = "Dash", Mode = "ToAlly", Speed = 108, Distance = 44, StopAt = 4.2 },
		{ At = 0.12, Do = "Status", Who = "Self", Statuses = {
			{ Id = "Guardian", Duration = 3.5 }, { Id = "DefenseUp", Duration = 3.5, Magnitude = 0.2 } } },
		{ At = 0.3, Do = "Shield", Who = "Target", Power = 1.6, Duration = 3.5 },
	},
	Clips = { { Clip = "ShieldRush", At = 0, Loop = 0.5 }, { Clip = "GuardStance", At = 0.5 } },
	Tags = { "Protect", "Shield", "Save" },
	AI = { Weight = 1.1 },
}

AbilityDefinitions.OathLight = {
	Name = "Lumière du serment",
	Kind = "Active", Element = "Light", Target = "Ally",
	Range = { 0, 28 }, Cooldown = 8.5, Energy = 24, Windup = 0.45, Duration = 0.9, Armor = "Light",
	Steps = {
		{ At = 0.45, Do = "Heal", Who = "Target", Power = 1.5 },
		{ At = 0.45, Do = "Heal", Who = "Self", Power = 0.6 },
	},
	Clips = { { Clip = "CastHeal", At = 0, Hit = 0.45 } },
	Tags = { "Heal" },
	AI = { Weight = 0.95 },
}

AbilityDefinitions.Verdict = {
	Name = "Verdict",
	Kind = "Heavy", Element = "Inherit", Target = "Enemy",
	Range = { 0, 10 }, Cooldown = 7, Energy = 16, Windup = 0.52, Duration = 1.15, Armor = "Heavy",
	Track = { From = 0, To = 0.42, Speed = 34, StopAt = 5 }, LockAim = 0.42,
	Steps = {
		{ At = 0.52, Do = "Strike", Range = 9.5, Arc = 100, MaxTargets = 3, Clash = 1.2,
			Hit = { Power = 1.12, Weight = "Heavy", Reaction = "Stagger", Statuses = { { Id = "Stun", Duration = 0.6 } } } },
	},
	Clips = { { Clip = "HammerSlam", At = 0, Hit = 0.52 } },
	Tags = { "Melee", "Heavy", "Clash", "Setup" },
	AI = { Weight = 1.05 },
}

AbilityDefinitions.CelestialAegis = {
	Name = "Égide céleste",
	Kind = "Ultimate", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 1, Windup = 0.7, Duration = 1.7, Armor = "Heavy",
	Steps = {
		{ At = 0.7, Do = "Shield", Who = "Allies", Radius = 90, Power = 2.4, Duration = 6 },
		{ At = 0.7, Do = "Status", Who = "Allies", Radius = 90, Statuses = { { Id = "DefenseUp", Duration = 6, Magnitude = 0.22 } } },
		{ At = 0.7, Do = "Area", Center = "Self", Radius = 15, Visual = "Dawn",
			Hit = { Power = 1.2, Weight = "Heavy", Reaction = "Knockback", Force = 54 } },
		{ At = 0.75, Do = "Status", Who = "Enemies", Radius = 24, Statuses = { { Id = "Taunt", Duration = 3 } } },
	},
	Clips = { { Clip = "UltimateCharge", At = 0, Hit = 0.7 }, { Clip = "GuardStance", At = 0.55, Hit = 0.7 } },
	Tags = { "Ultimate", "Shield", "Protect", "GroupShield" },
	AI = { Weight = 1.15 },
}

---------------------------------------------------------------------------------------------------
-- BORÉA · Mage / Support · Glace
---------------------------------------------------------------------------------------------------
AbilityDefinitions.FrostShard = {
	Name = "Éclat de givre",
	Kind = "Basic", Element = "Inherit", Target = "Enemy",
	Range = { 5, 42 }, Cooldown = 1.0, Windup = 0.3, Duration = 0.66, Armor = "None",
	Steps = {
		{ At = 0.3, Do = "Projectile", Speed = 80, Radius = 1.2, Life = 0.8, Homing = 1.2, Visual = "Shard",
			Hit = { Power = 0.54, Weight = "Light", Reaction = "Flinch", Statuses = { { Id = "Slow", Duration = 1.2, Magnitude = 0.2 } } } },
	},
	Clips = { { Clip = "CastQuick", At = 0, Hit = 0.3 } },
	Tags = { "Ranged" },
	AI = { Weight = 0.85 },
}

AbilityDefinitions.IceLance = {
	Name = "Lance de glace",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 8, 42 }, Cooldown = 6, Energy = 18, Windup = 0.55, Duration = 0.98, Armor = "None",
	LockAim = 0.4,
	Steps = {
		{ At = 0.55, Do = "Projectile", Speed = 98, Radius = 1.8, Life = 0.55, Pierce = true, Clash = 1.2, Visual = "IceLance",
			Hit = { Power = 1.15, Weight = "Heavy", Reaction = "Stagger", Statuses = { { Id = "Slow", Duration = 2, Magnitude = 0.35 } } } },
	},
	Clips = { { Clip = "CastHeavy", At = 0, Hit = 0.55 } },
	Tags = { "Ranged", "Heavy" },
	AI = { Weight = 1.05, SafeDistance = 9 },
}

AbilityDefinitions.FrostNova = {
	Name = "Nova de givre",
	Kind = "Defensive", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 12.5, Energy = 24, Windup = 0.3, Duration = 0.8, Armor = "Light",
	Conditions = { EnemiesWithin = { Radius = 9.5, Count = 1 } },
	Steps = {
		{ At = 0.3, Do = "Area", Center = "Self", Radius = 11, Visual = "FrostNova",
			Hit = { Power = 0.6, Weight = "Medium", Reaction = "Flinch", Statuses = { { Id = "Freeze", Duration = 1.2 } } } },
	},
	Clips = { { Clip = "CastBurst", At = 0, Hit = 0.3 } },
	Tags = { "Peel", "Control", "Setup" },
	AI = { Weight = 1.1 },
}

AbilityDefinitions.Blizzard = {
	Name = "Blizzard",
	Kind = "Active", Element = "Inherit", Target = "Enemy",
	Range = { 8, 46 }, Cooldown = 15, Energy = 34, Windup = 0.7, Duration = 1.15, Armor = "Light",
	Steps = {
		{ At = 0.7, Do = "Zone", Center = "Aim", Radius = 12, Duration = 4.2, Every = 0.5, Visual = "Blizzard",
			Enemy = { Power = 0.21, Statuses = { { Id = "Slow", Duration = 0.8, Magnitude = 0.4 } } } },
	},
	Clips = { { Clip = "CastChannel", At = 0, Hit = 0.7 } },
	Tags = { "Ranged", "AoE", "Zoning", "Setup" },
	AI = { Weight = 1.0, SafeDistance = 12, MinTargets = 1 },
}

AbilityDefinitions.GlacialSlide = {
	Name = "Glissade glaciale",
	Kind = "Movement", Element = "Inherit", Target = "Self",
	Range = { 0, 0 }, Cooldown = 8.5, Energy = 12, Windup = 0.08, Duration = 0.5, Armor = "Light",
	Conditions = { EnemiesWithin = { Radius = 11, Count = 1 } },
	Steps = {
		{ At = 0.08, Do = "Zone", Center = "Self", Radius = 6.5, Duration = 2.4, Every = 0.4, Visual = "Frost",
			Enemy = { Statuses = { { Id = "Slow", Duration = 0.8, Magnitude = 0.45 } } } },
		{ At = 0.1, Do = "Dash", Mode = "Away", Speed = 70, Distance = 21, IFrames = 0.25 },
	},
	Clips = { { Clip = "Backflip", At = 0, Hit = 0.1 } },
	Tags = { "Escape" },
	AI = { Weight = 1.0 },
}

AbilityDefinitions.AbsoluteZero = {
	Name = "Zéro absolu",
	Kind = "Ultimate", Element = "Inherit", Target = "Enemy",
	Range = { 0, 48 }, Cooldown = 1, Windup = 1.1, Duration = 2.0, Armor = "Heavy",
	Steps = {
		{ At = 1.1, Do = "Area", Center = "Aim", Radius = 16, Delay = 0.35, Visual = "IceBurst",
			Hit = { Power = 2.15, Weight = "Ultimate", Reaction = "Stagger", Statuses = { { Id = "Freeze", Duration = 1.5 } } } },
		{ At = 1.45, Do = "Zone", Center = "Aim", Radius = 14, Duration = 3.6, Every = 0.6, Visual = "Frost",
			Enemy = { Power = 0.07, Statuses = { { Id = "Slow", Duration = 0.9, Magnitude = 0.4 } } } },
	},
	Clips = { { Clip = "UltimateCharge", At = 0, Hit = 0.95 }, { Clip = "CastChannel", At = 0.7, Hit = 1.1 } },
	Tags = { "Ranged", "AoE", "Ultimate", "Control", "Setup" },
	AI = { Weight = 1.25, SafeDistance = 11 },
}

return AbilityDefinitions
