//
//  LinkMapPanel.swift
//  Inkwell
//
//  설정 지도 — 설정 노트와 인물이 [[링크]] 로 어떻게 이어져 있는지 한눈에 보는 오른쪽 패널. (⇧⌘M, 도구 막대 "설정 지도")
//
//  설정을 짜다 보면 "이 세계관 노트는 어디와도 연결이 안 됐네", "이 조직이 모든 설정의 중심이네" 같은 구조가 안 보인다.
//  이 패널은 노트·인물을 점으로, [[링크]] 를 화살표로 그려서 그 구조를 보여 준다.
//
//   점     설정 노트(종류별 색) · 인물(인물 색). 크기는 모두 같다.
//   선     A 의 본문이 [[B]] 를 가리키면 A → B 화살표. 같은 방향의 중복 링크는 하나로 합친다.
//   조작   점 끌기=이동, 빈 곳 끌기=화면 이동, 핀치/버튼=확대·축소, 점 누르기=선택
//   요약   고립된 노트 수(어디와도 안 이어진 것) · 없는 링크 수 · 허브 TOP 5(이어진 선이 많은 순)
//   선택   고른 점에서 "가운데 창에서 열기 / 인물 패널에서 보기"와 이어진 이웃 목록
//
//  지도의 데이터(링크 쌍)는 노트 파일을 모두 읽어 만들기 때문에 패널을 열 때, 노트 수가 바뀔 때, [새로고침] 을 누를 때만 다시 만든다.
//  점 위치는 저장하지 않는다. (열 때마다 자동 배치 → 손으로 옮긴 위치는 패널을 닫으면 사라진다.)
//

import SwiftUI
import AppKit

struct LinkMapPanel: View {

    @EnvironmentObject var session: EditorSession

    // 지도 데이터 (새로고침 때만 다시 만든다)
    @State private var edgePairs: [LinkEdge] = []
    @State private var missingCount = 0
    @State private var dataReady = false

    // 점 위치(가상 좌표) / 보기 상태: 화면 좌표 = 가상 좌표 × zoom + pan
    @State private var positions: [UUID: CGPoint] = [:]
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var canvasSize = CGSize(width: 340, height: 360)
    @State private var dragMode: DragMode?
    @State private var selected: UUID?

    @AppStorage("inkwell.linkMap.characters") private var includeCharacters = true
    @AppStorage("inkwell.linkMap.hideIsolated") private var hideIsolated = false

    private struct LinkEdge: Hashable {
        let from: UUID
        let to: UUID
    }

    private enum DragMode {
        case node(UUID, CGPoint)
        case pan(CGSize)
    }

    /// 지도의 점 하나. (그리기와 요약에서 함께 쓴다.)
    private struct MapNode: Identifiable {
        let id: UUID
        let name: String
        let color: Color
        let isNote: Bool
        let degree: Int
    }

    /// 모든 링크 선에 같은 종류(색)를 쓴다.
    private static let linkKind = RelationKind(id: "link", label: "링크", colorHex: "#8A8AA8")

    // MARK: 파생 값

    private var doc: ProjectDocument? { session.document }

    /// 지금 조건(인물 포함/고립 숨김)에서 지도에 놓일 점들.
    private var nodes: [MapNode] {
        guard let doc else { return [] }

        // 점으로 쓸 후보
        var base: [(id: UUID, name: String, color: Color, isNote: Bool)] = []
        let kinds = NoteKind.allCases
        for note in doc.settingNotes {
            let index = kinds.firstIndex(of: note.kind) ?? 0
            let hue = Double(index) / Double(max(kinds.count, 1))
            base.append((note.id, note.title, Color(hue: hue, saturation: 0.45, brightness: 0.78), true))
        }
        if includeCharacters {
            for c in doc.characters {
                base.append((c.id, c.name, CharacterPalette.swatch(c.colorIndex), false))
            }
        }

        // 이어진 선의 수(들어오는 + 나가는)
        let present = Set(base.map { $0.id })
        var degree: [UUID: Int] = [:]
        for e in edgePairs where present.contains(e.from) && present.contains(e.to) {
            degree[e.from, default: 0] += 1
            degree[e.to, default: 0] += 1
        }

        var result: [MapNode] = []
        for item in base {
            let d = degree[item.id] ?? 0
            if hideIsolated && d == 0 { continue }
            result.append(MapNode(id: item.id, name: item.name, color: item.color, isNote: item.isNote, degree: d))
        }
        return result
    }

