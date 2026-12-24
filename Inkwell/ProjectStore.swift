//
//  ProjectStore.swift
//  Inkwell
//
//  앱의 "두뇌". 화면(View)은 그리기만 하고, 모든 데이터 처리는 여기서 한다.
//   - 프로젝트 폴더 열기/초기화
//   - 챕터 추가·이름 변경·순서 변경·삭제(휴지통)
//   - 본문 불러오기/저장 (자동 저장 포함)
//   - 글자 수 통계 갱신
//
//  데이터 흐름 (한 줄 요약)
//   사용자가 타이핑 → EditorView.Coordinator.textDidChange → store.text 갱신
//   → store.textEdited() → 통계 갱신 + 1.5초 뒤 자동 저장 예약
//
//  @MainActor : 이 클래스의 모든 코드는 메인 스레드에서만 실행된다는 표시.
//               (UI 상태를 다루므로 스레드 문제를 원천 차단한다.)
//

import SwiftUI
import AppKit
import Combine

@MainActor
final class ProjectStore: ObservableObject {

    // MARK: - 화면이 구독하는 상태 (@Published 가 바뀌면 화면이 자동으로 다시 그려진다)

    /// 열려 있는 프로젝트 폴더. nil 이면 "프로젝트 없음" → 환영 화면을 보여 준다.
    @Published private(set) var projectURL: URL?

    /// project.json 의 내용(제목, 챕터 목록…).
    @Published private(set) var meta: ProjectMeta?

    /// 사이드바에서 선택된 챕터. (직접 바꾸지 말고 selectChapter(_:) 를 쓸 것)
    @Published private(set) var selectedChapterID: UUID?

    /// 에디터에 표시 중인 "현재 챕터"의 본문. EditorView 와 양방향 바인딩된다.
    @Published var text: String = ""

    /// 현재 챕터의 글자 수 통계 (상태바 표시용).
    @Published private(set) var currentStats = TextStats.empty

    /// 챕터별 글자 수(공백 포함). 사이드바 표시와 전체 합계 계산에 쓴다.
    @Published private(set) var chapterCharCounts: [UUID: Int] = [:]

    /// 저장 상태 표시용.
    @Published private(set) var saveState: SaveState = .saved

    /// nil 이 아니면 화면에 오류 알림창이 뜬다.
    @Published var errorMessage: String?

    enum SaveState {
        case saved      // 디스크와 동일
        case unsaved    // 편집 중 (아직 저장 전)
        case failed     // 저장 실패
    }

    // MARK: - 내부 상태

    /// 지금 `text` 에 실제로 로드되어 있는 챕터의 ID.
    /// selectedChapterID 와 따로 두는 이유: 챕터를 전환하는 순간
    /// "이전 챕터를 저장하고 → 새 챕터를 불러오는" 순서를 정확히 지키기 위해서다.
    private var loadedChapterID: UUID?

    /// 자동 저장 예약 작업(디바운스). 새 입력이 오면 취소하고 다시 예약한다.
    private var autosaveTask: Task<Void, Never>?

    private let fm = FileManager.default

    /// 마지막으로 연 프로젝트 경로를 기억하는 UserDefaults 키.
    private let lastProjectKey = "inkwell.lastProjectPath"

    /// 입력이 멈춘 뒤 자동 저장까지 기다리는 시간(나노초). 1.5초.
    private let autosaveDelay: UInt64 = 1_500_000_000

    // MARK: - 초기화

    init() {
        // 앱이 종료되거나 다른 앱으로 전환될 때, 저장 안 된 내용을 즉시 저장한다.
        let center = NotificationCenter.default
        for name in [NSApplication.willTerminateNotification,
                     NSApplication.didResignActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // 알림은 메인 큐에서 오지만 컴파일러는 모르므로 "메인 액터에서 실행 중"임을 알려 준다.
                MainActor.assumeIsolated { self?.saveNow() }
            }
        }

