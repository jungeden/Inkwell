//
//  NotePanel.swift
//  Inkwell
//
//  오른쪽에 열리는 "설정 노트" 패널. (⇧⌘L)   — 5단계 1.5차에서 인물 패널(CharacterPanel)과 분리되었다.
//
//   제목줄     ◀ ▶ (이동 기록: ⌘[ ⌘])  · 최근 노트 메뉴 · 빠른 열기(⌘P) · 닫기
//   목록       검색 + 종류 필터 + 묶기(종류별/폴더별) / "고정" 구역이 맨 위 / 우클릭: 고정·삭제
//   편집창     제목 · 종류 · 태그 · 별칭 · 폴더 · 고정 / 목차 / 편집|미리보기 / 연결 목록 / 본문에서 언급된 곳 찾기
//
//  편의 기능 요약
//   - [[ 를 치면 노트·인물 이름 자동완성 팝업 (↑↓ 로 고르고 Return/Tab 으로 확정하면 ]] 까지 붙는다)
//   - 제목을 바꾸면 다른 노트·인물 메모의 [[옛 제목]] 이 자동으로 새 제목으로 바뀐다
//   - 제목 + 별칭을 한꺼번에 본문에서 찾아 검색 패널에 보여 준다
//   - 제목(#) 줄을 모은 목차에서 눌러 그 위치로 이동
//
//  저장 방식은 인물 패널과 같다: 입력은 임시 사본에, 0.6초 멈추면 저장, 다른 노트로 가거나 닫을 때 즉시 저장.
//

import SwiftUI

// MARK: - 패널 뼈대

struct NotePanel: View {

    @EnvironmentObject var session: EditorSession

