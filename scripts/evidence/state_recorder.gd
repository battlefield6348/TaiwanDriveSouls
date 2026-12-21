class_name StateRecorder
## 證據用：只存最近幾秒的「狀態」（車輛位置、燈號、號誌），不錄畫面。
## 結算時再從檢舉人位置重播，平時幾乎不耗效能。

const KEEP := 8.0   # 車禍要錄到撞擊後 5 秒
const PRE := 1.5    # 違規前保留秒數
const POST := 1.5   # 違規後保留秒數

var frames: Array = []  # {t, veh: snapshot, sig: 號誌時鐘, npc: [車流, 行人, NPC 車位置] 或 null}


func push(veh: Dictionary, sig: float, npc = null) -> void:
	frames.append({"t": veh.t, "veh": veh, "sig": sig, "npc": npc})
	while frames.size() > 1 and veh.t - frames[0].t > KEEP:
		frames.pop_front()


func clip_around(t: float, post := POST) -> Array:
	return frames.filter(func(f): return f.t >= t - PRE and f.t <= t + post)
