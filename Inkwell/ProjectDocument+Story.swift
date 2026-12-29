//
//  ProjectDocument+Story.swift
//  Inkwell
//
//  등장인물(characters.json)과 설정 노트(notes.json + notes/<UUID>.md)의 저장·불러오기.
//
//  저장 위치 (프로젝트 폴더 안)
//   characters.json   인물 목록 전체 (작아서 매번 통째로 쓴다)
//   notes.json        설정 노트 목록(제목·파일명)
//   notes/<UUID>.md   설정 노트 본문 (일반 마크다운 파일 → 다른 앱으로도 열어 볼 수 있다)
//
//  프로퍼티(characters, settingNotes)는 ProjectDocument.swift 에 @Published 로 선언되어 있다.
//  (확장은 저장 프로퍼티를 가질 수 없고, @Published 는 클래스 본문에 있어야 하기 때문)
//

import Foundation

extension ProjectDocument {

    // MARK: 경로

    private var charactersURL: URL { url.appendingPathComponent("characters.json") }
    private var notesIndexURL: URL { url.appendingPathComponent("notes.json") }
    private var notesDirURL: URL { url.appendingPathComponent("notes", isDirectory: true) }

    func noteURL(_ note: SettingNote) -> URL {
        notesDirURL.appendingPathComponent(note.fileName)
    }

    // MARK: 불러오기 (프로젝트를 열 때 한 번)

    func loadStory() {
        if let file = loadJSON(CharactersFile.self, from: charactersURL) {
            characters = file.characters
        }
        if let file = loadJSON(NotesIndexFile.self, from: notesIndexURL) {
            settingNotes = file.notes
        }
        loadConsistency()      // 일관성 점검의 "무시한 후보" 목록 (ProjectDocument+Analysis.swift)
        loadRelations()        // 5단계: 인물 관계와 관계도 노드 위치 (ProjectDocument+Relations.swift)
    }

    /// JSON 파일을 읽는다. 파일이 없으면 nil.
    /// 파일은 있는데 읽을 수 없다면(깨짐) 이름을 바꿔 옆에 보관하고 nil 을 돌려준다.
    /// → 빈 목록으로 시작한 뒤 저장할 때 깨진 원본을 덮어써서 영영 잃는 일을 막는다.
    func loadJSON<T: Decodable>(_ type: T.Type, from file: URL) -> T? {
        guard fm.fileExists(atPath: file.path) else { return nil }
        do {
            let data = try Data(contentsOf: file)
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let base = file.deletingPathExtension().lastPathComponent
            let broken = file.deletingLastPathComponent().appendingPathComponent("\(base).broken-\(stamp).json")
            try? fm.moveItem(at: file, to: broken)
            return nil
        }
    }

    // MARK: 저장

    func writeJSON<T: Encodable>(_ value: T, to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(value).write(to: file, options: .atomic)
    }

    func saveCharacters() throws {
        try writeJSON(CharactersFile(schemaVersion: 1, characters: characters), to: charactersURL)
    }

    func saveNotesIndex() throws {
        try writeJSON(NotesIndexFile(schemaVersion: 1, notes: settingNotes), to: notesIndexURL)
    }

    // MARK: 인물

    /// 새 인물을 추가한다. 색은 아직 안 쓰인 색부터 차례로 준다.
    @discardableResult
    func addCharacter(name: String, aliases: [String] = []) throws -> UUID {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let used = Set(characters.map { $0.colorIndex })
        let color = (0..<CharacterPalette.count).first { !used.contains($0) }
            ?? (characters.count % CharacterPalette.count)

        let character = StoryCharacter(name: trimmed.isEmpty ? "새 인물" : trimmed,
                                       aliases: aliases,
                                       colorIndex: color)
        let old = characters
        characters.append(character)
        do { try saveCharacters() } catch { characters = old; throw error }
        return character.id
    }

