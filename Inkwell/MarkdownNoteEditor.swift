//
//  MarkdownNoteEditor.swift
//  Inkwell
//
//  설정 노트용 마크다운 편집기 + 미리보기. (5단계)
//
//   MarkdownStyler       글자는 그대로 두고 "보이는 서식"만 입히는 규칙. (# 제목, **굵게**, - 목록, 표, [[링크]] ...)
//   NoteTextView         NSTextView 를 조금 확장 — ⌘+클릭으로 [[링크]] 열기, ⌘B/⌘I/⌘K, 목록에서 엔터 시 다음 항목 자동 생성
//   MarkdownNoteEditor   위 둘을 SwiftUI 에서 쓰게 감싼 것 (NSViewRepresentable)
//   MarkdownPreview      서식 기호를 숨기고 읽기 좋게 그려 주는 미리보기. 체크박스를 눌러 켜고 끌 수 있다.
//
//  파일에는 순수 마크다운 텍스트만 저장된다. 서식은 화면에 그릴 때만 입히는 임시 속성이다.
//  한글 입력기(IME) 규칙: 조합 중(hasMarkedText)에는 서식을 다시 입히지 않는다. 조합이 끝나면 다음 변경 때 입힌다.
//

import SwiftUI
import AppKit

extension NSAttributedString.Key {
    /// [[링크]] 구간에 붙이는 표식. 값은 가리키는 이름(String). ⌘+클릭 때 읽는다.
    static let wikiTarget = NSAttributedString.Key("inkwell.wikiTarget")
}

// MARK: - 서식 입히기

enum MarkdownStyler {

    /// 기본 글자 속성. (서체·크기·색은 모양 설정의 NoteTheme 을 따른다.)
    static func baseAttributes(_ theme: NoteTheme) -> [NSAttributedString.Key: Any] {
        [.font: theme.font, .foregroundColor: theme.baseColor]
    }

    /// 테마 글꼴에서 크기·굵기만 바꾼 글꼴. (서체 계열은 유지)
    private static func variant(of theme: NoteTheme, size: CGFloat, bold: Bool = false, mono: Bool = false) -> NSFont {
        if mono { return NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular) }
        var font = NSFontManager.shared.convert(theme.font, toSize: size)
        if bold { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
        return font
    }

