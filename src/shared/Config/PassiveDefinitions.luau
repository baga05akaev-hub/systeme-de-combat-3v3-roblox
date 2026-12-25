--!strict
--[[
	Passifs : effets déclenchés par un évènement de combat (ou modificateurs permanents "Stat").
	Triggers : OnHit, OnLowHealth, OnKill, OnCast, OnAllyLow, OnDodge, OnParry, Stat
	Effects  : Shield, Heal, Statuses (sur soi), AllyStatuses, AllyShield, AllyEnergy, Energy,
	           ResetTag (réinitialise les capacités portant ce tag), Strike (dégâts bonus),
	           BonusVsStatus, HealLowBonus
]]
local Types = require(script.Parent.Parent.Types)

local PassiveDefinitions: { [string]: Types.PassiveDef } = {
	StoneSkin = {
		Name = "Peau de pierre",
		Description = "Sous 35 % de PV, gagne un bouclier (une fois par combat).",
		Trigger = "OnLowHealth", Threshold = 0.35, Once = true,
		Effects = { Shield = { MaxHealthRatio = 0.14, Duration = 6 } },
	},
	DuelistMomentum = {
		Name = "Élan du duelliste",
		Description = "Chaque coup porté augmente la puissance, jusqu'à 5 fois.",
		Trigger = "OnHit",
		Effects = { Statuses = { { Id = "AttackUp", Duration = 4, Magnitude = 0.02 } } },
	},
	Grace = {
		Name = "Grâce",
		Description = "Les soins sont plus puissants sur un allié en danger.",
		Trigger = "Stat", Threshold = 0.3,
		Effects = { HealLowBonus = 0.3 },
	},
	Predator = {
		Name = "Prédateur",
		Description = "Une élimination recharge ses attaques d'approche.",
		Trigger = "OnKill",
		Effects = { ResetTag = "Engage", Energy = 25, Statuses = { { Id = "Haste", Duration = 3, Magnitude = 0.3 } } },
	},
	Combustion = {
		Name = "Combustion",
		Description = "Inflige plus de dégâts aux cibles en feu.",
		Trigger = "Stat",
		Effects = { BonusVsStatus = { Burn = 0.12 } },
	},
	Clairvoyance = {
		Name = "Clairvoyance",
		Description = "Lancer une capacité rend de l'énergie aux alliés.",
		Trigger = "OnCast", Cooldown = 1.5, Range = 90,
		Effects = { AllyEnergy = 5 },
	},
	Overload = {
		Name = "Surcharge",
		Description = "Un coup sur sept libère une décharge.",
		Trigger = "OnHit", Every = 7,
		Effects = { Strike = { Power = 0.35, Weight = "Medium", Reaction = "Stagger" } },
	},
	Bastion = {
		Name = "Bastion",
		Description = "Protège un allié proche qui passe sous 30 % de PV.",
		Trigger = "OnAllyLow", Threshold = 0.3, Cooldown = 15, Range = 26,
		Effects = { AllyShield = { Power = 1.1, Duration = 3 } },
	},
	Permafrost = {
		Name = "Permafrost",
		Description = "Inflige plus de dégâts aux cibles ralenties ou gelées.",
		Trigger = "Stat",
		Effects = { BonusVsStatus = { Slow = 0.12, Freeze = 0.2 } },
	},
}

return PassiveDefinitions
