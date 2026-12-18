import Inject
import SwiftData
import SwiftUI

/// One rule the Health Profile uses to join sources: what it compares, in plain
/// words, and which connections it found. Matched to insights by id prefix.
struct ProfileRule: Identifiable {
    let id: String
    let title: String
    let detail: String
    let sources: Set<HealthSource>
    /// Uses Edit profile.
    var you = false
    /// The Edit profile answers it reads.
    var uses: String?
    let prefixes: [String]

    func matches(_ insight: CrossInsight) -> Bool { prefixes.contains { insight.id.hasPrefix($0) } }

    /// Every rule, records first. Keep in step with `CrossProfile.build`.
    static let all: [ProfileRule] = [
        ProfileRule(id: "lab-rx", title: "Tests that moved after a medicine", detail: "A lab panel that changed after a prescription for the same area, like LDL falling after a statin. Better is helping; worse is one to watch.", sources: [.labs, .prescriptions], prefixes: ["lab-rx-"]),
        ProfileRule(id: "rx-lab", title: "Tests a medicine is known to affect", detail: "A result out of range in a report after starting a medicine known to affect it: liver tests on a statin, B12 on metformin.", sources: [.labs, .prescriptions], prefixes: ["rx-lab-"]),
        ProfileRule(id: "lab-steps", title: "Whether moving more helped", detail: "For a panel that improved after a medicine, whether your steps went up too, or the medicine alone lines up with it.", sources: [.labs, .prescriptions, .metrics], prefixes: ["lab-steps-"]),
        ProfileRule(id: "rx-symptoms", title: "Whether a treatment helped", detail: "Notes in the area a prescription treats, in the weeks before it started against the weeks after.", sources: [.prescriptions, .symptoms], prefixes: ["rx-symptoms-"]),
        ProfileRule(id: "rx-side", title: "Possible side effects", detail: "More notes in an area a medicine can cause in the 2 weeks after it started than in the 2 weeks before.", sources: [.prescriptions, .symptoms], prefixes: ["rx-side-"]),
        ProfileRule(id: "symptoms-sleep", title: "Sleep before symptom days", detail: "Sleep the night before a symptom against other nights, over the last 4 weeks. Reported either way: ruling sleep out is a finding too.", sources: [.symptoms, .metrics], prefixes: ["symptoms-sleep"]),
        ProfileRule(id: "symptoms-heart", title: "Heart rate on symptom days", detail: "Resting heart rate on days with a symptom note against the other days.", sources: [.symptoms, .metrics], prefixes: ["symptoms-heart"]),
        ProfileRule(id: "lab-symptoms", title: "Results that can explain symptoms", detail: "Out-of-range results in a report, and notes since in the areas they can affect, like low B12 and tiredness.", sources: [.labs, .symptoms], prefixes: ["lab-symptoms-"]),
        ProfileRule(id: "mind-sleep", title: "Mood after short nights", detail: "Your mood from Mind on days after under 6½ hours of sleep, against days after 7 or more, over 30 days.", sources: [.symptoms, .metrics], prefixes: ["mind-sleep"]),
        ProfileRule(id: "mind-steps", title: "Mood on active days", detail: "Your mood on days with 8,000+ steps against days under 5,000, over 30 days.", sources: [.symptoms, .metrics], prefixes: ["mind-steps"]),
        ProfileRule(id: "mind-check", title: "Mood and anxiety check-ins", detail: "Your latest PHQ-9, GAD-7 or Edinburgh check from the last 60 days: moderate or higher is one to watch, minimal is helping.", sources: [.symptoms], prefixes: ["mind-check-"]),
        ProfileRule(id: "mind-rx", title: "Mood since a mental-health medicine", detail: "Your mood in the month before a mood or sleep prescription against since it started (within 4 months).", sources: [.prescriptions, .symptoms], prefixes: ["mind-rx-"]),
        ProfileRule(id: "mind-lab", title: "Low mood and results that can cause it", detail: "A low month or a moderate mood check, with TSH, vitamin D, B12, haemoglobin, ferritin or testosterone out of range.", sources: [.labs, .symptoms], prefixes: ["mind-lab-"]),
        ProfileRule(id: "mind-notes", title: "Symptoms on low days", detail: "Headache, stomach, tiredness or sleep notes that fall on low-mood days in the last month.", sources: [.symptoms], prefixes: ["mind-notes"]),
        ProfileRule(id: "rx-steps", title: "Moving more after a medicine", detail: "Steps before and after a medicine meant to get you moving or feeling better.", sources: [.prescriptions, .metrics], prefixes: ["rx-steps-"]),

        // Findings read against each other (Models/ProfileReconcile.swift, docs/profile-rules.md).
        ProfileRule(id: "labs-sleep", title: "Tiredness: your tests against your sleep", detail: "Two or more notes about tiredness in 30 days, read with the newest result of every test that can cause tiredness (last 6 months) and your sleep over 2 weeks against your usual. Says which way they point, and says so when they disagree.", sources: [.labs, .metrics, .symptoms], prefixes: ["labs-sleep"]),
        ProfileRule(id: "sleep-felt", title: "Sleep as you felt it, against the reading", detail: "Two or more notes in 30 days that call the night bad, on nights counted as 7 hours or more. Both can be true; it's context, not a score change.", sources: [.symptoms, .metrics], prefixes: ["sleep-felt"]),
        ProfileRule(id: "doses-lab", title: "Doses taken, against a repeated test", detail: "A panel tested before and after a prescription, read with the doses logged in Medicines in between. Under 70% logged with no improvement, or 90% and over with no improvement, is one to watch.", sources: [.labs, .prescriptions], prefixes: ["doses-lab-"]),
        ProfileRule(id: "effort-lab", title: "Moving more while a result got worse", detail: "A heart or sugar result further out of range than the time before, while your steps went up by a tenth or more between the two tests.", sources: [.labs, .metrics], prefixes: ["effort-lab-"]),
        ProfileRule(id: "mind-two-ways", title: "Mood taps against a check-in", detail: "Daily moods averaging 3.8 of 5 or more over 30 days, next to a PHQ-9 or GAD-7 of 10 or more in the same month. It's context, not a score change.", sources: [.symptoms], prefixes: ["mind-two-ways"]),
        ProfileRule(id: "lab-silent", title: "Results nothing else mentions", detail: "A result out of range in the last 6 months that no symptom, medicine or condition in your records connects to. One to watch even when you feel fine.", sources: [.labs], prefixes: ["lab-silent-"]),
        ProfileRule(id: "unexplained", title: "Notes nothing explains", detail: "Four or more notes of one kind in 30 days that none of your other records moves with. Said plainly, so you can tell your doctor as it is.", sources: [.symptoms], prefixes: ["unexplained-"]),
        ProfileRule(id: "tradeoff", title: "One medicine, two effects", detail: "A finding that a prescription is helping and another about the same prescription that needs watching, shown as one trade-off. It adds nothing to the score: the two findings already count.", sources: [.prescriptions], prefixes: ["tradeoff-"]),
        ProfileRule(id: "group", title: "Findings about the same part of you", detail: "Three or more findings to watch, from at least two sources, about the same area (heart, energy, sleep, mood), shown together. It adds nothing to the score.", sources: [.labs, .symptoms, .metrics], prefixes: ["group-"]),

        ProfileRule(id: "you-allergy", title: "Allergies against prescriptions", detail: "A prescribed medicine that matches an allergy you've listed, by name or by family (penicillins, NSAIDs, sulfa drugs). Always one to watch.", sources: [.prescriptions], you: true, uses: "Allergies", prefixes: ["you-allergy-"]),
        ProfileRule(id: "you-conditions", title: "Conditions against their tests", detail: "Diabetes against HbA1c and glucose, cholesterol against LDL and triglycerides, thyroid against TSH. In range is helping; out of range, over 6 months old or never tested is one to watch.", sources: [.labs], you: true, uses: "Conditions", prefixes: ["you-untested-", "you-stale-", "you-in-range-", "you-out-of-range-"]),
        ProfileRule(id: "you-bp", title: "Blood pressure and its treatment", detail: "High blood pressure in your profile against blood-pressure medicine in your prescriptions.", sources: [.prescriptions], you: true, uses: "Conditions", prefixes: ["you-bp-"]),
        ProfileRule(id: "you-family", title: "Family history against your labs", detail: "Diabetes in the family against your sugar results, heart disease against your cholesterol.", sources: [.labs], you: true, uses: "Family history", prefixes: ["you-family-"]),
        ProfileRule(id: "you-weight", title: "Weight against your labs", detail: "A BMI of 25 or more, or a high waist, alongside cholesterol, triglycerides or HbA1c above range.", sources: [.labs], you: true, uses: "Height, Weight", prefixes: ["you-weight-labs"]),
        ProfileRule(id: "you-sleep", title: "Your sleep times against your sleep", detail: "The hours you plan in bed against what you've slept over the last 2 weeks.", sources: [.metrics], you: true, uses: "Sleep times", prefixes: ["you-sleep-window"]),
        ProfileRule(id: "you-desk", title: "A desk job against your steps", detail: "Sitting at work against your daily steps over the last 2 weeks.", sources: [.metrics], you: true, uses: "Lifestyle", prefixes: ["you-desk-steps"]),
        ProfileRule(id: "you-smoking", title: "Smoking against your heart rate", detail: "Smoking against your resting heart rate over the last 2 weeks.", sources: [.metrics], you: true, uses: "Smoking and alcohol", prefixes: ["you-smoking-heart"]),
        ProfileRule(id: "you-notes", title: "Injuries and migraine against your notes", detail: "Muscle-and-joint notes that mention an injured area, and headache notes when migraine is in your profile.", sources: [.symptoms], you: true, uses: "Injuries, Conditions", prefixes: ["you-injury-", "you-migraine"]),
        ProfileRule(id: "you-her-cycle", title: "Symptoms around your period", detail: "Headaches, low mood, tiredness or stomach notes that fall in the 3 days before or the first day of a period, more than half the time.", sources: [.symptoms], you: true, uses: "Women's health", prefixes: ["you-her-cycle-head", "you-her-cycle-mood", "you-her-cycle-fatigue", "you-her-cycle-stomach"]),
        ProfileRule(id: "you-her-heart", title: "Heart rate across your cycle", detail: "Resting heart rate before and after ovulation in your last full cycle. Higher afterwards is normal; it's context, not a score change.", sources: [.metrics], you: true, uses: "Women's health", prefixes: ["you-her-cycle-heart"]),
        ProfileRule(id: "you-her-iron", title: "Heavy periods against iron", detail: "Three or more heavy days in 90 days, against your latest haemoglobin or ferritin (women's ranges).", sources: [.symptoms, .labs], you: true, uses: "Women's health", prefixes: ["you-her-heavy-iron"]),
        ProfileRule(id: "you-her-irregular", title: "Irregular cycles", detail: "Cycles under 21 or over 35 days, varying by more than a week, or a period over a week late, read against PCOS and your TSH.", sources: [.symptoms, .labs], you: true, uses: "Women's health, Conditions", prefixes: ["you-her-irregular"]),
        ProfileRule(id: "you-her-pregnancy-hb", title: "Haemoglobin in pregnancy", detail: "Your latest haemoglobin against the pregnancy aim of 11 or more.", sources: [.labs], you: true, uses: "Women's health", prefixes: ["you-her-pregnancy-hb"]),
        ProfileRule(id: "you-her-flush", title: "Hot flushes against sleep", detail: "Sleep on days with hot flushes or night sweats against other days, over 30 days.", sources: [.symptoms, .metrics], you: true, uses: "Women's health", prefixes: ["you-her-flush-sleep"]),
        ProfileRule(id: "you-him-bp", title: "Blood pressure against your medicines", detail: "Your 14-day average from Men's Health against 140/90, read with any blood pressure medicine you're on.", sources: [.metrics, .prescriptions], you: true, uses: "Men's health", prefixes: ["you-him-bp-"]),
        ProfileRule(id: "you-him-waist", title: "Waist against blood sugar", detail: "A waist of 94 cm or more against your latest HbA1c or fasting glucose (or no test yet).", sources: [.metrics, .labs], you: true, uses: "Men's health", prefixes: ["you-him-waist-sugar"]),
        ProfileRule(id: "you-him-psa", title: "PSA against your age", detail: "Your latest PSA against the usual upper line for your age: 2.5 under 50, 3.5 in your 50s, 4.5 in your 60s, 6.5 after.", sources: [.labs], you: true, uses: "Men's health, Age", prefixes: ["you-him-psa"]),
        ProfileRule(id: "you-him-night", title: "Night-time peeing against sleep", detail: "Getting up 2 or more times a night (prostate check) against your sleep over 2 weeks.", sources: [.symptoms, .metrics], you: true, uses: "Men's health", prefixes: ["you-him-night-sleep"]),
        ProfileRule(id: "you-him-mood", title: "Mood check-in against your notes", detail: "A PHQ-2 score of 3 or more, read with tiredness, sleep and mood notes from the last 30 days.", sources: [.symptoms], you: true, uses: "Men's health", prefixes: ["you-him-mood"]),
        ProfileRule(id: "you-him-testosterone", title: "Testosterone against tiredness", detail: "Testosterone under 300 ng/dL, read with tired-day notes from the last 30 days.", sources: [.labs, .symptoms], you: true, uses: "Men's health", prefixes: ["you-him-testosterone"]),
        ProfileRule(id: "you-mind-cycle", title: "Mood before your period", detail: "Your mood in the 5 days before a period against other days, over 90 days and at least 2 cycles.", sources: [.symptoms], you: true, uses: "Women's health", prefixes: ["mind-cycle"]),
        ProfileRule(id: "you-mind-alcohol", title: "Alcohol and your mood", detail: "Alcohol most weeks, from your profile, against a 30-day mood average under 3.2 of 5.", sources: [.symptoms], you: true, uses: "Smoking and alcohol", prefixes: ["mind-alcohol"]),
        ProfileRule(id: "you-mind-men", title: "How low mood shows up in men", detail: "The men's signs check (anger, drinking, risk-taking, pulling away) at 7 or more of 14.", sources: [.symptoms], you: true, uses: "Men's health", prefixes: ["mind-men"]),
        ProfileRule(id: "you-pregnancy", title: "Pregnancy and your medicines", detail: "Being pregnant while on prescriptions: context to check every medicine with your doctor.", sources: [.prescriptions], you: true, uses: "Sex at birth", prefixes: ["you-pregnancy-"]),
    ]
}

