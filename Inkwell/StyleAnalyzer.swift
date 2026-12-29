//
//  StyleAnalyzer.swift
//  Inkwell
//
//  "문체 통계" — 글의 호흡을 숫자로 보여 준다. 순수 계산 코드라 백그라운드 스레드에서 돌려도 안전하다.
//
//  보여 주는 것
//   - 문장 수, 평균 문장 길이, 가장 긴 문장, 문장 길이 분포(짧은 문장/긴 문장이 얼마나 섞였나)
//   - 문단 수, 평균 문단 길이
//   - 대사 비율: 따옴표 안의 글자가 전체에서 차지하는 비율
//   - 자주 쓴 단어 / 자주 쓴 문장 끝 표현 / 자주 쓴 문장 시작 단어 → 버릇(문체 습관) 찾기용
//
//  한계 (형태소 분석기를 쓰지 않는 단순 계산이다)
//   - 문장 나누기는 . ! ? … 기준의 근사치다. 소수점·약어("3.5")에서 어긋날 수 있다.
//   - 단어는 공백/기호로 나눈 "어절"이다. "세진이", "세진은" 은 서로 다른 단어로 센다. (조사 분리 안 함)
//   - 문장 끝 표현은 문장 마지막 두 글자("했다", "였다", "니다")를 그대로 센다.
//

import Foundation

/// 순위표 한 줄.
nonisolated struct Tally: Identifiable {
    let key: String
    let count: Int
    var id: String { key }
}

nonisolated struct StyleStats {
    /// 공백을 뺀 글자 수.
    var characters = 0
    var paragraphs = 0
    var sentences = 0
    var avgSentenceLength = 0.0
    var avgParagraphLength = 0.0
    /// 0.0 ~ 1.0
    var dialogueRatio = 0.0
    var longestSentence = ""
    var longestSentenceLength = 0
    /// 문장 길이 분포: [≤20자, 21~40자, 41~80자, 81자 이상]
    var lengthBuckets = [0, 0, 0, 0]
    var topWords: [Tally] = []
    var topEndings: [Tally] = []
    var topStarts: [Tally] = []
}

/// 챕터별 표의 한 줄.
nonisolated struct ChapterStyleRow: Identifiable {
    let id: UUID
    let title: String
    let characters: Int
    let sentences: Int
    let avgSentenceLength: Double
    let dialogueRatio: Double
}

nonisolated struct StyleReport {
    var overall: StyleStats
    var rows: [ChapterStyleRow]
}

