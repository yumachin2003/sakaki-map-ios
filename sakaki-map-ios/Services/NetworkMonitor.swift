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
/// @Observable なので、画面の body などで isOnline を読むと、変わったときに描き直される。
/// Debug ビルド（CrossCheck を除く）では、設定の「デバッグ › オフラインにする」でオフラインを再現できる
@Observable
final class NetworkMonitor {
    static let shared = NetworkMonitor()

    /// インターネットにつながる経路があるか（デバッグでオフラインにしているときは false）
    var isOnline: Bool {
        #if DEBUG && !CROSSCHECK
        if isSimulatingOffline { return false }
        #endif
        return hasConnection
    }

    /// 実際の通信経路があるか。
    /// 最初の通知が届くまではあるとみなす（オフラインと決めつけて投稿を保留しないように）
    private(set) var hasConnection = true

    #if DEBUG && !CROSSCHECK
    /// UserDefaults のキー（アプリを開き直してもオフラインのままにして、オフラインでの起動も試せるようにする）
    private static let simulatesOfflineKey = "debugSimulatesOffline"

    /// デバッグ用に、通信できる状態でもオフラインとして振る舞うか
    var isSimulatingOffline = UserDefaults.standard.bool(forKey: NetworkMonitor.simulatesOfflineKey) {
        didSet {
            UserDefaults.standard.set(isSimulatingOffline, forKey: Self.simulatesOfflineKey)
        }
    }
    #endif

    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        // メインキューで受け取り、そのまま画面の状態として使えるようにする
        monitor.pathUpdateHandler = { @Sendable [weak self] path in
            guard let self else { return }
            let hasConnection = path.status == .satisfied
            Task { @MainActor in self.update(hasConnection: hasConnection) }
        }
        monitor.start(queue: .main)
    }

    /** デバッグでオフラインにしているときは、通信せずにオフラインのときと同じエラーを投げる。
        サーバーとやり取りする処理の最初に呼ぶ（Debug 以外のビルドでは何もしない） */
    func throwIfSimulatingOffline() throws {
        #if DEBUG && !CROSSCHECK
        if isSimulatingOffline { throw URLError(.notConnectedToInternet) }
        #endif
    }

    /// 通信経路の変化を反映する（変わったときだけ書き換え、見ている画面を無駄に描き直さない）
    private func update(hasConnection: Bool) {
        guard self.hasConnection != hasConnection else { return }
        self.hasConnection = hasConnection
        #if DEBUG
        print("[Network] \(hasConnection ? "オンライン" : "オフライン")になりました")
        #endif
    }
}
