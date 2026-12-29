//
//  EditorView.swift
//  Inkwell
//
//  AppKit 의 NSTextView 를 SwiftUI 에서 쓸 수 있게 감싼 에디터.
//  (2단계: 집중 모드 / 타자기 스크롤,  3단계: 등장인물 이름 하이라이트 / 커서 아래 인물 감지)
//
//  왜 SwiftUI 의 TextEditor 를 안 쓰나?
//   줄 간격, 맞춤법 자동수정 끄기, 찾기 바(⌘F), 커서/선택 제어, 부분 서식(집중 모드)처럼
//   글쓰기 도구에 꼭 필요한 기능이 TextEditor 에는 거의 없다.
//
//  ⚠️ 한글 입력(IME) 주의 — 이 파일에서 가장 중요한 규칙
//   한글은 "ㅎ → 하 → 한" 처럼 글자가 완성되기 전 "조합 중(marked text)" 상태가 있다.
//   조합 중에 코드로 텍스트/서식/스크롤을 건드리면 입력이 끊기거나 글자가 중복된다.
//   그래서 모든 "텍스트에 손대는 곳"은 `textView.hasMarkedText()` 가 true 면 아무것도 하지 않는다.
//
//  TextKit 1 사용
//   집중 모드(임시 속성)와 타자기 스크롤(줄 위치 계산)은 NSLayoutManager(TextKit 1)의 API 를 쓴다.
//   인물 하이라이트도 같은 "임시 속성"(.backgroundColor)이다. 집중 모드는 .foregroundColor 를 쓰므로 서로 간섭하지 않는다.
//   macOS 13+ 의 NSTextView 는 기본이 TextKit 2 이므로, 만들 때 `textView.layoutManager` 에
//   한 번 접근해서 TextKit 1 호환 모드로 전환시킨다. (콘솔에 안내 로그가 한 줄 찍힐 수 있다.)
//

import SwiftUI
import AppKit

// MARK: - 에디터 서식

/// 에디터의 모양을 한곳에 모아 둔 설정. 나중에 설정 화면을 만들 때 여기만 바꾸면 된다.
enum EditorStyle {

    /// 평소의 위아래 여백.
    static let normalVerticalInset: CGFloat = 40

    /// 본문 폰트. 서체·크기는 모양 설정(AppearanceValues)에서 온다. (기본: 애플 명조 17pt)
    static func font(_ v: AppearanceValues) -> NSFont { v.editorFont }

    /// 문단 서식: 줄 간격 배수와 문단 사이 간격은 설정값.
    static func paragraphStyle(_ v: AppearanceValues) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = CGFloat(v.lineHeight)
        style.paragraphSpacing = CGFloat(v.paragraphSpacing)
        return style
    }

    /// 집중 모드에서 "현재 문단 밖"의 글자 색 (본문색을 흐리게).
    static func dimmedColor(_ v: AppearanceValues) -> NSColor {
        v.resolvedTextColor.withAlphaComponent(0.28)
    }

    /// 본문 배경색 (고르지 않았으면 시스템 배경).
    static func backgroundColor(_ v: AppearanceValues) -> NSColor {
        v.customBackground ?? .textBackgroundColor
    }

    /// 본문 전체에 적용할 기본 속성 묶음.
    static func baseAttributes(_ v: AppearanceValues) -> [NSAttributedString.Key: Any] {
        [
            .font: font(v),
            .paragraphStyle: paragraphStyle(v),
            .foregroundColor: v.resolvedTextColor      // 직접 고르지 않으면 다크/라이트 모드에 자동 대응
        ]
    }

    /// 텍스트 뷰에 기본 서식(서체·문단·색·배경)을 적용한다.
    /// 텍스트를 프로그램으로 통째로 바꾼 직후, 그리고 모양 설정이 바뀐 직후에 호출한다.
    static func apply(to textView: NSTextView, values v: AppearanceValues) {
        let attributes = baseAttributes(v)
        textView.font = font(v)
        textView.defaultParagraphStyle = paragraphStyle(v)
        textView.typingAttributes = attributes          // "앞으로 입력할 글자"의 서식

        textView.drawsBackground = true
        textView.backgroundColor = backgroundColor(v)
        textView.insertionPointColor = v.resolvedTextColor
        textView.enclosingScrollView?.drawsBackground = true
        textView.enclosingScrollView?.backgroundColor = backgroundColor(v)

        if let storage = textView.textStorage, storage.length > 0 {
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        }
    }
}

