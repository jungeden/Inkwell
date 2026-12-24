# Inkwell — 집필 특화 macOS 에디터 (2단계)

장편 소설을 쓰기 위한 가벼운 네이티브 맥 앱입니다. 한 작품을 폴더 하나로 관리하고,
**권(부) → 챕터** 구조로 원고를 정리하며, 글자 수·원고지 매수·하루 목표를 실시간으로 보여 줍니다.
글은 항상 **평범한 `.md` 파일**로 저장되므로 앱이 없어도 읽고 고칠 수 있습니다.

> 설계 이유와 데이터 구조는 [`DESIGN.md`](DESIGN.md) 에 정리되어 있습니다.
> 이 문서는 "설치하고, 쓰고, 고치는 법"을 다룹니다.

---

## 목차

1. 기능
2. 요구 사항
3. 설치 — 새로 만들기
4. 설치 — 1단계 프로젝트에서 업그레이드
5. 사용법과 단축키
6. 프로젝트 폴더 구조
7. 소스 파일 한눈에 보기
8. 동작 원리
9. 여러 창 사용 규칙
10. 한글 입력(IME) 주의 사항
11. 문제 해결
12. 직접 고쳐 보기
13. 로드맵
14. 알려진 한계

---

## 1. 기능

### 1단계에서 이어지는 기능

| 기능 | 설명 |
|------|------|
| 프로젝트 = 폴더 | 폴더를 고르면 그 안에 작품이 만들어지고, 다음 실행 때 자동으로 다시 열림 |
| 글자 수 통계 | 공백 포함 / 공백 제외 / 원고지(200자) 매수 / 전체 합계, 챕터별 글자 수 |
| 자동 저장 | 입력이 1.5초 멈추면 저장. 챕터 전환·앱 전환·창 닫기·종료 때도 저장 |
| 안전한 저장 | 임시 파일에 쓰고 교체(원자적 쓰기) — 저장 중 종료돼도 파일이 깨지지 않음 |
| 집필 친화 설정 | 명조체, 줄 간격 1.5, 자동 따옴표·맞춤법 수정·빨간 밑줄 꺼짐, ⌘F 찾기 |
| 한글 입력 안전 | 조합 중에는 상태 동기화·서식 변경·스크롤을 건너뛰어 입력이 깨지지 않음 |

### 2단계에서 추가된 기능

| 기능 | 설명 |
|------|------|
| **권(부) 계층** | 챕터를 권/부로 묶기. 권 추가·이름 변경·순서 변경·삭제(빈 권만). 챕터를 다른 권으로 이동 |
| **여러 창** | 같은 프로젝트를 여러 창에서 열어 서로 다른 챕터를 나란히 편집. 같은 챕터는 한 창에서만(🔒) |
| **하루 목표 진행 바** | "오늘 1,240 / 3,000자" + 진행 바 + 🔥 연속 달성 일수. 새벽 집필용 "하루 시작 시각" 설정 |
| **집중 모드** | 커서가 있는 문단만 선명하게, 나머지는 흐리게 (⇧⌘D) |
| **타자기 스크롤** | 커서 줄을 항상 화면 세로 중앙에 고정 (⇧⌘T) |
| **전체 검색 / 바꾸기** | 모든 챕터에서 검색, 결과를 눌러 이동, 모두 바꾸기 (⇧⌘F) |
| **스냅샷 백업 / 이전 버전** | 챕터를 떠날 때·10분마다·바꾸기 전에 자동 백업. 미리 보고 복원 (⇧⌘Y) |
| **프로젝트 설정** | 작품 제목, 하루 목표, 하루 시작 시각 |

---

## 2. 요구 사항

- macOS **14 (Sonoma)** 이상
- **Xcode 15** 이상 (Swift 5.9+, **Swift 5 언어 모드**) — App Store 에서 무료
- 외부 라이브러리 없음 (SwiftUI + AppKit + Combine 만 사용)

> Xcode 16 이상에서 Swift 6 언어 모드가 기본이면 동시성 관련 오류가 더 많이 나올 수 있습니다.
> Build Settings ▸ **Swift Language Version** 을 **5** 로 두세요.

---

## 3. 설치 — 새로 만들기

### 3-1. Xcode 프로젝트 생성
1. Xcode ▸ **File ▸ New ▸ Project…** ▸ **macOS ▸ App**
2. Product Name: `Inkwell` / Interface: **SwiftUI** / Language: **Swift** / Storage: **None**
3. 저장 위치를 고르고 Create

