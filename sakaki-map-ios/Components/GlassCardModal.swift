//
//  GlassCardModal.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/23.
//

import SwiftUI

/// === ボタンから広がるガラスのカード（アカウント・思い出の追加で共通）===
/// 標準のシートは全画面やキーボード表示のときに iOS が背景を不透明にしてしまうため、
/// 透明な fullScreenCover の上に自前のガラスのカードを置き、中・大の2段の高さとドラッグを自分で実装している。
/// 標準のズーム遷移は、透明な全画面の入れ物の縁に影が出て黒い線が横切るため使わず、
/// ボタンの丸いガラスがそのままカードへ変形する動きを自前で行う。
///
/// 使う側は、透明な fullScreenCover（.presentationBackground(.clear)）の中にこのカードを置く
struct GlassCardModal<Leading: View, Trailing: View, Content: View>: View {
    @Environment(\.dismiss) private var dismiss

    /// 変形の起点になるボタンの位置（画面座標）
    var sourceFrame: CGRect = .zero
    /// ヘッダーの真ん中に出すタイトル（nil なら出さない）
    var title: String?
    /// カードが止まる高さ（中身からキーボード表示に合わせて大へ切り替えられるよう、親が持つ）
    @Binding var detent: GlassCard.Detent
    /// 中の高さのとき、中身のドラッグでもカードの高さを変えるか。
    /// true なら中の高さでは中身をスクロールさせない（標準シートと同じ動き）。
    /// 地図のように中身自体をドラッグしたいときは false にし、ヘッダーのドラッグだけで高さを変える
    var dragsContentInMedium = true
    /// 外側のタップ・下スワイプ・×ボタンで閉じられないようにするか（送信中など）
    var isDismissDisabled = false
    /// 閉じる動きの終わり際（ガラスのフェードアウトと同じタイミング）に呼ばれる。
    /// 親はこの中でボタンのアイコンを表示に戻すと、ガラスと同時にアイコンがフェードインする
    var onCollapse: () -> Void = {}
    /// 閉じる動きが始まるときに呼ばれる（アニメーションなし）。
    /// 親はこの中でボタンを GlassCard.collapsedScale の大きさにしておくと、縮んだガラスとぴったり重なる
    var onCloseStart: () -> Void = {}
    /** 閉じる前の確認（nil ならそのまま閉じる）。入力途中の内容があるときに「下書きに保存しますか？」と確認するのに使う。
        確認があるときは、×ボタンを押すとボタンからメニューが変形して出てくる（標準のメニュー）。
        外側のタップ・下スワイプでは閉じず、カードを元の高さへ戻す（メニューはコードから開けないため） */
    var closeConfirmation: GlassCardCloseConfirmation? = nil
    /// ヘッダーの×ボタンの右隣に出すもの
    @ViewBuilder var leading: (GlassCardCloser) -> Leading
    /// ヘッダーの右側に出すもの（決定ボタンなど）
    @ViewBuilder var trailing: (GlassCardCloser) -> Trailing
    /// カードの中身。閉じたいときは受け取った closer を呼ぶ
    @ViewBuilder var content: (GlassCardCloser) -> Content

    /// ヘッダーをドラッグしている量（下向きが正）
    @State private var dragTranslation: CGFloat = 0
    /// カードとして広がっているか（false のときはボタンの位置・形に縮んでいる）
    @State private var isExpanded = false
    /// 閉じるアニメーション中か（二重に閉じないようにする）
    @State private var isClosing = false
    /// カードの拡大率（広がり終わりに 103% → 100% と弾ませる）
    @State private var cardScale: CGFloat = 1

    /// カードの角丸（画面の角に沿うように、外側の余白ぶん小さくしている）
    private static var cornerRadius: CGFloat { 48 }
    /// 画面の端からカードまでの余白
    private static var outerPadding: CGFloat { GlassCard.outerPadding }

    /// ボタンからカードへ広がる動き
    private static var openAnimation: Animation { .spring(duration: 0.32, bounce: 0) }
    /// 広がり終わりに、少し大きくなってから戻る拡大率（バウンド感を出す）
    private static var openOvershootScale: CGFloat { 1.03 }
    /// 大きくなった状態から 100% へ戻る動き
    private static var openSettleAnimation: Animation { .spring(duration: 0.25, bounce: 0.3) }
    /// カードからボタンへ縮む動きの長さ
    private static var closeDuration: TimeInterval { 0.26 }
    /// カードからボタンへ縮む動き
    private static var closeAnimation: Animation { .smooth(duration: closeDuration) }
    /// 閉じ際にガラスをフェードアウトする長さ（縮む動きの最後のこの時間で消す）
    private static var closeFadeDuration: TimeInterval { 0.12 }

