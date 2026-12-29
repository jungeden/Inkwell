//
//  ContentView.swift
//  Inkwell
//
//  창 하나의 최상위 화면들.
//   WindowRoot    : 창 하나의 뿌리. 이 창의 EditorSession 을 만들고 하위 화면에 나눠 준다.
//   WelcomeView   : 프로젝트가 없을 때의 첫 화면
//   WorkspaceView : 챕터 사이드바 + 에디터 + 상태바(숨김 가능) + (오른쪽, 크기 조절·숨김 가능) 검색/이전 버전/인물/설정 노트/관계도/분석 패널
//
//  View 는 "그리기"만 담당하고, 실제 처리는 EditorSession / ProjectDocument 에 맡긴다.
//

import SwiftUI

// MARK: - 창의 뿌리

@MainActor
struct WindowRoot: View {

    /// 이 창 전용 편집 세션. 창이 살아 있는 동안 한 번만 만들어진다.
    @StateObject private var session = EditorSession()

    var body: some View {
        Group {
            if session.document == nil {
                WelcomeView()
            } else {
                WorkspaceView()
            }
        }
        .environmentObject(session)
        // 메뉴 명령(InkwellCommands)이 "지금 포커스된 창의 세션"을 찾을 수 있게 등록한다.
        .focusedSceneObject(session)
        // 이 창의 NSWindow 를 세션에 알려 준다. (다른 창에서 앞으로 가져오기, 닫힘 감지)
        .background(WindowAccessor { session.attachWindow($0) })
        .frame(minWidth: 820, minHeight: 520)
        // errorMessage(오류) 또는 infoMessage(성공 안내)가 생기면 알림창을 띄우고, 닫으면 둘 다 비운다.
        // 알림창이 하나뿐이어야 SwiftUI 가 "여러 알림이 동시에" 라며 하나를 무시하는 일이 없다.
        .alert("알림",
               isPresented: Binding(
                   get: { session.errorMessage != nil || session.infoMessage != nil },
                   set: { if !$0 { session.errorMessage = nil; session.infoMessage = nil } }
               )) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(session.errorMessage ?? session.infoMessage ?? "")
        }
    }
}

// MARK: - 환영 화면

struct WelcomeView: View {

    @EnvironmentObject var session: EditorSession

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "pencil.and.scribble")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)

            Text("Inkwell")
                .font(.largeTitle.bold())

            Text("작품을 저장할 폴더를 선택하세요.\n새 폴더를 고르면 새 프로젝트가 만들어집니다.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Button("프로젝트 폴더 열기 / 만들기…") {
                session.presentOpenPanel()
            }
            .keyboardShortcut(.defaultAction)
            .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 작업 화면

struct WorkspaceView: View {

    @EnvironmentObject var session: EditorSession

    // 집중 모드 / 타자기 스크롤 설정. 모든 창이 같은 값을 공유한다.
    @AppStorage("inkwell.focusMode") private var focusMode = false
    @AppStorage("inkwell.typewriterMode") private var typewriterMode = false
    // 인물 이름 하이라이트 (기본 켜짐).
    @AppStorage("inkwell.highlightCharacters") private var highlightCharacters = true

    // 모양 설정(서체·크기·색). 바뀌면 에디터가 즉시 다시 그려진다.
    @ObservedObject private var appearance = AppearanceSettings.shared

    // 오른쪽 패널 너비 (모든 창 공유, 재실행 후에도 유지) / 하단 상태바 표시 여부.
    @AppStorage("inkwell.panelWidth") private var panelWidth: Double = 380
    @AppStorage("inkwell.showStatusBar") private var showStatusBar = true

    /// 패널 가장자리를 끌기 시작할 때의 너비.
    @State private var dragStartWidth: Double?

    /// "새 권 만들기" 알림창의 입력값.
    @State private var newVolumeTitle = ""

    /// 오른쪽 패널 너비 한계. 너무 좁으면 쓸 수 없고, 너무 넓으면 에디터가 사라진다.
    private let minPanelWidth: Double = 300
    private let maxPanelWidth: Double = 760