### 3-2. 템플릿 파일 삭제
Xcode 가 자동으로 만든 `InkwellApp.swift`, `ContentView.swift` 를 **삭제**(Move to Trash)합니다.
(그대로 두면 `Invalid redeclaration` 오류가 납니다.)

### 3-3. 소스 파일 추가
Finder 에서 `Sources/` 안의 **파일 16개를 모두** 선택해서 Xcode 왼쪽 `Inkwell` 폴더로 드래그 →
**Copy items if needed** 체크, Target `Inkwell` 체크 → Finish.

```
InkwellApp.swift              ContentView.swift            ChapterSidebar.swift
StatusBarView.swift           SearchPanel.swift            HistoryPanel.swift
ProjectSettingsView.swift     WindowAccessor.swift         EditorView.swift
EditorSession.swift           ProjectDocument.swift        ProjectDocument+Snapshots.swift
ProjectDocument+Search.swift  ProjectRegistry.swift        Models.swift
TextStats.swift
```

### 3-4. 빌드 설정
1. 프로젝트 ▸ TARGETS `Inkwell` ▸ **General** ▸ Minimum Deployments **macOS 14.0**
2. **Signing & Capabilities**
   - Team: 본인 Apple ID (Personal Team) — 무료 계정으로 충분
   - **App Sandbox 항목을 삭제**(`✕`) — 개인용으로 쓸 때 가장 간단
     - 샌드박스를 켜 두려면 *File Access ▸ User Selected File* 을 **Read/Write** 로. 단 "지난번 프로젝트 자동 재열기"는 동작하지 않음 (보안 범위 북마크 필요, DESIGN.md D6)
3. **Build Settings** ▸ Swift Language Version = **Swift 5**

### 3-5. 실행
`⌘R`. 환영 화면에서 **프로젝트 폴더 열기 / 만들기…** 로 폴더를 고르면 시작됩니다.

---

## 4. 설치 — 1단계 프로젝트에서 업그레이드

이미 1단계 코드를 Xcode 에 넣어 두었다면:

1. Xcode 왼쪽 파일 목록에서 **`ProjectStore.swift` 삭제** (Move to Trash) — 2단계에서는 쓰지 않습니다.
2. 기존 파일 **덮어쓰기**: `InkwellApp.swift`, `ContentView.swift`, `StatusBarView.swift`, `EditorView.swift`, `Models.swift`
   (`TextStats.swift` 는 그대로)
3. **새 파일 추가** (10개): `ChapterSidebar`, `SearchPanel`, `HistoryPanel`, `ProjectSettingsView`, `WindowAccessor`, `EditorSession`, `ProjectDocument`, `ProjectDocument+Snapshots`, `ProjectDocument+Search`, `ProjectRegistry`
4. `⌘⇧K` (Clean Build Folder) 후 `⌘R`.

### 기존 원고는 그대로 열립니다
1단계로 만든 프로젝트 폴더를 열면 `project.json` 이 **v2 로 자동 변환**됩니다.
- 모든 챕터는 "제목 없는 권 하나"에 들어가며, 권을 만들기 전까지는 1단계와 똑같이 평평한 목록으로 보입니다.
- 변환 전 원본은 `.inkwell/backup/project.v1.json` 에 복사됩니다.
- 챕터 본문(`.md`)은 건드리지 않습니다.

> ⚠️ 변환된 프로젝트를 **1단계 앱으로 다시 열지는 마세요.** (1단계 앱은 v2 구조를 모릅니다.)
> 되돌려야 하면 `.inkwell/backup/project.v1.json` 을 `project.json` 으로 복사하세요.

---

## 5. 사용법과 단축키

### 메뉴 / 단축키

| 동작 | 단축키 |
|------|--------|
| 프로젝트 폴더 열기 / 만들기 | ⌘O |
| 새 챕터 (지금 보는 챕터의 권에 추가) | ⌘N |
| 새 창 (같은 프로젝트) | ⇧⌘N |
| 저장 (평소엔 자동) | ⌘S |
| 현재 챕터 안에서 찾기 | ⌘F |
| **프로젝트 전체 검색 / 바꾸기** | ⇧⌘F |
| **이전 버전 보기** | ⇧⌘Y |
| **집중 모드** 켜기/끄기 | ⇧⌘D |
| **타자기 스크롤** 켜기/끄기 | ⇧⌘T |
| 새 권(부) 만들기 | ⌥⌘N |

