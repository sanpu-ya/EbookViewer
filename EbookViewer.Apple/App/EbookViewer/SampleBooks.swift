import Foundation

/// アプリに同梱しているサンプル。初期画面から 1 タップで本文を見られるようにするためのもの。
///
/// - `kumo-no-ito.epub`: 芥川龍之介「蜘蛛の糸」(著作権は消滅、本文は青空文庫より)。縦書きとルビの確認用
/// - `sample-comic.cbz`: 図形で描いた自作のコミック。右開きと見開きの確認用
///
/// どちらも作り方と出典は `EbookViewer.Apple/Samples/README.md` にある。
enum SampleBook: String, CaseIterable, Identifiable, Sendable {
    case book
    case comic

    var id: String { rawValue }

    /// バンドル内のファイル名。
    var fileName: String {
        switch self {
        case .book: return "kumo-no-ito.epub"
        case .comic: return "sample-comic.cbz"
        }
    }

    var label: String {
        switch self {
        case .book: return String(localized: "Sample Book")
        case .comic: return String(localized: "Sample Comic")
        }
    }

    var systemImage: String {
        switch self {
        case .book: return "text.book.closed"
        case .comic: return "books.vertical"
        }
    }

    /// サンプルを開くための URL。
    ///
    /// バンドルの中は読み取り専用で、しかもアプリを更新するとパスが変わってしまう
    /// (読書位置も「最近開いたファイル」もファイルのパスで覚えている)。
    /// そこで初めて開くときに Application Support/EbookViewer/Samples へ写し、
    /// 以後は普通のファイルと同じ経路で開く。
    func prepare() throws -> URL {
        let fm = FileManager.default
        let name = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        guard let source = Bundle.main.url(forResource: name, withExtension: ext) else {
            throw SampleBookError.notBundled
        }
        let dir = AppDirectories.data.appendingPathComponent("Samples", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let destination = dir.appendingPathComponent(fileName)
        // 中身が同じなら写し直さない (読書位置を残したまま、更新されたサンプルには入れ替わるように大きさで見る)
        if fm.fileExists(atPath: destination.path) {
            if Self.size(of: destination) == Self.size(of: source) { return destination }
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: source, to: destination)
        return destination
    }

    private static func size(of url: URL) -> Int? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }
}

enum SampleBookError: LocalizedError {
    /// バンドルにサンプルが入っていない (project.yml の sources から漏れている)。
    case notBundled

    var errorDescription: String? {
        switch self {
        case .notBundled: return String(localized: "The sample file is missing from the app bundle.")
        }
    }
}
