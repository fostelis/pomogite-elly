extends Node2D

const State = preload("res://state.gd")
const Story = preload("res://story.gd")
const ScriptText = preload("res://revision_story.gd")
const EllieChoices = preload("res://elly_choices.gd")
const Store = preload("res://save_store.gd")
const SCALE := 1280.0/384.0
const CREAM := Color("#f3ded1")
const SOFT := Color("#c1a8b7")
const PINK := Color("#e8a7b3")
const GOLD := Color("#e9ba8d")
const UI_INK := Color("#171323")
const UI_BORDER := Color("#594151")
const FONT = preload("res://assets/Body.ttf")
const TITLE = preload("res://assets/Title.ttf")
const SETTINGS_PATH := "user://settings.cfg"
const MUSIC_GAIN_DB := 2.0

var state = State.new()
var disks = Store.new()
var active := false
var page := "menu"
var textures: Dictionary = {}
var settings := {"music":0.55,"sfx":0.62,"text":17.0,"fullscreen":false}
var music := AudioStreamPlayer.new()
var sounds: Array[AudioStreamPlayer] = []
var root: Control
var overlay: Control
var dtext: Label
var dnext: Label
var options_ui: VBoxContainer
var input_name: LineEdit
var lines: Array = []
var choices: Array = []
var after: Callable
var line_index := 0
var chars := 0.0
var blip := 0
var end_id := ""
var selected := ""
var flash := ""
var flash_time := 0.0
var age := 0.0
var gait := 0.0
var facing := "down"
var moving := false
var emotional := ""
var dim := 0.0
var trust_delta := 0
var trust_time := 0.0
var play_seconds := 0.0
var shown_choices: Array[int] = []

func _ready() -> void:
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    for i in range(3):
        for light_name in ["light","dark"]:
            tex("room%d_%s"%[i,light_name])
        for prefix in Story.CREATURE_TEX:
            tex("%s%d"%[prefix,i])
    for f in ["idle","down_a","down_b","down_mid","up_a","up_b","up_mid","left_a","left_b","right_a","right_b","smile","tears","up_idle","right_idle","left_idle","right_mid","left_mid"]:
        tex("elly_"+f)
    tex("mom")
    tex("dad")
    var cfg := ConfigFile.new()
    if cfg.load(SETTINGS_PATH) == OK:
        for k in settings:
            settings[k] = cfg.get_value("settings",k,settings[k])
        for k in ["music","sfx"]:
            settings[k] = clampf(float(settings[k]),0,1)
        settings.text = clampf(float(settings.text),10,80)
    music.stream = preload("res://assets/ambience.wav")
    if music.stream is AudioStreamWAV:
        music.stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
        music.stream.loop_end = 32 * 22050
    add_child(music)
    if DisplayServer.get_name() != "headless":
        music.play()
    for i in range(6):
        var p := AudioStreamPlayer.new()
        add_child(p)
        sounds.append(p)
    apply_settings(false)
    var layer := CanvasLayer.new()
    add_child(layer)
    root = Control.new()
    root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layer.add_child(root)
    show_menu()

func tex(key: String) -> Texture2D:
    if not textures.has(key):
        textures[key] = load("res://assets/"+key+".png")
    return textures[key]

func apply_settings(save_it: bool) -> void:
    var music_level := float(settings.music)
    music.volume_db = -80.0 if music_level <= 0.001 else linear_to_db(music_level) + MUSIC_GAIN_DB
    if not OS.has_feature("headless") and DisplayServer.get_name() != "headless":
        DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if settings.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
    if save_it:
        var cfg := ConfigFile.new()
        for k in settings:
            cfg.set_value("settings",k,settings[k])
        cfg.save(SETTINGS_PATH)

func sfx(key: String) -> void:
    if settings.sfx <= 0.001 or DisplayServer.get_name() == "headless":
        return
    for p in sounds:
        if not p.playing:
            p.stream = load("res://assets/"+key+".wav")
            p.volume_db = linear_to_db(maxf(0.0001,float(settings.sfx)))
            p.play()
            return

func _physics_process(dt: float) -> void:
    age += dt
    flash_time = maxf(0,flash_time-dt)
    dim = move_toward(dim,0.0,dt*1.9)
    trust_time = maxf(0,trust_time-dt)
    if page == "dialog" and dtext != null and is_instance_valid(dtext) and line_index < lines.size():
        var last := int(chars)
        chars = minf(float(dtext.text.length()),chars + dt * float(settings.text))
        if last != int(chars):
            dtext.visible_characters = int(chars)
            if int(chars) / 4 != blip:
                blip = int(chars) / 4
                sfx("blip")
        if chars >= dtext.text.length() and dnext.text.is_empty():
            reveal_choices()
    if active and page in ["play","dialog"] and end_id == "":
        play_seconds += dt
    if page == "play":
        var v := Vector2(float(down(KEY_D,KEY_RIGHT))-float(down(KEY_A,KEY_LEFT)),float(down(KEY_S,KEY_DOWN))-float(down(KEY_W,KEY_UP)))
        drive_elly(v,dt)
        var item: Array = nearest()
        selected = "" if item.is_empty() else str(item[0])
    else:
        moving = false
    queue_redraw()

