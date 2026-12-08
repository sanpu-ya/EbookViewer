import SwiftUI
import EbookCore
import StoneEngine
#if os(macOS)
import AppKit
private typealias ReaderColor = NSColor
#else
import UIKit
private typealias ReaderColor = UIColor
#endif

/// 表示領域か総ページ数が変わったことを知らせる STLabel。
/// STLabel は bounds に収まらない行も組んだままにするので、ページ数はレイアウト後に確定する。
final class PagedTextLabel: STLabel {
    /// 表示領域か総ページ数が変わったときに呼ばれる。
    var onLayout: (() -> Void)?

    private var reported: (size: CGSize, pageCount: Int)?

    override func layoutSubviews() {
        super.layoutSubviews()
        let state = (size: bounds.size, pageCount: pageCount)
        guard reported == nil || reported! != state else { return }
        reported = state
        onLayout?()
    }
}

/// 見開きの指定。本文の表示領域の大きさから決めて STLabel 側へ渡す。
struct TextSpreadSetting: Equatable {
    /// 2 ページを左右に並べるか。
    var isOn = false
    /// 綴じ目に空ける余白の幅。
    var gutter: CGFloat = 0
    /// 綴じ目の中心 (本文の表示領域の座標系)。nil なら表示領域の中央。
    var center: CGFloat?
}

/// 本文のページを置く入れ物。見開きのときは続く 2 ページを左右に並べ、間に綴じ目の余白を空ける。
/// 綴じ目は画面の中心 (iPhone Duo のヒンジ) に合わせられるが、
/// 左右のページは必ず同じ大きさにする (大きさが違うと 1 ページの行数が変わってページがつながらない)。
final class SpreadTextView: STPlatformView {
    /// 先に読むページ。総ページ数もこちらで数える。縦書き (右綴じ) では右に来る。
    let first = PagedTextLabel(frame: .zero)
    /// 次のページ。
    let second = PagedTextLabel(frame: .zero)

    /// 見開きにするか。
    var isSpread = false { didSet { relayout(isSpread, oldValue) } }
    /// 綴じ目に空ける余白の幅。
    var gutter: CGFloat = 0 { didSet { relayout(gutter, oldValue) } }
    /// 綴じ目の中心 (この view の座標系)。nil なら表示領域の中央。
    var gutterCenter: CGFloat? { didSet { relayout(gutterCenter, oldValue) } }
    /// 縦書き (右綴じ) か。
    var rightToLeft = false { didSet { relayout(rightToLeft, oldValue) } }
    /// 2 ページ目を出すか。章の最後のページでは出さない (紙の本と同じで片側が空く)。
    var showsSecond = false { didSet { relayout(showsSecond, oldValue) } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(first)
        addSubview(second)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func relayout<T: Equatable>(_ new: T, _ old: T) {
        guard new != old else { return }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width > 1, size.height > 1 else { return }
        let half = gutter / 2
        let center = gutterCenter ?? bounds.midX
        // 綴じ目で分けた左右のうち狭い方に合わせる (ヒンジが中心から外れていると広い側に余りが出る)
        let pageWidth = (min(center, size.width - center) - half).rounded(.down)
        guard isSpread, pageWidth > 1 else {
            place(first, bounds)
            place(second, .zero)
            second.isHidden = true
            return
        }
        let left = CGRect(x: center - half - pageWidth, y: 0, width: pageWidth, height: size.height)
        let right = CGRect(x: center + half, y: 0, width: pageWidth, height: size.height)
        place(first, rightToLeft ? right : left)
        place(second, rightToLeft ? left : right)
        second.isHidden = !showsSecond
    }

    private func place(_ label: PagedTextLabel, _ frame: CGRect) {
        guard label.frame != frame else { return }
        label.frame = frame
        label.setNeedsLayout()
        label.setNeedsDisplay()
    }
}

/// STLabel と ReaderModel をつなぐ。ページ送りと読書位置のやり取りを受け持つ。
@MainActor
final class TextViewCoordinator: TextBridge {
    private let model: ReaderModel
    let container = SpreadTextView(frame: .zero)

