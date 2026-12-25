--!strict
--[[
	Mobs de démonstration.
	Pour tes propres mobs, deux possibilités :
	  1. Ne rien écrire ici : l'adaptateur (GameAdapter) fournit le rôle et les stats, et le moteur
	     attribue automatiquement les capacités par défaut du rôle (voir RoleDefinitions).
	  2. Ajouter une entrée dont la clé est l'identifiant du mob dans ton jeu, pour lui donner
	     ses propres capacités et sa personnalité.

	Stats : si ton jeu fournit déjà les stats du mob, elles remplacent celles d'ici.
	Look  : apparence du mannequin temporaire, utilisé uniquement quand aucun modèle n'est fourni.
]]
local Types = require(script.Parent.Parent.Types)

local MobDefinitions: { [string]: Types.MobDef } = {
	Gorath = {
		Name = "Gorath", Title = "Le Colosse de granit",
		Roles = { "Tank" }, Element = "Earth", Style = "Fists", Temperament = "Guardian",
		Stats = { Health = 2450, Attack = 94, Defense = 72, Speed = 20, CritChance = 0.05 },
		Weight = 1.95, Scale = 1.28,
		Abilities = { "GraniteFists", "TitanUppercut", "ColossusCharge", "Rampart", "WarRoar", "TelluricJudgement" },
		Passives = { "StoneSkin" },
		Look = { Body = "#6B5B4B", Accent = "#FFB04A", Skin = "#8A7763", Kind = "Golem" },
	},
	Kaien = {
		Name = "Kaien", Title = "La Lame du zénith",
		Roles = { "Attacker" }, Element = "Wind", Style = "Blade", Temperament = "Duelist",
		Stats = { Health = 1290, Attack = 97, Defense = 40, Speed = 26, CritChance = 0.18 },
		Weight = 1.1, Scale = 1.0,
		Abilities = { "BladeDance", "RisingBlade", "WindCrescent", "SkyfallStrike", "FlashDraw", "ThousandCuts" },
		Passives = { "DuelistMomentum" },
		Look = { Body = "#22304A", Accent = "#6FF2C8", Skin = "#E8B992", Hair = "#EDEFF5", Kind = "Samurai" },
	},
	Seraphine = {
		Name = "Séraphine", Title = "La Voix de l'aube",
		Roles = { "Healer" }, Element = "Light", Style = "Staff", Temperament = "Guardian",
		Stats = { Health = 1160, Attack = 76, Defense = 34, Speed = 24, CritChance = 0.05 },
		Weight = 0.9, Scale = 0.96,
		Abilities = { "HolySpark", "DawnRay", "Prayer", "Aegis", "Sanctuary", "Repulse", "EternalDawn" },
		Passives = { "Grace" },
		Look = { Body = "#F2EBDD", Accent = "#FFD76A", Skin = "#F0C9A4", Hair = "#F7D98C", Kind = "Priest" },
	},
	Nyx = {
		Name = "Nyx", Title = "L'Ombre sans nom",
		Roles = { "Assassin" }, Element = "Shadow", Style = "Dagger", Temperament = "Hunter",
		Stats = { Health = 1060, Attack = 115, Defense = 25, Speed = 31, CritChance = 0.28 },
		Weight = 0.8, Scale = 0.94,
		Abilities = { "Lacerate", "NightFang", "ShadowStep", "KunaiFan", "SmokeVeil", "EclipseDance" },
		Passives = { "Predator" },
		Look = { Body = "#231B33", Accent = "#B45CFF", Skin = "#CFA98F", Hair = "#2C2240", Kind = "Ninja" },
	},
	Ignis = {
		Name = "Ignis", Title = "Le Porteur de cendres",
		Roles = { "Mage" }, Element = "Fire", Style = "Staff", Temperament = "Artillery",
		Stats = { Health = 1220, Attack = 127, Defense = 28, Speed = 22, CritChance = 0.12 },
		Weight = 0.92, Scale = 1.0,
		Abilities = { "FireBolt", "Fireball", "MeteorRain", "FlameRing", "EmberLeap", "BlackSun" },
		Passives = { "Combustion" },
		Look = { Body = "#5A1E1A", Accent = "#FF7A2F", Skin = "#D9A27C", Hair = "#FF6A2B", Kind = "Wizard" },
	},
	Lyra = {
		Name = "Lyra", Title = "La Tisseuse d'étoiles",
		Roles = { "Support" }, Element = "Arcane", Style = "Staff", Temperament = "Tactician",
		Stats = { Health = 1480, Attack = 103, Defense = 36, Speed = 24, CritChance = 0.08 },
		Weight = 0.95, Scale = 0.97,
		Abilities = { "AstralShard", "AstralBlessing", "CelestialChains", "GravityField", "Distortion", "TimeFracture" },
		Passives = { "Clairvoyance" },
		Look = { Body = "#2B2F63", Accent = "#6CF5E1", Skin = "#EBC3A6", Hair = "#8E7BFF", Kind = "Oracle" },
	},
	Raijin = {
		Name = "Raijin", Title = "Le Poing de l'orage",
		Roles = { "Attacker", "Assassin" }, Element = "Lightning", Style = "Fists", Temperament = "Berserker",
		Stats = { Health = 1300, Attack = 111, Defense = 32, Speed = 29, CritChance = 0.2 },
		Weight = 1.0, Scale = 1.02,
		Abilities = { "ThunderFists", "ChainLightning", "VoltRush", "StormHammer", "StormChase", "SkyWrath" },
		Passives = { "Overload" },
		Look = { Body = "#1E2A52", Accent = "#7FD4FF", Skin = "#C98F6B", Hair = "#FFE45C", Kind = "Monk" },
	},
	Aldric = {
		Name = "Aldric", Title = "Le Dernier serment",
		Roles = { "Tank", "Healer" }, Element = "Steel", Style = "Hammer", Temperament = "Guardian",
		Stats = { Health = 1680, Attack = 79, Defense = 60, Speed = 21, CritChance = 0.08 },
		Weight = 1.6, Scale = 1.12,
		Abilities = { "OathMace", "ThrownShield", "GuardianOath", "OathLight", "Verdict", "CelestialAegis" },
		Passives = { "Bastion" },
		Look = { Body = "#8C96A8", Accent = "#FFE9A8", Skin = "#E0B08C", Hair = "#7A5A3A", Kind = "Paladin" },
	},
	Borea = {
		Name = "Boréa", Title = "Le Souffle de l'hiver",
		Roles = { "Mage", "Support" }, Element = "Ice", Style = "Staff", Temperament = "Tactician",
		Stats = { Health = 1470, Attack = 137, Defense = 31, Speed = 23, CritChance = 0.1 },
		Weight = 0.95, Scale = 0.98,
		Abilities = { "FrostShard", "IceLance", "FrostNova", "Blizzard", "GlacialSlide", "AbsoluteZero" },
		Passives = { "Permafrost" },
		Look = { Body = "#DDEBF7", Accent = "#7FE0FF", Skin = "#F2D3BE", Hair = "#BFE9FF", Kind = "Oracle" },
	},
}

return MobDefinitions