func drive_elly(axis: Vector2,dt: float) -> void:
    if axis.is_zero_approx():
        moving = false
        gait = 0.0
        return
    var origin: Vector2 = state.point
    moving = move_elly(axis.normalized()*dt*73.0)
    var traveled: Vector2 = state.point-origin
    var before := facing
    update_facing(traveled if moving else axis)
    if not moving:
        gait = 0.0
        return
    if facing != before:
        gait = 0.0
    var recent := int(gait/5.5)
    gait += traveled.length()
    if int(gait/5.5) != recent and int(gait/5.5)%2 == 0:
        sfx("step")

func down(a: int,b: int) -> bool:
    return Input.is_physical_key_pressed(a) or Input.is_key_pressed(b)

func update_facing(v: Vector2) -> void:
    if is_zero_approx(v.length_squared()):
        return
    if absf(v.x) > absf(v.y)+0.01 or (absf(absf(v.x)-absf(v.y)) < 0.01 and facing in ["left","right"]):
        facing = "left" if v.x < 0 else "right"
    else:
        facing = "up" if v.y < 0 else "down"

func standable(p: Vector2) -> bool:
    if p.x < 24 or p.x > 360 or p.y < 70 or p.y > 183:
        return false
    for rect in Story.SOLID[state.room]:
        if rect.grow(3).has_point(p):
            return false
    return true

func move_elly(delta: Vector2) -> bool:
    var previous: Vector2 = state.point
    for offset in [Vector2(delta.x,0),Vector2(0,delta.y)]:
        var at: Vector2 = state.point + offset
        if standable(at):
            state.point = at
    return previous.distance_squared_to(state.point) > 0.0001

func eligible(id: String) -> bool:
    if id == "monster":
        return not state.light[state.room]
    if id == "reflect":
        return clue_count(state.room) >= 1
    return true

func nearest() -> Array:
    var match_item := []
    var dist := 24.0
    for q in Story.OBJECTS[state.room]:
        var d: float = state.point.distance_to(q[1])
        if eligible(q[0]) and d < dist:
            match_item = q
            dist = d
    return match_item

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and page == "play":
        var q: Array = nearest()
        if not q.is_empty() and (get_global_mouse_position()/SCALE).distance_to(Vector2(q[3][0],q[3][1])) < 19:
            handle_item(q[0])
        return
    if not (event is InputEventKey) or not event.pressed or event.echo:
        return
    var key: int = event.physical_keycode if event.physical_keycode else event.keycode
    if key == KEY_F11:
        settings.fullscreen = not settings.fullscreen
        apply_settings(true)
        return
    if page == "dialog":
        if key == KEY_E or key == KEY_ENTER or key == KEY_SPACE:
            advance()
        elif key >= KEY_1 and key <= KEY_5:
            var index: int = key-KEY_1
            if index < shown_choices.size():
                pick(shown_choices[index])
        return
    if page == "play":
        match key:
            KEY_E,KEY_ENTER,KEY_SPACE:
                var q: Array = nearest()
                if not q.is_empty():
                    handle_item(q[0])
            KEY_I:
                inventory()
            KEY_ESCAPE:
                pause_game()
            KEY_H:
                hint()
            KEY_F5:
                save_game("manual")
        return
    if key == KEY_ESCAPE:
        match page:
            "inventory","pause": show_play()
            "settings","load":
                if active and end_id.is_empty(): pause_game()
                else: show_menu()
            "name": show_menu()
    elif key == KEY_I and page == "inventory":
        show_play()

func _draw() -> void:
    if textures.is_empty():
        return
    var r: int = state.room if active else 0
    var lit: bool = state.light[r] if active else false
    var bg := tex("room%d_%s" % [r,"light" if lit else "dark"])
    draw_texture_rect(bg,Rect2(0,0,1280,720),false)
    if active:
        draw_world(r,lit)
        if page in ["play","dialog","inventory","pause"]:
            draw_hud()
    else:
        draw_rect(Rect2(0,0,1280,720),Color(0.035,0.024,0.060,0.27))
        draw_texture_rect(tex("elly_idle"),Rect2(782,342,112,144),false,Color("#d2b8cc"))
    if dim > 0:
        draw_rect(Rect2(0,0,1280,720),Color(0.022,0.018,0.037,dim))

