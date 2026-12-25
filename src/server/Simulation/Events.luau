--!strict
--[[
	File d'évènements de la simulation. Le serveur les envoie aux spectateurs, les tests les
	inspectent. La simulation, elle, ne dépend jamais de ces évènements.
]]
local SimTypes = require(script.Parent.SimTypes)

local Events = {}

function Events.Emit(sim: SimTypes.Sim, kind: string, data: { [string]: any })
	data.K = kind
	data.T = sim.Now
	table.insert(sim.Events, data :: any)
	sim.Counters[kind] = (sim.Counters[kind] or 0) + 1
end

function Events.NextId(sim: SimTypes.Sim): number
	sim.NextId += 1
	return sim.NextId
end

-- Indicateurs combinables de l'évènement "Hit".
Events.HitFlags = {
	Crit = 1,
	Blocked = 2,
	Parried = 4,
	Killing = 8,
	Backstab = 16,
	Shielded = 32,
	Synergy = 64,
	Final = 128,
	Airborne = 256,
	Armored = 512, -- le coup n'a pas fait broncher la cible
	Counter = 1024,
	Periodic = 2048, -- dégâts sur la durée
}

return Events
