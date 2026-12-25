//
//  SearchPanel.swift
//  Inkwell
//
//  오른쪽에 열리는 "프로젝트 전체 검색 / 바꾸기" 패널. (⇧⌘F)  3단계: 정규식 지원.
//
//  입력값(검색어, 바꿀 내용, 옵션)과 검색 결과는 이 뷰가 아니라 EditorSession 이 들고 있다.
//  → 패널을 닫았다 열어도 내용이 남고, 다른 기능(예: 인물 패널의 "프로젝트에서 찾기")이
//    검색어를 채워서 바로 검색시킬 수 있다.
//
//  사용 흐름
//   1) 찾을 내용 입력 → Return 또는 [검색]
//   2) 결과 목록에서 항목을 누르면 그 챕터로 이동해 해당 글자를 선택
//   3) [모두 바꾸기…] → 확인 → 바뀌는 챕터마다 바꾸기 전 스냅샷이 자동 생성됨
//      (바꾼 뒤에는 ⌘Z 로 되돌릴 수 없지만, "이전 버전" 패널에서 복원할 수 있다.)
//
//  정규식을 켜면
//   - 문법이 틀리면 입력창 아래에 빨간 설명이 뜨고 검색/바꾸기 버튼이 꺼진다.
//   - "자주 쓰는 예시" 에서 패턴을 눌러 입력창을 채울 수 있다.
//

import SwiftUI

struct SearchPanel: View {

    @EnvironmentObject var session: EditorSession

    @State private var showReplaceConfirm = false
    @State private var showExamples = false

    var body: some View {
        // 입력할 때마다 만들어 보며 문법 오류를 실시간으로 알려 준다. (패턴 컴파일은 매우 가볍다.)
        let matcher = session.currentMatcher()
        let result = session.searchResult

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
            TextField(session.searchUseRegex ? "찾을 정규식" : "찾을 내용", text: $session.searchQuery)
                .textFieldStyle(.roundedBorder)
                .font(session.searchUseRegex ? .system(.body, design: .monospaced) : .body)
                .onSubmit { session.runSearch() }

            TextField(session.searchUseRegex ? "바꿀 내용 ($1 $2 \\n \\t 사용 가능)" : "바꿀 내용",
                      text: $session.searchReplacement)
                .textFieldStyle(.roundedBorder)
                .font(session.searchUseRegex ? .system(.body, design: .monospaced) : .body)

            // 정규식 문법 오류 안내
            if let error = matcher.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 14) {
                Toggle("대소문자 구분 안 함", isOn: $session.searchIgnoreCase)
                Toggle("정규식", isOn: $session.searchUseRegex)
                    .help("ICU 정규식을 사용합니다. 예: 세진(이|은|는) → 하윤$1")
            }
            .font(.callout)

            if session.searchUseRegex {
                Button(showExamples ? "자주 쓰는 예시 접기" : "자주 쓰는 예시 보기") {
                    showExamples.toggle()
                }
                .buttonStyle(.link)
                .font(.caption)

                if showExamples { examplesList }
            }

            HStack {
                Button("검색") { session.runSearch() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!matcher.isReady)

                Button("모두 바꾸기…") { showReplaceConfirm = true }
                    .disabled(result.totalMatches == 0 || !matcher.isReady)
            }

            // --- 요약 ---
            if let info = session.searchInfo {
                Text(info)
                    .font(.callout)
                    .foregroundStyle(.green)
            } else if session.searchHasSearched {
                Text(summaryText(result))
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
                        // 길이 0 일치는 보여 줄 글자가 없으므로 "▏" 로 위치만 표시한다.
                        // (macOS 26 에서 Text + Text 가 deprecated 되어 문자열 보간으로 합친다.)
                        Text("\(Text(hit.before))\(Text(hit.isEmptyMatch ? "▏" : hit.match).bold().foregroundColor(.accentColor))\(Text(hit.after))")
                            .font(.callout)
                            .lineLimit(2)

                        // 바꿀 내용이 입력돼 있으면 "바뀐 모습"을 한 줄 미리 보여 준다.
                        if !session.searchReplacement.isEmpty {
                            Text("→ \(hit.replacementPreview)")
                                .font(.caption)
                                .foregroundStyle(.green)
                                .lineLimit(1)
                        }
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
        .confirmationDialog(confirmTitle(result), isPresented: $showReplaceConfirm, titleVisibility: .visible) {
            Button("모두 바꾸기", role: .destructive) { session.runReplaceAll() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("바뀌는 챕터는 미리 스냅샷으로 백업됩니다. 바꾼 뒤에는 ⌘Z 가 아니라 '이전 버전' 패널에서 복원하세요.")
        }
    }

    // MARK: - 정규식 예시

    /// 소설 원고를 다듬을 때 자주 쓰는 패턴. 누르면 찾기/바꾸기 입력창이 채워진다.
    private struct Example: Identifiable {
        let id = UUID()
        let title: String
        let pattern: String
        let replacement: String
    }

    private static let examples: [Example] = [
        Example(title: "문단 앞의 공백·탭 지우기",       pattern: "^[ \\t　]+",       replacement: ""),
        Example(title: "문단 끝의 공백·탭 지우기",       pattern: "[ \\t　]+$",       replacement: ""),
        Example(title: "마침표 3개 이상·… → ……",        pattern: "\\.{3,}|…+",       replacement: "……"),
        Example(title: "문단 맨 앞에 전각 공백 들여쓰기", pattern: "^(?=\\S)",         replacement: "　"),
        Example(title: "이름 바꾸되 조사는 유지",        pattern: "(세진)(이|은|는)", replacement: "하윤$2"),
        Example(title: "연속된 빈 줄 하나로",           pattern: "\\n{3,}",          replacement: "\\n\\n"),
    ]

    private var examplesList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Self.examples) { example in
                Button {
                    session.searchQuery = example.pattern
                    session.searchReplacement = example.replacement
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(example.title).font(.caption)
                        Text("\(example.pattern)  →  \(example.replacement.isEmpty ? "(삭제)" : example.replacement)")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }

    // MARK: - 표시용 문구

    private func summaryText(_ result: SearchResult) -> String {
        if result.totalMatches == 0 { return "검색 결과가 없습니다." }
        var text = "\(result.totalMatches.formatted())건 · \(result.chapterCount)개 챕터"
        if result.truncated {
            text += " (목록에는 앞의 \(result.hits.count)건만 표시)"
        }
        return text
    }

    private func confirmTitle(_ result: SearchResult) -> String {
        let replacement = session.searchReplacement.isEmpty ? "(삭제)" : session.searchReplacement
        return "'\(session.searchQuery)' → '\(replacement)'  \(result.totalMatches.formatted())건을 모두 바꿀까요?"
    }

    /// "1권 · 3화" 또는 (권이 없으면) "3화".
    private func location(of hit: SearchHit) -> String {
        hit.volumeTitle.isEmpty ? hit.chapterTitle : "\(hit.volumeTitle) · \(hit.chapterTitle)"
    }
}
