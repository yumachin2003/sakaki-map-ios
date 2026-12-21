//
//  MemoryBubbleAnnotationView.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/12/20.
//

import SwiftUI
import MapKit

/** === 思い出のピン ===
    角丸の四角の下に三角の口が付いた吹き出しを、リキッドグラスで出す。口の先が思い出の場所を指す。
    吹き出しには、写真があれば1枚目のサムネイルを、詳細があればその冒頭を、どちらもなければ名前だけを入れる。
    口の先の地図に小さな影を落として、吹き出しが地図から少し浮いて見えるようにする。
    地図に出てくるときは、口の先からふわっと膨らんで出る。中身は SwiftUI（MemoryBubble）で描く。 */
final class MemoryBubbleAnnotationView: MKAnnotationView, UIGestureRecognizerDelegate {
    static let reuseID = "bubble"

    /** 吹き出しが押された（指を離した瞬間に呼ぶ）。
        地図の標準の選択は、ダブルタップでないかを待ってから行われて遅れるので、吹き出しの側ですぐ選ぶのに使う */
    var onTap: (() -> Void)?

    private let hosting = UIHostingController(rootView: MemoryBubble(memory: nil))
    /// 今出している思い出（選んだときに吹き出しを描き直すのに使う）
    private var memory: Memory?
    /// 自分が投稿した思い出か
    private var isMine = false

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        hosting.view.backgroundColor = .clear
        // 画面の端に来ても、セーフエリアのぶん中身がずれないようにする
        hosting.safeAreaRegions = []
        // 触れたときにグラスが光るよう、吹き出しでも触れたことを受け取る
        hosting.view.isUserInteractionEnabled = true
        addSubview(hosting.view)

        // 押したらすぐ選ぶ（グラスが光る動きや、地図を動かす操作のじゃまはしない）
        let tap = UITapGestureRecognizer(target: self, action: #selector(didTap))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func didTap() {
        onTap?()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    /// 思い出の中身で吹き出しを作り直し、大きさと、口の先が場所を指す位置を合わせる
    func configure(with memory: Memory, isMine: Bool) {
        self.memory = memory
        self.isMine = isMine
        hosting.rootView = MemoryBubble(memory: memory, isMine: isMine, isSelected: isSelected)
        hosting.view.transform = .identity
        hosting.view.alpha = 1
        let size = hosting.sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        bounds = CGRect(origin: .zero, size: size)
        hosting.view.frame = bounds
        // ビューの中央ではなく、下の真ん中にある口の先が思い出の場所に来るようにずらす
        centerOffset = CGPoint(x: 0, y: -(size.height / 2 - MemoryBubble.tipInsetFromBottom))
        applySelection(isSelected, animated: false)
    }

    override func prepareForDisplay() {
        super.prepareForDisplay()
        // 地図に出す直前に、出てくる動きを始める（選んでいるピンは大きくしたまま出す）
        if !isSelected {
            popIn()
        }
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        // 選んでいる間は、吹き出しのグラスに色を混ぜる
        if let memory {
            hosting.rootView = MemoryBubble(memory: memory, isMine: isMine, isSelected: selected)
        }
        applySelection(selected, animated: animated)
    }

    /// 選んでいる間は、口の先を支点に少し大きくする
    private func applySelection(_ selected: Bool, animated: Bool) {
        let transform = scaledAroundTip(selected ? 1.2 : 1)
        let apply = { self.hosting.view.transform = transform }
        if animated {
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0, animations: apply)
        } else {
            apply()
        }
    }

    /// 地図に出てくるとき、口の先から小さく膨らんで、少し弾んで止まる
    private func popIn() {
        hosting.view.transform = scaledAroundTip(0.3)
        hosting.view.alpha = 0
        UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: 0.62, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            self.hosting.view.transform = .identity
            self.hosting.view.alpha = 1
        }
    }

    /// 口の先を支点に scale 倍にする変形（拡大の中心から口の先までの距離のぶん、口の先が動かないようにずらす）
    private func scaledAroundTip(_ scale: CGFloat) -> CGAffineTransform {
        let tipOffsetY = bounds.height / 2 - MemoryBubble.tipInsetFromBottom
        return CGAffineTransform(translationX: 0, y: (1 - scale) * tipOffsetY)
            .scaledBy(x: scale, y: scale)
    }
}

