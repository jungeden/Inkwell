# Inkwell — 집필 특화 macOS 에디터 (3단계)

장편 소설을 쓰기 위한 가벼운 네이티브 맥 앱입니다. 한 작품을 폴더 하나로 관리하고,
**권(부) → 챕터** 구조로 원고를 정리하며, 글자 수·원고지 매수·하루 목표를 실시간으로 보여 줍니다.
3단계부터는 **등장인물·설정 노트**를 관리하고, 본문에서 인물 이름을 색으로 표시하며, **정규식 검색·바꾸기**와
**메모 앱으로 보내기**를 지원합니다.
글은 항상 **평범한 `.md` 파일**로 저장되므로 앱이 없어도 읽고 고칠 수 있습니다.

> 설계 이유와 데이터 구조는 [`DESIGN.md`](DESIGN.md) 에 정리되어 있습니다.
> 이 문서는 "설치하고, 쓰고, 고치는 법"을 다룹니다.

---

## 목차

1. 기능
2. 요구 사항
3. 설치 — 새로 만들기
4. 설치 — 이전 단계 프로젝트에서 업그레이드
5. 사용법과 단축키 (인물·설정 / 정규식 / 메모 앱 포함)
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

### 3단계에서 추가된 기능

| 기능 | 설명 |
|------|------|
| **인물 관리** | 이름·별칭·색·메모를 가진 등장인물 목록. 오른쪽 패널 `인물 · 설정` (⇧⌘J) |
| **본문 인물 하이라이트** | 본문에서 이름·별칭을 인물 색으로 표시 (⇧⌘H 로 켜고 끔). 긴 이름 우선, 한 글자 이름은 기본 제외 |
| **클릭하면 설정 표시** | 커서를 인물 이름 위에 두면 상태바에 인물 칩이 뜨고, 인물 패널이 열려 있으면 그 인물의 메모가 바로 선택됨 |
| **언급 횟수** | 인물 목록에 "이번 챕터에서 N회" 표시 |
| **선택한 글을 인물로** | 본문에서 이름을 드래그한 뒤 ⌥⌘J. 이미 있는 이름이면 그 인물을 열어 줌 |
| **인물을 프로젝트에서 찾기** | 이름+별칭을 한 번에 찾는 정규식을 만들어 전체 검색 패널에서 실행 |
| **설정 노트** | 세계관·연표·용어집 등 자유 메모. `notes/<UUID>.md` 로 저장 |
| **정규식 검색·바꾸기** | 전체 검색 패널의 `정규식` 스위치. `$1` 참조, `\n`/`\t`, 바뀔 모습 미리보기, 문법 오류 실시간 안내, 예시 버튼 |
| **메모 앱으로 보내기** | 현재 챕터 / 선택한 글 / 권 전체 / 인물 / 설정 노트를 메모 앱의 `Inkwell` 폴더로. 공유 시트 대안 포함 |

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
Finder 에서 `Sources/` 안의 **파일 21개를 모두** 선택해서 Xcode 왼쪽 `Inkwell` 폴더로 드래그 →
**Copy items if needed** 체크, Target `Inkwell` 체크 → Finish.

```
InkwellApp.swift              ContentView.swift            ChapterSidebar.swift
StatusBarView.swift           SearchPanel.swift            HistoryPanel.swift
ProjectSettingsView.swift     WindowAccessor.swift         EditorView.swift
EditorSession.swift           ProjectDocument.swift        ProjectDocument+Snapshots.swift
ProjectDocument+Search.swift  ProjectRegistry.swift        Models.swift
TextStats.swift
── 3단계에서 추가 ──
TextMatcher.swift             CharacterHighlighter.swift   NotesExporter.swift
ProjectDocument+Story.swift   StoryPanel.swift
```

