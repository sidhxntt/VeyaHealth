import SwiftUI

/// Edit profile › About you › Sign-in: Sign in with Apple and Sign in with Google, each Linked or with a Link
/// button, so either opens this account on another iPhone (`providers` from `GET /v1/me`). Linking one that
/// already has its own Veya Health account asks to merge it into this one (`POST /v1/me/link/…` with
/// `merge: true`): its records move here and it's deleted. See DESIGN.md › Profile & Settings.
struct SignInLinks: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var accent: Color

    @State private var busy: SyncEngine.LinkProvider?
    /// The merge question, while it's up: what the server said about the other account.
    @State private var merge: MergeQuestion?

    private struct MergeQuestion: Identifiable {
        let id = UUID()
        let provider: SyncEngine.LinkProvider
        let message: String
    }

    var body: some View {
        let providers = SyncEngine.shared.providers
        VStack(spacing: 0) {
            row(.apple, linked: providers.map { $0.contains("apple") })
            Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)).padding(.leading, 48)
            row(.google, linked: providers.map { $0.contains("google") })
        }
        .padding(.horizontal, 14)
        .adaptiveGlass(radius: 18, shadow: false)
        .task { await SyncEngine.shared.loadAccount() }
        .confirmationDialog(
            merge.map { "\($0.message) Merge it into this one?" } ?? "",
            // Closing it only hides it: Merge or Cancel say what happens to the link waiting in SyncEngine.
            isPresented: Binding(get: { merge != nil }, set: { if !$0 { merge = nil } }),
            titleVisibility: .visible,
            presenting: merge
        ) { question in
            Button("Merge accounts", role: .destructive) { runMerge(question.provider) }
            Button("Cancel", role: .cancel) { cancelMerge() }
        } message: { question in
            Text("Everything in the other account (records, logs, plans and settings) moves into this one, and the other account is deleted. This can\u{2019}t be undone.")
        }
    }

    private func row(_ provider: SyncEngine.LinkProvider, linked: Bool?) -> some View {
        let title = provider == .apple ? "Sign in with Apple" : "Sign in with Google"
        let detail: String = switch linked {
        case true?: "Opens this account on any iPhone"
        case false?: "Link it to open this account with it too"
        case nil: "Checking\u{2026}"
        }
        return HStack(spacing: 12) {
            icon(provider)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .contentTransition(.opacity)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if busy == provider {
                ProgressView()
                    .tint(accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Linking")
            } else if linked == true {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Linked")
                }
                .font(Typography.caption)
                .foregroundStyle(Theme.good)
            } else if linked == false {
                Button { link(provider) } label: {
                    Text("Link")
                        .font(Typography.subtext)
                        .foregroundStyle(photoTheme?.deep ?? .white)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 36)
                        .background(photoTheme?.cream ?? accent, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CardButtonStyle())
                .disabled(busy != nil)
                .accessibilityLabel("Link \(title)")
            }
        }
        .padding(.vertical, 12)
        .animation(.snappy, value: linked)
        .animation(.snappy, value: busy)
    }

    @ViewBuilder private func icon(_ provider: SyncEngine.LinkProvider) -> some View {
        switch provider {
        case .apple:
            Image(systemName: "apple.logo")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.deep ?? .white))
                .frame(width: 34, height: 34)
                .background((photoTheme?.cream ?? Theme.ink), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
        case .google:
            // Google's mark keeps its own colours, on white.
            Image("GoogleLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
                .frame(width: 34, height: 34)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder((photoTheme?.cream ?? Theme.ink).opacity(0.08)))
                .accessibilityHidden(true)
        }
    }

    private func link(_ provider: SyncEngine.LinkProvider) {
        busy = provider
        Task { @MainActor in
            defer { busy = nil }
            do {
                try await SyncEngine.shared.link(provider)
                Toasts.shared.info("\(provider == .apple ? "Apple" : "Google") linked", "It opens this account on any iPhone now.", id: "link")
            } catch is CancellationError {
            } catch let needed as SyncEngine.MergeNeeded {
                // That sign-in has its own account: offer to bring it into this one.
                merge = MergeQuestion(provider: provider, message: needed.errorDescription ?? "That account already has its own Veya Health account.")
            } catch {
                Toasts.shared.error("Couldn\u{2019}t link it", SyncEngine.describe(error), id: "link")
            }
        }
    }

    private func runMerge(_ provider: SyncEngine.LinkProvider) {
        merge = nil
        busy = provider
        Task { @MainActor in
            defer { busy = nil }
            do {
                try await SyncEngine.shared.merge()
                Toasts.shared.info("Accounts merged", "The other account\u{2019}s records are here now.", id: "link")
            } catch {
                SyncEngine.shared.cancelMerge()
                Toasts.shared.error("Couldn\u{2019}t merge the accounts", SyncEngine.describe(error), id: "link")
            }
        }
    }

    private func cancelMerge() {
        merge = nil
        SyncEngine.shared.cancelMerge()
    }
}
