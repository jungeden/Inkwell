//
//  ChapterSidebar.swift
//  Inkwell
//
//  왼쪽 사이드바: 권(부) 머리글 아래에 챕터 목록.
//
//  표시 규칙
//   - 권이 "제목 없는 것 하나뿐"이면 머리글을 숨겨서 1단계처럼 평평한 목록으로 보인다.
//   - 권이 둘 이상이거나 제목이 있으면 머리글(권 이름 + 권 전체 글자 수)을 보여 준다.
//
//  조작
//   - 챕터: 클릭=열기, 드래그=같은 권 안에서 순서 변경, 우클릭=이름 변경 / 다른 권으로 이동 / 휴지통
//   - 권 머리글: 우클릭=이름 변경 / 이 권에 챕터 추가 / 위·아래로 이동 / 삭제(빈 권만)
//   - 🔒 표시: 다른 창에서 열려 있는 챕터. 누르면 그 창이 앞으로 온다.
//

import SwiftUI

struct ChapterSidebar: View {

    @EnvironmentObject var session: EditorSession

    /// 이름 변경 중인 챕터 / 권 (nil 이면 변경 중인 것 없음).
    @State private var renamingChapterID: UUID?
    @State private var renamingVolumeID: UUID?
    /// 이름 입력창에 들어 있는 임시 글자.
    @State private var draftTitle = ""

    var body: some View {
        let volumes = session.document?.meta.volumes ?? []
        // 권이 하나뿐이고 제목도 없으면 머리글을 숨긴다.
        let showHeaders = volumes.count > 1 || (volumes.first?.title.isEmpty == false)

        // selection 바인딩을 직접 만든 이유: 선택이 바뀌는 순간 session.selectChapter(_:) 가 호출되어
        // "이전 챕터 저장 → 새 챕터 로드(또는 다른 창 앞으로 가져오기)"가 보장되도록 하기 위해서다.
        List(selection: Binding(
            get: { session.selectedChapterID },
            set: { session.selectChapter($0) }
        )) {
            ForEach(volumes) { volume in
                Section {
                    ForEach(volume.chapters) { chapter in
                        chapterRow(chapter, in: volume, allVolumes: volumes)
                            .tag(chapter.id)
                    }
                    // 드래그로 같은 권 안에서 순서 변경
                    .onMove { source, destination in
                        session.moveChapters(inVolume: volume.id, from: source, to: destination)
                    }
                } header: {
                    if showHeaders {
                        volumeHeader(volume, allVolumes: volumes)
                    }
                }
            }
        }
    }

    // MARK: - 권 머리글

    @ViewBuilder
    private func volumeHeader(_ volume: VolumeMeta, allVolumes: [VolumeMeta]) -> some View {
        let counts = session.document?.chapterCharCounts ?? [:]
        let total = volume.chapters.reduce(0) { $0 + (counts[$1.id] ?? 0) }

        HStack {
            if renamingVolumeID == volume.id {
                TextField("권 이름", text: $draftTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        session.renameVolume(volume.id, to: draftTitle)
                        renamingVolumeID = nil
                    }
            } else {
                Text(volume.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
            }
            Spacer()
            Text("\(total.formatted())자")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .contextMenu {
            Button("이름 변경") {
                draftTitle = volume.title
                renamingVolumeID = volume.id
            }
            Button("이 권에 새 챕터") {
                session.createChapter(inVolume: volume.id)
            }
            Button("이 권을 메모 앱으로 보내기") {
                session.sendToNotes(.volume(volume.id))
            }
            Divider()
            Button("위로 이동") { session.moveVolume(volume.id, by: -1) }
                .disabled(allVolumes.first?.id == volume.id)
            Button("아래로 이동") { session.moveVolume(volume.id, by: 1) }
                .disabled(allVolumes.last?.id == volume.id)
            Divider()
            Button("권 삭제 (비어 있을 때만)", role: .destructive) {
                session.deleteVolume(volume.id)
            }
        }
    }

    // MARK: - 챕터 한 줄

    /// [제목 ........ 🔒 글자 수]
    @ViewBuilder
    private func chapterRow(_ chapter: ChapterMeta, in volume: VolumeMeta, allVolumes: [VolumeMeta]) -> some View {
        let doc = session.document
        let owner = doc?.owner(of: chapter.id)
        let lockedByOtherWindow = (owner != nil && owner !== session)

        HStack {
            if renamingChapterID == chapter.id {
                // 이름 변경 모드: Return 으로 확정
                TextField("챕터 이름", text: $draftTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        session.renameChapter(chapter.id, to: draftTitle)
                        renamingChapterID = nil
                    }
            } else {
                Text(chapter.title)
                    .lineLimit(1)
            }

            Spacer()

            if lockedByOtherWindow {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("다른 창에서 편집 중입니다. 누르면 그 창으로 이동합니다.")
            }

            Text("\((doc?.chapterCharCounts[chapter.id] ?? 0).formatted())자")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .contextMenu {
            Button("이름 변경") {
                draftTitle = chapter.title
                renamingChapterID = chapter.id
            }

            // 다른 권이 있을 때만 "이동" 메뉴를 보여 준다.
            let otherVolumes = allVolumes.filter { $0.id != volume.id }
            if !otherVolumes.isEmpty {
                Menu("다른 권으로 이동") {
                    ForEach(otherVolumes) { target in
                        Button(target.displayTitle) {
                            session.moveChapter(chapter.id, toVolume: target.id)
                        }
                    }
                }
            }

            Button("메모 앱으로 보내기") {
                session.sendToNotes(.chapter(chapter.id))
            }

            Divider()
            Button("휴지통으로 이동", role: .destructive) {
                session.deleteChapter(chapter.id)
            }
        }
    }
}
