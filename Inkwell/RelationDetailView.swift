//
//  RelationDetailView.swift
//  Inkwell
//
//  "관계 세부 설정" 별도 창의 내용. (EditorSession.openRelationDetail 이 NSWindow 에 담아 연다.)
//
//  오른쪽 패널(RelationPanel)에서 고른 인물/관계를 여기서 자세히 편집한다.
//   1) 선택 항목     관계: 종류·이름표·방향·유효 기간·메모·삭제 / 인물: 관계 추가·목록
//   2) 관계 종류 관리  종류 추가·이름/색/점선 수정·삭제(쓰던 관계는 다른 종류로 옮김)·기본값 복원
//   3) 공동 등장 제안  같은 문단에 자주 함께 나오는데 관계가 없는 인물 쌍
//
//  선택·시점 상태는 session.relationView 를 패널과 공유하므로, 패널에서 다른 항목을 누르면 이 창도 따라 바뀐다.
//

import SwiftUI
import AppKit

struct RelationDetailView: View {
    @EnvironmentObject var session: EditorSession
    var body: some View {
        RelationDetailContent(rv: session.relationView)
    }
}

private struct RelationDetailContent: View {

    @EnvironmentObject var session: EditorSession
    @ObservedObject var rv: RelationViewState

    // 공동 등장 제안
    @State private var suggestions: [PairSuggestion] = []
    @State private var hasSuggested = false
    @State private var isSuggesting = false

    // 종류 삭제 확인
    @State private var kindPendingDelete: RelationKind?

    private var doc: ProjectDocument? { session.document }
    private var timeline: [TimelineChapter] { doc?.timelineChapters ?? [] }
    private var currentTimeIndex: Int { rv.clampedTimeIndex(count: timeline.count) }

    private func name(of id: UUID) -> String {
        doc?.characters.first(where: { $0.id == id })?.name ?? "(삭제된 인물)"
    }

