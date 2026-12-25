--!strict
--[[ Tâches différées de la simulation (en temps simulé, donc déterministes). ]]
local SimTypes = require(script.Parent.SimTypes)

local Scheduler = {}

type Task = { At: number, Order: number, Run: () -> () }
local queues: { [SimTypes.Sim]: { Task } } = setmetatable({}, { __mode = "k" }) :: any

function Scheduler.After(sim: SimTypes.Sim, delay: number, run: () -> ())
	local queue = queues[sim]
	if not queue then
		queue = {}
		queues[sim] = queue
	end
	table.insert(queue, { At = sim.Now + delay, Order = #queue, Run = run })
end

function Scheduler.Update(sim: SimTypes.Sim)
	local queue = queues[sim]
	if not queue or #queue == 0 then
		return
	end
	local due: { Task } = {}
	for index = #queue, 1, -1 do
		if queue[index].At <= sim.Now + 1e-6 then
			table.insert(due, table.remove(queue, index) :: Task)
		end
	end
	table.sort(due, function(a: Task, b: Task)
		if a.At ~= b.At then
			return a.At < b.At
		end
		return a.Order < b.Order
	end)
	for _, item in due do
		item.Run()
	end
end

function Scheduler.Clear(sim: SimTypes.Sim)
	queues[sim] = nil
end

return Scheduler