/// 三角の口が付いた吹き出し（写真のサムネイル、名前と詳細の冒頭、または名前だけを入れる）
struct MemoryBubble: View {
    let memory: Memory?
    /// 自分が投稿した思い出か（吹き出しのグラスに緑を混ぜる）
    var isMine = false
    /// 選んでいるか（吹き出しのグラスに色を混ぜる）
    var isSelected = false
    /// 今の外観（送信待ちのグラスの色を、ライトとダークで変える）
    @Environment(\.colorScheme) private var colorScheme

    /// まわりの余白（グラスや影がはみ出して切れないように）
    private static let outerPadding: CGFloat = 4
    /// ビューの下端から、口の先までの距離
    static let tipInsetFromBottom: CGFloat = outerPadding
    /// 写真があるとき、右に並べる写真の大きさ（名前と詳細の2行ぶんより少し大きい）
    private static let sidePhotoSize: CGFloat = 40
    /// 右に並べる写真の角丸
    private static let sidePhotoCornerRadius: CGFloat = 15
    /// 右に並べる写真のまわりの余白（吹き出しの角丸は、写真の角丸にこの余白を足して同じ中心にする）
    private static let sidePhotoPadding: CGFloat = 5

    var body: some View {
        if let memory {
            bubble(for: memory)
                // 口の先の地図に、ぼかした小さな影を落とす（場所の目印になり、吹き出しが少し浮いて見える）
                .background(alignment: .bottom) {
                    Ellipse()
                        .fill(.black.opacity(0.3))
                        .frame(width: 14, height: 5)
                        .blur(radius: 2)
                        .offset(y: 2.5)
                }
                .fixedSize()
                .padding(Self.outerPadding)
        }
    }

    /// リキッドグラスの吹き出し（中身の下に口のぶんの余白を取り、口ごとグラスにする）
    @ViewBuilder
    private func bubble(for memory: Memory) -> some View {
        let url = memory.imageURLs.first
        let detail = memory.trimmedDetail
        if let url {
            // 写真があるときは、左に名前と詳細（詳細がなければ名前だけ）、右に写真を並べて横長にする
            let content = HStack(spacing: 8) {
                titleAndDetail(memory, detail: detail)
                thumbnail(url, size: Self.sidePhotoSize, cornerRadius: Self.sidePhotoCornerRadius)
            }
            .padding(.leading, 14)
            .padding([.top, .bottom, .trailing], Self.sidePhotoPadding)
            glassBubble(content, memory: memory, cornerRadius: Self.sidePhotoCornerRadius + Self.sidePhotoPadding)
        } else {
            // 詳細だけのときは、名前と詳細の1行目の冒頭。どちらもないときは名前だけ
            let content = titleAndDetail(memory, detail: detail)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            glassBubble(content, memory: memory, cornerRadius: 20)
        }
    }