"집필" 메뉴에 위 기능들이 모여 있습니다. 집중/타자기는 상태바의 토글 버튼으로도 켤 수 있습니다.

### 사이드바

| 대상 | 조작 |
|------|------|
| 챕터 | 클릭=열기 · 같은 권 안에서 **드래그=순서 변경** · 우클릭=이름 변경 / 다른 권으로 이동 / 휴지통 |
| 권 머리글 | 우클릭=이름 변경 / 이 권에 새 챕터 / 위·아래로 이동 / 삭제(**비어 있을 때만**) |
| 🔒 표시 | 다른 창에서 편집 중인 챕터. 누르면 그 창이 앞으로 옴 |

권이 "제목 없는 하나"뿐이면 머리글이 숨겨져 평평한 목록으로 보입니다.
권을 쓰려면 ⌥⌘N 으로 새 권을 만드세요. (그러면 기존 챕터가 든 권은 "미분류"로 표시됩니다. 우클릭 ▸ 이름 변경으로 "1권" 등으로 바꾸세요.)

### 하루 목표
- 상태바: `오늘 1,240 / 3,000자 [■■■□□□] 🔥 3일 연속`
- **오늘 쓴 글자 = 전체 원고 글자 수의 하루 순증가량.** 다듬기만 하거나 글을 줄인 날은 0 입니다.
- 목표와 "하루 시작 시각"은 툴바 ⚙︎ ▸ 프로젝트 설정에서 바꿉니다. (시작 시각 4시 → 새벽 3시에 쓴 글은 전날 집필량)
- 목표를 0 으로 두면 진행 바 없이 오늘 쓴 양만 표시합니다.

### 전체 검색 / 바꾸기 (⇧⌘F)
1. 찾을 내용 입력 → Return
2. 결과를 누르면 해당 챕터로 이동해서 글자가 반짝이며 선택됩니다.
3. **모두 바꾸기…** → 확인 → 바뀌는 챕터마다 **바꾸기 전 스냅샷**이 자동 생성됩니다.
4. 바꾼 뒤 ⌘Z 는 되지 않습니다. 잘못 바꿨다면 **이전 버전**(⇧⌘Y)에서 복원하세요.

### 이전 버전 (⇧⌘Y)
- 현재 챕터의 스냅샷 목록 → 선택하면 미리보기(앞 5,000자) → **이 버전으로 복원…**
- 복원 직전의 현재 내용도 자동으로 스냅샷에 남으므로, 복원도 되돌릴 수 있습니다.
- 자동 생성 시점: 챕터를 떠날 때 / 마지막 스냅샷 후 10분이 지난 뒤의 자동 저장 / 전체 바꾸기 직전 / 복원 직전 / 수동("지금 스냅샷 만들기")
- 보관 정책: 24시간 이내 전부 → 7일 이내 하루 1개 → 그 이전은 주 1개, 챕터당 최대 120개

---

## 6. 프로젝트 폴더 구조

```
내소설/
├── project.json            ← 제목, 권/챕터 구조, 하루 목표, 하루 시작 시각 (스키마 v2)
├── stats.json              ← 일별 집필 기록 (지우면 오늘부터 다시 집계)
├── chapters/
│   ├── 3F2A9C1E-....md     ← 챕터 본문 (순수 텍스트, UTF-8)
│   └── 8B71D0A4-....md
└── .inkwell/               ← 앱 전용 숨김 폴더
    ├── backup/project.v1.json      (v1 → v2 변환 전 원본)
    └── snapshots/<챕터UUID>/20261223-193015.md ...
```

- 챕터 파일 이름이 **UUID** 인 이유: 제목·순서·소속 권을 바꿔도 파일이 변하지 않게 하려는 것.
- 폴더 통째로 백업·복사하거나 **git 저장소**로 만들어도 됩니다. (추천: `.inkwell/snapshots` 는 `.gitignore` 에 넣어도 무방)
- 챕터가 어느 파일인지 알고 싶으면 `project.json` 에서 `id`/`fileName` 을 찾으면 됩니다.

---

## 7. 소스 파일 한눈에 보기

