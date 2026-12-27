#!/usr/bin/env python3
"""Render the two bilingual store documents without scripts or remote assets."""
from __future__ import annotations

import argparse
from html import escape
from pathlib import Path
import re
from urllib.parse import urlsplit

DOCS = Path(__file__).resolve().parents[2] / "docs" / "app-store"
BASE = "https://binjamshid.com/tashkeel"
PAGES = ("privacy", "support")
LINK = re.compile(r"\[([^\[\]]+)\]\(([^)]+)\)")
STYLE = """
:root{color-scheme:light dark;--ink:#17191e;--paper:#fafaf8;--secondary:#606870;--rule:#d9deda;--link:#075d56}
*{box-sizing:border-box}html{scroll-padding-top:1rem}body{margin:0;background:var(--paper);color:var(--ink);font-family:system-ui,-apple-system,sans-serif}
article{max-inline-size:48rem;margin:auto;padding:0 clamp(1.1rem,5vw,3rem) 4rem}
header{display:flex;gap:1rem;align-items:center;justify-content:space-between;flex-wrap:wrap;border-block-end:1px solid var(--rule);padding-block:1.25rem;margin-block-end:3rem}
header strong{font-weight:680;font-size:1.24rem}header a{display:flex;align-items:center;min-block-size:44px;font-size:1rem}
a{color:var(--link);text-underline-offset:.23em;text-decoration-thickness:.08em}a:focus-visible{outline:3px solid var(--link);outline-offset:5px;border-radius:3px}
h1,h2,p{margin-block-start:0}h1{font-weight:720;line-height:1.35;font-size:clamp(1.95rem,5.3vw,2.95rem);margin-block-end:1rem}
h2{font-weight:650;line-height:1.55;font-size:1.37rem;margin-block:2.1rem .45rem}
p{line-height:1.73;font-size:1.08rem;margin-block-end:1rem;overflow-wrap:break-word}
article:lang(ar) p{font-size:1.23rem;line-height:1.94}article:lang(ar) h2{font-size:1.54rem}
p.date{font-size:1rem;color:var(--secondary)}p.next{border-block-start:1px solid var(--rule);margin-block:2.25rem 0;padding-block-start:1rem}
.next a{display:inline-flex;align-items:center;min-block-size:44px;font-weight:600}
article+article{border-block-start:1px solid var(--rule)}bdi{unicode-bidi:isolate}
@media(prefers-color-scheme:dark){:root{--ink:#f4f5f0;--paper:#151819;--secondary:#b5bfc1;--rule:#364043;--link:#87dbcb}}
@media(prefers-reduced-motion:no-preference){html{scroll-behavior:smooth}}
@media print{article{break-before:page}header a{display:none}}
""".strip()


def inline(text: str, language: str) -> str:
    def fragment(part: str) -> str:
        if language != "en":
            return escape(part)
        return re.sub(r"[\u0600-\u06ff]+(?: [\u0600-\u06ff]+)*",
                      r'<bdi dir="rtl" lang="ar">\g<0></bdi>', escape(part))

    result, start = [], 0
    for match in LINK.finditer(text):
        label, url = match.groups()
        parsed = urlsplit(url)
        if (parsed.scheme, parsed.netloc) != ("https", "binjamshid.com") or parsed.query:
            raise ValueError("Only public portfolio links are allowed")
        result.extend([fragment(text[start:match.start()]), f'<a href="{escape(url)}">{fragment(label)}</a>'])
        start = match.end()
    result.append(fragment(text[start:]))
    return "".join(result)


def render(page: str) -> str:
    blocks = (DOCS / f"{page}.md").read_text().strip().split("\n\n")
    headings = [i for i, value in enumerate(blocks) if value.startswith("# ")]
    if len(headings) != 2 or headings[0] != 0:
        raise ValueError("Each document needs an Arabic and an English title")
    split = headings[1]
    articles = []
    for lang, direction, content in [("ar", "rtl", blocks[:split]), ("en", "ltr", blocks[split:])]:
        if lang == "ar":
            logo, target, switch = "تشكيل", "en", "English"
        else:
            logo, target, switch = "Tashkeel Keyboard", "ar", "العربية"
        sections = [f'<article lang="{lang}" dir="{direction}" id="{lang}">',
                    f'<header><strong>{logo}</strong><a href="#{target}" lang="{target}">{switch}</a></header>']
        for i, text in enumerate(content):
            if text.startswith("# "):
                sections.append(f"<h1>{escape(text[2:])}</h1>")
            elif text.startswith("## "):
                sections.append(f"<h2>{escape(text[3:])}</h2>")
            else:
                style = ' class="next"' if i == len(content) - 1 else ""
                if i == 1 and page == "privacy":
                    style = ' class="date"'
                sections.append(f"<p{style}>{inline(text, lang)}</p>")
        if len([v for v in sections if v.startswith("<h2>")]) != 5:
            raise ValueError(f"Missing a section in {page}/{lang}")
        articles.append("\n".join(sections + ["</article>"]))
    return f"""<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>{escape(blocks[0][2:])} · {escape(blocks[split][2:])}</title>
<link rel="canonical" href="{BASE}/{page}.html">
<style>{STYLE}</style>
</head>
<body>
<main>
{articles[0]}
{articles[1]}
</main>
</body>
</html>
"""


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.directory.is_symlink():
        raise SystemExit("Refusing a symlinked directory")
    if not args.check:
        args.directory.mkdir(parents=True, exist_ok=True)
    for page in PAGES:
        data = render(page).encode()
        path = args.directory / f"{page}.html"
        if path.is_symlink():
            raise SystemExit("Refusing a symlinked file")
        if args.check:
            if path.read_bytes() != data:
                raise SystemExit(f"Page drift in {path.name}")
        else:
            with path.open("xb") as output:
                output.write(data)
        print(path.name, len(data), "bytes")


if __name__ == "__main__":
    main()