    /// 先に読むページの STLabel。総ページ数はこちらで数える。
    private var label: PagedTextLabel { container.first }
    private var labels: [PagedTextLabel] { [container.first, container.second] }

    /// 本文中のアンカー (id / name) → 文字位置。
    private var anchors: [String: Int] = [:]
    /// 表示領域が決まるまで待っている初期位置。
    private var pendingInitial: InitialPosition?
    private var currentPage = 0
    private var currentPages = 1
    /// 表示中の本文。見開きに切り替わったときに 2 ページ目へ流し込む。
    private var currentText: BookText?
    /// 2 ページ目に本文を入れてあるか。表示領域が無いまま組ませると無駄に重いので、見開きのときだけ入れる。
    private var secondHasText = false
    /// SwiftUI 側へフォーカスを戻すためのフック。
    var requestFocus: (() -> Void)?

    init(model: ReaderModel) {
        self.model = model
        for label in labels {
            label.isPaged = true
            label.textAlign = .leading
            label.directionAlign = .start
            label.punctuationMode = .stone
            label.isKinsokuAvailable = true
            label.isDividedByWords = true
            label.isAllowedTateChuYoko = true
        }
        label.onLayout = { [weak self] in self?.layoutChanged() }
        model.text = self
        model.textDidAttach()
    }

    // MARK: - 表示設定

    func applyAppearance(settings: ReaderSettings, vertical: Bool) {
        for label in labels {
            label.direction = vertical ? .tbRl : .lrTb
            label.fontSize = settings.fontSizePx
            label.lineHeightScale = settings.lineHeight
            label.textColor = ReaderColor(hex: settings.themeColors.foreground)
            label.backgroundColor = ReaderColor(hex: settings.themeColors.background)
            label.setFontNames(settings.stoneJapaneseFontNames, script: .japanese)
            label.setFontNames(settings.stoneLatinFontNames, script: .latin)
        }
    }

    /// 見開きにするかと綴じ目の位置を決める。ビューの更新中に呼ばれるのでモデルは触らない。
    /// 表示ページとページ数は、表示領域が変わったあとの layoutChanged で組み直す。
    func applySpread(_ setting: TextSpreadSetting, vertical: Bool) {
        if setting.isOn {
            if !secondHasText, let currentText {
                apply(currentText, to: container.second)
                secondHasText = true
            }
        } else if secondHasText {
            clearContent(of: container.second)
            secondHasText = false
            container.showsSecond = false
        }
        container.gutter = setting.gutter
        container.gutterCenter = setting.center
        container.rightToLeft = vertical
        container.isSpread = setting.isOn
    }

    // MARK: - TextBridge

    func show(_ book: BookText, initial: InitialPosition) {
        currentText = book
        anchors = book.content.anchors
        apply(book, to: container.first)
        if container.isSpread {
            apply(book, to: container.second)
        } else {
            clearContent(of: container.second)
        }
        secondHasText = container.isSpread
        pendingInitial = initial
        applyPendingInitial(needsLayout: true)
    }

