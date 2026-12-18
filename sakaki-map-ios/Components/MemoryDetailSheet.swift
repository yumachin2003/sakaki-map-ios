//
//  MemoryDetailSheet.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/03.
//

import SwiftUI
import MapKit

/// === 選んだ思い出の詳細（一覧シートの上に重ねて出すシート）===
struct MemoryDetailSheet: View {
    let memory: Memory
    /// 現在地からのルート（現在地と一緒に表示しているときだけ。取得中・取得できないときは nil）
    let route: MKRoute?
    /// 閉じるボタンが押されたときの処理
    var onClose: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(memory.name)
                    .font(.title2.bold())
                Spacer()
                // 閉じるボタン（一覧シートのアカウントボタンと同じ円形ガラス）
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("閉じる")
            }

            // オフラインで投稿して、まだサーバーへ送れていない思い出
            if memory.isPending {
                Label("送信待ち・オンラインになると自動で送信します", systemImage: "icloud.and.arrow.up")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            // 現在地からの所要時間と距離
            if let route {
                Label("\(travelTime(of: route))・\(distance(of: route))", systemImage: "car.fill")
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal)
        .padding(.top, 20)
        // シートの背景をアプリ標準のデザイン（透明なガラス＋上端だけ透けた不透明な背景）にする
        .glassSheet()
    }

    /// 所要時間（例: 1時間5分）
    private func travelTime(of route: MKRoute) -> String {
        Duration.seconds(route.expectedTravelTime)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    /// 道のりの距離（例: 5.2 km）
    private func distance(of route: MKRoute) -> String {
        Measurement(value: route.distance, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
    }
}

#Preview {
    // 実際と同じようにシートとして出す（ルートは作れないので nil）
    Color.clear
        .sheet(isPresented: .constant(true)) {
            MemoryDetailSheet(
                memory: Memory(id: 1, name: "坂城駅", latitude: 36.4617, longitude: 138.1797),
                route: nil
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
}
