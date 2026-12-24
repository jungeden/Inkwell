//
//  ContentView.swift
//  Inkwell
//
//  화면 구성:
//   - 프로젝트가 없을 때 → WelcomeView (폴더 열기 버튼)
//   - 프로젝트가 있을 때 → 왼쪽 챕터 사이드바 + 오른쪽 에디터 + 하단 상태바
//
//  View 는 "그리기"만 담당하고, 실제 처리는 모두 ProjectStore 에 맡긴다.
//

import SwiftUI

// MARK: - 최상위 화면

struct ContentView: View {

    @EnvironmentObject var store: ProjectStore

    var body: some View {
        Group {
            if store.meta == nil {
                WelcomeView()
            } else {
                WorkspaceView()
            }
        }
        // store.errorMessage 가 생기면 알림창을 띄우고, 닫으면 다시 nil 로 되돌린다.
        .alert("알림",
               isPresented: Binding(
                   get: { store.errorMessage != nil },
                   set: { if !$0 { store.errorMessage = nil } }
               )) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

// MARK: - 환영 화면

/// 프로젝트가 열려 있지 않을 때 보이는 첫 화면.
struct WelcomeView: View {

    @EnvironmentObject var store: ProjectStore

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "pencil.and.scribble")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)

            Text("Inkwell")
                .font(.largeTitle.bold())

            Text("작품을 저장할 폴더를 선택하세요.\n새 폴더를 고르면 새 프로젝트가 만들어집니다.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Button("프로젝트 폴더 열기 / 만들기…") {
                store.presentOpenPanel()
            }
            .keyboardShortcut(.defaultAction)
            .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 작업 화면 (사이드바 + 에디터)

struct WorkspaceView: View {

    @EnvironmentObject var store: ProjectStore

    var body: some View {
        NavigationSplitView {
            ChapterSidebar()
                .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 340)
        } detail: {
            if store.selectedChapterID == nil {
                // 챕터가 선택되지 않은 드문 상태 (예: 방금 삭제한 직후)
                Text("왼쪽에서 챕터를 선택하세요.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    // $store.text : store.text 와 양방향으로 연결된 바인딩
                    EditorView(text: $store.text, onEdit: { store.textEdited() })
                    Divider()
                    StatusBarView()
                }
            }
        }
        .navigationTitle(store.meta?.title ?? "Inkwell")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    store.createChapterAndSelect()
                } label: {
                    Label("새 챕터", systemImage: "plus")
                }
                .help("새 챕터 (⌘N)")
            }
        }
    }
}

// MARK: - 챕터 사이드바

struct ChapterSidebar: View {

    @EnvironmentObject var store: ProjectStore

    /// 지금 제목을 편집 중인 챕터 (nil 이면 편집 중인 챕터 없음).
    @State private var renamingID: UUID?
    /// 제목 편집창에 들어 있는 임시 글자.
    @State private var draftTitle: String = ""

    var body: some View {
        // selection 바인딩을 직접 만든 이유:
        //  선택이 바뀌는 순간 store.selectChapter(_:) 가 호출되어
        //  "이전 챕터 저장 → 새 챕터 로드" 순서가 보장되도록 하기 위해서다.
        List(selection: Binding(
            get: { store.selectedChapterID },
            set: { store.selectChapter($0) }
        )) {
            ForEach(store.meta?.chapters ?? []) { chapter in
                row(for: chapter)
                    .tag(chapter.id)
                    .contextMenu {
                        Button("이름 변경") {
                            draftTitle = chapter.title
                            renamingID = chapter.id
                        }
                        Divider()
                        Button("휴지통으로 이동", role: .destructive) {
                            store.deleteChapter(chapter.id)
                        }
                    }
            }
            // 드래그로 순서 변경
            .onMove { source, destination in
                store.moveChapters(from: source, to: destination)
            }
        }
    }

    /// 사이드바의 한 줄: [제목 .......... 글자 수]
    @ViewBuilder
    private func row(for chapter: ChapterMeta) -> some View {
        HStack {
            if renamingID == chapter.id {
                // 이름 변경 모드: Return 으로 확정
                TextField("챕터 이름", text: $draftTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        store.renameChapter(chapter.id, to: draftTitle)
                        renamingID = nil
                    }
            } else {
                Text(chapter.title)
                    .lineLimit(1)
            }

            Spacer()

            Text("\((store.chapterCharCounts[chapter.id] ?? 0).formatted())자")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
