//
//  ProjectDocument.swift
//  Inkwell
//
//  "프로젝트 폴더 하나"를 대표하는 공유 객체. 같은 프로젝트를 연 모든 창이 이 객체를 함께 쓴다.
//
//  책임
//   - project.json (제목, 권/챕터 구조, 설정) 읽기/쓰기, v1 → v2 변환
//   - 챕터 본문 파일 읽기/쓰기
//   - 권/챕터 추가·이름 변경·이동·삭제
//   - 챕터별 글자 수 집계와 "오늘 쓴 글자 수"(stats.json)
//   - "어느 창이 어느 챕터를 열고 있는가" 기록 → 같은 챕터를 두 창에서 동시에 편집하는 사고 방지
//   - (확장 파일) 스냅샷 백업, 프로젝트 전체 검색/바꾸기
//
//  "편집 중인 본문"은 여기에 없다. 그건 창마다 따로 있는 EditorSession 이 들고 있다.
//

import SwiftUI
import Combine   // @Published / ObservableObject 는 Combine 소속이라 파일마다 명시적으로 import 해야 한다.

// MARK: - 오류

enum ProjectError: LocalizedError {
    case newerVersion(Int)
    case volumeNotEmpty
    case lastVolume
    case noVolume

    var errorDescription: String? {
        switch self {
        case .newerVersion(let v):
            return "이 프로젝트는 더 새로운 버전(스키마 \(v))의 Inkwell 로 만들어졌습니다. 앱을 업데이트한 뒤 열어 주세요. (데이터 보호를 위해 열지 않았습니다.)"
        case .volumeNotEmpty:
            return "챕터가 남아 있는 권은 삭제할 수 없습니다. 챕터를 다른 권으로 옮기거나 삭제한 뒤 다시 시도하세요."
        case .lastVolume:
            return "마지막 하나 남은 권은 삭제할 수 없습니다."
        case .noVolume:
            return "챕터를 넣을 권이 없습니다."
        }
    }
}

// MARK: - 문서

@MainActor
final class ProjectDocument: ObservableObject {

    // MARK: 상태

    /// 프로젝트 폴더.
    let url: URL

    /// project.json 의 내용. 창들이 이 값을 보고 사이드바를 그린다.
    @Published private(set) var meta: ProjectMeta

    /// 챕터별 글자 수(공백 포함). 편집 중인 챕터는 타이핑할 때마다 갱신된다.
    @Published private(set) var chapterCharCounts: [UUID: Int] = [:]

    /// 일별 집필 기록.
    @Published private(set) var stats = StatsFile()

    /// 등장인물 (characters.json). 저장·수정 로직은 ProjectDocument+Story.swift 에 있다.
    /// 다른 파일의 확장에서 값을 바꿀 수 있도록 private(set) 을 붙이지 않았다. (화면은 읽기만 한다.)
    @Published var characters: [StoryCharacter] = []

    /// 설정 노트 목록 (notes.json).
    @Published var settingNotes: [SettingNote] = []

    /// 일관성 점검에서 "오타가 아니다"라고 사용자가 무시한 이름 표기 후보 (consistency.json). 키 형식: "변형|정식표기".
    @Published var ignoredVariants: Set<String> = []

    /// 인물 관계 목록 (relations.json). 저장·수정은 ProjectDocument+Relations.swift.
    @Published var relations: [CharacterRelation] = []

    /// 관계 종류 목록 (relations.json 의 kinds). 편집 코드는 ProjectDocument+Relations.swift.
    @Published var relationKinds: [RelationKind] = RelationKind.builtIns

    /// 관계도에서 인물 노드가 놓인 위치(가상 평면 좌표). relations.json 에 함께 저장된다.
    @Published var graphPositions: [UUID: GraphPoint] = [:]

    let fm = FileManager.default

    /// stats.json 에 아직 쓰지 않은 변경이 있는가.
    private var statsDirty = false

