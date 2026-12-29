//
//  RelationPanel.swift
//  Inkwell
//
//  인물 관계도 — 오른쪽 패널 버전. (⇧⌘R, 도구 막대 "관계도")
//
//  1.5차 이전에는 큰 시트(RelationGraphSheet)였지만, 글을 쓰면서 곁에 두고 볼 수 있도록 오른쪽 패널로 옮겼다.
//  패널은 "보고, 고르고, 끌어 옮기는" 일만 하고, 세부 편집은 [세부 설정] 버튼으로 여는 별도 창(RelationDetailView)이 맡는다.
//
//   위   제목줄   자동 배치 · 화면 맞춤 · 확대/축소 · 내보내기 · 세부 설정 · 닫기
//        필터줄   시점 슬라이더 / 종류 칩(눌러서 숨기기·보이기) / 관계 없는 인물 표시
//   가운데 캔버스  인물=노드, 관계=선. 노드 드래그=이동, 빈 곳 드래그=화면 이동, 핀치/버튼=확대·축소
//   아래  선택 요약  고른 인물/관계의 한눈 요약 + 빠른 동작(종류 바꾸기, 관계 추가, 삭제 …)
//
//  선택·필터 상태는 session.relationView(RelationViewState)에 있어 별도 창과 공유된다.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 패널의 바깥 껍데기. RelationViewState 를 @ObservedObject 로 붙들기 위한 얇은 래퍼다.
/// (session.relationView 는 let 이라 session 이 바뀌어도 알림이 오지 않으므로, 여기서 직접 관찰한다.)
struct RelationPanel: View {
    @EnvironmentObject var session: EditorSession
    var body: some View {
        RelationPanelContent(rv: session.relationView)
    }
}

private struct RelationPanelContent: View {

    @EnvironmentObject var session: EditorSession
    @ObservedObject var rv: RelationViewState

    // 노드 위치 (가상 좌표). 드래그 중에는 여기만 바뀌고, 놓을 때 저장한다.
    @State private var positions: [UUID: CGPoint] = [:]

    // 보기 상태: 화면 좌표 = 가상 좌표 × zoom + pan
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var canvasSize = CGSize(width: 340, height: 360)
    @State private var dragMode: DragMode?

    private enum DragMode {
        case node(UUID, CGPoint)    // (끌고 있는 노드, 시작 위치)
        case pan(CGSize)            // 시작할 때의 pan
    }

    // MARK: 파생 값

    private var doc: ProjectDocument? { session.document }
    private var timeline: [TimelineChapter] { doc?.timelineChapters ?? [] }
    private var currentTimeIndex: Int { rv.clampedTimeIndex(count: timeline.count) }

    private var visibleRelations: [CharacterRelation] {
        guard let doc else { return [] }
        return rv.visibleRelations(in: doc)
    }

    private var visibleCharacters: [StoryCharacter] {
        guard let doc else { return [] }
        return rv.visibleCharacters(in: doc, relations: visibleRelations)
    }

    private var scene: GraphScene {
        let doc = self.doc
        return GraphScene(
            nodes: visibleCharacters.compactMap { c in
                positions[c.id].map { GraphNodeItem(id: c.id, name: c.name, color: CharacterPalette.swatch(c.colorIndex), position: $0) }
            },
            edges: visibleRelations.map {
                GraphEdgeItem(id: $0.id, from: $0.fromID, to: $0.toID,
                              kind: doc?.relationKind(for: $0.kind) ?? RelationKind.unknown,
                              label: $0.label, directed: $0.directed)
            },
            selectedNode: rv.selectedNode,
            selectedEdge: rv.selectedRelation
        )
    }

    private func name(of id: UUID) -> String {
        doc?.characters.first(where: { $0.id == id })?.name ?? "(삭제된 인물)"
    }

    private func relation(_ id: UUID) -> CharacterRelation? {
        doc?.relations.first(where: { $0.id == id })
    }

