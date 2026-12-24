//
//  EditorView.swift
//  Inkwell
//
//  AppKit 의 NSTextView 를 SwiftUI 에서 쓸 수 있게 감싼 에디터.
//
//  왜 SwiftUI 의 TextEditor 를 안 쓰나?
//   - 줄 간격, 폰트, 맞춤법 자동수정 끄기, 찾기 바(⌘F), 커서/선택 제어 같은
//     "글쓰기 도구에 꼭 필요한 기능"이 TextEditor 에는 거의 없다.
//   - 3단계 이후의 인물 이름 하이라이트, 타자기 스크롤 등은 NSTextView 의
//     textStorage / layoutManager 를 직접 만져야 가능하다.
//
//  ⚠️ 한글 입력(IME) 주의 — 이 파일에서 가장 중요한 부분
//   한글은 "ㅎ → 하 → 한" 처럼 글자가 완성되기 전 "조합 중(marked text)" 상태가 있다.
//   조합 중에 코드로 텍스트/서식을 바꾸면 입력이 끊기거나 글자가 중복된다.
//   그래서 아래 두 곳에서 `textView.hasMarkedText()` 를 검사해 조합 중이면 아무것도 하지 않는다.
//     (1) Coordinator.textDidChange  : 조합 중에는 상태 동기화를 건너뜀
//     (2) updateNSView               : 조합 중에는 SwiftUI → 뷰 방향 덮어쓰기를 건너뜀
//

import SwiftUI
import AppKit

// MARK: - 에디터 서식(폰트, 줄 간격)

/// 에디터의 모양을 한곳에 모아 둔 설정. 나중에 설정 화면을 만들 때 여기만 바꾸면 된다.
enum EditorStyle {

    /// 본문 폰트. 소설 집필에 어울리는 "AppleMyungjo"(애플 명조)를 우선 쓰고,
    /// 없으면 시스템 폰트로 대체한다.
    static let font: NSFont = NSFont(name: "AppleMyungjo", size: 17) ?? .systemFont(ofSize: 17)

    /// 문단 서식: 줄 간격 1.5배, 문단 사이 10pt.
    static let paragraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.5
        style.paragraphSpacing = 10
        return style
    }()

    /// 본문 전체에 적용할 기본 속성 묶음.
    static var baseAttributes: [NSAttributedString.Key: Any] {
        [
            .font: font,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: NSColor.textColor   // 다크/라이트 모드에 자동 대응하는 색
        ]
    }

    /// 텍스트 뷰에 기본 서식을 적용한다.
    /// - 텍스트를 프로그램으로 통째로 바꾼 직후에 호출해야 서식이 유지된다.
    static func apply(to textView: NSTextView) {
        textView.font = font
        textView.defaultParagraphStyle = paragraphStyle
        // typingAttributes: "앞으로 입력할 글자"에 적용될 서식.
        textView.typingAttributes = baseAttributes

        // 이미 들어 있는 글자에도 서식을 입힌다.
        if let storage = textView.textStorage, storage.length > 0 {
            storage.setAttributes(baseAttributes,
                                  range: NSRange(location: 0, length: storage.length))
        }
    }
}

// MARK: - SwiftUI 래퍼

/// SwiftUI 안에 NSTextView 를 넣어 주는 뷰.
/// `NSViewRepresentable` = "AppKit 뷰를 SwiftUI 뷰처럼 쓰게 해 주는" 프로토콜.
struct EditorView: NSViewRepresentable {

    /// 편집 중인 본문. 부모(SwiftUI)의 상태와 양방향으로 연결된다.
    @Binding var text: String

    /// 사용자가 "실제로 글을 고쳤을 때" 호출되는 콜백.
    /// (프로그램이 텍스트를 바꿀 때는 호출되지 않는다 → 저장 상태가 잘못 '편집 중'이 되는 것을 막는다.)
    var onEdit: () -> Void = {}

    // MARK: NSViewRepresentable 필수 구현

    /// 텍스트 뷰의 이벤트를 받아 줄 중간 객체를 만든다.
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    /// 뷰를 "처음 한 번" 만들고 초기 설정을 하는 곳.
    func makeNSView(context: Context) -> NSScrollView {
        // 스크롤뷰 + 텍스트뷰 한 세트를 만들어 주는 편의 함수.
        let scrollView = NSTextView.scrollableTextView()
        guard let textView = scrollView.documentView as? NSTextView else {
            return scrollView
        }

        textView.delegate = context.coordinator

        // --- 기본 동작 ---
        textView.isRichText = false        // 서식 없는 순수 텍스트(.md/.txt 집필용)
        textView.allowsUndo = true         // ⌘Z 실행 취소
        textView.isEditable = true
        textView.isSelectable = true
        textView.usesFindBar = true        // ⌘F 찾기 바
        textView.isIncrementalSearchingEnabled = true

        // --- 글쓰기에 방해되는 자동 기능 끄기 ---
        // 따옴표·대시 자동 치환, 자동 맞춤법 수정은 한글 소설 집필에서 오히려 방해가 된다.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false   // 빨간 밑줄 끄기
        textView.isGrammarCheckingEnabled = false

        // --- 여백 ---
        textView.textContainerInset = NSSize(width: 48, height: 40)

        // --- 초기 본문 + 서식 ---
        textView.string = text
        EditorStyle.apply(to: textView)

        return scrollView
    }

    /// SwiftUI 쪽 상태가 바뀔 때마다 호출된다.
    /// 여기서 불필요하게 텍스트를 덮어쓰면 커서가 튀므로, "정말 다를 때만" 바꾼다.
    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        // 최신 바인딩/콜백을 Coordinator 가 쓰도록 갱신.
        context.coordinator.parent = self

        guard let textView = scrollView.documentView as? NSTextView else { return }

        // ⚠️ 한글 조합 중이면 절대 건드리지 않는다. (조합 중 글자가 날아가는 버그 방지)
        if textView.hasMarkedText() { return }

        // 사용자가 입력하는 동안에는 textView.string == text 이므로 아래 블록은 실행되지 않는다.
        // 챕터를 전환해서 text 가 통째로 바뀐 경우에만 실행된다.
        if textView.string != text {
            textView.string = text
            EditorStyle.apply(to: textView)

            // 새 챕터에서 ⌘Z 를 눌렀을 때 이전 챕터 내용이 되살아나지 않도록 기록을 비운다.
            textView.undoManager?.removeAllActions()

            // 커서와 스크롤을 맨 앞으로.
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollToBeginningOfDocument(nil)
        }
    }

    // MARK: Coordinator (NSTextViewDelegate)

    /// NSTextView 의 이벤트를 받아 SwiftUI 상태로 전달하는 객체.
    final class Coordinator: NSObject, NSTextViewDelegate {

        var parent: EditorView

        init(_ parent: EditorView) {
            self.parent = parent
        }

        /// 사용자가 글자를 입력/삭제/붙여넣기 할 때마다 호출된다.
        /// (프로그램이 `textView.string = ...` 으로 바꿀 때는 호출되지 않는다.)
        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }

            // ⚠️ 한글 조합 중에는 동기화하지 않는다.
            // 조합이 끝나고 글자가 확정되면 이 메서드가 다시 호출되므로 값은 곧 따라잡는다.
            if textView.hasMarkedText() { return }

            parent.text = textView.string
            parent.onEdit()
        }
    }
}
