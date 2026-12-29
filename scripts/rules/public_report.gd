class_name PublicReport
## 處罰條例 §7-1 第1項：民眾可以檢舉的違規，共 18 款（全國法規資料庫，2026-12 查）。
## 不在這裡的違規只有警察當場舉發或科技執法能開單，民眾拍到也不能檢舉。
## data/rules.json 的 reportable 必須跟這張表一致，tests/run_tests.gd 會逐條比對。
##
## 寫法："條"＝整條都可以、"條-項"＝整項、"條-項-款"；「第30條之1」寫成 30.1；§48 沒有分項，寫成第 1 項。
## §55 第1項第1款、第4款與 §56 第1項第1款只有部分情形可以檢舉（人行道、行人穿越道、
## 不依順行方向臨時停車），列在 PARTIAL，遊戲的規則不能直接引用整款。
const LIST := [
	"30-1-2", "30-1-7", "30.1-1",
	"31-6", "31.1-1",
	"33-1-2", "33-1-3", "33-1-4", "33-1-6", "33-1-7", "33-1-9", "33-1-11", "33-1-12", "33-1-13", "33-1-14", "33-1-15", "33-4", "92-7",
	"42",
	"43-1-1", "43-1-3", "43-1-4", "43-3",
	"44-1-2", "44-2", "44-3",
	"45-1-1", "45-1-3", "45-1-4", "45-1-6", "45-1-10", "45-1-11", "45-1-13", "45-1-16", "45-2",
	"47-1",
	"48-1-1", "48-1-2", "48-1-4", "48-1-5", "48-1-7",
	"49",
	"53", "53.1",
	"54",
	"56-1-10", "56-2",
	"60-2-3",
]
const PARTIAL := ["55-1-1", "55-1-4", "56-1-1"]


## 規則的 law 欄（例如「處罰條例 §48 第2款、第7款；安全規則 …」）引用的處罰條例條款，
## 每個都轉成 "條-項-款"；沒有引用處罰條例回傳空陣列
static func cites(law: String) -> Array:
	var at := law.find("處罰條例")
	if at < 0:
		return []
	var text := law.substr(at + 4).split("；")[0]
	text = text.split("（")[0]
	var out := []
	var art := ""
	var para := ""
	for part in text.split("、"):
		var m := RegEx.create_from_string("(?:§(\\d+(?:-\\d+)?))?\\s*(?:第(\\d+)項)?\\s*(?:第(\\d+)款)?").search(part.strip_edges())
		if not m or m.get_string(0).strip_edges() == "":
			continue
		if m.get_string(1) != "":
			art = m.get_string(1).replace("-", ".")
			para = ""
		if m.get_string(2) != "":
			para = m.get_string(2)
		var item := m.get_string(3)
		if art == "48" and para == "":
			para = "1"
		out.append("-".join([art, para, item].filter(func(s): return s != "")))
	return out


## 一個 "條-項-款" 民眾能不能檢舉：表裡有它本身或它的上層（整條、整項）
static func allowed(cite: String) -> bool:
	var parts := cite.split("-")
	for n in range(parts.size(), 0, -1):
		if "-".join(parts.slice(0, n)) in LIST:
			return true
	return false


## 規則民眾能不能檢舉：1 可以、0 不行、-1 引用的條款有的可以有的不行（或部分可檢舉），要人工確認
static func verdict(law: String) -> int:
	var cs := cites(law)
	if cs.is_empty():
		return 0
	if cs.any(func(c): return c in PARTIAL):
		return -1
	var ok := cs.filter(allowed).size()
	return 1 if ok == cs.size() else (0 if ok == 0 else -1)
