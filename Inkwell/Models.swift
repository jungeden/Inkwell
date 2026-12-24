//
//  Models.swift
//  Inkwell — 집필 특화 macOS 에디터 (1단계)
//
//  이 파일은 "디스크에 저장되는 데이터"의 모양을 정의한다.
//  모든 타입은 Codable 이라서 JSON 으로 그대로 저장/복원된다.
//
//  설계 원칙 (자세한 내용은 DESIGN.md 참고)
//   1) 글 본문은 항상 "평범한 .md 파일"로 저장한다. → 앱이 없어도 글은 열린다.
//   2) 순서·제목·설정 같은 "메타데이터"만 project.json 에 둔다.
//   3) JSON 에는 schemaVersion 을 넣어서, 나중에 구조가 바뀌어도 이전 파일을 읽을 수 있게 한다.
//

import Foundation

// MARK: - 프로젝트 메타데이터 (project.json)

/// 프로젝트 하나(= 폴더 하나)의 메타데이터.
/// 폴더 안의 `project.json` 파일에 그대로 저장된다.
struct ProjectMeta: Codable {

    /// 파일 형식 버전. 구조를 바꿀 때 올리고, 읽을 때 이 값을 보고 변환(migration)한다.
    var schemaVersion: Int

    /// 작품 제목 (처음에는 폴더 이름으로 채운다).
    var title: String

    /// 챕터 목록. **배열 순서가 곧 챕터 순서**다. (파일 이름에는 순서 정보가 없다.)
    var chapters: [ChapterMeta]

    /// 하루 목표 글자 수 (2단계에서 진행 바에 사용할 예정, 지금은 저장만 해 둔다).
    var dailyGoal: Int

    /// 현재 앱이 쓰는 최신 스키마 버전.
    static let currentSchemaVersion = 1

    init(title: String, chapters: [ChapterMeta] = [], dailyGoal: Int = 3000) {
        self.schemaVersion = ProjectMeta.currentSchemaVersion
        self.title = title
        self.chapters = chapters
        self.dailyGoal = dailyGoal
    }

    // 직접 디코더를 구현하는 이유:
    // 나중에 새 필드를 추가해도, 옛날 project.json(그 필드가 없는 파일)을 읽을 때
    // 에러가 나지 않도록 `decodeIfPresent` + 기본값을 쓰기 위해서다.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? "제목 없음"
        self.chapters = try c.decodeIfPresent([ChapterMeta].self, forKey: .chapters) ?? []
        self.dailyGoal = try c.decodeIfPresent(Int.self, forKey: .dailyGoal) ?? 3000
    }
}

// MARK: - 챕터 메타데이터

/// 챕터 하나의 메타데이터. 본문은 여기 없고, `fileName` 이 가리키는 .md 파일에 있다.
struct ChapterMeta: Codable, Identifiable, Hashable {

    /// 챕터의 고유 ID. 제목을 바꾸거나 순서를 옮겨도 변하지 않는다.
    var id: UUID

    /// 사이드바에 표시되는 챕터 제목 (예: "1화", "프롤로그").
    var title: String

    /// `chapters/` 폴더 안의 파일 이름. 기본 규칙은 "<UUID>.md".
    /// 제목을 파일명에 쓰지 않는 이유: 제목 변경 때마다 파일명을 바꾸면
    /// 충돌·인코딩·동기화 문제가 생기기 때문이다.
    var fileName: String

    /// 새 챕터를 만든다. 파일 이름은 ID 에서 자동으로 정한다.
    init(title: String) {
        let newID = UUID()
        self.id = newID
        self.title = title
        self.fileName = "\(newID.uuidString).md"
    }
}

// MARK: - 등장인물 (3단계용 — 지금은 UI 없이 모델만 정의)

/// 등장인물 한 명.
/// 주의: Swift 표준 라이브러리에 이미 `Character` 라는 타입(글자 하나)이 있어서
/// 이름이 충돌하지 않도록 `StoryCharacter` 라고 부른다.
///
/// 3단계에서 `characters.json` 에 `[StoryCharacter]` 형태로 저장하고,
/// 본문에서 `name` 과 `aliases` 를 찾아 하이라이트하는 데 쓸 예정이다.
struct StoryCharacter: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    /// 대표 이름.
    var name: String
    /// 별칭·호칭·애칭 (본문에서 같은 인물로 취급할 표현들).
    var aliases: [String] = []
    /// 자유 메모(외모, 성격, 관계 등).
    var note: String = ""
}
