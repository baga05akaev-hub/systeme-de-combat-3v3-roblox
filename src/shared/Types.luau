--!strict
--[[
	Types partagés par le serveur et le client.
	Ce fichier ne contient aucune logique : il documente la forme des données que tu peux
	écrire dans MobDefinitions et AbilityDefinitions.
]]

-- Effet de statut posé par une attaque ou une capacité (voir StatusDefinitions).
export type StatusSpec = {
	Id: string,
	Duration: number,
	Magnitude: number?, -- intensité (ex. 0.3 = 30 % de ralentissement)
	Chance: number?, -- 0..1, 1 par défaut
}

-- Description d'un impact : dégâts, réaction du corps, effets secondaires.
export type HitSpec = {
	Power: number, -- multiplicateur de l'Attaque du mob (1 = 100 %)
	Weight: string?, -- "Light" | "Medium" | "Heavy" | "Ultimate" : poids visuel ET résistance de posture
	Reaction: string?, -- "None" | "Flinch" | "Stagger" | "Knockback" | "Launch" | "Slam"
	Force: number?, -- vitesse horizontale de projection (studs/s)
	Lift: number?, -- vitesse verticale (studs/s)
	Direction: string?, -- "Away" | "TowardAlly" | "TowardCaster" | "Forward"
	Stun: number?, -- remplace la durée d'étourdissement par défaut
	Poise: number?, -- dégâts de posture (par défaut selon Weight)
	Statuses: { StatusSpec }?,
	Unblockable: boolean?,
	Backstab: number?, -- multiplicateur si la cible est touchée dans le dos
	Execute: number?, -- bonus proportionnel aux PV manquants de la cible (0.5 = +50 % à 0 PV)
	Lifesteal: number?, -- part des dégâts rendue en soin
}

-- Une étape de la chronologie d'une capacité. "Do" choisit le gestionnaire dans AbilityEffects.
export type Step = {
	At: number, -- instant (s) depuis le début de l'action
	Do: string,
	Hit: HitSpec?,
	Range: number?,
	Arc: number?, -- degrés
	Radius: number?,
	MaxTargets: number?,
	Air: boolean?, -- touche les cibles en l'air
	Mode: string?,
	Speed: number?,
	Distance: number?,
	StopAt: number?,
	Width: number?,
	Length: number?,
	Through: boolean?,
	IFrames: number?,
	Height: number?,
	Duration: number?,
	Every: number?,
	Delay: number?,
	Center: string?, -- "Target" | "Self" | "Aim"
	Count: number?,
	Interval: number?,
	Spread: number?, -- degrés
	Scatter: number?, -- studs
	Homing: number?, -- rad/s
	Life: number?,
	Pierce: boolean?,
	Clash: number?, -- multiplicateur de puissance lors d'une collision d'attaques
	Explode: { Radius: number, Hit: HitSpec }?,
	Visual: string?,
	Size: number?,
	Who: string?, -- "Self" | "Target" | "Allies" | "Enemies"
	Power: number?,
	MaxHealthRatio: number?,
	Statuses: { StatusSpec }?,
	Enemy: { Power: number?, Statuses: { StatusSpec }?, Pull: number? }?,
	Ally: { Heal: number?, Statuses: { StatusSpec }? }?,
	Strength: number?,
	Jumps: number?,
	JumpRange: number?,
	Falloff: number?,
	Cleanse: boolean?,
	Energy: number?,
	Final: HitSpec?,
	Fx: string?,
	Sfx: string?,
}

export type ClipCue = {
	Clip: string, -- nom logique d'animation (voir AnimationConfig)
	At: number, -- début du clip dans l'action
	Hit: number?, -- instant de l'action qui doit coïncider avec le marqueur "Hit" du clip
	Loop: number?, -- pour un clip bouclé : instant de fin
}

