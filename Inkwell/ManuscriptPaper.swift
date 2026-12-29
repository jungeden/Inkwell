//
//  ManuscriptPaper.swift
//  Inkwell
//
//  원고지(200자) 형식 PDF 만들기. 한 쪽 = 20칸 × 10줄.
//
//  두 단계로 나뉜다.
//   1) ManuscriptLayout : 글자를 칸에 배치한다. (화면과 무관한 계산 — "몇 쪽이 되는가"도 여기서 나온다.)
//   2) ManuscriptPaper.pdfData : 배치 결과를 Core Graphics 로 PDF 에 그린다.
//
//  적용하는 원고지 규칙 (단순화한 버전)
//   - 문단의 첫 칸은 비운다(들여쓰기). 문단이 끝나면 다음 줄에서 새 문단을 시작한다.
//   - 띄어쓰기는 한 칸을 차지한다. 줄 맨 앞에 오는 띄어쓰기는 칸을 차지하지 않는다.
//   - 줄 맨 앞에 마침표·쉼표·물음표·느낌표·닫는 따옴표/괄호가 오게 되면, 앞 줄 마지막 칸 오른쪽 여백에 붙여 쓴다.
//   - 말줄임표 "…" 는 한 칸이다. "……" 는 두 칸이 된다.
//   - 챕터마다 새 쪽에서 시작하고, 둘째 줄에 제목을 가운데 정렬로 쓴다. (권 제목은 별도 쪽에 쓴다.)
//
//  적용하지 않는 규칙
//   - 숫자·알파벳을 한 칸에 두 글자씩 쓰는 규칙(여기서는 한 글자 = 한 칸)
//   - 마침표+따옴표를 한 칸에 함께 쓰는 규칙
//   → 그래서 실제 공모전의 "200자 원고지 매수"와 약간 다를 수 있다. 정확한 제출 분량은 요강의 계산 방식을 확인하자.
//

import AppKit

// MARK: - 한 쪽

nonisolated struct ManuscriptPage {
    static let columns = 20
    static let rows = 10

    /// cells[줄][칸]. nil 이면 빈 칸.
    var cells: [[Character?]] = Array(repeating: Array(repeating: nil, count: columns), count: rows)

    /// 줄 끝 오른쪽 여백에 붙여 쓰는 문장부호. (키: 줄 번호)
    var hangs: [Int: Character] = [:]
}

// MARK: - 글자 배치

nonisolated struct ManuscriptLayout {

    private(set) var pages: [ManuscriptPage] = []
    private var row = 0
    private var col = 0

    /// 줄 맨 앞에 오면 앞 줄 끝에 붙여 쓰는 문장부호.
    private static let hangable: Set<Character> = [".", ",", "!", "?", "”", "’", "」", "』", ")", "]", "。", "，"]

    // MARK: 쪽/줄 이동

    mutating func newPage() {
        pages.append(ManuscriptPage())
        row = 0
        col = 0
    }

    private mutating func nextLine() {
        col = 0
        row += 1
        if row >= ManuscriptPage.rows { newPage() }
    }

    // MARK: 글자 넣기

    private mutating func put(_ ch: Character) {
        if pages.isEmpty { newPage() }

        // 줄이 꽉 찼을 때 다음 글자가 무엇이냐에 따라 처리가 갈린다. (그래서 줄바꿈은 "다음 글자를 넣을 때" 한다.)
        if col >= ManuscriptPage.columns {
            if ch.isWhitespace { return }                           // 줄 끝의 띄어쓰기는 버린다.
            if Self.hangable.contains(ch), pages[pages.count - 1].hangs[row] == nil {
                pages[pages.count - 1].hangs[row] = ch              // 오른쪽 여백에 붙여 쓰기
                return
            }
            nextLine()
        }

        if ch.isWhitespace {
            if col == 0 { return }                                  // 줄 맨 앞 띄어쓰기는 칸을 차지하지 않는다.
            col += 1                                                // 빈 칸 하나
            return
        }

        pages[pages.count - 1].cells[row][col] = ch
        col += 1
    }

    /// 문단 하나를 쓴다. 새 줄에서 시작하고 첫 칸은 비운다.
    mutating func addParagraph(_ text: String) {
        if pages.isEmpty { newPage() }
        if col > 0 { nextLine() }
        col = 1
        for ch in text { put(ch) }
    }

    /// 현재 쪽의 `line` 번째 줄에 글자를 가운데 정렬로 쓴다. (제목용)
    private mutating func putCentered(_ text: String, line: Int) {
        let chars = Array(text.prefix(ManuscriptPage.columns))
        let start = max(0, (ManuscriptPage.columns - chars.count) / 2)
        for (i, ch) in chars.enumerated() where !ch.isWhitespace {
            pages[pages.count - 1].cells[line][start + i] = ch
        }
    }

    // MARK: 책 전체 배치

    static func layout(_ book: ExportBook, _ options: ExportOptions) -> ManuscriptLayout {
        var layout = ManuscriptLayout()
        let useVolumes = options.includeVolumeTitles && book.hasVolumes
        var lastVolume: String?

        for chapter in book.chapters {
            // 권이 바뀌면 권 제목만 쓴 쪽을 하나 넣는다. (다섯째 줄에 가운데 정렬)
            if useVolumes, !chapter.volumeTitle.isEmpty, chapter.volumeTitle != lastVolume {
                layout.newPage()
                layout.putCentered(chapter.volumeTitle, line: 4)
            }
            lastVolume = chapter.volumeTitle

            layout.newPage()
            if options.includeChapterTitles {
                layout.putCentered(chapter.title, line: 1)     // 둘째 줄에 제목
                layout.row = 3                                 // 한 줄 띄우고 본문 시작
            }

            for paragraph in ExportBuilder.paragraphs(of: chapter.text) {
                layout.addParagraph(paragraph)
            }
        }
        return layout
    }

    /// 배치된 글자 수(칸에 들어간 글자만)와 쪽 수. 상태 안내문에 쓴다.
    var pageCount: Int { pages.count }
}

