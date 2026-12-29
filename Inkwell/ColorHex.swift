//
//  ColorHex.swift
//  Inkwell
//
//  색을 "RRGGBB" 16진 문자열로 저장·복원하는 작은 도우미.
//  설정 파일(UserDefaults, relations.json)에는 색을 문자열로 저장해 사람이 읽고 고칠 수 있게 한다.
//

import SwiftUI
import AppKit

extension NSColor {

    /// "RRGGBB" 또는 "#RRGGBB". 형식이 틀리면 nil.
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                  green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255,
                  alpha: 1)
    }

    /// "RRGGBB" (투명도는 버린다).
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        func byte(_ v: CGFloat) -> Int { max(0, min(255, Int((v * 255).rounded()))) }
        return String(format: "%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }
}

extension Color {

    init(hex: String, fallback: Color = .gray) {
        if let ns = NSColor(hex: hex) { self = Color(nsColor: ns) } else { self = fallback }
    }

    var hexString: String { NSColor(self).hexString }
}