func draw_world(r: int,lit: bool) -> void:
    for q in Story.OBJECTS[r]:
        if not eligible(q[0]):
            continue
        var p := Vector2(q[3][0],q[3][1])*SCALE
        var glow := Color(GOLD,0.25 + 0.13*sin(age*2)) if lit else Color("#bc9ac76e")
        draw_rect(Rect2(p-Vector2(4,4),Vector2(8,8)),glow)
        draw_rect(Rect2(p-Vector2(2,2),Vector2(4,4)),GOLD if lit else Color("#cdb5d4"))
        if q[0] == selected and page == "play":
            draw_rect(Rect2(p-Vector2(10,10),Vector2(20,20)),Color(GOLD,0.85),false,2.0)
    var cast := []
    if not lit and end_id == "":
        var monster_spot: Vector2 = Story.CREATURE_FEET[r]
        var mframe := 2 if fmod(age,5.1) > 4.83 else int(age*1.4)%2
        var creature_tint := Color.WHITE if has_flag("ready",r) else Color(0.75,0.70,0.84,0.74)
        cast.append([monster_spot,tex("%s%d"%[Story.CREATURE_TEX[r],mframe]),Vector2(50,54),creature_tint])
    if end_id == "friends":
        for i in range(3):
            cast.append([Vector2(198+43*i,151+8*(i%2)),tex("%s0"%Story.CREATURE_TEX[i]),Vector2(50,54),Color.WHITE])
    if end_id == "parents":
        cast.append([Vector2(292,140),tex("mom"),Vector2(36,47),Color.WHITE])
        cast.append([Vector2(326,145),tex("dad"),Vector2(36,47),Color.WHITE])
    var sprite := ellie_frame()
    cast.append([state.point,tex("elly_"+sprite),Vector2(28,36),Color.WHITE if lit else Color("#d1bed6"),"elly"])
    cast.sort_custom(func(a,b):return a[0].y < b[0].y)
    for c in cast:
        var v: Vector2 = c[0]
        var sprite_size: Vector2 = c[2]
        var edge: Vector2 = Vector2(roundf(v.x-sprite_size.x/2),roundf(v.y-sprite_size.y+3))
        draw_set_transform(v*SCALE,0,Vector2(1.0,0.32))
        draw_circle(Vector2.ZERO,24 if sprite_size.x < 40 else 37,Color(0.025,0.02,0.035,0.38))
        draw_set_transform(Vector2.ZERO)
        if c.size() == 5:
            var foot := (v*SCALE).round()
            draw_texture_rect(c[1],Rect2(foot-Vector2(42,99),sprite_size*3.0),false,c[3])
        else:
            draw_texture_rect(c[1],Rect2(edge*SCALE,sprite_size*SCALE),false,c[3])

func ellie_frame() -> String:
    if moving:
        var phase := int(gait/5.5)%4
        if phase == 0: return facing+"_a"
        if phase == 2: return facing+"_b"
        return facing+"_mid"
    # No front-facing emotion may override a side/back pose during a talk.
    if emotional != "" and facing=="down" and page!="play":
        return emotional
    return "idle" if facing == "down" else facing+"_idle"

func draw_hud() -> void:
    draw_rect(Rect2(0,0,1280,78),Color("#15111eec"))
    draw_rect(Rect2(0,77,1280,1),UI_BORDER)
    txt(Vector2(33,28),Story.TITLES[state.room],14,GOLD)
    txt(Vector2(32,59),Story.NAMES[state.room],29,CREAM,true)
    txt(Vector2(295,29),"ДОВЕРИЕ ЭЛЛИ",14,PINK)
    draw_rect(Rect2(295,42,183,12),Color("#362638"))
    draw_rect(Rect2(295,42,1.83*float(state.trust),12),PINK)
    txt(Vector2(494,55),"%d%%"%state.trust,20,CREAM)
    if trust_time > 0:
        txt(Vector2(555,55),"%+d"%trust_delta,19,Color("#a8c299") if trust_delta > 0 else Color("#f199a1"))
    var light_str := "СВЕТ ВКЛЮЧЁН" if state.light[state.room] else "СВЕТ ВЫКЛЮЧЕН"
    txt(Vector2(846,34),light_str,14,GOLD if state.light[state.room] else SOFT)
    for i in range(3):
        var vote: int = state.votes[i]
        var dot := GOLD if vote == 1 else (Color("#9a83b1") if vote == 0 else Color("#433044"))
        draw_rect(Rect2(848+25*i,46,16,6),dot)
    txt(Vector2(1072,34),"I  Инвентарь",15,CREAM)
    txt(Vector2(1072,57),"Esc  Пауза",15,SOFT)
    if page != "play":
        return
    draw_rect(Rect2(0,647,1280,73),Color("#15111eee"))
    draw_rect(Rect2(0,647,1280,1),UI_BORDER)
    var prompt := ""
    var item: Array = nearest()
    if not item.is_empty():
        prompt = "[E]  "+item[2]
    var desc: String = flash if flash_time > 0 else room_goal()
    if prompt != "":
        txt(Vector2(32,675),prompt,21,GOLD)
        txt(Vector2(33,701),desc,15,SOFT)
    else:
        txt(Vector2(32,686),desc,19,CREAM)
    txt(Vector2(1011,682),"H  Подсказка   ·   F5  Сохранить",14,SOFT)