    private var scene: GraphScene {
        let shown = nodes
        let ids = Set(shown.map { $0.id })

        var items: [GraphNodeItem] = []
        for n in shown {
            if let p = positions[n.id] {
                items.append(GraphNodeItem(id: n.id, name: n.name, color: n.color, position: p))
            }
        }
        var edges: [GraphEdgeItem] = []
        for e in edgePairs where ids.contains(e.from) && ids.contains(e.to) {
            edges.append(GraphEdgeItem(id: UUID(), from: e.from, to: e.to,
                                       kind: Self.linkKind, label: "", directed: true))
        }
        return GraphScene(nodes: items, edges: edges, selectedNode: selected, selectedEdge: nil)
    }

    // MARK: 화면

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if !dataReady {
                ProgressView("지도를 만드는 중…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if (doc?.settingNotes.count ?? 0) + (doc?.characters.count ?? 0) < 2 {
                Text("설정 노트나 인물이 2개 이상일 때 지도를 그릴 수 있습니다.\n노트 본문에 [[이름]] 으로 다른 노트·인물을 가리키면 선이 생깁니다.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                optionBar
                Divider()
                canvas
                Divider()
                summary
            }
        }
        .onAppear { reload(fit: true) }
        .onChange(of: doc?.settingNotes.count) { _, _ in reload(fit: false) }
        .onChange(of: doc?.characters.count) { _, _ in reload(fit: false) }
        .onChange(of: includeCharacters) { _, _ in prepareLayout(fit: true) }
        .onChange(of: hideIsolated) { _, _ in prepareLayout(fit: true) }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("설정 지도").font(.headline).lineLimit(1).fixedSize()
            Spacer(minLength: 4)

            Button { reload(fit: false) } label: { Image(systemName: "arrow.clockwise") }
                .help("새로고침: 노트 본문의 [[링크]] 를 다시 읽어 지도를 갱신합니다.")
            Button { autoLayout() } label: { Image(systemName: "wand.and.rays") }
                .help("자동 배치: 링크 구조에 맞춰 모든 점을 다시 배치합니다.")
            Button { fitToView() } label: { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass") }
                .help("화면 맞춤")
            Button { setZoom(zoom / 1.2) } label: { Image(systemName: "minus.magnifyingglass") }
                .help("축소")
            Text("\(Int(zoom * 100))%").font(.caption).monospacedDigit().lineLimit(1).fixedSize()
            Button { setZoom(zoom * 1.2) } label: { Image(systemName: "plus.magnifyingglass") }
                .help("확대")
            Button { session.sidePanel = nil } label: { Image(systemName: "xmark") }
                .help("닫기")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var optionBar: some View {
        HStack(spacing: 12) {
            Toggle("인물 포함", isOn: $includeCharacters)
            Toggle("고립된 점 숨기기", isOn: $hideIsolated)
                .help("어디와도 링크로 이어지지 않은 노트·인물을 지도에서 뺍니다.")
            Spacer()
        }
        .toggleStyle(.checkbox)
        .controlSize(.small)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    // MARK: 캔버스

    private var canvas: some View {
        GeometryReader { geo in
            Canvas { context, size in
                scene.draw(into: &context, scale: zoom,
                           origin: CGPoint(x: pan.width, y: pan.height),
                           canvasSize: size, style: .screen)
            }
            .contentShape(Rectangle())
            .gesture(dragGesture)
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { setZoom(baseZoom * $0.magnification) }
                    .onEnded { _ in baseZoom = zoom }
            )
            .onAppear { canvasSize = geo.size }
            .onChange(of: geo.size) { _, newSize in canvasSize = newSize }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // 처음 닿은 곳에 따라 "점 이동" 또는 "화면 이동"을 한 번만 정한다.
                if dragMode == nil {
                    let p = toVirtual(value.startLocation)
                    if let id = scene.hitNode(at: p) {
                        dragMode = .node(id, positions[id] ?? p)
                    } else {
                        dragMode = .pan(pan)
                    }
                }
                guard let mode = dragMode else { return }
                switch mode {
                case .node(let id, let start):
                    positions[id] = CGPoint(x: start.x + value.translation.width / zoom,
                                            y: start.y + value.translation.height / zoom)
                case .pan(let start):
                    pan = CGSize(width: start.width + value.translation.width,
                                 height: start.height + value.translation.height)
                }
            }
            .onEnded { value in
                let moved = hypot(value.translation.width, value.translation.height)
                if moved < 4 {
                    selected = scene.hitNode(at: toVirtual(value.startLocation))
                }
                dragMode = nil
            }
    }

    private func toVirtual(_ screen: CGPoint) -> CGPoint {
        CGPoint(x: (screen.x - pan.width) / zoom, y: (screen.y - pan.height) / zoom)
    }

    // MARK: 아래 요약

    private var summary: some View {
        let shown = nodes
        let noteNodes = shown.filter { $0.isNote }
        let isolatedNotes = noteNodes.filter { $0.degree == 0 }
        let hubs: [MapNode] = Array(shown.filter { $0.degree > 0 }.sorted { $0.degree > $1.degree }.prefix(5))

        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let id = selected, let node = shown.first(where: { $0.id == id }) {
                    selectionBox(node)
                }

                HStack(spacing: 14) {
                    stat("노트 \(noteNodes.count)", symbol: "note.text")
                    stat("선 \(scene.edges.count)", symbol: "arrow.right")
                    stat("고립 \(isolatedNotes.count)", symbol: "circle.dashed")
                    if missingCount > 0 {
                        stat("없는 링크 \(missingCount)", symbol: "questionmark.circle")
                    }
                }
                .font(.caption)
                .lineLimit(1)

                if !hubs.isEmpty {
                    Text("허브 (이어진 선이 많은 순)").font(.caption).foregroundStyle(.secondary)
                    ForEach(hubs) { hub in
                        Button { select(hub.id) } label: {
                            HStack {
                                Circle().fill(hub.color).frame(width: 8, height: 8)
                                Text(hub.name).lineLimit(1)
                                Spacer()
                                Text("\(hub.degree)").foregroundStyle(.secondary).monospacedDigit()
                            }
                            .font(.callout)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !isolatedNotes.isEmpty {
                    Text("고립된 노트 — 어디서도 링크하지 않고, 링크하지도 않는 노트").font(.caption).foregroundStyle(.secondary)
                    ForEach(isolatedNotes.prefix(8)) { n in
                        Button { select(n.id) } label: {
                            Label(n.name, systemImage: "circle.dashed").lineLimit(1)
                        }
                        .buttonStyle(.link)
                        .font(.callout)
                    }
                    if isolatedNotes.count > 8 {
                        Text("… 외 \(isolatedNotes.count - 8)개").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 90, maxHeight: 230)
    }

    private func stat(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol).foregroundStyle(.secondary)
    }

    /// 고른 점의 동작과 이웃 목록.
    private func selectionBox(_ node: MapNode) -> some View {
        let outgoing: [UUID] = edgePairs.filter { $0.from == node.id }.map { $0.to }
        let incoming: [UUID] = edgePairs.filter { $0.to == node.id }.map { $0.from }

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(node.color).frame(width: 10, height: 10)
                Text(node.name).font(.headline).lineLimit(1)
                Spacer()
                Button { selected = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }

            HStack {
                if node.isNote {
                    Button("가운데 창에서 열기") {
                        session.openNote(node.id)
                        // 이미 노트/분할 모드면 그대로 두고, 본문 모드일 때만 분할로 바뀐다. (openNote 가 처리)
                    }
                } else {
                    Button("인물 패널에서 보기") {
                        session.sidePanel = .characters
                        session.selectedCharacterID = node.id
                    }
                }
            }
            .controlSize(.small)

            neighborList(title: "이 점이 가리키는 곳", ids: outgoing)
            neighborList(title: "이 점을 가리키는 곳", ids: incoming)
        }
        .padding(8)
        .background(Color.secondary.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private func neighborList(title: String, ids: [UUID]) -> some View {
        let unique: [UUID] = Array(Set(ids)).sorted { $0.uuidString < $1.uuidString }
        if !unique.isEmpty {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ForEach(unique, id: \.self) { id in
                Button { select(id) } label: {
                    Text(displayName(of: id)).lineLimit(1)
                }
                .buttonStyle(.link)
                .font(.callout)
            }
        }
    }

    private func displayName(of id: UUID) -> String {
        if let n = doc?.settingNotes.first(where: { $0.id == id }) { return n.title }
        if let c = doc?.characters.first(where: { $0.id == id }) { return c.name }
        return "(삭제됨)"
    }

    /// 점을 고르고, 화면 가운데로 가져온다.
    private func select(_ id: UUID) {
        selected = id
        if let p = positions[id] {
            pan = CGSize(width: canvasSize.width / 2 - p.x * zoom,
                         height: canvasSize.height / 2 - p.y * zoom)
        }
    }

    // MARK: 보기 조작

    private func setZoom(_ newValue: CGFloat) {
        let target = min(max(newValue, 0.2), 3)
        let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
        let ratio = target / zoom
        pan = CGSize(width: center.x - (center.x - pan.width) * ratio,
                     height: center.y - (center.y - pan.height) * ratio)
        zoom = target
    }

    private func fitToView() {
        let points: [CGPoint] = nodes.compactMap { positions[$0.id] }
        guard let first = points.first else { return }

        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let width = max(maxX - minX + 160, 240)
        let height = max(maxY - minY + 160, 200)
        let z = min(canvasSize.width / width, canvasSize.height / height, 1.4)

        zoom = z; baseZoom = z
        let mid = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        pan = CGSize(width: canvasSize.width / 2 - mid.x * z, height: canvasSize.height / 2 - mid.y * z)
    }

    // MARK: 데이터 · 배치

    /// 노트 파일을 읽어 링크 쌍을 새로 만든다.
    private func reload(fit: Bool) {
        guard let doc else { return }
        let pairs = doc.allLinkPairs()

        var seen = Set<LinkEdge>()
        var list: [LinkEdge] = []
        var missing = 0
        for pair in pairs {
            let fromID: UUID
            switch pair.from.source {
            case .note(let id):      fromID = id
            case .character(let id): fromID = id
            }
            let toID: UUID
            switch pair.to {
            case .note(let id):      toID = id
            case .character(let id): toID = id
            case .missing:
                missing += 1
                continue
            }
            if fromID == toID { continue }
            let edge = LinkEdge(from: fromID, to: toID)
            if seen.insert(edge).inserted { list.append(edge) }
        }
        edgePairs = list
        missingCount = missing
        dataReady = true
        prepareLayout(fit: fit)
    }

    /// 위치가 없는 점에만 자리를 준다. (이미 있던 점은 제자리)
    private func prepareLayout(fit: Bool) {
        let shown = nodes
        let ids = shown.map { $0.id }
        let known = positions.filter { ids.contains($0.key) }
        let missingIDs = ids.filter { known[$0] == nil }

        if !missingIDs.isEmpty {
            var start = GraphLayout.ring(for: ids)
            for (id, p) in known { start[id] = p }
            let pairs: [(UUID, UUID)] = edgePairs.map { ($0.from, $0.to) }
            positions = GraphLayout.relax(ids: ids, edges: pairs, start: start,
                                          pinned: Set(known.keys), iterations: 250)
        }
        if fit {
            // 캔버스 크기가 정해진 다음 프레임에 맞춘다.
            DispatchQueue.main.async { fitToView() }
        }
    }

    /// 모든 점을 처음부터 다시 배치한다.
    private func autoLayout() {
        let ids = nodes.map { $0.id }
        let pairs: [(UUID, UUID)] = edgePairs.map { ($0.from, $0.to) }
        positions = GraphLayout.relax(ids: ids, edges: pairs, start: GraphLayout.ring(for: ids),
                                      pinned: [], iterations: 300)
        fitToView()
    }
}