    /// 이 문서를 보고 있는 창(세션)들. 약한 참조라서 창이 닫히면 자동으로 사라진다.
    private struct WeakSession { weak var session: EditorSession? }
    private var sessions: [WeakSession] = []

    // MARK: 초기화

    /// 폴더를 프로젝트로 연다. project.json 이 없으면 새 프로젝트로 초기화한다.
    init(url: URL) throws {
        let fm = FileManager.default
        let metaFile = url.appendingPathComponent("project.json")

        var loaded: ProjectMeta
        var isNewProject = false

        if fm.fileExists(atPath: metaFile.path) {
            let data = try Data(contentsOf: metaFile)
            loaded = try JSONDecoder().decode(ProjectMeta.self, from: data)

            // 더 새로운 앱으로 만든 프로젝트를 옛 앱이 저장하면 데이터가 깨질 수 있어 열지 않는다.
            if loaded.schemaVersion > ProjectMeta.currentSchemaVersion {
                throw ProjectError.newerVersion(loaded.schemaVersion)
            }

            // 구버전 파일이면 변환(덮어쓰기) 전에 원본을 백업해 둔다.
            if let from = loaded.migratedFromVersion {
                let backupDir = url.appendingPathComponent(".inkwell/backup", isDirectory: true)
                try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
                let backupFile = backupDir.appendingPathComponent("project.v\(from).json")
                if fm.fileExists(atPath: backupFile.path) { try fm.removeItem(at: backupFile) }
                try fm.copyItem(at: metaFile, to: backupFile)
            }
        } else {
            loaded = ProjectMeta(title: url.lastPathComponent)
            isNewProject = true
        }

        // 권이 하나도 없는 이상한 파일 방어.
        if loaded.volumes.isEmpty {
            loaded.volumes = [VolumeMeta(title: "")]
        }

        // 필요한 폴더 만들기.
        try fm.createDirectory(at: url.appendingPathComponent("chapters", isDirectory: true),
                               withIntermediateDirectories: true)
        try fm.createDirectory(at: url.appendingPathComponent(".inkwell", isDirectory: true),
                               withIntermediateDirectories: true)

        self.url = url
        self.meta = loaded

        // ----- 여기부터 모든 저장 프로퍼티가 초기화되어 self 의 메서드를 쓸 수 있다. -----

        // 새 프로젝트이거나, 변환이 일어났다면 저장.
        if isNewProject || loaded.migratedFromVersion != nil {
            try saveMeta()
        }

        // 챕터가 하나도 없으면 첫 챕터를 만든다.
        if meta.allChapters.isEmpty {
            _ = try addChapter(title: "1화", toVolume: nil)
        }

        // 일별 기록 불러오기 (실패해도 치명적이지 않으므로 try?).
        if let data = try? Data(contentsOf: statsURL),
           let decoded = try? JSONDecoder().decode(StatsFile.self, from: data) {
            self.stats = decoded
        }

        // 등장인물·설정 노트 불러오기 (ProjectDocument+Story.swift)
        loadStory()

        refreshAllChapterCounts()
        ensureTodayRecord()
        recordCurrentTotal()
    }

    // MARK: 경로 도우미

    private var metaURL: URL { url.appendingPathComponent("project.json") }
    private var statsURL: URL { url.appendingPathComponent("stats.json") }
    private var chaptersDirURL: URL { url.appendingPathComponent("chapters", isDirectory: true) }

    func chapterURL(_ chapter: ChapterMeta) -> URL {
        chaptersDirURL.appendingPathComponent(chapter.fileName)
    }

    // MARK: 조회

    func chapter(_ id: UUID) -> ChapterMeta? {
        for volume in meta.volumes {
            if let found = volume.chapters.first(where: { $0.id == id }) { return found }
        }
        return nil
    }

    /// 챕터가 속한 권.
    func volume(containing chapterID: UUID) -> VolumeMeta? {
        meta.volumes.first { volume in volume.chapters.contains { $0.id == chapterID } }
    }

