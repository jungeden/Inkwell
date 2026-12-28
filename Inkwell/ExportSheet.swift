//
//  ExportSheet.swift
//  Inkwell
//
//  "내보내기" 설정창 (⇧⌘E). 형식·범위·옵션을 고르고 [내보내기…] 를 누르면
//  저장 위치를 묻는 창이 뜬 뒤 파일이 만들어진다. (실제 작업은 EditorSession.runExport)
//

import SwiftUI

struct ExportSheet: View {

    @EnvironmentObject var session: EditorSession
    @Environment(\.dismiss) private var dismiss

    @State private var format: ExportFormat = .docx

    /// 범위 선택값: "project" / "current" / 권 UUID 문자열. (Picker 태그를 한 가지 타입으로 맞추려고 문자열을 쓴다.)
    @State private var scopeChoice = "project"

    @State private var includeVolumeTitles = true
    @State private var includeChapterTitles = true

    /// 지은이는 프로젝트마다 바뀌지 않으므로 앱 전체에서 기억한다.
    @AppStorage("inkwell.exportAuthor") private var author = ""

    var body: some View {
        let volumes = session.document?.meta.volumes ?? []
        let showVolumeScopes = volumes.count > 1

        VStack(alignment: .leading, spacing: 14) {
            Text("내보내기").font(.title2.bold())

            // 형식
            Picker("형식", selection: $format) {
                ForEach(ExportFormat.allCases) { f in
                    Text(f.title).tag(f)
                }
            }
            Text(format.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            // 범위
            Picker("범위", selection: $scopeChoice) {
                Text("프로젝트 전체").tag("project")
                Text("지금 보는 챕터").tag("current")
                if showVolumeScopes {
                    Divider()
                    ForEach(volumes) { volume in
                        Text("\(volume.displayTitle) 전체").tag(volume.id.uuidString)
                    }
                }
            }

            // 옵션
            Toggle("권(부) 제목 넣기", isOn: $includeVolumeTitles)
            Toggle("챕터 제목 넣기", isOn: $includeChapterTitles)

            if format == .docx || format == .epub || format == .markdown || format == .text {
                TextField("지은이 (선택)", text: $author)
                    .textFieldStyle(.roundedBorder)
            }

            if format == .epub {
                Text("EPUB 은 맥에 기본 설치된 zip 프로그램으로 묶습니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("취소", role: .cancel) { dismiss() }
                Button("내보내기…") {
                    let options = ExportOptions(includeVolumeTitles: includeVolumeTitles,
                                                includeChapterTitles: includeChapterTitles,
                                                author: author.trimmingCharacters(in: .whitespaces))
                    dismiss()
                    session.runExport(format: format, scope: scope, options: options)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private var scope: ExportScope {
        switch scopeChoice {
        case "project": return .project
        case "current": return .currentChapter
        default:
            if let id = UUID(uuidString: scopeChoice) { return .volume(id) }
            return .project
        }
    }
}
