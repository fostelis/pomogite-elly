extends SceneTree

const Text = preload("res://revision_story.gd")
const Choices = preload("res://elly_choices.gd")
const State = preload("res://state.gd")
const Story = preload("res://story.gd")
const GameScene = preload("res://main.tscn")
var game
var checks := 0
var failures := []
var shots := false

func _initialize() -> void:
    shots = "--shots" in OS.get_cmdline_user_args()
    call_deferred("run")

func check(condition: bool, message: String) -> void:
    checks += 1
    if not condition:
        failures.append(message)
        printerr("FAIL: ",message)

func _has_label(parent: Node, title: String) -> bool:
    for label in parent.find_children("*", "Label", true, false):
        if label.text == title:
            return true
    return false

func capture(name: String) -> void:
    if not shots: return
    await create_timer(0.5).timeout
    await process_frame
    await RenderingServer.frame_post_draw
    var im := root.get_texture().get_image()
    var path := "/tmp/elly-kit/"+name+".png"
    check(im != null and im.save_png(path)==OK, "wrote visual check "+name)

func press(key: Key) -> void:
    var e := InputEventKey.new()
    e.physical_keycode = key
    e.pressed = true
    game._unhandled_input(e)

func through() -> void:
    for _i in range(10):
        if game.page != "dialog" or (game.line_index == game.lines.size()-1 and not game.choices.is_empty()):
            break
        press(KEY_E)
        press(KEY_E)

func respond(i: int) -> void:
    for _i in range(8):
        if game.page != "dialog": break
        if game.line_index == game.lines.size()-1: break
        press(KEY_E)
        press(KEY_E)
    if game.page != "dialog":
        check(false,"expected a choice")
        return
    if game.chars < game.dtext.text.length():
        press(KEY_E)
    press(KEY_1+i)

func navigate(id: String) -> bool:
    # Search a path on a 2 px grid, then actually use the game's physical move method.
    var start: Vector2 = game.state.point
    var q: Array[Vector2i] = [Vector2i.ZERO]
    var parents := {Vector2i.ZERO: Vector2i.ZERO}
    var head := 0
    var steps := [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1)]
    var found := false
    var target := Vector2i.ZERO
    while head < q.size():
        var p := q[head]
        head += 1
        game.state.point = start+2.0*Vector2(p)
        var nearest: Array = game.nearest()
        if not nearest.is_empty() and nearest[0] == id:
            found = true
            target = p
            break
        for offset in steps:
            var other: Vector2i = p+offset
            if not parents.has(other) and game.standable(start+2.0*Vector2(other)):
                parents[other] = p
                q.append(other)
    game.state.point = start
    if not found: return false
    var path := []
    while target != Vector2i.ZERO:
        var prev: Vector2i = parents[target]
        path.push_front(2.0*Vector2(target-prev))
        target = prev
    for offset in path:
        if not game.move_elly(offset): return false
    if game.nearest().is_empty() or game.nearest()[0] != id:
        return false
    press(KEY_E)
    return true

func begin(choice: int) -> void:
    game.show_menu()
    var new_button := game.overlay.get_child(1).get_child(0).get_child(0).get_child(4) as Button
    check(new_button != null, "visible new-game button")
    new_button.pressed.emit()
    check(game.page=="name","menu opens name prompt")
    game.input_name.text = "Фаня"
    game.input_name.text_submitted.emit("Фаня")
    respond(choice)
    through()
    check(game.state.room == 0 and game.page=="play","new game reaches first room")

func collect_room(take_rabbit := false) -> void:
    for i in range(3):
        check(navigate("obs%d"%i),"reachable observation %d/%d"%[game.state.room,i])
        through()
        var item: String = Story.CLUE_ITEMS[game.state.room].get("obs%d"%i,"")
        if item!="" and item not in game.state.found:
            check(game.page=="dialog" and game.choices.size()==2,"pickup offered after clue conversation: "+item)
            check(item not in game.state.tools,"item not collected automatically")
            choose_exact(0 if take_rabbit and item=="rabbit" else 1)
            check((item in game.state.tools)==(take_rabbit and item=="rabbit"),"item respects player's choice")
    check(game.clue_count(game.state.room)==3,"three clues recorded")
    check(navigate("reflect"),"found conversation spot")
    respond([1,0,2][game.state.room])
    through()
    check(game.has_flag("ready",game.state.room),"Ellie ready")

func choose_exact(i: int) -> void:
    check(i >= 0 and i < game.choices.size(),"choice available")
    if i < 0 or i >= game.choices.size(): return
    var mapped: int = game.shown_choices.find(i)
    check(mapped >= 0,"choice visible")
    if mapped >= 0: respond(mapped)

