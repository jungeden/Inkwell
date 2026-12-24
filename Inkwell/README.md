# Inkwell — 집필 특화 macOS 에디터 (1단계)

장편 소설을 쓰기 위한 가벼운 네이티브 맥 앱입니다. 한 작품을 폴더 하나로 관리하고,
챕터를 사이드바에서 정리하며, 글자 수와 원고지 매수를 실시간으로 보여 줍니다.
글은 항상 **평범한 `.md` 파일**로 저장되므로 앱이 없어도 읽고 고칠 수 있습니다.

> 이 버전은 로드맵의 **1단계 + 챕터 사이드바(2단계 일부)** 입니다.
> 저장 구조와 앞으로의 설계는 [`DESIGN.md`](DESIGN.md) 를 보세요.

---

## 목차

1. 기능
2. 요구 사항
3. 설치 — Xcode 프로젝트 만들기 (단계별)
4. 사용법과 단축키
5. 프로젝트 폴더 구조
6. 소스 파일 한눈에 보기
7. 동작 원리 (읽어 두면 고치기 쉬워집니다)
8. 한글 입력(IME) 주의 사항
9. 문제 해결
10. 직접 고쳐 보기 — 쉬운 것부터
11. 로드맵
12. 알려진 한계

---

## 1. 기능

| 기능 | 설명 |
|------|------|
| 프로젝트 = 폴더 | 폴더를 고르면 그 안에 작품이 만들어지고, 다음 실행 때 자동으로 다시 열림 |
| 챕터 사이드바 | 추가(⌘N)·이름 변경·드래그로 순서 변경·휴지통으로 삭제 |
| 글자 수 통계 | 공백 포함 / 공백 제외 / 원고지(200자) 매수 / 전체 합계, 챕터별 글자 수 |
| 자동 저장 | 입력이 1.5초 멈추면 저장. 챕터 전환·앱 전환·종료 때도 저장 |
| 안전한 저장 | 임시 파일에 쓰고 교체(원자적 쓰기) — 저장 중 종료돼도 파일이 깨지지 않음 |
| 집필 친화 설정 | 명조체, 줄 간격 1.5, 자동 따옴표·맞춤법 수정·빨간 밑줄 꺼짐, ⌘F 찾기 |
| 한글 입력 안전 | 조합 중에는 상태 동기화를 건너뛰어 입력이 깨지지 않음 |

---

## 2. 요구 사항

- macOS **14 (Sonoma)** 이상
- **Xcode 15** 이상 (Swift 5.9+) — App Store 에서 무료 설치
- 외부 라이브러리 없음 (SwiftUI + AppKit 만 사용)

> macOS 14 이상이 필요한 이유: `MainActor.assumeIsolated` 를 사용합니다.
> macOS 13 을 지원하려면 `ProjectStore.init` 의 알림 처리 부분을
> `Task { @MainActor in … }` 으로 바꾸면 됩니다.

---

## 3. 설치 — Xcode 프로젝트 만들기

Xcode 프로젝트 파일(`.xcodeproj`)은 직접 만드는 것이 가장 안정적이라, 소스 파일만 제공합니다.
처음 한 번만 아래 순서대로 하면 됩니다.

### 3-1. 새 프로젝트 생성

1. Xcode 실행 → **File ▸ New ▸ Project…**
2. 상단 탭 **macOS** → **App** 선택 → Next
3. 설정:
   - Product Name: `Inkwell`
   - Interface: **SwiftUI**
   - Language: **Swift**
   - Storage: **None** (SwiftData/Core Data 체크하지 않음)
   - "Include Tests" 는 해제해도 무방
4. 저장 위치를 고르고 Create

### 3-2. 템플릿 파일 정리

왼쪽 파일 목록에서 Xcode 가 자동으로 만든 다음 파일을 **삭제**합니다 (Move to Trash).
- `InkwellApp.swift`
- `ContentView.swift`

(`Assets.xcassets`, `Inkwell.entitlements` 는 남겨 둡니다.)

### 3-3. 소스 파일 추가

1. Finder 에서 이 폴더의 `Sources/` 안 파일 7개를 모두 선택
2. Xcode 왼쪽 `Inkwell` 폴더(노란 폴더 아이콘)로 **드래그**
3. 대화상자에서 **"Copy items if needed"** 체크, Target `Inkwell` 체크 → Finish

추가해야 할 파일 (총 7개):
```
InkwellApp.swift   Models.swift   ProjectStore.swift
EditorView.swift   ContentView.swift   StatusBarView.swift   TextStats.swift
```

