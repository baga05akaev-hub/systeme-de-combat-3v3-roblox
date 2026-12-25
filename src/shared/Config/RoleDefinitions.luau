--!strict
--[[
	Comportement de base de chaque rôle.
	Un mob à plusieurs rôles mélange ces valeurs (le premier rôle compte le plus).

	PreferredRange : distance de confort face à sa cible
	SafeDistance   : distance en dessous de laquelle un rôle fragile cherche à s'éloigner
	Aggression     : envie d'engager            Caution   : envie de temporiser / reculer
	Teamwork       : poids des besoins alliés   Flair     : goût des actions risquées
	Awareness      : probabilité de remarquer une attaque
	Dodge / Guard  : préférence défensive
	Focus          : intérêt porté à chaque rôle adverse
]]
export type RoleDef = {
	Label: string,
	Icon: string,
	PreferredRange: number,
	SafeDistance: number,
	Fragility: number,
	Traits: { [string]: number },
	Focus: { [string]: number },
	DefaultAbilities: { string },
	DefaultPassives: { string },
	DefaultStyle: string,
	DefaultTemperament: string,
	DefaultStats: { Health: number, Attack: number, Defense: number, Speed: number, CritChance: number },
	DefaultWeight: number,
	Mobility: { Style: string, Distance: number, Duration: number, Cooldown: number },
}

