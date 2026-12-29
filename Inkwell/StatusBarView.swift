//
//  StatusBarView.swift
//  Inkwell
//
//  에디터 아래 상태바. (⌥⌘B 로 숨기거나 다시 보이게 할 수 있다.)
//   [현재 챕터: 공백 포함 / 공백 제외 / 원고지]  |  [전체]  |  [오늘 목표 진행 바 · 연속 달성]
//   [커서 아래 인물 칩] ......................  [인물] [집중] [타자기]  [저장 상태]
//
//  창이 좁아졌을 때
//   글자가 세로로 꺾이는 일이 없도록, 같은 내용을 "넉넉한 표시 → 짧은 표시 → 아주 짧은 표시"의
//   5단계로 미리 만들어 두고 `ViewThatFits` 가 지금 폭에 "전부 들어가는 가장 풍부한 것"을 고른다.
//   모든 글자는 한 줄 고정(lineLimit 1 + fixedSize)이라 잘리거나 줄바꿈되지 않는다.
//
//    full     공백 포함 1,234자 · 공백 제외 1,100자 · 원고지 6.2매 | 전체 12,345자 | 오늘 300 / 2,000자 [바] 🔥3일   [인물][집중][타자기]  ✓ 저장됨
//    medium   공백 포함 1,234자 · 원고지 6.2매 | 전체 12,345자 | 오늘 300 / 2,000자 [짧은 바]   [인물][집중][타자기]  ✓ 저장됨
//    compact  1,234자 · 6.2매 | 전체 12,345 | 오늘 300/2,000   [아이콘 3개]  ✓
//    tiny     1,234자 | 오늘 300   [아이콘 3개]  ✓
//    minimal  1,234자   ✓
//

import SwiftUI

struct StatusBarView: View {

    @EnvironmentObject var session: EditorSession

    @AppStorage("inkwell.focusMode") private var focusMode = false
    @AppStorage("inkwell.typewriterMode") private var typewriterMode = false
    @AppStorage("inkwell.highlightCharacters") private var highlightCharacters = true

    /// 표시 단계. 숫자가 클수록 짧다.
    private enum Level: Int {
        case full, medium, compact, tiny, minimal
        var isShort: Bool { self.rawValue >= Level.compact.rawValue }
    }

