--!strict
--[[
	Tempéraments : la "personnalité" d'un mob, appliquée par-dessus son rôle.
	Traits  : s'ajoutent aux traits du rôle.
	Weights : multiplient l'attrait des comportements.
	LowHealthAggression : agressivité gagnée quand les PV baissent (négatif = prudence).
	IsolationBonus      : attrait pour une cible isolée de ses alliés.
]]
export type TemperamentDef = {
	Label: string,
	Traits: { [string]: number }?,
	Weights: { [string]: number }?,
	LowHealthAggression: number?,
	IsolationBonus: number?,
	ClusterBonus: number?,
}

local TemperamentDefinitions: { [string]: TemperamentDef } = {
	Balanced = { Label = "Équilibré" },
	Guardian = {
		Label = "Gardien",
		Traits = { Teamwork = 0.1, Caution = 0.05 },
		Weights = { Protect = 1.3, Support = 1.1, Flank = 0.5 },
		LowHealthAggression = 0.05,
	},
	Duelist = {
		Label = "Duelliste",
		Traits = { Flair = 0.1, Aggression = 0.05 },
		Weights = { Engage = 1.1, FollowUp = 1.15, Observe = 0.95 },
		IsolationBonus = 0.15,
	},
	Hunter = {
		Label = "Chasseur",
		Traits = { Flair = 0.08, Awareness = 0.05 },
		Weights = { Flank = 1.5, Retreat = 1.25, Engage = 0.95 },
		IsolationBonus = 0.3,
		LowHealthAggression = -0.1,
	},
	Artillery = {
		Label = "Artilleur",
		Traits = { Caution = 0.05 },
		Weights = { Reposition = 1.15, Observe = 0.8 },
		ClusterBonus = 0.3,
	},
	Tactician = {
		Label = "Tacticien",
		Traits = { Teamwork = 0.05, Awareness = 0.08 },
		Weights = { Support = 1.2, Reposition = 1.05 },
		ClusterBonus = 0.2,
	},
	Berserker = {
		Label = "Enragé",
		Traits = { Aggression = 0.12, Caution = -0.15 },
		Weights = { Engage = 1.2, Observe = 0.75, Retreat = 0.5 },
		LowHealthAggression = 0.35,
	},
	Trickster = {
		Label = "Filou",
		Traits = { Flair = 0.15 },
		Weights = { Flank = 1.25, Reposition = 1.25, Observe = 1.1 },
		IsolationBonus = 0.1,
	},
}

return TemperamentDefinitions
