#!/usr/bin/env python3
"""Generate dark and light architecture SVGs for vapor-plugin-claude-reset.

Pure Python 3 stdlib (zero external dependencies).
Run: python3 docs/diagrams/generate.py
"""

from __future__ import annotations

from pathlib import Path
from xml.sax.saxutils import escape

FONT_MONO = "ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace"

THEMES: dict[str, dict[str, str]] = {
    "dark": {
        "canvas": "#121212",
        "grid": "#1b1b1b",
        "card": "#1c1c1c",
        "subcard": "#232323",
        "border": "#343434",
        "accent": "#e85d2a",
        "accent_soft": "#2c1b15",
        "ok": "#2fa36b",
        "ok_soft": "#162820",
        "warn": "#d49b27",
        "text": "#f2f2f0",
        "muted": "#a3a39e",
        "badge_text": "#ffffff",
    },
    "light": {
        "canvas": "#ededeb",
        "grid": "#e3e3e0",
        "card": "#ffffff",
        "subcard": "#e2e2df",
        "border": "#cfcfca",
        "accent": "#e85d2a",
        "accent_soft": "#fbe9e2",
        "ok": "#238756",
        "ok_soft": "#e1f2e9",
        "warn": "#b88214",
        "text": "#141414",
        "muted": "#5c5c58",
        "badge_text": "#ffffff",
    },
}


def text_el(
    x: float,
    y: float,
    content: str,
    *,
    fill: str,
    size: float = 10.5,
    weight: str = "400",
    anchor: str = "start",
    letter_spacing: str | None = None,
) -> str:
    attrs = [
        f'x="{x}"',
        f'y="{y}"',
        f'fill="{fill}"',
        f'font-family="{FONT_MONO}"',
        f'font-size="{size}"',
        f'font-weight="{weight}"',
        f'text-anchor="{anchor}"',
    ]
    if letter_spacing:
        attrs.append(f'letter-spacing="{letter_spacing}"')
    return f"  <text {' '.join(attrs)}>{escape(content)}</text>"


