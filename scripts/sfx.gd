extends RefCounted
class_name Sfx
## Prosedürel sesler: hiçbir ses dosyası yok, hepsi açılışta koddan sentezlenir.
## Sfx.play2d("good"), Sfx.play3d("drop", pos), Sfx.loop3d(node, "fire") ...

const RATE := 22050
const LOOPS := ["hum", "gen", "fire", "leak", "spark", "spray", "weld", "alarm", "heart", "steam", "breath"]
const SHOTS := ["pickup", "drop", "fixed", "good", "bad", "warn", "impact", "deposit", "step",
	"win", "lose", "click", "ignite", "breach", "surge", "creak", "knock", "rumble"]
## Aynı sesin kaç çeşidi var (her çalışta rastgele biri seçilir: tekrar hissi azalır).
const VARIANTS := {"step": 4, "pickup": 2, "drop": 2, "creak": 3, "knock": 2}
## Her sesin hedef ortalama seviyesi (dBFS). Sesler bu seviyeye eşitlenir, sonra karışım buradan ayarlanır.
const MIX := {
	"hum": -36.0, "gen": -31.0, "fire": -24.0, "leak": -26.0, "spark": -27.0, "spray": -24.0,
	"weld": -25.0, "alarm": -28.0, "heart": -25.0, "breath": -28.0, "steam": -28.0,
	"step": -35.0, "pickup": -30.0, "drop": -29.0, "fixed": -25.0, "good": -26.0, "bad": -25.0,
	"warn": -21.0, "impact": -21.0, "deposit": -26.0, "win": -21.0, "lose": -21.0, "click": -36.0,
	"ignite": -23.0, "breach": -24.0, "surge": -23.0, "creak": -38.0, "knock": -34.0, "rumble": -25.0,
}
## Hangi sesin hangi kanaldan çıkacağı (varsayılan "Efekt").
const BUS_OF := {"hum": "Ortam", "gen": "Ortam", "alarm": "Ortam", "creak": "Ortam", "knock": "Ortam",
	"rumble": "Ortam", "click": "Arayuz"}
const BUSES := ["Ortam", "Efekt", "Arayuz"]
const SETTINGS_PATH := "user://settings.cfg"
const MASTER_GAIN_DB := 6.0   # tüm karışıma sabit kazanç; tepeleri sınırlayıcı tutar

static var _streams := {}
static var _rng := RandomNumberGenerator.new()
static var _lowpass_idx := -1
static var _duck_idx := -1


static func base_name(sname: String) -> String:
	return sname.rstrip("0123456789")


static func variant_of(sname: String) -> int:
	var b := base_name(sname)
	return int(sname.substr(b.length())) if b.length() < sname.length() else 0


static func all_names() -> Array:
	var out := []
	for n in LOOPS + SHOTS:
		if VARIANTS.has(n):
			for v in int(VARIANTS[n]):
				out.append("%s%d" % [n, v])
		else:
			out.append(n)
	return out


static func stream(sname: String) -> AudioStreamWAV:
	if not _streams.has(sname):
		var b := _make(sname)
		var looped := LOOPS.has(base_name(sname))
		if looped:
			b = _seamless(b)
		_streams[sname] = _wav(b, looped, float(MIX.get(base_name(sname), -26.0)))
	return _streams[sname]


static func preload_all() -> void:
	for n in all_names():
		stream(n)


static func bus_for(sname: String) -> String:
	return String(BUS_OF.get(base_name(sname), "Efekt"))


static func _pick(sname: String) -> String:
	if VARIANTS.has(sname):
		return "%s%d" % [sname, randi() % int(VARIANTS[sname])]
	return sname


# ------------------------------------------------------------------ kanallar ve ayarlar

