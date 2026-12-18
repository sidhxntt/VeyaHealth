import Charts
import Inject
import SwiftData
import SwiftUI

/// Men's Health, from My Health (and Home): heart and metabolism at a glance
/// (blood pressure, waist, cholesterol, blood sugar and what raises the risk),
/// quick logs, blood pressure over time, a mood check-in, the prostate symptom
/// score, what the Health Profile connects, men's lab ranges, screenings by age,
/// and privacy. See DESIGN.md › Men-friendly.
struct MensHealthView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onOpenLabs: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openCare) private var openCare
    @Environment(\.openMind) private var openMind
    @Query(sort: \MensLog.day) private var logs: [MensLog]
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @AppStorage(ProfileKeys.name) private var name = ""
    private let profileWatch = ProfileWatch()

    @State private var logging: MensLogKind?
    @State private var opened: CrossInsight?
    @State private var appeared = false

    private let accent = MenStyle.accent

    private var details: HealthDetails { UserProfile.resolvedDetails(detailsJSON, gender: genderRaw) }

    private func update(_ change: (inout HealthDetails) -> Void) {
        var copy = details
        change(&copy)
        detailsJSON = copy.json
    }

    /// The waist logged here or in the profile, or else the latest weigh-in's (Weight and Body keeps its own: it
    /// showed 90 cm while this said "Measure it", 18 Dec).
    private static func waist(_ summary: MensSummary) -> Double? {
        summary.waistCm ?? FitnessCache.weights.last(where: { $0.waistCm != nil })?.waistCm
    }

    var body: some View {
        let _ = profileWatch.stamp
        let summary = MensSummary.build(logs.map(\.snapshot), details: details)
        let labs = RecordTrends.labs(in: documents)
        let person = UserProfile.current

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
                ScoreAvatar()
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Men's health", color: (photoTheme?.tone ?? Sky.metrics.eyebrow))
                    // "Hi Sid," on one line as the heading; the question under it.
                    SplitHeading(greeting)
                        .padding(.top, 6)

                    heartHero(summary: summary, labs: labs, person: person)
                        .padding(.top, 18)
                        .opacity(appeared ? 1 : 0)
                        .scaleEffect(appeared ? 1 : 0.94)

                    logButtons
                        .padding(.top, 14)

                    bloodPressureSection(summary)
                    moodSection(summary)
                    prostateSection(summary, age: person.age)
                    connections
                    labsSection(labs, age: person.age)
                    screeningsSection(person)
                    privacySection

                    AsyncButton(label: "Ask Care+", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                        openCare(.mensHealth(summary: summary.careText))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 26)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 36)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.metrics)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .sheet(item: $logging) { kind in
            MensLogSheet(kind: kind)
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(item: $opened) { insight in
            ConnectionDetailView(insight: insight, profile: CrossProfile.build(notes: notes, documents: documents)) { topic in
                opened = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    openCare(topic)
                }
            }
        }
        .onAppear {
            MensCache.refresh(in: context)
            withAnimation(.spring(duration: 0.8, bounce: 0.25).delay(0.1)) { appeared = true }
        }
        .enableInjection()
    }

    private var greeting: String {
        let first = name.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        return "\(first.isEmpty ? "Hello" : "Hi \(first)"),\nhow are you keeping?"
    }

    // MARK: Hero

    /// What raises heart risk, from the profile, logs and labs.
    private func risks(summary: MensSummary, labs: RecordTrends.LabSummary, person: UserProfile) -> [String] {
        let all = labs.trends + labs.singles
        func high(_ key: String) -> Bool { all.first { $0.key == key }?.latest.flag == .high }
        var out: [String] = []
        if let age = person.age, age >= 45 { out.append("Age \(age)") }
        if person.details.smoking?.smokesNow == true { out.append("Smoking") }
        if person.has(.highBloodPressure) || (summary.average.map { $0.systolic >= 140 || $0.diastolic >= 90 } ?? false) { out.append("Blood pressure") }
        if person.has(.diabetes) || person.has(.prediabetes) || high("hba1c") { out.append("Blood sugar") }
        if person.has(.highCholesterol) || high("ldl") { out.append("Cholesterol") }
        if let waist = Self.waist(summary), waist >= 94 { out.append("Waist") }
        if person.runs(.heartDisease) { out.append("Family history") }
        if person.details.activity == .sitting { out.append("Sitting a lot") }
        return out
    }

    private func heartHero(summary: MensSummary, labs: RecordTrends.LabSummary, person: UserProfile) -> some View {
        let all = labs.trends + labs.singles
        let ldl = all.first { $0.key == "ldl" }
        let sugar = all.first { $0.key == "hba1c" }
        let list = risks(summary: summary, labs: labs, person: person)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "heart.fill")
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(accent, in: Circle())
                Text("Heart and metabolism")
                    .font(Typography.button)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    tile("Blood pressure",
                         value: summary.latest.map { "\($0.systolic)/\($0.diastolic)" },
                         band: summary.latest.map { MensSummary.band($0.systolic, $0.diastolic) },
                         empty: "Log it") { logging = .bloodPressure }
                    tile("Waist",
                         value: Self.waist(summary).map { "\(Int($0)) cm" },
                         band: Self.waist(summary).map { MensSummary.waistBand($0) },
                         empty: "Measure it") { logging = .waist }
                }
                GridRow {
                    tile("LDL cholesterol",
                         value: ldl.map { "\($0.latest.display)" },
                         band: labBand(ldl),
                         empty: "No result", action: onOpenLabs)
                    tile("HbA1c",
                         value: sugar.map { "\($0.latest.display)" },
                         band: labBand(sugar),
                         empty: "No result", action: onOpenLabs)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(list.isEmpty ? "Nothing in your profile raises your heart risk right now." : "\(list.count) thing\(list.count == 1 ? "" : "s") raise\(list.count == 1 ? "s" : "") your heart risk")
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                if !list.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(list, id: \.self) { item in
                            Text(item)
                                .font(Typography.caption)
                                .foregroundStyle(photoTheme == nil ? MenStyle.deep : MenStyle.light)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(accent.opacity(0.12), in: Capsule())
                        }
                    }
                }
                Text("Heart disease starts earlier in men. Each of these can be changed or watched, apart from age and family.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 32)
    }

    private func labBand(_ test: RecordTrends.TestTrend?) -> (title: String, color: Color)? {
        guard let flag = test?.latest.flag else { return nil }
        switch flag {
        case .normal: return ("In range", Theme.good)
        case .high: return ("High", Theme.Metric.orange)
        case .low: return ("Low", Theme.Metric.orange)
        }
    }

    private func tile(_ title: String, value: String?, band: (title: String, color: Color)?, empty: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                Text(value ?? empty)
                    .font(value == nil ? Typography.subtext : Typography.numeral(24))
                    .foregroundStyle(value == nil ? accent : (photoTheme?.cream ?? Theme.ink))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let band {
                    Text(band.title)
                        .font(Typography.caption)
                        .foregroundStyle(band.color)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .combine)
    }

    // MARK: Logs

    private var logButtons: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                logButton(.bloodPressure)
                logButton(.waist)
            }
            GridRow {
                logButton(.mood)
                logButton(.prostate)
            }
        }
    }

    private func logButton(_ kind: MensLogKind) -> some View {
        Button { logging = kind } label: {
            HStack(spacing: 8) {
                Image(systemName: kind.symbol)
                Text(kind.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "plus")
                    .font(Typography.caption)
                    .fontWeight(.bold)
            }
            .font(Typography.subtext)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
    }

    private func bloodPressureSection(_ summary: MensSummary) -> some View {
        section("Blood pressure", symbol: "heart.text.square.fill") {
            if summary.readings.isEmpty {
                Text("Log a reading from a home monitor or the pharmacy. A few mornings in a row tell more than one reading.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                let recent = Array(summary.readings.suffix(14))
                if recent.count >= 2 {
                    Chart {
                        RuleMark(y: .value("Line", 140))
                            .foregroundStyle(Theme.Metric.red.opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        ForEach(Array(recent.enumerated()), id: \.offset) { index, reading in
                            LineMark(x: .value("Reading", index), y: .value("mmHg", reading.systolic), series: .value("Kind", "Top"))
                                .foregroundStyle(photoTheme == nil ? accent : MenStyle.light)
                                .symbol(.circle)
                            LineMark(x: .value("Reading", index), y: .value("mmHg", reading.diastolic), series: .value("Kind", "Bottom"))
                                .foregroundStyle(MenStyle.light)
                                .symbol(.circle)
                        }
                    }
                    .chartXAxis(.hidden)
                    .chartYScale(domain: 40...200)
                    .frame(height: 140)
                    .clipped()
                    HStack(spacing: 14) {
                        legend("Top (systolic)", accent)
                        legend("Bottom (diastolic)", MenStyle.light)
                        legend("140 line", Theme.Metric.red.opacity(0.6))
                    }
                }
                if let average = summary.average {
                    let band = MensSummary.band(average.systolic, average.diastolic)
                    line("14-day average", "\(average.systolic)/\(average.diastolic) · \(band.title)", color: band.color)
                }
                if summary.highReadings > 0 {
                    line("High readings this month", "\(summary.highReadings)", color: Theme.Metric.red)
                }
                if let latest = summary.latest {
                    line("Latest", "\(latest.systolic)/\(latest.diastolic) on \(latest.day.formatted(.dateTime.day().month(.abbreviated)))", color: (photoTheme?.cream ?? Theme.ink))
                }
            }
        }
    }

    private func moodSection(_ summary: MensSummary) -> some View {
        section("Mood check-in", symbol: "face.smiling", action: ("Check in", { logging = .mood })) {
            if let mood = summary.mood {
                let low = mood.score >= 3
                line("Last check-in", "\(mood.day.formatted(.dateTime.day().month(.abbreviated))) · \(low ? "worth a talk" : "coping")", color: low ? Theme.Metric.orange : Theme.good)
                if low {
                    Text("Talking helps, and so does treatment. Your doctor is a good first step. If you ever think about harming yourself, call your local emergency number now.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("Men are less likely to say when they're struggling. Two quick questions every couple of weeks keep an eye on it.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            Button { openMind() } label: {
                Label("More in Mind: daily mood, the full check-ins, tools and help lines", systemImage: "leaf.fill")
                    .font(Typography.caption)
                    .foregroundStyle(photoTheme?.cream ?? MindStyle.deep)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain)
        }
    }

    private func prostateSection(_ summary: MensSummary, age: Int?) -> some View {
        section("Prostate check", symbol: "drop.triangle.fill", action: ("Take it", { logging = .prostate })) {
            if let prostate = summary.prostate {
                let band = MensQuestions.prostateBand(prostate.score)
                line("Last score", "\(prostate.score) of 35 · \(band.title)", color: band.color)
                line("Up at night", prostate.night == 0 ? "Not at all" : "\(prostate.night == 5 ? "5 or more" : "\(prostate.night)") time\(prostate.night == 1 ? "" : "s")", color: (photoTheme?.cream ?? Theme.ink))
                Text(band.advice)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text((age ?? 0) >= 40
                 ? "Seven questions about peeing, used by doctors. Worth doing every few months, and before a check-up."
                 : "Seven questions about peeing, used by doctors. Mostly useful from 40, or if something has changed.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var connections: some View {
        let profile = CrossProfile.build(notes: notes, documents: documents)
        let mine = profile.insights.filter { $0.id.hasPrefix("you-him-") }
        if !mine.isEmpty {
            section("What your Health Profile sees", symbol: "point.3.connected.trianglepath.dotted") {
                ForEach(mine) { insight in
                    Button { opened = insight } label: {
                        ConnectionLinkRow(insight: insight, showsSources: true)
                    }
                    .buttonStyle(CardButtonStyle())
                }
            }
        }
    }

    private func labsSection(_ labs: RecordTrends.LabSummary, age: Int?) -> some View {
        let all = labs.trends + labs.singles
        return section("Labs for men", symbol: "testtube.2", action: ("Lab Reports", onOpenLabs)) {
            ForEach(MaleLabs.keys, id: \.self) { key in
                if let range = MaleLabs.range(for: key, age: age) {
                    let test = all.first { $0.key == key || (key == "psa" && $0.key == "prostate specific antigen") }
                    let value = test?.last.value
                    let low = value.map { v in range.low.map { v < $0 } ?? false } ?? false
                    let high = value.map { v in range.high.map { v > $0 } ?? false } ?? false
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(test?.test ?? (key == "psa" ? "PSA" : key == "hdl" ? "HDL" : key.capitalized))
                                .font(Typography.subtext)
                            Text("Men: \(range.text) \(range.unit) · \(range.why)")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(value.map { "\($0.formatted(.number.precision(.fractionLength(0...1))))" } ?? "No result")
                            .font(Typography.caption)
                            .foregroundStyle(value == nil ? (photoTheme?.soft ?? Theme.subtle) : (low || high ? Color.white : Theme.good))
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(value == nil ? (photoTheme?.cream ?? Theme.ink).opacity(0.06) : (low || high ? Theme.Metric.orange : Theme.good.opacity(0.14)), in: Capsule())
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func screeningsSection(_ person: UserProfile) -> some View {
        let items = MenScreening.applying(to: person)
        return section("Screenings", symbol: "checklist") {
            if person.age == nil {
                Text("Add your date of birth in Edit profile to see the screenings for your age.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.due ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(Typography.subtext)
                        .foregroundStyle(item.due ? accent : Theme.good)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.screening.title)
                            .font(Typography.subtext)
                        Text(item.screening.detail)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        Text(item.last.map { "Last: \($0.formatted(.dateTime.day().month(.abbreviated).year()))" } ?? "Not recorded yet")
                            .font(Typography.caption)
                            .foregroundStyle(item.due ? accent : (photoTheme?.soft ?? Theme.subtle))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Button {
                        update { d in
                            var map = d.screenings ?? [:]
                            map[item.screening.id] = .now
                            d.screenings = map
                        }
                    } label: {
                        Text("Done today")
                            .font(Typography.caption)
                            .foregroundStyle(.white)
                            .fixedSize()
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(item.due ? accent : (photoTheme?.cream ?? Theme.ink).opacity(0.3), in: Capsule())
                    }
                    .buttonStyle(CardButtonStyle())
                }
                .padding(.vertical, 6)
            }
            Toggle(isOn: Binding(get: { details.prostateFamily ?? false }, set: { value in update { $0.prostateFamily = value } })) {
                Text("Father or brother had prostate cancer")
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(Theme.good)
            .padding(.top, 4)
        }
    }

    private var privacySection: some View {
        section("Your privacy", symbol: "lock.fill") {
            Text("Your logs are private to your account and encrypted. Reminders about them never say what they're about on the lock screen.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: Binding(get: { details.mensInReports ?? false }, set: { value in update { $0.mensInReports = value } })) {
                Text("Include these logs in doctor PDFs")
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(Theme.good)
        }
    }

    // MARK: Pieces

    private func legend(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize()
        }
    }

    private func line(_ title: String, _ value: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value)
                .font(Typography.subtext)
                .foregroundStyle(color)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func section<Content: View>(_ title: String, symbol: String, action: (String, () -> Void)? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(accent, in: Circle())
                Text(title)
                    .font(Typography.button)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                if let action {
                    Button(action.0, action: action.1)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.tone ?? Sky.metrics.eyebrow))
                }
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 24, shadow: false)
        .padding(.top, 14)
    }
}
