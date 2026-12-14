@tool
extends Resource

@export var id: String
@export_range(1, 10000000, 1, "or_greater") var hp: int = 1
@export_range(1, 99, 1, "or_greater") var steps: int = 1
@export_range(0, 1000, 1, "or_greater") var reward: int = 0
@export var skills: Array[String] = []
## Empty uses the mode's normal route rewards.
@export var route_rewards: Array[int] = []


func to_runtime(default_rewards: Array) -> Dictionary:
	return {"id": id, "hp": hp, "steps": steps, "reward": reward,
		"skills": skills.duplicate(), "custom_route_rewards": not route_rewards.is_empty(),
		"route_rewards": default_rewards.duplicate() if route_rewards.is_empty() else route_rewards.duplicate()}