    private static func rx(_ pattern: String, lines: Bool = true) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: lines ? [.anchorsMatchLines] : [])
    }

    private static let headingRx   = rx("^(#{1,6})[ \\t]+(.+)$")
    private static let quoteRx     = rx("^[ \\t]*>.*$")
    private static let bulletRx    = rx("^[ \\t]*([-*+])[ \\t]")
    private static let checkedRx   = rx("^[ \\t]*[-*+][ \\t]\\[[xX]\\](.*)$")
    private static let tableRx     = rx("^[ \\t]*\\|.*$")
    private static let ruleRx      = rx("^(-{3,}|\\*{3,}|_{3,})[ \\t]*$")
    private static let boldRx      = rx("\\*\\*([^*\\n]+)\\*\\*", lines: false)
    private static let italicRx    = rx("(?<![*\\w])\\*([^*\\n]+)\\*(?![*\\w])", lines: false)
    private static let codeRx      = rx("`([^`\\n]+)`", lines: false)

    /// 저장소 전체에 서식을 (다시) 입힌다. 글자는 건드리지 않고 속성만 바꾼다.
    /// - Parameter resolve: [[이름]] 이 이미 있는 노트·인물인지 알려 주는 함수. (없으면 주황색으로 칠한다.)
    static func apply(to storage: NSTextStorage, theme: NoteTheme = .standard, resolve: (String) -> LinkTarget) {
        let length = storage.length
        let full = NSRange(location: 0, length: length)

        storage.beginEditing()
        defer { storage.endEditing() }

        storage.setAttributes(baseAttributes(theme), range: full)
        guard length > 0 else { return }

        let text = storage.string
        let baseSize = theme.fontSize
        let base = theme.font
        let dim = theme.dimColor

        func each(_ regex: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            regex.enumerateMatches(in: text, range: full) { match, _, _ in
                if let match { body(match) }
            }
        }

        // 제목: 줄 전체를 굵고 크게, '#' 기호는 흐리게
        each(headingRx) { m in
            let level = m.range(at: 1).length
            // 제목 크기는 기본 글자 크기의 배수 (1.7, 1.4, 1.2, 1.08, 1, 1배)
            let scales: [CGFloat] = [1.7, 1.4, 1.2, 1.08, 1, 1]
            storage.addAttribute(.font,
                                 value: variant(of: theme, size: baseSize * scales[min(level, 6) - 1], bold: true),
                                 range: m.range)
            storage.addAttribute(.foregroundColor, value: dim, range: m.range(at: 1))
        }

        // 인용
        each(quoteRx) { m in
            storage.addAttribute(.foregroundColor, value: theme.secondaryColor, range: m.range)
        }

        // 목록 기호
        each(bulletRx) { m in
            storage.addAttribute(.foregroundColor, value: NSColor.controlAccentColor, range: m.range(at: 1))
        }

        // 완료한 체크박스 항목: 취소선 + 흐리게
        each(checkedRx) { m in
            let rest = m.range(at: 1)
            storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                   .foregroundColor: theme.secondaryColor], range: rest)
        }

        // 표: 칸이 맞아 보이도록 고정폭
        each(tableRx) { m in
            storage.addAttribute(.font, value: variant(of: theme, size: baseSize - 1, mono: true), range: m.range)
        }

        // 가로줄
        each(ruleRx) { m in
            storage.addAttribute(.foregroundColor, value: dim, range: m.range)
        }

        // **굵게**
        each(boldRx) { m in
            let font = (storage.attribute(.font, at: m.range.location, effectiveRange: nil) as? NSFont) ?? base
            storage.addAttribute(.font,
                                 value: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask),
                                 range: m.range)
            storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: m.range.location, length: 2))
            storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: NSMaxRange(m.range) - 2, length: 2))
        }

        // *기울임*  (한글 글꼴에는 기울임 글꼴이 없는 경우가 많아 기울기 속성을 함께 준다.)
        each(italicRx) { m in
            storage.addAttribute(.obliqueness, value: 0.18, range: m.range)
            storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: m.range.location, length: 1))
            storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: NSMaxRange(m.range) - 1, length: 1))
        }

        // `코드`
        each(codeRx) { m in
            storage.addAttributes([
                .font: variant(of: theme, size: baseSize - 1, mono: true),
                .backgroundColor: NSColor.quaternaryLabelColor
            ], range: m.range)
        }

        // [[링크]] — 마지막에 입혀서 다른 서식보다 우선한다.
        for link in WikiLinks.links(in: text) {
            let exists: Bool
            if case .missing = resolve(link.target) { exists = false } else { exists = true }
            storage.addAttributes([
                .foregroundColor: exists ? NSColor.linkColor : NSColor.systemOrange,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .wikiTarget: link.target,
                .toolTip: exists ? "⌘+클릭: 열기" : "아직 없는 이름입니다. ⌘+클릭하면 이 이름으로 새 노트를 만듭니다."
            ], range: link.range)
        }
    }
}

// MARK: - 텍스트 뷰

/// 노트 본문용 NSTextView.
final class NoteTextView: NSTextView {

    /// ⌘+클릭으로 [[링크]] 를 열 때 호출. 인자는 링크가 가리키는 이름.
    var onOpenLink: ((String) -> Void)?

    /// `[[` 자동완성 후보를 돌려주는 함수. 인자는 지금까지 친 글자. (노트 제목 + 인물 이름·별칭)
    var completionProvider: ((String) -> [String])?