func solve_route(route: String, try_wrong := false) -> void:
    var r: int = game.state.room
    if route == "lit":
        check(navigate("light"),"found switch on lit path")
        choose_exact(0)
    else:
        if game.state.light[r]:
            check(navigate("light"),"found switch before dark path")
            choose_exact(1)
        check(navigate("monster"),"creature reachable")
        if not game.state.tools.is_empty() or game.state.given!="":
            choose_exact(0)
    var rows: Array = Text.LIT[r] if route=="lit" else Text.DARK[r]
    for i in range(3):
        if game.page != "dialog":
            check(false,"expected conversation for "+route)
            return
        if try_wrong and i==0:
            var bad: int = (int(rows[i].best)+1)%3
            respond(bad)
            through()
            check(game.current_round(route,r)==0,"wrong answer can be retried")
            if route=="lit":
                check(navigate("light"),"return to switch to retry")
                choose_exact(0)
            else:
                check(navigate("monster"),"return to creature to retry")
                if not game.state.tools.is_empty() or game.state.given!="": choose_exact(0)
        if shots and route=="dark" and r==0 and i==0:
            while game.line_index < game.lines.size()-1:
                press(KEY_E)
                press(KEY_E)
            press(KEY_E)
            await process_frame
            check(game.options_ui.get_child_count()==3,"three visible responses in compact card")
            check(game.overlay.get_child(0).get_global_rect().end.y<=715,"compact card fits viewport")
            await capture("rev-dialog")
        respond(int(rows[i].best))
        through()
        check(game.current_round(route,r)==i+1,"stage %d solved"%i)
    check(game.page=="play","returns to play after solving room")

func finish_room() -> void:
    var r: int = game.state.room
    check(navigate("exit"),"door reachable after path")
    if r==2:
        respond(0)
    through()

func check_pacing() -> void:
    var shortest := 99999
    for mask in range(8):
        var chars_sum := 0
        for r in range(3):
            var route = Text.LIT[r] if ((mask >> r) & 1) == 1 else Text.DARK[r]
            for block in [Text.ARRIVE[r],Text.REFLECT[r]] + Text.OBS[r]:
                for line in block: chars_sum += line[1].length()
            for round_data in route:
                for line in round_data.lines: chars_sum += line[1].length()
                chars_sum += round_data.replies[round_data.best][1].length()
        shortest = mini(shortest,chars_sum)
        # Required shared lines and reactions omitted from the table above: opening question,
        # three decisions at the rug, three room resolutions, final acknowledgement.
        chars_sum += 350
        check(chars_sum/17.0>=600.0,"17 cps with required shared dialogue reaches ten minutes: mask "+str(mask))
    print("SHORTEST TEXT: %d characters, %.1f seconds at default speed" % [shortest,shortest/17.0])

func imported_image(path: String) -> Image:
    var texture := load(path) as Texture2D
    return texture.get_image()

func pixels_match(a: Color, b: Color) -> bool:
    # Godot pads zero-alpha edge pixels for filtering; the invisible RGB is
    # not part of the drawing and may differ between import sizes.
    return (a.a == 0.0 and b.a == 0.0) or a == b

func regions_match(a: Image,b: Image,area: Rect2i) -> bool:
    for y in range(area.position.y,area.end.y):
        for x in range(area.position.x,area.end.x):
            if not pixels_match(a.get_pixel(x,y),b.get_pixel(x,y)):
                return false
    return true

func verify_approved_art() -> void:
    for direction in ["right","left","down","up"]:
        var idle_key: String = "idle" if direction=="down" else direction+"_idle"
        var still: Image = imported_image("res://assets/elly_"+idle_key+".png")
        var passing: Image = imported_image("res://assets/elly_"+direction+"_mid.png")
        if direction in ["right","left"]:
            check(regions_match(passing,still,Rect2i(0,0,28,26)),"profile torso is identical between passing and stop "+direction)
            check(not regions_match(passing,still,Rect2i(0,26,28,7)),"profile stop uses distinct leg overlap "+direction)
            for y in range(26,33):
                var segments := 0
                var inside := false
                for x in range(28):
                    var opaque := still.get_pixel(x,y).a > 0.0
                    if opaque and not inside: segments += 1
                    inside = opaque
                check(segments == 1,"profile stop shows one lower silhouette "+direction+"/row "+str(y))
        else:
            check(passing.get_data()==still.get_data(),"planted frame is identical to stop "+direction)
        for stride in ["a","b"]:
            var frame: Image = imported_image("res://assets/elly_"+direction+"_"+stride+".png")
            var registration := Rect2i(0,0,28,26)
            check(regions_match(frame,still,registration),"head/hips registered to stop "+direction+"/"+stride)
            check(frame.get_used_rect().end.y==33,"planted sole baseline "+direction+"/"+stride)
        check(still.get_used_rect().end.y==33,"idle sole baseline "+direction)
        for phase in range(4):
            game.facing = direction
            game.moving = true
            game.gait = float(phase)*5.5
            var previous: Vector2 = game.state.point
            game.drive_elly(Vector2.ZERO,1.0/60.0)
            check(game.state.point==previous and game.facing==direction and game.ellie_frame()==idle_key,"release preserves coordinates/facing "+direction+"/phase "+str(phase))
    var smile: Image = imported_image("res://assets/elly_smile.png")
    var idle: Image = imported_image("res://assets/elly_idle.png")
    idle.resize(56,72,Image.INTERPOLATE_NEAREST)
    var delta := PackedVector2Array()
    for y in range(72):
        for x in range(56):
            if not pixels_match(smile.get_pixel(x,y),idle.get_pixel(x,y)): delta.append(Vector2(x,y))
    check(delta.size()==8 and delta[0]==Vector2(25,32) and delta[7]==Vector2(28,33),"only centred two-pixel-width smile differs from idle")
    for r in range(3):
        for light_name in ["light","dark"]:
            var room_file: Image = imported_image("res://assets/room%d_%s.png"%[r,light_name])
            check(room_file.get_size()==Vector2i(384,216),"room canvas preserved %d/%s"%[r,light_name])