    /// 本文とその飾り (ルビ・圏点など) を STLabel に流し込む。
    private func apply(_ book: BookText, to label: PagedTextLabel) {
        let content = book.content
        label.text = content.text
        label.imageAnnotations = content.images.compactMap { annotation in
            guard let image = book.images[annotation.offset] else { return nil }
            return STImageAnnotation(offset: annotation.offset, image: image, isBlock: annotation.isBlock)
        }
        label.rubyAnnotations = content.ruby.map {
            STRubyAnnotation(range: $0.range, text: $0.text, position: $0.position == .under ? .under : .over)
        }
        label.emphasisAnnotations = content.emphasis.map {
            STEmphasisAnnotation(range: $0.range, mark: $0.mark, position: $0.position == .under ? .under : .over)
        }
        label.styleAnnotations = content.styles.map {
            var style: STTextStyle = []
            if $0.style.contains(.bold) { style.insert(.bold) }
            if $0.style.contains(.italic) { style.insert(.italic) }
            return STStyleAnnotation(range: $0.range, style: style, removes: $0.removes)
        }
        label.tateChuYokoRanges = content.tateChuYoko
        label.orientationAnnotations = content.orientations.map {
            STOrientationAnnotation(
                range: $0.range, orientation: $0.orientation == .upright ? .upright : .sideways)
        }
        label.horizontalRanges = content.horizontal
        label.pageBreakOffsets = content.pageBreaks
        label.sizeAnnotations = content.sizes.map {
            STSizeAnnotation(range: $0.range, scale: $0.scale)
        }
        label.shiftAnnotations = content.shifts.map {
            STShiftAnnotation(range: $0.range, side: $0.position == .under ? .under : .over)
        }
        label.warichuRanges = content.warichu
        label.boxAnnotations = content.boxes.map {
            STBoxAnnotation(range: $0.range, style: Self.lineStyle($0.style))
        }
        label.indentAnnotations = content.indents.map {
            STIndentAnnotation(
                range: $0.range, head: $0.head, hanging: $0.hanging.map { CGFloat($0) },
                tail: $0.tail.map { CGFloat($0) }, length: $0.length.map { CGFloat($0) },
                centered: $0.centered)
        }
        label.lineAnnotations = content.lines.map {
            STLineAnnotation(range: $0.range, style: Self.lineStyle($0.style), position: Self.linePosition($0.position))
        }
    }

    private func clearContent(of label: PagedTextLabel) {
        label.text = nil
        label.rubyAnnotations = []
        label.imageAnnotations = []
        label.emphasisAnnotations = []
        label.styleAnnotations = []
        label.lineAnnotations = []
        label.tateChuYokoRanges = []
        label.orientationAnnotations = []
        label.horizontalRanges = []
        label.pageBreakOffsets = []
        label.sizeAnnotations = []
        label.shiftAnnotations = []
        label.indentAnnotations = []
        label.warichuRanges = []
        label.boxAnnotations = []
        label.pageIndex = 0
    }

    func clear() {
        anchors = [:]
        pendingInitial = nil
        currentPage = 0
        currentPages = 1
        currentText = nil
        secondHasText = false
        container.showsSecond = false
        for label in labels { clearContent(of: label) }
    }

    func next() {
        // 見開きでは 2 ページまとめて送る
        let step = container.showsSecond ? 2 : 1
        guard currentPage + step < label.pageCount else {
            model.contentWantsNextChapter()
            return
        }
        goTo(page: currentPage + step)
    }

    func prev() {
        guard currentPage > 0 else {
            model.contentWantsPrevChapter()
            return
        }
        let step = isSpread ? 2 : 1
        goTo(page: max(0, currentPage - step))
    }

    func goTo(page: Int) {
        show(page: page, isReady: false)
    }

    func goTo(anchor: String) {
        guard let offset = anchors[anchor] else { return }
        show(page: label.page(ofCharacterAt: offset), isReady: false)
    }

    func focus() {
        requestFocus?()
    }

    private static func lineStyle(_ style: EbookCore.LineStyle) -> STLineStyle {
        switch style {
        case .solid: return .solid
        case .double: return .double
        case .dotted: return .dotted
        case .dashed: return .dashed
        case .wave: return .wave
        }
    }

    private static func linePosition(_ position: EbookCore.LinePosition) -> STLinePosition {
        switch position {
        case .underline: return .underline
        case .overline: return .overline
        case .strikethrough: return .strikethrough
        }
    }

    // MARK: - ページ

    /// 見開きとして出せる状態か。
    private var isSpread: Bool { container.isSpread && secondHasText }