    /// 中身に渡す「閉じる」操作
    private var closer: GlassCardCloser {
        GlassCardCloser { completion in close(completion: completion) }
    }

    var body: some View {
        GeometryReader { geo in
            let metrics = Metrics(size: geo.size)
            let base = detent == .large ? metrics.large : metrics.medium
            let raw = base - dragTranslation
            // 中より下へ引いたときは、縮めずに下へずらす（標準シートと同じ動き）
            let height = metrics.rubberBand(max(raw, metrics.medium))
            let offset = max(metrics.medium - raw, 0)

            // 広がったときのカードの位置。
            // 画面の大きさが決まる前の一瞬は 0 になるので、幅・高さがマイナスにならないよう押さえる
            let expandedFrame = CGRect(
                x: Self.outerPadding,
                y: geo.size.height - Self.outerPadding - height + offset,
                width: max(geo.size.width - Self.outerPadding * 2, 0),
                height: max(height, 0)
            )
            // 縮んだとき（＝ボタン）の位置。取れなかったときは画面下中央の小さな丸にする
            let buttonFrame = sourceFrame == .zero
                ? CGRect(x: geo.size.width / 2 - 25, y: geo.size.height - 80, width: 50, height: 50)
                : sourceFrame
            // 閉じるときは、ボタンより少し小さく（97%）縮める。
            // 親のボタンもこの大きさから 100% へ弾むように戻すので、バウンド感が出る
            let collapsedFrame = isClosing
                ? buttonFrame.insetBy(
                    dx: buttonFrame.width * (1 - GlassCard.collapsedScale) / 2,
                    dy: buttonFrame.height * (1 - GlassCard.collapsedScale) / 2
                )
                : buttonFrame
            let frame = isExpanded ? expandedFrame : collapsedFrame

            ZStack(alignment: .topLeading) {
                // カードの外をタップしたら閉じる
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !isDismissDisabled else { return }
                        requestClose()
                    }

                // 本物のボタンは後ろに表示したままなので、アイコンはカード側では描かない
                card(
                    frame: frame,
                    expandedFrame: expandedFrame,
                    metrics: metrics,
                    base: base
                )
            }
            // カードの中心を基準に拡大する（画面全体の中でのカードの中心の位置）
            .scaleEffect(
                cardScale,
                anchor: UnitPoint(
                    x: geo.size.width > 0 ? expandedFrame.midX / geo.size.width : 0.5,
                    y: geo.size.height > 0 ? expandedFrame.midY / geo.size.height : 0.5
                )
            )
        }
        // 画面全体（ステータスバー・ホームバーの領域も含む）を座標の基準にする
        .ignoresSafeArea()
        .onAppear {
            // ボタンの丸いガラスから広がる
            // 広がりながら 103% まで大きくし、広がり終わったら 100% へ弾むように戻す
            withAnimation(Self.openAnimation) {
                isExpanded = true
                cardScale = Self.openOvershootScale
            } completion: {
                withAnimation(Self.openSettleAnimation) { cardScale = 1 }
            }
        }
    }

    // MARK: - カード

    /// ガラスのカード。
    /// ガラスの枠だけをボタンとカードの間で変形させ、中身は広がったときの位置に固定したまま、
    /// 変形中の枠の形で切り抜いて見せる（枠と一緒に中身が滑って見えないようにする）
    /// - Parameters:
    ///   - frame: 今のガラスの枠（画面座標）
    ///   - expandedFrame: 広がったときのカードの位置（画面座標）。中身はここに固定する
    private func card(
        frame: CGRect,
        expandedFrame: CGRect,
        metrics: Metrics,
        base: CGFloat
    ) -> some View {
        // 変形中の大きさに合わせて角丸を決める形（小さくなるほど丸くなり、ボタンの大きさでは円になる）
        let shape = MorphingCardShape(maxCornerRadius: Self.cornerRadius)
        // 中の高さで中身のドラッグをカードの高さの切り替えに使うか
        let contentDrags = dragsContentInMedium && detent == .medium

        return ZStack(alignment: .topLeading) {
            // 下の層：変形するガラスの枠。Siri のような、縁で光が屈折する透明なガラス
            Color.clear
                .frame(width: frame.width, height: frame.height)
                .glassEffect(.clear, in: shape)
                // 閉じ際に、縮んだガラスを後ろの本物のボタンへ溶け込ませるようにフェードアウトする
                // （そのまま消すと、ガラスの種類の違いで一瞬チラついて見える）
                .opacity(isClosing ? 0 : 1)
                .animation(
                    .easeIn(duration: Self.closeFadeDuration)
                        .delay(Self.closeDuration - Self.closeFadeDuration),
                    value: isClosing
                )
                .offset(x: frame.minX, y: frame.minY)

            // 上の層：カードの中身（縮んでいる間は消しておく）
            VStack(spacing: 0) {
                header
                    .contentShape(Rectangle())
                    .gesture(dragGesture(metrics: metrics, base: base))

                ScrollView {
                    content(closer)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 24)
                }
                // 中の高さのときは中身をスクロールさせず、上下のドラッグでカードの高さを変える（標準シートと同じ動き）。
                // 中の高さに収まらない中身だと、こうしないと上へのスワイプがスクロールに取られて大にならない
                .scrollDisabled(contentDrags)
                .gesture(dragGesture(metrics: metrics, base: base), isEnabled: contentDrags)
            }
            .frame(width: expandedFrame.width, height: expandedFrame.height, alignment: .top)
            // 上端だけ透けた不透明な背景。
            // ガラスの縁いっぱいまで広げて、下の方の縁の反射（白い光）を隠す（上端は透けているので反射が残る）
            .background {
                TopFadeBackground()
            }
            // 変形中のガラスの枠の形で切り抜く（中身の座標から見た枠の位置に置く）
            .mask(alignment: .topLeading) {
                shape
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX - expandedFrame.minX, y: frame.minY - expandedFrame.minY)
            }
            .opacity(isExpanded ? 1 : 0)
            // 開くときは少し広がってから出し、閉じるときはすぐ消して中身が縮む様子を見せない
            .animation(
                isExpanded ? .easeOut(duration: 0.2).delay(0.05) : .easeOut(duration: 0.1),
                value: isExpanded
            )
            .offset(x: expandedFrame.minX, y: expandedFrame.minY)
        }
    }

    /// つまみ・閉じるボタン・タイトル・右側のボタン（ここをドラッグして高さを変える）
    private var header: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.secondary)
                .frame(width: 36, height: 5)
                .padding(.top, 8)

            ZStack {
                if let title {
                    Text(title)
                        .font(.headline)
                        // タイトルが変わったら、数字が切り替わるときのように1文字ずつ入れ替える
                        .contentTransition(.numericText())
                }

                HStack(spacing: 8) {
                    closeButton

                    leading(closer)

                    Spacer()

                    trailing(closer)
                }
            }
            .padding(.horizontal, Self.headerHorizontalPadding)
            .padding(.top, 4)
            .padding(.bottom, 8)
            .animation(.smooth(duration: 0.4), value: title)
        }
    }

    // MARK: - ×ボタンと閉じる前の確認

    /** ×ボタン。閉じる前の確認があるときは標準のメニューにして、
        押すとボタンのガラスからメニューがなめらかに変形して出てくるようにする（iOS 標準のメニューと同じ動き） */
    @ViewBuilder
    private var closeButton: some View {
        Group {
            if let closeConfirmation, !isDismissDisabled {
                Menu {
                    Section(closeConfirmation.title) {
                        ForEach(Array(closeConfirmation.actions.enumerated()), id: \.offset) { _, action in
                            Button(role: action.role) {
                                action.handler(closer)
                            } label: {
                                if let systemImage = action.systemImage {
                                    Label(action.title, systemImage: systemImage)
                                } else {
                                    Text(action.title)
                                }
                            }
                        }
                    }
                } label: {
                    closeButtonLabel
                }
            } else {
                Button {
                    close()
                } label: {
                    closeButtonLabel
                }
                .buttonStyle(.plain)
            }
        }
        .glassEffect(.regular.interactive(), in: Circle())
        .disabled(isDismissDisabled)
        .accessibilityLabel("閉じる")
    }

    /// ×ボタンの中身
    private var closeButtonLabel: some View {
        Image(systemName: "xmark")
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
    }

    /// ヘッダーの左右の余白
    private static var headerHorizontalPadding: CGFloat { 16 }

    // MARK: - ドラッグ

    /// ヘッダーのドラッグで、中・大の切り替えと下スワイプでの閉じるを行う
    private func dragGesture(metrics: Metrics, base: CGFloat) -> some Gesture {
        // カードは指と一緒に動くので、カードの座標ではなく画面の座標で移動量を測る
        // （カードの座標だと、測っている間に基準がずれて移動量が小さくなり、大まで届かない）
        DragGesture(coordinateSpace: .global)
            .onChanged { value in
                guard !isClosing else { return }
                dragTranslation = value.translation.height
            }
            .onEnded { value in
                guard !isClosing else { return }
                let translation = value.translation.height
                // 指を離したときの速さ（下向きが正）
                let velocity = value.velocity.height
                // 指を離した時点のカードの高さ
                let current = base - translation
                // 中と大のちょうど真ん中の高さ
                let midpoint = (metrics.large + metrics.medium) / 2

                // 次に止まる高さ（nil のときは閉じる）。
                // 1回のドラッグでは1段だけ動かす：大から下げると中、中から下げると閉じる
                var next: GlassCard.Detent?
                switch detent {
                case .large:
                    if current < metrics.medium * Self.closeFromLargeRatio {
                        // 大から指でぐっと中より下まで引き下げたときだけ、そのまま閉じる
                        next = nil
                    } else if velocity > Self.flickVelocity || current < midpoint {
                        next = .medium
                    } else {
                        next = .large
                    }
                case .medium:
                    if velocity < -Self.flickVelocity || current > midpoint {
                        next = .large
                    } else if velocity > Self.flickVelocity
                                || translation > metrics.medium * Self.closeDistanceRatio {
                        next = nil
                    } else {
                        next = .medium
                    }
                }
                // 閉じられないときと、閉じる前に確認するときは、閉じる代わりに中へ戻す
                // （確認のメニューはコードから開けないので、確認は×ボタンから行う）
                if next == nil && (isDismissDisabled || closeConfirmation != nil) { next = .medium }

                guard let next else {
                    close()
                    return
                }
                withAnimation(.smooth(duration: 0.35)) {
                    detent = next
                    dragTranslation = 0
                }
            }
    }

    /// これより速く指を払ったら、移動量が少なくても次の高さへ動かす（pt/秒）
    private static var flickVelocity: CGFloat { 800 }
    /// 中の高さから、中の高さのこの割合以上ゆっくり引き下げたら閉じる
    private static var closeDistanceRatio: CGFloat { 0.3 }
    /// 大の高さから、カードが中の高さのこの割合より低くなるまで引き下げたら、中を飛ばして閉じる
    private static var closeFromLargeRatio: CGFloat { 0.6 }

    /// 画面サイズから、中・大それぞれのカードの高さを出す
    private struct Metrics {
        let medium: CGFloat
        let large: CGFloat

        /// - Parameter size: 画面全体の大きさ（セーフエリアを含む）
        init(size: CGSize) {
            medium = size.height * 0.5
            // 大は、ステータスバー（ダイナミックアイランド）の下端から少し空けたところまで。
            // キーボード表示中はビュー側のセーフエリアが変わることがあるので、ウインドウの値を使う
            let top = GlassCard.windowSafeAreaTop + GlassCard.outerPadding
            // 画面の大きさが決まる前（0 のとき）にマイナスにならないよう、中より小さくしない
            large = max(size.height - top - GlassCard.outerPadding, medium)
        }

        /// 大より上へ引っ張ったときは、ゴムのように少しだけ伸びる
        func rubberBand(_ height: CGFloat) -> CGFloat {
            height > large ? large + (height - large) * 0.2 : height
        }
    }

    // MARK: - 閉じる

    /// カードの外側をタップしたときに閉じる。
    /// 閉じる前の確認があるときは閉じない（確認のメニューはコードから開けないので、確認は×ボタンから行う）
    private func requestClose() {
        guard closeConfirmation == nil else { return }
        close()
    }

    /// ボタンの位置へ縮めてからカードを閉じる
    /// - Parameter completion: カードを外し終わったあとに呼ばれる
    private func close(completion: @escaping () -> Void = {}) {
        guard !isClosing else { return }
        isClosing = true

        // 親のボタンを先に小さくしておく（カードの後ろに隠れているので、アニメーションは付けない）
        var noAnimation = Transaction()
        noAnimation.disablesAnimations = true
        withTransaction(noAnimation) { onCloseStart() }

        // ガラスのフェードアウトと同じタイミングで、親のボタンのアイコンをフェードインさせる
        withAnimation(
            .easeOut(duration: Self.closeFadeDuration)
                .delay(Self.closeDuration - Self.closeFadeDuration)
        ) {
            onCollapse()
        }

        withAnimation(Self.closeAnimation) {
            isExpanded = false
            dragTranslation = 0
        } completion: {
            // 縮み終わったら、表示の入れ物はアニメーションなしで外す
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { dismiss() }
            completion()
        }
    }
}

