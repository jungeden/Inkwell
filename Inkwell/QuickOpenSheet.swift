//
//  QuickOpenSheet.swift
//  Inkwell
//
//  빠른 열기 (⌘P). 이름 몇 글자만 치면 설정 노트와 인물을 바로 찾아 이동한다.
//
//   - 검색 대상: 노트 제목·별칭·태그·종류·폴더, 인물 이름·별칭·가명
//   - 글자가 띄엄띄엄 맞아도 찾는다. (예: "마학" → "마법 학원")  점수 계산은 QuickOpen.filter
//   - 검색어를 비워 두면 "최근에 연 노트"가 먼저 나온다.
//   - 조작: ↑↓ 로 고르기 · Return 열기 · Esc 닫기 · 더블클릭도 열기
//

import SwiftUI

struct QuickOpenSheet: View {

    @EnvironmentObject var session: EditorSession
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    /// 목록에서 하이라이트된 항목의 위치.
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    /// 지금 보여 줄 항목들.
    private var results: [QuickOpenItem] {
        guard let doc = session.document else { return [] }
        let all = QuickOpen.items(for: doc)

        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            // 최근 노트를 앞에, 나머지는 노트 → 인물 순으로 가나다순.
            let recentRank = Dictionary(uniqueKeysWithValues: session.recentNoteIDs.enumerated().map { ($1, $0) })
            return all.sorted { a, b in
                let ra = rank(of: a, recentRank), rb = rank(of: b, recentRank)
                if ra != rb { return ra < rb }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
        }
        return QuickOpen.filter(all, query: query)
    }

    /// 정렬 키: 최근 노트(0…) < 그 밖의 노트 < 인물
    private func rank(of item: QuickOpenItem, _ recent: [UUID: Int]) -> Int {
        switch item.kind {
        case .note(let id): return recent[id] ?? 1000
        case .character:    return 2000
        }
    }

    var body: some View {
        let items = results

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("노트·인물 이름으로 바로 이동", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { open(items) }
                    .onKeyPress(.downArrow) { move(1, count: items.count); return .handled }
                    .onKeyPress(.upArrow) { move(-1, count: items.count); return .handled }
                    .onKeyPress(.escape) { dismiss(); return .handled }
            }
            .padding(12)

            Divider()

            if items.isEmpty {
                Text(query.isEmpty ? "노트나 인물이 아직 없습니다." : "'\(query)' 에 맞는 노트·인물이 없습니다.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            row(item, selected: index == highlighted)
                                .id(index)
                                .contentShape(Rectangle())
                                .listRowBackground(
                                    index == highlighted ? Color.accentColor.opacity(0.25) : Color.clear
                                )
                                .onTapGesture(count: 2) { highlighted = index; open(items) }
                                .onTapGesture { highlighted = index }
                        }
                    }
                    .listStyle(.plain)
                    // 방향키로 움직이면 하이라이트가 화면 안에 보이도록 스크롤한다.
                    .onChange(of: highlighted) { _, new in proxy.scrollTo(new, anchor: .center) }
                }
            }

            Divider()
            Text("↑↓ 선택 · Return 열기 · Esc 닫기")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(6)
        }
        .frame(width: 480, height: 400)
        .onAppear { focused = true }
        // 검색어가 바뀌면 맨 위부터 다시 시작한다.
        .onChange(of: query) { _, _ in highlighted = 0 }
    }

    private func row(_ item: QuickOpenItem, selected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.symbol)
                .frame(width: 18)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }

    private func move(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        highlighted = min(max(highlighted + delta, 0), count - 1)
    }

    private func open(_ items: [QuickOpenItem]) {
        guard highlighted >= 0, highlighted < items.count else { return }
        switch items[highlighted].kind {
        case .note(let id):      session.openNote(id)
        case .character(let id): session.openCharacter(id)
        }
        dismiss()
    }
}