### 3-4. 빌드 설정

1. 왼쪽 맨 위 `Inkwell` 프로젝트 클릭 → TARGETS 의 `Inkwell` 선택
2. **General** 탭 ▸ Minimum Deployments 를 **macOS 14.0** 이상으로
3. **Signing & Capabilities** 탭:
   - Team: 본인 Apple ID (Personal Team) 선택 — 무료 계정으로 충분
   - **App Sandbox 항목을 삭제**(우측 `✕` 버튼) — 개인용으로 쓸 때 가장 간단한 방법
     - 샌드박스를 켜 두려면 *File Access ▸ User Selected File* 을 **Read/Write** 로 설정하세요.
       단, 이 경우 "지난번 프로젝트 자동 재열기"는 동작하지 않습니다.
       (보안 범위 북마크가 필요 — DESIGN.md 11장 D6 참고)

### 3-5. 실행

`⌘R` (Product ▸ Run). 처음 실행하면 환영 화면이 나오고,
**프로젝트 폴더 열기 / 만들기…** 로 폴더를 고르면 작업이 시작됩니다.

### 3-6. 앱으로 설치(선택)

Product ▸ Archive 대신 간단하게는:
Product ▸ Show Build Folder in Finder → `Products/Debug/Inkwell.app` 을 `/Applications` 로 복사.

---

## 4. 사용법과 단축키

| 동작 | 방법 |
|------|------|
| 프로젝트 열기/만들기 | ⌘O (프로젝트 폴더 선택. 새 폴더 만들기 가능) |
| 새 챕터 | ⌘N 또는 툴바 `+` |
| 저장 | ⌘S (평소에는 자동 저장) |
| 찾기 | ⌘F (현재 챕터 안에서) |
| 챕터 이름 변경 | 사이드바에서 우클릭 ▸ 이름 변경 ▸ Return |
| 챕터 순서 변경 | 사이드바에서 드래그 |
| 챕터 삭제 | 우클릭 ▸ 휴지통으로 이동 (복구는 Finder 휴지통에서) |

---

## 5. 프로젝트 폴더 구조

```
내소설/
├── project.json            ← 제목, 챕터 순서·제목, 하루 목표
└── chapters/
    ├── 3F2A9C1E-....md     ← 챕터 본문 (순수 텍스트, UTF-8)
    └── 8B71D0A4-....md
```

- 챕터 파일 이름이 **UUID** 인 이유는 제목·순서를 바꿔도 파일이 변하지 않게 하기 위해서입니다.
- 폴더를 통째로 백업/복사/git 저장소로 만들어도 됩니다. (git 추천!)
- 자세한 설계 이유는 `DESIGN.md` 2~4장.

---

## 6. 소스 파일 한눈에 보기

| 파일 | 역할 | 줄 수(대략) |
|------|------|-------------|
| `InkwellApp.swift` | 앱 시작점, 창·메뉴(⌘O/⌘N/⌘S) 설정, 마지막 창 닫으면 종료 | 60 |
| `Models.swift` | 디스크 데이터 모양: `ProjectMeta`, `ChapterMeta`, `StoryCharacter`(3단계용) | 97 |
| `ProjectStore.swift` | **두뇌.** 프로젝트 열기, 챕터 관리, 저장/자동 저장, 통계 갱신 | 403 |
| `EditorView.swift` | **NSTextView 를 SwiftUI 에 감싼 에디터.** 서식·한글 입력 처리 | 173 |
| `ContentView.swift` | 환영 화면, 사이드바+에디터 레이아웃, 챕터 목록 | 176 |
| `StatusBarView.swift` | 하단 상태바(글자 수·원고지·저장 상태) | 56 |
| `TextStats.swift` | 글자 수 / 원고지 매수 계산 | 56 |

### 의존 관계

```
InkwellApp ─ 생성 ─▶ ProjectStore ◀── 읽기/호출 ── ContentView ─┬▶ ChapterSidebar
                          ▲                                      ├▶ EditorView  (NSTextView)
                          │                                      └▶ StatusBarView
                          └──── 사용 ──── Models, TextStats
```

---

## 7. 동작 원리

### 7-1. 타이핑 → 저장까지

