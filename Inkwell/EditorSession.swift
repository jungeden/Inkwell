//
//  EditorSession.swift
//  Inkwell
//
//  "창 하나"의 편집 상태. 창을 새로 열 때마다 하나씩 만들어진다.
//
//  ProjectDocument 와의 역할 분담
//   ProjectDocument : 프로젝트 폴더 하나당 하나. 구조(권/챕터), 파일, 글자 수 통계. 창들이 공유.
//   EditorSession   : 창 하나당 하나. 지금 어떤 챕터를 열었는지, 편집 중인 본문, 저장 상태, 열린 패널.
//
//  같은 챕터를 두 창에서 동시에 편집하면 서로의 글을 덮어쓰게 된다.
//  그래서 "한 챕터는 한 번에 한 창에서만" 열 수 있다.
//  이미 다른 창에서 열린 챕터를 고르면, 그 창을 앞으로 가져온다.
//
//  @MainActor : 이 클래스의 모든 코드는 메인 스레드에서만 실행된다.
//

import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers   // 내보내기 저장창의 파일 형식(UTType)

@MainActor
final class EditorSession: ObservableObject {

    // MARK: - 화면이 구독하는 상태

    /// 이 창이 열고 있는 프로젝트. nil 이면 환영 화면.
    @Published private(set) var document: ProjectDocument?

    /// 사이드바에서 선택된 챕터.
    @Published private(set) var selectedChapterID: UUID?

    /// 에디터에 표시 중인 본문. EditorView 와 양방향 바인딩.
    @Published var text: String = ""

    /// 현재 챕터의 글자 수 통계.
    @Published private(set) var currentStats = TextStats.empty

    @Published private(set) var saveState: SaveState = .saved

    /// nil 이 아니면 오류 알림창이 뜬다.
    @Published var errorMessage: String?

    /// 오른쪽에 열린 패널 (검색 / 이전 버전 / 인물 / 설정 노트 / 관계도 / 분석). nil 이면 패널이 숨겨진 상태.
    @Published var sidePanel: SidePanel? {
        didSet { if let sidePanel { lastSidePanel = sidePanel } }
    }

    /// 마지막으로 열었던 패널. "오른쪽 패널 숨기기/보이기"(⌥⌘R)가 숨기기 전 패널을 되살리는 데 쓴다.
    private(set) var lastSidePanel: SidePanel = .characters

    /// 알림창에 띄울 "성공/안내" 메시지. (오류는 errorMessage)
    @Published var infoMessage: String?

    // --- 인물 / 설정 노트 패널 상태 ---
    @Published var selectedCharacterID: UUID?

    /// 지금 열린 설정 노트. 바뀔 때마다 뒤로/앞으로 기록과 "최근 노트" 목록이 갱신된다.
    @Published var selectedNoteID: UUID? {
        didSet { noteSelectionChanged(from: oldValue) }
    }

    /// 노트 이동 기록. (브라우저의 뒤로/앞으로와 같다. 가장 최근 것이 배열의 끝)
    @Published private(set) var noteBackStack: [UUID] = []
    @Published private(set) var noteForwardStack: [UUID] = []

    /// 최근에 연 노트 (가장 최근이 앞). 최대 `recentNoteLimit` 개.
    @Published private(set) var recentNoteIDs: [UUID] = []
    private let recentNoteLimit = 8

    /// 뒤로/앞으로 이동 중에는 기록을 새로 쌓지 않기 위한 표시.
    private var isNavigatingNotes = false

    /// 가운데 영역에 무엇을 보이는가. 본문(챕터) / 설정 노트 / 둘을 나란히. (1.5차 추가)
    enum CenterMode: String { case chapter, note, split }
    @Published var centerMode: CenterMode = .chapter

    /// 빠른 열기(⌘P) 시트 표시 여부.
    @Published var showQuickOpen = false

    /// 관계도 패널의 화면 상태 (선택, 시점 슬라이더, 숨긴 종류 …). 패널을 닫았다 열어도 유지된다.
    let relationView = RelationViewState()

    /// "관계 세부 설정" 별도 창. 처음 열 때 만들고 이후 재사용한다.
    private var relationDetailWindow: NSWindow?

    /// 지금 커서가 놓인 인물 이름의 주인. 커서가 인물 이름 위에 있지 않으면 nil. (상태바 칩에 표시)
    @Published private(set) var caretCharacterID: UUID?

    /// 현재 챕터에서 인물별로 몇 번 언급됐는지. (에디터가 하이라이트를 계산할 때마다 갱신)
    @Published private(set) var mentionCounts: [UUID: Int] = [:]

    // --- 프로젝트 검색 상태 (패널을 닫았다 열어도 유지) ---
    @Published var searchQuery = ""
    @Published var searchReplacement = ""
    @Published var searchIgnoreCase = true
    @Published var searchUseRegex = false
    @Published var searchResult = SearchResult.empty
    @Published var searchHasSearched = false
    @Published var searchInfo: String?

    // --- 4단계: 분석 / 내보내기 상태 ---
    @Published var analysisTab: AnalysisTab = .style
    @Published private(set) var isAnalyzing = false
    @Published private(set) var styleReport: StyleReport?
    @Published private(set) var consistencyReport: ConsistencyReport?
    @Published private(set) var analysisStamp: Date?

    /// 내보내기 설정창 표시 여부.
    @Published var showExport = false

    /// 에디터의 현재 선택 범위. 화면을 다시 그릴 필요가 없으므로 @Published 가 아니다.
    /// ("선택한 글을 인물로 추가", "선택한 글을 메모로 보내기"에서 읽는다.)
    var currentSelection = NSRange(location: 0, length: 0)

