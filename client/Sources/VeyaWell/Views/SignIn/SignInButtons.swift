import SwiftUI

/// "Sign in with Apple" and "Sign in with Google", stacked at matching widths.
/// UI only: the callbacks are where the auth flows plug in.
struct SignInButtons: View {
    var onApple: () -> Void = {}
    var onGoogle: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The auth flows report back elsewhere, so these press and hand over at once.
            AsyncButton(label: "Sign in with Apple", leadingSymbol: "apple.logo", tone: .black, stretches: true, instant: true, showsLine: false) {
                onApple()
            }

            AsyncButton(label: "Sign in with Google", leadingAsset: "GoogleLogo", tone: .white, ink: Color(hex: 0x1F1F1F), stretches: true, instant: true, showsLine: false) {
                onGoogle()
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

#Preview {
    SignInButtons()
        .padding()
        .background(.green)
}
