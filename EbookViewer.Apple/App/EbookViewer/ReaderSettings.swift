import Foundation

/// 設定・読書位置の保存先 (Application Support/EbookViewer)。
enum AppDirectories {
    static let data: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("EbookViewer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// 書類の置き場所。
    ///
    /// iOS では Info.plist の UIFileSharingEnabled / LSSupportsOpeningDocumentsInPlace により
    /// この Documents だけが「ファイル」アプリとファイルピッカーに出る。
    static let documents: URL = {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? data
    }()

    /// 同梱サンプルを写す先。
    ///
    /// iOS は「ファイル」アプリから見えて「開く」のピッカーでも選べるように Documents の直下に置く。
    /// macOS は「ファイル」アプリに当たるものが無いので、設定と同じ場所の Samples に置く。
    static var samples: URL {
        #if os(macOS)
        return data.appendingPathComponent("Samples", isDirectory: true)
        #else
        return documents
        #endif
    }

    // MARK: - 覚えておくパス

    /// アプリのディレクトリの中のファイルを指す印。
    ///
    /// これらの絶対パスにはアプリのコンテナ ID が入っていて、アプリを入れ直すと変わってしまう
    /// (シミュレーターは install のたび、実機も削除して入れ直すたび)。
    /// 絶対パスのまま覚えると、同梱サンプルのように中身が残っていても
    /// 履歴と読書位置が切れてしまうので、それぞれのディレクトリからの相対パスとして覚える。
    static let dataPathPrefix = "@data/"
    static let documentsPathPrefix = "@docs/"

    /// 相対で覚えるディレクトリ (前から順に試す)。
    ///
    /// macOS で Documents を入れないのは、サンドボックスの外ではユーザーの ~/Documents を
    /// 指してしまい、スコープ付きブックマークが要るファイルを取り違えるため。
    private static var portableDirectories: [(prefix: String, base: URL)] {
        #if os(macOS)
        return [(dataPathPrefix, data)]
        #else
        return [(documentsPathPrefix, documents), (dataPathPrefix, data)]
        #endif
    }

    /// 設定に覚えるパス。アプリのディレクトリの中なら "@docs/..." "@data/..." にする。
    static func storablePath(for url: URL) -> String {
        let path = url.standardizedFileURL.path
        for (prefix, base) in portableDirectories {
            let dir = base.standardizedFileURL.path
            if path.hasPrefix(dir + "/") { return prefix + String(path.dropFirst(dir.count + 1)) }
        }
        return url.path
    }

    /// 覚えたパスを、いまのディレクトリをもとに URL へ戻す。
    static func url(forStoredPath path: String) -> URL {
        if path.hasPrefix(documentsPathPrefix) {
            return documents.appendingPathComponent(String(path.dropFirst(documentsPathPrefix.count)))
        }
        if path.hasPrefix(dataPathPrefix) {
            return data.appendingPathComponent(String(path.dropFirst(dataPathPrefix.count)))
        }
        return URL(fileURLWithPath: path)
    }

    /// アプリのディレクトリの中のファイル (同梱サンプルなど) を指すパスか。
    static func isAppDirectoryPath(_ path: String) -> Bool {
        path.hasPrefix(dataPathPrefix) || path.hasPrefix(documentsPathPrefix)
    }

    /// 旧版が Application Support の中に写していたサンプルの置き場所。
    private static let legacySamplesPrefix = dataPathPrefix + "Samples/"

    /// 古い設定に残っているパスを、いまの覚え方に直す。
    ///
    /// - 絶対パスのアプリディレクトリ内のファイル → "@data/..." "@docs/..."
    ///   (コンテナ ID が変わったあとの、実在しない昔のパスも拾えるように名前で見る)
    /// - 旧版がサンプルを写していた "@data/Samples/..." → いまの置き場所 (iOS は Documents の直下)
    static func migratedPath(_ path: String) -> String {
        let portable = isAppDirectoryPath(path) ? path : relativized(path)
        guard portable.lowercased().hasPrefix(legacySamplesPrefix.lowercased()) else { return portable }
        let name = String(portable.dropFirst(legacySamplesPrefix.count))
        return storablePath(for: samples.appendingPathComponent(name))
    }

    /// 絶対パスのうち、アプリのディレクトリの中を指すものを相対の覚え方に直す。
    private static func relativized(_ path: String) -> String {
        if let marker = path.range(of: "/Application Support/EbookViewer/", options: .caseInsensitive) {
            return dataPathPrefix + String(path[marker.upperBound...])
        }
        #if !os(macOS)
        // iOS のコンテナは .../Containers/Data/Application/<ID>/Documents/...
        if path.range(of: "/Containers/Data/Application/", options: .caseInsensitive) != nil,
           let marker = path.range(of: "/Documents/", options: .caseInsensitive) {
            return documentsPathPrefix + String(path[marker.upperBound...])
        }
        #endif
        return path
    }

    /// 未処理エラーの記録。
    static func logError(_ message: String) {
        append("[\(Date())] \(message)\n\n", to: "error.log")
    }

    private static let traceFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// 動作解析用のトレース (Application Support/EbookViewer/trace.log)。ナビゲーションやリソース要求の時刻を記録する。
    static func trace(_ message: String) {
        append(traceFormatter.string(from: Date()) + " " + message + "\n", to: "trace.log")
    }

    private static let logLock = NSLock()

    private static func append(_ text: String, to name: String) {
        logLock.lock()
        defer { logLock.unlock() }
        let url = data.appendingPathComponent(name)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(Data(text.utf8))
            try? h.close()
        } else {
            try? Data(text.utf8).write(to: url)
        }
    }
}