```
1. 사용자가 글자를 입력
2. NSTextView 가 delegate(Coordinator)에게 textDidChange 알림
3. Coordinator: (한글 조합 중이면 무시) → store.text 갱신 → store.textEdited() 호출
4. store.textEdited():
     - saveState = .unsaved       (상태바에 "편집 중…")
     - currentStats 재계산         (상태바 숫자 갱신)
     - chapterCharCounts 갱신      (사이드바 글자 수 갱신)
     - 1.5초 자동 저장 예약 (이전 예약은 취소 = 디바운스)
5. 1.5초 동안 입력이 없으면 saveNow() → 챕터 .md 파일에 원자적으로 쓰기
```

### 7-2. 챕터 전환

```
사이드바 클릭 → store.selectChapter(id)
   → loadChapter(id)
        1) saveNow()            ← 이전 챕터 저장 (이 시점 text 는 아직 이전 챕터 내용)
        2) 새 챕터 파일 읽기
        3) store.text = 새 내용  → SwiftUI 가 EditorView.updateNSView 호출
                                  → textView.string 교체 + 서식 재적용 + undo 기록 비우기
```

`loadedChapterID`(실제로 로드된 챕터)와 `selectedChapterID`(사이드바 선택)를 **따로 두는 이유**는
"이전 챕터를 올바른 파일에 저장한 뒤 새 챕터를 불러오는" 순서를 보장하기 위해서입니다.

### 7-3. SwiftUI ↔ AppKit 연결

- `EditorView` 는 `NSViewRepresentable` 입니다. `makeNSView` 로 NSTextView 를 **한 번** 만들고,
  이후 SwiftUI 상태가 바뀔 때마다 `updateNSView` 가 불립니다.
- `updateNSView` 는 **타이핑 중에도 매번** 불립니다(상태가 바뀌므로). 그래서
  `textView.string != text` 일 때만 덮어쓰도록 해서 커서가 튀지 않게 했습니다.
- 반대 방향(사용자 입력 → SwiftUI)은 `Coordinator.textDidChange` 가 담당합니다.

---

## 8. 한글 입력(IME) 주의 사항

한글은 글자가 완성되기 전에 "조합 중(marked text)" 상태가 있습니다 (예: `ㅎ → 하 → 한`).

**조합 중에 코드로 텍스트나 서식을 바꾸면** 글자가 사라지거나 중복되거나 입력이 끊깁니다.

이 프로젝트에서 이미 적용한 규칙:
1. `Coordinator.textDidChange` — `hasMarkedText()` 가 true 면 **아무것도 하지 않음**
2. `updateNSView` — `hasMarkedText()` 가 true 면 **덮어쓰기를 건너뜀**

앞으로 기능을 추가할 때도 같은 규칙을 지키세요. 특히 **하이라이트(3단계), 자동 서식, 치환 기능**은
반드시 `if textView.hasMarkedText() { return }` 으로 시작해야 합니다.

조합이 끝나 글자가 확정되면 `textDidChange` 가 다시 불리므로 값은 곧바로 따라잡습니다.
(조합 중인 글자 한두 개는 통계·저장에 잠깐 늦게 반영될 수 있지만 문제가 되지 않습니다.)

---

## 9. 문제 해결

### 빌드 오류

| 증상 | 원인 / 해결 |
|------|-------------|
| `Invalid redeclaration of 'ContentView'` / `'InkwellApp'` | 3-2 단계에서 템플릿 파일을 삭제하지 않음 → 템플릿이 만든 두 파일을 삭제 |
| `'assumeIsolated' is only available in macOS 14.0 or newer` | Deployment Target 을 14.0 으로 올리거나 2장의 안내대로 수정 |
| `Cannot find 'ProjectStore' in scope` | 소스 파일이 Target 에 포함되지 않음 → 파일 선택 ▸ 우측 File Inspector ▸ Target Membership 에서 `Inkwell` 체크 |
| `@main attribute can only apply to one type` | `@main` 이 두 군데 → 템플릿의 원본 App 파일이 남아 있는지 확인 |
| 노란색 경고(⚠️)만 있고 빌드는 성공 | 대부분 무시해도 되는 경고. 빨간 오류(❌)만 해결하면 됨 |

### 실행 시 문제

