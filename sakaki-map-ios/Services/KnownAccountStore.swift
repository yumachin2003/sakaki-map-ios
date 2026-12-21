//
//  KnownAccountStore.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/21.
//

import Foundation
import Security

/// === パスキーでログイン・新規登録したことのあるアカウントを覚えておく ===
/// 未ログインの最初の画面で「パスキーで登録」を押したときに、アカウントを持っている人が
/// 新しいアカウントを作ってしまわないよう、ログインのシートより前に「このアカウントがあります」と聞くために使う。
/// （アプリから保存済みのパスキーを調べることはできないので、アプリ側で覚えておく）
///
/// 保存先は iCloud キーチェーン（同期する設定）にして、アプリを入れ直したときや、
/// 同じ Apple アカウントのほかの端末でも残るようにする（パスキーと同じように同期される）。
/// 覚えるのはアカウントの ID と表示名だけで、パスワードやパスキーの中身は覚えない
enum KnownAccountStore {
    /// 覚えているアカウント
    struct KnownAccount: Codable, Identifiable, Equatable {
        let id: Int
        /// 表示名（まだ決めていないときは nil）
        var name: String?
        /// 最後にログイン・登録した日時（新しい順に並べるため）
        var lastUsedAt: Date
    }

    /// キーチェーンの項目の名前
    private static let service = "known-accounts"
    /// 接続先ごとに分けて覚える（サーバーが違うと、同じ ID でも別のアカウントのため）
    private static let key = ServerConfig.origin + ServerConfig.basePath

    /// 覚えているアカウント（最後に使った順）
    static var accounts: [KnownAccount] {
        // デバッグで「パスキーが無いことにする」にしているときは、はじめての人の端末と同じく何も覚えていないことにする
        guard !PasskeyDebug.simulatesNoSavedPasskey else { return [] }
        return load().sorted { $0.lastUsedAt > $1.lastUsedAt }
    }

    /// アカウントを覚える（もう覚えているときは、表示名と日時を新しくする）
    static func remember(_ account: Account) {
        var accounts = load()
        let name = account.dispName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let newName = (name?.isEmpty ?? true) ? nil : name
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            // 表示名が分からないときは、前に覚えた表示名を残す
            accounts[index].name = newName ?? accounts[index].name
            accounts[index].lastUsedAt = .now
        } else {
            accounts.append(KnownAccount(id: account.id, name: newName, lastUsedAt: .now))
        }
        save(accounts)
    }

    /// アカウントを忘れる（アカウントを削除したとき）
    static func forget(id: Int) {
        save(load().filter { $0.id != id })
    }

    /// 覚えているアカウントをすべて忘れる（この端末にパスキーが見つからなかったとき）
    static func forgetAll() {
        // デバッグで「パスキーが無いことにする」にしているときは、本当は端末にパスキーがあるので、覚えているものを消さない
        guard !PasskeyDebug.simulatesNoSavedPasskey else { return }
        save([])
    }

    // MARK: - キーチェーン

    /// 項目を探す・消すときの条件
    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            // iCloud キーチェーンで同期する
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any,
        ]
    }

    private static func load() -> [KnownAccount] {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return [] }
        return (try? JSONDecoder().decode([KnownAccount].self, from: data)) ?? []
    }

    private static func save(_ accounts: [KnownAccount]) {
        guard !accounts.isEmpty else {
            SecItemDelete(baseQuery as CFDictionary)
            return
        }
        guard let data = try? JSONEncoder().encode(accounts) else { return }

        let status = SecItemUpdate(
            baseQuery as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        guard status == errSecItemNotFound else {
            #if DEBUG
            if status != errSecSuccess { print("[KnownAccount] 保存できませんでした: \(status)") }
            #endif
            return
        }

        // まだ無いときは新しく作る（同期する項目は「この端末のみ」にできないので、最初のロック解除後から読めるようにする）
        var query = baseQuery
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let addStatus = SecItemAdd(query as CFDictionary, nil)
        #if DEBUG
        if addStatus != errSecSuccess { print("[KnownAccount] 保存できませんでした: \(addStatus)") }
        #endif
    }
}
