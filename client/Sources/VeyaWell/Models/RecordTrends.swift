import Foundation

/// How lab results and prescriptions change from one document to the next: the
/// Trends tab of Lab Reports and of Prescriptions. One source at a time; links
/// between sources live in the Health Profile (`CrossProfile`).
/// See DESIGN.md › Documents › Trends.
@MainActor
enum RecordTrends {
    private static let calendar = Calendar.current

    // MARK: Lab tests

    struct TestPoint: Hashable, Identifiable {
        let date: Date
        let value: Double
        let report: String
        var id: Date { date }
    }

    /// One test across reports, oldest first.
    struct TestTrend: Hashable, Identifiable {
        enum Direction: Hashable { case improved, worse, steady }

        let key: String
        let test: String
        let unit: String
        let low: Double?
        let high: Double?
        let category: DocumentCategory
        let points: [TestPoint]
        var id: String { key }

        var last: TestPoint { points[points.count - 1] }
        /// The result before the latest one.
        var previous: TestPoint? { points.count >= 2 ? points[points.count - 2] : nil }
        var change: Double { last.value - (previous?.value ?? last.value) }
        var percent: Double {
            guard let previous else { return 0 }
            return change / max(abs(previous.value), 0.0001)
        }

        /// The latest result as a lab value: its flag, range and display.
        var latest: LabValue { LabValue(test: test, value: last.value, unit: unit, low: low, high: high) }

        /// How far a value sits outside the normal range (0 inside it).
        func distance(_ value: Double) -> Double {
            if let high, value > high { return value - high }
            if let low, value < low { return low - value }
            return 0
        }

        /// Judged against the range, not up or down: LDL falling is better,
        /// HDL or Vitamin D falling is worse.
        var direction: Direction {
            guard let previous else { return .steady }
            let before = distance(previous.value), after = distance(last.value)
            if after < before - 0.0001 { return .improved }
            if after > before + 0.0001 { return .worse }
            return .steady
        }
    }

    struct LabSummary {
        let trends: [TestTrend]
        /// Tests with only one result so far.
        let singles: [TestTrend]
        var improved: Int { trends.filter { $0.direction == .improved }.count }
        var worse: Int { trends.filter { $0.direction == .worse }.count }
        var outOfRange: Int { (trends + singles).filter { $0.latest.flag != .normal }.count }
    }

    static func labs(in documents: [MedicalDocument]) -> LabSummary {
        let reports = documents
            .filter { $0.kind == .labReport && !$0.isProcessing && !$0.results.isEmpty }
            .sorted { $0.createdAt < $1.createdAt }
        var points: [String: [TestPoint]] = [:]
        var latest: [String: (value: LabValue, category: DocumentCategory)] = [:]
        for report in reports {
            for value in report.results {
                points[value.key, default: []].append(TestPoint(date: report.createdAt, value: value.value, report: report.displayTitle))
                latest[value.key] = (value, report.category)
            }
        }
        let all = points.compactMap { key, list -> TestTrend? in
            guard let meta = latest[key], !list.isEmpty else { return nil }
            let name = key == "total" ? "Total cholesterol" : meta.value.test.replacingOccurrences(of: " cholesterol", with: "")
            return TestTrend(key: key, test: name, unit: meta.value.unit, low: meta.value.low, high: meta.value.high, category: meta.category, points: list)
        }
        let trends = all.filter { $0.points.count >= 2 }.sorted { a, b in
            rank(a) == rank(b) ? abs(a.percent) > abs(b.percent) : rank(a) < rank(b)
        }
        let singles = all.filter { $0.points.count == 1 }.sorted { a, b in
            (a.latest.flag != .normal) == (b.latest.flag != .normal) ? a.test < b.test : a.latest.flag != .normal
        }
        return LabSummary(trends: trends, singles: singles)
    }

    /// Worse first, then better but still out of range, then back in range, then steady.
    private static func rank(_ trend: TestTrend) -> Int {
        switch trend.direction {
        case .worse: 0
        case .improved: trend.latest.flag == .normal ? 2 : 1
        case .steady: trend.latest.flag == .normal ? 4 : 3
        }
    }

    // MARK: Prescriptions

    /// One medicine at one strength, from when it was prescribed to when it ends.
    struct Course: Hashable, Identifiable {
        let medicine: String
        let strength: String
        let amount: Double?
        let instructions: String
        let start: Date
        /// Nil while it's ongoing.
        var end: Date?
        let category: DocumentCategory
        let document: String
        var id: String { "\(medicine)|\(strength)|\(start.timeIntervalSince1970)" }

