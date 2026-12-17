extends Node3D

var world = Node3D.new()
var player = CharacterBody3D.new()
var camera = Camera3D.new()
var sun = DirectionalLight3D.new()
var env = WorldEnvironment.new()
var ui = CanvasLayer.new()
var hud = Label.new()
var status = Label.new()
var panel = PanelContainer.new()
var body = VBoxContainer.new()
var tabs = HBoxContainer.new()
var joystick = Label.new()
var selected = 1
var place = 0
var tab = "Сборка"
var paused = false
var elapsed = 0.0
var sensitivity = 0.003
var quality = 1
var resolution = 1.0
var fps = 60
var touch_move = Vector2.ZERO
var touch_origin = Vector2.ZERO
var move_id = -1
var look_id = -1
var pending_part = ""
var term = ["TechOS: help"]
var mats = {}
var modes = {"idle":"Простой","render":"Заказы","mining":"Майнинг","ai":"Локальный ИИ","service":"ИИ-сервис"}
var types = {"case":"Корпус","board":"Плата","cpu":"CPU","ram":"RAM","gpu":"GPU","psu":"БП","cool":"Кулер","disk":"Диск"}
var fans = []
var extent = 5.0
var view_open = true
var settings_file = ConfigFile.new()

func _ready():
	add_child(world)
	add_child(env)
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#263849")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#cbdcf5")
	env.environment.ambient_light_energy = 0.65
	add_child(sun)
	sun.rotation_degrees = Vector3(-55,-35,0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(player)
	player.collision_layer = 2
	player.collision_mask = 1
	var col = CollisionShape3D.new()
	var shape = CapsuleShape3D.new()
	shape.radius = 0.28
	shape.height = 1.65
	col.shape = shape
	player.add_child(col)
	col.position.y = 0.85
	player.add_child(camera)
	camera.position.y = 1.58
	camera.current = true
	camera.fov = 70
	camera.far = 85
	add_child(ui)
	setup_ui()
	load_settings()
	rebuild_world(true)
	refresh()
	if OS.get_cmdline_user_args().has("--smoke"):
		call_deferred("smoke")

func smoke():
	var r = Sim.s.rigs[0]
	if not Sim.stats(r).errors.is_empty():
		get_tree().quit(2)
		return
	if Sim.set_mode(r,"mining") != "":
		get_tree().quit(3)
		return
	var before = Sim.s.coin
	Sim.tick()
	if Sim.s.coin <= before:
		get_tree().quit(4)
		return
	Sim.set_mode(r,"idle")
	Sim.buy("i5")
	Sim.install(r,"i5")
	if Sim.stats(r).errors.is_empty():
		get_tree().quit(5)
		return
	print("PC_EMPIRE_SMOKE_OK")
	get_tree().quit()

func rig():
	for r in Sim.s.rigs:
		if int(r.id) == selected:
			return r
	return Sim.s.rigs[0]

func material(key,color,metal=0.0,rough=0.65,emission=false):
	if mats.has(key):
		return mats[key]
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(color)
	m.metallic = metal
	m.roughness = rough
	if emission:
		m.emission_enabled = true
		m.emission = Color(color)
		m.emission_energy_multiplier = 0.7
	mats[key] = m
	return m

func box(parent,pos,size,mat,collision=false,meta={}):
	var mesh = MeshInstance3D.new()
	var geo = BoxMesh.new()
	geo.size = size
	mesh.mesh = geo
	mesh.material_override = mat
	parent.add_child(mesh)
	mesh.position = pos
	if collision or not meta.is_empty():
		var b = StaticBody3D.new()
		b.collision_layer = 1 if collision else 4
		b.collision_mask = 0
		mesh.add_child(b)
		var c = CollisionShape3D.new()
		var sh = BoxShape3D.new()
		sh.size = size
		c.shape = sh
		b.add_child(c)
		for k in meta:
			b.set_meta(k,meta[k])
	return mesh

func disk(parent,pos,radius,depth,mat):
	var m = MeshInstance3D.new()
	var geo = CylinderMesh.new()
	geo.top_radius = radius
	geo.bottom_radius = radius
	geo.height = depth
	geo.radial_segments = 12
	m.mesh = geo
	m.material_override = mat
	parent.add_child(m)
	m.position = pos
	m.rotation.x = PI/2
	return m

func rebuild_world(reset=false):
	for c in world.get_children():
		world.remove_child(c)
		c.queue_free()
	fans.clear()
	extent = [4.5,6.0,8.0,11.0,16.0,24.0][place]
	var floor_mat = material("floor","#536272",0.15,0.8)
	var wall = material("wall","#7e8d9a",0.0,0.9)
	var metal = material("metal","#263342",0.7,0.35)
	var black = material("black","#101821",0.3,0.5)
	var wood = material("wood","#987257",0.0,0.65)
	var screen = material("screen","#25b5aa",0.1,0.4,true)
	box(world,Vector3(0,-0.1,0),Vector3(extent*2,0.2,extent*2),floor_mat,true)
	for side in [-1,1]:
		box(world,Vector3(side*extent,1.8,0),Vector3(0.18,3.6,extent*2),wall,true)
		box(world,Vector3(0,1.8,side*extent),Vector3(extent*2,3.6,0.18),wall,true)
		for i in range(-int(extent)+1,int(extent),4):
			box(world,Vector3(i,3.4,side*(extent-0.8)),Vector3(1.8,0.06,0.2),screen)
	var rigs = []
	for r in Sim.s.rigs:
		if int(r.place) == place:
			rigs.append(r)
	var server = place >= 3
	var cols = max(1,int(extent/1.3))
	for i in range(rigs.size()):
		var r = rigs[i]
		var x = (i%cols-(cols-1)/2.0)*2.1
		var z = -extent+1.6+floor(float(i)/cols)*1.8
		var is_server = server or r.parts.get("case",[]).has("rack")
		if is_server:
			var g = Node3D.new()
			world.add_child(g)
			g.position = Vector3(x,0,z)
			box(g,Vector3(0,1.05,0),Vector3(0.82,2.1,0.88),metal,true,{"rig":int(r.id)})
			for j in range(7):
				box(g,Vector3(0,0.2+j*0.26,0.47),Vector3(0.74,0.21,0.04),black,false,{"rig":int(r.id)})
				box(g,Vector3(0.27,0.2+j*0.26,0.5),Vector3(0.035,0.025,0.025),screen)
			hardware(g,r,Vector3(0,1.0,0.54),0.8)
		else:
			box(world,Vector3(x,0.8,z),Vector3(1.65,0.08,0.75),wood,true)
			for dx in [-0.7,0.7]:
				for dz in [-0.26,0.26]:
					box(world,Vector3(x+dx,0.39,z+dz),Vector3(0.06,0.78,0.06),metal)
			box(world,Vector3(x-0.43,1.12,z-0.18),Vector3(0.6,0.36,0.05),black)
			box(world,Vector3(x-0.43,1.12,z-0.145),Vector3(0.55,0.31,0.02),screen,false,{"rig":int(r.id),"os":true})
			box(world,Vector3(x-0.43,0.9,z-0.18),Vector3(0.07,0.18,0.08),metal)
			box(world,Vector3(x-0.43,0.86,z+0.12),Vector3(0.48,0.025,0.18),black)
			var g = Node3D.new()
			world.add_child(g)
			g.position = Vector3(x+0.48,0.85,z)
			box(g,Vector3(0,0.32,0),Vector3(0.46,0.64,0.63),black,true,{"rig":int(r.id)})
			hardware(g,r,Vector3(0,0.32,0.34),1.0)
	if reset:
		player.position = Vector3(0,0.05,extent-1.1)
		player.rotation = Vector3.ZERO
		camera.rotation = Vector3.ZERO

func hardware(g,r,origin,scale_factor):
	var pcb = material("pcb","#245b48",0.15,0.6)
	var silver = material("silver","#b7c1cc",0.8,0.3)
	var blue = material("blue","#356c9d",0.4,0.4)
	var dark = material("chip","#10171f",0.4,0.5)
	var led = material("led","#43f1b1",0.1,0.4,true)
	var gold = material("gold","#c69a47",0.7,0.4)
	var slots = {"board":Vector2(0,0),"cpu":Vector2(-0.09,0.12),"ram":Vector2(0.12,0.12),"gpu":Vector2(0,-0.12),"cool":Vector2(-0.08,0.13),"psu":Vector2(-0.1,-0.25),"disk":Vector2(0.12,-0.25),"case":Vector2(0,0.29)}
	for t in slots:
		var a = r.parts.get(t,[])
		var p = slots[t]
		var pos = origin+Vector3(p.x,p.y,0)*scale_factor
		var size = Vector3(0.11,0.075,0.025)
		if t == "board":
			size = Vector3(0.39,0.49,0.025)
			pos.z -= 0.025
		elif t == "gpu":
			size = Vector3(0.31,0.09,0.045)
		elif t == "ram":
			size = Vector3(0.055,0.18,0.025)
		elif t == "case":
			size = Vector3(0.38,0.035,0.03)
		var m = pcb if t == "board" else silver if t in ["cpu","cool","psu"] else blue
		if a.is_empty():
			m = dark
		box(g,pos,size*scale_factor,m,false,{"rig":int(r.id),"slot":t})
		if not a.is_empty() and t in ["gpu","ram","board"]:
			for j in range(4):
				var z = pos.z+0.03
				box(g,Vector3(pos.x+(j-1.5)*size.x/5,pos.y,z),Vector3(size.x/9,0.025,0.012),gold)
		if not a.is_empty() and t == "cool":
			var fan_pos = pos+Vector3(0,0,0.045)
			disk(g,fan_pos,0.065,0.025,dark)
			var fan = Node3D.new()
			g.add_child(fan)
			fan.position = fan_pos+Vector3(0,0,0.016)
			for j in range(5):
				var blade = box(fan,Vector3(0,0.025,0),Vector3(0.025,0.075,0.008),silver)
				blade.rotation.z = j*TAU/5.0
				blade.position = Vector3(-sin(blade.rotation.z)*0.025,cos(blade.rotation.z)*0.025,0)
			fans.append(fan)
	box(g,origin+Vector3(0.18,0.29,0.04),Vector3(0.02,0.02,0.02),led)

func setup_ui():
	var root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)
	hud.position = Vector2(18,12)
	hud.add_theme_font_size_override("font_size",22)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hud)
	status.position = Vector2(18,47)
	status.add_theme_font_size_override("font_size",18)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(status)
	var toggle = Button.new()
	toggle.text = "TechOS / Сборка"
	toggle.position = Vector2(18,82)
	toggle.pressed.connect(func():
		view_open = not view_open
		panel.visible = view_open
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if view_open else Input.MOUSE_MODE_CAPTURED if not OS.has_feature("mobile") else Input.MOUSE_MODE_VISIBLE
	)
	root.add_child(toggle)
	joystick.text = "◎"
	joystick.add_theme_font_size_override("font_size",90)
	joystick.position = Vector2(48,530)
	joystick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(joystick)
	var interact = Button.new()
	interact.text = "Взаимодействие"
	interact.position = Vector2(260,620)
	interact.custom_minimum_size = Vector2(200,62)
	interact.pressed.connect(interact_center)
	root.add_child(interact)
	var cross = Label.new()
	cross.text = "+"
	cross.position = Vector2(630,345)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)
	panel.position = Vector2(700,75)
	panel.size = Vector2(560,630)
	root.add_child(panel)
	var shell = VBoxContainer.new()
	panel.add_child(shell)
	shell.add_child(tabs)
	for name in ["Сборка","Магазин","Нагрузки","Бизнес","Биржа","TechOS","Настройки"]:
		var b = Button.new()
		b.text = name
		b.add_theme_font_size_override("font_size",14)
		tabs.add_child(b)
		b.pressed.connect(func():
			tab=name
			refresh()
		)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shell.add_child(scroll)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)

