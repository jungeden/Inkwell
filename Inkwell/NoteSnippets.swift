//
//  NoteSnippets.swift
//  Inkwell
//
//  설정 노트용 스니펫(자주 쓰는 블록) — "/" 로 부르는 빠른 삽입.
//
//   사용법   노트 편집 중 줄 맨 앞에서 `/` 를 치면 후보 팝업이 뜬다.  `/표` `/능력치` 처럼 이어 쳐서 좁히고,
//            ↑↓ 로 고른 뒤 Return/Tab 으로 확정하면 그 자리의 `/글자` 가 블록으로 바뀐다. (Esc: 취소)
//            가운데 편집창 위쪽의 "스니펫" 메뉴에서도 넣을 수 있다.
//   커서     본문 안의 `¶` 표시는 삽입 후 지워지고 그 자리에 커서가 놓인다. (없으면 블록 끝)
//   내 스니펫 글을 선택하고 메뉴 ▸ "선택한 글을 내 스니펫으로 저장". UserDefaults(앱 설정)에 저장되어 모든 프로젝트에서 쓴다.
//

import Foundation

struct NoteSnippet: Codable, Identifiable, Hashable {
    var id = UUID()
    var label: String
    var body: String
    /// 내가 만든 스니펫인가. (내장은 지울 수 없다.)
    var isCustom = false
}

enum NoteSnippets {

    private static let storageKey = "inkwell.snippets.v1"
    static let cursorMark = "¶"

    /// 내장 스니펫. 설정 짤 때 자주 쓰는 모양들.
    static let builtIn: [NoteSnippet] = [
        NoteSnippet(label: "표 (3열)", body: "| 항목 | 내용 | 비고 |\n|------|------|------|\n| ¶ |  |  |\n|  |  |  |\n"),
        NoteSnippet(label: "능력치", body: "| 능력 | 수치 | 설명 |\n|------|------|------|\n| 힘 | ¶ |  |\n| 민첩 |  |  |\n| 지력 |  |  |\n| 마력 |  |  |\n"),
        NoteSnippet(label: "인물 카드", body: "## ¶이름\n- 나이: \n- 직업·신분: \n- 외모: \n- 성격: \n- 목표: \n- 비밀: \n- 관계: [[]]\n"),
        NoteSnippet(label: "연표 한 줄", body: "- ¶연도·시점: 사건 ([[관련 노트]])\n"),
        NoteSnippet(label: "연표 블록", body: "## 연표\n- ¶: \n- : \n- : \n"),
        NoteSnippet(label: "체크리스트", body: "- [ ] ¶\n- [ ] \n- [ ] \n"),
        NoteSnippet(label: "한계와 대가", body: "### 한계와 대가\n- [ ] ¶사용 조건: \n- [ ] 대가: \n- [ ] 예외: \n"),
        NoteSnippet(label: "장단점", body: "| 장점 | 단점 |\n|------|------|\n| ¶ |  |\n"),
        NoteSnippet(label: "복선 메모", body: "> 복선: ¶\n> 회수 예정: \n> 심은 곳: [[]]\n"),
        NoteSnippet(label: "미해결 질문", body: "### 미해결 질문\n- [ ] ¶\n"),
        NoteSnippet(label: "구분선", body: "\n---\n¶"),
        NoteSnippet(label: "접힌 메모(주석)", body: "<!-- ¶ -->\n"),
    ]

    /// 내가 저장한 스니펫.
    static func custom() -> [NoteSnippet] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let list = try? JSONDecoder().decode([NoteSnippet].self, from: data) else { return [] }
        return list
    }

    private static func saveCustom(_ list: [NoteSnippet]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// 내장 + 내가 만든 스니펫. 내 것이 앞에 온다.
    static func all() -> [NoteSnippet] { custom() + builtIn }

    /// 입력한 글자로 좁힌 후보. (라벨에 포함되면 통과, 앞부분 일치가 먼저)
    static func matching(_ typed: String) -> [NoteSnippet] {
        let q = typed.trimmingCharacters(in: .whitespaces).lowercased()
        let list = all()
        guard !q.isEmpty else { return list }
        let prefix = list.filter { $0.label.lowercased().hasPrefix(q) }
        let contains = list.filter { !$0.label.lowercased().hasPrefix(q) && $0.label.lowercased().contains(q) }
        return prefix + contains
    }

    static func find(label: String) -> NoteSnippet? {
        all().first { $0.label == label }
    }

    /// 선택한 글을 내 스니펫으로 저장한다. 같은 이름이면 덮어쓴다.
    static func saveCustom(label: String, body: String) {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !body.isEmpty else { return }
        var list = custom().filter { $0.label != name }
        list.insert(NoteSnippet(label: name, body: body, isCustom: true), at: 0)
        saveCustom(list)
    }

    static func deleteCustom(id: UUID) {
        saveCustom(custom().filter { $0.id != id })
    }
}
