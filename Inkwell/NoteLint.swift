//
//  NoteLint.swift
//  Inkwell
//
//  설정 노트 점검과 자동 목차. (화면과 무관한 계산만 — 화면은 NotePanel.swift 의 NoteEditor)
//
//  점검 항목 (모두 "후보"일 뿐, 틀렸다고 단정하지 않는다)
//   ① 비어 있는 항목   제목(#) 아래에 내용이 없음 / `- 키:` 처럼 값이 빈 줄 → 양식만 채우고 안 쓴 곳
//   ② 숫자 불일치      같은 노트 안에서 `나이: 17` 과 `나이: 19` 처럼 같은 이름의 값이 다름
//   ③ 링크 안 걸린 언급  다른 노트·인물의 이름이 본문에 나오는데 `[[ ]]` 로 이어지지 않음 → 눌러서 링크로 바꾸기
//   ④ 없는 링크        `[[X]]` 의 X 가 노트·인물 어디에도 없음 → 눌러서 노트 만들기
//
//  자동 목차
//   `<!-- toc -->` ~ `<!-- /toc -->` 사이에 제목 목록을 마크다운 목록으로 채워 넣는다. 이미 있으면 그 사이만 갱신한다.
//

import Foundation

// MARK: - 점검 결과

struct NoteIssue: Identifiable {

    enum Kind {
        case emptySection, emptyField, numberMismatch, unlinkedMention, brokenLink

        var title: String {
            switch self {
            case .emptySection:    return "비어 있는 항목"
            case .emptyField:      return "값이 빈 줄"
            case .numberMismatch:  return "값이 서로 다름"
            case .unlinkedMention: return "링크 안 걸린 언급"
            case .brokenLink:      return "없는 링크"
            }
        }
        var symbol: String {
            switch self {
            case .emptySection:    return "text.badge.minus"
            case .emptyField:      return "square.dashed"
            case .numberMismatch:  return "exclamationmark.triangle"
            case .unlinkedMention: return "link.badge.plus"
            case .brokenLink:      return "questionmark.circle"
            }
        }
    }

    /// 눌렀을 때 할 수 있는 고치기.
    enum Fix {
        /// 본문 `range` 의 글자를 `[[대상]]` 으로 바꾼다. (글자가 대소문자만 다르면 `[[대상|본문글자]]`)
        case link(range: NSRange, matched: String, target: String)
        /// 이름이 `name` 인 새 노트를 만든다.
        case createNote(name: String)
    }

    let id = UUID()
    let kind: Kind
    let message: String
    /// 본문 안 위치. 눌러서 이동하는 데 쓴다.
    let location: Int
    var fix: Fix?
}

// MARK: - 점검

enum NoteLint {

    /// 노트 본문 하나를 점검한다.
    /// - Parameters:
    ///   - selfID: 이 노트의 id (자기 이름은 "언급"으로 세지 않기 위해)
    @MainActor
    static func check(body: String, selfID: UUID, doc: ProjectDocument) -> [NoteIssue] {
        var issues: [NoteIssue] = []
        let ns = body as NSString
        let fences = codeRanges(in: ns)

        issues += emptySections(in: ns, fences: fences)
        issues += emptyFields(in: ns, fences: fences)
        issues += numberMismatches(in: ns, fences: fences)
        issues += brokenLinks(in: body, doc: doc)
        issues += unlinkedMentions(in: body, ns: ns, fences: fences, selfID: selfID, doc: doc)
        return issues
    }

    // MARK: 코드 블록