// MARK: - SwiftUI 래퍼

struct EditorView: NSViewRepresentable {

    /// 편집 중인 본문. 부모(SwiftUI)의 상태와 양방향으로 연결된다.
    @Binding var text: String

    /// "다음 갱신 때 이 범위를 선택하고 보여 달라"는 요청. 처리하면 nil 로 되돌린다. (검색 결과 이동용)
    @Binding var pendingSelection: NSRange?

    /// 집중 모드: 현재 문단만 선명하게, 나머지는 흐리게.
    var focusMode: Bool

    /// 타자기 스크롤: 커서가 있는 줄을 항상 화면 세로 중앙에 유지.
    var typewriterMode: Bool

    /// 모양 설정(서체·크기·줄 간격·여백·색). 설정 창에서 바뀌면 이 값이 바뀌어 다시 적용된다.
    var appearance: AppearanceValues

    /// 사용자가 "실제로 글을 고쳤을 때" 호출되는 콜백. (프로그램이 텍스트를 바꿀 때는 호출되지 않는다.)
    var onEdit: () -> Void

    // --- 3단계: 등장인물 ---

    /// 하이라이트/감지 대상 인물들. (이름·별칭·색만 뽑은 값)
    var characters: [CharacterSpec]

    /// 인물 이름 하이라이트 켜기/끄기. (꺼도 커서 아래 인물 감지와 언급 횟수 계산은 계속한다.)
    var highlightEnabled: Bool

    /// 선택 범위가 바뀔 때마다 호출. (선택한 글을 인물로 추가 / 메모로 보내기용)
    var onSelection: (NSRange) -> Void

    /// 커서가 인물 이름 위로 갔거나(id) 벗어났을 때(nil) 호출.
    var onCaretCharacter: (UUID?) -> Void

    /// 현재 챕터의 인물별 언급 횟수가 계산될 때마다 호출.
    var onMentionCounts: ([UUID: Int]) -> Void

