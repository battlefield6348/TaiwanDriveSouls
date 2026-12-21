# TaiwanDriveSouls

台灣駕駛模擬（Godot 4.8）。規劃見 [docs/PLAN.md](docs/PLAN.md)，法規與地圖資料研究見 `docs/research/`。

## 執行

用 Godot 4.8 開啟本資料夾執行，或：

```
godot --path .
```

開局可點選車種，或按 1 選汽車、2 選機車。按 B 繫安全帶（機車：戴安全帽），按 I 發動、空白鍵放手煞車（機車：收腳架），F1 看全部按鍵。
停妥後按 Enter 結束並結算。M0 為測試模式：所有違規都會記錄。

## 測試

```
godot --headless --path . --script res://tests/run_tests.gd     # 幾何、按鍵狀態、規則判定
godot --headless --path . --script res://tests/smoke_test.gd    # 開車 → 違規 → 結算重播
godot --path . --script res://tests/screenshot.gd -- <資料夾>    # 截圖（需要顯示環境）
godot --path . --rendering-driver opengl3 --script res://tests/perf.gd   # 效能量測（需要顯示環境）
python3 tools/check_map.py                                              # 地圖可行駛性：車道與路口轉彎路徑不碰路緣與房子
```

不想在本機裝 Godot 可用 Docker（見 `docker/compose.yml`）：

```
docker compose -f docker/compose.yml run --rm test     # 跑測試
docker compose -f docker/compose.yml run --rm export   # 匯出網頁版到 build/web
docker compose -f docker/compose.yml up -d web         # http://localhost:8080
```

## 地圖

地圖是程式隨機生成的台灣風格城市（不模擬真實地點），選車畫面按 M 切換：1 號城、2 號城、3 號城、測試路口。

- 城市：`python3 tools/gen_city.py` 以固定種子產生 `maps/city_1.json`～`city_3.json`，每張約 1.2km 見方，混合不規則棋盤街區、斜向大馬路（六岔、八岔路口）、彎曲的舊市區與死巷、成對單行道、沿河的彎曲快速道路；1 號以棋盤為主、2 號多斜路、3 號以舊市區為主。車道、標線、路緣、行道樹與路燈依道路等級推算；人行道後方沿路蓋白色方塊房子（多數 3～5 層、少數高樓，不擋路、不蓋在河岸）。路緣在路口前與停止線同位置收尾，轉角做成圓角讓右轉車道的車轉得過去；舊市區死巷末端離其他道路至少 18m。速限依安全規則 §93 預設（幹道 50、不劃線的巷道 30、沿河快速道路 70）；無號誌路口分幹線道與支線道，支線道設停車再開、讓路或閃光號誌，部分路口繪網狀線；路口每條路兩側 10m 畫紅線（禁止臨時停車）；雙向各 2 車道以上的幹道設中央分隔島（島頭黃黑相間，島頭前劃槽化線）；同向三車道以上的號誌路口設機車待轉區與遵20（機車須兩段式左轉，NPC 機車也會）；路口端各車道依實際出口指定方向（指向線、「左彎專用」標字），NPC 照車道方向轉彎；單向 3 車道以上的幹道內側車道禁行機車（黃色「禁行機車」標字，不劃停等區）。主、次要道路交會處設號誌（燈桿立在路口對面右側人行道，掛速限牌，懸臂掛橫向道路路名牌，燈頭旁有倒數計時；穿越道兩端有行人號誌與行人倒數），依進入方向分時相（斜路另開時相），同一時間只有一個方向綠燈；時制比實際短，紅燈最長約 45 秒。
- 測試路口：`python3 tools/gen_test_map.py` 產生 `maps/test_intersection.json`。

城市地圖有 NPC 汽車、機車與行人（測試路口沒有，違規測試才可重現）：

- 車輛沿車道行駛（含對向），路口依車道指定方向直行或轉彎，看號誌、跟車，前方有車、行人或玩家會停；無號誌路口支線道停車再開、讓路。機車靠最右道，有待轉區的路口會兩段式左轉，其他路口不左轉。
- 玩家與 NPC 的輪胎依車速滾動，前輪隨方向盤（NPC 依行駛曲率）轉向。
- 行人依路口時制等候綠燈，過街後沿對側人行道繼續走。已起步者遇到轉紅仍走完。
- 只在玩家附近模擬（車 260m、行人 180m），太遠就回收再到別處補。
- 行駛中撞到車或行人：車停下，被撞的機車倒地、行人倒下，其他 NPC 會停在後方；5 秒後結算為「肇事」，重播自己與對方的行車紀錄器（撞人時改用路過車輛的）。
- 停在車道中擋住後車：後車停下 2 秒後閃大燈、按喇叭，再等一下就打方向燈換到隔壁同向車道繞過；前方沒有紅燈、車輛或行人卻停著，會被後車行車紀錄器檢舉「無故於車道中暫停」。
- 約四分之一的汽車駕駛跟車太近，反應慢 0.8 秒；你急煞時可能被追撞，5 秒後結算為「遭後車追撞」，重播自己的後鏡頭與後車的行車紀錄器。
- 違規的檢舉與重播都來自其他車輛的行車紀錄器：從當時拍得到玩家的 NPC 車裡挑（50m 內、玩家在鏡頭 ±40° 內、中間沒被房子擋住，越靠畫面中央越優先）；都拍不到（或測試路口沒有 NPC）就假想同車道後方一台車。重播畫面用紅框與「你」標出玩家的車，出了畫面則在邊緣用箭頭指方向。

路側牌、路面文字與跨路牌依車道幾何推算，跨路牌使用生成的路名；這些路側牌與跨路牌不作為違規判定依據；停車再開（停止線前沒停住）、網狀線（範圍內停車）、路口紅線（靠邊停車）與槽化線（開進斜紋區）依地圖上的停止線、網狀線範圍、紅線與槽化線範圍判定。

規則的罰則、法條、說明在 `data/rules.json`。路口與路段設施的生成規則與進度見 [docs/intersection_rules.md](docs/intersection_rules.md)。

## 網頁版

推送到 `main` 時，GitHub Actions（`.github/workflows/pages.yml`）會跑測試、匯出網頁版並部署到 GitHub Pages。
使用單執行緒網頁模板，不需要 COOP/COEP 標頭。瀏覽器中需先點一下畫面才能用滑鼠轉頭。

本機匯出：`godot --headless --path . --export-release "Web" build/web/index.html`（需安裝 4.8 匯出模板）。

## 授權

中文字型為思源黑體 Noto Sans TC，採 SIL Open Font License 1.1（見 `fonts/OFL.txt`）。

汽車外觀（玩家轎車與 NPC 車輛）為 Kenney「Car Kit」模型（www.kenney.nl），採 CC0 1.0（見 `assets/vehicles/LICENSE-kenney-car-kit.txt`）。
汽車內裝（儀表板、前座、方向盤、踏板）取自 som_natalino 的「Red SUV」內裝版本（som-natalino.itch.io/red-suv），採 CC0 1.0（見 `assets/vehicles/interior/LICENSE-red-suv.txt`）。

地圖全部由程式生成，未使用外部地圖資料。
