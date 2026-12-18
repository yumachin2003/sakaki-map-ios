//
//  RegisterView.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/16.
//

import SwiftUI

/// === アカウント新規作成の画面 ===
/// 未ログインでアプリを開いたときに、最初に全画面で表示する。
/// パスキーまたは Apple アカウントで登録する（ボタンの見た目はログイン画面と同じ）。
/// クロスチェック版（ServerConfig.usesPasswordLogin）では、ユーザー名とパスワードで登録・ログインする。
/// 新規登録が終わったら、同じ画面のまま「表示名 → アイコン」の順に1つずつ決めるステップへ進む
struct RegisterView: View {
    /// 登録またはログインに成功したときに呼ばれる（受け取ったアカウントを親へ渡す）
    var onComplete: (Account) -> Void = { _ in }

    /// 今出している画面
    private enum Step {
        /// 新規登録・ログインのボタン
        case welcome
        /// 表示名を決める
        case name
        /// アイコンを決める
        case icon
    }

    @State private var step: Step = .welcome
    @State private var isProcessing = false
    @State private var errorMessage: String?
    /// ログイン用のボタンを出しているか（false のときは新規登録用のボタン）
    @State private var isLoginMode = false

    /// 入力中のユーザー名・パスワード（クロスチェック版のみ）
    @State private var usernameDraft = ""
    @State private var passwordDraft = ""

    /// 新規登録したばかりのアカウント（表示名・アイコンを保存する相手）
    @State private var registeredAccount: Account?
    /// 入力中の表示名
    @State private var nameDraft = ""
    @FocusState private var isNameFocused: Bool
    /// アイコンのステップの状態（選んだ写真と切り抜き位置）。
    /// 最後の「はじめる」で、切り抜いた範囲を data: URL にして表示名と一緒に保存する。
    /// アカウント画面のアイコン変更のパネル（IconEditorPanel）と同じ部品を使う
    @State private var iconEditor = IconEditorModel()

    /// 表示名の最大文字数（サーバーの disp_name 列の長さ）
    private static let maxNameLength = 30

