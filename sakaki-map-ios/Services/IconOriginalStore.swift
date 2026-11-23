//
//  IconOriginalStore.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/23.
//

import CryptoKit
import Foundation
import UIKit

/// === アイコンの元の写真を端末に残しておく場所 ===
/// サーバーには丸く切り抜いた後の小さなアイコン（256×256 の data: URL）しか保存できないので、
/// そのままだと次にアイコンを編集するとき、切り抜いた後の正方形しか動かせない。
/// そこで、切り抜く前の写真と切り抜き位置を端末（アプリの Application Support）に保存しておき、
/// 次に編集するときはそこから続きを調整できるようにする。
///
/// 保存したときのアイコン（iconUrl）も一緒に覚えておき、今のアイコンと違うとき
/// （別の端末で変更した、など）は古い写真として使わない
enum IconOriginalStore {
    /// 保存した写真と切り抜き位置
    struct Entry {
        let image: UIImage
        let crop: IconCrop
    }

    /// 写真と一緒に保存する情報
    private struct Metadata: Codable {
        /// 保存したときのアイコン（iconUrl）のハッシュ
        let iconHash: String
        let crop: IconCrop
    }

    /// 切り抜く前の写真と切り抜き位置を保存する
    /// - Parameters:
    ///   - iconUrl: この写真から作って、サーバーへ保存したアイコン
    static func save(original: UIImage, crop: IconCrop, iconUrl: String, accountID: Int) {
        guard let jpeg = original.jpegData(compressionQuality: 0.9),
              let metadata = try? JSONEncoder().encode(Metadata(iconHash: hash(iconUrl), crop: crop))
        else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try jpeg.write(to: imageURL(accountID), options: .atomic)
            try metadata.write(to: metadataURL(accountID), options: .atomic)
        } catch {
            #if DEBUG
            print("[IconOriginalStore] 保存に失敗しました: \(error)")
            #endif
        }
    }

    /// 今のアイコン（iconUrl）を作ったときの写真と切り抜き位置を読み出す。
    /// 保存していない、または今のアイコンと違うときは nil
    static func load(iconUrl: String?, accountID: Int) -> Entry? {
        guard let iconUrl,
              let metadataData = try? Data(contentsOf: metadataURL(accountID)),
              let metadata = try? JSONDecoder().decode(Metadata.self, from: metadataData),
              metadata.iconHash == hash(iconUrl),
              let imageData = try? Data(contentsOf: imageURL(accountID)),
              let image = UIImage(data: imageData)
        else { return nil }
        return Entry(image: image, crop: metadata.crop)
    }

    // MARK: - 保存先

    private static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "IconOriginals", directoryHint: .isDirectory)
    }

    private static func imageURL(_ accountID: Int) -> URL {
        directory.appending(path: "\(accountID).jpg")
    }

    private static func metadataURL(_ accountID: Int) -> URL {
        directory.appending(path: "\(accountID).json")
    }

    /// アイコンの文字列は data: URL で長いので、比べるためのハッシュにする
    private static func hash(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
