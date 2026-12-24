//
//  HistoryPanel.swift
//  Inkwell
//
//  오른쪽에 열리는 "이전 버전" 패널. (⇧⌘Y)
//  현재 열려 있는 챕터의 스냅샷 목록을 보여 주고, 미리 본 뒤 복원할 수 있다.
//
//  복원할 때는 "복원 직전의 현재 내용"도 스냅샷으로 남기므로, 잘못 복원해도 다시 되돌릴 수 있다.
//

import SwiftUI

struct HistoryPanel: View {

    @EnvironmentObject var session: EditorSession

    @State private var snapshots: [SnapshotInfo] = []
    @State private var selectedID: String?
    @State private var previewText = ""
    @State private var showRestoreConfirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {

            // --- 머리글 ---
            HStack {
                Text("이전 버전").font(.headline)
                Spacer()
                Button { reload() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain)
                    .help("목록 새로고침")
                Button { session.sidePanel = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .help("닫기")
            }

            Text("현재 챕터의 백업 목록입니다. 챕터를 떠날 때, 전체 바꾸기 전, 10분마다 자동으로 만들어집니다.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("지금 스냅샷 만들기") { takeSnapshotNow() }

            if snapshots.isEmpty {
                Text("저장된 이전 버전이 없습니다.")
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                Spacer()
            } else {
                // --- 목록 ---
                List(snapshots, selection: $selectedID) { snapshot in
                    HStack {
                        Text(snapshot.date.formatted(date: .abbreviated, time: .standard))
                        Spacer()
                        Text(sizeText(snapshot.size))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(snapshot.id)
                }
                .listStyle(.plain)
                .frame(minHeight: 120)

                // --- 미리보기 ---
                if selectedSnapshot != nil {
                    Text("미리보기")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ScrollView {
                        Text(previewText)
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(minHeight: 140, maxHeight: 260)
                    .padding(6)
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    Button("이 버전으로 복원…") { showRestoreConfirm = true }
                }
            }
        }
        .padding(12)
        .onAppear { reload() }
        // 다른 챕터로 이동하면 그 챕터의 스냅샷 목록으로 바꾼다.
        .onChange(of: session.selectedChapterID) { _, _ in reload() }
        .onChange(of: selectedID) { _, _ in loadPreview() }
        .confirmationDialog("이 버전으로 복원할까요?", isPresented: $showRestoreConfirm, titleVisibility: .visible) {
            Button("복원", role: .destructive) {
                if let snapshot = selectedSnapshot { session.restoreSnapshot(snapshot) }
                reload()
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("현재 내용은 복원 직전에 스냅샷으로 남겨 두므로 다시 되돌릴 수 있습니다.")
        }
    }

    // MARK: - 도우미

    private var selectedSnapshot: SnapshotInfo? {
        snapshots.first { $0.id == selectedID }
    }

    private func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    /// 현재 챕터의 스냅샷 목록을 다시 읽는다.
    private func reload() {
        guard let doc = session.document, let id = session.selectedChapterID else {
            snapshots = []
            selectedID = nil
            previewText = ""
            return
        }
        snapshots = doc.listSnapshots(for: id)
        if selectedSnapshot == nil {
            selectedID = nil
            previewText = ""
        }
    }

    /// 선택한 스냅샷의 앞부분을 미리보기로 보여 준다. (너무 길면 5,000자까지만)
    private func loadPreview() {
        guard let doc = session.document, let snapshot = selectedSnapshot else {
            previewText = ""
            return
        }
        let full = (try? doc.readSnapshot(snapshot)) ?? ""
        previewText = full.count > 5000 ? String(full.prefix(5000)) + "\n…(이하 생략)" : full
    }

    private func takeSnapshotNow() {
        guard let doc = session.document, let id = session.selectedChapterID else { return }
        session.saveNow()
        doc.takeSnapshot(chapterID: id, text: session.text, force: true)
        reload()
    }
}
