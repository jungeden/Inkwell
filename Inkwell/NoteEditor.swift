//
//  NoteEditor.swift
//  Inkwell
//
//  설정 노트 편집창. 두 곳에서 같은 부품을 쓴다. (5단계 1.6차: 오른쪽 패널에서만 쓰던 것을 가운데 창으로도 확장)
//
//   center == false  오른쪽 패널 안의 좁은 편집창 (기존 1.5차와 같은 모양)
//   center == true   가운데 창 편집 — 큰 제목, 넓은 본문, 오른쪽에 "도우미 열"
//                      · 개요      글자 수 / 제목 수 / 링크 수 / 체크박스 진행 / 읽는 시간
//                      · 자동 목차  제목(#) 줄을 계층으로 보여 주고, 눌러서 이동, 지금 읽는 곳 강조, 접기/펴기
//                      · 점검      빈 항목, 값이 빈 줄, 같은 이름의 숫자 불일치, 링크 안 걸린 언급, 없는 링크
//                      · 연결      이 노트가 가리키는 곳 / 이 노트를 언급한 곳
//                    위쪽 도구줄: 편집|미리보기, 스니펫 메뉴, 목차 삽입/갱신, 도우미 열 토글
//
//  같은 노트를 두 군데에서 동시에 편집하지 않도록, 패널의 편집창은 가운데가 "본문" 모드일 때만 나타난다.
//  (NotePanel.swift 의 NoteTab 참고)
//

import SwiftUI

// MARK: - 가운데 창에 들어가는 노트 영역

/// 가운데 탭이 "노트"(또는 분할의 오른쪽 절반)일 때 보이는 영역.
struct NoteCenterPane: View {

    @EnvironmentObject var session: EditorSession

    var body: some View {
        if let id = session.selectedNoteID,
           let note = session.document?.settingNotes.first(where: { $0.id == id }) {
            // .id(note.id) : 다른 노트로 바꾸면 편집창을 새로 만들어 상태가 섞이지 않게 한다.
            NoteEditor(note: note, center: true)
                .id(note.id)
        } else {
            placeholder
        }
    }