## Ses kanallarını kurar: Ortam / Efekt / Arayuz -> Master (sınırlayıcı + boğuklaştırıcı).
static func setup_audio() -> void:
	if AudioServer.get_bus_index("Efekt") != -1:
		return
	for n in BUSES:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, n)
		AudioServer.set_bus_send(i, "Master")
	# istasyon içi yankı: efektler hafif, ortam sesleri daha geniş
	var fx := AudioServer.get_bus_index("Efekt")
	var rv := AudioEffectReverb.new()
	rv.room_size = 0.42
	rv.damping = 0.6
	rv.wet = 0.16
	rv.dry = 1.0
	AudioServer.add_bus_effect(fx, rv)
	var amb := AudioServer.get_bus_index("Ortam")
	var rv2 := AudioEffectReverb.new()
	rv2.room_size = 0.6
	rv2.damping = 0.5
	rv2.wet = 0.22
	rv2.dry = 1.0
	AudioServer.add_bus_effect(amb, rv2)
	AudioServer.add_bus_effect(amb, AudioEffectAmplify.new())  # ani olaylarda ortamı kısmak için
	_duck_idx = 1
	# ana kanal: ani gürültüleri sınırla + oksijen azalınca boğuklaştır
	var lim: AudioEffect
	if ClassDB.class_exists("AudioEffectHardLimiter"):
		lim = ClassDB.instantiate("AudioEffectHardLimiter")
		lim.set("ceiling_db", -1.0)
	else:
		lim = AudioEffectLimiter.new()
		lim.ceiling_db = -1.0
	var lpf := AudioEffectLowPassFilter.new()
	lpf.cutoff_hz = 20500.0
	AudioServer.add_bus_effect(0, lpf)
	_lowpass_idx = 0
	var gain := AudioEffectAmplify.new()
	gain.volume_db = MASTER_GAIN_DB
	AudioServer.add_bus_effect(0, gain)
	AudioServer.add_bus_effect(0, lim)
	load_settings()


static func _bus_name(key: String) -> String:
	return {"genel": "Master", "efekt": "Efekt", "ortam": "Ortam"}.get(key, "Master")


static func get_volume(key: String) -> float:
	var i := AudioServer.get_bus_index(_bus_name(key))
	return 1.0 if i < 0 else db_to_linear(AudioServer.get_bus_volume_db(i))


static func set_volume(key: String, v: float) -> void:
	var i := AudioServer.get_bus_index(_bus_name(key))
	if i < 0:
		return
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
	AudioServer.set_bus_mute(i, v <= 0.001)


static func load_settings() -> void:
	var cfg := ConfigFile.new()
	var ok := cfg.load(SETTINGS_PATH) == OK
	for k in ["genel", "efekt", "ortam"]:
		set_volume(k, float(cfg.get_value("ses", k, 1.0)) if ok else 1.0)


static func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	for k in ["genel", "efekt", "ortam"]:
		cfg.set_value("ses", k, get_volume(k))
	cfg.save(SETTINGS_PATH)


## amount 0..1: oksijensiz kalınca / bayılırken sesler boğuklaşır (yüksek frekanslar kesilir).
static func set_muffle(amount: float) -> void:
	if _lowpass_idx < 0:
		return
	var e := AudioServer.get_bus_effect(0, 0) as AudioEffectLowPassFilter
	if e != null:
		e.cutoff_hz = lerpf(20500.0, 1800.0, clampf(amount, 0.0, 1.0))


## Ortam kanalını dB kadar kıs (0 = normal).
static func set_duck(db: float) -> void:
	var amb := AudioServer.get_bus_index("Ortam")
	if amb < 0:
		return
	var e := AudioServer.get_bus_effect(amb, 1) as AudioEffectAmplify
	if e != null:
		e.volume_db = db


# ------------------------------------------------------------------ duvar ardından duyma

static func is_occluded(world: World3D, from: Vector3, to: Vector3) -> bool:
	var dir := to - from
	var len := dir.length()
	if len < 0.6:
		return false
	var end := to - dir / len * 0.4  # kaynak duvara monteliyse duvarın kendisine takılma
	var q := PhysicsRayQueryParameters3D.create(from, end, 1)
	return not world.direct_space_state.intersect_ray(q).is_empty()


## Dinleyiciyle kaynak arasında duvar varsa ses yumuşakça boğuklaşır ve kısılır.
## Yaklaşık 0,2 sn'de bir çağır; seviyeyi apply_level ile her kare yaz.
static func update_occlusion(p: AudioStreamPlayer3D) -> void:
	if p == null or not p.is_inside_tree():
		return
	var cam := p.get_viewport().get_camera_3d()
	if cam == null:
		return
	var occ := is_occluded(p.get_world_3d(), cam.global_position, p.global_position)
	var cur: float = p.get_meta("occ", 0.0)
	cur = move_toward(cur, 1.0 if occ else 0.0, 0.34)
	p.set_meta("occ", cur)
	p.attenuation_filter_cutoff_hz = lerpf(14000.0, 800.0, cur)