| 파일 | 역할 | 줄 수(대략) |
|------|------|-------------|
| `InkwellApp.swift` | 앱 시작점, 창 그룹, 메뉴 명령(`InkwellCommands`), 마지막 창 닫으면 종료 | 126 |
| `Models.swift` | 디스크 데이터 모양: `ProjectMeta`(v2) / `VolumeMeta` / `ChapterMeta` / `DayRecord` / `StoryCharacter`(3단계용), v1→v2 변환 | 183 |
| `ProjectRegistry.swift` | 같은 폴더는 문서(`ProjectDocument`) 하나만 쓰도록 하는 등록소, "새 창" 경로 전달 | 59 |
| `ProjectDocument.swift` | **공유 두뇌.** 프로젝트 파일 입출력, 권/챕터 관리, 글자 수·일별 통계, 창별 챕터 소유 추적 | 479 |
| `ProjectDocument+Snapshots.swift` | 스냅샷 생성·목록·정리(보관 정책) | 156 |
| `ProjectDocument+Search.swift` | 프로젝트 전체 검색·모두 바꾸기 | 173 |
| `EditorSession.swift` | **창별 두뇌.** 선택 챕터, 편집 중 본문, 자동 저장, 챕터 전환, 패널 상태, 창 연결 | 471 |
| `EditorView.swift` | **NSTextView 래퍼.** 서식, 한글 입력 안전장치, 집중 모드, 타자기 스크롤, 검색 결과 이동 | 328 |
| `ContentView.swift` | 창 뿌리(`WindowRoot`), 환영 화면, 작업 화면(사이드바+에디터+패널+툴바) | 180 |
| `ChapterSidebar.swift` | 권 머리글 + 챕터 목록, 드래그 순서 변경, 우클릭 메뉴 | 166 |
| `StatusBarView.swift` | 글자 수·원고지·전체·하루 목표 진행 바·모드 토글·저장 상태 | 106 |
| `SearchPanel.swift` | 오른쪽 검색/바꾸기 패널 | 145 |
| `HistoryPanel.swift` | 오른쪽 이전 버전 패널(목록·미리보기·복원) | 141 |
| `ProjectSettingsView.swift` | 프로젝트 설정 시트 | 69 |
| `WindowAccessor.swift` | SwiftUI 뷰에서 자신의 `NSWindow` 를 알아내는 보조 뷰 | 32 |
| `TextStats.swift` | 글자 수 / 원고지 매수 계산 | 56 |

### 의존 관계

```
InkwellApp ──▶ WindowGroup ──▶ WindowRoot ──(창마다 1개 생성)──▶ EditorSession
                                  │                                   │  ▲
                                  ├─▶ WelcomeView                     │  │ 변경 알림(objectWillChange)
                                  └─▶ WorkspaceView                   ▼  │
                                        ├─▶ ChapterSidebar        ProjectDocument ◀── ProjectRegistry
                                        ├─▶ EditorView (NSTextView)   (프로젝트당 1개, 창들이 공유)
                                        ├─▶ StatusBarView            ├─ +Snapshots
                                        ├─▶ SearchPanel / HistoryPanel└─ +Search
                                        └─▶ ProjectSettingsView
```

---

## 8. 동작 원리

### 8-1. 두 층으로 나눈 상태

| 층 | 객체 | 개수 | 들고 있는 것 |
|----|------|------|--------------|
| 공유 | `ProjectDocument` | 프로젝트당 1개 | 권/챕터 구조, 파일 입출력, 챕터별 글자 수, 일별 통계, 스냅샷, 검색 |
| 창별 | `EditorSession` | 창당 1개 | 선택한 챕터, **편집 중 본문**, 저장 상태, 열린 패널 |

그래서 한 창에서 챕터를 추가하면 다른 창의 사이드바에도 즉시 나타나고(공유),
각 창의 본문·커서는 서로 간섭하지 않습니다(창별).

### 8-2. 타이핑 → 저장까지

```
1. 글자 입력 → NSTextView 가 Coordinator.textDidChange 호출
2. (한글 조합 중이면 무시) → session.text 갱신 → session.textEdited()
3. textEdited():
     - saveState = .unsaved                      (상태바 "편집 중…")
     - currentStats 재계산                         (상태바 숫자)
     - document.updateCount(...)                  (사이드바 글자 수, 전체 합계, 오늘 집필량)
     - 1.5초 자동 저장 예약 (새 입력이 오면 취소 = 디바운스)
4. 입력이 1.5초 멈추면 saveNow():
     - 챕터 .md 원자적 쓰기
     - (마지막 스냅샷이 10분 지났으면) 스냅샷 생성
     - stats.json 갱신
```

