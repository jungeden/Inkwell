//
//  GraphLayout.swift
//  Inkwell
//
//  인물 관계도의 "계산" 부분. 화면 상태가 없는 순수 코드라서 따로 떼어 두었다.
//
//   GraphLayout        노드 자동 배치(힘 기반: Fruchterman–Reingold 방식의 간단한 버전)
//   RelationSuggester  본문에서 "같은 문단에 자주 함께 나오는 인물 쌍"을 찾아 관계 후보로 제안
//   GraphScene         그릴 노드·선 목록 + 그리기(Canvas) + 클릭 위치 판정
//
//  좌표는 모두 "가상 평면" 좌표다. 화면에 그릴 때만 (가상 좌표 × 확대 + 이동)으로 바꾼다.
//  그래서 창 크기나 확대 비율이 바뀌어도 저장된 위치가 그대로 유효하다.
//

import SwiftUI
import AppKit

// MARK: - 자동 배치

nonisolated enum GraphLayout {

    /// 가상 평면의 크기. 처음 배치할 때만 쓰고, 이후엔 사용자가 어디로든 끌어다 놓을 수 있다.
    static let space = CGSize(width: 1000, height: 700)

    /// 아직 위치가 없는 노드들을 큰 원 위에 균등하게 놓는다. (이어서 `relax` 로 다듬는다.)
    static func ring(for ids: [UUID]) -> [UUID: CGPoint] {
        let center = CGPoint(x: space.width / 2, y: space.height / 2)
        let radius = min(space.width, space.height) * 0.36
        var result: [UUID: CGPoint] = [:]
        for (i, id) in ids.enumerated() {
            let angle = 2 * Double.pi * Double(i) / Double(max(ids.count, 1)) - Double.pi / 2
            result[id] = CGPoint(x: center.x + radius * CGFloat(cos(angle)),
                                 y: center.y + radius * CGFloat(sin(angle)))
        }
        return result
    }

    /// 힘 기반 배치. 모든 노드는 서로 밀어내고, 관계로 이어진 노드끼리는 끌어당긴다.
    /// - Parameters:
    ///   - start: 시작 위치. 없는 노드는 평면 한가운데에서 시작한다.
    ///   - pinned: 움직이지 않고 제자리를 지키는 노드. (이미 사용자가 배치한 노드를 지킬 때)
    static func relax(ids: [UUID],
                      edges: [(UUID, UUID)],
                      start: [UUID: CGPoint],
                      pinned: Set<UUID> = [],
                      iterations: Int = 250) -> [UUID: CGPoint] {

        let n = ids.count
        guard n > 1 else {
            return Dictionary(uniqueKeysWithValues: ids.map { ($0, start[$0] ?? CGPoint(x: space.width / 2, y: space.height / 2)) })
        }

        let index = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        let center = CGPoint(x: space.width / 2, y: space.height / 2)
        var pos = ids.map { start[$0] ?? center }
        let fixed = ids.map { pinned.contains($0) }
        let links: [(Int, Int)] = edges.compactMap { a, b in
            guard let i = index[a], let j = index[b], i != j else { return nil }
            return (i, j)
        }

        // 이상적인 노드 간격 k. 평면 넓이를 노드 수로 나눈 값에서 정한다.
        let k = CGFloat(sqrt(Double(space.width * space.height) / Double(n))) * 0.75
        var temperature = space.width / 8

        for step in 0..<iterations {
            var disp = [CGPoint](repeating: .zero, count: n)

            // 모든 쌍: 서로 밀어낸다.
            for i in 0..<n {
                for j in (i + 1)..<n {
                    var dx = pos[i].x - pos[j].x
                    var dy = pos[i].y - pos[j].y
                    var dist = hypot(dx, dy)
                    if dist < 0.5 {
                        // 완전히 겹친 두 점은 방향을 정할 수 없으므로 번호로 살짝 어긋나게 한다.
                        dx = CGFloat(i - j) * 0.5 + 0.5
                        dy = CGFloat(j + 1) * 0.3
                        dist = hypot(dx, dy)
                    }
                    let force = k * k / dist
                    let fx = dx / dist * force, fy = dy / dist * force
                    disp[i].x += fx; disp[i].y += fy
                    disp[j].x -= fx; disp[j].y -= fy
                }
            }

            // 관계로 이어진 쌍: 서로 끌어당긴다.
            for (i, j) in links {
                let dx = pos[i].x - pos[j].x
                let dy = pos[i].y - pos[j].y
                let dist = max(hypot(dx, dy), 0.5)
                let force = dist * dist / k
                let fx = dx / dist * force, fy = dy / dist * force
                disp[i].x -= fx; disp[i].y -= fy
                disp[j].x += fx; disp[j].y += fy
            }

            // 평면 한가운데로 아주 약하게 당겨서 따로 떨어진 무리가 멀리 달아나지 않게 한다.
            for i in 0..<n {
                disp[i].x -= (pos[i].x - center.x) * 0.05
                disp[i].y -= (pos[i].y - center.y) * 0.05
            }

            // 이동: 온도(최대 이동 거리)만큼만. 온도는 점점 낮아져서 배치가 안정된다.
            for i in 0..<n where !fixed[i] {
                let length = max(hypot(disp[i].x, disp[i].y), 0.01)
                let move = min(length, temperature)
                pos[i].x += disp[i].x / length * move
                pos[i].y += disp[i].y / length * move
                // 평면 밖으로 너무 나가지 않게
                pos[i].x = min(max(pos[i].x, 40), space.width - 40)
                pos[i].y = min(max(pos[i].y, 40), space.height - 40)
            }
            temperature = space.width / 8 * (1 - CGFloat(step + 1) / CGFloat(iterations))
        }

        var result: [UUID: CGPoint] = [:]
        for (i, id) in ids.enumerated() { result[id] = pos[i] }
        return result
    }
}

