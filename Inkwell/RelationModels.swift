//
//  RelationModels.swift
//  Inkwell
//
//  5단계: 인물 관계도의 데이터. 프로젝트 폴더의 relations.json 에 저장된다.
//
//   CharacterRelation   두 인물 사이의 관계 한 줄 (종류·방향·이름표·메모·유효 기간)
//   RelationKind        관계 종류(기본: 가족·연인·친구·동맹·라이벌·적대·사제·기타) — 추가·수정·삭제 가능, 색·점선 지정
//   GraphPoint          관계도에서 인물 노드의 저장된 위치
//   RelationsFile       relations.json 전체 구조
//
//  "시점"이란?
//   관계는 이야기 안에서 변한다. (친구 → 적대, 비밀 연인 → 공개 연인…)
//   그래서 관계마다 "시작 챕터"와 "종료 챕터"를 둘 수 있다. 둘 다 비워 두면 처음부터 끝까지 유지되는 관계.
//   관계도의 시점 슬라이더를 N번째 챕터에 맞추면 그 시점에 유효한 관계만 보인다.
//

import SwiftUI

// MARK: - 관계 종류

/// 관계 종류. 5단계 1.5차부터 "고정된 enum" 이 아니라 사용자가 추가·수정·삭제할 수 있는 데이터다.
/// 프로젝트의 종류 목록은 relations.json 의 `kinds` 에 저장된다. (없으면 아래 `builtIns` 를 쓴다.)
nonisolated struct RelationKind: Codable, Identifiable, Hashable {

    /// 안정적인 식별자. 기본 종류는 "family" 같은 고정 문자열, 새로 만든 종류는 UUID 문자열.
    /// 관계(CharacterRelation)는 이 id 문자열로 종류를 가리킨다. (이름을 바꿔도 관계는 그대로 따라간다.)
    var id: String
    var label: String
    /// 선 색. "#RRGGBB".
    var colorHex: String
    /// true 면 점선. 색을 구분하기 어려운 경우를 돕는다.
    var isDashed: Bool

    var color: Color { Color(hex: colorHex, fallback: Color(red: 0.5, green: 0.5, blue: 0.55)) }

    init(id: String = UUID().uuidString, label: String, colorHex: String, isDashed: Bool = false) {
        self.id = id
        self.label = label
        self.colorHex = colorHex
        self.isDashed = isDashed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.label = try c.decodeIfPresent(String.self, forKey: .label) ?? "종류"
        self.colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "#808088"
        self.isDashed = try c.decodeIfPresent(Bool.self, forKey: .isDashed) ?? false
    }

    /// 종류가 하나도 남지 않거나, 지워진 종류를 가리키는 관계가 있을 때 대신 쓰는 종류의 id.
    static let fallbackID = "other"

    /// 처음 프로젝트에 들어 있는 기본 종류 8가지. (1.5차 이전 버전의 종류와 id·색이 같다.)
    static let builtIns: [RelationKind] = [
        RelationKind(id: "family",  label: "가족",       colorHex: "#8C6640"),
        RelationKind(id: "romance", label: "연인·애정",  colorHex: "#E04D80"),
        RelationKind(id: "friend",  label: "친구",       colorHex: "#339966"),
        RelationKind(id: "ally",    label: "동맹·동료",  colorHex: "#3373D9"),
        RelationKind(id: "rival",   label: "라이벌",     colorHex: "#E6991A", isDashed: true),
        RelationKind(id: "enemy",   label: "적대",       colorHex: "#CC2626", isDashed: true),
        RelationKind(id: "mentor",  label: "사제·후견",  colorHex: "#8C4DCC"),
        RelationKind(id: "other",   label: "기타",       colorHex: "#808088"),
    ]

    /// 목록에 없는 id 를 위한 "알 수 없음" 표시용 종류. (목록이 비정상일 때도 화면이 깨지지 않게)
    static let unknown = RelationKind(id: "unknown", label: "기타", colorHex: "#808088")
}

// MARK: - 관계

nonisolated struct CharacterRelation: Codable, Identifiable, Hashable {

    var id: UUID

    /// 관계의 한쪽 인물. 방향이 있는 관계(directed)에서는 "출발".
    var fromID: UUID
    var toID: UUID

    /// 관계 종류의 id (RelationKind.id). 종류 목록은 ProjectDocument.relationKinds.
    var kind: String

    /// 선 위에 적는 짧은 이름표. (예: "몰래 흠모함", "스승", "배신")
    var label: String

    /// 자세한 메모. 관계도 옆 편집창에서 읽고 쓴다.
    var note: String

    /// true 면 화살표가 있는 관계(A → B). 호감·존경처럼 한쪽 방향일 때 쓴다.
    var directed: Bool

    /// 관계가 시작되는 챕터. nil 이면 처음부터.
    var startChapterID: UUID?

    /// 관계가 끝나는(마지막으로 유효한) 챕터. nil 이면 끝까지.
    var endChapterID: UUID?

    init(from fromID: UUID, to toID: UUID, kind: String = RelationKind.fallbackID, label: String = "") {
        self.id = UUID()
        self.fromID = fromID
        self.toID = toID
        self.kind = kind
        self.label = label
        self.note = ""
        self.directed = false
        self.startChapterID = nil
        self.endChapterID = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.fromID = try c.decode(UUID.self, forKey: .fromID)
        self.toID = try c.decode(UUID.self, forKey: .toID)
        self.kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? RelationKind.fallbackID
        self.label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        self.note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        self.directed = try c.decodeIfPresent(Bool.self, forKey: .directed) ?? false
        self.startChapterID = try c.decodeIfPresent(UUID.self, forKey: .startChapterID)
        self.endChapterID = try c.decodeIfPresent(UUID.self, forKey: .endChapterID)
    }

    /// 두 인물이 같은 쌍인가. (방향·순서 무시)
    func connects(_ a: UUID, _ b: UUID) -> Bool {
        (fromID == a && toID == b) || (fromID == b && toID == a)
    }

    func involves(_ id: UUID) -> Bool { fromID == id || toID == id }
}

// MARK: - 저장 형식

/// 관계도에서 노드의 위치. 화면 좌표가 아니라 "가상 평면" 좌표라서 창 크기·확대와 무관하다.
nonisolated struct GraphPoint: Codable, Hashable {
    var x: Double
    var y: Double

    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
    init(_ p: CGPoint) { x = Double(p.x); y = Double(p.y) }
}

/// relations.json 의 전체 구조.
nonisolated struct RelationsFile: Codable {
    var schemaVersion: Int = 1
    /// 사용자가 편집한 관계 종류 목록. nil(파일에 없음)이면 기본 종류를 쓴다. (1.5차에서 추가 — 옛 파일과 호환)
    var kinds: [RelationKind]? = nil
    var relations: [CharacterRelation] = []
    /// 키는 인물 id(UUID 문자열).
    var positions: [String: GraphPoint] = [:]
}
