//
//  PasswordFields.swift
//  sakaki-map-ios
//

import SwiftUI

/// === ユーザー名とパスワードの入力欄 ===
/// クロスチェック版（ServerConfig.usesPasswordLogin）で、パスキーの代わりに出す。
/// 新規登録の画面（RegisterView）とアカウントのカード（AccountModal）で共通にしている。
/// 見た目は表示名の入力欄と同じ Liquid Glass のカプセル
struct PasswordFields: View {
    @Binding var username: String
    @Binding var password: String
    /// 新規登録の入力欄か（パスワードの自動入力の種類を、新規登録用とログイン用で切り替える）
    var isNewAccount = false
    /// パスワードの入力欄で改行（実行）を押したときに呼ばれる
    var onReturn: () -> Void = {}
    /// どちらかの入力欄にフォーカスが当たった・外れたときに呼ばれる
    var onFocusChange: (Bool) -> Void = { _ in }

    private enum Field {
        case username, password
    }

    @FocusState private var focus: Field?

    var body: some View {
        VStack(spacing: 12) {
            TextField("ユーザー名", text: $username)
                .textContentType(.username)
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .username)
                .submitLabel(.next)
                .onSubmit { focus = .password }
                .modifier(GlassFieldStyle())

            SecureField("パスワード", text: $password)
                .textContentType(isNewAccount ? .newPassword : .password)
                .focused($focus, equals: .password)
                .submitLabel(.go)
                .onSubmit {
                    focus = nil
                    onReturn()
                }
                .modifier(GlassFieldStyle())
        }
        .onChange(of: focus) { _, field in
            onFocusChange(field != nil)
        }
    }
}

/// Liquid Glass の入力欄（触ると光って少し膨らむ）。表示名の入力欄と同じ大きさにそろえる
private struct GlassFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.body.weight(.medium))
            .padding(.horizontal, 20)
            .frame(height: 56)
            .glassEffect(.regular.interactive(), in: Capsule())
    }
}

#Preview {
    @Previewable @State var username = ""
    @Previewable @State var password = ""
    PasswordFields(username: $username, password: $password)
        .padding()
}