    /// ``` 로 감싼 구간들. 점검에서 제외한다.
    private static func codeRanges(in ns: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var open: Int?
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            let line = ns.substring(with: lineRange).trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("```") else { return }
            if let start = open {
                ranges.append(NSRange(location: start, length: lineRange.upperBound - start))
                open = nil
            } else {
                open = lineRange.location
            }
        }
        if let start = open { ranges.append(NSRange(location: start, length: ns.length - start)) }
        return ranges
    }

    private static func isInside(_ location: Int, _ ranges: [NSRange]) -> Bool {
        ranges.contains { NSLocationInRange(location, $0) }
    }

    // MARK: ① 비어 있는 항목

    private static func emptySections(in ns: NSString, fences: [NSRange]) -> [NoteIssue] {
        let headings = NoteOutline.headings(in: ns as String)
        guard !headings.isEmpty else { return [] }
        var issues: [NoteIssue] = []

        for (i, h) in headings.enumerated() {
            // 이 제목의 줄 끝 ~ 다음 제목의 시작 사이가 본문
            let lineEnd = ns.lineRange(for: NSRange(location: h.location, length: 0)).upperBound
            let next = i + 1 < headings.count ? headings[i + 1] : nil
            let end = next?.location ?? ns.length
            guard end >= lineEnd else { continue }

            let content = ns.substring(with: NSRange(location: lineEnd, length: end - lineEnd))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // 목차 표식이나 주석만 있는 경우도 비어 있다고 본다.
            let stripped = content
                .replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard stripped.isEmpty else { continue }

            // 바로 다음 제목이 더 깊으면(하위 항목) 이 제목은 "묶음 제목"이라 비어 있어도 정상이다.
            if let next, next.level > h.level { continue }
            issues.append(NoteIssue(kind: .emptySection,
                                    message: "'\(h.title)' 아래에 내용이 없습니다.",
                                    location: h.location))
        }
        return issues
    }

    // MARK: ① 값이 빈 줄

    private static let emptyFieldRegex = try? NSRegularExpression(pattern: "^[ \\t]*[-*+][ \\t]+([^:：\\n\\[\\]]{1,24})[:：][ \\t]*$", options: [.anchorsMatchLines])

    private static func emptyFields(in ns: NSString, fences: [NSRange]) -> [NoteIssue] {
        guard let regex = emptyFieldRegex else { return [] }
        var issues: [NoteIssue] = []
        for m in regex.matches(in: ns as String, range: NSRange(location: 0, length: ns.length)) where !isInside(m.range.location, fences) {
            let key = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            issues.append(NoteIssue(kind: .emptyField, message: "'\(key)' 값이 비어 있습니다.", location: m.range.location))
        }
        return issues
    }

    // MARK: ② 값 불일치

    private static let numberRegex = try? NSRegularExpression(pattern: "([가-힣A-Za-z]{1,12})[ \\t]*[:：=][ \\t]*(-?[0-9][0-9,\\.]*)", options: [])

    private static func numberMismatches(in ns: NSString, fences: [NSRange]) -> [NoteIssue] {
        guard let regex = numberRegex else { return [] }
        // 이름(소문자) → [(값, 위치)]
        var seen: [String: [(value: String, location: Int)]] = [:]
        var order: [String] = []
        for m in regex.matches(in: ns as String, range: NSRange(location: 0, length: ns.length)) where !isInside(m.range.location, fences) {
            let key = ns.substring(with: m.range(at: 1))
            var value = ns.substring(with: m.range(at: 2))
            while value.hasSuffix(".") || value.hasSuffix(",") { value.removeLast() }   // 문장 끝 마침표
            if seen[key] == nil { order.append(key) }
            seen[key, default: []].append((value: value, location: m.range.location))
        }

        var issues: [NoteIssue] = []
        for key in order {
            guard let list = seen[key] else { continue }
            let values = list.map { $0.value }
            var distinct: [String] = []
            for v in values where !distinct.contains(v) { distinct.append(v) }
            guard distinct.count > 1 else { continue }
            // 처음 나온 값과 다른 첫 곳으로 이동
            let first = values[0]
            let other = list.first(where: { $0.value != first }) ?? list[0]
            issues.append(NoteIssue(kind: .numberMismatch,
                                    message: "'\(key)' 값이 \(distinct.joined(separator: " / ")) 로 서로 다릅니다.",
                                    location: other.location))
        }
        return issues
    }

    // MARK: ④ 없는 링크

    @MainActor
    private static func brokenLinks(in body: String, doc: ProjectDocument) -> [NoteIssue] {
        var issues: [NoteIssue] = []
        var seen = Set<String>()
        for link in WikiLinks.links(in: body) {
            guard case .missing(let name) = doc.resolveLink(link.target) else { continue }
            guard seen.insert(name.lowercased()).inserted else { continue }
            issues.append(NoteIssue(kind: .brokenLink,
                                    message: "[[\(name)]] 에 해당하는 노트·인물이 없습니다.",
                                    location: link.range.location,
                                    fix: .createNote(name: name)))
        }
        return issues
    }

    // MARK: ③ 링크 안 걸린 언급

    @MainActor
    private static func unlinkedMentions(in body: String, ns: NSString, fences: [NSRange],
                                         selfID: UUID, doc: ProjectDocument) -> [NoteIssue] {
        // 이미 링크인 구간 (이 안의 글자는 언급으로 세지 않는다)
        let linkRanges = WikiLinks.links(in: body).map { $0.range }

        // 후보 이름 → 가리킬 대상 이름(링크에 쓸 글자). 노트는 제목, 인물은 대표 이름.
        var candidates: [(term: String, target: String, label: String)] = []
        for note in doc.settingNotes where note.id != selfID {
            for term in note.allTerms where term.count >= 2 {
                candidates.append((term, note.title, "노트"))
            }
        }
        for c in doc.characters {
            for term in c.allTerms where term.count >= 2 {
                candidates.append((term, c.name, "인물"))
            }
        }
        // 이 노트 자신의 제목·별칭은 제외
        let own = Set((doc.settingNotes.first(where: { $0.id == selfID })?.allTerms ?? []).map { $0.lowercased() })

        // 긴 이름 먼저: "마법 학원" 과 "마법" 이 둘 다 있으면 긴 쪽이 자리를 차지한다.
        candidates.sort { $0.term.count > $1.term.count }

        var taken: [NSRange] = []          // 이미 언급으로 쓴 구간 (겹침 방지)
        var doneTerms = Set<String>()
        var issues: [NoteIssue] = []

        for cand in candidates {
            let key = cand.term.lowercased()
            guard !own.contains(key), doneTerms.insert(key).inserted else { continue }

            var searchRange = NSRange(location: 0, length: ns.length)
            while searchRange.length > 0 {
                let found = ns.range(of: cand.term, options: [.caseInsensitive], range: searchRange)
                if found.location == NSNotFound { break }
                searchRange = NSRange(location: found.upperBound, length: ns.length - found.upperBound)

                if isInside(found.location, fences) { continue }
                if linkRanges.contains(where: { NSIntersectionRange($0, found).length > 0 }) { continue }
                if taken.contains(where: { NSIntersectionRange($0, found).length > 0 }) { continue }
                // 머리글 줄(# 제목)은 건드리지 않는다. 제목에 링크가 끼면 목차가 지저분해진다.
                let line = ns.substring(with: ns.lineRange(for: found))
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("#") { continue }

                taken.append(found)
                let matched = ns.substring(with: found)
                issues.append(NoteIssue(kind: .unlinkedMention,
                                        message: "'\(matched)' (\(cand.label) '\(cand.target)') 이(가) 링크 없이 나옵니다.",
                                        location: found.location,
                                        fix: .link(range: found, matched: matched, target: cand.target)))
                break      // 이름당 첫 곳만 보여 준다. (같은 이름이 수십 번 나오면 목록이 넘친다)
            }
            if issues.count >= 40 { break }
        }
        return issues.sorted { $0.location < $1.location }
    }

    // MARK: 고치기

    /// `[[대상]]` 또는 `[[대상|본문글자]]` 로 바꾼 새 본문. 범위의 글자가 그새 달라졌으면 nil.
    static func applyLink(to body: String, range: NSRange, matched: String, target: String) -> String? {
        let ns = body as NSString
        guard range.upperBound <= ns.length, ns.substring(with: range) == matched else { return nil }
        let replacement = matched == target ? "[[\(target)]]" : "[[\(target)|\(matched)]]"
        return ns.replacingCharacters(in: range, with: replacement)
    }

    /// 링크 고치기를 한꺼번에. 뒤에서부터 바꿔야 앞쪽 범위가 어긋나지 않는다. 바꾼 개수도 돌려준다.
    static func applyAllLinks(to body: String, issues: [NoteIssue]) -> (body: String, count: Int) {
        var result = body
        var count = 0
        let fixes = issues.compactMap { issue -> (NSRange, String, String)? in
            if case .link(let range, let matched, let target)? = issue.fix { return (range, matched, target) }
            return nil
        }
        for (range, matched, target) in fixes.sorted(by: { $0.0.location > $1.0.location }) {
            if let changed = applyLink(to: result, range: range, matched: matched, target: target) {
                result = changed
                count += 1
            }
        }
        return (result, count)
    }
}

