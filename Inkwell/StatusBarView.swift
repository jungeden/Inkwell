//
//  StatusBarView.swift
//  Inkwell
//
//  에디터 아래 상태바.
//   [현재 챕터: 공백 포함 / 공백 제외 / 원고지]  |  [전체]  |  [오늘 목표 진행 바 · 연속 달성]
//   ........................................  [집중] [타자기]  [저장 상태]
//

import SwiftUI

struct StatusBarView: View {

    @EnvironmentObject var session: EditorSession

    @AppStorage("inkwell.focusMode") private var focusMode = false
    @AppStorage("inkwell.typewriterMode") private var typewriterMode = false

    var body: some View {
        HStack(spacing: 16) {

            // --- 현재 챕터 통계 ---
            Text("공백 포함 \(session.currentStats.charsWithSpaces.formatted())자")
            Text("공백 제외 \(session.currentStats.charsWithoutSpaces.formatted())자")
            Text("원고지 \(String(format: "%.1f", session.currentStats.manuscriptPages))매")

            if let doc = session.document {
                Divider().frame(height: 12)

                // --- 전체 원고 합계 ---
                Text("전체 \(doc.totalCharCount.formatted())자")
                    .foregroundStyle(.secondary)

                Divider().frame(height: 12)

                // --- 오늘의 목표 진행 ---
                goalProgress(doc)
            }

            Spacer()

            // --- 모드 토글 ---
            Toggle("집중", isOn: $focusMode)
                .toggleStyle(.button)
                .controlSize(.small)
                .help("집중 모드: 현재 문단만 선명하게 (⇧⌘D)")

            Toggle("타자기", isOn: $typewriterMode)
                .toggleStyle(.button)
                .controlSize(.small)
                .help("타자기 스크롤: 커서 줄을 화면 중앙에 고정 (⇧⌘T)")

            // --- 저장 상태 ---
            saveIndicator
        }
        .font(.callout)
        .monospacedDigit()        // 숫자 폭을 고정해서 글자 수가 바뀔 때 레이아웃이 흔들리지 않게 한다.
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.bar)
    }

    /// "오늘 1,240 / 3,000자 [진행 바] 🔥 3일"
    @ViewBuilder
    private func goalProgress(_ doc: ProjectDocument) -> some View {
        let goal = doc.meta.dailyGoal
        let written = doc.todayWritten

        if goal > 0 {
            HStack(spacing: 8) {
                Text("오늘 \(written.formatted()) / \(goal.formatted())자")
                    .foregroundStyle(written >= goal ? Color.green : Color.primary)

                // 목표를 넘으면 가득 찬 상태로 고정 (min 으로 상한을 둔다)
                ProgressView(value: Double(min(written, goal)), total: Double(goal))
                    .frame(width: 90)
                    .tint(written >= goal ? Color.green : Color.accentColor)

                let streak = doc.goalStreak
                if streak >= 2 {
                    Text("🔥 \(streak)일 연속")
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            // 목표를 0 으로 두면 목표 없이 오늘 쓴 양만 표시.
            Text("오늘 \(written.formatted())자")
        }
    }

    /// 저장 상태 표시 (저장됨 / 편집 중 / 저장 실패).
    @ViewBuilder
    private var saveIndicator: some View {
        switch session.saveState {
        case .saved:
            Label("저장됨", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        case .unsaved:
            Label("편집 중…", systemImage: "pencil")
                .foregroundStyle(.orange)
        case .failed:
            Label("저장 실패", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
    }
}