        var name: String { strength.isEmpty ? medicine : "\(medicine) \(strength)" }
        var isOngoing: Bool { end.map { $0 > .now } ?? true }
        func isActive(from start: Date, to end: Date) -> Bool {
            self.start <= end && (self.end ?? .distantFuture) >= start
        }
    }

    /// The same medicine prescribed again at a different strength.
    struct DoseChange: Hashable, Identifiable {
        enum Direction: Hashable { case up, down, switched }
        let from: Course
        let to: Course
        var id: String { to.id }
        var medicine: String { to.medicine }
        var date: Date { to.start }
        var category: DocumentCategory { to.category }
        var direction: Direction {
            guard let a = from.amount, let b = to.amount, a != b else { return .switched }
            return b > a ? .up : .down
        }
        /// 1.0 for a doubling.
        var ratio: Double? {
            guard let a = from.amount, let b = to.amount, a > 0 else { return nil }
            return b / a - 1
        }
    }

    struct MonthCount: Identifiable, Hashable {
        let month: Date
        let count: Int
        var id: Date { month }
    }

    struct PrescriptionSummary {
        let courses: [Course]
        let changes: [DoseChange]
        let months: [MonthCount]
        var active: [Course] { courses.filter(\.isOngoing) }
        var finished: [Course] { courses.filter { !$0.isOngoing } }
    }

    /// "Metformin 500 mg" → ("Metformin", "500 mg", 500); "CMC 0.5% eye drops" →
    /// ("CMC eye drops", "0.5%", 0.5); "Physiotherapy" → ("Physiotherapy", "", nil).
    static func split(_ name: String) -> (medicine: String, strength: String, amount: Double?) {
        let tokens = name.split(separator: " ").map(String.init)
        guard let index = tokens.firstIndex(where: { $0.first?.isNumber == true }) else { return (name, "", nil) }
        var count = 1
        if index + 1 < tokens.count, ["mg", "g", "mcg", "iu", "ml", "units"].contains(tokens[index + 1].lowercased()) { count = 2 }
        let strength = tokens[index..<(index + count)].joined(separator: " ")
        let medicine = (Array(tokens[..<index]) + Array(tokens[(index + count)...])).joined(separator: " ")
        let digits = tokens[index].prefix { $0.isNumber || $0 == "." }
        return (medicine.isEmpty ? name : medicine, strength, Double(String(digits)))
    }

    static func prescriptions(in documents: [MedicalDocument], months monthCount: Int = 6, now: Date = .now) -> PrescriptionSummary {
        let prescriptions = documents
            .filter { $0.kind == .prescription && !$0.isProcessing }
            .sorted { $0.createdAt < $1.createdAt }
        var courses: [Course] = []
        var changes: [DoseChange] = []
        for rx in prescriptions {
            for item in rx.items {
                let parts = split(item.name)
                let end = item.days.flatMap { calendar.date(byAdding: .day, value: $0, to: rx.createdAt) }
                var course = Course(medicine: parts.medicine, strength: parts.strength, amount: parts.amount, instructions: item.dose, start: rx.createdAt, end: end, category: rx.category, document: rx.displayTitle)
                // A later prescription of the same medicine ends the earlier course:
                // at the same strength it's a renewal (one course), otherwise a change.
                if let index = courses.lastIndex(where: { $0.medicine.lowercased() == parts.medicine.lowercased() }) {
                    var previous = courses[index]
                    if previous.strength == course.strength {
                        if (previous.end ?? .distantFuture) >= course.start {
                            previous.end = course.end
                            courses[index] = previous
                            continue
                        }
                    } else {
                        if (previous.end ?? .distantFuture) > course.start { previous.end = course.start }
                        courses[index] = previous
                        changes.append(DoseChange(from: previous, to: course))
                        course.end = end
                    }
                }
                courses.append(course)
            }
        }

        let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let months = (0..<monthCount).reversed().compactMap { offset -> MonthCount? in
            guard let start = calendar.date(byAdding: .month, value: -offset, to: thisMonth),
                  let next = calendar.date(byAdding: .month, value: 1, to: start) else { return nil }
            let end = min(next.addingTimeInterval(-1), now)
            return MonthCount(month: start, count: courses.filter { $0.isActive(from: start, to: end) }.count)
        }
        let sorted = courses.sorted { a, b in
            a.isOngoing == b.isOngoing ? a.start > b.start : a.isOngoing
        }
        return PrescriptionSummary(courses: sorted, changes: changes.sorted { $0.date > $1.date }, months: months)
    }
}
