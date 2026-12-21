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
```

## 地圖

預設地圖為大安區（`maps/daan.json`），選車畫面按 M 可切換到測試路口。

- 大安區：`python3 tools/import_daan.py` 從 OSM（Overpass）與臺北市號誌時制開放資料產生，原始資料快取在 `data_raw/`（不進版控，`--refresh` 重新下載）。車道、標線、路緣、行道樹與路燈依道路等級推算，尚未依現場校正。建物預設不產生（`INCLUDE_BUILDINGS`）。
- 測試路口：`python3 tools/gen_test_map.py` 產生 `maps/test_intersection.json`。

大安區有 NPC 汽車、機車與行人（測試路口沒有，違規測試才可重現）：

- 車輛沿車道行駛（含對向），路口依所在車道選直行或轉彎（左轉走最左道、右轉走最右道），看號誌、跟車，前方有車、行人或玩家會停。機車靠最右道，暫不左轉（兩段式左轉未做）。
- 行人依路口時制等候綠燈，過街後沿對側人行道繼續走。已起步者遇到轉紅仍走完。
- 只在玩家附近模擬（車 260m、行人 180m），太遠就回收再到別處補。
- 行駛中撞到車或行人，遊戲當場結束，結算為「肇事」。

路側牌、路面文字與跨路牌依車道幾何推算。大安區跨路牌使用地圖路名，標誌位置與禁停範圍未經現場核對，不作為違規判定依據。

規則的罰則、法條、說明在 `data/rules.json`。

## 網頁版

推送到 `main` 時，GitHub Actions（`.github/workflows/pages.yml`）會跑測試、匯出網頁版並部署到 GitHub Pages。
使用單執行緒網頁模板，不需要 COOP/COEP 標頭。瀏覽器中需先點一下畫面才能用滑鼠轉頭。

本機匯出：`godot --headless --path . --export-release "Web" build/web/index.html`（需安裝 4.8 匯出模板）。

## 授權

中文字型為思源黑體 Noto Sans TC，採 SIL Open Font License 1.1（見 `fonts/OFL.txt`）。

汽車外觀（玩家轎車與 NPC 車輛）為 Kenney「Car Kit」模型（www.kenney.nl），採 CC0 1.0（見 `assets/vehicles/LICENSE-kenney-car-kit.txt`）。

地圖資料：
- © OpenStreetMap contributors，採 Open Database License 1.0（https://www.openstreetmap.org/copyright）。
- 臺北市政府交通局「臺北市路口號誌時制計畫」，依政府資料開放授權條款第 1 版釋出（https://data.gov.tw/license）。

遊戲內選車畫面也會顯示資料來源。
