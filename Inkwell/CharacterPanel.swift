//
//  CharacterPanel.swift
//  Inkwell
//
//  오른쪽에 열리는 "인물" 패널. (⇧⌘J)   — 5단계 1.5차에서 설정 노트 패널(NotePanel)과 분리되었다.
//
//   위   제목줄 + 닫기
//   중간 인물 목록(색 점 · 이름 · 이번 챕터 언급 횟수)
//   아래 선택한 인물의 편집창 (이름·별칭·가명·색·하이라이트·메모·백링크·찾기·관계도)
//
//  편집 방식: 입력창은 "임시 사본(draft)"을 고치고, 입력이 0.6초 멈추면 저장한다. (디바운스)
//  다른 인물을 고르거나 패널이 닫힐 때(onDisappear)는 기다리지 않고 즉시 저장한다.
//  → 타이핑할 때마다 파일을 쓰지 않으면서도, 닫는 순간 내용이 사라지는 일이 없다.
//

import SwiftUI

// MARK: - 패널 뼈대

struct CharacterPanel: View {

    @EnvironmentObject var session: EditorSession

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("인물").font(.headline)
                Spacer()
                Button { session.sidePanel = nil } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .help("닫기")
            }

            CharacterTab()
        }
        .padding(12)
    }
}

// MARK: - 인물 탭

private struct CharacterTab: View {

    @EnvironmentObject var session: EditorSession

