import Foundation
import Testing
@testable import VeyaHealth

/// The health magazine's topics and "For you" (7 Dec): stories are put on topics from the server's tags or their
/// words, matched to the person's own records on the iPhone, and sensitive stories are never offered.
struct MagazineTests {
    private func story(_ headline: String, kicker: String = "Health", topics: [String]? = nil, body: [String] = ["A paragraph."]) -> MagazineIssue.Story {
        MagazineIssue.Story(
            kind: "trend", kicker: kicker, headline: headline, dek: "One line.", body: body, takeaway: "Walk after meals.",
            source: MagazineIssue.Source(name: "ICMR", url: "https://icmr.gov.in/x", published: "2026-12-01"),
            picture: nil, topics: topics
        )
    }

    @Test func topicsComeFromTheTagsOrTheWords() {
        // The server's tags win; anything not on the list is ignored.
        #expect(story("Anything", topics: ["sleep", "astrology"]).healthTopics == [.sleep])
        // Without tags (issues before 7 Dec), from the kicker, headline and standfirst, on whole words.
        #expect(story("Night shifts raise blood sugar in Bengaluru IT workers").healthTopics.contains(.bloodSugar))
        #expect(!HealthTopic.in("A spine stretch").contains(.infections))
        #expect(HealthTopic.in("Your BP readings").contains(.bloodPressure))
        #expect(!HealthTopic.in("Bpharm students").contains(.bloodPressure))
    }

    @Test func forYouComesFromRecordsAndNeverForSensitiveStories() {
        let match = MagazineMatch(reasons: [.heart: .init(topic: .heart, text: "Your LDL on 12 Aug")])
        let heart = story("Cholesterol in Indian adults", topics: ["heart"])
        #expect(match.reason(for: heart)?.text == "Your LDL on 12 Aug")
        #expect(match.reason(for: story("Dengue cases rise in Pune", topics: ["infections"])) == nil)
        let sensitive = story("A study on eating disorders and heart health", topics: ["heart"])
        #expect(sensitive.isSensitive && match.reason(for: sensitive) == nil)
    }

    @Test func theCoverStaysFirstAndStoriesForYouComeNext() {
        let match = MagazineMatch(reasons: [.heart: .init(topic: .heart, text: "Your LDL on 12 Aug")])
        let issue = MagazineIssue(title: "T", week: "2026-12-07", stories: [
            story("Cover: air in Delhi", topics: ["air-heat"]),
            story("Dengue in Pune", topics: ["infections"]),
            story("Cholesterol in Chennai", topics: ["heart"]),
        ])
        #expect(match.order(issue) == [0, 2, 1])
        // Care+'s link: a story on what was asked, never the one the chat is about.
        #expect(match.story(on: [.heart], in: issue) == 2)
        #expect(match.story(on: [.heart], in: issue, except: 2) == nil)
        #expect(match.story(on: [], in: issue) == nil)
    }

    @Test func aStoryOpensCarePlusByItsPlace() {
        let topic = CareTopic.magazine(story("Cholesterol in Chennai"), index: 2, week: "2026-12-07")
        #expect(topic.id == "magazine:2026-12-07:2" && topic.isMagazine)
        #expect(topic.summary.contains("Source: ICMR") && topic.questions.count == 4)
    }
}