// MARK: - 자동 목차 · 개요

extension NoteOutline {

    static let tocStart = "<!-- toc -->"
    static let tocEnd = "<!-- /toc -->"

    /// 제목 목록을 마크다운 목록으로. 가장 얕은 제목을 0단계로 삼아 들여쓴다.
    static func tocMarkdown(for headings: [Heading]) -> String {
        guard let top = headings.map({ $0.level }).min() else { return "" }
        return headings.map { h in
            String(repeating: "  ", count: h.level - top) + "- " + h.title
        }.joined(separator: "\n")
    }

    /// 본문에 목차 블록을 넣거나(없으면 맨 위/첫 제목 줄 아래) 갱신한다(있으면 표식 사이만).
    static func applyTOC(to body: String) -> String {
        // 기존 목차 블록은 제목 계산에서 빼야 하므로, 먼저 블록을 비운 본문으로 제목을 모은다.
        let stripped = removingTOC(from: body)
        let headings = Self.headings(in: stripped)
        guard !headings.isEmpty else { return body }

        let block = "\(tocStart)\n\(tocMarkdown(for: headings))\n\(tocEnd)"

        if let range = tocRange(in: body) {
            return (body as NSString).replacingCharacters(in: range, with: block)
        }
        // 첫 줄이 # 제목이면 그 아래에, 아니면 맨 위에 넣는다.
        let ns = body as NSString
        if let first = headings.first, first.location == 0, first.level == 1 {
            let lineEnd = ns.lineRange(for: NSRange(location: 0, length: 0)).upperBound
            return ns.replacingCharacters(in: NSRange(location: lineEnd, length: 0), with: "\n\(block)\n")
        }
        return block + "\n\n" + body
    }

