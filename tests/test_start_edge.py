"""Rule: the start command is edge-triggered, never level-held.

A jammed, taped-down or deliberately held start pushbutton must not restart
the plant after a stop, a controlled shutdown or an ESD reset. The plant may
only enter PLANT_PRESTART on the rising edge of xDI_StartPB.
"""

from __future__ import annotations

from pathlib import Path

SRC = Path(__file__).resolve().parent.parent / "src"


def strip_comments(text: str) -> str:
    while "(*" in text:
        start = text.index("(*")
        end = text.index("*)", start) + 2
        text = text[:start] + text[end:]
    return text


def main_prg() -> str:
    return strip_comments((SRC / "MAIN_PRG.st").read_text())


def test_start_edge_is_computed_from_the_pushbutton():
    text = main_prg()
    assert "xStartEdge := xStartCmd AND NOT xStartPrev;" in text, (
        "MAIN_PRG.st must derive xStartEdge from xStartCmd and its previous scan"
    )
    assert "xStartPrev := xStartCmd;" in text, (
        "MAIN_PRG.st must store the current start command for the next scan"
    )


def test_idle_uses_the_edge_not_the_level():
    text = main_prg()
    idle = text.split("PLANT_IDLE:")[1].split("PLANT_PRESTART:")[0]
    assert "IF xStartEdge AND xPermitsOk THEN" in idle, (
        "PLANT_IDLE must leave for PLANT_PRESTART on xStartEdge only"
    )
    assert "IF xStartCmd AND" not in idle, (
        "PLANT_IDLE must not test the held start command directly"
    )


def test_no_legacy_start_latch_remains():
    text = main_prg()
    assert "xStartLatch" not in text, (
        "the level-held xStartLatch was replaced by edge detection and must be gone"
    )
