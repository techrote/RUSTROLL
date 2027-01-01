extends Node3D
## Purely decorative diegetic meter for the fictional one-wheel game actor.
## Four spatially distinct cells remain readable without relying on hue.
## Consumes only the existing applied charge; no input, contacts or gameplay.
const CELLS:=4
const CELL_WIDTH:=.115
const CELL_PITCH:=.145
var panels:Array[Array]=[]
var last_charge:float=-1.0
var _warm:StandardMaterial3D
var _full:StandardMaterial3D

func _material(color:Color,emission:float=0.0)->StandardMaterial3D:
	var m:=StandardMaterial3D.new()
	m.albedo_color=color
	m.roughness=.75
	if emission>0.0:
		m.emission_enabled=true
		m.emission=color
		m.emission_energy_multiplier=emission
	return m

func _box(parent:Node3D,mesh:BoxMesh,material:Material,at:Vector3)->MeshInstance3D:
	var node:=MeshInstance3D.new()
	node.mesh=mesh
	node.material_override=material
	node.position=at
	parent.add_child(node)
	return node

func _ready()->void:
	var backing:=_material(Color("#2a3331"))
	_warm=_material(Color("#f2b753"),1.4)
	_full=_material(Color("#bde7a0"),1.8)
	var plate:=BoxMesh.new()
	plate.size=Vector3(.62,.125,.035)
	var fill:=BoxMesh.new()
	fill.size=Vector3(CELL_WIDTH,.083,.025)
	# All four viewpoints: rear, front and flank panels on the actual shell.
	for spec in [[Vector3(0,1.085,.348),0.0],[Vector3(0,1.085,-.348),PI],[Vector3(.438,1.085,0),PI/2.0],[Vector3(-.438,1.085,0),-PI/2.0]]:
		var panel:=Node3D.new()
		panel.position=spec[0]
		panel.rotation.y=spec[1]
		add_child(panel)
		_box(panel,plate,backing,Vector3.ZERO)
		var cells:Array[MeshInstance3D]=[]
		for i in CELLS:
			var x:float=(i-1.5)*CELL_PITCH
			var cell:=_box(panel,fill,_warm,Vector3(x,0,.026))
			cell.name="ChargeCell%d"%i
			cells.append(cell)
		panels.append(cells)
	set_charge(0.0)

func set_charge(applied_charge:float)->void:
	var value:=clampf(applied_charge,0.,1.) if is_finite(applied_charge) else 0.0
	if is_equal_approx(last_charge,value): return
	last_charge=value
	for cells in panels:
		for i in CELLS:
			var ratio:=clampf(value*CELLS-i,0.,1.)
			var cell:MeshInstance3D=cells[i]
			cell.visible=ratio>1e-5
			# Fill grows from one fixed edge of each cell; no hue-only encoding.
			cell.scale.x=maxf(.001,ratio)
			cell.position.x=(i-1.5)*CELL_PITCH-(1.-ratio)*CELL_WIDTH*.5
			cell.material_override=_full if value>=1.0 else _warm

