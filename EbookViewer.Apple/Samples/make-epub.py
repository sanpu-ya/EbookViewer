#!/usr/bin/env python3
"""同梱サンプルの EPUB 3 (芥川龍之介「蜘蛛の糸」) を作る。

青空文庫の XHTML (Shift_JIS) を取ってきて、ルビを EPUB 3 の <ruby> に直し、
章ごとに分けて縦書き指定の EPUB 3 に組み直す。出典とライセンスは奥付のページと
Samples/README.md に書いてある。

    python3 make-epub.py [出力先.epub]

既定の出力先は ../App/EbookViewer/Samples/kumo-no-ito.epub (アプリのバンドルに入る)。
"""

from __future__ import annotations

import html
import re
import sys
import urllib.request
import zipfile
from pathlib import Path

# 青空文庫「蜘蛛の糸」(芥川龍之介、図書カード No.92) の XHTML
SOURCE_URL = "https://www.aozora.gr.jp/cards/000879/files/92_14545.html"
CARD_URL = "https://www.aozora.gr.jp/cards/000879/card92.html"

# 青空文庫が画像で埋めている JIS X 0213 の文字 (第3水準 1-87-71 = 犍) は Unicode にあるので置き換える
GAIJI = {"1-87-71": "犍"}

TITLE = "蜘蛛の糸"
AUTHOR = "芥川龍之介"
# EPUB の dc:identifier。固定値にしてビルドごとに中身が変わらないようにする
BOOK_ID = "urn:uuid:7b4e0c92-6f1a-4a8e-9f1d-2c5a6b0d4e11"
MODIFIED = "2026-10-16T00:00:00Z"


def fetch_source() -> str:
    with urllib.request.urlopen(SOURCE_URL) as res:
        return res.read().decode("shift_jis")


def main_text(page: str) -> str:
    m = re.search(r'<div class="main_text">(.*?)</div>\s*<div class="bibliographical_information">',
                  page, re.S)
    if not m:
        raise SystemExit("本文 (main_text) が見つからない")
    return m.group(1)


def replace_gaiji(text: str) -> str:
    """外字画像を Unicode の文字に戻す。知らない外字が出てきたら止める。"""
    def sub(m: re.Match[str]) -> str:
        code = m.group(1)
        if code not in GAIJI:
            raise SystemExit(f"知らない外字: {code}")
        return GAIJI[code]
    return re.sub(r'<img src="[^"]*gaiji/[^"]*/(\d-\d\d-\d\d)\.png"[^>]*/>', sub, text)


def simplify_ruby(text: str) -> str:
    """青空文庫の <ruby><rb>親</rb><rp>（</rp><rt>ルビ</rt><rp>）</rp></ruby> を
    EPUB 3 の <ruby>親<rt>ルビ</rt></ruby> にする (rp は読み上げ用に残す)。"""
    pattern = re.compile(
        r"<ruby><rb>(?P<base>.*?)</rb><rp>（</rp><rt>(?P<reading>.*?)</rt><rp>）</rp></ruby>", re.S)
    out, pos = [], 0
    for m in pattern.finditer(text):
        out.append(text[pos:m.start()])
        out.append(f"<ruby>{m.group('base')}<rp>（</rp><rt>{m.group('reading')}</rt><rp>）</rp></ruby>")
        pos = m.end()
    out.append(text[pos:])
    return "".join(out)


def check_no_leftovers(text: str) -> None:
    for tag in ("<rb>", "<img", "<a ", "<h4", 'class="gaiji"'):
        if tag in text:
            raise SystemExit(f"変換しきれていない要素が残っている: {tag}")


def split_chapters(body: str) -> list[tuple[str, str]]:
    """中見出し (一 / 二 / 三) で章に分ける。戻り値は (見出し, 本文 HTML) の並び。"""
    heading = re.compile(
        r'<div class="jisage_8"[^>]*><h4 class="naka-midashi">'
        r'<a class="midashi_anchor" id="midashi\d+">(?P<title>[^<]*)</a></h4></div>')
    marks = list(heading.finditer(body))
    if not marks:
        raise SystemExit("中見出しが見つからない")
    chapters = []
    for i, m in enumerate(marks):
        end = marks[i + 1].start() if i + 1 < len(marks) else len(body)
        chapters.append((m.group("title"), body[m.end():end]))
    return chapters