    var body: some View {
        let characters = session.document?.characters ?? []

        VStack(spacing: 8) {
            HStack {
                Button { session.addCharacter() } label: {
                    Label("인물 추가", systemImage: "plus")
                }
                Button { session.addCharacterFromSelection() } label: {
                    Label("선택한 글을 인물로", systemImage: "text.cursor")
                }
                .help("본문에서 이름을 드래그해 선택한 뒤 누르세요. (⌥⌘J)")
                Spacer()
            }
            .controlSize(.small)

            if characters.isEmpty {
                Text("아직 인물이 없습니다.\n[인물 추가]를 누르거나, 본문에서 이름을 선택해 [선택한 글을 인물로]를 눌러 보세요.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $session.selectedCharacterID) {
                    ForEach(characters) { character in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(CharacterPalette.swatch(character.colorIndex))
                                .frame(width: 10, height: 10)
                                .opacity(character.highlight ? 1 : 0.3)

                            Text(character.name).lineLimit(1)
                            Spacer()

                            // 이 챕터에서 몇 번 나오는지
                            if let n = session.mentionCounts[character.id], n > 0 {
                                Text("\(n)회")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tag(character.id)
                    }
                }
                .listStyle(.plain)
                .frame(minHeight: 110, maxHeight: 190)

                Divider()

                if let id = session.selectedCharacterID,
                   let character = characters.first(where: { $0.id == id }) {
                    // .id(...) : 다른 인물을 고르면 편집창의 @State 를 새로 만들게 한다.
                    CharacterEditor(character: character)
                        .id(character.id)
                } else {
                    Text("목록에서 인물을 고르세요.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

// MARK: - 인물 편집창

private struct CharacterEditor: View {

    @EnvironmentObject var session: EditorSession

    /// 편집용 임시 사본.
    @State private var draft: StoryCharacter
    /// 별칭 입력창의 글자("세진이, 공작님"). 저장할 때 배열로 쪼갠다.
    @State private var aliasText: String
    /// 가명·다른 이름 입력창의 글자.
    @State private var pseudonymText: String
    @State private var saveTask: Task<Void, Never>?
    @State private var showDeleteConfirm = false
    /// 이 인물을 [[링크]] 로 가리키는 노트·다른 인물 메모들. (편집창이 열릴 때 한 번 계산)
    @State private var backlinks: [Backlink] = []

    init(character: StoryCharacter) {
        _draft = State(initialValue: character)
        _aliasText = State(initialValue: character.aliases.joined(separator: ", "))
        _pseudonymText = State(initialValue: character.pseudonyms.joined(separator: ", "))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {

                TextField("이름", text: $draft.name)
                    .textFieldStyle(.roundedBorder)
                    .font(.headline)

                VStack(alignment: .leading, spacing: 2) {
                    TextField("별칭 (쉼표로 구분: 세진이, 공작님)", text: $aliasText)
                        .textFieldStyle(.roundedBorder)
                    Text("본문에서 이 표현들도 같은 인물로 찾습니다.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    TextField("가명·다른 이름 (쉼표로 구분: 루시안, 이안)", text: $pseudonymText)
                        .textFieldStyle(.roundedBorder)
                    Text("신분을 숨길 때 쓰는 이름, 개명 전 이름 등. 별칭과 똑같이 본문에서 찾습니다.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                // 색 고르기
                HStack(spacing: 6) {
                    Text("색").font(.caption).foregroundStyle(.secondary)
                    ForEach(0..<CharacterPalette.count, id: \.self) { index in
                        Circle()
                            .fill(CharacterPalette.swatch(index))
                            .frame(width: 16, height: 16)
                            .overlay(
                                Circle().stroke(Color.primary, lineWidth: draft.colorIndex == index ? 2 : 0)
                                    .padding(-3)
                            )
                            .onTapGesture { draft.colorIndex = index }
                            .help(CharacterPalette.names[index])
                    }
                }
                .padding(.vertical, 2)

                Toggle("본문에서 하이라이트", isOn: $draft.highlight)
                Toggle("한 글자 이름·별칭도 찾기", isOn: $draft.allowShortTerms)
                    .help("켜면 한 글자짜리 이름도 찾지만, 일반 단어에도 많이 걸릴 수 있습니다.")

                Text("메모").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $draft.note)
                    .font(.body)
                    .frame(minHeight: 140)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))
                Text("메모에 [[노트 제목]] 을 적으면 그 노트의 '언급한 곳' 목록에 이 인물이 나타납니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                BacklinkList(title: "이 인물을 언급한 노트·메모", items: backlinks)

                if let n = session.mentionCounts[draft.id] {
                    Text("이번 챕터에서 \(n)회 등장")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Button("프로젝트에서 찾기") {
                        saveNow()
                        session.findInProject(characterID: draft.id)
                    }
                    Button("메모 앱으로") {
                        saveNow()
                        session.sendToNotes(.character(draft.id))
                    }
                    Button("관계도") {
                        saveNow()
                        session.openRelations(focusing: draft.id)
                    }
                    Spacer()
                    Button("삭제", role: .destructive) { showDeleteConfirm = true }
                }
                .controlSize(.small)
            }
        }
        .onAppear { backlinks = session.document?.backlinks(toCharacter: draft.id) ?? [] }
        // 어떤 입력이든 바뀌면 저장을 예약한다.
        .onChange(of: draft) { _, _ in scheduleSave() }
        .onChange(of: aliasText) { _, newValue in
            draft.aliases = CharacterEditor.splitList(newValue)
        }
        .onChange(of: pseudonymText) { _, newValue in
            draft.pseudonyms = CharacterEditor.splitList(newValue)
        }
        .onDisappear {
            // 다른 인물을 골랐거나 패널이 닫힐 때: 기다리지 말고 지금 저장
            saveTask?.cancel()
            session.updateCharacter(draft)
        }
        .confirmationDialog("'\(draft.name)' 인물을 삭제할까요?",
                            isPresented: $showDeleteConfirm,
                            titleVisibility: .visible) {
            Button("삭제", role: .destructive) {
                saveTask?.cancel()
                session.deleteCharacter(draft.id)
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("본문 글은 바뀌지 않고, 인물 정보와 메모만 사라집니다.")
        }
    }

    /// "세진이, 공작님" → ["세진이", "공작님"]. 쉼표(, ，)와 모점(、) 모두 구분자로 인정한다.
    private static func splitList(_ text: String) -> [String] {
        text.split(whereSeparator: { ",，、".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = draft
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            session.updateCharacter(snapshot)
        }
    }

    private func saveNow() {
        saveTask?.cancel()
        session.updateCharacter(draft)
    }
}

// MARK: - 링크 목록 (백링크 / 나가는 링크 공용)

struct BacklinkList: View {

    @EnvironmentObject var session: EditorSession

    let title: String
    let items: [Backlink]

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                ForEach(items) { item in
                    Button { session.openBacklink(item) } label: {
                        Label(item.title, systemImage: icon(for: item))
                            .lineLimit(1)
                    }
                    .buttonStyle(.link)
                    .controlSize(.small)
                }
            }
        }
    }

    private func icon(for item: Backlink) -> String {
        switch item.source {
        case .note:      return "doc.text"
        case .character: return "person"
        }
    }
}

