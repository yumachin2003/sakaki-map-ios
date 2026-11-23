//
//  AccountModal.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/09.
//

import SwiftUI

/// === アカウントボタンから出てくるガラスのカード ===
/// ログイン中はアカウントの情報とログアウトボタン、未ログインのときは
/// パスキー（と今後追加する Apple アカウント）でログインする画面を出す。
/// 標準のシートは全画面やキーボード表示のときに iOS が背景を不透明にしてしまうため、
/// 透明な fullScreenCover の上に自前のガラスのカードを置き、中・大の2段の高さとドラッグを自分で実装している。
/// 標準のズーム遷移は、透明な全画面の入れ物の縁に影が出て黒い線が横切るため使わず、
/// ボタンの丸いガラスがそのままカードへ変形する動きを自前で行う
struct AccountModal: View {
    @Environment(\.dismiss) private var dismiss

    /// 変形の起点になるアカウントボタンの位置（画面座標）
    var sourceFrame: CGRect = .zero
    /// ログインに成功したときに呼ばれる（受け取ったアカウントを親へ渡す）
    var onLogin: ((Account) -> Void)? = nil
    /// 閉じる動きの終わり際（ガラスのフェードアウトと同じタイミング）に呼ばれる。
    /// 親はこの中でボタンのアイコンを表示に戻すと、ガラスと同時にアイコンがフェードインする
    var onCollapse: () -> Void = {}
    /// 閉じる動きが始まるときに呼ばれる（アニメーションなし）。
    /// 親はこの中でボタンを collapsedScale の大きさにしておくと、縮んだガラスとぴったり重なる
    var onCloseStart: () -> Void = {}

    /// ログイン中のアカウント（JSON）。ContentView と同じ保存先を見る。未ログインのときは nil
    @AppStorage(Account.storageKey) private var accountData: Data?

    /// 保存されているアカウントを読み出す（読めないときは未ログイン扱い）
    private var account: Account? {
        accountData.flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
    }

    @State private var isLoggingIn = false
    @State private var errorMessage: String?
    /// ログアウトの確認を出しているか
    @State private var isLogoutConfirming = false

    /// 入力中の表示名
    @State private var nameDraft = ""
    /// 表示名の入力欄にフォーカスがあるか
    @FocusState private var isNameFocused: Bool
    /// 表示名を保存している途中か
    @State private var isSavingName = false
    /// アイコン変更のパネル（新規登録のアイコンの画面と同じ中身）を出しているか
    @State private var isIconEditorPresented = false
    /// アイコン変更のパネルを画面の位置まで上げているか（false のときは画面のすぐ下にいる）
    @State private var isIconEditorRaised = false

    /// アイコン変更のパネルを出す・閉じる動き（標準のシートに近い、行き過ぎないばね）
    private static let iconEditorAnimation: Animation = .spring(duration: 0.4, bounce: 0)

    /// 表示名の最大文字数（サーバーの disp_name 列の長さ）
    private static let maxNameLength = 30
    /// 設定の行の背景色
    private static let rowBackground = Color(.secondarySystemBackground)
    /// 設定の行の角丸
    private static let rowCornerRadius: CGFloat = 28

    /// カードが止まる高さ（標準シートの .medium / .large に相当）
    private enum Detent { case medium, large }
    @State private var detent: Detent = .medium
    /// ヘッダーをドラッグしている量（下向きが正）
    @State private var dragTranslation: CGFloat = 0
    /// カードとして広がっているか（false のときはボタンの位置・形に縮んでいる）
    @State private var isExpanded = false
    /// 閉じるアニメーション中か（二重に閉じないようにする）
    @State private var isClosing = false
    /// カードの拡大率（広がり終わりに 101% → 100% と弾ませる）
    @State private var cardScale: CGFloat = 1

    /// カードの角丸（画面の角に沿うように、外側の余白ぶん小さくしている）
    private static let cornerRadius: CGFloat = 48
    /// 画面の端からカードまでの余白
    private static let outerPadding: CGFloat = 8