    /// 목차 블록 전체 범위(표식 포함). 없으면 nil.
    static func tocRange(in body: String) -> NSRange? {
        let ns = body as NSString
        let start = ns.range(of: tocStart)
        guard start.location != NSNotFound else { return nil }
        let end = ns.range(of: tocEnd, options: [], range: NSRange(location: start.upperBound, length: ns.length - start.upperBound))
        guard end.location != NSNotFound else { return nil }
        return NSRange(location: start.location, length: end.upperBound - start.location)
    }

    static func removingTOC(from body: String) -> String {
        guard let range = tocRange(in: body) else { return body }
        return (body as NSString).replacingCharacters(in: range, with: "")
    }

    // MARK: 개요 숫자

    struct Overview {
        var characters = 0          // 공백 제외 글자 수
        var headings = 0
        var links = 0
        var checkboxesDone = 0
        var checkboxesTotal = 0
        var readingMinutes: Int { max(1, Int((Double(characters) / 500.0).rounded(.up))) }   // 분당 약 500자
    }

    static func overview(of body: String) -> Overview {
        var o = Overview()
        o.characters = body.filter { !$0.isWhitespace }.count
        o.headings = headings(in: body).count
        o.links = WikiLinks.links(in: body).count
        for line in body.split(separator: "\n", omittingEmptySubsequences: true) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("- [ ]") || t.hasPrefix("* [ ]") { o.checkboxesTotal += 1 }
            else if t.hasPrefix("- [x]") || t.hasPrefix("- [X]") || t.hasPrefix("* [x]") { o.checkboxesTotal += 1; o.checkboxesDone += 1 }
        }
        return o
    }
}
