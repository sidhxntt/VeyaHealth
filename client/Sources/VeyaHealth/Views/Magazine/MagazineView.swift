import SwiftData
import SwiftUI

/// The weekly health magazine (Profile › the magazine icon, top right): "The Health Edit", one issue a week written on
/// Veya Health's servers about health in India only, from that week's Indian health news, new Indian studies and
/// well-established facts on trusted health sites
/// (server/app/services/magazine.py). Every story names the page it comes from, with a link; nothing is about the
/// person. Laid out as a magazine you swipe through: the cover (the week, the cover line and what's inside), a page
/// per story (its kind and topic, headline, standfirst, a few short paragraphs, a "Try this" line and its source),
/// and a last page of every source and what the magazine is. On the photograph, in its light (DESIGN.md › Home › On
/// the photograph). Nothing is fetched here: the issue is fetched in the background and kept on the iPhone
/// (`MagazineIssue.refresh`, on opening the app, coming back to it and background refresh), so this screen always
/// opens on a finished issue, without a connection. Profile shows the icon only once an issue is kept.
struct MagazineView: View {
    /// A story to open at (its position in the server's issue): Care+'s "Read more" chip, the Health Profile's card.
    var startAt: Int? = nil

    @Environment(\.photoTheme) private var photoTheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openCare) private var openCare
    // The kept issue: a newer one fetched while this is open replaces it, back on the cover.
    @AppStorage(MagazineIssue.key) private var kept: Data?
    @State private var page = 0
    @Query(sort: \SymptomNote.createdAt, order: .reverse) private var notes: [SymptomNote]
    @Query(sort: \MedicalDocument.createdAt) private var documents: [MedicalDocument]
    /// "For you": which stories touch this person's records, worked out on this iPhone (`MagazineMatch`).
    @State private var match = MagazineMatch(reasons: [:])

    private var issue: MagazineIssue? { kept.flatMap(MagazineIssue.decode(data:)) }

    /// The reading order: the cover story, then the stories for this person, then the rest. Story positions in the
    /// server's issue; page 1 is `order[0]`.
    private func order(_ issue: MagazineIssue) -> [Int] { match.order(issue) }

    private var cream: Color { photoTheme?.cream ?? Theme.ink }
    private var soft: Color { photoTheme?.soft ?? Theme.subtle }
    private var tone: Color { photoTheme?.tone ?? Sky.myHealth.eyebrow }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
                if let issue {
                    Text("\(page + 1) of \(issue.stories.count + 2)")
                        .font(Typography.caption)
                        .foregroundStyle(soft)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(cream)
            .padding(.horizontal, ScreenLayout.margin)

            if let issue {
                TabView(selection: $page) {
                    cover(issue).tag(0)
                    ForEach(Array(order(issue).enumerated()), id: \.element) { position, index in
                        storyPage(issue.stories[index], index: index, week: issue.week, number: position + 1).tag(position + 1)
                    }
                    sources(issue).tag(issue.stories.count + 1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.snappy, value: page)
                .sensoryFeedback(.selection, trigger: page)
            } else {
                empty
            }
        }
        .foregroundStyle(cream)
        .skyBackground(.myHealth)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .onChange(of: kept) { _, _ in page = 0 }
        .onAppear {
            match = MagazineMatch(notes: notes, documents: documents)
            if let startAt, let issue, let position = order(issue).firstIndex(of: startAt) { page = position + 1 }
        }
    }

    // MARK: Pages

    private func cover(_ issue: MagazineIssue) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("Veya Weekly · \(issue.weekLine)", color: tone)
                Text("The Health Edit")
                    .font(Typography.title)
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                Rectangle().fill(cream.opacity(0.5)).frame(height: 1).padding(.top, 14)
                if let lead = issue.stories.first {
                    picture(lead)
                        .padding(.top, 22)
                }
                Text(issue.title)
                    .font(Typography.heading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 22)
                if let lead = issue.stories.first {
                    Text(lead.dek)
                        .font(Typography.subtext)
                        .foregroundStyle(soft)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
                Eyebrow("In this issue", color: tone)
                    .padding(.top, 30)
                VStack(spacing: 0) {
                    ForEach(Array(order(issue).enumerated()), id: \.element) { position, storyIndex in
                        let story = issue.stories[storyIndex]
                        Button { withAnimation(.snappy) { page = position + 1 } } label: {
                            HStack(alignment: .top, spacing: 14) {
                                Text(String(format: "%02d", position + 1))
                                    .font(Typography.caption)
                                    .foregroundStyle(soft)
                                    .monospacedDigit()
                                    .frame(width: 22, alignment: .leading)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(story.kindTitle) · \(story.kicker)")
                                        .font(Typography.caption)
                                        .foregroundStyle(tone)
                                    Text(story.headline)
                                        .font(Typography.subtext)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let reason = match.reason(for: story) {
                                        forYou(reason)
                                            .padding(.top, 2)
                                    }
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(Typography.caption)
                                    .foregroundStyle(soft)
                                    .padding(.top, 4)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if position < issue.stories.count - 1 {
                            Rectangle().fill(cream.opacity(0.12)).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .adaptiveGlass(radius: 24, shadow: false)
                .padding(.top, 10)
                Label("Swipe to read", systemImage: "hand.draw")
                    .font(Typography.caption)
                    .foregroundStyle(soft)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 22)
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    /// "For you · Your LDL on 12 Aug": why a story is this person's, from their own records.
    private func forYou(_ reason: MagazineMatch.Reason) -> some View {
        Label("For you · \(reason.text)", systemImage: "sparkles")
            .font(Typography.caption)
            .foregroundStyle(cream)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("For you, because of \(reason.text)")
    }

    private func storyPage(_ story: MagazineIssue.Story, index: Int, week: String, number: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                picture(story)
                    .padding(.bottom, 18)
                HStack(alignment: .top) {
                    Eyebrow("\(story.kindTitle) · \(story.kicker)", color: tone)
                    Spacer()
                    Image(systemName: story.symbol)
                        .font(Typography.heading)
                        .foregroundStyle(cream.opacity(0.9))
                        .accessibilityHidden(true)
                }
                if let reason = match.reason(for: story) {
                    forYou(reason)
                        .padding(.top, 8)
                }
                Text(story.headline)
                    .font(Typography.heading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                    .accessibilityAddTraits(.isHeader)
                Text(story.dek)
                    .font(Typography.cardTitle)
                    .foregroundStyle(soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                Rectangle().fill(cream.opacity(0.3)).frame(height: 1).padding(.vertical, 20)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(story.body.enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph)
                            .font(Typography.subtext)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label("Try this", systemImage: "lightbulb")
                        .font(Typography.caption)
                        .foregroundStyle(tone)
                    Text(story.takeaway)
                        .font(Typography.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .adaptiveGlass(radius: 20, shadow: false)
                .padding(.top, 22)
                // What it means for them: Care+ with this story and their Health Profile (the server reads its own
                // copy of the story; see DESIGN.md › Health magazine).
                AsyncButton(label: "Ask Care+ about this", leadingSymbol: "sparkles", tone: cream, instant: true, showsLine: false) {
                    openCare(.magazine(story, index: index, week: week))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
                sourceLine(story.source)
                    .padding(.top, 16)
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Story \(number)")
    }

    /// The story's picture: its source page's own preview picture, credited to the source. Nothing at all while it
    /// loads, without a connection or when the story has none (no grey block on the photograph).
    @ViewBuilder private func picture(_ story: MagazineIssue.Story) -> some View {
        if let url = story.picture.flatMap(URL.init(string:)) {
            AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.3))) { phase in
                if let image = phase.image {
                    VStack(alignment: .leading, spacing: 6) {
                        Color.clear
                            .aspectRatio(16 / 10, contentMode: .fit)
                            .overlay { image.resizable().scaledToFill() }
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .accessibilityHidden(true)
                        Text("Picture: \(story.source.name)")
                            .font(Typography.caption)
                            .foregroundStyle(soft)
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    private func sourceLine(_ source: MagazineIssue.Source) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Source: \(source.name)\(source.publishedLine.map { " · \($0)" } ?? "")")
                .font(Typography.caption)
                .foregroundStyle(soft)
            if let url = URL(string: source.url) {
                Link(destination: url) {
                    Label("Read the source", systemImage: "arrow.up.right")
                        .font(Typography.caption)
                        .foregroundStyle(cream)
                        .frame(minHeight: 32)
                }
            }
        }
    }

    private func sources(_ issue: MagazineIssue) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("About this issue", color: tone)
                Text("Where it comes from")
                    .font(Typography.heading)
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                Text("Written by Veya Health for the week of \(issue.weekLine) about health in India only: Indian health news, new Indian studies and facts, from India's health bodies, Indian and international medical journals and Indian news sites. Every story names its page, and its picture is that page's own; nothing here is about you.")
                    .font(Typography.subtext)
                    .foregroundStyle(soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(issue.stories.enumerated()), id: \.offset) { index, story in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(story.headline)
                                .font(Typography.subtext)
                                .fixedSize(horizontal: false, vertical: true)
                            sourceLine(story.source)
                        }
                        .padding(.vertical, 10)
                        if index < issue.stories.count - 1 {
                            Rectangle().fill(cream.opacity(0.12)).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .adaptiveGlass(radius: 24, shadow: false)
                .padding(.top, 20)
                Text("General health information, not medical advice. Talk to your doctor about what's right for you.")
                    .font(Typography.caption)
                    .foregroundStyle(soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    /// No issue on this iPhone yet. Not normally seen: Profile shows the icon only once one is kept.
    private var empty: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "newspaper")
                .font(Typography.heading)
                .foregroundStyle(tone)
            Text("Your first issue is on its way")
                .font(Typography.cardTitle)
                .multilineTextAlignment(.center)
            Text("It arrives on its own in the background. Nothing to do here.")
                .font(Typography.subtext)
                .foregroundStyle(soft)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, ScreenLayout.margin)
    }
}

// MARK: - The issue

/// One issue as the server sends it (`magazine.Issue` in server/app/services/magazine.py).
struct MagazineIssue: Codable, Equatable {
    struct Source: Codable, Equatable {
        var name: String
        var url: String
        var published: String?

        /// "3 Dec 2026".
        var publishedLine: String? {
            published.flatMap(MagazineIssue.day)?.formatted(.dateTime.day().month(.abbreviated).year())
        }
    }

    struct Story: Codable, Equatable {
        var kind: String
        var kicker: String
        var headline: String
        var dek: String
        var body: [String]
        var takeaway: String
        var source: Source
        /// The source page's preview picture (https), or nil: older issues and pages without one.
        var picture: String?
        /// What it's about, from the server's fixed list (`HealthTopic`); nil in issues written before 7 Dec.
        var topics: [String]?

        var kindTitle: String { kind == "fact" ? "Fact" : "Trend" }

        /// A symbol for the topic, from words in its kicker and headline.
        var symbol: String {
            let words = "\(kicker) \(headline)".lowercased()
            let table: [(String, [String])] = [
                ("heart.fill", ["heart", "blood pressure", "cholesterol", "cardio", "stroke"]),
                ("moon.zzz.fill", ["sleep"]),
                ("drop.fill", ["diabet", "sugar", "glucose", "water", "hydrat"]),
                ("fork.knife", ["food", "diet", "nutrition", "eat", "salt", "vitamin"]),
                ("brain.head.profile", ["mind", "mental", "stress", "anxiety", "depress", "brain"]),
                ("lungs.fill", ["lung", "air", "smok", "breath", "asthma", "pollution"]),
                ("allergens", ["flu", "virus", "dengue", "infect", "vaccin", "covid", "malaria", "tb", "tubercul"]),
                ("figure.walk", ["exercise", "walk", "activity", "fitness", "step"]),
                ("sun.max.fill", ["sun", "heat", "summer"]),
            ]
            return table.first { $0.1.contains { words.contains($0) } }?.0 ?? "cross.case.fill"
        }
    }

    var title: String
    var week: String
    var stories: [Story]

    /// "Week of 7 Dec".
    var weekLine: String {
        Self.day(week).map { "Week of \($0.formatted(.dateTime.day().month(.abbreviated)))" } ?? "This week"
    }

    /// "2026-12-07" as that day.
    static func day(_ raw: String) -> Date? {
        let parts = raw.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Day.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static let key = "magazine.issue"

    static func decode(_ raw: JSON) -> MagazineIssue? {
        guard let data = try? JSONSerialization.data(withJSONObject: raw) else { return nil }
        return decode(data: data)
    }

    static func decode(data: Data) -> MagazineIssue? {
        try? JSONDecoder().decode(MagazineIssue.self, from: data)
    }

    /// The last issue fetched, kept so the magazine opens at once and without a connection.
    static var saved: MagazineIssue? {
        UserDefaults.standard.data(forKey: key).flatMap(decode(data:))
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    private static let checkedKey = "magazine.checkedAt"
    /// How often the background fetch asks the server: issues change once a week, so a few times a day is plenty.
    static let checkGap: TimeInterval = 3 * 3600

    /// Fetches the newest issue in the background and keeps it (on opening the app, coming back to it, and
    /// background refresh). Never from the magazine screen, and never asks the server to write one: the server
    /// writes each week's issue on its own schedule. Quiet on any failure; the kept issue stays.
    @MainActor
    static func refresh(now: Date = .now) async {
        guard APIClient.shared.isSignedIn, AppConfig.shared.magazine else { return }
        let defaults = UserDefaults.standard
        if let last = defaults.object(forKey: checkedKey) as? Date, now.timeIntervalSince(last) < checkGap,
           now >= last, saved != nil { return }
        guard let reply = try? await APIClient.shared.send("GET", "/v1/magazine") else { return }
        defaults.set(now, forKey: checkedKey)
        if let raw = reply["issue"] as? JSON, let fresh = decode(raw), fresh != saved { fresh.save() }
    }
}
