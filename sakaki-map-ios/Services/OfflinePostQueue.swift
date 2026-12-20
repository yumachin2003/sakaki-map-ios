//
//  OfflinePostQueue.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/18.
//

import Foundation
import CoreLocation
import Observation

/// オフラインのときに投稿して、まだサーバーへ送れていない思い出（端末にだけ保存する）
struct PendingMemory: Codable, Identifiable, Equatable {
    var id = UUID()
    /// 投稿したアカウント（送るときの account_id）
    let accountID: Int
    let name: String
    /// 説明（空のときは nil）
    let detail: String?
    let latitude: Double
    let longitude: Double
    /// 投稿した日時（古い順に送る）
    var createdAt = Date.now
    /** 地図・一覧で使う仮の ID（負の数）。
        サーバーの思い出の ID は正の数なので重ならず、ピンを選んだときに送信待ちのものだと分かる */
    let placeholderID: Int
    /// 付けた画像（MemoryImageStore のファイル名）。画像の機能より前の送信待ちには無いので、省略できるようにしている
    var imageFiles: [String]? = nil

    /// 付けた画像（無いときは空）
    var images: [String] { imageFiles ?? [] }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// 地図や一覧に出すための思い出（ID は仮の ID）
    var memory: Memory {
        Memory(
            id: placeholderID,
            name: name,
            latitude: latitude,
            longitude: longitude,
            detail: detail,
            // まだサーバーに無いので、端末に保存した画像を出す
            imageUrl: images.map { MemoryImageStore.fileURL(for: $0).absoluteString },
            accountID: accountID
        )
    }
}

extension Memory {
    /// オフラインで投稿して、まだサーバーへ送れていない思い出か（仮の ID は負の数）
    var isPending: Bool { id < 0 }
}

/// === オフライン投稿の送信待ちの列 ===
/// オフラインのときに投稿した思い出を端末に保存しておき、オンラインになったら古い順にサーバーへ送る。
/// 送信待ちの思い出も地図にピンを立てるので、オンラインのときと同じように投稿できる
@Observable
final class OfflinePostQueue {
    static let shared = OfflinePostQueue()

    /// UserDefaults のキー（送信待ちの思い出を JSON で保存する）
    private static let storageKey = "pendingMemories"
    /// 「オフライン投稿をしない」の設定の UserDefaults（@AppStorage）のキー
    static let disabledKey = "disablesOfflinePosting"

