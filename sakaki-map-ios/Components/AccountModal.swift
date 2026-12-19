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
/// クロスチェック版（ServerConfig.usesPasswordLogin）では、ユーザー名とパスワードでログインする。
/// カードの見た目・動き（ボタンから広がる・中/大の高さ・ドラッグ）は GlassCardModal で共通にしている
struct AccountModal: View {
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
    /// 入力中のユーザー名・パスワード（クロスチェック版のみ）
    @State private var usernameDraft = ""
    @State private var passwordDraft = ""
    /// ログアウトの確認を出しているか
    @State private var isLogoutConfirming = false
    /// 「オフライン投稿をしない」の設定（オンのときは、オフラインで投稿できなかった思い出を下書きに保存する）
    @AppStorage(OfflinePostQueue.disabledKey) private var disablesOfflinePosting = false
    /// 設定の「送信待ちの思い出」の下に、送信待ちの一覧を開いているか
    @State private var isPendingListExpanded = false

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

    /// カードが止まる高さ（表示名の入力中は大にする）
    @State private var detent: GlassCard.Detent = .medium

    /// 閉じるときに縮む先の大きさ（ボタンに対する比率）。親のボタンもこの大きさから 100% へ戻す
    static let collapsedScale = GlassCard.collapsedScale

    var body: some View {
        GlassCardModal(
            sourceFrame: sourceFrame,
            // ログイン中はアイコンと名前が見出しになるので、タイトルは出さない
            title: account == nil ? "ログイン" : nil,
            detent: $detent,
            onCollapse: onCollapse,
            onCloseStart: onCloseStart
        ) { close in
            // ログイン中はアカウントの情報、未ログインのときはログイン方法を出す
            if let account {
                accountContent(account, close: close)
            } else {
                form(close: close)
            }
        }
        // アイコン変更のパネル（カードの上に、下からせり上がって重なる）
        .overlay { iconEditorLayer }
    }