extension GlassCardModal where Leading == EmptyView, Trailing == EmptyView {
    /// ヘッダーの×ボタンの隣にも右側にも何も出さないカード
    init(
        sourceFrame: CGRect = .zero,
        title: String? = nil,
        detent: Binding<GlassCard.Detent>,
        dragsContentInMedium: Bool = true,
        isDismissDisabled: Bool = false,
        onCollapse: @escaping () -> Void = {},
        onCloseStart: @escaping () -> Void = {},
        @ViewBuilder content: @escaping (GlassCardCloser) -> Content
    ) {
        self.init(
            sourceFrame: sourceFrame,
            title: title,
            detent: detent,
            dragsContentInMedium: dragsContentInMedium,
            isDismissDisabled: isDismissDisabled,
            onCollapse: onCollapse,
            onCloseStart: onCloseStart,
            leading: { _ in EmptyView() },
            trailing: { _ in EmptyView() },
            content: content
        )
    }
}

/// 閉じる前に×ボタンから出す確認のメニューの中身
struct GlassCardCloseConfirmation {
    /// 確認のボタン1つ
    struct Action {
        let title: String
        var role: ButtonRole? = nil
        /// ボタンの左に出すアイコン（SF Symbols の名前）
        var systemImage: String? = nil
        /// 押したときの処理。カードを閉じるときは受け取った closer を呼ぶ
        let handler: (GlassCardCloser) -> Void
    }