/// "How it's built": what the Health Profile reads and how it joins it, for the
/// score, one source, a pair of sources or you. Opened by tapping the map's
/// score, a source or a number, or the You card. See DESIGN.md › Overall Health Profile.
struct ProfileExplainView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Subject: Hashable, Identifiable {
        case score
        case source(HealthSource)
        case pair(HealthSource, HealthSource)
        case you

        var id: String {
            switch self {
            case .score: "score"
            case let .source(source): "source-\(source.rawValue)"
            case let .pair(a, b): "pair-\(a.rawValue)-\(b.rawValue)"
            case .you: "you"
            }
        }
    }

    let subject: Subject
    let profile: CrossProfile
    var onOpen: (CrossInsight) -> Void = { _ in }
    var onShowInList: (HealthProfileView.Filter) -> Void = { _ in }
    var onEditProfile: () -> Void = {}
    var onAskCare: (CareTopic) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]

    private let person = UserProfile.current
    private var calendar: Calendar { Day.calendar }

    // MARK: What it covers

    private var insights: [CrossInsight] {
        switch subject {
        case .score: profile.insights
        case let .source(source): profile.insights.filter { $0.touches(source) }
        case let .pair(a, b): profile.insights(between: a, and: b)
        case .you: profile.insights.filter(\.fromProfile)
        }
    }

    private var rules: [ProfileRule] {
        switch subject {
        case .score: ProfileRule.all
        case let .source(source): ProfileRule.all.filter { $0.sources.contains(source) }
        case let .pair(a, b): ProfileRule.all.filter { $0.sources.contains(a) && $0.sources.contains(b) }
        case .you: ProfileRule.all.filter(\.you)
        }
    }

    /// The connections that move the score: sample metrics never do.
    private var counted: [CrossInsight] { MetricsData.shared.isReal ? insights : insights.filter { !$0.usesSampleData } }

    private var net: Double { counted.reduce(0) { $0 + $1.points } }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(Typography.subtext)
                            .fontWeight(.semibold)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .frame(width: 40, height: 40)
                            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    Spacer()
                }

                header
                    .padding(.top, 18)

                facts
                    .padding(.top, 20)

                switch subject {
                case .score:
                    scoreMaths.padding(.top, 26)
                    standings.padding(.top, 26)
                    biggest.padding(.top, 26)
                case .you:
                    youAnswers.padding(.top, 26)
                    rulesSection.padding(.top, 26)
                    connectionList.padding(.top, 26)
                default:
                    reads.padding(.top, 26)
                    rulesSection.padding(.top, 26)
                    connectionList.padding(.top, 26)
                }

                actions
                    .padding(.top, 28)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .skyBackground(.myHealth)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .presentationDetents([.large])
        .photoSheet(photoTheme)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .enableInjection()
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch subject {
            case .score:
                Eyebrow("How your score is built", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(profile.score)")
                        .font(Typography.numeral(56))
                    Text(profile.band)
                        .font(Typography.cardTitle)
                        .foregroundStyle(bandColor)
                }
                lead("Your score comes from connections: places where two of your records, or your records and your profile, say something about each other. A result out of range counts too, even when nothing else mentions it. It isn't a diagnosis or a measure of how healthy you are.")
                if let held = profile.held { lead(held) }
                if let mixed = profile.disagreement { lead(mixed) }
            case let .source(source):
                Eyebrow("Source", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                HStack(spacing: 12) {
                    SourceStack(sources: [source], size: 44)
                    Text(source.title)
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                lead(intro(for: source))
            case let .pair(a, b):
                Eyebrow("Connection", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                HStack(spacing: 12) {
                    SourceStack(sources: [a, b], size: 40)
                    Text("\(a.short) × \(b.short)")
                        .font(Typography.cardTitle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                lead("How your \(a.title.lowercased()) and \(b.title.lowercased()) are read together, and what that found.")
            case .you:
                Eyebrow("You in your Health Profile", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                HStack(spacing: 14) {
                    ZStack {
                        ProgressRing(progress: person.completeness, lineWidth: 5, color: (photoTheme?.tone ?? Sky.myHealth.eyebrow), track: .white.opacity(0.7))
                        UserAvatar(size: 48)
                    }
                    .frame(width: 66, height: 66)
                    Text(person.name.isEmpty ? "You" : person.name)
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                lead("What you've told us about yourself is read against your records: a condition against the tests that track it, an allergy against what's prescribed, your sleep times against how you sleep.")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func lead(_ text: String) -> some View {
        Text(text)
            .font(Typography.subtext)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Mood over 30 days and the latest check-in, for the Symptoms & mood source.
    private var mindLine: String {
        let mind = MindCache.summary
        let logged = mind.days(30).compactMap { $0.mood }.count
        var parts: [String] = []
        if let average = mind.average {
            parts.append("\(MindStyle.words[min(max(Int(average.rounded()) - 1, 0), 4)]) on average, \(logged) of 30 days logged")
        }
        if let check = mind.latest(.phq9), let info = MindCheck.check(.phq9) {
            parts.append("mood check \(check.score) (\(info.band(check.score).title.lowercased()))")
        }
        return parts.isEmpty ? "Not logged yet: one tap a day in Mind" : parts.joined(separator: " · ")
    }

    private func intro(for source: HealthSource) -> String {
        switch source {
        case .metrics: "Your sleep, steps and resting heart rate, day by day. They're read against symptom days, new medicines and lab changes."
        case .labs: "Every lab result, by test and over time. Results are read against your medicines, your symptoms and your profile."
        case .prescriptions: "Each prescription, when it started and what it's for. It's read against the tests it can change, the symptoms it treats or can cause, and your steps."
        case .symptoms: "Every note by area and day, and your mood and check-ins from Mind. They're read against your sleep, steps and heart rate, your medicines and your lab results."
        }
    }

    private var bandColor: Color { Theme.scoreColor(profile.score) }

    // MARK: Facts

    private var facts: some View {
        let points = Int(net.rounded())
        let helping = insights.filter { $0.effect == .helping }.count
        let watch = insights.filter { $0.effect == .watch }.count
        return HStack(spacing: 0) {
            switch subject {
            case let .source(source):
                fact("\(Int(((profile.standing[source] ?? 0.72) * 100).rounded()))%", label: "Standing", color: (photoTheme?.cream ?? Theme.ink))
            case .you:
                fact("\(person.answered)/\(person.checklist.count)", label: "Details", color: (photoTheme?.cream ?? Theme.ink))
            default:
                fact("\(insights.count)", label: "Connections", color: (photoTheme?.cream ?? Theme.ink))
            }
            divider
            fact("\(helping)", label: "Helping", color: Theme.good)
            divider
            fact("\(watch)", label: "To watch", color: Theme.Metric.orange)
            divider
            fact(points == 0 ? "0" : "\(points > 0 ? "+" : "−")\(abs(points))", label: "Score points", color: points > 0 ? Theme.good : points < 0 ? Theme.Metric.orange : (photoTheme?.cream ?? Theme.ink))
        }
        .padding(.vertical, 14)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    private var divider: some View {
        Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 36)
    }

    private func fact(_ value: String, label: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(Typography.numeral(24))
                .foregroundStyle(color)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func section<Content: View>(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Typography.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let note {
                    Text(note)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content()
        }
    }

    // MARK: Score

    /// The arithmetic, step by step.
    private var scoreMaths: some View {
        let helping = counted.filter { $0.points > 0 }
        let watch = counted.filter { $0.points < 0 }
        let context = insights.filter { $0.points == 0 || !counted.contains($0) }
        let up = helping.reduce(0) { $0 + $1.points }
        let down = watch.reduce(0) { $0 + $1.points }
        return section("The maths", note: "The same every time, so you can check it.") {
            VStack(spacing: 0) {
                step("1", "Everyone starts at 72", detail: "With nothing either way, you'd score 72.", value: "72", color: (photoTheme?.cream ?? Theme.ink))
                stepDivider
                step("2", "\(helping.count) helping connection\(helping.count == 1 ? "" : "s")", detail: "Each adds up to 8 points, by how strong it is.", value: "+\(number(up))", color: Theme.good)
                stepDivider
                step("3", "\(watch.count) to watch", detail: "Each takes away up to 8 points.", value: "−\(number(abs(down)))", color: Theme.Metric.orange)
                stepDivider
                step("4", "\(context.count) for context", detail: MetricsData.shared.isReal ? "Worth knowing, but they don't move the score." : "Worth knowing, but they don't move the score. Nor do links that use sample sleep, steps or heart rate.", value: "0", color: (photoTheme?.soft ?? Theme.subtle))
                stepDivider
                step("5", "Net \(net >= 0 ? "+" : "−")\(number(abs(net))), eased", detail: "72 + 26 × tanh(net ÷ 30), kept between 20 and 98, so a pile of small findings can't pin it to 0 or 100.", value: "\(profile.score)", color: bandColor)
            }
            .padding(.horizontal, 16)
            .adaptiveGlass(radius: 24, shadow: false)
        }
    }

    private var stepDivider: some View {
        Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)).padding(.leading, 40)
    }

    private func step(_ index: String, _ title: String, detail: String, value: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(index)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.tone ?? Sky.myHealth.eyebrow))
                .frame(width: 26, height: 26)
                .background(Theme.Card.myHealth.opacity(0.22), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.subtext)
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value)
                .font(Typography.numeral(22))
                .foregroundStyle(color)
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    /// Each source, and you: 72% plus what its connections add or take away.
    private var standings: some View {
        let mine = profile.insights.filter(\.fromProfile).reduce(0) { $0 + $1.points }
        let you = max(0.15, min(0.98, 0.72 + mine / 80))
        return section("Where it comes from", note: "How each source stands: 72% plus what its connections add or take away. Tap one for its details.") {
            VStack(spacing: 0) {
                ForEach(HealthSource.allCases) { source in
                    standingRow(symbol: source.symbol, color: source.color, title: source.title, value: profile.standing[source] ?? 0.72, count: profile.insights.filter { $0.touches(source) }.count)
                    stepDivider
                }
                standingRow(symbol: "person.fill", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow), title: "Your profile", value: you, count: profile.insights.filter(\.fromProfile).count)
            }
            .padding(.horizontal, 16)
            .adaptiveGlass(radius: 24, shadow: false)
        }
    }

    private func standingRow(symbol: String, color: Color, title: String, value: Double, count: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color, in: Circle())
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title)
                        .font(Typography.subtext)
                    Spacer()
                    Text("\(Int((value * 100).rounded()))% · \(count) connection\(count == 1 ? "" : "s")")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                        Capsule().fill(color).frame(width: proxy.size.width * value)
                    }
                }
                .frame(height: 6)
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    /// The connections that move the score most.
    private var biggest: some View {
        let top = insights.filter { $0.points != 0 }.prefix(6)
        return section("What moves it most", note: "Tap one to see the records behind it.") {
            if top.isEmpty {
                empty("Nothing moves your score yet. Add a lab report, a prescription, a symptom note or more about yourself.")
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(top)) { insight in
                        insightRow(insight)
                    }
                }
            }
        }
    }

    // MARK: What it reads

    private var reads: some View {
        section("What it reads", note: readsNote) {
            VStack(spacing: 0) {
                ForEach(Array(readLines.enumerated()), id: \.offset) { index, line in
                    if index > 0 { stepDivider }
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: line.symbol)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.tone ?? Sky.myHealth.eyebrow))
                            .frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.title)
                                .font(Typography.subtext)
                            Text(line.detail)
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 16)
            .adaptiveGlass(radius: 24, shadow: false)
        }
    }

    private var readsNote: String? {
        switch subject {
        case .source(.metrics), .pair(.metrics, _), .pair(_, .metrics):
            switch MetricsData.shared.source {
            case .appleHealth: "From Apple Health on this iPhone."
            case .sample: "Sample numbers, not yours, until you connect Apple Health in Daily Metrics. They don't move your score."
            case .none: "Nothing yet: connect Apple Health in Daily Metrics."
            }
        default: nil
        }
    }

    private struct ReadLine {
        let symbol: String
        let title: String
        let detail: String
    }

    private var readLines: [ReadLine] {
        let sources: [HealthSource]
        switch subject {
        case let .source(source): sources = [source]
        case let .pair(a, b): sources = [a, b]
        default: sources = []
        }
        return sources.flatMap(lines(for:))
    }

    private func lines(for source: HealthSource) -> [ReadLine] {
        let now = Date.now
        switch source {
        case .metrics:
            let days = (1...14).compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) }.map { SampleDaily.values(for: $0) }
            func mean(_ list: [Double]) -> Double { list.reduce(0, +) / Double(max(list.count, 1)) }
            return [
                ReadLine(symbol: "moon.zzz.fill", title: "Sleep", detail: "\(HealthProfileEngine.hours(mean(days.map(\.sleep)))) a night over the last 2 weeks"),
                ReadLine(symbol: "figure.walk", title: "Steps", detail: "\(Int(mean(days.map(\.steps))).formatted()) a day over the last 2 weeks"),
                ReadLine(symbol: "heart.fill", title: "Resting heart rate", detail: "\(Int(mean(days.map(\.restingHeartRate)).rounded())) bpm on average"),
            ]
        case .labs:
            let reports = documents.counted.filter { $0.kind == .labReport }
            // The newest result for each test.
            var latest: [String: LabValue] = [:]
            for report in reports.sorted(by: { $0.createdAt < $1.createdAt }) {
                for value in report.results { latest[value.key] = value }
            }
            let flagged = latest.values.filter { $0.flag != .normal }.map { $0.test }.sorted()
            let newest = reports.map(\.createdAt).max()
            return [
                ReadLine(symbol: "doc.text.fill", title: "\(reports.count) report\(reports.count == 1 ? "" : "s")", detail: newest.map { "Newest on \(NoteDates.day($0))" } ?? "None yet"),
                ReadLine(symbol: "testtube.2", title: "\(latest.count) test\(latest.count == 1 ? "" : "s") tracked", detail: flagged.isEmpty ? "All in range at their latest" : "Out of range now: \(flagged.prefix(5).joined(separator: ", "))"),
            ]
        case .prescriptions:
            let all = documents.counted.filter { $0.kind == .prescription }
            let active = all.filter { ($0.endDate ?? .distantFuture) > now }
            let names = active.flatMap { $0.items.map(\.name) }
            return [
                ReadLine(symbol: "doc.text.fill", title: "\(all.count) prescription\(all.count == 1 ? "" : "s")", detail: "\(active.count) still running"),
                ReadLine(symbol: "pills.fill", title: "Current medicines", detail: names.isEmpty ? "None running" : names.prefix(6).joined(separator: ", ")),
            ]
        case .symptoms:
            let since = calendar.date(byAdding: .day, value: -60, to: now) ?? now
            let recent = notes.filter { $0.createdAt >= since }
            let areas = Dictionary(grouping: recent, by: \.category).sorted { $0.value.count > $1.value.count }.prefix(3).map { "\($0.key.title) \($0.value.count)" }
            return [
                ReadLine(symbol: "note.text", title: "\(notes.count) note\(notes.count == 1 ? "" : "s")", detail: "\(recent.count) in the last 60 days"),
                ReadLine(symbol: "square.grid.2x2.fill", title: "Most noted", detail: areas.isEmpty ? "Nothing recent" : areas.joined(separator: " · ")),
                ReadLine(symbol: "leaf.fill", title: "Mood, from Mind", detail: mindLine),
            ]
        }
    }

    // MARK: You

    /// The checklist, and which rules each answer feeds.
    private var youAnswers: some View {
        section("What you've told us", note: "Each answer that's in is read against your records. The ones still missing can't find anything yet.") {
            VStack(spacing: 0) {
                ForEach(Array(person.checklist.enumerated()), id: \.offset) { index, item in
                    if index > 0 { stepDivider }
                    let feeds = ProfileRule.all.filter { rule in rule.uses?.components(separatedBy: ", ").contains(item.title) ?? false }.map(\.title)
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle.dashed")
                            .font(Typography.subtext)
                            .foregroundStyle(item.done ? Theme.good : (photoTheme?.soft ?? Theme.subtle))
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(Typography.subtext)
                            Text(feeds.isEmpty ? usedElsewhere(item.title) : "Connects through: \(feeds.joined(separator: "; ").lowercased())")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if !item.done {
                            Text("Add")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.tone ?? Sky.myHealth.eyebrow))
                        }
                    }
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 16)
            .adaptiveGlass(radius: 24, shadow: false)
        }
    }

    private func usedElsewhere(_ title: String) -> String {
        switch title {
        case "Date of birth": "Used by Care+ and your goals"
        case "Main focus": "Shapes your workouts, goals and challenges"
        case "Activity", "Diet": "Shapes your workouts, goals and Care+"
        default: "Used by your workouts and Care+"
        }
    }

    // MARK: Rules

    private var rulesSection: some View {
        let list = rules
        return section("How it connects", note: "Every check the Health Profile runs here, and what each found. Rules, not guesses, so the same records always give the same result.") {
            if list.isEmpty {
                empty("No checks join these two sources directly; they connect through the others.")
            } else {
                VStack(spacing: 10) {
                    ForEach(list) { rule in
                        ruleCard(rule)
                    }
                }
            }
        }
    }

    private func ruleCard(_ rule: ProfileRule) -> some View {
        let found = insights.filter(rule.matches)
        let sources = HealthSource.allCases.filter { rule.sources.contains($0) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                SourceStack(sources: sources, size: 24, you: rule.you)
                Spacer(minLength: 8)
                Text(found.isEmpty ? "Nothing found" : "\(found.count) found")
                    .font(Typography.caption)
                    .foregroundStyle(found.isEmpty ? (photoTheme?.soft ?? Theme.subtle) : .white)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(found.isEmpty ? (photoTheme?.cream ?? Theme.ink).opacity(0.06) : (photoTheme?.tone ?? Sky.myHealth.eyebrow), in: Capsule())
            }
            Text(rule.title)
                .font(Typography.subtext)
                .fixedSize(horizontal: false, vertical: true)
            Text(rule.detail)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            if let uses = rule.uses {
                Label("From your profile: \(uses.lowercased())", systemImage: "person.fill")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.tone ?? Sky.myHealth.eyebrow))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(found) { insight in
                insightRow(insight)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    // MARK: Connections

    private var connectionList: some View {
        let list = insights
        return section("Its connections", note: list.isEmpty ? nil : "Strongest first. Tap one to see the records behind it.") {
            if list.isEmpty {
                empty(subject == .you ? "Nothing yet. Add conditions, allergies, family history, sleep times or your work to find connections." : "Nothing connects here yet. Adding records over time is what finds them.")
            } else {
                VStack(spacing: 8) {
                    ForEach(list) { insight in
                        insightRow(insight)
                    }
                }
            }
        }
    }

    private func insightRow(_ insight: CrossInsight) -> some View {
        Button { onOpen(insight) } label: {
            HStack(spacing: 10) {
                ConnectionLinkRow(insight: insight, showsSources: true)
            }
        }
        .buttonStyle(CardButtonStyle())
        .overlay(alignment: .topTrailing) {
            let points = Int(insight.points.rounded())
            if points != 0 {
                Text("\(points > 0 ? "+" : "−")\(abs(points))")
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(points > 0 ? Theme.good : Theme.Metric.orange, in: Capsule())
                    .offset(x: 4, y: -6)
                    .accessibilityHidden(true)
            }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(Typography.subtext)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveGlass(radius: 22, shadow: false)
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 10) {
            switch subject {
            case .you:
                wideButton("Edit profile", symbol: "pencil", filled: true, action: onEditProfile)
            case let .source(source):
                if !insights.isEmpty {
                    wideButton("Show these in the list", symbol: "line.3.horizontal.decrease", filled: false) { onShowInList(.source(source)) }
                }
            case let .pair(a, b):
                if !insights.isEmpty {
                    wideButton("Show these in the list", symbol: "line.3.horizontal.decrease", filled: false) { onShowInList(.pair(a, b)) }
                }
            case .score:
                EmptyView()
            }
            wideButton("Ask Care+", symbol: "sparkles", filled: subject != .you) {
                onAskCare(.profile(profile))
            }
        }
    }

    private func wideButton(_ title: String, symbol: String, filled: Bool, action: @escaping () -> Void) -> some View {
        AsyncButton(label: title, leadingSymbol: symbol, tone: filled ? (photoTheme?.cream ?? Theme.ink) : .white.opacity(0.75), ink: filled ? .white : (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
            action()
        }
        .frame(maxWidth: .infinity)
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}