    /// 스니펫 팝업에서 방향키로 후보를 훑는 중인가. (훑는 동안 글자가 임시로 바뀌어 `/` 인식이 흔들리기 때문)
    private var isSlashCompleting = false

    // 목록 줄: 들여쓰기, 기호, (체크박스), 내용
    private static let listRx = try! NSRegularExpression(
        pattern: "^([ \\t]*)([-*+])[ \\t]+(\\[[ xX]\\][ \\t]+)?(.*)$"
    )

    // MARK: ⌘+클릭 → 링크 열기

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), !hasMarkedText() {
            let point = convert(event.locationInWindow, from: nil)
            let index = characterIndexForInsertion(at: point)
            if let target = wikiTarget(near: index) {
                onOpenLink?(target)
                return
            }
        }
        super.mouseDown(with: event)
    }

    private func wikiTarget(near index: Int) -> String? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        for i in [index, index - 1] where i >= 0 && i < storage.length {
            if let target = storage.attribute(.wikiTarget, at: i, effectiveRange: nil) as? String {
                return target
            }
        }
        return nil
    }

    // MARK: 단축키: ⌘B 굵게, ⌘I 기울임, ⌘K 링크

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self,
              !hasMarkedText(),
              event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers else {
            return super.performKeyEquivalent(with: event)
        }
        switch key {
        case "b": wrapSelection("**", "**"); return true
        case "i": wrapSelection("*", "*"); return true
        case "k": wrapSelection("[[", "]]"); return true
        default:  return super.performKeyEquivalent(with: event)
        }
    }

    /// 선택한 글을 앞뒤 기호로 감싼다. 선택이 없으면 기호만 넣고 커서를 가운데에 둔다.
    private func wrapSelection(_ prefix: String, _ suffix: String) {
        let range = selectedRange()
        let selected = (string as NSString).substring(with: range)
        insertText(prefix + selected + suffix, replacementRange: range)
        setSelectedRange(NSRange(location: range.location + (prefix as NSString).length, length: range.length))
    }

    // MARK: [[ 자동완성
    //
    // NSTextView 에 내장된 "완성(completion)" 팝업을 쓴다. `complete(nil)` 을 부르면 아래 세 메서드가 차례로 불린다.
    //   rangeForUserCompletion  → 어디까지를 "치고 있는 단어"로 볼지 (직전 `[[` 뒤부터 커서까지)
    //   completions(...)        → 후보 목록
    //   insertCompletion(...)   → 고른 후보를 넣고, 엔터/탭으로 확정하면 닫는 `]]` 도 붙인다.

    /// 커서 바로 앞이 `[[글자…` 꼴이면 그 글자(`[[` 제외) 범위를, 아니면 {NSNotFound,0}.
    private func linkQueryRange() -> NSRange {
        let ns = string as NSString
        let caret = selectedRange().location
        guard selectedRange().length == 0, caret >= 2 else { return NSRange(location: NSNotFound, length: 0) }

        // 같은 줄 안에서 커서 앞으로 거슬러 올라가며 `[[` 를 찾는다. ] | 줄바꿈이 나오면 링크 바깥이다.
        var i = caret
        while i >= 2 {
            let ch = ns.character(at: i - 1)
            if ch == 0x5D /* ] */ || ch == 0x0A || ch == 0x7C /* | */ { break }
            if ch == 0x5B, ns.character(at: i - 2) == 0x5B {
                return NSRange(location: i, length: caret - i)
            }
            i -= 1
        }
        return NSRange(location: NSNotFound, length: 0)
    }

    /// 스니펫 호출: 줄 맨 앞(들여쓰기 허용)의 `/` 뒤에서 커서까지(공백 없이) 친 글자의 범위. 아니면 {NSNotFound,0}.
    /// 예) 줄이 `/표` 이고 커서가 끝이면 "표" 의 범위. (`/` 자체는 포함하지 않는다.)
    private func slashQueryRange() -> NSRange {
        let ns = string as NSString
        let caret = selectedRange().location
        guard selectedRange().length == 0, caret >= 1 else { return NSRange(location: NSNotFound, length: 0) }
        let lineStart = ns.lineRange(for: NSRange(location: caret - 1, length: 0)).location

        // 줄 앞의 공백/탭을 건너뛴 첫 글자가 `/` 여야 한다.
        var i = lineStart
        while i < caret, ns.character(at: i) == 0x20 || ns.character(at: i) == 0x09 { i += 1 }
        guard i < caret, ns.character(at: i) == 0x2F /* / */ else { return NSRange(location: NSNotFound, length: 0) }

        // `/` 뒤~커서 사이에 공백·줄바꿈이 있으면 스니펫 입력이 끝난 것이다.
        for j in (i + 1)..<max(i + 1, caret) {
            let ch = ns.character(at: j)
            if ch == 0x20 || ch == 0x09 || ch == 0x0A { return NSRange(location: NSNotFound, length: 0) }
        }
        return NSRange(location: i + 1, length: caret - (i + 1))
    }

    /// 타이핑 직후 호출해서, `[[` 뒤이거나 줄 앞 `/` 뒤라면 완성 팝업을 띄운다.
    func triggerLinkCompletionIfNeeded() {
        guard !hasMarkedText() else { return }
        if completionProvider != nil, linkQueryRange().location != NSNotFound { complete(nil); return }
        if slashQueryRange().location != NSNotFound { complete(nil) }
    }

    override var rangeForUserCompletion: NSRange {
        let r = linkQueryRange()
        if r.location != NSNotFound { return r }
        let slash = slashQueryRange()
        return slash.location == NSNotFound ? super.rangeForUserCompletion : slash
    }

    override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
        let typed = (string as NSString).substring(with: charRange)
        if linkQueryRange().location != NSNotFound, let provider = completionProvider {
            index.pointee = 0
            return provider(typed)
        }
        if slashQueryRange().location != NSNotFound {
            index.pointee = 0
            let labels = NoteSnippets.matching(typed).map { $0.label }
            return labels.isEmpty ? nil : labels
        }
        return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index)
    }

    /// 확정한 스니펫을 그 자리의 `/글자` 대신 넣는다. `¶` 가 있으면 그 자리에 커서를 둔다.
    private func insertSnippet(label: String, slashLocation: Int) {
        guard let snippet = NoteSnippets.find(label: label) else { return }
        let caret = selectedRange().location
        guard slashLocation >= 0, caret >= slashLocation else { return }
        let replaceRange = NSRange(location: slashLocation, length: caret - slashLocation)

        var body = snippet.body
        var cursorOffset: Int? = nil
        if let mark = body.range(of: NoteSnippets.cursorMark) {
            cursorOffset = (body[body.startIndex..<mark.lowerBound] as Substring).utf16.count
            body.removeSubrange(mark)
        }
        insertText(body, replacementRange: replaceRange)
        if let cursorOffset {
            setSelectedRange(NSRange(location: slashLocation + cursorOffset, length: 0))
        }
    }

    override func insertCompletion(_ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool) {
        // 스니펫(`/`) 완성: 확정(Return/Tab)일 때만 블록으로 바꾸고, 방향키로 훑는 동안·취소할 때는 건드리지 않는다.
        if linkQueryRange().location == NSNotFound, slashQueryRange().location != NSNotFound || isSlashCompleting {
            if !flag {
                isSlashCompleting = true
                super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag)
                return
            }
            super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag)
            isSlashCompleting = false
            let confirmed = movement == NSTextMovement.return.rawValue || movement == NSTextMovement.tab.rawValue
            if confirmed {
                // charRange.location 은 `/` 바로 뒤. `/` 를 포함해 바꾼다.
                insertSnippet(label: word, slashLocation: charRange.location - 1)
            }
            return
        }
        guard linkQueryRange().location != NSNotFound || flag else {
            super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag)
            return
        }
        // 팝업에서 방향키로 훑는 동안(isFinal == false)은 후보를 임시로 보여 주고, 확정될 때 `]]` 를 붙인다.
        super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag)
        guard flag else { return }

        let confirmed = movement == NSTextMovement.return.rawValue || movement == NSTextMovement.tab.rawValue
        guard confirmed else { return }

        let ns = string as NSString
        let end = selectedRange().location
        let after = ns.length - end >= 2 ? ns.substring(with: NSRange(location: end, length: 2)) : ""
        if after != "]]" {
            insertText("]]", replacementRange: NSRange(location: end, length: 0))
        } else {
            setSelectedRange(NSRange(location: end + 2, length: 0))      // 이미 `]]` 가 있으면 그 뒤로 커서만 옮긴다.
        }
    }

    // MARK: 목록에서 엔터 → 다음 항목 자동 생성

    override func insertNewline(_ sender: Any?) {
        guard !hasMarkedText() else { super.insertNewline(sender); return }

        let ns = string as NSString
        let caret = selectedRange()
        guard caret.length == 0 else { super.insertNewline(sender); return }

        let lineRange = ns.lineRange(for: NSRange(location: caret.location, length: 0))
        var line = ns.substring(with: lineRange)
        if line.hasSuffix("\n") { line.removeLast() }
        let lineNS = line as NSString
        let lineEnd = lineRange.location + lineNS.length

        // 커서가 줄 끝에 있고, 그 줄이 목록 항목일 때만 개입한다.
        guard caret.location == lineEnd,
              let m = Self.listRx.firstMatch(in: line, range: NSRange(location: 0, length: lineNS.length)) else {
            super.insertNewline(sender)
            return
        }

        let indent = lineNS.substring(with: m.range(at: 1))
        let marker = lineNS.substring(with: m.range(at: 2))
        let hasBox = m.range(at: 3).location != NSNotFound
        let rest = lineNS.substring(with: m.range(at: 4))

        if rest.trimmingCharacters(in: .whitespaces).isEmpty {
            // 빈 항목에서 엔터: 목록을 끝낸다. (기호만 남은 줄을 비운다.)
            insertText("", replacementRange: NSRange(location: lineRange.location, length: lineNS.length))
        } else {
            insertText("\n" + indent + marker + " " + (hasBox ? "[ ] " : ""), replacementRange: caret)
        }
    }
}