func txt(pos: Vector2, s: String, size: int, color: Color, heading := false) -> void:
    draw_string(TITLE if heading else FONT,pos,s,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func new_overlay(next: String) -> void:
    if overlay != null and is_instance_valid(overlay):
        overlay.name = "OldPanel"
        root.remove_child(overlay)
        overlay.queue_free()
    page = next
    if next != "play":
        moving = false
        gait = 0.0
    overlay = Control.new()
    overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
    root.add_child(overlay)
    overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    overlay.theme = theme_ui()
    input_name = null

func style(bg: Color, border: Color, border_w := 1) -> StyleBoxFlat:
    var s := StyleBoxFlat.new()
    s.bg_color = bg
    s.border_color = border
    s.set_border_width_all(border_w)
    s.content_margin_left = 16
    s.content_margin_right = 16
    s.content_margin_top = 7
    s.content_margin_bottom = 7
    return s

func theme_ui() -> Theme:
    var t := Theme.new()
    t.default_font = FONT
    t.default_font_size = 20
    t.set_color("font_color","Label",CREAM)
    t.set_color("font_color","Button",CREAM)
    t.set_color("font_hover_color","Button",Color("#fff6e9"))
    t.set_color("font_pressed_color","Button",Color("#fff6e9"))
    t.set_color("font_focus_color","Button",CREAM)
    t.set_color("font_disabled_color","Button",Color("#8d7786"))
    t.set_stylebox("normal","Button",style(Color("#2e2336"),UI_BORDER))
    t.set_stylebox("hover","Button",style(Color("#52364b"),Color("#be8899")))
    t.set_stylebox("pressed","Button",style(Color("#704458"),PINK))
    t.set_stylebox("disabled","Button",style(Color("#221c2a"),Color("#382938")))
    t.set_stylebox("focus","Button",style(Color(0,0,0,0),GOLD))
    t.set_stylebox("panel","PanelContainer",style(UI_INK,UI_BORDER))
    t.set_stylebox("normal","LineEdit",style(Color("#2e2336"),UI_BORDER))
    t.set_stylebox("focus","LineEdit",style(Color(0,0,0,0),GOLD))
    return t

func shade(a := 0.58) -> void:
    var bg := ColorRect.new()
    bg.color = Color(0.035,0.025,0.056,a)
    bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
    overlay.add_child(bg)
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func panel(rect: Rect2, gap := 9, tight := false) -> VBoxContainer:
    var p := PanelContainer.new()
    p.position = rect.position
    p.size = rect.size
    overlay.add_child(p)
    var margin := MarginContainer.new()
    for n in ["left","right","top","bottom"]:
        margin.add_theme_constant_override("margin_"+n,(4 if tight else 12) if n in ["top","bottom"] else 14)
    p.add_child(margin)
    var box := VBoxContainer.new()
    box.add_theme_constant_override("separation",gap)
    margin.add_child(box)
    return box

func label(box: Control, s: String, size := 20, color := CREAM, heading := false) -> Label:
    var l := Label.new()
    l.text = s
    l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    l.add_theme_color_override("font_color",color)
    l.add_theme_font_size_override("font_size",size)
    if heading:
        l.add_theme_font_override("font",TITLE)
    box.add_child(l)
    return l

func button(box: Control, s: String, action: Callable, disabled := false) -> Button:
    var b := Button.new()
    b.text = s
    b.alignment = HORIZONTAL_ALIGNMENT_LEFT
    b.custom_minimum_size.y = 42
    b.disabled = disabled
    b.pressed.connect(func():sfx("click"); action.call())
    box.add_child(b)
    return b

func show_menu() -> void:
    active = false
    end_id = ""
    reset_motion("down")
    new_overlay("menu")
    shade(0.23)
    var b := panel(Rect2(69,108,520,498),13)
    label(b,"НОЧНАЯ ИСТОРИЯ  /  ДЕМО",16,GOLD)
    label(b,"Помогите Элли",53,CREAM,true)
    label(b,"Дом ночью звучит совсем иначе.",21,SOFT)
    label(b,"Три комнаты. Ни одного скримера.",17,SOFT)
    button(b,"Новая игра",show_name)
    button(b,"Продолжить",show_load,disks.slots().is_empty())
    button(b,"Настройки",func(): show_settings(show_menu))
    button(b,"Выход",func(): get_tree().quit())
    label(b,"WASD / стрелки  ·  E взаимодействие  ·  I вещи",14,SOFT)

func show_name() -> void:
    new_overlay("name")
    shade()
    var b := panel(Rect2(363,208,554,265),12)
    label(b,"ЭЛЛИ",15,GOLD)
    label(b,"Ты кто? Как тебя зовут?",32,CREAM,true)
    label(b,"Можно не называть настоящее имя.",17,SOFT)
    input_name = LineEdit.new()
    input_name.max_length = 20
    input_name.placeholder_text = "Друг"
    b.add_child(input_name)
    input_name.text_submitted.connect(func(_value): start_game())
    button(b,"Поздороваться",start_game)
    button(b,"Назад",show_menu)
    input_name.grab_focus()

func start_game() -> void:
    var nickname := "" if input_name == null else input_name.text.strip_edges()
    state = State.new()
    if not nickname.is_empty():
        state.player_name = nickname.left(20)
    active = true
    end_id = ""
    flash = ""
    flash_time = 0
    reset_motion("down")
    play_seconds = 0.0
    var intro: Array = [["Элли","{имя}? Я думала, ты — часть моего сна. Хорошо, что ты ещё здесь."]]
    intro.append_array(ScriptText.ARRIVE[0])
    dialog(intro,elly_responses(EllieChoices.OPENING,opening_answer))

func elly_responses(entries: Array, on_answer: Callable) -> Array:
    var responses := []
    for option in entries:
        var response: Array = option
        responses.append([response[0],func(): on_answer.call(response),true])
    return responses

func reset_motion(direction: String) -> void:
    facing = direction
    emotional = ""
    moving = false
    gait = 0.0

func opening_answer(response: Array) -> void:
    if not adjust_trust(int(response[2])): return
    dialog([["Элли",response[1]],["Элли","Постой со мной еще чуть-чуть. Я ещё не поняла, что тут настоящее."]],[],start_checkpoint)

func start_checkpoint() -> void:
    if page == "play":
        save_game("auto")
        note("Подойди к предмету и нажми E.",4)

func show_play() -> void:
    emotional = ""
    new_overlay("play")

func pause_game() -> void:
    new_overlay("pause")
    shade()
    var b := panel(Rect2(427,185,426,350),10)
    label(b,Story.NAMES[state.room].to_upper(),15,GOLD)
    label(b,"Пауза",37,CREAM,true)
    button(b,"Вернуться",show_play)
    button(b,"Сохранить сейчас",func(): show_play(); save_game("manual"),not state.light[state.room])
    button(b,"Загрузить сохранение",show_load,disks.slots().is_empty())
    button(b,"Настройки",func(): show_settings(pause_game))
    button(b,"Главное меню",show_menu)
    if not state.light[state.room]:
        label(b,"Запись доступна только при свете.",15,SOFT)

func show_load() -> void:
    new_overlay("load")
    shade()
    var b := panel(Rect2(320,125,640,470),12)
    label(b,"Следы в доме",38,CREAM,true)
    label(b,"Точки сохранения при свете",17,SOFT)
    var sc := ScrollContainer.new()
    sc.custom_minimum_size.y = 265
    sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    b.add_child(sc)
    var slots := VBoxContainer.new()
    slots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    slots.add_theme_constant_override("separation",6)
    sc.add_child(slots)
    for entry in disks.slots():
        button(slots,"%s   ·   %s   ·   %s" % [entry.date,Story.NAMES[entry.state.room],"Авто" if entry.kind == "auto" else "Вручную"],func(): load_game(entry.state))
    button(b,"Назад",func():
        if active and end_id == "": pause_game()
        elif end_id != "": show_ending()
        else: show_menu())
    
func load_game(saved) -> void:
    state = saved
    active = true
    end_id = ""
    reset_motion(state.saved_facing)
    play_seconds = state.play_seconds
    show_play()
    if not standable(state.point):
        state.point = Vector2(42,123) if state.room > 0 else Vector2(102,122)
    note("Сохранение загружено.")

func show_settings(back: Callable) -> void:
    new_overlay("settings")
    shade()
    var b := panel(Rect2(375,124,530,465),9)
    label(b,"Настройки",39,CREAM,true)
    slider(b,"Фоновая музыка","music",0.0,1.0,0.05)
    slider(b,"Звуковые эффекты","sfx",0.0,1.0,0.05)
    slider(b,"Скорость текста","text",10.0,80.0,2.0)
    var check := CheckButton.new()
    check.text = "Полноэкранный режим (F11)"
    check.button_pressed = settings.fullscreen
    check.toggled.connect(func(value): settings.fullscreen = value; apply_settings(true))
    b.add_child(check)
    label(b,"WASD / стрелки · E / Enter · I · H · F5",16,SOFT)
    button(b,"Назад",back)

func slider(box: Control,title: String,key: String,lo: float,hi: float,step_value: float) -> void:
    var caption := label(box,title)
    var s := HSlider.new()
    s.min_value = lo
    s.max_value = hi
    s.step = step_value
    s.value = float(settings[key])
    s.custom_minimum_size.y = 32
    s.value_changed.connect(func(value):
        settings[key] = value
        caption.text = "%s  ·  %d%s" % [title,int(value if key=="text" else value*100),"" if key=="text" else "%"]
        apply_settings(true))
    box.add_child(s)

func inventory() -> void:
    new_overlay("inventory")
    shade()
    var b := panel(Rect2(368,164,544,372),12)
    label(b,"Карманы Элли",36,CREAM,true)
    label(b,"%d / 3  ·  предметы для разговора"%state.tools.size(),17,SOFT)
    for i in range(3):
        label(b,("%d   "%(i+1))+(State.ITEMS[state.tools[i]] if i < state.tools.size() else "Пусто"),23,GOLD if i < state.tools.size() else SOFT)
    button(b,"Закрыть  [I]",show_play)

func dialog(script_lines: Array, responses: Array = [], continuation: Callable = Callable()) -> void:
    new_overlay("dialog")
    lines = script_lines
    choices = responses
    after = continuation
    line_index = 0
    build_dialog()

func build_dialog() -> void:
    new_overlay("dialog")
    shown_choices.clear()
    if line_index == lines.size()-1:
        for i in range(choices.size()):
            if choices[i][2]:
                shown_choices.append(i)
    var many := not shown_choices.is_empty()
    var h: int = (110+shown_choices.size()*38) if many else 154
    var b := panel(Rect2(113,704-h,1054,h),3,true)
    label(b,str(lines[line_index][0]).to_upper(),13,GOLD)
    dtext = label(b,with_player_name(str(lines[line_index][1])),22,CREAM)
    dtext.custom_minimum_size.y = 53
    dtext.visible_characters = 0
    dnext = label(b,"",13,SOFT)
    options_ui = VBoxContainer.new()
    options_ui.add_theme_constant_override("separation",2)
    b.add_child(options_ui)
    if not many:
        var proceed := button(b,"Дальше  [E]",advance)
        proceed.custom_minimum_size.y = 31
        proceed.add_theme_font_size_override("font_size",15)
        proceed.focus_mode = Control.FOCUS_NONE
    chars = 0
    blip = 0

func with_player_name(s: String) -> String:
    return s.replace("{имя}",state.player_name)

func reveal_choices() -> void:
    if not shown_choices.is_empty():
        dnext.text = "Ответ  ·  цифры или мышь"
        for i in range(shown_choices.size()):
            var index: int = shown_choices[i]
            var b := button(options_ui,"%d   %s"%[i+1,with_player_name(str(choices[index][0]))],func(): pick(index))
            b.custom_minimum_size.y = 35
            b.add_theme_font_size_override("font_size",17)
            b.focus_mode = Control.FOCUS_NONE
    else:
        dnext.text = "E  ·  следующая реплика"

func advance() -> void:
    if page != "dialog":
        return
    if chars < dtext.text.length():
        chars = dtext.text.length()
        dtext.visible_characters = -1
        reveal_choices()
        return
    if line_index < lines.size()-1:
        line_index += 1
        build_dialog()
    elif shown_choices.is_empty():
        var then := after
        show_play()
        if then.is_valid(): then.call()

func pick(i: int) -> void:
    if page != "dialog" or i < 0 or i >= choices.size() or line_index < lines.size()-1 or chars < dtext.text.length() or not choices[i][2]:
        return
    var action: Callable = choices[i][1]
    show_play()
    action.call()

func note(s: String, seconds := 3.5) -> void:
    flash = s
    flash_time = seconds

func save_game(kind: String) -> void:
    if not state.light[state.room]:
        note("Сохранение недоступно в темноте.")
    else:
        state.play_seconds = play_seconds
        state.saved_facing = facing
        if disks.save(state,kind):
            if kind == "manual": sfx("success")
            note("Автосохранение" if kind == "auto" else "Игра сохранена.")
        else:
            note("Не удалось записать сохранение.")

func adjust_trust(delta: int) -> bool:
    var was: int = state.trust
    state.adjust(delta)
    trust_delta = state.trust - was
    trust_time = 2.2
    if state.trust <= 0:
        finale("not_friend")
        return false
    return true

func mark_once(key: String) -> bool:
    if key in state.seen: return false
    state.seen.append(key)
    return true

func key_for(part: String,r: int) -> String:
    return "ch%d/%s"%[r,part]

func has_flag(part: String,r: int) -> bool:
    return key_for(part,r) in state.seen

func flag(part: String,r: int) -> void:
    mark_once(key_for(part,r))

func clue_count(r: int) -> int:
    var count := 0
    for i in range(3):
        if has_flag("obs%d"%i,r): count += 1
    return count

func current_round(route: String, r: int) -> int:
    for i in range(3):
        if not has_flag("%s%d"%[route,i],r): return i
    return 3

func room_goal() -> String:
    var r: int = state.room
    var c := clue_count(r)
    if c < 3: return "Осмотри комнату. Замечено: %d / 3."%c
    if not has_flag("ready",r): return "Узнай, что Элли заметила. Она остановилась бы у ковра."
    var route := "lit" if state.light[r] else "dark"
    if current_round(route,r) < 3:
        if route == "lit": return "У лампы есть ещё работа. Или оставь темноту и прислушайся."
        return "Тень ждёт разговора. Или вернись к лампе, если хочется света."
    return "Путь открыт. Уходя, ты оставишь комнату такой, какая она сейчас."

func hint() -> void:
    var r: int = state.room
    var names := [["игрушки у тумбы","рисунки на стене","кровать"],["часы","записка у стола","книжная полка"],["две чашки","диван","колокольчик"]]
    for i in range(3):
        if not has_flag("obs%d"%i,r):
            note("Ещё можно осмотреть: "+str(names[r][i])+".",6.0)
            return
    if not has_flag("ready",r):
        note("Подойди к тихому месту у ковра и поговори с Элли.",6.0)
    elif not state.light[r] and current_round("dark",r) < 3:
        note("Подойди к тени: "+Story.CREATURES[r]+". Если трудно, проверь подсказки у предметов.",6.0)
    elif state.light[r] and current_round("lit",r) < 3:
        note("У лампы можно проверить, что удалось заметить в этой комнате.",6.0)
    else:
        note("Дверь справа.",6.0)

func handle_item(id: String) -> void:
    if not eligible(id): return
    sfx("click")
    if id.begins_with("obs"):
        inspect_clue(int(id.right(1)))
        return
    match id:
        "back": enter_room(state.room-1,true)
        "exit": leave_room()
        "light": light_menu()
        "reflect": reflect_with_elly()
        "monster": monster_menu()

func inspect_clue(index: int) -> void:
    var r: int = state.room
    var id := "obs%d"%index
    var item: String = Story.CLUE_ITEMS[r].get(id,"")
    var was_seen := has_flag(id,r)
    if was_seen and item != "" and item not in state.found:
        offer_clue_item(item)
        return
    dialog(ScriptText.OBS[r][index],[],func():
        if not was_seen:
            flag(id,r)
            sfx("success")
            note("Замечено: %d / 3."%clue_count(r),4.0)
        else:
            note("Элли ещё раз осмотрела это место.")
        if item != "" and item not in state.found:
            offer_clue_item(item))

func offer_clue_item(id: String) -> void:
    var ask: Dictionary = {
        "rabbit":["Можно взять кролика с собой? Только ненадолго.","Взять кролика"],
        "ribbon":["Может, возьмём ленточку? Я могу положить её в карман.","Взять ленту"],
        "button":["Смотри, синяя пуговица. Может, пригодится?","Взять пуговицу"]
    }
    var details: Array = ask[id]
    dialog([["Элли",details[0]]],[
        [details[1],func():
            if state.collect(id):
                sfx("success")
                note("В кармане: "+State.ITEMS[id]+".")
            else:
                note("В кармане нет места."),state.tools.size()<3],
        ["Оставить на месте",func(): pass,true]])

func reflect_with_elly() -> void:
    var r: int = state.room
    if clue_count(r)<3:
        dialog([["Элли","Мы ещё не всё посмотрели. Давай немного походим по комнате? Я подожду у ковра."]])
        return
    if has_flag("ready",r):
        dialog([["Элли","Если хочешь, можем снова включить свет. Только не торопи меня, пожалуйста."]],
            [["Ещё раз вспомнить, что мы заметили.",func(): dialog(ScriptText.REFLECT[r]),true],
             ["Пойти дальше.",func(): pass,true]])
        return
    var answers: Array = EllieChoices.AT_RUG[r]
    dialog(ScriptText.REFLECT[r],elly_responses(answers,func(response: Array): finish_reflect(r,response)))

func finish_reflect(r: int,response: Array) -> void:
    if not adjust_trust(int(response[2])): return
    flag("ready",r)
    dialog([["Элли",response[1]]],[],func(): note(room_goal(),5.0))

func light_menu() -> void:
    var r: int = state.room
    var lit: bool = state.light[r]
    if not has_flag("ready",r):
        dialog([["Элли","Тут понятнее, когда смотришь при свете. Но можно и выключить, если ты постоишь рядом."]],[
            ["Выключить свет" if lit else "Включить свет",func(): set_light(not lit),true],
            ["Пока оставить как есть",func(): pass,true]])
        return
    var full := current_round("lit",r) == 3
    var desc := "При свете мы уже разобрались. Можно идти дальше." if full else "Возле лампы всё видно по-другому. Попробуем разобраться?"
    dialog([["Элли",desc]],[
        ["Разобраться при свете",start_lit_route,not full],
        ["Погасить свет" if lit else "Зажечь свет",func(): set_light(not lit),true],
        ["Не сейчас",func(): pass,true]])

func start_lit_route() -> void:
    if not state.light[state.room]:
        set_light(true)
    route_round("lit")

func set_light(on: bool) -> void:
    var r: int = state.room
    var previous: bool = state.light[r]
    state.light[r] = on
    if on == previous: return
    dim = 0.21
    sfx("success" if on else "click")
    if on:
        save_game("auto")
    else:
        note("Свет погас. Где-то рядом дрогнула тень.",4.0)

func monster_menu() -> void:
    var r: int = state.room
    if state.light[r]: return
    if not has_flag("ready",r):
        dialog([["Элли","Там кто-то есть. Но сначала давай разберёмся, что мы нашли. Я подожду у ковра."]])
        return
    var stage := current_round("dark",r)
    if stage >= 3:
        dialog([[Story.CREATURES[r],"Я останусь здесь. Ты уже знаешь, как меня услышать."]],[
            ["Попросить вернуть вещь.",ask_return,state.given!=""],
            ["Вернуться к двери.",func(): pass,true]])
        return
    if state.given != "" or not state.tools.is_empty():
        dialog([[Story.CREATURES[r],"Можешь подойти ещё на шаг. Только не спеши."]],[
            ["Продолжить разговор.",func(): route_round("dark"),true],
            ["Предложить вещь из кармана.",choose_gift,not state.tools.is_empty() and state.given==""],
            ["Попросить вернуть вещь.",ask_return,state.given!=""]])
    else:
        route_round("dark")

func choose_gift() -> void:
    var r: int = state.room
    var responses := []
    for value in state.tools:
        var item: String = value
        responses.append([State.ITEMS[item],func(): offer(r,item),true])
    dialog([["Элли","Могу отдать одну вещь. А если она мне ещё понадобится, попрошу вернуть."]],responses)

func offer(r: int,id: String) -> void:
    if not state.hand_over(id): return
    var suitable: bool = id == ["ribbon","rabbit","button"][r]
    if suitable and mark_once(key_for("gift",r)): adjust_trust(4)
    var reaction := "Можно подержать? Я подожду, пока ты отпустишь вещь." if suitable else "Спасибо. Положу рядом. А теперь послушай, как тут всё устроено."
    dialog([[Story.CREATURES[r],reaction]],[],func(): route_round("dark"))

func ask_return() -> void:
    var r: int = state.room
    dialog([["Элли","Я передумала. Можно обратно?"],[Story.CREATURES[r],"Можешь забрать. Не надо придумывать почему."]],[],func():
        if state.take_back(): note("Вещь снова у Элли."))

func route_round(route: String) -> void:
    var r: int = state.room
    var i := current_round(route,r)
    if i >= 3:
        note(room_goal())
        return
    var d: Dictionary = ScriptText.LIT[r][i] if route == "lit" else ScriptText.DARK[r][i]
    var cc := []
    for j in range(3):
        var index := j
        cc.append([d.choices[index],func(): answer_round(route,r,i,d,index),true])
    dialog(d.lines,cc)

func answer_round(route: String,r: int,i: int,d: Dictionary,index: int) -> void:
    var solved: bool = index == int(d.best)
    var harsh: int = int(d.get("harsh",-1))
    var before: int = state.trust
    if solved:
        if not has_flag("%s%d"%[route,i],r):
            flag("%s%d"%[route,i],r)
            adjust_trust(4 if route=="dark" else 2)
        sfx("success")
    elif harsh == index:
        if not adjust_trust(-11): return
    var speaks: Array = d.replies[index]
    var reaction: Array = speaks if not speaks.is_empty() and speaks[0] is Array else [speaks]
    var done := current_round(route,r) >= 3
    if done:
        var finished := [
            ["Элли","Теперь на ручку двери падает полоска света. Она всё это время была прямо здесь."],
            [Story.CREATURES[r],"Я отойду, чтобы вы могли пройти. Спасибо за разговор."]
        ]
        reaction = reaction.duplicate()
        reaction.append(finished[0 if route=="lit" else 1])
        if route == "lit":
            state.puzzle[r] = true
    if before < state.trust and route == "dark":
        emotional = "smile"
    dialog(reaction,[],func():
        if solved and not done:
            route_round(route)
        elif not solved:
            note("Можешь попробовать снова или выбрать другой путь.",5.0)
        else:
            if route == "lit": save_game("auto")
            note(room_goal(),6.0))

func record_departure(r: int,lit: bool) -> void:
    state.votes[r] = 1 if lit else 0

func leave_room() -> void:
    var r: int = state.room
    var lit: bool = state.light[r]
    var route := "lit" if lit else "dark"
    if current_round(route,r) < 3:
        var msg := room_goal()
        if current_round("dark" if lit else "lit",r) == 3:
            dialog([["Элли","Мы уже нашли выход. {имя}, оставим всё как есть и пойдём дальше?"]],[
                ["Оставить как есть и открыть дверь.",func(): depart(r,lit),true],
                ["Ещё немного побыть тут.",func(): pass,true]])
        else:
            dialog([["Элли","Ручка поддаётся, но я ещё не готова. "+msg]])
        return
    if r < 2:
        depart(r,lit)
        return
    dialog([["Элли","Вот и дверь. Если сейчас открыть, мы больше не вернёмся."]],[
        ["Открыть дверь.",func(): depart(r,lit),true],
        ["Ещё немного побыть здесь.",func(): pass,true]])

func depart(r: int,lit: bool) -> void:
    record_departure(r,lit)
    if r < 2:
        enter_room(r+1)
    else:
        finale(state.ending())

func enter_room(r: int,back := false) -> void:
    state.room = clampi(r,0,2)
    reset_motion("left" if back else "right")
    state.point = Vector2(339 if back else 41,149)
    selected = ""
    dim = 0.55
    if state.room > 0 and not back and mark_once(key_for("arrived",state.room)):
        dialog(ScriptText.ARRIVE[state.room])
    else:
        show_play()

func finale(id: String) -> void:
    if id not in Story.ENDINGS:
        show_play()
        note("Сначала выйди из всех трёх комнат.")
        return
    end_id = id
    if id != "not_friend":
        state.point = Vector2(253,139)
        emotional = "smile"
    else:
        emotional = "tears"
    facing = "down"
    moving = false
    gait = 0.0
    dim = 0.4
    var end_lines: Array = Story.ENDINGS[id].lines.duplicate()
    var extra: Array = ScriptText.END_ADD.get(id,[])
    for line in extra:
        end_lines.insert(end_lines.size()-1,line)
    dialog(end_lines,[],show_ending)

func show_ending() -> void:
    new_overlay("ending")
    shade(0.55)
    var e: Dictionary = Story.ENDINGS[end_id]
    var b := panel(Rect2(313,161,654,377),11)
    label(b,"КОНЦОВКА   "+e.no,16,GOLD)
    label(b,e.title,46,CREAM,true)
    label(b,e.tag,18,SOFT)
    if end_id != "not_friend":
        label(b,"Свет: %d / 3    ·    Темнота: %d / 3" % [state.votes.count(1),state.votes.count(0)],18,CREAM)
    label(b,"В доме  %02d:%02d" % [int(play_seconds)/60, int(play_seconds)%60],15,SOFT)
    button(b,"Загрузить сохранение",show_load,disks.slots().is_empty())
    button(b,"Начать заново",show_name)
    button(b,"Главное меню",show_menu)