func line(t):
	var l = Label.new()
	l.text = str(t)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(l)
	return l

func button(t,action):
	var b = Button.new()
	b.text = str(t)
	b.custom_minimum_size.y = 38
	body.add_child(b)
	b.pressed.connect(action)
	return b

func choice(title,values,current,action):
	line(title)
	var o = OptionButton.new()
	body.add_child(o)
	for v in values:
		o.add_item(str(v))
	o.select(clampi(int(current),0,values.size()-1))
	o.item_selected.connect(action)

func slider(title,min_value,max_value,step,value,action):
	line(title)
	var sl = HSlider.new()
	sl.min_value = min_value
	sl.max_value = max_value
	sl.step = step
	sl.value = value
	body.add_child(sl)
	sl.value_changed.connect(action)

func result(msg,geometry=false):
	status.text = "Готово" if msg == "" else str(msg)
	Sim.save_game()
	if geometry:
		rebuild_world()
	refresh()

func update_hud():
	hud.text = "$%.2f    День %d  %02d:00    Репутация %d%%    Узлов %d" % [Sim.s.cash,Sim.s.day,Sim.s.hour,Sim.s.reputation,Sim.s.rigs.size()]

func refresh():
	update_hud()
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	var r = rig()
	var st = Sim.stats(r)
	var a = Sim.ai(r,st)
	line("%s / %s" % [Sim.places[place].name,r.name])
	if tab == "Сборка":
		line("VRAM %.0f GB | RAM %.0f GB | %.0f W | %.1f °C | износ %.1f%%" % [st.vram,st.ram,st.wall,r.temp,100-r.health])
		line("Совместимо" if st.errors.is_empty() else "; ".join(st.errors))
		slider("Разгон (только в простое)",0.8,1.4,0.05,r.oc,func(v):
			if r.mode=="idle":
				r.oc=v
		)
		button("Остановить нагрузку",func(): result(Sim.set_mode(r,"idle"),true))
		for t in Sim.TYPES:
			line(types[t])
			for i in range(r.parts.get(t,[]).size()):
				var id = r.parts[t][i]
				button(Sim.items[id].name+" • снять",func(): result(Sim.remove(r,t,i),true))
		line("Склад — установите сразу или выберите деталь и наведите на слот в 3D")
		for id in Sim.s.inventory:
			if Sim.s.inventory[id] <= 0:
				continue
			button("Установить "+Sim.items[id].name+" ×"+str(int(Sim.s.inventory[id])),func(): result(Sim.install(r,id),true))
			button("Взять в руки: "+Sim.items[id].name,func():
				pending_part=id
				status.text="Наведите на слот "+types[Sim.items[id].type]
				panel.visible=false
				view_open=false
			)
			button("Продать "+Sim.items[id].name,func(): result(Sim.sell(id)))
		button("Новый узел · $20",func():
			var msg=Sim.add_rig(place)
			if msg=="":
				selected=int(Sim.s.rigs[-1].id)
			result(msg,true)
		)
	elif tab == "Магазин":
		for p in Sim.catalog:
			button("%s | %d W | $%d" % [p.name,p.w,p.price],func(): result(Sim.buy(p.id)))
	elif tab == "Нагрузки":
		line("Режим: "+modes[r.mode])
		line("Бенчмарк %.0f | %.2f MH/s | Клиентов %d" % [st.score,st.hash,r.clients])
		for mode in modes:
			button(modes[mode],func(): result(Sim.set_mode(r,mode),true))
		var names = []
		for m in Sim.models:
			names.append(m.name)
		choice("Модель",names,r.model,func(i):
			if r.mode=="idle":
				r.model=i
			refresh()
		)
		choice("Квантизация",["Q4","Q8","FP16"],[4,8,16].find(int(r.quant)),func(i):
			if r.mode=="idle":
				r.quant=[4,8,16][i]
			refresh()
		)
		var brands = ["honest","own","gpt","claude"]
		choice("Бренд (игровой)",["Честный","Свой","GPT","Claude"],brands.find(r.brand),func(i):
			r.brand=brands[i]
			Sim.save_game()
		)
		line("Модель: %.1f GB | offload %.1f GB | %.2f tok/s | %s" % [a.need,a.offload,a.speed,"Готова" if a.ok else "Не готова"])
		button("Тестовый запрос",func(): status.text="Игровая оценка: %.2f tok/s" % a.speed if r.mode in ["ai","service"] else "Запустите ИИ")
	elif tab == "Бизнес":
		line("Сотрудники %d | доход $%.2f | зарплаты $%.2f | штрафы $%.2f" % [Sim.s.staff,Sim.s.ledger.income,Sim.s.ledger.wages,Sim.s.ledger.penalty])
		button("Нанять $100",hire)
		button("Уволить",func():
			Sim.s.staff=max(0,Sim.s.staff-1)
			result("")
		)
		button("Разовый заказ $45 / час",job)
		for i in range(Sim.places.size()):
			var p = Sim.places[i]
			var label = "%s | %d узлов | %d kW | $%d/мес." % [p.name,p.slots,p.kw,p.rent]
			if i in Sim.s.owned:
				button("Войти: "+label,func(): enter_place(i))
			else:
				button("Открыть $%d: %s" % [p.price,label],func():
					var msg=Sim.unlock(i)
					if msg=="":
						enter_place(i)
					else:
						result(msg)
				)
	elif tab == "Биржа":
		line("TECH $%.2f | Кошелёк %.5f | комиссия 1%%" % [Sim.s.rate,Sim.s.coin])
		var amount = SpinBox.new()
		amount.min_value=0.01
		amount.max_value=100000
		amount.step=0.01
		amount.value=1
		body.add_child(amount)
		button("Купить",func(): result(Sim.trade(amount.value)))
		button("Продать",func(): result(Sim.trade(-amount.value)))
		button("Продать всё",func(): result(Sim.trade(-Sim.s.coin)))
	elif tab == "TechOS":
		line("TechOS • автономный рабочий стол")
		button("Новости TechNet",func():
			term.append("TECH $%.2f | Репутация %d" % [Sim.s.rate,Sim.s.reputation])
			refresh()
		)
		button("Бенчмарк",func():
			term.append("Score: "+str(st.score))
			refresh()
		)
		button("Тест игры (FPS)",func():
			term.append("FPS: "+str(round(st.score/300)))
			refresh()
		)
		button("Магазин",func():
			tab="Магазин"
			refresh()
		)
		button("Биржа",func():
			tab="Биржа"
			refresh()
		)
		line("Терминал")
		line("\n".join(term.slice(max(0,term.size()-10))))
		var cmd = LineEdit.new()
		cmd.placeholder_text="help"
		body.add_child(cmd)
		cmd.text_submitted.connect(run_command)
		button("Выполнить",func(): run_command(cmd.text))
		line("Файлы")
		for n in Sim.s.files:
			button(n,func():
				term.append(n+": "+str(Sim.s.files[n]))
				refresh()
			)
		line("Журнал: "+" | ".join(Sim.s.logs.slice(0,5)))
	else:
		choice("Качество",["Эко","Среднее","Высокое"],quality,func(i):
			quality=i
			apply_settings()
		)
		choice("FPS",["30","45","60","90","120"],[30,45,60,90,120].find(fps),func(i):
			fps=[30,45,60,90,120][i]
			apply_settings()
		)
		slider("Масштаб 3D-разрешения",0.5,1.0,0.05,resolution,func(v):
			resolution=v
			apply_settings()
		)
		slider("Чувствительность",0.001,0.009,0.001,sensitivity,func(v):
			sensitivity=v
			apply_settings()
		)
		line("Рендерер: "+RenderingServer.get_current_rendering_method()+" • Compatibility доступен отдельным APK.")
		button("Пауза / продолжить",func():
			paused=not paused
			status.text="Пауза" if paused else "Продолжено"
		)
		button("Сохранить",func(): status.text="Сохранено" if Sim.save_game() else "Ошибка сохранения")

