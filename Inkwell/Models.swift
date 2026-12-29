//
//  Models.swift
//  Inkwell — 집필 특화 macOS 에디터 (2단계)
//
//  "디스크에 저장되는 데이터"의 모양을 정의한다. 모두 Codable → JSON 으로 그대로 저장/복원.
//
//  설계 원칙 (자세한 내용은 DESIGN.md)
//   1) 글 본문은 항상 "평범한 .md 파일". 앱이 없어도 글은 열린다.
//   2) 순서·제목·설정 같은 메타데이터만 project.json 에 둔다.
//   3) JSON 에는 schemaVersion 을 넣어, 구조가 바뀌어도 이전 파일을 읽을 수 있게 한다.
//
//  스키마 변경 이력
//   v1 : { chapters: [ ... ] }                       ← 1단계 (챕터 평면 목록)
//   v2 : { volumes: [ { chapters: [ ... ] } ] }       ← 2단계 (권/부 계층, 하루 시작 시각)
//        v1 파일은 "제목이 빈 권 하나"에 모든 챕터를 담는 형태로 자동 변환된다.
//

import Foundation

// MARK: - 프로젝트 메타데이터 (project.json)

/// 프로젝트 하나(= 폴더 하나)의 메타데이터. 폴더의 `project.json` 에 저장된다.
struct ProjectMeta: Codable {

    /// 파일 형식 버전. 읽을 때 이 값을 보고 변환(migration)한다.
    var schemaVersion: Int

    /// 작품 제목 (처음에는 폴더 이름).
    var title: String

    /// 권/부 목록. **배열 순서가 곧 권의 순서**, 각 권 안의 `chapters` 순서가 챕터 순서다.
    /// 항상 1개 이상 존재한다. (권을 쓰지 않는 작품은 "제목이 빈 권" 하나만 둔다.)
    var volumes: [VolumeMeta]

    /// 하루 목표 글자 수 (상태바의 진행 바에 사용).
    var dailyGoal: Int

    /// "하루"가 시작되는 시각(0~12). 기본 4 → 새벽 3시에 쓴 글은 "전날"로 집계한다.
    var dayStartHour: Int

    /// 디스크에서 읽은 파일이 구버전이었다면 그 버전 번호. (저장되지 않는 임시 값)
    /// 값이 있으면 문서를 열 때 변환 전 파일을 백업한다.
    var migratedFromVersion: Int?

    /// 현재 앱이 쓰는 최신 스키마 버전.
    static let currentSchemaVersion = 2

    /// 모든 챕터를 순서대로 펼친 목록 (권 경계 무시).
    var allChapters: [ChapterMeta] {
        volumes.flatMap { $0.chapters }
    }

    init(title: String, volumes: [VolumeMeta]? = nil, dailyGoal: Int = 3000, dayStartHour: Int = 4) {
        self.schemaVersion = ProjectMeta.currentSchemaVersion
        self.title = title
        self.volumes = volumes ?? [VolumeMeta(title: "")]
        self.dailyGoal = dailyGoal
        self.dayStartHour = dayStartHour
        self.migratedFromVersion = nil
    }

    // MARK: Codable (직접 구현하는 이유: 구버전 파일 변환 + 누락된 필드 기본값)

    /// `chapters` 는 v1 파일을 "읽기 위해서만" 필요한 키다. 저장할 때는 쓰지 않는다.
    enum CodingKeys: String, CodingKey {
        case schemaVersion, title, volumes, chapters, dailyGoal, dayStartHour
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let version = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? "제목 없음"
        self.dailyGoal = try c.decodeIfPresent(Int.self, forKey: .dailyGoal) ?? 3000

        let rawHour = try c.decodeIfPresent(Int.self, forKey: .dayStartHour) ?? 4
        self.dayStartHour = min(max(rawHour, 0), 12)

        // v2: volumes 가 있으면 그대로 사용. v1: chapters 를 "제목 없는 권 하나"로 감싼다.
        if let decodedVolumes = try c.decodeIfPresent([VolumeMeta].self, forKey: .volumes),
           !decodedVolumes.isEmpty {
            self.volumes = decodedVolumes
        } else {
            let legacyChapters = try c.decodeIfPresent([ChapterMeta].self, forKey: .chapters) ?? []
            self.volumes = [VolumeMeta(title: "", chapters: legacyChapters)]
        }