    /// 인물 정보를 통째로 교체해 저장한다. (id 가 목록에 없으면 아무 일도 하지 않는다 — 방금 삭제된 경우 등)
    func updateCharacter(_ updated: StoryCharacter) throws {
        guard let index = characters.firstIndex(where: { $0.id == updated.id }),
              characters[index] != updated else { return }

        let old = characters
        characters[index] = updated
        do { try saveCharacters() } catch { characters = old; throw error }
    }

    func deleteCharacter(_ id: UUID) throws {
        let old = characters
        characters.removeAll { $0.id == id }
        do { try saveCharacters() } catch { characters = old; throw error }
        // 그 인물이 들어 있던 관계도 함께 정리한다. (실패해도 인물 삭제 자체는 유효하다.)
        try? removeRelations(ofCharacter: id)
    }

    /// 이름·별칭 중 `term` 과 같은 것을 가진 인물. (선택한 글을 인물로 추가할 때 중복 확인용)
    func character(matchingTerm term: String) -> StoryCharacter? {
        let key = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return characters.first { $0.allTerms.contains { $0.lowercased() == key } }
    }

    // MARK: 설정 노트

    @discardableResult
    func addNote(title: String, kind: NoteKind = .general) throws -> UUID {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = SettingNote(title: trimmed.isEmpty ? "새 노트" : trimmed, kind: kind)

        // 종류별 양식(템플릿)을 본문에 미리 채워 둔다. 일반 노트는 빈 본문.
        try fm.createDirectory(at: notesDirURL, withIntermediateDirectories: true)
        try kind.template.write(to: noteURL(note), atomically: true, encoding: .utf8)

        let old = settingNotes
        settingNotes.append(note)
        do { try saveNotesIndex() } catch { settingNotes = old; throw error }
        return note.id
    }

    /// 제목·종류·태그·본문을 함께 저장한다. (편집창이 디바운스로 호출)
    func updateNote(_ id: UUID, title: String, body: String, kind: NoteKind, tags: [String],
                    aliases: [String], folder: String) throws {
        guard let index = settingNotes.firstIndex(where: { $0.id == id }) else { return }
        var note = settingNotes[index]

        // 본문 파일
        try fm.createDirectory(at: notesDirURL, withIntermediateDirectories: true)
        try body.write(to: noteURL(note), atomically: true, encoding: .utf8)

        // 제목은 바뀌었을 때만 목록 파일을 다시 쓴다.
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTitle = trimmed.isEmpty ? "제목 없음" : trimmed
        let newFolder = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        if note.title != newTitle || note.kind != kind || note.tags != tags
            || note.aliases != aliases || note.folder != newFolder {
            note.title = newTitle
            note.kind = kind
            note.tags = tags
            note.aliases = aliases
            note.folder = newFolder
            let old = settingNotes
            settingNotes[index] = note
            do { try saveNotesIndex() } catch { settingNotes = old; throw error }
        }
    }

    /// 고정(즐겨찾기) 켜기/끄기.
    func setNotePinned(_ id: UUID, pinned: Bool) throws {
        guard let index = settingNotes.firstIndex(where: { $0.id == id }),
              settingNotes[index].pinned != pinned else { return }
        let old = settingNotes
        settingNotes[index].pinned = pinned
        do { try saveNotesIndex() } catch { settingNotes = old; throw error }
    }

    func readNote(_ note: SettingNote) -> String {
        (try? String(contentsOf: noteURL(note), encoding: .utf8)) ?? ""
    }

    /// 노트 삭제. 본문 파일은 영구 삭제하지 않고 휴지통으로 보낸다.
    func deleteNote(_ id: UUID) throws {
        guard let note = settingNotes.first(where: { $0.id == id }) else { return }
        let old = settingNotes
        settingNotes.removeAll { $0.id == id }
        do { try saveNotesIndex() } catch { settingNotes = old; throw error }
        try? fm.trashItem(at: noteURL(note), resultingItemURL: nil)
    }
}