    private func relation(_ id: UUID) -> CharacterRelation? {
        doc?.relations.first(where: { $0.id == id })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("선택한 항목") {
                    VStack(alignment: .leading, spacing: 10) {
                        if let id = rv.selectedRelation, let rel = relation(id) {
                            relationEditor(rel)
                        } else if let id = rv.selectedNode,
                                  let character = doc?.characters.first(where: { $0.id == id }) {
                            nodePanel(character)
                        } else {
                            Text("오른쪽 패널의 관계도에서 인물(노드)이나 관계(선)를 누르면 여기에서 자세히 편집할 수 있습니다.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }

                GroupBox("관계 종류 관리") {
                    kindsManager
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }

                GroupBox("공동 등장 제안") {
                    VStack(alignment: .leading, spacing: 8) {
                        suggestionSection
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }
            }
            .padding(14)
        }
        .frame(minWidth: 400, minHeight: 420)
        .confirmationDialog(
            "'\(kindPendingDelete?.label ?? "")' 종류를 삭제할까요?",
            isPresented: Binding(get: { kindPendingDelete != nil }, set: { if !$0 { kindPendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let kind = kindPendingDelete { session.deleteRelationKind(kind.id) }
                kindPendingDelete = nil
            }
            Button("취소", role: .cancel) { kindPendingDelete = nil }
        } message: {
            let n = kindPendingDelete.map { doc?.relationCount(ofKind: $0.id) ?? 0 } ?? 0
            Text(n > 0 ? "이 종류를 쓰는 관계 \(n)개는 '기타'로 옮겨집니다." : "이 종류를 쓰는 관계는 없습니다.")
        }
    }

    // MARK: 관계 종류 관리

    @ViewBuilder
    private var kindsManager: some View {
        Text("관계에 붙일 종류를 직접 만들고 고칠 수 있습니다. 색과 점선은 관계도의 선에 그대로 쓰입니다.")
            .font(.caption).foregroundStyle(.secondary)

        ForEach(doc?.relationKinds ?? []) { kind in
            KindRow(kind: kind,
                    usage: doc?.relationCount(ofKind: kind.id) ?? 0,
                    canDelete: (doc?.relationKinds.count ?? 0) > 1,
                    onChange: { session.updateRelationKind($0) },
                    onDelete: {
                        // 쓰는 관계가 없으면 바로 지우고, 있으면 확인을 받는다.
                        if (doc?.relationCount(ofKind: kind.id) ?? 0) == 0 {
                            session.deleteRelationKind(kind.id)
                        } else {
                            kindPendingDelete = kind
                        }
                    })
        }

        HStack {
            Button { session.addRelationKind() } label: { Label("종류 추가", systemImage: "plus") }
            Spacer()
            Button("기본 종류로 되돌리기") { session.resetRelationKinds() }
                .help("가족·연인·친구… 기본 8종류로 되돌립니다. 직접 만든 종류를 쓰던 관계는 '기타'로 옮겨집니다.")
        }
        .controlSize(.small)
    }

    // 선택한 인물

    @ViewBuilder
    private func nodePanel(_ character: StoryCharacter) -> some View {
        let related = (doc?.relations ?? []).filter { $0.involves(character.id) }
        let others = (doc?.characters ?? []).filter { $0.id != character.id }

        HStack {
            Circle().fill(CharacterPalette.swatch(character.colorIndex)).frame(width: 12, height: 12)
            Text(character.name).font(.headline)
            Spacer()
            Button("인물 편집") {
                session.openStory(characterID: character.id)
            }
            .controlSize(.small)
        }

        Menu {
            ForEach(others) { other in
                Button(other.name) { addRelation(character.id, other.id) }
            }
        } label: {
            Label("다른 인물과 관계 추가", systemImage: "link.badge.plus")
        }
        .fixedSize()

        Text("관계 \(related.count)개").font(.subheadline).foregroundStyle(.secondary)

        ForEach(related) { rel in
            let otherID = rel.fromID == character.id ? rel.toID : rel.fromID
            Button {
                rv.select(relation: rel.id)
            } label: {
                HStack(spacing: 6) {
                    Rectangle().fill((doc?.relationKind(for: rel.kind).color) ?? .gray).frame(width: 14, height: 3)
                    Text(name(of: otherID))
                    if !rel.label.isEmpty { Text("· \(rel.label)").foregroundStyle(.secondary) }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // 선택한 관계

    @ViewBuilder
    private func relationEditor(_ rel: CharacterRelation) -> some View {
        HStack {
            Text("\(name(of: rel.fromID)) \(rel.directed ? "→" : "—") \(name(of: rel.toID))")
                .font(.headline)
            Spacer()
        }

        Picker("종류", selection: field(rel, \.kind)) {
            ForEach(doc?.relationKinds ?? []) { Text($0.label).tag($0.id) }
        }

        TextField("이름표 (예: 몰래 흠모함, 스승)", text: field(rel, \.label))
            .textFieldStyle(.roundedBorder)

        HStack {
            Toggle("방향 있음 (화살표)", isOn: field(rel, \.directed))
            Spacer()
            Button("방향 바꾸기") {
                var swapped = rel
                swapped.fromID = rel.toID
                swapped.toID = rel.fromID
                session.updateRelation(swapped)
            }
            .controlSize(.small)
        }

        // 유효 기간 (시점 슬라이더가 쓰는 값)
        VStack(alignment: .leading, spacing: 6) {
            Text("유효 기간").font(.subheadline).foregroundStyle(.secondary)
            chapterPicker("시작", selection: field(rel, \.startChapterID), nilLabel: "처음부터")
            chapterPicker("종료", selection: field(rel, \.endChapterID), nilLabel: "끝까지")

            if rv.timeEnabled && timeline.count >= 2 {
                let here = timeline[currentTimeIndex].id
                HStack {
                    Button("여기서 시작") { var r = rel; r.startChapterID = here; session.updateRelation(r) }
                    Button("여기서 끝") { var r = rel; r.endChapterID = here; session.updateRelation(r) }
                }
                .controlSize(.small)
                .help("지금 슬라이더가 가리키는 챕터를 시작/종료로 지정합니다.")
            }
        }

        Text("메모").font(.subheadline).foregroundStyle(.secondary)
        TextEditor(text: field(rel, \.note))
            .font(.body)
            .frame(height: 90)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))

        Button("관계 삭제", role: .destructive) {
            rv.clearSelection()
            session.deleteRelation(rel.id)
        }
        .controlSize(.small)
    }

    private func chapterPicker(_ title: String, selection: Binding<UUID?>, nilLabel: String) -> some View {
        Picker(title, selection: selection) {
            Text(nilLabel).tag(UUID?.none)
            ForEach(timeline) { chapter in
                Text(chapter.volumeTitle.isEmpty ? chapter.title : "\(chapter.volumeTitle) · \(chapter.title)")
                    .tag(Optional(chapter.id))
            }
        }
    }

    /// 관계의 한 필드를 편집하는 바인딩. 값이 바뀌면 바로 저장한다. (relations.json 은 작은 파일이다.)
    private func field<T>(_ rel: CharacterRelation, _ keyPath: WritableKeyPath<CharacterRelation, T>) -> Binding<T> {
        Binding(
            get: { (relation(rel.id) ?? rel)[keyPath: keyPath] },
            set: { newValue in
                var updated = relation(rel.id) ?? rel
                updated[keyPath: keyPath] = newValue
                session.updateRelation(updated)
            }
        )
    }

    private func addRelation(_ a: UUID, _ b: UUID) {
        if let id = session.addRelation(from: a, to: b) {
            rv.select(relation: id)
        }
    }

    // MARK: 공동 등장 제안

    @ViewBuilder
    private var suggestionSection: some View {
        Text("공동 등장 제안").font(.subheadline.bold())
        Text("본문에서 같은 문단에 자주 함께 나오는데 아직 관계가 없는 인물 쌍을 찾아 줍니다. 관계의 종류는 직접 정하세요.")
            .font(.caption).foregroundStyle(.secondary)

        Button { findSuggestions() } label: {
            Label(isSuggesting ? "찾는 중…" : "본문에서 찾기", systemImage: "text.magnifyingglass")
        }
        .disabled(isSuggesting)
        .controlSize(.small)

        if hasSuggested && suggestions.isEmpty && !isSuggesting {
            Text("제안할 쌍이 없습니다. (같은 문단에 3번 이상 함께 나온 쌍만 보여 줍니다.)")
                .font(.caption).foregroundStyle(.secondary)
        }

        ForEach(suggestions) { s in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(name(of: s.a)) · \(name(of: s.b))")
                    Text("같은 문단 \(s.paragraphs)곳 · \(s.chapters)개 챕터")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("추가") {
                    if let id = session.addRelation(from: s.a, to: s.b) {
                        suggestions.removeAll { $0.id == s.id }
                        rv.select(relation: id)
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private func findSuggestions() {
        guard let doc, !isSuggesting else { return }

        // 파일 읽기는 메인에서, 계산은 읽어 온 값으로 백그라운드에서.
        let chapters = doc.chapterTexts()
        let specs = doc.characters.map { CharacterSpec($0) }
        let existing = Set(doc.relations.map { RelationSuggester.pairKey($0.fromID, $0.toID) })

        isSuggesting = true
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) {
                RelationSuggester.suggest(chapters: chapters, specs: specs, existingPairs: existing)
            }.value
            suggestions = result
            hasSuggested = true
            isSuggesting = false
        }
    }

}

// MARK: - 종류 한 줄 (이름 · 색 · 점선 · 삭제)

/// 이름은 입력이 끝났을 때(엔터/포커스 이동), 색·점선은 바꾸는 즉시 저장한다.
private struct KindRow: View {

    let kind: RelationKind
    let usage: Int
    let canDelete: Bool
    let onChange: (RelationKind) -> Void
    let onDelete: () -> Void

    @State private var label: String
    @FocusState private var focused: Bool

    init(kind: RelationKind, usage: Int, canDelete: Bool,
         onChange: @escaping (RelationKind) -> Void, onDelete: @escaping () -> Void) {
        self.kind = kind
        self.usage = usage
        self.canDelete = canDelete
        self.onChange = onChange
        self.onDelete = onDelete
        _label = State(initialValue: kind.label)
    }

    var body: some View {
        HStack(spacing: 8) {
            ColorPicker("", selection: Binding(
                get: { kind.color },
                set: { var k = kind; k.colorHex = $0.hexString; onChange(k) }
            ), supportsOpacity: false)
            .labelsHidden()

            TextField("종류 이름", text: $label)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(commitLabel)
                // 입력창을 벗어날 때도 저장한다. (글자마다 저장하지 않으므로 한글 조합 중에도 안전하다.)
                .onChange(of: focused) { _, isFocused in if !isFocused { commitLabel() } }

            Toggle("점선", isOn: Binding(
                get: { kind.isDashed },
                set: { var k = kind; k.isDashed = $0; onChange(k) }
            ))
            .toggleStyle(.checkbox)
            .fixedSize()

            Text("\(usage)").font(.caption).foregroundStyle(.secondary)
                .frame(minWidth: 18).help("이 종류를 쓰는 관계 수")

            Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .disabled(!canDelete)
                .help(canDelete ? "종류 삭제" : "종류는 최소 한 개 남아 있어야 합니다.")
        }
        .controlSize(.small)
        // 다른 곳(예: 되돌리기)에서 이름이 바뀌면 입력창도 따라간다.
        .onChange(of: kind.label) { _, new in if new != label { label = new } }
    }

    private func commitLabel() {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != kind.label else { return }
        var k = kind; k.label = trimmed
        onChange(k)
    }
}
