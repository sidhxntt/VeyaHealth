import Foundation

/// The lab tube (DESIGN.md › Documents › The lab tube): every test in the person's own lab reports at its latest
/// result, one tick each along a standing tube of blood, grouped by the report's kind (Heart & cholesterol, Diabetes…). Only what
/// the reports say: the value, its unit, the range printed on the report, and the result before it when there is one.
@MainActor
enum LabRead {
    struct Marker: Identifiable, Hashable {
        let trend: RecordTrends.TestTrend
        /// The `syncID` of the report the latest result is from, when it's still here.
        let documentID: String?

        var id: String { trend.key }
        var test: String { trend.test }
        var value: Double { trend.last.value }
        var unit: String { trend.unit }
        var low: Double? { trend.low }
        var high: Double? { trend.high }
        var hasRange: Bool { low != nil || high != nil }
        var flagged: Bool { trend.latest.flag != .normal }
        var panel: String { trend.category.title }
        var report: String { trend.last.report }
        var date: Date { trend.last.date }

        /// "High", "Low", "In range", or "No range" when the report printed none.
        var status: String {
            switch trend.latest.flag {
            case .low: "Low"
            case .high: "High"
            case .normal: hasRange ? "In range" : "No range"
            }
        }

        var number: String { LabRead.number(value) }

        /// "range < 100 mg/dL", or "No range on the report".
        var rangeLine: String {
            hasRange ? "range \(trend.latest.range) \(unit)".trimmingCharacters(in: .whitespaces) : "No range on the report"
        }

        /// The result before this one ("Was 130 on 2 Jan"), or that it's the first.
        var note: String {
            guard let previous = trend.previous else { return "First result" }
            return "Was \(LabRead.number(previous.value)) on \(previous.date.formatted(.dateTime.day().month(.abbreviated)))"
        }

        /// The stretch of numbers the little range bar shows: the range and the value, with room either side.
        var scale: ClosedRange<Double> {
            let values = [value] + [low, high].compactMap { $0 }
            let lo = values.min() ?? value, hi = values.max() ?? value
            let pad = Swift.max((hi - lo) * 0.35, abs(hi) * 0.1, 0.1)
            let floor = values.allSatisfy { $0 >= 0 } ? 0.0 : -Double.infinity
            let start = low == nil && floor == 0 ? 0 : Swift.max(floor, lo - pad)
            return start...(hi + pad)
        }

        /// Where a number sits on `scale`, 0 to 1.
        func position(_ number: Double) -> Double {
            let s = scale
            return Swift.min(1, Swift.max(0, (number - s.lowerBound) / Swift.max(s.upperBound - s.lowerBound, 0.0001)))
        }
    }

    /// "118", "5.4", "6,120".
    nonisolated static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    /// Every test at its latest result, by the report's kind and then by name.
    static func markers(in documents: [MedicalDocument]) -> [Marker] {
        let reports = documents.counted.filter { $0.kind == .labReport && !$0.results.isEmpty }
        let summary = RecordTrends.labs(in: reports)
        return (summary.trends + summary.singles)
            .map { trend in
                let source = reports.last(where: { report in
                    report.createdAt == trend.last.date && report.results.contains { $0.key == trend.key }
                })
                return Marker(trend: trend, documentID: source?.syncID)
            }
            .sorted { a, b in
                a.panel == b.panel ? a.test.localizedStandardCompare(b.test) == .orderedAscending : a.panel.localizedStandardCompare(b.panel) == .orderedAscending
            }
    }

    /// How many reports the markers come from.
    static func reportCount(in documents: [MedicalDocument]) -> Int {
        documents.counted.filter { $0.kind == .labReport && !$0.results.isEmpty }.count
    }

    /// Where the beam rests when it's left alone, in order: the results outside their range (those that got worse
    /// first), at most eight. With fewer than two of those, the tests that moved most; with none, a few spread along.
    static func tour(_ markers: [Marker]) -> [Int] {
        guard !markers.isEmpty else { return [] }
        let indexed = Array(markers.enumerated())
        var stops = indexed
            .filter { $0.element.flagged }
            .sorted { a, b in
                let wa = a.element.trend.direction == .worse, wb = b.element.trend.direction == .worse
                return wa == wb ? a.offset < b.offset : wa
            }
            .map(\.offset)
        if stops.count < 2 {
            let moved = indexed
                .filter { $0.element.trend.previous != nil && !stops.contains($0.offset) && $0.element.trend.change != 0 }
                .sorted { abs($0.element.trend.percent) > abs($1.element.trend.percent) }
                .map(\.offset)
            stops += moved.prefix(3 - stops.count)
        }
        if stops.count < 2 {
            let n = markers.count
            let spread = n == 1 ? [0] : [0, n / 3, (2 * n) / 3, n - 1]
            for index in spread where !stops.contains(index) { stops.append(index) }
        }
        return Array(stops.prefix(8))
    }
}
