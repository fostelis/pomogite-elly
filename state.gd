extends RefCounted

const ITEMS = {"rabbit":"Тряпичный кролик", "ribbon":"Розовая лента", "button":"Синяя пуговица"}
const START_TRUST := 30
var room := 0
var point := Vector2(102, 122)
var trust := START_TRUST
var light: Array[bool] = [true, false, false]
var votes: Array[int] = [-1, -1, -1]
var tools: Array[String] = []
var found: Array[String] = []
var given := ""
var seen: Array[String] = []
var puzzle := [false, false, false]
var consent := false
var befriended := false
var kindness := 0
var player_name := "Друг"
var play_seconds := 0.0
var saved_facing := "down"

func adjust(delta: int) -> void:
    trust = clampi(trust + delta, 0, 100)

func collect(id: String) -> bool:
    if id not in ITEMS or id in found or tools.size() >= 3:
        return false
    found.append(id)
    tools.append(id)
    return true

func hand_over(id: String) -> bool:
    if id not in tools or given != "":
        return false
    tools.erase(id)
    given = id
    if id == "rabbit":
        befriended = true
    return true

func take_back() -> bool:
    if given == "" or tools.size() >= 3:
        return false
    tools.append(given)
    given = ""
    return true

func record_exit() -> void:
    votes[room] = 1 if light[room] else 0

func ending() -> String:
    if trust <= 0:
        return "not_friend"
    if votes.has(-1):
        return ""
    return "parents" if votes.count(1) >= 2 else "friends"

func snapshot() -> Dictionary:
    return {"version":1,"room":room,"position":[point.x,point.y],"trust":trust,
        "light":light.duplicate(),"votes":votes.duplicate(),"tools":tools.duplicate(),
        "found":found.duplicate(),"seen":seen.duplicate(),"given":given,"puzzle":puzzle.duplicate(),
        "consent":consent,"befriended":befriended,"kindness":kindness,"name":player_name,"play_seconds":play_seconds,"facing":saved_facing}

func restore(data: Variant) -> bool:
    if not (data is Dictionary) or data.get("version") != 1:
        return false
    for key in ["room","trust","kindness"]:
        if not (data.get(key) is float or data.get(key) is int):
            return false
    if int(data.room) not in [0,1,2] or int(data.trust) < 1 or int(data.trust) > 100:
        return false
    for key in ["light","votes","tools","found","seen","puzzle","position"]:
        if not (data.get(key) is Array):
            return false
    if data.light.size() != 3 or data.votes.size() != 3 or data.puzzle.size() != 3 or data.position.size() != 2 or data.tools.size() > 3 or data.seen.size() > 200:
        return false
    for i in range(3):
        if not (data.light[i] is bool and data.puzzle[i] is bool) or not (data.votes[i] is int or data.votes[i] is float) or int(data.votes[i]) not in [-1,0,1] or float(data.votes[i]) != int(data.votes[i]):
            return false
    for key in ["consent","befriended"]:
        if not (data.get(key) is bool):
            return false
    if not (data.get("given") is String and data.get("name") is String):
        return false
    if data.given != "" and data.given not in ITEMS:
        return false
    if not data.tools.all(func(v): return v is String and v in ITEMS and data.tools.count(v) == 1 and v in data.found and v != data.given):
        return false
    if not data.found.all(func(v): return v is String and v in ITEMS and data.found.count(v) == 1):
        return false
    if data.given != "" and data.given not in data.found:
        return false
    if not data.seen.all(func(v): return v is String and v.length() <= 60):
        return false
    for p in data.position:
        if not (p is int or p is float) or not is_finite(float(p)):
            return false
    room = int(data.room)
    point = Vector2(clampf(float(data.position[0]), 22, 362),clampf(float(data.position[1]), 70, 183))
    trust = int(data.trust)
    kindness = clampi(int(data.kindness), 0, 3)
    light.assign(data.light)
    votes.assign(data.votes.map(func(v): return int(v)))
    puzzle.assign(data.puzzle)
    tools.assign(data.tools)
    found.assign(data.found)
    seen.assign(data.seen)
    given = data.given
    consent = data.consent
    befriended = data.befriended
    player_name = data.name.left(20)
    var saved_direction: Variant = data.get("facing","down")
    saved_facing = saved_direction if saved_direction in ["down","up","left","right"] else "down"
    var elapsed: Variant = data.get("play_seconds",0.0)
    play_seconds = clampf(float(elapsed),0.0,864000.0) if (elapsed is int or (elapsed is float and is_finite(elapsed))) else 0.0
    return true
