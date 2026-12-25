//
//  ProjectDocument+Search.swift
//  Inkwell
//
//  프로젝트 전체(모든 챕터) 검색과 "모두 바꾸기". (3단계: 정규식 지원)
//
//  동작 방식
//   1) 모든 창의 미저장 내용을 먼저 디스크에 저장한다. (flushAllSessions)
//   2) 파일을 읽어서 TextMatcher 로 검색/치환한다. (일반 검색이든 정규식이든 같은 코드 경로)
//   3) 바꾸기는 "실제로 내용이 바뀌는 챕터"마다 바꾸기 전 스냅샷을 먼저 만든다. → 실수해도 이전 버전에서 복원 가능
//   4) 열려 있는 창들은 바뀐 파일을 다시 읽는다. (reloadAllSessions)
//
//  실제 비교 규칙(한글 NFC/NFD, 정규식 옵션 등)은 TextMatcher.swift 의 설명을 보자.
//

import Foundation

/// 검색 결과 한 건.
struct SearchHit: Identifiable {
    let id = UUID()
    let chapterID: UUID
    let chapterTitle: String
    let volumeTitle: String
    /// 챕터 본문 안에서의 위치(NSString 기준 UTF-16 오프셋)와 길이.
    let location: Int
    let length: Int
    /// 화면에 보여 줄 앞/일치/뒤 문맥.
    let before: String
    let match: String
    let after: String
    /// "바꾸면 이렇게 된다"는 미리보기. (정규식이면 $1 같은 참조가 이미 계산된 결과)
    let replacementPreview: String

    /// 길이가 0인 일치인가. (예: `^(?=\S)` 처럼 "위치"만 가리키는 정규식)
    var isEmptyMatch: Bool { length == 0 }
}

/// 검색 결과 전체.
struct SearchResult {
    /// 화면에 보여 줄 결과 (최대 maxHits 건).
    var hits: [SearchHit]
    /// 표시 한도를 넘어서 hits 가 잘렸는가.
    var truncated: Bool
    /// 일치가 하나라도 있는 챕터 수. (한도와 상관없이 전체 기준)
    var chapterCount: Int
    /// 프로젝트 전체의 실제 일치 건수. (한도와 상관없이 전체 기준 → "모두 바꾸기" 확인창에 쓴다.)
    var totalMatches: Int

    static let empty = SearchResult(hits: [], truncated: false, chapterCount: 0, totalMatches: 0)
}

extension ProjectDocument {

    /// 화면에 보여 줄 최대 결과 수.
    private static var maxHits: Int { 500 }

    // MARK: 검색

    func search(matcher: TextMatcher, replacement: String) -> SearchResult {
        guard matcher.isReady else { return .empty }

        flushAllSessions()

        var hits: [SearchHit] = []
        var chapterCount = 0
        var totalMatches = 0

        for volume in meta.volumes {
            for chapter in volume.chapters {
                let text = (try? readChapter(chapter)) ?? ""

                // 표시 한도에 남은 자리만큼만 결과 목록을 만든다.
                let room = ProjectDocument.maxHits - hits.count
                let found = matcher.find(in: text, replacement: replacement, limit: room)

                // 한도에 걸렸다면 이 챕터의 나머지 개수는 "세기만" 한다. (목록은 만들지 않음)
                let countInChapter = found.reachedLimit ? matcher.count(in: text) : found.matches.count
                guard countInChapter > 0 else { continue }

                chapterCount += 1
                totalMatches += countInChapter

                let ns = text as NSString
                for m in found.matches {
                    hits.append(makeHit(chapter: chapter,
                                        volumeTitle: volume.title,
                                        ns: ns,
                                        match: m))
                }
            }
        }

        return SearchResult(hits: hits,
                            truncated: totalMatches > hits.count,
                            chapterCount: chapterCount,
                            totalMatches: totalMatches)
    }

    /// 일치한 위치 앞뒤 24글자를 잘라 한 줄짜리 미리보기를 만든다.
    private func makeHit(chapter: ChapterMeta, volumeTitle: String, ns: NSString, match m: TextMatcher.Match) -> SearchHit {
        let r = m.range
        let context = 24

        let beforeStart = max(0, r.location - context)
        let afterEnd = min(ns.length, NSMaxRange(r) + context)

        let before = ns.substring(with: NSRange(location: beforeStart, length: r.location - beforeStart))
        let matched = ns.substring(with: r)
        let after = ns.substring(with: NSRange(location: NSMaxRange(r), length: afterEnd - NSMaxRange(r)))

        // 줄바꿈은 목록에서 한 줄로 보이도록 눈에 보이는 기호/공백으로 바꾼다.
        func flatten(_ s: String) -> String {
            s.replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
        }

        // 미리보기가 너무 길면(예: 문단 전체를 잡는 정규식) 앞부분만 보여 준다.
        var preview = flatten(m.replacement)
        if preview.count > 60 { preview = String(preview.prefix(60)) + "…" }

        var shownMatch = flatten(matched)
        if shownMatch.count > 80 { shownMatch = String(shownMatch.prefix(80)) + "…" }

        return SearchHit(chapterID: chapter.id,
                         chapterTitle: chapter.title,
                         volumeTitle: volumeTitle,
                         location: r.location,
                         length: r.length,
                         before: flatten(before),
                         match: shownMatch,
                         after: flatten(after),
                         replacementPreview: preview)
    }

    // MARK: 모두 바꾸기

    /// 프로젝트 전체에서 `matcher` 가 찾는 곳을 `replacement` 로 바꾼다.
    /// "바꾼 결과가 원래와 같은" 챕터(예: 같은 글자로 바꾸기)는 건드리지 않고, 개수에도 넣지 않는다.
    /// - Returns: (바뀐 곳 수, 바뀐 챕터 수)
    @discardableResult
    func replaceAll(matcher: TextMatcher, replacement: String) throws -> (replacements: Int, chapters: Int) {
        guard matcher.isReady else { return (0, 0) }

        flushAllSessions()

        var totalReplacements = 0
        var changedChapters = 0

        for chapter in meta.allChapters {
            let text = try readChapter(chapter)

            let count = matcher.count(in: text)
            guard count > 0 else { continue }

            let replaced = matcher.replaced(in: text, with: replacement)
            guard replaced != text else { continue }        // 실제로 달라지는 챕터만 처리

            // 안전장치: 바꾸기 전 내용을 스냅샷으로 남긴다.
            takeSnapshot(chapterID: chapter.id, text: text, force: true)

            try writeChapter(chapter, text: replaced)

            totalReplacements += count
            changedChapters += 1
        }

        // 열려 있는 창들을 새 내용으로 갱신하고, 글자 수·오늘 기록을 다시 맞춘다.
        reloadAllSessions()
        recountAfterBulkChange()

        return (totalReplacements, changedChapters)
    }
}
