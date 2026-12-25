extends RefCounted

const COLOURS := ["red", "blue", "green", "yellow", "black", "white", "rust"]
const MARKS := ["circle", "cross", "arrow", "eye", "star", "wave"]

const KINDS := {
	"crate": {"size": [11, 6, 8], "climbable": true, "noun": "crate", "riddle": "a box of slats that once cradled brittle things"},
	"barrel": {"size": [6, 9, 6], "climbable": true, "noun": "barrel", "riddle": "a round belly bound in iron"},
	"sack_pile": {"size": [14, 7, 10], "climbable": true, "noun": "sack pile", "riddle": "tired bags slumped on one another"},
	"pallet_stack": {"size": [12, 8, 10], "climbable": true, "noun": "pallet stack", "riddle": "flat wooden beds piled with nothing asleep on them"},
	"workbench": {"size": [24, 9, 9], "climbable": true, "noun": "workbench", "riddle": "a scarred table that knew every tool"},
	"shelf": {"size": [24, 22, 6], "climbable": false, "noun": "shelf", "riddle": "a ladder of boards that holds but never climbs"},
	"locker": {"size": [9, 19, 6], "climbable": false, "noun": "locker", "riddle": "a tall tin mouth that swallowed coats"},
	"desk": {"size": [14, 8, 8], "climbable": true, "noun": "desk", "riddle": "where ink outranked fire"},
	"chair": {"size": [5, 9, 5], "climbable": false, "noun": "chair", "riddle": "four legs still waiting for someone to sit"},
	"filing_cabinet": {"size": [6, 13, 7], "climbable": true, "noun": "filing cabinet", "riddle": "drawers that remember every name"},
	"table": {"size": [18, 8, 10], "climbable": true, "noun": "table", "riddle": "a flat place where bread was broken"},
	"stove": {"size": [8, 10, 7], "climbable": false, "noun": "stove", "riddle": "a small cousin of the great fire"},
	"boiler": {"size": [30, 26, 18], "climbable": false, "noun": "boiler", "riddle": "an iron lung that breathed steam"},
	"hopper": {"size": [18, 28, 18], "climbable": false, "noun": "hopper", "riddle": "a funnel that fed sand to flame"},
	"mixer": {"size": [20, 14, 16], "climbable": true, "noun": "mixer", "riddle": "a drum that stirred stone like soup"},
	"mould_rack": {"size": [22, 18, 8], "climbable": false, "noun": "mould rack", "riddle": "rows of hollow shapes that taught glass its body"},
	"cutting_wheel": {"size": [12, 13, 9], "climbable": false, "noun": "cutting wheel", "riddle": "a stone that sang against crystal"},
	"lehr": {"size": [40, 16, 16], "climbable": true, "noun": "annealing oven", "riddle": "the long tunnel where glass learned patience"},
	"handcart": {"size": [15, 10, 9], "climbable": true, "noun": "handcart", "riddle": "two wheels with nowhere left to go"},
	"display_case": {"size": [16, 15, 7], "climbable": false, "noun": "display case", "riddle": "a house of glass built to show off glass"},
	"gas_cylinder": {"size": [4, 14, 4], "climbable": false, "noun": "gas cylinder", "riddle": "a slim steel bottle no one would drink"}
}

