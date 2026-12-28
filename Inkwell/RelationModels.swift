//
//  RelationModels.swift
//  Inkwell
//
//  5단계: 인물 관계도의 데이터. 프로젝트 폴더의 relations.json 에 저장된다.
//
//   CharacterRelation   두 인물 사이의 관계 한 줄 (종류·방향·이름표·메모·유효 기간)
//   RelationKind        관계 종류(가족·연인·친구·동맹·라이벌·적대·사제·기타)와 그래프에서의 색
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

enum RelationKind: String, Codable, CaseIterable, Identifiable {
    case family, romance, friend, ally, rival, enemy, mentor, other

    var id: String { rawValue }

    /// 모르는 값이 들어 있으면 .other 로 읽는다. (앞으로 종류가 바뀌어도 파일이 안 깨지게)
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RelationKind(rawValue: raw) ?? .other
    }

    var label: String {
        switch self {
        case .family:  return "가족"
        case .romance: return "연인·애정"
        case .friend:  return "친구"
        case .ally:    return "동맹·동료"
        case .rival:   return "라이벌"
        case .enemy:   return "적대"
        case .mentor:  return "사제·후견"
        case .other:   return "기타"
        }
    }

    /// 그래프에서 선 색.
    var color: Color {
        switch self {
        case .family:  return Color(red: 0.55, green: 0.40, blue: 0.25)
        case .romance: return Color(red: 0.88, green: 0.30, blue: 0.50)
        case .friend:  return Color(red: 0.20, green: 0.60, blue: 0.40)
        case .ally:    return Color(red: 0.20, green: 0.45, blue: 0.85)
        case .rival:   return Color(red: 0.90, green: 0.60, blue: 0.10)
        case .enemy:   return Color(red: 0.80, green: 0.15, blue: 0.15)
        case .mentor:  return Color(red: 0.55, green: 0.30, blue: 0.80)
        case .other:   return Color(red: 0.50, green: 0.50, blue: 0.55)
        }
    }

    /// 적대·라이벌 관계는 점선으로 그려 색을 못 보는 경우에도 구분되게 한다.
    var isDashed: Bool { self == .enemy || self == .rival }
}

// MARK: - 관계

struct CharacterRelation: Codable, Identifiable, Hashable {

    var id: UUID

    /// 관계의 한쪽 인물. 방향이 있는 관계(directed)에서는 "출발".
    var fromID: UUID
    var toID: UUID

    var kind: RelationKind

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

    init(from fromID: UUID, to toID: UUID, kind: RelationKind = .other, label: String = "") {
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
        self.kind = try c.decodeIfPresent(RelationKind.self, forKey: .kind) ?? .other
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
struct GraphPoint: Codable, Hashable {
    var x: Double
    var y: Double

    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
    init(_ p: CGPoint) { x = Double(p.x); y = Double(p.y) }
}

/// relations.json 의 전체 구조.
struct RelationsFile: Codable {
    var schemaVersion: Int = 1
    var relations: [CharacterRelation] = []
    /// 키는 인물 id(UUID 문자열).
    var positions: [String: GraphPoint] = [:]
}
