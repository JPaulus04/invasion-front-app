import SpriteKit

/// A room's source artwork and all gameplay placements share one transform.
struct ToxicRoomMap {
    let landscape: AuthoredRoomLandscape
    let texture: SKTexture
    let entry: CGPoint
    let exit: CGPoint
    let patches: [TerrainHazards.Patch]
    let anchors: [CGPoint]
    let isPilot: Bool
    let isSurvival: Bool

    struct Trace: Decodable {
        let floor: Int
        let asset: String
        let width: Int
        let height: Int
        let solid: [[[Int]]]
        let acid: [[[Int]]]
        let entry: [Int]
        let exit: [Int]
        let navigation: [[Int]]

        private static let catalog: [Trace] = {
            guard let url = Bundle.main.url(forResource: "toxic_room_maps", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let traces = try? JSONDecoder().decode([Trace].self, from: data),
                  traces.map(\.floor) == Array(2...30) else { return [] }
            return traces
        }()

        static func room(_ floor: Int) -> Self? {
            guard (2...30).contains(floor), !catalog.isEmpty else { return nil }
            return catalog[floor - 2]
        }
    }

    static func make(floor: Int, survival: Bool) -> Self? {
        let trace = Trace.room(floor)
        guard floor == 1 || trace != nil else { return nil }
        let asset = trace?.asset ?? ToxicRoomOneMap.asset
        guard let url = Bundle.main.url(forResource: asset, withExtension: "png"),
              let image = UIImage(contentsOfFile: url.path),
              image.size == CGSize(width: CGFloat(trace?.width ?? 1448),
                                   height: CGFloat(trace?.height ?? 1086)) else { return nil }

        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        let height = ToxicRoomOneMap.worldFrame.height * (survival ? 2.42 : 1)
        let width = height * image.size.width / image.size.height
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        guard let landscape = AuthoredRoomLandscape.make(asset: asset,
                  textureSize: image.size, inside: bounds) else { return nil }

        guard let trace else {
            guard let patches = ToxicRoomOneMap.patches(in: landscape) else { return nil }
            return Self(landscape: landscape, texture: texture,
                        entry: landscape.worldPoint(ToxicRoomOneMap.entry),
                        exit: landscape.worldPoint(ToxicRoomOneMap.exit),
                        patches: patches, anchors: [], isPilot: true, isSurvival: false)
        }

        func uv(_ coordinate: [Int]) -> CGPoint {
            CGPoint(x: CGFloat(coordinate[0]) / 100, y: CGFloat(coordinate[1]) / 100)
        }

        let solids = trace.solid.compactMap {
            landscape.patch(kind: .rubble, vertices: $0.map(uv))
        }
        let acids = trace.acid.compactMap {
            landscape.patch(kind: .acid, vertices: $0.map(uv))
        }
        guard solids.count == trace.solid.count, acids.count == trace.acid.count else { return nil }
        let patches = solids + acids
        let entry = landscape.worldPoint(uv(trace.entry))
        let exit = landscape.worldPoint(uv(trace.exit))
        let columns = survival ? Array(stride(from: 13, through: 93, by: 8)) : [16, 28, 40, 50, 60, 72, 84]
        let rows = survival ? Array(stride(from: 20, through: 92, by: 8)) : [29, 40, 50, 60, 71, 82]
        let grid = rows.flatMap { y in columns.map { x in [x, y] } }
        let anchors = (trace.navigation + grid).map { landscape.worldPoint(uv($0)) }
            .filter { isSafe($0, radius: 14, patches: patches) }
        return Self(landscape: landscape, texture: texture, entry: entry, exit: exit,
                    patches: patches, anchors: anchors, isPilot: false, isSurvival: survival)
    }

    private static func isSafe(_ point: CGPoint, radius: CGFloat,
                               patches: [TerrainHazards.Patch]) -> Bool {
        TerrainHazards.spawnAllowed(point, radius: radius, patches: patches) &&
            !patches.contains { $0.kind == .acid && $0.contains(point, margin: radius) }
    }

    func spawn(radius: CGFloat, pilot: CGPoint, slot: Int, isBoss: Bool) -> CGPoint? {
        if isPilot {
            return ToxicRoomOneMap.spawn(in: landscape, patches: patches, radius: radius,
                                         pilot: pilot, slot: slot)
        }
        let candidates = anchors.filter { point in
            hypot(point.x - pilot.x, point.y - pilot.y) >= radius + 75 &&
                Self.isSafe(point, radius: radius, patches: patches)
        }
        guard !candidates.isEmpty else { return nil }
        if isBoss, let center = candidates
            .filter({ TerrainHazards.extractionApproachIsClear(from: entry, to: $0,
                      patches: patches, collisionRadius: radius) })
            .min(by: { bossDistance($0) < bossDistance($1) }) {
            return center
        }
        for offset in candidates.indices {
            let point = candidates[(max(0, slot) * 7 + offset) % candidates.count]
            if waypoint(from: point, to: entry, radius: radius) != nil {
                return point
            }
        }
        return nil
    }

    private func bossDistance(_ point: CGPoint) -> CGFloat {
        hypot(point.x - landscape.frame.midX, point.y - landscape.frame.height * 0.52)
    }

    func waypoint(from start: CGPoint, to target: CGPoint, radius: CGFloat) -> CGPoint? {
        if isPilot {
            return ToxicRoomOneMap.waypoint(in: landscape, from: start, to: target,
                                             radius: radius, patches: patches)
        }
        return ToxicRoomOneMap.route(from: start, to: target, radius: radius,
                                     patches: patches, via: anchors)
    }
}