nonisolated enum StyleAnalyzer {

    static let bucketLabels = ["20자 이하", "21~40자", "41~80자", "81자 이상"]

    // MARK: 프로젝트 전체

    static func analyzeProject(_ chapters: [ChapterText]) -> StyleReport {
        // 전체 통계는 모든 챕터를 이어 붙여 한 번에 계산한다. (순위표가 프로젝트 전체 기준이 되도록)
        let joined = chapters.map { $0.text }.joined(separator: "\n")
        let overall = analyze(joined, rankings: true)

        let rows = chapters.map { chapter -> ChapterStyleRow in
            let s = analyze(chapter.text, rankings: false)
            return ChapterStyleRow(id: chapter.id,
                                   title: chapter.title,
                                   characters: s.characters,
                                   sentences: s.sentences,
                                   avgSentenceLength: s.avgSentenceLength,
                                   dialogueRatio: s.dialogueRatio)
        }
        return StyleReport(overall: overall, rows: rows)
    }

    // MARK: 글 한 덩어리

    /// - Parameter rankings: false 면 순위표(단어·끝 표현·시작 단어)를 건너뛴다. (챕터별 표에서는 불필요하고 느리다.)
    static func analyze(_ text: String, rankings: Bool) -> StyleStats {
        var stats = StyleStats()

        let paragraphs = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        stats.paragraphs = paragraphs.count

        var totalChars = 0
        var dialogueChars = 0
        var sentenceLengthSum = 0

        var endings: [String: Int] = [:]
        var starts: [String: Int] = [:]

        let quoteTrim = CharacterSet(charactersIn: "“”\"‘’'「」『』()（）[]")

        for paragraph in paragraphs {
            totalChars += nonSpaceCount(paragraph)
            dialogueChars += dialogueCount(paragraph)

            for sentence in splitSentences(paragraph) {
                let length = nonSpaceCount(sentence)
                guard length > 0 else { continue }

                stats.sentences += 1
                sentenceLengthSum += length

                switch length {
                case ...20: stats.lengthBuckets[0] += 1
                case 21...40: stats.lengthBuckets[1] += 1
                case 41...80: stats.lengthBuckets[2] += 1
                default: stats.lengthBuckets[3] += 1
                }

                if length > stats.longestSentenceLength {
                    stats.longestSentenceLength = length
                    stats.longestSentence = sentence
                }

                if rankings {
                    // 문장 끝 표현: 끝의 기호·따옴표를 떼고 마지막 한글 두 글자
                    let hangul = sentence.filter { isHangul($0) }
                    if hangul.count >= 2 {
                        let tail = String(hangul.suffix(2))
                        endings[tail, default: 0] += 1
                    }

                    // 문장 시작 단어: 첫 어절에서 앞쪽 따옴표 제거
                    if let first = sentence.split(whereSeparator: { $0.isWhitespace }).first {
                        let word = String(first).trimmingCharacters(in: quoteTrim)
                        if word.count >= 1 { starts[word, default: 0] += 1 }
                    }
                }
            }
        }

        stats.characters = totalChars
        if stats.sentences > 0 { stats.avgSentenceLength = Double(sentenceLengthSum) / Double(stats.sentences) }
        if stats.paragraphs > 0 { stats.avgParagraphLength = Double(totalChars) / Double(stats.paragraphs) }
        if totalChars > 0 { stats.dialogueRatio = Double(dialogueChars) / Double(totalChars) }

        // 긴 문장은 목록에서 한 줄로 보이게 잘라 둔다.
        if stats.longestSentence.count > 120 {
            stats.longestSentence = String(stats.longestSentence.prefix(120)) + "…"
        }

        if rankings {
            stats.topWords = topWords(in: text, limit: 20)
            stats.topEndings = top(endings, limit: 10, minCount: 2)
            stats.topStarts = top(starts, limit: 10, minCount: 2)
        }
        return stats
    }

    // MARK: 도우미

    private static func isHangul(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first else { return false }
        return (0xAC00...0xD7A3).contains(scalar.value)
    }

    private static func nonSpaceCount(_ s: String) -> Int {
        s.reduce(0) { $0 + ($1.isWhitespace ? 0 : 1) }
    }

    /// 한 문단을 문장들로 나눈다.
    /// - . ! ? 。 ！ ？ 와 그 뒤에 붙는 닫는 따옴표·괄호까지 한 문장으로 묶는다.
    /// - 말줄임표(… 또는 마침표 둘 이상)는 "뒤에 공백이 오거나 문단이 끝날 때만" 문장 끝으로 본다.
    ///   ("그는……말했다" 처럼 붙여 쓴 말줄임표는 문장 중간의 쉼표 역할이므로)
    private static func splitSentences(_ paragraph: String) -> [String] {
        let terminators: Set<Character> = [".", "!", "?", "。", "！", "？", "…"]
        let closers: Set<Character> = ["”", "’", "」", "』", "\"", "'", ")", "）", "]"]

        let chars = Array(paragraph)
        var result: [String] = []
        var current = ""
        var i = 0

        func flush() {
            let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { result.append(trimmed) }
            current = ""
        }

        while i < chars.count {
            let c = chars[i]
            current.append(c)
            i += 1

            guard terminators.contains(c) else { continue }

            // 끝 기호 덩어리 전체를 먼저 읽는다.
            var run = [c]
            while i < chars.count, terminators.contains(chars[i]) {
                current.append(chars[i]); run.append(chars[i]); i += 1
            }
            let isEllipsis = run.contains("…") || (run.count >= 2 && run.allSatisfy { $0 == "." })

            // 닫는 따옴표/괄호도 같은 문장에 붙인다.
            while i < chars.count, closers.contains(chars[i]) {
                current.append(chars[i]); i += 1
            }

            // 붙여 쓴 말줄임표는 문장 끝이 아니다.
            if isEllipsis, i < chars.count, !chars[i].isWhitespace { continue }

            flush()
        }
        flush()
        return result
    }

    /// 문단 안에서 따옴표로 둘러싸인 글자 수. (문단마다 상태를 초기화 → 닫는 따옴표를 빠뜨려도 다음 문단으로 번지지 않는다.)
    private static func dialogueCount(_ paragraph: String) -> Int {
        var depth = 0
        var inStraight = false
        var count = 0

        for c in paragraph {
            switch c {
            case "“", "「", "『":
                depth += 1
            case "”", "」", "』":
                depth = max(0, depth - 1)
            case "\"":
                inStraight.toggle()
            default:
                if !c.isWhitespace, depth > 0 || inStraight { count += 1 }
            }
        }
        return count
    }

    private static func topWords(in text: String, limit: Int) -> [Tally] {
        guard let regex = try? NSRegularExpression(pattern: "[가-힣]{2,}") else { return [] }
        let ns = text as NSString
        var counts: [String: Int] = [:]
        regex.enumerateMatches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let r = match?.range else { return }
            counts[ns.substring(with: r), default: 0] += 1
        }
        return top(counts, limit: limit, minCount: 2)
    }

    private static func top(_ counts: [String: Int], limit: Int, minCount: Int) -> [Tally] {
        counts
            .filter { $0.value >= minCount }
            .sorted { lhs, rhs in
                lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key < rhs.key
            }
            .prefix(limit)
            .map { Tally(key: $0.key, count: $0.value) }
    }
}