const ROOMS := {
	"batch_house": {"name": "Batch House", "riddle": "where sand, soda and lime were married", "size": [[140, 200], [120, 160]], "height": 80,
		"wall": [["sack_pile", 3, 6], ["shelf", 1, 3], ["hopper", 1, 2]], "floor": [["mixer", 2, 3], ["handcart", 1, 3], ["sack_pile", 1, 3], ["barrel", 2, 4]]},
	"mould_store": {"name": "Mould Store", "riddle": "where empty shapes slept waiting to be filled", "size": [[120, 180], [120, 160]], "height": 60,
		"wall": [["mould_rack", 4, 7], ["crate", 2, 4]], "floor": [["mould_rack", 1, 3], ["crate", 3, 6], ["handcart", 1, 2]]},
	"cutting_shop": {"name": "Cutting Shop", "riddle": "where wheels drew stars into crystal", "size": [[160, 220], [120, 160]], "height": 60,
		"wall": [["workbench", 2, 4], ["shelf", 2, 3]], "floor": [["cutting_wheel", 4, 7], ["barrel", 1, 3], ["chair", 2, 4]]},
	"engraving_studio": {"name": "Engraving Studio", "riddle": "where the patient hand wrote on water made hard", "size": [[100, 140], [100, 130]], "height": 45,
		"wall": [["workbench", 2, 3], ["display_case", 1, 2], ["shelf", 1, 2]], "floor": [["cutting_wheel", 1, 2], ["chair", 2, 4], ["table", 1, 2]]},
	"packing_room": {"name": "Packing Room", "riddle": "where every bright thing was wrapped in straw", "size": [[150, 220], [120, 170]], "height": 60,
		"wall": [["shelf", 2, 4], ["pallet_stack", 2, 4], ["workbench", 1, 2]], "floor": [["crate", 5, 9], ["handcart", 1, 3], ["pallet_stack", 1, 3]]},
	"warehouse": {"name": "Warehouse", "riddle": "the wide dark belly where the goods waited for trains", "size": [[220, 280], [160, 220]], "height": 90,
		"wall": [["shelf", 4, 7], ["pallet_stack", 2, 5]], "floor": [["crate", 7, 12], ["barrel", 3, 7], ["pallet_stack", 2, 5], ["handcart", 1, 2]]},
	"boiler_room": {"name": "Boiler Room", "riddle": "where water was angered into cloud", "size": [[130, 180], [120, 150]], "height": 70,
		"wall": [["gas_cylinder", 2, 5], ["workbench", 1, 1]], "floor": [["boiler", 1, 2], ["barrel", 2, 4], ["handcart", 1, 1]]},
	"workshop": {"name": "Workshop", "riddle": "where broken iron came to be forgiven", "size": [[120, 170], [110, 150]], "height": 55,
		"wall": [["workbench", 2, 4], ["shelf", 1, 3], ["locker", 1, 3]], "floor": [["barrel", 1, 3], ["gas_cylinder", 1, 3], ["crate", 1, 3], ["chair", 1, 2]]},
	"laboratory": {"name": "Laboratory", "riddle": "where colour was measured in thimbles", "size": [[100, 140], [100, 130]], "height": 45,
		"wall": [["workbench", 2, 3], ["shelf", 2, 3], ["stove", 1, 1]], "floor": [["table", 1, 2], ["chair", 1, 3], ["gas_cylinder", 1, 2]]},
	"foreman_office": {"name": "Foreman's Office", "riddle": "where one man counted the hours of all the others", "size": [[80, 120], [80, 110]], "height": 40,
		"wall": [["filing_cabinet", 2, 4], ["shelf", 1, 2], ["locker", 0, 1]], "floor": [["desk", 1, 2], ["chair", 2, 3]]},
	"canteen": {"name": "Canteen", "riddle": "where soup steamed and the furnace was cursed", "size": [[140, 200], [120, 150]], "height": 50,
		"wall": [["stove", 1, 2], ["shelf", 1, 2]], "floor": [["table", 4, 6], ["chair", 6, 10]]},
	"locker_room": {"name": "Locker Room", "riddle": "where men took off the street and put on the fire", "size": [[110, 160], [100, 130]], "height": 40,
		"wall": [["locker", 8, 14]], "floor": [["table", 1, 2], ["chair", 2, 5], ["crate", 0, 2]]},
	"archive": {"name": "Archive", "riddle": "where paper outlived the glass it described", "size": [[110, 160], [100, 140]], "height": 45,
		"wall": [["shelf", 4, 7], ["filing_cabinet", 3, 6]], "floor": [["desk", 1, 1], ["crate", 2, 5], ["chair", 1, 2]]},
	"annealing_gallery": {"name": "Annealing Gallery", "riddle": "where heat was let go slowly, lest hearts should crack", "size": [[220, 280], [110, 140]], "height": 60,
		"wall": [["shelf", 1, 3], ["gas_cylinder", 1, 3]], "floor": [["lehr", 2, 3], ["handcart", 2, 4]]},
	"showroom": {"name": "Showroom", "riddle": "where buyers in clean shoes admired what dirty hands had made", "size": [[120, 180], [110, 150]], "height": 50,
		"wall": [["display_case", 4, 7]], "floor": [["display_case", 1, 3], ["table", 1, 2], ["chair", 2, 4]]}
}