    var body: some View {
        VStack(spacing: 10) {
            header
            NoteTab()
        }
        .padding(12)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("설정 노트").font(.headline).lineLimit(1).fixedSize()

            Spacer(minLength: 4)

            // 브라우저처럼 이동 기록을 따라 뒤/앞으로
            Button { session.goBackNote() } label: { Image(systemName: "chevron.left") }
                .disabled(!session.canGoBackNote)
                .help("이전에 본 노트 (⌘[)")
            Button { session.goForwardNote() } label: { Image(systemName: "chevron.right") }
                .disabled(!session.canGoForwardNote)
                .help("다음 노트 (⌘])")

            // 최근에 연 노트
            Menu {
                let notes = session.document?.settingNotes ?? []
                let recents = session.recentNoteIDs.compactMap { id in notes.first(where: { $0.id == id }) }
                if recents.isEmpty {
                    Text("최근에 연 노트가 없습니다.")
                } else {
                    ForEach(recents) { note in
                        Button { session.openNote(note.id) } label: {
                            Label(note.title, systemImage: note.kind.symbol)
                        }
                    }
                }
            } label: { Image(systemName: "clock") }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("최근 노트")

            Button { session.showQuickOpen = true } label: { Image(systemName: "magnifyingglass") }
                .help("빠른 열기: 노트·인물 이름으로 바로 이동 (⌘P)")

            Button { session.sidePanel = nil } label: { Image(systemName: "xmark") }
                .help("닫기")
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 노트 목록 + 편집창

private struct NoteTab: View {

    @EnvironmentObject var session: EditorSession

    /// 목록 검색어. 제목·별칭·태그·폴더에서 찾는다.
    @State private var search = ""
    /// nil 이면 모든 종류.
    @State private var kindFilter: NoteKind?
    /// 목록을 어떻게 묶을지. 모든 창이 같은 값을 쓴다.
    @AppStorage("inkwell.noteGrouping") private var grouping = Grouping.kind.rawValue

    private enum Grouping: String { case kind, folder }

    private var groupingMode: Grouping { Grouping(rawValue: grouping) ?? .kind }

    private var filtered: [SettingNote] {
        let notes = session.document?.settingNotes ?? []
        let key = search.trimmingCharacters(in: .whitespaces).lowercased()
        return notes.filter { note in
            (kindFilter == nil || note.kind == kindFilter)
                && (key.isEmpty
                    || note.allTerms.contains { $0.lowercased().contains(key) }
                    || note.tags.contains { $0.lowercased().contains(key) }
                    || note.folder.lowercased().contains(key))
        }
    }

    /// 목록 구역: ("고정") + (종류 또는 폴더별). 빈 구역은 만들지 않는다.
    private var sections: [(title: String, notes: [SettingNote])] {
        let shown = filtered
        var result: [(title: String, notes: [SettingNote])] = []

        let pinned = shown.filter(\.pinned)
        if !pinned.isEmpty { result.append(("📌 고정", pinned)) }

        // 고정된 노트는 위 구역에만 둔다. (같은 노트가 두 번 보이면 혼란스럽다.)
        let rest = shown.filter { !$0.pinned }
        switch groupingMode {
        case .kind:
            for kind in NoteKind.allCases {
                let items = rest.filter { $0.kind == kind }
                if !items.isEmpty { result.append((kind.label, items)) }
            }
        case .folder:
            let folders = Array(Set(rest.map(\.folder).filter { !$0.isEmpty }))
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            for folder in folders {
                result.append(("📁 \(folder)", rest.filter { $0.folder == folder }))
            }
            let loose = rest.filter { $0.folder.isEmpty }
            if !loose.isEmpty { result.append(("폴더 없음", loose)) }
        }
        return result
    }

    var body: some View {
        let all = session.document?.settingNotes ?? []
        let shown = filtered

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                // 종류를 골라 만들면 그 종류의 양식이 본문에 미리 채워진다.
                Menu {
                    ForEach(NoteKind.allCases) { kind in
                        Button { session.addNote(kind: kind) } label: {
                            Label(kind.label, systemImage: kind.symbol)
                        }
                    }
                } label: {
                    Label("노트 추가", systemImage: "plus")
                }
                .fixedSize()

                Spacer()

                Picker("", selection: $grouping) {
                    Text("종류별").tag(Grouping.kind.rawValue)
                    Text("폴더별").tag(Grouping.folder.rawValue)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 110)
                .help("목록을 종류별 또는 폴더별로 묶습니다.")

                Menu {
                    Button("모든 종류") { kindFilter = nil }
                    Divider()
                    ForEach(NoteKind.allCases) { kind in
                        Button(kind.label) { kindFilter = kind }
                    }
                } label: {
                    Image(systemName: kindFilter == nil
                          ? "line.3.horizontal.decrease.circle"
                          : "line.3.horizontal.decrease.circle.fill")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .help(kindFilter.map { "종류 필터: \($0.label)" } ?? "종류 필터")
            }
            .controlSize(.small)

            if all.isEmpty {
                Text("세계관, 연표, 용어집처럼 본문과 따로 적어 둘 설정을 노트로 만들어 보세요.\n종류(장소·조직·세계 규칙…)를 고르면 쓸 항목이 미리 채워집니다.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TextField("제목·별칭·태그·폴더 검색", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)

                List(selection: $session.selectedNoteID) {
                    ForEach(sections, id: \.title) { section in
                        Section(section.title) {
                            ForEach(section.notes) { note in
                                row(note).tag(note.id)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .frame(minHeight: 100, maxHeight: 190)

                if shown.isEmpty {
                    Text("조건에 맞는 노트가 없습니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                if session.centerMode != .chapter {
                    // 같은 노트를 두 곳에서 동시에 편집하면 서로 덮어쓰게 되므로, 가운데에서 편집 중일 땐 패널에 편집창을 두지 않는다.
                    centerActiveHint
                } else if let id = session.selectedNoteID,
                   let note = all.first(where: { $0.id == id }) {
                    VStack(spacing: 6) {
                        HStack {
                            Spacer()
                            Button {
                                session.centerMode = .note
                            } label: {
                                Label("가운데 창에서 크게 편집", systemImage: "arrow.up.left.and.arrow.down.right")
                            }
                            .controlSize(.small)
                            .help("가운데 편집 영역을 노트 편집으로 바꿉니다. (⌥⌘2)")
                        }
                        NoteEditor(note: note, center: false)
                            .id(note.id)
                    }
                } else {
                    Text("목록에서 노트를 고르세요.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    /// 가운데 창이 노트 편집/분할 상태일 때 패널 아래쪽에 보이는 안내.
    private var centerActiveHint: some View {
        VStack(spacing: 8) {
            Image(systemName: "rectangle.center.inset.filled")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("노트는 가운데 창에서 편집 중입니다.")
                .font(.callout)
            Text("여기서는 목록으로 노트를 고르기만 하세요.\n(가운데를 '본문'으로 되돌리면 이 패널에서도 편집할 수 있습니다.)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("가운데를 '본문'으로 되돌리기") { session.centerMode = .chapter }
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ note: SettingNote) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(note.title, systemImage: note.pinned ? "pin.fill" : note.kind.symbol)
                .lineLimit(1)
            if !note.tags.isEmpty {
                Text(note.tags.map { "#" + $0 }.joined(separator: " "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contextMenu {
            Button(note.pinned ? "고정 해제" : "맨 위에 고정") {
                session.setNotePinned(note.id, pinned: !note.pinned)
            }
            Button("메모 앱으로") { session.sendToNotes(.settingNote(note.id)) }
            Divider()
            Button("삭제", role: .destructive) { session.deleteNote(note.id) }
        }
    }
}