    /// メニューの見出し
    let title: String
    /// メニューに並べるボタン（メニューの外をタップすると何もせずに閉じる）
    let actions: [Action]
}

/// カードの中身から、カードを（ボタンへ縮めて）閉じるための操作
struct GlassCardCloser {
    fileprivate let action: (@escaping () -> Void) -> Void

    /// カードを閉じる。completion はカードを外し終わったあとに呼ばれる
    func callAsFunction(then completion: @escaping () -> Void = {}) {
        action(completion)
    }
}

/// ガラスのカードで共通に使う値
enum GlassCard {
    /// カードが止まる高さ（標準シートの .medium / .large に相当）
    enum Detent { case medium, large }

    /// 閉じるときに縮む先の大きさ（ボタンに対する比率）。親のボタンもこの大きさから 100% へ戻す
    static let collapsedScale: CGFloat = 0.97
    /// 画面の端からカードまでの余白
    static let outerPadding: CGFloat = 8

    /// ウインドウの上側のセーフエリア（ステータスバー・ダイナミックアイランドの高さ）
    static var windowSafeAreaTop: CGFloat {
        keyWindow?.safeAreaInsets.top ?? 62
    }

    /// ウインドウの下側のセーフエリア（ホームバーの高さ）
    static var windowSafeAreaBottom: CGFloat {
        keyWindow?.safeAreaInsets.bottom ?? 34
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }
}

/// === ボタンとカードの間を変形する形 ===
private struct MorphingCardShape: Shape {
    /// 広がったときの角丸
    var maxCornerRadius: CGFloat

    /// 描くたびに今の大きさを見て角丸を決める。
    /// 角丸の数値だけをアニメーションさせると、ボタンの大きさに戻りかけのときに丸みが足りず四角く見えるため
    func path(in rect: CGRect) -> Path {
        let radius = min(maxCornerRadius, min(rect.width, rect.height) / 2)
        return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
    }
}

/// === カードの中の背景 ===
/// ガラスの上に重ねる不透明な背景。
/// 上端だけグラデーションで透明にして、上の方だけガラスが見えるようにする
private struct TopFadeBackground: View {
    /// 上端からどこまでをガラスとして見せるか（ここから下は完全に不透明）
    var fadeHeight: CGFloat = 140

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [
                    Color(.systemBackground).opacity(0),
                    Color(.systemBackground),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: fadeHeight)

            Color(.systemBackground)
        }
    }
}