static func apply_level(p: AudioStreamPlayer3D, base_db: float) -> void:
	if p != null:
		p.volume_db = base_db - 9.0 * float(p.get_meta("occ", 0.0))


# ------------------------------------------------------------------ çalma

static func _scene() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.current_scene if tree != null else null


static func play2d(sname: String, db := 0.0, pitch := 1.0) -> void:
	var sc := _scene()
	if sc == null:
		return
	var n := _pick(sname)
	var p := AudioStreamPlayer.new()
	p.stream = stream(n)
	p.bus = bus_for(n)
	p.volume_db = db
	p.pitch_scale = pitch
	sc.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


static func play3d(sname: String, pos: Vector3, db := 0.0, pitch := 1.0) -> void:
	var sc := _scene()
	if sc == null:
		return
	var n := _pick(sname)
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(n)
	p.bus = bus_for(n)
	p.volume_db = db
	p.pitch_scale = pitch
	p.unit_size = 4.0
	p.max_distance = 35.0
	sc.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()


static func loop3d(parent: Node3D, sname: String, db := 0.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(sname)
	p.bus = bus_for(sname)
	p.volume_db = db
	p.unit_size = 3.0
	p.max_distance = 28.0
	parent.add_child(p)
	return p


static func loop2d(parent: Node, sname: String, db := 0.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream(sname)
	p.bus = bus_for(sname)
	p.volume_db = db
	parent.add_child(p)
	return p


# ------------------------------------------------------------------ sentez

static func _wav(b: PackedFloat32Array, loop: bool, target_db: float) -> AudioStreamWAV:
	var peak := 0.0001
	var sum := 0.0
	for v in b:
		peak = maxf(peak, absf(v))
		sum += v * v
	var rms := sqrt(sum / float(maxi(b.size(), 1)))
	var g := minf(db_to_linear(target_db) / maxf(rms, 0.00001), 0.95 / peak)
	var data := PackedByteArray()
	data.resize(b.size() * 2)
	for i in b.size():
		data.encode_s16(i * 2, int(clampf(b[i] * g, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = b.size()
	return w


## Döngü sonunu başına çapraz geçişle karıştırır: tekrar ederken "tık" sesi olmaz.
static func _seamless(b: PackedFloat32Array) -> PackedFloat32Array:
	var fade := int(0.06 * RATE)
	var n := b.size() - fade
	var out := b.slice(0, n)
	for j in fade:
		var k := float(j) / float(fade)
		out[j] = b[j] * k + b[n + j] * (1.0 - k)
	return out


static func _buf(sec: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(sec * RATE))
	b.fill(0.0)
	return b


static func _n() -> float:
	return _rng.randf_range(-1.0, 1.0)


static func _sq(x: float) -> float:
	return 1.0 if sin(x) >= 0.0 else -1.0


## Basit tını: notalar [frekans, başlangıç] listesi, üstel sönümlü.
static func _chime(b: PackedFloat32Array, notes: Array, decay: float) -> void:
	for i in b.size():
		var t := float(i) / RATE
		var v := 0.0
		for nt in notes:
			var d: float = t - float(nt[1])
			if d >= 0.0:
				var f: float = nt[0]
				v += (sin(TAU * f * d) + 0.3 * sin(TAU * f * 2.0 * d)) * exp(-d * decay) * minf(1.0, d / 0.004)
		b[i] = v


static func _make(sname: String) -> PackedFloat32Array:
	_rng.seed = hash(sname)
	var base := base_name(sname)
	var vi := variant_of(sname)
	var b: PackedFloat32Array
	var lp := 0.0
	var ph := 0.0
	var z := 0.0
	match base:
		"hum":  # istasyon uğultusu
			b = _buf(2.0)
			for i in b.size():
				var t := float(i) / RATE
				lp += (_n() - lp) * 0.03
				b[i] = 0.5 * sin(TAU * 55.0 * t) + 0.25 * sin(TAU * 110.0 * t) \
					+ 0.1 * sin(TAU * 165.0 * t) * (0.7 + 0.3 * sin(TAU * 0.5 * t)) + lp * 0.8
		"gen":  # jeneratör vızıltısı
			b = _buf(2.0)
			for i in b.size():
				var t := float(i) / RATE
				lp += (_n() - lp) * 0.05
				b[i] = (0.6 * sin(TAU * 80.0 * t) + 0.25 * sin(TAU * 160.0 * t) + 0.15 * sin(TAU * 240.0 * t)) \
					* (0.85 + 0.15 * sin(TAU * 4.0 * t)) + lp * 0.4
		"fire":  # uğultu + çıtırtı
			b = _buf(3.0)
			for i in b.size():
				var t := float(i) / RATE
				lp += (_n() - lp) * 0.08
				if _rng.randf() < 28.0 / RATE:
					z = _rng.randf_range(0.3, 1.0)
				z *= 0.992
				b[i] = lp * 2.6 * (0.8 + 0.2 * sin(TAU * 1.0 * t)) + _n() * z * 0.55
		"leak":  # tıslama
			b = _buf(2.0)
			for i in b.size():
				var t := float(i) / RATE
				var n := _n()
				lp += (n - lp) * 0.25
				b[i] = (n - lp) * (0.85 + 0.15 * sin(TAU * 7.0 * t))
		"spark":  # elektrik kıvılcımları
			b = _buf(2.0)
			var zf := 100.0
			for i in b.size():
				var t := float(i) / RATE
				if _rng.randf() < 4.5 / RATE:
					z = 1.0
					zf = _rng.randf_range(60.0, 140.0)
				z *= 0.9985
				b[i] = z * (_n() * 0.7 + 0.5 * _sq(TAU * zf * t))
		"spray":  # yangın tüpü
			b = _buf(1.0)
			for i in b.size():
				var t := float(i) / RATE
				lp += (_n() - lp) * 0.45
				b[i] = lp * (0.9 + 0.1 * sin(TAU * 11.0 * t))
		"weld":  # kaynak cızırtısı
			b = _buf(1.0)
			for i in b.size():
				var t := float(i) / RATE
				var n := _n()
				lp += (n - lp) * 0.3
				if _rng.randf() < 40.0 / RATE:
					z = _rng.randf_range(0.5, 1.0)
				z *= 0.99
				b[i] = 0.25 * _sq(TAU * 100.0 * t) * (0.5 + 0.5 * absf(n)) + (n - lp) * 0.35 + _n() * z * 0.6
		"alarm":  # iki tonlu alarm
			b = _buf(1.2)
			for i in b.size():
				var t := float(i) / RATE
				var f := 0.0
				var env := 0.0
				if t < 0.45:
					f = 740.0
					env = clampf(minf(t, 0.45 - t) / 0.01, 0.0, 1.0)
				elif t >= 0.6 and t < 1.05:
					f = 587.0
					env = clampf(minf(t - 0.6, 1.05 - t) / 0.01, 0.0, 1.0)
				b[i] = (sin(TAU * f * t) + 0.35 * sin(TAU * 3.0 * f * t)) * env
		"heart":  # kalp atışı (düşük oksijen)
			b = _buf(1.0)
			for i in b.size():
				var t := float(i) / RATE
				var v := 0.0
				for s in [[0.0, 1.0], [0.28, 0.7]]:
					var d: float = t - float(s[0])
					if d >= 0.0 and d < 0.2:
						v += sin(TAU * 55.0 * d) * exp(-d * 25.0) * float(s[1])
				b[i] = v
		"pickup":  # metal parça kavrama: kısa çınlama + tık
			b = _buf(0.16)
			var f1 := 520.0 + 170.0 * float(vi)
			for i in b.size():
				var t := float(i) / RATE
				ph += TAU * (f1 + 900.0 * t / 0.16) / RATE
				b[i] = sin(ph) * exp(-t * 20.0) * minf(1.0, t / 0.003) + _n() * exp(-t * 260.0) * 0.5
		"drop":  # yere düşüş: tok darbe + metal tıngırtı
			b = _buf(0.5)
			var fr := 280.0 + 95.0 * float(vi)
			for i in b.size():
				var t := float(i) / RATE
				lp += (_n() - lp) * 0.2
				b[i] = sin(TAU * 95.0 * t) * exp(-t * 18.0) + lp * exp(-t * 30.0) * 2.0 \
					+ sin(TAU * fr * t) * exp(-t * 11.0) * 0.28 + sin(TAU * fr * 2.7 * t) * exp(-t * 16.0) * 0.12
		"fixed":
			b = _buf(0.9)
			_chime(b, [[660.0, 0.0], [880.0, 0.09], [1320.0, 0.18]], 6.0)
		"good":
			b = _buf(0.35)
			_chime(b, [[1400.0, 0.0]], 10.0)
		"bad":
			b = _buf(0.35)
			for i in b.size():
				var t := float(i) / RATE
				b[i] = (_n() * 0.6 + 0.6 * _sq(TAU * 70.0 * t)) * exp(-t * 9.0)
		"warn":  # klakson
			b = _buf(1.8)
			for i in b.size():
				var t := float(i) / RATE
				ph += TAU * (330.0 + 170.0 * fmod(t / 0.9, 1.0)) / RATE
				var env := minf(1.0, t / 0.02) * clampf((1.8 - t) / 0.1, 0.0, 1.0)
				b[i] = (sin(ph) + 0.5 * sin(2.0 * ph) + 0.3 * sin(3.0 * ph)) * env
		"impact":  # meteor çarpması
			b = _buf(1.8)
			for i in b.size():
				var t := float(i) / RATE
				ph += TAU * (70.0 * exp(-t * 1.5) + 30.0) / RATE
				lp += (_n() - lp) * 0.05
				b[i] = sin(ph) * exp(-t * 2.5) + lp * exp(-t * 3.0) * 4.0 + _n() * exp(-t * 40.0) * 0.25
		"deposit":
			b = _buf(0.8)
			for i in b.size():
				var t := float(i) / RATE
				lp += (_n() - lp) * (0.05 + 0.4 * t / 0.8)
				b[i] = lp * sin(PI * t / 0.8) * 1.5
			var ding := _buf(0.8)
			_chime(ding, [[1046.0, 0.5]], 7.0)
			for i in b.size():
				b[i] += ding[i] * 0.5
		"step":  # metal zemin: tok darbe + kısa tıkırtı + hafif metal çınlaması (4 çeşit)
			b = _buf(0.24)
			var f0 := 62.0 + 16.0 * float(vi)
			var ringf := 480.0 + 135.0 * float(vi)
			var cutoff := 0.09 + 0.045 * float(vi)
			for i in b.size():
				var t := float(i) / RATE
				lp += (_n() - lp) * cutoff
				b[i] = sin(TAU * f0 * t) * exp(-t * 26.0) * 0.9 + lp * exp(-t * 52.0) * 1.7 \
					+ sin(TAU * ringf * t) * exp(-t * 36.0) * (0.14 + 0.03 * float(vi)) + _n() * exp(-t * 320.0) * 0.45
		"win":
			b = _buf(1.8)
			_chime(b, [[523.0, 0.0], [659.0, 0.14], [784.0, 0.28], [1047.0, 0.42]], 2.5)
		"lose":
			b = _buf(1.8)
			for i in b.size():
				var t := float(i) / RATE
				ph += TAU * 440.0 * pow(0.25, t / 1.8) / RATE
				b[i] = (sin(ph) + 0.4 * sin(2.0 * ph)) * (0.75 + 0.25 * sin(TAU * 6.0 * t)) \
					* clampf((1.8 - t) / 0.3, 0.0, 1.0) * minf(1.0, t / 0.01)
		"click":
			b = _buf(0.05)
			for i in b.size():
				var t := float(i) / RATE
				b[i] = _n() * exp(-t * 200.0) + sin(TAU * 2000.0 * t) * exp(-t * 150.0)
		"ignite":  # alev parlaması
			b = _buf(0.8)
			for i in b.size():
				var t := float(i) / RATE
				lp += (_n() - lp) * 0.1
				var env := t / 0.12 if t < 0.12 else exp(-(t - 0.12) * 5.0)
				b[i] = lp * env * 3.0 + sin(TAU * 60.0 * t) * env * 0.5
		"breach":  # gövde delinmesi
			b = _buf(1.2)
			for i in b.size():
				var t := float(i) / RATE
				var n := _n()
				lp += (n - lp) * 0.25
				b[i] = sin(TAU * 60.0 * t) * exp(-t * 8.0) + (n - lp) * exp(-t * 2.0) * 0.5 + n * exp(-t * 50.0) * 0.8
		"surge":  # güç dalgalanması
			b = _buf(1.2)
			for i in b.size():
				var t := float(i) / RATE
				ph += TAU * (220.0 * pow(0.25, t / 1.2)) / RATE
				if _rng.randf() < 30.0 / RATE:
					z = 1.0
				z *= 0.995
				b[i] = _sq(ph) * exp(-t * 2.0) * 0.5 + _n() * z * 0.5
		"creak":  # uzaktan metal gıcırtısı / gövde esnemesi (3 çeşit)
			var dur := 1.7 + 0.5 * float(vi)
			b = _buf(dur)
			var f_base := 78.0 + 24.0 * float(vi)
			for i in b.size():
				var t := float(i) / RATE
				var f := f_base + 38.0 * sin(TAU * 0.55 * t) + 14.0 * sin(TAU * 1.9 * t + float(vi))
				ph += TAU * f / RATE
				lp += (_n() - lp) * 0.05
				var env := pow(sin(PI * t / dur), 2.0) * (0.65 + 0.35 * sin(TAU * 7.0 * t))
				b[i] = (sin(ph) + 0.55 * sin(2.0 * ph) + 0.3 * sin(3.0 * ph) + 0.15 * sin(5.0 * ph)) * env * 0.6 + lp * env * 0.7
		"knock":  # uzak boru vuruşu: iki tok darbe + metal çınlaması (2 çeşit)
			b = _buf(1.1)
			for i in b.size():
				var t := float(i) / RATE
				var vv := 0.0
				for hit in [[0.0, 1.0], [0.27 + 0.05 * float(vi), 0.7], [0.9, 0.35]]:
					var d: float = t - float(hit[0])
					if d >= 0.0:
						vv += (sin(TAU * (150.0 + 20.0 * float(vi)) * d) * exp(-d * 22.0) \
							+ sin(TAU * 910.0 * d) * exp(-d * 8.0) * 0.28 + sin(TAU * 1370.0 * d) * exp(-d * 11.0) * 0.12) * float(hit[1])
				b[i] = vv
		"rumble":  # yaklaşan meteor: alçalan, yükselen derin gürleme (6 sn)
			b = _buf(6.0)
			for i in b.size():
				var t := float(i) / RATE
				lp += (_n() - lp) * 0.012
				var env := pow(t / 6.0, 2.0)
				ph += TAU * (34.0 + 10.0 * sin(TAU * 0.8 * t)) / RATE
				b[i] = (sin(ph) * 0.8 + lp * 9.0) * env
		"steam":  # vana buharı: yumuşak tıslama + ince ıslık
			b = _buf(2.0)
			var lp2 := 0.0
			for i in b.size():
				var t := float(i) / RATE
				var n := _n()
				lp += (n - lp) * 0.11
				lp2 += (n - lp2) * 0.55
				var hiss := (lp2 - lp) * (0.75 + 0.25 * sin(TAU * 0.45 * t))
				b[i] = hiss + sin(TAU * (2300.0 + 90.0 * sin(TAU * 0.6 * t)) * t) * 0.025 * (0.6 + 0.4 * sin(TAU * 0.3 * t))
		"breath":  # nefes nefese: iç çekiş + soluk verme (4 sn döngü), oksijen azalınca
			b = _buf(4.0)
			for i in b.size():
				var t := float(i) / RATE
				var cyc := fmod(t, 4.0)
				var env := 0.0
				if cyc < 1.5:
					env = pow(sin(PI * cyc / 1.5), 2.0) * 0.75
				elif cyc >= 1.9 and cyc < 3.6:
					env = pow(sin(PI * (cyc - 1.9) / 1.7), 2.0)
				lp += (_n() - lp) * (0.16 if cyc < 1.7 else 0.1)
				b[i] = (lp * 1.6 + sin(TAU * 170.0 * t) * 0.05) * env
		_:
			b = _buf(0.05)
	return b
