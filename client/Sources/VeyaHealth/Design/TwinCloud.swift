import Foundation

/// The digital twin's dots for one figure, read from `Resources/Twin/twin-<male|female>.bin` (made by
/// `client/scripts/twin/`): the skin first, then each organ and joint (`TwinPart`). Positions are metres from the
/// middle of the figure's height, y up, z towards the viewer. See DESIGN.md › Digital twin.
struct TwinCloud: Sendable {
    /// Where a part is, for its label and for taps: a middle and a radius. Paired parts (knees, lungs) have one a side.
    struct Spot: Sendable {
        let center: SIMD3<Float>
        let radius: Float
    }

    let count: Int
    /// The first `skin` dots are the skin; the parts follow.
    let skin: Int
    let height: Float
    /// x, y, z for each dot.
    let positions: [Float]
    /// The way each dot faces: x, y, z.
    let normals: [Float]
    /// `TwinPart.rawValue` for each dot.
    let parts: [UInt8]
    let randoms: [UInt8]
    let spots: [Int: [Spot]]

    /// Loaded once a figure and kept.
    @MainActor private static var cache: [Gender: TwinCloud] = [:]

    @MainActor static func load(_ figure: Gender) -> TwinCloud? {
        if let cloud = cache[figure] { return cloud }
        guard let url = Bundle.main.url(forResource: "twin-\(figure.rawValue)", withExtension: "bin"),
              let data = try? Data(contentsOf: url), let cloud = TwinCloud(data) else { return nil }
        cache[figure] = cloud
        return cloud
    }

    /// The file: "VTW1", count, skin count, height, number of parts; each part's id, number of spots and spots
    /// (x, y, z, radius); then every dot's position (3 × int16, 30,000 a metre), facing (3 × int8), part and a random byte.
    init?(_ data: Data) {
        var at = 0
        func read<T: FixedWidthInteger>(_ type: T.Type) -> T? {
            let size = MemoryLayout<T>.size
            guard at + size <= data.count else { return nil }
            var value: T = 0
            withUnsafeMutableBytes(of: &value) { $0.copyBytes(from: data[(data.startIndex + at)..<(data.startIndex + at + size)]) }
            at += size
            return T(littleEndian: value)
        }
        func float() -> Float? { read(UInt32.self).map { Float(bitPattern: $0) } }

        guard data.count > 20, data.prefix(4) == Data("VTW1".utf8) else { return nil }
        at = 4
        guard let count = read(UInt32.self), let skin = read(UInt32.self), let height = float(), let partCount = read(UInt32.self),
              count > 0, skin <= count, partCount < 64 else { return nil }
        var spots: [Int: [Spot]] = [:]
        for _ in 0..<partCount {
            guard let id = read(UInt8.self), let spotCount = read(UInt8.self) else { return nil }
            var list: [Spot] = []
            for _ in 0..<spotCount {
                guard let x = float(), let y = float(), let z = float(), let radius = float() else { return nil }
                list.append(Spot(center: SIMD3(x, y, z), radius: radius))
            }
            spots[Int(id)] = list
        }
        let total = Int(count)
        guard at + total * 11 <= data.count else { return nil }
        var positions = [Float](repeating: 0, count: total * 3)
        var normals = [Float](repeating: 0, count: total * 3)
        data.withUnsafeBytes { raw in
            for index in 0..<(total * 3) {
                positions[index] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: at + index * 2, as: Int16.self))) / 30000
            }
            let facing = at + total * 6
            for index in 0..<(total * 3) {
                normals[index] = Float(raw.load(fromByteOffset: facing + index, as: Int8.self)) / 127
            }
        }
        at += total * 9
        let base = data.startIndex + at
        self.count = total
        self.skin = Int(skin)
        self.height = height
        self.positions = positions
        self.normals = normals
        self.parts = [UInt8](data[base..<(base + total)])
        self.randoms = [UInt8](data[(base + total)..<(base + total * 2)])
        self.spots = spots
    }
}