    // MARK: 본문 파일 입출력

    /// 챕터 본문을 읽는다. 파일이 아직 없으면 빈 문자열.
    func readChapter(_ chapter: ChapterMeta) throws -> String {
        let file = chapterURL(chapter)
        guard fm.fileExists(atPath: file.path) else { return "" }
        return try String(contentsOf: file, encoding: .utf8)
    }

    /// 챕터 본문을 원자적으로 쓴다. (임시 파일에 쓰고 교체 → 저장 도중 종료돼도 원본이 깨지지 않음)
    func writeChapter(_ chapter: ChapterMeta, text: String) throws {
        try text.write(to: chapterURL(chapter), atomically: true, encoding: .utf8)
    }

    // MARK: 메타데이터 저장

    /// project.json 저장.
    private func saveMeta() throws {
        var out = meta
        out.schemaVersion = ProjectMeta.currentSchemaVersion

        let encoder = JSONEncoder()
        // 사람이 읽기 쉽고 git diff 가 깔끔하도록 정렬·들여쓰기.
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(out)
        try data.write(to: metaURL, options: .atomic)
    }

    /// 메타데이터를 교체하고 저장한다. 저장에 실패하면 메모리 상태도 원래대로 되돌린다.
    private func commit(_ newMeta: ProjectMeta) throws {
        let old = meta
        meta = newMeta
        do {
            try saveMeta()
        } catch {
            meta = old
            throw error
        }
    }

    // MARK: 챕터 관리

    /// 새 챕터를 만든다. `volumeID` 가 nil 이면 마지막 권에 넣는다.
    func addChapter(title: String?, toVolume volumeID: UUID?) throws -> UUID {
        var m = meta

        var volumeIndex = m.volumes.count - 1
        if let volumeID, let found = m.volumes.firstIndex(where: { $0.id == volumeID }) {
            volumeIndex = found
        }
        guard m.volumes.indices.contains(volumeIndex) else { throw ProjectError.noVolume }

        let number = m.allChapters.count + 1
        let chapter = ChapterMeta(title: title ?? "\(number)화")

        // 빈 파일을 먼저 만들어 둔다.
        try "".write(to: chapterURL(chapter), atomically: true, encoding: .utf8)

        m.volumes[volumeIndex].chapters.append(chapter)
        try commit(m)

        chapterCharCounts[chapter.id] = 0
        return chapter.id
    }

    func renameChapter(_ id: UUID, to newTitle: String) throws {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var m = meta
        for vi in m.volumes.indices {
            if let ci = m.volumes[vi].chapters.firstIndex(where: { $0.id == id }) {
                m.volumes[vi].chapters[ci].title = trimmed
                try commit(m)
                return
            }
        }
    }

    /// 한 권 안에서 챕터 순서 변경 (사이드바 드래그).
    func moveChapters(inVolume volumeID: UUID, from source: IndexSet, to destination: Int) throws {
        var m = meta
        guard let vi = m.volumes.firstIndex(where: { $0.id == volumeID }) else { return }
        m.volumes[vi].chapters.move(fromOffsets: source, toOffset: destination)
        try commit(m)
    }

    /// 챕터를 다른 권의 맨 뒤로 옮긴다.
    func moveChapter(_ chapterID: UUID, toVolume targetID: UUID) throws {
        var m = meta
        guard let target = m.volumes.firstIndex(where: { $0.id == targetID }) else { return }

        for vi in m.volumes.indices {
            if let ci = m.volumes[vi].chapters.firstIndex(where: { $0.id == chapterID }) {
                if vi == target { return }                       // 이미 그 권에 있음
                let chapter = m.volumes[vi].chapters.remove(at: ci)
                m.volumes[target].chapters.append(chapter)
                try commit(m)
                return
            }
        }
    }