func hire():
	if Sim.spend(100):
		Sim.s.staff += 1
		result("")
	else:
		result("Недостаточно денег")

func job():
	var now = Sim.s.day*24+Sim.s.hour
	if Sim.s.get("lastJob",-1)==now or not Sim.stats(rig()).errors.is_empty():
		result("Нужен рабочий ПК, один заказ в час")
		return
	Sim.s.lastJob=now
	Sim.s.cash+=45
	Sim.s.ledger.income+=45
	result("")

func enter_place(i):
	place=i
	for r in Sim.s.rigs:
		if int(r.place)==i:
			selected=int(r.id)
			break
	rebuild_world(true)
	result("")

func run_command(cmd):
	var words = cmd.strip_edges().split(" ",false)
	if words.is_empty():
		return
	var op = words[0]
	var arg = " ".join(words.slice(1))
	term.append("> "+cmd)
	match op:
		"help": term.append("help ls cat write rm status bench run balance clear")
		"ls": term.append(" ".join(Sim.s.files.keys()))
		"cat": term.append(str(Sim.s.files.get(arg,"Нет файла")))
		"write":
			if words.size()>=3:
				Sim.s.files[words[1]]=" ".join(words.slice(2))
		"rm": Sim.s.files.erase(arg)
		"status": term.append(JSON.stringify(Sim.stats(rig())))
		"bench": term.append(str(Sim.stats(rig()).score))
		"run":
			var msg=Sim.set_mode(rig(),arg)
			term.append("OK" if msg=="" else msg)
		"balance": term.append("$%.2f / %.3f TECH" % [Sim.s.cash,Sim.s.coin])
		"clear": term.clear()
		_: term.append("Неизвестная команда")
	Sim.save_game()
	refresh()