### 3-4. 빌드 설정
1. 프로젝트 ▸ TARGETS `Inkwell` ▸ **General** ▸ Minimum Deployments **macOS 14.0**
2. **Signing & Capabilities**
   - Team: 본인 Apple ID (Personal Team) — 무료 계정으로 충분
   - **App Sandbox 항목을 삭제**(`✕`) — 개인용으로 쓸 때 가장 간단
     - 샌드박스를 켜 두려면 *File Access ▸ User Selected File* 을 **Read/Write** 로. 단 "지난번 프로젝트 자동 재열기"는 동작하지 않음 (보안 범위 북마크 필요, DESIGN.md D6)
3. **Build Settings** ▸ Swift Language Version = **Swift 5**
4. **메모 앱으로 보내기를 쓰려면** 아래 3-4b 도 설정하세요. (안 쓰면 건너뛰어도 됩니다.)

### 3-4b. 메모 앱으로 보내기 설정

Inkwell 은 `osascript`(AppleScript)로 메모 앱에 메모를 만듭니다. macOS 는 "한 앱이 다른 앱을 제어"하는 것을 허용 여부 확인 후에만 해 주므로 다음이 필요합니다.

| 설정 | 위치 | 값 |
|------|------|----|
| 권한 요청 문구 | 프로젝트 ▸ TARGETS `Inkwell` ▸ **Info** 탭 ▸ `+` | Key `Privacy - AppleEvents Sending Usage Description` (= `NSAppleEventsUsageDescription`), Value 예: `원고를 메모 앱으로 보내기 위해 필요합니다.` |
| Apple Events 권한 | **Signing & Capabilities** ▸ Hardened Runtime 항목 | **Resource Access ▸ Apple Events** 체크. (Hardened Runtime 이 없으면 생략) |
| 샌드박스 | **Signing & Capabilities** | App Sandbox 는 **삭제**(3-4 에서 이미 했다면 완료) |

처음 보낼 때 *"Inkwell 이(가) 'Notes' 를 제어하려고 합니다"* 창이 뜨면 **허용**하세요.
실수로 거절했다면 **시스템 설정 ▸ 개인정보 보호 및 보안 ▸ 자동화 ▸ Inkwell** 아래 **메모(Notes)** 를 켭니다.
(그래도 권한 창이 안 뜨면 터미널에서 `tccutil reset AppleEvents` 후 다시 시도 — 모든 앱의 자동화 허용이 초기화되는 점에 유의.)

자동 연동이 끝내 안 되면 **집필 ▸ 메모 앱으로 보내기 ▸ 공유 시트로 보내기…** 로 macOS 공유 시트에서 "메모"를 직접 고를 수 있습니다.

### 3-5. 실행
`⌘R`. 환영 화면에서 **프로젝트 폴더 열기 / 만들기…** 로 폴더를 고르면 시작됩니다.

---

## 4. 설치 — 이전 단계 프로젝트에서 업그레이드

### 4-0. 2단계 → 3단계

1. 기존 파일 **덮어쓰기** (9개): `InkwellApp`, `ContentView`, `StatusBarView`, `ChapterSidebar`, `SearchPanel`, `EditorView`, `EditorSession`, `ProjectDocument`, `ProjectDocument+Search`, `Models`
2. **새 파일 추가** (5개): `TextMatcher`, `CharacterHighlighter`, `NotesExporter`, `ProjectDocument+Story`, `StoryPanel`
3. 메모 앱으로 보내기를 쓸 거면 3-4b 설정.
4. `⌘⇧K` 후 `⌘R`.

기존 프로젝트 폴더는 **그대로** 열립니다. `characters.json`, `notes.json` 은 처음 인물/노트를 만들 때 생깁니다. (`project.json` 스키마는 v2 그대로)

### 4-1. 1단계 → (2·3단계)

이미 1단계 코드를 Xcode 에 넣어 두었다면 위 2단계 업그레이드 파일까지 포함해 **전체 21개 파일**을 기준으로 하세요. 2단계 때 순서:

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
| **인물 · 설정 노트 패널** | ⇧⌘J |
| **선택한 글을 인물로 추가** | ⌥⌘J |
| **인물 이름 하이라이트** 켜기/끄기 | ⇧⌘H |
| **집중 모드** 켜기/끄기 | ⇧⌘D |
| **타자기 스크롤** 켜기/끄기 | ⇧⌘T |
| 새 권(부) 만들기 | ⌥⌘N |
| 메모 앱으로 보내기 (현재 챕터 / 선택한 글 / 공유 시트) | 집필 메뉴 (단축키 없음) |

