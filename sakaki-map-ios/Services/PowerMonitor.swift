//
//  PowerMonitor.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/21.
//

import Foundation
import Observation

/// === 端末が低電力モードかを見張る ===
/// 低電力モードのときは、電池を使う処理（地図の予備を描いておくなど）を控えるのに使う。
/// 低電力モードが切り替わったら didChangeNotification を送る。
/// 本物の低電力モードはアプリから切り替えられないので、Debug ビルド（CrossCheck を除く）では、
/// 設定の「デバッグ › 低電力モードにする」で低電力モードのときの動きを再現できる
@Observable
final class PowerMonitor {
    static let shared = PowerMonitor()

    /// 低電力モードが切り替わったときに送る知らせ（メインスレッドで送る）
    static let didChangeNotification = Notification.Name("PowerMonitorDidChange")

    /// 低電力モードか（デバッグで低電力モードにしているときも true）
    var isLowPowerModeEnabled: Bool {
        #if DEBUG && !CROSSCHECK
        if isSimulatingLowPower { return true }
        #endif
        return isSystemLowPowerModeEnabled
    }

    /// 端末の本物の低電力モードか
    private(set) var isSystemLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled

    #if DEBUG && !CROSSCHECK
    /// UserDefaults のキー（アプリを開き直しても低電力モードのままにして、低電力モードでの起動も試せるようにする）
    private static let simulatesLowPowerKey = "debugSimulatesLowPower"

    /// デバッグ用に、低電力モードでなくても低電力モードとして振る舞うか
    var isSimulatingLowPower = UserDefaults.standard.bool(forKey: PowerMonitor.simulatesLowPowerKey) {
        didSet {
            UserDefaults.standard.set(isSimulatingLowPower, forKey: Self.simulatesLowPowerKey)
            notifyIfChanged()
        }
    }
    #endif

    /// 前回知らせたときの低電力モード（変わったときだけ知らせる）
    @ObservationIgnored private var lastNotifiedValue: Bool?

    private init() {
        lastNotifiedValue = isLowPowerModeEnabled
        // 端末の低電力モードの切り替えは、メインスレッド以外で送られることがあるので、メインキューで受け取る。
        // 受け取る側（地図）がその場で地図を作る・外すので、Task を挟まずにメインスレッドのまま反映する
        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { @Sendable [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated { self.refresh() }
        }
    }

    /// 端末の低電力モードを読み直す
    private func refresh() {
        let enabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        if isSystemLowPowerModeEnabled != enabled {
            isSystemLowPowerModeEnabled = enabled
        }
        notifyIfChanged()
    }

    /// 低電力モード（デバッグのものも含む）が変わっていたら知らせる
    private func notifyIfChanged() {
        let value = isLowPowerModeEnabled
        guard value != lastNotifiedValue else { return }
        lastNotifiedValue = value
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        #if DEBUG
        print("[Power] 低電力モードが\(value ? "オン" : "オフ")になりました")
        #endif
    }
}
