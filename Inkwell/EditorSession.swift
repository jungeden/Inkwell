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

    /// 오른쪽에 열린 패널 (검색 / 이전 버전).
    @Published var sidePanel: SidePanel?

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

    /// 검색 결과를 눌렀을 때: 해당 챕터로 이동해서 일치한 글자를 선택한다.
    func openHit(_ hit: SearchHit) {
        guard let doc = document else { return }
        let range = NSRange(location: hit.location, length: hit.length)

        // 다른 창에서 열려 있는 챕터라면 그 창에게 선택을 부탁하고 앞으로 가져온다.
        if let owner = doc.owner(of: hit.chapterID), owner !== self {
            owner.pendingSelection = range
            owner.bringToFront()
            return
        }

        // 순서 주의: 선택 범위를 먼저 정해 두어야, 챕터 본문이 올라오는 같은 화면 갱신에서 함께 처리된다.
        pendingSelection = range
        selectChapter(hit.chapterID)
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
}
