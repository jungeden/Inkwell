//
//  TextStats.swift
//  Inkwell
//
//  글자 수 / 원고지 매수 계산.
//
//  집계 규칙 (한국어 집필 관행에 맞춤)
//   - "공백 포함" : 줄바꿈을 제외한 모든 글자 (띄어쓰기·탭은 포함)
//   - "공백 제외" : 띄어쓰기·탭·줄바꿈을 모두 제외한 글자
//   - "원고지 매수": 공백 포함 글자 수 ÷ 200  (200자 원고지 기준의 근사값)
//                   실제 원고지는 문단 끝의 빈 칸까지 세므로 약간 다를 수 있다.
//
//  Swift 의 `Character` 는 "사용자가 보는 글자 한 개"(grapheme cluster)다.
//  그래서 한글 "한", 이모지, 결합 문자열도 1글자로 올바르게 센다.
//  (UTF-16 길이인 NSString.length 를 쓰면 이모지 등에서 값이 달라진다.)
//

import Foundation

nonisolated struct TextStats: Equatable {

    /// 공백 포함 글자 수 (줄바꿈 제외).
    var charsWithSpaces: Int = 0

    /// 공백 제외 글자 수.
    var charsWithoutSpaces: Int = 0

    /// 200자 원고지 기준 매수.
    var manuscriptPages: Double {
        Double(charsWithSpaces) / 200.0
    }

    /// 빈 텍스트의 통계.
    static let empty = TextStats()

    init() {}

    /// 텍스트를 한 번만 훑으면서 두 가지 값을 동시에 센다. (시간 복잡도 O(n))
    /// 챕터 1~2만 자 정도면 입력할 때마다 계산해도 체감 지연이 없다.
    init(_ text: String) {
        var withSpaces = 0
        var withoutSpaces = 0

        for ch in text {
            // 줄바꿈("\n", "\r\n" 등)은 어느 쪽에도 세지 않는다.
            if ch.isNewline { continue }

            withSpaces += 1
            // isWhitespace: 스페이스, 탭, 전각 공백 등
            if !ch.isWhitespace { withoutSpaces += 1 }
        }

        self.charsWithSpaces = withSpaces
        self.charsWithoutSpaces = withoutSpaces
    }
}
