//
//  RelationGraphSheet.swift
//  Inkwell
//
//  인물 관계도 화면. (⇧⌘R, 도구 막대 "관계도")
//
//   왼쪽  캔버스   인물이 노드, 관계가 선. 노드를 끌어 옮기고, 빈 곳을 끌면 화면 이동, 핀치/버튼으로 확대·축소.
//   위쪽  도구줄   자동 배치 · 화면 맞춤 · 확대/축소 · 내보내기(PNG/PDF) · 시점 슬라이더 · 종류 필터
//   오른쪽 편집창   선택한 관계(종류·이름표·방향·유효 기간·메모) / 선택한 인물의 관계 목록 / 공동 등장 제안
//
//  조작 요약
//   - 노드 클릭: 그 인물 선택 → 오른쪽에서 관계 추가·목록 보기
//   - 선 클릭: 그 관계 선택 → 오른쪽에서 편집
//   - 노드 드래그: 위치 이동 (놓을 때 relations.json 에 저장)
//   - 빈 곳 드래그: 화면 이동
//
//  시점 슬라이더
//   켜면 슬라이더가 가리키는 챕터 시점에 "유효한" 관계만 보인다. (관계마다 시작·종료 챕터를 정해 둔다.)
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct RelationGraphSheet: View {

    @EnvironmentObject var session: EditorSession

    // 노드 위치 (가상 좌표). 드래그 중에는 여기만 바뀌고, 놓을 때 저장한다.
    @State private var positions: [UUID: CGPoint] = [:]

    @State private var selectedNode: UUID?
    @State private var selectedRelation: UUID?

    // 보기 상태: 화면 좌표 = 가상 좌표 × zoom + pan
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var canvasSize = CGSize(width: 640, height: 520)
    @State private var dragMode: DragMode?

    // 필터
    @State private var timeEnabled = false
    @State private var timeIndex: Double = 0
    @State private var hiddenKinds: Set<RelationKind> = []
    @State private var showIsolated = true

    // 공동 등장 제안
    @State private var suggestions: [PairSuggestion] = []
    @State private var hasSuggested = false
    @State private var isSuggesting = false

    private enum DragMode {
        case node(UUID, CGPoint)    // (끌고 있는 노드, 시작 위치)
        case pan(CGSize)            // 시작할 때의 pan
    }

    // MARK: 파생 값

    private var doc: ProjectDocument? { session.document }
    private var timeline: [TimelineChapter] { doc?.timelineChapters ?? [] }

    private var chapterOrder: [UUID: Int] {
        Dictionary(uniqueKeysWithValues: timeline.enumerated().map { ($1.id, $0) })
    }

    /// 슬라이더 값을 챕터 범위 안으로 맞춘 정수.
    private var currentTimeIndex: Int {
        max(0, min(Int(timeIndex), timeline.count - 1))
    }

    private var visibleRelations: [CharacterRelation] {
        guard let doc else { return [] }
        let known = Set(doc.characters.map { $0.id })
        let order = chapterOrder
        return doc.relations.filter { r in
            known.contains(r.fromID) && known.contains(r.toID)
                && !hiddenKinds.contains(r.kind)
                && (!timeEnabled || RelationTimeline.isActive(r, at: currentTimeIndex, order: order))
        }
    }

    private var visibleCharacters: [StoryCharacter] {
        guard let doc else { return [] }
        if showIsolated { return doc.characters }
        let used = Set(visibleRelations.flatMap { [$0.fromID, $0.toID] })
        return doc.characters.filter { used.contains($0.id) }
    }

    private var scene: GraphScene {
        GraphScene(
            nodes: visibleCharacters.compactMap { c in
                positions[c.id].map { GraphNodeItem(id: c.id, name: c.name, color: CharacterPalette.swatch(c.colorIndex), position: $0) }
            },
            edges: visibleRelations.map {
                GraphEdgeItem(id: $0.id, from: $0.fromID, to: $0.toID, kind: $0.kind, label: $0.label, directed: $0.directed)
            },
            selectedNode: selectedNode,
            selectedEdge: selectedRelation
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
            filterBar
            Divider()

            if (doc?.characters.count ?? 0) < 2 {
                Text("관계도는 인물이 2명 이상일 때 쓸 수 있습니다.\n[인물·설정] 패널에서 인물을 먼저 추가하세요.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    canvas
                    Divider()
                    inspector.frame(width: 310)
                }
            }
        }
        .frame(minWidth: 1000, minHeight: 640)
        .onAppear { prepareLayout() }
        // 인물이 추가·삭제되면 새 노드의 위치를 잡는다.
        .onChange(of: doc?.characters.count) { _, _ in prepareLayout(fit: false) }
    }

    // MARK: 도구줄

    private var header: some View {
        HStack(spacing: 10) {
            Text("인물 관계도").font(.headline)
            Spacer()

            Button { autoLayout() } label: { Label("자동 배치", systemImage: "wand.and.rays") }
                .help("모든 노드를 관계에 맞춰 다시 배치합니다. (손으로 옮긴 위치도 바뀝니다.)")

            Button { fitToView() } label: { Label("화면 맞춤", systemImage: "arrow.up.left.and.down.right.magnifyingglass") }

            Button { setZoom(zoom / 1.2) } label: { Image(systemName: "minus.magnifyingglass") }
            Text("\(Int(zoom * 100))%").monospacedDigit().frame(width: 44)
            Button { setZoom(zoom * 1.2) } label: { Image(systemName: "plus.magnifyingglass") }

            Menu {
                Button("PNG 이미지로…") { exportGraph(png: true) }
                Button("PDF로…") { exportGraph(png: false) }
            } label: { Label("내보내기", systemImage: "square.and.arrow.up") }
                .menuIndicator(.hidden)
                .fixedSize()

            Button("닫기") { session.showRelations = false }
                .keyboardShortcut(.cancelAction)
        }
        .controlSize(.small)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var filterBar: some View {
        HStack(spacing: 14) {
            // 시점 슬라이더
            Toggle("시점", isOn: $timeEnabled)
                .toggleStyle(.switch)
                .disabled(timeline.count < 2)
                .help("켜면 슬라이더가 가리키는 챕터 시점에 유효한 관계만 보입니다.")

            if timeEnabled && timeline.count >= 2 {
                Slider(value: $timeIndex, in: 0...Double(timeline.count - 1), step: 1)
                    .frame(width: 220)
                let chapter = timeline[currentTimeIndex]
                Text("\(currentTimeIndex + 1)/\(timeline.count) · \(chapter.title)")
                    .font(.callout)
                    .lineLimit(1)
                    .frame(maxWidth: 240, alignment: .leading)
            }

            Spacer()

            Toggle("관계 없는 인물도 표시", isOn: $showIsolated)
                .toggleStyle(.checkbox)

            Menu {
                ForEach(RelationKind.allCases) { kind in
                    Toggle(kind.label, isOn: Binding(
                        get: { !hiddenKinds.contains(kind) },
                        set: { shown in
                            if shown { hiddenKinds.remove(kind) } else { hiddenKinds.insert(kind) }
                        }))
                }
            } label: {
                Label(hiddenKinds.isEmpty ? "종류 필터" : "종류 필터 (\(hiddenKinds.count)개 숨김)",
                      systemImage: "line.3.horizontal.decrease.circle")
            }
            .fixedSize()
        }
        .controlSize(.small)
        .padding(.horizontal, 12).padding(.vertical, 6)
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
            selectedNode = id; selectedRelation = nil
        } else if let id = current.hitEdge(at: p, tolerance: 10 / zoom) {
            selectedRelation = id; selectedNode = nil
        } else {
            selectedNode = nil; selectedRelation = nil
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

    // MARK: 오른쪽 편집창

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let id = selectedRelation, let rel = relation(id) {
                    relationEditor(rel)
                } else if let id = selectedNode, let character = doc?.characters.first(where: { $0.id == id }) {
                    nodePanel(character)
                } else {
                    Text("노드(인물)를 누르면 관계를 추가할 수 있고,\n선(관계)을 누르면 편집할 수 있습니다.")
                        .font(.callout).foregroundStyle(.secondary)
                }

                Divider()
                suggestionSection
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // 선택한 인물

    @ViewBuilder
    private func nodePanel(_ character: StoryCharacter) -> some View {
        let related = (doc?.relations ?? []).filter { $0.involves(character.id) }
        let others = (doc?.characters ?? []).filter { $0.id != character.id }

        HStack {
            Circle().fill(CharacterPalette.swatch(character.colorIndex)).frame(width: 12, height: 12)
            Text(character.name).font(.headline)
            Spacer()
            Button("인물 편집") {
                session.showRelations = false
                session.openStory(characterID: character.id)
            }
            .controlSize(.small)
        }

        Menu {
            ForEach(others) { other in
                Button(other.name) { addRelation(character.id, other.id) }
            }
        } label: {
            Label("다른 인물과 관계 추가", systemImage: "link.badge.plus")
        }
        .fixedSize()

        Text("관계 \(related.count)개").font(.subheadline).foregroundStyle(.secondary)

        ForEach(related) { rel in
            let otherID = rel.fromID == character.id ? rel.toID : rel.fromID
            Button {
                selectedRelation = rel.id; selectedNode = nil
            } label: {
                HStack(spacing: 6) {
                    Rectangle().fill(rel.kind.color).frame(width: 14, height: 3)
                    Text(name(of: otherID))
                    if !rel.label.isEmpty { Text("· \(rel.label)").foregroundStyle(.secondary) }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // 선택한 관계

    @ViewBuilder
    private func relationEditor(_ rel: CharacterRelation) -> some View {
        HStack {
            Text("\(name(of: rel.fromID)) \(rel.directed ? "→" : "—") \(name(of: rel.toID))")
                .font(.headline)
            Spacer()
        }

        Picker("종류", selection: field(rel, \.kind)) {
            ForEach(RelationKind.allCases) { Text($0.label).tag($0) }
        }

        TextField("이름표 (예: 몰래 흠모함, 스승)", text: field(rel, \.label))
            .textFieldStyle(.roundedBorder)

        HStack {
            Toggle("방향 있음 (화살표)", isOn: field(rel, \.directed))
            Spacer()
            Button("방향 바꾸기") {
                var swapped = rel
                swapped.fromID = rel.toID
                swapped.toID = rel.fromID
                session.updateRelation(swapped)
            }
            .controlSize(.small)
        }

        // 유효 기간 (시점 슬라이더가 쓰는 값)
        VStack(alignment: .leading, spacing: 6) {
            Text("유효 기간").font(.subheadline).foregroundStyle(.secondary)
            chapterPicker("시작", selection: field(rel, \.startChapterID), nilLabel: "처음부터")
            chapterPicker("종료", selection: field(rel, \.endChapterID), nilLabel: "끝까지")

            if timeEnabled && timeline.count >= 2 {
                let here = timeline[currentTimeIndex].id
                HStack {
                    Button("여기서 시작") { var r = rel; r.startChapterID = here; session.updateRelation(r) }
                    Button("여기서 끝") { var r = rel; r.endChapterID = here; session.updateRelation(r) }
                }
                .controlSize(.small)
                .help("지금 슬라이더가 가리키는 챕터를 시작/종료로 지정합니다.")
            }
        }

        Text("메모").font(.subheadline).foregroundStyle(.secondary)
        TextEditor(text: field(rel, \.note))
            .font(.body)
            .frame(height: 90)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))

        Button("관계 삭제", role: .destructive) {
            selectedRelation = nil
            session.deleteRelation(rel.id)
        }
        .controlSize(.small)
    }

    private func chapterPicker(_ title: String, selection: Binding<UUID?>, nilLabel: String) -> some View {
        Picker(title, selection: selection) {
            Text(nilLabel).tag(UUID?.none)
            ForEach(timeline) { chapter in
                Text(chapter.volumeTitle.isEmpty ? chapter.title : "\(chapter.volumeTitle) · \(chapter.title)")
                    .tag(Optional(chapter.id))
            }
        }
    }

    /// 관계의 한 필드를 편집하는 바인딩. 값이 바뀌면 바로 저장한다. (relations.json 은 작은 파일이다.)
    private func field<T>(_ rel: CharacterRelation, _ keyPath: WritableKeyPath<CharacterRelation, T>) -> Binding<T> {
        Binding(
            get: { (relation(rel.id) ?? rel)[keyPath: keyPath] },
            set: { newValue in
                var updated = relation(rel.id) ?? rel
                updated[keyPath: keyPath] = newValue
                session.updateRelation(updated)
            }
        )
    }

    private func addRelation(_ a: UUID, _ b: UUID) {
        if let id = session.addRelation(from: a, to: b) {
            selectedRelation = id; selectedNode = nil
        }
    }

    // MARK: 공동 등장 제안

    @ViewBuilder
    private var suggestionSection: some View {
        Text("공동 등장 제안").font(.subheadline.bold())
        Text("본문에서 같은 문단에 자주 함께 나오는데 아직 관계가 없는 인물 쌍을 찾아 줍니다. 관계의 종류는 직접 정하세요.")
            .font(.caption).foregroundStyle(.secondary)

        Button { findSuggestions() } label: {
            Label(isSuggesting ? "찾는 중…" : "본문에서 찾기", systemImage: "text.magnifyingglass")
        }
        .disabled(isSuggesting)
        .controlSize(.small)

        if hasSuggested && suggestions.isEmpty && !isSuggesting {
            Text("제안할 쌍이 없습니다. (같은 문단에 3번 이상 함께 나온 쌍만 보여 줍니다.)")
                .font(.caption).foregroundStyle(.secondary)
        }

        ForEach(suggestions) { s in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(name(of: s.a)) · \(name(of: s.b))")
                    Text("같은 문단 \(s.paragraphs)곳 · \(s.chapters)개 챕터")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("추가") {
                    if let id = session.addRelation(from: s.a, to: s.b) {
                        suggestions.removeAll { $0.id == s.id }
                        selectedRelation = id; selectedNode = nil
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private func findSuggestions() {
        guard let doc, !isSuggesting else { return }

        // 파일 읽기는 메인에서, 계산은 읽어 온 값으로 백그라운드에서.
        let chapters = doc.chapterTexts()
        let specs = doc.characters.map { CharacterSpec($0) }
        let existing = Set(doc.relations.map { RelationSuggester.pairKey($0.fromID, $0.toID) })

        isSuggesting = true
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) {
                RelationSuggester.suggest(chapters: chapters, specs: specs, existingPairs: existing)
            }.value
            suggestions = result
            hasSuggested = true
            isSuggesting = false
        }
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
