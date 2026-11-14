//
//  AccountModal.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/09.
//

import SwiftUI

/// === アカウントボタンから出てくるガラスのカード ===
/// ユーザー名とパスワードを入力してログインする画面。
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

    @State private var username = ""
    @State private var password = ""
    @State private var isLoggingIn = false
    @State private var errorMessage: String?

    /// どの入力欄にフォーカスがあるか
    private enum Field { case username, password }
    @FocusState private var focusedField: Field?

    /// カードが止まる高さ（標準シートの .medium / .large に相当）
    private enum Detent { case medium, large }
    @State private var detent: Detent = .medium
    /// ヘッダーをドラッグしている量（下向きが正）
    @State private var dragTranslation: CGFloat = 0
    /// カードとして広がっているか（false のときはボタンの位置・形に縮んでいる）
    @State private var isExpanded = false
    /// 閉じるアニメーション中か（二重に閉じないようにする）
    @State private var isClosing = false

    /// カードの角丸（画面の角に沿うように、外側の余白ぶん小さくしている）
    private static let cornerRadius: CGFloat = 48
    /// 画面の端からカードまでの余白
    private static let outerPadding: CGFloat = 8

    /// 両方入力されていて、通信中でないときだけログインできる
    private var canLogin: Bool {
        !username.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty
            && !isLoggingIn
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
            let collapsedFrame = sourceFrame == .zero
                ? CGRect(x: geo.size.width / 2 - 25, y: geo.size.height - 80, width: 50, height: 50)
                : sourceFrame
            let frame = isExpanded ? expandedFrame : collapsedFrame

            ZStack(alignment: .topLeading) {
                // カードの外をタップしたら閉じる
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { close() }

                card(
                    frame: frame,
                    contentSize: expandedFrame.size,
                    collapsedRadius: collapsedFrame.height / 2,
                    metrics: metrics,
                    base: base
                )
            }
        }
        // 画面全体（ステータスバー・ホームバー・キーボードの領域も含む）を座標の基準にする。
        // キーボードが出てもカードの位置と高さは変えない（入力欄は上の方にあるので隠れない）
        .ignoresSafeArea()
        .onAppear {
            // ボタンの丸いガラスから広がる
            withAnimation(.spring(duration: 0.45, bounce: 0.15)) { isExpanded = true }
        }
        // 入力を始めたら大きくする（標準シートと同じ）
        .onChange(of: focusedField) {
            if focusedField != nil {
                withAnimation(.smooth(duration: 0.35)) { detent = .large }
            }
        }
    }

    // MARK: - カード

    /// ガラスのカード。中身は広がったときの大きさで組んでおき、枠だけを変形させる
    private func card(
        frame: CGRect,
        contentSize: CGSize,
        collapsedRadius: CGFloat,
        metrics: Metrics,
        base: CGFloat
    ) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: isExpanded ? Self.cornerRadius : collapsedRadius,
            style: .continuous
        )

        return ZStack(alignment: .top) {
            // カードの中身（縮んでいる間は消しておく）
            VStack(spacing: 0) {
                header
                    .contentShape(Rectangle())
                    .gesture(dragGesture(metrics: metrics, base: base))

                ScrollView {
                    form
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .frame(width: contentSize.width, height: contentSize.height, alignment: .top)
            // 上端だけ透けた不透明な背景。縁の反射が見えるよう、ガラスより少し内側に収める
            .background {
                TopFadeBackground()
                    .clipShape(
                        RoundedRectangle(cornerRadius: Self.cornerRadius - 1.5, style: .continuous)
                    )
                    .padding(1.5)
            }
            .opacity(isExpanded ? 1 : 0)

            // 縮んでいる間だけ、ボタンと同じアイコンを見せる
            Image(systemName: "person.fill")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: frame.width, height: frame.height)
                .opacity(isExpanded ? 0 : 1)
        }
        .frame(width: frame.width, height: frame.height, alignment: .top)
        .clipShape(shape)
        // Siri のような、縁で光が屈折する透明なガラス
        .glassEffect(.clear, in: shape)
        .offset(x: frame.minX, y: frame.minY)
    }

    /// つまみ・閉じるボタン・タイトル（ここをドラッグして高さを変える）
    private var header: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.secondary)
                .frame(width: 36, height: 5)
                .padding(.top, 8)

            ZStack {
                Text("ログイン")
                    .font(.headline)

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

    /// ユーザー名・パスワード・ログインボタン
    private var form: some View {
        VStack(spacing: 16) {
            GlassEffectContainer(spacing: 16) {
                VStack(spacing: 12) {
                    // ユーザー名の入力欄
                    HStack(spacing: 8) {
                        Image(systemName: "person")
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                        TextField("ユーザー名", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .username)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .password }
                    }
                    .padding(16)
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 25))

                    // パスワードの入力欄
                    HStack(spacing: 8) {
                        Image(systemName: "lock")
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                        SecureField("パスワード", text: $password)
                            .textContentType(.password)
                            .focused($focusedField, equals: .password)
                            .submitLabel(.go)
                            .onSubmit { login() }
                    }
                    .padding(16)
                    .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 25))
                }
            }

            // ログインに失敗したときのメッセージ
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }

            // ログインボタン
            Button {
                login()
            } label: {
                ZStack {
                    Text("ログイン")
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
            .disabled(!canLogin)
            .padding(.top, 8)
        }
        .animation(.default, value: errorMessage)
    }

    // MARK: - ドラッグ

    /// ヘッダーのドラッグで、中・大の切り替えと下スワイプでの閉じるを行う
    private func dragGesture(metrics: Metrics, base: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard !isClosing else { return }
                dragTranslation = value.translation.height
            }
            .onEnded { value in
                guard !isClosing else { return }
                // 指を離した勢いも含めて、最終的に止まりそうな高さで判定する
                let predicted = base - value.predictedEndTranslation.height

                // 中の高さの半分より下まで投げたら閉じる
                if predicted < metrics.medium * 0.5 {
                    close()
                    return
                }

                withAnimation(.smooth(duration: 0.35)) {
                    let toLarge = abs(predicted - metrics.large) < abs(predicted - metrics.medium)
                    detent = toLarge ? .large : .medium
                    dragTranslation = 0
                }
                // 小さくしたときはキーボードを閉じる
                if detent == .medium { focusedField = nil }
            }
    }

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
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        return window?.safeAreaInsets.top ?? 62
    }

    // MARK: - 操作

    /// キーボードを閉じ、ボタンの位置へ縮めてからカードを閉じる
    private func close() {
        guard !isClosing else { return }
        isClosing = true
        focusedField = nil

        withAnimation(.smooth(duration: 0.35)) {
            isExpanded = false
            dragTranslation = 0
        } completion: {
            // 縮み終わったら、表示の入れ物はアニメーションなしで外す
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { dismiss() }
        }
    }

    /// 入力内容で /api/login を叩き、成功したらカードを閉じる
    private func login() {
        guard canLogin else { return }
        focusedField = nil
        errorMessage = nil
        isLoggingIn = true

        let name = username.trimmingCharacters(in: .whitespaces)
        Task {
            defer { isLoggingIn = false }
            do {
                let account = try await AuthService.login(username: name, password: password)
                onLogin?(account)
                close()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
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