local RoleDefinitions: { [string]: RoleDef } = {
	Tank = {
		Label = "Tank",
		Icon = "🛡",
		PreferredRange = 6,
		SafeDistance = 0,
		Fragility = 0.1,
		Traits = {
			Aggression = 0.62, Caution = 0.22, Teamwork = 0.95, Flair = 0.4,
			Awareness = 0.72, Dodge = 0.12, Guard = 0.9,
		},
		Focus = { Tank = 0.75, Attacker = 1.0, Healer = 0.8, Assassin = 1.1, Mage = 0.85, Support = 0.8 },
		DefaultAbilities = { "GraniteFists", "TitanUppercut", "ColossusCharge", "Rampart", "WarRoar", "TelluricJudgement" },
		DefaultPassives = { "StoneSkin" },
		DefaultStyle = "Fists",
		DefaultTemperament = "Guardian",
		DefaultStats = { Health = 2450, Attack = 94, Defense = 68, Speed = 20, CritChance = 0.05 },
		DefaultWeight = 1.8,
		Mobility = { Style = "Dash", Distance = 12, Duration = 0.3, Cooldown = 5.5 },
	},
	Attacker = {
		Label = "Attaquant",
		Icon = "⚔",
		PreferredRange = 6,
		SafeDistance = 0,
		Fragility = 0.4,
		Traits = {
			Aggression = 0.88, Caution = 0.3, Teamwork = 0.55, Flair = 0.7,
			Awareness = 0.68, Dodge = 0.62, Guard = 0.35,
		},
		Focus = { Tank = 0.62, Attacker = 0.95, Healer = 1.1, Assassin = 1.0, Mage = 1.1, Support = 1.0 },
		DefaultAbilities = { "BladeDance", "RisingBlade", "WindCrescent", "SkyfallStrike", "FlashDraw", "ThousandCuts" },
		DefaultPassives = { "DuelistMomentum" },
		DefaultStyle = "Blade",
		DefaultTemperament = "Duelist",
		DefaultStats = { Health = 1290, Attack = 97, Defense = 38, Speed = 25, CritChance = 0.18 },
		DefaultWeight = 1.1,
		Mobility = { Style = "Dash", Distance = 15, Duration = 0.24, Cooldown = 3.2 },
	},
	Healer = {
		Label = "Soigneur",
		Icon = "✚",
		PreferredRange = 27,
		SafeDistance = 17,
		Fragility = 0.85,
		Traits = {
			Aggression = 0.3, Caution = 0.78, Teamwork = 1.0, Flair = 0.3,
			Awareness = 0.76, Dodge = 0.72, Guard = 0.2,
		},
		Focus = { Tank = 0.6, Attacker = 1.0, Healer = 0.9, Assassin = 1.0, Mage = 1.0, Support = 0.9 },
		DefaultAbilities = { "HolySpark", "DawnRay", "Prayer", "Aegis", "Sanctuary", "Repulse", "EternalDawn" },
		DefaultPassives = { "Grace" },
		DefaultStyle = "Staff",
		DefaultTemperament = "Guardian",
		DefaultStats = { Health = 1160, Attack = 76, Defense = 32, Speed = 23, CritChance = 0.05 },
		DefaultWeight = 0.9,
		Mobility = { Style = "Dash", Distance = 15, Duration = 0.28, Cooldown = 4.2 },
	},
	Assassin = {
		Label = "Assassin",
		Icon = "🗡",
		PreferredRange = 5.5,
		SafeDistance = 0,
		Fragility = 0.7,
		Traits = {
			Aggression = 0.8, Caution = 0.5, Teamwork = 0.42, Flair = 0.92,
			Awareness = 0.84, Dodge = 0.88, Guard = 0.05,
		},
		Focus = { Tank = 0.35, Attacker = 0.75, Healer = 1.45, Assassin = 0.8, Mage = 1.4, Support = 1.25 },
		DefaultAbilities = { "Lacerate", "NightFang", "ShadowStep", "KunaiFan", "SmokeVeil", "EclipseDance" },
		DefaultPassives = { "Predator" },
		DefaultStyle = "Dagger",
		DefaultTemperament = "Hunter",
		DefaultStats = { Health = 1060, Attack = 115, Defense = 24, Speed = 30, CritChance = 0.28 },
		DefaultWeight = 0.8,
		Mobility = { Style = "Blink", Distance = 17, Duration = 0.2, Cooldown = 2.6 },
	},
	Mage = {
		Label = "Mage",
		Icon = "✦",
		PreferredRange = 29,
		SafeDistance = 18,
		Fragility = 0.8,
		Traits = {
			Aggression = 0.7, Caution = 0.62, Teamwork = 0.55, Flair = 0.6,
			Awareness = 0.7, Dodge = 0.66, Guard = 0.12,
		},
		Focus = { Tank = 0.75, Attacker = 1.0, Healer = 1.1, Assassin = 1.05, Mage = 1.05, Support = 1.0 },
		DefaultAbilities = { "FireBolt", "Fireball", "MeteorRain", "FlameRing", "EmberLeap", "BlackSun" },
		DefaultPassives = { "Combustion" },
		DefaultStyle = "Staff",
		DefaultTemperament = "Artillery",
		DefaultStats = { Health = 1220, Attack = 127, Defense = 27, Speed = 21, CritChance = 0.12 },
		DefaultWeight = 0.9,
		Mobility = { Style = "Dash", Distance = 14, Duration = 0.28, Cooldown = 4.4 },
	},
	Support = {
		Label = "Support",
		Icon = "❖",
		PreferredRange = 23,
		SafeDistance = 15,
		Fragility = 0.65,
		Traits = {
			Aggression = 0.5, Caution = 0.58, Teamwork = 0.98, Flair = 0.45,
			Awareness = 0.76, Dodge = 0.66, Guard = 0.25,
		},
		Focus = { Tank = 0.75, Attacker = 1.1, Healer = 0.95, Assassin = 1.1, Mage = 1.0, Support = 0.9 },
		DefaultAbilities = { "AstralShard", "AstralBlessing", "CelestialChains", "GravityField", "Distortion", "TimeFracture" },
		DefaultPassives = { "Clairvoyance" },
		DefaultStyle = "Staff",
		DefaultTemperament = "Tactician",
		DefaultStats = { Health = 1480, Attack = 103, Defense = 35, Speed = 23, CritChance = 0.08 },
		DefaultWeight = 0.95,
		Mobility = { Style = "Dash", Distance = 15, Duration = 0.27, Cooldown = 3.8 },
	},
}

return RoleDefinitions
