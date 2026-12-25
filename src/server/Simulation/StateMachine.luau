--!strict
--[[
	Machine à états d'un combattant.
	L'IA décide QUOI faire (Utility AI) ; la machine à états garantit que la transition est
	possible : un mob étourdi ne peut pas attaquer, un mob éliminé ne revient jamais.
]]
local SimTypes = require(script.Parent.SimTypes)

local StateMachine = {}

-- L'ordre fixe l'identifiant réseau : n'insère rien au milieu, ajoute à la fin.
StateMachine.Order = {
	"Observe", -- observation
	"Move", -- déplacement
	"Approach", -- approche
	"Attack", -- attaque
	"Combo", -- enchaînement
	"Guard", -- défense
	"Dodge", -- esquive
	"Protect", -- protection
	"Heal", -- soin / soutien
	"Reposition", -- repositionnement
	"Retreat", -- retraite temporaire
	"Charge", -- charge d'une capacité puissante
	"Counter", -- contre-attaque
	"Stunned", -- étourdissement
	"Launched", -- projection
	"Downed", -- au sol
	"Eliminated", -- élimination
	"Intro",
	"Victory",
	"Defeat",
}

StateMachine.Index = {} :: { [string]: number }
for index, name in StateMachine.Order do
	StateMachine.Index[name] = index
end

-- États subis : le combattant n'a pas le contrôle.
StateMachine.Involuntary = { Stunned = true, Launched = true, Downed = true, Eliminated = true } :: { [string]: boolean }
StateMachine.Terminal = { Eliminated = true } :: { [string]: boolean }

-- États subis autorisés à remplacer un autre état subi.
local OVERRIDES: { [string]: { [string]: boolean } } = {
	Stunned = { Stunned = true, Launched = true, Eliminated = true },
	Launched = { Launched = true, Downed = true, Eliminated = true, Stunned = false },
	Downed = { Launched = true, Eliminated = true },
	Eliminated = {},
}

function StateMachine.CanEnter(f: SimTypes.Fighter, state: string, now: number): boolean
	local current = f.State
	if StateMachine.Terminal[current] then
		return false
	end
	if StateMachine.Involuntary[current] then
		if StateMachine.Involuntary[state] then
			return OVERRIDES[current][state] == true
		end
		-- Retour au contrôle volontaire seulement une fois l'état subi terminé.
		return now >= f.StateUntil
	end
	return true
end

function StateMachine.Set(sim: SimTypes.Sim, f: SimTypes.Fighter, state: string, duration: number?): boolean
	if not StateMachine.CanEnter(f, state, sim.Now) then
		return false
	end
	if f.State ~= state then
		f.State = state
		f.StateSince = sim.Now
	end
	f.StateUntil = if duration then sim.Now + duration else math.huge
	return true
end

-- Réservé aux fins de réaction : libère le combattant quelle que soit la durée restante.
function StateMachine.Release(sim: SimTypes.Sim, f: SimTypes.Fighter, state: string?)
	if StateMachine.Terminal[f.State] then
		return
	end
	f.State = state or "Observe"
	f.StateSince = sim.Now
	f.StateUntil = math.huge
end

function StateMachine.IsDisabled(f: SimTypes.Fighter): boolean
	return StateMachine.Involuntary[f.State] == true or f.Mods.CannotAct
end

return StateMachine
