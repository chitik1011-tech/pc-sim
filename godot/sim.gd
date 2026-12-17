extends Node

const TYPES = ["case","board","cpu","ram","gpu","psu","cool","disk"]
var catalog: Array = []
var models: Array = []
var places: Array = []
var items: Dictionary = {}
var s: Dictionary = {}
var rng = RandomNumberGenerator.new()

func _ready():
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://catalog.json"))
	catalog = data.catalog
	models = data.models
	places = data.places
	for p in catalog:
		items[p.id] = p
	rng.randomize()
	s = fresh()
	load_game()

func new_rig(id, place, title):
	return {"id":id,"place":place,"name":title,"parts":{},"mode":"idle","oc":1.0,"model":0,"quant":4,"brand":"honest","clients":0,"temp":25.0,"health":100.0}

func fresh():
	var r = new_rig(1,0,"Домашний ПК")
	r.parts = {"case":["tower"],"board":["b450"],"cpu":["r5"],"ram":["d4"],"gpu":["1660"],"psu":["p450"],"cool":["air"],"disk":["ssd"]}
	return {"version":1,"cash":650.0,"coin":0.0,"rate":24.0,"day":0,"hour":0,"reputation":60,"staff":0,"owned":[0],"rigs":[r],"nextId":2,"inventory":{},"logs":["Добро пожаловать!"],"files":{"welcome.txt":"TechOS — help"},"ledger":{"income":0.0,"power":0.0,"rent":0.0,"wages":0.0,"penalty":0.0}}

func save_game():
	var file = FileAccess.open("user://empire.tmp",FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(s))
	file.close()
	return DirAccess.rename_absolute("user://empire.tmp","user://empire.json") == OK

func load_game():
	if FileAccess.file_exists("user://empire.json"):
		var data = JSON.parse_string(FileAccess.get_file_as_string("user://empire.json"))
		if data is Dictionary and data.get("version") == 1 and data.get("rigs",[]).size() > 0:
			s = data

func log_event(msg):
	s.logs.push_front(msg)
	if s.logs.size() > 40:
		s.logs.pop_back()

func spend(cost):
	if cost < 0 or s.cash < cost:
		return false
	s.cash -= cost
	return true

func inventory(id, delta):
	s.inventory[id] = s.inventory.get(id,0) + delta

func buy(id):
	if not items.has(id) or not spend(items[id].price):
		return "Недостаточно средств"
	inventory(id,1)
	log_event("Куплено: "+items[id].name)
	return ""

func sell(id):
	if s.inventory.get(id,0) < 1:
		return "Нет детали"
	inventory(id,-1)
	s.cash += items[id].price * 0.65
	return ""

func install(r,id):
	if r.mode != "idle":
		return "Остановите нагрузку"
	if s.inventory.get(id,0) < 1:
		return "Нет детали"
	var t = items[id].type
	var a = r.parts.get(t,[])
	if t in ["gpu","ram"]:
		if a.size() >= 4:
			return "Нет слотов"
	else:
		for old in a:
			inventory(old,1)
		a = []
	a.append(id)
	r.parts[t] = a
	inventory(id,-1)
	return ""

func remove(r,t,i):
	if r.mode != "idle":
		return "Остановите нагрузку"
	var a = r.parts.get(t,[])
	if i < 0 or i >= a.size():
		return "Нет детали"
	inventory(a.pop_at(i),1)
	return ""

func part(r,t):
	var a = r.parts.get(t,[])
	return items.get(a[0],{}) if a.size() else {}

func spec(p,i,default_value=0):
	return p.spec[i] if not p.is_empty() else default_value

func stats(r):
	var b = part(r,"board")
	var c = part(r,"cpu")
	var ps = part(r,"psu")
	var co = part(r,"cool")
	var ca = part(r,"case")
	var d = part(r,"disk")
	var errors: Array = []
	for t in TYPES:
		if t != "gpu" and part(r,t).is_empty():
			errors.append("Нет "+t)
	if not b.is_empty() and not c.is_empty() and spec(b,0) != spec(c,0):
		errors.append("Несовместимый сокет")
	var ram = 0.0
	var vram = 0.0
	var bw = 0.0
	var hashes = 0.0
	var gscore = 0.0
	var load_w = c.get("w",0)*r.oc*r.oc
	for p in [b,co,ca,d]:
		load_w += p.get("w",0)
	for id in r.parts.get("ram",[]):
		var p = items[id]
		ram += p.spec[1]
		load_w += p.w
		if not b.is_empty() and p.spec[0] != b.spec[1]:
			errors.append("Несовместимая RAM")
	var gpus = r.parts.get("gpu",[])
	if gpus.size() > min(spec(b,2),spec(ca,0)):
		errors.append("Недостаточно PCIe/места")
	for id in gpus:
		var p = items[id]
		load_w += p.w*r.oc*r.oc
		vram += p.spec[0]
		bw += p.spec[1]
		hashes += p.spec[2]
		gscore += p.spec[3]
	if not ps.is_empty() and load_w > spec(ps,0)*0.95:
		errors.append("БП: недостаточно мощности")
	var thermal = 25.0+load_w*0.72/max(30,spec(co,0,30))*35
	var throttle = min(1.0,85.0/max(85.0,thermal))*max(0.2,r.health/100.0)
	return {"errors":errors,"wall":load_w/spec(ps,1,0.85),"thermal":thermal,"throttle":throttle,"ram":ram,"vram":vram,"bw":bw,"hash":hashes*r.oc*throttle,"score":round((spec(c,2)*1200+gscore*10)*r.oc*throttle),"storage":spec(d,0)}