func interact_center():
	var start = camera.global_position
	var end = start-camera.global_transform.basis.z*5.0
	var query = PhysicsRayQueryParameters3D.create(start,end,5)
	var hit = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		status.text="Подойдите к оборудованию и наведите прицел"
		return
	var obj = hit.collider
	if not obj.has_meta("rig"):
		return
	selected=int(obj.get_meta("rig"))
	if pending_part != "" and obj.has_meta("slot"):
		if Sim.items[pending_part].type != obj.get_meta("slot"):
			status.text="Неподходящий слот"
			return
		var msg = Sim.install(rig(),pending_part)
		if msg=="":
			pending_part=""
		result(msg,true)
	else:
		tab="TechOS" if obj.has_meta("os") else "Сборка"
		panel.visible=true
		view_open=true
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
		refresh()

func load_settings():
	settings_file.load("user://settings.cfg")
	quality=settings_file.get_value("graphics","quality",1)
	fps=settings_file.get_value("graphics","fps",60)
	resolution=settings_file.get_value("graphics","resolution",1.0)
	sensitivity=settings_file.get_value("controls","sensitivity",0.003)
	apply_settings()

func apply_settings():
	Engine.max_fps=fps
	sun.shadow_enabled=quality>0
	get_viewport().scaling_3d_scale=resolution
	get_viewport().msaa_3d=Viewport.MSAA_2X if quality==2 else Viewport.MSAA_DISABLED
	settings_file.set_value("graphics","quality",quality)
	settings_file.set_value("graphics","fps",fps)
	settings_file.set_value("graphics","resolution",resolution)
	settings_file.set_value("controls","sensitivity",sensitivity)
	settings_file.save("user://settings.cfg")