"집필" 메뉴에 위 기능들이 모여 있습니다. 집중/타자기/인물 하이라이트는 상태바의 토글 버튼으로도 켤 수 있습니다.

### 사이드바

| 대상 | 조작 |
|------|------|
| 챕터 | 클릭=열기 · 같은 권 안에서 **드래그=순서 변경** · 우클릭=이름 변경 / 다른 권으로 이동 / **메모 앱으로 보내기** / 휴지통 |
| 권 머리글 | 우클릭=이름 변경 / 이 권에 새 챕터 / **이 권을 메모 앱으로 보내기** / 위·아래로 이동 / 삭제(**비어 있을 때만**) |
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

#### 정규식으로 찾고 바꾸기

검색 패널의 **정규식** 스위치를 켜면 찾을 내용을 [ICU 정규식](https://unicode-org.github.io/icu/userguide/strings/regexp.html)으로 해석합니다.

| 쓰고 싶은 것 | 패턴 | 바꿀 내용 | 설명 |
|--------------|------|-----------|------|
| 문단 앞 공백 지우기 | `^[ \t　]+` | (비움) | `^` = 문단 시작. 공백·탭·전각 공백 |
| 문단 끝 공백 지우기 | `[ \t　]+$` | (비움) | `$` = 문단 끝 |
| 말줄임표 통일 | `\.{3,}\|…+` | `……` | 점 3개 이상 또는 `…` 연속 |
| 문단 들여쓰기 | `^(?=\S)` | `　` (전각 공백) | 길이 0 일치: 공백 아닌 글자로 시작하는 문단의 맨 앞 "위치" |
| 이름 바꾸되 조사 유지 | `(세진)(이\|은\|는)` | `하윤$2` | `$2` = 두 번째 괄호에 잡힌 글자 |
| 빈 줄 정리 | `\n{3,}` | `\n\n` | 줄바꿈 3개 이상 → 2개 |
| 대사 따옴표 찾기 | `"[^"\n]+"` | | 한 줄 안의 큰따옴표 대사 |

규칙:
- 바꿀 내용에서 `$1`~`$9` = 괄호로 묶은 부분, `\$` = 글자 그대로의 `$`, `\n` = 줄바꿈, `\t` = 탭.
- `.` 은 줄바꿈을 포함하지 않습니다. 여러 문단에 걸치려면 `[\s\S]` 를 쓰세요.
- 대소문자 스위치는 정규식에도 적용됩니다.
- 문법이 틀리면 입력창 아래에 **빨간 안내**가 뜨고 검색·바꾸기 버튼이 꺼집니다.
- 바꿀 내용이 입력돼 있으면 결과 목록에 `→ 바뀐 모습` 이 초록색으로 한 줄씩 미리 보입니다. (`$1` 이 이미 계산된 결과)
- 확인창의 건수는 목록(최대 500건)이 아니라 **프로젝트 전체의 실제 건수**입니다.
- 바꿨는데 내용이 달라지지 않는 챕터는 건너뜁니다. (스냅샷도 만들지 않고 건수에도 안 넣음)
- ⚠️ 정규식은 글자를 있는 그대로 비교합니다. 맥에서 복사한 한글이 **분해형(NFD)** 이면 패턴과 안 맞을 수 있습니다. 이럴 땐 정규식을 끄고 일반 검색으로 확인하세요. (일반 검색은 조합형/분해형을 같게 봅니다.)
- 먼저 **검색**으로 결과를 눈으로 확인한 뒤 바꾸세요. 잘못 바꾸면 이전 버전(⇧⌘Y)에서 챕터별로 복원합니다.

### 인물 · 설정 노트 (⇧⌘J)

**인물 탭**
1. `인물 추가` 또는 본문에서 이름을 드래그한 뒤 `선택한 글을 인물로`(⌥⌘J).
2. 목록에서 인물을 고르면 아래에 편집창: 이름 / **별칭**(쉼표로 구분) / 색 8가지 / 하이라이트 여부 / 한 글자 이름 허용 / 메모.
3. 입력은 0.6초 멈추면 자동 저장되고, 다른 인물을 고르거나 패널을 닫을 때는 즉시 저장됩니다.
4. `프로젝트에서 찾기`: 이름·별칭을 한꺼번에 찾는 정규식을 만들어 검색 패널에서 실행합니다.
5. `메모 앱으로`: 이름·별칭·메모를 메모 한 장으로 보냅니다.

**본문 하이라이트 규칙**
- 이름과 별칭 모두 찾습니다. 긴 표현부터 먼저 잡고 겹치는 글자는 다시 잡지 않습니다. ("세진이네" 와 "세진" 이 둘 다 있으면 "세진이네" 가 우선)
- **한 글자 이름·별칭은 기본으로 건너뜁니다.** ("나", "그" 같은 이름이 일반 단어에 수없이 걸리기 때문) 필요하면 그 인물의 `한 글자 이름도 찾기` 를 켜세요.
- 같은 표현을 두 인물이 가지면 목록에서 앞에 있는 인물이 차지합니다.
- 대소문자와 한글 조합형/분해형을 구분하지 않습니다.
- 조사는 구분하지 않습니다. 이름 뒤에 "이/가/은/는" 이 붙어도 이름 부분이 칠해집니다. 반대로 이름이 다른 단어 안에 들어 있어도("세진" ⊂ "하세진석") 칠해집니다.
- 하이라이트는 화면에만 그려지는 **임시 표시**입니다. 파일·글자 수·실행 취소에 영향이 없고, 입력이 0.35초 멈추면 갱신됩니다.
- 인물 목록의 색 점이 흐리면 그 인물의 하이라이트가 꺼진 것입니다. 상태바 `인물` 버튼(⇧⌘H)은 전체 스위치입니다.

**이름을 눌러 설정 보기**: 커서를 인물 이름 위에 두면(클릭하거나 방향키로 이동) 상태바에 `● 세진 · 12회` 칩이 뜹니다. 칩을 누르면 인물 패널이 열리고, 패널이 이미 열려 있으면 그 인물이 **자동으로 선택**됩니다.

**설정 노트 탭**: 제목과 본문을 자유롭게 적는 메모. 본문은 `notes/<UUID>.md` 파일이라 다른 에디터로도 열립니다. 삭제하면 파일은 휴지통으로 갑니다.

### 메모 앱으로 보내기

| 보낼 것 | 방법 | 만들어지는 메모 |
|---------|------|------------------|
| 현재 챕터 | 집필 ▸ 메모 앱으로 보내기 ▸ 현재 챕터 / 사이드바 챕터 우클릭 | "작품 권이름 — 챕터이름" 1장 |
| 선택한 글 | 본문 선택 후 집필 ▸ … ▸ 선택한 글 | "작품 — 챕터 발췌" 1장 |
| 권 전체 | 사이드바 권 머리글 우클릭 | 챕터마다 1장 (한 장에 몰아넣지 않음: 메모 앱이 긴 글에 느려지기 때문) |
| 인물 | 인물 편집창 `메모 앱으로` | "인물: 이름" |
| 설정 노트 | 노트 편집창 `메모 앱으로` | "설정: 제목" |

- 메모는 메모 앱 **기본 계정**의 `Inkwell` 폴더에 만들어집니다. (폴더가 없으면 자동 생성. iCloud 가 기본 계정이면 아이폰에서도 보입니다.)
- 같은 내용을 다시 보내면 **중복 메모가 생깁니다.** (덮어쓰기는 하지 않습니다.)
- 보내기 전에 열려 있는 모든 창을 저장하므로 방금 쓴 글도 포함됩니다.
- 메모 앱의 서식은 단순합니다: 첫 줄 제목 + 문단별 줄. 들여쓰기 공백은 유지되지만 폰트는 메모 앱 기본 폰트입니다.
- 끝나면 "메모 N개를 만들었습니다" 알림이 뜹니다. 권한 문제는 3-4b 를 보세요.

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
├── characters.json         ← 등장인물 (이름·별칭·색·메모) — 3단계
├── notes.json              ← 설정 노트 목록(제목·파일명) — 3단계
├── notes/
│   └── 5C0E41B7-....md     ← 설정 노트 본문 — 3단계
├── chapters/
│   ├── 3F2A9C1E-....md     ← 챕터 본문 (순수 텍스트, UTF-8)
│   └── 8B71D0A4-....md
└── .inkwell/               ← 앱 전용 숨김 폴더
    ├── backup/project.v1.json      (v1 → v2 변환 전 원본)
    └── snapshots/<챕터UUID>/20261223-193015.md ...
```

- `characters.json` / `notes.json` 이 깨져서 읽을 수 없으면 `characters.broken-<시각>.json` 처럼 이름을 바꿔 보관하고 빈 목록으로 시작합니다. (빈 목록을 저장하며 원본을 덮어써 영영 잃는 일을 막기 위해서입니다.) 고친 뒤 이름을 되돌리면 됩니다.
- 챕터 파일 이름이 **UUID** 인 이유: 제목·순서·소속 권을 바꿔도 파일이 변하지 않게 하려는 것.
- 폴더 통째로 백업·복사하거나 **git 저장소**로 만들어도 됩니다. (추천: `.inkwell/snapshots` 는 `.gitignore` 에 넣어도 무방)
- 챕터가 어느 파일인지 알고 싶으면 `project.json` 에서 `id`/`fileName` 을 찾으면 됩니다.

---

## 7. 소스 파일 한눈에 보기

| 파일 | 역할 | 줄 수(대략) |
|------|------|-------------|
| `InkwellApp.swift` | 앱 시작점, 창 그룹, 메뉴 명령(`InkwellCommands`), 마지막 창 닫으면 종료 | 126 |
| `Models.swift` | 디스크 데이터 모양: `ProjectMeta`(v2) / `VolumeMeta` / `ChapterMeta` / `DayRecord` / `StoryCharacter` / `SettingNote`, v1→v2 변환 | 265 |
| `ProjectRegistry.swift` | 같은 폴더는 문서(`ProjectDocument`) 하나만 쓰도록 하는 등록소, "새 창" 경로 전달 | 59 |
| `ProjectDocument.swift` | **공유 두뇌.** 프로젝트 파일 입출력, 권/챕터 관리, 글자 수·일별 통계, 창별 챕터 소유 추적, 인물/노트 보관 | 490 |
| `ProjectDocument+Snapshots.swift` | 스냅샷 생성·목록·정리(보관 정책) | 156 |
| `ProjectDocument+Search.swift` | 프로젝트 전체 검색·모두 바꾸기 (`TextMatcher` 사용, 정규식 지원) | 174 |
| `ProjectDocument+Story.swift` | **(3단계)** `characters.json` / `notes.json` / `notes/*.md` 읽기·쓰기, 인물·노트 추가/수정/삭제 | 163 |
| `TextMatcher.swift` | **(3단계)** 일반/정규식 검색기: 찾기·세기·바꾸기·바뀔 모습 계산, `\n` `\t` 변환 | 207 |
| `CharacterHighlighter.swift` | **(3단계)** 인물 색상표, 본문에서 이름·별칭 찾는 순수 계산(`findMatches`) | 137 |
| `NotesExporter.swift` | **(3단계)** HTML 변환 + `osascript` 로 메모 앱에 메모 생성 | 184 |
| `StoryPanel.swift` | **(3단계)** `인물 · 설정` 패널: 인물 목록/편집창, 설정 노트 목록/편집창 | 382 |
| `EditorSession.swift` | **창별 두뇌.** 선택 챕터, 편집 중 본문, 자동 저장, 챕터 전환, 패널 상태, 검색 상태, 인물/노트 동작, 메모 앱 보내기 | 752 |
| `EditorView.swift` | **NSTextView 래퍼.** 서식, 한글 입력 안전장치, 집중 모드, 타자기 스크롤, 검색 결과 이동, 인물 하이라이트·커서 아래 인물 감지 | 460 |
| `ContentView.swift` | 창 뿌리(`WindowRoot`), 환영 화면, 작업 화면(사이드바+에디터+패널+툴바) | 194 |
| `ChapterSidebar.swift` | 권 머리글 + 챕터 목록, 드래그 순서 변경, 우클릭 메뉴 | 166 |
| `StatusBarView.swift` | 글자 수·원고지·전체·하루 목표 진행 바·커서 아래 인물 칩·모드 토글·저장 상태 | 131 |
| `SearchPanel.swift` | 오른쪽 검색/바꾸기 패널 (정규식 스위치·예시·미리보기) | 210 |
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
                                        ├─▶ SearchPanel / HistoryPanel├─ +Search (TextMatcher)
                                        ├─▶ StoryPanel (3단계)        └─ +Story
                                        └─▶ ProjectSettingsView
EditorSession ──▶ NotesExporter (osascript) ·  EditorView ──▶ CharacterHighlighter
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

### 8-6. 인물 하이라이트의 흐름 (3단계)

```
글자 입력/챕터 전환/인물 편집/스위치 토글
   └─▶ Coordinator.scheduleHighlight(지연)      ← 새 요청이 오면 이전 예약 취소 (디바운스 0.35초)
         └─▶ performHighlight()
               0) 한글 조합 중이면 0.5초 뒤로 미룸
               1) 이전 .backgroundColor 임시 속성 제거
               2) CharacterHighlighter.findMatches(본문, 인물들)   ← 긴 이름 우선, 겹침 방지
               3) 하이라이트 켜짐 && 그 인물 highlight=true 인 것만 색 입힘
               4) 인물별 언급 횟수 → session.mentionCounts (바뀐 때만)
               5) 커서 위치가 어느 이름 안인지 → session.caretMoved(onto:) (바뀐 때만)
```

- 색은 `.backgroundColor` 임시 속성, 집중 모드의 흐림은 `.foregroundColor` 임시 속성이라 서로 덮어쓰지 않습니다.
- 임시 속성은 글자를 입력해도 레이아웃 매니저가 위치를 따라 옮겨 주는 것으로 알고 있습니다. (실제 앱에서는 확인하지 못했습니다. 어긋나 보여도 0.35초 뒤 전체가 다시 그려집니다.)
- SwiftUI 상태(`session.*`)를 바꾸는 콜백은 `DispatchQueue.main.async` 로 한 박자 늦춰 호출합니다. 뷰를 갱신하는 도중에 상태를 바꾸면 SwiftUI 경고가 나기 때문입니다.
- 챕터가 바뀌면 세션이 커서/언급 횟수를 비우고, 에디터도 "마지막으로 보고한 값" 기억을 지워 같은 값이 나와도 다시 보고하게 합니다.

### 8-7. 정규식 검색의 흐름 (3단계)

```
검색 패널 입력 → session.currentMatcher() = TextMatcher(패턴, 대소문자, 정규식 여부)
   ├─ 컴파일 실패 → errorMessage (패널이 빨간 안내, 버튼 비활성)
   └─ runSearch → document.search(matcher:)   : 챕터마다 find(limit: 남은 표시 칸) + 한도 초과분은 count 만
      runReplaceAll → document.replaceAll(matcher:)
            챕터마다: count > 0 이고 바뀐 결과 != 원문 일 때만  스냅샷 → 쓰기
```

`TextMatcher` 하나가 일반 검색과 정규식을 모두 처리하므로, 검색·미리보기·바꾸기가 항상 같은 규칙으로 동작합니다.

### 8-8. 메모 앱 보내기의 흐름 (3단계)

```
session.sendToNotes(대상) → [NotePayload(제목, 본문)] 만들기 (미저장 내용은 먼저 저장)
  └─ Task: NotesExporter.send
        1) 임시 폴더에 메모마다 HTML 파일, AppleScript 파일 작성
        2) /usr/bin/osascript send.applescript "Inkwell" note-0.html note-1.html ...  (await, 화면은 멈추지 않음)
        3) 스크립트: 기본 계정의 "Inkwell" 폴더 확인/생성 → HTML 읽어 새 메모 생성
        4) 임시 폴더 삭제, "메모 N개를 만들었습니다" 알림
```

원고를 AppleScript 소스에 직접 끼워 넣지 않고 파일 경로만 인자로 넘기는 이유는, 따옴표·역슬래시·긴 글에서 이스케이프가 깨지는 문제를 원천적으로 피하기 위해서입니다.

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
3. `textViewDidChangeSelection` — 조합 중이면 집중 모드 갱신·타자기 스크롤·인물 감지를 건너뜀
4. `performHighlight` — 조합 중이면 색을 입히지 않고 0.5초 뒤로 미룸 (3단계)

기능을 추가할 때도 같은 규칙을 지키세요. 특히 **자동 서식, 치환**은
반드시 `if textView.hasMarkedText() { return }` 으로 시작해야 합니다.
(프로젝트 전체 "모두 바꾸기"는 파일을 직접 바꾸고 창들이 다시 읽는 방식이라 조합 중 문제가 없습니다. 단, 바꾸는 순간 조합 중이던 창의 입력이 끊길 수 있으니 한글을 치는 도중에는 실행하지 마세요.)

---

## 11. 문제 해결

### 빌드 오류

| 증상 | 원인 / 해결 |
|------|-------------|
| `Invalid redeclaration of 'ContentView'` / `'InkwellApp'` | 템플릿이 만든 두 파일을 삭제하지 않음 (3-2) |
| `Cannot find 'ProjectStore' in scope` | 1단계 파일(예: 옛 `ContentView.swift`)이 남아 있음 → 4장 순서대로 **덮어쓰기** 했는지 확인 |
| `Type '…' does not conform to protocol 'ObservableObject'` / `missing import of defining module 'Combine'` | `@Published`·`ObservableObject` 를 쓰는 파일에 `import Combine` 이 없음. 이 프로젝트에서는 `ProjectDocument.swift`, `EditorSession.swift` 에 있어야 함 (최신 코드에는 포함됨) |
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
| 인물 이름에 색이 안 칠해짐 | 상태바 `인물` 버튼(⇧⌘H)이 켜졌는지 → 그 인물의 `본문에서 하이라이트` → 한 글자 이름이면 `한 글자 이름도 찾기` → 입력 직후엔 0.35초 기다리기 |
| 엉뚱한 단어에 색이 칠해짐 | 이름이 짧은 인물(2글자)은 다른 단어 안에서도 걸립니다. 별칭을 더 구체적으로 하거나 해당 인물의 하이라이트를 끄세요 |
| 정규식이 안 맞음 | 빨간 문법 안내 확인 → `.` 이 줄바꿈을 못 넘는지(`[\s\S]`) → 분해형 한글(일반 검색으로 확인) → 대소문자 스위치 |
| 메모 앱 보내기가 "권한이 없습니다" | 3-4b 의 Info 키·Hardened Runtime ▸ Apple Events 확인, 시스템 설정 ▸ 자동화 에서 Inkwell ▸ 메모 켜기 |
| 메모 앱 보내기 오류에 osascript 메시지가 길게 나옴 | 메시지를 그대로 알려 주세요. (AppleScript 는 실제 맥에서 실행해 보지 못한 부분입니다.) 임시 대안: 공유 시트로 보내기 |
| 메모는 만들어졌는데 폴더가 안 보임 | 메모 앱 왼쪽 목록에서 기본 계정(iCloud 또는 이 Mac) 아래 `Inkwell` 폴더를 확인 |
| 폰트가 명조가 아님 | `AppleMyungjo` 가 없는 환경 → 시스템 폰트로 대체됨. `EditorStyle.font` 에서 변경 |

### 데이터 복구

- **챕터를 실수로 삭제**: Finder 휴지통에서 `.md` 를 꺼내 `chapters/` 에 넣고, `project.json` 의 해당 권 `chapters` 배열에 `{id, title, fileName}` 항목을 추가. 내용이 낡았다면 `.inkwell/snapshots/<챕터UUID>/` 의 최신 파일을 쓰세요.
- **잘못 바꾸기(전체 바꾸기)**: 해당 챕터에서 ⇧⌘Y ▸ 바꾸기 직전 시각의 버전 선택 ▸ 복원.
- **`characters.json` / `notes.json` 이 깨짐**: 앱이 `*.broken-<시각>.json` 으로 보관해 둡니다. 내용을 고쳐 원래 이름으로 되돌리면 됩니다.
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
| ★ | 인물 색 추가·변경 | `CharacterHighlighter.swift` 의 `CharacterPalette` (순서 바꾸지 말고 뒤에 추가) |
| ★ | 하이라이트 반응 속도(0.35초) | `EditorView.swift` 의 `scheduleHighlight(delayMilliseconds: 350)` |
| ★ | 메모 앱 폴더 이름 | `NotesExporter.folderName` |
| ★ | 정규식 예시 버튼 | `SearchPanel.swift` 의 `examples` |
| ★★ | 정규식에서 `.` 이 줄바꿈도 잡게 | `TextMatcher.init` 의 options 에 `.dotMatchesLineSeparators` 추가 |
| ★★ | 인물 이름 뒤 조사까지 칠하기 | `CharacterHighlighter.findMatches` 에서 일치 범위를 조사 글자(이/가/은/는…)만큼 확장 |
| ★★★ | 메모를 덮어쓰기(중복 방지) | 보낸 메모의 id 를 기록해 두고 AppleScript 에서 `note id` 로 찾아 `set body` |
| ★★★ | 같은 챕터를 두 창에서 동시 편집 | `NSTextStorage` 를 두 `NSTextView` 가 공유하도록 구조 변경 (DESIGN.md 14-3) |
| ★★★ | 권 사이 드래그 이동 | `List` 가 섹션 간 드래그를 지원하지 않아 커스텀 드래그 앤 드롭(`draggable`/`dropDestination`) 필요 |

---

## 13. 로드맵

- [x] **1단계**: 에디터, 폴더 프로젝트, 글자 수·원고지 통계, 자동 저장, 챕터 사이드바
- [x] **2단계**: 권/부 계층, 여러 창, 하루 목표, 집중 모드, 타자기 스크롤, 전체 검색/바꾸기, 스냅샷 백업
- [x] **3단계**: 등장인물·설정 노트 패널, 본문 내 인물 하이라이트, 이름 위에 커서를 두면 노트 표시, 정규식 검색·바꾸기, 메모 앱으로 보내기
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
- 전체 바꾸기는 **항목별(체크한 것만) 바꾸기**를 지원하지 않으며, 바꾼 뒤 ⌘Z 가 되지 않습니다(이전 버전에서 복원).
- 인물 하이라이트는 단순 문자열 일치입니다. 조사·문맥을 해석하지 않으므로 다른 단어 안의 이름도 칠해집니다. 동명이인은 구분하지 못합니다.
- 인물 이름을 바꿔도 본문의 옛 이름은 자동으로 바뀌지 않습니다. (필요하면 별칭에 옛 이름을 남기거나 정규식 바꾸기를 쓰세요.)
- 메모 앱 보내기는 항상 **새 메모를 만듭니다.** 이미 보낸 메모를 갱신하지 않고, 메모 앱이 꺼져 있으면 자동으로 실행됩니다.
- 메모 앱 보내기용 AppleScript 는 실제 맥에서 실행해 보지 못했습니다. 메모 앱 버전에 따라 속성이 다를 수 있습니다.
- 인물·설정 노트는 한 창에서 고친 내용이 다른 창의 열려 있는 편집창에는 즉시 반영되지 않습니다. (패널을 다시 열면 반영)
- 집중 모드의 "현재 문단"은 줄바꿈 기준입니다. 한 문단이 매우 긴 글에서는 문장 단위가 더 낫습니다.
- 하루 목표는 "순증가량"이라 퇴고만 한 날은 0 으로 집계됩니다.
- 챕터 삭제 시 확인창이 없습니다(휴지통으로 가므로 복구 가능).
