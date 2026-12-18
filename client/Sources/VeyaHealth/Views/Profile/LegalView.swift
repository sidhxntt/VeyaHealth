import Inject
import SwiftUI

/// The documents behind "About" on the profile: privacy, terms, the medical
/// disclaimer and help. Draft text for review before release.
enum LegalDocument: String, Hashable, CaseIterable, Identifiable {
    case privacy, terms, disclaimer, help
    var id: Self { self }

    var title: String {
        switch self {
        case .privacy: "Privacy Policy"
        case .terms: "Terms of Service"
        case .disclaimer: "Medical Disclaimer"
        case .help: "Help & Support"
        }
    }

    var symbol: String {
        switch self {
        case .privacy: "hand.raised.fill"
        case .terms: "doc.text.fill"
        case .disclaimer: "cross.case.fill"
        case .help: "questionmark.circle.fill"
        }
    }

    var updated: String { self == .disclaimer ? "7 December 2026" : "17 November 2026" }

    var summary: String {
        switch self {
        case .privacy: "Your health records are kept on your iPhone and in your Veya Health account, encrypted. Here's what Veya Health keeps, where, and what you control."
        case .terms: "The rules for using Veya Health, in plain words."
        case .disclaimer: "Veya Health and Care+ help you keep track. They don't replace your doctor."
        case .help: "Answers to common questions, and how to reach us."
        }
    }

