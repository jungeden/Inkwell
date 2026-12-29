//
//  CharacterHighlighter.swift
//  Inkwell
//
//  본문에서 등장인물의 이름·별칭을 찾아 주는 순수 계산 코드와, 인물별 색상표.
//  화면(NSTextView)을 직접 건드리지 않는다 → 이 파일의 함수는 입력이 같으면 결과가 같다.
//  (색을 실제로 입히는 일은 EditorView.Coordinator 가 한다.)
//
//  찾는 규칙
//   1) 이름과 별칭을 모두 "검색어(term)"로 본다.
//   2) 긴 검색어부터 먼저 찾는다. ("세진" 보다 "세진이네" 를 먼저)
//      이미 다른 검색어가 차지한 글자 위에서는 다시 찾지 않는다. (겹침 방지)
//   3) 한 글자짜리 검색어는 기본적으로 건너뛴다. ("나", "그" 같은 이름은 일반 단어에 너무 많이 걸린다.)
//      인물 편집창의 "한 글자 이름도 찾기" 를 켠 인물만 예외.
//   4) 같은 검색어를 두 인물이 가지고 있으면 목록에서 앞에 있는 인물이 가진다.
//   5) 대소문자는 구분하지 않고, 한글 조합형/분해형도 같은 글자로 본다. (NSString 기본 비교)
//

import AppKit
import SwiftUI

// MARK: - 색상표

enum CharacterPalette {

    /// 인물에게 줄 수 있는 색. 번호(colorIndex)로 저장되므로 "뒤에" 추가하는 것은 안전하지만 순서를 바꾸면 안 된다.
    static let names = ["노랑", "분홍", "청록", "주황", "보라", "초록", "파랑", "빨강"]

    private static let baseColors: [NSColor] = [
        .systemYellow, .systemPink, .systemTeal, .systemOrange,
        .systemPurple, .systemGreen, .systemBlue, .systemRed
    ]

    static var count: Int { baseColors.count }

    /// 번호가 범위를 벗어나도 항상 유효한 색을 돌려준다. (옛 파일/수동 편집 방어)
    private static func normalized(_ index: Int) -> Int {
        ((index % count) + count) % count
    }

    /// 본문 하이라이트용 반투명 색. (글자가 비쳐 보이도록 알파 0.35)
    static func highlightColor(_ index: Int) -> NSColor {
        baseColors[normalized(index)].withAlphaComponent(0.35)
    }

    /// 목록의 점·색 선택기용 불투명 색.
    static func swatch(_ index: Int) -> Color {
        Color(nsColor: baseColors[normalized(index)])
    }
}

// MARK: - 계산용 입력/출력 타입

/// 하이라이트 계산에 필요한 정보만 뽑은 값. (메모 내용은 하이라이트와 무관하다.)
/// Equatable 이라서 "이름·별칭·색이 실제로 바뀌었을 때만" 다시 계산하도록 비교하는 데 쓴다.
nonisolated struct CharacterSpec: Equatable {
    let id: UUID
    let terms: [String]
    let colorIndex: Int
    let highlight: Bool
    let allowShortTerms: Bool

    init(_ character: StoryCharacter) {
        self.id = character.id
        self.terms = character.allTerms
        self.colorIndex = character.colorIndex
        self.highlight = character.highlight
        self.allowShortTerms = character.allowShortTerms
    }
}

/// 본문에서 찾은 인물 이름 한 군데.
nonisolated struct CharacterMatch {
    let range: NSRange
    let characterID: UUID
}

// MARK: - 찾기

nonisolated enum CharacterHighlighter {

    static func findMatches(in text: String, specs: [CharacterSpec]) -> [CharacterMatch] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }

        // 1) 검색어 목록 만들기: (검색어, 주인) — 짧은 한 글자는 제외, 중복은 앞 인물 우선
        struct Term { let text: String; let owner: UUID; let length: Int }
        var terms: [Term] = []
        var seen = Set<String>()

        for spec in specs {
            for term in spec.terms {
                if term.count < 2 && !spec.allowShortTerms { continue }
                if !seen.insert(term.lowercased()).inserted { continue }
                terms.append(Term(text: term, owner: spec.id, length: (term as NSString).length))
            }
        }

        // 2) 긴 것부터. (길이가 같으면 입력 순서 유지 — sorted 는 안정 정렬이 아니므로 인덱스를 함께 쓴다.)
        let ordered = terms.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.length != rhs.element.length { return lhs.element.length > rhs.element.length }
                return lhs.offset < rhs.offset
            }
            .map { $0.element }

        // 3) 이미 차지된 글자 표시판 (UTF-16 위치마다 true/false)
        var occupied = [Bool](repeating: false, count: ns.length)
        var matches: [CharacterMatch] = []

        for term in ordered {
            var searchRange = NSRange(location: 0, length: ns.length)

            while searchRange.length > 0 {
                let r = ns.range(of: term.text, options: [.caseInsensitive], range: searchRange)
                if r.location == NSNotFound || r.length == 0 { break }

                // 다음 검색 시작점은 겹침 여부와 상관없이 "찾은 곳 바로 뒤" (한 글자만 건너뛰면 느려질 수 있어서)
                let next = NSMaxRange(r)
                searchRange = NSRange(location: next, length: ns.length - next)

                // 이미 다른 검색어가 쓴 글자가 하나라도 있으면 건너뛴다.
                var overlaps = false
                for i in r.location..<NSMaxRange(r) where occupied[i] {
                    overlaps = true
                    break
                }
                if overlaps { continue }

                for i in r.location..<NSMaxRange(r) { occupied[i] = true }
                matches.append(CharacterMatch(range: r, characterID: term.owner))
            }
        }

        return matches.sorted { $0.range.location < $1.range.location }
    }
}
