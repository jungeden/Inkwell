//
//  ProjectDocument+Analysis.swift
//  Inkwell
//
//  분석·내보내기가 프로젝트에서 "원고를 읽어 가는" 창구.
//   - chapterTexts()      : 모든 챕터를 순서대로 읽는다. (문체 통계, 일관성 점검 입력)
//   - exportBook(...)     : 내보내기 범위(전체 / 한 권 / 현재 챕터)에 맞춰 책 한 권 분량을 만든다.
//   - ignoredVariants     : 일관성 점검에서 "오타 아님"으로 무시한 후보 기억 (consistency.json)
//

import Foundation

/// consistency.json 의 구조.
private struct ConsistencyFile: Codable {
    var schemaVersion: Int = 1
    var ignoredVariants: [String] = []
}

extension ProjectDocument {

    // MARK: 원고 읽기

    /// 전 챕터의 본문을 책 순서대로 읽어 온다. 먼저 열려 있는 모든 창의 미저장 내용을 저장해 최신 상태를 읽는다.
    /// (파일 읽기는 메인 스레드에서 하고, 읽어 온 값으로 하는 계산만 백그라운드에서 한다.)
    func chapterTexts() -> [ChapterText] {
        flushAllSessions()

        var result: [ChapterText] = []
        for volume in meta.volumes {
            for chapter in volume.chapters {
                result.append(ChapterText(id: chapter.id,
                                          title: chapter.title,
                                          volumeTitle: volume.title,
                                          text: (try? readChapter(chapter)) ?? ""))
            }
        }
        return result
    }

    // MARK: 내보내기용 책 만들기

    /// - Parameter currentChapterID: 범위가 `.currentChapter` 일 때 내보낼 챕터.
    func exportBook(scope: ExportScope, currentChapterID: UUID?) throws -> ExportBook {
        let all = chapterTexts()

        let selected: [ChapterText]
        switch scope {
        case .project:
            selected = all
        case .volume(let volumeID):
            guard let volume = meta.volumes.first(where: { $0.id == volumeID }) else {
                throw ExportError.failed("선택한 권을 찾을 수 없습니다.")
            }
            let ids = Set(volume.chapters.map { $0.id })
            selected = all.filter { ids.contains($0.id) }
        case .currentChapter:
            selected = all.filter { $0.id == currentChapterID }
        }

        guard !selected.isEmpty else { throw ExportError.failed("내보낼 챕터가 없습니다.") }

        return ExportBook(title: meta.title,
                          chapters: selected.map {
                              ExportChapter(title: $0.title, volumeTitle: $0.volumeTitle, text: $0.text)
                          })
    }

    // MARK: 무시한 이름 후보 (consistency.json)

    private var consistencyURL: URL { url.appendingPathComponent("consistency.json") }

    func loadConsistency() {
        if let file = loadJSON(ConsistencyFile.self, from: consistencyURL) {
            ignoredVariants = Set(file.ignoredVariants)
        }
    }

    /// 후보를 "오타 아님"으로 기억한다. 다음 점검부터 나오지 않는다.
    func ignoreVariant(_ key: String) throws {
        let old = ignoredVariants
        ignoredVariants.insert(key)
        do {
            try writeJSON(ConsistencyFile(schemaVersion: 1, ignoredVariants: ignoredVariants.sorted()),
                          to: consistencyURL)
        } catch {
            ignoredVariants = old
            throw error
        }
    }

    /// 무시 목록을 전부 비운다. (설정을 잘못 눌렀을 때)
    func clearIgnoredVariants() throws {
        let old = ignoredVariants
        ignoredVariants = []
        do {
            try writeJSON(ConsistencyFile(schemaVersion: 1, ignoredVariants: []), to: consistencyURL)
        } catch {
            ignoredVariants = old
            throw error
        }
    }
}
