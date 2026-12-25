--!strict
-- Démarre le service de combat et signale les erreurs de configuration dans la sortie.
local CombatService = require(script.Parent.CombatService)
local DefinitionValidator = require(script.Parent.DefinitionValidator)

for _, problem in DefinitionValidator.Check() do
	warn("[Combat3v3] Configuration :", problem)
end
CombatService.Start()