// MARK: - PDF 그리기

nonisolated enum ManuscriptPaper {

    // A4 가로 (pt). 20칸 × 10줄 격자를 가운데에 둔다.
    private static let pageWidth: CGFloat = 842
    private static let pageHeight: CGFloat = 595
    private static let cell: CGFloat = 34
    private static var gridWidth: CGFloat { cell * CGFloat(ManuscriptPage.columns) }
    private static var gridHeight: CGFloat { cell * CGFloat(ManuscriptPage.rows) }

    /// - Returns: PDF 데이터와 쪽 수
    static func pdfData(_ book: ExportBook, _ options: ExportOptions) throws -> (data: Data, pages: Int) {
        let layout = ManuscriptLayout.layout(book, options)
        guard layout.pageCount > 0 else { throw ExportError.failed("원고지에 쓸 내용이 없습니다.") }

        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else {
            throw ExportError.failed("PDF 출력을 준비하지 못했습니다.")
        }
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw ExportError.failed("PDF 문서를 만들지 못했습니다.")
        }

        let font = NSFont(name: "AppleMyungjo", size: 21) ?? NSFont.systemFont(ofSize: 21)
        let smallFont = NSFont(name: "AppleMyungjo", size: 10) ?? NSFont.systemFont(ofSize: 10)
        let charAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let noteAttributes: [NSAttributedString.Key: Any] = [.font: smallFont, .foregroundColor: NSColor.darkGray]

        // 격자의 왼쪽 위 모서리 (PDF 좌표는 왼쪽 아래가 원점)
        let originX = (pageWidth - gridWidth) / 2
        let gridTop = pageHeight - 70

        for (pageIndex, page) in layout.pages.enumerated() {
            context.beginPDFPage(nil)

            // NSString.draw 를 쓰려면 AppKit 그리기 문맥이 필요하다.
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)

            // 1) 격자
            context.setStrokeColor(NSColor(calibratedRed: 0.72, green: 0.42, blue: 0.36, alpha: 1).cgColor)
            context.setLineWidth(0.6)
            for r in 0..<ManuscriptPage.rows {
                for c in 0..<ManuscriptPage.columns {
                    let rect = CGRect(x: originX + CGFloat(c) * cell,
                                      y: gridTop - CGFloat(r + 1) * cell,
                                      width: cell, height: cell)
                    context.stroke(rect)
                }
            }

            // 2) 글자 (칸 가운데 정렬)
            for r in 0..<ManuscriptPage.rows {
                for c in 0..<ManuscriptPage.columns {
                    guard let ch = page.cells[r][c] else { continue }
                    let text = String(ch) as NSString
                    let size = text.size(withAttributes: charAttributes)
                    let x = originX + CGFloat(c) * cell + (cell - size.width) / 2
                    let y = gridTop - CGFloat(r + 1) * cell + (cell - size.height) / 2
                    text.draw(at: NSPoint(x: x, y: y), withAttributes: charAttributes)
                }
            }

            // 3) 줄 끝 여백에 붙여 쓴 문장부호
            for (r, ch) in page.hangs {
                let text = String(ch) as NSString
                let x = originX + gridWidth + 2
                let y = gridTop - CGFloat(r + 1) * cell + 4
                text.draw(at: NSPoint(x: x, y: y), withAttributes: charAttributes)
            }

            // 4) 쪽 번호와 작품 제목
            let footer = "\(book.title)  ·  \(pageIndex + 1) / \(layout.pageCount)" as NSString
            let footerSize = footer.size(withAttributes: noteAttributes)
            footer.draw(at: NSPoint(x: (pageWidth - footerSize.width) / 2, y: 30), withAttributes: noteAttributes)

            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }

        context.closePDF()
        return (data as Data, layout.pageCount)
    }
}