    // MARK: 화면

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if (doc?.characters.count ?? 0) < 2 {
                Text("관계도는 인물이 2명 이상일 때 쓸 수 있습니다.\n[인물] 패널에서 인물을 먼저 추가하세요.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                filterBar
                Divider()
                canvas
                Divider()
                selectionSummary
            }
        }
        .onAppear { prepareLayout() }
        // 인물이 추가·삭제되면 새 노드의 위치를 잡는다.
        .onChange(of: doc?.characters.count) { _, _ in prepareLayout(fit: false) }
        // 세부 설정 창에서 "공동 등장 제안"으로 관계를 더하는 등 외부 변경이 있어도 노드 위치는 유지된다.
    }

    // MARK: 제목줄 (좁은 패널이라 아이콘 위주)

    private var header: some View {
        HStack(spacing: 6) {
            Text("관계도").font(.headline).lineLimit(1).fixedSize()
            Spacer(minLength: 4)

            Button { autoLayout() } label: { Image(systemName: "wand.and.rays") }
                .help("자동 배치: 모든 노드를 관계에 맞춰 다시 배치합니다. (손으로 옮긴 위치도 바뀝니다.)")

            Button { fitToView() } label: { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass") }
                .help("화면 맞춤")

            Button { setZoom(zoom / 1.2) } label: { Image(systemName: "minus.magnifyingglass") }
                .help("축소")
            Text("\(Int(zoom * 100))%").font(.caption).monospacedDigit().lineLimit(1).fixedSize()
            Button { setZoom(zoom * 1.2) } label: { Image(systemName: "plus.magnifyingglass") }
                .help("확대")

            Menu {
                Button("PNG 이미지로…") { exportGraph(png: true) }
                Button("PDF로…") { exportGraph(png: false) }
            } label: { Image(systemName: "square.and.arrow.up") }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("관계도를 그림 파일로 내보내기")

            Button { session.openRelationDetail() } label: { Label("세부 설정", systemImage: "slider.horizontal.3") }
                .help("관계 편집 · 종류 관리 · 공동 등장 제안을 별도 창으로 엽니다.")

            Button { session.sidePanel = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("패널 닫기")
        }
        .controlSize(.small)
        .padding(.horizontal, 10).padding(.vertical, 8)
    }

    // MARK: 필터줄

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle("시점", isOn: $rv.timeEnabled)
                    .toggleStyle(.switch)
                    .disabled(timeline.count < 2)
                    .help("켜면 슬라이더가 가리키는 챕터 시점에 유효한 관계만 보입니다.")
                    .fixedSize()

                if rv.timeEnabled && timeline.count >= 2 {
                    Slider(value: $rv.timeIndex, in: 0...Double(timeline.count - 1), step: 1)
                }
                Spacer(minLength: 0)

                Menu {
                    Toggle("관계 없는 인물도 표시", isOn: $rv.showIsolated)
                    Divider()
                    Button("숨긴 종류 모두 보이기") { rv.hiddenKinds.removeAll() }
                        .disabled(rv.hiddenKinds.isEmpty)
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuIndicator(.hidden)
                    .fixedSize()
            }

            if rv.timeEnabled && timeline.count >= 2 {
                Text("\(currentTimeIndex + 1)/\(timeline.count) · \(timeline[currentTimeIndex].title)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }

            kindChips
        }
        .controlSize(.small)
        .padding(.horizontal, 10).padding(.vertical, 6)
    }

    /// 종류 칩. 누르면 그 종류를 숨기거나 다시 보인다. (색 막대 = 그래프의 선 색)
    private var kindChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(doc?.relationKinds ?? []) { kind in
                    let hidden = rv.hiddenKinds.contains(kind.id)
                    Button {
                        if hidden { rv.hiddenKinds.remove(kind.id) } else { rv.hiddenKinds.insert(kind.id) }
                    } label: {
                        HStack(spacing: 4) {
                            Rectangle().fill(kind.color).frame(width: 12, height: 3)
                            Text(kind.label).lineLimit(1).fixedSize()
                        }
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(hidden ? 0.05 : 0.15)))
                        .opacity(hidden ? 0.45 : 1)
                    }
                    .buttonStyle(.plain)
                    .help(hidden ? "\(kind.label) 관계 보이기" : "\(kind.label) 관계 숨기기")
                }
            }
        }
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
                // 처음 닿은 곳에 따라 "노드 이동" 또는 "화면 이동"을 한 번만 정한다.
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
                    handleClick(at: value.startLocation)
                } else if case .node(let id, _)? = dragMode, let p = positions[id] {
                    session.saveGraphPositions([id: GraphPoint(p)])
                }
                dragMode = nil
            }
    }

    private func toVirtual(_ screen: CGPoint) -> CGPoint {
        CGPoint(x: (screen.x - pan.width) / zoom, y: (screen.y - pan.height) / zoom)
    }

    private func handleClick(at location: CGPoint) {
        let p = toVirtual(location)
        let current = scene
        if let id = current.hitNode(at: p) {
            rv.select(node: id)
        } else if let id = current.hitEdge(at: p, tolerance: 10 / zoom) {
            rv.select(relation: id)
        } else {
            rv.clearSelection()
        }
    }

    // MARK: 보기 조작

    /// 화면 한가운데를 기준으로 확대·축소한다.
    private func setZoom(_ newValue: CGFloat) {
        let target = min(max(newValue, 0.2), 3)
        let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
        let ratio = target / zoom
        pan = CGSize(width: center.x - (center.x - pan.width) * ratio,
                     height: center.y - (center.y - pan.height) * ratio)
        zoom = target
    }

    /// 보이는 노드가 모두 들어오도록 확대 비율과 위치를 맞춘다.
    private func fitToView() {
        let points = visibleCharacters.compactMap { positions[$0.id] }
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

    // MARK: 배치

    /// 저장된 위치를 불러오고, 위치가 없는 인물은 새로 배치한다.
    private func prepareLayout(fit: Bool = true) {
        guard let doc else { return }

        var current = positions.isEmpty ? doc.graphPositions.mapValues { $0.cgPoint } : positions
        let missing = doc.characters.map { $0.id }.filter { current[$0] == nil }

        if !missing.isEmpty {
            for (id, p) in GraphLayout.ring(for: missing) { current[id] = p }
            let relaxed = GraphLayout.relax(
                ids: doc.characters.map { $0.id },
                edges: doc.relations.map { ($0.fromID, $0.toID) },
                start: current,
                pinned: Set(current.keys).subtracting(missing),   // 이미 놓인 노드는 제자리
                iterations: 200
            )
            for id in missing { current[id] = relaxed[id] }
            session.saveGraphPositions(Dictionary(uniqueKeysWithValues: missing.compactMap { id in
                current[id].map { (id, GraphPoint($0)) }
            }))
        }
        positions = current
        if fit { DispatchQueue.main.async { fitToView() } }
    }

    private func autoLayout() {
        guard let doc else { return }
        let relaxed = GraphLayout.relax(
            ids: doc.characters.map { $0.id },
            edges: doc.relations.map { ($0.fromID, $0.toID) },
            start: positions,
            iterations: 350
        )
        positions = relaxed
        session.saveGraphPositions(relaxed.mapValues { GraphPoint($0) })
        fitToView()
    }


    // MARK: 아래 선택 요약

    @ViewBuilder
    private var selectionSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let id = rv.selectedRelation, let rel = relation(id), let doc {
                HStack {
                    Text("\(name(of: rel.fromID)) \(rel.directed ? "→" : "—") \(name(of: rel.toID))")
                        .font(.subheadline.bold()).lineLimit(1)
                    Spacer()
                    Button(role: .destructive) {
                        rv.clearSelection()
                        session.deleteRelation(rel.id)
                    } label: { Image(systemName: "trash") }
                        .help("이 관계 삭제")
                }
                HStack {
                    Picker("종류", selection: Binding(
                        get: { rel.kind },
                        set: { var r = rel; r.kind = $0; session.updateRelation(r) }
                    )) {
                        ForEach(doc.relationKinds) { Text($0.label).tag($0.id) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    TextField("이름표", text: Binding(
                        get: { relation(rel.id)?.label ?? rel.label },
                        set: { var r = relation(rel.id) ?? rel; r.label = $0; session.updateRelation(r) }
                    ))
                    .textFieldStyle(.roundedBorder)
                }
                Text("방향·유효 기간·메모는 [세부 설정]에서 고칠 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            } else if let id = rv.selectedNode, let character = doc?.characters.first(where: { $0.id == id }) {
                let related = (doc?.relations ?? []).filter { $0.involves(id) }
                let others = (doc?.characters ?? []).filter { $0.id != id }
                HStack {
                    Circle().fill(CharacterPalette.swatch(character.colorIndex)).frame(width: 10, height: 10)
                    Text(character.name).font(.subheadline.bold()).lineLimit(1)
                    Text("관계 \(related.count)개").font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    Spacer()
                    Menu {
                        ForEach(others) { other in
                            Button(other.name) {
                                if let rid = session.addRelation(from: id, to: other.id) { rv.select(relation: rid) }
                            }
                        }
                    } label: { Image(systemName: "link.badge.plus") }
                        .menuIndicator(.hidden).fixedSize()
                        .help("다른 인물과 관계 추가")
                    Button { session.openStory(characterID: id) } label: { Image(systemName: "person.text.rectangle") }
                        .help("인물 편집")
                }
            } else {
                Text("인물(노드)이나 관계(선)를 눌러 보세요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 내보내기 (PNG / PDF)

    private struct ExportFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// 지금 보이는 노드와 관계를 한 장의 그림으로 저장한다. (화면의 확대·이동과 무관하게 전체가 들어간다.)
    @MainActor
    private func exportGraph(png: Bool) {
        let current = scene
        guard !current.nodes.isEmpty else {
            session.errorMessage = "내보낼 인물이 없습니다."
            return
        }

        // 그림 크기 = 노드 영역 + 여백
        let xs = current.nodes.map { $0.position.x }, ys = current.nodes.map { $0.position.y }
        let pad: CGFloat = 90
        let minX = xs.min()! - pad, maxX = xs.max()! + pad
        let minY = ys.min()! - pad, maxY = ys.max()! + pad
        let size = CGSize(width: max(maxX - minX, 480), height: max(maxY - minY, 340))
        let origin = CGPoint(x: -minX, y: -minY)

        let panel = NSSavePanel()
        panel.allowedContentTypes = [png ? .png : .pdf]
        panel.nameFieldStringValue = "\(doc?.meta.title ?? "작품") 인물 관계도.\(png ? "png" : "pdf")"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let content = Canvas { context, canvas in
            current.draw(into: &context, scale: 1, origin: origin, canvasSize: canvas, style: .print)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .light)

        do {
            let renderer = ImageRenderer(content: content)
            if png {
                renderer.scale = 2
                guard let image = renderer.cgImage,
                      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                    throw ExportFailure(message: "이미지를 만들지 못했습니다.")
                }
                try data.write(to: url, options: .atomic)
            } else {
                var written = false
                renderer.render { renderSize, draw in
                    var box = CGRect(origin: .zero, size: renderSize)
                    guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
                    pdf.beginPDFPage(nil)
                    draw(pdf)
                    pdf.endPDFPage()
                    pdf.closePDF()
                    written = true
                }
                if !written { throw ExportFailure(message: "PDF를 만들지 못했습니다.") }
            }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            session.errorMessage = "관계도를 내보내지 못했습니다.\n\(error.localizedDescription)"
        }
    }
}
