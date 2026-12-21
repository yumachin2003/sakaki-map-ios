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
    /// ログイン用のボタンを出しているか（false のときは新規登録用のボタン）。
    /// アカウントを持っている人が間違えて新しいアカウントを作らないよう、最初はログイン用のボタンを出す
    @State private var isLoginMode = true
    /// 「新しいアカウントを作りますか？」の確認に出す説明（nil のときは確認を出していない）。
    /// 保存済みのパスキーがあるのに、ログインのシートをキャンセルしたときなどに出す
    @State private var newAccountConfirmation: String?
    /// 前にパスキーでログイン・登録したことのあるアカウント（「このアカウントがあります」の確認に出す）
    @State private var knownAccounts: [KnownAccountStore.KnownAccount] = []
    /// 「このアカウントがあります」の確認を出しているか
    @State private var isKnownAccountPromptPresented = false
    /// 「パスキーでログイン」を押したのに、この端末にパスキーが無かったときのダイアログを出しているか
    @State private var isNoPasskeyPromptPresented = false
    /// デバッグ用の設定のシートを出しているか（Debug ビルドだけ）
    @State private var isDebugSheetPresented = false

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
        #if DEBUG && !CROSSCHECK
        // 最初の画面では、右上にデバッグ用の設定を開くボタンを出す（Debug ビルドだけ）
        .overlay(alignment: .topTrailing) {
            if step == .welcome {
                Button {
                    isDebugSheetPresented = true
                } label: {
                    Image(systemName: "ladybug.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        // 絵の周りの透明なところも押せるよう、丸全体を押せる範囲にする
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .disabled(isProcessing)
                .accessibilityLabel("デバッグ")
                .padding(.trailing, 16)
                .padding(.top, 8)
                .transition(.blurReplace)
            }
        }
        .sheet(isPresented: $isDebugSheetPresented) {
            DebugSettingsSheet()
        }
        #endif
        // アイコンの画面では、左上に表示名の画面へ戻るボタンを出す
        .overlay(alignment: .topLeading) {
            if step == .icon {
                Button {
                    goTo(.name)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        // 矢印の周りの透明なところも押せるよう、丸全体を押せる範囲にする
                        .contentShape(Circle())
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
        // 前にログインしたことのあるアカウントがあるのに、「パスキーで登録」を押したときの確認（ログインのシートより前に出す）
        .alert(knownAccountPromptTitle, isPresented: $isKnownAccountPromptPresented) {
            Button("ログイン") { loginWithKnownAccount() }
            Button("新しく作る") { createAccountWithPasskey() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この端末では、前にこのアカウントを使っています。新しく作ると、別のアカウントになります。")
        }
        // 「パスキーでログイン」を押したのに、この端末にパスキーが無かったとき。
        // いきなり QR コードのシートを出さず、新規登録か、ほかのデバイスのパスキーでログインするかを選んでもらう
        .alert("この端末にパスキーが見つかりませんでした", isPresented: $isNoPasskeyPromptPresented) {
            Button("新規登録") {
                withAnimation(.smooth(duration: 0.35)) { isLoginMode = false }
                createAccountWithPasskey()
            }
            Button("ほかのデバイスでログイン") { loginWithOtherDevice() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("はじめての方は、新規登録してください。ほかの iPhone などに保存したパスキーでは、QR コードを読み取ってログインできます。")
        }
        // 保存済みのパスキーがあるのに、新しいアカウントを作ろうとしたときの確認
        .alert(
            "新しいアカウントを作りますか？",
            isPresented: Binding(
                get: { newAccountConfirmation != nil },
                set: { if !$0 { newAccountConfirmation = nil } }
            )
        ) {
            Button("新しく作る") { createAccountWithPasskey() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text(newAccountConfirmation ?? "")
        }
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

    /** 「このアカウントがあります」の確認の見出し。
        アカウントがいくつあっても長くならないよう、名前は最後に使ったアカウントの1つだけ出し、ほかは件数にまとめる。
        例：「ゆま」のアカウントがあります / 「ゆま」ほか2件のアカウントがあります */
    private var knownAccountPromptTitle: String {
        guard let latest = knownAccounts.first else { return "アカウントがあります" }
        let others = knownAccounts.count - 1
        let othersText = others > 0 ? "ほか\(others)件の" : "の"
        if let name = latest.name {
            return "「\(name)」\(othersText)アカウントがあります"
        }
        // 最後に使ったアカウントの表示名が分からないときは、件数だけ出す
        return knownAccounts.count > 1 ? "\(knownAccounts.count)件のアカウントがあります" : "アカウントがあります"
    }

    /** 「パスキーで登録」を押したとき。アカウントを持っている人が新しいアカウントを作ってしまわないよう、
        1. 前にこのアプリでログイン・登録したアカウントを覚えていれば、シートより前に「このアカウントがあります」と聞く
        2. 覚えていなければ、この端末に保存済みのパスキーがあるかを調べる（registerAfterCheckingSavedPasskey） */
    private func registerWithPasskey() {
        guard !isProcessing else { return }
        errorMessage = nil

        let known = KnownAccountStore.accounts
        if !known.isEmpty {
            knownAccounts = known
            isKnownAccountPromptPresented = true
            return
        }
        registerAfterCheckingSavedPasskey()
    }

    /** 先にこの端末に保存済みのパスキーがあるかを調べてから、新規登録する。
        - あれば、そのアカウントでログインするシートが出る（ログインすれば、新しいアカウントは作らない）
        - シートをキャンセルしたときは、「新しいアカウントを作りますか？」と確かめる（別のアカウントを作りたい人もいるため）
        - 無ければ、そのまま新規登録へ進む */
    private func registerAfterCheckingSavedPasskey() {
        guard !isProcessing else { return }
        errorMessage = nil
        isProcessing = true

        Task {
            defer { isProcessing = false }
            do {
                let account = try await PasskeyService.loginWithSavedPasskey()
                onComplete(account)
                return
            } catch is PasskeyService.NoSavedPasskeyError {
                // 保存済みのパスキーが無い → 下で新規登録へ進む
            } catch is CancellationError {
                newAccountConfirmation = "この端末には、すでにアカウントのパスキーが保存されています。新しく作ると、別のアカウントになります。"
                return
            } catch let error where error.isOffline {
                errorMessage = error.userMessage
                return
            } catch {
                // 保存済みのパスキーはあったが、ログインできなかった（サーバーではもう削除されているなど）
                #if DEBUG
                print("[Passkey] 保存済みのパスキーでログインできませんでした: \(error)")
                #endif
                newAccountConfirmation = "保存されているパスキーではログインできませんでした（\(error.userMessage)）。新しく作ると、別のアカウントになります。"
                return
            }
            await createAccount()
        }
    }

    /// 「このアカウントがあります」の確認で「ログイン」を選んだとき。保存済みのパスキーでログインする
    private func loginWithKnownAccount() {
        guard !isProcessing else { return }
        errorMessage = nil
        isProcessing = true

        Task {
            defer { isProcessing = false }
            do {
                let account = try await PasskeyService.loginWithSavedPasskey()
                onComplete(account)
            } catch is PasskeyService.NoSavedPasskeyError {
                // 覚えていたアカウントのパスキーが、この端末にもう無い（「パスワード」アプリで消したなど）。
                // 次からは聞かないよう忘れて、新しく作るかを確かめる
                KnownAccountStore.forgetAll()
                newAccountConfirmation = "このアカウントのパスキーが、この端末に見つかりませんでした。新しく作ると、別のアカウントになります。"
            } catch is CancellationError {
                // シートをキャンセルしたときは何もしない（もう一度「パスキーで登録」を押せば、また聞く）
            } catch let error where error.isOffline {
                errorMessage = error.userMessage
            } catch {
                #if DEBUG
                print("[Passkey] 覚えていたアカウントでログインできませんでした: \(error)")
                #endif
                newAccountConfirmation = "ログインできませんでした（\(error.userMessage)）。新しく作ると、別のアカウントになります。"
            }
        }
    }

    /// 確認のあと、パスキーで新しいアカウントを作る
    private func createAccountWithPasskey() {
        guard !isProcessing else { return }
        errorMessage = nil
        isProcessing = true

        Task {
            defer { isProcessing = false }
            await createAccount()
        }
    }

    /// パスキーでアカウントを新規登録し、成功したら表示名を決めるステップへ進む。
    /// サーバーはパスワードが必須なので、ランダムな文字列を自動で登録している（PasskeyService.register()）
    private func createAccount() async {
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
            errorMessage = error.userMessage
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
                errorMessage = error.userMessage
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
                if !name.isEmpty {
                    updated.dispName = name
                    // パスキーは自動のユーザー名（user_xxxx）で作られているので、
                    // ログインのシートや「パスワード」アプリでも、決めた表示名で出るようにする
                    await PasskeyService.updatePasskeyName(for: updated)
                }
                if let iconDraft {
                    updated.iconUrl = iconDraft
                    // あとでアカウント画面から編集するとき、写真全体から調整し直せるよう元の写真を端末に残す
                    iconEditor.saveOriginal(iconUrl: iconDraft, accountID: account.id)
                }
                onComplete(updated)
            } catch {
                errorMessage = error.userMessage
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

    /** 端末に保存されたパスキーでログインし、成功したら親へアカウントを渡す。
        この端末にパスキーが無いときは、iOS の QR コードのシートをいきなり出さず、
        新規登録か、ほかのデバイスでログインするかを選ぶダイアログを出す */
    private func loginWithPasskey() {
        guard !isProcessing else { return }
        errorMessage = nil
        isProcessing = true

        Task {
            defer { isProcessing = false }
            do {
                let account = try await PasskeyService.loginWithSavedPasskey()
                onComplete(account)
            } catch is PasskeyService.NoSavedPasskeyError {
                // 覚えていたアカウントがあっても、この端末にパスキーが無いので、次からは聞かないよう忘れる
                KnownAccountStore.forgetAll()
                isNoPasskeyPromptPresented = true
            } catch is CancellationError {
                // パスキーの選択をキャンセルしたときは何も表示しない
            } catch {
                #if DEBUG
                print("[Passkey] ログインに失敗しました: \(error)")
                #endif
                errorMessage = error.userMessage
            }
        }
    }

    /// ほかのデバイス（iPhone など）に保存したパスキーで、QR コードを読み取ってログインする
    private func loginWithOtherDevice() {
        guard !isProcessing else { return }
        errorMessage = nil
        isProcessing = true

        Task {
            defer { isProcessing = false }
            do {
                // この端末にパスキーが無いので、iOS が QR コードのシートを出す
                let account = try await PasskeyService.login()
                onComplete(account)
            } catch is CancellationError {
                // パスキーの選択をキャンセルしたときは何も表示しない
            } catch {
                #if DEBUG
                print("[Passkey] ログインに失敗しました: \(error)")
                #endif
                errorMessage = error.userMessage
            }
        }
    }
}

#Preview {
    RegisterView()
}