### 8-3. 챕터 전환

```
사이드바 클릭 → session.selectChapter(id)
  ├─ 다른 창이 쓰는 챕터?  → 그 창을 앞으로 가져오고 끝 (이 창의 선택은 그대로)
  └─ 아니면 loadChapter(id)
        1) leaveCurrentChapter(): saveNow() → 스냅샷(force) → 사용권 반납
           (이 시점의 text 는 아직 이전 챕터의 내용이어야 하므로 항상 새 챕터를 읽기 전에 실행)
        2) 새 챕터 파일 읽기 → text 교체
        3) EditorView.updateNSView: 본문·서식 교체, 실행 취소 기록 비움, 커서를 맨 앞으로
```

### 8-4. SwiftUI ↔ AppKit 연결
- `EditorView` 는 `NSViewRepresentable`. `makeNSView` 는 한 번, `updateNSView` 는 상태가 바뀔 때마다(**타이핑 중에도 매번**) 호출됩니다.
  그래서 `textView.string != text` 일 때만 덮어쓰고, 모드 토글은 "바뀐 순간"에만 반영합니다.
- 집중 모드·타자기 스크롤은 `NSLayoutManager`(TextKit 1)를 씁니다. 만들 때 `textView.layoutManager` 에 접근해 TextKit 1 로 전환시킵니다.
  (macOS 13+ 의 NSTextView 기본값은 TextKit 2 라서, 콘솔에 전환 안내 로그가 한 줄 나올 수 있습니다. 정상입니다.)

### 8-5. 집중 모드가 본문 파일을 건드리지 않는 이유
흐림 효과는 `addTemporaryAttribute` 로 입힌 **임시 속성**입니다. 화면에만 영향을 주고 본문 데이터·저장 파일·실행 취소 기록에는 아무 흔적이 없습니다.

---

## 9. 여러 창 사용 규칙

- **새 창**: ⇧⌘N → 같은 프로젝트가 새 창에 열리고, **다른 창이 쓰고 있지 않은 첫 챕터**가 자동 선택됩니다.
- **한 챕터는 한 번에 한 창에서만** 열립니다. 이미 열린 챕터를 다른 창에서 누르면 그 창이 앞으로 옵니다. (🔒 표시)
  - 이유: 같은 글을 두 곳에서 편집하면 나중에 저장한 쪽이 상대 글을 지우기 때문.
- 다른 창에서 열려 있는 챕터는 **삭제할 수 없습니다.** (이름 변경·순서 변경·권 이동은 가능)
- 챕터 추가·이름·순서·권 구조 변경은 **모든 창에 즉시 반영**됩니다.
- 창을 닫으면 그 창이 열었던 챕터의 잠금은 자동으로 풀립니다.
- 서로 다른 프로젝트를 창마다 열어도 됩니다. (⌘O 는 **지금 포커스된 창**에서 프로젝트를 바꿉니다.)
- 집중 모드·타자기 스크롤 설정은 모든 창이 공유합니다.

---

## 10. 한글 입력(IME) 주의 사항

한글은 글자가 완성되기 전에 "조합 중(marked text)" 상태가 있습니다 (`ㅎ → 하 → 한`).
**조합 중에 코드로 텍스트·서식·스크롤을 바꾸면** 글자가 사라지거나 중복됩니다.

이 프로젝트에서 이미 적용한 규칙 (`EditorView.swift`):
1. `textDidChange` — `hasMarkedText()` 가 true 면 **아무것도 하지 않음**
2. `updateNSView` — `hasMarkedText()` 가 true 면 **덮어쓰기·모드 갱신을 건너뜀**
3. `textViewDidChangeSelection` — 조합 중이면 집중 모드 갱신·타자기 스크롤을 건너뜀

기능을 추가할 때도 같은 규칙을 지키세요. 특히 **하이라이트(3단계), 자동 서식, 치환**은
반드시 `if textView.hasMarkedText() { return }` 으로 시작해야 합니다.

---

## 11. 문제 해결

### 빌드 오류