    var sections: [(heading: String, body: String)] {
        switch self {
        case .privacy:
            [
                ("What we keep", "Your symptom notes, lab reports, prescriptions, medicines and dose logs, goals, challenges and workout plans, food and weight logs, and the profile details you enter (name, date of birth, height, weight, blood group)."),
                ("Where it's kept", "On your iPhone, in Veya Health's own storage, and on Veya Health's servers so your account can be restored on a new iPhone. Records and scanned pages are encrypted before they're stored on our servers. The servers can read them, to read your scans and answer Care+ questions; it isn't end-to-end encryption."),
                ("Care+ and Apple Intelligence", "With Apple Intelligence, Care+ writes answers and suggestions on your iPhone. Without it, your question and a summary of your Health Profile go to Veya Health's servers, which write the answer with an AI model (Anthropic's Claude). Veya Health's servers don't keep the conversation. Scans are read the same way when your iPhone can't read them itself. Veya Health doesn't use your records to train models."),
                ("Daily Metrics", "When you connect Apple Health, Veya Health reads sleep, steps, heart rate (resting and through the day), workouts and the other vitals your iPhone and watch record, with your permission. These readings stay on your iPhone and aren't sent to our servers. You can turn this off in Settings at any time."),
                ("My Fitness", "Food and weigh-ins you log are kept like your other records. A barcode you scan is looked up on Open Food Facts; only the number is sent. A meal photo is read on your iPhone first; if it needs more, it goes to Veya Health's servers, is read with Anthropic's Claude and isn't kept. With Apple Health turned on in My Fitness, Veya Health saves your food and weigh-ins there and reads food and weigh-ins from your other apps. You can turn it off at any time."),
                ("Notifications", "Reminders for medicines and challenges are scheduled on your iPhone. You can turn them off per medicine, or for the whole app in Settings."),
                ("Your choices", "You can edit or delete any record, and delete all your data from Profile › Delete all my data, here and on our servers. Delete account removes your account and everything in it from our servers. Deleting the app only removes this iPhone's copy."),
                ("Children", "Veya Health is meant for adults. It isn't designed for children under 16."),
                ("Changes", "If this policy changes, we'll show the new version in the app with its date."),
            ]
        case .terms:
            [
                ("Using Veya Health", "Veya Health is a personal health tracker. You're responsible for the information you enter and for keeping your iPhone secure."),
                ("Not medical care", "Veya Health, its insights and Care+ give general information. They are not a diagnosis, treatment or medical advice. See the Medical Disclaimer."),
                ("Your content", "Your records belong to you. You give Veya Health permission to store and process them on your device and on Veya Health's servers to provide the app's features."),
                ("Fair use", "Don't misuse the app, try to break it, or use it for anyone else's records without their permission."),
                ("Availability", "Features such as Care+ depend on your device and iOS version and may not be available everywhere."),
                ("Liability", "Veya Health is provided as is. To the extent the law allows, we aren't liable for decisions made from information in the app."),
                ("Changes", "We may update these terms. If we do, the new version will be shown in the app with its date."),
            ]
        case .disclaimer:
            [
                ("Not a doctor", "Care+ answers, health scores, connections, trends, suggested goals and the health magazine are general information based on your records. They can be wrong or incomplete."),
                ("Your health score", "The score counts how your own records connect. It isn't a diagnosis or a measure of how healthy you are, and a high score doesn't mean nothing needs attention. It's built only from what you've added, so it can't see what isn't in your records."),
                ("When records disagree", "When two of your records point different ways, or nothing in them explains how you feel, Veya Health says so. It can't tell which is right. That's a question for your doctor."),
                ("Medicines", "Veya Health never suggests a medicine, supplement or remedy to take. Never start, stop or change a medicine or dose because of something in Veya Health. Ask your doctor or pharmacist."),
                ("Exercise", "Workout plans are general. Check with your doctor before starting a new exercise plan, especially with a health condition, and stop if anything hurts or you feel unwell."),
                ("Food and calories", "Calories and nutrients are estimates, from USDA data, standard recipes, product labels or photos. Targets are general. If you have a condition such as diabetes, kidney disease or an eating disorder, agree your targets with your doctor or dietitian."),
                ("Emergencies", "If you have chest pain, trouble breathing, fainting, confusion or any other urgent symptom, call your local emergency number right away."),
                ("Sample data", "Until you connect Apple Health, Daily Metrics shows sample numbers for sleep, steps and heart rate. They're labelled as samples everywhere they appear, aren't yours, and never count towards your score, checks or doctor reports."),
            ]
        case .help:
            [
                ("Adding a report or prescription", "Open Lab Reports or Prescriptions from Home and tap Upload. Scan it, or pick a photo or file. Care+ reads it on your iPhone, or on Veya Health's servers when your iPhone can't."),
                ("Asking Care+", "Tap Ask Care+ on My Health, or Ask Care+ on any insight. Care+ answers with your whole Health Profile and shows which records it used."),
                ("Medicine reminders", "Add a medicine in Medicines Reminder Logging and turn reminders on. Allow notifications when asked."),
                ("Your workout plan", "Turn on My Fitness in Profile, switch My Health to My Fitness, and open Personal Workout Plans. Tap Build my plan; use Adjust to change your answers or delete the plan."),
                ("Logging food", "In My Fitness, open Food and Calories and tap + on a meal. Search for it, scan a barcode, snap your plate or add the calories yourself."),
                ("Deleting data", "Long-press most cards to delete them, or use Profile › Delete all my data to start fresh."),
                ("Still stuck?", "Tell us what happened from the App Store page, and include your iOS version."),
            ]
        }
    }
}

/// One of the About documents, readable: an eyebrow with the date, the title, a
/// short summary, then numbered sections on glass.
struct LegalView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let document: LegalDocument

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Updated \(document.updated)", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                    Text(document.title)
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)
                    Text(document.summary)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)

                    VStack(spacing: 10) {
                        ForEach(Array(document.sections.enumerated()), id: \.offset) { index, section in
                            HStack(alignment: .top, spacing: 14) {
                                Text("\(index + 1)")
                                    .font(Typography.caption)
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(Theme.Card.myHealth, in: Circle())
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(section.heading)
                                        .font(Typography.button)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(section.body)
                                        .font(Typography.subtext)
                                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                        .lineSpacing(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(16)
                            .adaptiveGlass(radius: 22, shadow: false)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, 20)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.myHealth, entrance: .fade)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .enableInjection()
    }
}