    /// ボタンからカードへ広がる動き
    private static let openAnimation: Animation = .spring(duration: 0.32, bounce: 0)
    /// 広がり終わりに、少し大きくなってから戻る拡大率（バウンド感を出す）
    private static let openOvershootScale: CGFloat = 1.03
    /// 大きくなった状態から 100% へ戻る動き
    private static let openSettleAnimation: Animation = .spring(duration: 0.25, bounce: 0.3)
    /// カードからボタンへ縮む動きの長さ
    private static let closeDuration: TimeInterval = 0.26
    /// カードからボタンへ縮む動き
    private static let closeAnimation: Animation = .smooth(duration: closeDuration)
    /// 閉じ際にガラスをフェードアウトする長さ（縮む動きの最後のこの時間で消す）
    private static let closeFadeDuration: TimeInterval = 0.12
    /// 閉じるときに縮む先の大きさ（ボタンに対する比率）。親のボタンもこの大きさから 100% へ戻す
    static let collapsedScale: CGFloat = 0.97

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
                    dx: buttonFrame.width * (1 - Self.collapsedScale) / 2,
                    dy: buttonFrame.height * (1 - Self.collapsedScale) / 2
                )
                : buttonFrame
            let frame = isExpanded ? expandedFrame : collapsedFrame

            ZStack(alignment: .topLeading) {
                // カードの外をタップしたら閉じる
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { close() }

                // 本物のアカウントボタンは後ろに表示したままなので、アイコンはカード側では描かない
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
        // アイコン変更のパネル（カードの上に、下からせり上がって重なる）
        .overlay { iconEditorLayer }
        .onAppear {
            // ボタンの丸いガラスから広がる
            // 広がりながら 101% まで大きくし、広がり終わったら 100% へ弾むように戻す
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
                    Group {
                        // ログイン中はアカウントの情報、未ログインのときはログイン方法を出す
                        if let account {
                            accountContent(account)
                        } else {
                            form
                        }
                    }
                    .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 24)
                }
                // 中の高さのときは中身をスクロールさせず、上下のドラッグでカードの高さを変える（標準シートと同じ動き）。
                // ログイン中の画面は中の高さに収まらないので、こうしないと上へのスワイプがスクロールに取られて大にならない
                .scrollDisabled(detent == .medium)
                .gesture(dragGesture(metrics: metrics, base: base), isEnabled: detent == .medium)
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

    /// つまみ・閉じるボタン・タイトル（ここをドラッグして高さを変える）
    private var header: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.secondary)
                .frame(width: 36, height: 5)
                .padding(.top, 8)

            ZStack {
                // ログイン中はアイコンと名前が見出しになるので、タイトルは出さない
                if account == nil {
                    Text("ログイン")
                        .font(.headline)
                }

                HStack {
                    Button {
                        close()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel("閉じる")

                    Spacer()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
    }

    /// ログイン方法のボタン（パスキー・Apple でサインイン）
    private var form: some View {
        VStack(spacing: 12) {
            // パスキーで続行するボタン
            Button {
                continueWithPasskey()
            } label: {
                ZStack {
                    Label("パスキーで続行", systemImage: "person.badge.key.fill")
                        .fontWeight(.semibold)
                        .opacity(isLoggingIn ? 0 : 1)
                    if isLoggingIn {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(isLoggingIn)

            // Apple でサインインするボタン。
            // 標準の SignInWithAppleButton は見た目を変えられないため、パスキーのボタンと同じガラスのボタンを自前で作る
            Button {
                continueWithApple()
            } label: {
                Label("Appleでサインイン", systemImage: "apple.logo")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            // Apple のガイドラインに合わせて黒いガラスにする
            .buttonStyle(.glassProminent)
            .tint(.black)
            .controlSize(.large)
            .disabled(isLoggingIn)

            // ログインに失敗したときのメッセージ
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }
        }
        .padding(.top, 8)
        .animation(.default, value: errorMessage)
    }

    // MARK: - ログイン中の画面

    /// ログイン中の画面（アイコン・表示名の変更、アカウントの情報、ログアウト）
    private func accountContent(_ account: Account) -> some View {
        VStack(spacing: 28) {
            VStack(spacing: 24) {
                avatarEditor(account)
                nameEditor(account)
            }

            // 保存に失敗したときのメッセージ
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
            }

            settingsSection("アカウント") {
                settingsRow(
                    "ユーザー名",
                    subtitle: "@\(account.username)",
                    systemImage: "person.text.rectangle.fill",
                    tint: .gray
                )
                if let email = account.email, !email.isEmpty {
                    rowDivider
                    settingsRow(email, systemImage: "envelope.fill", tint: .blue)
                }
            }

            settingsSection(nil) {
                Button {
                    isLogoutConfirming = true
                } label: {
                    settingsRow(
                        "ログアウト",
                        systemImage: "rectangle.portrait.and.arrow.right",
                        tint: .red,
                        titleColor: .red
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .confirmationDialog(
                    "ログアウトしますか？",
                    isPresented: $isLogoutConfirming,
                    titleVisibility: .visible
                ) {
                    Button("ログアウト", role: .destructive) { logout() }
                }
            }
        }
        .padding(.top, 8)
        .animation(.default, value: errorMessage)
        .onAppear { nameDraft = account.displayName }
    }

    /// アイコン変更のパネルと、その後ろの暗い幕。
    /// iOS のシートの中に写真ピッカーを埋め込むと、ピッカーがシートを画面いっぱいへ書き換えてしまうので、
    /// シートは使わず、同じ見た目のパネル（IconEditorPanel）をこの画面の上に自前で重ねる
    ///
    /// 下からせり上がる動きは、.transition(.move) や .offset ではなく、.position（レイアウトの位置）を
    /// 動かして作る。.move・.offset は描画の段階でずらすだけなので、ガラス（glassEffect）を付けた
    /// アイコンだけがずれずに最終位置に止まって見えてしまうため
    private var iconEditorLayer: some View {
        GeometryReader { geo in
            ZStack {
                if isIconEditorPresented {
                    // 後ろの暗い幕（標準のシートと同じように後ろを少し暗くし、カードのタップを止める）
                    Color.black.opacity(isIconEditorRaised ? 0.2 : 0)
                        .contentShape(Rectangle())
                        .onTapGesture {}
                }

                if isIconEditorPresented, let account {
                    IconEditorPanel(
                        account: account,
                        topInset: Self.windowSafeAreaTop,
                        bottomInset: Self.windowSafeAreaBottom,
                        onSave: { updated in store(updated) },
                        onClose: closeIconEditor
                    )
                    .frame(width: geo.size.width, height: geo.size.height)
                    // 下げているときは画面の外（すぐ下）に置き、上げると画面の位置へ動く
                    .position(
                        x: geo.size.width / 2,
                        y: geo.size.height * (isIconEditorRaised ? 0.5 : 1.5)
                    )
                    // 画面の外に置いた状態で一度描いてから、上げるアニメーションを始める
                    .onAppear {
                        withAnimation(Self.iconEditorAnimation) { isIconEditorRaised = true }
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    /// アイコン変更のパネルを下げてから外す
    private func closeIconEditor() {
        withAnimation(Self.iconEditorAnimation) {
            isIconEditorRaised = false
        } completion: {
            isIconEditorPresented = false
        }
    }

    /// アイコン（タップでアイコン変更のパネルを開く）
    private func avatarEditor(_ account: Account) -> some View {
        Button {
            // まず画面の外に置き（onAppear で上げる）
            isIconEditorRaised = false
            isIconEditorPresented = true
        } label: {
            AccountAvatar(account: account, size: 100)
                // 右下の鉛筆のボタン
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "pencil")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .glassEffect(.regular, in: Circle())
                        .offset(x: 6, y: 2)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("アイコンを変更")
    }

    /// 表示名の入力欄（中央に名前、右に鉛筆のボタン）
    private func nameEditor(_ account: Account) -> some View {
        HStack(spacing: 12) {
            // 右のボタンと同じ幅を左にも空けて、名前を真ん中に置く
            Color.clear.frame(width: 28, height: 1)

            TextField("表示名", text: $nameDraft)
                .font(.body.weight(.medium))
                .multilineTextAlignment(.center)
                .focused($isNameFocused)
                .submitLabel(.done)
                .onSubmit { isNameFocused = false }
                .disabled(isSavingName)

            Button {
                isNameFocused.toggle()
            } label: {
                Group {
                    if isSavingName {
                        ProgressView()
                    } else {
                        Image(systemName: isNameFocused ? "checkmark" : "pencil")
                            .font(.body.weight(.semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(isSavingName)
            .accessibilityLabel(isNameFocused ? "表示名を保存" : "表示名を変更")
        }
        .padding(.horizontal, 20)
        .frame(height: 60)
        // Liquid Glass の入力欄（触ると光って少し膨らむ）
        .glassEffect(.regular.interactive(), in: Capsule())
        .onChange(of: isNameFocused) { _, focused in
            if focused {
                // キーボードで入力欄が隠れないよう、カードを大きくする
                withAnimation(.smooth(duration: 0.35)) { detent = .large }
            } else {
                // 入力が終わったら（完了・チェック・ほかの場所のタップ）保存する
                saveName()
            }
        }
    }

    /// 見出し付きの設定のまとまり（角丸の背景に行を並べる）
    private func settingsSection<Content: View>(
        _ title: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 20)
            }
            VStack(spacing: 0) {
                content()
            }
            .background(
                Self.rowBackground,
                in: RoundedRectangle(cornerRadius: Self.rowCornerRadius, style: .continuous)
            )
        }
    }

    /// 設定の1行（色付きの四角いアイコン・タイトル・小さな説明）
    private func settingsRow(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String,
        tint: Color,
        titleColor: Color = .primary
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    /// 行の区切り線（アイコンの右から引く）
    private var rowDivider: some View {
        Divider().padding(.leading, 68)
    }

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
                let next: Detent?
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
    private static let flickVelocity: CGFloat = 800
    /// 中の高さから、中の高さのこの割合以上ゆっくり引き下げたら閉じる
    private static let closeDistanceRatio: CGFloat = 0.3
    /// 大の高さから、カードが中の高さのこの割合より低くなるまで引き下げたら、中を飛ばして閉じる
    private static let closeFromLargeRatio: CGFloat = 0.6

    /// 画面サイズから、中・大それぞれのカードの高さを出す
    private struct Metrics {
        let medium: CGFloat
        let large: CGFloat

        /// - Parameter size: 画面全体の大きさ（セーフエリアを含む）
        init(size: CGSize) {
            medium = size.height * 0.5
            // 大は、ステータスバー（ダイナミックアイランド）の下端から少し空けたところまで。
            // キーボード表示中はビュー側のセーフエリアが変わることがあるので、ウインドウの値を使う
            let top = AccountModal.windowSafeAreaTop + AccountModal.outerPadding
            // 画面の大きさが決まる前（0 のとき）にマイナスにならないよう、中より小さくしない
            large = max(size.height - top - AccountModal.outerPadding, medium)
        }

        /// 大より上へ引っ張ったときは、ゴムのように少しだけ伸びる
        func rubberBand(_ height: CGFloat) -> CGFloat {
            height > large ? large + (height - large) * 0.2 : height
        }
    }

    /// ウインドウの上側のセーフエリア（ステータスバー・ダイナミックアイランドの高さ）
    private static var windowSafeAreaTop: CGFloat {
        keyWindow?.safeAreaInsets.top ?? 62
    }

    /// ウインドウの下側のセーフエリア（ホームバーの高さ）
    private static var windowSafeAreaBottom: CGFloat {
        keyWindow?.safeAreaInsets.bottom ?? 34
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    // MARK: - 操作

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

    /// アカウントを端末に保存し直す（ContentView などほかの画面にも反映される）
    private func store(_ account: Account) {
        accountData = try? JSONEncoder().encode(account)
    }

    /// 入力した表示名をサーバーへ保存する。空・長すぎる・変わっていないときは送らない
    private func saveName() {
        guard let account, !isSavingName else { return }
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !name.isEmpty else {
            nameDraft = account.displayName
            return
        }
        guard name.count <= Self.maxNameLength else {
            errorMessage = "表示名は\(Self.maxNameLength)文字以内にしてください"
            nameDraft = account.displayName
            return
        }
        guard name != account.displayName else {
            nameDraft = name
            return
        }

        errorMessage = nil
        isSavingName = true
        Task {
            defer { isSavingName = false }
            do {
                try await AuthService.updateProfile(accountID: account.id, dispName: name)
                var updated = account
                updated.dispName = name
                store(updated)
                nameDraft = name
            } catch {
                errorMessage = error.localizedDescription
                nameDraft = account.displayName
            }
        }
    }

    /// カードを閉じてから、端末に保存したアカウントを消してログアウトする。
    /// 消すと ContentView が新規作成の画面へ切り替わるので、カードが縮み終わってから行う
    private func logout() {
        close {
            withAnimation(.smooth) { accountData = nil }
        }
    }

    /// 端末に保存されたパスキーでログインし、成功したらカードを閉じる
    private func continueWithPasskey() {
        guard !isLoggingIn else { return }
        errorMessage = nil
        isLoggingIn = true

        Task {
            defer { isLoggingIn = false }
            do {
                let account = try await PasskeyService.login()
                // ログイン状態を端末に残す（次にカードを開いたときはログイン中の画面になる）
                accountData = try? JSONEncoder().encode(account)
                onLogin?(account)
                close()
            } catch is CancellationError {
                // パスキーの選択をキャンセルしたときは何も表示しない
                #if DEBUG
                print("[Passkey] キャンセルされました")
                #endif
            } catch {
                #if DEBUG
                // Xcode のデバッグエリアに、エラーの種類・ドメイン・コードまで詳しく出す
                let nsError = error as NSError
                print("""
                    [Passkey] ログインに失敗しました
                      error: \(error)
                      domain: \(nsError.domain) / code: \(nsError.code)
                      userInfo: \(nsError.userInfo)
                    """)
                #endif
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Apple でサインインする。
    /// TODO: サーバーのデータベースができたら、ASAuthorizationAppleIDProvider のリクエスト（scopes: fullName, email）を
    /// ASAuthorizationController で実行し、受け取った identityToken をサーバーへ送ってアカウントを受け取り、
    /// onLogin?(account) → close() を呼ぶ。
    /// 実際に動かすには、ターゲットの Signing & Capabilities に「Sign in with Apple」を追加する必要がある
    private func continueWithApple() {
        guard !isLoggingIn else { return }
        errorMessage = nil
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

/// === アカウントのアイコン ===
/// iconUrl の画像を丸く表示する。data: URL（アプリから保存したもの）と http(s) の URL の両方に対応する。
/// 画像がない・読めないときは、グレーの丸に人のマークを出す
struct AccountAvatar: View {
    /// アイコンとして保存するときの一辺のピクセル数
    static let uploadSide: CGFloat = 256

    let account: Account
    var size: CGFloat

    var body: some View {
        Group {
            if let image = Self.decodeDataURL(account.iconUrl) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let url = account.iconUrl.flatMap(URL.init(string:)),
                      url.scheme == "http" || url.scheme == "https" {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    /// 画像がないときのアイコン
    private var placeholder: some View {
        ZStack {
            Circle().fill(Color(.systemGray4).gradient)
            Image(systemName: "person.fill")
                .font(.system(size: size * 0.45))
                .foregroundStyle(.white)
        }
    }

    /// "data:image/jpeg;base64,..." の形の文字列から画像を取り出す（それ以外は nil）
    static func decodeDataURL(_ string: String?) -> UIImage? {
        guard let string, string.hasPrefix("data:"),
              let comma = string.firstIndex(of: ",")
        else { return nil }
        return Data(base64Encoded: String(string[string.index(after: comma)...]))
            .flatMap(UIImage.init(data:))
    }
}

private extension Account {
    /// 表示名（未設定のときはユーザー名）
    var displayName: String {
        if let dispName, !dispName.isEmpty { return dispName }
        return username
    }
}

extension UIImage {
    /// crop の範囲（写真の座標の正方形）を切り抜いて side × side ピクセルに縮め、JPEG の data: URL にする。
    /// crop を省いたときは、真ん中を正方形に切り抜く
    func iconDataURL(side: CGFloat, crop: CGRect? = nil) -> String? {
        let shortSide = min(size.width, size.height)
        let crop = crop ?? CGRect(
            x: (size.width - shortSide) / 2,
            y: (size.height - shortSide) / 2,
            width: shortSide,
            height: shortSide
        )
        let scale = side / crop.width

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(
            size: CGSize(width: side, height: side),
            format: format
        ).image { _ in
            // 切り抜く範囲の左上が原点に来るようにずらして描く。
            // draw(in:) は写真の向き（imageOrientation）も反映して描く
            draw(in: CGRect(
                x: -crop.minX * scale,
                y: -crop.minY * scale,
                width: size.width * scale,
                height: size.height * scale
            ))
        }

        guard let jpeg = resized.jpegData(compressionQuality: 0.8) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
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

#Preview {
    ZStack {
        // ガラスの見え方を確認するため、後ろに色を敷く
        LinearGradient(colors: [.teal, .green], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        AccountModal(sourceFrame: CGRect(x: 330, y: 760, width: 50, height: 50))
    }
}
