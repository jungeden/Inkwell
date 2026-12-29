//
//  NoteSupport.swift
//  Inkwell
//
//  5단계: 설정 노트를 "설정 짜는 도구"로 키우는 데 필요한 순수 데이터·규칙 모음.
//
//   - NoteKind      노트 종류(장소·조직·규칙·아이템·용어·사건)와 종류별 양식(템플릿)
//   - WikiLinks     본문 속 [[링크]] 를 찾는 파서   ([[이름]] 또는 [[이름|보이는 글자]])
//   - 링크 해석     [[이름]] 이 노트인지 / 인물인지 / 아직 없는 것인지 판단
//   - 백링크        "이 노트(인물)를 가리키는 노트·인물 메모" 목록
//
//  화면 코드는 여기에 없다. (화면: MarkdownNoteEditor.swift, CharacterPanel.swift, NotePanel.swift)
//

import Foundation

// MARK: - 노트 종류

/// 설정 노트의 종류. 종류마다 아이콘과, 새 노트를 만들 때 미리 채워 주는 양식이 있다.
/// notes.json 에는 rawValue 문자열로 저장된다. 모르는 값이 들어 있으면 .general 로 읽는다. (앞으로 종류가 바뀌어도 파일이 안 깨지게)
nonisolated enum NoteKind: String, Codable, CaseIterable, Identifiable {
    case general        // 일반
    case place          // 장소
    case organization   // 조직·세력
    case rule           // 세계 규칙(마법·기술·법)
    case item           // 아이템
    case term           // 용어
    case event          // 사건·연표

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = NoteKind(rawValue: raw) ?? .general
    }

    var label: String {
        switch self {
        case .general:      return "일반"
        case .place:        return "장소"
        case .organization: return "조직·세력"
        case .rule:         return "세계 규칙"
        case .item:         return "아이템"
        case .term:         return "용어"
        case .event:        return "사건·연표"
        }
    }

    /// SF Symbols 이름.
    var symbol: String {
        switch self {
        case .general:      return "doc.text"
        case .place:        return "mappin.and.ellipse"
        case .organization: return "building.columns"
        case .rule:         return "wand.and.stars"
        case .item:         return "shippingbox"
        case .term:         return "character.book.closed"
        case .event:        return "calendar"
        }
    }

    /// 새 노트를 만들 때 본문에 미리 채우는 양식. (마크다운. 지우거나 고쳐 써도 된다.)
    var template: String {
        switch self {
        case .general:
            return ""
        case .place:
            return """
            ## 개요
            - 위치:
            - 분위기:
            - 지배 세력:

            ## 역사

            ## 주요 인물
            -

            ## 관련 사건
            -

            """
        case .organization:
            return """
            ## 개요
            - 규모:
            - 목적:
            - 수장:

            ## 구조·직위

            ## 이념과 규칙

            ## 다른 세력과의 관계
            -

            ## 주요 구성원
            -

            """
        case .rule:
            return """
            ## 한 줄 요약

            ## 작동 원리

            ## 한계와 대가
            - [ ]

            ## 예외·금기

            ## 본문에서 이미 보여 준 것
            -

            """
        case .item:
            return """
            ## 개요
            - 외형:
            - 소유자:
            - 위치:

            ## 능력·용도

            ## 유래

            """
        case .term:
            return """
            ## 뜻

            ## 표기
            - 정식 표기:
            - 쓰지 않는 표기:

            ## 처음 나오는 곳

            """
        case .event:
            return """
            ## 언제
            -

            ## 무슨 일이 있었나

            ## 원인
            -

            ## 결과
            -

            ## 관련 인물
            -

            """
        }
    }
}

// MARK: - [[위키 링크]]

/// 본문에서 찾은 링크 하나.
nonisolated struct WikiLink {
    /// `[[` 부터 `]]` 까지 전체 범위.
    let range: NSRange
    /// 가리키는 이름 (앞뒤 공백 제거).
    let target: String
    /// 보이는 글자. `[[이름|표시]]` 의 표시 부분. 없으면 이름과 같다.
    let label: String
}

nonisolated enum WikiLinks {

    /// [[이름]] 또는 [[이름|표시]]. 이름·표시에는 대괄호·줄바꿈이 들어갈 수 없다.
    private static let regex = try! NSRegularExpression(
        pattern: "\\[\\[([^\\[\\]\\n|]+)(?:\\|([^\\[\\]\\n]+))?\\]\\]"
    )

    static func links(in text: String) -> [WikiLink] {
        let ns = text as NSString
        guard ns.length >= 5 else { return [] }

        var result: [WikiLink] = []
        regex.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match else { return }
            let target = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            guard !target.isEmpty else { return }

            var label = target
            if match.range(at: 2).location != NSNotFound {
                let shown = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                if !shown.isEmpty { label = shown }
            }
            result.append(WikiLink(range: match.range, target: target, label: label))
        }
        return result
    }
}

