//
//  ExportBuilder.swift
//  Inkwell
//
//  원고를 다른 형식으로 내보낸다.
//
//   형식              만드는 방법
//   ─────────────────────────────────────────────────────────────────────────
//   Markdown 한 파일  문자열 이어 붙이기
//   텍스트 한 파일    문자열 이어 붙이기
//   챕터별 .md        폴더에 001_제목.md ... 로 파일마다 쓰기
//   Word(.docx)       NSAttributedString → officeOpenXML 데이터 (AppKit 내장 기능, 외부 도구 불필요)
//   EPUB              XHTML/OPF 파일들을 임시 폴더에 만든 뒤 /usr/bin/zip 으로 묶기 (맥에 기본 설치됨)
//   원고지 PDF        ManuscriptPaper.swift (Core Graphics 로 직접 그림)
//
//  이 파일의 함수는 "내용 만들기"만 한다. 저장 위치 고르기·파일 쓰기는 EditorSession.runExport 가 맡는다.
//

import AppKit

// MARK: - 형식 / 범위 / 옵션

nonisolated enum ExportFormat: String, CaseIterable, Identifiable {
    case markdown
    case text
    case chapterFiles
    case docx
    case epub
    case manuscriptPDF

    var id: String { rawValue }

    var title: String {
        switch self {
        case .markdown:      return "Markdown 한 파일 (.md)"
        case .text:          return "텍스트 한 파일 (.txt)"
        case .chapterFiles:  return "챕터별 Markdown 파일 (폴더)"
        case .docx:          return "Word 문서 (.docx)"
        case .epub:          return "전자책 (.epub)"
        case .manuscriptPDF: return "원고지 PDF (200자)"
        }
    }

    var detail: String {
        switch self {
        case .markdown:      return "권·챕터 제목이 제목(#) 줄이 되고, 문단 사이에 빈 줄이 들어갑니다."
        case .text:          return "서식 없는 순수 텍스트. 문단 구분은 원고와 같은 줄바꿈입니다."
        case .chapterFiles:  return "001_챕터이름.md 처럼 번호가 붙은 파일로 나눕니다. (UUID 파일명이 아닌 읽기 쉬운 이름)"
        case .docx:          return "투고·공유용. 명조 본문, 줄 간격 160%, 챕터마다 새 쪽. 글꼴은 Word 에서 바꿀 수 있습니다."
        case .epub:          return "전자책 리더(Books 등)에서 열립니다. 챕터 목록이 목차가 됩니다."
        case .manuscriptPDF: return "한 쪽 200자(20칸 × 10줄) 원고지. 공모전 분량 확인용으로 쓸 수 있습니다."
        }
    }

    /// 파일 확장자. 폴더로 내보내는 형식은 빈 문자열.
    var fileExtension: String {
        switch self {
        case .markdown:      return "md"
        case .text:          return "txt"
        case .chapterFiles:  return ""
        case .docx:          return "docx"
        case .epub:          return "epub"
        case .manuscriptPDF: return "pdf"
        }
    }
}

nonisolated enum ExportScope: Equatable {
    case project
    case volume(UUID)
    case currentChapter
}

nonisolated struct ExportOptions {
    var includeVolumeTitles = true
    var includeChapterTitles = true
    var author = ""
}

nonisolated struct ExportChapter {
    let title: String
    let volumeTitle: String
    let text: String
}

/// 내보낼 책 한 권 분량.
nonisolated struct ExportBook {
    let title: String
    let chapters: [ExportChapter]

    /// 권 제목이 하나라도 있는가. (없으면 권 머리글을 만들 필요가 없다.)
    var hasVolumes: Bool { chapters.contains { !$0.volumeTitle.isEmpty } }
}

nonisolated enum ExportError: LocalizedError {
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}

// MARK: - 만들기

