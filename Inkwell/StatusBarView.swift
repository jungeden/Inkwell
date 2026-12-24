//
//  StatusBarView.swift
//  Inkwell
//
//  에디터 아래에 항상 떠 있는 상태바.
//  현재 챕터의 글자 수 / 공백 제외 / 원고지 매수 / 전체 합계 / 저장 상태를 보여 준다.
//

import SwiftUI

struct StatusBarView: View {

    @EnvironmentObject var store: ProjectStore

    var body: some View {
        HStack(spacing: 18) {

            // --- 현재 챕터 통계 ---
            Text("공백 포함 \(store.currentStats.charsWithSpaces.formatted())자")
            Text("공백 제외 \(store.currentStats.charsWithoutSpaces.formatted())자")
            Text("원고지 \(String(format: "%.1f", store.currentStats.manuscriptPages))매")

            Divider().frame(height: 12)

            // --- 전체 원고 합계 ---
            Text("전체 \(store.totalCharCount.formatted())자")
                .foregroundStyle(.secondary)

            Spacer()

            // --- 저장 상태 ---
            saveIndicator
        }
        .font(.callout)
        .monospacedDigit()        // 숫자 폭을 고정해서 글자 수가 바뀔 때 레이아웃이 흔들리지 않게 한다.
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.bar)
    }

    /// 저장 상태 표시 (저장됨 / 편집 중 / 저장 실패).
    @ViewBuilder
    private var saveIndicator: some View {
        switch store.saveState {
        case .saved:
            Label("저장됨", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        case .unsaved:
            Label("편집 중…", systemImage: "pencil")
                .foregroundStyle(.orange)
        case .failed:
            Label("저장 실패", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
    }
}
