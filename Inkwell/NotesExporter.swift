//
//  NotesExporter.swift
//  Inkwell
//
//  원고·인물·설정 노트를 macOS "메모" 앱으로 보낸다.
//
//  동작 방식
//   1) 보낼 내용을 "메모 한 장"(NotePayload: 제목 + HTML 본문)으로 만든다.
//   2) 메모 앱은 본문을 HTML 로 받으므로, 순수 텍스트를 문단(<div>) 단위 HTML 로 바꿔 임시 파일에 쓴다.
//   3) /usr/bin/osascript 로 AppleScript 를 실행한다. 스크립트는 임시 파일의 HTML 을 읽어
//      메모 앱의 "Inkwell" 폴더(기본 계정)에 새 메모를 만든다. 폴더가 없으면 만든다.
//   4) osascript 는 별도 프로세스로 돌리고 await 로 기다린다 → 메모가 많아도 앱 화면이 멈추지 않는다.
//
//  왜 HTML 파일 + 스크립트 인자 방식인가
//   원고를 AppleScript 소스에 문자열로 직접 끼워 넣으면 따옴표·역슬래시·줄바꿈 이스케이프가 까다롭고
//   긴 글에서 쉽게 깨진다. 파일 경로만 인자로 넘기면 원고 내용이 스크립트 문법과 완전히 분리된다.
//
//  필요한 설정 (README 의 "메모 앱으로 보내기 설정" 참고)
//   - Info.plist: NSAppleEventsUsageDescription  (권한 요청 창에 보일 설명)
//   - Hardened Runtime 을 켠 경우 "Apple Events" 권한(entitlement)
//   - App Sandbox 는 꺼 둔다.
//   - 처음 보낼 때 "Inkwell 이(가) Notes 를 제어하려고 합니다" 창이 뜨면 허용.
//     거절했다면 시스템 설정 ▸ 개인정보 보호 및 보안 ▸ 자동화 에서 다시 켠다.
//
//  AppleScript 는 직접 실행해 본 환경이 없어 코드 검토로만 작성했다. 안 되면 오류 알림에 osascript 의 메시지가 그대로 나온다.
//

import Foundation

/// 메모 앱에 만들어질 메모 한 장.
struct NotePayload {
    let title: String
    let body: String        // 순수 텍스트 (HTML 변환은 보낼 때)
}

enum NotesExporterError: LocalizedError {
    case nothingToSend
    case permissionDenied
    case scriptFailed(String)

    var errorDescription: String? {
        switch self {
        case .nothingToSend:
            return "보낼 내용이 없습니다."
        case .permissionDenied:
            return "메모 앱을 제어할 권한이 없습니다.\n시스템 설정 ▸ 개인정보 보호 및 보안 ▸ 자동화 에서 Inkwell 아래의 '메모(Notes)' 를 켠 뒤 다시 시도하세요."
        case .scriptFailed(let message):
            return "메모 앱으로 보내지 못했습니다.\n\(message)"
        }
    }
}

enum NotesExporter {

    /// 메모 앱에 만들 폴더 이름.
    static let folderName = "Inkwell"

    // MARK: 보내기

    /// 여러 장의 메모를 메모 앱 "Inkwell" 폴더에 만든다.
    /// - Returns: 실제로 만들어진 메모 수.
    static func send(_ payloads: [NotePayload]) async throws -> Int {
        let usable = payloads.filter { !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.title.isEmpty }
        guard !usable.isEmpty else { throw NotesExporterError.nothingToSend }

        // 임시 작업 폴더: 끝나면 통째로 지운다.
        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkwell-notes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workDir) }

        // 1) 메모마다 HTML 파일 하나.
        var htmlPaths: [String] = []
        for (index, payload) in usable.enumerated() {
            let file = workDir.appendingPathComponent("note-\(index).html")
            try html(for: payload).write(to: file, atomically: true, encoding: .utf8)
            htmlPaths.append(file.path)
        }

        // 2) 스크립트 파일.
        let scriptFile = workDir.appendingPathComponent("send.applescript")
        try script.write(to: scriptFile, atomically: true, encoding: .utf8)

        // 3) 실행. 인자: 폴더 이름, HTML 경로들...
        let output = try await runOsascript(scriptFile: scriptFile, arguments: [folderName] + htmlPaths)
        return Int(output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? usable.count
    }

    // MARK: HTML 만들기

    /// 순수 텍스트 → 메모 앱용 HTML.
    /// 메모 앱은 본문 첫 줄을 제목으로 쓰므로 맨 앞에 <h1> 제목을 둔다.
    static func html(for payload: NotePayload) -> String {
        var lines: [String] = []
        lines.append("<div><h1>\(escape(payload.title))</h1></div>")

        // \r\n 과 \r 도 줄바꿈으로 통일한 뒤 한 줄(문단)마다 <div> 하나. 빈 줄은 <br> 로 간격을 보존.
        let normalized = payload.body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        for line in normalized.components(separatedBy: "\n") {
            if line.isEmpty {
                lines.append("<div><br></div>")
            } else {
                lines.append("<div>\(escape(line))</div>")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// HTML 특수문자 이스케이프. (& 를 가장 먼저 바꿔야 이미 바뀐 &lt; 의 & 가 또 바뀌지 않는다.)
    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: AppleScript

    /// argv: 1번째 = 폴더 이름, 2번째부터 = HTML 파일 경로.
    private static let script = """
    on run argv
        set folderName to item 1 of argv

        tell application "Notes"
            set targetAccount to default account
            if not (exists folder folderName of targetAccount) then
                make new folder at targetAccount with properties {name:folderName}
            end if
            set targetFolder to folder folderName of targetAccount
        end tell

        set createdCount to 0
        repeat with i from 2 to (count of argv)
            set htmlText to read (POSIX file (item i of argv)) as «class utf8»
            tell application "Notes"
                make new note at targetFolder with properties {body:htmlText}
            end tell
            set createdCount to createdCount + 1
        end repeat

        return createdCount as text
    end run
    """

    // MARK: osascript 실행

    /// osascript 를 별도 프로세스로 실행하고 끝날 때까지 기다린다. (기다리는 동안 메인 스레드는 자유롭다.)
    private static func runOsascript(scriptFile: URL, arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [scriptFile.path] + arguments

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            process.terminationHandler = { finished in
                let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""

                if finished.terminationStatus == 0 {
                    continuation.resume(returning: out)
                } else if err.contains("-1743") || err.contains("Not authorized") {
                    // -1743: 자동화(Apple Events) 권한이 거절됨
                    continuation.resume(throwing: NotesExporterError.permissionDenied)
                } else {
                    let message = err.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: NotesExporterError.scriptFailed(message.isEmpty ? "알 수 없는 오류" : message))
                }
            }

            do {
                try process.run()
            } catch {
                // 실행 자체가 실패하면 terminationHandler 가 호출되지 않으므로 여기서 직접 끝낸다.
                continuation.resume(throwing: NotesExporterError.scriptFailed(error.localizedDescription))
            }
        }
    }
}
