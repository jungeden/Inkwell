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

                if let id = session.selectedNoteID,
                   let note = all.first(where: { $0.id == id }) {
                    NoteEditor(note: note)
                        .id(note.id)
                } else {
                    Text("목록에서 노트를 고르세요.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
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

// MARK: - 설정 노트 편집창

private struct NoteEditor: View {

    @EnvironmentObject var session: EditorSession
    /// 노트 편집기의 서체·크기·색은 "모양 설정"에서 바꾼다.
    @ObservedObject private var appearance = AppearanceSettings.shared

    let note: SettingNote

    private enum Mode { case edit, preview }

    @State private var title: String
    @State private var kind: NoteKind
    /// 태그·별칭 입력창의 글자("세계관, 마법"). 저장할 때 배열로 쪼갠다.
    @State private var tagText: String
    @State private var aliasText: String
    @State private var folder: String
    @State private var bodyText = ""
    @State private var mode: Mode = .edit
    /// 이 노트를 가리키는 노트·인물 메모. (열릴 때와 저장한 뒤에 다시 계산)
    @State private var backlinks: [Backlink] = []
    /// 파일에서 본문을 다 읽었는가. 읽기 전에 저장이 일어나 빈 내용으로 덮어쓰는 사고를 막는다.
    @State private var loaded = false
    @State private var saveTask: Task<Void, Never>?
    @State private var showDeleteConfirm = false
    @State private var showOutline = false
    /// 목차를 눌렀을 때 에디터에 전달하는 이동 위치.
    @State private var jumpTo: NSRange?
    /// 마지막으로 "링크 갱신까지 끝낸" 제목. 제목을 바꾸고 확정할 때 이 값과 비교해 [[링크]] 를 고친다.
    @State private var committedTitle: String
    @FocusState private var titleFocused: Bool

    init(note: SettingNote) {
        self.note = note
        _title = State(initialValue: note.title)
        _kind = State(initialValue: note.kind)
        _tagText = State(initialValue: note.tags.joined(separator: ", "))
        _aliasText = State(initialValue: note.aliases.joined(separator: ", "))
        _folder = State(initialValue: note.folder)
        _committedTitle = State(initialValue: note.title)
    }

    private var theme: NoteTheme { appearance.values.noteTheme }

    // MARK: 화면

    var body: some View {
        // 노트 편집창은 길어질 수 있으니 전체를 스크롤할 수 있게 한다.
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    TextField("제목", text: $title)
                        .textFieldStyle(.roundedBorder)
                        .font(.headline)
                        .focused($titleFocused)
                        .onSubmit { commitTitle() }

                    Button {
                        session.setNotePinned(note.id, pinned: !currentPinned)
                    } label: {
                        Image(systemName: currentPinned ? "pin.fill" : "pin")
                    }
                    .buttonStyle(.borderless)
                    .help(currentPinned ? "고정 해제" : "목록 맨 위에 고정")
                }
                // 제목 입력창에서 벗어나면 이름 변경을 확정한다.
                .onChange(of: titleFocused) { _, focused in if !focused { commitTitle() } }

                HStack(spacing: 6) {
                    Picker("", selection: $kind) {
                        ForEach(NoteKind.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 110)

                    TextField("태그 (쉼표로 구분: 세계관, 마법)", text: $tagText)
                        .textFieldStyle(.roundedBorder)
                }
                .controlSize(.small)

                VStack(alignment: .leading, spacing: 2) {
                    TextField("별칭 (쉼표로 구분) — [[별칭]] 으로도 이 노트를 가리킬 수 있습니다", text: $aliasText)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                }

                HStack(spacing: 6) {
                    TextField("폴더 (비워 두면 없음)", text: $folder)
                        .textFieldStyle(.roundedBorder)
                    Menu {
                        let folders = session.document?.noteFolders ?? []
                        if folders.isEmpty {
                            Text("만들어 둔 폴더가 없습니다.")
                        } else {
                            ForEach(folders, id: \.self) { name in
                                Button(name) { folder = name }
                            }
                        }
                        Divider()
                        Button("폴더 없음") { folder = "" }
                    } label: { Image(systemName: "folder") }
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("기존 폴더에서 고르기")
                }
                .controlSize(.small)

                outlineSection

                Picker("", selection: $mode) {
                    Text("편집").tag(Mode.edit)
                    Text("미리보기").tag(Mode.preview)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                content
                    .frame(minHeight: 260)
                    .background(theme.background.map { Color(nsColor: $0) } ?? Color.clear)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))

                Text(mode == .edit
                     ? "마크다운: # 제목, - 목록, - [ ] 체크박스, | 표 |, ⌘B 굵게, ⌘I 기울임. [[ 를 치면 이름 자동완성, ⌘+클릭으로 [[링크]] 이동."
                     : "체크박스를 눌러 바꿀 수 있고, [[링크]] 는 클릭하면 열립니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                linksSection

                HStack {
                    Button("본문에서 언급된 곳 찾기") {
                        saveNow()
                        session.findInProject(noteID: note.id)
                    }
                    .help("제목과 별칭이 챕터 본문 어디에 나오는지 검색 패널에서 보여 줍니다.")
                    Button("메모 앱으로") {
                        saveNow()
                        session.sendToNotes(.settingNote(note.id))
                    }
                    Spacer()
                    Button("삭제", role: .destructive) { showDeleteConfirm = true }
                }
                .controlSize(.small)
            }
        }
        .onAppear {
            if let doc = session.document {
                bodyText = doc.readNote(note)
            }
            loaded = true
            refreshBacklinks()
        }
        .onChange(of: title) { _, _ in scheduleSave() }
        .onChange(of: kind) { _, _ in scheduleSave() }
        .onChange(of: tagText) { _, _ in scheduleSave() }
        .onChange(of: aliasText) { _, _ in scheduleSave() }
        .onChange(of: folder) { _, _ in scheduleSave() }
        .onChange(of: bodyText) { _, _ in scheduleSave() }
        .onDisappear {
            saveTask?.cancel()
            if loaded {
                saveNow()
                commitTitle()
            }
        }
        .confirmationDialog("'\(title)' 노트를 삭제할까요?",
                            isPresented: $showDeleteConfirm,
                            titleVisibility: .visible) {
            Button("휴지통으로 이동", role: .destructive) {
                saveTask?.cancel()
                loaded = false             // 삭제 직후 onDisappear 가 다시 저장하지 않도록
                session.deleteNote(note.id)
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("노트 파일은 휴지통으로 이동합니다.")
        }
    }

    /// 목록 파일에 저장된 현재 고정 상태. (note 는 열릴 때의 사본이라 최신 값을 문서에서 읽는다.)
    private var currentPinned: Bool {
        session.document?.settingNotes.first(where: { $0.id == note.id })?.pinned ?? note.pinned
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .edit:
            MarkdownNoteEditor(text: $bodyText,
                               linkSignature: linkSignature,
                               resolve: { session.document?.resolveLink($0) ?? .missing($0) },
                               onOpenLink: { target in
                                   saveNow(); commitTitle()
                                   session.openWikiLink(target)
                               },
                               theme: theme,
                               completionProvider: { typed in
                                   session.document?.linkCompletions(matching: typed) ?? []
                               },
                               jumpTo: $jumpTo)
        case .preview:
            MarkdownPreview(text: bodyText,
                            resolve: { session.document?.resolveLink($0) ?? .missing($0) },
                            onToggleCheckbox: { toggleCheckbox(line: $0) },
                            onOpenLink: { target in
                                saveNow(); commitTitle()
                                session.openWikiLink(target)
                            },
                            theme: theme)
        }
    }

    /// 목차: 제목(#) 줄이 2개 이상일 때만 보인다. 누르면 편집 모드로 바꾸고 그 위치로 이동.
    @ViewBuilder
    private var outlineSection: some View {
        let headings = NoteOutline.headings(in: bodyText)
        if headings.count >= 2 {
            DisclosureGroup(isExpanded: $showOutline) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(headings) { h in
                        Button {
                            mode = .edit
                            jumpTo = NSRange(location: h.location, length: 0)
                        } label: {
                            Text(h.title)
                                .lineLimit(1)
                                .font(h.level <= 2 ? .callout.bold() : .callout)
                                .padding(.leading, CGFloat(h.level - 1) * 12)
                        }
                        .buttonStyle(.link)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Label("목차 (\(headings.count))", systemImage: "list.bullet.indent")
                    .font(.caption)
            }
        }
    }

    /// 연결 목록: 이 노트가 가리키는 곳 / 이 노트를 언급한 곳
    @ViewBuilder
    private var linksSection: some View {
        let outgoing = session.document?.outgoingLinks(inBody: bodyText) ?? []

        if !outgoing.isEmpty || !backlinks.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if !outgoing.isEmpty {
                    Text("이 노트가 가리키는 곳").font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(outgoing.enumerated()), id: \.offset) { _, item in
                        Button { saveNow(); commitTitle(); session.openWikiLink(item.label) } label: {
                            switch item.target {
                            case .note:      Label(item.label, systemImage: "doc.text")
                            case .character: Label(item.label, systemImage: "person")
                            case .missing:   Label("\(item.label) (없음 · 눌러서 만들기)", systemImage: "plus.circle")
                                                .foregroundStyle(.orange)
                            }
                        }
                        .buttonStyle(.link)
                        .controlSize(.small)
                    }
                }
                BacklinkList(title: "이 노트를 언급한 곳", items: backlinks)
            }
        }
    }

    // MARK: 도우미

    /// 링크 해석 결과가 달라질 수 있는 상황에서 값이 바뀌는 서명. (노트 제목·별칭, 인물 이름이 바뀌면 서식을 다시 입힌다.)
    private var linkSignature: Int {
        var hasher = Hasher()
        for n in session.document?.settingNotes ?? [] { hasher.combine(n.allTerms) }
        for c in session.document?.characters ?? [] { hasher.combine(c.allTerms) }
        return hasher.finalize()
    }

    private static func splitList(_ text: String, stripHash: Bool = false) -> [String] {
        var trim = CharacterSet.whitespaces
        if stripHash { trim.formUnion(CharacterSet(charactersIn: "#")) }
        return text.split(whereSeparator: { ",，、".contains($0) })
            .map { $0.trimmingCharacters(in: trim) }
            .filter { !$0.isEmpty }
    }

    /// "세계관, #마법" → ["세계관", "마법"]
    private var parsedTags: [String] { Self.splitList(tagText, stripHash: true) }
    private var parsedAliases: [String] { Self.splitList(aliasText) }

    /// 미리보기에서 체크박스를 눌렀을 때 본문의 해당 줄 `[ ]` ↔ `[x]` 를 바꾼다.
    private func toggleCheckbox(line: Int) {
        var lines = bodyText.components(separatedBy: "\n")
        guard line >= 0, line < lines.count else { return }
        let text = lines[line]
        if let range = text.range(of: "[ ]") {
            lines[line] = text.replacingCharacters(in: range, with: "[x]")
        } else if let range = text.range(of: "[x]") ?? text.range(of: "[X]") {
            lines[line] = text.replacingCharacters(in: range, with: "[ ]")
        }
        bodyText = lines.joined(separator: "\n")
    }

    private func refreshBacklinks() {
        backlinks = session.document?.backlinks(toNote: note.id) ?? []
    }

    private func scheduleSave() {
        guard loaded else { return }
        saveTask?.cancel()
        let t = title, b = bodyText, k = kind, tags = parsedTags, al = parsedAliases, f = folder
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            session.saveNote(note.id, title: t, body: b, kind: k, tags: tags, aliases: al, folder: f)
            refreshBacklinks()
        }
    }

    private func saveNow() {
        guard loaded else { return }
        saveTask?.cancel()
        session.saveNote(note.id, title: title, body: bodyText, kind: kind, tags: parsedTags,
                         aliases: parsedAliases, folder: folder)
    }

    /// 제목 변경을 확정한다: 저장한 뒤, 다른 노트·인물 메모의 [[옛 제목]] 을 새 제목으로 고친다.
    /// (글자를 칠 때마다가 아니라 Return / 입력창 벗어남 / 다른 노트로 이동 / 패널 닫힘 때만 한 번.)
    private func commitTitle() {
        guard loaded else { return }
        let newTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newTitle.isEmpty, newTitle != committedTitle else { return }
        saveNow()
        session.renameNoteLinks(noteID: note.id, from: committedTitle, to: newTitle)
        committedTitle = newTitle
    }
}
