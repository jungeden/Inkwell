//
//  ProjectDocument+Relations.swift
//  Inkwell
//
//  인물 관계(relations.json)의 저장·수정, 그리고 관계도가 쓰는 "책 순서 챕터 목록".
//
//  프로퍼티(relations, graphPositions)는 ProjectDocument.swift 에 @Published 로 선언되어 있다.
//  모든 변경은 "메모리 값을 바꾸고 → 파일에 쓰고 → 실패하면 되돌린다"는 같은 패턴을 따른다.
//

import Foundation

/// 관계도의 시점 슬라이더가 쓰는 챕터 한 칸.
struct TimelineChapter: Identifiable, Hashable {
    let id: UUID
    let title: String
    let volumeTitle: String
}

extension ProjectDocument {

    private var relationsURL: URL { url.appendingPathComponent("relations.json") }

    // MARK: 불러오기 / 저장

    func loadRelations() {
        guard let file = loadJSON(RelationsFile.self, from: relationsURL) else { return }
        relations = file.relations
        if let kinds = file.kinds, !kinds.isEmpty { relationKinds = kinds }
        var positions: [UUID: GraphPoint] = [:]
        for (key, point) in file.positions {
            if let id = UUID(uuidString: key) { positions[id] = point }
        }
        graphPositions = positions
    }

    private func saveRelations() throws {
        var raw: [String: GraphPoint] = [:]
        for (id, point) in graphPositions { raw[id.uuidString] = point }
        try writeJSON(RelationsFile(schemaVersion: 1, kinds: relationKinds, relations: relations, positions: raw), to: relationsURL)
    }

    // MARK: 관계 편집

    @discardableResult
    func addRelation(from fromID: UUID, to toID: UUID, kind: String = RelationKind.fallbackID, label: String = "") throws -> UUID {
        let relation = CharacterRelation(from: fromID, to: toID, kind: kind, label: label)
        let old = relations
        relations.append(relation)
        do { try saveRelations() } catch { relations = old; throw error }
        return relation.id
    }

    func updateRelation(_ updated: CharacterRelation) throws {
        guard let index = relations.firstIndex(where: { $0.id == updated.id }),
              relations[index] != updated else { return }
        let old = relations
        relations[index] = updated
        do { try saveRelations() } catch { relations = old; throw error }
    }

    func deleteRelation(_ id: UUID) throws {
        let old = relations
        relations.removeAll { $0.id == id }
        do { try saveRelations() } catch { relations = old; throw error }
    }

    /// 노드 위치를 합쳐서 저장한다. (드래그가 끝났을 때 / 자동 배치 뒤)
    func setGraphPositions(_ updated: [UUID: GraphPoint]) throws {
        let old = graphPositions
        for (id, point) in updated { graphPositions[id] = point }
        do { try saveRelations() } catch { graphPositions = old; throw error }
    }

    /// 인물을 삭제할 때 그 인물의 관계와 저장된 위치도 함께 지운다. (이 정리가 없으면 없는 인물을 가리키는 관계가 남는다.)
    func removeRelations(ofCharacter id: UUID) throws {
        let hadRelations = relations.contains { $0.involves(id) }
        let hadPosition = graphPositions[id] != nil
        guard hadRelations || hadPosition else { return }

        let oldRelations = relations, oldPositions = graphPositions
        relations.removeAll { $0.involves(id) }
        graphPositions[id] = nil
        do { try saveRelations() } catch { relations = oldRelations; graphPositions = oldPositions; throw error }
    }

    // MARK: 관계 종류 편집 (1.5차)

    /// id 로 종류를 찾는다. 없으면 "기타"(또는 첫 종류, 그것도 없으면 unknown).
    func relationKind(for id: String) -> RelationKind {
        relationKinds.first(where: { $0.id == id })
            ?? relationKinds.first(where: { $0.id == RelationKind.fallbackID })
            ?? relationKinds.first
            ?? RelationKind.unknown
    }

    /// 이 종류를 쓰는 관계의 수. (삭제 확인 문구에 쓴다.)
    func relationCount(ofKind id: String) -> Int {
        relations.filter { $0.kind == id }.count
    }

    /// 새 종류를 추가하고 그 id 를 돌려준다. 이름이 비어 있으면 "새 종류".
    @discardableResult
    func addRelationKind(label: String, colorHex: String, isDashed: Bool) throws -> String {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = RelationKind(label: name.isEmpty ? "새 종류" : name, colorHex: colorHex, isDashed: isDashed)
        let old = relationKinds
        relationKinds.append(kind)
        do { try saveRelations() } catch { relationKinds = old; throw error }
        return kind.id
    }

    func updateRelationKind(_ updated: RelationKind) throws {
        guard let index = relationKinds.firstIndex(where: { $0.id == updated.id }),
              relationKinds[index] != updated else { return }
        var fixed = updated
        if fixed.label.trimmingCharacters(in: .whitespaces).isEmpty { fixed.label = "이름 없음" }
        let old = relationKinds
        relationKinds[index] = fixed
        do { try saveRelations() } catch { relationKinds = old; throw error }
    }

    /// 종류를 지운다. 그 종류를 쓰던 관계는 `replacement`(없으면 남은 종류 중 "기타"/첫 번째)로 옮긴다.
    /// 마지막 한 개는 지울 수 없다. (관계에 줄 종류가 없어지므로)
    func deleteRelationKind(_ id: String, replacement: String? = nil) throws {
        guard relationKinds.count > 1, relationKinds.contains(where: { $0.id == id }) else { return }
        let remaining = relationKinds.filter { $0.id != id }
        let target = remaining.first(where: { $0.id == replacement })?.id
            ?? remaining.first(where: { $0.id == RelationKind.fallbackID })?.id
            ?? remaining[0].id

        let oldKinds = relationKinds, oldRelations = relations
        relationKinds = remaining
        for i in relations.indices where relations[i].kind == id { relations[i].kind = target }
        do { try saveRelations() } catch { relationKinds = oldKinds; relations = oldRelations; throw error }
    }

    /// 기본 8종류로 되돌린다. 사용자가 만든 종류를 쓰던 관계는 "기타"로 옮긴다.
    func resetRelationKinds() throws {
        let oldKinds = relationKinds, oldRelations = relations
        let ids = Set(RelationKind.builtIns.map(\.id))
        relationKinds = RelationKind.builtIns
        for i in relations.indices where !ids.contains(relations[i].kind) { relations[i].kind = RelationKind.fallbackID }
        do { try saveRelations() } catch { relationKinds = oldKinds; relations = oldRelations; throw error }
    }

    // MARK: 시점(챕터 순서)

    /// 책 순서대로 늘어놓은 모든 챕터. 시점 슬라이더의 눈금이 된다.
    var timelineChapters: [TimelineChapter] {
        meta.volumes.flatMap { volume in
            volume.chapters.map { TimelineChapter(id: $0.id, title: $0.title, volumeTitle: volume.title) }
        }
    }
}

// MARK: - 시점 판정 (순수 함수 — 화면과 무관)

enum RelationTimeline {

    /// `index`(책 순서 0부터) 시점에 이 관계가 유효한가.
    /// 시작·종료 챕터가 없거나(nil) 삭제돼서 찾을 수 없으면 "제한 없음"으로 본다.
    static func isActive(_ relation: CharacterRelation, at index: Int, order: [UUID: Int]) -> Bool {
        let start = relation.startChapterID.flatMap { order[$0] } ?? Int.min
        let end = relation.endChapterID.flatMap { order[$0] } ?? Int.max
        return index >= start && index <= end
    }
}
