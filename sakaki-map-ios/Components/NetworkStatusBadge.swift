//
//  NetworkStatusBadge.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/18.
//

import SwiftUI

/// === 地図の上部に出す、通信状態の小さなガラスの表示 ===
/// オフラインのときは「オフライン」（送信待ちがあればその件数も）、
/// オンラインに戻って送信待ちを送っている間は「送信しています」を出す。どちらでもないときは何も出さない
struct NetworkStatusBadge: View {
    /// ログイン中のアカウントの、送信待ちの思い出の数
    let pendingCount: Int

    private enum Status: Equatable {
        case offline   // オフライン
        case sending   // 送信待ちを送っている
    }

    /// 今出す表示（出さないときは nil）
    private var status: Status? {
        if !NetworkMonitor.shared.isOnline { return .offline }
        if OfflinePostQueue.shared.isSending && pendingCount > 0 { return .sending }
        return nil
    }

    var body: some View {
        ZStack {
            if let status {
                label(for: status)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .accessibilityElement(children: .combine)
                    // ガラスは描画の段階で動かすとずれて見えるので、位置は動かさずフェードで出し入れする
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: status)
        .animation(.smooth(duration: 0.35), value: pendingCount)
    }

    @ViewBuilder
    private func label(for status: Status) -> some View {
        switch status {
        case .offline:
            HStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                    .foregroundStyle(.secondary)
                Text("オフライン")
                if pendingCount > 0 {
                    Text("・送信待ち \(pendingCount)件")
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
        case .sending:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("送信待ちを送信しています")
            }
        }
    }
}

#Preview {
    ZStack(alignment: .top) {
        LinearGradient(colors: [.teal, .green], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        NetworkStatusBadge(pendingCount: 2)
            .padding(.top, 8)
    }
}
