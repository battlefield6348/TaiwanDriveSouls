"""把中文字型縮成只含遊戲用到的字，減少網頁版下載量（12MB → 數百 KB）。
用法：uvx --from fonttools python tools/subset_font.py <完整的 NotoSansTC 可變字型.ttf>
完整字型從 Google Fonts 的 Noto Sans TC 下載。遊戲加了新字後重跑；run_tests 的 test_font 會抓出缺字。"""
import json
import pathlib
import sys

from fontTools import subset

ROOT = pathlib.Path(__file__).resolve().parent.parent
chars = {chr(c) for c in [*range(0x20, 0x7F), *range(0xA0, 0x100), *range(0x2010, 0x2027), *range(0x2190, 0x219A), *range(0x3000, 0x3012), *range(0xFF01, 0xFF5F)]}
for p in [*ROOT.glob("scripts/**/*.gd"), *ROOT.glob("scenes/*.tscn")]:
    chars |= set(p.read_text())
for p in [*ROOT.glob("maps/*.json"), *ROOT.glob("data/*.json")]:
    chars |= set(json.dumps(json.loads(p.read_text()), ensure_ascii=False))

opt = subset.Options(layout_features=["*"], notdef_outline=True)
font = subset.load_font(sys.argv[1], opt)
s = subset.Subsetter(opt)
s.populate(unicodes=[ord(c) for c in chars if c >= " "])
s.subset(font)
out = ROOT / "fonts/NotoSansTC.ttf"
subset.save_font(font, out, opt)
print(len(chars), "字", out.stat().st_size, "bytes")