    /// 챕터 삭제. 파일은 영구 삭제하지 않고 휴지통으로 보낸다. (스냅샷은 .inkwell 에 남는다.)
    func deleteChapter(_ id: UUID) throws {
        var m = meta
        var removed: ChapterMeta?

        for vi in m.volumes.indices {
            if let ci = m.volumes[vi].chapters.firstIndex(where: { $0.id == id }) {
                removed = m.volumes[vi].chapters.remove(at: ci)
                break
            }
        }
        guard let chapter = removed else { return }

        try commit(m)
        try? fm.trashItem(at: chapterURL(chapter), resultingItemURL: nil)

        chapterCharCounts[id] = nil
        ensureTodayRecord()
        recordCurrentTotal()
    }

    // MARK: 권(부) 관리

    @discardableResult
    func addVolume(title: String) throws -> UUID {
        var m = meta
        let volume = VolumeMeta(title: title)
        m.volumes.append(volume)
        try commit(m)
        return volume.id
    }

    func renameVolume(_ id: UUID, to newTitle: String) throws {
        var m = meta
        guard let vi = m.volumes.firstIndex(where: { $0.id == id }) else { return }
        // 권 제목은 빈 문자열도 허용("미분류").
        m.volumes[vi].title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        try commit(m)
    }

    /// 권 순서를 위(-1)/아래(+1)로 옮긴다.
    func moveVolume(_ id: UUID, by delta: Int) throws {
        var m = meta
        guard let index = m.volumes.firstIndex(where: { $0.id == id }) else { return }
        let newIndex = index + delta
        guard m.volumes.indices.contains(newIndex) else { return }
        m.volumes.swapAt(index, newIndex)
        try commit(m)
    }

    /// 권 삭제. 안전을 위해 "비어 있는 권"만, 그리고 "마지막 하나가 아닐 때"만 허용한다.
    func deleteVolume(_ id: UUID) throws {
        var m = meta
        guard let index = m.volumes.firstIndex(where: { $0.id == id }) else { return }
        guard m.volumes[index].chapters.isEmpty else { throw ProjectError.volumeNotEmpty }
        guard m.volumes.count > 1 else { throw ProjectError.lastVolume }
        m.volumes.remove(at: index)
        try commit(m)
    }

    // MARK: 프로젝트 설정

    func updateSettings(title: String, dailyGoal: Int, dayStartHour: Int) throws {
        var m = meta
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { m.title = trimmed }
        m.dailyGoal = max(0, dailyGoal)
        m.dayStartHour = min(max(dayStartHour, 0), 12)
        try commit(m)
    }

    // MARK: 글자 수 / 일별 집필량

    /// "yyyy-MM-dd" 형식의 날짜 키 변환기. (만드는 비용이 커서 하나만 만들어 재사용)
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")   // 사용자 언어 설정과 무관하게 항상 같은 형식
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// 날짜 → 통계 키. 하루 시작 시각(dayStartHour)만큼 시간을 뒤로 밀어서 계산한다.
    /// 예) 시작 시각 4시: 12/24 새벽 02:00 → "2026-12-23"
    func dayKey(for date: Date = Date()) -> String {
        let shifted = Calendar.current.date(byAdding: .hour, value: -meta.dayStartHour, to: date) ?? date
        return ProjectDocument.dayFormatter.string(from: shifted)
    }

    /// 전체 원고 글자 수(공백 포함).
    var totalCharCount: Int {
        chapterCharCounts.values.reduce(0, +)
    }

    /// 오늘 쓴 글자 수 (전체 글자 수의 하루 순증가량).
    var todayWritten: Int {
        stats.days[dayKey()]?.written ?? 0
    }