/// 最近開いたファイル。サンドボックス外のファイルへ再アクセスできるようブックマークも持つ。
///
/// `path` はアプリのディレクトリの中なら "@docs/..." "@data/..." (相対)、それ以外は絶対パス
/// (`AppDirectories.storablePath(for:)` を通したもの)。
struct RecentFile: Codable, Equatable, Identifiable {
    var path: String
    var bookmark: Data?

    var id: String { path }
    var name: String { URL(fileURLWithPath: path).lastPathComponent }

    /// アプリのディレクトリの中のファイル (同梱サンプルなど)。
    var isInAppDirectory: Bool { AppDirectories.isAppDirectoryPath(path) }

    /// メニューに出してよいか。
    ///
    /// アプリのディレクトリの中は必ず読めるので、実在するかどうかだけで決められる。
    /// その外はサンドボックスの外にあることがあり、スコープ付きアクセスを始めるまで
    /// `fileExists` が通らない (macOS のユーザー選択ファイルなど) ので、
    /// ブックマークがあれば残す。
    var isAvailable: Bool {
        if isInAppDirectory { return FileManager.default.fileExists(atPath: resolveURL().path) }
        return bookmark != nil || FileManager.default.fileExists(atPath: path)
    }

    /// ブックマークから URL を復元する (失敗したらパスから)。
    /// サンドボックスでは、この URL に対して startAccessingSecurityScopedResource() を呼ばないと読めない。
    func resolveURL() -> URL {
        // アプリのディレクトリの中は、いまのディレクトリから組み立て直す。
        // ブックマークは昔のコンテナを指していることがあるので使わない
        if isInAppDirectory { return AppDirectories.url(forStoredPath: path) }
        if let bookmark {
            var stale = false
            #if os(macOS)
            let options: URL.BookmarkResolutionOptions = [.withSecurityScope]
            #else
            let options: URL.BookmarkResolutionOptions = []
            #endif
            do {
                let url = try URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &stale)
                AppDirectories.trace("recent resolved \(url.path) stale=\(stale)")
                return url
            } catch {
                AppDirectories.trace("recent bookmark resolve failed \(path): \(error)")
            }
        } else {
            AppDirectories.trace("recent has no bookmark \(path)")
        }
        return AppDirectories.url(forStoredPath: path)
    }

    /// ブックマークを作る。呼び出し側で url へのスコープ付きアクセスを開始しておくこと。
    static func make(from url: URL) -> RecentFile {
        let storable = AppDirectories.storablePath(for: url)
        // アプリのディレクトリの中は入れ直しでパスが変わるだけで、スコープ付きアクセスも要らない
        if AppDirectories.isAppDirectoryPath(storable) { return RecentFile(path: storable, bookmark: nil) }
        #if os(macOS)
        // entitlements は user-selected.read-only なので、読み取り専用のスコープでないと
        // "Could not open() the item" (NSCocoaErrorDomain 256) で作成に失敗する
        let options: URL.BookmarkCreationOptions = [.withSecurityScope, .securityScopeAllowOnlyReadAccess]
        #else
        let options: URL.BookmarkCreationOptions = []
        #endif
        do {
            let bookmark = try url.bookmarkData(options: options, includingResourceValuesForKeys: nil, relativeTo: nil)
            return RecentFile(path: storable, bookmark: bookmark)
        } catch {
            AppDirectories.trace("bookmark creation failed \(url.path): \(error)")
            return RecentFile(path: storable, bookmark: nil)
        }
    }

    /// 古い設定の履歴を読み直す。アプリのディレクトリの中のファイルを相対の覚え方に直し、
    /// 同じものを指す重複 (昔のコンテナのパスや、旧版のサンプルの置き場所) は新しい方を残す。
    static func migrated(_ files: [RecentFile]) -> [RecentFile] {
        var seen = Set<String>()
        var out: [RecentFile] = []
        for file in files {
            var entry = file
            entry.path = AppDirectories.migratedPath(file.path)
            // アプリのディレクトリの中はパスから組み立てるので、昔のコンテナを指すブックマークは捨てる
            if AppDirectories.isAppDirectoryPath(entry.path) { entry.bookmark = nil }
            guard seen.insert(entry.path.lowercased()).inserted else { continue }
            out.append(entry)
        }
        return out
    }
}