func verify_elly_choices() -> void:
    var main_folder: String = game.disks.folder
    game.disks.folder += "_choices"
    for j in range(3):
        game.show_name()
        game.start_game()
        var option: Array = Choices.OPENING[j]
        check(game.choices[j][0]==option[0],"intro choice appears in authored position "+str(j))
        respond(j)
        check(game.state.trust==30+option[2] and game.lines[0][1]==option[1],"intro button matches reaction and trust "+str(j))
        through()
    var best_positions := []
    for r in range(3):
        var entries: Array = Choices.AT_RUG[r]
        var ds := entries.map(func(pair): return pair[2])
        check(not ((ds[0] <= ds[1] and ds[1] <= ds[2]) or (ds[0] >= ds[1] and ds[1] >= ds[2])),"rug choices not sorted by trust "+str(r))
        best_positions.append(ds.find(ds.max()))
        for j in range(3):
            game.state = State.new()
            game.state.room = r
            for i in range(3): game.flag("obs%d"%i,r)
            game.reflect_with_elly()
            var option: Array = entries[j]
            check(game.choices[j][0]==option[0],"rug answer shown in authored position %d/%d"%[r,j])
            respond(j)
            check(game.state.trust==30+option[2] and game.lines[0][1]==option[1],"rug button matches reaction and trust %d/%d"%[r,j])
            through()
            check(game.has_flag("ready",r),"rug answer preserves route access %d/%d"%[r,j])
            var before: int = game.state.trust
            game.reflect_with_elly()
            respond(1)
            check(game.state.trust==before,"repeat rug talk cannot farm trust %d/%d"%[r,j])
    check(best_positions==[1,0,2],"best response position varies per room")
    game.disks.folder = main_folder
    game.show_menu()

