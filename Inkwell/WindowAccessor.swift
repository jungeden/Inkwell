//
//  WindowAccessor.swift
//  Inkwell
//
//  SwiftUI 뷰가 "자신이 들어 있는 NSWindow" 를 알아내기 위한 보이지 않는 보조 뷰.
//
//  왜 필요한가?
//   - 다른 창에서 열려 있는 챕터를 고르면 그 창을 앞으로 가져와야 한다. (makeKeyAndOrderFront)
//   - 창이 닫히기 직전에 저장하려면 창의 "닫힘" 알림을 받아야 한다.
//  SwiftUI 는 NSWindow 를 직접 노출하지 않아서, 뷰 계층에 NSView 를 하나 끼워 넣고
//  그 뷰의 `window` 프로퍼티를 읽는 방법을 쓴다.
//

import SwiftUI
import AppKit

struct WindowAccessor: NSViewRepresentable {

    /// 창을 찾으면(또는 바뀌면) 호출된다.
    var onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        // 뷰가 아직 창에 붙기 전일 수 있으므로 다음 런루프에서 읽는다.
        DispatchQueue.main.async { onWindow(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { onWindow(nsView.window) }
    }
}
