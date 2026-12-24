//
//  ProjectSettingsView.swift
//  Inkwell
//
//  프로젝트 설정 시트: 작품 제목, 하루 목표 글자 수, 하루 시작 시각.
//
//  "하루 시작 시각"이란?
//   새벽까지 글을 쓰는 사람을 위한 설정이다. 예를 들어 4시로 두면
//   12/24 새벽 2시에 쓴 글은 12/23 의 집필량으로 집계된다. (연속 달성일 계산도 이 기준을 따른다.)
//

import SwiftUI

struct ProjectSettingsView: View {

    @EnvironmentObject var session: EditorSession
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var dailyGoal = 3000
    @State private var dayStartHour = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("프로젝트 설정").font(.title2.bold())

            Form {
                TextField("작품 제목", text: $title)

                HStack {
                    TextField("하루 목표 (글자)", value: $dailyGoal, format: .number)
                    Stepper("", value: $dailyGoal, in: 0...100_000, step: 100)
                        .labelsHidden()
                }

                Picker("하루 시작 시각", selection: $dayStartHour) {
                    ForEach(0..<13) { hour in
                        Text(String(format: "%02d:00", hour)).tag(hour)
                    }
                }
            }

            Text("목표를 0 으로 두면 진행 바 없이 오늘 쓴 글자 수만 표시합니다.\n하루 시작 시각 이전에 쓴 글은 '전날'의 집필량으로 집계됩니다.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("취소", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("저장") {
                    session.updateSettings(title: title, dailyGoal: dailyGoal, dayStartHour: dayStartHour)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            // 현재 설정값으로 입력칸을 채운다.
            if let meta = session.document?.meta {
                title = meta.title
                dailyGoal = meta.dailyGoal
                dayStartHour = meta.dayStartHour
            }
        }
    }
}
