import Foundation
import Observation
import SwiftData

/// Care+'s short takes on insights, written by Apple's on-device model the first
/// time a topic is shown and saved (in `UserDefaults`), one at a time so the
/// model isn't flooded. Keyed by the topic and a fingerprint of its facts, so a
/// changed trend gets a fresh take. Until one is ready, or without Apple
/// Intelligence, views show the topic's written-in-advance `take`.
/// See DESIGN.md › Care+ everywhere.
@MainActor
@Observable
final class CareTakes {
    static let shared = CareTakes()

    private(set) var texts: [String: String]
    @ObservationIgnored private var queue: [CareTopic] = []
    @ObservationIgnored private var tried: Set<String> = []
    @ObservationIgnored private var working = false
    @ObservationIgnored private var container: ModelContainer?

    private static let storeKey = "careTakes.v1"

    private init() {
        texts = (UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: String]) ?? [:]
    }

    /// Gives the takes the user's records, for context.
    func attach(_ container: ModelContainer) {
        self.container = container
    }

    static func key(for topic: CareTopic) -> String {
        "\(topic.id)#\(fingerprint(topic.title + topic.summary + (UserProfile.current.careText ?? "")))"
    }

    /// djb2: stable across launches, unlike `hashValue`.
    private static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 5381
        for byte in text.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return String(hash, radix: 36)
    }

    /// Forgets every saved take, so they're written again.
    func clear() {
        texts = [:]
        tried = []
        queue = []
        UserDefaults.standard.removeObject(forKey: Self.storeKey)
    }

    func text(for topic: CareTopic) -> String? {
        texts[Self.key(for: topic)]
    }

    /// Whether a take is still being written for this topic.
    func isWriting(_ topic: CareTopic) -> Bool {
        let key = Self.key(for: topic)
        return texts[key] == nil && tried.contains(key) && CareAdvisor.canAnswer
    }

    /// Queues a take for the topic unless there is one (or one was tried this launch).
    func request(_ topic: CareTopic) {
        let key = Self.key(for: topic)
        guard texts[key] == nil, !tried.contains(key), CareAdvisor.canAnswer else { return }
        tried.insert(key)
        queue.append(topic)
        runNext()
    }

    private func runNext() {
        guard !working, !queue.isEmpty else { return }
        working = true
        let topic = queue.removeFirst()
        let profile = profileText(for: topic)
        Task {
            let text = await CareAdvisor.take(on: "\(topic.title). \(topic.summary)", profile: profile)
            if let text, !text.isEmpty {
                self.texts[Self.key(for: topic)] = text
                UserDefaults.standard.set(self.texts, forKey: Self.storeKey)
            }
            self.working = false
            self.runNext()
        }
    }

    /// The Health Profile around the topic, as `HealthContext` puts it together.
    func profileText(for topic: CareTopic) -> String? {
        guard let context = container?.mainContext else { return nil }
        let notes = (try? context.fetch(FetchDescriptor<SymptomNote>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let documents = (try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? []
        let medications = (try? context.fetch(FetchDescriptor<Medication>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        return HealthContext.build(topic: topic, notes: notes, documents: documents, medications: medications).text
    }
}
