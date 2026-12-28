//
//  AnalysisPanel.swift
//  Inkwell
//
//  오른쪽에 열리는 "분석 · 점검" 패널. (⇧⌘A)
//
//   [문체] 탭 : 문장 길이·대사 비율·자주 쓰는 단어/끝 표현/시작 단어, 챕터별 표
//   [점검] 탭 : 이름 표기 후보(오타 의심), 말줄임표·따옴표 표기 점검
//   [등장] 탭 : 인물별 언급 수·등장 챕터·처음/마지막 등장
//
//  [분석 실행] 을 누르면 모든 챕터를 읽어 백그라운드에서 계산한다. (글이 길어도 화면이 멈추지 않는다.)
//  분석은 "그 시점의 원고"를 기준으로 하므로, 글을 고친 뒤에는 다시 실행해야 숫자가 바뀐다.
//

import SwiftUI

struct AnalysisPanel: View {

    @EnvironmentObject var session: EditorSession

    var body: some View {
        VStack(spacing: 10) {

            // --- 머리글 ---
            HStack {
                Text("분석 · 점검").font(.headline)
                Spacer()
                Button { session.sidePanel = nil } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .help("닫기")
            }

            HStack {
                Button {
                    session.runAnalysis()
                } label: {
                    Label(session.styleReport == nil ? "분석 실행" : "다시 분석", systemImage: "play.fill")
                }
                .disabled(session.isAnalyzing)

                if session.isAnalyzing { ProgressView().controlSize(.small) }

                Spacer()

                if let stamp = session.analysisStamp {
                    Text(stamp.formatted(date: .omitted, time: .shortened) + " 기준")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Picker("", selection: $session.analysisTab) {
                Text("문체").tag(EditorSession.AnalysisTab.style)
                Text("점검").tag(EditorSession.AnalysisTab.check)
                Text("등장").tag(EditorSession.AnalysisTab.appearance)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if session.styleReport == nil, !session.isAnalyzing {
                Text("[분석 실행]을 누르면 전체 원고를 읽어 문체 통계와 일관성 점검 결과를 보여 줍니다.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch session.analysisTab {
                        case .style:
                            if let report = session.styleReport { StyleSection(report: report) }
                        case .check:
                            if let report = session.consistencyReport { CheckSection(report: report) }
                        case .appearance:
                            if let report = session.consistencyReport { AppearanceSection(report: report) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(12)
    }
}

// MARK: - 문체 탭

private struct StyleSection: View {

    @EnvironmentObject var session: EditorSession
    let report: StyleReport

    var body: some View {
        let s = report.overall

        // 핵심 숫자
        VStack(alignment: .leading, spacing: 4) {
            row("글자 수(공백 제외)", s.characters.formatted() + "자")
            row("문단", s.paragraphs.formatted() + "개  ·  평균 \(Int(s.avgParagraphLength.rounded()))자")
            row("문장", s.sentences.formatted() + "개  ·  평균 \(String(format: "%.1f", s.avgSentenceLength))자")
            row("대사 비율", String(format: "%.1f%%", s.dialogueRatio * 100))
            if s.longestSentenceLength > 0 {
                row("가장 긴 문장", "\(s.longestSentenceLength)자")
                Text(s.longestSentence)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        // 문장 길이 분포
        VStack(alignment: .leading, spacing: 4) {
            Text("문장 길이 분포").font(.subheadline.bold())
            let maxCount = max(s.lengthBuckets.max() ?? 1, 1)
            ForEach(0..<4, id: \.self) { i in
                HStack(spacing: 8) {
                    Text(StyleAnalyzer.bucketLabels[i])
                        .font(.caption)
                        .frame(width: 64, alignment: .leading)
                    ProgressView(value: Double(s.lengthBuckets[i]), total: Double(maxCount))
                    Text(s.lengthBuckets[i].formatted())
                        .font(.caption)
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }
            Text("짧은 문장과 긴 문장이 적절히 섞여 있는지 볼 때 쓰세요.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }

        // 순위표
        rankings("자주 쓴 단어 (어절 단위)", s.topWords, suffix: "회")
        rankings("자주 쓴 문장 끝 표현", s.topEndings, suffix: "회")
        rankings("자주 쓴 문장 시작 단어", s.topStarts, suffix: "회")

        // 챕터별 표
        VStack(alignment: .leading, spacing: 4) {
            Text("챕터별").font(.subheadline.bold())
            ForEach(report.rows) { chapter in
                Button {
                    session.selectChapter(chapter.id)
                } label: {
                    HStack {
                        Text(chapter.title).lineLimit(1)
                        Spacer()
                        Text("\(chapter.characters.formatted())자 · 문장 평균 \(String(format: "%.0f", chapter.avgSentenceLength))자 · 대사 \(Int((chapter.dialogueRatio * 100).rounded()))%")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }

    @ViewBuilder
    private func rankings(_ title: String, _ items: [Tally], suffix: String) -> some View {
        if !items.isEmpty {
            DisclosureGroup(title) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(items) { item in
                        HStack {
                            Text(item.key)
                            Spacer()
                            Text("\(item.count.formatted())\(suffix)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .font(.callout)
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}

// MARK: - 점검 탭

private struct CheckSection: View {

    @EnvironmentObject var session: EditorSession
    let report: ConsistencyReport

    var body: some View {

        // --- 이름 표기 후보 ---
        VStack(alignment: .leading, spacing: 6) {
            Text("이름 표기 후보").font(.subheadline.bold())
            Text("등록된 이름·별칭·가명과 한 글자만 다른 단어입니다. 오타가 아닌 것은 [무시] 하면 다음부터 나오지 않습니다.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if report.variants.isEmpty {
                Text("의심되는 표기가 없습니다.").font(.callout)
            } else {
                ForEach(report.variants) { variant in
                    VariantRow(variant: variant)
                    Divider()
                }
            }
        }

        // --- 표기 점검 ---
        VStack(alignment: .leading, spacing: 6) {
            Text("표기 점검").font(.subheadline.bold())

            ForEach(report.notationSummary, id: \.self) { line in
                Text(line).font(.callout)
            }

            if report.notation.isEmpty {
                Text("문제로 보이는 곳이 없습니다.").font(.callout).foregroundStyle(.secondary)
            } else {
                // 목록이 길어도 화면이 느려지지 않도록 앞 100건만 그린다.
                ForEach(report.notation.prefix(100)) { issue in
                    Button {
                        session.openRange(chapterID: issue.chapterID,
                                          range: NSRange(location: issue.location, length: issue.length))
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(issue.kind) · \(issue.chapterTitle)").font(.caption.bold())
                            Text(issue.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if report.notation.count > 100 {
                    Text("그 밖에 \(report.notation.count - 100)건이 더 있습니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }

        // --- 무시 목록 되돌리기 ---
        if let doc = session.document, !doc.ignoredVariants.isEmpty {
            Button("무시한 후보 \(doc.ignoredVariants.count)개 다시 보기") {
                session.clearIgnoredVariants()
            }
            .buttonStyle(.link)
            .font(.caption)
        }
    }
}

private struct VariantRow: View {

    @EnvironmentObject var session: EditorSession
    let variant: NameVariant

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(variant.variant).bold().foregroundColor(.red)
                Text("→").foregroundStyle(.secondary)
                Text(variant.term).bold()
                Text("(\(variant.characterName))").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(variant.count)회 / 정식 \(variant.termCount)회")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            // 위치 (최대 5곳): 눌러서 이동
            FlowRow(spacing: 6) {
                ForEach(Array(variant.locations.enumerated()), id: \.offset) { _, location in
                    Button(location.chapterTitle) {
                        session.openRange(chapterID: location.chapterID,
                                          range: NSRange(location: location.location, length: location.length))
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            HStack {
                Button("바꾸기 검색") { session.searchToFix(variant: variant.variant, term: variant.term) }
                    .help("검색 패널에 '\(variant.variant)' → '\(variant.term)' 를 채우고 결과를 보여 줍니다. 눈으로 확인한 뒤 바꾸세요.")
                Button("무시") { session.ignoreVariant(variant) }
                    .help("오타가 아닙니다. 다음 점검부터 이 후보를 숨깁니다.")
            }
            .controlSize(.small)
        }
    }
}

/// 버튼 여러 개를 줄바꿈하며 나란히 놓는 간단한 레이아웃.
private struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, usedWidth: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - 등장 탭

private struct AppearanceSection: View {

    @EnvironmentObject var session: EditorSession
    let report: ConsistencyReport

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("인물 등장 현황").font(.subheadline.bold())
            Text("이름·별칭·가명을 모두 합쳐 센 값입니다. 챕터 이름을 누르면 그 챕터로 이동합니다.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if report.appearances.isEmpty {
                Text("등록된 인물이 없습니다. 인물 · 설정 패널(⇧⌘J)에서 추가하세요.").font(.callout)
            }

            ForEach(report.appearances) { row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(row.name).bold()
                        Spacer()
                        if row.total == 0 {
                            Text("본문에 한 번도 안 나옴").font(.caption).foregroundStyle(.orange)
                        } else {
                            Text("\(row.total.formatted())회 · \(row.chapterCount)개 챕터")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let first = row.firstChapter, let last = row.lastChapter {
                        Text("처음: \(first)  ·  마지막: \(last)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Divider()
            }
        }
    }
}
