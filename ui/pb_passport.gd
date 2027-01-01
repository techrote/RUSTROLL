extends RefCounted
## Read-only view of validated, already banked progression data. Legacy
## records are separately labeled and never counted as an equipment family.
const GROUPS:=["bare","skid","skid-serviced","legacy"]
const LABELS:=["Bare","Skid","Serviced","Legacy (unknown)"]

static func best_record(bests:Dictionary,route_name:String,group:String,assist:int=-1)->Dictionary:
	var result:Dictionary={}
	for key in bests:
		var fields:PackedStringArray=key.split(":")
		if fields.size()<2 or fields[0]!=route_name: continue
		var family:String=fields[2] if fields.size()==3 else "bare"
		var aid:int=fields[1].to_int()
		if family!=group or (assist>=0 and aid!=assist): continue
		var score:int=int(bests[key])
		# Ties use the lower aid value, independent of save insertion order.
		if result.is_empty() or score>result.score or (score==result.score and aid<result.assist):
			result={"score":score,"assist":aid}
	return result

static func route_line(bests:Dictionary,route_name:String,assist:int)->String:
	var fields:Array[String]=[]
	for i in GROUPS.size():
		var rec:=best_record(bests,route_name,GROUPS[i],assist)
		var value:="—"
		if not rec.is_empty():
			value=str(rec.score)
			if assist<0: value+=" (%d%%)"%rec.assist
		fields.append(LABELS[i]+" "+value)
	return route_name.capitalize()+" | "+" · ".join(fields)

static func mastery_text(mask:int,bonus:int)->String:
	match mask:
		0: return "Need banked bare AND skid-family runs for +%d"%bonus
		1: return "Next: bank skid (worn or serviced) for +%d"%bonus
		2: return "Next: bank bare wheel for +%d"%bonus
		3: return "Equipment mastery earned"
	return "Unknown equipment record"