func ai(r,st):
	var m = models[int(r.model)]
	var weight = m.b*r.quant/8.0*1.12
	var need = max(weight+2,m.min*r.quant/4.0)
	var gpu = min(st.vram,need)
	var offload = max(0,need-gpu)
	var ok = st.storage >= weight*2 and st.ram >= max(4,offload+4) and st.errors.is_empty()
	var speed = 0.0
	if ok:
		speed = clamp((st.bw*gpu/max(1,need)+30*offload/max(1,need))/max(1,weight)*0.62*st.throttle/(1+offload/max(1,need)*6),0.1,240)
	return {"need":need,"offload":offload,"ok":ok,"speed":speed}

func set_mode(r,mode):
	var st = stats(r)
	if not mode in ["idle","mining","ai","service","render"]:
		return "Неизвестная нагрузка"
	if mode != "idle" and not st.errors.is_empty():
		return "; ".join(st.errors)
	if mode == "mining" and st.hash <= 0:
		return "Нет GPU"
	if mode in ["ai","service"] and not ai(r,st).ok:
		return "Недостаточно памяти или диска"
	r.mode = mode
	log_event(r.name+": "+mode)
	return ""

func unlock(i):
	if i in s.owned or not spend(places[i].price):
		return "Недоступно"
	s.owned.append(i)
	return ""

func add_rig(place):
	if not place in s.owned:
		return "Помещение закрыто"
	var count = 0
	for r in s.rigs:
		if r.place == place:
			count += 1
	if count >= places[place].slots or not spend(20):
		return "Нет места или средств"
	s.rigs.append(new_rig(s.nextId,place,"Узел "+str(int(s.nextId))))
	s.nextId += 1
	return ""

func trade(n):
	if not is_finite(n) or n == 0:
		return "Неверное количество"
	if n > 0:
		if not spend(n*s.rate*1.01):
			return "Недостаточно средств"
	else:
		if -n > s.coin+0.00000001:
			return "Недостаточно монет"
		s.cash -= n*s.rate*0.99
	s.coin = max(0,s.coin+n)
	return ""

func tick():
	s.hour += 1
	if s.hour >= 24:
		s.hour = 0
		s.day += 1
		s.rate = clamp(s.rate*exp((rng.randf()-0.5)*0.16),2,200)
		var rent = 0.0
		for i in s.owned:
			rent += places[int(i)].rent/30.0
		var wages = s.staff*12
		s.cash -= rent+wages
		s.ledger.rent += rent
		s.ledger.wages += wages
	var used = {}
	for r in s.rigs:
		var st = stats(r)
		var active = r.mode != "idle" and st.errors.is_empty()
		var kw = st.wall*(1.0 if active else 0.08)/1000.0
		var power = used.get(r.place,0.0)+kw
		var enabled = power <= places[int(r.place)].kw
		if enabled:
			used[r.place] = power
			s.cash -= kw*0.22
			s.ledger.power += kw*0.22
		var live = active and enabled
		r.temp += ((st.thermal if live else 25)-r.temp)*0.35
		if not live:
			continue
		if r.temp > 95:
			r.health = max(0,r.health-0.06*(r.temp-95))
		var inc = 0.0
		if r.mode == "mining":
			s.coin += st.hash*0.00045
		elif r.mode == "render":
			inc = st.score*0.00012*(1+s.staff*0.04)
		elif r.mode == "service":
			var a = ai(r,st)
			if a.ok:
				var demand = max(0,floor(s.reputation/100.0*(1 if r.brand=="honest" else 1.55)*(3+s.staff*0.4)*min(100,a.speed)))
				r.clients = min(demand,r.clients+max(1,ceil(demand*0.03)))
				inc = min(r.clients*0.018,a.speed*0.16)
				if r.brand != "honest" and rng.randf() < 0.006:
					var fine = 100+r.clients*2
					s.cash -= fine
					s.ledger.penalty += fine
					s.reputation = max(0,s.reputation-15)
					r.clients = 0
					r.brand = "honest"
					log_event("Аудит: штраф $"+str(fine))
		s.cash += inc
		s.ledger.income += inc
	if s.cash < 0:
		for r in s.rigs:
			r.mode = "idle"