        // 지난번에 열었던 프로젝트가 있으면 자동으로 다시 연다.
        reopenLastProject()
    }

    // MARK: - 경로 도우미

    private var metaURL: URL? {
        projectURL?.appendingPathComponent("project.json")
    }

    private var chaptersDirURL: URL? {
        projectURL?.appendingPathComponent("chapters", isDirectory: true)
    }

    private func fileURL(for chapter: ChapterMeta) -> URL? {
        chaptersDirURL?.appendingPathComponent(chapter.fileName)
    }

    // MARK: - 프로젝트 열기

    /// 폴더 선택창을 띄운다.
    /// - 이미 Inkwell 프로젝트 폴더(project.json 이 있음)면 그대로 연다.
    /// - 처음 보는 폴더면 그 안에 새 프로젝트를 만든다. (새 폴더 만들기 버튼으로 새 폴더도 가능)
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

    /// 지난번 프로젝트를 다시 연다. (경로가 사라졌으면 조용히 무시)
    private func reopenLastProject() {
        guard let path = UserDefaults.standard.string(forKey: lastProjectKey),
              fm.fileExists(atPath: path) else { return }
        openProject(at: URL(fileURLWithPath: path, isDirectory: true))
    }

    /// 폴더를 프로젝트로 연다. project.json 이 없으면 새로 초기화한다.
    func openProject(at url: URL) {
        // 열려 있던 프로젝트의 미저장 내용을 먼저 저장.
        saveNow()
        autosaveTask?.cancel()

        do {
            // 1) project.json 읽기 (없으면 새 메타 생성)
            let metaFile = url.appendingPathComponent("project.json")
            let loaded: ProjectMeta
            if fm.fileExists(atPath: metaFile.path) {
                let data = try Data(contentsOf: metaFile)
                loaded = try JSONDecoder().decode(ProjectMeta.self, from: data)
            } else {
                loaded = ProjectMeta(title: url.lastPathComponent)
            }

            // 2) chapters 폴더 보장
            let chaptersDir = url.appendingPathComponent("chapters", isDirectory: true)
            try fm.createDirectory(at: chaptersDir, withIntermediateDirectories: true)

            // 3) 상태 교체
            projectURL = url
            meta = loaded
            loadedChapterID = nil
            selectedChapterID = nil
            text = ""
            currentStats = .empty
            saveState = .saved

            // 4) 챕터가 하나도 없으면 첫 챕터를 만든다. (project.json 도 이때 처음 저장된다)
            if loaded.chapters.isEmpty {
                _ = addChapter(title: "1화")
            } else {
                try saveMeta()   // 새 프로젝트가 아니어도 스키마 보정 결과를 반영해 둔다.
            }

            // 5) 모든 챕터의 글자 수 집계 후 첫 챕터 선택
            refreshAllChapterCounts()
            if let first = meta?.chapters.first {
                selectChapter(first.id)
            }

            UserDefaults.standard.set(url.path, forKey: lastProjectKey)

        } catch {
            errorMessage = "프로젝트를 열 수 없습니다.\n\(error.localizedDescription)"
        }
    }

    // MARK: - 챕터 선택 / 불러오기

    /// 사이드바에서 챕터를 고르면 호출된다.
    func selectChapter(_ id: UUID?) {
        selectedChapterID = id
        loadChapter(id)
    }

    /// 챕터 본문을 디스크에서 읽어 `text` 에 올린다. (이전 챕터는 먼저 저장)
    private func loadChapter(_ id: UUID?) {
        // 이미 로드된 챕터를 다시 고른 경우: 아무것도 하지 않는다. (커서 위치 보존)
        if id == loadedChapterID { return }

        // 1) 이전 챕터 저장. 이 시점의 `text` 는 아직 이전 챕터의 내용이다.
        saveNow()
        autosaveTask?.cancel()

        // 2) 새 챕터 불러오기
        guard let id,
              let chapter = meta?.chapters.first(where: { $0.id == id }),
              let url = fileURL(for: chapter) else {
            loadedChapterID = nil
            text = ""
            currentStats = .empty
            saveState = .saved
            return
        }

        do {
            // 파일이 아직 없으면(방금 만든 챕터 등) 빈 문자열로 시작.
            // (Swift 규칙: `try` 는 삼항 연산자 오른쪽이 아니라 식 맨 앞에 써야 한다.)
            let content = try fm.fileExists(atPath: url.path)
                ? String(contentsOf: url, encoding: .utf8)
                : ""
            text = content
            loadedChapterID = id
            currentStats = TextStats(content)
            chapterCharCounts[id] = currentStats.charsWithSpaces
            saveState = .saved
        } catch {
            loadedChapterID = nil
            text = ""
            errorMessage = "챕터를 읽을 수 없습니다.\n\(error.localizedDescription)"
        }
    }

    // MARK: - 편집 / 저장

    /// EditorView 가 "사용자가 글을 고쳤다"고 알려 줄 때 호출된다.
    func textEdited() {
        guard let id = loadedChapterID else { return }
        saveState = .unsaved
        currentStats = TextStats(text)
        chapterCharCounts[id] = currentStats.charsWithSpaces
        scheduleAutosave()
    }

    /// 입력이 1.5초 멈추면 저장하도록 예약한다. 새 입력이 오면 이전 예약을 취소(디바운스).
    private func scheduleAutosave() {
        autosaveTask?.cancel()
        let delay = autosaveDelay   // 클로저 안에서 self 의 프로퍼티를 직접 쓰지 않도록 지역 상수로 복사
        autosaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            // 잠자는 동안 취소되었다면(= 새 입력이 들어왔다면) 저장하지 않는다.
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// 현재 챕터를 즉시 저장한다. (⌘S, 챕터 전환, 앱 종료 때도 사용)
    func saveNow() {
        autosaveTask?.cancel()

        // 저장할 게 없으면 종료.
        guard saveState != .saved,
              let id = loadedChapterID,
              let chapter = meta?.chapters.first(where: { $0.id == id }),
              let url = fileURL(for: chapter) else { return }

        do {
            // atomically: 임시 파일에 먼저 쓰고 교체한다.
            // → 저장 도중 앱이 죽거나 전원이 나가도 원본이 반쯤 깨지는 일이 없다.
            try text.write(to: url, atomically: true, encoding: .utf8)
            saveState = .saved
        } catch {
            saveState = .failed
            errorMessage = "저장에 실패했습니다.\n\(error.localizedDescription)"
        }
    }

    // MARK: - 챕터 관리

    /// 새 챕터를 만들고, 만든 챕터의 ID 를 돌려준다. (실패하면 nil)
    @discardableResult
    func addChapter(title: String? = nil) -> UUID? {
        guard var current = meta, let dir = chaptersDirURL else { return nil }

        let defaultTitle = "\(current.chapters.count + 1)화"
        let chapter = ChapterMeta(title: title ?? defaultTitle)

        do {
            // 빈 파일을 먼저 만들어 둔다.
            let url = dir.appendingPathComponent(chapter.fileName)
            try "".write(to: url, atomically: true, encoding: .utf8)

            current.chapters.append(chapter)
            meta = current
            try saveMeta()

            chapterCharCounts[chapter.id] = 0
            return chapter.id
        } catch {
            errorMessage = "챕터를 만들 수 없습니다.\n\(error.localizedDescription)"
            return nil
        }
    }

    /// 새 챕터를 만들고 바로 그 챕터로 이동한다. (⌘N)
    func createChapterAndSelect() {
        if let id = addChapter() {
            selectChapter(id)
        }
    }

    /// 챕터 제목 변경. 파일 이름은 ID 기반이라 바뀌지 않는다.
    func renameChapter(_ id: UUID, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var current = meta,
              let index = current.chapters.firstIndex(where: { $0.id == id }) else { return }

        current.chapters[index].title = trimmed
        meta = current
        persistMetaOrReport()
    }

    /// 사이드바 드래그로 순서 변경.
    func moveChapters(from source: IndexSet, to destination: Int) {
        guard var current = meta else { return }
        current.chapters.move(fromOffsets: source, toOffset: destination)
        meta = current
        persistMetaOrReport()
    }

    /// 챕터 삭제. 파일은 영구 삭제하지 않고 "휴지통"으로 보낸다. (실수해도 복구 가능)
    func deleteChapter(_ id: UUID) {
        guard var current = meta,
              let index = current.chapters.firstIndex(where: { $0.id == id }) else { return }

        saveNow()
        let chapter = current.chapters[index]

        if let url = fileURL(for: chapter) {
            try? fm.trashItem(at: url, resultingItemURL: nil)
        }

        current.chapters.remove(at: index)
        meta = current
        chapterCharCounts[id] = nil
        persistMetaOrReport()

        // 지운 챕터가 지금 열려 있던 챕터라면 화면을 비운다.
        if loadedChapterID == id {
            loadedChapterID = nil
            selectedChapterID = nil
            text = ""
            currentStats = .empty
            saveState = .saved
        }

        // 챕터가 0개가 되면 빈 챕터를 하나 만들어 둔다. (에디터가 항상 쓸 곳이 있도록)
        if current.chapters.isEmpty {
            if let newID = addChapter(title: "1화") { selectChapter(newID) }
            return
        }

        // 열려 있던 챕터를 지웠다면, 같은 위치(또는 마지막)의 이웃 챕터를 선택한다.
        if selectedChapterID == nil {
            let neighbor = current.chapters[min(index, current.chapters.count - 1)]
            selectChapter(neighbor.id)
        }
    }

    // MARK: - 메타데이터 저장 / 통계 집계

    /// project.json 저장.
    private func saveMeta() throws {
        guard let meta, let url = metaURL else { return }
        let encoder = JSONEncoder()
        // 사람이 열어 봐도 읽기 쉽고, git diff 에서도 변경점이 잘 보이도록 정렬·들여쓰기.
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(meta)
        try data.write(to: url, options: .atomic)
    }

    /// saveMeta 를 호출하되, 실패하면 알림창으로 알린다.
    private func persistMetaOrReport() {
        do { try saveMeta() }
        catch { errorMessage = "프로젝트 정보를 저장할 수 없습니다.\n\(error.localizedDescription)" }
    }

    /// 모든 챕터 파일을 읽어 글자 수를 다시 센다. (프로젝트를 열 때 한 번만 실행)
    /// 챕터가 아주 많아지면 백그라운드 작업이나 캐시로 바꿔야 한다. (DESIGN.md 참고)
    private func refreshAllChapterCounts() {
        var counts: [UUID: Int] = [:]
        for chapter in meta?.chapters ?? [] {
            guard let url = fileURL(for: chapter),
                  let content = try? String(contentsOf: url, encoding: .utf8) else {
                counts[chapter.id] = 0
                continue
            }
            counts[chapter.id] = TextStats(content).charsWithSpaces
        }
        chapterCharCounts = counts
    }

    /// 전체 원고의 글자 수(공백 포함).
    var totalCharCount: Int {
        chapterCharCounts.values.reduce(0, +)
    }
}