nonisolated enum ExportBuilder {

    // MARK: 공통 도우미

    /// 본문을 문단 목록으로. 앞뒤 공백(전각 공백 들여쓰기 포함)을 떼고 빈 줄은 버린다.
    static func paragraphs(of text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// 파일 이름으로 쓸 수 없는 글자를 바꾼다.
    static func sanitizedFileName(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = name.unicodeScalars
            .map { forbidden.contains($0) ? "_" : String($0) }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = String(cleaned.prefix(60))
        return limited.isEmpty ? "챕터" : limited
    }

    // MARK: Markdown

    /// Markdown 에서 의미를 갖는 글자를 막는다. (본문의 *, _, ` 가 서식으로 바뀌거나 줄머리 #, > 가 제목·인용이 되는 것을 방지)
    static func escapeMarkdown(_ line: String) -> String {
        var s = line
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "*", with: "\\*")
            .replacingOccurrences(of: "_", with: "\\_")
            .replacingOccurrences(of: "`", with: "\\`")
        if let first = s.first, "#>-+".contains(first) { s = "\\" + s }
        return s
    }

    static func markdown(_ book: ExportBook, _ options: ExportOptions) -> String {
        let useVolumes = options.includeVolumeTitles && book.hasVolumes
        let chapterMarks = useVolumes ? "###" : "##"

        var out = "# \(book.title)\n\n"
        if !options.author.isEmpty { out += "\(options.author)\n\n" }

        var lastVolume: String?
        for chapter in book.chapters {
            if useVolumes, !chapter.volumeTitle.isEmpty, chapter.volumeTitle != lastVolume {
                out += "## \(chapter.volumeTitle)\n\n"
            }
            lastVolume = chapter.volumeTitle

            if options.includeChapterTitles { out += "\(chapterMarks) \(chapter.title)\n\n" }

            // Markdown 은 줄바꿈 한 번을 같은 문단으로 보므로, 문단 사이에 빈 줄을 넣는다.
            out += paragraphs(of: chapter.text).map(escapeMarkdown).joined(separator: "\n\n")
            out += "\n\n"
        }
        return out
    }

    // MARK: 텍스트

    static func plainText(_ book: ExportBook, _ options: ExportOptions) -> String {
        let useVolumes = options.includeVolumeTitles && book.hasVolumes

        var out = "\(book.title)\n"
        if !options.author.isEmpty { out += "\(options.author)\n" }
        out += "\n"

        var lastVolume: String?
        for chapter in book.chapters {
            if useVolumes, !chapter.volumeTitle.isEmpty, chapter.volumeTitle != lastVolume {
                out += "\n\n【 \(chapter.volumeTitle) 】\n\n"
            }
            lastVolume = chapter.volumeTitle

            if options.includeChapterTitles { out += "\n\(chapter.title)\n\n" }
            out += chapter.text.trimmingCharacters(in: .whitespacesAndNewlines)
            out += "\n\n"
        }
        return out
    }

    // MARK: 챕터별 파일

    /// 폴더 안에 챕터마다 파일 하나씩 쓴다. 이미 같은 이름의 파일이 있으면 덮어쓴다.
    /// - Returns: 만든 파일 수
    @discardableResult
    static func writeChapterFiles(_ book: ExportBook, _ options: ExportOptions, to folder: URL) throws -> Int {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        for (index, chapter) in book.chapters.enumerated() {
            let name = String(format: "%03d_%@.md", index + 1, sanitizedFileName(chapter.title))

            var body = ""
            if options.includeChapterTitles { body += "# \(chapter.title)\n\n" }
            body += paragraphs(of: chapter.text).map(escapeMarkdown).joined(separator: "\n\n")
            body += "\n"

            try body.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return book.chapters.count
    }

    // MARK: Word (.docx)

    /// NSAttributedString 을 Word(OOXML) 데이터로 바꾼다.
    /// 글꼴은 AppleMyungjo 로 지정되는데, 이 글꼴이 없는 컴퓨터(예: Windows)의 Word 는 대체 글꼴로 보여 준다.
    /// 공모전 양식이 "바탕 10pt, 줄 간격 160%" 같은 조건이면 Word 에서 전체 선택 후 글꼴만 바꾸면 된다.
    static func docxData(_ book: ExportBook, _ options: ExportOptions) throws -> Data {
        let bodyFont = NSFont(name: "AppleMyungjo", size: 11) ?? NSFont.systemFont(ofSize: 11)
        let titleFont = NSFont(name: "AppleMyungjo", size: 22) ?? NSFont.boldSystemFont(ofSize: 22)
        let volumeFont = NSFont(name: "AppleMyungjo", size: 17) ?? NSFont.boldSystemFont(ofSize: 17)
        let chapterFont = NSFont(name: "AppleMyungjo", size: 14) ?? NSFont.boldSystemFont(ofSize: 14)

        func style(alignment: NSTextAlignment = .natural,
                   firstLineIndent: CGFloat = 0,
                   lineHeight: CGFloat = 1.6,
                   spacingAfter: CGFloat = 0,
                   spacingBefore: CGFloat = 0) -> NSParagraphStyle {
            let p = NSMutableParagraphStyle()
            p.alignment = alignment
            p.firstLineHeadIndent = firstLineIndent
            p.lineHeightMultiple = lineHeight
            p.paragraphSpacing = spacingAfter
            p.paragraphSpacingBefore = spacingBefore
            return p
        }

        let result = NSMutableAttributedString()

        func append(_ text: String, font: NSFont, paragraph: NSParagraphStyle, bold: Bool = false) {
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph]
            if bold {
                attributes[.font] = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
            }
            result.append(NSAttributedString(string: text + "\n", attributes: attributes))
        }

        // 표지: 제목 + 지은이
        append(book.title, font: titleFont, paragraph: style(alignment: .center, spacingAfter: 12), bold: true)
        if !options.author.isEmpty {
            append(options.author, font: bodyFont, paragraph: style(alignment: .center, spacingAfter: 24))
        }

        let useVolumes = options.includeVolumeTitles && book.hasVolumes
        var lastVolume: String?

        for (index, chapter) in book.chapters.enumerated() {
            // 챕터마다 새 쪽 (폼 피드 문자 = 쪽 나누기). 맨 처음 챕터는 표지 바로 아래에서 시작해도 되도록 건너뛴다.
            if index > 0 {
                result.append(NSAttributedString(string: "\u{000C}"))
            }

            if useVolumes, !chapter.volumeTitle.isEmpty, chapter.volumeTitle != lastVolume {
                append(chapter.volumeTitle, font: volumeFont,
                       paragraph: style(alignment: .center, spacingAfter: 18, spacingBefore: 12), bold: true)
            }
            lastVolume = chapter.volumeTitle

            if options.includeChapterTitles {
                append(chapter.title, font: chapterFont,
                       paragraph: style(alignment: .center, spacingAfter: 14, spacingBefore: 8), bold: true)
            }

            // 본문: 문단마다 첫 줄 들여쓰기 1글자(약 11pt)
            for paragraph in paragraphs(of: chapter.text) {
                append(paragraph, font: bodyFont, paragraph: style(firstLineIndent: 11))
            }
        }

        let range = NSRange(location: 0, length: result.length)
        return try result.data(from: range,
                               documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
    }

    // MARK: EPUB

    /// EPUB 파일을 만든다. EPUB 은 "확장자만 .epub 인 zip" 인데, 규격상 첫 파일이 압축하지 않은 `mimetype` 이어야 한다.
    /// 그래서 zip 을 두 번 호출한다. (1: mimetype 만 무압축으로, 2: 나머지를 추가)
    static func writeEPUB(_ book: ExportBook, _ options: ExportOptions, to destination: URL) async throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("inkwell-epub-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let metaInf = work.appendingPathComponent("META-INF", isDirectory: true)
        let oebps = work.appendingPathComponent("OEBPS", isDirectory: true)
        try fm.createDirectory(at: metaInf, withIntermediateDirectories: true)
        try fm.createDirectory(at: oebps, withIntermediateDirectories: true)

        // 1) 고정 파일들
        try Data("application/epub+zip".utf8).write(to: work.appendingPathComponent("mimetype"))

        try """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """.write(to: metaInf.appendingPathComponent("container.xml"), atomically: true, encoding: .utf8)

        try """
        body { font-family: serif; line-height: 1.8; }
        h1, h2 { text-align: center; }
        h1 { margin-top: 3em; }
        p { margin: 0; text-indent: 1em; }
        """.write(to: oebps.appendingPathComponent("style.css"), atomically: true, encoding: .utf8)

        // 2) 챕터 XHTML
        let useVolumes = options.includeVolumeTitles && book.hasVolumes
        var lastVolume: String?
        var manifest = ""
        var spine = ""
        var tocItems = ""

        for (index, chapter) in book.chapters.enumerated() {
            let fileName = String(format: "chapter-%03d.xhtml", index + 1)
            let itemID = String(format: "ch%03d", index + 1)

            var body = ""
            if useVolumes, !chapter.volumeTitle.isEmpty, chapter.volumeTitle != lastVolume {
                body += "<h1>\(escapeXML(chapter.volumeTitle))</h1>\n"
            }
            lastVolume = chapter.volumeTitle

            if options.includeChapterTitles { body += "<h2>\(escapeXML(chapter.title))</h2>\n" }
            for paragraph in paragraphs(of: chapter.text) {
                body += "<p>\(escapeXML(paragraph))</p>\n"
            }

            try xhtml(title: chapter.title, body: body)
                .write(to: oebps.appendingPathComponent(fileName), atomically: true, encoding: .utf8)

            manifest += "    <item id=\"\(itemID)\" href=\"\(fileName)\" media-type=\"application/xhtml+xml\"/>\n"
            spine += "    <itemref idref=\"\(itemID)\"/>\n"
            tocItems += "      <li><a href=\"\(fileName)\">\(escapeXML(chapter.title))</a></li>\n"
        }

        // 3) 목차(nav)
        try """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="ko" lang="ko">
        <head><meta charset="utf-8"/><title>목차</title></head>
        <body>
          <nav epub:type="toc" id="toc">
            <h1>목차</h1>
            <ol>
        \(tocItems)
            </ol>
          </nav>
        </body>
        </html>
        """.write(to: oebps.appendingPathComponent("nav.xhtml"), atomically: true, encoding: .utf8)

        // 4) 패키지 문서(OPF): 메타데이터 + 파일 목록 + 읽는 순서
        let modified = ISO8601DateFormatter().string(from: Date())
        let creator = options.author.isEmpty ? "" : "    <dc:creator>\(escapeXML(options.author))</dc:creator>\n"

        try """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid" xml:lang="ko">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="bookid">urn:uuid:\(UUID().uuidString)</dc:identifier>
            <dc:title>\(escapeXML(book.title))</dc:title>
            <dc:language>ko</dc:language>
        \(creator)
            <meta property="dcterms:modified">\(modified)</meta>
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="css" href="style.css" media-type="text/css"/>
        \(manifest)
          </manifest>
          <spine>
        \(spine)
          </spine>
        </package>
        """.write(to: oebps.appendingPathComponent("content.opf"), atomically: true, encoding: .utf8)

        // 5) zip. 결과는 임시 폴더에 먼저 만들고 성공하면 목적지로 옮긴다. (실패해도 기존 파일이 깨지지 않게)
        let built = work.appendingPathComponent("book.epub")
        try await runProcess("/usr/bin/zip", ["-X", "-0", built.path, "mimetype"], in: work)
        try await runProcess("/usr/bin/zip", ["-X", "-r", "-9", built.path, "META-INF", "OEBPS"], in: work)

        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.moveItem(at: built, to: destination)
    }

    private static func xhtml(title: String, body: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="ko" lang="ko">
        <head>
          <meta charset="utf-8"/>
          <title>\(escapeXML(title))</title>
          <link rel="stylesheet" type="text/css" href="style.css"/>
        </head>
        <body>
        \(body)</body>
        </html>
        """
    }

    /// XML/XHTML 특수문자 이스케이프. (& 를 가장 먼저 바꿔야 한다.)
    static func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: 외부 프로그램 실행

    /// 외부 프로그램을 실행하고 끝날 때까지 기다린다. (기다리는 동안 메인 스레드는 막히지 않는다.)
    private static func runProcess(_ executable: String, _ arguments: [String], in directory: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.currentDirectoryURL = directory

            let errPipe = Pipe()
            process.standardError = errPipe
            process.standardOutput = Pipe()

            process.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    continuation.resume(throwing: ExportError.failed("\(executable) 실행에 실패했습니다.\n\(err)"))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: ExportError.failed("\(executable) 을(를) 실행할 수 없습니다.\n\(error.localizedDescription)"))
            }
        }
    }
}
