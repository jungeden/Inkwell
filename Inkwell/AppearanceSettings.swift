//
//  AppearanceSettings.swift
//  Inkwell
//
//  모양 설정: 서체 · 크기 · 줄 간격 · 여백 · 글자색 · 배경색 · 테마 프리셋.
//  설정 창(⌘,)에서 바꾸면 즉시 모든 창의 본문 에디터와 설정 노트 편집기에 반영되고,
//  UserDefaults 에 JSON 으로 저장되어 다음 실행 때 그대로 복원된다.
//
//  구성
//   AppearanceValues     설정 값 묶음 (순수 값 타입 — 에디터 코드가 이 값을 인자로 받는다)
//   ThemePreset          테마 프리셋 5종 (시스템 / 종이 / 세피아 / 밤 / 잉크)
//   AppearanceSettings   값을 보관·저장하는 공유 객체 (SwiftUI 가 관찰)
//   NoteTheme            설정 노트 편집기가 쓰는 값만 뽑은 것
//

import SwiftUI
import AppKit
import Combine

// MARK: - 테마 프리셋

struct ThemePreset: Identifiable, Equatable {
    let id: String
    let name: String
    /// nil 이면 시스템(다크/라이트 자동) 색을 쓴다.
    let textHex: String?
    let backgroundHex: String?

    static let all: [ThemePreset] = [
        ThemePreset(id: "system", name: "시스템", textHex: nil, backgroundHex: nil),
        ThemePreset(id: "paper",  name: "종이",   textHex: "2B2B2B", backgroundHex: "FFFFFF"),
        ThemePreset(id: "sepia",  name: "세피아", textHex: "433422", backgroundHex: "F4ECD8"),
        ThemePreset(id: "night",  name: "밤",     textHex: "D4D4D4", backgroundHex: "1E1E1E"),
        ThemePreset(id: "ink",    name: "잉크",   textHex: "E6E1D6", backgroundHex: "14181F")
    ]
}

// MARK: - 값

struct AppearanceValues: Codable, Equatable {

    /// 현재 테마. 프리셋 id 이거나, 색을 직접 고르면 "custom".
    var themeID = "system"

    /// 본문 서체(패밀리 이름). 아래 `systemFontID` 면 시스템 글꼴.
    var fontFamily = "AppleMyungjo"
    var fontSize = 17.0
    /// 줄 간격 배수 (1.0 = 글꼴 기본).
    var lineHeight = 1.5
    /// 문단 사이 추가 간격(pt).
    var paragraphSpacing = 10.0
    /// 좌우 여백(pt).
    var horizontalMargin = 48.0
    /// 본문 최대 폭(pt). 0 이면 창 폭 전체. 넓은 화면에서 줄이 너무 길어지는 걸 막는다.
    var maxTextWidth = 0.0

    /// nil 이면 시스템 색. ("RRGGBB")
    var textColorHex: String?
    var backgroundHex: String?

    /// 설정 노트 편집기·미리보기의 글자 크기. 서체는 본문과 같게 쓸 수도, 따로 고를 수도 있다.
    var noteFontSize = 13.0
    var noteUsesEditorFont = false
    var noteFontFamily = AppearanceValues.systemFontID

    static let systemFontID = "__system__"

    init() {}

