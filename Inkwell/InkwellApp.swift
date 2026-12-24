//
//  InkwellApp.swift
//  Inkwell
//
//  앱의 시작점(@main). 창, 메뉴 명령, 앱 수명주기 설정을 담당한다.
//

import SwiftUI
import AppKit

@main
struct InkwellApp: App {

    /// 앱 전체에서 공유하는 단 하나의 데이터 관리자.
    /// @StateObject : 앱이 살아 있는 동안 한 번만 만들어서 유지한다.
    @StateObject private var store = ProjectStore()

    /// AppKit 수준의 앱 이벤트(마지막 창 닫힘 등)를 받기 위한 델리게이트 연결.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)           // 모든 하위 View 가 store 를 꺼내 쓸 수 있게 주입
                .frame(minWidth: 820, minHeight: 520)
        }
        .commands {
            // 기본 "새로 만들기" 메뉴 항목을 우리 기능으로 교체
            CommandGroup(replacing: .newItem) {
                Button("프로젝트 폴더 열기 / 만들기…") {
                    store.presentOpenPanel()
                }
                .keyboardShortcut("o")

                Button("새 챕터") {
                    store.createChapterAndSelect()
                }
                .keyboardShortcut("n")
                .disabled(store.meta == nil)        // 프로젝트가 없으면 비활성화
            }

            // 기본 "저장" 메뉴 항목 교체 (⌘S)
            CommandGroup(replacing: .saveItem) {
                Button("저장") {
                    store.saveNow()
                }
                .keyboardShortcut("s")
                .disabled(store.meta == nil)
            }
        }
    }
}

/// AppKit 앱 델리게이트. 지금은 "창을 닫으면 앱도 종료"만 설정한다.
/// (종료 시 저장은 ProjectStore 가 willTerminate 알림으로 처리한다.)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
