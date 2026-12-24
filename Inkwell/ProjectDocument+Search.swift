//
//  ProjectDocument+Search.swift
//  Inkwell
//
//  프로젝트 전체(모든 챕터) 검색과 "모두 바꾸기".
//
//  동작 방식
//   1) 모든 창의 미저장 내용을 먼저 디스크에 저장한다. (flushAllSessions)
//   2) 파일을 읽어서 검색/치환한다.
//   3) 바꾸기는 바뀌는 챕터마다 "바꾸기 전 스냅샷"을 먼저 만든다. → 실수해도 이전 버전에서 복원 가능
//   4) 열려 있는 창들은 바뀐 파일을 다시 읽는다. (reloadAllSessions)
//
//  비교 방식: NSString 의 기본 비교(literal 옵션 없음)를 쓰므로
//  한글이 "조합형(NFC)"이든 "분해형(NFD)"이든 같은 글자로 취급한다.
//  (맥에서 복사한 글자가 분해형인 경우가 있어서 중요하다.)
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
}

/// 검색 결과 전체.
struct SearchResult {
    var hits: [SearchHit]
    /// 표시 한도를 넘어서 잘렸는가.
    var truncated: Bool
    /// 결과가 걸린 챕터 수.
    var chapterCount: Int

    static let empty = SearchResult(hits: [], truncated: false, chapterCount: 0)
}

extension ProjectDocument {

    /// 화면에 보여 줄 최대 결과 수.
    private static var maxHits: Int { 500 }

    private func options(ignoreCase: Bool) -> NSString.CompareOptions {
        ignoreCase ? [.caseInsensitive] : []
    }

    // MARK: 검색

    func search(query: String, ignoreCase: Bool) -> SearchResult {
        guard !query.isEmpty else { return .empty }

        flushAllSessions()

        var hits: [SearchHit] = []
        var truncated = false
        var chapterCount = 0

        outer: for volume in meta.volumes {
            for chapter in volume.chapters {
                let text = (try? readChapter(chapter)) ?? ""
                let ns = text as NSString

                var foundInChapter = false
                var searchRange = NSRange(location: 0, length: ns.length)

                while searchRange.length > 0 {
                    let r = ns.range(of: query, options: options(ignoreCase: ignoreCase), range: searchRange)
                    if r.location == NSNotFound || r.length == 0 { break }

                    foundInChapter = true
                    hits.append(makeHit(chapter: chapter, volumeTitle: volume.title, ns: ns, range: r))

                    if hits.count >= ProjectDocument.maxHits {
                        truncated = true
                        if foundInChapter { chapterCount += 1 }
                        break outer
                    }

                    // 다음 검색은 방금 찾은 곳 바로 뒤부터.
                    let next = NSMaxRange(r)
                    searchRange = NSRange(location: next, length: ns.length - next)
                }

                if foundInChapter { chapterCount += 1 }
            }
        }

        return SearchResult(hits: hits, truncated: truncated, chapterCount: chapterCount)
    }

    /// 일치한 위치 앞뒤 24글자를 잘라 한 줄짜리 미리보기를 만든다.
    private func makeHit(chapter: ChapterMeta, volumeTitle: String, ns: NSString, range r: NSRange) -> SearchHit {
        let context = 24

        let beforeStart = max(0, r.location - context)
        let afterEnd = min(ns.length, NSMaxRange(r) + context)

        let before = ns.substring(with: NSRange(location: beforeStart, length: r.location - beforeStart))
        let match = ns.substring(with: r)
        let after = ns.substring(with: NSRange(location: NSMaxRange(r), length: afterEnd - NSMaxRange(r)))

        // 줄바꿈은 목록에서 한 줄로 보이도록 공백으로 바꾼다.
        func flatten(_ s: String) -> String {
            s.replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
        }

        return SearchHit(chapterID: chapter.id,
                         chapterTitle: chapter.title,
                         volumeTitle: volumeTitle,
                         location: r.location,
                         length: r.length,
                         before: flatten(before),
                         match: flatten(match),
                         after: flatten(after))
    }

    // MARK: 모두 바꾸기

    /// 프로젝트 전체에서 `query` 를 `replacement` 로 바꾼다.
    /// - Returns: (바뀐 곳 수, 바뀐 챕터 수)
    @discardableResult
    func replaceAll(query: String, replacement: String, ignoreCase: Bool) throws -> (replacements: Int, chapters: Int) {
        guard !query.isEmpty else { return (0, 0) }

        flushAllSessions()

        var totalReplacements = 0
        var changedChapters = 0
        let opts = options(ignoreCase: ignoreCase)

        for chapter in meta.allChapters {
            let text = try readChapter(chapter)
            let ns = text as NSString

            // 먼저 몇 군데인지 센다.
            var count = 0
            var searchRange = NSRange(location: 0, length: ns.length)
            while searchRange.length > 0 {
                let r = ns.range(of: query, options: opts, range: searchRange)
                if r.location == NSNotFound || r.length == 0 { break }
                count += 1
                let next = NSMaxRange(r)
                searchRange = NSRange(location: next, length: ns.length - next)
            }
            guard count > 0 else { continue }

            // 안전장치: 바꾸기 전 내용을 스냅샷으로 남긴다.
            takeSnapshot(chapterID: chapter.id, text: text, force: true)

            let replaced = text.replacingOccurrences(of: query, with: replacement, options: opts)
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