    /// ログイン方法のボタン（パスキー・Apple でサインイン。クロスチェック版はユーザー名とパスワード）
    private func form(close: GlassCardCloser) -> some View {
        VStack(spacing: 12) {
            if ServerConfig.usesPasswordLogin {
                passwordForm(close: close)
            } else {
                // パスキーで続行するボタン
                Button {
                    continueWithPasskey(close: close)
                } label: {
                    loginButtonLabel("パスキーで続行", systemImage: "person.badge.key.fill")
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
            }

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

    /// ユーザー名とパスワードの入力欄と、ログインのボタン（クロスチェック版）
    @ViewBuilder
    private func passwordForm(close: GlassCardCloser) -> some View {
        PasswordFields(
            username: $usernameDraft,
            password: $passwordDraft,
            onReturn: { continueWithPassword(close: close) },
            onFocusChange: { focused in
                // キーボードで入力欄が隠れないよう、カードを大きくする
                if focused {
                    withAnimation(.smooth(duration: 0.35)) { detent = .large }
                }
            }
        )
        .disabled(isLoggingIn)

        Button {
            continueWithPassword(close: close)
        } label: {
            loginButtonLabel("ログイン", systemImage: "person.crop.circle.badge.checkmark")
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .disabled(isLoggingIn || !isCredentialValid)
    }

    /// ログインのボタンの中身（ログイン中はくるくるに入れ替える）
    private func loginButtonLabel(_ title: String, systemImage: String) -> some View {
        ZStack {
            Label(title, systemImage: systemImage)
                .fontWeight(.semibold)
                .opacity(isLoggingIn ? 0 : 1)
            if isLoggingIn {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    /// ユーザー名とパスワードがどちらも入力されているか
    private var isCredentialValid: Bool {
        !usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !passwordDraft.isEmpty
    }

    // MARK: - ログイン中の画面

    /// ログイン中の画面（アイコン・表示名の変更、アカウントの情報、ログアウト）
    private func accountContent(_ account: Account, close: GlassCardCloser) -> some View {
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

            settingsSection("設定") {
                toggleRow(
                    "オフライン投稿をしない",
                    subtitle: disablesOfflinePosting
                        ? "オフラインのときは投稿せず、下書きに保存します"
                        : "オフラインのときもピンを立て、オンラインになったら自動で送信します",
                    systemImage: "icloud.slash.fill",
                    tint: .orange,
                    isOn: $disablesOfflinePosting
                )
                // オフラインで投稿して、まだ送れていない思い出（押すと下に一覧を開く）
                let pending = OfflinePostQueue.shared.pending(for: account.id)
                if !pending.isEmpty {
                    rowDivider
                    Button {
                        withAnimation(.smooth(duration: 0.3)) { isPendingListExpanded.toggle() }
                    } label: {
                        settingsRow(
                            "送信待ちの思い出 \(pending.count)件",
                            subtitle: NetworkMonitor.shared.isOnline ? "まもなく送信します" : "オンラインになると自動で送信します",
                            systemImage: "icloud.and.arrow.up.fill",
                            tint: .blue
                        )
                        // 右端の矢印（開いているときは下向き）
                        .overlay(alignment: .trailing) {
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(isPendingListExpanded ? 90 : 0))
                                .padding(.trailing, 20)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(isPendingListExpanded ? "送信待ちの一覧を閉じる" : "送信待ちの一覧を開く")

                    if isPendingListExpanded {
                        ForEach(pending) { post in
                            rowDivider
                            pendingRow(post)
                        }
                    }
                }
            }

            #if DEBUG && !CROSSCHECK
            // Debug ビルドだけのデバッグ用の設定
            settingsSection("デバッグ") {
                toggleRow(
                    "オフラインにする",
                    subtitle: "通信できる状態でも、オフラインのときと同じように動かします（Debug ビルドのみ）",
                    systemImage: "wifi.slash",
                    tint: .gray,
                    isOn: Binding(
                        get: { NetworkMonitor.shared.isSimulatingOffline },
                        set: { NetworkMonitor.shared.isSimulatingOffline = $0 }
                    )
                )
            }
            #endif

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
                    Button("ログアウト", role: .destructive) { logout(close: close) }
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
                        topInset: GlassCard.windowSafeAreaTop,
                        bottomInset: GlassCard.windowSafeAreaBottom,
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
            rowIcon(systemImage, tint: tint)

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

    /// 右端にトグルのある設定の1行（説明は折り返して全部出す）
    private func toggleRow(
        _ title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 14) {
                rowIcon(systemImage, tint: tint)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .animation(.default, value: isOn.wrappedValue)
    }

    /// 送信待ちの一覧の1行（名前・説明の始め・投稿した日時）。上の行のタイトルと左端を揃える
    private func pendingRow(_ post: PendingMemory) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(post.name)
                .lineLimit(1)
            if let detail = post.detail, !detail.isEmpty {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Text(post.createdAt, format: .relative(presentation: .named))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 68)
        .padding(.trailing, 20)
        .padding(.vertical, 12)
        .transition(.opacity)
    }

    /// 設定の行の、色付きの四角いアイコン
    private func rowIcon(_ systemImage: String, tint: Color) -> some View {
        Image(systemName: systemImage)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// 行の区切り線（アイコンの右から引く）
    private var rowDivider: some View {
        Divider().padding(.leading, 68)
    }

    // MARK: - 操作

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
    private func logout(close: GlassCardCloser) {
        close {
            withAnimation(.smooth) { accountData = nil }
        }
    }

    /// 端末に保存されたパスキーでログインし、成功したらカードを閉じる
    private func continueWithPasskey(close: GlassCardCloser) {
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

    /// 入力したユーザー名とパスワードでログインし、成功したらカードを閉じる（クロスチェック版）
    private func continueWithPassword(close: GlassCardCloser) {
        guard !isLoggingIn, isCredentialValid else { return }
        errorMessage = nil
        isLoggingIn = true
        let username = usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = passwordDraft

        Task {
            defer { isLoggingIn = false }
            do {
                let account = try await AuthService.login(username: username, password: password)
                // ログイン状態を端末に残す（次にカードを開いたときはログイン中の画面になる）
                accountData = try? JSONEncoder().encode(account)
                passwordDraft = ""
                onLogin?(account)
                close()
            } catch {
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

#Preview {
    ZStack {
        // ガラスの見え方を確認するため、後ろに色を敷く
        LinearGradient(colors: [.teal, .green], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        AccountModal(sourceFrame: CGRect(x: 330, y: 760, width: 50, height: 50))
    }
}