    private func show(page: Int, isReady: Bool) {
        let count = max(1, label.pageCount)
        var clamped = min(max(0, page), count - 1)
        // 見開きは偶数ページから組む (紙の本と同じで、組み合わせが途中でずれない)
        if isSpread { clamped -= clamped % 2 }
        label.pageIndex = clamped
        let showsSecond = isSpread && clamped + 1 < count
        if showsSecond { container.second.pageIndex = clamped + 1 }
        container.showsSecond = showsSecond
        currentPage = clamped
        currentPages = count
        let span = showsSecond ? 2 : 1
        if isReady {
            model.contentReady(page: clamped, pages: count, span: span)
        } else {
            model.contentPageChanged(page: clamped, pages: count, span: span)
        }
    }

    /// 初期位置を適用する。表示領域がまだ決まっていなければ、決まったとき (layoutChanged) に出し直す。
    private func applyPendingInitial(needsLayout: Bool) {
        guard let initial = pendingInitial else { return }
        guard label.bounds.width > 1, label.bounds.height > 1 else { return }
        // 総ページ数はレイアウトしないと分からないので、ここで組版を済ませる
        // (setNeedsLayout + layoutIfNeeded と違い、呼んだ時点で確実に終わる)
        if needsLayout { label.layoutSubviews() }
        pendingInitial = nil
        let count = max(1, label.pageCount)
        let target: Int
        switch initial {
        case .page(let p): target = p
        case .end: target = count - 1
        case .fraction(let f): target = Int((f * Double(count - 1)).rounded())
        case .anchor(let id): target = anchors[id].map { label.page(ofCharacterAt: $0) } ?? 0
        }
        show(page: target, isReady: true)
    }

    /// 文字サイズや表示領域が変わってページ数が変わったとき。
    private func layoutChanged() {
        if pendingInitial != nil {
            applyPendingInitial(needsLayout: false)
            return
        }
        guard label.text?.isEmpty == false else { return }
        // だいたい同じ位置になるページを出し直す
        let fraction = currentPages > 1 ? Double(currentPage) / Double(currentPages - 1) : 0
        let count = max(1, label.pageCount)
        show(page: Int((fraction * Double(count - 1)).rounded()), isReady: false)
    }
}

// MARK: - SwiftUI への橋渡し

#if os(macOS)
private struct StoneTextLabel: NSViewRepresentable {
    let model: ReaderModel
    let spread: TextSpreadSetting
    let requestFocus: () -> Void

    func makeCoordinator() -> TextViewCoordinator { TextViewCoordinator(model: model) }

    func makeNSView(context: Context) -> SpreadTextView { context.coordinator.container }

    func updateNSView(_ nsView: SpreadTextView, context: Context) {
        context.coordinator.requestFocus = requestFocus
        let vertical = model.isVerticalEffective
        context.coordinator.applyAppearance(settings: model.settings, vertical: vertical)
        context.coordinator.applySpread(spread, vertical: vertical)
    }
}
#else
private struct StoneTextLabel: UIViewRepresentable {
    let model: ReaderModel
    let spread: TextSpreadSetting
    let requestFocus: () -> Void

    func makeCoordinator() -> TextViewCoordinator { TextViewCoordinator(model: model) }

    func makeUIView(context: Context) -> SpreadTextView { context.coordinator.container }

    func updateUIView(_ uiView: SpreadTextView, context: Context) {
        context.coordinator.requestFocus = requestFocus
        let vertical = model.isVerticalEffective
        context.coordinator.applyAppearance(settings: model.settings, vertical: vertical)
        context.coordinator.applySpread(spread, vertical: vertical)
    }
}
#endif

/// stone_engine (STLabel) による本文表示。ページ送りはキーボード、画面端のタップ / クリック、
/// スワイプ、(Mac では) スクロールホイールで行う。操作の向きは WebView 表示と揃えている。
struct BookTextView: View {
    @Bindable var model: ReaderModel
    @FocusState private var focused: Bool

    private var vertical: Bool { model.isVerticalEffective }