| 증상 | 원인 / 해결 |
|------|-------------|
| `Invalid redeclaration of 'ContentView'` / `'InkwellApp'` | 템플릿이 만든 두 파일을 삭제하지 않음 (3-2) |
| `Cannot find 'ProjectStore' in scope` | 1단계 파일(예: 옛 `ContentView.swift`)이 남아 있음 → 4장 순서대로 **덮어쓰기** 했는지 확인 |
| `Cannot find 'EditorSession' / 'ProjectDocument' in scope` | 새 파일이 Target 에 포함되지 않음 → 파일 선택 ▸ File Inspector ▸ **Target Membership** 에서 `Inkwell` 체크 |
| `'assumeIsolated' is only available in macOS 14.0 or newer` | Minimum Deployments 를 macOS 14.0 으로 |
| `Call to main actor-isolated … in a synchronous nonisolated context` | Swift 6 언어 모드에서 흔함 → Build Settings ▸ Swift Language Version = **5** |
| `@main attribute can only apply to one type` | 템플릿의 원본 App 파일이 남아 있음 |
| `Type 'EditorSession' does not conform to 'ObservableObject'` 류 | `import Combine`/`SwiftUI` 누락이 아니라면 Target Membership 확인 |
| `Cannot convert value of type … 'NSRange?'` 바인딩 오류 | `EditorView(...)` 호출부의 인자 이름/순서가 `text → pendingSelection → focusMode → typewriterMode → onEdit` 인지 확인 |
| 노란 경고(⚠️)만 있고 빌드 성공 | 무시해도 됨. 빨간 오류(❌)만 해결 |

### 실행 시 문제

| 증상 | 원인 / 해결 |
|------|-------------|
| 폴더를 골랐는데 "프로젝트를 열 수 없습니다" | 샌드박스가 켜져 있고 권한 없음 → 3-4 |
| 다음 실행 때 프로젝트가 자동으로 안 열림 | 샌드박스 ON 상태에서는 정상. 샌드박스를 끄세요 |
| "더 새로운 버전의 Inkwell 로 만들어졌습니다" | 앱보다 새 스키마의 프로젝트. 데이터 보호를 위해 열지 않음 → 앱 업데이트 |
| 한글 입력 중 글자가 사라지거나 중복됨 | 10장 규칙 위반 가능성 — 조합 중에 텍스트를 건드리는 코드가 있는지 확인 |
| 집중 모드가 안 보임 | 상태바 `집중` 버튼이 켜졌는지, 문단이 둘 이상인지(문단이 하나면 전체가 선명) |
| 타자기 모드에서 위쪽이 많이 비어 보임 | 정상. 첫 줄도 화면 중앙에 올 수 있도록 여백을 화면 절반으로 키운 것 |
| 검색 결과를 눌렀는데 이동 안 함 | 그 챕터가 다른 창에서 열려 있으면 그 창이 앞으로 오며 거기서 선택됨 |
| 오늘 목표 진행이 0 에서 안 움직임 | 목표는 "전체 글자 수의 순증가량". 기존 글을 고치기만 하면 변화 없음. 하루 시작 시각 설정도 확인 |
| 챕터 사이드바에 🔒 가 계속 남음 | 그 챕터를 연 창이 아직 열려 있는 것. 창을 닫거나 그 창에서 다른 챕터로 이동하면 풀림 |
| 저장 실패 표시 | 폴더 권한·디스크 공간 점검. 상태바가 "저장 실패"인 동안은 창을 닫기 전에 ⌘S 재시도 |
| 폰트가 명조가 아님 | `AppleMyungjo` 가 없는 환경 → 시스템 폰트로 대체됨. `EditorStyle.font` 에서 변경 |

### 데이터 복구

- **챕터를 실수로 삭제**: Finder 휴지통에서 `.md` 를 꺼내 `chapters/` 에 넣고, `project.json` 의 해당 권 `chapters` 배열에 `{id, title, fileName}` 항목을 추가. 내용이 낡았다면 `.inkwell/snapshots/<챕터UUID>/` 의 최신 파일을 쓰세요.
- **잘못 바꾸기(전체 바꾸기)**: 해당 챕터에서 ⇧⌘Y ▸ 바꾸기 직전 시각의 버전 선택 ▸ 복원.
- **`project.json` 이 깨짐**: `chapters/` 의 `.md` 는 안전합니다. v1→v2 변환 직후라면 `.inkwell/backup/project.v1.json` 을 `project.json` 으로 복사하고 **1단계 앱**으로 열거나, JSON 을 직접 고치세요.
- **통계가 이상함**: `stats.json` 은 지워도 됩니다. (오늘 집필량이 0 부터 다시 시작)

---

## 12. 직접 고쳐 보기

