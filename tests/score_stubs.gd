extends Node
## Pomocné stuby pro tests/test_household_score.gd: minimální „svět“ a „síť“ pro HouseholdScore.source().
## mode: "offline" | "client" | "host". Svět vrací vybranou postavu a na autoritě snapshot podle jména.

var mode := "offline"
var my_sim := ""
var net: Node = null
var sims: Array = []
var selected: Node = null
var authority_snaps := {}   # node name -> Dictionary
var snapshot_calls := []


func is_networked() -> bool:
	return mode != "offline"


func is_authority() -> bool:
	return mode != "client"


func find_sim(n: String) -> Node:
	for s in sims:
		if String(s.name) == n:
			return s
	return null


func get_selected_sim():
	return selected


func score_snapshot(s: Node) -> Dictionary:
	snapshot_calls.append(String(s.name))
	return authority_snaps.get(String(s.name), {"money": 0.0, "conflict": 0.0, "low": 0.0, "secret": 0.0, "letters": 0})