    /// 오늘 포함, 하루 목표를 연속으로 달성한 일수. 오늘 아직 못 채웠다면 어제까지의 연속 일수.
    var goalStreak: Int {
        let goal = meta.dailyGoal
        guard goal > 0 else { return 0 }

        var streak = 0
        var cursor = Date()

        if (stats.days[dayKey(for: cursor)]?.written ?? 0) >= goal { streak += 1 }

        // 어제부터 하루씩 거슬러 올라가며, 처음 목표 미달인 날에서 멈춘다.
        while let previous = Calendar.current.date(byAdding: .day, value: -1, to: cursor) {
            cursor = previous
            if (stats.days[dayKey(for: cursor)]?.written ?? 0) >= goal {
                streak += 1
            } else {
                break
            }
        }
        return streak
    }

    /// 편집 중인 챕터의 글자 수를 갱신한다. (타이핑할 때마다 호출)
    func updateCount(chapterID: UUID, count: Int) {
        // 순서가 중요하다: "바뀌기 전" 전체 글자 수를 오늘의 기준선으로 먼저 기록해야 한다.
        ensureTodayRecord()
        chapterCharCounts[chapterID] = count
        recordCurrentTotal()
    }

    /// 오늘 기록이 없으면 "지금의 전체 글자 수"를 기준선으로 새로 만든다.
    private func ensureTodayRecord() {
        let key = dayKey()
        if stats.days[key] == nil {
            let total = totalCharCount
            stats.days[key] = DayRecord(baselineTotal: total, currentTotal: total)
            statsDirty = true
        }
    }

    /// 오늘 기록의 currentTotal 을 현재 전체 글자 수로 맞춘다.
    private func recordCurrentTotal() {
        let key = dayKey()
        guard var record = stats.days[key] else { return }
        let total = totalCharCount
        if record.currentTotal != total {
            record.currentTotal = total
            stats.days[key] = record
            statsDirty = true
        }
    }

    /// stats.json 저장 (변경이 있을 때만). 실패해도 글 저장과는 무관하므로 조용히 넘어간다.
    func flushStats() {
        guard statsDirty else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(stats).write(to: statsURL, options: .atomic)
            statsDirty = false
        } catch {
            // 통계는 재계산 가능한 부가 정보이므로 사용자에게 알리지 않는다.
        }
    }

    /// 모든 챕터 파일을 읽어 글자 수를 다시 센다. (프로젝트를 열 때, 전체 바꾸기 직후)
    func refreshAllChapterCounts() {
        var counts: [UUID: Int] = [:]
        for chapter in meta.allChapters {
            let content = (try? readChapter(chapter)) ?? ""
            counts[chapter.id] = TextStats(content).charsWithSpaces
        }
        chapterCharCounts = counts
    }

    /// 전체 바꾸기처럼 여러 챕터가 한꺼번에 바뀐 뒤 글자 수와 오늘 기록을 맞춘다.
    func recountAfterBulkChange() {
        ensureTodayRecord()
        refreshAllChapterCounts()
        recordCurrentTotal()
        flushStats()
    }

    // MARK: 창(세션) 관리 — 같은 챕터를 두 창에서 동시에 열지 못하게 하는 장치

    func register(_ session: EditorSession) {
        sessions.removeAll { $0.session == nil }
        if !sessions.contains(where: { $0.session === session }) {
            sessions.append(WeakSession(session: session))
        }
    }

    func unregister(_ session: EditorSession) {
        sessions.removeAll { $0.session == nil || $0.session === session }
    }

    private var liveSessions: [EditorSession] {
        sessions.compactMap { $0.session }
    }

    /// 이 챕터를 지금 열고 있는 창. 없으면 nil.
    func owner(of chapterID: UUID) -> EditorSession? {
        liveSessions.first { $0.loadedChapterID == chapterID }
    }

    /// 모든 창의 미저장 내용을 디스크에 쓴다. (검색·바꾸기 직전에 호출)
    func flushAllSessions() {
        for session in liveSessions { session.saveNow() }
    }

    /// 모든 창이 현재 챕터를 디스크에서 다시 읽는다. (전체 바꾸기 직후에 호출)
    func reloadAllSessions() {
        for session in liveSessions { session.reloadCurrentChapterFromDisk() }
    }
}