    var body: some View {
        // 위에서부터 차례로 "지금 폭에 들어가는지" 보고, 처음으로 들어가는 것을 쓴다.
        ViewThatFits(in: .horizontal) {
            bar(.full)
            bar(.medium)
            bar(.compact)
            bar(.tiny)
            bar(.minimal)
        }
        .font(.callout)
        .monospacedDigit()        // 숫자 폭을 고정해서 글자 수가 바뀔 때 레이아웃이 흔들리지 않게 한다.
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    // MARK: 한 줄 만들기

    @ViewBuilder
    private func bar(_ level: Level) -> some View {
        HStack(spacing: level == .full ? 14 : 10) {
            stats(level)

            if let doc = session.document, level != .minimal {
                if level != .tiny {
                    Divider().frame(height: 12)
                    text("전체 \(doc.totalCharCount.formatted())\(level.isShort ? "" : "자")")
                        .foregroundStyle(.secondary)
                }
                Divider().frame(height: 12)
                goal(doc, level)
            }

            if level.rawValue <= Level.compact.rawValue { caretChip(level) }

            Spacer(minLength: 8)

            toggles(level)
            saveIndicator(level)
        }
    }

    /// 한 줄 고정 글자. (좁아져도 줄바꿈되거나 잘리지 않는다 — 안 들어가면 `ViewThatFits` 가 더 짧은 단계를 고른다.)
    private func text(_ s: String) -> some View {
        Text(s).lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }

    // MARK: 구역 1 — 현재 챕터 통계

    @ViewBuilder
    private func stats(_ level: Level) -> some View {
        let s = session.currentStats
        let pages = String(format: "%.1f", s.manuscriptPages)
        switch level {
        case .full:
            text("공백 포함 \(s.charsWithSpaces.formatted())자")
            text("공백 제외 \(s.charsWithoutSpaces.formatted())자")
            text("원고지 \(pages)매")
        case .medium:
            text("공백 포함 \(s.charsWithSpaces.formatted())자")
            text("원고지 \(pages)매")
        case .compact:
            text("\(s.charsWithSpaces.formatted())자")
            text("\(pages)매")
        case .tiny, .minimal:
            text("\(s.charsWithSpaces.formatted())자")
        }
    }

    // MARK: 구역 2 — 오늘의 목표

    /// "오늘 1,240 / 3,000자 [진행 바] 🔥 3일"  (좁을수록 바·연속 일수·단위를 줄인다.)
    @ViewBuilder
    private func goal(_ doc: ProjectDocument, _ level: Level) -> some View {
        let goal = doc.meta.dailyGoal
        let written = doc.todayWritten
        let reached = goal > 0 && written >= goal

        if goal > 0 {
            HStack(spacing: 8) {
                switch level {
                case .full, .medium:
                    text("오늘 \(written.formatted()) / \(goal.formatted())자")
                        .foregroundStyle(reached ? Color.green : Color.primary)
                    ProgressView(value: Double(min(written, goal)), total: Double(goal))
                        .frame(width: level == .full ? 90 : 56)
                        .tint(reached ? Color.green : Color.accentColor)
                    if level == .full, doc.goalStreak >= 2 {
                        text("🔥 \(doc.goalStreak)일 연속").foregroundStyle(.secondary)
                    }
                case .compact:
                    text("오늘 \(written.formatted())/\(goal.formatted())")
                        .foregroundStyle(reached ? Color.green : Color.primary)
                case .tiny, .minimal:
                    text("오늘 \(written.formatted())")
                        .foregroundStyle(reached ? Color.green : Color.primary)
                }
            }
        } else {
            // 목표를 0 으로 두면 목표 없이 오늘 쓴 양만 표시.
            text(level.isShort ? "오늘 \(written.formatted())" : "오늘 \(written.formatted())자")
        }
    }

    // MARK: 구역 3 — 커서 아래 인물 칩

    @ViewBuilder
    private func caretChip(_ level: Level) -> some View {
        if let id = session.caretCharacterID,
           let character = session.document?.characters.first(where: { $0.id == id }) {
            Button { session.openStory(characterID: id) } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(CharacterPalette.swatch(character.colorIndex))
                        .frame(width: 8, height: 8)
                    text(character.name)
                    if level != .compact, let n = session.mentionCounts[id] {
                        text("· \(n)회").foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("인물 정보 보기")
        }
    }

    // MARK: 구역 4 — 모드 토글

    /// 넉넉하면 글자 버튼, 좁으면 같은 기능의 아이콘 버튼. (설명은 마우스를 올리면 나온다.)
    @ViewBuilder
    private func toggles(_ level: Level) -> some View {
        if level.isShort {
            Toggle(isOn: $highlightCharacters) { Image(systemName: "highlighter") }
                .toggleStyle(.button).controlSize(.small)
                .help("인물 이름 하이라이트 (⇧⌘H)")
            Toggle(isOn: $focusMode) { Image(systemName: "scope") }
                .toggleStyle(.button).controlSize(.small)
                .help("집중 모드: 현재 문단만 선명하게 (⇧⌘D)")
            Toggle(isOn: $typewriterMode) { Image(systemName: "text.cursor") }
                .toggleStyle(.button).controlSize(.small)
                .help("타자기 스크롤: 커서 줄을 화면 중앙에 고정 (⇧⌘T)")
        } else {
            Toggle(isOn: $highlightCharacters) { text("인물") }
                .toggleStyle(.button).controlSize(.small)
                .help("인물 이름 하이라이트 (⇧⌘H)")
            Toggle(isOn: $focusMode) { text("집중") }
                .toggleStyle(.button).controlSize(.small)
                .help("집중 모드: 현재 문단만 선명하게 (⇧⌘D)")
            Toggle(isOn: $typewriterMode) { text("타자기") }
                .toggleStyle(.button).controlSize(.small)
                .help("타자기 스크롤: 커서 줄을 화면 중앙에 고정 (⇧⌘T)")
        }
    }

    // MARK: 구역 5 — 저장 상태

    /// 저장 상태 (저장됨 / 편집 중 / 저장 실패). 좁으면 아이콘만 — 색(회색/주황/빨강)으로 구분된다.
    @ViewBuilder
    private func saveIndicator(_ level: Level) -> some View {
        switch session.saveState {
        case .saved:
            if level.isShort {
                Image(systemName: "checkmark.circle").foregroundStyle(.secondary).help("저장됨")
            } else {
                HStack(spacing: 4) { Image(systemName: "checkmark.circle"); text("저장됨") }
                    .foregroundStyle(.secondary)
            }
        case .unsaved:
            if level.isShort {
                Image(systemName: "pencil").foregroundStyle(.orange).help("편집 중…")
            } else {
                HStack(spacing: 4) { Image(systemName: "pencil"); text("편집 중…") }
                    .foregroundStyle(.orange)
            }
        case .failed:
            if level.isShort {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).help("저장 실패")
            } else {
                HStack(spacing: 4) { Image(systemName: "exclamationmark.triangle.fill"); text("저장 실패") }
                    .foregroundStyle(.red)
            }
        }
    }
}
