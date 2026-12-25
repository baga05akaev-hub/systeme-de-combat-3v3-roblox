--!strict
--[[
	Interactions entre capacités et états de la cible.
	Le moteur vérifie ces règles à chaque impact ; l'IA les consulte aussi avant d'attaquer,
	ce qui lui permet de repérer d'elle-même les opportunités de combo.

	Needs :
	  Tag      : tag que doit posséder la capacité utilisée
	  Element  : élément de la capacité
	  Airborne : la cible est en l'air
	  Status   : la cible porte l'un de ces effets
	  Ally     : l'ouverture a été créée par un AUTRE membre de l'équipe
	  Pincer   : deux alliés frappent depuis des côtés opposés
	  Buffed   : l'attaquant bénéficie d'une amélioration posée par un allié
	Bonus    : multiplicateur de dégâts ajouté.
	Cooldown : délai avant que la même synergie puisse se reproduire sur la même cible.
	Consume  : retire l'effet de statut consommé.
]]
export type SynergyDef = {
	Label: string,
	Priority: number,
	Needs: {
		Tag: string?,
		Element: string?,
		Airborne: boolean?,
		Status: { string }?,
		Ally: boolean?,
		Pincer: boolean?,
		Buffed: boolean?,
	},
	Bonus: number,
	Cooldown: number?, -- 1.5 s par défaut
	Consume: boolean?,
	Upgrade: string?, -- réaction minimale imposée
}

local SynergyDefinitions: { [string]: SynergyDef } = {
	AerialRave = {
		Label = "Combo aérien", Priority = 6,
		Needs = { Tag = "AirFollowUp", Airborne = true, Ally = true },
		Bonus = 0.22,
	},
	Ambush = {
		Label = "Embuscade", Priority = 5,
		Needs = { Tag = "Backstab", Status = { "Root", "Stun", "Freeze" }, Ally = true },
		Bonus = 0.25,
	},
	Shatter = {
		Label = "Brise-glace", Priority = 7,
		Needs = { Tag = "Heavy", Status = { "Freeze" } },
		Bonus = 0.3, Consume = true, Upgrade = "Stagger",
	},
	Conduction = {
		Label = "Conduction", Priority = 4,
		Needs = { Element = "Lightning", Status = { "Slow", "Freeze" }, Ally = true },
		Bonus = 0.16,
	},
	Firestorm = {
		Label = "Tempête de feu", Priority = 4,
		Needs = { Element = "Wind", Status = { "Burn" }, Ally = true },
		Bonus = 0.18,
	},
	Pincer = {
		Label = "Prise en tenaille", Priority = 3,
		Needs = { Pincer = true },
		Bonus = 0.25, Cooldown = 5,
	},
	Punish = {
		Label = "Ouverture exploitée", Priority = 2,
		Needs = { Tag = "Heavy", Status = { "Stun", "Root" }, Ally = true },
		Bonus = 0.14,
	},
	Empowered = {
		Label = "Ultime décuplé", Priority = 8,
		Needs = { Tag = "Ultimate", Buffed = true },
		Bonus = 0.05,
	},
}

return SynergyDefinitions
