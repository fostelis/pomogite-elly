extends RefCounted

const State = preload("res://state.gd")
const FOLDER := "user://saves"
var folder := FOLDER

func save(state, kind: String) -> bool:
    if not state.light[state.room] or state.trust <= 0:
        return false
    if DirAccess.make_dir_recursive_absolute(folder) != OK:
        return false
    var stamp := int(Time.get_unix_time_from_system() * 1000000)
    var id := "%020d-%s" % [stamp,kind]
    while FileAccess.file_exists(folder.path_join(id + ".json")):
        stamp += 1
        id = "%020d-%s" % [stamp,kind]
    var target := folder.path_join(id + ".json")
    var partial := target + ".part"
    var f := FileAccess.open(partial,FileAccess.WRITE)
    if f == null:
        return false
    var data: Dictionary = state.snapshot()
    data["date"] = Time.get_datetime_string_from_system(false,true)
    data["kind"] = kind
    f.store_string(JSON.stringify(data))
    f.flush()
    var ok := f.get_error() == OK
    f.close()
    if not ok:
        DirAccess.remove_absolute(partial)
        return false
    return DirAccess.rename_absolute(partial,target) == OK

func slots() -> Array:
    var result := []
    if not DirAccess.dir_exists_absolute(folder):
        return result
    for path in DirAccess.get_files_at(folder):
        if not path.ends_with(".json"):
            continue
        var full := folder.path_join(path)
        var file := FileAccess.open(full,FileAccess.READ)
        if file == null or file.get_length() > 65536:
            continue
        var parser := JSON.new()
        if parser.parse(file.get_as_text()) != OK:
            continue
        var data: Variant = parser.data
        var state := State.new()
        if state.restore(data):
            result.append({"state":state,"id":path,"date":str(data.get("date","")).left(16),"kind":data.get("kind","")})
    result.sort_custom(func(a,b): return a.id > b.id)
    return result