func _input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_ESCAPE:
			view_open=not view_open
			panel.visible=view_open
			Input.mouse_mode=Input.MOUSE_MODE_VISIBLE if view_open else Input.MOUSE_MODE_CAPTURED
		if event.keycode==KEY_E and not view_open:
			interact_center()
	if event is InputEventMouseMotion and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		look(event.relative)
	if event is InputEventScreenTouch:
		var pos=event.position
		var size=get_viewport().get_visible_rect().size
		if event.pressed:
			if pos.x<size.x*0.25 and pos.y>size.y*0.55:
				move_id=event.index
				touch_origin=pos
			elif not view_open or pos.x<size.x*0.52:
				look_id=event.index
		else:
			if event.index==move_id:
				move_id=-1
				touch_move=Vector2.ZERO
			if event.index==look_id:
				look_id=-1
	if event is InputEventScreenDrag:
		if event.index==move_id:
			touch_move=((event.position-touch_origin)/70.0).limit_length()
		elif event.index==look_id:
			look(event.relative)

func look(delta):
	player.rotate_y(-delta.x*sensitivity)
	camera.rotation.x=clamp(camera.rotation.x-delta.y*sensitivity,-1.35,1.35)

func _physics_process(delta):
	var move=touch_move
	if not view_open:
		move+=Vector2(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W)))
	move=move.limit_length()
	var direction=player.transform.basis*Vector3(move.x,0,move.y)
	player.velocity.x=direction.x*3.0
	player.velocity.z=direction.z*3.0
	player.velocity.y-=9.8*delta
	player.move_and_slide()

func _process(delta):
	if not paused:
		elapsed+=delta
		if elapsed>=1.8:
			elapsed-=1.8
			Sim.tick()
			update_hud()
			if int(Sim.s.hour)%4==0:
				Sim.save_game()
	for fan in fans:
		fan.rotate_z(delta*7)

func _notification(what):
	if what==NOTIFICATION_APPLICATION_PAUSED or what==NOTIFICATION_WM_CLOSE_REQUEST:
		Sim.save_game()
