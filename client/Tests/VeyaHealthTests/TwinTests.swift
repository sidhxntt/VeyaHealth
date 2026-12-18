import Foundation
import Testing
@testable import VeyaHealth

/// The digital twin: where a Health Profile connection is placed on the body, and reading a figure's file.
struct TwinTests {
    private func insight(_ id: String, _ entities: Set<String>, effect: CrossInsight.Effect = .watch, title: String = "", fromProfile: Bool = false) -> CrossInsight {
        CrossInsight(id: id, sources: [.labs], title: title, detail: "", effect: effect, weight: 0.5, entities: entities, usesSampleData: false, fromProfile: fromProfile)
    }

    private func parts(_ insight: CrossInsight, on figure: Gender = .male) -> Set<TwinPart> {
        TwinMap.parts(for: insight, documents: [], figure: figure)
    }

    @Test func testsGoToTheOrganTheyAreAbout() {
        #expect(TwinMap.part(forTest: "ldl") == .heart)
        #expect(TwinMap.part(forTest: "total") == .heart)
        #expect(TwinMap.part(forTest: "hba1c") == .pancreas)
        #expect(TwinMap.part(forTest: "fasting glucose") == .pancreas)
        #expect(TwinMap.part(forTest: "tsh") == .thyroid)
        #expect(TwinMap.part(forTest: "alt") == .liver)
        #expect(TwinMap.part(forTest: "creatinine") == .kidneys)
        #expect(TwinMap.part(forTest: "vitamin d") == nil)
        #expect(TwinMap.part(forTest: "total protein") == nil)
    }

    @Test func aConnectionWithNoPlaceOfItsOwnIsTheWholeBody() {
        #expect(parts(insight("a", ["test:vitamin d"])) == [.body])
        #expect(parts(insight("b", [])) == [.body])
        #expect(parts(insight("c", ["test:ldl", "metric:steps"])) == [.heart])
    }

    @Test func symptomsMetricsAndMoodAreInTheBody() {
        #expect(parts(insight("a", ["cat:head"])) == [.brain])
        #expect(parts(insight("b", ["cat:stomach"])) == [.stomach, .gut])
        #expect(parts(insight("c", ["metric:sleep", "mind:mood"])) == [.brain])
        #expect(parts(insight("d", ["metric:heart"])) == [.heart])
    }

    @Test func jointsNarrowToTheOneNamed() {
        #expect(parts(insight("a", ["cat:ortho"])) == TwinPart.joints)
        #expect(parts(insight("you-injury-knees", ["cat:ortho"], fromProfile: true)) == [.knees])
        #expect(parts(insight("b", ["cat:ortho"], title: "2 notes about your lower back in 60 days")) == [.lowerBack])
    }

    @Test func profileConditionsWithNoTagUseTheirId() {
        #expect(parts(insight("you-untested-diabetes", [], fromProfile: true)) == [.pancreas])
        #expect(parts(insight("you-untested-thyroid", [], fromProfile: true)) == [.thyroid])
    }

    @Test func pelvicPartsFollowTheFigure() {
        #expect(parts(insight("a", ["cat:urinary"]), on: .male) == [.bladder, .prostate])
        #expect(parts(insight("a", ["cat:urinary"]), on: .female) == [.bladder])
        #expect(parts(insight("b", ["cat:period"]), on: .female) == [.womb])
        #expect(parts(insight("b", ["cat:period"]), on: .male) == [.body])
        #expect(!TwinPart.shown(on: .male).contains(.womb))
        #expect(!TwinPart.shown(on: .female).contains(.prostate))
    }

    @Test func aPartTakesTheColourOfItsStrongestConcern() {
        let watch = insight("a", ["test:ldl"], effect: .watch), helping = insight("b", ["metric:heart"], effect: .helping)
        let context = insight("c", ["cat:head"], effect: .neutral)
        let readings = TwinMap.readings(insights: [watch, helping, context], documents: [], figure: .male)
        let heart = readings.first { $0.part == .heart }
        #expect(heart?.tone == .watch)
        #expect(heart?.summary == "1 to watch · 1 helping")
        #expect(readings.first { $0.part == .brain }?.tone == .context)
        #expect(readings.first { $0.part == .liver }?.tone == TwinReading.Tone.none)
        #expect(readings.first { $0.part == .liver }?.summary == "Nothing connected yet")
    }

    @Test func readsAFigureFile() throws {
        var data = Data("VTW1".utf8)
        func add<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        add(UInt32(2).littleEndian); add(UInt32(1).littleEndian); add(Float(1.8).bitPattern.littleEndian); add(UInt32(1).littleEndian)
        add(UInt8(6)); add(UInt8(1))
        for value: Float in [0, 0.3, 0.05, 0.06] { add(value.bitPattern.littleEndian) }
        for value: Int16 in [0, 0, 0, 3000, 6000, -3000] { add(value.littleEndian) }
        for value: Int8 in [0, 0, 127, 127, 0, 0] { add(value) }
        data.append(contentsOf: [0, 6, 1, 2])
        let cloud = try #require(TwinCloud(data))
        #expect(cloud.count == 2 && cloud.skin == 1)
        #expect(abs(cloud.height - 1.8) < 0.001)
        #expect(abs(cloud.positions[3] - 0.1) < 0.001 && abs(cloud.positions[4] - 0.2) < 0.001 && abs(cloud.positions[5] + 0.1) < 0.001)
        #expect(abs(cloud.normals[2] - 1) < 0.001)
        #expect(cloud.parts == [0, 6] && cloud.randoms == [1, 2])
        #expect(cloud.spots[6]?.count == 1)
        #expect(TwinCloud(Data("nope".utf8)) == nil)
    }
}
