//
//  AppearanceSettingsView.swift
//  Inkwell
//
//  모양 설정 창. (앱 메뉴 ▸ 설정…  ⌘,  /  도구 막대의 "모양" 버튼)
//  바꾸는 즉시 열려 있는 모든 창에 반영되고, 자동으로 저장된다.
//

import SwiftUI
import AppKit

struct AppearanceSettingsView: View {

    @ObservedObject private var settings = AppearanceSettings.shared

    var body: some View {
        let v = settings.values

        Form {
            // 미리보기
            Section("미리보기") {
                preview
            }

            // 테마
            Section("테마") {
                HStack(spacing: 10) {
                    ForEach(ThemePreset.all) { preset in
                        themeButton(preset, selected: v.themeID == preset.id)
                    }
                }
                Text("테마는 글자색과 배경색만 바꿉니다. 아래에서 색을 직접 고르면 '직접 지정'이 됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            // 본문
            Section("본문 에디터") {
                Picker("서체", selection: $settings.values.fontFamily) {
                    Text("시스템 글꼴").tag(AppearanceValues.systemFontID)
                    Divider()
                    ForEach(fontChoices(including: v.fontFamily), id: \.self) { Text($0).tag($0) }
                }

                slider("글자 크기", value: $settings.values.fontSize, range: 10...40, step: 1, format: "%.0f pt")
                slider("줄 간격", value: $settings.values.lineHeight, range: 1.0...2.6, step: 0.05, format: "%.2f 배")
                slider("문단 간격", value: $settings.values.paragraphSpacing, range: 0...40, step: 1, format: "%.0f pt")
                slider("좌우 여백", value: $settings.values.horizontalMargin, range: 8...240, step: 4, format: "%.0f pt")

                Toggle("본문 폭 제한 (넓은 화면에서 줄이 너무 길어지지 않게)", isOn: Binding(
                    get: { settings.values.maxTextWidth > 0 },
                    set: { settings.values.maxTextWidth = $0 ? 720 : 0 }
                ))
                if v.maxTextWidth > 0 {
                    slider("최대 폭", value: $settings.values.maxTextWidth, range: 360...1400, step: 20, format: "%.0f pt")
                }
            }

            // 색
            Section("색") {
                colorRow("글자색", hex: $settings.values.textColorHex, system: Color(nsColor: .textColor))
                colorRow("배경색", hex: $settings.values.backgroundHex, system: Color(nsColor: .textBackgroundColor))
            }

            // 노트 편집기
            Section("설정 노트 편집기") {
                slider("글자 크기", value: $settings.values.noteFontSize, range: 10...26, step: 1, format: "%.0f pt")
                Toggle("본문과 같은 서체 사용", isOn: $settings.values.noteUsesEditorFont)
                if !v.noteUsesEditorFont {
                    Picker("서체", selection: $settings.values.noteFontFamily) {
                        Text("시스템 글꼴").tag(AppearanceValues.systemFontID)
                        Divider()
                        ForEach(fontChoices(including: v.noteFontFamily), id: \.self) { Text($0).tag($0) }
                    }
                }
                Text("노트 편집기도 위의 글자색·배경색 테마를 따릅니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Button("모든 모양 설정을 기본값으로", role: .destructive) { settings.resetAll() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 700)
    }

    // MARK: 조각

    private var preview: some View {
        let v = settings.values
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = CGFloat(v.lineHeight)

        return ScrollView {
            Text("비가 그친 새벽, 그는 젖은 골목을 천천히 걸었다.\n“이제 와서 무슨 말을 하겠어.” 낮게 중얼거린 목소리가 담장에 부딪혀 돌아왔다.")
                .font(Font(v.editorFont as CTFont))
                .lineSpacing(max(0, CGFloat(v.fontSize) * CGFloat(v.lineHeight - 1)))
                .foregroundStyle(Color(nsColor: v.resolvedTextColor))
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 96)
        .background(Color(nsColor: v.customBackground ?? .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
    }

    private func themeButton(_ preset: ThemePreset, selected: Bool) -> some View {
        Button { settings.apply(preset) } label: {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(preset.backgroundHex.map { Color(hex: $0) } ?? Color(nsColor: .textBackgroundColor))
                    Text("가")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(preset.textHex.map { Color(hex: $0) } ?? Color(nsColor: .textColor))
                }
                .frame(width: 52, height: 38)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: selected ? 2.5 : 1))
                Text(preset.name).font(.caption)
            }
        }
        .buttonStyle(.plain)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: String) -> some View {
        HStack {
            Text(title).frame(width: 80, alignment: .leading)
            Slider(value: value, in: range, step: step)
            Text(String(format: format, value.wrappedValue))
                .monospacedDigit()
                .frame(width: 70, alignment: .trailing)
        }
    }

    /// 색 한 줄: [시스템 색 사용] 스위치 + 색상 선택기.
    private func colorRow(_ title: String, hex: Binding<String?>, system: Color) -> some View {
        HStack {
            Text(title).frame(width: 80, alignment: .leading)
            Toggle("시스템 색", isOn: Binding(
                get: { hex.wrappedValue == nil },
                set: { useSystem in
                    hex.wrappedValue = useSystem ? nil : system.hexString
                    settings.values.themeID = useSystem && settings.values.textColorHex == nil && settings.values.backgroundHex == nil ? "system" : "custom"
                }
            ))
            Spacer()
            if let current = hex.wrappedValue {
                ColorPicker("", selection: Binding(
                    get: { Color(hex: current) },
                    set: { hex.wrappedValue = $0.hexString; settings.values.themeID = "custom" }
                ), supportsOpacity: false)
                .labelsHidden()
            }
        }
    }

    /// 서체 선택 목록: 설치된 모든 패밀리. 저장된 값이 목록에 없더라도(다른 컴퓨터에서 옮겨 온 설정 등) 선택이 비지 않게 포함한다.
    private func fontChoices(including current: String) -> [String] {
        var list = AppearanceSettings.installedFamilies
        if current != AppearanceValues.systemFontID, !list.contains(current) { list.insert(current, at: 0) }
        return list
    }
}