/// 表示設定。Application Support/EbookViewer/settings.json に保存する。
struct ReaderSettings: Codable {
    /// "auto" / "vertical" / "horizontal"
    var writingMode = "auto"
    /// 本文の表示エンジン: "stone" (stone_engine の STLabel で組む) / "web" (WKWebView で HTML を描く)
    var textEngine = "stone"
    var fontSizePx: Double = 20
    /// "mincho" / "gothic"
    var fontKey = "mincho"
    var lineHeight: Double = 1.9
    /// "light" / "sepia" / "dark"
    var theme = "light"
    var paddingPx = 36
    var tocOpen = false
    var recentFiles: [RecentFile] = []

    // コミック
    /// 読み方向: "auto" (ComicInfo の Manga に従う。不明なら右開き) / "rtl" (右開き、右から左へ) / "ltr"
    var comicDirection = "auto"
    /// ページ配置: "auto" (横長の画面なら見開き) / "single" / "double" / "webtoon" (縦スクロール)
    var comicLayout = "auto"
    /// 拡大方法: "page" (全体) / "width" (幅合わせ) / "height" (高さ合わせ)
    var comicFit = "page"
    /// 見開きのとき表紙 (1 ページ目) を単独で表示する
    var comicCoverAlone = true
    var comicInvert = false
    var comicGrayscale = false
    /// 背景: "black" / "white" / "theme"
    var comicBackground = "black"

    private static var fileURL: URL { AppDirectories.data.appendingPathComponent("settings.json") }

    init() {}

    /// 旧バージョンの settings.json に無いキーは既定値のままにする (履歴などを失わないため)。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        writingMode = try c.decodeIfPresent(String.self, forKey: .writingMode) ?? writingMode
        textEngine = try c.decodeIfPresent(String.self, forKey: .textEngine) ?? textEngine
        fontSizePx = try c.decodeIfPresent(Double.self, forKey: .fontSizePx) ?? fontSizePx
        fontKey = try c.decodeIfPresent(String.self, forKey: .fontKey) ?? fontKey
        lineHeight = try c.decodeIfPresent(Double.self, forKey: .lineHeight) ?? lineHeight
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? theme
        paddingPx = try c.decodeIfPresent(Int.self, forKey: .paddingPx) ?? paddingPx
        tocOpen = try c.decodeIfPresent(Bool.self, forKey: .tocOpen) ?? tocOpen
        // 古い設定は絶対パスで覚えている。旧版のサンプルの置き場所もここで読み替える
        recentFiles = RecentFile.migrated(try c.decodeIfPresent([RecentFile].self, forKey: .recentFiles) ?? recentFiles)
        comicDirection = try c.decodeIfPresent(String.self, forKey: .comicDirection) ?? comicDirection
        comicLayout = try c.decodeIfPresent(String.self, forKey: .comicLayout) ?? comicLayout
        comicFit = try c.decodeIfPresent(String.self, forKey: .comicFit) ?? comicFit
        comicCoverAlone = try c.decodeIfPresent(Bool.self, forKey: .comicCoverAlone) ?? comicCoverAlone
        comicInvert = try c.decodeIfPresent(Bool.self, forKey: .comicInvert) ?? comicInvert
        comicGrayscale = try c.decodeIfPresent(Bool.self, forKey: .comicGrayscale) ?? comicGrayscale
        comicBackground = try c.decodeIfPresent(String.self, forKey: .comicBackground) ?? comicBackground
    }

    var fontFamilyCss: String {
        switch fontKey {
        case "gothic":
            return "\"Hiragino Sans\", \"Hiragino Kaku Gothic ProN\", \"YuGothic\", \"BIZ UDGothic\", \"Noto Sans JP\", sans-serif"
        default:
            return "\"Hiragino Mincho ProN\", \"YuMincho\", \"Hiragino Mincho Pro\", \"BIZ UDMincho\", \"Noto Serif JP\", serif"
        }
    }

    /// STLabel (stone_engine) に渡す日本語フォント。CSS のファミリー名ではなく PostScript 名で指定する。
    /// 先に書いたものから順に、その文字のグリフを持つフォントが使われる。
    var stoneJapaneseFontNames: [String] {
        switch fontKey {
        case "gothic": return ["HiraginoSans-W3", "HiraKakuProN-W3", "YuGothic-Medium"]
        default: return ["HiraMinProN-W3", "HiraMinPro-W3", "YuMincho-Medium"]
        }
    }

    /// STLabel に渡すラテン文字フォント。和欧で書体が揃うよう、日本語フォントと同じ系統にする。
    var stoneLatinFontNames: [String] {
        switch fontKey {
        case "gothic": return ["HiraginoSans-W3", "HelveticaNeue"]
        default: return ["HiraMinProN-W3", "TimesNewRomanPSMT", "Times-Roman"]
        }
    }

    var themeColors: (background: String, foreground: String) {
        switch theme {
        case "sepia": return ("#f4ecd8", "#3b2f1e")
        case "dark": return ("#1e1e1e", "#d8d8d8")
        default: return ("#fdfdf8", "#1a1a1a")
        }
    }

    mutating func addRecent(_ url: URL) {
        let path = AppDirectories.storablePath(for: url)
        let old = recentFiles.first { $0.path.caseInsensitiveCompare(path) == .orderedSame }
        recentFiles.removeAll { $0.path.caseInsensitiveCompare(path) == .orderedSame }
        var entry = RecentFile.make(from: url)
        // 新しいブックマークが作れなかったときは、以前のものを捨てない
        if entry.bookmark == nil, let oldBookmark = old?.bookmark { entry.bookmark = oldBookmark }
        recentFiles.insert(entry, at: 0)
        if recentFiles.count > 12 { recentFiles.removeLast(recentFiles.count - 12) }
    }

    static func load() -> ReaderSettings {
        // 壊れた設定は既定値で上書きする
        guard let data = try? Data(contentsOf: fileURL),
              let s = try? JSONDecoder().decode(ReaderSettings.self, from: data) else { return ReaderSettings() }
        return s
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        // 保存失敗は致命的ではない
        try? enc.encode(self).write(to: Self.fileURL, options: .atomic)
    }
}

