//
//  ProjectRegistry.swift
//  Inkwell
//
//  "같은 프로젝트 폴더는 앱 전체에서 ProjectDocument 하나만 쓴다"를 보장하는 등록소.
//
//  왜 필요한가? (여러 창 지원의 핵심)
//   창 A 와 창 B 가 같은 프로젝트를 열었을 때, 각 창이 따로 project.json 을 읽고 쓰면
//   서로의 변경(챕터 추가, 순서 변경 등)을 덮어쓰게 된다.
//   그래서 "프로젝트 데이터는 창들이 공유하는 하나의 객체(ProjectDocument)",
//   "편집 상태(선택한 챕터, 본문, 커서)는 창마다 따로(EditorSession)"로 나눈다.
//
//  등록소는 문서를 "약한 참조(weak)"로만 들고 있다.
//  → 그 프로젝트를 열고 있는 창이 하나도 없으면 문서는 자동으로 메모리에서 사라진다.
//

import Foundation

@MainActor
final class ProjectRegistry {

    /// 앱 전체에서 하나뿐인 등록소.
    static let shared = ProjectRegistry()

    /// 약한 참조 상자. (딕셔너리에 weak 를 직접 넣을 수 없어서 감싼다.)
    private struct WeakDocument {
        weak var document: ProjectDocument?
    }

    private var table: [String: WeakDocument] = [:]

    /// "새 창" 명령이 다음에 만들어질 창에게 전달하는 프로젝트 경로.
    /// 새 창의 EditorSession 이 만들어질 때 한 번 꺼내 가며(takePendingURL) 비워진다.
    var pendingURL: URL?

    private init() {}

    /// 폴더에 해당하는 문서를 돌려준다. 이미 열려 있으면 같은 객체를, 아니면 새로 만든다.
    func document(for url: URL) throws -> ProjectDocument {
        let key = url.standardizedFileURL.path

        if let existing = table[key]?.document {
            return existing
        }

        let document = try ProjectDocument(url: url)
        table[key] = WeakDocument(document: document)

        // 이미 사라진 문서의 빈 칸 정리.
        table = table.filter { $0.value.document != nil }
        return document
    }

    /// 대기 중인 경로를 꺼내고 비운다.
    func takePendingURL() -> URL? {
        defer { pendingURL = nil }
        return pendingURL
    }
}