def render_svg(theme_name: str, t: dict[str, str]) -> str:
    lines: list[str] = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        (
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 400" '
            'width="960" height="400" role="img" '
            'aria-label="vapor-plugin-claude-reset architecture diagram">'
        ),
        "  <defs>",
        '    <pattern id="grid" width="24" height="24" patternUnits="userSpaceOnUse">',
        f'      <path d="M 24 0 L 0 0 0 24" fill="none" stroke="{t["grid"]}" stroke-width="1"/>',
        "    </pattern>",
        (
            '    <marker id="arrow-accent" viewBox="0 0 10 10" refX="8.5" refY="5" '
            'markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
        ),
        f'      <path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="{t["accent"]}"/>',
        "    </marker>",
        (
            '    <marker id="arrow-ok" viewBox="0 0 10 10" refX="8.5" refY="5" '
            'markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
        ),
        f'      <path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="{t["ok"]}"/>',
        "    </marker>",
        "  </defs>",
        "",
        "  <!-- Canvas & subtle grid -->",
        f'  <rect width="960" height="400" fill="{t["canvas"]}"/>',
        '  <rect width="960" height="400" fill="url(#grid)"/>',
        "",
        "  <!-- Header -->",
        f'  <circle cx="34" cy="33" r="4" fill="{t["accent"]}"/>',
        text_el(
            46,
            37,
            "VAPOR-PLUGIN-CLAUDE-RESET  \u00b7  vapor.town",
            fill=t["text"],
            size=11.5,
            weight="700",
            letter_spacing="1.2",
        ),
        text_el(
            932,
            37,
            "claim_reset:claude  \u00b7  WKWebView  \u00b7  TLA+ verified",
            fill=t["muted"],
            size=10,
            weight="500",
            anchor="end",
        ),
        f'  <line x1="28" y1="52" x2="932" y2="52" stroke="{t["border"]}" stroke-width="1"/>',
        "",
        "  <!-- ============================================================ -->",
        "  <!-- STEP 1: vapord Pool Coordinator                              -->",
        "  <!-- ============================================================ -->",
        f'  <rect x="28" y="68" width="252" height="270" rx="14" fill="{t["card"]}" stroke="{t["border"]}" stroke-width="1.25"/>',
        f'  <rect x="44" y="83" width="26" height="18" rx="6" fill="{t["subcard"]}" stroke="{t["border"]}" stroke-width="1"/>',
        text_el(57, 95.5, "01", fill=t["muted"], size=9.5, weight="700", anchor="middle"),
        text_el(78, 96, "vapord Pool Coordinator", fill=t["text"], size=11.5, weight="700"),
        text_el(44, 113, "Detects weekly limit & dispatches", fill=t["muted"], size=9.5),
        "",
        "  <!-- Step 1A: Trigger -->",
        f'  <rect x="44" y="126" width="220" height="88" rx="10" fill="{t["subcard"]}" stroke="{t["border"]}" stroke-width="1"/>',
        f'  <circle cx="57" cy="142" r="3.2" fill="{t["warn"]}"/>',
        text_el(66, 145.5, "ELIGIBILITY TRIGGER", fill=t["warn"], size=9.5, weight="700", letter_spacing="0.5"),
        text_el(56, 166, "usage >= 98% weekly", fill=t["text"], size=10.5, weight="500"),
        text_el(56, 184, "> 24h left in window", fill=t["text"], size=10.5, weight="500"),
        text_el(56, 202, "provider == claude", fill=t["muted"], size=10),
        "",
        "  <!-- Step 1B: Request -->",
        f'  <rect x="44" y="226" width="220" height="96" rx="10" fill="{t["subcard"]}" stroke="{t["border"]}" stroke-width="1"/>',
        f'  <circle cx="57" cy="242" r="3.2" fill="{t["accent"]}"/>',
        text_el(66, 245.5, "PLUGIN ACTION REQUEST", fill=t["accent"], size=9.5, weight="700", letter_spacing="0.5"),
        text_el(56, 266, "cap: claim_reset:claude", fill=t["text"], size=10, weight="500"),
        text_el(56, 284, "key: claude:id:YYYY-Www", fill=t["muted"], size=10),
        text_el(56, 304, "1 JSON line -> plugin stdin", fill=t["muted"], size=9.5),
        "",
        "  <!-- Arrow 1 -> 2 -->",
        (
            f'  <line x1="280" y1="203" x2="321" y2="203" stroke="{t["accent"]}" '
            'stroke-width="2" marker-end="url(#arrow-accent)"/>'
        ),
        text_el(300, 193, "stdin", fill=t["accent"], size=9.5, weight="700", anchor="middle"),
        text_el(300, 217, "JSON", fill=t["muted"], size=9, anchor="middle"),
        "",
        "  <!-- ============================================================ -->",
        "  <!-- STEP 2: vapor-plugin-claude-reset (accent highlight)         -->",
        "  <!-- ============================================================ -->",
        f'  <rect x="324" y="68" width="312" height="270" rx="14" fill="{t["card"]}" stroke="{t["accent"]}" stroke-width="1.75"/>',
        f'  <rect x="340" y="83" width="26" height="18" rx="6" fill="{t["accent"]}"/>',
        text_el(353, 95.5, "02", fill=t["badge_text"], size=9.5, weight="700", anchor="middle"),
        text_el(374, 96, "vapor-plugin-claude-reset", fill=t["text"], size=11.5, weight="700"),
        text_el(340, 113, "macOS WKWebView (.prohibited / zero focus steal)", fill=t["muted"], size=9.5),
        "",
        "  <!-- Step 2A: Deterministic StoreId -->",
        f'  <rect x="340" y="126" width="280" height="56" rx="10" fill="{t["subcard"]}" stroke="{t["border"]}" stroke-width="1"/>',
        text_el(352, 143, "1. DETERMINISTIC PROFILE (StoreId)", fill=t["accent"], size=9.5, weight="700", letter_spacing="0.4"),
        text_el(352, 160, "UUIDv5 -> WKWebsiteDataStore", fill=t["text"], size=10, weight="500"),
        text_el(352, 174, "Shared profile IDs with vapor-browser", fill=t["muted"], size=9.5),
        "",
        "  <!-- Step 2B: DOM Inspection -->",
        f'  <rect x="340" y="191" width="280" height="62" rx="10" fill="{t["subcard"]}" stroke="{t["border"]}" stroke-width="1"/>',
        text_el(352, 208, "2. VERIFY claude.ai/settings/usage", fill=t["accent"], size=9.5, weight="700", letter_spacing="0.4"),
        text_el(352, 225, "Verify signed-in email matches account", fill=t["text"], size=10, weight="500"),
        text_el(352, 241, 'Unambiguous "Reset for free" button', fill=t["muted"], size=9.5),
        "",
        "  <!-- Step 2C: Atomic Journal Before Click -->",
        f'  <rect x="340" y="262" width="280" height="60" rx="10" fill="{t["ok_soft"]}" stroke="{t["ok"]}" stroke-width="1.25"/>',
        text_el(352, 279, "3. ATOMIC FLOCK JOURNAL -> CLICK", fill=t["ok"], size=9.5, weight="700", letter_spacing="0.4"),
        text_el(352, 296, "Write weekly journal BEFORE clicking", fill=t["text"], size=10, weight="600"),
        text_el(352, 312, "Enforces JournalBeforeClick invariant", fill=t["muted"], size=9.5),
        "",
        "  <!-- Arrow 2 -> 3 -->",
        (
            f'  <line x1="636" y1="203" x2="677" y2="203" stroke="{t["ok"]}" '
            'stroke-width="2" marker-end="url(#arrow-ok)"/>'
        ),
        text_el(656, 193, "stdout", fill=t["ok"], size=9.5, weight="700", anchor="middle"),
        text_el(656, 217, "JSON", fill=t["muted"], size=9, anchor="middle"),
        "",
        "  <!-- ============================================================ -->",
        "  <!-- STEP 3: Response & Native Verification                       -->",
        "  <!-- ============================================================ -->",
        f'  <rect x="680" y="68" width="252" height="270" rx="14" fill="{t["card"]}" stroke="{t["border"]}" stroke-width="1.25"/>',
        f'  <rect x="696" y="83" width="26" height="18" rx="6" fill="{t["ok"]}"/>',
        text_el(709, 95.5, "03", fill=t["badge_text"], size=9.5, weight="700", anchor="middle"),
        text_el(730, 96, "Response & Verify", fill=t["text"], size=11.5, weight="700"),
        text_el(696, 113, "Never trusts click without probe", fill=t["muted"], size=9.5),
        "",
        "  <!-- Step 3A: Plugin Response -->",
        f'  <rect x="696" y="126" width="220" height="88" rx="10" fill="{t["subcard"]}" stroke="{t["border"]}" stroke-width="1"/>',
        f'  <circle cx="709" cy="142" r="3.2" fill="{t["ok"]}"/>',
        text_el(718, 145.5, "PLUGIN ACTION RESPONSE", fill=t["ok"], size=9.5, weight="700", letter_spacing="0.5"),
        text_el(708, 166, '{"status":"submitted"}', fill=t["text"], size=10.5, weight="600"),
        text_el(708, 184, "or not_claimed / not_offered", fill=t["muted"], size=9.5),
        text_el(708, 202, "1 JSON line on stdout", fill=t["muted"], size=9.5),
        "",
        "  <!-- Step 3B: Native Re-probe -->",
        f'  <rect x="696" y="226" width="220" height="96" rx="10" fill="{t["subcard"]}" stroke="{t["ok"]}" stroke-width="1.15"/>',
        f'  <circle cx="709" cy="242" r="3.2" fill="{t["ok"]}"/>',
        text_el(718, 245.5, "NATIVE VAPORD RE-PROBE", fill=t["ok"], size=9.5, weight="700", letter_spacing="0.5"),
        text_el(708, 266, "runs: claude -p /usage", fill=t["text"], size=10.5, weight="500"),
        text_el(708, 284, "confirms usage dropped", fill=t["muted"], size=10),
        text_el(708, 304, "marks account -> Ready", fill=t["ok"], size=10.5, weight="700"),
        "",
        "  <!-- ============================================================ -->",
        "  <!-- Footer: Formal Safety Invariants                             -->",
        "  <!-- ============================================================ -->",
        f'  <rect x="28" y="352" width="904" height="32" rx="10" fill="{t["card"]}" stroke="{t["border"]}" stroke-width="1"/>',
        text_el(44, 371.5, "TLA+ INVARIANTS (specs/ResetClaim.tla):", fill=t["muted"], size=9.5, weight="700"),
        f'  <circle cx="310" cy="368" r="3" fill="{t["ok"]}"/>',
        text_el(319, 371.5, "JournalBeforeClick", fill=t["text"], size=10, weight="600"),
        f'  <circle cx="464" cy="368" r="3" fill="{t["ok"]}"/>',
        text_el(473, 371.5, "AtMostOncePerWindow", fill=t["text"], size=10, weight="600"),
        f'  <circle cx="624" cy="368" r="3" fill="{t["accent"]}"/>',
        text_el(633, 371.5, "OnlyClickUnambiguousVerifiedOffer", fill=t["text"], size=10, weight="600"),
        "</svg>",
        "",
    ]
    return "\n".join(lines)


def main() -> None:
    out_dir = Path(__file__).resolve().parent
    for name, theme in THEMES.items():
        svg = render_svg(name, theme)
        out_path = out_dir / f"architecture-{name}.svg"
        out_path.write_text(svg, encoding="utf-8")
        print(f"wrote {out_path}")


if __name__ == "__main__":
    main()