// MARK: - SwiftUI 래퍼

struct MarkdownNoteEditor: NSViewRepresentable {

    @Binding var text: String

    /// 링크 해석 결과가 달라질 수 있는 상황(노트 추가·이름 변경, 인물 이름 변경)에서 값이 바뀌는 서명.
    /// 바뀌면 글자는 그대로 두고 서식만 다시 입힌다.
    var linkSignature: Int

    var resolve: (String) -> LinkTarget
    var onOpenLink: (String) -> Void

    /// 모양 설정의 "노트 편집기" 값 (서체·크기·색·배경).
    var theme: NoteTheme = .standard

    /// `[[` 자동완성 후보. 인자는 지금까지 친 글자, 결과는 후보 이름들.
    var completionProvider: ((String) -> [String])? = nil

    /// 목차를 눌렀을 때 이동할 위치. 값이 들어오면 그 위치로 커서·스크롤을 옮기고 바로 nil 로 비운다.
    var jumpTo: Binding<NSRange?> = .constant(nil)

    /// 선택 범위가 바뀔 때마다 호출. (목차에서 "지금 읽는 곳" 강조, "선택한 글을 스니펫으로 저장"에 쓴다.)
    var onSelection: ((NSRange) -> Void)? = nil

    /// 값이 들어오면 커서 자리에 그 글을 넣고 nil 로 비운다. `¶` 가 있으면 그 자리에 커서를 둔다. (스니펫 메뉴용)
    var insertRequest: Binding<String?> = .constant(nil)

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1 구성을 직접 만든다. (프로젝트 전체가 TextKit 1 기준)
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)

        let textView = NoteTextView(frame: .zero, textContainer: container)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.allowsUndo = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 6, height: 8)
        // 마크다운 기호(따옴표·대시)가 멋대로 바뀌지 않게
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.delegate = context.coordinator
        textView.onOpenLink = onOpenLink
        textView.completionProvider = completionProvider
        textView.string = text

        context.coordinator.textView = textView
        context.coordinator.lastSignature = linkSignature
        context.coordinator.lastTheme = theme
        context.coordinator.restyle(textView)
        applyBackground(textView, theme: theme)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.parent = self
        textView.onOpenLink = onOpenLink
        textView.completionProvider = completionProvider

        // 조합 중에는 아무것도 건드리지 않는다.
        guard !textView.hasMarkedText() else { return }

        var needsStyle = false
        if context.coordinator.lastTheme != theme {
            context.coordinator.lastTheme = theme
            applyBackground(textView, theme: theme)
            needsStyle = true
        }
        if textView.string != text {
            textView.string = text          // 바깥에서 본문이 바뀐 경우(체크박스 토글 등)
            needsStyle = true
        }
        if context.coordinator.lastSignature != linkSignature {
            context.coordinator.lastSignature = linkSignature
            needsStyle = true
        }
        if needsStyle { context.coordinator.restyle(textView) }

        // 목차에서 온 이동 요청. (본문이 이미 맞춰진 뒤에 처리한다.)
        if let target = jumpTo.wrappedValue {
            let length = (textView.string as NSString).length
            let loc = min(max(0, target.location), length)
            let range = NSRange(location: loc, length: 0)
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
            textView.window?.makeFirstResponder(textView)
            // 뷰 갱신 도중에 @State 를 바꾸지 않도록 다음 턴에 비운다.
            DispatchQueue.main.async { jumpTo.wrappedValue = nil }
        }

        // 스니펫 메뉴에서 온 삽입 요청. 뷰 갱신 도중에 글을 바꾸지 않도록 다음 턴에 처리한다.
        if let request = insertRequest.wrappedValue {
            DispatchQueue.main.async { [weak textView] in
                guard let textView, !textView.hasMarkedText() else { insertRequest.wrappedValue = nil; return }
                var body = request
                var cursorOffset: Int? = nil
                if let mark = body.range(of: NoteSnippets.cursorMark) {
                    cursorOffset = body[body.startIndex..<mark.lowerBound].utf16.count
                    body.removeSubrange(mark)
                }
                let at = textView.selectedRange()
                textView.window?.makeFirstResponder(textView)
                textView.insertText(body, replacementRange: at)
                if let cursorOffset {
                    textView.setSelectedRange(NSRange(location: at.location + cursorOffset, length: 0))
                }
                insertRequest.wrappedValue = nil
            }
        }
    }

    /// 배경색: 사용자 지정이 있으면 칠하고, 없으면 투명(시스템 기본)으로 둔다. 배경은 NoteEditor 쪽 .background 가 담당하므로 여기선 투명 유지.
    private func applyBackground(_ tv: NSTextView, theme: NoteTheme) {
        tv.drawsBackground = false
        tv.insertionPointColor = theme.baseColor
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownNoteEditor
        weak var textView: NoteTextView?
        var lastSignature: Int?
        var lastTheme: NoteTheme?

        init(_ parent: MarkdownNoteEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
            if !tv.hasMarkedText() { restyle(tv) }

            // `[[` 를 방금 쳤다면 자동완성 팝업. (지우는 중이거나 조합 중이면 띄우지 않는다.)
            if let noteView = tv as? NoteTextView, !tv.hasMarkedText(), !isDeleting {
                DispatchQueue.main.async { [weak noteView] in noteView?.triggerLinkCompletionIfNeeded() }
            }
            isDeleting = false
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView, let callback = parent.onSelection else { return }
            let range = tv.selectedRange()
            // 뷰 갱신 중에 상태를 바꾸지 않도록 다음 턴에 알린다.
            DispatchQueue.main.async { callback(range) }
        }

        /// 직전 변경이 글자 삭제였는지. (삭제할 때마다 팝업이 다시 뜨면 성가시다.)
        private var isDeleting = false

        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            isDeleting = (replacementString ?? "").isEmpty && affectedCharRange.length > 0
            return true
        }

        func restyle(_ tv: NSTextView) {
            guard let storage = tv.textStorage else { return }
            MarkdownStyler.apply(to: storage, theme: parent.theme, resolve: parent.resolve)
            tv.typingAttributes = MarkdownStyler.baseAttributes(parent.theme)
        }
    }
}

