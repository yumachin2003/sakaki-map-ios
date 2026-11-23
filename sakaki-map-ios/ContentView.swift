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
    }
}

#Preview {
    ContentView()
}
