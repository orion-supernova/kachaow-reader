#!/usr/bin/env python3
"""Builds the Ka-Chaow docs site into docs/site/ (no dependencies).

    python3 docs/build_site.py      then open docs/site/index.html

- Markdown docs in docs/ become pages with the shared sidebar.
- Hand-made HTML pages (premium.html, next-steps.html) keep their own
  look and get the same sidebar injected.
- docs/ui-review/*.png becomes a screenshot gallery.
- A Markdown link to an .mp3 or .wav file, e.g. [▶ name](audio/x.mp3),
  becomes an inline audio player.

To add a doc: drop a .md file in docs/ and list it in NAV below.
"""
from __future__ import annotations

import html
import re
import shutil
from datetime import date
from pathlib import Path

DOCS = Path(__file__).resolve().parent
OUT = DOCS / "site"

# (section, [(source file, title, one-line summary)])
NAV = [
    ("Overview", [
        ("next-steps.html", "Where we are", "Status of the app and what comes next"),
    ]),
    ("Business", [
        ("premium.html", "Plans", "Free, Pro and Ultra: what each includes"),
        ("competitors.md", "Competitors and pricing", "Competitor table, voice costs, Pro and Ultra limits"),
        ("ask-ai-plan.md", "Ask AI plan", "Quick, Smart and Deep modes, limits, provider choice"),
        ("terms-lifetime-patch.md", "Lifetime terms patch", "Terms and privacy text for Lifetime and Studio Voices"),
    ]),
    ("Product", [
        ("DESIGN_BRIEF.md", "Design brief", "The look and feel the app aims for"),
        ("design-direction.md", "Design direction", "Lamplit (the default style), the shared components and the rules for using them"),
        ("app-styles.md", "App styles", "The style engine, how to add a style, and the briefs for Cut Paper, Aura, Ka-Chaow! and Still"),
        ("design-system.md", "Design system", "Tokens, motion, glass, components and the reasons behind them"),
        ("ui-review", "UI review", "Screenshots of every redesigned screen, light and dark"),
        ("accessibility.md", "Accessibility", "Screen readers, text size, contrast"),
        ("voices-research.md", "Voices research", "On-device and cloud voice options"),
        ("voice-quality.md", "Studio Voices quality", "Why ours sounded worse than ElevenReader, A/B samples, the fix"),
        ("book-clubs.md", "Book clubs", "Invite-only clubs with spoiler-safe discussion: what v1 ships and what's next"),
    ]),
]


def out_name(src: str) -> str:
    if src == "ui-review":
        return "ui-review.html"
    return Path(src).with_suffix(".html").name


# ---------------------------------------------------------------- markdown

def inline(text: str) -> str:
    codes: list[str] = []

    def keep_code(m):
        codes.append(f"<code>{html.escape(m.group(1))}</code>")
        return f"\x00{len(codes) - 1}\x00"

    text = re.sub(r"`([^`]+)`", keep_code, text)
    text = html.escape(text, quote=False)

    def link(m):
        label, href = m.group(1), m.group(2)
        if re.search(r"\.(mp3|wav)$", href, re.I):
            # Pages are built into site/, one level below the docs.
            src = href if re.match(r"[a-z]+:|/", href) else "../" + href
            return (f'<span class="kd-audio"><span>{label}</span>'
                    f'<audio controls preload="none" src="{src}"></audio></span>')
        if not re.match(r"[a-z]+:", href):
            href = re.sub(r"\.md(#|$)", r".html\1", href)
        ext = ' target="_blank" rel="noopener"' if href.startswith("http") else ""
        return f'<a href="{href}"{ext}>{label}</a>'

    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", link, text)
    text = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", text)
    text = re.sub(r"(?<![\w*])\*([^*\n]+)\*(?![\w*])", r"<em>\1</em>", text)
    return re.sub(r"\x00(\d+)\x00", lambda m: codes[int(m.group(1))], text)


