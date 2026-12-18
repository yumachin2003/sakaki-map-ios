//
//  NetworkMonitor.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/18.
//

import Foundation
import Network
import Observation

/// === 端末がオンラインかオフラインかを見張る ===
/// NWPathMonitor で通信経路（Wi-Fi・モバイル通信など）の変化を受け取り、isOnline に反映する。
/// @Observable なので、画面の body などで isOnline を読むと、変わったときに描き直される
@Observable
final class NetworkMonitor {
    static let shared = NetworkMonitor()

    /// インターネットにつながる経路があるか。
    /// 最初の通知が届くまではオンラインとみなす（オフラインと決めつけて投稿を保留しないように）
    private(set) var isOnline = true

    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        // メインキューで受け取り、そのまま画面の状態として使えるようにする
        monitor.pathUpdateHandler = { @Sendable [weak self] path in
            guard let self else { return }
            let isOnline = path.status == .satisfied
            Task { @MainActor in self.update(isOnline: isOnline) }
        }
        monitor.start(queue: .main)
    }

    /// 通信経路の変化を反映する（変わったときだけ書き換え、見ている画面を無駄に描き直さない）
    private func update(isOnline: Bool) {
        guard self.isOnline != isOnline else { return }
        self.isOnline = isOnline
        #if DEBUG
        print("[Network] \(isOnline ? "オンライン" : "オフライン")になりました")
        #endif
    }
}
