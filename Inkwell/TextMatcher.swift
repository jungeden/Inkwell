//
//  TextMatcher.swift
//  Inkwell
//
//  "무엇을 어떻게 찾을까"를 한 덩어리로 묶은 검색기. 일반 글자 검색과 정규식 검색을 같은 모양으로 다룬다.
//  검색 패널, 모두 바꾸기, (인물 이름 찾기) 가 모두 이 타입 하나를 거친다.
//
//  ── 일반 검색 (정규식 끔) ─────────────────────────────────────────────
//   NSString 기본 비교를 쓴다. 한글이 조합형(NFC)이든 분해형(NFD)이든 같은 글자로 취급된다.
//   맥에서 복사해 온 글자가 분해형인 경우가 있어서 소설 원고에서는 이 성질이 중요하다.
//
//  ── 정규식 검색 (정규식 켬) ───────────────────────────────────────────
//   NSRegularExpression(ICU 정규식)을 쓴다.
//   - `^` `$` 는 "문단(줄)의 시작/끝" 이다. (.anchorsMatchLines 옵션)
//   - `.` 은 줄바꿈을 제외한 아무 글자다. 줄바꿈까지 넘나들려면 `[\s\S]` 를 쓴다.
//   - 바꿀 내용에서 `$1`, `$2` 는 괄호로 묶은 부분(캡처 그룹)을 가리킨다. `\$` 는 글자 그대로의 $.
//   - 바꿀 내용에 `\n`(줄바꿈), `\t`(탭) 을 쓸 수 있다. (아래 expandTemplate 가 변환한다.)
//   - 정규식은 글자를 UTF-16 단위로 그대로 비교한다. 분해형(NFD) 한글은 조합형으로 쓴 패턴과 안 맞을 수 있다.
//     (일반 검색은 이 문제가 없다. 정규식이 안 맞는 것 같으면 일반 검색으로 한 번 확인해 보자.)
//
//  길이가 0인 일치(예: `^(?=\S)` = "공백이 아닌 글자로 시작하는 문단의 맨 앞 위치")도 정상적인 일치로 센다.
//  이런 일치는 "그 자리에 글자를 끼워 넣는" 바꾸기에 쓸 수 있다. (예: 문단 들여쓰기)
//

import Foundation

