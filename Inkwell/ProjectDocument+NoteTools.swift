//
//  ProjectDocument+NoteTools.swift
//  Inkwell
//
//  설정 노트 편의 기능의 "두뇌" (5단계 1.5차). 화면과 무관한 순수 처리만 모았다.
//
//   renameLinks      노트 제목을 바꿨을 때 다른 노트·인물 메모의 [[옛 제목]] 을 새 제목으로 고친다.
//   mentionPattern   "본문에서 언급된 곳 찾기" 용 정규식 (제목 + 별칭)
//   noteFolders      지금 쓰이는 폴더 이름들 (편집창의 폴더 메뉴)
//   QuickOpen        ⌘P 빠른 열기의 후보 목록과 퍼지 점수 계산
//

import Foundation

extension ProjectDocument {

    // MARK: 이름 변경 시 링크 자동 갱신

    /// `[[옛 제목]]` / `[[옛 제목|표시 이름]]` 을 `[[새 제목]]` / `[[새 제목|표시 이름]]` 으로 고친다.
    /// 대상은 "다른 노트의 본문"과 "인물 메모". 고친 곳(문서) 수를 돌려준다.
    ///
    /// 건너뛰는 경우
    ///  - 옛 제목이나 새 제목이 비었거나 같을 때 (대소문자만 다르면 고친다)
    ///  - 옛 제목을 가진 노트·인물이 아직 따로 있을 때 — 그 링크는 다른 대상을 가리키고 있을 수 있으므로 건드리지 않는다.
    ///  - 새 제목에 링크를 깨뜨리는 글자( [ ] | 줄바꿈 )가 있을 때
    @discardableResult
    func renameLinks(from oldTitle: String, to newTitle: String, excluding noteID: UUID) throws -> Int {
        let old = oldTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !old.isEmpty, !new.isEmpty, old != new else { return 0 }
        guard !new.contains(where: { "[]|\n".contains($0) }) else { return 0 }

        // 옛 이름이 다른 노트의 제목/별칭이나 인물의 이름으로 아직 남아 있으면 모호하므로 건드리지 않는다.
        let key = old.lowercased()
        let stillTaken = settingNotes.contains { $0.id != noteID && $0.allTerms.contains { $0.lowercased() == key } }
            || characters.contains { $0.allTerms.contains { $0.lowercased() == key } }
        guard !stillTaken else { return 0 }

        var changed = 0

        // 1) 다른 노트 본문
        for note in settingNotes where note.id != noteID {
            let body = readNote(note)
            let fixed = Self.rewriteLinks(in: body, from: old, to: new)
            if fixed != body {
                try fixed.write(to: noteURL(note), atomically: true, encoding: .utf8)
                changed += 1
            }
        }

        // 2) 인물 메모
        var charactersChanged = false
        var updatedCharacters = characters
        for i in updatedCharacters.indices {
            let fixed = Self.rewriteLinks(in: updatedCharacters[i].note, from: old, to: new)
            if fixed != updatedCharacters[i].note {
                updatedCharacters[i].note = fixed
                charactersChanged = true
                changed += 1
            }
        }
        if charactersChanged {
            let backup = characters
            characters = updatedCharacters
            do { try saveCharacters() } catch { characters = backup; throw error }
        }
        return changed
    }

    /// 본문 하나에서 링크 대상을 바꾼다. (순수 함수 — 테스트하기 쉽다.)
    static func rewriteLinks(in body: String, from old: String, to new: String) -> String {
        let links = WikiLinks.links(in: body)
        guard !links.isEmpty else { return body }

        var result = body as NSString
        // 뒤에서부터 바꿔야 앞쪽 범위가 어긋나지 않는다.
        for link in links.reversed() where link.target.caseInsensitiveCompare(old) == .orderedSame {
            // WikiLink.label 은 표시 부분이 없으면 이름과 같다. 이름과 다른 표시 이름은 그대로 유지한다.
            let replacement = link.label.caseInsensitiveCompare(link.target) == .orderedSame
                ? "[[\(new)]]"
                : "[[\(new)|\(link.label)]]"
            result = result.replacingCharacters(in: link.range, with: replacement) as NSString
        }
        return result as String
    }

    // MARK: 본문에서 언급된 곳 찾기

