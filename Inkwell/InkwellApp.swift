//
//  InkwellApp.swift
//  Inkwell
//
//  앱의 시작점(@main). 창 그룹, 메뉴 명령, 앱 수명주기 설정을 담당한다.
//
//  구조 (2단계~3단계)
//   - 전역 데이터 관리자는 없다. 창마다 EditorSession 이 따로 만들어지고(WindowRoot),
//     같은 프로젝트는 ProjectRegistry 를 통해 하나의 ProjectDocument 를 공유한다.
//   - 메뉴 명령은 "지금 포커스된 창의 세션"(@FocusedObject)에게 전달된다.
//

import SwiftUI
import AppKit

@main
struct InkwellApp: App {

    /// AppKit 수준의 앱 이벤트(마지막 창 닫힘 등)를 받기 위한 델리게이트 연결.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // id 를 붙여 두면 메뉴 명령에서 openWindow(id: "main") 으로 새 창을 열 수 있다.
        WindowGroup(id: "main") {
            WindowRoot()
        }
        .commands {
            InkwellCommands()
        }

        // 모양 설정 창 (⌘, 로 열린다). 서체·글자 크기·색·테마·노트 편집기 설정.
        Settings {
            AppearanceSettingsView()
        }
    }
}

// MARK: - 메뉴 명령

struct InkwellCommands: Commands {

    /// 지금 포커스된 창의 세션. (창이 없거나 포커스가 없으면 nil)
    @FocusedObject private var session: EditorSession?

    @Environment(\.openWindow) private var openWindow

    // 집중 모드 / 타자기 스크롤은 모든 창이 공유하는 앱 설정이다.
    @AppStorage("inkwell.focusMode") private var focusMode = false
    @AppStorage("inkwell.typewriterMode") private var typewriterMode = false
    @AppStorage("inkwell.highlightCharacters") private var highlightCharacters = true
    // 하단 상태바 표시 여부 (WorkspaceView 와 같은 키)
    @AppStorage("inkwell.showStatusBar") private var showStatusBar = true

    var body: some Commands {

        // 기본 "새로 만들기" 항목을 우리 기능으로 교체
        CommandGroup(replacing: .newItem) {
            Button("새 창") {
                // 같은 프로젝트를 새 창에서 열도록 경로를 넘겨 두고 창을 만든다.
                ProjectRegistry.shared.pendingURL = session?.projectURL
                openWindow(id: "main")
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])

            Divider()

            Button("프로젝트 폴더 열기 / 만들기…") {
                session?.presentOpenPanel()
            }
            .keyboardShortcut("o")

            Button("새 챕터") {
                session?.createChapterAndSelect()
            }
            .keyboardShortcut("n")
            .disabled(session?.document == nil)
        }

        // 기본 "저장" 항목 교체 (⌘S)
        CommandGroup(replacing: .saveItem) {
            Button("저장") {
                session?.saveNow()
            }
            .keyboardShortcut("s")
            .disabled(session?.document == nil)
        }

        // 새 메뉴: "집필"
        CommandMenu("집필") {
            Toggle("집중 모드", isOn: $focusMode)
                .keyboardShortcut("d", modifiers: [.command, .shift])

            Toggle("타자기 스크롤", isOn: $typewriterMode)
                .keyboardShortcut("t", modifiers: [.command, .shift])

            Toggle("인물 이름 하이라이트", isOn: $highlightCharacters)
                .keyboardShortcut("h", modifiers: [.command, .shift])

            Divider()

            Button("인물 패널") {
                session?.toggleSidePanel(.characters)
            }
            .keyboardShortcut("j", modifiers: [.command, .shift])
            .disabled(session?.document == nil)

            Button("설정 노트 패널") {
                session?.toggleSidePanel(.notes)
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            .disabled(session?.document == nil)

            Button("빠른 열기 (노트·인물)…") {
                session?.showQuickOpen = true
            }
            .keyboardShortcut("p")
            .disabled(session?.document == nil)

            Button("이전에 본 노트") { session?.goBackNote() }
                .keyboardShortcut("[")
                .disabled(session?.canGoBackNote != true)

            Button("다음 노트") { session?.goForwardNote() }
                .keyboardShortcut("]")
                .disabled(session?.canGoForwardNote != true)

            Button("선택한 글을 인물로 추가") {
                session?.addCharacterFromSelection()
            }
            .keyboardShortcut("j", modifiers: [.command, .option])
            .disabled(session?.document == nil)

            Divider()

            Button("인물 관계도 패널") {
                session?.toggleSidePanel(.relations)
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(session?.document == nil)

            Button("설정 지도 패널") {
                session?.toggleSidePanel(.linkMap)
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(session?.document == nil)

            Divider()

            // 가운데 영역 전환: 본문 / 설정 노트 / 분할
            Button("가운데: 본문") { session?.centerMode = .chapter }
                .keyboardShortcut("1", modifiers: [.command, .option])
                .disabled(session?.document == nil)
            Button("가운데: 설정 노트") { session?.centerMode = .note }
                .keyboardShortcut("2", modifiers: [.command, .option])
                .disabled(session?.document == nil)
            Button("가운데: 본문 | 노트 분할") { session?.centerMode = .split }
                .keyboardShortcut("3", modifiers: [.command, .option])
                .disabled(session?.document == nil)

            Divider()

            // 화면 구성: 오른쪽 패널 / 하단 상태바 숨기기·보이기
            Button("오른쪽 패널 숨기기 / 보이기") {
                session?.toggleRightPanel()
            }
            .keyboardShortcut("r", modifiers: [.command, .option])
            .disabled(session?.document == nil)

            Toggle("하단 상태바 표시", isOn: $showStatusBar)
                .keyboardShortcut("b", modifiers: [.command, .option])

            Divider()

            Button("분석 · 점검 (문체 통계, 이름 표기)") {
                session?.toggleSidePanel(.analysis)
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .disabled(session?.document == nil)

            Button("내보내기… (Word, EPUB, 원고지 PDF 등)") {
                session?.showExport = true
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(session?.document == nil)

            Divider()

            Button("프로젝트 전체 검색 / 바꾸기") {
                session?.toggleSidePanel(.search)
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(session?.document == nil)

            Button("이전 버전 보기") {
                session?.toggleSidePanel(.history)
            }
            .keyboardShortcut("y", modifiers: [.command, .shift])
            .disabled(session?.document == nil)

            Divider()

            // 메모 앱으로 보내기 (단축키는 다른 앱과 겹치기 쉬워 일부러 비워 두었다.)
            Menu("메모 앱으로 보내기") {
                Button("현재 챕터") { session?.sendToNotes(.currentChapter) }
                Button("선택한 글") { session?.sendToNotes(.selection) }
                Divider()
                Button("공유 시트로 보내기…") { session?.shareViaPicker() }
            }
            .disabled(session?.document == nil)

            Divider()

            Button("새 권(부) 만들기…") {
                session?.showNewVolumePrompt = true
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            .disabled(session?.document == nil)

            Button("프로젝트 설정…") {
                session?.showSettings = true
            }
            .disabled(session?.document == nil)
        }
    }
}

// MARK: - 앱 델리게이트

/// 지금은 "마지막 창을 닫으면 앱도 종료"만 설정한다.
/// (저장은 각 EditorSession 이 창 닫힘/앱 종료 알림으로 처리한다.)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