// MARK: - 공동 등장 제안

/// "이 두 인물은 본문에서 자주 함께 나온다"는 후보 한 쌍.
nonisolated struct PairSuggestion: Identifiable, Hashable {
    let a: UUID
    let b: UUID
    /// 두 사람이 같은 문단에 함께 나온 문단 수.
    let paragraphs: Int
    /// 그런 문단이 있는 챕터 수.
    let chapters: Int

    var id: String { RelationSuggester.pairKey(a, b) }
}

nonisolated enum RelationSuggester {

    /// 순서와 상관없이 같은 쌍이면 같은 키.
    static func pairKey(_ a: UUID, _ b: UUID) -> String {
        [a.uuidString, b.uuidString].sorted().joined(separator: "|")
    }

    /// 같은 "문단"(줄바꿈으로 나눈 한 덩어리)에 이름이 함께 나온 횟수로 관계 후보를 찾는다.
    /// - 이미 관계가 있는 쌍(`existingPairs`)은 제외한다.
    /// - 이름 찾기는 단순 포함 검사다. (인물 하이라이트처럼 긴 이름 우선 처리는 하지 않으므로 숫자는 근사값이다.)
    /// - 한 글자 이름은 `allowShortTerms` 가 켜진 인물만 센다. (하이라이트와 같은 규칙)
    static func suggest(chapters: [ChapterText],
                        specs: [CharacterSpec],
                        existingPairs: Set<String>,
                        minParagraphs: Int = 3,
                        limit: Int = 30) -> [PairSuggestion] {

        let usable: [(id: UUID, terms: [String])] = specs.compactMap { spec in
            let terms = spec.terms
                .filter { $0.count >= 2 || spec.allowShortTerms }
                .map { $0.lowercased() }
            return terms.isEmpty ? nil : (id: spec.id, terms: terms)
        }
        guard usable.count >= 2 else { return [] }

        var paragraphCounts: [String: Int] = [:]
        var chapterSets: [String: Set<UUID>] = [:]
        var pairIDs: [String: (UUID, UUID)] = [:]

        for chapter in chapters {
            for paragraph in chapter.text.split(separator: "\n", omittingEmptySubsequences: true) {
                let lower = paragraph.lowercased()

                var present: [UUID] = []
                for entry in usable where entry.terms.contains(where: { lower.contains($0) }) {
                    present.append(entry.id)
                }
                guard present.count >= 2 else { continue }

                for i in 0..<present.count {
                    for j in (i + 1)..<present.count {
                        let key = pairKey(present[i], present[j])
                        if existingPairs.contains(key) { continue }
                        paragraphCounts[key, default: 0] += 1
                        chapterSets[key, default: []].insert(chapter.id)
                        pairIDs[key] = (present[i], present[j])
                    }
                }
            }
        }

        return paragraphCounts
            .filter { $0.value >= minParagraphs }
            .compactMap { key, count -> PairSuggestion? in
                guard let ids = pairIDs[key] else { return nil }
                return PairSuggestion(a: ids.0, b: ids.1, paragraphs: count, chapters: chapterSets[key]?.count ?? 0)
            }
            .sorted { $0.paragraphs != $1.paragraphs ? $0.paragraphs > $1.paragraphs : $0.id < $1.id }
            .prefix(limit)
            .map { $0 }
    }
}

