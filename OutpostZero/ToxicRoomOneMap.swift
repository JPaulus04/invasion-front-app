import SpriteKit

/// Toxic Crossing Room 1, traced against the supplied 1448×1086 artwork.
/// Reference canvas is 1408×1056 (same 4:3 aspect). Coordinates are top-left
/// image-space, normalized before entering the shared landscape transform.
enum ToxicRoomOneMap {
    static let asset = "world2_room01_authored"
    static let worldFrame = CGRect(x: 0, y: 0, width: 900, height: 675)
    static func uv(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x / 1408, y: y / 1056)
    }
    static let entry = uv(660,880)
    static let exit = uv(728,158)
    static let spawns = [uv(680,280), uv(840,460), uv(530,420),
                         uv(700,570), uv(570,680), uv(800,590), uv(650,310)]
    static let navigation = [entry, exit, uv(640,430), uv(700,570), uv(650,750),
                             uv(540,640), uv(800,590), uv(760,730), uv(650,310)]
    private static func vertices(_ points: [(CGFloat, CGFloat)]) -> [CGPoint] {
        points.map { uv($0.0, $0.1) }
    }
    // Conservative solid silhouettes preserve ground clearance in lieu of
    // a separate foreground occlusion layer. Pools are independent patches.
    static let solids: [[CGPoint]] = [
        // Northwest containment machinery and cliff
        vertices([(0,0),(655,0),(647,74),(610,112),(565,141),(505,155),(438,158),(366,178),(319,224),(307,279),(260,316),(199,335),(151,378),(105,405),(55,392),(0,365)]),
        // West spill's north rock bank
        vertices([(0,536),(66,551),(125,527),(185,520),(218,494),(253,451),(309,440),(350,453),(405,483),(408,548),(466,542),(480,514),(517,518),(520,562),(485,598),(440,620),(403,609),(360,602),(314,596),(240,597),(187,603),(124,615),(60,615),(0,609)]),
        // Southwest machinery and cliff
        vertices([(0,650),(83,600),(112,625),(132,663),(148,702),(211,713),(219,770),(249,815),(282,870),(320,890),(349,950),(342,981),(295,1015),(295,1056),(0,1056)]),
        // Northeast rock island
        vertices([(884,155),(941,144),(992,168),(1057,181),(1087,162),(1096,139),(1150,110),(1239,95),(1305,104),(1368,133),(1408,134),(1408,286),(1359,284),(1308,282),(1250,284),(1201,305),(1169,287),(1160,250),(1133,267),(1089,264),(1065,240),(1019,243),(974,230),(918,240),(888,253),(884,287),(855,327),(808,320),(790,291),(802,231),(840,207),(875,192)]),
        // Northeast perimeter
        vertices([(1130,0),(1408,0),(1408,130),(1350,119),(1305,86),(1244,83),(1226,48),(1187,47),(1150,31)]),
        // Right pool west bank
        vertices([(861,339),(900,325),(948,329),(990,350),(1040,354),(1080,377),(1096,405),(1077,413),(1030,395),(971,398),(919,388),(878,374)]),
        // Right cliff
        vertices([(1408,263),(1360,268),(1330,297),(1321,352),(1305,375),(1268,394),(1235,411),(1194,427),(1164,451),(1135,455),(1130,481),(1180,500),(1240,496),(1298,514),(1350,501),(1408,489)]),
        // Southeast tank, barrels and bridge-like bank structure
        vertices([(1408,463),(1355,469),(1305,509),(1293,578),(1250,590),(1210,615),(1205,672),(1157,695),(1120,679),(1086,695),(1055,713),(1006,729),(947,746),(887,770),(866,793),(831,778),(789,769),(770,807),(776,838),(819,852),(867,856),(907,874),(948,861),(997,845),(1050,824),(1100,799),(1151,808),(1204,826),(1249,826),(1301,850),(1408,866)]),
        vertices([(1408,816),(1365,819),(1315,847),(1266,871),(1238,910),(1197,928),(1177,974),(1173,1056),(1408,1056)]),
        vertices([(835,849),(876,848),(913,865),(946,905),(962,932),(1008,946),(1047,971),(1066,1010),(1080,1056),(760,1056),(754,1017),(779,987),(813,968),(843,936),(848,902)])
    ]
    static let acids: [[CGPoint]] = [
        // West spill, northeast runoff, main east pool, southeast spill.
        vertices([(0,601),(61,605),(112,612),(152,604),(200,598),(245,598),(290,596),(337,600),(375,610),(400,630),(396,652),(366,663),(335,674),(306,697),(278,715),(237,732),(203,717),(177,701),(144,688),(124,671),(103,649),(59,626),(0,624)]),
        vertices([(1170,47),(1222,50),(1231,80),(1198,98),(1166,111),(1135,119),(1111,141),(1090,159),(1069,157),(1051,140),(1051,117),(1074,96),(1108,89),(1140,73)]),
        vertices([(872,248),(914,238),(961,233),(1006,242),(1056,244),(1082,263),(1120,272),(1168,253),(1170,289),(1202,307),(1254,289),(1315,288),(1322,320),(1308,350),(1281,375),(1248,394),(1210,420),(1166,437),(1125,447),(1099,424),(1095,398),(1077,374),(1040,354),(990,352),(946,333),(901,330),(861,337),(859,316)]),
        vertices([(931,872),(978,850),(1022,833),(1064,820),(1103,805),(1155,811),(1201,830),(1258,829),(1308,850),(1271,879),(1243,910),(1202,929),(1179,973),(1174,1056),(1080,1056),(1064,1013),(1048,973),(1009,946),(967,931),(950,905)])
    ]

    static func patches(in landscape: AuthoredRoomLandscape) -> [TerrainHazards.Patch]? {
        let blocked = solids.compactMap { landscape.patch(kind: .rubble, vertices: $0) }
        let toxic = acids.compactMap { landscape.patch(kind: .acid, vertices: $0) }
        guard blocked.count == solids.count, toxic.count == acids.count else { return nil }
        return blocked + toxic
    }

    static func spawn(in landscape: AuthoredRoomLandscape, patches: [TerrainHazards.Patch],
                      radius: CGFloat, pilot: CGPoint, slot: Int) -> CGPoint? {
        let points = spawns.map { landscape.worldPoint($0) }
        let ordered = (0..<points.count).map { points[(max(0,slot) + $0) % points.count] }
        let safe = ordered.filter { p in
            TerrainHazards.spawnAllowed(p, radius: radius, patches: patches) &&
                !patches.contains { $0.kind == .acid && $0.contains(p, margin: radius) } &&
                hypot(p.x-pilot.x, p.y-pilot.y) >= radius + 75
        }
        return safe.first
    }

    /// Route via the open ground spine when direct pursuit hits a bank.
    static func waypoint(in landscape: AuthoredRoomLandscape, from start: CGPoint,
                         to target: CGPoint, radius: CGFloat,
                         patches: [TerrainHazards.Patch]) -> CGPoint? {
        route(from: start, to: target, radius: radius, patches: patches,
              via: navigation.map { landscape.worldPoint($0) })
    }

    static func route(from start: CGPoint, to target: CGPoint, radius: CGFloat,
                      patches: [TerrainHazards.Patch], via anchors: [CGPoint]) -> CGPoint? {
        func clear(_ a: CGPoint, _ b: CGPoint) -> Bool {
            TerrainHazards.extractionApproachIsClear(from: a, to: b, patches: patches,
                                                     collisionRadius: radius)
        }
        return route(from: start, to: target, via: anchors, clear: clear)
    }

    static func route(from start: CGPoint, to target: CGPoint, via anchors: [CGPoint],
                      clear: (CGPoint, CGPoint) -> Bool) -> CGPoint? {
        if clear(start,target) { return target }
        let nodes = [start, target] + anchors
        let end = 1
        var queue = [0], seen: Set<Int> = [0], first: [Int:Int] = [:]
        while !queue.isEmpty {
            let i = queue.removeFirst()
            for j in 1..<nodes.count where !seen.contains(j) {
                guard clear(nodes[i],nodes[j]) else { continue }
                seen.insert(j)
                first[j] = i == 0 ? j : first[i]
                if j == end, let next = first[j] { return nodes[next] }
                queue.append(j)
            }
        }
        return nil
    }
}