def slug(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", re.sub(r"<[^>]+>", "", text).lower()).strip("-")


def md_to_html(md: str) -> tuple[str, str, list[tuple[int, str, str]]]:
    """Returns (title, body html, headings for the page outline)."""
    lines = md.replace("\t", "    ").split("\n")
    out: list[str] = []
    heads: list[tuple[int, str, str]] = []
    title = ""
    i = 0
    para: list[str] = []

    def flush():
        if para:
            out.append(f"<p>{inline(' '.join(para))}</p>")
            para.clear()

    def is_list(line: str):
        return re.match(r"^(\s*)([-*+]|\d+[.)])\s+(.*)$", line)

    while i < len(lines):
        line = lines[i]
        if not line.strip():
            flush(); i += 1; continue
        if line.startswith("```"):
            flush()
            j = i + 1
            while j < len(lines) and not lines[j].startswith("```"):
                j += 1
            out.append("<pre><code>" + html.escape("\n".join(lines[i + 1:j])) + "</code></pre>")
            i = j + 1; continue
        m = re.match(r"^(#{1,4})\s+(.*)$", line)
        if m:
            flush()
            level, text = len(m.group(1)), inline(m.group(2).strip())
            if level == 1 and not title:
                title = re.sub(r"<[^>]+>", "", text)
                out.append(f"<h1>{text}</h1>")
            else:
                s = slug(text)
                heads.append((level, s, re.sub(r"<[^>]+>", "", text)))
                out.append(f'<h{level} id="{s}">{text}</h{level}>')
            i += 1; continue
        if line.lstrip().startswith("|") and i + 1 < len(lines) and re.match(r"^\s*\|?\s*:?-{3,}", lines[i + 1]):
            flush()
            def cells(l):
                return [c.strip() for c in l.strip().strip("|").split("|")]
            head = cells(line)
            rows = []
            j = i + 2
            while j < len(lines) and lines[j].lstrip().startswith("|"):
                rows.append(cells(lines[j])); j += 1
            t = ['<div class="table"><table><thead><tr>']
            t += [f"<th>{inline(c)}</th>" for c in head]
            t.append("</tr></thead><tbody>")
            for r in rows:
                t.append("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in r) + "</tr>")
            t.append("</tbody></table></div>")
            out.append("".join(t))
            i = j; continue
        if line.startswith(">"):
            flush()
            q = []
            while i < len(lines) and lines[i].startswith(">"):
                q.append(lines[i][1:].strip()); i += 1
            out.append(f"<blockquote><p>{inline(' '.join(q))}</p></blockquote>")
            continue
        if is_list(line):
            flush()
            # Nested lists by indentation; continuation lines join the item.
            stack: list[tuple[int, str]] = []
            html_parts: list[str] = []
            while i < len(lines):
                l = lines[i]
                lm = is_list(l)
                if lm:
                    ind = len(lm.group(1))
                    tag = "ol" if lm.group(2)[0].isdigit() else "ul"
                    if not stack or ind > stack[-1][0]:
                        html_parts.append(f"<{tag}>")
                        stack.append((ind, tag))
                    else:
                        while stack and ind < stack[-1][0]:
                            html_parts.append(f"</li></{stack.pop()[1]}>")
                        html_parts.append("</li>")
                    html_parts.append("<li>" + inline(lm.group(3)))
                    i += 1
                elif l.strip() and l.startswith(" ") and stack:
                    html_parts.append(" " + inline(l.strip()))
                    i += 1
                else:
                    break
            while stack:
                html_parts.append(f"</li></{stack.pop()[1]}>")
            out.append("".join(html_parts))
            continue
        if re.match(r"^-{3,}\s*$", line):
            flush(); out.append("<hr>"); i += 1; continue
        if line.lstrip().startswith("<") and not para:
            out.append(line); i += 1; continue
        para.append(line.strip())
        i += 1
    flush()
    return title, "\n".join(out), heads


# ---------------------------------------------------------------- layout

CSS = """
:root{--canvas:#f6f1e9;--surface:#fffdf9;--ink:#1d1a17;--muted:#6b635a;--faint:#9a9187;
--hair:#e4dcd0;--accent:#c92f2f;--accent-soft:#f8e3df;--code:#f0e9de;--side:#efe8dd;color-scheme:light}
@media (prefers-color-scheme:dark){:root{--canvas:#121116;--surface:#1b1a20;--ink:#f2ede4;--muted:#b0a89c;
--faint:#7d766c;--hair:#2d2b33;--accent:#ec4b4b;--accent-soft:#3a1f22;--code:#23222a;--side:#17161b;color-scheme:dark}}
*{box-sizing:border-box}
body.kd{margin:0;background:var(--canvas);color:var(--ink);
font:16px/1.65 ui-sans-serif,-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
.kd-side{position:fixed;inset:0 auto 0 0;width:264px;overflow-y:auto;background:var(--side);
border-right:1px solid var(--hair);padding:22px 16px 40px;z-index:50;
font:14px/1.45 ui-sans-serif,-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
.kd-brand{display:flex;align-items:center;gap:10px;font-weight:700;font-size:16px;color:var(--ink);
text-decoration:none;padding:4px 8px 18px}
.kd-brand b{display:grid;place-items:center;width:30px;height:30px;border-radius:9px;background:#1d1a17;color:#fff;
font:700 16px Georgia,serif}
.kd-sec{margin:14px 8px 6px;font-size:11px;letter-spacing:.08em;text-transform:uppercase;color:var(--faint);font-weight:600}
.kd-side a.kd-link{display:block;padding:7px 10px;border-radius:8px;color:var(--muted);text-decoration:none}
.kd-side a.kd-link:hover{background:var(--hair);color:var(--ink)}
.kd-side a.kd-link.on{background:var(--accent-soft);color:var(--accent);font-weight:600}
.kd-outline{margin:2px 0 6px 10px;border-left:1px solid var(--hair)}
.kd-outline a{display:block;padding:3px 10px;font-size:13px;color:var(--faint);text-decoration:none}
.kd-outline a:hover{color:var(--ink)}
.kd-foot{margin:22px 8px 0;font-size:12px;color:var(--faint)}
.kd-shift{margin-left:264px}
.kd-menu{display:none}
@media (max-width:900px){.kd-side{transform:translateX(-100%);transition:transform .2s;box-shadow:0 0 40px rgba(0,0,0,.2)}
.kd-side.open{transform:none}.kd-shift{margin-left:0}
.kd-menu{display:block;position:fixed;top:12px;left:12px;z-index:60;border:1px solid var(--hair);background:var(--surface);
color:var(--ink);border-radius:10px;padding:8px 12px;font:600 14px ui-sans-serif,-apple-system,sans-serif}}
.kd-main{max-width:920px;margin:0 auto;padding:48px 40px 96px}
.kd-main h1{font:700 40px/1.15 Georgia,"Times New Roman",serif;letter-spacing:-.01em;margin:0 0 18px}
.kd-main h2{font:700 26px/1.25 Georgia,serif;margin:44px 0 12px;padding-top:12px;border-top:1px solid var(--hair)}
.kd-main h3{font-size:19px;margin:28px 0 8px}
.kd-main a{color:var(--accent)}
.kd-main code{background:var(--code);padding:1px 5px;border-radius:5px;font-size:.9em}
.kd-main pre{background:var(--code);padding:14px 16px;border-radius:10px;overflow-x:auto}
.kd-main pre code{background:none;padding:0}
.kd-main blockquote{margin:16px 0;padding:10px 16px;border-left:3px solid var(--accent);background:var(--surface);border-radius:0 8px 8px 0}
.kd-main li{margin:4px 0}
.kd-main .table{overflow-x:auto;margin:16px 0;border:1px solid var(--hair);border-radius:12px;background:var(--surface)}
.kd-main table{border-collapse:collapse;width:100%;font-size:14px}
.kd-main th,.kd-main td{text-align:left;vertical-align:top;padding:10px 12px;border-bottom:1px solid var(--hair)}
.kd-main th{font-size:12px;text-transform:uppercase;letter-spacing:.05em;color:var(--muted);background:var(--canvas)}
.kd-main tr:last-child td{border-bottom:none}
.kd-cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(250px,1fr));gap:14px;margin:12px 0 8px}
.kd-card{display:block;padding:16px 18px;border:1px solid var(--hair);border-radius:14px;background:var(--surface);
text-decoration:none;color:var(--ink)}
.kd-card:hover{border-color:var(--accent)}
.kd-card b{display:block;margin-bottom:4px}.kd-card span{color:var(--muted);font-size:14px}
.kd-gallery{display:grid;grid-template-columns:repeat(auto-fill,minmax(180px,1fr));gap:16px}
.kd-gallery figure{margin:0}.kd-gallery img{width:100%;border-radius:14px;border:1px solid var(--hair);display:block}
.kd-gallery figcaption{font-size:12px;color:var(--muted);margin-top:6px}
.kd-audio{display:inline-flex;flex-direction:column;gap:4px;margin:2px 0;font-size:13px;color:var(--muted)}
.kd-audio audio{height:34px;width:250px;max-width:100%}
.kd-main td .kd-audio audio{width:150px;min-width:150px}
"""

JS = """
document.querySelector('.kd-menu')?.addEventListener('click',()=>document.querySelector('.kd-side').classList.toggle('open'));
"""


def sidebar(current: str, heads: list[tuple[int, str, str]]) -> str:
    parts = ['<button class="kd-menu" aria-label="Menu">☰ Docs</button><nav class="kd-side" aria-label="Docs">',
             '<a class="kd-brand" href="index.html"><b>K</b>Ka-Chaow docs</a>',
             f'<a class="kd-link{" on" if current == "index.html" else ""}" href="index.html">Home</a>']
    for section, items in NAV:
        parts.append(f'<div class="kd-sec">{section}</div>')
        for src, title, _ in items:
            name = out_name(src)
            on = name == current
            parts.append(f'<a class="kd-link{" on" if on else ""}" href="{name}">{html.escape(title)}</a>')
            if on and heads:
                parts.append('<div class="kd-outline">' + "".join(
                    f'<a href="#{s}">{html.escape(t)}</a>' for lvl, s, t in heads if lvl == 2) + "</div>")
    parts.append(f'<div class="kd-foot">Built {date.today().isoformat()} from <code>docs/</code><br>'
                 "Rebuild: <code>python3 docs/build_site.py</code></div></nav>")
    return "".join(parts)


def page(current: str, title: str, body: str, heads=()) -> str:
    return (f'<!doctype html><html lang="en"><head><meta charset="utf-8">'
            f'<meta name="viewport" content="width=device-width,initial-scale=1">'
            f'<title>{html.escape(title)} · Ka-Chaow docs</title><style>{CSS}</style></head>'
            f'<body class="kd">{sidebar(current, list(heads))}'
            f'<div class="kd-shift"><main class="kd-main">{body}</main></div><script>{JS}</script></body></html>')


def inject(current: str, src_html: str) -> str:
    """Adds the sidebar to a hand-made page without touching its own styles."""
    nav_css = "<style>" + CSS.replace("body.kd{", "body.kd-x{") + \
        "@media (min-width:901px){body{padding-left:264px!important}}</style>"
    src_html = src_html.replace("</head>", nav_css + "</head>", 1)
    return re.sub(r"(<body[^>]*>)", lambda m: m.group(1) + sidebar(current, []), src_html, count=1) \
        .replace("</body>", f"<script>{JS}</script></body>", 1)


# ---------------------------------------------------------------- build

def build() -> None:
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir()
    for _, items in NAV:
        for src, title, _ in items:
            name = out_name(src)
            if src == "ui-review":
                shots = sorted((DOCS / "ui-review").glob("*.png"))
                figs = "".join(
                    f'<figure><a href="../ui-review/{p.name}" target="_blank"><img loading="lazy" '
                    f'src="../ui-review/{p.name}" alt="{p.stem}"></a><figcaption>{p.stem.replace("_", " ")}'
                    "</figcaption></figure>" for p in shots)
                styled = sorted((DOCS / "ui-review" / "styles").glob("*.png"))
                style_figs = "".join(
                    f'<figure><a href="../ui-review/styles/{p.name}" target="_blank"><img loading="lazy" '
                    f'src="../ui-review/styles/{p.name}" alt="{p.stem}"></a><figcaption>{p.stem.replace("_", " ")}'
                    "</figcaption></figure>" for p in styled)
                body = (f"<h1>{title}</h1><p>{len(shots)} screenshots from the widget-test harness "
                        "(<code>tool/screenshots/ui_review_shots_test.dart</code>) in the default app style, "
                        f'Atelier (light) and Obsidian (dark).</p><div class="kd-gallery">{figs}</div>'
                        f"<h2>Every app style</h2><p>{len(styled)} screenshots: home, library, reader, a sheet, "
                        "Display settings and the component gallery in each implemented style "
                        "(see <a href=\"app-styles.html\">App styles</a>).</p>"
                        f'<div class="kd-gallery">{style_figs}</div>')
                (OUT / name).write_text(page(name, title, body))
            elif src.endswith(".md"):
                t, body, heads = md_to_html((DOCS / src).read_text())
                (OUT / name).write_text(page(name, t or title, body, heads))
            else:
                (OUT / name).write_text(inject(name, (DOCS / src).read_text()))
    cards = []
    for section, items in NAV:
        cards.append(f"<h2>{section}</h2><div class='kd-cards'>")
        cards += [f'<a class="kd-card" href="{out_name(s)}"><b>{html.escape(t)}</b>'
                  f"<span>{html.escape(d)}</span></a>" for s, t, d in items]
        cards.append("</div>")
    home = ("<h1>Ka-Chaow docs</h1><p>Plans, research and reviews for Ka-Chaow Reader. "
            "Everything here is built from the files in <code>docs/</code>.</p>" + "".join(cards))
    (OUT / "index.html").write_text(page("index.html", "Home", home))
    print(f"Built {len(list(OUT.glob('*.html')))} pages into {OUT}")


if __name__ == "__main__":
    build()
