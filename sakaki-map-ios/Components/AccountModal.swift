//
//  AccountModal.swift
//  sakaki-map-ios
//
//  Created by Yuma on 2026/11/09.
//

import SwiftUI

/// === アカウントボタンから出てくるシートの中身 ===
/// 今は中身は空で、左上の×ボタンで閉じるだけ
struct AccountModal: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Color.clear
                // シートのガラスをそのまま見せる
                .containerBackground(.clear, for: .navigation)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("閉じる")
                    }
                }
        }
    }
}

#Preview {
    AccountModal()
}
