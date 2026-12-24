//
//  SearchPanel.swift
//  Inkwell
//
//  오른쪽에 열리는 "프로젝트 전체 검색 / 바꾸기" 패널. (⇧⌘F)
//
//  모달 시트가 아니라 옆 패널로 만든 이유: 결과를 눌러 이동하면서 에디터를 계속 볼 수 있어야 하기 때문.
//
//  사용 흐름
//   1) 찾을 내용 입력 → Return 또는 [검색]
//   2) 결과 목록에서 항목을 누르면 그 챕터로 이동해 해당 글자를 선택
//   3) [모두 바꾸기…] → 확인 → 바뀌는 챕터마다 바꾸기 전 스냅샷이 자동 생성됨
//      (바꾼 뒤에는 ⌘Z 로 되돌릴 수 없지만, "이전 버전" 패널에서 복원할 수 있다.)
//

import SwiftUI

struct SearchPanel: View {

    @EnvironmentObject var session: EditorSession

    @State private var query = ""
    @State private var replacement = ""
    @State private var ignoreCase = true
    @State private var result = SearchResult.empty
    @State private var hasSearched = false
    @State private var showReplaceConfirm = false
    @State private var infoMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {

            // --- 머리글 ---
            HStack {
                Text("프로젝트 전체 검색").font(.headline)
                Spacer()
                Button { session.sidePanel = nil } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .help("닫기")
            }

            // --- 입력 ---
            TextField("찾을 내용", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit { runSearch() }

            TextField("바꿀 내용", text: $replacement)
                .textFieldStyle(.roundedBorder)

            Toggle("대소문자 구분 안 함", isOn: $ignoreCase)

            HStack {
                Button("검색") { runSearch() }
                    .keyboardShortcut(.defaultAction)

                Button("모두 바꾸기…") { showReplaceConfirm = true }
                    .disabled(result.hits.isEmpty)
            }

            // --- 요약 ---
            if let infoMessage {
                Text(infoMessage)
                    .font(.callout)
                    .foregroundStyle(.green)
            } else if hasSearched {
                Text(summaryText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            // --- 결과 목록 ---
            List(result.hits) { hit in
                Button {
                    session.openHit(hit)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(location(of: hit))
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        // 앞 문맥 + (강조된 일치 부분) + 뒤 문맥
                        let matchText = Text(hit.match)
                            .bold()
                            .foregroundStyle(.tint) // 기존 .foregroundColor(.accentColor) 유지도 가능

                        Text("\(hit.before)\(matchText)\(hit.after)")
                            .font(.callout)
                            .lineLimit(2)
//
//                        (Text(hit.before)
//                         + Text(hit.match).bold().foregroundColor(.accentColor)
//                         + Text(hit.after))
//                            .font(.callout)
//                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
        .padding(12)
        // 확인창: 바꾸기는 되돌리기 어려우므로 한 번 더 묻는다.
        .confirmationDialog(confirmTitle, isPresented: $showReplaceConfirm, titleVisibility: .visible) {
            Button("모두 바꾸기", role: .destructive) { runReplace() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("바뀌는 챕터는 미리 스냅샷으로 백업됩니다. 바꾼 뒤에는 ⌘Z 가 아니라 '이전 버전' 패널에서 복원하세요.")
        }
    }

    // MARK: - 표시용 문구

    private var summaryText: String {
        if result.hits.isEmpty { return "검색 결과가 없습니다." }
        let count = result.truncated ? "\(result.hits.count)건 이상" : "\(result.hits.count)건"
        return "\(count) · \(result.chapterCount)개 챕터"
    }

    private var confirmTitle: String {
        let count = result.truncated ? "\(result.hits.count)건 이상" : "\(result.hits.count)건"
        return "'\(query)' → '\(replacement)'  \(count)을 모두 바꿀까요?"
    }

    /// "1권 · 3화" 또는 (권이 없으면) "3화".
    private func location(of hit: SearchHit) -> String {
        hit.volumeTitle.isEmpty ? hit.chapterTitle : "\(hit.volumeTitle) · \(hit.chapterTitle)"
    }

    // MARK: - 동작

    private func runSearch() {
        guard let doc = session.document else { return }
        infoMessage = nil
        result = doc.search(query: query, ignoreCase: ignoreCase)
        hasSearched = true
    }

    private func runReplace() {
        guard let doc = session.document else { return }
        do {
            let outcome = try doc.replaceAll(query: query, replacement: replacement, ignoreCase: ignoreCase)
            result = .empty
            hasSearched = false
            infoMessage = "\(outcome.replacements)곳을 바꿨습니다. (\(outcome.chapters)개 챕터)"
        } catch {
            session.errorMessage = "바꾸기 중 오류가 발생했습니다.\n\(error.localizedDescription)"
        }
    }
}