func run() -> void:
    game = GameScene.instantiate()
    root.add_child(game)
    await process_frame
    game.disks.folder = "user://_revision_smoke_%d" % Time.get_ticks_usec()
    check(game.disks.slots().is_empty(),"empty save directory is safe")
    check_pacing()
    verify_elly_choices()
    verify_approved_art()
    var saved_music: float = game.settings.music
    var unchanged_sfx: float = game.settings.sfx
    game.settings.music = 0.55
    game.apply_settings(false)
    check(is_equal_approx(game.music.volume_db,linear_to_db(0.55)+2.0),"background track 2 dB louder only")
    check(game.settings.sfx==unchanged_sfx,"effects volume setting stays unchanged")
    game.settings.music = 0.0
    game.apply_settings(false)
    check(game.music.volume_db <= -80.0,"music zero remains effectively muted")
    game.settings.music = saved_music
    game.apply_settings(false)
    await capture("rev-menu")
    begin(2)
    through()
    check(game.state.player_name=="Фаня" and game.state.trust==35,"name and starting trust effect")
    check(game.disks.slots().size()==1,"lit opening auto save")
    check(not game.standable(Vector2(43,95)) and not game.standable(Vector2(22,120)),"furniture and wall collision")
    var previous: Vector2 = game.state.point
    game.move_elly(Vector2(2,2))
    check(game.state.point==previous+Vector2(2,2),"diagonal movement")
    check(navigate("exit"),"unsolved door is interactable")
    through()
    check(game.state.room==0,"cannot skip bedroom story")
    for route in ["lit","dark"]:
        for r in range(3):
            check(game.state.room==r,"room sequence "+route)
            collect_room(route=="lit" and r==0)
            if r==0 and route=="lit":
                await capture("rev-bedroom")
                check("rabbit" in game.state.tools, "rabbit retained in inventory")
                check(Story.OBJECTS[0].all(func(x):return x[0] not in State.ITEMS),"no duplicate pickups on map")
                check(navigate("obs1"),"can revisit declined ribbon")
                choose_exact(0)
                check("ribbon" in game.state.tools,"declined item can still be taken later")
                press(KEY_I)
                check(game.page=="inventory","inventory overlay")
                press(KEY_I)
            await solve_route(route,r==0 and route=="lit")
            if r==1 and route=="dark":
                await capture("rev-hall")
                press(KEY_F5)
                check(game.flash.contains("темноте"),"saving in darkness blocked")
            if r==2 and route=="dark": await capture("rev-living")
            finish_room()
        check(game.end_id==("parents" if route=="lit" else "friends") and game.page=="ending","complete "+route+" ending")
        if route == "lit":
            check(_has_label(game.overlay, "Посиди со мной"), "updated title shown on the light ending screen")
        await capture("rev-"+route+"-ending")
        if route=="lit":
            check(game.disks.slots().size()>=4,"lit path saves checkpoints")
            var slot: Dictionary = game.disks.slots()[0]
            game.load_game(slot.state)
            check(game.state.room==2 and game.state.light[2] and game.has_flag("lit2",2) and "rabbit" in game.state.tools,"reloaded full saved state")
            check(game.emotional=="" and game.facing==slot.state.saved_facing,"ending expression reset; saved direction restored")
            var f := FileAccess.open(game.disks.folder.path_join("corrupt.json"),FileAccess.WRITE)
            f.store_string("{not json")
            f.close()
            check(not game.disks.slots().is_empty(),"damaged save omitted")
            begin(0)
            through()
            check(game.emotional=="" and game.state.room==0,"new session resets expression and room")
    begin(1)
    through()
    collect_room()
    check(navigate("light"),"switch available after reflection")
    choose_exact(1)
    check(navigate("monster"),"dark creature available")
    var r := 0
    var harsh_checked := 0
    while r < 3 and game.state.trust > 0 and harsh_checked < 10:
        var d: Dictionary = Text.DARK[0][r]
        if int(d.get("harsh",-1))>=0:
            respond(int(d.harsh))
            harsh_checked += 1
            through()
            if game.state.trust > 0:
                check(navigate("monster"),"can retry after harsh answer")
        else:
            respond(int(d.best))
            through()
            r += 1
    check(game.state.trust==0 and game.end_id=="not_friend","harsh repeated pressure reaches negative ending")
    await capture("rev-bad-ending")
    begin(0)
    through()
    check(game.with_player_name("{имя}, смотри!")=="Фаня, смотри!","player name expands without gender suffix")
    check(game.state.saved_facing=="down","default direction for fresh game")
    game.emotional = "tears"
    game.moving = true
    game.gait = 0.0
    for direction in ["right","left","up","down"]:
        game.facing = direction
        check(game.ellie_frame().begins_with(direction+"_"),"walk animation overrides facial pose "+direction)
    game.moving = false
    game.facing = "left"
    check(game.ellie_frame()=="left_idle","stopped sprite faces travel direction")
    game.state.point = Vector2(192,134)
    for check_move in [[Vector2.RIGHT,"right"],[Vector2.LEFT,"left"],[Vector2.UP,"up"],[Vector2.DOWN,"down"]]:
        game.drive_elly(check_move[0],0.1)
        check(game.moving and game.facing==check_move[1],"real movement pipeline changes direction "+check_move[1])
    game.state.point = Vector2(192,134)
    for check_move in [[Vector2.RIGHT,"right"],[Vector2.LEFT,"left"]]:
        game.drive_elly(Vector2.ZERO,0.0)
        var distinct := {}
        for j in range(24):
            game.drive_elly(check_move[0],1.0/60)
            distinct[game.ellie_frame()] = true
        check(distinct.has(check_move[1]+"_a") and distinct.has(check_move[1]+"_b") and distinct.has(check_move[1]+"_mid"),"distance-driven side cycle "+check_move[1])
        game.dialog([["Элли","Слышишь?"]])
        check(game.ellie_frame()==check_move[1]+"_idle","dialogue pauses but does not rotate "+check_move[1])
        through()
        check(game.facing==check_move[1],"same facing after dialog")
    for mask in range(8):
        var m := State.new()
        for i in range(3): m.votes[i] = (mask>>i)&1
        check(m.ending()==("parents" if m.votes.count(1)>=2 else "friends"),"majority case %d"%mask)
        m.trust = 0
        check(m.ending()=="not_friend","zero trust case %d"%mask)
    game.music.stop()
    for player in game.sounds: player.stop()
    await create_timer(0.15).timeout
    game.queue_free()
    await process_frame
    print("SMOKE: %d checks, %d failed" % [checks,failures.size()])
    quit(0 if failures.is_empty() else 1)
