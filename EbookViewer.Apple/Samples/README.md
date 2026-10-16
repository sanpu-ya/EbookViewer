# 同梱サンプルの作り方と出典

アプリに同梱している 2 つのサンプルと、その作り直し方です。
生成物は [`../App/EbookViewer/Samples/`](../App/EbookViewer/Samples/) に置いてあり、
XcodeGen がそのままバンドルのリソースに入れます
(アプリ側の読み込みは [`SampleBooks.swift`](../App/EbookViewer/SampleBooks.swift))。

初期画面の「サンプルの本」「サンプルのコミック」から開けるので、
手元に書籍ファイルが無くてもアプリの機能をひととおり試せます
(App Store の審査でサンプルを添える必要も無くなります)。

| ファイル | 大きさ | 何の確認に使うか |
|---|---|---|
| `kumo-no-ito.epub` | 約 9 KB | 縦書き、ルビ、傍点、縦中横、目次、章の移動、読書位置の復元 |
| `sample-comic.cbz` | 約 630 KB | 右開き (右から左へ)、表紙の単独表示、見開き、横長ページ、ページ一覧 |

## kumo-no-ito.epub (芥川龍之介「蜘蛛の糸」)

```sh
python3 EbookViewer.Apple/Samples/make-epub.py
```

青空文庫の XHTML (Shift_JIS) をその場で取得し、ルビを EPUB 3 の `<ruby>` に直し、
中見出し (一 / 二 / 三) で章に分けて、縦書き指定 (`writing-mode: vertical-rl`、
`page-progression-direction="rtl"`) の EPUB 3 に組み直します。
青空文庫が画像で埋めている外字 (JIS X 0213 第3水準 1-87-71) は Unicode の「犍」に戻しています。

- 作品: 蜘蛛の糸 (芥川龍之介、初出 1918 年)
- 本文の出典: 青空文庫 図書カード No.92 <https://www.aozora.gr.jp/cards/000879/card92.html>
  - XHTML: <https://www.aozora.gr.jp/cards/000879/files/92_14545.html>
  - 底本:「芥川龍之介全集2」ちくま文庫、筑摩書房／入力: 平山誠、野口英司／校正: もりみつじゅんじ
- 著作権: 著者 (芥川龍之介、没年 1927 年) の著作権は消滅しています。
  青空文庫の本文は自由に利用できるものとして公開されています。
  同じ出典と権利関係を EPUB 内の「この本について」のページにも書いてあります。

## sample-comic.cbz (自作のコミック)

```sh
swift EbookViewer.Apple/Samples/make-comic.swift
```

CoreGraphics / CoreText で図形と文字だけで描いた自作の 6 ページです。
第三者の著作物は含みません (絵・文とも EbookViewer のためにこのスクリプトで作ったもの)。

- 1 ページ目は表紙 (`ComicInfo.xml` の `Type="FrontCover"`)
- 6 ページ目は横長 (2400 × 1700) で、`DoublePage="true"` を付けてあります
- `Manga="YesAndRightToLeft"` なので、読み方向「自動」でも右開きになります

## 作り直したとき

- どちらのスクリプトも出力先を引数で変えられます (既定は `../App/EbookViewer/Samples/`)
- ファイル名を変えるときは [`SampleBooks.swift`](../App/EbookViewer/SampleBooks.swift) の `fileName` も直します
- 中身が変わるとアプリは写したサンプルを入れ替えます
  (写し先は iOS が `Documents/`、macOS が `Application Support/EbookViewer/Samples/`。
  大きさが変わらないと入れ替わらないので、確かめるときは写したファイルを消します)
