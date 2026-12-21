//
//  DebugSettingsSheet.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/21.
//

import SwiftUI

#if DEBUG && !CROSSCHECK
/// === デバッグ用の設定のシート ===
/// 未ログインの最初の画面（RegisterView）の右上のボタンから開く。
/// ログイン中は、アカウントのカードの「デバッグ」から同じ設定を切り替えられる
struct DebugSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable private var network = NetworkMonitor.shared
    @Bindable private var power = PowerMonitor.shared
    @Bindable private var passkey = PasskeyDebug.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $network.isSimulatingOffline) {
                        Label {
                            Text("オフラインにする")
                            Text("通信できる状態でも、オフラインのときと同じように動かします")
                        } icon: {
                            Image(systemName: "wifi.slash")
                        }
                    }
                    Toggle(isOn: $power.isSimulatingLowPower) {
                        Label {
                            Text("低電力モードにする")
                            Text("低電力モードでなくても、低電力モードのときと同じように動かします（地図を1枚だけ描く）")
                        } icon: {
                            Image(systemName: "battery.25percent")
                        }
                    }
                    Toggle(isOn: $passkey.isSimulatingNoSavedPasskey) {
                        Label {
                            Text("パスキーが無いことにする")
                            Text("この端末にパスキーが保存されていても、はじめての人の端末と同じように動かします")
                        } icon: {
                            Image(systemName: "person.badge.key.fill")
                        }
                    }
                } footer: {
                    Text("「パスキーが無いことにする」がオンでも、新規登録や「ほかのデバイスでログイン」は本当に行います。")
                }
            }
            .navigationTitle("デバッグ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    DebugSettingsSheet()
}
#endif