/// ファイルごとの読書位置。
struct ReadingPosition: Codable {
    var spineIndex: Int
    var fraction: Double
    var updatedAt: Date
    /// コミックの見開きの組み始めページ (1 ページ進む / 戻るで調整したもの)。本や未調整なら nil。
    var comicAnchor: Int?
}

final class ReadingPositionStore {
    private static var fileURL: URL { AppDirectories.data.appendingPathComponent("positions.json") }
    private var positions: [String: ReadingPosition]

    private init(_ positions: [String: ReadingPosition]) {
        self.positions = positions
    }

    static func load() -> ReadingPositionStore {
        if let data = try? Data(contentsOf: fileURL),
           let d = try? JSONDecoder().decode([String: ReadingPosition].self, from: data) {
            return ReadingPositionStore(migrated(d))
        }
        return ReadingPositionStore([:])
    }

    /// 古い記録はアプリのディレクトリの中も絶対パスを鍵にしている (相対の覚え方に直す)。
    /// 昔のコンテナのパスや旧版のサンプルの置き場所と同じものを指すことになったら、新しく読んだ方を残す。
    private static func migrated(_ positions: [String: ReadingPosition]) -> [String: ReadingPosition] {
        var out: [String: ReadingPosition] = [:]
        for (path, position) in positions {
            let key = Self.key(AppDirectories.migratedPath(path))
            if let existing = out[key], existing.updatedAt >= position.updatedAt { continue }
            out[key] = position
        }
        return out
    }

    private static func key(_ path: String) -> String { path.lowercased() }

    /// ファイルごとの鍵。アプリのディレクトリの中は入れ直しでパスが変わるので相対で覚える。
    private static func key(for url: URL) -> String { key(AppDirectories.storablePath(for: url)) }

    func get(_ url: URL) -> ReadingPosition? {
        positions[Self.key(for: url)]
    }

    func set(_ url: URL, spineIndex: Int, fraction: Double, comicAnchor: Int? = nil) {
        positions[Self.key(for: url)] = ReadingPosition(spineIndex: spineIndex, fraction: fraction, updatedAt: Date(), comicAnchor: comicAnchor)
    }

    func save() {
        // 古いものから削って肥大化を防ぐ
        if positions.count > 500 {
            let victims = positions.sorted { $0.value.updatedAt < $1.value.updatedAt }.prefix(positions.count - 500)
            for (k, _) in victims { positions.removeValue(forKey: k) }
        }
        try? JSONEncoder().encode(positions).write(to: Self.fileURL, options: .atomic)
    }
}