| 난이도 | 하고 싶은 것 | 어디를 고치나 |
|--------|--------------|----------------|
| ★ | 폰트·크기·줄 간격 | `EditorView.swift` 의 `EditorStyle` |
| ★ | 집중 모드의 흐림 정도 | `EditorStyle.dimmedColor` 의 알파값(0.28) |
| ★ | 자동 저장 간격 | `EditorSession.autosaveDelay` |
| ★ | 스냅샷 간격(10분)·최대 개수(120) | `ProjectDocument+Snapshots.swift` 의 `snapshotInterval`, `maxSnapshotsPerChapter` |
| ★ | 원고지 한 장 글자 수 | `TextStats.manuscriptPages` 의 `200.0` |
| ★ | 하루 시작 시각 기본값 | `Models.swift` 의 `dayStartHour` 기본값(4) |
| ★ | 검색 결과 최대 건수(500) | `ProjectDocument+Search.swift` 의 `maxHits` |
| ★★ | 상태바에 "전체 원고지 매수" | `StatusBarView` 에서 `doc.totalCharCount / 200` 표시 |
| ★★ | 본문 가로 폭 제한(가운데 좁게) | `EditorStyle.horizontalInset` 을 창 너비에 맞춰 동적 계산 |
| ★★ | 집중 모드를 "현재 문장"으로 | `applyFocusDimming` 의 `paragraphRange` 를 문장 단위 계산으로 교체 |
| ★★ | 정규식 검색 | `ProjectDocument+Search.swift` 에서 `NSRegularExpression` 사용으로 교체 |
| ★★★ | 인물 이름 하이라이트 | DESIGN.md 7장. `characters.json` + `textStorage.addAttribute` (조합 중 제외!) |
| ★★★ | 같은 챕터를 두 창에서 동시 편집 | `NSTextStorage` 를 두 `NSTextView` 가 공유하도록 구조 변경 (DESIGN.md 14-3) |
| ★★★ | 권 사이 드래그 이동 | `List` 가 섹션 간 드래그를 지원하지 않아 커스텀 드래그 앤 드롭(`draggable`/`dropDestination`) 필요 |

---

## 13. 로드맵

- [x] **1단계**: 에디터, 폴더 프로젝트, 글자 수·원고지 통계, 자동 저장, 챕터 사이드바
- [x] **2단계**: 권/부 계층, 여러 창, 하루 목표, 집중 모드, 타자기 스크롤, 전체 검색/바꾸기, 스냅샷 백업
- [ ] **3단계**: 등장인물·설정 노트 패널, 본문 내 인물 하이라이트, 클릭하면 노트 표시
- [ ] **4단계**: 일관성 체크(이름 표기 흔들림), 문체 통계, 내보내기(md/docx/epub/원고지 PDF), 로컬 LLM 연동

---

## 14. 알려진 한계

- **이 코드는 Linux 환경에서 작성되어 Xcode 로 컴파일해 보지 못했습니다.**
  처음 빌드할 때 오탈자나 SDK 버전 차이로 인한 작은 오류가 날 수 있습니다.
  특히 **`@FocusedObject`/`focusedSceneObject`(메뉴 명령 연결), `Combine` 구독, `NSLayoutManager` 호출부, `List` 선택 바인딩**이 SDK 마다 민감합니다.
  오류 메시지를 그대로 알려 주시면 바로 고칠 수 있습니다.
- 같은 챕터를 두 창에서 **동시에** 열 수 없습니다 (의도된 정책, 9장).
- 챕터를 **권 사이로 드래그**할 수는 없고, 우클릭 메뉴로 옮깁니다.
- 외부(다른 앱, iCloud 동기화)에서 파일이 바뀌어도 감지하지 못합니다. 열려 있는 챕터는 앱의 내용이 우선합니다.
- 프로젝트를 열 때 모든 챕터를 한 번 읽어 글자 수를 셉니다. 챕터가 수백 개가 되면 캐시가 필요합니다.
- 전체 바꾸기는 정규식·항목별 바꾸기를 지원하지 않으며, 바꾼 뒤 ⌘Z 가 되지 않습니다(이전 버전에서 복원).
- 집중 모드의 "현재 문단"은 줄바꿈 기준입니다. 한 문단이 매우 긴 글에서는 문장 단위가 더 낫습니다.
- 하루 목표는 "순증가량"이라 퇴고만 한 날은 0 으로 집계됩니다.
- 챕터 삭제 시 확인창이 없습니다(휴지통으로 가므로 복구 가능).
