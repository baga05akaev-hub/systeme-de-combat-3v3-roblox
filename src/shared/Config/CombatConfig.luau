--!strict
--[[
	Réglages généraux du combat. Toutes les durées sont en secondes, les distances en studs.
	Rien ici n'avantage une équipe : ces valeurs s'appliquent à l'identique aux deux camps.
]]
local CombatConfig = {
	Service = {
		MaxConcurrentBattles = 24, -- combats simultanés par serveur
		AllowSkip = true, -- autorise le bouton « Passer » (le serveur calcule la fin lui-même)
		FastForwardBudget = 0.004, -- secondes de calcul par image pour les combats passés ou sans spectateur
		PublicRadius = 220, -- distance à laquelle les joueurs voient un combat public (arène dans la map)
		PrivateArena = { X = 0, Y = 3000, Z = 0 }, -- emplacement de l'arène privée, construite côté client
		MaxArenaRadius = 150,
		ResultTimeout = 45, -- durée maximale de l'écran de résultat avant libération du combat
		RequestsPerSecond = 3, -- limite anti-abus par joueur
	},

	Simulation = {
		TickRate = 30, -- fréquence fixe de la simulation serveur
		MaxCatchUpTicks = 6, -- rattrapage maximal après un ralentissement du serveur
		SendRate = 10, -- paquets réseau par seconde
	},

	Battle = {
		IntroDuration = 4.4, -- présentation des équipes
		TimeLimit = 100, -- durée maximale du combat (hors introduction)
		OvertimeStart = 55, -- à partir de là, les dégâts montent et les soins baissent
		OvertimeDamagePerSecond = 0.045,
		OvertimeHealDecayPerSecond = 0.03,
		DrawMargin = 0.01, -- écart de PV (en part) sous lequel la limite de temps donne une égalité
		OutroDuration = 6.5, -- pose de victoire avant nettoyage
		StartSpacing = 23, -- distance entre chaque équipe et le centre
		-- Quand un allié tombe, les survivants se surpassent un moment. Même règle pour les deux camps :
		-- elle rend un retournement possible, sans jamais le garantir.
		AllyDown = { Ultimate = 34, Energy = 25, ResolveDuration = 7 },
	},

	-- Met à l'échelle TOUS les dégâts et soins du combat (même facteur pour les deux équipes)
	-- pour garder un rythme agréable quelle que soit l'échelle de stats de ton jeu.
	-- Les rapports de force entre mobs ne changent pas.
	Pacing = {
		AutoScale = true,
		ReferenceHealthPerAttack = 20, -- rapport PV / dégâts moyen des mobs fournis
		MinScale = 0.005,
		MaxScale = 200,
		DamageMultiplier = 1.1, -- plus grand : combats plus courts
	},

	Damage = {
		DefenseConstant = 100, -- réduction = Défense / (Défense + constante)
		Variance = 0.06,
		BlockReduction = 0.72,
		BlockArc = 150, -- degrés
		ParryWindow = 0.16, -- garde levée juste avant l'impact = parade
		PoiseByWeight = { Light = 9, Medium = 20, Heavy = 42, Ultimate = 80 },
		PoiseRegenDelay = 2.0,
		PoiseRegenPerSecond = 30,
		GuardMax = 100,
		GuardRegenPerSecond = 14,
		WallSlamSpeed = 34, -- vitesse minimale pour s'écraser contre le bord de l'arène
		WallSlamPower = 0.35,
	},

	Reactions = {
		Flinch = { Duration = 0.27, Push = 7 },
		Stagger = { Duration = 0.58, Push = 13 },
		Knockback = { MinDuration = 0.32, Recovery = 0.16 },
		Launch = { Float = 0.5, Recovery = 0.12 },
		Downed = 0.5,
		GetUpInvulnerable = 0.45,
		TechChance = 0.35, -- chance de base de se rattraper en l'air
	},

	Physics = {
		Gravity = 104,
		Friction = 118,
		AirDrag = 0.55,
		Acceleration = 135,
		Deceleration = 170,
		TurnSpeed = 620, -- degrés/s
		BodyMargin = 0.7, -- espace minimal entre deux corps
	},

	-- Pas de côté : petite esquive disponible en plus de la capacité de déplacement du mob.
	Step = {
		Distance = 6.5,
		Duration = 0.2,
		Invulnerable = 0.2,
		Cooldown = 2.5, -- réduit jusqu'à la moitié pour les mobs les plus agiles
	},

	-- Garde-fous contre les combos infinis et l'étourdissement permanent.
	Combo = {
		Window = 1.15, -- délai maximal entre deux coups d'un même combo
		DamageDecay = 0.94, -- multiplicateur de dégâts par coup supplémentaire
		MinDamageScale = 0.45,
		StunDecay = 0.9,
		MinStunScale = 0.35,
		MaxHits = 14,
		MaxJuggle = 5,
		TeamBonus = 0.08, -- bonus quand au moins deux alliés participent
		CrowdStunFactor = 0.82, -- étourdissement réduit pour chaque attaquant supplémentaire
	},

	Control = {
		-- Rendement décroissant des contrôles durs (étourdissement, gel)
		DiminishingWindow = 9,
		Diminishing = { 1, 0.6, 0.35, 0 },
		MaxContinuousDisable = 2.4, -- au-delà, le mob se libère
		BurstCooldown = 15,
		BurstRadius = 11,
		BurstInvulnerable = 0.45,
		ReleaseImmunity = 1.3,
	},

	Energy = {
		Max = 100,
		Start = 45,
		RegenPerSecond = 6.5,
	},

	Ultimate = {
		Max = 100,
		PassivePerSecond = 0.75,
		PerDamageDealt = 95, -- points pour une part de PV max infligée égale à 1
		PerDamageTaken = 62,
		PerHeal = 62,
		PerControl = 5, -- étourdir, projeter, immobiliser
		PerAssist = 6, -- protéger, améliorer un allié
		FirstUltimateDelay = 11, -- aucun ultime avant ce délai
		TeamLock = 3.2, -- délai minimal entre deux ultimes d'une même équipe
		RefundOnInterrupt = 0.55,
	},

	Healing = {
		-- Chaque soin reçu réduit l'efficacité des suivants pendant un moment
		FatiguePerHeal = 0.17,
		FatigueRecoveryPerSecond = 0.05,
		MaxFatigue = 0.7,
	},

	Clash = {
		Window = 0.17, -- tolérance de simultanéité entre deux attaques opposées
		EvenRatio = 1.3, -- au-delà, l'attaque la plus puissante l'emporte
		PushForce = 46,
		MaxChain = 3, -- échanges consécutifs avant qu'un des deux cède
		ChainWindow = 1.5,
		StruggleDuration = 1.25, -- duel de puissance entre deux projectiles majeurs
		StrugglePower = 2.0, -- puissance minimale pour déclencher un duel
	},

	AI = {
		ThinkMin = 0.13,
		ThinkMax = 0.24,
		ReactionTime = 0.24, -- temps de réaction de base face à une attaque visible
		MaxAttackersPerTarget = 2, -- 3 lors d'une ouverture ou sur le dernier ennemi
		Temperature = 0.13, -- variété des décisions (0 = toujours le meilleur choix)
		DefaultSkill = 0.65,
	},
}

return CombatConfig