export type AbilityDef = {
	Name: string,
	Description: string?,
	Kind: string, -- "Basic" | "Heavy" | "Active" | "Defensive" | "Movement" | "Ultimate"
	Element: string?, -- "Inherit" = élément du mob
	Target: string, -- "Enemy" | "Ally" | "Self"
	Range: { number }, -- { min, max } en studs, distance à laquelle l'action peut démarrer
	Cooldown: number,
	Energy: number?,
	Windup: number, -- préparation visible avant le premier effet
	Duration: number, -- durée totale, récupération comprise
	Armor: string?, -- "None" | "Light" | "Heavy" | "Full" : ce qui peut interrompre l'action
	Track: { From: number, To: number, Speed: number, StopAt: number? }?,
	Turn: number?, -- vitesse de rotation (degrés/s) pendant l'action
	LockAim: number?, -- instant où l'orientation se verrouille
	Steps: { Step },
	Clips: { ClipCue }?,
	Tags: { string }?,
	CancelInto: { string }?, -- tags des capacités qui peuvent annuler la récupération
	Conditions: {
		SelfHealthBelow: number?,
		SelfHealthAbove: number?,
		TargetHealthBelow: number?,
		TargetAirborne: boolean?,
		TargetGrounded: boolean?,
		TargetHasStatus: { string }?,
		EnemiesWithin: { Radius: number, Count: number }?,
		AlliesAlive: number?,
	}?,
	AI: {
		Weight: number?,
		SafeDistance: number?, -- distance minimale souhaitée des ennemis pour lancer l'action
		MinTargets: number?,
		HoldForCombo: boolean?,
	}?,
}

export type PassiveDef = {
	Name: string,
	Description: string?,
	Trigger: string, -- "OnHit" | "OnLowHealth" | "OnKill" | "OnCast" | "OnAllyLow" | "OnDodge" | "OnParry" | "Stat"
	Cooldown: number?,
	Once: boolean?,
	Threshold: number?,
	Every: number?, -- se déclenche une fois tous les N évènements
	Range: number?,
	Effects: { [string]: any },
}

export type MobStats = {
	Health: number,
	Attack: number,
	Defense: number,
	Speed: number?, -- studs/s
	CritChance: number?,
	CritDamage: number?,
}

export type MobDef = {
	Name: string,
	Title: string?,
	Roles: { string }, -- du rôle principal au rôle secondaire
	Element: string,
	Style: string?, -- "Fists" | "Blade" | "Dagger" | "Staff" | "Hammer"
	Temperament: string?,
	Stats: MobStats,
	Weight: number?,
	Scale: number?,
	Mobility: { Style: string, Distance: number, Duration: number, Cooldown: number }?,
	Abilities: { string },
	Passives: { string }?,
	Traits: { [string]: number }?,
	Look: { [string]: any }?, -- uniquement pour le mannequin temporaire
}

-- Ce que l'adaptateur du jeu fournit pour chaque mob d'une équipe.
export type MobEntry = {
	MobId: string, -- identifiant du mob dans TON jeu
	Name: string?,
	Level: number?,
	Role: string?,
	Roles: { string }?,
	Element: string?,
	Stats: MobStats?,
	Abilities: { string }?,
	Passives: { string }?,
	Model: Instance?, -- modèle à afficher (cloné, jamais modifié)
	Portrait: string?, -- image "rbxassetid://..." facultative
	Skill: number?, -- 0..1, qualité de décision de l'IA
}

export type FighterSetup = {
	MobId: string,
	ModelKey: string,
	Name: string,
	Title: string,
	Level: number?,
	Roles: { string },
	Element: string,
	Style: string,
	Temperament: string,
	Stats: { Health: number, Attack: number, Defense: number, Speed: number, CritChance: number, CritDamage: number },
	Weight: number,
	Scale: number,
	Mobility: { Style: string, Distance: number, Duration: number, Cooldown: number },
	Abilities: { string },
	Passives: { string },
	Traits: { [string]: number },
	Skill: number,
	Portrait: string?,
	Look: { [string]: any }?,
}

export type ArenaSpec = {
	Shape: string, -- "Circle" | "Box"
	Radius: number?,
	HalfX: number?,
	HalfZ: number?,
	Obstacles: { { X: number, Z: number, Radius: number } }?,
}

export type BattleResult = {
	Winner: number, -- 0 = égalité, 1 ou 2
	Reason: string, -- "Elimination" | "DoubleKO" | "TimeLimit" | "Cancelled"
	Duration: number,
	Survivors: { { number } }, -- identifiants des survivants par équipe
	Fighters: { { [string]: any } }, -- statistiques par combattant
}

return {}
