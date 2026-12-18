//
//  ContentView.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/10/08.
//

import SwiftUI

// === アプリのメイン画面 ===
struct ContentView: View {
    @StateObject private var locationManager = LocationManager()
    @Environment(\.scenePhase) private var scenePhase

    /// ログイン中のアカウント（JSON）。未ログインのときは nil
    @AppStorage(Account.storageKey) private var accountData: Data?

    /// 保存されているアカウントを読み出す（読めないときは未ログイン扱い）
    private var account: Account? {
        accountData.flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
    }

    var body: some View {
        Group {
            if account != nil {
                MemoryMapView()
            } else {
                // 未ログインのときは、最初にアカウント新規作成の画面を全画面で出す
                RegisterView { account in
                    withAnimation(.smooth) {
                        accountData = try? JSONEncoder().encode(account)
                    }
                }
                .transition(.opacity)
            }
        }
        // オフラインで投稿した思い出を、アプリを開いたとき（前面に戻ったときも）に送る
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { sendPendingMemories() }
        }
        // アプリを開いている間にオンラインに戻ったときも送る
        .onChange(of: NetworkMonitor.shared.isOnline) { _, isOnline in
            if isOnline { sendPendingMemories() }
        }
        // ログインし直したときは、そのアカウントの送信待ちを送る
        .onChange(of: account?.id) { _, _ in
            sendPendingMemories()
        }
    }

    /// ログイン中のアカウントの、オフラインで投稿した思い出をサーバーへ送る
    private func sendPendingMemories() {
        guard let account, scenePhase == .active else { return }
        Task { await OfflinePostQueue.shared.sendPending(accountID: account.id) }
    }
}

#Preview {
    ContentView()
}
