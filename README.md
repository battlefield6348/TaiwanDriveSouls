# TaiwanDriveSouls

台灣駕駛模擬（Godot 4.8）。規劃見 [docs/PLAN.md](docs/PLAN.md)，法規與地圖資料研究見 `docs/research/`。

## 執行

用 Godot 4.8 開啟本資料夾執行，或：

```
godot --path .
```

開局按 1 選汽車、2 選機車。按 I 發動、空白鍵放手煞車（機車：收腳架），F1 看全部按鍵。
停妥後按 Enter 結束並結算。M0 為測試模式：所有違規都會記錄。

## 測試

```
godot --headless --path . --script res://tests/run_tests.gd     # 幾何、按鍵狀態、規則判定
godot --headless --path . --script res://tests/smoke_test.gd    # 開車 → 違規 → 結算重播
godot --path . --script res://tests/screenshot.gd -- <資料夾>    # 截圖（需要顯示環境）
```

## 地圖

測試路口由 `tools/gen_test_map.py` 產生 `maps/test_intersection.json`（`python3 tools/gen_test_map.py`）。
規則的罰則、法條、說明在 `data/rules.json`。

## 網頁版

推送到 `main` 時，GitHub Actions（`.github/workflows/pages.yml`）會跑測試、匯出網頁版並部署到 GitHub Pages。
使用單執行緒網頁模板，不需要 COOP/COEP 標頭。瀏覽器中需先點一下畫面才能用滑鼠轉頭。

本機匯出：`godot --headless --path . --export-release "Web" build/web/index.html`（需安裝 4.8 匯出模板）。

## 授權

中文字型為思源黑體 Noto Sans TC，採 SIL Open Font License 1.1（見 `fonts/OFL.txt`）。