    /** 中身の下に口のぶんの余白を取り、口ごとリキッドグラスの吹き出しにする。
        送信待ちの思い出は、ほかの人の思い出と見分けられるよう、ふちを点線で囲む（まだ送れていない、仮の思い出であることを表す）。
        点線はグラスの中身として描き、触れてグラスが膨らむときに一緒に膨らむようにする
        （グラスの外に重ねると、膨らんだグラスの内側に点線が取り残される） */
    private func glassBubble(_ content: some View, memory: Memory, cornerRadius: CGFloat) -> some View {
        let shape = SpeechBubbleShape(cornerRadius: cornerRadius)
        let lineWidth: CGFloat = 1.5
        return content
            .padding(.bottom, SpeechBubbleShape.tailHeight)
            .overlay {
                if memory.isPending {
                    // グラスの形で切り取られても線が細くならないよう、線の太さの半分だけ内側に描く。
                    // 目立ちすぎないよう、文字の3段目の薄さの色にする
                    shape
                        .stroke(.tertiary, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [4, 3]))
                        .padding(lineWidth / 2)
                }
            }
            .glassEffect(glass(for: memory), in: shape)
    }

    /// 名前（送信待ちの思い出は、前に雲のアイコンを付ける）
    private func nameLabel(_ memory: Memory, length: Int, font: Font) -> some View {
        HStack(spacing: 3) {
            if memory.isPending {
                Image(systemName: "icloud.and.arrow.up")
                    .foregroundStyle(.secondary)
            }
            Text(Self.shortened(memory.name, to: length))
        }
        .font(font)
        .lineLimit(1)
    }

    /** 吹き出しのグラス。選んでいる間はアプリの色を、送信待ちの思い出は灰色を、
        自分が投稿した思い出は緑を少し混ぜる（送信待ちも自分の思い出だが、送れていないことが分かるよう灰色を優先する）。
        地図のボタン（フォーカス・方位磁針）と同じく、触れると光って少し膨らむグラスにする */
    private func glass(for memory: Memory) -> Glass {
        let glass: Glass
        if isSelected {
            glass = .regular.tint(Color.accentColor.opacity(0.35))
        } else if memory.isPending {
            // ダークモードで灰色を混ぜると、ほかの吹き出しより明るく白っぽくなって文字が読みづらいので、黒を混ぜて沈ませる
            glass = .regular.tint(colorScheme == .dark ? .black.opacity(0.35) : .gray.opacity(0.5))
        } else if isMine {
            glass = .regular.tint(.green.opacity(0.35))
        } else {
            glass = .regular
        }
        return glass.interactive()
    }

    /// 名前と、詳細の1行目の冒頭（2行。詳細がなければ名前の1行だけ）
    private func titleAndDetail(_ memory: Memory, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            nameLabel(memory, length: 12, font: .caption.weight(.semibold))
            if let detail {
                Text(Self.shortened(Self.firstLine(of: detail), to: 14))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }

    /// 写真のサムネイル（読み込むまでは灰色）
    private func thumbnail(_ url: URL, size: CGFloat, cornerRadius: CGFloat) -> some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                Color(.tertiarySystemFill)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// 文の1行目
    private static func firstLine(of text: String) -> String {
        text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
    }

    /// 長い文を、決まった文字数で「…」にする（吹き出しの幅を中身に合わせるため、幅ではなく文字数で切る）
    private static func shortened(_ text: String, to length: Int) -> String {
        text.count > length ? String(text.prefix(length)) + "…" : text
    }
}

/** 角丸の四角の下の真ん中に、とがった三角の口が付いた吹き出しの形。
    口の高さぶんは、渡された四角の下側を使う（中身の下に tailHeight の余白を取っておく）。
    角丸と口を1本の輪郭でつなぐので、グラスにしても継ぎ目が出ない */
struct SpeechBubbleShape: Shape {
    /// 本体の角丸
    var cornerRadius: CGFloat
    /// 口の高さ
    nonisolated static let tailHeight: CGFloat = 9
    /// 口の付け根の幅
    nonisolated static let tailWidth: CGFloat = 16

    func path(in rect: CGRect) -> Path {
        let bodyMaxY = rect.maxY - Self.tailHeight
        // 本体が小さくても角丸が重ならないようにする
        let radius = min(cornerRadius, rect.width / 2, (bodyMaxY - rect.minY) / 2)
        let tailHalfWidth = min(Self.tailWidth / 2, rect.width / 2 - radius)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        // 右上・右下の角
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: bodyMaxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: bodyMaxY), tangent2End: CGPoint(x: rect.minX, y: bodyMaxY), radius: radius)
        // 下の真ん中の口（先がとがった三角）
        path.addLine(to: CGPoint(x: rect.midX + tailHalfWidth, y: bodyMaxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX - tailHalfWidth, y: bodyMaxY))
        // 左下・左上の角
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: bodyMaxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius)
        path.closeSubpath()
        return path
    }
}