    /// 프로젝트 설정 시트 / 새 권 만들기 알림창 표시 여부.
    @Published var showSettings = false
    @Published var showNewVolumePrompt = false

    /// "에디터가 다음 갱신 때 선택해 줄 범위". 검색 결과를 눌렀을 때 그 위치로 이동하는 데 쓴다.
    @Published var pendingSelection: NSRange?

    enum SaveState {
        case saved      // 디스크와 동일
        case unsaved    // 편집 중
        case failed     // 저장 실패
    }

    enum SidePanel {
        case search
        case history
        case characters    // 인물 (5단계 1.5차에서 설정 노트와 분리)
        case notes         // 설정 노트
        case relations     // 인물 관계도 (오른쪽 패널로 이동)
        case linkMap       // 설정 지도: 노트·인물이 [[링크]]로 이어진 모양 (1.5차 추가)
        case analysis      // 4단계: 문체 통계 · 일관성 점검 · 등장 현황
    }

    enum AnalysisTab {
        case style
        case check
        case appearance
    }

    /// 메모 앱으로 보낼 대상.
    enum NotesTarget {
        case currentChapter
        case selection
        case chapter(UUID)
        case volume(UUID)
        case character(UUID)
        case settingNote(UUID)
    }

    // MARK: - 내부 상태

    /// 지금 `text` 에 실제로 로드되어 있는 챕터. (다른 창이 "이 챕터는 사용 중"인지 확인할 때도 읽는다.)
    private(set) var loadedChapterID: UUID?

    /// 이 세션이 들어 있는 창. 다른 창에서 "앞으로 가져오기" 할 때 쓴다.
    private(set) weak var window: NSWindow?

    private var autosaveTask: Task<Void, Never>?
    private var documentObserver: AnyCancellable?
    private var notificationTokens: [NSObjectProtocol] = []
    private var closeObserver: NSObjectProtocol?

    private let autosaveDelay: UInt64 = 1_500_000_000      // 1.5초
    private let lastProjectKey = "inkwell.lastProjectPath"

    // MARK: - 초기화