    var body: some View {
        NavigationSplitView {
            ChapterSidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 360)
        } detail: {
          // 창이 좁아져도 에디터 열이 최소 폭(360pt)을 지키도록, 패널 너비를 남는 공간 안으로 줄여서 쓴다.
          GeometryReader { geo in
            HStack(spacing: 0) {
                centerArea
                    .frame(minWidth: centerMinWidth)

                // 오른쪽 패널 (검색 / 이전 버전 / 인물 / 설정 노트 / 관계도 / 분석). 왼쪽 가장자리를 끌면 너비가 바뀐다.
                if let panel = session.sidePanel {
                    panelResizeHandle
                    Group {
                        switch panel {
                        case .search:     SearchPanel()
                        case .history:    HistoryPanel()
                        case .characters: CharacterPanel()
                        case .notes:      NotePanel()
                        case .relations:  RelationPanel()
                        case .linkMap:    LinkMapPanel()
                        case .analysis:   AnalysisPanel()
                        }
                    }
                    .frame(width: CGFloat(min(clampedPanelWidth, max(minPanelWidth, Double(geo.size.width) - Double(centerMinWidth)))))
                }
            }
          }
        }
        .navigationTitle(windowTitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { session.createChapterAndSelect() } label: {
                    Label("새 챕터", systemImage: "plus")
                }
                .help("새 챕터 (⌘N)")

                Button { session.toggleSidePanel(.search) } label: {
                    Label("전체 검색", systemImage: "magnifyingglass")
                }
                .help("프로젝트 전체 검색 / 바꾸기 (⇧⌘F)")

                Button { session.toggleSidePanel(.characters) } label: {
                    Label("인물", systemImage: "person.2")
                }
                .help("인물 (⇧⌘J)")

                Button { session.toggleSidePanel(.notes) } label: {
                    Label("설정 노트", systemImage: "note.text")
                }
                .help("설정 노트 (⇧⌘L) · 빠른 열기 ⌘P")

                Button { session.toggleSidePanel(.relations) } label: {
                    Label("관계도", systemImage: "point.3.connected.trianglepath.dotted")
                }
                .help("인물 관계도 (⇧⌘R)")

                Button { session.toggleSidePanel(.linkMap) } label: {
                    Label("설정 지도", systemImage: "circle.hexagongrid")
                }
                .help("설정 노트·인물이 [[링크]]로 이어진 지도 (⇧⌘M)")

                Button { session.toggleSidePanel(.analysis) } label: {
                    Label("분석·점검", systemImage: "chart.bar.doc.horizontal")
                }
                .help("문체 통계 · 일관성 점검 · 등장 현황 (⇧⌘A)")

                Button { session.showExport = true } label: {
                    Label("내보내기", systemImage: "square.and.arrow.up")
                }
                .help("Word / EPUB / 원고지 PDF 등으로 내보내기 (⇧⌘E)")

                Button { session.toggleSidePanel(.history) } label: {
                    Label("이전 버전", systemImage: "clock.arrow.circlepath")
                }
                .help("이전 버전 보기 (⇧⌘Y)")

                Button { session.showSettings = true } label: {
                    Label("프로젝트 설정", systemImage: "gearshape")
                }
                .help("프로젝트 설정")

                // 서체·크기·색 같은 "모양 설정" (앱 전체 공통, ⌘,)
                SettingsLink {
                    Label("모양 설정", systemImage: "textformat.size")
                }
                .help("서체 · 글자 크기 · 색 · 테마 (⌘,)")

                // 오른쪽 패널 / 하단 상태바 숨기기·보이기
                Menu {
                    Button(session.sidePanel == nil ? "오른쪽 패널 보이기" : "오른쪽 패널 숨기기") {
                        session.toggleRightPanel()
                    }
                    Button(showStatusBar ? "하단 상태바 숨기기" : "하단 상태바 보이기") {
                        showStatusBar.toggle()
                    }
                    Divider()
                    Button("오른쪽 패널 너비 초기화") { panelWidth = 380 }
                } label: {
                    Label("화면 구성", systemImage: "sidebar.right")
                }
                .help("오른쪽 패널(⌥⌘R) · 하단 상태바(⌥⌘B) 숨기기/보이기")
            }
        }
        .sheet(isPresented: $session.showSettings) {
            ProjectSettingsView().environmentObject(session)
        }
        .sheet(isPresented: $session.showExport) {
            ExportSheet().environmentObject(session)
        }
        .sheet(isPresented: $session.showQuickOpen) {
            QuickOpenSheet().environmentObject(session)
        }
        .alert("새 권 만들기", isPresented: $session.showNewVolumePrompt) {
            TextField("권 이름 (예: 1권, 제2부)", text: $newVolumeTitle)
            Button("만들기") {
                session.addVolume(title: newVolumeTitle)
                newVolumeTitle = ""
            }
            Button("취소", role: .cancel) { newVolumeTitle = "" }
        }
    }

    // MARK: 오른쪽 패널 크기 조절

    private var clampedPanelWidth: Double { min(max(panelWidth, minPanelWidth), maxPanelWidth) }

    /// 패널 왼쪽 가장자리의 "끌어서 너비 바꾸기" 손잡이. 눈에 띄는 선은 1pt 이고, 잡기 쉽도록 보이지 않는 영역을 넓게 둔다.
    private var panelResizeHandle: some View {
        Divider()
            .overlay(
                Rectangle()
                    .fill(Color.clear)
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                if dragStartWidth == nil { dragStartWidth = clampedPanelWidth }
                                // 왼쪽으로 끌수록(translation < 0) 패널이 넓어진다.
                                let proposed = (dragStartWidth ?? clampedPanelWidth) - value.translation.width
                                panelWidth = min(max(proposed, minPanelWidth), maxPanelWidth)
                            }
                            .onEnded { _ in dragStartWidth = nil }
                    )
                    .help("끌어서 패널 너비 조절 (더블클릭: 기본 너비)")
                    .onTapGesture(count: 2) { panelWidth = 380 }
            )
    }

    /// 창 제목: "작품 제목 — 챕터 제목"
    private var windowTitle: String {
        guard let doc = session.document else { return "Inkwell" }
        if let id = session.selectedChapterID, let chapter = doc.chapter(id) {
            return "\(doc.meta.title) — \(chapter.title)"
        }
        return doc.meta.title
    }

    /// 가운데 영역의 최소 너비. 분할일 때는 양쪽이 각각 300pt 이상 되도록 넓힌다.
    private var centerMinWidth: CGFloat {
        session.centerMode == .split ? 640 : 360
    }

    /// 가운데 영역: 위의 탭바(본문 | 노트 | 분할) + 선택한 모드의 내용.
    ///   본문  챕터 에디터(+상태바)      노트  설정 노트 편집      분할  왼쪽 본문 | 오른쪽 노트
    private var centerArea: some View {
        VStack(spacing: 0) {
            centerTabBar
            Divider()
            switch session.centerMode {
            case .chapter:
                editorColumn
            case .note:
                NoteCenterPane()
            case .split:
                HSplitView {
                    editorColumn
                        .frame(minWidth: 300)
                    NoteCenterPane()
                        .frame(minWidth: 300)
                }
            }
        }
    }

    private var centerTabBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $session.centerMode) {
                Label("본문", systemImage: "doc.text").tag(EditorSession.CenterMode.chapter)
                Label("노트", systemImage: "note.text").tag(EditorSession.CenterMode.note)
                Label("분할", systemImage: "rectangle.split.2x1").tag(EditorSession.CenterMode.split)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 230)
            .help("가운데 영역: 본문 (⌥⌘1) · 노트 (⌥⌘2) · 본문|노트 분할 (⌥⌘3)")

            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }

    /// 에디터 + 상태바. 챕터가 선택되지 않았으면 안내 문구.
    @ViewBuilder
    private var editorColumn: some View {
        if session.selectedChapterID == nil {
            Text("왼쪽에서 챕터를 선택하세요.\n(다른 창에서 열려 있는 챕터는 선택하면 그 창이 앞으로 옵니다.)")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                EditorView(text: $session.text,
                           pendingSelection: $session.pendingSelection,
                           focusMode: focusMode,
                           typewriterMode: typewriterMode,
                           appearance: appearance.values,
                           onEdit: { session.textEdited() },
                           characters: (session.document?.characters ?? []).map { CharacterSpec($0) },
                           highlightEnabled: highlightCharacters,
                           onSelection: { session.currentSelection = $0 },
                           onCaretCharacter: { session.caretMoved(onto: $0) },
                           onMentionCounts: { session.updateMentionCounts($0) })
                if showStatusBar {
                    Divider()
                    StatusBarView()
                }
            }
        }
    }
}
