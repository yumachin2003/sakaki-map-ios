//
//  MemoryDraftStore.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/23.
//

import Foundation
import CoreLocation

/// 投稿前の思い出の下書き（端末にだけ保存する）
struct MemoryDraft: Codable, Identifiable, Equatable {
    var id = UUID()
    /// 下書きを作ったアカウント（ほかのアカウントでログインしたときは出さない）
    let accountID: Int
    var name: String
    var detail: String
    /// ピンの位置（地図を一度も動かしていないときは nil）
    var latitude: Double?
    var longitude: Double?
    /// 最後に保存した日時（一覧は新しい順に並べる）
    var updatedAt: Date
    /// 付けた画像（MemoryImageStore のファイル名）。画像の機能より前の下書きには無いので、省略できるようにしている
    var imageFiles: [String]? = nil

    /// 付けた画像（無いときは空）
    var images: [String] { imageFiles ?? [] }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// 下書きの保存先（UserDefaults に JSON で保存する。@AppStorage(storageKey) で読み書きする）
enum MemoryDraftStore {
    /// UserDefaults（@AppStorage）のキー
    static let storageKey = "memoryDrafts"

    /// 保存されている下書き（読めないときは空）
    static func decode(_ data: Data?) -> [MemoryDraft] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([MemoryDraft].self, from: data)) ?? []
    }

    /// 保存する形にする
    static func encode(_ drafts: [MemoryDraft]) -> Data? {
        try? JSONEncoder().encode(drafts)
    }
}

extension Error {
    /// 通信できない（オフライン・圏外・サーバーに届かない）ことによる失敗か
    var isOffline: Bool {
        guard let urlError = self as? URLError else { return false }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut,
             .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
             .dataNotAllowed, .internationalRoamingOff:
            return true
        default:
            return false
        }
    }

    /** 画面に出すエラーの文。通信できないときは、分かりやすい文にする
        （デバッグでオフラインにしたときのエラーは説明文を持たず「NSURLErrorDomain -1009」のように出てしまうため） */
    var userMessage: String {
        if isOffline {
            return "通信できませんでした。インターネットにつながっているか確かめて、もう一度お試しください。"
        }
        return localizedDescription
    }
}