    /// 아직 고른 노트가 없을 때: 새로 만들기 / 최근 노트 / 빠른 열기.
    private var placeholder: some View {
        let notes = session.document?.settingNotes ?? []
        let recents: [SettingNote] = session.recentNoteIDs.compactMap { id in
            notes.first(where: { $0.id == id })
        }

        return VStack(spacing: 14) {
            Image(systemName: "note.text")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("편집할 설정 노트를 고르세요")
                .font(.title3)

            HStack(spacing: 10) {
                Menu {
                    ForEach(NoteKind.allCases) { kind in
                        Button { session.addNote(kind: kind) } label: {
                            Label(kind.label, systemImage: kind.symbol)
                        }
                    }
                } label: {
                    Label("새 노트", systemImage: "plus")
                }
                .fixedSize()

                Button { session.showQuickOpen = true } label: {
                    Label("빠른 열기 (⌘P)", systemImage: "magnifyingglass")
                }
            }

            if !recents.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("최근에 연 노트").font(.caption).foregroundStyle(.secondary)
                    ForEach(recents.prefix(6)) { note in
                        Button { session.openNote(note.id) } label: {
                            Label(note.title, systemImage: note.kind.symbol)
                        }
                        .buttonStyle(.link)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

// MARK: - 설정 노트 편집창

struct NoteEditor: View {

    @EnvironmentObject var session: EditorSession
    /// 노트 편집기의 서체·크기·색은 "모양 설정"에서 바꾼다.
    @ObservedObject private var appearance = AppearanceSettings.shared

    let note: SettingNote
    /// true 면 가운데 창 배치, false 면 오른쪽 패널 배치.
    let center: Bool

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

    // ---- 가운데 창 전용 상태 ----
    /// 스니펫 메뉴에서 고른 글. 에디터가 커서 자리에 넣고 nil 로 비운다.
    @State private var insertRequest: String?
    /// 현재 선택 범위. (커서 위치 = location, 선택한 글 = 스니펫 저장에 사용)
    @State private var selection = NSRange(location: 0, length: 0)
    /// 접어 둔 목차 항목의 id. (제목 순서 번호)
    @State private var collapsed: Set<Int> = []
    /// 점검 결과.
    @State private var issues: [NoteIssue] = []
    @State private var lintTask: Task<Void, Never>?
    /// 스니펫 저장 입력창
    @State private var showSaveSnippet = false
    @State private var snippetLabel = ""
    /// 스니펫 메뉴를 다시 그리기 위한 값. (내 스니펫을 저장/삭제하면 올린다)
    @State private var snippetTick = 0
    @AppStorage("inkwell.noteCenterSide") private var showSide = true
    @AppStorage("inkwell.noteCenterMeta") private var showMeta = false

    init(note: SettingNote, center: Bool) {
        self.note = note
        self.center = center
        _title = State(initialValue: note.title)
        _kind = State(initialValue: note.kind)
        _tagText = State(initialValue: note.tags.joined(separator: ", "))
        _aliasText = State(initialValue: note.aliases.joined(separator: ", "))
        _folder = State(initialValue: note.folder)
        _committedTitle = State(initialValue: note.title)
    }

    private var theme: NoteTheme { appearance.values.noteTheme }

    // MARK: 화면 (공통 껍데기)

    var body: some View {
        Group {
            if center {
                centerBody
            } else {
                panelBody
            }
        }
        .onAppear {
            if let doc = session.document {
                bodyText = doc.readNote(note)
            }
            loaded = true
            refreshBacklinks()
            scheduleLint(immediately: true)
        }
        .onChange(of: title) { _, _ in scheduleSave() }
        .onChange(of: kind) { _, _ in scheduleSave() }
        .onChange(of: tagText) { _, _ in scheduleSave() }
        .onChange(of: aliasText) { _, _ in scheduleSave() }
        .onChange(of: folder) { _, _ in scheduleSave() }
        .onChange(of: bodyText) { _, _ in
            scheduleSave()
            scheduleLint(immediately: false)
        }
        .onChange(of: linkSignature) { _, _ in scheduleLint(immediately: false) }
        .onDisappear {
            saveTask?.cancel()
            lintTask?.cancel()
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
        .alert("내 스니펫으로 저장", isPresented: $showSaveSnippet) {
            TextField("이름 (예: 마법 체계)", text: $snippetLabel)
            Button("저장") { saveSelectionAsSnippet() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("선택한 글을 `/이름` 으로 불러 쓸 수 있게 저장합니다. 모든 프로젝트에서 쓸 수 있습니다.")
        }
    }

    // MARK: 오른쪽 패널 배치 (1.5차와 동일)

    private var panelBody: some View {
        // 노트 편집창은 길어질 수 있으니 전체를 스크롤할 수 있게 한다.
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    TextField("제목", text: $title)
                        .textFieldStyle(.roundedBorder)
                        .font(.headline)
                        .focused($titleFocused)
                        .onSubmit { commitTitle() }

                    pinButton
                }
                // 제목 입력창에서 벗어나면 이름 변경을 확정한다.
                .onChange(of: titleFocused) { _, focused in if !focused { commitTitle() } }

                HStack(spacing: 6) {
                    kindPicker
                    TextField("태그 (쉼표로 구분: 세계관, 마법)", text: $tagText)
                        .textFieldStyle(.roundedBorder)
                }
                .controlSize(.small)

                TextField("별칭 (쉼표로 구분) — [[별칭]] 으로도 이 노트를 가리킬 수 있습니다", text: $aliasText)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)

                folderRow
                    .controlSize(.small)

                outlineSection

                modePicker

                content
                    .frame(minHeight: 260)
                    .background(theme.background.map { Color(nsColor: $0) } ?? Color.clear)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))

                Text(hintText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                linksSection

                actionRow
                    .controlSize(.small)
            }
        }
    }

    // MARK: 가운데 창 배치

    private var centerBody: some View {
        HStack(spacing: 0) {
            mainColumn
            if showSide {
                Divider()
                sideColumn
                    .frame(width: 270)
            }
        }
    }

    /// 왼쪽(넓은) 열: 제목 · 속성 · 도구줄 · 본문
    private var mainColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("제목", text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 26, weight: .bold))
                    .focused($titleFocused)
                    .onSubmit { commitTitle() }
                pinButton
            }
            .onChange(of: titleFocused) { _, focused in if !focused { commitTitle() } }

            DisclosureGroup(isExpanded: $showMeta) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        kindPicker
                        TextField("태그 (쉼표로 구분)", text: $tagText)
                            .textFieldStyle(.roundedBorder)
                    }
                    TextField("별칭 (쉼표로 구분) — [[별칭]] 으로도 이 노트를 가리킬 수 있습니다", text: $aliasText)
                        .textFieldStyle(.roundedBorder)
                    folderRow
                }
                .controlSize(.small)
                .padding(.top, 4)
            } label: {
                metaSummary
            }

            toolbarRow

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.background.map { Color(nsColor: $0) } ?? Color.clear)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))

            Text(hintText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 속성 접힘 줄의 요약: "장소 · #태그 · 📁폴더"
    private var metaSummary: some View {
        var parts: [String] = [kind.label]
        let tags = parsedTags
        if !tags.isEmpty { parts.append(tags.map { "#" + $0 }.joined(separator: " ")) }
        if !folder.isEmpty { parts.append("📁 " + folder) }
        let aliases = parsedAliases
        if !aliases.isEmpty { parts.append("별칭 \(aliases.count)") }
        return Text(parts.joined(separator: " · "))
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    /// 도구줄: 편집|미리보기 · 스니펫 · 목차 삽입 · 도우미 열 토글
    private var toolbarRow: some View {
        HStack(spacing: 10) {
            modePicker
                .frame(width: 150)

            snippetMenu

            Button {
                bodyText = NoteOutline.applyTOC(to: bodyText)
            } label: {
                Label("목차 삽입", systemImage: "list.bullet.indent")
            }
            .help("본문에 목차를 넣습니다. 이미 있으면 최신 제목으로 갱신합니다. (<!-- toc --> 표시 사이)")
            .disabled(NoteOutline.headings(in: NoteOutline.removingTOC(from: bodyText)).isEmpty)

            Spacer()

            Button {
                showSide.toggle()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .help(showSide ? "도우미 열 숨기기" : "도우미 열 보이기 (개요·목차·점검)")
        }
        .controlSize(.small)
    }

    /// 스니펫 메뉴. `/` 를 쳐서 부르는 것과 같은 목록.
    private var snippetMenu: some View {
        Menu {
            let custom = NoteSnippets.custom()
            Section("내장") {
                ForEach(NoteSnippets.builtIn) { snippet in
                    Button(snippet.label) { insert(snippet) }
                }
            }
            if !custom.isEmpty {
                Section("내 스니펫") {
                    ForEach(custom) { snippet in
                        Button(snippet.label) { insert(snippet) }
                    }
                }
            }
            Divider()
            Button("선택한 글을 내 스니펫으로 저장…") {
                snippetLabel = ""
                showSaveSnippet = true
            }
            .disabled(selection.length == 0)
            if !custom.isEmpty {
                Menu("내 스니펫 지우기") {
                    ForEach(custom) { snippet in
                        Button(snippet.label, role: .destructive) {
                            NoteSnippets.deleteCustom(id: snippet.id)
                            snippetTick += 1
                        }
                    }
                }
            }
        } label: {
            Label("스니펫", systemImage: "text.badge.plus")
        }
        .id(snippetTick)
        .fixedSize()
        .help("자주 쓰는 블록을 커서 자리에 넣습니다. 본문에서 줄 맨 앞에 / 를 쳐도 됩니다.")
    }

    // MARK: 도우미 열

    private var sideColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                overviewSection
                tocSection
                lintSection
                linksSection
                actionRow
                    .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sideTitle(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.bold())
            .foregroundStyle(.secondary)
    }

    // ---- 개요 ----

    private var overviewSection: some View {
        let o = NoteOutline.overview(of: bodyText)
        return VStack(alignment: .leading, spacing: 4) {
            sideTitle("개요", symbol: "chart.bar.doc.horizontal")
            Text("\(o.characters.formatted())자 · 읽는 데 약 \(o.readingMinutes)분")
                .font(.callout)
            Text("제목 \(o.headings)개 · 링크 \(o.links)개")
                .font(.caption)
                .foregroundStyle(.secondary)
            if o.checkboxesTotal > 0 {
                ProgressView(value: Double(o.checkboxesDone), total: Double(o.checkboxesTotal))
                    .controlSize(.small)
                Text("체크박스 \(o.checkboxesDone)/\(o.checkboxesTotal)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // ---- 자동 목차 ----

    /// 접힌 항목 아래의 제목은 숨긴 목록.
    private func visibleHeadings(_ all: [NoteOutline.Heading]) -> [NoteOutline.Heading] {
        var result: [NoteOutline.Heading] = []
        var skipLevel: Int?
        for h in all {
            if let s = skipLevel {
                if h.level > s { continue }
                skipLevel = nil
            }
            result.append(h)
            if collapsed.contains(h.id) { skipLevel = h.level }
        }
        return result
    }

    private var tocSection: some View {
        let all = NoteOutline.headings(in: bodyText)
        let shown = visibleHeadings(all)
        let currentID: Int? = all.last(where: { $0.location <= selection.location })?.id
        let topLevel = all.map { $0.level }.min() ?? 1

        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                sideTitle("목차", symbol: "list.bullet.indent")
                Spacer()
                if all.count >= 3 {
                    Button("모두 접기") {
                        // 자식이 있는 항목만 접는다.
                        var set = Set<Int>()
                        for (i, h) in all.enumerated() where i + 1 < all.count && all[i + 1].level > h.level {
                            set.insert(h.id)
                        }
                        collapsed = set
                    }
                    Button("펴기") { collapsed = [] }
                }
            }
            .font(.caption2)
            .buttonStyle(.link)

            if all.isEmpty {
                Text("본문에 # 제목을 쓰면 여기에 자동으로 목차가 만들어집니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(shown) { h in
                    tocRow(h, all: all, current: currentID == h.id, topLevel: topLevel)
                }
            }
        }
    }

    private func tocRow(_ h: NoteOutline.Heading, all: [NoteOutline.Heading],
                        current: Bool, topLevel: Int) -> some View {
        let index = all.firstIndex(where: { $0.id == h.id }) ?? 0
        let hasChildren = index + 1 < all.count && all[index + 1].level > h.level
        let isCollapsed = collapsed.contains(h.id)

        return HStack(spacing: 2) {
            // 접기/펴기 화살표 (자식이 없으면 자리만 차지)
            Button {
                if isCollapsed { collapsed.remove(h.id) } else { collapsed.insert(h.id) }
            } label: {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 12)
            }
            .buttonStyle(.plain)
            .opacity(hasChildren ? 1 : 0)
            .disabled(!hasChildren)

            Button {
                mode = .edit
                jumpTo = NSRange(location: h.location, length: 0)
            } label: {
                Text(h.title)
                    .lineLimit(1)
                    .font(h.level <= topLevel + 1 ? .callout.bold() : .callout)
                    .foregroundStyle(current ? Color.accentColor : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, CGFloat(max(0, h.level - topLevel)) * 12)
        .padding(.vertical, 1)
        .background(current ? Color.accentColor.opacity(0.12) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    // ---- 점검 ----

    private var lintSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                sideTitle("점검 (\(issues.count))", symbol: "checkmark.shield")
                Spacer()
                Button {
                    scheduleLint(immediately: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help("다시 점검")
            }

            if issues.isEmpty {
                Text("지금은 눈에 띄는 문제가 없습니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                let linkCount = issues.filter { issue in
                    if case .link? = issue.fix { return true }
                    return false
                }.count
                if linkCount >= 2 {
                    Button("링크 안 걸린 언급 \(linkCount)곳 모두 링크로") { applyAllLinkFixes() }
                        .controlSize(.small)
                        .help("각 이름이 처음 나온 곳만 [[링크]] 로 바꿉니다.")
                }

                ForEach(Array(issues.prefix(30))) { issue in
                    issueRow(issue)
                }
                if issues.count > 30 {
                    Text("… 외 \(issues.count - 30)개")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("점검은 후보를 알려 줄 뿐입니다. 의도한 내용이면 무시해도 됩니다.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func issueRow(_ issue: NoteIssue) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                mode = .edit
                jumpTo = NSRange(location: issue.location, length: 0)
            } label: {
                Label(issue.message, systemImage: issue.kind.symbol)
                    .font(.caption)
                    .foregroundStyle(issue.kind == .numberMismatch || issue.kind == .brokenLink ? Color.orange : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)

            if let fix = issue.fix {
                switch fix {
                case .link(let range, let matched, let target):
                    Button("[[\(target)]] 로 링크") {
                        if let changed = NoteLint.applyLink(to: bodyText, range: range, matched: matched, target: target) {
                            bodyText = changed
                        }
                    }
                    .font(.caption2)
                    .buttonStyle(.link)
                case .createNote(let name):
                    Button("'\(name)' 노트 만들기") {
                        saveNow()
                        session.openWikiLink(name)
                    }
                    .font(.caption2)
                    .buttonStyle(.link)
                }
            }
        }
        .padding(6)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private func applyAllLinkFixes() {
        let result = NoteLint.applyAllLinks(to: bodyText, issues: issues)
        if result.count > 0 { bodyText = result.body }
    }

    // MARK: 공통 부품

    private var pinButton: some View {
        Button {
            session.setNotePinned(note.id, pinned: !currentPinned)
        } label: {
            Image(systemName: currentPinned ? "pin.fill" : "pin")
        }
        .buttonStyle(.borderless)
        .help(currentPinned ? "고정 해제" : "목록 맨 위에 고정")
    }

    private var kindPicker: some View {
        Picker("", selection: $kind) {
            ForEach(NoteKind.allCases) { Text($0.label).tag($0) }
        }
        .labelsHidden()
        .frame(width: 110)
    }

    private var folderRow: some View {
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
    }

    private var modePicker: some View {
        Picker("", selection: $mode) {
            Text("편집").tag(Mode.edit)
            Text("미리보기").tag(Mode.preview)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var hintText: String {
        if mode == .edit {
            return "마크다운: # 제목, - 목록, - [ ] 체크박스, | 표 |, ⌘B 굵게, ⌘I 기울임. [[ 이름 자동완성, / 스니펫, ⌘+클릭으로 [[링크]] 이동."
        }
        return "체크박스를 눌러 바꿀 수 있고, [[링크]] 는 클릭하면 열립니다."
    }

    private var actionRow: some View {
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
                               jumpTo: $jumpTo,
                               onSelection: { range in selection = range },
                               insertRequest: $insertRequest)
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

    /// (패널 배치용) 목차: 제목(#) 줄이 2개 이상일 때만 보인다. 누르면 편집 모드로 바꾸고 그 위치로 이동.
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

    /// 스니펫을 커서 자리에 넣는다. (편집 모드로 바꾼 뒤 에디터에 요청)
    private func insert(_ snippet: NoteSnippet) {
        mode = .edit
        insertRequest = snippet.body
    }

    /// 선택한 글을 내 스니펫으로 저장한다.
    private func saveSelectionAsSnippet() {
        let name = snippetLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let ns = bodyText as NSString
        guard !name.isEmpty,
              selection.length > 0,
              selection.location + selection.length <= ns.length else { return }
        NoteSnippets.saveCustom(label: name, body: ns.substring(with: selection))
        snippetTick += 1
    }

    /// 점검을 다시 돌린다. 글자를 칠 때마다 돌면 낭비라서 멈춘 뒤 0.8초에 한 번.
    private func scheduleLint(immediately: Bool) {
        guard center, loaded || immediately else { return }
        lintTask?.cancel()
        lintTask = Task { @MainActor in
            if !immediately {
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
            guard !Task.isCancelled, let doc = session.document else { return }
            issues = NoteLint.check(body: bodyText, selfID: note.id, doc: doc)
        }
    }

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
