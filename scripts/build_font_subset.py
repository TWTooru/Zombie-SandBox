"""Builds a subsetted Traditional Chinese TTF font for Godot Web/desktop UI.

Extracts ASCII, UI/punctuation symbols, and all Traditional Chinese characters
needed by the Zombie Apocalypse Sim UI and docs from Noto Sans TC (SIL OFL 1.1,
see `assets/fonts/OFL.txt`) into `assets/fonts/ui_tc.ttf`.

Usage: python scripts/build_font_subset.py --source <NotoSansTC ttf>
A variable font is pinned to weight 400 before subsetting.
"""

from __future__ import annotations

import argparse
from pathlib import Path
from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

UI_SYMBOLS = "•—–…：（）「」【】、，。！？％＋－×÷"

EXPLICIT_TC_CHARS = (
    # Digits, time, units, general UI
    "零一二三四五六七八九十百千萬億第天日小時分秒年月倍速"
    "開關啟停重來確認取消套用恢復預設收合展開儲存載入"
    # TopBarHUD
    "人類武裝殭屍死亡生存者倖存者人數統計總計狀態時間白天黑夜夜晚"
    "暫停全速遊戲結束勝利淪陷肅清殲滅撐過了存活"
    # ParamDrawer
    "參數調整面板開局設定重生效即時動態滑桿"
    "初始人口初始感染數零號病人起點醫院隨機"
    "武裝比例感染機率噪音倍率槍聲半徑武器命中率"
    "殭屍速度進化速度顯示音波無限彈藥除錯疊加層"
    # Roles, mutations, states
    "平民一般市民武裝者普通變異狂奔種感官強化追蹤者重甲巨屍重裝突變"
    "巡邏活動遊蕩逃往掩體建築躲藏室內避難開槍反擊接戰射擊"
    "循聲移動調查追擊獵物活人攻擊大門破門近戰撕咬倒地轉化已感染"
    # Inspector & Log
    "個體觀察卡尚未選取目標離場點擊場上像素小人以檢視狀態"
    "姓名編號角色狀態生命血量彈藥擊殺天數體能膽量技巧信任度"
    "跟隨鏡頭解除鎖定人口曲線圖綠線紅線事件日誌清除"
    "爆發開始出現據點失守門被攻破里程碑演化適應全數陣亡屍潮吞沒城鎮"
)


def collect_project_chars(root: Path, source_cmap: dict[int, str]) -> tuple[set[int], set[int]]:
    required: set[int] = set()
    # ASCII printable range U+0020..007E
    for cp in range(0x0020, 0x007F):
        required.add(cp)

    for ch in UI_SYMBOLS + EXPLICIT_TC_CHARS:
        required.add(ord(ch))

    for source_dir in (root / "main", root / "modules"):
        if not source_dir.exists():
            continue
        for file_path in source_dir.rglob("*"):
            if not file_path.is_file() or file_path.suffix.lower() not in {".gd", ".tscn", ".txt"}:
                continue
            text = file_path.read_text(encoding="utf-8", errors="ignore")
            for ch in text:
                if ord(ch) >= 0x0080:
                    required.add(ord(ch))

    requested: set[int] = set(required)
    docs_dir = root / "docs"
    if docs_dir.exists():
        for file_path in docs_dir.rglob("*"):
            if not file_path.is_file() or file_path.suffix.lower() not in {".md", ".txt"}:
                continue
            text = file_path.read_text(encoding="utf-8", errors="ignore")
            for ch in text:
                cp = ord(ch)
                if cp >= 0x2000 and cp in source_cmap:
                    requested.add(cp)

    return required, requested


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--source", required=True, type=Path, help="Noto Sans TC .ttf to subset")
    source = parser.parse_args().source

    repo_root = Path(__file__).resolve().parent.parent
    out_path = repo_root / "assets" / "fonts" / "ui_tc.ttf"
    out_path.parent.mkdir(parents=True, exist_ok=True)

    if not source.exists():
        raise FileNotFoundError(f"Source font not found: {source}")

    font = TTFont(str(source))
    if "fvar" in font:
        font = instantiateVariableFont(font, {"wght": 400})
    source_cmap = font.getBestCmap() or {}
    required_unicodes, unicodes = collect_project_chars(repo_root, source_cmap)
    options = Options()
    options.layout_features = ["*"]
    options.glyph_names = False
    options.notdef_outline = True
    options.hinting = False
    options.desubroutinize = True
    options.drop_tables += ["DSIG", "hdmx", "LTSH", "PCLT", "VDMX", "MERG", "meta"]

    subsetter = Subsetter(options=options)
    subsetter.populate(unicodes=unicodes)
    subsetter.subset(font)
    font.save(str(out_path))
    font.close()

    verify_font = TTFont(str(out_path))
    verify_cmap = verify_font.getBestCmap() or {}
    missing_required = sorted(cp for cp in required_unicodes if cp not in verify_cmap)
    missing_requested = sorted(cp for cp in unicodes if cp not in verify_cmap)
    verify_font.close()
    if missing_required or missing_requested:
        missing = missing_required or missing_requested
        missing_preview = ", ".join(f"{chr(cp)} (U+{cp:04X})" for cp in missing[:10])
        raise RuntimeError(f"{len(missing)} requested codepoints missing from {out_path}: {missing_preview}")

    size_kb = out_path.stat().st_size / 1024.0
    print(f"Generated {out_path} ({size_kb:.1f} KB, {len(unicodes)} requested codepoints, 0 missing)")


if __name__ == "__main__":
    main()