// MARK: - 링크 해석

/// [[이름]] 이 가리키는 대상.
nonisolated enum LinkTarget: Equatable {
    case note(UUID)
    case character(UUID)
    case missing(String)       // 같은 이름의 노트·인물이 아직 없다
}

/// 링크의 출처(백링크 목록의 한 줄).
nonisolated struct Backlink: Identifiable, Hashable {
    enum Source: Hashable {
        case note(UUID)
        case character(UUID)
    }
    let source: Source
    let title: String
    var id: Source { source }
}

extension ProjectDocument {

    /// [[이름]] 을 해석한다. 노트 제목을 먼저, 없으면 인물의 이름·별칭·가명을 본다. (대소문자 무시)
    func resolveLink(_ target: String) -> LinkTarget {
        let key = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let note = settingNotes.first(where: { $0.allTerms.contains { $0.lowercased() == key } }) {
            return .note(note.id)
        }
        if let character = characters.first(where: { $0.allTerms.contains { $0.lowercased() == key } }) {
            return .character(character.id)
        }
        return .missing(target)
    }

    /// 모든 노트 본문과 인물 메모를 읽어, (출처, 가리키는 대상) 쌍을 만든다.
    /// 노트 파일을 전부 읽으므로 "창을 열 때 / 저장한 뒤"처럼 가끔만 부른다. (노트는 작은 텍스트 파일이다.)
    private func allLinkPairs() -> [(from: Backlink, to: LinkTarget)] {
        var pairs: [(from: Backlink, to: LinkTarget)] = []

        for note in settingNotes {
            let body = readNote(note)
            let from = Backlink(source: .note(note.id), title: note.title)
            for link in WikiLinks.links(in: body) {
                pairs.append((from: from, to: resolveLink(link.target)))
            }
        }
        for character in characters {
            let from = Backlink(source: .character(character.id), title: character.name)
            for link in WikiLinks.links(in: character.note) {
                pairs.append((from: from, to: resolveLink(link.target)))
            }
        }
        return pairs
    }

    /// 이 노트를 가리키는 노트·인물 메모들. (자기 자신은 제외, 같은 출처는 한 번만)
    func backlinks(toNote id: UUID) -> [Backlink] {
        uniqueSources(allLinkPairs().filter { $0.to == .note(id) && $0.from.source != .note(id) })
    }

    /// 이 인물을 가리키는 노트들 / 다른 인물의 메모들.
    func backlinks(toCharacter id: UUID) -> [Backlink] {
        uniqueSources(allLinkPairs().filter { $0.to == .character(id) && $0.from.source != .character(id) })
    }

    private func uniqueSources(_ pairs: [(from: Backlink, to: LinkTarget)]) -> [Backlink] {
        var seen = Set<Backlink.Source>()
        var result: [Backlink] = []
        for pair in pairs where seen.insert(pair.from.source).inserted {
            result.append(pair.from)
        }
        return result.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// 편집 중인 본문(저장 전 내용)이 가리키는 대상들. (중복 제거, 등장 순서 유지)
    func outgoingLinks(inBody body: String) -> [(label: String, target: LinkTarget)] {
        var seen = Set<String>()
        var result: [(label: String, target: LinkTarget)] = []
        for link in WikiLinks.links(in: body) where seen.insert(link.target.lowercased()).inserted {
            result.append((label: link.target, target: resolveLink(link.target)))
        }
        return result
    }
}


// MARK: - 노트 목차 (5단계 1.5차)

/// 마크다운 제목 줄(# ~ ######)을 모아 목차를 만든다.
nonisolated enum NoteOutline {

    struct Heading: Identifiable {
        let id: Int                 // 등장 순서
        let level: Int              // 1...6
        let title: String
        let location: Int           // 본문(NSString) 안의 줄 시작 위치 — 목차를 눌렀을 때 이동할 곳
    }

    static func headings(in body: String) -> [Heading] {
        let ns = body as NSString
        var result: [Heading] = []
        var inFence = false         // ``` 코드 블록 안의 # 는 제목이 아니다.
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            let line = ns.substring(with: lineRange)
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inFence.toggle(); return }
            guard !inFence else { return }

            var level = 0
            for ch in line { if ch == "#" { level += 1 } else { break } }
            guard (1...6).contains(level) else { return }
            let rest = line.dropFirst(level)
            // "#태그" 처럼 # 뒤에 공백이 없으면 제목이 아니다.
            guard rest.first == " " || rest.first == "\t" else { return }
            let title = rest.trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { return }
            result.append(Heading(id: result.count, level: level, title: title, location: lineRange.location))
        }
        return result
    }
}