// MARK: - 그릴 장면

nonisolated struct GraphNodeItem {
    let id: UUID
    let name: String
    let color: Color
    let position: CGPoint
}

nonisolated struct GraphEdgeItem {
    let id: UUID
    let from: UUID
    let to: UUID
    let kind: RelationKind
    let label: String
    let directed: Bool
}

/// 곡선(2차 베지어) 하나의 기하: 시작점, 제어점, 끝점. (가상 좌표, 노드 중심 기준)
nonisolated struct EdgeGeometry {
    let start: CGPoint
    let control: CGPoint
    let end: CGPoint
}

/// 그리는 색 모음. 화면(다크 모드 대응)과 내보내기(흰 배경)가 다르다.
nonisolated struct GraphStyle {
    var background: Color?
    var text: Color
    var labelBackground: Color
    var nodeOutline: Color
    var showLegend: Bool

    static let screen = GraphStyle(background: nil,
                                   text: .primary,
                                   labelBackground: Color(nsColor: .windowBackgroundColor).opacity(0.9),
                                   nodeOutline: Color.primary.opacity(0.35),
                                   showLegend: false)

    static let print = GraphStyle(background: .white,
                                  text: .black,
                                  labelBackground: Color.white.opacity(0.92),
                                  nodeOutline: Color.black.opacity(0.4),
                                  showLegend: true)
}