    /// 入力した表示名（前後の空白を除いたもの）
    private var trimmedName: String {
        nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        // どのステップも「上：見出し / 下：操作する部分」の同じ並びにして、上下を別々に入れ替える。
        // 画面全体を丸ごと入れ替えると、表示名 → アイコンで見出しの位置が飛ぶため、
        // 下の部分の高さの変化に合わせて見出しがなめらかに上へ移るようにしている
        VStack(spacing: 0) {
            // 上：見出し（下の部分を除いた残りの高さの中央に置く）
            ZStack {
                Group {
                    switch step {
                    case .welcome: welcomeTitle
                    case .name: nameTitle
                    case .icon: iconTitle
                    }
                }
                .transition(.blurReplace)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // アイコンの画面では、丸の外（上側の何もないところや文字の上）をつまんでも拡大・縮小できるようにする
            .iconEditorOutsidePinch(iconEditor, isEnabled: step == .icon && !isProcessing)

            // 下：ボタン・入力欄・写真のシート
            switch step {
            case .welcome:
                buttons
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .transition(.blurReplace)
            case .name:
                nameForm
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .transition(.blurReplace)
            case .icon:
                // 画面の 2/3 の高さの写真のシート。下からせり上がって出てくる（ボタンはその上に重ねる）
                IconPhotoSheet(model: iconEditor)
                    .disabled(isProcessing)
                    .overlay(alignment: .bottom) {
                        iconButtons
                            .padding(.horizontal, 20)
                            .padding(.bottom, 8)
                    }
                    .containerRelativeFrame(.vertical) { height, _ in height * Self.photoSheetRatio }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // アイコンの画面ではキーボードの高さを無視する。
        // 表示名の画面から進むと、キーボードが下がりきるまで見出しの場所が押し縮められて、
        // 下がるのに合わせて見出しがもう一度動いてしまうため
        .ignoresSafeArea(.keyboard, edges: step == .icon ? .bottom : [])
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // アイコンの画面では、左上に表示名の画面へ戻るボタンを出す
        .overlay(alignment: .topLeading) {
            if step == .icon {
                Button {
                    goTo(.name)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .disabled(isProcessing)
                .accessibilityLabel("表示名に戻る")
                .padding(.leading, 16)
                .padding(.top, 8)
                .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.4), value: step)
        // ガラスのボタンが見えるよう、うっすら色の付いた背景を敷く
        .background {
            LinearGradient(
                colors: [
                    .teal.opacity(0.35),
                    .green.opacity(0.2),
                    Color(.systemBackground),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }

    // MARK: - ボタン

    /// 最初の画面の見出し（アプリのアイコンと名前）
    private var welcomeTitle: some View {
        VStack(spacing: 16) {
            Image(systemName: "map.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .frame(width: 104, height: 104)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28))

            Text("さかき思い出マップ")
                .font(.largeTitle.bold())
        }
    }

    /// 登録方法のボタン（ログイン画面と同じデザイン）。
    /// 「アカウントをお持ちの方はログイン」を押すと、同じ場所がログイン用のボタンに切り替わる
    private var buttons: some View {
        VStack(spacing: 12) {
            // クロスチェック版は、ボタンの上にユーザー名とパスワードの入力欄を出す
            if ServerConfig.usesPasswordLogin {
                PasswordFields(
                    username: $usernameDraft,
                    password: $passwordDraft,
                    isNewAccount: !isLoginMode,
                    onReturn: submitWithPassword
                )
                .disabled(isProcessing)
            }

            // パスキー（クロスチェック版はパスワード）で登録・ログインするボタン
            Button {
                if ServerConfig.usesPasswordLogin {
                    submitWithPassword()
                } else if isLoginMode {
                    loginWithPasskey()
                } else {
                    registerWithPasskey()
                }
            } label: {
                ZStack {
                    Label(primaryButtonTitle, systemImage: primaryButtonImage)
                        .fontWeight(.semibold)
                        // 文字数の違う文言を1文字ずつ回すとガタつくので、ボタンの中で丸ごとぼかして入れ替える
                        .id(isLoginMode)
                        .transition(.blurReplace)
                        .opacity(isProcessing ? 0 : 1)
                    if isProcessing {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(isProcessing || (ServerConfig.usesPasswordLogin && !isCredentialValid))

            // Apple でサインアップ・サインインするボタン。
            // クロスチェック版は、キーボードを出しても見出しが収まるよう出さない（まだ動かないボタンのため）
            if !ServerConfig.usesPasswordLogin {
                appleButton
            }

            // 失敗したときのメッセージ
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }

            // 新規登録とログインのボタンを切り替える
            Button {
                // エラーの消え方もボタンの入れ替えと同じ動きにそろえる
                withAnimation(.smooth(duration: 0.35)) {
                    errorMessage = nil
                    isLoginMode.toggle()
                }
            } label: {
                // リンクの文字は長さが大きく変わるので、重ねたままぼかして入れ替える
                ZStack {
                    Text(isLoginMode ? "はじめての方は新規登録" : "アカウントをお持ちの方はログイン")
                        .id(isLoginMode)
                        .transition(.blurReplace)
                }
            }
            .font(.footnote)
            .disabled(isProcessing)
            .padding(.top, 4)
        }
        // ログインとの切り替えでエラーが消えるときに、別の動きが混ざらないよう同じカーブにそろえる
        .animation(.smooth(duration: 0.35), value: errorMessage)
    }

    /// 一番上のボタンの文言
    private var primaryButtonTitle: String {
        if ServerConfig.usesPasswordLogin {
            isLoginMode ? "ログイン" : "新規登録"
        } else {
            isLoginMode ? "パスキーでログイン" : "パスキーで登録"
        }
    }

    /// 一番上のボタンのアイコン
    private var primaryButtonImage: String {
        if ServerConfig.usesPasswordLogin {
            isLoginMode ? "person.crop.circle.badge.checkmark" : "person.crop.circle.badge.plus"
        } else {
            "person.badge.key.fill"
        }
    }

    /// Apple でサインアップ・サインインするボタン
    private var appleButton: some View {
        Button {
            if isLoginMode {
                signInWithApple()
            } else {
                signUpWithApple()
            }
        } label: {
            ZStack {
                Label(
                    isLoginMode ? "Appleでサインイン" : "Appleでサインアップ",
                    systemImage: "apple.logo"
                )
                .fontWeight(.semibold)
                .id(isLoginMode)
                .transition(.blurReplace)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        // Apple のガイドラインに合わせて黒いガラスにする
        .buttonStyle(.glassProminent)
        .tint(.black)
        .controlSize(.large)
        .disabled(isProcessing)
    }

    /// 入力したユーザー名（前後の空白を除いたもの）
    private var trimmedUsername: String {
        usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// ユーザー名とパスワードがどちらも入力されているか
    private var isCredentialValid: Bool {
        !trimmedUsername.isEmpty && !passwordDraft.isEmpty
    }

    // MARK: - 表示名を決めるステップ

    /// 表示名のステップの見出し
    private var nameTitle: some View {
        stepTitle(
            "表示名を決めましょう",
            message: "思い出に表示される名前です。\nあとからアカウントの画面で変更できます。"
        ) {
            Image(systemName: "character.cursor.ibeam")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
                .frame(width: 104, height: 104)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28))
        }
    }

    /// 表示名の入力欄と、次へ・スキップのボタン
    private var nameForm: some View {
        VStack(spacing: 12) {
            // Liquid Glass の入力欄（触ると光って少し膨らむ）
            TextField("例：さかき たろう", text: $nameDraft)
                .font(.body.weight(.medium))
                .multilineTextAlignment(.center)
                .focused($isNameFocused)
                .submitLabel(.next)
                .onSubmit {
                    if isNameValid { goTo(.icon) }
                }
                .padding(.horizontal, 20)
                .frame(height: 56)
                .glassEffect(.regular.interactive(), in: Capsule())

            // 文字数（上限を超えたら赤くする）
            Text("\(trimmedName.count) / \(Self.maxNameLength)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(trimmedName.count > Self.maxNameLength ? .red : .secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 12)

            Button {
                goTo(.icon)
            } label: {
                Text("次へ")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(!isNameValid)

            // 表示名を決めずにアイコンへ進む（サーバーではユーザー名が表示名になっている）
            Button("あとで決める") {
                nameDraft = ""
                goTo(.icon)
            }
            .font(.footnote)
            .padding(.top, 4)
        }
        .onAppear { isNameFocused = true }
    }

    /// 表示名が空でなく、文字数の上限以内か
    private var isNameValid: Bool {
        !trimmedName.isEmpty && trimmedName.count <= Self.maxNameLength
    }

    // MARK: - アイコンを決めるステップ

    /// アイコンのステップの見出し（上側の領域）。
    /// 下側には写真を選ぶシート（IconPhotoSheet）を並べ、
    /// はじめる・あとで決めるのボタンはシートの写真の上に浮かべる（body を参照）
    @ViewBuilder
    private var iconTitle: some View {
        if let account = registeredAccount {
            IconEditorHeader(
                model: iconEditor,
                account: account,
                title: "アイコンを決めましょう",
                message: "下の写真から選んでください。\nあとからアカウントの画面で変更できます。",
                errorMessage: errorMessage
            )
        }
    }

    /// 写真のシートが画面の高さに占める割合（上の残りに大きなアイコンと見出しが収まるようにする）
    private static let photoSheetRatio: CGFloat = 0.58

    /// はじめる・スキップのボタン。写真の上に浮かぶので、どちらもガラスのボタンにして横に並べる
    private var iconButtons: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                // アイコンを決めずに進む（表示名を入力していれば、それだけ保存する）
                Button {
                    finish(withIcon: false)
                } label: {
                    Text("あとで決める")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(isProcessing || iconEditor.isLoading)

                Button {
                    finish(withIcon: true)
                } label: {
                    ZStack {
                        Text("はじめる")
                            .fontWeight(.semibold)
                            .opacity(isProcessing ? 0 : 1)
                        if isProcessing {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                // 写真を選ぶまでは押せない（選ばずに進むときは「あとで決める」）
                .disabled(isProcessing || iconEditor.isLoading || iconEditor.image == nil)
            }
        }
    }

    /// 表示名のステップの見出し（上に絵、下にタイトルと説明。アイコンのステップの IconEditorHeader と同じ並び）
    private func stepTitle<Artwork: View>(
        _ title: String,
        message: String,
        @ViewBuilder artwork: () -> Artwork
    ) -> some View {
        VStack(spacing: 16) {
            artwork()

            VStack(spacing: 8) {
                Text(title)
                    .font(.title.bold())
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 20)
    }

    // MARK: - 操作

    /// 別のステップへ切り替える（キーボードは閉じる）
    private func goTo(_ next: Step) {
        isNameFocused = false
        errorMessage = nil
        step = next
    }

    /// パスキーでアカウントを新規登録し、成功したら表示名を決めるステップへ進む。
    /// サーバーはパスワードが必須なので、ランダムな文字列を自動で登録している（PasskeyService.register()）
    private func registerWithPasskey() {
        guard !isProcessing else { return }
        errorMessage = nil
        isProcessing = true

        Task {
            defer { isProcessing = false }
            do {
                let account = try await PasskeyService.register()
                startProfileSteps(for: account)
            } catch is CancellationError {
                // パスキーの作成をキャンセルしたときは何も表示しない
            } catch {
                #if DEBUG
                // Xcode のデバッグエリアに、エラーの種類・ドメイン・コードまで詳しく出す
                let nsError = error as NSError
                print("""
                    [Passkey] 新規登録に失敗しました
                      error: \(error)
                      domain: \(nsError.domain) / code: \(nsError.code)
                      userInfo: \(nsError.userInfo)
                    """)
                #endif
                errorMessage = error.localizedDescription
            }
        }
    }

    /// 新規登録したアカウントの、表示名を決めるステップへ進む
    private func startProfileSteps(for account: Account) {
        // 表示名はまだユーザー名と同じ（パスキーのときは自動の user_xxxx）なので、入力欄は空にしておく
        nameDraft = ""
        iconEditor = IconEditorModel()
        registeredAccount = account
        step = .name
    }

    /// 入力したユーザー名とパスワードで、新規登録またはログインする（クロスチェック版）。
    /// 新規登録が成功したら表示名を決めるステップへ進み、ログインが成功したら親へアカウントを渡す
    private func submitWithPassword() {
        guard !isProcessing, isCredentialValid else { return }
        errorMessage = nil
        isProcessing = true
        let username = trimmedUsername
        let password = passwordDraft

        Task {
            defer { isProcessing = false }
            do {
                if isLoginMode {
                    let account = try await AuthService.login(username: username, password: password)
                    onComplete(account)
                } else {
                    let account = try await AuthService.register(username: username, password: password)
                    startProfileSteps(for: account)
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// 入力した表示名と選んだアイコンをまとめてサーバーへ保存し、保存できたら親へアカウントを渡す。
    /// 決めていない方は送らない。どちらも決めていないときは、何も送らずにそのまま進む
    /// - Parameter withIcon: 選んだアイコンも保存するか（「あとで決める」のときは false）
    private func finish(withIcon: Bool) {
        guard let account = registeredAccount, !isProcessing, !iconEditor.isLoading else { return }
        let name = trimmedName
        // 丸の中に見えている範囲を切り抜いて、保存する大きさのアイコンにする
        let iconDraft = withIcon ? iconEditor.makeIconURL() : nil

        guard !name.isEmpty || iconDraft != nil else {
            onComplete(account)
            return
        }

        errorMessage = nil
        isProcessing = true
        Task {
            defer { isProcessing = false }
            do {
                try await AuthService.updateProfile(
                    accountID: account.id,
                    dispName: name.isEmpty ? nil : name,
                    iconUrl: iconDraft
                )
                var updated = account
                if !name.isEmpty { updated.dispName = name }
                if let iconDraft {
                    updated.iconUrl = iconDraft
                    // あとでアカウント画面から編集するとき、写真全体から調整し直せるよう元の写真を端末に残す
                    iconEditor.saveOriginal(iconUrl: iconDraft, accountID: account.id)
                }
                onComplete(updated)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Apple アカウントでサインアップする。
    /// TODO: サーバー側の対応ができたら、ログイン画面の continueWithApple() と合わせて実装する
    private func signUpWithApple() {
        guard !isProcessing else { return }
        errorMessage = nil
    }

    /// Apple アカウントでサインインする。
    /// TODO: サーバー側の対応ができたら、ログイン画面の continueWithApple() と合わせて実装する
    private func signInWithApple() {
        guard !isProcessing else { return }
        errorMessage = nil
    }

    /// 端末に保存されたパスキーでログインし、成功したら親へアカウントを渡す
    private func loginWithPasskey() {
        guard !isProcessing else { return }
        errorMessage = nil
        isProcessing = true

        Task {
            defer { isProcessing = false }
            do {
                let account = try await PasskeyService.login()
                onComplete(account)
            } catch is CancellationError {
                // パスキーの選択をキャンセルしたときは何も表示しない
            } catch {
                #if DEBUG
                print("[Passkey] ログインに失敗しました: \(error)")
                #endif
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    RegisterView()
}
