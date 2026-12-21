"""Builds a subsetted Traditional Chinese TTF font for Godot Web/desktop UI.

Extracts ASCII, UI/punctuation symbols, and all Traditional Chinese characters
needed by the Zombie Apocalypse Sim UI and docs from Windows Microsoft JhengHei
(`C:/Windows/Fonts/msjh.ttc`, fontNumber=0) into `assets/fonts/ui_tc.ttf`.
"""

from __future__ import annotations

from pathlib import Path
from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont

SOURCE_FONT = Path("C:/Windows/Fonts/msjh.ttc")
FONT_INDEX = 0

UI_SYMBOLS = "☀🌙⏸▶⏩🔄⚙📈📜•—–…：（）「」【】、，。！？％＋－×÷"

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


def collect_project_chars(root: Path) -> set[int]:
    chars: set[int] = set()
    # ASCII printable range U+0020..007E
    for cp in range(0x0020, 0x007F):
        chars.add(cp)

    for ch in UI_SYMBOLS + EXPLICIT_TC_CHARS:
        chars.add(ord(ch))

    for folder_name in ("modules", "docs"):
        folder = root / folder_name
        if not folder.exists():
            continue
        for file_path in folder.rglob("*"):
            if not file_path.is_file():
                continue
            if file_path.suffix.lower() not in {".gd", ".md", ".tscn", ".txt"}:
                continue
            text = file_path.read_text(encoding="utf-8", errors="ignore")
            for ch in text:
                cp = ord(ch)
                if cp >= 0x2000:
                    chars.add(cp)
    return chars


def main() -> None:
    repo_root = Path(__file__).resolve().parent.parent
    out_path = repo_root / "assets" / "fonts" / "ui_tc.ttf"
    out_path.parent.mkdir(parents=True, exist_ok=True)

    if not SOURCE_FONT.exists():
        raise FileNotFoundError(f"Source font not found: {SOURCE_FONT}")

    unicodes = collect_project_chars(repo_root)

    font = TTFont(str(SOURCE_FONT), fontNumber=FONT_INDEX)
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

    size_kb = out_path.stat().st_size / 1024.0
    print(f"Generated {out_path} ({size_kb:.1f} KB, {len(unicodes)} requested codepoints)")


if __name__ == "__main__":
    main()