| 증상 | 원인 / 해결 |
|------|-------------|
| 폴더를 골랐는데 "프로젝트를 열 수 없습니다" | 샌드박스가 켜져 있고 권한이 없음 → 3-4 의 샌드박스 설정 확인 |
| 다음 실행 때 프로젝트가 자동으로 안 열림 | 샌드박스 ON 상태에서는 정상(경로 접근 불가). 샌드박스를 끄세요 |
| 한글 입력 중 글자가 이상하게 사라짐/중복됨 | 8장 규칙 위반 가능성 — 수정한 코드가 조합 중에 텍스트를 건드리는지 확인 |
| 폰트가 명조가 아님 | `AppleMyungjo` 가 없는 환경 → 시스템 폰트로 자동 대체됨. `EditorStyle.font` 에서 원하는 폰트명으로 변경 |
| 글자가 너무 작거나 큼 | `EditorStyle.font` 의 크기(17) 변경 |
| 저장이 안 된 것 같음 | 상태바의 "저장됨 / 편집 중… / 저장 실패" 표시 확인. 저장 실패면 폴더 권한·디스크 공간 점검 |

### 데이터 복구

- **챕터를 실수로 삭제**: Finder 휴지통에서 `.md` 파일을 꺼내 `chapters/` 에 넣고,
  `project.json` 의 `chapters` 배열에 항목(`id`, `title`, `fileName`)을 추가하세요.
- **`project.json` 이 깨짐**: `chapters/` 의 `.md` 파일은 안전합니다. 새 프로젝트를 만들고
  파일을 옮기거나, 정상적인 JSON 형태로 직접 수정하세요.

---

## 10. 직접 고쳐 보기 — 쉬운 것부터

| 난이도 | 하고 싶은 것 | 어디를 고치나 |
|--------|--------------|----------------|
| ★ | 폰트·크기·줄 간격 바꾸기 | `EditorView.swift` 의 `EditorStyle` |
| ★ | 에디터 여백 바꾸기 | `EditorView.makeNSView` 의 `textContainerInset` |
| ★ | 자동 저장 간격 바꾸기 | `ProjectStore.autosaveDelay` |
| ★ | 원고지 한 장 글자 수 바꾸기(예: 400자) | `TextStats.manuscriptPages` 의 `200.0` |
| ★★ | 상태바에 "전체 원고지 매수" 추가 | `StatusBarView` 에 `store.totalCharCount` 로 계산해 `Text` 추가 |
| ★★ | 하루 목표 진행 바 | `project.json` 의 `dailyGoal` 이미 있음. DESIGN.md 9장 참고해 `stats.json` 구현 |
| ★★ | 본문 가로 폭 제한(가운데 좁게) | `textContainerInset` 을 창 너비에 따라 동적으로 계산 (`NSScrollView` 크기 변경 알림) |
| ★★★ | 인물 이름 하이라이트 | DESIGN.md 7장 설계 참고. `characters.json` + `textStorage.addAttribute(.backgroundColor…)` (조합 중 제외!) |
| ★★★ | 타자기 스크롤(커서 항상 화면 중앙) | `textViewDidChangeSelection` 에서 커서 위치 계산 후 `scrollToVisible` |
| ★★★ | 스냅샷 백업 | DESIGN.md 4-4 |

---

## 11. 로드맵

- [x] **1단계**: 에디터, 폴더 프로젝트, 글자 수·원고지 통계, 자동 저장
- [x] 챕터 사이드바(추가·이름 변경·순서 변경·삭제)
- [ ] **2단계**: 하루 목표 진행 바, 집중 모드, 타자기 스크롤, 프로젝트 전체 검색/치환, 스냅샷 백업
- [ ] **3단계**: 등장인물·설정 노트 패널, 본문 내 인물 하이라이트, 클릭하면 노트 표시
- [ ] **4단계**: 일관성 체크(이름 표기 흔들림), 문체 통계, 내보내기(md/docx/epub/원고지 PDF), 로컬 LLM 연동

---

## 12. 알려진 한계

- **이 코드는 Linux 환경에서 작성되어 Xcode 로 컴파일해 보지 못했습니다.**
  처음 빌드할 때 오탈자나 SDK 버전 차이로 인한 작은 오류가 날 수 있습니다.
  오류 메시지를 그대로 알려 주시면 바로 고칠 수 있습니다. (9장 표에 흔한 사례 정리)
- 한 프로젝트를 한 창에서만 엽니다. 여러 창/여러 프로젝트 동시 열기는 미지원.
- 외부에서(다른 앱, 동기화) 파일이 바뀌어도 감지하지 못합니다. 열려 있는 챕터는 앱의 내용이 우선합니다.
- 프로젝트를 열 때 모든 챕터를 한 번 읽어 글자 수를 셉니다. 챕터가 수백 개가 되면 캐시가 필요합니다.
- 챕터 삭제 시 확인창이 없습니다(대신 휴지통으로 가므로 복구 가능).
- 찾기(⌘F)는 현재 챕터 안에서만 동작합니다.