    init() {
        // 앱이 종료되거나 다른 앱으로 전환될 때 저장 안 된 내용을 즉시 저장한다.
        let center = NotificationCenter.default
        for name in [NSApplication.willTerminateNotification,
                     NSApplication.didResignActiveNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // 알림은 메인 큐에서 오지만 컴파일러는 모르므로 "메인 액터에서 실행 중"임을 알려 준다.
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.saveNow()
                }
            }
            notificationTokens.append(token)
        }

        // 새 창 명령이 넘겨 준 프로젝트가 있으면 그걸, 없으면 마지막으로 열었던 프로젝트를 연다.
        if let pending = ProjectRegistry.shared.takePendingURL() {
            openProject(at: pending)
        } else if let path = UserDefaults.standard.string(forKey: lastProjectKey),
                  FileManager.default.fileExists(atPath: path) {
            openProject(at: URL(fileURLWithPath: path, isDirectory: true))
        }
    }

    // MARK: - 창 연결

    /// WindowAccessor 가 이 세션이 속한 NSWindow 를 알려 준다.
    func attachWindow(_ newWindow: NSWindow?) {
        guard newWindow !== window else { return }
        window = newWindow

        if let old = closeObserver {
            NotificationCenter.default.removeObserver(old)
            closeObserver = nil
        }
        guard let newWindow else { return }

        // 창이 닫히기 직전에 저장하고 챕터 사용권을 반납한다.
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: newWindow, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.windowWillClose()
            }
        }
    }

    func bringToFront() {
        window?.makeKeyAndOrderFront(nil)
    }

    private func windowWillClose() {
        closeRelationDetail()
        leaveCurrentChapter()
        document?.flushStats()
        document?.unregister(self)

        let center = NotificationCenter.default
        for token in notificationTokens { center.removeObserver(token) }
        notificationTokens.removeAll()
        if let observer = closeObserver { center.removeObserver(observer) }
        closeObserver = nil
    }

    // MARK: - 프로젝트 열기

    /// 폴더 선택창. 이미 Inkwell 프로젝트면 열고, 아니면 그 폴더를 새 프로젝트로 초기화한다.
    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = "프로젝트 폴더 선택"
        panel.message = "작품을 저장할 폴더를 고르세요. 새 폴더 만들기도 가능합니다."
        panel.prompt = "선택"

        if panel.runModal() == .OK, let url = panel.url {
            openProject(at: url)
        }
    }

    /// 이 창에서 프로젝트를 연다. (이미 다른 프로젝트가 열려 있었다면 먼저 정리한다.)
    func openProject(at url: URL) {
        leaveCurrentChapter()
        document?.flushStats()
        document?.unregister(self)
        documentObserver = nil

        do {
            let doc = try ProjectRegistry.shared.document(for: url)
            document = doc
            doc.register(self)

            // 문서(다른 창에서의 변경 포함)가 바뀌면 이 세션을 구독 중인 화면도 다시 그리게 한다.
            documentObserver = doc.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }

            selectedChapterID = nil
            text = ""
            currentStats = .empty
            saveState = .saved

            // 다른 창이 쓰고 있지 않은 첫 챕터를 선택한다.
            if let first = doc.meta.allChapters.first(where: { doc.owner(of: $0.id) == nil }) {
                selectChapter(first.id)
            }

            UserDefaults.standard.set(url.path, forKey: lastProjectKey)

        } catch {
            document = nil
            errorMessage = "프로젝트를 열 수 없습니다.\n\(error.localizedDescription)"
        }
    }

    var projectURL: URL? { document?.url }

    // MARK: - 챕터 선택 / 불러오기

    /// 사이드바에서 챕터를 고르면 호출된다.
    func selectChapter(_ id: UUID?) {
        // 선택 해제(nil)는 무시한다. 에디터에는 항상 챕터가 하나 열려 있어야 한다.
        guard let id else {
            objectWillChange.send()
            return
        }

        if id == loadedChapterID {
            selectedChapterID = id
            return
        }

        // 다른 창에서 열려 있는 챕터라면 그 창을 앞으로 가져오고 이 창의 선택은 그대로 둔다.
        if let doc = document, let owner = doc.owner(of: id), owner !== self {
            owner.bringToFront()
            objectWillChange.send()     // 사이드바 선택 표시가 원래대로 돌아가도록 강제 갱신
            return
        }

        selectedChapterID = id
        loadChapter(id)
    }

    /// 챕터 본문을 읽어 `text` 에 올린다. (이전 챕터는 먼저 저장하고 스냅샷)
    private func loadChapter(_ id: UUID) {
        leaveCurrentChapter()

        guard let doc = document, let chapter = doc.chapter(id) else {
            clearEditor()
            return
        }

        do {
            let content = try doc.readChapter(chapter)
            text = content
            loadedChapterID = id
            currentStats = TextStats(content)
            saveState = .saved
            resetCaretState()
        } catch {
            clearEditor()
            errorMessage = "챕터를 읽을 수 없습니다.\n\(error.localizedDescription)"
        }
    }

    /// 지금 열린 챕터를 "닫는다": 저장 → 스냅샷 → 사용권 반납.
    /// (이 시점의 `text` 는 아직 이전 챕터의 내용이어야 한다. 그래서 항상 새 챕터를 읽기 전에 호출한다.)
    private func leaveCurrentChapter() {
        saveNow()
        if let id = loadedChapterID, let doc = document {
            doc.takeSnapshot(chapterID: id, text: text, force: true)
        }
        autosaveTask?.cancel()
        loadedChapterID = nil
    }

    private func clearEditor() {
        loadedChapterID = nil
        selectedChapterID = nil
        text = ""
        currentStats = .empty
        saveState = .saved
        resetCaretState()
    }

    /// 챕터가 바뀔 때 이전 챕터의 커서/언급 횟수 정보를 비운다.
    private func resetCaretState() {
        currentSelection = NSRange(location: 0, length: 0)
        if caretCharacterID != nil { caretCharacterID = nil }
        if !mentionCounts.isEmpty { mentionCounts = [:] }
    }

    /// 디스크의 내용으로 현재 챕터를 다시 읽는다. (전체 바꾸기 직후 ProjectDocument 가 호출)
    func reloadCurrentChapterFromDisk() {
        guard let id = loadedChapterID,
              let doc = document,
              let chapter = doc.chapter(id),
              let content = try? doc.readChapter(chapter) else { return }

        text = content
        currentStats = TextStats(content)
        saveState = .saved
    }

    // MARK: - 편집 / 저장

    /// EditorView 가 "사용자가 글을 고쳤다"고 알려 줄 때 호출한다.
    func textEdited() {
        guard let id = loadedChapterID else { return }
        saveState = .unsaved
        currentStats = TextStats(text)
        document?.updateCount(chapterID: id, count: currentStats.charsWithSpaces)
        scheduleAutosave()
    }

    /// 입력이 1.5초 멈추면 저장하도록 예약한다. 새 입력이 오면 이전 예약을 취소(디바운스).
    private func scheduleAutosave() {
        autosaveTask?.cancel()
        let delay = autosaveDelay
        autosaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// 현재 챕터를 즉시 저장한다. (⌘S, 챕터 전환, 앱 전환, 종료 때도 사용)
    func saveNow() {
        autosaveTask?.cancel()

        guard saveState != .saved,
              let id = loadedChapterID,
              let doc = document,
              let chapter = doc.chapter(id) else { return }

        do {
            try doc.writeChapter(chapter, text: text)
            saveState = .saved
            // 자동 저장 때는 "마지막 스냅샷이 10분 넘게 지났을 때만" 만들어진다.
            doc.takeSnapshot(chapterID: id, text: text, force: false)
            doc.flushStats()
        } catch {
            saveState = .failed
            errorMessage = "저장에 실패했습니다.\n\(error.localizedDescription)"
        }
    }

    // MARK: - 챕터 / 권 관리 (실패하면 알림창으로 알린다)

    /// 하나라도 실패하면 오류 알림창을 띄우는 공통 도우미.
    private func run(_ body: () throws -> Void) {
        do { try body() }
        catch { errorMessage = error.localizedDescription }
    }

    /// 새 챕터를 만들고 바로 이동한다. 지금 보고 있는 챕터가 속한 권에 추가된다.
    func createChapterAndSelect() {
        guard let doc = document else { return }
        run {
            let volumeID = selectedChapterID.flatMap { doc.volume(containing: $0)?.id }
            let newID = try doc.addChapter(title: nil, toVolume: volumeID)
            selectChapter(newID)
        }
    }

    /// 특정 권에 새 챕터를 추가하고 이동한다. (권 머리글의 메뉴에서 사용)
    func createChapter(inVolume volumeID: UUID) {
        guard let doc = document else { return }
        run {
            let newID = try doc.addChapter(title: nil, toVolume: volumeID)
            selectChapter(newID)
        }
    }

    func renameChapter(_ id: UUID, to title: String) {
        guard let doc = document else { return }
        run { try doc.renameChapter(id, to: title) }
    }

    func moveChapters(inVolume volumeID: UUID, from source: IndexSet, to destination: Int) {
        guard let doc = document else { return }
        run { try doc.moveChapters(inVolume: volumeID, from: source, to: destination) }
    }

    func moveChapter(_ id: UUID, toVolume volumeID: UUID) {
        guard let doc = document else { return }
        run { try doc.moveChapter(id, toVolume: volumeID) }
    }

    /// 챕터 삭제(휴지통). 다른 창에서 열려 있는 챕터는 삭제할 수 없다.
    func deleteChapter(_ id: UUID) {
        guard let doc = document else { return }

        if let owner = doc.owner(of: id), owner !== self {
            errorMessage = "다른 창에서 열려 있는 챕터는 삭제할 수 없습니다."
            return
        }

        // 삭제 후 이웃 챕터를 고르기 위해 현재 순서를 기억해 둔다.
        let orderBefore = doc.meta.allChapters.map { $0.id }
        let index = orderBefore.firstIndex(of: id) ?? 0
        let wasOpenHere = (id == loadedChapterID)

        if wasOpenHere {
            leaveCurrentChapter()       // 저장 + 스냅샷 + 사용권 반납
            clearEditor()
        }

        run {
            try doc.deleteChapter(id)

            // 챕터가 하나도 안 남으면 빈 챕터를 만든다. (항상 쓸 곳이 있도록)
            if doc.meta.allChapters.isEmpty {
                let newID = try doc.addChapter(title: "1화", toVolume: nil)
                selectChapter(newID)
                return
            }

            // 열려 있던 챕터를 지웠다면 같은 위치(또는 마지막)의 이웃 챕터를 연다.
            if wasOpenHere {
                let remaining = doc.meta.allChapters
                let start = min(index, remaining.count - 1)
                // 이웃부터 시작해서, 다른 창이 쓰고 있지 않은 첫 챕터를 고른다.
                let candidates = Array(remaining[start...]) + Array(remaining[..<start].reversed())
                if let next = candidates.first(where: { doc.owner(of: $0.id) == nil }) {
                    selectChapter(next.id)
                }
            }
        }
    }

    // 권(부)

    func addVolume(title: String) {
        guard let doc = document else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        run {
            let name = trimmed.isEmpty ? "\(doc.meta.volumes.count + 1)권" : trimmed
            try doc.addVolume(title: name)
        }
    }

    func renameVolume(_ id: UUID, to title: String) {
        guard let doc = document else { return }
        run { try doc.renameVolume(id, to: title) }
    }

    func moveVolume(_ id: UUID, by delta: Int) {
        guard let doc = document else { return }
        run { try doc.moveVolume(id, by: delta) }
    }

    func deleteVolume(_ id: UUID) {
        guard let doc = document else { return }
        run { try doc.deleteVolume(id) }
    }

    func updateSettings(title: String, dailyGoal: Int, dayStartHour: Int) {
        guard let doc = document else { return }
        run { try doc.updateSettings(title: title, dailyGoal: dailyGoal, dayStartHour: dayStartHour) }
    }

    // MARK: - 패널 / 검색 / 이전 버전

    func toggleSidePanel(_ panel: SidePanel) {
        sidePanel = (sidePanel == panel) ? nil : panel
    }

    /// 오른쪽 패널 전체를 숨기거나, 숨기기 전에 보던 패널을 다시 보인다. (⌥⌘R)
    func toggleRightPanel() {
        sidePanel = (sidePanel == nil) ? lastSidePanel : nil
    }

    /// 검색 결과를 눌렀을 때: 해당 챕터로 이동해서 일치한 글자를 선택한다.
    func openHit(_ hit: SearchHit) {
        openRange(chapterID: hit.chapterID, range: NSRange(location: hit.location, length: hit.length))
    }

    /// 챕터의 특정 범위로 이동해 선택한다. (검색 결과, 이름 표기 후보, 표기 점검 결과가 함께 쓴다.)
    func openRange(chapterID: UUID, range: NSRange) {
        guard let doc = document else { return }

        // 다른 창에서 열려 있는 챕터라면 그 창에게 선택을 부탁하고 앞으로 가져온다.
        if let owner = doc.owner(of: chapterID), owner !== self {
            owner.pendingSelection = range
            owner.bringToFront()
            return
        }

        // 순서 주의: 선택 범위를 먼저 정해 두어야, 챕터 본문이 올라오는 같은 화면 갱신에서 함께 처리된다.
        pendingSelection = range
        selectChapter(chapterID)
    }

    /// 이전 버전으로 복원한다. 복원 직전의 현재 내용도 스냅샷으로 남긴다.
    func restoreSnapshot(_ info: SnapshotInfo) {
        guard let doc = document, let id = loadedChapterID else { return }
        run {
            let old = try doc.readSnapshot(info)
            doc.takeSnapshot(chapterID: id, text: text, force: true)   // 되돌리기용으로 현재 상태 보존
            text = old
            textEdited()          // 통계 갱신 + 자동 저장 예약
        }
    }

    // MARK: - 프로젝트 검색 / 바꾸기 (정규식 지원)

    /// 현재 입력값으로 검색기를 만든다. (패널이 문법 오류를 실시간으로 보여 줄 때도 쓴다.)
    func currentMatcher() -> TextMatcher {
        TextMatcher(pattern: searchQuery, ignoreCase: searchIgnoreCase, useRegex: searchUseRegex)
    }

    func runSearch() {
        guard let doc = document else { return }
        let matcher = currentMatcher()
        searchInfo = nil
        guard matcher.isReady else {
            searchResult = .empty
            searchHasSearched = false
            return
        }
        searchResult = doc.search(matcher: matcher, replacement: searchReplacement)
        searchHasSearched = true
    }

    func runReplaceAll() {
        guard let doc = document else { return }
        let matcher = currentMatcher()
        guard matcher.isReady else { return }
        do {
            let outcome = try doc.replaceAll(matcher: matcher, replacement: searchReplacement)
            searchResult = .empty
            searchHasSearched = false
            searchInfo = "\(outcome.replacements.formatted())곳을 바꿨습니다. (\(outcome.chapters)개 챕터)"
        } catch {
            errorMessage = "바꾸기 중 오류가 발생했습니다.\n\(error.localizedDescription)"
        }
    }

    /// 인물의 이름·별칭을 한꺼번에 찾는 정규식(`이름1|별칭1|...`)을 만들어 검색 패널에서 바로 검색한다.
    func findInProject(characterID: UUID) {
        guard let doc = document,
              let character = doc.characters.first(where: { $0.id == characterID }) else { return }

        // 정규식 특수문자가 이름에 들어 있어도 안전하도록 각 검색어를 이스케이프한다.
        searchQuery = character.allTerms
            .map { NSRegularExpression.escapedPattern(for: $0) }
            .joined(separator: "|")
        searchReplacement = ""
        searchUseRegex = true
        searchIgnoreCase = true
        sidePanel = .search
        runSearch()
    }

    // MARK: - 인물 / 설정 노트

    /// 인물·설정 패널을 열고(이미 열려 있으면 그대로 두고) 특정 인물을 고른다.
    func openStory(characterID: UUID?) {
        sidePanel = .characters
        if let characterID { selectedCharacterID = characterID }
    }

    /// EditorView 가 "커서가 인물 이름 위로 옮겨졌다/벗어났다"고 알려 줄 때 호출한다.
    func caretMoved(onto characterID: UUID?) {
        if caretCharacterID != characterID { caretCharacterID = characterID }

        // 인물 패널이 열려 있으면 그 인물의 메모를 바로 보여 준다. (이름을 눌러 보면 설정이 뜨는 기능)
        if let characterID, sidePanel == .characters,
           selectedCharacterID != characterID {
            selectedCharacterID = characterID
        }
    }

    func updateMentionCounts(_ counts: [UUID: Int]) {
        if mentionCounts != counts { mentionCounts = counts }
    }

    /// 에디터에서 선택한 글을 새 인물로 등록한다. 이미 같은 이름/별칭의 인물이 있으면 그 인물을 고른다.
    func addCharacterFromSelection() {
        guard let doc = document else { return }

        let ns = text as NSString
        let range = NSIntersectionRange(currentSelection, NSRange(location: 0, length: ns.length))
        let picked = ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)

        guard !picked.isEmpty, !picked.contains("\n"), picked.count <= 20 else {
            errorMessage = "인물로 추가할 이름을 본문에서 먼저 선택하세요. (한 줄, 20자 이내)"
            return
        }

        if let existing = doc.character(matchingTerm: picked) {
            openStory(characterID: existing.id)
            return
        }

        run {
            let id = try doc.addCharacter(name: picked)
            openStory(characterID: id)
        }
    }

    func addCharacter() {
        guard let doc = document else { return }
        run {
            let id = try doc.addCharacter(name: "새 인물")
            selectedCharacterID = id
        }
    }

    func updateCharacter(_ character: StoryCharacter) {
        guard let doc = document else { return }
        run { try doc.updateCharacter(character) }
    }

    func deleteCharacter(_ id: UUID) {
        guard let doc = document else { return }
        run {
            try doc.deleteCharacter(id)
            if selectedCharacterID == id { selectedCharacterID = nil }
            if caretCharacterID == id { caretCharacterID = nil }
        }
    }

    /// 새 노트를 만든다. 종류에 맞는 양식이 본문에 미리 채워진다.
    func addNote(kind: NoteKind = .general) {
        guard let doc = document else { return }
        run {
            let title = kind == .general ? "새 노트" : "새 \(kind.label)"
            let id = try doc.addNote(title: title, kind: kind)
            selectedNoteID = id
        }
    }

    func saveNote(_ id: UUID, title: String, body: String, kind: NoteKind, tags: [String],
                  aliases: [String], folder: String) {
        guard let doc = document else { return }
        run { try doc.updateNote(id, title: title, body: body, kind: kind, tags: tags,
                                 aliases: aliases, folder: folder) }
    }

    func setNotePinned(_ id: UUID, pinned: Bool) {
        guard let doc = document else { return }
        run { try doc.setNotePinned(id, pinned: pinned) }
    }

    /// 노트 제목을 바꾼 뒤 호출한다. 다른 노트·인물 메모의 [[옛 제목]] 을 새 제목으로 고치고, 고친 곳이 있으면 안내한다.
    func renameNoteLinks(noteID: UUID, from oldTitle: String, to newTitle: String) {
        guard let doc = document else { return }
        run {
            let n = try doc.renameLinks(from: oldTitle, to: newTitle, excluding: noteID)
            if n > 0 { infoMessage = "'\(oldTitle)' 을(를) 가리키던 [[링크]] \(n)곳을 '\(newTitle)' 으로 고쳤습니다." }
        }
    }

    /// 노트 제목·별칭이 본문에서 언급된 곳을 검색 패널로 찾는다.
    func findInProject(noteID: UUID) {
        guard let doc = document, let pattern = doc.mentionPattern(forNote: noteID) else { return }
        searchQuery = pattern
        searchReplacement = ""
        searchUseRegex = true
        searchIgnoreCase = true
        sidePanel = .search
        runSearch()
    }

    /// 노트 본문의 [[링크]] 를 ⌘+클릭(또는 미리보기에서 클릭)했을 때.
    /// 노트면 그 노트로, 인물이면 인물 탭으로 이동하고, 아직 없는 이름이면 그 이름으로 새 노트를 만든다.
    func openWikiLink(_ target: String) {
        guard let doc = document else { return }
        run {
            switch doc.resolveLink(target) {
            case .note(let id):
                openNote(id)
            case .character(let id):
                sidePanel = .characters; selectedCharacterID = id
            case .missing(let name):
                let id = try doc.addNote(title: name, kind: .general)
                openNote(id)
            }
        }
    }

    /// 백링크 목록의 항목을 눌렀을 때.
    func openBacklink(_ backlink: Backlink) {
        switch backlink.source {
        case .note(let id):      openNote(id)
        case .character(let id): sidePanel = .characters; selectedCharacterID = id
        }
    }

    // MARK: - 노트 이동 기록 · 최근 노트 (5단계 1.5차)

    /// selectedNoteID 가 바뀔 때마다 불린다. (didSet)
    private func noteSelectionChanged(from old: UUID?) {
        guard old != selectedNoteID else { return }

        // 최근 노트: 이미 있으면 빼고 맨 앞에 넣는다.
        if let id = selectedNoteID {
            recentNoteIDs.removeAll { $0 == id }
            recentNoteIDs.insert(id, at: 0)
            if recentNoteIDs.count > recentNoteLimit {
                recentNoteIDs.removeLast(recentNoteIDs.count - recentNoteLimit)
            }
        }

        // 뒤로/앞으로 이동 중이 아니면: 떠나온 노트를 뒤로 스택에 쌓고, 앞으로 스택은 비운다.
        guard !isNavigatingNotes else { return }
        if let old, noteBackStack.last != old { noteBackStack.append(old) }
        if !noteForwardStack.isEmpty { noteForwardStack.removeAll() }
    }

    /// 지워진 노트 id 는 건너뛰기 위한 확인.
    private func noteExists(_ id: UUID) -> Bool {
        document?.settingNotes.contains(where: { $0.id == id }) ?? false
    }

    var canGoBackNote: Bool { noteBackStack.contains(where: noteExists) }
    var canGoForwardNote: Bool { noteForwardStack.contains(where: noteExists) }

    func goBackNote() {
        while let id = noteBackStack.popLast() {
            guard noteExists(id) else { continue }
            if let current = selectedNoteID { noteForwardStack.append(current) }
            isNavigatingNotes = true
            selectedNoteID = id
            isNavigatingNotes = false
            return
        }
    }

    func goForwardNote() {
        while let id = noteForwardStack.popLast() {
            guard noteExists(id) else { continue }
            if let current = selectedNoteID { noteBackStack.append(current) }
            isNavigatingNotes = true
            selectedNoteID = id
            isNavigatingNotes = false
            return
        }
    }

    /// "최근 노트" 메뉴에서 고르거나 빠른 열기에서 노트를 고를 때.
    ///
    /// 가운데가 "본문"이면 본문과 노트를 나란히(분할) 보여 준다. 글을 쓰다가 설정을 찾아보는 흐름이 자연스럽도록.
    /// 이미 노트/분할이면 그대로 두고 노트만 바꾼다. 오른쪽 패널은 건드리지 않는다.
    func openNote(_ id: UUID) {
        if centerMode == .chapter { centerMode = .split }
        selectedNoteID = id
    }

    /// 빠른 열기에서 인물을 고를 때.
    func openCharacter(_ id: UUID) {
        sidePanel = .characters
        selectedCharacterID = id
    }

    // MARK: - 관계도 패널 / 세부 설정 창 (5단계 1.5차)

    /// 관계도 패널을 열고 특정 인물을 선택한다. (인물 편집기의 "관계도" 버튼)
    func openRelations(focusing characterID: UUID? = nil) {
        sidePanel = .relations
        if let characterID {
            relationView.selectedNode = characterID
            relationView.selectedRelation = nil
        }
    }

    /// "세부 설정" 별도 창을 연다. (이미 열려 있으면 앞으로 가져온다.)
    func openRelationDetail() {
        guard document != nil else { return }
        if let window = relationDetailWindow {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let root = RelationDetailView().environmentObject(self)
        let controller = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: controller)
        window.title = "관계 세부 설정"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 480, height: 680))
        window.minSize = NSSize(width: 400, height: 420)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("InkwellRelationDetail")
        window.center()
        window.makeKeyAndOrderFront(nil)
        relationDetailWindow = window
    }

    /// 창을 닫을 때 정리. (windowWillClose 에서 호출)
    private func closeRelationDetail() {
        relationDetailWindow?.close()
        relationDetailWindow = nil
    }

    // MARK: - 인물 관계 (5단계)

    /// 관계를 추가하고 새 관계의 id 를 돌려준다. (실패하면 nil — 오류 알림은 이미 띄웠다.)
    @discardableResult
    func addRelation(from a: UUID, to b: UUID) -> UUID? {
        guard let doc = document else { return nil }
        var created: UUID?
        run { created = try doc.addRelation(from: a, to: b) }
        return created
    }

    func updateRelation(_ relation: CharacterRelation) {
        guard let doc = document else { return }
        run { try doc.updateRelation(relation) }
    }

    func deleteRelation(_ id: UUID) {
        guard let doc = document else { return }
        run { try doc.deleteRelation(id) }
    }

    // --- 관계 종류 (1.5차) ---

    func addRelationKind() {
        guard let doc = document else { return }
        // 새 종류 색은 기본 팔레트를 돌려 가며 고른다.
        let palette = ["#2E9C9C", "#B5651D", "#6B8E23", "#C71585", "#4682B4", "#708090"]
        let color = palette[doc.relationKinds.count % palette.count]
        run { _ = try doc.addRelationKind(label: "새 종류", colorHex: color, isDashed: false) }
    }

    func updateRelationKind(_ kind: RelationKind) {
        guard let doc = document else { return }
        run { try doc.updateRelationKind(kind) }
    }

    func deleteRelationKind(_ id: String) {
        guard let doc = document else { return }
        run {
            try doc.deleteRelationKind(id)
            relationView.hiddenKinds.remove(id)
        }
    }

    func resetRelationKinds() {
        guard let doc = document else { return }
        run { try doc.resetRelationKinds() }
    }

    func saveGraphPositions(_ positions: [UUID: GraphPoint]) {
        guard let doc = document else { return }
        run { try doc.setGraphPositions(positions) }
    }

    func deleteNote(_ id: UUID) {
        guard let doc = document else { return }
        run {
            try doc.deleteNote(id)
            if selectedNoteID == id { selectedNoteID = nil }
        }
    }

    // MARK: - 메모 앱으로 보내기

    /// 대상을 "메모 한 장 이상"으로 만들어 메모 앱에 보낸다. 끝나면 알림창으로 결과를 알린다.
    func sendToNotes(_ target: NotesTarget) {
        guard let doc = document else { return }

        // 디스크의 최신 내용을 읽기 전에 열려 있는 창들의 미저장 내용을 저장해 둔다.
        doc.flushAllSessions()

        var payloads: [NotePayload] = []
        let project = doc.meta.title

        func chapterPayload(_ chapter: ChapterMeta, volumeTitle: String) -> NotePayload {
            let body = (try? doc.readChapter(chapter)) ?? ""
            let prefix = volumeTitle.isEmpty ? project : "\(project) \(volumeTitle)"
            return NotePayload(title: "\(prefix) — \(chapter.title)", body: body)
        }

        switch target {
        case .currentChapter:
            guard let id = selectedChapterID, let chapter = doc.chapter(id) else {
                errorMessage = "보낼 챕터가 없습니다."
                return
            }
            payloads = [chapterPayload(chapter, volumeTitle: doc.volume(containing: id)?.title ?? "")]

        case .selection:
            let ns = text as NSString
            let range = NSIntersectionRange(currentSelection, NSRange(location: 0, length: ns.length))
            guard range.length > 0 else {
                errorMessage = "메모로 보낼 글을 본문에서 먼저 선택하세요."
                return
            }
            let chapterTitle = selectedChapterID.flatMap { doc.chapter($0)?.title } ?? ""
            payloads = [NotePayload(title: "\(project) — \(chapterTitle) 발췌",
                                    body: ns.substring(with: range))]

        case .chapter(let id):
            guard let chapter = doc.chapter(id) else { return }
            payloads = [chapterPayload(chapter, volumeTitle: doc.volume(containing: id)?.title ?? "")]

        case .volume(let id):
            guard let volume = doc.meta.volumes.first(where: { $0.id == id }) else { return }
            payloads = volume.chapters.map { chapterPayload($0, volumeTitle: volume.title) }

        case .character(let id):
            guard let c = doc.characters.first(where: { $0.id == id }) else { return }
            var lines = ["이름: \(c.name)"]
            if !c.aliases.isEmpty { lines.append("별칭: \(c.aliases.joined(separator: ", "))") }
            if !c.pseudonyms.isEmpty { lines.append("가명·다른 이름: \(c.pseudonyms.joined(separator: ", "))") }
            lines.append("")
            lines.append(c.note)
            payloads = [NotePayload(title: "인물: \(c.name)", body: lines.joined(separator: "\n"))]

        case .settingNote(let id):
            guard let note = doc.settingNotes.first(where: { $0.id == id }) else { return }
            payloads = [NotePayload(title: "설정: \(note.title)", body: doc.readNote(note))]
        }

        // osascript 실행은 오래 걸릴 수 있으므로 비동기로 기다린다. (그동안 화면은 멈추지 않는다.)
        Task { @MainActor [weak self] in
            do {
                let count = try await NotesExporter.send(payloads)
                self?.infoMessage = "메모 앱의 '\(NotesExporter.folderName)' 폴더에 메모 \(count)개를 만들었습니다."
            } catch {
                self?.errorMessage = error.localizedDescription
            }
        }
    }

    /// 메모 앱 자동 연동이 안 될 때의 대안: macOS 공유 시트를 띄워 "메모"를 직접 고른다.
    /// 선택한 글이 있으면 그 글을, 없으면 현재 챕터 전체를 공유한다.
    func shareViaPicker() {
        guard let contentView = window?.contentView else { return }

        let ns = text as NSString
        let range = NSIntersectionRange(currentSelection, NSRange(location: 0, length: ns.length))
        let content = range.length > 0 ? ns.substring(with: range) : text
        guard !content.isEmpty else {
            errorMessage = "공유할 내용이 없습니다."
            return
        }

        let picker = NSSharingServicePicker(items: [content])
        // 창 왼쪽 위 근처에 말풍선처럼 띄운다.
        let anchor = NSRect(x: contentView.bounds.midX, y: contentView.bounds.maxY - 1, width: 1, height: 1)
        picker.show(relativeTo: anchor, of: contentView, preferredEdge: .minY)
    }

    // MARK: - 분석 / 점검 (4단계)

    /// 전체 원고를 읽어 문체 통계와 일관성 점검을 한꺼번에 계산한다.
    /// 파일 읽기는 여기(메인)에서 하고, 오래 걸리는 계산은 백그라운드에서 한다. 그동안 화면은 멈추지 않는다.
    func runAnalysis() {
        guard let doc = document, !isAnalyzing else { return }

        let chapters = doc.chapterTexts()
        let characters = doc.characters
        let ignored = doc.ignoredVariants
        isAnalyzing = true

        Task { [weak self] in
            let results = await Task.detached(priority: .userInitiated) { () -> (StyleReport, ConsistencyReport) in
                (StyleAnalyzer.analyzeProject(chapters),
                 ConsistencyChecker.run(chapters: chapters, characters: characters, ignored: ignored))
            }.value

            guard let self else { return }
            self.styleReport = results.0
            self.consistencyReport = results.1
            self.analysisStamp = Date()
            self.isAnalyzing = false
        }
    }

    /// "이 후보는 오타가 아님": 기억시키고 현재 결과에서도 바로 지운다.
    func ignoreVariant(_ variant: NameVariant) {
        guard let doc = document else { return }
        run {
            try doc.ignoreVariant(variant.id)
            consistencyReport?.variants.removeAll { $0.id == variant.id }
        }
    }

    func clearIgnoredVariants() {
        guard let doc = document else { return }
        run {
            try doc.clearIgnoredVariants()
            infoMessage = "무시 목록을 비웠습니다. [다시 분석]을 누르면 후보가 다시 나타납니다."
        }
    }

    /// 이름 표기 후보를 고치기 위해, 검색 패널에 "변형 → 정식 표기" 를 채워 검색해 보여 준다.
    /// 바로 바꾸지 않는 이유: 변형이 다른 단어의 일부일 수도 있어서, 결과를 눈으로 확인한 뒤 바꾸게 하려는 것.
    func searchToFix(variant: String, term: String) {
        searchQuery = variant
        searchReplacement = term
        searchUseRegex = false
        searchIgnoreCase = false
        sidePanel = .search
        runSearch()
    }

    // MARK: - 내보내기 (4단계)

    /// 저장 위치를 묻고, 선택한 형식으로 원고를 내보낸다.
    func runExport(format: ExportFormat, scope: ExportScope, options: ExportOptions) {
        guard let doc = document else { return }

        let book: ExportBook
        do {
            book = try doc.exportBook(scope: scope, currentChapterID: selectedChapterID)
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        // 기본 파일 이름: 작품 제목 (+ 권/챕터 이름)
        var baseName = ExportBuilder.sanitizedFileName(book.title)
        switch scope {
        case .project: break
        case .currentChapter:
            if let title = book.chapters.first?.title { baseName += " - " + ExportBuilder.sanitizedFileName(title) }
        case .volume:
            if let title = book.chapters.first?.volumeTitle, !title.isEmpty {
                baseName += " - " + ExportBuilder.sanitizedFileName(title)
            }
        }

        // 1) 저장 위치 고르기
        let destination: URL
        if format == .chapterFiles {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            panel.title = "내보낼 폴더 선택"
            panel.message = "고른 폴더 안에 '\(baseName)_챕터별' 폴더를 만들고 챕터 파일을 넣습니다."
            panel.prompt = "여기에 내보내기"
            guard panel.runModal() == .OK, let base = panel.url else { return }
            destination = base.appendingPathComponent("\(baseName)_챕터별", isDirectory: true)
        } else {
            let panel = NSSavePanel()
            panel.title = "내보내기"
            panel.nameFieldStringValue = "\(baseName).\(format.fileExtension)"
            if let type = UTType(filenameExtension: format.fileExtension) {
                panel.allowedContentTypes = [type]
            }
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = url
        }

        // 2) 만들어서 쓰기 (EPUB 은 외부 프로그램을 기다려야 하므로 비동기)
        let chapterCount = book.chapters.count
        Task { @MainActor [weak self] in
            do {
                let message: String

                switch format {
                case .markdown:
                    try ExportBuilder.markdown(book, options).write(to: destination, atomically: true, encoding: .utf8)
                    message = "Markdown 파일을 만들었습니다. (\(chapterCount)개 챕터)"

                case .text:
                    try ExportBuilder.plainText(book, options).write(to: destination, atomically: true, encoding: .utf8)
                    message = "텍스트 파일을 만들었습니다. (\(chapterCount)개 챕터)"

                case .chapterFiles:
                    let count = try ExportBuilder.writeChapterFiles(book, options, to: destination)
                    message = "챕터 파일 \(count)개를 만들었습니다."

                case .docx:
                    try ExportBuilder.docxData(book, options).write(to: destination, options: .atomic)
                    message = "Word 문서를 만들었습니다. (\(chapterCount)개 챕터)"

                case .epub:
                    try await ExportBuilder.writeEPUB(book, options, to: destination)
                    message = "EPUB 을 만들었습니다. (\(chapterCount)개 챕터)"

                case .manuscriptPDF:
                    let result = try ManuscriptPaper.pdfData(book, options)
                    try result.data.write(to: destination, options: .atomic)
                    message = "원고지 PDF 를 만들었습니다. (\(result.pages)쪽 · 200자 원고지 기준)"
                }

                self?.infoMessage = message
                NSWorkspace.shared.activateFileViewerSelecting([destination])   // Finder 에서 보여 주기
            } catch {
                self?.errorMessage = "내보내기에 실패했습니다.\n\(error.localizedDescription)"
            }
        }
    }
}