        if version < ProjectMeta.currentSchemaVersion {
            self.schemaVersion = ProjectMeta.currentSchemaVersion
            self.migratedFromVersion = version
        } else {
            self.schemaVersion = version      // 더 새로운 버전이면 그대로 두어 호출한 쪽이 거부할 수 있게 한다.
            self.migratedFromVersion = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(title, forKey: .title)
        try c.encode(volumes, forKey: .volumes)
        try c.encode(dailyGoal, forKey: .dailyGoal)
        try c.encode(dayStartHour, forKey: .dayStartHour)
        // chapters(v1 키)와 migratedFromVersion 은 일부러 쓰지 않는다.
    }
}

// MARK: - 권/부

/// 권(또는 부) 하나. 챕터들을 묶는 그룹이다.
struct VolumeMeta: Codable, Identifiable, Hashable {

    var id: UUID

    /// 권 제목 (예: "1권", "제2부 — 겨울"). **빈 문자열 허용** = "미분류/권 없음".
    var title: String

    /// 이 권에 속한 챕터들 (배열 순서 = 챕터 순서).
    var chapters: [ChapterMeta]

    init(title: String, chapters: [ChapterMeta] = []) {
        self.id = UUID()
        self.title = title
        self.chapters = chapters
    }

    /// 화면에 보여 줄 이름. 제목이 비어 있으면 "미분류".
    var displayTitle: String {
        title.isEmpty ? "미분류" : title
    }
}

// MARK: - 챕터

/// 챕터 하나의 메타데이터. 본문은 여기 없고 `fileName` 이 가리키는 .md 파일에 있다.
struct ChapterMeta: Codable, Identifiable, Hashable {

    /// 고유 ID. 제목·순서·소속 권이 바뀌어도 변하지 않는다. (스냅샷 폴더 이름에도 쓰인다.)
    var id: UUID

    /// 사이드바에 표시되는 제목 (예: "1화", "프롤로그").
    var title: String

    /// `chapters/` 폴더 안의 파일 이름. 규칙은 "<UUID>.md".
    var fileName: String

    init(title: String) {
        let newID = UUID()
        self.id = newID
        self.title = title
        self.fileName = "\(newID.uuidString).md"
    }
}

// MARK: - 일별 집필량 (stats.json)

/// 하루치 기록. "그날 처음 측정한 전체 글자 수"와 "지금 전체 글자 수"의 차이가 그날의 집필량.
struct DayRecord: Codable, Equatable {
    /// 그날 처음 측정했을 때의 전체 글자 수(공백 포함).
    var baselineTotal: Int
    /// 가장 최근에 측정한 전체 글자 수.
    var currentTotal: Int

    /// 오늘 쓴 글자 수. 글을 줄인 날은 음수가 되므로 0 으로 맞춘다.
    var written: Int { max(0, currentTotal - baselineTotal) }
}

/// stats.json 의 전체 구조. 키는 "yyyy-MM-dd" (하루 시작 시각 보정 후의 날짜).
struct StatsFile: Codable {
    var schemaVersion: Int = 1
    var days: [String: DayRecord] = [:]
}

// MARK: - 등장인물 (3단계)

/// 등장인물 한 명. `characters.json` 에 저장된다.
/// Swift 표준 라이브러리에 `Character`(글자 하나) 타입이 이미 있어서 `StoryCharacter` 라고 부른다.
struct StoryCharacter: Codable, Identifiable, Hashable {

    var id: UUID

    /// 대표 이름.
    var name: String

    /// 별칭·호칭·애칭. 본문에서 같은 인물로 취급할 표현들 (예: "세진이", "공작님").
    var aliases: [String]

    /// 가명·다른 이름. 신분을 숨기고 쓰는 이름, 개명 전후의 이름처럼 "다른 이름"으로 불리는 경우 (예: "루시안").
    /// 하이라이트·검색·일관성 점검에서는 이름·별칭과 똑같이 취급한다. (구분해 두는 건 편집할 때 알아보기 쉽게 하려는 것)
    var pseudonyms: [String]

    /// 자유 메모(외모, 성격, 관계 등).
    var note: String

    /// 하이라이트 색 번호. CharacterPalette.colors 의 인덱스.
    var colorIndex: Int

