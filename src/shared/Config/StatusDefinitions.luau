--!strict
--[[
	Effets de statut.
	Category : "HardCC" (perte totale de contrôle), "SoftCC", "DoT", "Buff", "Debuff"
	"Magnitude" est l'intensité par défaut, remplaçable dans chaque StatusSpec.
	Mods : modificateurs appliqués tant que l'effet est actif. "+x" s'ajoute à 1.
	       La valeur "Magnitude" est remplacée par l'intensité de l'effet, "-Magnitude" par son opposé.
]]
export type StatusDef = {
	Label: string,
	Icon: string,
	Color: Color3?,
	Hex: string,
	Category: string,
	Magnitude: number?,
	MaxStacks: number?,
	Mods: { [string]: any }?,
	Tick: { Every: number, Damage: number?, Heal: number? }?, -- multiplicateur d'Attaque de la source
	BreakOnHit: boolean?,
	Opening: boolean?, -- crée une fenêtre de combo pour l'équipe adverse
}

local StatusDefinitions: { [string]: StatusDef } = {
	-- Contrôles durs
	Stun = {
		Label = "Étourdi", Icon = "✶", Hex = "#FFE066", Category = "HardCC",
		Mods = { CannotAct = true, CannotMove = true }, Opening = true,
	},
	Freeze = {
		Label = "Gelé", Icon = "❄", Hex = "#8FE3FF", Category = "HardCC",
		Mods = { CannotAct = true, CannotMove = true }, BreakOnHit = true, Opening = true,
	},
	-- Contrôles légers
	Root = {
		Label = "Immobilisé", Icon = "⛓", Hex = "#B98CFF", Category = "SoftCC",
		Mods = { CannotMove = true }, Opening = true,
	},
	Slow = {
		Label = "Ralenti", Icon = "▼", Hex = "#7FB2FF", Category = "SoftCC", Magnitude = 0.35,
		Mods = { Speed = "-Magnitude" },
	},
	Silence = {
		Label = "Silence", Icon = "✕", Hex = "#C7A7FF", Category = "SoftCC",
		Mods = { CannotCast = true },
	},
	TimeWarp = {
		Label = "Temps figé", Icon = "⧗", Hex = "#6CF5E1", Category = "SoftCC", Magnitude = 0.45,
		Mods = { Speed = "-Magnitude", ActionSpeed = "-Magnitude" },
	},
	Taunt = {
		Label = "Provoqué", Icon = "!", Hex = "#FF7A59", Category = "SoftCC",
		Mods = {},
	},
	-- Dégâts sur la durée
	Burn = {
		Label = "Brûlure", Icon = "♨", Hex = "#FF8A3D", Category = "DoT", MaxStacks = 3,
		Tick = { Every = 0.6, Damage = 0.07 },
	},
	Bleed = {
		Label = "Saignement", Icon = "✎", Hex = "#FF4D6D", Category = "DoT", MaxStacks = 4,
		Tick = { Every = 0.5, Damage = 0.055 },
	},
	-- Affaiblissements
	Weaken = {
		Label = "Affaibli", Icon = "↓", Hex = "#B0B7C3", Category = "Debuff", Magnitude = 0.2,
		Mods = { Attack = "-Magnitude" },
	},
	Vulnerable = {
		Label = "Vulnérable", Icon = "◎", Hex = "#FF5C8A", Category = "Debuff", Magnitude = 0.18,
		Mods = { DamageTaken = "Magnitude" },
	},
	-- Améliorations
	AttackUp = {
		Label = "Puissance", Icon = "↑", Hex = "#FFB347", Category = "Buff", Magnitude = 0.2, MaxStacks = 5,
		Mods = { Attack = "Magnitude" },
	},
	DefenseUp = {
		Label = "Résistance", Icon = "⛨", Hex = "#9AD1FF", Category = "Buff", Magnitude = 0.25,
		Mods = { DamageTaken = "-Magnitude" },
	},
	Haste = {
		Label = "Célérité", Icon = "»", Hex = "#7CFFB2", Category = "Buff", Magnitude = 0.25,
		Mods = { Speed = "Magnitude", ActionSpeed = 0.1 },
	},
	Regen = {
		Label = "Régénération", Icon = "✚", Hex = "#7CFF9B", Category = "Buff",
		Tick = { Every = 0.8, Heal = 0.24 },
	},
	Guardian = {
		Label = "Gardien", Icon = "⛊", Hex = "#FFD27A", Category = "Buff",
		Mods = { DamageTaken = -0.15 },
	},
	Resolve = {
		Label = "Sursaut", Icon = "♦", Hex = "#FF6B6B", Category = "Buff", Magnitude = 0.18,
		Mods = { Attack = "Magnitude", DamageTaken = "-Magnitude" },
	},
	Unstoppable = {
		Label = "Inarrêtable", Icon = "✹", Hex = "#FFF3C4", Category = "Buff",
		Mods = { Unstoppable = true },
	},
	Invulnerable = {
		Label = "Invulnérable", Icon = "✧", Hex = "#FFFFFF", Category = "Buff",
		Mods = { Invulnerable = true, Unstoppable = true },
	},
	Stealth = {
		Label = "Dissimulé", Icon = "◌", Hex = "#7D6BB3", Category = "Buff",
		Mods = { Stealth = true, Speed = 0.3 },
	},
}

return StatusDefinitions
