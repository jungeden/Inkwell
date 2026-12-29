//
//  RelationViewState.swift
//  Inkwell
//
//  관계도의 "보기 상태" — 어떤 노드/관계를 골랐는지, 시점 슬라이더가 어디인지, 어떤 종류를 숨겼는지.
//
//  왜 따로 두나?
//   관계도는 이제 두 곳에 나뉘어 있다.
//     · 오른쪽 패널 (RelationPanel)        : 그림을 보고, 고르고, 끌어 옮기는 곳
//     · 별도 창     (RelationDetailView)   : 선택한 항목의 세부 편집, 종류 관리, 공동 등장 제안
//   두 화면이 "지금 무엇을 골랐는지"를 공유해야 하므로, 창(EditorSession)마다 하나씩 두는 이 객체에 모아 둔다.
//   (패널을 닫았다 다시 열어도 선택과 필터가 유지되는 이점도 있다.)
//
//  화면 이동(pan)·확대(zoom)·노드 임시 위치처럼 "그림 그 자체"에 속한 값은 패널의 @State 에 그대로 둔다.
//

import SwiftUI
import Combine

final class RelationViewState: ObservableObject {

    /// 선택한 인물 노드 / 선택한 관계 선. 둘 중 하나만 값이 있다.
    @Published var selectedNode: UUID?
    @Published var selectedRelation: UUID?

    /// 시점 슬라이더. 켜면 `timeIndex` 챕터 시점에 유효한 관계만 보인다.
    @Published var timeEnabled = false
    @Published var timeIndex: Double = 0

    /// 숨긴 관계 종류의 id 들. (RelationKind.id — 종류가 지워져도 남은 id 는 무해하다.)
    @Published var hiddenKinds: Set<String> = []

    /// 관계가 하나도 없는 인물도 그릴지.
    @Published var showIsolated = true

    /// 슬라이더 값을 챕터 개수 안의 정수로 맞춘다.
    func clampedTimeIndex(count: Int) -> Int {
        max(0, min(Int(timeIndex), count - 1))
    }

    func select(node id: UUID?) {
        selectedNode = id
        selectedRelation = nil
    }

    func select(relation id: UUID?) {
        selectedRelation = id
        selectedNode = nil
    }

    func clearSelection() {
        selectedNode = nil
        selectedRelation = nil
    }

    // MARK: 지금 보이는 것

    /// 필터(시점·숨긴 종류)를 통과한 관계. 없는 인물을 가리키는 관계는 제외한다.
    func visibleRelations(in doc: ProjectDocument) -> [CharacterRelation] {
        let known = Set(doc.characters.map { $0.id })
        let timeline = doc.timelineChapters
        let order = Dictionary(uniqueKeysWithValues: timeline.enumerated().map { ($1.id, $0) })
        let index = clampedTimeIndex(count: timeline.count)
        return doc.relations.filter { r in
            known.contains(r.fromID) && known.contains(r.toID)
                && !hiddenKinds.contains(r.kind)
                && (!timeEnabled || RelationTimeline.isActive(r, at: index, order: order))
        }
    }

    /// 그릴 인물. "관계 없는 인물도 표시"가 꺼져 있으면 보이는 관계에 얽힌 인물만.
    func visibleCharacters(in doc: ProjectDocument, relations: [CharacterRelation]) -> [StoryCharacter] {
        if showIsolated { return doc.characters }
        let used = Set(relations.flatMap { [$0.fromID, $0.toID] })
        return doc.characters.filter { used.contains($0.id) }
    }
}
