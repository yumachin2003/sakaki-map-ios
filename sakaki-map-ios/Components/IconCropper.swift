//
//  IconCropper.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/21.
//

import SwiftUI
import UIKit

/// === アイコンの切り抜き位置 ===
/// 丸の中に写真のどこをどれだけの大きさで出すか。
/// 表示する丸の大きさに左右されないよう、ずらす量は丸の直径を 1 とした割合で持つ
struct IconCrop: Equatable, Codable {
    /// 拡大率（1 は写真の短い辺が丸にぴったり収まる大きさ）
    var scale: CGFloat = 1
    /// 写真の中心を丸の中心からずらす量（丸の直径を 1 とした割合）
    var offset: CGSize = .zero

    /// 拡大できる上限
    static let maxScale: CGFloat = 5

    /// 丸の中に見えている範囲を、写真の座標（ポイント）で表したもの
    func rect(in imageSize: CGSize) -> CGRect {
        // 丸の直径が写真の座標で何ポイントぶんか
        let side = min(imageSize.width, imageSize.height) / scale
        return CGRect(
            x: imageSize.width / 2 - offset.width * side - side / 2,
            y: imageSize.height / 2 - offset.height * side - side / 2,
            width: side,
            height: side
        )
    }

    /// 今の切り抜きから magnification 倍に拡大・縮小したもの。
    /// 丸の中心に見えている場所が変わらないよう、ずらす量も同じ割合で伸ばす
    func zoomed(by magnification: CGFloat) -> IconCrop {
        var next = self
        next.scale = min(max(scale * magnification, 1), Self.maxScale)
        let ratio = next.scale / scale
        next.offset = CGSize(width: offset.width * ratio, height: offset.height * ratio)
        return next
    }

    /// 写真が常に丸を覆うように、拡大率とずらす量を範囲内に収める
    func clamped(to imageSize: CGSize) -> IconCrop {
        var result = self
        result.scale = min(max(scale, 1), Self.maxScale)
        let side = min(imageSize.width, imageSize.height) / result.scale
        // 丸の端が写真の端より外へ出ない範囲
        let maxX = (imageSize.width / side - 1) / 2
        let maxY = (imageSize.height / side - 1) / 2
        result.offset = CGSize(
            width: min(max(offset.width, -maxX), maxX),
            height: min(max(offset.height, -maxY), maxY)
        )
        return result
    }
}

/// === 丸いアイコンの切り抜き ===
/// 丸の中に写真を出し、ドラッグで位置、ピンチで大きさを調整する。
/// 触っている間は、丸の外にはみ出した部分もうっすら見せて、写真のどこを切り抜いているか分かるようにする
struct IconCropper: View {
    let image: UIImage
    /// 丸の直径
    var size: CGFloat
    @Binding var crop: IconCrop
    /// 丸の外でのピンチなど、親のビューで調整している最中か（はみ出した部分を見せる）
    var isAdjustingOutside = false

    /// 指を置いた時点の切り抜き位置（触っていないときは nil）
    @State private var startCrop: IconCrop?

    /// 丸の外にはみ出した部分を見せるか
    private var showsOverflow: Bool {
        startCrop != nil || isAdjustingOutside
    }

    var body: some View {
        ZStack {
            // 丸の外にはみ出した部分（触っている間だけ、うっすら見せる）
            photo
                .opacity(showsOverflow ? 0.3 : 0)
                .allowsHitTesting(false)

            photo
                .frame(width: size, height: size)
                .clipShape(Circle())
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(adjustGesture)
        .animation(.smooth(duration: 0.25), value: showsOverflow)
        .accessibilityLabel("アイコンの切り抜き")
        .accessibilityHint("ドラッグで位置、ピンチで大きさを調整します")
    }

    /// 切り抜き位置に合わせて、拡大・移動した写真（丸の大きさの枠の中央に置く）
    private var photo: some View {
        let imageSize = image.size
        // 拡大率 1 で、写真の短い辺が丸の直径になる大きさ
        let fit = size / min(imageSize.width, imageSize.height)
        return Color.clear
            .frame(width: size, height: size)
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .frame(
                        width: imageSize.width * fit * crop.scale,
                        height: imageSize.height * fit * crop.scale
                    )
                    .offset(x: crop.offset.width * size, y: crop.offset.height * size)
            }
    }

    /// ドラッグで位置、ピンチで大きさを変える（同時に動かせる）
    private var adjustGesture: some Gesture {
        SimultaneousGesture(MagnifyGesture(), DragGesture(minimumDistance: 0))
            .onChanged { value in
                let start = startCrop ?? crop
                if startCrop == nil { startCrop = crop }

                var next = value.first.map { start.zoomed(by: $0.magnification) } ?? start
                if let drag = value.second {
                    next.offset.width += drag.translation.width / size
                    next.offset.height += drag.translation.height / size
                }
                crop = next.clamped(to: image.size)
            }
            .onEnded { _ in
                startCrop = nil
            }
    }
}

extension UIImage {
    /// 長い辺が maxSide ポイント以下になるよう縮めた画像（写真の向きも上向きにそろえる）。
    /// 大きな写真をそのまま動かすと重いので、切り抜きの画面に出す前に小さくしておく
    func downscaled(maxSide: CGFloat) -> UIImage {
        let ratio = min(1, maxSide / max(size.width, size.height))
        let newSize = CGSize(width: size.width * ratio, height: size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

#Preview {
    @Previewable @State var crop = IconCrop()
    IconCropper(
        image: UIImage(systemName: "photo.fill")!.withTintColor(.systemTeal),
        size: 200,
        crop: $crop
    )
}