    var body: some View {
        GeometryReader { geo in
            StoneTextLabel(
                model: model,
                spread: spreadSetting(viewport: geo.size, frame: geo.frame(in: .global)),
                requestFocus: { focused = true })
                .padding(CGFloat(model.settings.paddingPx))
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .onTapGesture(count: 1, coordinateSpace: .local) { point in handleTap(point, viewport: geo.size) }
                .simultaneousGesture(swipeGesture)
        }
        .background(Color(hex: model.settings.themeColors.background))
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(phases: .down) { press in handleKey(press) }
        .onAppear { focused = true }
        #if os(macOS)
        .background {
            ScrollWheelCatcher(enabled: true) { forward in
                forward ? model.nextPage() : model.prevPage()
            }
        }
        #endif
    }

    // MARK: - 見開き

    /// 表示領域が横長なら、紙の本を開いたときのように続く 2 ページを左右に並べる (判定はコミックの見開きと同じ)。
    /// 綴じ目の余白は上下左右の余白と揃え (左右のページそれぞれに同じ幅の余白が付く)、
    /// 端末の画面の中心が本文のだいたい中央に来るなら、綴じ目をそこに合わせる (iPhone Duo のヒンジ)。
    private func spreadSetting(viewport: CGSize, frame: CGRect) -> TextSpreadSetting {
        let padding = CGFloat(model.settings.paddingPx)
        // 本文の表示領域 (余白の内側) の座標系で考える
        let width = viewport.width - padding * 2
        guard viewport.width > viewport.height * 1.15, width > 480 else { return TextSpreadSetting() }
        var setting = TextSpreadSetting(isOn: true, gutter: padding * 2)
        let x = model.windowFrame.midX - (frame.minX + padding)
        if model.windowFrame.width > 0, x > width * 0.35, x < width * 0.65 {
            setting.center = x
        }
        return setting
    }

    // MARK: - 操作

    /// 左右の端 (1/4) で前後のページ、中央はツールバーの表示切替 (iOS)。
    /// 縦書きでは左が「次」になる (右綴じ)。
    private func handleTap(_ point: CGPoint, viewport: CGSize) {
        focused = true
        if point.x < viewport.width * 0.25 {
            vertical ? model.nextPage() : model.prevPage()
        } else if point.x > viewport.width * 0.75 {
            vertical ? model.prevPage() : model.nextPage()
        } else {
            #if !os(macOS)
            model.tapCenter?()
            #endif
        }
    }

    /// 右へ払う = 縦書きなら次のページ (右綴じ)、横書きなら前のページ。
    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 40).onEnded { v in
            let dx = v.translation.width
            let dy = v.translation.height
            if abs(dx) > abs(dy) * 1.5, abs(dx) > 40 {
                if dx > 0 {
                    vertical ? model.nextPage() : model.prevPage()
                } else {
                    vertical ? model.prevPage() : model.nextPage()
                }
            } else if abs(dy) > abs(dx) * 1.5, abs(dy) > 40 {
                dy < 0 ? model.nextPage() : model.prevPage()
            }
        }
    }

    /// キー操作。⌘ 付きはメニューコマンドに任せる。
    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        if press.modifiers.contains(.command) { return .ignored }
        switch press.key {
        case .leftArrow: vertical ? model.nextPage() : model.prevPage()
        case .rightArrow: vertical ? model.prevPage() : model.nextPage()
        case .downArrow, .pageDown, .return: model.nextPage()
        case .upArrow, .pageUp, .delete: model.prevPage()
        case .space: press.modifiers.contains(.shift) ? model.prevPage() : model.nextPage()
        case .home: model.firstPageOfChapter()
        case .end: model.lastPageOfChapter()
        case .escape:
            guard model.tocOpen else { return .ignored }
            model.setTocOpen(false)
        default:
            switch press.characters {
            case "t", "T": model.setTocOpen(!model.tocOpen)
            case "+", "=": model.fontUp()
            case "-": model.fontDown()
            default: return .ignored
            }
        }
        return .handled
    }
}

private extension ReaderColor {
    /// "#rrggbb" から色を作る。
    convenience init(hex: String) {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt32(s, radix: 16) ?? 0xFFFFFF
        self.init(
            red: CGFloat((v >> 16) & 0xFF) / 255,
            green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255,
            alpha: 1)
    }
}
