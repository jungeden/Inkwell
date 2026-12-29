//
//  ConsistencyChecker.swift
//  Inkwell
//
//  "일관성 점검" — 원고 전체를 훑어서 실수일 가능성이 높은 곳을 후보로 모아 준다.
//  화면과 파일을 전혀 건드리지 않는 순수 계산 코드라서 백그라운드 스레드에서 돌려도 안전하다.
//
//  점검 항목
//   1) 이름 표기 후보   : 등록된 이름·별칭·가명과 "한 글자만 다른" 단어. (세진 ↔ 세전, 아르센 ↔ 아르세)
//   2) 표기 점검        : 말줄임표 혼용(... / … / ……), 짝이 안 맞는 따옴표, 곧은/둥근 따옴표 혼용
//   3) 인물 등장 현황    : 인물별 총 언급 수, 등장 챕터 수, 처음·마지막 등장 챕터, 한 번도 안 나온 인물
//
//  ⚠️ 이 점검은 "후보"를 보여 줄 뿐 정답을 판정하지 않는다.
//     특히 두 글자 이름은 일반 단어와 한 글자 차이인 경우가 많아(세진 ↔ 세상) 오탐이 생긴다.
//     그래서 아래의 "빈도 비교" 규칙으로 걸러 내고, 그래도 남는 오탐은 사용자가 [무시] 로 기억시킨다.
//

import Foundation

// MARK: - 입력/출력 타입

/// 분석에 넘기는 챕터 한 편. (파일에서 읽은 본문 + 위치 정보)
nonisolated struct ChapterText {
    let id: UUID
    let title: String
    let volumeTitle: String
    let text: String
}

/// 본문 속 한 지점. (결과를 눌렀을 때 그 위치로 이동하는 데 쓴다.)
nonisolated struct VariantLocation {
    let chapterID: UUID
    let chapterTitle: String
    let location: Int
    let length: Int
}

/// "이 단어는 등록된 이름의 오타가 아닐까?" 후보 하나.
nonisolated struct NameVariant: Identifiable {
    /// 본문에 나온 의심스러운 표기. (예: 세전)
    let variant: String
    /// 가까운 정식 표기. (예: 세진)
    let term: String
    /// 정식 표기의 주인 인물 이름.
    let characterName: String
    /// 의심 표기가 나온 횟수 / 정식 표기가 나온 횟수.
    var count: Int
    var termCount: Int
    /// 앞쪽 몇 군데의 위치 (최대 5곳).
    var locations: [VariantLocation]

    var id: String { NameVariant.key(variant: variant, term: term) }

    /// "무시" 목록에 저장되는 키.
    static func key(variant: String, term: String) -> String { "\(variant)|\(term)" }
}

/// 표기 점검에서 찾은 문제 한 건.
nonisolated struct NotationIssue: Identifiable {
    let id = UUID()
    let kind: String
    let chapterID: UUID
    let chapterTitle: String
    let location: Int
    let length: Int
    let detail: String
}

/// 인물 등장 현황 한 줄.
nonisolated struct AppearanceRow: Identifiable {
    let id: UUID                    // 인물 ID
    let name: String
    let total: Int
    let chapterCount: Int
    let firstChapter: String?
    let lastChapter: String?
}

nonisolated struct ConsistencyReport {
    var variants: [NameVariant]
    var notation: [NotationIssue]
    /// "말줄임표: ... 3회, … 12회, …… 40회 → 혼용" 같은 한 줄 요약들.
    var notationSummary: [String]
    var appearances: [AppearanceRow]
}

// MARK: - 점검기

