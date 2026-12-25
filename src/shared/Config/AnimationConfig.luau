--!strict
--[[
	ANIMATIONS

	Tant qu'un identifiant est vide, le moteur joue une animation procédurale équivalente
	(poses clés définies dans Combat3v3Client/Animation/PoseLibrary). Le combat est donc complet
	sans aucune animation publiée ; chaque identifiant que tu colles remplace sa version procédurale.

	Trois façons de fournir tes animations, de la plus prioritaire à la moins prioritaire :
	  1. dans le modèle du mob : un dossier "Animations" contenant des objets Animation nommés
	     comme les clips ci-dessous (ou avec un nom générique : Attack, Cast, Hurt, Death…) ;
	  2. AnimationConfig.Mobs, pour un mob précis ;
	  3. AnimationConfig.Clips, pour tous les mobs.

	Synchronisation des impacts : ajoute un marqueur (Animation Event) nommé "Hit" à l'instant exact
	du coup. Le moteur ajuste la vitesse pour que ce marqueur tombe au moment où le serveur applique
	les dégâts. Sans marqueur, renseigne le champ Hit (en secondes) ; sinon 40 % de la durée est utilisé.
	Marqueurs facultatifs : "VFX" et "SFX" (le paramètre est le nom de l'effet ou du son à jouer).

	Like : autres noms acceptés, essayés dans l'ordre quand le clip exact n'existe pas dans le modèle.
]]
export type Clip = {
	Id: string, -- "rbxassetid://…" (rig R15 ou rig personnalisé)
	R6: string?, -- version R6, si tu utilises les deux types de rigs
	Hit: number?, -- instant de l'impact dans l'animation publiée
	Loop: boolean?,
	Like: { string }?,
	Note: string, -- ce que l'animation doit montrer
}

local ATTACK = { "Attack1", "Attack" }
local ATTACK_2 = { "Attack2", "Attack" }
local ATTACK_3 = { "Attack3", "Attack2", "Attack" }
local HEAVY = { "HeavyAttack", "Skill1", "Skill", "Attack" }
local CAST = { "Cast", "Skill2", "Skill", "Attack" }

local Clips: { [string]: Clip } = {
	-- États généraux ------------------------------------------------------------------------------
	Intro = { Id = "", Like = { "Taunt", "Spawn" }, Note = "Pose d'entrée en scène, environ 1,5 s" },
	Idle = { Id = "", Loop = true, Like = { "idle" }, Note = "Garde de combat, en boucle" },
	Walk = { Id = "", Loop = true, Like = { "walk", "Run" }, Note = "Marche en garde, en boucle" },
	Run = { Id = "", Loop = true, Like = { "run", "Sprint", "Walk" }, Note = "Course, en boucle" },
	Dash = { Id = "", Loop = true, Like = { "Run" }, Note = "Ruée, corps penché vers l'avant, en boucle" },
	Dodge = { Id = "", Like = { "Roll" }, Note = "Roulade ou esquive rapide, 0,3 s" },
	Step = { Id = "", Like = { "Dodge", "Roll" }, Note = "Petit pas de côté, 0,2 s" },
	Block = { Id = "", Loop = true, Like = { "Guard", "Defend" }, Note = "Garde levée, en boucle" },
	BlockHit = { Id = "", Like = { "Block", "Guard" }, Note = "Coup encaissé dans la garde" },
	Parry = { Id = "", Like = { "Block", "Guard" }, Note = "Parade qui dévie l'arme adverse" },
	HitLight = { Id = "", Like = { "Hurt", "Hit", "Damage" }, Note = "Réaction à un petit coup" },
	HitHeavy = { Id = "", Like = { "Hurt", "Hit", "Damage" }, Note = "Réaction à un coup puissant" },
	Stunned = { Id = "", Loop = true, Like = { "Stun", "Dizzy", "Hurt" }, Note = "Sonné, en boucle" },
	Launched = { Id = "", Loop = true, Like = { "Fall", "Hurt" }, Note = "Projeté en l'air, en boucle" },
	Slammed = { Id = "", Like = { "Fall", "Hurt" }, Note = "Écrasé vers le sol" },
	Downed = { Id = "", Loop = true, Like = { "KnockedDown", "Death" }, Note = "Au sol, en boucle" },
	GetUp = { Id = "", Like = { "Idle" }, Note = "Se relève, 0,4 s" },
	Burst = { Id = "", Like = { "Roar", "Skill", "Attack" }, Note = "Se libère d'un enchaînement" },
	Victory = { Id = "", Loop = true, Like = { "Win", "Cheer", "Idle" }, Note = "Pose de victoire, en boucle" },
	Defeat = { Id = "", Loop = true, Like = { "Lose", "Idle" }, Note = "Survivant de l'équipe battue, en boucle" },
	Death = { Id = "", Like = { "Die", "Dead" }, Note = "Élimination, 0,8 s, reste sur la dernière image" },

	-- Mains nues ----------------------------------------------------------------------------------
	Jab = { Id = "", Like = ATTACK, Note = "Direct du bras avant, très rapide" },
	Cross = { Id = "", Like = ATTACK_2, Note = "Direct du bras arrière" },
	Kick = { Id = "", Like = ATTACK_3, Note = "Coup de pied retourné" },
	PunchRight = { Id = "", Like = ATTACK, Note = "Lourd crochet du droit" },
	PunchLeft = { Id = "", Like = ATTACK_2, Note = "Lourd crochet du gauche" },
	Uppercut = { Id = "", Like = HEAVY, Note = "Uppercut qui projette en l'air" },
	DashPunch = { Id = "", Like = HEAVY, Note = "Coup de poing porté en pleine ruée" },
	ChargeReady = { Id = "", Like = HEAVY, Note = "Se ramasse avant de charger" },
	ShieldRush = { Id = "", Loop = true, Like = { "Run" }, Note = "Charge épaule en avant, en boucle" },
	LeapSmash = { Id = "", Like = HEAVY, Note = "Bond puis écrasement des deux poings" },
	Roar = { Id = "", Like = { "Taunt", "Skill" }, Note = "Rugissement, bras écartés" },
	GuardStance = { Id = "", Like = { "Block", "Guard" }, Note = "S'ancre au sol pour protéger" },

	-- Lame ----------------------------------------------------------------------------------------
	SlashA = { Id = "", Like = ATTACK, Note = "Taille de droite à gauche" },
	SlashB = { Id = "", Like = ATTACK_2, Note = "Taille de gauche à droite" },
	SlashC = { Id = "", Like = ATTACK_3, Note = "Taille tournoyante" },
	SlashHeavy = { Id = "", Like = HEAVY, Note = "Grande taille descendante" },
	SlashUp = { Id = "", Like = HEAVY, Note = "Taille ascendante qui projette" },
	SlashWide = { Id = "", Like = HEAVY, Note = "Large taille qui lance une onde" },
	AirSlam = { Id = "", Like = HEAVY, Note = "Frappe aérienne vers le bas" },
	IaiReady = { Id = "", Like = HEAVY, Note = "Main sur le fourreau, prêt à dégainer" },
	IaiSlash = { Id = "", Like = HEAVY, Note = "Dégainé éclair, fin de coup tenue" },
	Flurry = { Id = "", Loop = true, Like = ATTACK, Note = "Rafale de coups, en boucle" },

	-- Dagues --------------------------------------------------------------------------------------
	StabA = { Id = "", Like = ATTACK, Note = "Estoc de la main droite" },
	StabB = { Id = "", Like = ATTACK_2, Note = "Estoc de la main gauche" },
	Thrust = { Id = "", Like = HEAVY, Note = "Estoc profond" },
	Vanish = { Id = "", Like = CAST, Note = "Se ramasse et disparaît" },
	Throw = { Id = "", Like = CAST, Note = "Lancer du bras" },
	Backflip = { Id = "", Like = { "Dodge", "Roll" }, Note = "Salto arrière" },

	-- Marteau -------------------------------------------------------------------------------------
	HammerA = { Id = "", Like = ATTACK, Note = "Coup de masse latéral" },
	HammerB = { Id = "", Like = ATTACK_2, Note = "Retour de masse" },
	HammerSlam = { Id = "", Like = HEAVY, Note = "Masse abattue à deux mains" },

	-- Magie ---------------------------------------------------------------------------------------
	CastQuick = { Id = "", Like = CAST, Note = "Sort rapide, un bras tendu" },
	CastHeavy = { Id = "", Like = CAST, Note = "Sort puissant, deux mains en avant" },
	CastHeal = { Id = "", Like = CAST, Note = "Bras levé, geste bienveillant" },
	CastGround = { Id = "", Like = CAST, Note = "Frappe le sol pour créer une zone" },
	CastBurst = { Id = "", Like = CAST, Note = "Explosion d'énergie autour de soi" },
	CastChannel = { Id = "", Like = CAST, Note = "Incantation, bras vers le ciel" },
	UltimateCharge = { Id = "", Like = { "Ultimate", "Skill3", "Cast", "Skill" }, Note = "Concentration avant l'ultime" },
}

local AnimationConfig = {
	Clips = Clips,

	-- Animations propres à un mob : [identifiant du mob] = { [clip] = "rbxassetid://…" }
	-- Exemple : Gorath = { Idle = "rbxassetid://TON_ID", Uppercut = "rbxassetid://TON_ID" }
	Mobs = {} :: { [string]: { [string]: string } },

	-- Dossiers cherchés dans le modèle du mob.
	ModelFolders = { "Animations", "Anims", "CombatAnimations", "AnimSaves" },
}

return AnimationConfig
