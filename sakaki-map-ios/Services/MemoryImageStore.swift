//
//  MemoryImageStore.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/19.
//

import UIKit

/// === 思い出に付ける画像の端末での保存先 ===
/// 選んだ写真は、送れる大きさの JPEG にしてアプリのデータ（Application Support）にファイルで保存し、ファイル名で扱う。
/// 下書き・送信待ち（オフライン投稿）の思い出はファイル名だけを持ち、投稿するときにサーバーへアップロードする
enum MemoryImageStore {
    /// 1つの思い出に付けられる画像の数
    static let maxCount = 5
    /// 長い辺をこの大きさ（ピクセル）までに縮める
    private nonisolated static let maxPixelLength: CGFloat = 1600
    /** 1枚の大きさの目安（バイト）。これより大きいときは画質を下げる。
        サーバーの前の nginx は、何も設定していないと 1MB を超えるリクエストを断るので、それより小さくする */
    private nonisolated static let maxByteCount = 900_000

    /// 画像を入れるフォルダー
    private static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "MemoryImages", directoryHint: .isDirectory)
    }

    /// 保存した画像のファイルの場所
    static func fileURL(for name: String) -> URL {
        directory.appending(path: name)
    }

    /** 写真のデータ（HEIC・JPEG・PNG など）を、長い辺 1600 ピクセルまでの JPEG にする（読めない画像なら nil）。
        重い処理なので、メインスレッドの外（Task.detached）で呼ぶ */
    nonisolated static func preparedJPEG(from data: Data) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }

        // 長い辺が maxPixelLength を超えるときだけ縮める（写真の向きは描くときに反映される）
        let scale = min(maxPixelLength / max(image.size.width, image.size.height), 1)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }

        // 目安の大きさに収まるまで、画質を少しずつ下げる
        var quality: CGFloat = 0.8
        var jpeg = resized.jpegData(compressionQuality: quality)
        while let current = jpeg, current.count > maxByteCount, quality > 0.35 {
            quality -= 0.1
            jpeg = resized.jpegData(compressionQuality: quality)
        }
        return jpeg
    }

    /// JPEG を保存して、ファイル名を返す
    static func save(_ jpeg: Data) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".jpg"
        try jpeg.write(to: fileURL(for: name), options: .atomic)
        return name
    }

    /// 保存した画像のデータ（無いときは nil）
    static func data(for name: String) -> Data? {
        try? Data(contentsOf: fileURL(for: name))
    }

    /// 画像を消す。下書き・送信待ちの思い出のどれかが使っているものは残す
    static func delete(_ names: [String]) {
        let inUse = referencedNames()
        for name in names where !inUse.contains(name) {
            try? FileManager.default.removeItem(at: fileURL(for: name))
        }
    }

    /** 下書き・送信待ちの思い出のどれも使っていない画像を消す。
        思い出の追加のカードを閉じたとき（書いている途中の画像が要らなくなったとき）に呼ぶ */
    static func removeUnreferenced() {
        let inUse = referencedNames()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        for name in names where !inUse.contains(name) {
            try? FileManager.default.removeItem(at: fileURL(for: name))
        }
    }

    /// 下書き・送信待ちの思い出が使っている画像のファイル名
    private static func referencedNames() -> Set<String> {
        let drafts = MemoryDraftStore.decode(UserDefaults.standard.data(forKey: MemoryDraftStore.storageKey))
        let pending = OfflinePostQueue.shared.items
        return Set(drafts.flatMap(\.images) + pending.flatMap(\.images))
    }
}