nonisolated enum ConsistencyChecker {

    static func run(chapters: [ChapterText],
                    characters: [StoryCharacter],
                    ignored: Set<String>) -> ConsistencyReport {
        let variants = findNameVariants(chapters: chapters, characters: characters, ignored: ignored)
        let notation = checkNotation(chapters)
        let appearances = appearanceTable(chapters: chapters, characters: characters)
        return ConsistencyReport(variants: variants,
                                 notation: notation.issues,
                                 notationSummary: notation.summary,
                                 appearances: appearances)
    }

    // MARK: 1) 이름 표기 후보

    /// 등록된 검색어(이름·별칭·가명)와 "편집 거리 1"인 단어를 찾는다.
    ///
    /// 한국어는 조사가 단어 뒤에 붙으므로("세진이", "세전을") 단어 전체가 아니라 **앞부분(접두)** 을 비교한다.
    /// 단어 앞부분 중 길이가 정식 표기와 같거나 ±1 인 조각이 정식 표기와 한 글자 차이(바뀜/빠짐/끼어듦)면 후보.
    ///
    /// 오탐을 줄이는 규칙
    ///  - 이미 등록된 어떤 검색어와 똑같은 조각은 후보가 아니다. (다른 인물의 이름일 수 있음)
    ///  - 정식 표기로 시작하는 단어는 후보가 아니다. ("세진이" 는 "세진" + 조사)
    ///  - 의심 표기가 "정식 표기보다 훨씬 드물 때만" 보여 준다. (오타는 드물고, 일반 단어는 흔하다)
    ///      · 3글자 이상 이름: 의심 횟수 ≤ 정식 횟수
    ///      · 2글자 이름:      의심 횟수 × 5 ≤ 정식 횟수   (일반 단어와 겹치기 쉬워 더 엄격하게)
    ///  - 한 글자 검색어는 비교하지 않는다.
    static func findNameVariants(chapters: [ChapterText],
                                 characters: [StoryCharacter],
                                 ignored: Set<String>) -> [NameVariant] {

        struct Entry {
            let text: String            // 원래 표기
            let lower: [Character]      // 소문자 글자 배열 (비교용)
            let lowerString: String
            let characterName: String
        }

        // 등록된 검색어 정리
        var knownLower = Set<String>()
        var entries: [Entry] = []
        for character in characters {
            for term in character.allTerms {
                let low = term.lowercased()
                knownLower.insert(low)
                if term.count >= 2, !entries.contains(where: { $0.lowerString == low }) {
                    entries.append(Entry(text: term, lower: Array(low), lowerString: low, characterName: character.name))
                }
            }
        }
        guard !entries.isEmpty,
              let regex = try? NSRegularExpression(pattern: "[가-힣A-Za-z]{2,}") else { return [] }

        // 1단계: 모든 단어를 모아 (단어 → 횟수, 앞쪽 위치 5곳) 표를 만든다. 같은 단어는 한 번만 평가하면 되므로 빠르다.
        struct TokenInfo {
            var count = 0
            var spots: [(chapterIndex: Int, location: Int)] = []
        }
        var tokens: [String: TokenInfo] = [:]

        for (index, chapter) in chapters.enumerated() {
            let ns = chapter.text as NSString
            regex.enumerateMatches(in: chapter.text, options: [], range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                guard let r = match?.range else { return }
                let token = ns.substring(with: r).lowercased()
                var info = tokens[token] ?? TokenInfo()
                info.count += 1
                if info.spots.count < 5 { info.spots.append((index, r.location)) }
                tokens[token] = info
            }
        }

        // 2단계: 정식 표기가 (접두로) 몇 번 나왔는지.
        var termCounts: [String: Int] = [:]
        for (token, info) in tokens {
            for entry in entries where token.hasPrefix(entry.lowerString) {
                termCounts[entry.text, default: 0] += info.count
            }
        }

        // 3단계: 한 글자 차이 후보 찾기.
        var found: [String: NameVariant] = [:]

        for (token, info) in tokens {
            let chars = Array(token)

            for entry in entries {
                if token.hasPrefix(entry.lowerString) { continue }       // 정식 표기 + 조사

                let length = entry.lower.count
                // 두 글자 이름은 "한 글자 바뀜"만 본다. (길이가 달라지는 비교는 오탐이 너무 많다.)
                let windowLengths = (length == 2) ? [2] : [length, length - 1, length + 1]

                for windowLength in windowLengths where windowLength >= 2 && windowLength <= chars.count {
                    let window = Array(chars[0..<windowLength])
                    guard withinOneEdit(window, entry.lower) else { continue }

                    let windowString = String(window)
                    if knownLower.contains(windowString) { break }        // 다른 등록 이름과 같음 → 후보 아님

                    let key = NameVariant.key(variant: windowString, term: entry.text)
                    if ignored.contains(key) { break }

                    var variant = found[key] ?? NameVariant(variant: windowString,
                                                            term: entry.text,
                                                            characterName: entry.characterName,
                                                            count: 0,
                                                            termCount: 0,
                                                            locations: [])
                    variant.count += info.count
                    for spot in info.spots where variant.locations.count < 5 {
                        let chapter = chapters[spot.chapterIndex]
                        variant.locations.append(VariantLocation(chapterID: chapter.id,
                                                                 chapterTitle: chapter.title,
                                                                 location: spot.location,
                                                                 length: windowLength))
                    }
                    found[key] = variant
                    break          // 같은 단어에서 같은 정식 표기에 대해 후보는 하나만
                }
            }
        }

        // 4단계: 빈도 규칙으로 거르고, "정식 표기에 비해 훨씬 드문 것"부터 보여 준다.
        var result: [NameVariant] = []
        for var variant in found.values {
            variant.termCount = termCounts[variant.term] ?? 0
            guard variant.termCount > 0 else { continue }

            let isTwoLetter = variant.term.count == 2
            let rare = isTwoLetter ? (variant.count * 5 <= variant.termCount)
                                   : (variant.count <= variant.termCount)
            if rare { result.append(variant) }
        }

        result.sort { lhs, rhs in
            let l = Double(lhs.termCount) / Double(max(lhs.count, 1))
            let r = Double(rhs.termCount) / Double(max(rhs.count, 1))
            if l != r { return l > r }
            return lhs.variant < rhs.variant
        }
        return Array(result.prefix(200))
    }

    /// 두 글자 배열이 "한 글자 바뀜 / 한 글자 빠짐 / 한 글자 끼어듦" 중 하나(이하)로 같아질 수 있는가.
    /// (완전히 같은 경우도 true 이므로 호출하는 쪽에서 같은 경우를 먼저 걸러야 한다.)
    static func withinOneEdit(_ a: [Character], _ b: [Character]) -> Bool {
        let la = a.count, lb = b.count
        if abs(la - lb) > 1 { return false }

        var i = 0, j = 0, edits = 0
        while i < la && j < lb {
            if a[i] == b[j] {
                i += 1; j += 1
                continue
            }
            edits += 1
            if edits > 1 { return false }
            if la == lb      { i += 1; j += 1 }      // 바뀜
            else if la > lb  { i += 1 }              // a 에 글자가 하나 더 있음
            else             { j += 1 }              // b 에 글자가 하나 더 있음
        }
        edits += (la - i) + (lb - j)                 // 남은 꼬리
        return edits <= 1
    }

    // MARK: 2) 표기 점검

    static func checkNotation(_ chapters: [ChapterText]) -> (issues: [NotationIssue], summary: [String]) {
        var issues: [NotationIssue] = []
        var summary: [String] = []

        // ---------- 말줄임표 ----------
        // 세 가지 표기: 마침표 세 개 이상 / "…" 한 개 / "……" 두 개 이상
        let styles: [(name: String, pattern: String)] = [
            ("...",  "\\.{3,}"),
            ("…",    "(?<!…)…(?!…)"),
            ("……",   "…{2,}")
        ]
        let regexes = styles.map { try? NSRegularExpression(pattern: $0.pattern) }

        var totals = [Int](repeating: 0, count: styles.count)
        var perChapter: [[Int]] = []

        for chapter in chapters {
            let full = NSRange(location: 0, length: (chapter.text as NSString).length)
            var counts = [Int](repeating: 0, count: styles.count)
            for (i, regex) in regexes.enumerated() {
                counts[i] = regex?.numberOfMatches(in: chapter.text, options: [], range: full) ?? 0
                totals[i] += counts[i]
            }
            perChapter.append(counts)
        }

        let usedStyles = totals.filter { $0 > 0 }.count
        let majority = totals.firstIndex(of: totals.max() ?? 0) ?? 0
        let ellipsisText = styles.indices.map { "\(styles[$0].name) \(totals[$0])회" }.joined(separator: ", ")
        summary.append("말줄임표: \(ellipsisText)" + (usedStyles > 1 ? " → 혼용 (다수 표기: \(styles[majority].name))" : " → 일관됨"))

        if usedStyles > 1 {
            for (index, chapter) in chapters.enumerated() {
                for style in styles.indices where style != majority && perChapter[index][style] > 0 {
                    // 첫 번째 소수 표기 위치를 찾아 이동 지점으로 쓴다.
                    let full = NSRange(location: 0, length: (chapter.text as NSString).length)
                    let first = regexes[style]?.firstMatch(in: chapter.text, options: [], range: full)
                    issues.append(NotationIssue(kind: "말줄임표 혼용",
                                                chapterID: chapter.id,
                                                chapterTitle: chapter.title,
                                                location: first?.range.location ?? 0,
                                                length: first?.range.length ?? 0,
                                                detail: "'\(styles[style].name)' \(perChapter[index][style])회 (다수 표기는 '\(styles[majority].name)')"))
                }
            }
        }

        // ---------- 따옴표 ----------
        let pairs: [(open: Character, close: Character, name: String)] = [
            ("“", "”", "“ ”"),
            ("「", "」", "「 」"),
            ("『", "』", "『 』")
        ]
        var curlyCount = 0, straightCount = 0, cornerCount = 0
        var quoteIssueCount = 0
        let maxQuoteIssues = 150

        for chapter in chapters {
            let ns = chapter.text as NSString
            ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byParagraphs) { paragraph, range, _, _ in
                guard let paragraph, !paragraph.isEmpty else { return }

                var straight = 0
                var opens = [Int](repeating: 0, count: pairs.count)
                var closes = [Int](repeating: 0, count: pairs.count)

                for ch in paragraph {
                    if ch == "\"" { straight += 1; continue }
                    for (i, pair) in pairs.enumerated() {
                        if ch == pair.open  { opens[i] += 1 }
                        if ch == pair.close { closes[i] += 1 }
                    }
                }

                curlyCount += opens[0] + closes[0]
                cornerCount += opens[1] + closes[1] + opens[2] + closes[2]
                straightCount += straight

                guard quoteIssueCount < maxQuoteIssues else { return }
                let preview = min(range.length, 30)

                for (i, pair) in pairs.enumerated() where opens[i] != closes[i] {
                    quoteIssueCount += 1
                    issues.append(NotationIssue(kind: "따옴표 짝 불일치",
                                                chapterID: chapter.id,
                                                chapterTitle: chapter.title,
                                                location: range.location,
                                                length: preview,
                                                detail: "이 문단에서 \(pair.open) \(opens[i])개 ↔ \(pair.close) \(closes[i])개"))
                }
                if straight % 2 == 1 {
                    quoteIssueCount += 1
                    issues.append(NotationIssue(kind: "따옴표 짝 불일치",
                                                chapterID: chapter.id,
                                                chapterTitle: chapter.title,
                                                location: range.location,
                                                length: preview,
                                                detail: "이 문단에서 곧은 따옴표(\")가 \(straight)개 (홀수)"))
                }
            }
        }

        var quoteLine = "큰따옴표: 둥근(“ ”) \(curlyCount)개, 곧은(\") \(straightCount)개"
        if cornerCount > 0 { quoteLine += ", 낫표(「 」『 』) \(cornerCount)개" }
        let quoteStyles = [curlyCount, straightCount, cornerCount].filter { $0 > 0 }.count
        quoteLine += quoteStyles > 1 ? " → 혼용" : " → 일관됨"
        summary.append(quoteLine)

        if quoteIssueCount >= maxQuoteIssues {
            summary.append("따옴표 짝 불일치가 많아 앞의 \(maxQuoteIssues)건만 표시합니다.")
        }

        return (issues, summary)
    }

    // MARK: 3) 인물 등장 현황

    static func appearanceTable(chapters: [ChapterText], characters: [StoryCharacter]) -> [AppearanceRow] {
        let specs = characters.map(CharacterSpec.init)

        var totals: [UUID: Int] = [:]
        var chapterCounts: [UUID: Int] = [:]
        var firstIndex: [UUID: Int] = [:]
        var lastIndex: [UUID: Int] = [:]

        for (index, chapter) in chapters.enumerated() {
            let matches = CharacterHighlighter.findMatches(in: chapter.text, specs: specs)
            var seenHere = Set<UUID>()
            for m in matches {
                totals[m.characterID, default: 0] += 1
                seenHere.insert(m.characterID)
            }
            for id in seenHere {
                chapterCounts[id, default: 0] += 1
                if firstIndex[id] == nil { firstIndex[id] = index }
                lastIndex[id] = index
            }
        }

        return characters.map { c in
            AppearanceRow(id: c.id,
                          name: c.name,
                          total: totals[c.id] ?? 0,
                          chapterCount: chapterCounts[c.id] ?? 0,
                          firstChapter: firstIndex[c.id].map { chapters[$0].title },
                          lastChapter: lastIndex[c.id].map { chapters[$0].title })
        }
    }
}
