//
//  ProjectDocument+Snapshots.swift
//  Inkwell
//
//  스냅샷 백업: "어제 쓴 버전으로 되돌리고 싶다", "실수로 통째로 지웠다"를 위한 안전망.
//
//  저장 위치
//   <프로젝트>/.inkwell/snapshots/<챕터UUID>/<yyyyMMdd-HHmmss>.md
//   (파일 이름이 곧 시각이라 이름순 정렬 = 시간순 정렬)
//
//  언제 만드나
//   - 챕터를 떠날 때(다른 챕터로 이동/창 닫기)         → force
//   - 전체 바꾸기 직전, 이전 버전 복원 직전              → force
//   - 자동 저장 때, 마지막 스냅샷이 10분보다 오래됐으면  → 일반
//   - 직전 스냅샷과 내용이 같으면 만들지 않는다.
//
//  오래된 스냅샷 정리(보관 정책)
//   - 최근 24시간 : 전부 보관
//   - 최근 7일    : 하루에 가장 최근 1개
//   - 그 이전     : 한 주에 가장 최근 1개
//   - 챕터당 최대 120개
//

import Foundation

/// 스냅샷 파일 하나의 정보.
struct SnapshotInfo: Identifiable, Hashable {
    /// 파일 이름 (확장자 포함). 챕터 안에서 유일하다.
    let id: String
    /// 스냅샷을 만든 시각 (파일 이름에서 읽는다).
    let date: Date
    let url: URL
    /// 파일 크기(바이트).
    let size: Int
}

extension ProjectDocument {

    /// 자동 저장으로 스냅샷을 만들 최소 간격(초): 10분.
    private static var snapshotInterval: TimeInterval { 600 }

    /// 챕터당 보관할 최대 스냅샷 수.
    private static var maxSnapshotsPerChapter: Int { 120 }

    /// 파일 이름 ↔ 시각 변환기.
    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    private func snapshotDir(for chapterID: UUID) -> URL {
        url.appendingPathComponent(".inkwell/snapshots/\(chapterID.uuidString)", isDirectory: true)
    }

    // MARK: 목록 / 읽기

    /// 챕터의 스냅샷 목록 (최신이 맨 앞).
    func listSnapshots(for chapterID: UUID) -> [SnapshotInfo] {
        let dir = snapshotDir(for: chapterID)
        guard let files = try? fm.contentsOfDirectory(at: dir,
                                                      includingPropertiesForKeys: [.fileSizeKey]) else {
            return []
        }

        var result: [SnapshotInfo] = []
        for file in files where file.pathExtension == "md" {
            let stamp = file.deletingPathExtension().lastPathComponent
            guard let date = ProjectDocument.stampFormatter.date(from: stamp) else { continue }
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            result.append(SnapshotInfo(id: file.lastPathComponent, date: date, url: file, size: size))
        }
        return result.sorted { $0.date > $1.date }
    }

    func readSnapshot(_ info: SnapshotInfo) throws -> String {
        try String(contentsOf: info.url, encoding: .utf8)
    }

    // MARK: 만들기

    /// 스냅샷을 만든다. (필요 없으면 아무것도 하지 않는다.)
    /// - Parameter force: true 면 시간 간격 규칙을 무시한다. (내용이 직전과 같으면 그래도 건너뜀)
    func takeSnapshot(chapterID: UUID, text: String, force: Bool) {
        // 빈 챕터는 백업할 가치가 없다.
        guard !text.isEmpty else { return }

        let latest = listSnapshots(for: chapterID).first

        if let latest {
            // 일반 저장은 간격이 짧으면 파일을 읽어 보지도 않고 종료 (성능).
            if !force, Date().timeIntervalSince(latest.date) < ProjectDocument.snapshotInterval { return }
            // 직전 스냅샷과 내용이 같으면 중복이므로 만들지 않는다.
            if let old = try? readSnapshot(latest), old == text { return }
        }

        let dir = snapshotDir(for: chapterID)
        let name = ProjectDocument.stampFormatter.string(from: Date()) + ".md"
        let file = dir.appendingPathComponent(name)

        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            // 같은 초에 이미 있으면(연속 호출) 덮어쓰지 않고 건너뛴다.
            guard !fm.fileExists(atPath: file.path) else { return }
            try text.write(to: file, atomically: true, encoding: .utf8)
            pruneSnapshots(for: chapterID)
        } catch {
            // 백업 실패는 글쓰기를 막지 않는다.
        }
    }

    // MARK: 정리

    /// 보관 정책에 따라 오래된 스냅샷을 지운다.
    private func pruneSnapshots(for chapterID: UUID) {
        let list = listSnapshots(for: chapterID)      // 최신순
        let now = Date()
        let calendar = Calendar.current

        var keep = Set<String>()
        var seenBuckets = Set<String>()

        for snapshot in list {
            let age = now.timeIntervalSince(snapshot.date)
            let bucket: String

            if age < 24 * 3600 {
                bucket = "recent-\(snapshot.id)"                         // 파일마다 서로 다른 칸 → 전부 보관
            } else if age < 7 * 24 * 3600 {
                bucket = "day-" + dayKey(for: snapshot.date)              // 하루 한 칸
            } else {
                let c = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: snapshot.date)
                bucket = "week-\(c.yearForWeekOfYear ?? 0)-\(c.weekOfYear ?? 0)"   // 한 주 한 칸
            }

            // 최신순으로 돌고 있으므로, 칸에 처음 들어온 파일 = 그 칸에서 가장 최근 것.
            if seenBuckets.insert(bucket).inserted {
                keep.insert(snapshot.id)
            }
        }

        var toDelete = list.filter { !keep.contains($0.id) }

        // 그래도 너무 많으면 가장 오래된 것부터 추가로 지운다.
        let kept = list.filter { keep.contains($0.id) }
        if kept.count > ProjectDocument.maxSnapshotsPerChapter {
            toDelete += kept.dropFirst(ProjectDocument.maxSnapshotsPerChapter)
        }

        for snapshot in toDelete {
            try? fm.removeItem(at: snapshot.url)
        }
    }
}