    /// 제목과 별칭을 "또는"으로 묶은 정규식 문자열. (검색 패널의 정규식 모드에 그대로 넣는다.)
    func mentionPattern(forNote id: UUID) -> String? {
        guard let note = settingNotes.first(where: { $0.id == id }) else { return nil }
        let terms = note.allTerms
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !terms.isEmpty else { return nil }
        // 긴 표현을 먼저 두어야 "마법"보다 "마법 학원" 이 먼저 잡힌다.
        return terms.sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0) }
            .joined(separator: "|")
    }

    // MARK: 폴더

    /// 지금 노트들이 쓰는 폴더 이름 (가나다순).
    var noteFolders: [String] {
        Array(Set(settingNotes.map(\.folder).filter { !$0.isEmpty }))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

// MARK: - 빠른 열기 (⌘P)

/// 빠른 열기에 나열되는 항목 하나. 노트이거나 인물.
nonisolated struct QuickOpenItem: Identifiable, Hashable {
    enum Kind: Hashable { case note(UUID), character(UUID) }

    let kind: Kind
    let title: String
    let subtitle: String        // 종류·폴더·태그 등 보조 설명
    let symbol: String
    /// 검색 대상 글자들. 첫 번째가 제목, 나머지는 별칭·태그·종류 이름.
    let terms: [String]

    var id: Kind { kind }
}

enum QuickOpen {

    /// 항목을 만든다. 노트와 인물 전부.
    @MainActor
    static func items(for doc: ProjectDocument) -> [QuickOpenItem] {
        var items: [QuickOpenItem] = []
        for note in doc.settingNotes {
            var sub = note.kind.label
            if !note.folder.isEmpty { sub += " · \(note.folder)" }
            if !note.tags.isEmpty { sub += " · " + note.tags.map { "#" + $0 }.joined(separator: " ") }
            items.append(QuickOpenItem(kind: .note(note.id), title: note.title, subtitle: sub,
                                       symbol: note.pinned ? "pin.fill" : note.kind.symbol,
                                       terms: note.allTerms + note.tags + [note.kind.label, note.folder]))
        }
        for c in doc.characters {
            let others = c.aliases + c.pseudonyms
            items.append(QuickOpenItem(kind: .character(c.id), title: c.name,
                                       subtitle: others.isEmpty ? "인물" : "인물 · " + others.joined(separator: ", "),
                                       symbol: "person", terms: c.allTerms))
        }
        return items
    }

    /// 검색어로 걸러 점수순으로 정렬한다. 검색어가 비면 `fallback` 순서를 그대로 쓴다.
    static func filter(_ items: [QuickOpenItem], query: String) -> [QuickOpenItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }
        return items
            .compactMap { item -> (QuickOpenItem, Int)? in
                guard let score = bestScore(for: item, query: q) else { return nil }
                return (item, score)
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.title.localizedStandardCompare($1.0.title) == .orderedAscending }
            .map(\.0)
    }

    /// 점수가 높을수록 잘 맞는다. 제목 일치가 별칭·태그 일치보다 높다.
    ///  100 제목 완전 일치 / 80 제목 앞부분 일치 / 60 제목에 포함 / 45 제목 글자 순서 일치(퍼지)
    ///  나머지 항목(별칭·태그…)은 같은 기준에서 -10
    private static func bestScore(for item: QuickOpenItem, query: String) -> Int? {
        var best: Int?
        for (index, term) in item.terms.enumerated() where !term.isEmpty {
            guard let s = score(term.lowercased(), query: query) else { continue }
            let adjusted = index == 0 ? s : s - 10
            if best == nil || adjusted > best! { best = adjusted }
        }
        return best
    }

    private static func score(_ text: String, query: String) -> Int? {
        if text == query { return 100 }
        if text.hasPrefix(query) { return 80 }
        if text.contains(query) { return 60 }
        // 퍼지: 검색어의 글자가 같은 순서로 (띄엄띄엄) 나타나면 일치. 예) "마학" → "마법 학원"
        var i = text.startIndex
        for ch in query {
            guard let found = text[i...].firstIndex(of: ch) else { return nil }
            i = text.index(after: found)
        }
        return 45
    }
}

// MARK: - [[ 자동완성 후보

extension ProjectDocument {

    /// `[[` 뒤에 친 글자에 맞는 후보 이름들. 노트 제목·별칭, 인물 이름·별칭·가명을 모아 걸러 낸다.
    /// 앞부분이 일치하는 것을 먼저, 그다음 포함하는 것, 마지막으로 글자 순서만 맞는 것(퍼지) 순서. 중복은 하나로.
    func linkCompletions(matching typed: String, limit: Int = 20) -> [String] {
        var pool: [String] = []
        for n in settingNotes { pool.append(contentsOf: n.allTerms) }
        for c in characters { pool.append(contentsOf: c.allTerms) }

        var seen = Set<String>()
        let unique = pool
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }

        let q = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else {
            return Array(unique.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(limit))
        }

        func rank(_ term: String) -> Int? {
            let t = term.lowercased()
            if t.hasPrefix(q) { return 0 }
            if t.contains(q) { return 1 }
            var i = t.startIndex
            for ch in q {
                guard let f = t[i...].firstIndex(of: ch) else { return nil }
                i = t.index(after: f)
            }
            return 2
        }

        // 식을 한 줄로 이어 쓰면 컴파일러가 타입 추론에 너무 오래 걸리므로 단계마다 타입을 적어 나눈다.
        var ranked: [(term: String, rank: Int)] = []
        for term in unique {
            if let r = rank(term) { ranked.append((term: term, rank: r)) }
        }
        ranked.sort { (a: (term: String, rank: Int), b: (term: String, rank: Int)) -> Bool in
            if a.rank != b.rank { return a.rank < b.rank }
            return a.term.localizedStandardCompare(b.term) == .orderedAscending
        }
        let top: [String] = ranked.prefix(limit).map { $0.term }
        return top
    }
}
