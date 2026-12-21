//
//  PasskeyDebug.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/21.
//

import Foundation
import Observation

/// === パスキーまわりのデバッグ用の設定 ===
/// 手元の端末にパスキーが保存されていても、はじめての人（パスキーが無い端末）と同じ動きを試せるようにする。
/// Debug ビルド（CrossCheck を除く）の「デバッグ › パスキーが無いことにする」で切り替える
@Observable
final class PasskeyDebug {
    static let shared = PasskeyDebug()

    /// UserDefaults のキー（アプリを開き直しても、パスキーが無いことにしたままにする）
    private static let simulatesNoSavedPasskeyKey = "debugSimulatesNoSavedPasskey"

    #if DEBUG && !CROSSCHECK
    /// デバッグ用に、この端末にパスキーが保存されていても、無いものとして振る舞うか。
    /// オンのときは、保存済みのパスキーを調べても見つからず、覚えているアカウントも無いことにする
    /// （新規登録や「ほかのデバイスでログイン」は、本当に行う）
    var isSimulatingNoSavedPasskey = UserDefaults.standard.bool(forKey: PasskeyDebug.simulatesNoSavedPasskeyKey) {
        didSet {
            UserDefaults.standard.set(isSimulatingNoSavedPasskey, forKey: Self.simulatesNoSavedPasskeyKey)
        }
    }
    #endif

    /// パスキーが無いことにしているか（Release ビルドでは常に false）
    static var simulatesNoSavedPasskey: Bool {
        #if DEBUG && !CROSSCHECK
        shared.isSimulatingNoSavedPasskey
        #else
        false
        #endif
    }
}
