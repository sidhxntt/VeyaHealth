import Inject
import SwiftData
import SwiftUI

/// Full-screen moments on the challenge's gradient: started, failed, completed.
struct ChallengeStatusView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Style: Hashable {
        case started, failed, completed

        var art: String {
            switch self {
            case .started: "Bolt"
            case .failed: "Sad"
            case .completed: "Coin"
            }
        }

        var title: String {
            switch self {
            case .started: "Challenge is on"
            case .failed: "Challenge Failed"
            case .completed: "Challenge Completed"
            }
        }

        var subtitle: String {
            switch self {
            case .started: "Best of luck!"
            case .failed: "Try Again!"
            case .completed: "You did it!"
            }
        }

        var message: String {
            switch self {
            case .started: "This challenge is private to you. Remember to log your progress every day and unlock rewards."
            case .failed: "Habits take time to form. What you learned this time makes the next run easier."
            case .completed: "Congratulations on completing this challenge, every step matters and leads to big things."
            }
        }
    }

    let style: Style
    let gradientIndex: Int
    var onContinue: () -> Void = {}

    @ObserveInjection private var inject
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            LottieArt(style.art, loops: true)
                .frame(height: 240)
                .padding(.horizontal, ScreenLayout.margin)
            Text(style.message)
                .font(Typography.subtext)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
                .padding(.top, 36)
            Spacer(minLength: 24)
            VStack(spacing: 4) {
                Text(style.title)
                    .font(Typography.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(style.subtitle)
                    .font(Typography.cardTitle)
            }
            AsyncButton(label: "Continue", symbol: "arrow.right", tone: .white, ink: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                onContinue()
            }
            .padding(.top, 32)
                .padding(.bottom, 16)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ChallengeStyle.gradient(gradientIndex).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
        .sensoryFeedback(style == .failed ? .error : .success, trigger: appeared)
        .onAppear { appeared = true }
        .enableInjection()
    }
}

/// A finished challenge from the Past list, passed or failed: the result as a pile of
/// prints you leaf through, one piece on each (`ResultLoop`, Construct Design's "loop").
struct ChallengeResultView: View {
    let challenge: PersonalChallenge
    var onRetry: (ChallengeKind) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ResultLoop(challenge: challenge, onRetry: onRetry, onBack: { dismiss() })
            .toolbar(.hidden, for: .navigationBar)
            .enableInjection()
    }
}