    /// 본문에서 이 인물의 이름을 하이라이트할지.
    var highlight: Bool

    /// 한 글자짜리 이름·별칭도 찾을지. 기본은 꺼짐 — 한 글자는 일반 단어에 너무 많이 걸린다(오탐).
    var allowShortTerms: Bool

    init(name: String,
         aliases: [String] = [],
         pseudonyms: [String] = [],
         note: String = "",
         colorIndex: Int = 0,
         highlight: Bool = true,
         allowShortTerms: Bool = false) {
        self.id = UUID()
        self.name = name
        self.aliases = aliases
        self.pseudonyms = pseudonyms
        self.note = note
        self.colorIndex = colorIndex
        self.highlight = highlight
        self.allowShortTerms = allowShortTerms
    }

    // 나중에 필드를 추가해도 옛 characters.json 을 읽을 수 있도록 decodeIfPresent + 기본값을 쓴다.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
        self.pseudonyms = try c.decodeIfPresent([String].self, forKey: .pseudonyms) ?? []   // 3단계 파일에는 없던 필드
        self.note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        self.colorIndex = try c.decodeIfPresent(Int.self, forKey: .colorIndex) ?? 0
        self.highlight = try c.decodeIfPresent(Bool.self, forKey: .highlight) ?? true
        self.allowShortTerms = try c.decodeIfPresent(Bool.self, forKey: .allowShortTerms) ?? false
    }

    /// 이름 + 별칭 + 가명을 합친 검색어 목록 (공백 제거, 빈 값·중복 제외).
    var allTerms: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in [name] + aliases + pseudonyms {
            let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !term.isEmpty, seen.insert(term).inserted { result.append(term) }
        }
        return result
    }
}

/// characters.json 의 전체 구조. 최상위를 배열이 아니라 객체로 감싸 두어 나중에 필드를 추가할 수 있게 한다.
struct CharactersFile: Codable {
    var schemaVersion: Int = 1
    var characters: [StoryCharacter] = []
}

// MARK: - 설정 노트 (3단계)

/// 세계관·연표·용어집 같은 자유 메모 하나. 본문은 `notes/<UUID>.md`, 제목·종류·태그는 `notes.json` 에 둔다.
/// (5단계: 종류(kind)와 태그(tags)가 추가되었다. 옛 notes.json 에는 없는 필드라 decodeIfPresent + 기본값으로 읽는다.)
struct SettingNote: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var fileName: String

    /// 노트 종류. 종류마다 새 노트를 만들 때 채워 주는 양식(NoteKind.template)이 다르다.
    var kind: NoteKind

    /// 태그. 목록 검색에서 제목과 함께 찾는다. (저장할 때는 '#' 없이 단어만 둔다.)
    var tags: [String]

    /// 별칭. [[링크]] 해석과 "본문에서 언급된 곳 찾기"에서 제목과 똑같이 취급한다. (1.5차)
    var aliases: [String]

    /// 고정(즐겨찾기). 목록 맨 위 "고정" 구역에 모인다. (1.5차)
    var pinned: Bool

    /// 폴더 이름. 빈 문자열이면 폴더 없음. 폴더는 별도 객체가 아니라 노트가 가진 글자일 뿐이라
    /// 같은 이름을 쓰는 노트들이 자동으로 한 폴더가 된다. (1.5차)
    var folder: String

    init(title: String, kind: NoteKind = .general) {
        let newID = UUID()
        self.id = newID
        self.title = title
        self.fileName = "\(newID.uuidString).md"
        self.kind = kind
        self.tags = []
        self.aliases = []
        self.pinned = false
        self.folder = ""
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let newID = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.id = newID
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? "제목 없음"
        self.fileName = try c.decodeIfPresent(String.self, forKey: .fileName) ?? "\(newID.uuidString).md"
        self.kind = try c.decodeIfPresent(NoteKind.self, forKey: .kind) ?? .general
        self.tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        self.aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
        self.pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        self.folder = try c.decodeIfPresent(String.self, forKey: .folder) ?? ""
    }

    /// 제목과 별칭 전부. (링크 해석·언급 찾기용)
    var allTerms: [String] { [title] + aliases }
}

/// notes.json 의 전체 구조.
struct NotesIndexFile: Codable {
    var schemaVersion: Int = 1
    var notes: [SettingNote] = []
}
