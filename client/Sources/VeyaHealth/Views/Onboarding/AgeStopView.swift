import Inject
import SwiftUI

/// Whether the app stops at the age check instead of opening: a signed-in account that finished onboarding (on
/// another iPhone, since `onboarding.done` syncs) and whose date of birth makes it under `Birthday.minimumAge`
/// today. No date of birth, no stop. Before onboarding is done, onboarding's own birthday step stops it.
enum AgeStop {
    static func shows(signedIn: Bool, onboarded: Bool, birthday: Date?, today: Date = .now) -> Bool {
        signedIn && onboarded && UserProfile.isMinor(birthday: birthday, now: today)
    }
}

/// Onboarding's birthday step on its own, for an account that's already onboarded but holds a date of birth under
/// `Birthday.minimumAge` (`AgeStop`). The same ground, wheel and stop as onboarding; the way out is the same too:
/// correct a mistyped date (saved with `Birthday.set`, synced like any profile edit), or back to sign in. Nothing
/// else in the profile is touched. See DESIGN.md › Onboarding.
struct AgeStopView: View {
    var onSignOut: () -> Void

    @ObserveInjection private var inject
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ProfileKeys.name) private var name = ""
    @State private var birth = WheelModel(values: [0, 0, 0], counts: [12, 31, OnboardingView.years.count])
    @State private var nudge = 0

    private var who: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tooYoung: Bool { BirthdayWheel.tooYoung(birth) }
    private static let ground = OnboardingView.ground(for: .birthday)

    var body: some View {
        GeometryReader { proxy in
            let k = OnboardingFrame(size: proxy.size)
            ZStack(alignment: .topLeading) {
                BlurredGround(ground: Self.ground)

                FrostDisc(symbol: "chevron.left", label: "Back to sign in", action: onSignOut)
                    .offset(x: 24, y: k.top(104))

                VStack(alignment: .leading, spacing: 0) {
                    Text(who.isEmpty ? "Welcome Back." : "Welcome Back, \(who).").foregroundStyle(.white.opacity(0.5))
                    Text("Your Birthday?").foregroundStyle(.white)
                }
                .font(Typography.title)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: k.width - 44, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .offset(x: 24, y: k.top(150))
                .arrive(60)

                BirthdayWheel(model: birth, k: k)

                GlowButton(label: "Continue", glow: BlurredGrounds.glow(Self.ground), enabled: !tooYoung, action: save)
                    .animation(.easeOut(duration: 0.3), value: tooYoung)
                    .frame(width: k.width - 44)
                    .offset(x: 22, y: k.bottom(744))
                    .arrive(260)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .foregroundStyle(.white)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .sensoryFeedback(.warning, trigger: nudge)
        .onAppear { BirthdayWheel.place(birth) }
        .enableInjection()
    }

    /// A corrected date, saved as Edit profile saves it: the stop goes once the stored date is 18 or over.
    private func save() {
        guard !tooYoung, let date = BirthdayWheel.date(birth) else {
            nudge += 1
            return
        }
        Birthday.set(date)
    }
}

/// Onboarding's birthday wheel (month, day, year) with, under `Birthday.minimumAge`, the line that stops it. Laid
/// out on `OnboardingFrame` like the rest of onboarding; used by its birthday step and by `AgeStopView`.
struct BirthdayWheel: View {
    let model: WheelModel
    let k: OnboardingFrame

    /// Veya Health is for adults: the line under the wheel when the date on it is under `Birthday.minimumAge`.
    static var adultsOnly: String {
        "Veya Health is for adults, \(Birthday.minimumAge) and over: its health advice is made for grown-ups. Until then, a parent or your doctor can help."
    }

    var body: some View {
        let years = OnboardingView.years
        let height: CGFloat = k.compact ? 190 : 218
        let tooYoung = Self.tooYoung(model)
        ZStack(alignment: .topLeading) {
            CylinderWheel(model: model, columns: [
                WheelColumn(name: "Month", labels: Day.calendar.monthSymbols, share: 0.52, alignment: .leading, leading: 40),
                WheelColumn(name: "Day", labels: (1...31).map(String.init), share: 0.18),
                WheelColumn(name: "Year", labels: years.map(String.init), share: 0.30),
            ], dimmed: { column, row in
                column == 1 && row >= OnboardingView.daysIn(month: model.value(0), year: years[model.value(2)])
            })
            .frame(width: k.width - 32, height: height)
            .offset(x: 16, y: k.bottom(692) - height)
            .arrive(160)

            Text(Self.adultsOnly)
                .font(Typography.caption)
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: k.width - 48)
                .offset(x: 24, y: k.bottom(704))
                .opacity(tooYoung ? 1 : 0)
                .animation(.easeOut(duration: 0.3), value: tooYoung)
                .accessibilityHidden(!tooYoung)
        }
        .frame(width: k.width, height: k.height, alignment: .topLeading)
    }

    /// Opens the wheel on the saved date of birth, else 30 years back; a day past the month's end springs back to
    /// its last day once the wheel rests.
    static func place(_ model: WheelModel) {
        let years = OnboardingView.years
        let start = Birthday.date() ?? (Day.calendar.date(byAdding: .year, value: -30, to: .now) ?? .now)
        let parts = Day.calendar.dateComponents([.year, .month, .day], from: start)
        let year = years.firstIndex(of: parts.year ?? 1995) ?? 70
        model.place([(parts.month ?? 1) - 1, (parts.day ?? 1) - 1, year])
        model.settle = { model in
            let last = OnboardingView.daysIn(month: model.value(0), year: years[model.value(2)]) - 1
            guard model.value(1) > last else { return false }
            model.aim(1, to: Double(last), tau: 140)
            return true
        }
    }

    /// The date on the wheel (at noon, so no time zone moves it a day).
    static func date(_ model: WheelModel) -> Date? {
        let years = OnboardingView.years
        let values = model.values
        var parts = DateComponents()
        parts.year = years[values[2]]
        parts.month = values[0] + 1
        parts.day = min(values[1] + 1, OnboardingView.daysIn(month: values[0], year: years[values[2]]))
        parts.hour = 12
        return Day.calendar.date(from: parts)
    }

    static func tooYoung(_ model: WheelModel) -> Bool {
        UserProfile.isMinor(birthday: date(model))
    }
}