    // 나중에 항목을 추가해도 옛 저장값을 읽을 수 있도록 하나씩 decodeIfPresent 로 읽는다.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var d = AppearanceValues()
        d.themeID = try c.decodeIfPresent(String.self, forKey: .themeID) ?? d.themeID
        d.fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily) ?? d.fontFamily
        d.fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? d.fontSize
        d.lineHeight = try c.decodeIfPresent(Double.self, forKey: .lineHeight) ?? d.lineHeight
        d.paragraphSpacing = try c.decodeIfPresent(Double.self, forKey: .paragraphSpacing) ?? d.paragraphSpacing
        d.horizontalMargin = try c.decodeIfPresent(Double.self, forKey: .horizontalMargin) ?? d.horizontalMargin
        d.maxTextWidth = try c.decodeIfPresent(Double.self, forKey: .maxTextWidth) ?? d.maxTextWidth
        d.textColorHex = try c.decodeIfPresent(String.self, forKey: .textColorHex)
        d.backgroundHex = try c.decodeIfPresent(String.self, forKey: .backgroundHex)
        d.noteFontSize = try c.decodeIfPresent(Double.self, forKey: .noteFontSize) ?? d.noteFontSize
        d.noteUsesEditorFont = try c.decodeIfPresent(Bool.self, forKey: .noteUsesEditorFont) ?? d.noteUsesEditorFont
        d.noteFontFamily = try c.decodeIfPresent(String.self, forKey: .noteFontFamily) ?? d.noteFontFamily
        self = d
    }

    // MARK: 파생 값 (AppKit 객체)

    /// 사용자가 고른 글자색. 없으면 nil.
    var customTextColor: NSColor? { textColorHex.flatMap { NSColor(hex: $0) } }
    var customBackground: NSColor? { backgroundHex.flatMap { NSColor(hex: $0) } }

    /// 실제로 쓸 글자색 (고르지 않았으면 시스템 글자색).
    var resolvedTextColor: NSColor { customTextColor ?? .textColor }

    static func makeFont(family: String, size: CGFloat) -> NSFont {
        if family == systemFontID { return .systemFont(ofSize: size) }
        if let f = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) { return f }
        return NSFont(name: family, size: size) ?? .systemFont(ofSize: size)
    }

    var editorFont: NSFont { Self.makeFont(family: fontFamily, size: CGFloat(fontSize)) }

    var noteTheme: NoteTheme {
        NoteTheme(fontFamily: noteUsesEditorFont ? fontFamily : noteFontFamily,
                  fontSize: CGFloat(noteFontSize),
                  textColor: customTextColor,
                  background: customBackground)
    }
}

/// 설정 노트 편집기·미리보기가 쓰는 값. (Equatable: 바뀐 순간만 다시 그리려고)
struct NoteTheme: Equatable {
    var fontFamily: String
    var fontSize: CGFloat
    var textColor: NSColor?
    var background: NSColor?

    static let standard = NoteTheme(fontFamily: AppearanceValues.systemFontID, fontSize: 13, textColor: nil, background: nil)

    var font: NSFont { AppearanceValues.makeFont(family: fontFamily, size: fontSize) }
    var baseColor: NSColor { textColor ?? .labelColor }
    /// 기호처럼 흐리게 보일 색.
    var dimColor: NSColor { textColor?.withAlphaComponent(0.4) ?? .tertiaryLabelColor }
    var secondaryColor: NSColor { textColor?.withAlphaComponent(0.65) ?? .secondaryLabelColor }
}

// MARK: - 공유 객체

/// 일부러 @MainActor 와 @Published 를 쓰지 않았다. (Xcode 버전에 따라 "ObservableObject 를 따르지 않음" 오류의 원인이 되었다.)
/// 대신 `objectWillChange` 를 직접 만들어 값이 바뀌기 직전에 알린다. 설정은 항상 메인 스레드(UI)에서만 바꾼다.
final class AppearanceSettings: ObservableObject {

    let objectWillChange = ObservableObjectPublisher()

    static let shared = AppearanceSettings()

    private let storageKey = "inkwell.appearance.v1"

    var values: AppearanceValues {
        willSet { objectWillChange.send() }
        didSet { if values != oldValue { save() } }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(AppearanceValues.self, from: data) {
            values = decoded
        } else {
            values = AppearanceValues()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(values) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// 프리셋을 적용한다. (서체·크기 등은 그대로 두고 색만 바꾼다.)
    func apply(_ preset: ThemePreset) {
        values.themeID = preset.id
        values.textColorHex = preset.textHex
        values.backgroundHex = preset.backgroundHex
    }

    func resetAll() { values = AppearanceValues() }

    /// 설치된 서체 패밀리 목록 (설정 창의 선택 목록용).
    static var installedFamilies: [String] {
        NSFontManager.shared.availableFontFamilies.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
