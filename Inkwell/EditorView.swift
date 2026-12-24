//
//  EditorView.swift
//  Inkwell
//
//  AppKit 의 NSTextView 를 SwiftUI 에서 쓸 수 있게 감싼 에디터. (2단계: 집중 모드 / 타자기 스크롤 추가)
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
//   macOS 13+ 의 NSTextView 는 기본이 TextKit 2 이므로, 만들 때 `textView.layoutManager` 에
//   한 번 접근해서 TextKit 1 호환 모드로 전환시킨다. (콘솔에 안내 로그가 한 줄 찍힐 수 있다.)
//

import SwiftUI
import AppKit

// MARK: - 에디터 서식

/// 에디터의 모양을 한곳에 모아 둔 설정. 나중에 설정 화면을 만들 때 여기만 바꾸면 된다.
enum EditorStyle {

    /// 본문 폰트. 소설에 어울리는 "AppleMyungjo"(애플 명조)를 우선 쓰고, 없으면 시스템 폰트.
    static let font: NSFont = NSFont(name: "AppleMyungjo", size: 17) ?? .systemFont(ofSize: 17)

    /// 문단 서식: 줄 간격 1.5배, 문단 사이 10pt.
    static let paragraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.5
        style.paragraphSpacing = 10
        return style
    }()

    /// 좌우 여백.
    static let horizontalInset: CGFloat = 48

    /// 평소의 위아래 여백.
    static let normalVerticalInset: CGFloat = 40

    /// 집중 모드에서 "현재 문단 밖"의 글자 색 (본문색을 흐리게).
    static var dimmedColor: NSColor { NSColor.textColor.withAlphaComponent(0.28) }

    /// 본문 전체에 적용할 기본 속성 묶음.
    static var baseAttributes: [NSAttributedString.Key: Any] {
        [
            .font: font,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: NSColor.textColor      // 다크/라이트 모드에 자동 대응
        ]
    }

    /// 텍스트 뷰에 기본 서식을 적용한다. 텍스트를 프로그램으로 통째로 바꾼 직후에 호출해야 서식이 유지된다.
    static func apply(to textView: NSTextView) {
        textView.font = font
        textView.defaultParagraphStyle = paragraphStyle
        textView.typingAttributes = baseAttributes     // "앞으로 입력할 글자"의 서식

        if let storage = textView.textStorage, storage.length > 0 {
            storage.setAttributes(baseAttributes, range: NSRange(location: 0, length: storage.length))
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

    /// 사용자가 "실제로 글을 고쳤을 때" 호출되는 콜백. (프로그램이 텍스트를 바꿀 때는 호출되지 않는다.)
    var onEdit: () -> Void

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
        EditorStyle.apply(to: textView)

        // --- 모드 초기 적용 ---
        let coordinator = context.coordinator
        coordinator.lastFocusMode = focusMode
        coordinator.lastTypewriterMode = typewriterMode
        coordinator.updateInsets(of: textView)
        coordinator.applyFocusDimming(to: textView)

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
            EditorStyle.apply(to: textView)
            textView.undoManager?.removeAllActions()   // 새 챕터에서 ⌘Z 로 이전 챕터가 되살아나지 않게
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollToBeginningOfDocument(nil)
            textReplaced = true
        }

        // 2) 모드 변경 반영 (바뀐 순간에만)
        if coordinator.lastTypewriterMode != typewriterMode {
            coordinator.lastTypewriterMode = typewriterMode
            coordinator.updateInsets(of: textView)
            coordinator.scrollCaretToCenter(in: textView)
        }
        if coordinator.lastFocusMode != focusMode || textReplaced {
            coordinator.lastFocusMode = focusMode
            coordinator.applyFocusDimming(to: textView)
        }

        // 3) 검색 결과로 이동 요청 처리
        if let range = pendingSelection {
            let length = (textView.string as NSString).length
            if range.location <= length {
                let clamped = NSRange(location: range.location,
                                      length: min(range.length, length - range.location))
                textView.setSelectedRange(clamped)
                textView.scrollRangeToVisible(clamped)
                textView.showFindIndicator(for: clamped)     // 잠깐 반짝여서 위치를 알려 줌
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

        /// 집중 모드의 흐림 효과가 현재 적용된 상태인가.
        private var dimmingActive = false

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
        }

        /// 커서/선택이 움직일 때마다 호출된다. (타이핑으로 커서가 움직일 때도 포함)
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            if textView.hasMarkedText() { return }

            applyFocusDimming(to: textView)

            // 마우스로 클릭/드래그할 때는 화면이 갑자기 움직이지 않도록 건너뛴다.
            if !isMouseDriven() {
                scrollCaretToCenter(in: textView)
            }
        }

        private func isMouseDriven() -> Bool {
            guard let type = NSApp.currentEvent?.type else { return false }
            return type == .leftMouseDown || type == .leftMouseUp || type == .leftMouseDragged
        }

        // MARK: 여백

        /// 타자기 모드에서는 위아래 여백을 화면 절반 높이로 키운다.
        /// → 첫 줄과 마지막 줄도 화면 가운데까지 올 수 있다.
        func updateInsets(of textView: NSTextView) {
            guard let scroll = textView.enclosingScrollView else { return }

            let vertical: CGFloat = parent.typewriterMode
                ? max(EditorStyle.normalVerticalInset, scroll.contentView.bounds.height / 2)
                : EditorStyle.normalVerticalInset

            if textView.textContainerInset.height != vertical {
                textView.textContainerInset = NSSize(width: EditorStyle.horizontalInset, height: vertical)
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
            let dim = EditorStyle.dimmedColor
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