nonisolated struct TextMatcher {

    // MARK: 입력

    let pattern: String
    let ignoreCase: Bool
    let useRegex: Bool

    /// 정규식을 컴파일하다가 실패했을 때의 설명. 정상이면 nil.
    private(set) var errorMessage: String?

    /// 컴파일된 정규식. 일반 검색이거나 오류가 있으면 nil.
    private let regex: NSRegularExpression?

    // MARK: 결과 타입

    /// 일치 한 건: 위치와, "바꾸면 이렇게 된다"는 미리보기 문자열.
    struct Match {
        let range: NSRange
        let replacement: String
    }

    struct FindResult {
        var matches: [Match]
        /// `limit` 때문에 중간에 멈췄는가. (멈췄다는 건 더 많은 일치가 남아 있다는 뜻)
        var reachedLimit: Bool
    }

    // MARK: 초기화

    init(pattern: String, ignoreCase: Bool, useRegex: Bool) {
        self.pattern = pattern
        self.ignoreCase = ignoreCase
        self.useRegex = useRegex

        var compiled: NSRegularExpression?
        var message: String?

        if useRegex, !pattern.isEmpty {
            var options: NSRegularExpression.Options = [.anchorsMatchLines]
            if ignoreCase { options.insert(.caseInsensitive) }
            do {
                compiled = try NSRegularExpression(pattern: pattern, options: options)
            } catch {
                message = "정규식 문법이 올바르지 않습니다. (\(error.localizedDescription))"
            }
        }

        self.regex = compiled
        self.errorMessage = message
    }

    /// 검색할 준비가 되었는가. (패턴이 비어 있지 않고, 정규식이면 문법 오류가 없을 때)
    var isReady: Bool {
        !pattern.isEmpty && errorMessage == nil
    }

    // MARK: 찾기

    /// `text` 에서 일치하는 곳을 앞에서부터 최대 `limit` 건 찾는다.
    /// - Parameter replacement: 바꿀 내용. 일치마다 "바뀐 결과"를 함께 계산해 미리보기에 쓴다.
    func find(in text: String, replacement: String, limit: Int = Int.max) -> FindResult {
        guard isReady, limit > 0 else { return FindResult(matches: [], reachedLimit: false) }

        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)

        var matches: [Match] = []
        var reached = false

        if let regex {
            let template = TextMatcher.expandTemplate(replacement)

            // enumerateMatches 는 길이 0 일치도 알아서 한 글자씩 전진시키며 무한 반복을 막아 준다.
            regex.enumerateMatches(in: text, options: [], range: full) { result, _, stop in
                guard let result else { return }
                if matches.count >= limit {
                    reached = true
                    stop.pointee = true
                    return
                }
                let replaced = regex.replacementString(for: result, in: text, offset: 0, template: template)
                matches.append(Match(range: result.range, replacement: replaced))
            }
        } else {
            let options: NSString.CompareOptions = ignoreCase ? [.caseInsensitive] : []
            var searchRange = full

            while searchRange.length > 0 {
                let r = ns.range(of: pattern, options: options, range: searchRange)
                if r.location == NSNotFound || r.length == 0 { break }

                if matches.count >= limit {
                    reached = true
                    break
                }
                matches.append(Match(range: r, replacement: replacement))

                let next = NSMaxRange(r)
                searchRange = NSRange(location: next, length: ns.length - next)
            }
        }

        return FindResult(matches: matches, reachedLimit: reached)
    }

    /// 일치하는 곳의 "개수만" 센다. (결과 목록을 만들 필요가 없을 때 — 더 빠르고 메모리도 적게 쓴다.)
    func count(in text: String) -> Int {
        guard isReady else { return 0 }

        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)

        if let regex {
            return regex.numberOfMatches(in: text, options: [], range: full)
        }

        let options: NSString.CompareOptions = ignoreCase ? [.caseInsensitive] : []
        var count = 0
        var searchRange = full
        while searchRange.length > 0 {
            let r = ns.range(of: pattern, options: options, range: searchRange)
            if r.location == NSNotFound || r.length == 0 { break }
            count += 1
            let next = NSMaxRange(r)
            searchRange = NSRange(location: next, length: ns.length - next)
        }
        return count
    }

    // MARK: 바꾸기

    /// 일치하는 모든 곳을 `replacement` 로 바꾼 새 문자열.
    func replaced(in text: String, with replacement: String) -> String {
        guard isReady else { return text }

        if let regex {
            let full = NSRange(location: 0, length: (text as NSString).length)
            return regex.stringByReplacingMatches(in: text,
                                                  options: [],
                                                  range: full,
                                                  withTemplate: TextMatcher.expandTemplate(replacement))
        }

        let options: NSString.CompareOptions = ignoreCase ? [.caseInsensitive] : []
        return text.replacingOccurrences(of: pattern, with: replacement, options: options)
    }

    // MARK: 바꿀 내용(템플릿) 변환

    /// 사용자가 입력한 "바꿀 내용"을 NSRegularExpression 템플릿으로 바꾼다.
    ///
    /// NSRegularExpression 의 템플릿에서 역슬래시는 "다음 글자를 그대로 쓰라"는 뜻이라
    /// `\n` 이 줄바꿈이 아니라 글자 'n' 이 되어 버린다. 소설 원고를 다듬을 때는 줄바꿈·탭을 넣을 일이 많으므로
    /// `\n` → 실제 줄바꿈, `\t` → 실제 탭으로 먼저 바꿔 준다.
    /// 그 밖의 `\$`, `\\` 는 템플릿 규칙에 맡기려고 그대로 둔다.
    static func expandTemplate(_ replacement: String) -> String {
        var output = ""
        var iterator = replacement.makeIterator()

        while let ch = iterator.next() {
            guard ch == "\\" else {
                output.append(ch)
                continue
            }
            // 역슬래시 뒤의 글자를 하나 더 읽어서 판단한다.
            guard let next = iterator.next() else {
                output.append(ch)            // 문자열이 역슬래시로 끝남: 그대로 둔다.
                break
            }
            switch next {
            case "n": output.append("\n")
            case "t": output.append("\t")
            default:
                output.append(ch)
                output.append(next)
            }
        }
        return output
    }
}