nonisolated struct GraphScene {

    var nodes: [GraphNodeItem]
    var edges: [GraphEdgeItem]
    var selectedNode: UUID?
    var selectedEdge: UUID?

    /// 노드 원의 반지름(가상 좌표).
    static let nodeRadius: CGFloat = 26

    // MARK: 기하

    /// 모든 선의 곡선을 계산한다. 같은 두 인물 사이에 관계가 여러 개면 서로 다른 쪽으로 휘게 해서 겹치지 않게 한다.
    func geometry() -> [UUID: EdgeGeometry] {
        let position = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.position) })

        var groups: [String: [GraphEdgeItem]] = [:]
        for edge in edges where position[edge.from] != nil && position[edge.to] != nil {
            groups[RelationSuggester.pairKey(edge.from, edge.to), default: []].append(edge)
        }

        var result: [UUID: EdgeGeometry] = [:]
        for (_, list) in groups {
            // 휘는 방향의 기준을 "id 가 작은 쪽 → 큰 쪽"으로 고정한다. (선마다 출발·도착이 달라도 한쪽으로 몰리지 않게)
            let first = list[0]
            let ordered = [first.from, first.to].sorted { $0.uuidString < $1.uuidString }
            guard let u = position[ordered[0]], let v = position[ordered[1]] else { continue }
            let dx = v.x - u.x, dy = v.y - u.y
            let length = max(hypot(dx, dy), 1)
            let normal = CGPoint(x: -dy / length, y: dx / length)
            let mid = CGPoint(x: (u.x + v.x) / 2, y: (u.y + v.y) / 2)

            for (i, edge) in list.enumerated() {
                let bend = (CGFloat(i) - CGFloat(list.count - 1) / 2) * 46
                let control = CGPoint(x: mid.x + normal.x * bend, y: mid.y + normal.y * bend)
                result[edge.id] = EdgeGeometry(start: position[edge.from]!, control: control, end: position[edge.to]!)
            }
        }
        return result
    }

    // MARK: 클릭 판정 (가상 좌표)

    func hitNode(at point: CGPoint) -> UUID? {
        // 위에 그려진(뒤에 있는) 노드가 먼저 잡히도록 거꾸로 본다.
        for node in nodes.reversed() where hypot(node.position.x - point.x, node.position.y - point.y) <= Self.nodeRadius + 4 {
            return node.id
        }
        return nil
    }

    /// 점에서 가장 가까운 선. `tolerance`(가상 좌표) 안에 있어야 한다.
    func hitEdge(at point: CGPoint, tolerance: CGFloat) -> UUID? {
        var best: (id: UUID, distance: CGFloat)?
        for (id, g) in geometry() {
            for step in 0...20 {
                let t = CGFloat(step) / 20
                let p = Self.quadPoint(g, t)
                let d = hypot(p.x - point.x, p.y - point.y)
                if d <= tolerance, d < (best?.distance ?? .infinity) { best = (id, d) }
            }
        }
        return best?.id
    }

    private static func quadPoint(_ g: EdgeGeometry, _ t: CGFloat) -> CGPoint {
        let a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, c = t * t
        return CGPoint(x: a * g.start.x + b * g.control.x + c * g.end.x,
                       y: a * g.start.y + b * g.control.y + c * g.end.y)
    }

    // MARK: 그리기

    /// 화면 좌표 = 가상 좌표 × scale + origin.
    func draw(into context: inout GraphicsContext,
              scale: CGFloat,
              origin: CGPoint,
              canvasSize: CGSize,
              style: GraphStyle) {

        func screen(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x * scale + origin.x, y: p.y * scale + origin.y)
        }

        if let background = style.background {
            context.fill(Path(CGRect(origin: .zero, size: canvasSize)), with: .color(background))
        }

        let radius = Self.nodeRadius * scale
        let fontScale = min(max(scale, 0.6), 1.6)
        let geo = geometry()

        // 1) 선 (선택된 선은 마지막에 위로)
        let drawOrder = edges.sorted { ($0.id == selectedEdge ? 1 : 0) < ($1.id == selectedEdge ? 1 : 0) }
        var labelJobs: [(CGPoint, String, Color, Bool)] = []

        for edge in drawOrder {
            guard let g = geo[edge.id] else { continue }
            let selected = edge.id == selectedEdge

            // 선은 노드 원의 가장자리에서 시작하고 끝난다.
            let c = screen(g.control)
            var s = screen(g.start), e = screen(g.end)
            let toStart = normalized(CGPoint(x: c.x - s.x, y: c.y - s.y))
            let toEnd = normalized(CGPoint(x: c.x - e.x, y: c.y - e.y))
            s = CGPoint(x: s.x + toStart.x * radius, y: s.y + toStart.y * radius)
            e = CGPoint(x: e.x + toEnd.x * radius, y: e.y + toEnd.y * radius)

            var path = Path()
            path.move(to: s)
            path.addQuadCurve(to: e, control: c)

            let width = (selected ? 4.5 : 2.2) * fontScale
            let color = edge.kind.color.opacity(selected ? 1 : 0.85)
            context.stroke(path, with: .color(color),
                           style: StrokeStyle(lineWidth: width, lineCap: .round,
                                              dash: edge.kind.isDashed ? [7 * fontScale, 5 * fontScale] : []))

            // 화살표: 곡선 끝의 접선 방향
            if edge.directed {
                let dir = normalized(CGPoint(x: e.x - c.x, y: e.y - c.y))
                let size = 13 * fontScale
                let left = CGPoint(x: e.x - dir.x * size - dir.y * size * 0.5, y: e.y - dir.y * size + dir.x * size * 0.5)
                let right = CGPoint(x: e.x - dir.x * size + dir.y * size * 0.5, y: e.y - dir.y * size - dir.x * size * 0.5)
                var arrow = Path()
                arrow.move(to: e); arrow.addLine(to: left); arrow.addLine(to: right); arrow.closeSubpath()
                context.fill(arrow, with: .color(color))
            }

            // 이름표 위치: 곡선의 한가운데
            let mid = CGPoint(x: 0.25 * s.x + 0.5 * c.x + 0.25 * e.x, y: 0.25 * s.y + 0.5 * c.y + 0.25 * e.y)
            let text = edge.label.isEmpty ? edge.kind.label : edge.label
            labelJobs.append((mid, text, edge.kind.color, edge.label.isEmpty))
        }

        // 2) 이름표 (선 위에 겹쳐서)
        for (point, text, color, isDefault) in labelJobs {
            let resolved = context.resolve(
                Text(text).font(.system(size: 11 * fontScale)).foregroundColor(isDefault ? style.text.opacity(0.6) : style.text)
            )
            let size = resolved.measure(in: CGSize(width: 400, height: 100))
            let rect = CGRect(x: point.x - size.width / 2 - 5, y: point.y - size.height / 2 - 2,
                              width: size.width + 10, height: size.height + 4)
            context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(style.labelBackground))
            context.stroke(Path(roundedRect: rect, cornerRadius: 5), with: .color(color.opacity(0.7)), lineWidth: 1)
            context.draw(resolved, at: point, anchor: .center)
        }

        // 3) 노드
        for node in nodes {
            let center = screen(node.position)
            let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            let selected = node.id == selectedNode

            context.fill(Path(ellipseIn: circle), with: .color(node.color.opacity(0.92)))
            context.stroke(Path(ellipseIn: circle),
                           with: .color(selected ? Color.accentColor : style.nodeOutline),
                           lineWidth: selected ? 4 : 1.5)

            // 동그라미 안에는 이름의 첫 글자, 아래에는 이름 전체
            let initial = String(node.name.prefix(1))
            context.draw(Text(initial).font(.system(size: 17 * fontScale, weight: .bold)).foregroundColor(.black),
                         at: center, anchor: .center)
            context.draw(Text(node.name).font(.system(size: 12.5 * fontScale, weight: .medium)).foregroundColor(style.text),
                         at: CGPoint(x: center.x, y: center.y + radius + 11 * fontScale), anchor: .center)
        }

        // 4) 범례 (내보내기 그림에만)
        if style.showLegend {
            // 그림에 실제로 쓰인 종류만, 처음 나온 순서대로 (id 로 중복 제거).
            var seen = Set<String>()
            let kinds = edges.map(\.kind).filter { seen.insert($0.id).inserted }
            var y = canvasSize.height - 16 - CGFloat(kinds.count) * 18
            for kind in kinds {
                var line = Path()
                line.move(to: CGPoint(x: 16, y: y + 7)); line.addLine(to: CGPoint(x: 46, y: y + 7))
                context.stroke(line, with: .color(kind.color),
                               style: StrokeStyle(lineWidth: 3, dash: kind.isDashed ? [6, 4] : []))
                context.draw(Text(kind.label).font(.system(size: 11)).foregroundColor(style.text),
                             at: CGPoint(x: 54, y: y + 7), anchor: .leading)
                y += 18
            }
        }
    }

    private func normalized(_ p: CGPoint) -> CGPoint {
        let length = hypot(p.x, p.y)
        return length < 0.001 ? CGPoint(x: 1, y: 0) : CGPoint(x: p.x / length, y: p.y / length)
    }
}