def paragraphs(chunk: str) -> list[str]:
    """<br /> 区切りの地の文を <p> に組み直す。日付の行 (chitsuki_1) は右寄せのまま。"""
    date = ""
    m = re.search(r'<div class="chitsuki_1"[^>]*>(?P<text>.*?)</div>', chunk, re.S)
    if m:
        date = m.group("text").strip(" \t\r\n")
        chunk = chunk[:m.start()] + chunk[m.end():]
    chunk = re.sub(r'<div[^>]*>|</div>', "", chunk)
    # 段落頭の全角空白は本文の一部なので残す
    lines = [line.strip(" \t\r\n") for line in re.split(r"<br\s*/?>", chunk)]
    out = [f"<p>{line}</p>" for line in lines if line]
    if date:
        out.append(f'<p class="date">{date}</p>')
    return out


XHTML = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"
      xml:lang="ja" lang="ja">
<head>
  <meta charset="UTF-8"/>
  <title>{title}</title>
  <link rel="stylesheet" type="text/css" href="style.css"/>
</head>
<body{body_class}>
{content}
</body>
</html>
"""

STYLE = """@charset "UTF-8";

html {
  -epub-writing-mode: vertical-rl;
  writing-mode: vertical-rl;
  font-family: serif;
  line-height: 1.8;
}

body {
  margin: 1em;
}

p {
  margin: 0;
  text-indent: 0;
}

p.date {
  margin-block-start: 1em;
  text-align: right;
}

h1 {
  font-size: 1.6em;
  font-weight: normal;
  margin: 0 0 1em 0;
}

h2 {
  font-size: 1.2em;
  font-weight: normal;
  margin: 0 0 1em 0;
}

.author {
  margin-block-start: 2em;
  font-size: 1.1em;
}

.note p {
  text-indent: 1em;
  margin-block-end: 0.8em;
}

.note dl {
  margin: 0;
}

.note dt {
  margin-block-start: 0.8em;
  font-weight: bold;
}

.note dd {
  margin: 0;
  padding-inline-start: 1em;
}

/* 縦書きのとき半角数字を 1 文字分に収める (縦中横) */
.tcy {
  -epub-text-combine: horizontal;
  text-combine-upright: all;
}

em.sesame {
  font-style: normal;
  -epub-text-emphasis-style: filled sesame;
  text-emphasis-style: filled sesame;
}

rt {
  font-size: 0.5em;
}
"""

TITLE_PAGE = """  <h1>蜘蛛の糸</h1>
  <p class="author">芥川龍之介</p>
"""

COLOPHON = """  <h1>この本について</h1>
  <div class="note">
  <p>EbookViewer に同梱しているサンプルです。縦書き、ルビ、<em class="sesame">傍点</em>、
  縦中横 (下の「昭和<span class="tcy">61</span>年」のような数字) の表示を確かめられます。</p>
  <dl>
    <dt>作品</dt>
    <dd>蜘蛛の糸 (芥川龍之介、初出 一九一八年)</dd>
    <dt>本文の出典</dt>
    <dd>青空文庫 図書カード No.92<br/>
    {card_url}<br/>
    底本: 「芥川龍之介全集2」ちくま文庫、筑摩書房 (昭和<span class="tcy">61</span>年発行)<br/>
    入力: 平山誠、野口英司／校正: もりみつじゅんじ</dd>
    <dt>著作権</dt>
    <dd>著者の著作権は消滅しています (芥川龍之介 没年 一九二七年)。
    青空文庫の本文は「自由に利用できる」ものとして公開されています。
    この EPUB は青空文庫の XHTML からルビと章立てを変換して作ったものです。</dd>
  </dl>
  </div>