    // MARK: NSViewRepresentable

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }

        // 내용을 넣기 "전에" TextKit 1 로 전환시켜 둔다. (파일 상단 설명 참고)
        _ = textView.layoutManager

        textView.delegate = context.coordinator

        // --- 기본 동작 ---
        textView.isRichText = false          // 서식 없는 순수 텍스트
        textView.allowsUndo = true           // ⌘Z
        textView.isEditable = true
        textView.isSelectable = true
        textView.usesFindBar = true          // ⌘F (현재 챕터 안에서 찾기)
        textView.isIncrementalSearchingEnabled = true

        // --- 글쓰기에 방해되는 자동 기능 끄기 ---
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false    // 빨간 밑줄 끄기
        textView.isGrammarCheckingEnabled = false

        // --- 초기 본문 + 서식 ---
        textView.string = text
        EditorStyle.apply(to: textView, values: appearance)

        // --- 모드 초기 적용 ---
        let coordinator = context.coordinator
        coordinator.textView = textView
        coordinator.lastAppearance = appearance

        // 창 폭이 바뀌면 본문 폭 제한(가운데 정렬)을 다시 계산한다.
        scrollView.contentView.postsFrameChangedNotifications = true
        coordinator.frameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: scrollView.contentView, queue: .main
        ) { [weak coordinator, weak textView] _ in
            MainActor.assumeIsolated {
                guard let coordinator, let textView else { return }
                coordinator.updateInsets(of: textView)
            }
        }
        coordinator.lastFocusMode = focusMode
        coordinator.lastTypewriterMode = typewriterMode
        coordinator.lastSpecs = characters
        coordinator.lastHighlightEnabled = highlightEnabled
        coordinator.updateInsets(of: textView)
        coordinator.applyFocusDimming(to: textView)
        coordinator.scheduleHighlight(delayMilliseconds: 50)

        return scrollView
    }

    /// SwiftUI 상태가 바뀔 때마다 호출된다. (타이핑 중에도 매번 호출됨 → 불필요한 작업은 하지 않도록 주의)
    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self       // 최신 바인딩/설정을 Coordinator 가 쓰도록 갱신

        guard let textView = scrollView.documentView as? NSTextView else { return }

        // ⚠️ 한글 조합 중이면 절대 건드리지 않는다.
        if textView.hasMarkedText() { return }

        // 1) 본문 교체: 챕터 전환 등으로 text 가 통째로 바뀐 경우에만 실행된다.
        //    (사용자가 입력하는 동안에는 textView.string == text 이므로 건너뛴다.)
        var textReplaced = false
        if textView.string != text {
            textView.string = text
            EditorStyle.apply(to: textView, values: appearance)
            textView.undoManager?.removeAllActions()   // 새 챕터에서 ⌘Z 로 이전 챕터가 되살아나지 않게
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollToBeginningOfDocument(nil)
            textReplaced = true
        }

        // 1.5) 모양 설정이 바뀐 순간: 서체·색·여백을 다시 입힌다.
        var appearanceChanged = false
        if coordinator.lastAppearance != appearance {
            coordinator.lastAppearance = appearance
            EditorStyle.apply(to: textView, values: appearance)
            coordinator.updateInsets(of: textView)
            appearanceChanged = true
        }

        // 2) 모드 변경 반영 (바뀐 순간에만)
        if coordinator.lastTypewriterMode != typewriterMode {
            coordinator.lastTypewriterMode = typewriterMode
            coordinator.updateInsets(of: textView)
            coordinator.scrollCaretToCenter(in: textView)
        }
        if coordinator.lastFocusMode != focusMode || textReplaced || appearanceChanged {
            coordinator.lastFocusMode = focusMode
            coordinator.applyFocusDimming(to: textView)
        }

        // 2.5) 인물 하이라이트: 본문이 바뀌었거나, 인물 정보/켜짐 상태가 바뀐 "그 순간"에만 다시 계산한다.
        let specsChanged = coordinator.lastSpecs != characters
        let highlightToggled = coordinator.lastHighlightEnabled != highlightEnabled
        if textReplaced {
            // 세션은 챕터가 바뀔 때 커서/언급 횟수를 비운다. 같은 값이 나와도 다시 보고되도록 기억을 지운다.
            coordinator.lastCaretCharacter = nil
            coordinator.lastCounts = [:]
        }
        if textReplaced || specsChanged || highlightToggled {
            coordinator.lastSpecs = characters
            coordinator.lastHighlightEnabled = highlightEnabled
            // 스위치를 누른 건 즉시, 인물 편집(타이핑)은 잠깐 모았다가, 챕터 전환은 거의 바로.
            let delay = highlightToggled ? 0 : (textReplaced ? 30 : 350)
            coordinator.scheduleHighlight(delayMilliseconds: delay)
        }

        // 3) 검색 결과로 이동 요청 처리
        if let range = pendingSelection {
            let length = (textView.string as NSString).length
            if range.location <= length {
                let clamped = NSRange(location: range.location,
                                      length: min(range.length, length - range.location))
                textView.setSelectedRange(clamped)
                textView.scrollRangeToVisible(clamped)
                // 잠깐 반짝여서 위치를 알려 줌. (길이 0 일치는 반짝일 글자가 없으므로 생략)
                if clamped.length > 0 { textView.showFindIndicator(for: clamped) }
            }
            // 뷰 갱신 도중에 상태를 바꾸면 경고가 나므로, 다음 런루프에서 요청을 비운다.
            DispatchQueue.main.async { self.pendingSelection = nil }
        }
    }

    // MARK: Coordinator (NSTextViewDelegate)

    final class Coordinator: NSObject, NSTextViewDelegate {

        var parent: EditorView

        /// 마지막으로 반영한 모드 값. (바뀐 순간만 감지하기 위해 기억해 둔다.)
        var lastFocusMode = false
        var lastTypewriterMode = false

        /// 마지막으로 적용한 모양 설정.
        var lastAppearance = AppearanceValues()

        /// 창 크기 변화 감시자 (본문 폭 제한용).
        var frameObserver: NSObjectProtocol?

        deinit {
            if let frameObserver { NotificationCenter.default.removeObserver(frameObserver) }
        }

        /// 집중 모드의 흐림 효과가 현재 적용된 상태인가.
        private var dimmingActive = false

        // --- 인물 하이라이트 상태 ---
        weak var textView: NSTextView?
        var lastSpecs: [CharacterSpec] = []
        var lastHighlightEnabled = true
        private var highlightTask: Task<Void, Never>?
        private var highlightApplied = false
        private var matches: [CharacterMatch] = []
        var lastCaretCharacter: UUID?      // 마지막으로 보고한 값 (챕터가 바뀌면 비워서 다시 보고하게 한다)
        var lastCounts: [UUID: Int] = [:]

        init(_ parent: EditorView) {
            self.parent = parent
        }

        // MARK: 입력 이벤트

        /// 사용자가 글자를 입력/삭제/붙여넣기 할 때마다 호출된다.
        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }

            // ⚠️ 한글 조합 중에는 동기화하지 않는다. 글자가 확정되면 이 메서드가 다시 호출된다.
            if textView.hasMarkedText() { return }

            parent.text = textView.string
            parent.onEdit()
            scheduleHighlight(delayMilliseconds: 350)
        }

        /// 커서/선택이 움직일 때마다 호출된다. (타이핑으로 커서가 움직일 때도 포함)
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            if textView.hasMarkedText() { return }

            applyFocusDimming(to: textView)

            // 인물 기능: 선택 범위를 알려 주고, 커서가 인물 이름 위인지 확인한다.
            parent.onSelection(textView.selectedRange())
            updateCaretCharacter(in: textView)

            // 마우스로 클릭/드래그할 때는 화면이 갑자기 움직이지 않도록 건너뛴다.
            if !isMouseDriven() {
                scrollCaretToCenter(in: textView)
            }
        }

        private func isMouseDriven() -> Bool {
            guard let type = NSApp.currentEvent?.type else { return false }
            return type == .leftMouseDown || type == .leftMouseUp || type == .leftMouseDragged
        }

        // MARK: 인물 하이라이트

        /// 입력이 잠깐 멈추면 하이라이트를 다시 계산하도록 예약한다. (새 예약이 오면 이전 예약은 취소 = 디바운스)
        func scheduleHighlight(delayMilliseconds: Int) {
            highlightTask?.cancel()
            highlightTask = Task { @MainActor [weak self] in
                if delayMilliseconds > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(delayMilliseconds) * 1_000_000)
                }
                guard !Task.isCancelled else { return }
                self?.performHighlight()
            }
        }

        /// 인물 이름을 찾아 임시 배경색을 입히고, 언급 횟수와 커서 아래 인물을 갱신한다.
        func performHighlight() {
            guard let textView, let layoutManager = textView.layoutManager else { return }

            // ⚠️ 한글 조합 중에는 건드리지 않고 조금 뒤로 미룬다.
            if textView.hasMarkedText() {
                scheduleHighlight(delayMilliseconds: 500)
                return
            }

            let string = textView.string
            let length = (string as NSString).length
            let fullRange = NSRange(location: 0, length: length)

            // 1) 이전 하이라이트 제거 (현재 글 길이 기준 범위만 사용 → 범위 초과 예외 방지)
            if highlightApplied {
                layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)
                highlightApplied = false
            }

            // 2) 이름 찾기
            let specs = parent.characters
            matches = length > 0 ? CharacterHighlighter.findMatches(in: string, specs: specs) : []

            // 3) 색 입히기 (하이라이트가 켜져 있고, 그 인물의 '하이라이트' 옵션이 켜진 경우만)
            if parent.highlightEnabled {
                var colors: [UUID: NSColor] = [:]
                for spec in specs where spec.highlight {
                    colors[spec.id] = CharacterPalette.highlightColor(spec.colorIndex)
                }
                for m in matches {
                    guard let color = colors[m.characterID] else { continue }
                    layoutManager.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: m.range)
                    highlightApplied = true
                }
            }

            // 4) 언급 횟수 보고 (바뀐 경우만)
            var counts: [UUID: Int] = [:]
            for m in matches { counts[m.characterID, default: 0] += 1 }
            if counts != lastCounts {
                lastCounts = counts
                let report = parent.onMentionCounts
                DispatchQueue.main.async { report(counts) }
            }

            // 5) 커서 아래 인물 갱신
            updateCaretCharacter(in: textView)
        }

        /// 커서가 어떤 인물 이름 위(양 끝 포함)에 있는지 확인하고, 바뀌었을 때만 알린다.
        func updateCaretCharacter(in textView: NSTextView) {
            let caret = textView.selectedRange().location
            let found = matches.first { caret >= $0.range.location && caret <= NSMaxRange($0.range) }?.characterID

            guard found != lastCaretCharacter else { return }
            lastCaretCharacter = found

            // 뷰 갱신/선택 변경 처리 도중에 SwiftUI 상태를 바꾸면 경고가 나므로 다음 런루프로 미룬다.
            let report = parent.onCaretCharacter
            DispatchQueue.main.async { report(found) }
        }

        // MARK: 여백

        /// 타자기 모드에서는 위아래 여백을 화면 절반 높이로 키운다.
        /// → 첫 줄과 마지막 줄도 화면 가운데까지 올 수 있다.
        func updateInsets(of textView: NSTextView) {
            guard let scroll = textView.enclosingScrollView else { return }

            let vertical: CGFloat = parent.typewriterMode
                ? max(EditorStyle.normalVerticalInset, scroll.contentView.bounds.height / 2)
                : EditorStyle.normalVerticalInset

            // 좌우 여백: 설정값. 본문 폭 제한이 켜져 있으면 남는 폭을 양쪽 여백으로 나눠 글을 가운데로 모은다.
            let values = parent.appearance
            var horizontal = CGFloat(values.horizontalMargin)
            if values.maxTextWidth > 0 {
                horizontal = max(horizontal, (scroll.contentView.bounds.width - CGFloat(values.maxTextWidth)) / 2)
            }

            let target = NSSize(width: horizontal, height: vertical)
            if textView.textContainerInset != target {
                textView.textContainerInset = target
            }
        }

        // MARK: 집중 모드

        /// 커서가 있는 문단만 선명하게, 나머지는 흐리게 보이도록 "임시 속성"을 입힌다.
        /// 임시 속성(temporary attribute)은 화면 표시에만 쓰이고 본문 데이터·저장 파일·실행 취소에 영향이 없다.
        func applyFocusDimming(to textView: NSTextView) {
            guard let layoutManager = textView.layoutManager else { return }
            let length = (textView.string as NSString).length
            let fullRange = NSRange(location: 0, length: length)

            // 집중 모드가 꺼졌으면: 이전에 입힌 흐림만 걷어내고 끝.
            guard parent.focusMode, length > 0 else {
                if dimmingActive {
                    layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)
                    dimmingActive = false
                }
                return
            }

            // 1) 이전 흐림 제거
            layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)

            // 2) 커서가 있는 문단 범위 계산 (문단 = 줄바꿈으로 구분되는 덩어리)
            let ns = textView.string as NSString
            let caret = min(textView.selectedRange().location, length)
            let paragraph = ns.paragraphRange(for: NSRange(location: caret, length: 0))

            // 3) 문단 앞과 뒤를 흐리게
            let dim = EditorStyle.dimmedColor(parent.appearance)
            if paragraph.location > 0 {
                layoutManager.addTemporaryAttribute(.foregroundColor, value: dim,
                                                    forCharacterRange: NSRange(location: 0, length: paragraph.location))
            }
            let end = NSMaxRange(paragraph)
            if end < length {
                layoutManager.addTemporaryAttribute(.foregroundColor, value: dim,
                                                    forCharacterRange: NSRange(location: end, length: length - end))
            }
            dimmingActive = true
        }

        // MARK: 타자기 스크롤

        /// 커서가 있는 줄이 화면 세로 중앙에 오도록 스크롤한다.
        func scrollCaretToCenter(in textView: NSTextView) {
            guard parent.typewriterMode,
                  let layoutManager = textView.layoutManager,
                  let scroll = textView.enclosingScrollView else { return }

            updateInsets(of: textView)

            let length = (textView.string as NSString).length
            guard length > 0 else { return }

            let caret = min(textView.selectedRange().location, length)

            // 커서가 있는 줄의 사각형(텍스트 컨테이너 좌표)을 구한다.
            var lineRect: NSRect
            if caret >= length, layoutManager.extraLineFragmentRect.height > 0 {
                // 글이 줄바꿈으로 끝나 새 빈 줄에 커서가 있는 경우
                lineRect = layoutManager.extraLineFragmentRect
            } else {
                let charIndex = min(caret, length - 1)
                let glyphIndex = layoutManager.glyphIndexForCharacter(at: charIndex)
                lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            }

            // 텍스트 컨테이너 좌표 → 텍스트 뷰 좌표 (위쪽 여백만큼 아래로)
            let caretMidY = lineRect.midY + textView.textContainerOrigin.y

            let clip = scroll.contentView
            let targetY = caretMidY - clip.bounds.height / 2
            let maxY = max(0, textView.frame.height - clip.bounds.height)
            let newY = min(max(0, targetY), maxY)

            // 1pt 이하의 미세한 차이로는 움직이지 않는다. (떨림 방지)
            if abs(clip.bounds.origin.y - newY) > 1 {
                clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: newY))
                scroll.reflectScrolledClipView(clip)
            }
        }
    }
}