// MARK: - 미리보기

/// 서식 기호를 숨기고 보기 좋게 그려 주는 읽기용 화면.
/// 체크박스(`- [ ]`)는 눌러서 바꿀 수 있고, [[링크]] 는 그냥 클릭하면 열린다.
struct MarkdownPreview: View {

    let text: String
    let resolve: (String) -> LinkTarget
    /// 체크박스를 눌렀을 때. 인자는 본문에서의 줄 번호(0부터).
    let onToggleCheckbox: (Int) -> Void
    let onOpenLink: (String) -> Void

    /// 모양 설정의 노트 편집기 서체·크기·색. (미리보기도 같은 모양으로 보인다.)
    var theme: NoteTheme = .standard

    /// 제목 크기 배율 기준. (기본 13pt 일 때 제목 크기가 원래 값이 되도록)
    private var scale: CGFloat { theme.fontSize / 13 }

    private enum Block {
        case heading(Int, String)
        case bullet(Int, String)                 // (들여쓰기 단계, 내용)
        case check(Int, Bool, String)            // (줄 번호, 체크 여부, 내용)
        case quote(String)
        case table([[String]], hasHeader: Bool)
        case rule
        case paragraph(String)
    }

    var body: some View {
        let blocks = parse()
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    view(for: block)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        .font(Font(theme.font as CTFont))
        .foregroundStyle(Color(nsColor: theme.baseColor))
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "inkwell",
                  let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                  let target = items.first(where: { $0.name == "t" })?.value else {
                return .systemAction
            }
            onOpenLink(target)
            return .handled
        })
    }

    // MARK: 블록 그리기

    @ViewBuilder
    private func view(for block: Block) -> some View {
        switch block {
        case .heading(let level, let content):
            let sizes: [CGFloat] = [24, 19, 16, 14, 13, 13]
            inline(content)
                .font(.system(size: sizes[min(level, 6) - 1] * scale, weight: .bold))
                .padding(.top, level <= 2 ? 6 : 2)

        case .bullet(let depth, let content):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•")
                inline(content)
            }
            .padding(.leading, CGFloat(depth) * 14)

        case .check(let line, let checked, let content):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Button { onToggleCheckbox(line) } label: {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                }
                .buttonStyle(.plain)
                inline(content)
                    .strikethrough(checked)
                    .foregroundStyle(checked ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(nsColor: theme.baseColor)))
            }

        case .quote(let content):
            HStack(spacing: 8) {
                Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 3)
                inline(content).foregroundStyle(.secondary)
            }

        case .table(let rows, let hasHeader):
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                ForEach(Array(rows.enumerated()), id: \.offset) { r, cells in
                    GridRow {
                        ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                            inline(cell)
                                .fontWeight(hasHeader && r == 0 ? .bold : .regular)
                        }
                    }
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))

        case .rule:
            Divider()

        case .paragraph(let content):
            inline(content)
        }
    }

    /// 줄 안의 서식(**굵게**, *기울임*, `코드`, [[링크]])을 입힌 글자로 바꾼다.
    private func inline(_ source: String) -> Text {
        // [[이름|표시]] 를 일반 마크다운 링크로 바꿔 두면 아래 변환기가 링크로 만들어 준다.
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let mutable = NSMutableString(string: source)
        for link in WikiLinks.links(in: source).reversed() {
            let encoded = link.target.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
            mutable.replaceCharacters(in: link.range, with: "[\(link.label)](inkwell://link?t=\(encoded))")
        }
        let converted = mutable as String

        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var attributed = (try? AttributedString(markdown: converted, options: options)) ?? AttributedString(converted)

        // 링크 색: 있는 대상은 강조색, 아직 없는 이름은 주황. (런을 훑는 동안은 바꾸지 않고 모아 둔다.)
        var recolor: [(Range<AttributedString.Index>, Bool)] = []
        for run in attributed.runs {
            guard let url = run.link, url.scheme == "inkwell",
                  let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "t" })?.value else { continue }
            var exists = true
            if case .missing = resolve(target) { exists = false }
            recolor.append((run.range, exists))
        }
        for (range, exists) in recolor {
            attributed[range].foregroundColor = exists ? Color.accentColor : Color.orange
        }
        return Text(attributed)
    }

    // MARK: 마크다운 → 블록

    private func parse() -> [Block] {
        let lines = text.components(separatedBy: "\n")
        var blocks: [Block] = []
        var paragraph: [String] = []

        func flush() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: "\n")))
                paragraph = []
            }
        }

        var i = 0
        while i < lines.count {
            let raw = lines[i]
            let line = raw.trimmingCharacters(in: .whitespaces)

            if line.isEmpty { flush(); i += 1; continue }

            // 제목
            let hashes = line.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), line.dropFirst(hashes).first == " " {
                flush()
                blocks.append(.heading(hashes, String(line.dropFirst(hashes + 1)).trimmingCharacters(in: .whitespaces)))
                i += 1; continue
            }

            // 가로줄
            if line.count >= 3, line.allSatisfy({ $0 == "-" }) || line.allSatisfy({ $0 == "*" }) || line.allSatisfy({ $0 == "_" }) {
                flush(); blocks.append(.rule); i += 1; continue
            }

            // 표: '|' 로 시작하는 줄이 이어지는 동안 모은다.
            if line.hasPrefix("|") {
                flush()
                var rows: [[String]] = []
                var header = false
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    let cells = splitRow(lines[i])
                    let isSeparator = !cells.isEmpty && cells.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-:".contains($0) } }
                    if isSeparator {
                        if rows.count == 1 { header = true }
                    } else {
                        rows.append(cells)
                    }
                    i += 1
                }
                blocks.append(.table(rows, hasHeader: header))
                continue
            }

            // 인용
            if line.hasPrefix(">") {
                flush()
                blocks.append(.quote(String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
                i += 1; continue
            }

            // 목록 / 체크박스
            if let first = line.first, "-*+".contains(first), line.dropFirst().first == " " {
                flush()
                let leading = raw.prefix(while: { $0 == " " || $0 == "\t" }).count
                let depth = leading / 2
                var content = String(line.dropFirst(2))
                if content.hasPrefix("[ ] ") || content == "[ ]" {
                    blocks.append(.check(i, false, String(content.dropFirst(min(4, content.count)))))
                } else if content.hasPrefix("[x] ") || content.hasPrefix("[X] ") {
                    blocks.append(.check(i, true, String(content.dropFirst(4))))
                } else {
                    content = content.trimmingCharacters(in: .whitespaces)
                    blocks.append(.bullet(depth, content))
                }
                i += 1; continue
            }

            paragraph.append(line)
            i += 1
        }
        flush()
        return blocks
    }

    /// "| a | b |" → ["a", "b"]
    private func splitRow(_ row: String) -> [String] {
        var trimmed = row.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