"""

CONTAINER = """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
"""


def build_opf(items: list[tuple[str, str]]) -> str:
    manifest = [
        '    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
        '    <item id="style" href="style.css" media-type="text/css"/>',
    ]
    spine = []
    for item_id, href in items:
        manifest.append(f'    <item id="{item_id}" href="{href}" media-type="application/xhtml+xml"/>')
        spine.append(f'    <itemref idref="{item_id}"/>')
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id"
         xml:lang="ja" prefix="rendition: http://www.idpf.org/vocab/rendition/#">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="book-id">{BOOK_ID}</dc:identifier>
    <dc:title>{TITLE}</dc:title>
    <dc:creator>{AUTHOR}</dc:creator>
    <dc:language>ja</dc:language>
    <dc:source>{SOURCE_URL}</dc:source>
    <dc:rights>著者の著作権は消滅しています。本文は青空文庫 (https://www.aozora.gr.jp/) より。</dc:rights>
    <meta property="dcterms:modified">{MODIFIED}</meta>
    <meta name="primary-writing-mode" content="vertical-rl"/>
  </metadata>
  <manifest>
{chr(10).join(manifest)}
  </manifest>
  <spine page-progression-direction="rtl">
{chr(10).join(spine)}
  </spine>
</package>
"""


def build_nav(entries: list[tuple[str, str]]) -> str:
    links = "\n".join(f'        <li><a href="{href}">{html.escape(label)}</a></li>'
                      for label, href in entries)
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"
      xml:lang="ja" lang="ja">
<head>
  <meta charset="UTF-8"/>
  <title>目次</title>
</head>
<body>
  <nav epub:type="toc" id="toc">
    <h1>目次</h1>
    <ol>
{links}
    </ol>
  </nav>
</body>
</html>
"""


def page(title: str, content: str, body_class: str = "") -> str:
    attr = f' class="{body_class}"' if body_class else ""
    return XHTML.format(title=html.escape(title), content=content, body_class=attr)


def build(out_path: Path) -> None:
    body = main_text(fetch_source())
    body = replace_gaiji(body)
    body = simplify_ruby(body)

    files: list[tuple[str, str]] = []  # (zip 内のパス, 中身)
    items: list[tuple[str, str]] = []  # (manifest の id, href)
    nav: list[tuple[str, str]] = []    # (目次の見出し, href)

    files.append(("OEBPS/title.xhtml", page(TITLE, TITLE_PAGE, "titlepage")))
    items.append(("title", "title.xhtml"))
    nav.append((TITLE, "title.xhtml"))

    for i, (heading, chunk) in enumerate(split_chapters(body), start=1):
        content = "\n".join([f"  <h2>{html.escape(heading)}</h2>"] + [f"  {p}" for p in paragraphs(chunk)])
        check_no_leftovers(content)
        name = f"ch{i:02d}.xhtml"
        files.append((f"OEBPS/{name}", page(f"{TITLE} {heading}", content)))
        items.append((f"ch{i:02d}", name))
        nav.append((heading, name))

    files.append(("OEBPS/colophon.xhtml", page("この本について", COLOPHON.format(card_url=CARD_URL))))
    items.append(("colophon", "colophon.xhtml"))
    nav.append(("この本について", "colophon.xhtml"))

    files.append(("OEBPS/style.css", STYLE))
    files.append(("OEBPS/nav.xhtml", build_nav(nav)))
    files.append(("OEBPS/content.opf", build_opf(items)))
    files.append(("META-INF/container.xml", CONTAINER))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED) as zf:
        # mimetype は無圧縮で先頭に置く (EPUB の決まり)
        zf.writestr(zipfile.ZipInfo("mimetype"), "application/epub+zip", zipfile.ZIP_STORED)
        for name, text in files:
            zf.writestr(name, text)
    print(f"{out_path} ({out_path.stat().st_size:,} バイト)")


if __name__ == "__main__":
    default = Path(__file__).resolve().parent.parent / "App/EbookViewer/Samples/kumo-no-ito.epub"
    build(Path(sys.argv[1]) if len(sys.argv) > 1 else default)