    /// 送信待ちの思い出（古い順）
    private(set) var items: [PendingMemory] = [] {
        didSet { save() }
    }
    /** この起動中に送信待ちから送れた思い出（サーバーでの ID 付き）。
        地図が一覧を取り直す前でもピンが消えないよう、取り直すまでの間はこれを表示する */
    private(set) var sentMemories: [Memory] = []
    /** この起動中に送れた思い出の、仮の ID → サーバーでの ID。
        送信待ちのまま詳細を開いていた思い出を、送れたあとにサーバーでの思い出へ読み替えるのに使う */
    private(set) var sentIDs: [Int: Int] = [:]
    /// 送っている途中か（同時に二重に送らないようにする）
    private(set) var isSending = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([PendingMemory].self, from: data) {
            items = saved
        }
    }

    /// あるアカウントの送信待ちの思い出（古い順）
    func pending(for accountID: Int) -> [PendingMemory] {
        items.filter { $0.accountID == accountID }
    }

    /// 送信待ちに加える（仮の ID はここで決める）
    func enqueue(
        accountID: Int,
        name: String,
        detail: String?,
        coordinate: CLLocationCoordinate2D,
        imageFiles: [String] = []
    ) {
        // 今の時刻（ミリ秒）を負にして仮の ID にする。万一重なったら1つずつずらす
        var placeholderID = -Int(Date.now.timeIntervalSince1970 * 1000)
        while items.contains(where: { $0.placeholderID == placeholderID }) {
            placeholderID -= 1
        }
        items.append(PendingMemory(
            accountID: accountID,
            name: name,
            detail: detail,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            placeholderID: placeholderID,
            imageFiles: imageFiles
        ))
    }

    /** あるアカウントの送信待ちの思い出を、古い順にサーバーへ送る。
        オフラインのとき・送っている途中のときは何もしない。
        途中で通信できなくなったら、残りは次の機会（アプリを開いたとき・オンラインに戻ったとき）に送る。
        サーバーに断られたものは、何度送っても通らないので、消えないよう下書きへ移す */
    func sendPending(accountID: Int) async {
        guard !isSending, NetworkMonitor.shared.isOnline else { return }
        let targets = pending(for: accountID)
        guard !targets.isEmpty else { return }

        isSending = true
        defer { isSending = false }

        for post in targets {
            do {
                // 送るまでの間に取り消された（設定の送信待ちの一覧で消された）ものは送らない
                guard items.contains(where: { $0.id == post.id }) else { continue }
                // 画像を先にアップロードする（端末から消えていた画像は飛ばす）
                let imageUrls = try await MemoryService.uploadImages(named: post.images)
                // 既存の ID と重なると上書きされてしまうので、送る直前に最新の一覧から ID を決める
                let memories = try await MemoryService.fetchMemories()
                // 一覧を取っている間に取り消されたときも送らない
                guard items.contains(where: { $0.id == post.id }) else { continue }
                let id = MemoryService.nextMemoryID(accountID: post.accountID, existing: memories)
                try await MemoryService.addMemory(
                    id: id,
                    name: post.name,
                    coordinate: post.coordinate,
                    detail: post.detail,
                    accountID: post.accountID,
                    imageUrls: imageUrls
                )
                // 送信待ちのピンと入れ替わりで、送れた思い出のピンを出す
                sentIDs[post.placeholderID] = id
                sentMemories.append(Memory(
                    id: id,
                    name: post.name,
                    latitude: post.latitude,
                    longitude: post.longitude,
                    detail: post.detail,
                    imageUrl: imageUrls,
                    accountID: post.accountID
                ))
                items.removeAll { $0.id == post.id }
                // 送れたので、端末に保存していた画像は消す（下書きが使っているものは残る）
                MemoryImageStore.delete(post.images)
                #if DEBUG
                print("[OfflinePost] 「\(post.name)」を送信しました（ID: \(id)）")
                #endif
            } catch let error where error.isOffline {
                // 通信できなくなったら、残りは次の機会に送る
                break
            } catch AuthError.server(let message) {
                #if DEBUG
                print("[OfflinePost] 「\(post.name)」はサーバーに断られたので下書きへ移します: \(message)")
                #endif
                moveToDrafts(post)
                items.removeAll { $0.id == post.id }
            } catch {
                // サーバーの不調などは、残りも含めて次の機会に送り直す
                #if DEBUG
                print("[OfflinePost] 送信に失敗しました: \(error)")
                #endif
                break
            }
        }
    }

    /// 送信待ちを取り消して消す
    func remove(id: PendingMemory.ID) {
        let images = items.first { $0.id == id }?.images ?? []
        items.removeAll { $0.id == id }
        MemoryImageStore.delete(images)
    }

    /// 送信待ちを取り消して下書きに戻す（下書きの一覧から直して投稿し直せる）
    func returnToDrafts(id: PendingMemory.ID) {
        guard let post = items.first(where: { $0.id == id }) else { return }
        moveToDrafts(post)
        items.removeAll { $0.id == id }
    }

    /// 地図が一覧を取り直して、送れた思い出がそちらに含まれたら、仮に出していたぶんを片付ける
    func forgetSentMemories(includedIn memories: [Memory]) {
        let ids = Set(memories.map(\.id))
        sentMemories.removeAll { ids.contains($0.id) }
    }

    /// 送信待ちの思い出を下書きに移す（下書きの一覧から直して投稿し直せる）
    private func moveToDrafts(_ post: PendingMemory) {
        let defaults = UserDefaults.standard
        var drafts = MemoryDraftStore.decode(defaults.data(forKey: MemoryDraftStore.storageKey))
        drafts.append(MemoryDraft(
            accountID: post.accountID,
            name: post.name,
            detail: post.detail ?? "",
            latitude: post.latitude,
            longitude: post.longitude,
            updatedAt: .now,
            // 画像のファイルはそのまま下書きに引き継ぐ
            imageFiles: post.imageFiles
        ))
        defaults.set(MemoryDraftStore.encode(drafts), forKey: MemoryDraftStore.storageKey)
    }

    /// 端末に保存する
    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: Self.storageKey)
    }
}
