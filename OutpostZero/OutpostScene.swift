import SpriteKit
// Build 330 validation checkpoint: integrated pause, terrain lighting, and pilot presentation.
import UIKit
import Darwin

final class OutpostScene: SKScene {
    private enum Phase { case ready, worldSelect, headquarters, gearBay, abilityLab, loadout, playing, levelUp, checkpoint, gate, settings, interrupted, worldComplete, restoration, gameOver }
    private struct Enemy {
        let node: SKShapeNode
        var health: Int
        let maxHealth: Int
        let healthBar: SKShapeNode
        let speed: CGFloat
        let reward: Int
        let behavior: Int
        let radius: CGFloat
        var activeAt: TimeInterval
        let weavePhase: CGFloat
        var nextAttack: TimeInterval
        var shotTarget: CGPoint? = nil
        var fireAt: TimeInterval = 0
        var worldTwoCharacter: String? = nil
        var worldTwoAction = ""
        var worldTwoStep = 0
        var worldTwoTurn = 0
        var worldTwoPhase = 1
        var worldTwoBurrowed = false
    }
    private var worldMapSwipeStart: CGPoint?
    private var worldMapSwipeMoved = false
    private var worldMapIndex = 0
    private var selectedWorld: WorldInfo { WorldCatalog.info(worldMapIndex) }
    private var phase: Phase = .ready
    private var restorationReturnPhase: Phase = .ready
    private struct XPDrop {
        let node: SKShapeNode
        let amount: Int
    }
    private var xpDrops: [XPDrop] = []
    private var enemies: [Enemy] = []
    private var wave = 0
    private var gateUnlocked = false
    // Local origin is the ground-level entrance. The ring extends UP from it.
    // A wide ellipse centered on the floor looked like a horizontal pool.
    private let passageGate = SKShapeNode(path: CGPath(ellipseIn: CGRect(
        x: -52, y: 8, width: 104, height: 148), transform: nil))
    private let extractionPortal = SKShapeNode(circleOfRadius: 21)
    private let defenseDevice = SKShapeNode(rectOf: CGSize(width: 58, height: 66), cornerRadius: 12)
    private let defenseIntegrityBar = SKShapeNode(rectOf: CGSize(width: 55, height: 6), cornerRadius: 3)
    private var defenseIntegrity = EquipmentDefenseRules.maximumIntegrity
    private var nextDefenseHitAt: TimeInterval = 0
    // Capture-only: hold the exact asserted combat frame stable until screenshot.
    private var holdDefenseQAScreenshot = false
    private let zoneBanner = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private let controlsHint = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private let zoneScenery = SKNode()
    // Authored scenery is reused across rooms. Cache decoded SpriteKit textures
    // rather than recreating them for every perimeter prop on every wave.
    private var worldOneArtTextures: [String: SKTexture] = [:]
    private var missingWorldOneArtNames: Set<String> = []
    private func worldOneTexture(named name: String) -> SKTexture? {
        if let cached = worldOneArtTextures[name] { return cached }
        // Do not repeatedly decode/search the bundle for artwork that has not
        // shipped yet. Each missing asset is checked once per scene instance.
        if missingWorldOneArtNames.contains(name) { return nil }
        guard let image = productionImage(named: name) else {
            missingWorldOneArtNames.insert(name)
            return nil
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        worldOneArtTextures[name] = texture
        return texture
    }

    private let hazardScenery = SKNode()
    // Cache only toxic pool nodes, and only repaint when the hazard phase
    // actually changes. Water-only rooms require no acid work per frame.
    private var acidVisualNodes: [SKShapeNode] = []
    private var displayedAcidActive: Bool?
    private var roomHazards: [TerrainHazards.Patch] = []
    private var nextAcidDamageAt: TimeInterval = 0
    private var enemyAcidDamageAt: [ObjectIdentifier: TimeInterval] = [:]
    private let zoneColors: [SKColor] = [
        SKColor(red: 0.17, green: 0.29, blue: 0.23, alpha: 1),
        SKColor(red: 0.20, green: 0.31, blue: 0.17, alpha: 1),
        SKColor(red: 0.15, green: 0.17, blue: 0.22, alpha: 1),
        // Guardian Clearing stays shadowed but recognizably forest green.
        SKColor(red: 0.14, green: 0.23, blue: 0.19, alpha: 1)
    ]
    private let zoneNames = ["FOREST EDGE", "OVERGROWN PATH", "RUINED OUTPOST", "GUARDIAN CLEARING"]
    private var zoneIndex: Int { min(max(0, wave - 1) / 5, 3) }
    private var spawned = 0
    private var waveTarget = 0
    private var spawnClock: TimeInterval = 0
    private struct PendingFlankSwarm {
        let room: Int
        let warnedPilot: CGPoint
        let count: Int
    }
    private var pendingFlankSwarm: PendingFlankSwarm?
    private var lastUpdate: TimeInterval = 0
    private var coins = 0
    private let permanent = PersistentProgression()
    private let recovery = RunRecoveryStore()
    private var salvageBankedThisRun = 0
    private var roomSalvageEarned = 0
    private var roomSalvageRecoveredCredit = 0
    private var roomCoinsEarned = 0
    private var roomCoinsRecoveredCredit = 0
    private var roomXPEarned = 0
    private var roomXPRecoveredCredit = 0
    private var isRestoringRun = false
    private var nextRunSaveAt: TimeInterval = 0
    private var discardRunArmed = false
    private var profileSwitchArmed = false
    private var health = 100
    private var damage = 1
    private var fireRate = 1
    private var lastShot: TimeInterval = -100
    private var clock: TimeInterval = 0
    private var combatClock = CombatClock()
    private var combatTime: TimeInterval { combatClock.time }
    private var progress = RunProgress()
    private var runArmor = 0
    private var roomCleared = false
    private var levelUpReturnPhase: Phase = .playing
    private var levelChoices: [String] = []
    private var draftLoadout = AbilityLoadout()
    private let playerMastery = PlayerMastery()
    // Simulator QA scenes bypass menus, so their deterministic default uses
    // only existing skills. Normal gameplay locks the user's exact selection.
    private var lockedLoadout = AbilityLoadout.simulatorDefault
    private var orbitLevel = 0
    private var orbitalNodes: [SKShapeNode] = []
    private var energyWheelEvolved = false
    private var energyWheelNode: SKShapeNode?
    private var lastEnergyWheelHit: [ObjectIdentifier: TimeInterval] = [:]

    private var lastOrbitalHit: [ObjectIdentifier: TimeInterval] = [:]
    private var nextBladeArcAt: TimeInterval = 0
    private var checkpointUsed = false
    private var checkpointPresented = false
    private let xpTrack = SKShapeNode()
    private let xpFill = SKShapeNode()
    private let xpLabel = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
    private let checkpointButton = SKShapeNode(rectOf: CGSize(width: 130, height: 36), cornerRadius: 9)
    private struct Projectile {
        let node: SKShapeNode
        let velocity: CGVector
        let expiresAt: TimeInterval
    }
    private struct Lob {
        let marker: SKShapeNode
        let shell: SKShapeNode
        let origin: CGPoint
        let target: CGPoint
        let launchedAt: TimeInterval
        let impactAt: TimeInterval
        let radius: CGFloat
        var leavesHeat = false
    }
    private struct WarforgeHeat {
        let node: SKShapeNode
        let radius: CGFloat
        let activeAt: TimeInterval
        let expiresAt: TimeInterval
    }
    private var warforgeHeat: [WarforgeHeat] = []
    private var factionBossDefeatUntil: TimeInterval = 0
    private var projectiles: [Projectile] = []
    private var lobs: [Lob] = []
    private let hud = SKNode()
    private let hudPanel = SKShapeNode()
    private let overlay = SKNode()
    private let settingsShortcut = SKShapeNode(rectOf: CGSize(width: 44, height: 42), cornerRadius: 10)
    private var settingsReturnPhase: Phase = .ready
    private var endRunConfirmationVisible = false
    private var interruptedReturnPhase: Phase = .playing
    private let overlayBackdrop = SKShapeNode()
    private var overlayButtons: [String: CGRect] = [:]
    private var streak = 0
    private var waveElapsed: TimeInterval = 0
    // A real player setting: never hide this behind a QA launch argument.
    // Remember the selected pace between runs and application launches.
    private var fastForward = UserDefaults.standard.bool(forKey: "outpostZeroDoubleSpeed")
    private let speedButton = SKShapeNode(rectOf: CGSize(width: 72, height: 34), cornerRadius: 9)
    private let speedLabel = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private var abilityRevealActive = false
    private var menuUnlockTime: TimeInterval = 0
    private var menuNeedsFreshTouch = false
    private var heldTouch: UITouch?
    private var aimPoint: CGPoint?
    private let pilot = SKShapeNode(rectOf: CGSize(width: 28, height: 34), cornerRadius: 7)
    private let pilotGun = SKShapeNode(rectOf: CGSize(width: 9, height: 23), cornerRadius: 3)
    private var pilotFacing: CGFloat = 1
    private var pilotHeading: CGFloat = -.pi / 2
    private var pilotAimHeading: CGFloat? = nil
    private var pilotVisualDirection = CharacterMotion.pilotSouthDirection
    private var pilotTraveling = false
    private var pilotShotHeading: CGFloat = -.pi / 2
    private var pilotAnimationTime: TimeInterval = 0
    private var pilotLastVisualShot: TimeInterval = -10
    private var pilotRenderedHeading: CGFloat = -.pi / 2
    private var pilotStridePhase: CGFloat = 0
    private var pilotWalkBlend: CGFloat = 0
    // Authored walk cycles are candidates, available only in simulator QA.
    private var previewPilotWalk: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-previewPilotWalk") ||
            ProcessInfo.processInfo.arguments.contains("-previewPilotWalkNorth") ||
            ProcessInfo.processInfo.arguments.contains("-previewPilotWalkEast") ||
            ProcessInfo.processInfo.arguments.contains("-previewPilotWalkWest") ||
            ProcessInfo.processInfo.arguments.contains("-previewPilotWalkNE") ||
            ProcessInfo.processInfo.arguments.contains("-previewPilotWalkNW") ||
            ProcessInfo.processInfo.arguments.contains("-previewPilotWalkSE") ||
            ProcessInfo.processInfo.arguments.contains("-previewPilotWalkSW") ||
            ProcessInfo.processInfo.arguments.contains("-previewPilotLegRigSW")
        #else
        return false
        #endif
    }
    private lazy var pilotWalkPrototypeTextures: [SKTexture] = {
        (0..<4).map { productionTexture(named: "pilot_walk_s_\($0)", fallback: pilotArmorTexture) }
    }()
    private var previewPilotWalkNorth: Bool {
        previewPilotWalk && ProcessInfo.processInfo.arguments.contains("-previewPilotWalkNorth")
    }
    private lazy var pilotWalkNorthTextures: [SKTexture] = {
        (0..<4).map { productionTexture(named: "pilot_walk_n_\($0)", fallback: pilotArmorTexture) }
    }()
    private var previewPilotWalkEast: Bool {
        previewPilotWalk && ProcessInfo.processInfo.arguments.contains("-previewPilotWalkEast")
    }
    private var previewPilotWalkWest: Bool {
        previewPilotWalk && ProcessInfo.processInfo.arguments.contains("-previewPilotWalkWest")
    }
    private var previewPilotWalkNE: Bool {
        previewPilotWalk && ProcessInfo.processInfo.arguments.contains("-previewPilotWalkNE")
    }
    private var previewPilotWalkNW: Bool {
        previewPilotWalk && ProcessInfo.processInfo.arguments.contains("-previewPilotWalkNW")
    }
    private var previewPilotWalkSE: Bool {
        previewPilotWalk && ProcessInfo.processInfo.arguments.contains("-previewPilotWalkSE")
    }
    private var previewPilotLegRigSW: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-previewPilotLegRigSW")
        #else
        return false
        #endif
    }
    private var pilotLegRigPreview: PilotLegRigPreview?
    private var previewPilotWalkSW: Bool {
        previewPilotWalk && (ProcessInfo.processInfo.arguments.contains("-previewPilotWalkSW") || previewPilotLegRigSW)
    }
    private var previewWalkDiagonal: CGVector? {
        if previewPilotWalkNE { return CGVector(dx: 1, dy: 1) }
        if previewPilotWalkNW { return CGVector(dx: -1, dy: 1) }
        if previewPilotWalkSE { return CGVector(dx: 1, dy: -1) }
        if previewPilotWalkSW { return CGVector(dx: -1, dy: -1) }
        return nil
    }
    private var previewWalkStart: CGPoint {
        if let diagonal = previewWalkDiagonal {
            let offset = min(roomBounds.width, roomBounds.height) * 0.2
            return CGPoint(x: roomBounds.midX - offset * diagonal.dx, y: roomBounds.midY - offset * diagonal.dy)
        }
        if previewPilotWalkEast || previewPilotWalkWest {
            return CGPoint(x: roomBounds.minX + roomBounds.width * (previewPilotWalkWest ? 0.7 : 0.3),
                           y: roomBounds.midY)
        }
        return CGPoint(x: roomBounds.midX,
                       y: roomBounds.minY + roomBounds.height * (previewPilotWalkNorth ? 0.25 : 0.65))
    }
    private var previewWalkTarget: CGPoint {
        if let diagonal = previewWalkDiagonal {
            let offset = min(roomBounds.width, roomBounds.height) * 0.2
            return CGPoint(x: roomBounds.midX + offset * diagonal.dx, y: roomBounds.midY + offset * diagonal.dy)
        }
        if previewPilotWalkEast || previewPilotWalkWest {
            return CGPoint(x: roomBounds.minX + roomBounds.width * (previewPilotWalkWest ? 0.3 : 0.7),
                           y: roomBounds.midY)
        }
        return CGPoint(x: roomBounds.midX,
                       y: roomBounds.minY + roomBounds.height * (previewPilotWalkNorth ? 0.65 : 0.25))
    }
    private lazy var pilotWalkEastTextures: [SKTexture] = {
        (0..<4).map { productionTexture(named: "pilot_walk_e_\($0)", fallback: pilotArmorTexture) }
    }()
    private lazy var pilotWalkWestTextures: [SKTexture] = {
        (0..<4).map { productionTexture(named: "pilot_walk_w_\($0)", fallback: pilotArmorTexture) }
    }()
    private lazy var pilotWalkNETextures: [SKTexture] = {
        (0..<4).map { productionTexture(named: "pilot_walk_ne_\($0)", fallback: pilotArmorTexture) }
    }()
    private lazy var pilotWalkNWTextures: [SKTexture] = {
        (0..<4).map { productionTexture(named: "pilot_walk_nw_\($0)", fallback: pilotArmorTexture) }
    }()
    private lazy var pilotWalkSETextures: [SKTexture] = {
        (0..<4).map { productionTexture(named: "pilot_walk_se_\($0)", fallback: pilotArmorTexture) }
    }()
    private lazy var pilotWalkSWTextures: [SKTexture] = {
        (0..<4).map { productionTexture(named: "pilot_walk_sw_\($0)", fallback: pilotArmorTexture) }
    }()
    private lazy var pilotDirectionalTextures: [SKTexture] = {
        CharacterMotion.pilotDirections.map {
            productionTexture(named: "pilot_" + $0, fallback: pilotArmorTexture)
        }
    }()
    // Shared production-art lookup for both the roster and live combat.
    // Assets are intentionally optional while the illustrated PNGs are
    // being prepared; no network request or runtime file decoding is needed.
    private static let commanderAssetNames = [
        "OutpostZero_Vanguard_Transparent", "commander_specter",
        "commander_bulwark", "commander_volt"
    ]
    private static var commanderTextureCache: [Int: SKTexture] = [:]
    private static func commanderArtwork(_ index: Int) -> SKTexture? {
        guard (0..<commanderAssetNames.count).contains(index) else { return nil }
        if let cached = commanderTextureCache[index] { return cached }
        let name = commanderAssetNames[index]
        guard let image = UIImage(named: name) else { return nil }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        commanderTextureCache[index] = texture
        return texture
    }
    private var nextFootstepAt: TimeInterval = 0
    private var movementOrigin: CGPoint?
    private var movementTarget: CGPoint?
    // A small in-run positioning bonus, distinct from tactical abilities.
    private var mobilityRank = 0
    private var selectedCommander: Int {
        min(max(UserDefaults.standard.integer(forKey: "ozSelectedCommander"), 0), 3)
    }
    private var commanderHealthBonus: Int {
        selectedCommander == 2 ? 30 : 0
    }
    private var commanderDamageBonus: Int {
        selectedCommander == 3 ? 2 : 0
    }
    private var pilotSpeed: CGFloat {
        let base = 144 + CGFloat(branchLevel(3) * 3 + mobilityRank * 6)
        return base * (selectedCommander == 1 ? 1.15 : (selectedCommander == 2 ? 0.92 : 1))
    }
    private let autoFireRange: CGFloat = 260
    private var pilotShieldUntil: TimeInterval = 0
    private var pilotHitCount = 0
    private var playtestMovementDistance: CGFloat = 0
    private var playtestEnemiesDefeated = 0
    // Simulator-only real combat drivers. They do not award victories,
    // bypass damage, or alter enemy statistics.
    private var qaStationaryRun: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-qaStationaryRun")
        #else
        return false
        #endif
    }
    private var qaMovingRun: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-qaMovingRun")
        #else
        return false
        #endif
    }
    private lazy var qaReplay: QAReplay? = {
        #if targetEnvironment(simulator)
        do {
            return try QAReplayConfiguration.parse(ProcessInfo.processInfo.arguments).map { QAReplay($0) }
        } catch {
            preconditionFailure("QA replay requires one profile, -qaSeed UInt64 and -qaTicksPerRender 2 or 4")
        }
        #else
        return nil
        #endif
    }()
    // Separate streams prevent presentation/order of upgrade draws from consuming spawn entropy.
    private lazy var spawnRandom = GameplayRandom(seed: qaReplay.map { $0.configuration.seed ^ 0x535041574E })
    private lazy var upgradeRandom = GameplayRandom(seed: qaReplay.map { $0.configuration.seed ^ 0x4452414654 })
    private var qaRevealUntil: TimeInterval = 0
    private var qaFlankDue: TimeInterval?
    private var qaNextTelemetryAt: TimeInterval = 10
    private var qaNextMenuActionAt: TimeInterval = 0
    private var qaExitWaypoints: [CGPoint] = []
    private var qaNextSteeringAt: TimeInterval = 0
    private var qaSteeringTarget: CGPoint?

    private var playtestUpgradesChosen = 0
    private var playtestLastPilotPosition: CGPoint?
    private var chainLevel = 0
    private var explosiveLevel = 0
    private var incendiaryLevel = 0
    private var frostLevel = 0
    private var chilledUntil: [ObjectIdentifier: TimeInterval] = [:]
    private var burns: [ObjectIdentifier: (damage: Int, until: TimeInterval, nextTick: TimeInterval)] = [:]
    private var bossNode: SKShapeNode?
    private var guardianArmorBroken = false
    private var guardianSupportDeployed = false
    private var scrapyardWardenEnraged = false
    private var guardianTransitionUntil: TimeInterval = 0
    private var worldWaveCount: Int { WorldCatalog.roomCount(worldMapIndex) }
    private var frontierMiniBoss: FrontierMiniBoss? {
        worldMapIndex == 0 ? FrontierMiniBoss.encounters[wave] : nil
    }

    private var roomBossName: String? {
        if let frontierMiniBoss { return frontierMiniBoss.name }
        return worldMapIndex == WorldTwoCampaign.world ? WorldTwoCampaign.bossNames[wave] : FrontierFactionArt.bossName(world: worldMapIndex, room: wave)
    }
    private let coreBranches = ["WEAPONS", "REACTOR", "ARMOR", "MOBILITY", "SYSTEMS"]
    private var availableCores: Int { UserDefaults.standard.integer(forKey: "powerCoresAvailable") }
    private func branchLevel(_ index: Int) -> Int {
        UserDefaults.standard.integer(forKey: "coreBranch_\(index)")
    }
    private var permanentDamageBonus: Int { branchLevel(0) / 3 }
    private var permanentArmorBonus: Int { branchLevel(2) * 2 }
    private var gearWeaponBonus: Int { PersistentProgression.gearBenefit("weapon", rank: permanent.rank("weapon")) }
    private var gearReactorBonus: Int { PersistentProgression.gearBenefit("reactor", rank: permanent.rank("reactor")) }
    private var maximumHealth: Int { 100 + commanderHealthBonus + permanentArmorBonus + PersistentProgression.gearBenefit("armor", rank: permanent.rank("armor")) + runArmor }
    private var permanentRateBonus: Int { branchLevel(3) / 4 }
    private var permanentReactorBonus: Int { branchLevel(1) / 3 }
    private var permanentSystemsBonus: Int { branchLevel(4) / 4 }
    private var chosenAbilities: Int { [chainLevel, explosiveLevel, incendiaryLevel].filter { $0 > 0 }.count }
    private var awaitingMenuRelease = false
    private let damageFlash = SKShapeNode()
    private let warning = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private let arena = SKNode()
    // First validate three camera positions in isolated simulator captures.
    // Enabling live survival mode waits for encounter/recovery integration.
    private var expandedArenaPreview = false
    private var cameraReviewLastSecond = -1
    private var cameraReviewMotionStartedAt: TimeInterval?
    // Live survival spawning is first exercised through the simulator QA
    // fixture. Normal campaign progression stays tactical until extraction
    // and save recovery are implemented and validated together.
    private var activeEncounter: SurvivalEncounterRules.Kind = .tactical
    private var survivalSpawnPhaseFinished = false
    // Extraction is not a peaceful tactical gate: remaining enemies can
    // still fight and pay their ordinary kill rewards until the pilot leaves.
    private var extractionCombatActive: Bool {
        phase == .gate && activeEncounter == .survival && roomCleared
    }
    // Build 337: the authored World 1 geometry is now the live room boundary.
    // Its center is aligned with the existing arena coordinate system so
    // spawning, collision clamping, scenery and camera use one shared frame.
    private var worldOneLiveLayout: WorldOneRoomGeometry.Layout? {
        guard worldMapIndex == 0, wave > 0, phase != .worldSelect else { return nil }
        let encounter: WorldOneRoomGeometry.Encounter
        if wave == worldWaveCount {
            encounter = .finalBoss
        } else {
            switch activeEncounter {
            case .survival: encounter = .survival
            case .equipmentDefense: encounter = .equipmentDefense
            default: encounter = .tactical
            }
        }
        return WorldOneRoomGeometry.make(room: wave, playerWidth: 28, encounter: encounter)
    }
    private var roomBounds: CGRect {
        if let layout = worldOneLiveLayout {
            let original = RoomRules.bounds(for: size)
            return CGRect(x: original.midX - layout.bounds.width / 2,
                          y: original.midY - layout.bounds.height / 2,
                          width: layout.bounds.width, height: layout.bounds.height)
        }
        return expandedArenaPreview ? ArenaLayout.bounds(for: size) : RoomRules.bounds(for: size)
    }
    // One shared exit anchor for initial layout and subsequent room transitions.
    // The artwork stays inset against the far wall, rather than floating in combat.
    private var authoredGatePosition: CGPoint {
        if let layout = worldOneLiveLayout, let exit = layout.exit {
            return CGPoint(x: roomBounds.minX + exit.x,
                           y: roomBounds.minY + exit.y)
        }
        return CGPoint(x: roomBounds.midX,
                       y: roomBounds.maxY - (worldMapIndex == 0 ? 14 : 112))
    }
    private var entryPoint: CGPoint {
        if let layout = worldOneLiveLayout {
            let b = roomBounds
            return CGPoint(x: b.minX + layout.entry.x, y: b.minY + layout.entry.y)
        }
        return expandedArenaPreview
            ? CGPoint(x: roomBounds.midX, y: roomBounds.minY + 48)
            : RoomRules.entryPoint(for: size)
    }
    private var coreAwardedThisRun = false
    private let title = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private let subtitle = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
    private let info = SKLabelNode(fontNamed: "AvenirNext-Bold")
    private let floorNumber = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private let survivalClock = SKLabelNode(fontNamed: "AvenirNext-Heavy")
    private let pilotHealthTrack = SKShapeNode(rectOf: CGSize(width: 42, height: 6), cornerRadius: 3)
    private let pilotHealthFill = SKShapeNode(rectOf: CGSize(width: 42, height: 6), cornerRadius: 3)


    override func didMove(to view: SKView) {
        WorldOneEnemyAnimation.preload()
        scaleMode = .resizeFill
        backgroundColor = SKColor(red: 0.07, green: 0.15, blue: 0.21, alpha: 1)
        addChild(arena)
        addChild(hud)
        floorNumber.fontSize = 35
        floorNumber.fontColor = .white
        floorNumber.horizontalAlignmentMode = .left
        floorNumber.zPosition = 4
        hud.addChild(floorNumber)
        survivalClock.fontSize = 32
        survivalClock.fontColor = .systemYellow
        survivalClock.zPosition = 4
        hud.addChild(survivalClock)
        pilotHealthTrack.fillColor = SKColor.black.withAlphaComponent(0.8)
        pilotHealthTrack.strokeColor = .white.withAlphaComponent(0.5)
        pilotHealthTrack.position = CGPoint(x: 0, y: -44)
        pilotHealthTrack.zPosition = 15
        pilot.addChild(pilotHealthTrack)
        pilotHealthFill.fillColor = .systemGreen
        pilotHealthFill.strokeColor = .clear
        pilotHealthFill.position = .zero
        pilotHealthTrack.addChild(pilotHealthFill)

        hud.zPosition = 30
        speedButton.fillColor = .systemBlue
        speedButton.strokeColor = .white
        speedButton.lineWidth = 1
        speedButton.zPosition = 5
        speedLabel.fontSize = 12
        speedLabel.fontColor = .white
        speedLabel.verticalAlignmentMode = .center
        speedLabel.text = "1× SPEED"
        speedButton.addChild(speedLabel)
        hud.addChild(speedButton)
        xpTrack.fillColor = SKColor(red: 0.04, green: 0.10, blue: 0.12, alpha: 0.96)
        xpTrack.strokeColor = .clear
        xpFill.fillColor = SKColor(red: 0.38, green: 0.85, blue: 0.68, alpha: 1)
        xpFill.strokeColor = .clear
        xpFill.zPosition = 1
        hud.addChild(xpTrack)
        hud.addChild(xpFill)
        xpLabel.fontSize = 10
        xpLabel.fontColor = SKColor(white: 0.86, alpha: 1)
        xpLabel.horizontalAlignmentMode = .right
        hud.addChild(xpLabel)
        checkpointButton.fillColor = .systemGreen
        checkpointButton.strokeColor = .white
        checkpointButton.isHidden = true
        let checkpointLabel = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        checkpointLabel.text = "HEALING STATION"
        checkpointLabel.fontSize = 11
        checkpointLabel.verticalAlignmentMode = .center
        checkpointButton.addChild(checkpointLabel)
        hud.addChild(checkpointButton)
        hudPanel.fillColor = SKColor(red: 0.035, green: 0.08, blue: 0.11, alpha: 0.91)
        hudPanel.strokeColor = SKColor(red: 0.27, green: 0.51, blue: 0.54, alpha: 0.29)
        hudPanel.lineWidth = 1
        hudPanel.zPosition = -1
        hud.addChild(hudPanel)
        addChild(overlay)
        overlay.zPosition = 40
        settingsShortcut.path = CGPath(roundedRect: CGRect(x: -15, y: -15, width: 30, height: 30),
                                      cornerWidth: 8, cornerHeight: 8, transform: nil)
        settingsShortcut.name = "settingsShortcut"
        settingsShortcut.fillColor = SKColor(red: 0.07, green: 0.16, blue: 0.23, alpha: 0.95)
        settingsShortcut.strokeColor = SKColor(white: 0.65, alpha: 0.45)
        settingsShortcut.lineWidth = 1
        settingsShortcut.zPosition = 50
        let settingsIcon = SKLabelNode(fontNamed: "HelveticaNeue-Bold")
        settingsIcon.name = "settingsSymbol"
        settingsIcon.text = "Ⅱ"
        settingsIcon.fontSize = 19
        settingsIcon.fontColor = .white
        settingsIcon.verticalAlignmentMode = .center
        settingsShortcut.addChild(settingsIcon)
        addChild(settingsShortcut)
        damageFlash.fillColor = SKColor.red.withAlphaComponent(0.24)
        damageFlash.strokeColor = .clear
        damageFlash.zPosition = 35
        damageFlash.alpha = 0
        addChild(damageFlash)
        let instructionPlate = SKShapeNode()
        instructionPlate.name = "portalInstructionPlate"
        instructionPlate.fillColor = SKColor(red: 0.025, green: 0.055, blue: 0.085, alpha: 0.92)
        instructionPlate.strokeColor = .clear
        instructionPlate.zPosition = -1
        instructionPlate.isHidden = true
        warning.addChild(instructionPlate)
        warning.fontSize = 18
        warning.fontColor = .systemRed
        warning.zPosition = 36
        warning.alpha = 0
        addChild(warning)
        overlayBackdrop.fillColor = SKColor(white: 0.05, alpha: 0.82)
        overlayBackdrop.strokeColor = SKColor(white: 0.9, alpha: 0.22)
        overlayBackdrop.lineWidth = 2
        overlayBackdrop.zPosition = -1
        overlay.addChild(overlayBackdrop)
        pilot.fillColor = .systemCyan
        pilot.strokeColor = .white
        pilot.lineWidth = 3
        pilot.zPosition = 9
        // Illustrated armor plate covers the original collision body without changing gameplay.
        let illustratedPilotTexture = Self.commanderArtwork(selectedCommander)
        let pilotArmor = SKSpriteNode(texture: illustratedPilotTexture ?? (selectedCommander == 0 ? Self.stylizedVanguardTexture : pilotDirectionalTextures[CharacterMotion.pilotSouthDirection]))
        // Preserve the tall proportions of illustrated commanders. Forcing the
        // portrait into a 63x63 square compressed Vanguard's face and armor.
        // The 28x34 collision container and movement physics do not change.
        if let illustratedPilotTexture {
            let nativeSize = illustratedPilotTexture.size()
            let targetHeight: CGFloat = 70
            let targetWidth = targetHeight * nativeSize.width / max(nativeSize.height, 1)
            pilotArmor.size = CGSize(width: min(58, targetWidth), height: targetHeight)
            pilotArmor.position.y = 6
        } else {
            pilotArmor.size = CGSize(width: 63, height: 63)
        }
        pilotArmor.zPosition = 0.5
        pilotArmor.name = "pilotArt"
        pilot.addChild(pilotArmor)
        if let name = CharacterAnimationCatalog.commander(selectedCommander) {
            _ = WorldOneEnemyAnimation.install(on: pilotArmor,facingLeft: false,character: name)
        }
        // Illustrated idle and stride motion is driven by updatePilotPresentation,
        // avoiding competing SKActions that get overwritten every frame.
        // Ground contact and a soft offset shadow give the pilot depth at phone scale.
        let pilotShadow = SKShapeNode(ellipseOf: CGSize(width: 43, height: 13))
        pilotShadow.fillColor = SKColor.black.withAlphaComponent(0.42)
        pilotShadow.strokeColor = .clear
        pilotShadow.position = CGPoint(x: 4, y: -27)
        pilotShadow.name = "pilotGroundShadow"
        pilotShadow.zPosition = -0.6
        pilot.addChild(pilotShadow)
        // A broader, low-opacity penumbra blends the contact shadow into
        // painted terrain instead of leaving a hard oval beneath the feet.
        let pilotPenumbra = SKShapeNode(ellipseOf: CGSize(width: 65, height: 20))
        pilotPenumbra.name = "pilotGroundPenumbra"
        pilotPenumbra.position = CGPoint(x: 7, y: -29)
        pilotPenumbra.fillColor = SKColor.black.withAlphaComponent(0.13)
        pilotPenumbra.strokeColor = .clear
        pilotPenumbra.zPosition = -0.7
        pilot.addChild(pilotPenumbra)
        // A soft reflected patch differentiates blue-white armor from the
        // olive forest floor. No bright selection ring or collision marker.
        let armorBounce = SKShapeNode(ellipseOf: CGSize(width: 30, height: 8))
        armorBounce.name = "pilotArmorBounce"
        armorBounce.position = CGPoint(x: -3, y: -26)
        armorBounce.fillColor = SKColor(
            red: 0.31, green: 0.71, blue: 0.83, alpha: 0.16)
        armorBounce.strokeColor = .clear
        armorBounce.zPosition = -0.45
        pilot.addChild(armorBounce)
        pilot.fillColor = .clear
        pilot.strokeColor = .clear
        let visor = SKShapeNode(rectOf: CGSize(width: 19, height: 9), cornerRadius: 3)
        visor.fillColor = .systemBlue
        visor.strokeColor = .white
        visor.position.y = 6
        pilot.addChild(visor)
        // Armored shoulder silhouette and chest reactor for a recognizable hero.
        for side: CGFloat in [-1, 1] {
            let pauldron = SKShapeNode(rectOf: CGSize(width: 10, height: 13), cornerRadius: 3)
            pauldron.position = CGPoint(x: side * 15, y: 5)
            pauldron.fillColor = .systemIndigo
            pauldron.strokeColor = .cyan
            pauldron.lineWidth = 1.5
            pauldron.zPosition = 1
            pilot.addChild(pauldron)
        }
        let reactor = SKShapeNode(circleOfRadius: 4)
        reactor.position = CGPoint(x: 0, y: -7)
        reactor.fillColor = .systemYellow
        reactor.strokeColor = .white
        reactor.glowWidth = 2
        reactor.zPosition = 2
        pilot.addChild(reactor)
        reactor.run(.repeatForever(.sequence([
            .group([.scale(to: 1.22, duration: 0.6), .fadeAlpha(to: 0.72, duration: 0.6)]),
            .group([.scale(to: 1, duration: 0.6), .fadeAlpha(to: 1, duration: 0.6)])
        ])))
        pilotGun.fillColor = .darkGray
        pilotGun.strokeColor = .systemYellow
        pilotGun.position = CGPoint(x: 14, y: 11)
        pilotGun.zPosition = 2
        pilot.addChild(pilotGun)
        // Keep the procedural accessories only for the placeholder pilot.
        // A finished character PNG already contains its visor, shoulders and weapon.
        if productionImage(named: "pilot_idle") != nil {
            visor.isHidden = true
            reactor.isHidden = true
            pilotGun.isHidden = true
            for child in pilot.children where child is SKShapeNode &&
                    child !== pilotGun && child !== visor &&
                    child !== reactor && child.name != "pilotGroundShadow" &&
                    child.name != "pilotArmorBounce" {
                child.isHidden = true
            }
        }
        arena.addChild(zoneScenery)
        zoneScenery.zPosition = -1
        arena.addChild(hazardScenery)
        hazardScenery.zPosition = -0.6
        arena.addChild(pilot)
        refreshPilotAppearance()
        // Restore the recognizable upright energy portal, retaining the
        // existing passageGate interaction and room-transition behavior.
        passageGate.name = "campaignExitPortal"
        passageGate.path = CGPath(ellipseIn: CGRect(
            x: -43, y: 19, width: 86, height: 86), transform: nil)
        passageGate.fillColor = .clear
        passageGate.strokeColor = .clear
        passageGate.lineWidth = 5
        passageGate.glowWidth = 0
        passageGate.zPosition = 5
        passageGate.isHidden = true
        arena.addChild(passageGate)

        guard let portalTexture = worldOneTexture(named: "outpost_zero_portal_approved_transparent") else {
            preconditionFailure("Approved round portal artwork must be bundled")
        }
        WorldOneEnvironment.installPortal(in: passageGate, texture: portalTexture)

        // Survival: a modest energy orb and thin vertical rescue beacon.
        extractionPortal.name = "survivalExtractionOrb"
        extractionPortal.fillColor = SKColor(red: 0.08, green: 0.51, blue: 0.82, alpha: 0.95)
        extractionPortal.strokeColor = SKColor(red: 0.73, green: 0.99, blue: 1, alpha: 1)
        extractionPortal.lineWidth = 3
        extractionPortal.glowWidth = 4
        extractionPortal.zPosition = 7
        extractionPortal.isHidden = true
        let base = SKShapeNode(ellipseOf: CGSize(width: 53, height: 17))
        base.name = "extractionBeaconBase"
        base.position = CGPoint(x: 0, y: -19)
        base.fillColor = SKColor(red: 0.07, green: 0.28, blue: 0.37, alpha: 0.55)
        base.strokeColor = SKColor(red: 0.22, green: 0.76, blue: 0.91, alpha: 0.85)
        base.lineWidth = 2
        base.zPosition = -1
        extractionPortal.addChild(base)
        let beam = SKShapeNode(rectOf: CGSize(width: 7, height: 68), cornerRadius: 3)
        beam.name = "extractionBeaconBeam"
        beam.position = CGPoint(x: 0, y: 39)
        beam.fillColor = SKColor(red: 0.18, green: 0.88, blue: 1, alpha: 0.23)
        beam.strokeColor = .clear
        beam.glowWidth = 7
        beam.zPosition = -1
        extractionPortal.addChild(beam)
        beam.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.36, duration: 0.85),
            .fadeAlpha(to: 0.90, duration: 0.95)
        ])))
        let core = SKShapeNode(circleOfRadius: 7)
        core.name = "extractionCore"
        core.fillColor = SKColor(red: 0.69, green: 0.97, blue: 1, alpha: 1)
        core.strokeColor = .white
        core.lineWidth = 1
        core.glowWidth = 2
        core.zPosition = 2
        extractionPortal.addChild(core)
        arena.addChild(extractionPortal)
        zoneBanner.fontSize = 20
        zoneBanner.fontColor = .white
        zoneBanner.zPosition = 18
        zoneBanner.alpha = 0
        hud.addChild(zoneBanner)
        controlsHint.text = "DRAG TO MOVE  •  AUTO-FIRE"
        controlsHint.fontSize = 12
        controlsHint.fontColor = .white
        controlsHint.zPosition = 19
        controlsHint.isHidden = true
        hud.addChild(controlsHint)
        for label in [title, subtitle, info] {
            label.horizontalAlignmentMode = .center
            hud.addChild(label)
        }
        title.fontSize = 18
        title.fontColor = .white
        subtitle.fontSize = 12
        subtitle.fontColor = SKColor(red: 0.98, green: 0.78, blue: 0.37, alpha: 1)
        info.fontSize = 11
        info.fontColor = .white
        health = maximumHealth
        layout()
        showReady()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-captureDodgeAcceptanceScreenshot") {
            worldMapIndex = 0
            wave = 0
            startWave()
            for enemy in enemies { enemy.node.removeFromParent() }
            enemies.removeAll()
            spawnEnemy(artReviewType: 4)
            precondition(enemies.count == 1)
            let start = CGPoint(x: roomBounds.midX, y: roomBounds.minY + 45)
            func resolveShot(moving: Bool) -> Int {
                for shot in projectiles { shot.node.removeFromParent() }
                projectiles.removeAll()
                health = 100
                pilotShieldUntil = 0
                pilot.position = start
                enemies[0].node.position = CGPoint(x: start.x, y: start.y + 150)
                enemies[0].shotTarget = nil
                enemies[0].nextAttack = combatTime
                updateRangedAttack(at: 0)
                precondition(enemies[0].shotTarget == start)
                for _ in 0..<150 {
                    let dt = 1.0 / 60.0
                    combatClock.advance(dt, playing: true)
                    if moving { pilot.position.x = min(start.x + 55, pilot.position.x + 144 * CGFloat(dt)) }
                    updateRangedAttack(at: 0)
                    updateHostileAttacks(delta: dt)
                }
                return health
            }
            let stationaryHP = resolveShot(moving: false)
            let movingHP = resolveShot(moving: true)
            precondition(stationaryHP < 100 && movingHP == 100,
                         "Locked aim must damage a stationary pilot and permit a timely sidestep")
            warning.text = "DODGE CHECK: \(stationaryHP) / \(movingHP) HP"
            warning.fontColor = .white
            warning.alpha = 1
            warning.isHidden = false
            holdDefenseQAScreenshot = true
            arena.isPaused = true
            updateHUD()
        }
        #endif
        // Validate real navigation keys and stage geometry in a simulator,
        // rather than accepting a static presentation-board illustration.
        if ProcessInfo.processInfo.arguments.contains("-captureHomeNavigationScreenshot") {
            validateHubNavigation()
            let keys = ["nav_gear", "nav_pilot",
                        "nav_abilities", "nav_home"]
            precondition(phase == .ready && pilot.isHidden &&
                         keys.allSatisfy({ overlayButtons[$0] != nil }) &&
                         overlay.childNode(withName: "worldDiorama") != nil &&
                         overlayButtons["start"] != nil,
                         "Home must render floating world diorama and working navigation")
        }
        if ProcessInfo.processInfo.arguments.contains("-captureWorldSelectorScreenshot") {
            showWorldSelector()
            precondition(phase == .ready &&
                         overlay.childNode(withName: "worldDiorama") != nil &&
                         overlayButtons["start"] != nil &&
                         overlayButtons["nav_home"] != nil,
                         "World browsing must remain on Home with a swipeable island and deployment")
        }
        // CI-only settings and lifecycle integration: a call must pause
        // hostile attacks, and resuming must require deliberate input.
        if ProcessInfo.processInfo.arguments.contains("-captureRecoveryScreenshot") {
            // Simulator QA verifies the player-facing recovery route. The
            // isolated capture device has no real-world save to overwrite.
            let snapshot = RunSnapshot(
                version: RunSnapshot.schema, worldIndex: 0,
                room: 12, location: .battle,
                health: 21, coins: 1506, damage: 4, fireRate: 3,
                chainLevel: 1, explosiveLevel: 0, incendiaryLevel: 1,
                orbitLevel: 2, runArmor: 20, checkpointUsed: false,
                checkpointPresented: false,
                progress: RunProgress(), abilities: ["chain", "orbit", "incendiary"],
                earnedSalvage: 290, roomSalvageCredit: 24,
                roomCoinCredit: 75, roomXPCredit: 68)
            precondition(recovery.save(snapshot))
            showReady()
            precondition(overlayButtons["recover_run"] != nil,
                         "Saved runs must be visible on the world map")
            recoverSavedRun()
            precondition(wave == 12 && health == 21 && coins == 1506 &&
                         phase == .interrupted && arena.isPaused &&
                         lockedLoadout.contains("orbit") && runArmor == 20,
                         "Recovery must preserve loadout, stats and room")
            // Avoid leaving a QA fixture in the simulator defaults.
            recovery.clear()
            let laterWorld = RunSnapshot(
                version: 4, worldIndex: 2,
                room: 12, location: .battle,
                health: 24, coins: 406, damage: 4, fireRate: 2,
                chainLevel: 1, explosiveLevel: 0, incendiaryLevel: 1,
                orbitLevel: 1, runArmor: 20, checkpointUsed: false,
                checkpointPresented: false,
                progress: RunProgress(), abilities: ["chain", "orbit", "incendiary"],
                earnedSalvage: 140, roomSalvageCredit: 18,
                roomCoinCredit: 32, roomXPCredit: 40)
            // A schema-4 fixture represents a persisted Build 340 run in Iron Wastes.
            guard let legacyData = try? JSONEncoder().encode(laterWorld) else {
                preconditionFailure("Could not encode the Build 340 recovery fixture")
            }
            UserDefaults.standard.set(legacyData, forKey: "outpostZeroRunSnapshotV1")
            worldMapIndex = 0
            showReady()
            precondition(overlayButtons["recover_run"] != nil,
                         "Any selected world must offer the existing saved run")
            recoverSavedRun()
            precondition(worldMapIndex == WorldCatalog.ironIndex && wave == 12 &&
                         phase == .interrupted && health == 24,
                         "Resume must reopen the actual world, not the selected map card")
            print("[BUILD341 MIGRATED] Iron Wastes Room 12 restored in World 4")
            fflush(stdout)
            recovery.clear()
            // Run the *real* recovery path through all three survival
            // interruption states, not just the serializable snapshot type.
            // Simulator capture mode skips periodic saving, so these fixtures
            // explicitly write snapshots and never touch a player's save.
            func resumeSurvivalFixture(elapsed: TimeInterval,
                                       location: RunSnapshot.Location,
                                       pendingUpgrade: Bool) {
                var savedProgress = RunProgress()
                if pendingUpgrade {
                    savedProgress.earnXP(savedProgress.nextLevelXP)
                    precondition(savedProgress.pendingChoices == 1)
                }
                var survivorSave = RunSnapshot(
                    version: RunSnapshot.schema, worldIndex: 0,
                    room: 6, location: location,
                    health: 75, coins: 175, damage: 3, fireRate: 2,
                    chainLevel: 1, explosiveLevel: 0, incendiaryLevel: 1,
                    orbitLevel: 1, runArmor: 10, checkpointUsed: false,
                    checkpointPresented: false,
                    progress: savedProgress,
                    abilities: ["chain", "orbit", "incendiary"],
                    earnedSalvage: 110, roomSalvageCredit: 0,
                    roomCoinCredit: 63, roomXPCredit: 55)
                survivorSave.timedEncounterElapsed = elapsed
                survivorSave.timedEncounterSpawned = 7
                survivorSave.timedEncounterLiving = 3
                precondition(recovery.save(survivorSave))
                worldMapIndex = WorldCatalog.ironIndex // Resume must select the saved world.
                showReady()
                recoverSavedRun()
                precondition(worldMapIndex == 0 && wave == 6 &&
                             activeEncounter == .survival &&
                             abs(waveElapsed - elapsed) < 0.001 &&
                             spawned >= 7 && enemies.count == 3 &&
                             coins == 175 && health == 75 &&
                             roomCoinsRecoveredCredit == 0 &&
                             roomXPRecoveredCredit == 0,
                             "Survival recovery must keep only the live swarm and pay new kills")
                if pendingUpgrade {
                    precondition(phase == .levelUp && arena.isPaused &&
                                 progress.pendingChoices == 1 &&
                                 levelUpReturnPhase == .playing &&
                                 !levelChoices.isEmpty,
                                 "Interrupted level-up must return with its choice intact")
                    chooseLevelUpgrade(levelChoices[0])
                    precondition(phase == .playing &&
                                 progress.pendingChoices == 0 &&
                                 abs(waveElapsed - elapsed) < 0.001,
                                 "Choosing recovered upgrade must resume the same timer")
                } else {
                    precondition(phase == .interrupted && arena.isPaused,
                                 "Recovery must wait for explicit player resume")
                    resumeInterruptedRun()
                    if location == .clearedGate {
                        precondition(phase == .gate && roomCleared &&
                                     !extractionPortal.isHidden &&
                                     enemies.count == 3 &&
                                     survivalSpawnPhaseFinished,
                                     "Saved timeout must restore open orb with live enemies")
                    } else if SurvivalEncounterRules.extractionActive(
                        world: worldMapIndex, room: wave, elapsed: elapsed) {
                        // Legacy battle-state interruption exactly on timeout.
                        update(2_000)
                        update(2_000.03)
                        precondition(phase == .gate && roomCleared &&
                                     !extractionPortal.isHidden &&
                                     enemies.count == 3,
                                     "Expired battle snapshot must open evacuation on resume")
                    } else {
                        let beforeCoins = coins
                        let beforeXP = progress.xp
                        precondition(phase == .playing && !roomCleared &&
                                     awardRoomCoins(11) == 11 &&
                                     awardRoomXP(9) == 9 &&
                                     coins == beforeCoins + 11 &&
                                     progress.xp == beforeXP + 9,
                                     "Surviving enemy rewards cannot be withheld after resume")
                    }
                }
                recovery.clear()
            }
            resumeSurvivalFixture(elapsed: 43, location: .battle,
                                  pendingUpgrade: false)
            let deadline = SurvivalEncounterRules.duration(world: 0, room: 6)
            resumeSurvivalFixture(elapsed: deadline, location: .battle,
                                  pendingUpgrade: false)
            resumeSurvivalFixture(elapsed: deadline, location: .clearedGate,
                                  pendingUpgrade: false)
            resumeSurvivalFixture(elapsed: 41, location: .battle,
                                  pendingUpgrade: true)
            showReady()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureHeadquartersScreenshot") {
            showHeadquarters()
            validateHubNavigation()
            precondition(overlayButtons["nav_gear"] != nil &&
                         overlayButtons["nav_abilities"] != nil,
                         "Headquarters must expose both permanent upgrade areas")
            showGearBay()
            validateHubNavigation()
            precondition(phase == .gearBay && overlayButtons["nav_pilot"] != nil && overlayButtons["nav_home"] != nil,
                         "Gear Bay must be reachable and expose persistent hub navigation")
            showAbilityLab()
            validateHubNavigation()
            precondition(phase == .abilityLab && overlayButtons["nav_pilot"] != nil && overlayButtons["nav_home"] != nil,
                         "Ability Lab must be reachable and expose persistent hub navigation")
            showHeadquarters()
        }
        // Screenshot QA must fail explicitly if a newly supplied commander
        // illustration is absent from the compiled application bundle.
        if ProcessInfo.processInfo.arguments.contains("-captureSpecterScreenshot") ||
           ProcessInfo.processInfo.arguments.contains("-captureBulwarkScreenshot") ||
           ProcessInfo.processInfo.arguments.contains("-captureLockedCommanderScreenshot") {
            for commanderIndex in 0..<Self.commanderAssetNames.count {
                precondition(Self.commanderArtwork(commanderIndex) != nil,
                             "Missing bundled commander illustration: \(Self.commanderAssetNames[commanderIndex])")
            }
        }
        if ProcessInfo.processInfo.arguments.contains("-captureSpecterScreenshot") {
            UserDefaults.standard.set(1, forKey: "ozViewedCommander")
            showHeadquarters()
            validateHubNavigation()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureBulwarkScreenshot") {
            UserDefaults.standard.set(2, forKey: "ozViewedCommander")
            showHeadquarters()
            validateHubNavigation()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureLockedCommanderScreenshot") {
            UserDefaults.standard.set(3, forKey: "ozViewedCommander")
            showHeadquarters()
            validateHubNavigation()
            precondition(phase == .headquarters && overlay.childNode(withName: "commanderShowcase") != nil,
                         "Locked commander preview must render its showcase")
        }
        if ProcessInfo.processInfo.arguments.contains("-captureGearBayScreenshot") {
            showGearBay()
            validateHubNavigation()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureAbilityLabScreenshot") {
            showAbilityLab()
            validateHubNavigation()
        }
        if ProcessInfo.processInfo.arguments.contains("-capturePausedRunScreenshot") {
            startWave()
            setAppActive(false)
            precondition(phase == .interrupted && arena.isPaused &&
                         overlayButtons["resume_run"] != nil,
                         "Interruption must display tappable RESUME RUN")
        }
        if ProcessInfo.processInfo.arguments.contains("-captureSettingsScreenshot") {
            startWave()
            setAppActive(false)
            precondition(phase == .interrupted && arena.isPaused &&
                         overlayButtons["resume_run"] != nil,
                         "Backgrounding must freeze combat until resume")
            resumeInterruptedRun()
            precondition(phase == .playing && !arena.isPaused &&
                         combatTime < pilotShieldUntil,
                         "Resuming must protect the pilot and restart combat")
            showSettings()
            precondition(phase == .settings && arena.isPaused &&
                         overlayButtons["toggle_music"] != nil &&
                         overlayButtons["toggle_speed"] != nil &&
                         overlayButtons["close_settings"] != nil,
                         "Settings must provide both audio and gameplay speed")
            let originalSpeed = fastForward
            toggleSpeedPreference()
            precondition(fastForward != originalSpeed, "Speed toggle must change gameplay pace")
            toggleSpeedPreference()
            precondition(fastForward == originalSpeed, "Speed toggle must support restoring pace")
            showSettings()
        }
        // Capture the new world-entry loadout and verify the real lock route.
        // Screenshots show a complete selection, not empty prototype buttons.
        if ProcessInfo.processInfo.arguments.contains("-captureLoadoutScreenshot") {
            showReady()
            precondition(enterSelectedWorld() && wave == 1 &&
                         lockedLoadout.selected.isEmpty && phase == .playing,
                         "World 1 must enter without a pre-run ability menu")
            progress.earnXP(progress.nextLevelXP)
            precondition(presentPendingLevelUp(returningTo: .playing) &&
                         phase == .levelUp && levelChoices.count == 3,
                         "First ability choice must be an in-game XP draw")
        }
        // Expanded arena camera QA: three independently captured positions.
        // Not yet a shipped timed-survival encounter. Validate full arena
        // coverage, HUD anchoring, and distinct scenery in each viewport.
        let cameraFlags = [
            "-captureExpandedArenaLeftScreenshot",
            "-captureExpandedArenaCenterScreenshot",
            "-captureExpandedArenaRightScreenshot"
        ]
        if let slot = cameraFlags.firstIndex(where: {
            ProcessInfo.processInfo.arguments.contains($0)
        }) {
            expandedArenaPreview = true
            worldMapIndex = 0
            wave = 5
            gateUnlocked = true
            startWave()
            precondition(roomBounds.width > RoomRules.bounds(for: size).width &&
                         roomBounds.height > RoomRules.bounds(for: size).height,
                         "Survival field must be larger than a traditional room")
            precondition(zoneScenery.childNode(withName: "build338World/unifiedGround") != nil &&
                         arena.childNode(withName: "expandedArenaPreviewGround") == nil,
                         "Expanded World 1 review must use the live unified survival environment")
            let fractions: [CGFloat] = [0.10, 0.50, 0.90]
            pilot.position = CGPoint(
                x: roomBounds.minX + roomBounds.width * fractions[slot],
                y: roomBounds.minY + roomBounds.height * (slot == 1 ? 0.68 : 0.48))
            updateArenaCamera(delta: 1)
            let visible = WorldOneFraming.visibleWorldRect(offset: arena.position,
                size: size, safeTop: self.view?.safeAreaInsets.top ?? 0,
                safeBottom: self.view?.safeAreaInsets.bottom ?? 0)
            // Rectangular boundary arithmetic has floating-point rounding:
            // an exact shoreline camera clamp may be a subpixel outside
            // CGRect.contains. Use a one-point rendering tolerance; strict
            // geometry is already checked by deterministic unit tests.
            precondition(WorldOneFraming.worldFrame(room: roomBounds).insetBy(dx: -65, dy: -1).contains(visible) &&
                         abs(pilot.position.x * arena.xScale + arena.position.x -
                             size.width / 2) < size.width * 0.41,
                         "Camera must show the pilot and keep world edges covered")
            for kind in [0, 2, 4, 1, 3] {
                spawned += 1
                spawnEnemy(artReviewType: kind)
            }
            for enemy in enemies {
                enemy.node.removeAllActions()
                enemy.node.alpha = 1
                enemy.node.childNode(withName: "spawnWarning")?.isHidden = true
            }
            // A tiny QA-only identity pixel cluster certifies which capture
            // actually launched; the simulator home screen or stale previous
            // game scene must never pass as an arena screenshot.
            let qaMarker = SKShapeNode(rectOf: CGSize(width: 8, height: 8))
            qaMarker.name = "arenaCaptureIdentity"
            let markerColors: [SKColor] = [
                SKColor(red: 1, green: 0, blue: 0, alpha: 1),
                SKColor(red: 0, green: 1, blue: 0, alpha: 1),
                SKColor(red: 0, green: 0, blue: 1, alpha: 1)
            ]
            qaMarker.fillColor = markerColors[slot]
            qaMarker.strokeColor = .white
            qaMarker.lineWidth = 1
            qaMarker.zPosition = 65
            qaMarker.position = CGPoint(x: size.width * 0.90,
                                        y: size.height * 0.60)
            hud.addChild(qaMarker)
            zoneBanner.removeAllActions()
            zoneBanner.text = ["WESTERN APPROACH",
                               "CENTRAL FRONT",
                               "EASTERN FLANK"][slot]
            // World banners must never obscure the middle of a large fight.
            zoneBanner.position = CGPoint(x: size.width / 2,
                                           y: size.height - 216)
            zoneBanner.fontSize = 13
            zoneBanner.alpha = 1
            arena.isPaused = true
            phase = .levelUp
            updateHUD()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureSurvivalSwarmFrames") {
            expandedArenaPreview = true
            worldMapIndex = 0
            wave = 5
            gateUnlocked = true
            startWave()  // Room 6: same encounter entry path as real gameplay.
            precondition(activeEncounter == .survival && expandedArenaPreview,
                         "Survival capture must use the scheduled production encounter")
            precondition(zoneScenery.childNode(withName: "build338World")?
                .childNode(withName: "unifiedGround") != nil &&
                (arena.childNode(withName: "expandedArenaPreviewGround") == nil ||
                 arena.childNode(withName: "expandedArenaPreviewGround")?.isHidden == true),
                "Survival must use the same fixed-density authored materials as every World 1 room")
            pilot.position = CGPoint(x: roomBounds.midX,
                                      y: roomBounds.midY - roomBounds.height * 0.13)
            updateArenaCamera(delta: 1)
            // Prime the battlefield with actual enemy objects before the
            // continuous spawn loop takes over. No extra art-only sprites.
            for index in 0..<9 {
                spawned += 1
                spawnEnemy(artReviewType: SurvivalEncounterRules.swarmType(
                    room: wave, slot: index))
                if let enemy = enemies.last {
                    let x = CGFloat(index % 3 - 1) * 76
                    let y = CGFloat(index / 3 - 1) * 83
                    enemy.node.position = CGPoint(
                        x: pilot.position.x + x,
                        y: pilot.position.y + y + 130)
                }
            }
            let marker = SKShapeNode(rectOf: CGSize(width: 8, height: 8))
            marker.name = "survivalQAIdentity"
            marker.fillColor = SKColor(red: 1, green: 0, blue: 1, alpha: 1)
            marker.strokeColor = .white
            marker.lineWidth = 1
            marker.zPosition = 65
            marker.position = CGPoint(x: size.width * 0.90,
                                      y: size.height * 0.60)
            hud.addChild(marker)
            pilotShieldUntil = combatTime + 120
            // Running combat and tracking camera: CI captures actual frames
            // and verifies changed images instead of a posed static menu.
            zoneBanner.text = "SWARM ASSAULT"
            zoneBanner.position = CGPoint(x: size.width / 2,
                                           y: size.height - 216)
            zoneBanner.fontSize = 13
            zoneBanner.alpha = 1
            phase = .playing
            arena.isPaused = false
            updateHUD()
        }
        // Real campaign equipment-defense fixtures: a damaged reactor and
        // a timed victory that opens the normal upright campaign portal.
        let defenseInProgress = ProcessInfo.processInfo.arguments.contains(
            "-captureEquipmentDefenseScreenshot")
        let defenseWon = ProcessInfo.processInfo.arguments.contains(
            "-captureEquipmentDefenseClearScreenshot")
        let defenseFailed = ProcessInfo.processInfo.arguments.contains(
            "-captureEquipmentDefenseFailureScreenshot")
        if defenseInProgress || defenseWon || defenseFailed {
            worldMapIndex = 0
            wave = 11
            gateUnlocked = true
            startWave()
            precondition(activeEncounter == .equipmentDefense &&
                         defenseDevice.parent === arena &&
                         defenseIntegrity == EquipmentDefenseRules.maximumIntegrity,
                         "Room 12 must load a real reactor protection objective")
            let base = reactorMovementPatch!.frame
            for direction in [CGPoint(x: 1, y: 0), CGPoint(x: -1, y: 0),
                              CGPoint(x: 0, y: 1), CGPoint(x: 0, y: -1)] {
                let start = CGPoint(x: base.midX + direction.x * 90,
                                    y: base.midY + direction.y * 90)
                let end = CGPoint(x: base.midX - direction.x * 90,
                                  y: base.midY - direction.y * 90)
                let stopped = resolvePilotMovement(from: start, to: end)
                precondition(distance(stopped, end) > 30 &&
                             !reactorMovementPatch!.contains(stopped, margin: 12),
                             "Pilot must not tunnel through any side of reactor base")
            }
            let savedPilot = pilot.position
            pilot.position = CGPoint(x: base.midX, y: base.maxY + 20)
            updateReactorOcclusion()
            precondition(defenseDevice.zPosition > pilot.zPosition &&
                         defenseDevice.alpha == 1 &&
                         pilot.zPosition + pilotHealthTrack.zPosition >
                            defenseDevice.zPosition + 1,
                         "Reactor must occlude a rear pilot without fading and preserve health visibility")
            pilot.position.y = base.minY - 20
            updateReactorOcclusion()
            precondition(defenseDevice.zPosition + 0.5 < pilot.zPosition &&
                         defenseDevice.alpha == 1,
                         "Front pilot must render over the entire reactor")
            let recovered = resolvePilotMovement(
                from: CGPoint(x: base.midX, y: base.midY), to: savedPilot)
            precondition(!reactorMovementPatch!.contains(recovered, margin: 12),
                         "Legacy overlapping saves must escape the reactor")
            pilot.position = savedPilot
            updateReactorOcclusion()
            for slot in 0..<4 {
                spawned += 1
                spawnEnemy(artReviewType: SurvivalEncounterRules.swarmType(
                    room: wave, slot: slot))
            }
            precondition(enemies.count == 4)
            precondition(enemies.allSatisfy {
                EquipmentDefenseRules.safeSpawn(
                    distanceFromReactor: distance($0.node.position, defenseDevice.position),
                    enemyRadius: $0.radius)
            }, "Enemy reinforcements must not materialize directly on the reactor")
            if defenseFailed {
                // Prior earned rewards survive the optional objective loss.
                awardRoomCoins(9)
                bankSalvage(2)
                _ = awardRoomXP(9)
                let healthBefore = health
                let salvageBefore = salvageBankedThisRun
                let coinsBefore = coins
                let xpBefore = progress.xp
                for _ in 0..<38 {
                    combatClock.advance(EquipmentDefenseRules.hitCooldown + 0.1,
                                        playing: true)
                    nextDefenseHitAt = combatTime
                    damageDefenseDevice()
                }
                precondition(phase == .gate && roomCleared && defenseIntegrity == 0 &&
                             !passageGate.isHidden && extractionPortal.isHidden &&
                             enemies.isEmpty && health == healthBefore &&
                             salvageBankedThisRun == salvageBefore &&
                             coins == coinsBefore + CampaignPacing.clearCoins(room: wave) &&
                             progress.xp == xpBefore + CampaignPacing.clearXP(room: wave),
                             "Lost reactor must open campaign exit without its Salvage bonus")
                precondition((defenseDevice.childNode(withName: "fieldReactorLabel")
                              as? SKLabelNode)?.text == "BONUS LOST",
                             "Failed defense must not masquerade as a secured reactor")
            } else if defenseWon {
                waveElapsed = SurvivalEncounterRules.duration(world: 0, room: wave)
                update(1_000)
                update(1_000.04)
                precondition(roomCleared && phase == .gate &&
                             !passageGate.isHidden && extractionPortal.isHidden &&
                             enemies.isEmpty && defenseIntegrity > 0,
                             "Protecting reactor until deadline must open standard portal")
            } else {
                combatClock.advance(2, playing: true)
                nextDefenseHitAt = combatTime
                enemies[0].node.position = CGPoint(
                    x: defenseDevice.position.x + 12,
                    y: defenseDevice.position.y + 9)
                pilotShieldUntil = combatTime + 120
                let before = defenseIntegrity
                update(1_000)
                update(1_000.04)
                precondition(phase == .playing &&
                             defenseIntegrity == before - EquipmentDefenseRules.hitDamage &&
                             !roomCleared && passageGate.isHidden,
                             "Live enemy contact must damage equipment, not complete room")
            }
            // Capture the previously unpictured overlap case as well as checking
            // it numerically: active defense shows rear occlusion, secured front.
            if !defenseFailed {
                pilot.position = CGPoint(x: base.midX + 20,
                    y: defenseInProgress ? base.maxY + 20 : base.minY - 28)
                updateReactorOcclusion()
            }
            // State-specific, screenshot-only identity. A stale survival or
            // prior defense screenshot must fail verification rather than
            // masquerade as another test's result.
            let identity = SKShapeNode(rectOf: CGSize(width: 12, height: 12))
            identity.name = defenseInProgress ? "defenseActiveIdentity" :
                (defenseWon ? "defenseSecuredIdentity" : "defenseFailedIdentity")
            identity.fillColor = defenseInProgress ? .red :
                (defenseWon ? .green : .blue)
            identity.strokeColor = .clear
            identity.position = CGPoint(x: size.width * 0.90,
                                        y: size.height * 0.60)
            identity.zPosition = 65
            hud.addChild(identity)
            updateArenaCamera(delta: 1)
            if worldMapIndex == 0 && !passageGate.isHidden {
                let reactorReviewPilot = pilot.position
                pilot.position = CGPoint(x: passageGate.position.x,y: passageGate.position.y-85)
                updateArenaCamera(delta: 1)
                let portalViewport = WorldOneFraming.viewport(size: size,
                    safeTop: self.view?.safeAreaInsets.top ?? 0,
                    safeBottom: self.view?.safeAreaInsets.bottom ?? 0)
                let approachTop = arena.convert(CGPoint(x: passageGate.position.x,
                    y: passageGate.position.y+128),to: self).y
                let approachFeet = arena.convert(CGPoint(x: pilot.position.x,
                    y: pilot.position.y-44),to: self).y
                precondition(passageGate.alpha == 1 && approachTop <= portalViewport.maxY+1 &&
                             approachFeet >= portalViewport.minY-1,
                             "Both reactor outcomes must expose an approachable portal below the HUD")
                pilot.position = reactorReviewPilot
                updateArenaCamera(delta: 1)
                let top = arena.convert(CGPoint(x: passageGate.position.x,
                    y: passageGate.position.y + 128), to: self).y
                precondition(passageGate.alpha == 0 || top <= WorldOneFraming.viewport(size: size,
                    safeTop: self.view?.safeAreaInsets.top ?? 0,
                    safeBottom: self.view?.safeAreaInsets.bottom ?? 0).maxY + 1,
                    "Reactor exit portal must not intersect the HUD")
            }
            arena.isPaused = true
            // SKScene.update runs even if arena actions are paused. Freeze this
            // QA-only frame after assertions so screenshots are deterministic.
            holdDefenseQAScreenshot = true
            updateHUD()
            if defenseWon || defenseFailed {
                precondition(survivalClock.isHidden && !warning.isHidden,
                             "Resolved defense must show one unobscured exit instruction")
            }
        }
        // Fixture exercises actual production entry and timer completion,
        // rather than a mock drawing of an extraction portal.
        if ProcessInfo.processInfo.arguments.contains(
            "-captureSurvivalExtractionScreenshot") {
            worldMapIndex = 0
            wave = 5
            gateUnlocked = true
            startWave()
            // Keep the central extraction orb in the actual screenshot,
            // not outside the camera view at the southern arena entrance.
            pilot.position = CGPoint(x: roomBounds.midX - 105,
                                     y: roomBounds.midY - 85)
            updateArenaCamera(delta: 1)
            precondition(activeEncounter == .survival && expandedArenaPreview,
                         "World 1 Room 6 must launch a playable timed arena")
            precondition(zoneScenery.childNode(withName: "worldOnePortalApproach") == nil,
                         "Survival scenery must not direct players toward an unused campaign gate")
            precondition(zoneScenery.childNode(withName: "build338World")?
                .childNode(withName: "unifiedGround") != nil,
                "Authored material cells must cover the moving survival camera")

            for index in 0..<5 {
                spawned += 1
                spawnEnemy(artReviewType: SurvivalEncounterRules.swarmType(
                    room: wave, slot: index))
            }
            let living = enemies.count
            waveElapsed = SurvivalEncounterRules.duration(
                world: worldMapIndex, room: wave)
            precondition(SurvivalEncounterRules.extractionCanOpen(
                world: worldMapIndex, room: wave, elapsed: waveElapsed,
                livingEnemies: living))
            completeWave()
            precondition(TerrainHazards.extractionApproachIsClear(
                         from: pilot.position, to: extractionPortal.position,
                         patches: roomHazards),
                         "Production portal must be reachable without crossing water")
            precondition(roomCleared && phase == .gate &&
                         enemies.count == living &&
                         !extractionPortal.isHidden && passageGate.isHidden &&
                         !SurvivalEncounterRules.canSpawn(
                             world: worldMapIndex, room: wave,
                             elapsed: waveElapsed, livingEnemies: enemies.count),
                         "Timed extraction must open with living enemies")
            // Regression for the previous peaceful-gate bug: the player can
            // still auto-fire to earn legitimate kill XP and coins, without
            // ever spawning another enemy once extraction is available.
            enemies[0].health = 1
            enemies[0].node.position = CGPoint(
                x: pilot.position.x + 45, y: pilot.position.y + 22)
            combatClock.advance(2, playing: true)
            lastShot = combatTime - 1
            let coinsBefore = coins
            let xpBefore = progress.xp
            let foeCountBefore = enemies.count
            update(1_000)
            update(1_000.03)
            precondition(enemies.count == foeCountBefore - 1 &&
                         coins > coinsBefore &&
                         (progress.xp != xpBefore || progress.pendingChoices > 0) &&
                         phase == .gate && !extractionPortal.isHidden &&
                         survivalSpawnPhaseFinished,
                         "Timed evacuation must allow earned kills, not new spawns")
            // Reject screenshots of the iOS home screen or a crashed process.
            // Tiny test-only identity pixel cluster is absent from shipped play.
            let identity = SKShapeNode(rectOf: CGSize(width: 8, height: 8))
            identity.fillColor = SKColor(red: 1, green: 0, blue: 1, alpha: 1)
            identity.strokeColor = .white
            identity.lineWidth = 1
            identity.zPosition = 65
            identity.position = CGPoint(x: size.width * 0.90,
                                        y: size.height * 0.60)
            hud.addChild(identity)
            arena.isPaused = true
        }
        // Scene-level end-to-end regression: walk into extraction with live
        // enemies present, then confirm that Room 7 uses a normal fixed camera
        // and none of the old survival UI/enemies follow the pilot.
        if ProcessInfo.processInfo.arguments.contains(
            "-captureSurvivalTransitionScreenshot") {
            worldMapIndex = 0
            wave = 5
            gateUnlocked = true
            startWave()
            precondition(activeEncounter == .survival)
            for index in 0..<4 {
                spawned += 1
                spawnEnemy(artReviewType: SurvivalEncounterRules.swarmType(
                    room: wave, slot: index))
            }
            waveElapsed = SurvivalEncounterRules.duration(
                world: worldMapIndex, room: wave)
            completeWave()
            precondition(phase == .gate && !extractionPortal.isHidden &&
                         enemies.count == 4,
                         "Extraction must stay open with four active enemies")
            pilot.position = extractionPortal.position
            update(1_000)
            let authoredCamera = WorldOneFraming.offset(
                pilot: worldOneLiveLayout!.cameraTarget(for: pilot.position),room: roomBounds,
                size: size,safeTop: self.view?.safeAreaInsets.top ?? 0,
                safeBottom: self.view?.safeAreaInsets.bottom ?? 0,horizontalMargin: 84)
            precondition(wave == 7 && activeEncounter == .tactical &&
                         phase == .playing && !expandedArenaPreview &&
                         distance(arena.position, authoredCamera) < 1 && enemies.isEmpty &&
                         zoneScenery.childNode(withName: "build338World/unifiedGround") != nil &&
                         arena.childNode(withName: "expandedArenaPreviewGround") == nil &&
                         extractionPortal.isHidden && passageGate.isHidden &&
                         zoneBanner.text != "EXTRACTION OPEN",
                         "Room 7 must reset camera, enemies and extraction UI")
            arena.isPaused = true
            phase = .levelUp
            updateHUD()
        }
        // Art review for Rooms 6-10: stage actual forest-overgrowth scenery
        // without changing combat balance or the launch state seen by players.
        // Capture both states of the live World 1 Guardian before art approval.
        let guardianBase = ProcessInfo.processInfo.arguments.contains(
            "-captureFrontierGuardianScreenshot")
        let guardianExposed = ProcessInfo.processInfo.arguments.contains(
            "-captureFrontierGuardianExposedScreenshot")
        let guardianResolved = ProcessInfo.processInfo.arguments.contains(
            "-captureFrontierGuardianResolvedScreenshot")
        if guardianBase || guardianExposed || guardianResolved {
            worldMapIndex = 0
            wave = worldWaveCount - 1
            gateUnlocked = true
            startWave()
            spawned = waveTarget
            spawnEnemy()
            // Wait until the spawn materialization would have finished in
            // live play. The old review froze 28%-opaque silhouettes before
            // the first active frame and falsely made all the art look ghostly.
            bossNode?.alpha = 1
            bossNode?.childNode(withName: "spawnWarning")?.removeFromParent()
            precondition(wave == worldWaveCount && enemies.count == 1 && bossNode != nil &&
                         bossNode?.alpha == 1 &&
                         enemies[0].health == selectedWorld.bossHealth &&
                         bossNode?.childNode(withName: "bossArt") != nil &&
                         bossNode?.childNode(withName: "guardianBossNameplate") != nil,
                         "World 1 boss must show enlarged illustrated Guardian and nameplate")
            if guardianExposed || guardianResolved {
                enemies[0].health = FrontierGuardianRules.armorBreakHealth(
                    maxHealth: enemies[0].maxHealth)
                updateFrontierGuardianPhase()
                precondition(guardianArmorBroken && lobs.count == 2 &&
                             enemies[0].health == enemies[0].maxHealth / 2 &&
                             guardianTransitionUntil > combatTime &&
                             lobs[0].marker.childNode(withName: "mortarCountdown") != nil &&
                             lobs[1].marker.childNode(withName: "mortarCountdown") != nil &&
                             hypot(lobs[0].target.x - lobs[1].target.x,
                                   lobs[0].target.y - lobs[1].target.y) >= 70,
                             "Guardian must warn in two distinct phase-two impact zones")
                if guardianResolved {
                    // QA proves the attacks resolve on the active combat clock,
                    // both indicators clean up, and a pilot who actually dodges
                    // avoids damage. This is a state transition, not a mock image.
                    let initialHealth = health
                    let safePoint = CGPoint(
                        x: roomBounds.minX + 42,
                        y: pilot.position.y)
                    precondition(lobs.allSatisfy {
                        hypot(safePoint.x - $0.target.x,
                              safePoint.y - $0.target.y) > $0.radius + 14
                    }, "The World 1 boss must leave a reachable dodge lane")
                    pilot.position = safePoint
                    combatClock.advance(
                        FrontierGuardianRules.transitionSeconds + 0.1,
                        playing: true)
                    updateHostileAttacks(delta: 0)
                    precondition(lobs.isEmpty && health == initialHealth &&
                                 guardianArmorBroken &&
                                 combatTime > guardianTransitionUntil,
                                 "Both warnings must resolve harmlessly after a dodge")
                    let vulnerableHealth = enemies[0].maxHealth / 2 - 8
                    enemies[0].health = vulnerableHealth
                    updateFrontierGuardianPhase()
                    precondition(enemies[0].health == vulnerableHealth,
                                 "The Guardian must be damageable after phase two")
                }
            } else {
                precondition(!guardianArmorBroken && lobs.isEmpty,
                             "New Guardian begins with intact armor")
            }
            let marker = SKShapeNode(rectOf: CGSize(width: 12, height: 12))
            marker.name = guardianResolved ? "guardianResolvedIdentity" :
                (guardianExposed ? "guardianExposedIdentity" :
                    "guardianArmoredIdentity")
            marker.fillColor = guardianResolved ? .green :
                (guardianExposed ? .yellow : .cyan)
            marker.strokeColor = .clear
            marker.position = CGPoint(x: size.width * 0.90, y: size.height * 0.60)
            marker.zPosition = 65
            hud.addChild(marker)
            arena.isPaused = true
            holdDefenseQAScreenshot = true
            updateHUD()
        }
        // World 1 flank warning and live arrival are separate genuine
        // simulator states, proving there is a pause before fast raiders.
        let flankWarningQA = ProcessInfo.processInfo.arguments.contains(
            "-captureFlankWarningScreenshot")
        let flankArrivalQA = ProcessInfo.processInfo.arguments.contains(
            "-captureFlankArrivalScreenshot")
        if flankWarningQA || flankArrivalQA {
            worldMapIndex = 0
            wave = 4
            gateUnlocked = true
            startWave()
            spawned = 3
            precondition(FlankSwarmRules.shouldWarn(
                world: worldMapIndex, room: wave, nextSlot: spawned + 1))
            scheduleFlankSwarm(count: 2)
            precondition(pendingFlankSwarm != nil &&
                         arena.childNode(withName: "flankSwarmWarning") != nil &&
                         arena.childNode(withName: "//flankIncomingArrow") != nil,
                         "Approaching raiders must display actual flank warnings")
            if flankArrivalQA {
                deployFlankSwarm()
                precondition(pendingFlankSwarm == nil &&
                             enemies.count == 2 &&
                             enemies.allSatisfy { $0.node.name == "flankRaider" },
                             "Two flank raiders must enter after the warning")
                for enemy in enemies {
                    enemy.node.alpha = 1
                    enemy.node.childNode(withName: "spawnWarning")?.removeFromParent()
                }
                arena.childNode(withName: "flankSwarmWarning")?.removeFromParent()
            }
            holdDefenseQAScreenshot = true
            arena.isPaused = true
            updateHUD()
        }
        // New real combat trait: an illustrated frozen raider and genuine
        // movement speed rule, not merely a mock preview card.
        if ProcessInfo.processInfo.arguments.contains("-captureFrostRoundsScreenshot") {
            worldMapIndex = 0
            wave = 7
            gateUnlocked = true
            lockedLoadout = AbilityLoadout(selected: ["frost"])
            frostLevel = 2
            startWave()
            spawned = waveTarget
            spawnEnemy(artReviewType: 2)
            guard let target = enemies.indices.first else {
                preconditionFailure("Frost QA raider missing")
            }
            enemies[target].node.position = CGPoint(
                x: roomBounds.midX + 48, y: roomBounds.midY + 75)
            applyFrost(to: target)
            enemies[target].node.alpha = 1
            enemies[target].node.childNode(withName: "spawnWarning")?.removeFromParent()
            precondition(lockedLoadout.contains("frost") &&
                         enemies[target].node.childNode(withName: "frostIndicator") != nil &&
                         (chilledUntil[ObjectIdentifier(enemies[target].node)] ?? 0) > combatTime &&
                         FrostRoundsRules.speedMultiplier(rank: frostLevel) < 1,
                         "Frost rounds must apply readable real slow debuff")
            holdDefenseQAScreenshot = true
            arena.isPaused = true
            updateHUD()
        }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-capturePilotDirectionsScreenshot") {
            worldMapIndex = 0
            wave = 0
            startWave()
            for name in CharacterMotion.pilotDirections {
                precondition(productionImage(named: "pilot_" + name) != nil,
                             "Missing directional pilot texture")
            }
            guard let art = pilot.childNode(withName: "pilotArt") as? SKSpriteNode,
                  let commander = CharacterAnimationCatalog.commander(selectedCommander) else {
                preconditionFailure("Pilot direction capture requires an animated commander")
            }
            pilotTraveling = false
            for direction in CharacterMotion.pilotDirections.indices {
                pilotHeading = CGFloat(direction) * .pi / 8
                pilotRenderedHeading = pilotHeading
                updatePilotPresentation(pose: CharacterMotion.pilot(
                    time: 0, moving: false, facing: 1, timeSinceShot: 2))
                precondition(WorldOneEnemyAnimation.character(on: art) == commander && !art.isHidden,
                             "Selected commander animation must be visible")
                guard let cue = pilot.childNode(withName: "pilotFacingCue") else {
                    preconditionFailure("Missing commander aiming cue")
                }
                let error = cue.zRotation - pilotHeading
                precondition(abs(atan2(sin(error), cos(error))) < 0.001,
                             "Commander aiming cue points away from requested heading")
                let sample = pilot.copy() as! SKShapeNode
                sample.position = CGPoint(
                    x: roomBounds.minX + roomBounds.width * CGFloat(direction % 4 + 1) / 5,
                    y: roomBounds.minY + roomBounds.height * CGFloat(direction / 4 + 1) / 5)
                arena.addChild(sample)
                let label = SKLabelNode(fontNamed: "AvenirNext-Bold")
                label.text = CharacterMotion.pilotDirections[direction].uppercased()
                label.fontSize = 12
                label.position = CGPoint(x: 0, y: -42)
                sample.addChild(label)
            }
            pilotTraveling = true
            pilotStridePhase = .pi * 1.25
            for sector in 0..<16 {
                pilotRenderedHeading = CGFloat(sector) * .pi / 8
                updatePilotPresentation(pose: CharacterMotion.pilot(
                    time: 1, moving: true, facing: 1, timeSinceShot: 2))
                let horizontal = cos(pilotRenderedHeading)
                if abs(horizontal) > 0.1 {
                    precondition(art.xScale * horizontal > 0,
                                 "Commander sprite faces away from movement")
                }
            }
            pilotTraveling = false
            pilot.isHidden = true
            let identity = SKShapeNode(rectOf: CGSize(width: 12, height: 12))
            identity.fillColor = .blue
            identity.strokeColor = .clear
            identity.position = CGPoint(x: size.width * 0.90, y: size.height * 0.60)
            identity.zPosition = 65
            hud.addChild(identity)
            holdDefenseQAScreenshot = true
            arena.isPaused = true
            updateHUD()
        }
        #endif
        // Real SpriteKit boss integration: stage the final room and
        // confirm each world's attack behavior, health and telegraphs.
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-captureBuild341LegacyFrontier") {
            captureBuild341LegacyFrontier()
        }
        if let capture = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-captureBuild341=") }) {
            captureBuild341(String(capture.dropFirst("-captureBuild341=".count)))
        }
        if let capture = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-captureBuild342Hazards=") }) {
            captureBuild342Hazards(String(capture.dropFirst("-captureBuild342Hazards=".count)))
        }
        if ProcessInfo.processInfo.arguments.contains("-captureBuild341StonebackLive") {
            prepareBuild341StonebackLive()
        }
        if let capture = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-captureBuild341Performance=") }) {
            let world = capture.hasSuffix("3") ? WorldCatalog.frostIndex : WorldCatalog.ironIndex
            prepareBuild341Performance(world: world)
        }
        if let capture = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-captureBuild341Faction=") }) {
            captureBuild341Faction(String(capture.dropFirst("-captureBuild341Faction=".count)))
        }
        if let review = worldTwoReview {
            worldMapIndex = WorldTwoCampaign.world
            wave = review - 1
            gateUnlocked = true
            startWave()
            spawned = waveTarget
            if review == 10 {
                precondition(WorldTwoCampaign.manifests.count == 8)
                for (name, manifest) in WorldTwoCampaign.manifests {
                    for (sequence, state) in manifest.states {
                        precondition(WorldOneEnemyAnimation.worldTwoFrames(enemy: name, sequence: sequence)?.count == state.frames.count,
                                     "Missing bundled World 2 frames: \(name)/\(sequence)")
                    }
                }
                print("[WORLD2] all eight manifests and frames loaded")
            }
            let role: Int? = review == 6 ? 4 : (review == 9 ? 5 : nil)
            spawnEnemy(artReviewType: role)
            let expected = role.flatMap { WorldTwoCampaign.regulars[$0] } ?? WorldTwoCampaign.bosses[review]
            precondition(enemies.count == 1 && enemies[0].worldTwoCharacter == expected &&
                         enemies[0].node.childNode(withName: "enemyArt") != nil)
            pilot.position = CGPoint(x: roomBounds.midX, y: roomBounds.minY + 48)
            if role != nil {
                enemies[0].node.position = CGPoint(x: roomBounds.midX, y: roomBounds.midY + 48)
            }
            pilotShieldUntil = combatTime + 60
            lastShot = combatTime + 60
            print("[WORLD2] room=\(wave) enemy=\(expected ?? "missing") target=\(waveTarget)")
            fflush(stdout)
        }
        #endif
        let bossCaptureFlags = [
            ("-captureRootLordScreenshot", 0), ("-captureToxicMatriarchScreenshot", 1),
            ("-captureWarforgeScreenshot", WorldCatalog.ironIndex),
            ("-captureFrostWraithScreenshot", WorldCatalog.frostIndex)
        ]
        if let (_, index) = bossCaptureFlags.first(where: { ProcessInfo.processInfo.arguments.contains($0.0) }) {
            worldMapIndex = index
            wave = worldWaveCount - 1
            gateUnlocked = true
            startWave()
            spawned = waveTarget
            spawnEnemy()
            bossNode?.alpha = 1
            bossNode?.childNode(withName: "spawnWarning")?.removeFromParent()
            bossNode?.position = CGPoint(x: roomBounds.midX, y: roomBounds.midY + 75)
            pilot.position = CGPoint(x: roomBounds.midX, y: roomBounds.midY - 100)
            precondition(enemies.count == 1 && wave == worldWaveCount &&
                         enemies[0].health == selectedWorld.bossHealth &&
                         bossNode?.childNode(withName: index == 0 ? "bossArt" : "enemyArt") != nil &&
                         zoneBanner.text == "BOSS: \(selectedWorld.boss)",
                         "Boss capture must use the production encounter and artwork")
            combatClock.advance(2.2, playing: true)
            if !updateWorldTwoAttack(at: 0) && !updateFrontierFactionAttack(at: 0) { updateRangedAttack(at: 0) }
            precondition(!lobs.isEmpty || enemies[0].shotTarget != nil,
                         "Every boss must present a real combat telegraph")
            arena.isPaused = true
            phase = .levelUp
            updateHUD()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureWorldExpansionScreenshot") {
            // Validate the first newly playable world with its actual water
            // patches, its entry route and a distinct world presentation.
            UserDefaults.standard.set(true, forKey: "frontierForestComplete")
            worldMapIndex = 1
            showReady()
            precondition(WorldCatalog.unlocked(1) && overlayButtons["start"] != nil,
                         "Clearing World 1 must unlock Flooded Outpost")
            precondition(enterSelectedWorld() && wave == 1 &&
                         lockedLoadout.selected.isEmpty &&
                         roomHazards.contains(where: { $0.kind == .acid }) &&
                         !roomHazards.contains(where: { $0.kind == .water }),
                         "World 2 must launch with acid and distinct terrain")
            arena.isPaused = true
            phase = .levelUp
            updateHUD()
            UserDefaults.standard.removeObject(forKey: "frontierForestComplete")
        }
        if ProcessInfo.processInfo.arguments.contains("-captureWorldTransitionScreenshot") {
            // CI-only completed World 2 -> World 3 route. The app must reset
            // run XP and equipment while retaining the unlocked destination.
            UserDefaults.standard.set(true, forKey: "frontierForestComplete")
            worldMapIndex = 1
            showReady()
            precondition(enterSelectedWorld() && wave == 1 &&
                         lockedLoadout.selected.isEmpty)
            // The integration route is deliberately fast-forwarded to the
            // reward screen; no artificial enemy kills or user-side rewards.
            progress = RunProgress()
            completeWorld()
            precondition(phase == .worldComplete &&
                         WorldCatalog.unlocked(2) &&
                         overlayButtons["next_world"] != nil &&
                         WorldCatalog.completed(1),
                         "Defeating World 2 must unlock a next-world button")
            advanceToNextWorld()
            precondition(worldMapIndex == WorldCatalog.frostIndex && wave == 1 &&
                         phase == .playing && selectedWorld.biome == 4 && lockedLoadout.selected.isEmpty &&
                         roomHazards.contains(where: { $0.kind == .water }) &&
                         !roomHazards.contains(where: { $0.kind == .acid }),
                         "Next world must enter Room 1 with fresh empty abilities")
            precondition(roomHazards.contains(where: { $0.kind == .water }),
                         "Frost Expanse must start with blocked ice channels")
            arena.isPaused = true
            phase = .levelUp
            updateHUD()
        }
        // Simulated active acid screenshot: exercise real phase-timed hazard
        // art and damage boundaries in the same World 3 room as the inactive
        // capture. This is a deterministic QA-only fixture, never a cheat or
        // tutorial bypass in regular gameplay.
        if ProcessInfo.processInfo.arguments.contains("-captureFourthWorldTransitionScreenshot") {
            for index in 0..<2 { _ = WorldCatalog.recordVictory(index, stars: 1) }
            worldMapIndex = WorldCatalog.frostIndex
            showReady()
            precondition(enterSelectedWorld())
            completeWorld()
            precondition(WorldCatalog.unlocked(3) && overlayButtons["next_world"] != nil)
            advanceToNextWorld()
            precondition(worldMapIndex == WorldCatalog.ironIndex && wave == 1 && phase == .playing &&
                         lockedLoadout.selected.isEmpty && selectedWorld.biome == 1,
                         "World 3 victory must enter the playable Iron Wastes")
            arena.isPaused = true
            phase = .levelUp
            updateHUD()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureAcidActiveScreenshot") {
            worldMapIndex = 1
            wave = 0
            gateUnlocked = true
            startWave()
            precondition(wave == 1 && phase == .playing &&
                         roomHazards.contains(where: { $0.kind == .acid }) &&
                         acidVisualNodes.count == 2,
                         "Toxic Crossing preview must render both acid pockets")
            waveElapsed = 2.5
            updateTerrainHazards()
            precondition(displayedAcidActive == true &&
                         (acidVisualNodes[0].childNode(
                            withName: "dimensionalLiquidActive")?.isHidden == false ||
                          acidVisualNodes[0].childNode(
                            withName: "illustratedTerrain") != nil ||
                          acidVisualNodes[0].childNode(
                            withName: "acidActiveVeins")?.isHidden == false) &&
                         TerrainHazards.acidTouches(
                            CGPoint(x: roomHazards[0].frame.midX,
                                    y: roomHazards[0].frame.midY),
                            patches: roomHazards, at: waveElapsed),
                         "Active acid must show its damaging-phase warning")
            arena.isPaused = true
            phase = .levelUp
            updateHUD()
        }
        // Deterministic real-game captures for reviewing each new biome.
        // These are the actual gameplay scenes, not concept mockups.
        // Real simulator captures for each approved World 1 landscape.
        // These exercise the same scene and authored-art lookup as gameplay.
        let worldOneCaptures: [(String, Int)] = [
            ("-captureWorldOneOutpostScreenshot", 1),
            ("-captureWorldOneSwampScreenshot", 6),
            ("-captureWorldOneCavesScreenshot", 12),
            ("-captureWorldOneBossScreenshot", WorldCatalog.roomCount(0)),
            // Revisit captures exercise alternate authored floor compositions,
            // not only the first appearance of each landscape.
            ("-captureWorldOneOutpostRevisitScreenshot", 7),
            ("-captureWorldOneSwampRevisitScreenshot", 17),
            ("-captureWorldOneCavesRevisitScreenshot", 12)
        ]
        if let selection = worldOneCaptures.first(where: {
            ProcessInfo.processInfo.arguments.contains($0.0)
        }) {
            worldMapIndex = 0
            wave = selection.1 - 1
            gateUnlocked = true
            startWave()
            if let layout = worldOneLiveLayout {
                if layout.kind == .passage {
                    pilot.position = CGPoint(x: roomBounds.midX, y: roomBounds.minY + 12*28)
                } else {
                    pilot.position = CGPoint(x: roomBounds.midX,
                        y: roomBounds.midY - (layout.kind == .defense ? 145 : 100))
                }
                updateArenaCamera(delta: 1)
            }
            // Hold an actual production room before combat can damage the
            // pilot or change rooms while simctl waits for the screenshot.
            for _ in 0..<min(3, waveTarget) {
                spawned += 1
                spawnEnemy()
            }
            for index in enemies.indices {
                enemies[index].node.alpha = 1
                enemies[index].node.childNode(withName: "spawnWarning")?.removeFromParent()
            }
            precondition(wave == selection.1 && worldMapIndex == 0)
            precondition(zoneScenery.childNode(withName: "build338World")?
                .childNode(withName: "unifiedGround") != nil,
                "Landscape review requires the unified World 1 renderer")
            if selection.1 == 1 && ProcessInfo.processInfo.arguments.contains("-captureBuild337CorridorExit") {
                for enemy in enemies { enemy.node.removeFromParent() }
                enemies.removeAll()
                spawned = waveTarget
                showZoneGate()
                pilot.position = CGPoint(x: roomBounds.midX, y: roomBounds.maxY - 140)
                updateArenaCamera(delta: 1)
            }
            if selection.0 == "-captureWorldOneSwampScreenshot" {
                precondition(activeEncounter == .survival)
            }
            if selection.0 == "-captureWorldOneCavesScreenshot" {
                precondition(activeEncounter == .equipmentDefense && defenseDevice.parent === arena)
                precondition(distance(pilot.position, defenseDevice.position) >= 95)
                let objective = worldOneLiveLayout!.objective!
                precondition(defenseDevice.position == CGPoint(
                    x: roomBounds.minX + objective.x, y: roomBounds.minY + objective.y))
            }
            // Seven distinct binary RGB identities reject a stale frame from
            // a different landscape, even when that frame looks like gameplay.
            let corridorExitReview = selection.1 == 1 &&
                ProcessInfo.processInfo.arguments.contains("-captureBuild337CorridorExit")
            let captureIndex = corridorExitReview ? 5 :
                worldOneCaptures.firstIndex(where: { $0.0 == selection.0 })! + 1
            let identity = SKShapeNode(rectOf: CGSize(width: 8, height: 8))
            identity.fillColor = SKColor(
                red: captureIndex & 1 != 0 ? 1 : 0,
                green: captureIndex & 2 != 0 ? 1 : 0,
                blue: captureIndex & 4 != 0 ? 1 : 0, alpha: 1)
            identity.strokeColor = .clear
            identity.position = CGPoint(x: size.width * 0.90, y: size.height * 0.60)
            identity.zPosition = 65
            hud.addChild(identity)
            holdDefenseQAScreenshot = true
            zoneBanner.removeAllActions()
            zoneBanner.alpha = 0
            controlsHint.removeAllActions()
            controlsHint.isHidden = true
            arena.isPaused = true
            updateHUD()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureToxicTerrainScreenshot") ||
           ProcessInfo.processInfo.arguments.contains("-captureIronTerrainScreenshot") ||
           ProcessInfo.processInfo.arguments.contains("-captureFrostTerrainScreenshot") {
            let arguments = ProcessInfo.processInfo.arguments
            worldMapIndex = arguments.contains("-captureToxicTerrainScreenshot") ? 1
                : (arguments.contains("-captureIronTerrainScreenshot") ? WorldCatalog.ironIndex : WorldCatalog.frostIndex)
            wave = 0
            gateUnlocked = true
            startWave()
            precondition(roomHazards.count == 3 &&
                         hazardScenery.children.count == 3,
                         "Biome screenshot must contain both pockets and rubble")
            // Keep the playable HUD visible without a level-up overlay.
            // Hide only temporary room-introduction labels so the screenshot
            // reveals the terrain and character at true gameplay scale.
            zoneBanner.removeAllActions()
            zoneBanner.alpha = 0
            controlsHint.removeAllActions()
            controlsHint.isHidden = true
            arena.isPaused = true
            updateHUD()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureTerrainHazardsScreenshot") {
            wave = 11
            gateUnlocked = true
            startWave()
            precondition(roomHazards.count == 3 &&
                         hazardScenery.children.count == 3 &&
                         TerrainHazards.blocksMovement(
                             CGPoint(x: roomHazards[0].frame.midX,
                                     y: roomHazards[0].frame.midY),
                             patches: roomHazards),
                         "Preview must render water, acid, and blocked terrain")
            // Stage the terrain without live enemy attacks in the screenshot.
            arena.isPaused = true
            phase = .levelUp
            updateHUD()
        }
        if ProcessInfo.processInfo.arguments.contains("-captureOvergrownScreenshot") {
            wave = 5
            gateUnlocked = true
            startWave()
            arena.isPaused = true
            phase = .levelUp
            updateHUD()
        }
        // Dedicated victory-screen fixture: render the real completion summary
        // without relying on a full campaign run.
        if ProcessInfo.processInfo.arguments.contains("-captureVictoryScreenshot") {
            showWorldCompleteSummary()
            precondition(phase == .worldComplete && arena.isHidden &&
                         hud.isHidden && settingsShortcut.isHidden,
                         "Victory screenshot must show the clean reward summary")
        }
        // CI-only room-clear screenshot: verify that combat hides the exit and
        // defeating the last foe exposes a readable ENTER gate.
        if ProcessInfo.processInfo.arguments.contains("-captureGateScreenshot") {
            startWave()
            spawned = waveTarget
            // Recreate a stale orb from a previous encounter to prove opening
            // the normal campaign exit forcibly hides the other structure.
            extractionPortal.isHidden = false
            showZoneGate()
            precondition(!passageGate.isHidden && extractionPortal.isHidden,
                         "Normal campaign exit must never coexist with survival orb")
            // Check the actual approved sprite, not the removed rectangular
            // frame or the invisible interaction path's proxy dimensions.
            guard let art = passageGate.childNode(withName: "approvedCampaignPortalArt") as? SKSpriteNode,
                  let texture = art.texture else {
                preconditionFailure("Campaign exit must render the bundled approved portal")
            }
            let sourceAspect = texture.size().width/texture.size().height
            precondition(abs(art.size.width/art.size.height-sourceAspect) < 0.001 &&
                         art.size.height >= 120 && abs(art.frame.minY) < 2 &&
                         passageGate.fillColor.cgColor.alpha == 0 &&
                         !passageGate.children.contains(where: { $0 is SKShapeNode }) &&
                         passageGate.childNode(withName: "portalRecessEnergy") != nil &&
                         (passageGate.childNode(withName: "exitPortalLabel") as? SKLabelNode)?.text == "ENTER",
                         "Campaign exit must preserve the grounded transparent ring, aspect and ENTER label")
            // Keep the exit fully visible for a stable visual regression frame.
            passageGate.removeAllActions()
            passageGate.alpha = 1
            passageGate.childNode(withName: "gateArrow")?.removeAllActions()
            // Exercise the real orbit updater after combat has stopped.
            roomCleared = true
            orbitLevel = 2
            rebuildOrbitingDefenses()
            updateOrbitingDefenses()
            let firstOrbPosition = orbitalNodes[0].position
            let savedClock = clock
            clock += 0.25
            pilot.position.x += 12
            updateOrbitingDefenses()
            precondition(distance(firstOrbPosition, orbitalNodes[0].position) > 10,
                         "Energy Orbit must keep moving at the peaceful portal")
            for orb in orbitalNodes {
                precondition(abs(distance(orb.position, pilot.position) - 82) < 0.1,
                             "Energy Orbit must follow the pilot at its wider radius")
            }
            clock = savedClock
            pilot.position.x -= 12
            updateOrbitingDefenses()
        }
        // CI-only motion review: run real combat and movement instead of
        // freezing an art-review frame. This never executes in normal play.
        if ProcessInfo.processInfo.arguments.contains("-captureGameplayFrames") {
            startWave()
        }
        if qaStationaryRun || qaMovingRun {
            // Fresh combat begins through the same production entry path.
            // QA is intentionally not allowed to skip room clears.
            qaReplay?.header()
            precondition(enterSelectedWorld(), "QA requires a fresh, ready pilot")
            print("[PHASE4 QA] profile=\(qaStationaryRun ? "stationary" : "moving") started world=\(worldMapIndex + 1)")
            fflush(stdout)
        }
        if previewPilotWalk {
            for facing in ["s", "n", "e", "w", "ne", "nw", "se", "sw"] {
                for frame in 0..<4 {
                    precondition(productionImage(named: "pilot_walk_\(facing)_\(frame)") != nil,
                                 "Walk review requires all authored frames")
                }
            }
            startWave()
            phase = .gate
            roomCleared = true
            passageGate.isHidden = true
            pilot.position = previewWalkStart
            let walkTarget = previewWalkTarget
            pilotHeading = atan2(walkTarget.y - pilot.position.y,
                                 walkTarget.x - pilot.position.x)
            pilotRenderedHeading = pilotHeading
            pilotAnimationTime = 0
            pilotStridePhase = 0
            let caption = SKLabelNode(fontNamed: "AvenirNext-Bold")
            let facingName: String
            if previewPilotWalkNW { facingName = "NORTHWEST" }
            else if previewPilotWalkSE { facingName = "SOUTHEAST" }
            else if previewPilotWalkSW { facingName = "SOUTHWEST" }
            else if previewPilotWalkNE { facingName = "NORTHEAST" }
            else if previewPilotWalkWest { facingName = "WEST" }
            else if previewPilotWalkEast { facingName = "EAST" }
            else if previewPilotWalkNorth { facingName = "NORTH" }
            else { facingName = "SOUTH" }
            caption.text = previewPilotLegRigSW ? "SOUTHWEST LEG RIG • SIMULATOR ONLY" : "\(facingName) WALK • SIMULATOR ONLY"
            caption.fontSize = 12
            caption.position = CGPoint(x: roomBounds.midX, y: roomBounds.minY + 30)
            caption.zPosition = 65
            hud.addChild(caption)
            let marker = SKShapeNode(rectOf: CGSize(width: 12, height: 12))
            marker.fillColor = .blue
            marker.strokeColor = .clear
            marker.position = CGPoint(x: size.width * 0.9, y: size.height * 0.6)
            marker.zPosition = 65
            hud.addChild(marker)
        }
        // CI-only ranged combat review: jump directly to the first room
        // featuring both shooters and lobbers. These enemies have extra
        // health only for observation; shipped combat stats are unchanged.
        if ProcessInfo.processInfo.arguments.contains("-captureRangedCombatFrames") {
            wave = 10
            gateUnlocked = true
            startWave()
            waveTarget = 3
            spawned = 3
            for (index, kind) in [4, 5, 4].enumerated() {
                spawnEnemy(artReviewType: kind)
                if let enemy = enemies.last {
                    enemy.node.position = CGPoint(
                        x: roomBounds.midX + CGFloat(index - 1) * roomBounds.width * 0.30,
                        y: roomBounds.midY + roomBounds.height * 0.20
                    )
                    enemies[enemies.count - 1].nextAttack = combatTime + 1.2
                }
            }
            updateHUD()
        }
        // CI-only level-up integration review: an actual heavy-enemy kill
        // crosses the XP threshold while two enemies remain alive. This
        // exercises kill rewards, pause/menu presentation, selection, and
        // return to live combat without modifying TestFlight progression.
        let qaLevelUp = ProcessInfo.processInfo.arguments.contains("-captureLevelUpScreenshot")
        let qaLevelUpResume = ProcessInfo.processInfo.arguments.contains("-captureLevelUpResumeScreenshot")
        if qaLevelUp || qaLevelUpResume {
            // Exercise genuine new-run draws with zero preselected skills,
            // not the old simulator-default 3-skill loadout (3/2 slots).
            lockedLoadout = AbilityLoadout()
            startWave()
            waveTarget = 3
            spawned = 3
            for (index, kind) in [3, 0, 1].enumerated() {
                spawnEnemy(artReviewType: kind)
                enemies[enemies.count - 1].node.position = CGPoint(
                    x: roomBounds.midX + CGFloat(index - 1) * roomBounds.width * 0.25,
                    y: roomBounds.midY + roomBounds.height * 0.20
                )
            }
            // Heavy units award ten XP; the six-point overflow must carry.
            let threshold = progress.nextLevelXP
            progress.earnXP(threshold - 4)
            enemies[0].health = 0
            removeDefeatedEnemies()
            precondition(progress.level == 2 && progress.xp == 6 &&
                         progress.pendingChoices == 1 && phase == .levelUp,
                         "A combat kill must immediately pause for a level-up")
            // Check the actual card rectangles before selecting. This uses
            // the same hit-test and action route as a user's screen touch.
            for choice in levelChoices {
                guard let rect = overlayButtons[choice] else {
                    preconditionFailure("Missing visible level-up card hitbox")
                }
                precondition(levelChoice(at: CGPoint(x: rect.midX, y: rect.midY)) == choice,
                             "Tap must resolve to its visible card")
            }
            precondition(levelChoice(at: CGPoint(x: 0, y: 200)) == nil,
                         "Empty overlay space must not select an upgrade")
            let choicesBeforeReveal = levelChoices
            let pendingBeforeReveal = progress.pendingChoices
            finishAbilityReveal()
            precondition(!abilityRevealActive && levelChoices == choicesBeforeReveal &&
                         progress.pendingChoices == pendingBeforeReveal && phase == .levelUp,
                         "Skipping reveal must not reroll, select, spend XP or resume combat")
            for card in overlay.children where card.name == "upgradeModuleCard" {
                precondition(card.alpha == 1 && card.action(forKey: "cardReveal") == nil,
                             "Skipping must leave all three cards visible and settled")
                guard let reel = card.childNode(withName: "abilityArtworkWindow/abilityArtworkReel") else {
                    preconditionFailure("Every reward needs its production artwork reel")
                }
                precondition(reel.position.y == 0 && reel.action(forKey: "artworkScroll") == nil &&
                             reel.childNode(withName: "reelEcho") == nil,
                             "Skip must settle artwork and remove transient reel content")
            }
            if qaLevelUpResume {
                precondition(!levelChoices.isEmpty, "No level-up choices offered")
                let choice = levelChoices[0]
                guard let rect = overlayButtons[choice] else {
                    preconditionFailure("Selected card has no hitbox")
                }
                precondition(activateLevelUp(at: CGPoint(x: rect.midX, y: rect.midY)),
                             "On-screen upgrade card must be tappable")
                precondition(phase == .playing && progress.pendingChoices == 0,
                             "Upgrade choice must resume combat exactly once")
            }
        }
        // CI-only launch flag: capture real combat rather than the world-map menu.
        if ProcessInfo.processInfo.arguments.contains("-captureCombatScreenshot") ||
           ProcessInfo.processInfo.arguments.contains("-captureCombatFeedbackScreenshot") ||
           ProcessInfo.processInfo.arguments.contains("-captureTacticalFXScreenshot") {
            startWave()
            // The six posed QA enemies comprise the whole displayed test room.
            waveTarget = 6
            spawned = 6
            // CI art review: hold a real room with living enemies on screen.
            // This launch-only mode does not affect normal play or TestFlight.
            for (index, kind) in [1, 2, 3, 0, 4, 5].enumerated() {
                spawnEnemy(artReviewType: kind)
                // Three enemies per row: melee threats above and the
                // ordinary grunt plus ranged threats below.
                if let enemy = enemies.last {
                    let column = index % 3
                    let row = index / 3
                    enemy.node.position = CGPoint(
                        x: roomBounds.midX + CGFloat(column - 1) * roomBounds.width * 0.28,
                        y: roomBounds.midY + roomBounds.height * (row == 0 ? 0.23 : 0.01)
                    )
                }
            }
            if ProcessInfo.processInfo.arguments.contains("-captureCombatFeedbackScreenshot"),
               let first = enemies.first {
                EnemyCombatFeedback.hit(first.node, from: pilot.position)
                EnemyCombatFeedback.impact(in: arena, at: first.node.position,
                                           color: .systemYellow, destroyed: true)
                EnemyCombatFeedback.defeat(in: arena, enemy: first.node,
                                           radius: first.radius,
                                           role: first.behavior, isBoss: false)
                precondition(arena.children.contains(where: {
                    $0.name == "enemyDefeatEcho"
                }), "Visual QA requires illustrated enemy destruction")
            }
            if ProcessInfo.processInfo.arguments.contains("-captureTacticalFXScreenshot"),
               enemies.count >= 3 {
                let point = enemies[0].node.position
                CombatVisuals.explosiveBurst(in: arena, at: point,
                                             rank: 3, burning: true)
                CombatVisuals.markBurning(enemies[0].node, radius: enemies[0].radius)
                CombatVisuals.chainArc(in: arena, from: point,
                                       to: enemies[1].node.position, rank: 3)
                precondition(arena.childNode(withName: "explosiveBurst") != nil &&
                             arena.childNode(withName: "chainLightningCore") != nil &&
                             enemies[0].node.childNode(withName: "burnIndicator") != nil,
                             "Tactical effects must be distinctive and visible")
            }
            // Spawns normally fade in from 28% opacity. For a frozen art-review
            // frame, reveal the finished sprites and hide their warning rings.
            for enemy in enemies {
                enemy.node.removeAllActions()
                enemy.node.alpha = 1
                enemy.node.childNode(withName: "spawnWarning")?.isHidden = true
            }
            arena.isPaused = true
            // Freeze the entire QA scene: gameplay update must not clear the
            // room after these deliberately staged enemies are installed.
            phase = .levelUp
            updateHUD()
        }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-captureGateScreenshot") {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-cameraReviewEntry") || args.contains("-cameraReviewMotion") {
                pilot.position = entryPoint
            } else if args.contains("-cameraReviewMiddle") {
                pilot.position = CGPoint(x: roomBounds.midX, y: roomBounds.midY)
            } else {
                pilot.position = CGPoint(x: roomBounds.midX, y: roomBounds.maxY - 65)
            }
            updateArenaCamera(delta: 1)
            precondition(hud.parent === self && pilot.parent === arena,
                         "Camera must move world content independently of HUD")
            let screenPoint = arena.convert(pilot.position, to: self)
            let roundTrip = arena.convert(screenPoint, from: self)
            precondition(distance(roundTrip, pilot.position) < 0.01,
                         "Camera world/screen conversion must preserve targeting")
            let portalTop = arena.convert(CGPoint(x: passageGate.position.x,
                y: passageGate.position.y + 128), to: self).y
            let safeViewport = WorldOneFraming.viewport(size: size,
                safeTop: self.view?.safeAreaInsets.top ?? 0, safeBottom: self.view?.safeAreaInsets.bottom ?? 0)
            precondition(passageGate.alpha == 0 || portalTop <= safeViewport.maxY + 1,
                         "Build 335 portal artwork must stay below HUD in entry, middle and exit framing")
            print("[CAMERA REVIEW] pilot=\(pilot.position) offset=\(arena.position) gate=\(passageGate.position)")
        }
        #endif
        #if targetEnvironment(simulator)
        // Added after every fixture finishes setup. Root ownership keeps the
        // identity visible when victory deliberately hides the HUD and arena.
        let reviewFlags = ["-captureGateScreenshot", "-captureLevelUpScreenshot",
            "-captureEquipmentDefenseScreenshot", "-captureVictoryScreenshot",
            "-captureCombatScreenshot", "-captureEquipmentDefenseClearScreenshot",
            "-captureEquipmentDefenseFailureScreenshot"]
        if let index = reviewFlags.firstIndex(where: { ProcessInfo.processInfo.arguments.contains($0) }) {
            let code = index + 1
            let marker = SKShapeNode(rectOf: CGSize(width: 8, height: 8))
            marker.name = "focusedReviewIdentity"
            marker.fillColor = SKColor(red: code & 1 != 0 ? 1 : 0,
                green: code & 2 != 0 ? 1 : 0, blue: code & 4 != 0 ? 1 : 0, alpha: 1)
            marker.strokeColor = .clear
            marker.position = CGPoint(x: size.width * 0.94, y: size.height * 0.46)
            marker.zPosition = 999
            addChild(marker)
            print("[FOCUSED REVIEW] ready code=\(code) flag=\(reviewFlags[index])")
            fflush(stdout)
        }
        if ProcessInfo.processInfo.arguments.contains("-cameraReviewMotion") {
            let marker = SKShapeNode(rectOf: CGSize(width: 8,height: 8))
            marker.name = "cameraTraversalProgress"
            marker.fillColor = .red
            marker.strokeColor = .clear
            marker.position = CGPoint(x: size.width*0.90,y: size.height*0.46)
            marker.zPosition = 999
            addChild(marker)
        }
        for flag in ["-captureEquipmentDefenseClearScreenshot", "-captureEquipmentDefenseFailureScreenshot", "-captureSurvivalTransitionScreenshot",
                     "-captureExpandedArenaCenterScreenshot"] where ProcessInfo.processInfo.arguments.contains(flag) {
            print("[BUILD338 FIXTURE READY] flag=\(flag)")
            fflush(stdout)
        }
        #endif
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-captureBuild339Animation") { captureBuild339Animation() }
        #endif
    }

    var onFirstFrame: (() -> Void)?
    #if DEBUG
    private var build339FreezeRequested: Int?
    private var checkedBrandHome = false
    #endif

    override func didFinishUpdate() {
        if let onFirstFrame {
            self.onFirstFrame = nil
            onFirstFrame()
        }
        #if DEBUG
        if !checkedBrandHome && ProcessInfo.processInfo.arguments.contains("-captureBrandHome") {
            checkedBrandHome = true
            validateHubNavigation()
            guard let logo = overlay.childNode(withName: "homeBrandLogo") as? SKSpriteNode,
                  let texture = logo.texture, let view, let island = overlay.childNode(withName: "worldDiorama") else {
                preconditionFailure("Expected the branded world selection screen")
            }
            let topLeft = overlay.convert(CGPoint(x: logo.frame.minX, y: logo.frame.maxY), to: self)
            let settingsHit = CGRect(x: settingsShortcut.position.x - 24, y: settingsShortcut.position.y - 24,
                                     width: 48, height: 48)
            let origin = overlay.convert(logo.frame.origin, to: self)
            let logoFrame = CGRect(origin: origin, size: logo.frame.size)
            let viewport = homeViewportScale
            let displayedAspect = logoFrame.width * viewport.width / (logoFrame.height * viewport.height)
            let assetAspect = texture.size().width / texture.size().height
            precondition(abs(displayedAspect - assetAspect) < 0.01 &&
                         (size.height - topLeft.y) * viewport.height >= view.safeAreaInsets.top &&
                         topLeft.x * viewport.width >= view.safeAreaInsets.left && !logoFrame.intersects(settingsHit) &&
                         !logo.frame.intersects(island.calculateAccumulatedFrame()) &&
                         overlayButtons.values.allSatisfy { !$0.intersects(logo.frame) })
            print("[BRAND HOME] scene=\(size) viewport=\(view.bounds.size) safe=\(view.safeAreaInsets) logo=\(logoFrame) aspect=\(displayedAspect)")
            fflush(stdout)
        }
        guard let index = build339FreezeRequested else { return }
        build339FreezeRequested = nil
        // Freeze after child actions have advanced, not from a parent action
        // that can pause them before their current-frame evaluation.
        arena.isPaused = true
        for visual in arena.children where visual.name == "enemyDefeatVisual" {
            if let sprite = visual as? SKSpriteNode {
                print("[BUILD339 DEFEAT] character=\(WorldOneEnemyAnimation.character(on: sprite) ?? "unknown") alpha=\(sprite.alpha)")
            }
        }
        print("[BUILD339 READY] index=\(index) commander=\(selectedCommander)")
        fflush(stdout)
        #endif
    }

    #if DEBUG
    private func captureBuild339Animation() {
        let args = ProcessInfo.processInfo.arguments
        func value(_ key: String) -> String? {
            guard let index=args.firstIndex(of: key), index+1<args.count else { return nil }
            return args[index+1]
        }
        guard let raw=value("-qa339Index"), let index=Int(raw), (0...8).contains(index) else {
            preconditionFailure("Invalid Build339 capture index")
        }
        let motions: [EnemyAnimationRules.Motion] = [.idle,.move,.attack,.hit,.idle,.move,.attack,.hit,.defeat]
        let motion = motions[index]
        let replacementReview = args.contains("-qa339Replacements")
        // Validate real UIKit/ImageIO resource loading, all clean sequences,
        // both Barkguard variants and every declared source quarantine.
        for p in (index == 0 || (replacementReview && index == 4) ? CharacterAnimationCatalog.profiles : []) {
            for state in EnemyAnimationRules.Motion.allCases {
                for variant in 0..<(p.name == "barkguard" && state == .attack ? 2 : 1) {
                    let frames=WorldOneEnemyAnimation.textures(enemy:p.name,motion:state,variant:variant)
                    if p.quarantine.contains(p.sequence(state,variant:variant)) &&
                        !(args.contains("-qa339SporecasterReview") && p.name == "sporecaster") {
                        precondition(frames == nil)
                    }
                    else { precondition(frames?.count == p.frameNames(state,variant:variant).count,
                        "Actual bundle animation unavailable: \(p.name).\(state)") }
                }
            }
        }
        UserDefaults.standard.set(index<4 ? index : 0,forKey:"ozSelectedCommander")
        health=maximumHealth // Diagnostic fixture starts fresh for this identity.
        layout() // Rebuild the real HUD for the equipped fixture identity.
        worldMapIndex=0; wave=2; gateUnlocked=true; startWave()
        phase = .levelUp; clearOverlay(); overlayBackdrop.isHidden=true; arena.isPaused=false
        pilot.position=entryPoint; updateArenaCamera(delta:1)
        let hero=pilot.childNode(withName:"pilotArt") as! SKSpriteNode
        _ = WorldOneEnemyAnimation.install(on:hero,facingLeft:false,
            character:CharacterAnimationCatalog.commander(selectedCommander)!)
        if index<4 {
            if motion != .idle { WorldOneEnemyAnimation.play(motion,enemy:CharacterAnimationCatalog.commander(index)!,on:hero) }
            for type in [0,2] { spawned += 1; spawnEnemy(artReviewType:type) }
        } else {
            for type in (replacementReview ? [4,5] : Array(0...5)) { spawned += 1; spawnEnemy(artReviewType:type) }
        }
        for (slot,enemy) in enemies.enumerated() {
            enemy.node.removeAllActions();enemy.node.alpha=1;enemy.node.childNode(withName:"spawnWarning")?.removeFromParent()
            enemy.healthBar.isHidden=false
            enemy.node.childNode(withName:"enemyHealthTrack")?.isHidden=false
            let col=slot%2;let row=slot/2
            enemy.node.position=CGPoint(x:roomBounds.midX+(col==0 ? -100:100),y:roomBounds.minY+240+CGFloat(row)*150)
            if replacementReview {
                let caption=SKLabelNode(fontNamed:"AvenirNext-Heavy")
                caption.text=enemy.behavior == 4 ? "SPORECASTER" : "ROTBOMBER"
                caption.fontSize=9;caption.fontColor = .cyan;caption.position.y = -38
                enemy.node.addChild(caption)
            }
            if index>=4, let art=enemy.node.childNode(withName:"enemyArt") as? SKSpriteNode,
               let name=WorldOneEnemyAnimation.character(on:art) {
                if motion == .defeat {
                    _ = WorldOneEnemyAnimation.defeatCopy(of:art,at:enemy.node.position,in:arena,depth:6)
                    enemy.node.isHidden=true
                } else if motion != .idle { WorldOneEnemyAnimation.play(motion,enemy:name,on:art) }
            }
        }
        let label=SKLabelNode(fontNamed:"AvenirNext-Heavy");label.text="BUILD 339: \(index) \(motion.rawValue)"
        label.fontSize=10;label.fontColor = .cyan;label.position=CGPoint(x:size.width/2,y:45);label.zPosition=999;addChild(label)
        for (x,bits) in [(CGFloat(0.94),index+1),(CGFloat(0.90),(index+1)>>3)] {
            let marker=SKShapeNode(rectOf:CGSize(width:8,height:8));marker.strokeColor = .clear
            marker.fillColor=SKColor(red:bits&1 != 0 ? 1:0,green:bits&2 != 0 ? 1:0,blue:bits&4 != 0 ? 1:0,alpha:1)
            marker.position=CGPoint(x:size.width*x,y:size.height*0.46);marker.zPosition=1000;addChild(marker)
        }
        run(.sequence([.wait(forDuration:motion == .hit ? 0.14:0.24),.run { [weak self] in
            self?.build339FreezeRequested=index
        }]))
    }
    #endif

    /// The floor travels with the camera: a static screen backdrop would
    /// otherwise appear disconnected from moving terrain and enemies.
    private func installArenaPreviewGround() {
        arena.childNode(withName: "expandedArenaPreviewGround")?.removeFromParent()
        // Render well beyond the movement boundary: otherwise the lower
        // edge creates a conspicuous straight green stripe on an iPhone.
        // Gameplay collision still uses roomBounds, not this visual rect.
        let floor = SKShapeNode(
            rect: roomBounds.insetBy(dx: -size.width, dy: -size.height))
        floor.name = "expandedArenaPreviewGround"
        floor.fillColor = SKColor(red: 0.12, green: 0.22, blue: 0.19, alpha: 1)
        floor.strokeColor = .clear
        floor.lineWidth = 0
        floor.zPosition = -8
        // Large, irregular material patches establish scale without the
        // left-to-right grid lines that previously looked artificial.
        for index in 0..<54 {
            let x = roomBounds.minX + 35 +
                CGFloat((index * 137 + 47) % max(1, Int(roomBounds.width - 70)))
            let y = roomBounds.minY + 35 +
                CGFloat((index * 89 + 61) % max(1, Int(roomBounds.height - 70)))
            let stone = SKShapeNode(ellipseOf: CGSize(
                width: CGFloat(9 + index % 5 * 6),
                height: CGFloat(3 + index % 4 * 3)))
            stone.position = CGPoint(x: x, y: y)
            stone.zRotation = CGFloat(index % 6) * 0.22
            stone.fillColor = index.isMultiple(of: 3)
                ? SKColor(red: 0.43, green: 0.50, blue: 0.40, alpha: 0.22)
                : SKColor(red: 0.07, green: 0.15, blue: 0.13, alpha: 0.29)
            stone.strokeColor = .clear
            floor.addChild(stone)
        }
        // Distinctive landmarks make camera movement apparent and help
        // orient the player across the wider battlefield. Decorative only:
        // these do not create unimplemented collision barriers.
        // Three open survival compositions, selected deterministically per
        // world and wave. Landmarks remain decorative and close to the edge:
        // none can obstruct movement or create invisible collision.
        let survivalLayout = (max(0, wave - 1) + selectedWorld.id) % 3
        let landmarkPositions: [(CGFloat, CGFloat)]
        switch survivalLayout {
        case 0: // Ruined perimeter: asymmetric corners.
            landmarkPositions = [(0.11, 0.24), (0.88, 0.34),
                                 (0.18, 0.75), (0.84, 0.86)]
        case 1: // Staggered edges: alternate approaches remain open.
            landmarkPositions = [(0.14, 0.16), (0.83, 0.48),
                                 (0.12, 0.65), (0.87, 0.91)]
        default: // Open clearing: landmarks grouped near far corners.
            landmarkPositions = [(0.10, 0.13), (0.89, 0.16),
                                 (0.11, 0.87), (0.90, 0.89)]
        }
        for index in landmarkPositions.indices {
            let x = roomBounds.minX + roomBounds.width * landmarkPositions[index].0
            let y = roomBounds.minY + roomBounds.height * landmarkPositions[index].1
            let shadow = SKShapeNode(ellipseOf: CGSize(width: 90, height: 30))
            shadow.position = CGPoint(x: x + 5, y: y - 11)
            shadow.fillColor = SKColor.black.withAlphaComponent(0.27)
            shadow.strokeColor = .clear
            floor.addChild(shadow)

            // Edge landmarks are scenery, not collision. Alternate silhouettes
            // by layout so successive survival rooms do not repeat identical
            // industrial pads. Keep the entire central combat lane unobstructed.
            let variant = (index + survivalLayout) % 3
            if variant == 0 {
                let pad = SKShapeNode(rectOf: CGSize(width: 73, height: 34),
                                      cornerRadius: 6)
                pad.position = CGPoint(x: x, y: y)
                pad.zRotation = index.isMultiple(of: 2) ? 0.10 : -0.16
                pad.fillColor = SKColor(red: 0.21, green: 0.28,
                                        blue: 0.25, alpha: 0.9)
                pad.strokeColor = SKColor(red: 0.38, green: 0.47,
                                          blue: 0.39, alpha: 0.8)
                pad.lineWidth = 2
                floor.addChild(pad)
                for stripe in [-1, 1] {
                    let rail = SKShapeNode(rectOf: CGSize(width: 8, height: 28),
                                           cornerRadius: 2)
                    rail.position.x = CGFloat(stripe) * 25
                    rail.fillColor = SKColor(red: 0.31, green: 0.38,
                                             blue: 0.34, alpha: 1)
                    rail.strokeColor = .clear
                    pad.addChild(rail)
                }
                let signal = SKShapeNode(circleOfRadius: 4)
                signal.position = CGPoint(x: 0, y: 10)
                signal.fillColor = .systemOrange
                signal.strokeColor = .clear
                signal.glowWidth = 2
                pad.addChild(signal)
            } else if variant == 1 {
                // Broken flagstones suggest an old crossing without drawing a
                // literal navigation arrow or imposing an invisible barrier.
                for slabIndex in 0..<3 {
                    let slab = SKShapeNode(rectOf: CGSize(
                        width: CGFloat(24 + slabIndex * 4), height: CGFloat(13 + slabIndex % 2 * 5)),
                        cornerRadius: 3)
                    slab.position = CGPoint(x: x + CGFloat(slabIndex - 1) * 22,
                                            y: y + CGFloat((slabIndex * 7) % 13 - 6))
                    slab.zRotation = CGFloat(slabIndex - 1) * 0.19
                    slab.fillColor = SKColor(red: 0.34, green: 0.39,
                                             blue: 0.31, alpha: 0.82)
                    slab.strokeColor = SKColor(red: 0.13, green: 0.20,
                                               blue: 0.17, alpha: 0.65)
                    slab.lineWidth = 1.2
                    floor.addChild(slab)
                }
            } else {
                // Low, irregular mossy ground cover softens the industrial
                // repetition; these patches never affect movement.
                for tuftIndex in 0..<4 {
                    let tuft = SKShapeNode(ellipseOf: CGSize(
                        width: CGFloat(17 + tuftIndex % 2 * 13),
                        height: CGFloat(8 + tuftIndex % 3 * 4)))
                    tuft.position = CGPoint(x: x + CGFloat(tuftIndex - 2) * 16,
                                            y: y + CGFloat((tuftIndex * 11) % 19 - 9))
                    tuft.zRotation = CGFloat(tuftIndex) * 0.27
                    tuft.fillColor = SKColor(red: 0.22, green: 0.36,
                                             blue: 0.23, alpha: 0.65)
                    tuft.strokeColor = .clear
                    floor.addChild(tuft)
                }
            }
        }
        arena.addChild(floor)
    }

    /// Fixed authored tactical framing reveals nonwalkable exterior art.
    /// No room coordinates, touch direction, collision or spawn rules change.
    private var authoredTacticalFraming: (scale: CGFloat, offset: CGPoint) {
        let zoom = min(0.85, WorldOneFraming.scale(size: size,
            safeTop: view?.safeAreaInsets.top ?? 0,
            safeBottom: view?.safeAreaInsets.bottom ?? 0))
        let center = CGPoint(x: roomBounds.midX, y: roomBounds.midY)
        return (zoom, CGPoint(x: center.x*(1-zoom), y: center.y*(1-zoom)))
    }

    private var hasAuthoredTacticalScenery: Bool {
        guard wave > 0, !expandedArenaPreview, worldMapIndex != 0 else { return false }
        return zoneScenery.childNode(withName: "authoredToxicWorld") != nil ||
            zoneScenery.childNode(withName: "authoredFrostWorld") != nil ||
            zoneScenery.childNode(withName: "authoredIronWorld") != nil
    }

    private func updateArenaCamera(delta: TimeInterval) {
        let target: CGPoint
        if worldMapIndex == 0 && wave > 0 {
            let safeTop = view?.safeAreaInsets.top ?? 0
            let safeBottom = view?.safeAreaInsets.bottom ?? 0
            arena.setScale(WorldOneFraming.scale(size: size, safeTop: safeTop, safeBottom: safeBottom))
            let cameraTarget = worldOneLiveLayout?.cameraTarget(for: pilot.position) ?? pilot.position
            target = WorldOneFraming.offset(pilot: cameraTarget, room: roomBounds,
                size: size, safeTop: safeTop, safeBottom: safeBottom, horizontalMargin: 84)
        } else if expandedArenaPreview {
            arena.setScale(1)
            target = ArenaLayout.offset(for: pilot.position, viewportSize: size)
        } else if hasAuthoredTacticalScenery {
            let framing = authoredTacticalFraming
            arena.setScale(framing.scale)
            target = framing.offset
        } else {
            arena.setScale(1)
            target = .zero
        }
        arena.position = ArenaLayout.follow(
            current: arena.position, target: target, frameDelta: delta)
        // A cleared World 1 room can reveal its far-wall exit while the
        // camera still follows the pilot near the reactor. Keep the entire
        // portal artwork below the fixed HUD without changing its world-space
        // position or collision target. Clamp immediately so QA screenshots
        // and the first visible gate frame use the same safe framing.
        if worldMapIndex == 0 && wave > 0 && !passageGate.isHidden {
            let safeViewport = WorldOneFraming.viewport(
                size: size, safeTop: view?.safeAreaInsets.top ?? 0,
                safeBottom: view?.safeAreaInsets.bottom ?? 0)
            let presentation = WorldOnePortalFraming.make(pilot: pilot.position,
                gate: passageGate.position, viewport: safeViewport,
                scale: arena.yScale, offset: arena.position)
            arena.position = presentation.offset
            passageGate.alpha = presentation.visible ? 1 : 0
        }
    }

    override func didChangeSize(_ oldSize: CGSize) { layout() }

    private func layout() {
        if arena.parent != nil { BattlefieldArt.install(in: self, behind: arena, includeForest: worldMapIndex != 0) }
        passageGate.position = authoredGatePosition
        if !zoneScenery.children.isEmpty { updateZoneScenery(zoneIndex) }
        // World 1 shoulders have no separate hazard drawing now. Their
        // collision patches must still follow a resized room's new origin.
        if (worldMapIndex == 0 && wave > 0) || !hazardScenery.children.isEmpty { rebuildTerrainHazards() }
        if wave == 0 && phase == .ready { pilot.position = entryPoint }
        updateArenaCamera(delta: 1)
        // One utility row and a slim progress row, below the device safe area.
        let top = size.height - max(16, view?.safeAreaInsets.top ?? 0) - 8
        hudPanel.path = nil
        hud.childNode(withName: "combatChrome")?.removeFromParent()
        let chrome = SKNode()
        chrome.name = "combatChrome"
        chrome.zPosition = -1
        hud.addChild(chrome)
        // Portrait, world-route, and coin wallet share one deliberate visual grid.
        let leftX: CGFloat = 8
        let leftWidth: CGFloat = 136
        let rightWidth: CGFloat = 78
        let rightX = size.width - rightWidth - 8
        let centerLeft = leftX + leftWidth + 5
        let centerWidth = max(60, rightX - centerLeft - 5)
        let centerX = centerLeft + centerWidth / 2
        // No three competing frames: the portrait, route and wallet float over
        // the arena with only a subtle translucent backing behind the portrait.
        let portraitBacking = SKShapeNode(rect: CGRect(x: leftX, y: top - 66,
            width: leftWidth, height: 58), cornerRadius: 16)
        portraitBacking.path = CGPath(roundedRect: CGRect(x: 4, y: top - 68,
            width: size.width - 8, height: 62), cornerWidth: 20, cornerHeight: 20, transform: nil)
        portraitBacking.fillColor = SKColor(red: 0.025, green: 0.065, blue: 0.11, alpha: 0.66)
        portraitBacking.strokeColor = .clear
        chrome.addChild(portraitBacking)
        let routeBacking = SKShapeNode(rect: CGRect(x: centerLeft - 2, y: top - 65, width: centerWidth + 4, height: 56), cornerRadius: 15)
        routeBacking.fillColor = .clear
        routeBacking.strokeColor = .clear
        chrome.addChild(routeBacking)
        let portrait = SKShapeNode(circleOfRadius: 22)
        portrait.position = CGPoint(x: leftX + 24, y: top - 32)
        portrait.fillColor = SKColor(red: 0.08, green: 0.19, blue: 0.33, alpha: 1)
        portrait.strokeColor = .systemCyan
        portrait.lineWidth = 2
        chrome.addChild(portrait)
        // The HUD must show the equipped commander, not the legacy blue pilot.
        // Preserve aspect ratio for the tall illustrated PNGs.
        let hudCommanderTexture = Self.commanderArtwork(selectedCommander)
        let hudFallbackImage = productionImage(named: "pilot_s") ?? productionImage(named: "pilot_idle")
        if let characterTexture = hudCommanderTexture ?? hudFallbackImage.map({ SKTexture(image: $0) }) {
            let character = SKSpriteNode(texture: characterTexture)
            let native = characterTexture.size()
            let maxHeight: CGFloat = 42
            let maxWidth: CGFloat = 38
            let fittedWidth = min(maxWidth, maxHeight * native.width / max(native.height, 1))
            character.size = CGSize(width: fittedWidth, height: maxHeight)
            character.position.y = -1
            portrait.addChild(character)
        }
        for (name, y, height, fillColor) in [
            ("hudPortraitHP", top - 31, CGFloat(12), SKColor.systemGreen),
            ("hudPortraitXP", top - 45, CGFloat(6), SKColor.systemCyan)
        ] {
            let track = SKShapeNode(rect: CGRect(x: 0, y: 0, width: 76, height: height),
                                    cornerRadius: 2)
            track.position = CGPoint(x: leftX + 52, y: y)
            track.name = name + "Track"
            track.fillColor = .black.withAlphaComponent(0.85)
            track.strokeColor = .white.withAlphaComponent(0.16)
            chrome.addChild(track)
            let fill = SKShapeNode(rect: CGRect(x: 0, y: 0, width: 76, height: height),
                                   cornerRadius: 2)
            fill.name = name
            fill.position = track.position
            fill.fillColor = fillColor
            fill.strokeColor = .clear
            chrome.addChild(fill)
        }
        let hpValue = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        hpValue.name = "hudHealthValue"
        hpValue.fontSize = 9
        hpValue.fontColor = .white
        hpValue.verticalAlignmentMode = .center
        hpValue.position = CGPoint(x: leftX + 90, y: top - 13)
        hpValue.zPosition = 2
        chrome.addChild(hpValue)
        let level = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        level.name = "hudPortraitLevel"
        level.fontSize = 10
        level.fontColor = .white
        level.position = CGPoint(x: leftX + 90, y: top - 59)
        chrome.addChild(level)
        let world = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        world.name = "hudWorldLabel"
        world.fontSize = 10
        world.fontColor = .white
        world.position = CGPoint(x: centerX, y: top - 23)
        chrome.addChild(world)
        let route = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        route.name = "hudRoomLabel"
        route.fontSize = 10
        route.fontColor = SKColor(white: 0.86, alpha: 1)
        route.position = CGPoint(x: centerX, y: top - 39)
        chrome.addChild(route)
        // A continuous bar maps directly to the displayed campaign room count.
        let routeWidth = max(32, centerWidth - 16)
        let routeTrack = SKShapeNode(rect: CGRect(x: 0, y: 0, width: routeWidth, height: 5), cornerRadius: 2)
        routeTrack.position = CGPoint(x: centerX - routeWidth / 2, y: top - 56)
        routeTrack.fillColor = .white.withAlphaComponent(0.18)
        routeTrack.strokeColor = .clear
        chrome.addChild(routeTrack)
        let routeFill = SKShapeNode(path: routeTrack.path!)
        routeFill.name = "hudRouteProgress"
        routeFill.position = routeTrack.position
        routeFill.fillColor = .systemCyan
        routeFill.strokeColor = .clear
        chrome.addChild(routeFill)
        let coin = SKShapeNode(circleOfRadius: 11)
        coin.position = CGPoint(x: rightX + 15, y: top - 28)
        coin.fillColor = SKColor(red: 0.99, green: 0.69, blue: 0.11, alpha: 1)
        coin.strokeColor = SKColor(red: 1, green: 0.87, blue: 0.44, alpha: 1)
        coin.lineWidth = 2
        chrome.addChild(coin)
        let coinMark = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        coinMark.text = "★"
        coinMark.fontSize = 13
        coinMark.fontColor = SKColor(red: 0.62, green: 0.34, blue: 0.03, alpha: 1)
        coinMark.verticalAlignmentMode = .center
        coin.addChild(coinMark)
        let walletCaption = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        walletCaption.text = ""
        walletCaption.fontSize = 9
        walletCaption.fontColor = SKColor(white: 0.75, alpha: 1)
        walletCaption.position = CGPoint(x: rightX + rightWidth / 2, y: top - 57)
        chrome.addChild(walletCaption)
        floorNumber.fontSize = 10
        floorNumber.position = CGPoint(x: centerX, y: top - 39)
        // Compact benchmark-style encounter timer, directly beneath the route.
        survivalClock.position = CGPoint(x: size.width / 2, y: top - 85)
        // Reserve horizontal space for controls and keep long objective labels
        // from running through the neighboring HUD elements.
        survivalClock.fontSize = 15
        survivalClock.childNode(withName: "objectivePlate")?.removeFromParent()
        title.position = CGPoint(x: size.width / 2, y: size.height - 99)
        // Reserve the first HUD row for the objective, leaving the floor counter at left.
        // Keep the mission text clear of the counter and right-side controls.
        subtitle.position = CGPoint(x: rightX + 49, y: top - 34)
        subtitle.fontSize = 15
        info.position = CGPoint(x: size.width / 2, y: size.height - 141)
        overlay.position = CGPoint(x: size.width / 2, y: size.height * 0.52)
        if let logo = overlay.childNode(withName: "homeBrandLogo") as? SKSpriteNode {
            layoutHomeLogo(logo)
        }
        overlayBackdrop.path = CGPath(roundedRect: CGRect(x: -min(size.width - 28, 390) / 2, y: -245, width: min(size.width - 28, 390), height: 430), cornerWidth: 18, cornerHeight: 18, transform: nil)
        damageFlash.path = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        warning.position = CGPoint(x: size.width / 2, y: max(170, size.height * 0.23))
        zoneBanner.position = CGPoint(x: size.width / 2, y: roomBounds.maxY - 90)
        controlsHint.position = CGPoint(x: roomBounds.midX, y: roomBounds.minY + 66)
        // Reserve the right side of the progress row for the level counter,
        // avoiding an additional line below the panel.
        let xpWidth = max(1, size.width - 28)
        xpTrack.isHidden = true
        xpFill.isHidden = true
        xpTrack.path = CGPath(roundedRect: CGRect(
            x: 0, y: 0, width: xpWidth, height: 3),
            cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
        xpFill.path = xpTrack.path
        xpTrack.position = CGPoint(x: 14, y: top)
        xpFill.position = xpTrack.position
        xpLabel.position = CGPoint(x: leftX + 90, y: top - 59)
        xpLabel.horizontalAlignmentMode = .center
        xpLabel.fontSize = 10
        checkpointButton.position = CGPoint(x: size.width / 2,
                                            y: RoomRules.bounds(for: size).minY + 25)
        settingsShortcut.position = CGPoint(x: 36, y: size.height - 195)
        updateHUD()
        #if targetEnvironment(simulator)
        for name in ["hudPortraitHP", "hudPortraitXP"] {
            guard let fill = chrome.childNode(withName: name) as? SKShapeNode,
                  let track = chrome.childNode(withName: name + "Track") as? SKShapeNode else {
                preconditionFailure("Missing combat HUD meter")
            }
            // Layout also runs before the chrome is visible. Validate path
            // geometry directly, without querying render-dependent frames or
            // temporarily mutating a live meter during scene startup.
            guard let fillBounds = fill.path?.boundingBoxOfPath,
                  let trackBounds = track.path?.boundingBoxOfPath else {
                preconditionFailure("Missing combat HUD meter path")
            }
            for fraction in [CGFloat(0.001), 0.5, 1] {
                let left = fill.position.x + fillBounds.minX * fraction
                let right = fill.position.x + fillBounds.maxX * fraction
                precondition(abs(left - (track.position.x + trackBounds.minX)) < 1 &&
                             right <= track.position.x + trackBounds.maxX + 1,
                             "Depleted HUD fill must stay anchored inside its track")
            }
        }
        #endif
    }

    private func updateHUD() {
        // Modal rewards own the reading surface. These screen-space combat
        // labels have higher inherited z than the overlay and must not paint
        // through the title/footer. Keep their timers and text intact.
        let rewardCardsVisible = overlay.childNode(withName: "upgradeModuleCard") != nil
        zoneBanner.isHidden = rewardCardsVisible
        if rewardCardsVisible { controlsHint.isHidden = true }
        warning.childNode(withName: "portalInstructionPlate")?.isHidden = phase != .gate || passageGate.isHidden
        // Full-health ordinary foes need their silhouette, not a second green
        // target. Reveal compact bars when injured; bosses remain persistent.
        for enemy in enemies {
            let showHealth = enemy.node === bossNode || (enemy.health > 0 && enemy.health < enemy.maxHealth)
            enemy.healthBar.isHidden = !showHealth
            enemy.node.childNode(withName: "enemyHealthTrack")?.isHidden = !showHealth
            let fraction = CGFloat(max(0, enemy.health)) / CGFloat(max(1, enemy.maxHealth))
            enemy.healthBar.xScale = max(0.001, min(1, fraction))
            enemy.healthBar.fillColor = fraction > 0.5 ? .systemGreen :
                (fraction > 0.25 ? .systemYellow : .systemRed)
        }
        floorNumber.isHidden = true
        // The unified objective clock below handles survival, defense and boss
        // states; do not overwrite it here with the legacy survival-only HUD.
        pilotHealthFill.xScale = max(0.001, min(1,
            CGFloat(health) / CGFloat(max(1, maximumHealth))))
        let pilotHealthFraction = CGFloat(health) / CGFloat(max(1, maximumHealth))
        pilotHealthFill.fillColor = pilotHealthFraction <= 0.25 ? .systemRed
            : (pilotHealthFraction <= 0.5 ? .systemYellow : .systemGreen)
        // Keep local combat feedback directly beneath the pilot as well as in the HUD.
        // Hide it outside active combat and while choosing an upgrade.
        pilotHealthTrack.isHidden = phase != .playing || abilityRevealActive
        let speedText = fastForward ? "2× SPEED" : "1× SPEED"
        if speedLabel.text != speedText { speedLabel.text = speedText }
        speedButton.fillColor = fastForward ? .systemOrange : .systemBlue
        speedButton.isHidden = phase != .playing && phase != .gate
        settingsShortcut.isHidden = ![Phase.ready, .worldSelect, .loadout, .playing, .gate].contains(phase)
        if let symbol = settingsShortcut.childNode(withName: "settingsSymbol") as? SKLabelNode {
            symbol.text = (phase == .playing || phase == .gate) ? "Ⅱ" : "≡"
        }
        // Player controls sit below the compact header.
        speedButton.position = CGPoint(x: size.width - 56, y: size.height - 195)
        if phase == .ready || phase == .worldSelect {
            let safeTop = view?.safeAreaInsets.top ?? 0
            let homeScale = min(1, size.height / 780)
            settingsShortcut.position = CGPoint(x: size.width - 39,
                y: min(size.height - safeTop - 30, overlay.position.y + 255 * homeScale))
        } else if phase == .loadout {
            settingsShortcut.position = CGPoint(
                x: size.width - 52, y: overlay.position.y + 155)
        } else {
            settingsShortcut.position = CGPoint(x: 36, y: size.height - 195)
        }
        let desiredXPScale = max(0.001, CGFloat(progress.xp) / CGFloat(progress.nextLevelXP))
        if abs(xpFill.xScale - desiredXPScale) > 0.0005 { xpFill.xScale = desiredXPScale }
        let xpText = "LEVEL \(progress.level)  •  \(progress.xp)/\(progress.nextLevelXP) XP"
        if xpLabel.text != xpText { xpLabel.text = xpText }
        checkpointButton.isHidden = phase != .gate || !wave.isMultiple(of: 5) || checkpointUsed
        // Preserve the selected world's identity while combat is paused
        // for upgrades or QA captures. Only pre-run screens use the game title.
        let titleText = (wave == worldWaveCount || roomBossName != nil) && phase == .playing
            ? (roomBossName ?? selectedWorld.boss)
            : (wave > 0 && phase != .ready && phase != .loadout
               ? selectedWorld.title : "OUTPOST ZERO")
        if title.text != titleText { title.text = titleText }
        // Objective messaging is rendered exclusively by survivalClock below.
        let infoText = "HP \(health)/\(maximumHealth)  •  DMG \(damage + permanentDamageBonus + gearWeaponBonus + commanderDamageBonus)  •  RATE \(fireRate)"
        if info.text != infoText { info.text = infoText }
        info.fontColor = health <= maximumHealth / 3 ? .systemRed : (health <= maximumHealth * 2 / 3 ? .systemYellow : .white)
        // Combat presentation: details belong in the pause menu; objectives
        // never share the utility row with the floor number.
        title.isHidden = true
        info.isHidden = true
        floorNumber.text = wave > 0 ? "FLOOR \(wave)" : ""
        // Keep the top utility row compact; the encounter objective has its
        // own dedicated clock below the panel.
        let subtitleText = "\(coins)"
        if subtitle.text != subtitleText { subtitle.text = subtitleText }
        subtitle.fontSize = 13
        subtitle.fontColor = SKColor(red: 0.96, green: 0.81, blue: 0.46, alpha: 1)
        xpLabel.text = ""
        if let chrome = hud.childNode(withName: "combatChrome") {
            (chrome.childNode(withName: "hudPortraitLevel") as? SKLabelNode)?.text = "LV \(progress.level)  •  XP"
            if let value = chrome.childNode(withName: "hudHealthValue") as? SKLabelNode {
                value.text = "\(health)/\(maximumHealth) HP"
                value.fontColor = health < maximumHealth / 3 ? .systemRed : .white
            }
            if let world = chrome.childNode(withName: "hudWorldLabel") as? SKLabelNode {
                world.text = selectedWorld.title.uppercased()
                let available = max(CGFloat(45), size.width - 248)
                world.fontSize = 10
                if world.frame.width > available {
                    world.fontSize = max(6, world.fontSize * available / world.frame.width)
                }
            }
            (chrome.childNode(withName: "hudRoomLabel") as? SKLabelNode)?.text =
                "ROOM \(max(1, wave))/\(worldWaveCount)"
            if let route = chrome.childNode(withName: "hudRouteProgress") as? SKShapeNode {
                let cleared = roomCleared ? wave : max(0, wave - 1)
                route.xScale = max(0.001, min(1, CGFloat(cleared) / CGFloat(max(1, worldWaveCount))))
            }
            if let hp = chrome.childNode(withName: "hudPortraitHP") as? SKShapeNode {
                hp.xScale = max(0.001, min(1, CGFloat(health) / CGFloat(max(1, maximumHealth))))
                hp.fillColor = health < maximumHealth / 3 ? .systemRed : .systemGreen
            }
            if let xp = chrome.childNode(withName: "hudPortraitXP") as? SKShapeNode {
                xp.xScale = max(0.001, min(1, CGFloat(progress.xp) / CGFloat(max(1, progress.nextLevelXP))))
            }
            chrome.isHidden = phase == .ready || phase == .worldSelect || phase == .loadout
        }
        speedButton.isHidden = true // Speed remains available in Settings.
        subtitle.fontSize = 15
        let walletTextWidth: CGFloat = 48
        if subtitle.frame.width > walletTextWidth {
            subtitle.fontSize *= walletTextWidth / subtitle.frame.width
        }
        let top = size.height - max(16, view?.safeAreaInsets.top ?? 0) - 8
        if phase == .playing || phase == .gate {
            settingsShortcut.position = CGPoint(x: size.width - 30, y: top - 72)
        }
        let objectiveActive = (phase == .playing || phase == .gate) &&
            (activeEncounter == .survival || activeEncounter == .equipmentDefense ||
             (wave == worldWaveCount && roomCleared))
        // The gate banner already includes the defense result. Its plate
        // overlaps this headline, so show the result once after resolution.
        survivalClock.isHidden = !objectiveActive ||
            (activeEncounter == .equipmentDefense && roomCleared && phase == .gate)
        // Mission status is the primary combat readout, not tertiary metadata.
        // Scale it before the existing fit-to-width guard below.
        survivalClock.fontSize = size.width < 390 ? 14 : 16
        survivalClock.fontColor = .white
        if objectiveActive {
            let seconds = max(0, Int(ceil(SurvivalEncounterRules.duration(world: worldMapIndex, room: wave) - waveElapsed)))
            let time = String(format: "%02d:%02d", seconds / 60, seconds % 60)
            if activeEncounter == .equipmentDefense {
                survivalClock.text = roomCleared
                    ? (defenseIntegrity > 0 ? "REACTOR SECURED" : "REACTOR LOST")
                    : "DEFEND REACTOR  •  \(time)"
            } else if activeEncounter == .survival {
                survivalClock.text = roomCleared ? "EXTRACTION READY" : "SURVIVE  •  \(time)"
            } else {
                survivalClock.text = roomCleared ? "AREA SECURED" : selectedWorld.boss.uppercased()
            }
            if roomCleared {
                // A failed defense is never a green success state.
                survivalClock.fontColor = activeEncounter == .equipmentDefense && defenseIntegrity <= 0
                    ? .systemRed : .systemGreen
            } else if activeEncounter == .equipmentDefense &&
                        EquipmentDefenseRules.criticalIntegrity(defenseIntegrity) {
                // Integrity failure takes precedence over the countdown.
                survivalClock.fontColor = .systemRed
            } else if (activeEncounter == .survival ||
                       activeEncounter == .equipmentDefense) && seconds <= 10 {
                survivalClock.fontColor = .systemOrange
            }
            // Fit longer localized objectives within the viewport.
            let available = max(1, size.width - 104)
            if survivalClock.frame.width > available {
                survivalClock.fontSize *= available / survivalClock.frame.width
            }

        }
    }

    private func clearOverlay() {
        speedButton.isHidden = true
        checkpointButton.isHidden = true
        overlay.setScale(1)
        overlay.removeAction(forKey: "abilityRevealCompletion")
        overlay.removeAction(forKey: "abilitySelection")
        abilityRevealActive = false
        overlay.removeAllChildren()
        overlayBackdrop.fillColor = SKColor(white: 0.05, alpha: 0.82)
        overlayButtons.removeAll()
        // Every menu begins with the standard card. The world map and
        // interruption screens override its height without affecting others.
        overlayBackdrop.path = CGPath(roundedRect: CGRect(
            x: -min(size.width - 28, 390) / 2, y: -245,
            width: min(size.width - 28, 390), height: 430),
            cornerWidth: 18, cornerHeight: 18, transform: nil)
        overlay.addChild(overlayBackdrop)
        overlayBackdrop.isHidden = false
    }

    private func overlayText(_ text: String, y: CGFloat, fontSize: CGFloat = 24, name: String? = nil) {
        let label = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        label.text = text
        label.fontSize = fontSize
        label.fontColor = .white
        label.position = CGPoint(x: 0, y: y)
        label.zPosition = 2
        label.name = name
        overlay.addChild(label)
    }

    private func actionButton(_ label: String, key: String, y: CGFloat, tint: SKColor, enabled: Bool = true) {
        let width = min(size.width - 72, 300)
        let frame = CGRect(x: -width / 2, y: y - 20, width: width, height: 42)
        let button = SKShapeNode(rect: frame, cornerRadius: 11)
        button.fillColor = enabled ? tint : SKColor(white: 0.23, alpha: 1)
        button.strokeColor = enabled ? SKColor.white.withAlphaComponent(0.6) : .clear
        button.lineWidth = 1.2
        button.zPosition = 1
        overlay.addChild(button)
        let text = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        text.text = label
        // Fit long labels inside the touch target on narrow screens.
        // This sizing is shared by headquarters, upgrades and mission menus.
        let estimatedWidth = CGFloat(label.count) * 9.1
        text.fontSize = estimatedWidth > width - 22
            ? max(11, 17 * (width - 22) / estimatedWidth) : 17
        let primaryHomeAction = key == "start" || key == "recover_run"
        text.fontColor = enabled
            ? (primaryHomeAction ? SKColor(red: 0.06, green: 0.16, blue: 0.22, alpha: 1) : .white)
            : .lightGray
        text.verticalAlignmentMode = .center
        text.position = CGPoint(x: 0, y: y)
        text.zPosition = 2
        overlay.addChild(text)
        if enabled { overlayButtons[key] = frame }
    }

    private func impact(at point: CGPoint, color: SKColor, destroyed: Bool) {
        EnemyCombatFeedback.impact(in: arena, at: point, color: color,
                                   destroyed: destroyed)
    }

    private func lockMenuBriefly() {
        menuUnlockTime = clock + 1.0
        menuNeedsFreshTouch = true
        awaitingMenuRelease = heldTouch != nil
        heldTouch = nil
        aimPoint = nil
        movementOrigin = nil
        movementTarget = nil
    }

    private func validateHubNavigation() {
        let keys = ["nav_gear", "nav_abilities", "nav_home", "nav_pilot"]
        precondition(overlay.childNode(withName: "hubSky") != nil,
                     "Hub destinations need an opaque dedicated background")
        for key in keys {
            guard let frame = overlayButtons[key] else {
                preconditionFailure("Missing hub destination: \(key)")
            }
            let bottom = overlay.convert(CGPoint(x: frame.minX, y: frame.minY), to: self)
            let top = overlay.convert(CGPoint(x: frame.maxX, y: frame.maxY), to: self)
            precondition(bottom.x >= 0 && bottom.y >= 20 && top.x <= size.width && top.y <= size.height,
                         "Hub navigation must stay inside the visible screen")
            for (otherKey, otherFrame) in overlayButtons where otherKey != key {
                precondition(!frame.intersects(otherFrame), "Hub controls must not overlap: \(key), \(otherKey)")
            }
        }
    }

    /// Shared shell keeps every pre-run destination separate from combat.
    // Build 330 validation checkpoint: verify unified dock, floating diorama, and upgrade layouts.
    private func installHubShell(active: String, scale: CGFloat = 1) {
        pilot.isHidden = true
        overlayBackdrop.isHidden = true
        let pageScale: CGFloat = active == "nav_home" ? 1 : min(1, size.height / 780)
        overlay.setScale(pageScale)
        let background = SKShapeNode(rect: CGRect(
            x: -overlay.position.x / pageScale, y: -overlay.position.y / pageScale,
            width: size.width / pageScale, height: size.height / pageScale))
        background.name = "hubSky"
        background.fillColor = SKColor(red: 0.15, green: 0.33, blue: 0.40, alpha: 1)
        background.strokeColor = .clear
        background.zPosition = -20
        overlay.addChild(background)
        // Layered atmosphere makes the hub feel like a location, not an empty teal canvas.
        let skyGlow = SKSpriteNode(texture: ProductionPresentation.glow(
            SKColor(red: 0.52, green: 0.85, blue: 0.92, alpha: 0.45)))
        skyGlow.name = "hubAtmosphere"
        skyGlow.size = CGSize(width: size.width * 1.35, height: size.height * 0.72)
        skyGlow.position = CGPoint(x: size.width * 0.24, y: size.height * 0.22)
        skyGlow.zPosition = -19.9
        overlay.addChild(skyGlow)
        for layer in 0..<3 {
            let ridge = CGMutablePath()
            let left = -size.width * 0.75
            let right = size.width * 0.75
            let baseline = -size.height * (0.18 + CGFloat(layer) * 0.085)
            ridge.move(to: CGPoint(x: left, y: -size.height))
            ridge.addLine(to: CGPoint(x: left, y: baseline))
            for step in 0...12 {
                let x = left + (right - left) * CGFloat(step) / 12
                let elevation = CGFloat((step * 7 + layer * 11) % 5) * 13
                ridge.addLine(to: CGPoint(x: x, y: baseline + elevation))
            }
            ridge.addLine(to: CGPoint(x: right, y: -size.height))
            ridge.closeSubpath()
            let silhouette = SKShapeNode(path: ridge)
            silhouette.name = "hubDistantRidge"
            silhouette.fillColor = SKColor(
                red: 0.11 + CGFloat(layer) * 0.035,
                green: 0.24 + CGFloat(layer) * 0.045,
                blue: 0.32 + CGFloat(layer) * 0.035, alpha: 0.85)
            silhouette.strokeColor = .clear
            silhouette.zPosition = -19.8 + CGFloat(layer) * 0.1
            overlay.addChild(silhouette)
        }
        for index in 0..<4 {
            let hill = SKShapeNode(ellipseOf: CGSize(width: size.width * 1.4,
                                                     height: size.height * 0.48))
            hill.position = CGPoint(x: CGFloat(index % 2 == 0 ? -1 : 1) * size.width * 0.32,
                                    y: -size.height * 0.36 - CGFloat(index) * 25)
            hill.fillColor = index < 2
                ? SKColor(red: 0.18, green: 0.39, blue: 0.43, alpha: 1)
                : SKColor(red: 0.12, green: 0.28, blue: 0.34, alpha: 1)
            hill.strokeColor = .clear
            hill.zPosition = -19 + CGFloat(index)
            overlay.addChild(hill)
        }
        overlayBackdrop.fillColor = SKColor(red: 0.10, green: 0.24, blue: 0.36, alpha: 1)
        let tabs = [("HOME", "house.fill", "nav_home"),
                    ("GEAR", "shippingbox.fill", "nav_gear"),
                    ("ABILITIES", "bolt.fill", "nav_abilities"),
                    ("COMMANDER", "person.fill", "nav_pilot")]
        // Full-width anchored navigation. The primary Run button remains
        // separate and floating above the world rail.
        let viewportWidth = size.width / pageScale
        let home = active == "nav_home"
        let viewportBottom = home ? -overlay.position.y : -size.height / (2 * pageScale)
        let safeBottom = home ? max(24, view?.safeAreaInsets.bottom ?? 0) : 24
        let compactHome = home && (view?.bounds.height ?? size.height) < 740
        let barHeight: CGFloat = compactHome ? 72 : 92
        let barTop = viewportBottom + safeBottom + barHeight
        let tabWidth = viewportWidth / CGFloat(tabs.count)
        let dock = SKShapeNode(rect: CGRect(x: -viewportWidth / 2,
                                            y: viewportBottom,
                                            width: viewportWidth,
                                            height: safeBottom + barHeight))
        dock.name = "hubNavigationDock"
        dock.fillColor = SKColor(red: 0.035, green: 0.095, blue: 0.15, alpha: 0.98)
        dock.strokeColor = .clear
        dock.zPosition = 9
        overlay.addChild(dock)
        let topRule = SKShapeNode(rectOf: CGSize(width: viewportWidth, height: 1))
        topRule.position = CGPoint(x: 0, y: barTop)
        topRule.fillColor = SKColor.white.withAlphaComponent(0.18)
        topRule.strokeColor = .clear
        topRule.zPosition = 10
        overlay.addChild(topRule)
        for (index, tab) in tabs.enumerated() {
            let x = -viewportWidth / 2 + (CGFloat(index) + 0.5) * tabWidth
            let selected = tab.2 == active
            let iconY = barTop - (compactHome ? 26 : 36)
            let rect = CGRect(x: x - tabWidth / 2,
                              y: viewportBottom + safeBottom,
                              width: tabWidth, height: barHeight)
            let indicator = SKShapeNode(circleOfRadius: compactHome ? 19 : 23)
            indicator.name = "homeNav_\(tab.2)"
            indicator.position = CGPoint(x: x, y: iconY)
            indicator.fillColor = selected
                ? SKColor(red: 0.96, green: 0.81, blue: 0.46, alpha: 0.96)
                : SKColor(red: 0.27, green: 0.39, blue: 0.46, alpha: 0.65)
            indicator.strokeColor = .clear
            indicator.zPosition = 10
            overlay.addChild(indicator)
            if let image = UIImage(systemName: tab.1)?.withTintColor(
                selected ? UIColor(red: 0.12, green: 0.28, blue: 0.40, alpha: 1) : UIColor.white,
                renderingMode: .alwaysOriginal) {
                let icon = SKSpriteNode(texture: SKTexture(image: image))
                icon.size = CGSize(width: 23, height: 23)
                icon.position = CGPoint(x: x, y: iconY)
                icon.zPosition = 11
                overlay.addChild(icon)
            }
            let label = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            label.text = tab.0
            label.fontColor = selected
                ? SKColor(red: 0.99, green: 0.85, blue: 0.52, alpha: 1)
                : .white.withAlphaComponent(0.72)
            label.fontSize = 10
            label.position = CGPoint(x: x, y: iconY - (compactHome ? 30 : 35))
            label.zPosition = 11
            overlay.addChild(label)
            if selected {
                let underline = SKShapeNode(rectOf: CGSize(width: min(tabWidth - 28, 64), height: 3),
                                            cornerRadius: 1.5)
                underline.position = CGPoint(x: x, y: barTop - 3)
                underline.fillColor = SKColor(red: 0.99, green: 0.81, blue: 0.39, alpha: 1)
                underline.strokeColor = .clear
                underline.zPosition = 11
                overlay.addChild(underline)
            }
            overlayButtons[tab.2] = rect
        }
    }

    private var homeViewportScale: CGSize {
        guard let bounds = view?.bounds, bounds.width > 0, bounds.height > 0 else {
            return CGSize(width: 1, height: 1)
        }
        return CGSize(width: bounds.width / size.width, height: bounds.height / size.height)
    }

    private func layoutHomeLogo(_ logo: SKSpriteNode) {
        guard let texture = logo.texture else { return }
        let scale = min(1, size.height / 780)
        let viewport = homeViewportScale
        let bottom = 247 * scale
        let top = size.height - overlay.position.y - ((view?.safeAreaInsets.top ?? 0) + 12) / viewport.height
        // Fit the asset in screen points even when SpriteView maps the scene
        // onto a shorter portrait viewport with different x and y scales.
        let aspect = texture.size().width / texture.size().height * viewport.height / viewport.width
        // The settings hit target sits beside the logo in the header.
        let width = min(268, size.width - 134, max(1, top - bottom) * aspect)
        logo.size = CGSize(width: width, height: width / aspect)
        logo.position = CGPoint(x: 0, y: (bottom + top) / 2)
    }

    /// Distinct home screen: concise resources, one highlighted world and a
    /// single primary Play/Resume action. No marketing notifications or fake
    /// currencies copied from the visual navigation benchmark.
    private func showReady() {
        discardRunArmed = false
        hud.isHidden = true
        phase = .ready
        // The physical combat pilot remains underneath menu overlays and
        // looked like a second character below the dock in real screenshots.
        // Only the larger staged illustration should appear on the home.
        pilot.isHidden = true
        ArcadeMusic.shared.play(.headquarters)
        clearOverlay()
        overlayBackdrop.isHidden = true
        let scale = min(1, size.height / 780)
        installHubShell(active: "nav_home", scale: scale)
        let world = selectedWorld
        let playable = worldMapIndex < WorldCatalog.playableCount
        let unlocked = playable && WorldCatalog.unlocked(worldMapIndex)
        let saved = recovery.load()

        // Build 331: hero-led home composition. The island owns the center
        // of the screen; all progress and currency information is secondary.
        if let image = UIImage(named: "OutpostLogo") {
            let logo = SKSpriteNode(texture: SKTexture(image: image))
            logo.name = "homeBrandLogo"
            logo.zPosition = 2
            layoutHomeLogo(logo)
            overlay.addChild(logo)
        } else {
            overlayText("OUTPOST ZERO", y: 271 * scale, fontSize: 25 * scale)
        }
        let resourceWidth = min(size.width - 72, 300)
        let resourceTrack = SKShapeNode(rectOf:
            CGSize(width:resourceWidth,height:1))
        resourceTrack.position = CGPoint(x:0,y:215*scale)
        resourceTrack.fillColor = SKColor(white:1,alpha:0.26)
        resourceTrack.strokeColor = .clear
        overlay.addChild(resourceTrack)
        overlayText("\(permanent.salvage) SALVAGE    ·    \(availableCores) CORES",
                    y: 228 * scale, fontSize: 11 * scale)
        overlayText(unlocked ? world.title.uppercased() : "UNKNOWN WORLD",
                    y: 187 * scale, fontSize: 22 * scale)
        overlayText(unlocked
            ? "WORLD \(worldMapIndex + 1)   ·   \(String(repeating: "★", count: WorldCatalog.stars(worldMapIndex)))\(String(repeating: "☆", count: 3 - WorldCatalog.stars(worldMapIndex)))   ·   BEST \(WorldCatalog.bestRoom(worldMapIndex))/\(worldWaveCount)"
            : (playable ? "LOCKED  ·  EARN 1 STAR IN PREVIOUS WORLD" : "UNKNOWN  ·  EXPLORE LATER"),
            y: 162 * scale, fontSize: 11 * scale)

        // Atmospheric world stage: distant fractured platforms and a broad
        // luminous horizon frame the island without competing with its artwork.
        // All stage elements sit behind the interactive world diorama.
        let horizon = SKShapeNode(ellipseOf: CGSize(width: min(size.width * 1.28, 530) * scale,
                                                     height: 220 * scale))
        horizon.name = "homeWorldHorizon"
        horizon.position = CGPoint(x: 0, y: 12 * scale)
        horizon.fillColor = SKColor(red: 0.29, green: 0.63, blue: 0.64, alpha: 0.18)
        horizon.strokeColor = SKColor(red: 0.71, green: 0.95, blue: 0.87, alpha: 0.12)
        horizon.lineWidth = 2
        horizon.zPosition = 0.2
        overlay.addChild(horizon)
        for side in [-1, 1] {
            let direction = CGFloat(side)
            let distant = SKShapeNode(path: {
                let path = CGMutablePath()
                path.move(to: CGPoint(x: -46, y: 0))
                path.addLine(to: CGPoint(x: -28, y: 25))
                path.addLine(to: CGPoint(x: 12, y: 34))
                path.addLine(to: CGPoint(x: 49, y: 12))
                path.addLine(to: CGPoint(x: 30, y: -12))
                path.addLine(to: CGPoint(x: -18, y: -18))
                path.closeSubpath()
                return path
            }())
            distant.name = "homeDistantFloatingTerrain"
            distant.position = CGPoint(x: direction * min(size.width * 0.43, 176),
                                       y: -42 * scale)
            distant.setScale(0.9 * scale)
            distant.fillColor = SKColor(red: 0.13, green: 0.35, blue: 0.41, alpha: 0.48)
            distant.strokeColor = SKColor(red: 0.46, green: 0.74, blue: 0.73, alpha: 0.28)
            distant.lineWidth = 1.5
            distant.zPosition = 0.35
            overlay.addChild(distant)
            let beacon = SKShapeNode(circleOfRadius: 4 * scale)
            beacon.name = "homeDistantBeacon"
            beacon.position = CGPoint(x: direction * min(size.width * 0.40, 163),
                                      y: 3 * scale)
            beacon.fillColor = SKColor(red: 0.94, green: 0.78, blue: 0.39, alpha: 0.75)
            beacon.strokeColor = .clear
            beacon.zPosition = 0.5
            overlay.addChild(beacon)
            if !UIAccessibility.isReduceMotionEnabled {
                beacon.run(.repeatForever(.sequence([
                    .fadeAlpha(to: 0.25, duration: 1.7),
                    .fadeAlpha(to: 0.85, duration: 1.7)
                ])), withKey: "homeBeaconPulse")
            }
        }
        // Give the physical island the majority of the hero region instead
        // of rendering it as a small illustration between UI labels.
        let stageWidth = min(size.width - 18, 390)
        // Prefer authored island art where the biome matches the destination.
        // Never display the lava or void concept as an unrelated playable world.
        let islandAssets: [Int: String] = [
            0: "world_forest_island",
            1: "world_toxic_island",
            2: "world_iron_island",
            3: "world_ice_island",
            4: "world_lava_island",
            8: "world_ice_island",
            12: "world_void_island"
        ]
        if let assetName = islandAssets[world.id],
           let image = productionImage(named: assetName) {
            let islandTexture = SKTexture(image: image)
            islandTexture.filteringMode = .linear
            let islandSprite = SKSpriteNode(texture: islandTexture)
            islandSprite.name = "worldDiorama"
            let dimensions = islandTexture.size()
            let maxWidth = min(size.width - 20, 345) * scale
            let maxHeight = 260 * scale
            let factor = min(maxWidth/max(1, dimensions.width), maxHeight/max(1, dimensions.height))
            islandSprite.size = CGSize(width: dimensions.width*factor, height: dimensions.height*factor)
            islandSprite.position = CGPoint(x: 0, y: 0)
            islandSprite.zPosition = 2
            islandSprite.alpha = unlocked ? 1 : 0.5
            overlay.addChild(islandSprite)
            // A restrained breathing motion gives the authored 3D island
            // depth without replacing its production artwork.
            if !UIAccessibility.isReduceMotionEnabled {
                let rise = SKAction.moveBy(x: 0, y: 7 * scale, duration: 2.7)
                rise.timingMode = .easeInEaseOut
                let fall = rise.reversed()
                fall.timingMode = .easeInEaseOut
                islandSprite.run(.repeatForever(.sequence([rise, fall])),
                                 withKey: "homeIslandFloat")
            }
        } else {
            // Construct the procedural fallback only when no authored island resolves.
            let diorama = WorldShowcase.island(world: world.id, locked: !unlocked,
                width: stageWidth, texture: { [weak self] in self?.worldOneTexture(named: $0) })
            diorama.name = "worldDiorama"
            diorama.position.y = 4 * scale
            diorama.setScale(1.18 * scale)
            diorama.zPosition = 2
            overlay.addChild(diorama)
        }
        overlayText((unlocked ? world.region.uppercased() : "UNEXPLORED"),
                    y: -119 * scale, fontSize: 11 * scale)
        for index in max(0, worldMapIndex - 2)...min(WorldCatalog.worlds.count - 1, worldMapIndex + 2) {
            let dot = SKShapeNode(circleOfRadius:index == worldMapIndex ? 4 : 2.5)
            dot.fillColor = index == worldMapIndex ? .systemYellow : .white.withAlphaComponent(0.35)
            dot.strokeColor = .clear
            dot.position = CGPoint(x:CGFloat(index-worldMapIndex)*15,y:-153*scale)
            overlay.addChild(dot)
        }

        if let saved {
            actionButton("RESUME RUN", key: "recover_run",
                         y: -187 * scale, tint: SKColor(red: 0.96, green: 0.81, blue: 0.46, alpha: 1))
            overlayText("WORLD \(saved.worldIndex + 1) · FLOOR \(saved.room) · PROGRESS SAVED",
                        y: -145 * scale, fontSize: 10 * scale)
        } else {
            actionButton(unlocked ? "START RUN" : "WORLD LOCKED",
                         key: "start", y: -187 * scale,
                         tint: SKColor(red: 0.96, green: 0.81, blue: 0.46, alpha: 1),
                         enabled: unlocked)
        }
        // Explain the interaction explicitly rather than relying on dots.
        // A restrained world index rail makes swipe navigation discoverable
        // without bringing back oversized left/right navigation buttons.
        let rail = SKShapeNode(rectOf: CGSize(width: 174 * scale, height: 24 * scale),
                               cornerRadius: 12 * scale)
        let dockTop = overlay.childNode(withName: "hubNavigationDock")?.frame.maxY ?? -.infinity
        rail.position = CGPoint(x: 0, y: max(-259 * scale, dockTop + 16))
        rail.fillColor = SKColor(red: 0.04, green: 0.11, blue: 0.18, alpha: 0.88)
        rail.strokeColor = .white.withAlphaComponent(0.2)
        rail.lineWidth = 1
        rail.zPosition = 3
        overlay.addChild(rail)
        let railLabel = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        railLabel.text = "‹   SWIPE  ·  \(worldMapIndex + 1) / \(WorldCatalog.worlds.count)   ›"
        railLabel.fontSize = 11 * scale
        railLabel.fontColor = .white.withAlphaComponent(0.94)
        railLabel.verticalAlignmentMode = .center
        railLabel.zPosition = 1
        rail.addChild(railLabel)
        updateHUD()
    }

    // Legacy entry point retained for existing capture and navigation callers.
    // World browsing lives on Home; there is no second selector destination.
    private func showWorldSelector() {
        showReady()
    }

    private func bankSalvage(_ amount: Int) {
        // An interrupted room may be replayed. Credit only rewards earned
        // beyond the amount previously banked in this room.
        let freshReward = RunRecoveryStore.incrementalReward(
            earnedOnReplay: roomSalvageEarned,
            previouslyCredited: roomSalvageRecoveredCredit,
            reward: amount)
        roomSalvageEarned += max(0, amount)
        salvageBankedThisRun += permanent.bank(freshReward)
    }

    @discardableResult
    private func awardRoomCoins(_ reward: Int) -> Int {
        let paid = RunRecoveryStore.incrementalReward(
            earnedOnReplay: roomCoinsEarned,
            previouslyCredited: roomCoinsRecoveredCredit,
            reward: reward)
        roomCoinsEarned += max(0, reward)
        coins += paid
        return paid
    }

    @discardableResult
    private func awardRoomXP(_ reward: Int) -> Int {
        let paid = RunRecoveryStore.incrementalReward(
            earnedOnReplay: roomXPEarned,
            previouslyCredited: roomXPRecoveredCredit,
            reward: reward)
        roomXPEarned += max(0, reward)
        progress.earnXP(paid)
        return paid
    }

    private var isCaptureMode: Bool {
        previewPilotWalk || ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-capture") }
    }

    private func saveRunRecovery() {
        guard !isRestoringRun, !isCaptureMode, health > 0,
              (phase == .playing || phase == .gate ||
               phase == .checkpoint || phase == .levelUp),
              wave >= 1 else { return }
        let location: RunSnapshot.Location =
            (phase == .gate || phase == .checkpoint || roomCleared)
                ? .clearedGate : .battle
        let snapshot = RunSnapshot(
            version: RunSnapshot.schema, worldIndex: worldMapIndex,
            room: wave, location: location,
            health: health, coins: coins, damage: damage, fireRate: fireRate,
            chainLevel: chainLevel, explosiveLevel: explosiveLevel,
            incendiaryLevel: incendiaryLevel, orbitLevel: orbitLevel,
            runArmor: runArmor, checkpointUsed: checkpointUsed,
            checkpointPresented: checkpointPresented,
            progress: progress, abilities: lockedLoadout.selected,
            earnedSalvage: salvageBankedThisRun,
            roomSalvageCredit: max(roomSalvageRecoveredCredit, roomSalvageEarned),
            roomCoinCredit: max(roomCoinsRecoveredCredit, roomCoinsEarned),
            roomXPCredit: max(roomXPRecoveredCredit, roomXPEarned),
            timedEncounterElapsed: activeEncounter.isTimed
                ? min(waveElapsed, SurvivalEncounterRules.duration(
                    world: worldMapIndex, room: wave)) : nil,
            timedEncounterSpawned: activeEncounter.isTimed ? spawned : nil,
            timedEncounterLiving: activeEncounter.isTimed ? enemies.count : nil,
            defenseObjectiveIntegrity: activeEncounter == .equipmentDefense
                ? defenseIntegrity : nil,
            frostLevel: frostLevel,
            mobilityRank: mobilityRank, energyWheelEvolved: energyWheelEvolved)
        _ = recovery.save(snapshot)
    }

    private func recoverSavedRun() {
        guard let snapshot = recovery.load() else { showReady(); return }
        isRestoringRun = true
        worldMapIndex = snapshot.worldIndex
        restart()  // Clear remaining nodes without clearing saved recovery.
        progress = snapshot.progress
        lockedLoadout = AbilityLoadout(selected: snapshot.abilities)
        draftLoadout = lockedLoadout
        runArmor = snapshot.runArmor
        coins = snapshot.coins
        health = min(snapshot.health, maximumHealth)
        damage = snapshot.damage
        fireRate = snapshot.fireRate
        chainLevel = snapshot.chainLevel
        explosiveLevel = snapshot.explosiveLevel
        incendiaryLevel = snapshot.incendiaryLevel
        frostLevel = snapshot.frostLevel ?? 0
        mobilityRank = snapshot.mobilityRank ?? 0
        orbitLevel = snapshot.orbitLevel
        salvageBankedThisRun = snapshot.earnedSalvage
        wave = snapshot.room - 1
        gateUnlocked = true
        startWave()
        checkpointUsed = snapshot.checkpointUsed
        checkpointPresented = snapshot.checkpointPresented
        roomSalvageRecoveredCredit = snapshot.roomSalvageCredit
        roomSalvageEarned = 0
        // Modern survival recovery recreates only the *living* foes. Their
        // previous kills already remain in snapshot.coins/progress, and no
        // defeated enemy is recreated. Never withhold the next legitimate
        // kill reward behind credits for absent enemies. Older tactical and
        // legacy full-room replay snapshots retain anti-duplication credits.
        let onlyLivingFoesRestored = activeEncounter.isTimed &&
            snapshot.timedEncounterLiving != nil
        roomCoinsRecoveredCredit = RunRecoveryStore.recoveredKillCredit(
            previouslyCredited: snapshot.roomCoinCredit,
            restoredOnlyLivingEnemies: onlyLivingFoesRestored)
        roomCoinsEarned = 0
        roomXPRecoveredCredit = RunRecoveryStore.recoveredKillCredit(
            previouslyCredited: snapshot.roomXPCredit,
            restoredOnlyLivingEnemies: onlyLivingFoesRestored)
        roomXPEarned = 0
        // Optional schema-4 clock: old TestFlight runs still load.
        if activeEncounter.isTimed {
            waveElapsed = min(snapshot.timedEncounterElapsed ?? 0,
                              SurvivalEncounterRules.duration(
                                  world: worldMapIndex, room: wave))
            // A snapshot written after timeout but before portal completion
            // can still be .battle. Do not suppress its completion trigger:
            // the first resumed combat frame must open extraction.
            survivalSpawnPhaseFinished = activeEncounter == .survival &&
                snapshot.location == .clearedGate &&
                SurvivalEncounterRules.extractionActive(
                    world: worldMapIndex, room: wave, elapsed: waveElapsed)
            if activeEncounter == .equipmentDefense {
                defenseIntegrity = snapshot.defenseObjectiveIntegrity ??
                    EquipmentDefenseRules.maximumIntegrity
                updateDefenseDeviceDisplay()
            }
            // No refill on resume. Only the still-living swarm is rebuilt;
            // previously defeated foes cannot be killed or rewarded again.
            if let savedLiving = snapshot.timedEncounterLiving {
                spawned = snapshot.timedEncounterSpawned ?? savedLiving
                for index in 0..<savedLiving {
                    let slot = max(1, spawned - savedLiving + index + 1)
                    spawnEnemy(artReviewType: SurvivalEncounterRules.swarmType(
                        room: wave, slot: slot))
                }
            }
        }
        rebuildOrbitingDefenses()
        if snapshot.energyWheelEvolved == true {
            // RunSnapshot.isValid has already verified this earned evolution.
            _ = activateEnergyWheel(masteryLevel: playerMastery.level,
                                    world: worldMapIndex + 1,
                                    synergyRank: min(chainLevel, orbitLevel),
                                    restoringSavedEvolution: true)
        }
        if snapshot.location == .clearedGate {
            roomCleared = true
            spawned = waveTarget
            if wave < worldWaveCount { showZoneGate() }
        }
        isRestoringRun = false
        if activeEncounter == .equipmentDefense && defenseIntegrity == 0 && !roomCleared {
            // A zero-integrity battle snapshot must resolve to a traversable
            // gate, including interruption during the final objective hit.
            completeWave()
            return
        }
        if progress.pendingChoices > 0 {
            let destination: Phase = snapshot.location == .clearedGate
                ? (wave == worldWaveCount ? .worldComplete : .gate)
                : .playing
            _ = presentPendingLevelUp(returningTo: destination)
        } else if snapshot.location == .clearedGate && wave == worldWaveCount {
            // The boss was defeated, but iOS terminated the app before the
            // victory summary. Complete it once; do not create an exit gate.
            completeWorld()
        } else {
            // Return frozen until the player explicitly chooses to resume.
            setAppActive(false)
        }
        saveRunRecovery()
    }

    private func discardSavedRun() {
        if !discardRunArmed {
            discardRunArmed = true
            showHeadquarters()
            return
        }
        discardRunArmed = false
        recovery.clear()
        // Discarding an old save cannot change permanently banked Salvage.
        restart()
        showHeadquarters()
    }

    private func switchPilotProfile() {
        // Preserve the complete original progression in a separate local slot.
        // The snapshot uses property-list compatible values already in UserDefaults.
        let defaults = UserDefaults.standard
        let fresh = defaults.bool(forKey: "ozFreshPilotActive")
        let keys = defaults.dictionaryRepresentation().keys.filter {
            $0.hasPrefix("outpost") || $0.hasPrefix("frontierForest") ||
            $0.hasPrefix("coreBranch_") || $0 == "powerCoresAvailable" ||
            $0 == "bestWave"
        }
        let current = Dictionary(uniqueKeysWithValues: keys.compactMap { key -> (String, Any)? in
            guard let value = defaults.object(forKey: key) else { return nil }
            return (key, value)
        })
        let slot = fresh ? "ozFreshPilotSnapshot" : "ozOriginalPilotSnapshot"
        defaults.set(current, forKey: slot)
        for key in keys { defaults.removeObject(forKey: key) }
        let destination = fresh ? "ozOriginalPilotSnapshot" : "ozFreshPilotSnapshot"
        if let saved = defaults.dictionary(forKey: destination) {
            for (key, value) in saved { defaults.set(value, forKey: key) }
        }
        defaults.set(!fresh, forKey: "ozFreshPilotActive")
        // Each profile keeps its own recoverable run in its saved slot.
        profileSwitchArmed = false
        restart()
        worldMapIndex = 0
        showHeadquarters()
    }

    // Lightweight stylized Commander portrait generated as a real texture.
    // This gives Vanguard a rounded, dimensional illustration without adding
    // a full animation rig or altering the collision/aiming system.
    private static let stylizedVanguardTexture: SKTexture = {
        let canvas = CGSize(width: 320, height: 360)
        let image = UIGraphicsImageRenderer(size: canvas).image { renderer in
            let ctx = renderer.cgContext
            func rounded(_ rect: CGRect, _ radius: CGFloat, _ fill: UIColor,
                         _ stroke: UIColor? = nil, _ line: CGFloat = 0) {
                let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
                ctx.setFillColor(fill.cgColor)
                ctx.addPath(path.cgPath)
                ctx.fillPath()
                if let stroke = stroke {
                    ctx.setStrokeColor(stroke.cgColor)
                    ctx.setLineWidth(line)
                    ctx.addPath(path.cgPath)
                    ctx.strokePath()
                }
            }
            func ellipse(_ rect: CGRect, _ fill: UIColor) {
                ctx.setFillColor(fill.cgColor)
                ctx.fillEllipse(in: rect)
            }
            let ink = UIColor(red: 0.11, green: 0.19, blue: 0.27, alpha: 1)
            let steel = UIColor(red: 0.80, green: 0.88, blue: 0.93, alpha: 1)
            let bright = UIColor(red: 0.98, green: 0.99, blue: 1, alpha: 1)
            let red = UIColor(red: 0.93, green: 0.31, blue: 0.25, alpha: 1)
            let shadow = UIColor(red: 0.30, green: 0.43, blue: 0.54, alpha: 1)
            // Legs and heavy cartoon boots.
            rounded(CGRect(x: 101, y: 236, width: 47, height: 81), 15, shadow, ink, 5)
            rounded(CGRect(x: 174, y: 236, width: 47, height: 81), 15, shadow, ink, 5)
            rounded(CGRect(x: 88, y: 296, width: 68, height: 35), 13, steel, ink, 5)
            rounded(CGRect(x: 168, y: 296, width: 68, height: 35), 13, steel, ink, 5)
            // Rounded oversized armor and shoulder plates.
            rounded(CGRect(x: 80, y: 117, width: 160, height: 145), 42, ink)
            rounded(CGRect(x: 91, y: 125, width: 139, height: 121), 35, steel, ink, 7)
            rounded(CGRect(x: 42, y: 136, width: 69, height: 82), 28, shadow, ink, 6)
            rounded(CGRect(x: 209, y: 136, width: 69, height: 82), 28, shadow, ink, 6)
            rounded(CGRect(x: 48, y: 140, width: 58, height: 54), 23, bright)
            rounded(CGRect(x: 214, y: 140, width: 58, height: 54), 23, bright)
            rounded(CGRect(x: 61, y: 145, width: 35, height: 12), 6, red)
            rounded(CGRect(x: 225, y: 145, width: 35, height: 12), 6, red)
            rounded(CGRect(x: 119, y: 148, width: 82, height: 81), 20, bright)
            rounded(CGRect(x: 132, y: 162, width: 57, height: 13), 6, red)
            ellipse(CGRect(x: 146, y: 181, width: 28, height: 28),
                    UIColor(red: 0.20, green: 0.82, blue: 0.98, alpha: 1))
            ellipse(CGRect(x: 152, y: 185, width: 12, height: 12), .white)
            // Oversized friendly helmet, curved visor and faceplate.
            rounded(CGRect(x: 93, y: 28, width: 135, height: 126), 49, ink)
            rounded(CGRect(x: 99, y: 30, width: 122, height: 117), 45, steel)
            rounded(CGRect(x: 107, y: 37, width: 106, height: 45), 23, bright)
            rounded(CGRect(x: 108, y: 76, width: 104, height: 44), 18, ink)
            rounded(CGRect(x: 116, y: 81, width: 88, height: 31), 14,
                    UIColor(red: 0.12, green: 0.70, blue: 0.86, alpha: 1))
            rounded(CGRect(x: 120, y: 84, width: 80, height: 9), 5,
                    UIColor(red: 0.65, green: 0.97, blue: 1, alpha: 0.9))
            rounded(CGRect(x: 129, y: 119, width: 63, height: 23), 11, bright)
            rounded(CGRect(x: 146, y: 125, width: 28, height: 6), 3, red)
            // A diagonal compact blaster remains clearly readable at phone size.
            ctx.saveGState()
            ctx.translateBy(x: 190, y: 210)
            ctx.rotate(by: -.pi / 9)
            rounded(CGRect(x: -44, y: -8, width: 116, height: 25), 10, ink)
            rounded(CGRect(x: -31, y: -6, width: 91, height: 16), 7, shadow)
            rounded(CGRect(x: 49, y: -4, width: 27, height: 11), 5, red)
            rounded(CGRect(x: -9, y: 12, width: 20, height: 31), 5, ink)
            ctx.restoreGState()
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        return texture
    }()

    private func showHeadquarters() {
        phase = .headquarters
        hud.isHidden = true
        pilot.isHidden = true
        ArcadeMusic.shared.play(.headquarters)
        clearOverlay()
        installHubShell(active: "nav_pilot")
        let roster = ["VANGUARD", "SPECTER", "BULWARK", "VOLT"]
        let roles = ["BALANCED ASSAULT", "HIGH MOBILITY", "ARMORED DEFENDER", "ENERGY SPECIALIST"]
        let perks = ["100 HP  ·  STANDARD SPEED", "+15% MOVEMENT SPEED", "+30 MAX HP  ·  -8% SPEED", "+2 BASE WEAPON DAMAGE"]
        let index = min(max(UserDefaults.standard.integer(forKey: "ozViewedCommander"), 0), 3)
        let selected = min(max(UserDefaults.standard.integer(forKey: "ozSelectedCommander"), 0), 3)
        let unlocked = index == 0 || WorldCatalog.stars(index - 1) > 0
        let scale = min(1, size.height / 780)
        overlayText("COMMANDERS", y: 270 * scale, fontSize: 25 * scale)
        overlayText("SWIPE TO EXPLORE YOUR ROSTER", y: 241 * scale, fontSize: 11 * scale)

        // A single large hero showcase replaces the prototype stack of buttons.
        let glow = SKSpriteNode(texture: ProductionPresentation.glow(
            SKColor(red: 0.32, green: 0.76, blue: 0.96, alpha: 0.38)))
        glow.size = CGSize(width: 298 * scale, height: 288 * scale)
        glow.position = CGPoint(x: 0, y: 110 * scale)
        glow.zPosition = 2
        overlay.addChild(glow)
        // A dimensional hangar display platform replaces the floating
        // character-on-background presentation. Keep it behind the hero and
        // clear of the roster tiles and Commander labels.
        let platformY: CGFloat = 12 * scale
        let platformShadow = SKShapeNode(ellipseOf: CGSize(width: 216 * scale,
                                                            height: 39 * scale))
        platformShadow.position = CGPoint(x: 0, y: platformY - 14 * scale)
        platformShadow.fillColor = .black.withAlphaComponent(0.43)
        platformShadow.strokeColor = .clear
        platformShadow.zPosition = 2.3
        overlay.addChild(platformShadow)
        let pedestalBase = SKShapeNode(ellipseOf: CGSize(width: 201 * scale,
                                                           height: 43 * scale))
        pedestalBase.position = CGPoint(x: 0, y: platformY - 7 * scale)
        pedestalBase.fillColor = SKColor(red: 0.10, green: 0.19, blue: 0.28, alpha: 1)
        pedestalBase.strokeColor = SKColor(red: 0.20, green: 0.50, blue: 0.70, alpha: 0.9)
        pedestalBase.lineWidth = 3 * scale
        pedestalBase.zPosition = 2.5
        overlay.addChild(pedestalBase)
        let platformTop = SKShapeNode(ellipseOf: CGSize(width: 188 * scale,
                                                          height: 32 * scale))
        platformTop.position = CGPoint(x: 0, y: platformY + 2 * scale)
        platformTop.fillColor = SKColor(red: 0.17, green: 0.30, blue: 0.41, alpha: 1)
        platformTop.strokeColor = SKColor(red: 0.37, green: 0.79, blue: 0.96, alpha: 0.9)
        platformTop.lineWidth = 2 * scale
        platformTop.glowWidth = 3 * scale
        platformTop.zPosition = 2.7
        overlay.addChild(platformTop)
        for side in [-1.0, 1.0] {
            let lamp = SKShapeNode(rectOf: CGSize(width: 23 * scale, height: 4 * scale),
                                   cornerRadius: 2 * scale)
            lamp.position = CGPoint(x: CGFloat(side) * 61 * scale,
                                    y: platformY - 11 * scale)
            lamp.fillColor = SKColor(red: 1, green: 0.58, blue: 0.17, alpha: 1)
            lamp.strokeColor = .clear
            lamp.glowWidth = 3 * scale
            lamp.zPosition = 2.8
            overlay.addChild(lamp)
        }
        let commanderArtNames = ["commander_vanguard", "commander_specter",
                                 "commander_bulwark", "commander_volt"]
        // Use dedicated full-body artwork once it is bundled. Until then the
        // original pilot is an explicit fallback, not a recolored final asset.
        let artName = commanderArtNames[index]
        let illustratedArt = Self.commanderArtwork(index)
        let artAvailable = illustratedArt != nil
        let commanderTexture = illustratedArt ?? (index == 0 ? Self.stylizedVanguardTexture : pilotDirectionalTextures[10])
        commanderTexture.filteringMode = .linear
        let hero = SKSpriteNode(texture: commanderTexture)
        hero.name = "commanderShowcase"
        let heroAspect = commanderTexture.size()
        // Scale by height to preserve the illustrated Commander's proportions.
        // Width-limited sizing distorted the showcase for tall transparent art.
        let heroHeight = 258 * scale
        let heroWidth = min(205 * scale,
                            heroHeight * heroAspect.width / max(1, heroAspect.height))
        hero.size = CGSize(width: heroWidth, height: heroHeight)
        hero.position = CGPoint(x: 0, y: 121 * scale)
        hero.zPosition = 4
        let tints: [SKColor] = [.white, .systemTeal, .systemOrange, .systemPurple]
        hero.color = unlocked ? .white : .darkGray
        hero.colorBlendFactor = unlocked ? (artAvailable || index == 0 ? 0 : 0.48) : 0.62
        hero.alpha = unlocked ? 1 : 0.78
        overlay.addChild(hero)
        if artAvailable {
            hero.run(.repeatForever(.sequence([
                .moveBy(x: 0, y: 2.5 * scale, duration: 1.4),
                .moveBy(x: 0, y: -2.5 * scale, duration: 1.4)
            ])), withKey: "commanderBreathing")
        }
        // Unlock requirements below the portrait communicate the lock state
        // without obscuring the character's face.
        // Keep identity above the illustrated hero and pedestal; the default
        // overlayText z-order previously let the hero hide the name.
        overlayText(roster[index], y: -49 * scale, fontSize: 24 * scale,
                    name: "commanderName")
        overlay.childNode(withName: "commanderName")?.zPosition = 6
        overlayText(roles[index], y: -74 * scale, fontSize: 12 * scale,
                    name: "commanderRole")
        overlay.childNode(withName: "commanderRole")?.zPosition = 6
        let status = index == selected ? "EQUIPPED" : (unlocked ? "AVAILABLE" : "LOCKED")

        // Portrait-first selection cards: four distinct Commander identities
        // remain visible together without hiding the main character artwork.
        let rosterColors: [SKColor] = [.systemCyan, .systemTeal, .systemOrange, .systemPurple]
        let cardWidth = min(76 * scale, (size.width - 34) / 4.0)
        let cardStep = cardWidth + 5 * scale
        for slot in 0..<4 {
            let available = slot == 0 || WorldCatalog.stars(slot - 1) > 0
            let focused = slot == index
            let accent = rosterColors[slot]
            let tile = SKShapeNode(rectOf: CGSize(width: cardWidth, height: 65 * scale),
                                   cornerRadius: 10 * scale)
            tile.name = "commanderProfile_\(slot)"
            tile.position = CGPoint(x: (CGFloat(slot) - 1.5) * cardStep,
                                    y: -119 * scale)
            tile.fillColor = focused
                ? SKColor(red: 0.13, green: 0.25, blue: 0.35, alpha: 0.98)
                : SKColor(red: 0.045, green: 0.10, blue: 0.18, alpha: 0.94)
            tile.strokeColor = focused ? accent : .white.withAlphaComponent(0.26)
            tile.lineWidth = focused ? 2.7 * scale : 1 * scale
            tile.zPosition = 4
            overlay.addChild(tile)
            // A finished card already contains the portrait, frame and name.
            // Keep the vector-built card as a safe fallback until the PNGs ship.
            let cardNames = ["vanguard", "specter", "bulwark", "volt"]
            let cardSuffix = available ? "card" : "locked"
            let cardAsset = "commander_\(cardNames[slot])_\(cardSuffix)"
            if let cardImage = UIImage(named: cardAsset) {
                let cardTexture = SKTexture(image: cardImage)
                cardTexture.filteringMode = .linear
                let card = SKSpriteNode(texture: cardTexture)
                let original = cardTexture.size()
                let targetWidth = cardWidth - 2 * scale
                let targetHeight = 63 * scale
                let factor = min(targetWidth / max(1, original.width),
                                 targetHeight / max(1, original.height))
                card.size = CGSize(width: original.width * factor,
                                   height: original.height * factor)
                card.zPosition = 5
                tile.addChild(card)
                if focused {
                    tile.strokeColor = accent
                    tile.lineWidth = 3 * scale
                }
                continue
            }
            let accentRail = SKShapeNode(rectOf: CGSize(width: cardWidth - 13 * scale,
                                                        height: 3 * scale),
                                         cornerRadius: 1.5 * scale)
            accentRail.position = CGPoint(x: 0, y: 28 * scale)
            accentRail.fillColor = accent
            accentRail.strokeColor = .clear
            tile.addChild(accentRail)
            let thumbnailIllustration = Self.commanderArtwork(slot)
            let thumbnailTexture = thumbnailIllustration ?? (slot == 0 ? Self.stylizedVanguardTexture : pilotDirectionalTextures[10])
            thumbnailTexture.filteringMode = .linear
            let mini = SKSpriteNode(texture: thumbnailTexture)
            let aspect = thumbnailTexture.size()
            let imageWidth = 39 * scale
            mini.size = CGSize(width: imageWidth,
                               height: min(42 * scale, imageWidth * aspect.height / max(1, aspect.width)))
            mini.position = CGPoint(x: 0, y: 5 * scale)
            mini.color = available ? .white : .darkGray
            mini.colorBlendFactor = available ? 0 : 0.85
            mini.alpha = available ? 1 : 0.5
            mini.zPosition = 5
            tile.addChild(mini)
            let name = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            name.text = roster[slot]
            name.fontSize = 8 * scale
            name.fontColor = focused ? .white : .white.withAlphaComponent(0.76)
            name.verticalAlignmentMode = .center
            name.position = CGPoint(x: 0, y: -24 * scale)
            name.zPosition = 6
            tile.addChild(name)
            if !available || slot == selected {
                let badge = SKShapeNode(circleOfRadius: 8 * scale)
                badge.position = CGPoint(x: cardWidth / 2 - 7 * scale, y: 24 * scale)
                badge.fillColor = available ? .systemGreen : SKColor(red: 0.1, green: 0.15, blue: 0.22, alpha: 1)
                badge.strokeColor = .white.withAlphaComponent(0.65)
                badge.lineWidth = 1
                badge.zPosition = 7
                tile.addChild(badge)
                let mark = SKLabelNode(fontNamed: "AvenirNext-Heavy")
                mark.text = available ? "✓" : "×"
                mark.fontSize = 10 * scale
                mark.fontColor = .white
                mark.verticalAlignmentMode = .center
                badge.addChild(mark)
            }
        }
        // The Commander bonus is presented as an equipment-style information
        // panel instead of an isolated prototype label. Keep its entire hit
        // region above the existing activation button.
        let bonusPanel = SKShapeNode(rectOf: CGSize(width: 282 * scale,
                                                     height: 57 * scale),
                                     cornerRadius: 12 * scale)
        bonusPanel.position = CGPoint(x: 0, y: -180 * scale)
        bonusPanel.fillColor = SKColor(red: 0.045, green: 0.11, blue: 0.20, alpha: 0.94)
        bonusPanel.strokeColor = SKColor(red: 0.27, green: 0.74, blue: 0.95, alpha: 0.85)
        bonusPanel.lineWidth = 1.6 * scale
        bonusPanel.zPosition = 3.5
        overlay.addChild(bonusPanel)
        let bonusHeading = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        bonusHeading.text = "COMMANDER BONUS  ·  \(status)"
        bonusHeading.fontSize = 10 * scale
        bonusHeading.fontColor = SKColor(red: 0.49, green: 0.87, blue: 1, alpha: 1)
        bonusHeading.position = CGPoint(x: 0, y: 8 * scale)
        bonusHeading.verticalAlignmentMode = .center
        bonusHeading.zPosition = 1
        bonusPanel.addChild(bonusHeading)
        let bonusValue = SKLabelNode(fontNamed: "AvenirNext-Bold")
        bonusValue.text = perks[index]
        bonusValue.fontSize = 13 * scale
        bonusValue.fontColor = unlocked ? .white : .lightGray
        bonusValue.position = CGPoint(x: 0, y: -13 * scale)
        bonusValue.verticalAlignmentMode = .center
        bonusValue.zPosition = 1
        bonusPanel.addChild(bonusValue)
        if unlocked {
            actionButton(index == selected ? "ACTIVE COMMANDER" : "SET ACTIVE COMMANDER",
                         key: "activate_commander", y: -227 * scale,
                         tint: index == selected ? .systemGreen : .systemCyan,
                         enabled: index != selected)
        } else {
            overlayText("EARN A STAR IN WORLD \(index) TO UNLOCK",
                        y: -227 * scale, fontSize: 12 * scale)
        }
        overlayText("\(index + 1) / 4   ·   SWIPE LEFT OR RIGHT",
                    y: -269 * scale, fontSize: 10 * scale)
        updateHUD()
    }

    /// Shared illustrated upgrade display. The purchase target is separate
    /// from the information so unaffordable equipment remains fully legible.
    private func installUpgradeDisplay(id: String, title: String, center: CGPoint,
                                       width: CGFloat, height: CGFloat, compact: Bool) {
        let rank = permanent.rank(id)
        let maximum = rank == PersistentProgression.maximumRank
        let affordable = !maximum && permanent.salvage >= permanent.cost(id)
        // Each equipment family has its own visual identity at every rank;
        // rarity milestones brighten the frame without making every item identical.
        let familyTint: SKColor
        switch id {
        case "weapon": familyTint = .systemOrange
        case "armor": familyTint = .systemTeal
        case "reactor": familyTint = .systemCyan
        case "chain": familyTint = .systemCyan
        case "explosive": familyTint = .systemOrange
        case "incendiary": familyTint = .systemRed
        case "orbit": familyTint = .systemPurple
        default: familyTint = .systemCyan
        }
        let tint: SKColor = rank >= 9 ? .systemYellow :
            (rank >= 6 ? .systemPurple : familyTint)
        let root = SKNode()
        root.name = "upgrade_\(id)"
        root.position = center
        root.zPosition = 3
        overlay.addChild(root)
        let glow = SKSpriteNode(texture: ProductionPresentation.glow(tint.withAlphaComponent(0.28)))
        glow.size = CGSize(width: width + (compact ? 8 : 24), height: height + (compact ? 8 : 14))
        glow.zPosition = -0.5
        root.addChild(glow)
        // Build 331: each upgrade is a complete equipment tile, not floating
        // text over scenery. A physical frame anchors illustration and stats.
        let plate = SKShapeNode(rectOf:CGSize(width:width,height:height-2),cornerRadius:14)
        plate.fillColor = SKColor(red:0.045,green:0.105,blue:0.17,alpha:0.96)
        plate.strokeColor = tint.withAlphaComponent(rank > 0 ? 0.8 : 0.42)
        plate.lineWidth = rank > 0 ? 1.8 : 1.2
        plate.zPosition = -0.2
        root.addChild(plate)
        // Inner edge and restrained material treatment: upgrades should read
        // as physical modules, not text placed directly over the hub sky.
        let inner = SKShapeNode(rectOf: CGSize(width: width - 8, height: height - 10),
                                cornerRadius: 11)
        inner.fillColor = .clear
        inner.strokeColor = SKColor(white: 1, alpha: 0.09)
        inner.lineWidth = 1
        root.addChild(inner)
        let headerBand = SKShapeNode(rectOf:CGSize(width:width-12,height:compact ? 5 : 6),cornerRadius:2)
        headerBand.position.y = height/2 - 8
        headerBand.fillColor = tint.withAlphaComponent(0.72)
        headerBand.strokeColor = .clear
        root.addChild(headerBand)
        // Progress toward the next rarity milestone. This is purely visual;
        // purchase costs, rank caps, and upgrade behavior are unchanged.
        // Gear cards use a vertical rank rail so progress never crosses
        // the benefit text or purchase button. Compact mastery cards keep
        // a short horizontal indicator above their purchase action.
        let progress = maximum ? CGFloat(1) : CGFloat(rank % 3) / 3
        if compact {
            let railWidth = width - 30
            let railY: CGFloat = -70
            let track = SKShapeNode(rectOf: CGSize(width: railWidth, height: 2),
                                    cornerRadius: 1)
            track.position = CGPoint(x: 0, y: railY)
            track.fillColor = SKColor(white: 0.32, alpha: 0.85)
            track.strokeColor = .clear
            root.addChild(track)
            if progress > 0 {
                let fill = SKShapeNode(rectOf: CGSize(width: railWidth * progress, height: 2),
                                       cornerRadius: 1)
                fill.position = CGPoint(x: -railWidth * (1 - progress) / 2, y: railY)
                fill.fillColor = tint
                fill.strokeColor = .clear
                root.addChild(fill)
            }
        } else {
            let railX = width / 2 - 12
            let railHeight: CGFloat = 66
            let track = SKShapeNode(rectOf: CGSize(width: 4, height: railHeight),
                                    cornerRadius: 2)
            track.position = CGPoint(x: railX, y: 1)
            track.fillColor = SKColor(white: 0.30, alpha: 0.85)
            track.strokeColor = .clear
            root.addChild(track)
            if progress > 0 {
                let fillHeight = railHeight * progress
                let fill = SKShapeNode(rectOf: CGSize(width: 4, height: fillHeight),
                                       cornerRadius: 2)
                fill.position = CGPoint(x: railX, y: 1 - (railHeight - fillHeight) / 2)
                fill.fillColor = tint
                fill.strokeColor = .clear
                root.addChild(fill)
            }
        }
        let iconID = id == "weapon" ? "rate" : id == "reactor" ? "reactor" : id
        let art = SKSpriteNode(texture: ProductionPresentation.abilityArtwork(iconID, tint: tint))
        art.size = CGSize(width: compact ? 86 : 104, height: compact ? 86 : 104)
        art.position = compact ? CGPoint(x: 0, y: 46) : CGPoint(x: -width/2 + 52, y: 4)
        root.addChild(art)
        // A dedicated icon socket gives each module a stronger silhouette.
        let socket = SKShapeNode(circleOfRadius: compact ? 42 : 48)
        socket.position = art.position
        socket.fillColor = tint.withAlphaComponent(0.12)
        socket.strokeColor = tint.withAlphaComponent(0.48)
        socket.lineWidth = 1.2
        socket.zPosition = art.zPosition - 0.1
        root.addChild(socket)
        // A second, offset ring and four corner bolts make each upgrade read
        // as a mounted piece of equipment instead of a flat icon card.
        let socketRing = SKShapeNode(circleOfRadius: compact ? 46 : 54)
        socketRing.position = art.position
        socketRing.fillColor = .clear
        socketRing.strokeColor = tint.withAlphaComponent(0.20)
        socketRing.lineWidth = 2
        socketRing.zPosition = art.zPosition - 0.2
        root.addChild(socketRing)
        for sideX in [-1.0, 1.0] {
            for sideY in [-1.0, 1.0] {
                let bolt = SKShapeNode(circleOfRadius: compact ? 2.2 : 2.8)
                bolt.position = CGPoint(x: CGFloat(sideX) * (width / 2 - 11),
                                        y: CGFloat(sideY) * (height / 2 - 13))
                bolt.fillColor = tint.withAlphaComponent(0.65)
                bolt.strokeColor = .clear
                root.addChild(bolt)
            }
        }
        let left = compact ? -width/2 + 8 : -width/2 + 112
        let textWidth = compact ? width-16 : width-130
        func text(_ value: String, y: CGFloat, size: CGFloat, color: SKColor = .white) {
            let label = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
            label.text = value
            label.fontSize = size
            label.fontColor = color
            label.horizontalAlignmentMode = .left
            label.position = CGPoint(x: left, y: y)
            if label.frame.width > textWidth { label.fontSize *= textWidth / label.frame.width }
            root.addChild(label)
        }
        text(title, y: compact ? -16 : 31, size: compact ? 14 : 17)
        text("\(PersistentProgression.rarity(at: rank))  ·  LV \(rank)",
             y: compact ? -32 : 14, size: 10, color: tint)
        let current: String
        let next: String
        if PersistentProgression.gear.contains(id) {
            let unit = id == "armor" ? "HP" : id == "weapon" ? "damage" : "burn damage"
            current = "+\(PersistentProgression.gearBenefit(id, rank: rank)) \(unit)"
            next = maximum ? "MAXIMUM LEVEL" : "Next: +\(PersistentProgression.gearBenefit(id, rank: rank + 1)) \(unit)"
        } else {
            switch id {
            case "chain": current = "+\(rank) damage · +\(rank/2) targets"; next = "+\(rank+1) damage · +\((rank+1)/2) targets"
            case "explosive": current = "+\(rank) damage · +\(rank*5) radius"; next = "+\(rank+1) damage · +\((rank+1)*5) radius"
            case "incendiary": current = "+\(rank) burn damage"; next = "+\(rank+1) burn damage"
            default: current = "+\(rank) orbital damage"; next = "+\(rank+1) orbital damage"
            }
        }
        text("NOW  " + current, y: compact ? -48 : -4, size: compact ? 11 : 11)
        // Make the actual benefit of the next purchase explicit, rather than
        // requiring players to compare two unlabeled stat strings.
        text(maximum ? "MAXIMUM LEVEL" : "NEXT  " + next.replacingOccurrences(of: "Next: ", with: ""), y: compact ? -62 : -20, size: 9,
             color: SKColor(white: 0.88, alpha: 1))
        let buttonY: CGFloat = compact ? -85 : -43
        let buttonWidth = compact ? width-16 : textWidth
        let buttonX = compact ? -buttonWidth/2 : left
        let frame = CGRect(x: buttonX, y: buttonY-13, width: buttonWidth, height: 28)
        let button = SKShapeNode(rect: frame, cornerRadius: 9)
        button.fillColor = affordable ? SKColor(red:0.93,green:0.74,blue:0.33,alpha:1) :
            SKColor(red:0.09,green:0.19,blue:0.24,alpha:1)
        button.strokeColor = affordable ? SKColor(white: 1, alpha: 0.45) : tint.withAlphaComponent(0.28)
        button.lineWidth = 1.3
        root.addChild(button)
        let cost = SKLabelNode(fontNamed: "AvenirNext-Bold")
        cost.text = maximum ? "MAXED" :
            (affordable ? "UPGRADE · \(permanent.cost(id)) SALVAGE" :
                "NEED \(permanent.cost(id) - permanent.salvage) MORE SALVAGE")
        cost.fontSize = compact ? 11 : 10
        if cost.frame.width > buttonWidth - 10 {
            cost.fontSize *= (buttonWidth - 10) / cost.frame.width
        }
        cost.fontColor = affordable ? SKColor(red:0.07,green:0.15,blue:0.20,alpha:1) : .lightGray
        cost.verticalAlignmentMode = .center
        cost.position = CGPoint(x: buttonX+buttonWidth/2, y: buttonY)
        root.addChild(cost)
        if affordable { overlayButtons["buy_\(id)"] = frame.offsetBy(dx: center.x, dy: center.y) }
    }

    private func showGearBay() {
        discardRunArmed = false
        phase = .gearBay
        hud.isHidden = true
        clearOverlay()
        installHubShell(active: "nav_gear")
        overlayText("ARMORY", y: 218, fontSize: 28)
        overlayText("\(permanent.salvage) SALVAGE", y: 191, fontSize: 12)
        let titles = ["PULSE RIFLE", "PILOT ARMOR", "REACTOR CORE"]
        for (index, id) in PersistentProgression.gear.enumerated() {
            installUpgradeDisplay(id: id, title: titles[index],
                center: CGPoint(x: 0, y: CGFloat(123-index*126)),
                width: min(size.width-28, 350), height: 116, compact: false)
        }
        overlayText("PERMANENT UPGRADES · EVERY RUN", y: -230, fontSize: 10)
        updateHUD()
    }

    private func showAbilityLab() {
        discardRunArmed = false
        phase = .abilityLab
        hud.isHidden = true
        clearOverlay()
        installHubShell(active: "nav_abilities")
        overlayText("ABILITY MASTERY", y: 238, fontSize: 26)
        overlayText("\(permanent.salvage) SALVAGE · PERMANENT BONUSES", y: 213, fontSize: 11)
        let titles = ["CHAIN LIGHTNING", "EXPLOSIVES", "INCENDIARY", "ORBITAL BLADES"]
        let width = min((size.width-32)/2, 172)
        for (index, id) in PersistentProgression.abilities.enumerated() {
            installUpgradeDisplay(id: id, title: titles[index],
                center: CGPoint(x: (index.isMultiple(of: 2) ? -1 : 1)*(width+8)/2,
                                y: index < 2 ? 107 : -102),
                width: width, height: 198, compact: true)
        }
        overlayText("MASTERIES BOOST SKILLS FOUND DURING RUNS", y: -227, fontSize: 10)
        updateHUD()
    }

    private func purchasePermanentUpgrade(_ id: String) {
        guard phase == .gearBay || phase == .abilityLab else { return }
        let currentScreen = phase
        guard permanent.purchase(id) else { return }
        refreshPilotAppearance()
        if currentScreen == .gearBay { showGearBay() } else { showAbilityLab() }
    }

    private func showLoadout() {
        phase = .loadout
        hud.isHidden = true
        clearOverlay()
        installHubShell(active: "nav_abilities")
        overlayText("MISSION LOADOUT", y: 162, fontSize: 23)
        overlayText("PRIMARY: AUTO RIFLE  •  ALWAYS EQUIPPED", y: 126, fontSize: 11)
        overlayText(worldWaveCount > 0
                    ? "WORLD \(worldMapIndex + 1)  •  LOCKED FOR \(worldWaveCount) ROOMS"
                    : "WORLD \(worldMapIndex + 1)  •  RESERVED", y: 99, fontSize: 12)
        overlayText("\(draftLoadout.selected.count)/3 TACTICAL ABILITIES SELECTED",
                    y: 76, fontSize: 12)
        let options: [(String, String)] = [
            ("chain", "CHAIN LIGHTNING  •  CROWDS"),
            ("explosive", "EXPLOSIVE ROUNDS  •  AREA"),
            ("incendiary", "INCENDIARY ROUNDS  •  BOSS"),
            ("orbit", "ORBITAL BLADES  •  DEFENSE")
        ]
        // Build 331: illustrated tactical modules instead of four generic
        // rectangular action buttons. The entire card remains a touch target.
        let cardWidth = min(size.width - 58, 326)
        let moduleColors: [SKColor] = [.systemCyan, .systemOrange, .systemRed, .systemPurple]
        let artIDs = ["chain", "explosive", "incendiary", "orbit"]
        for (index, option) in options.enumerated() {
            let chosen = draftLoadout.contains(option.0)
            let enabled = chosen || draftLoadout.selected.count < 3
            let y = CGFloat(42 - index * 53)
            let color = moduleColors[index]
            let card = SKNode()
            card.position = CGPoint(x: 0, y: y)
            card.zPosition = 2
            overlay.addChild(card)
            let backdrop = SKShapeNode(rectOf:CGSize(width:cardWidth,height:47),cornerRadius:12)
            backdrop.fillColor = SKColor(red:0.055,green:0.12,blue:0.20,alpha:0.94)
            backdrop.strokeColor = chosen ? color : SKColor(white:0.67,alpha:enabled ? 0.45 : 0.18)
            backdrop.lineWidth = chosen ? 2.4 : 1.1
            card.addChild(backdrop)
            let rail = SKShapeNode(rectOf:CGSize(width:4,height:32),cornerRadius:2)
            rail.position.x = -cardWidth/2 + 8
            rail.fillColor = enabled ? color : .gray
            rail.strokeColor = .clear
            card.addChild(rail)
            let artwork = SKSpriteNode(texture:ProductionPresentation.abilityArtwork(artIDs[index],tint:color))
            artwork.size = CGSize(width:41,height:41)
            artwork.position = CGPoint(x:-cardWidth/2+38,y:0)
            artwork.alpha = enabled ? 1 : 0.45
            card.addChild(artwork)
            let title = SKLabelNode(fontNamed:"AvenirNext-Heavy")
            title.text = option.1.components(separatedBy:"  •  ").first ?? option.1
            title.fontSize = 13
            title.fontColor = enabled ? .white : .gray
            title.horizontalAlignmentMode = .left
            // Keep long module names inside the selection marker on small phones.
            let availableTitleWidth = cardWidth - 67 - 43
            if title.frame.width > availableTitleWidth {
                title.fontSize *= availableTitleWidth / title.frame.width
            }
            title.position = CGPoint(x:-cardWidth/2+67,y:3)
            card.addChild(title)
            let role = SKLabelNode(fontNamed:"AvenirNext-Medium")
            role.text = option.1.components(separatedBy:"  •  ").last ?? ""
            role.fontSize = 10
            role.fontColor = color.withAlphaComponent(enabled ? 0.92 : 0.4)
            role.horizontalAlignmentMode = .left
            role.position = CGPoint(x:-cardWidth/2+67,y:-13)
            card.addChild(role)
            let marker = SKShapeNode(circleOfRadius:12)
            marker.position.x = cardWidth/2-20
            marker.fillColor = chosen ? color : SKColor(white:0.2,alpha:0.8)
            marker.strokeColor = chosen ? .white : SKColor(white:0.55,alpha:0.7)
            marker.lineWidth = 1.2
            card.addChild(marker)
            let symbol = SKLabelNode(fontNamed:"AvenirNext-Heavy")
            symbol.text = chosen ? "✓" : "+"
            symbol.fontSize = 15
            symbol.fontColor = .white
            symbol.verticalAlignmentMode = .center
            marker.addChild(symbol)
            if enabled {
                overlayButtons["pick_\(option.0)"] = CGRect(
                    x:-cardWidth/2,y:y-23.5,width:cardWidth,height:47)
            }
        }
        actionButton("LOCK LOADOUT & ENTER", key: "lock_loadout", y: -181,
                     tint: .systemGreen, enabled: draftLoadout.isReady)
        actionButton("BACK TO WORLDS", key: "back_loadout", y: -228, tint: .systemBlue)
        updateHUD()
    }

    private func toggleSpeedPreference() {
        fastForward.toggle()
        UserDefaults.standard.set(fastForward, forKey: "outpostZeroDoubleSpeed")
        updateHUD()
    }

    private func showSettings() {
        guard phase != .settings || settingsReturnPhase != .settings else { return }
        if phase != .settings {
            endRunConfirmationVisible = false
            saveRunRecovery()
            settingsReturnPhase = phase
        }
        phase = .settings
        arena.isPaused = true
        hud.isHidden = true
        lockMenuBriefly()
        clearOverlay()

        let activeRun = settingsReturnPhase == .playing || settingsReturnPhase == .gate
        // The battlefield remains visible behind a full-screen, softly tinted veil.
        overlayBackdrop.path = CGPath(roundedRect: CGRect(
            x: -size.width / 2, y: -size.height / 2,
            width: size.width, height: size.height),
            cornerWidth: 0, cornerHeight: 0, transform: nil)
        overlayBackdrop.fillColor = SKColor(red: 0.025, green: 0.07, blue: 0.10, alpha: 0.86)
        overlayBackdrop.strokeColor = .clear

        let header = SKShapeNode(rect: CGRect(x: -min(size.width - 44, 350) / 2,
                                              y: 147, width: min(size.width - 44, 350), height: 51),
                                     cornerRadius: 13)
        header.fillColor = SKColor(red: 0.95, green: 0.73, blue: 0.25, alpha: 1)
        header.strokeColor = SKColor(red: 1, green: 0.92, blue: 0.55, alpha: 1)
        header.lineWidth = 2
        overlay.addChild(header)
        let pauseTitle = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        pauseTitle.text = activeRun ? "BATTLE PAUSED" : "SETTINGS"
        pauseTitle.fontSize = 23
        pauseTitle.fontColor = SKColor(red: 0.12, green: 0.17, blue: 0.19, alpha: 1)
        pauseTitle.position = CGPoint(x: 0, y: 162)
        pauseTitle.zPosition = 2
        overlay.addChild(pauseTitle)

        if activeRun {
            overlayText("TACTICAL LOADOUT", y: 118, fontSize: 13)
            let skills = Array(lockedLoadout.selected.prefix(3))
            let names = ["chain": "CHAIN", "explosive": "BLAST",
                         "incendiary": "FIRE", "orbit": "ORBS", "frost": "FROST"]
            let skillAccents: [String: SKColor] = [
                "chain": .systemCyan, "explosive": .systemOrange,
                "incendiary": .systemRed, "orbit": .systemTeal,
                "frost": .systemBlue
            ]
            for index in 0..<3 {
                let width = min((size.width - 48) / 3, 112)
                let x = CGFloat(index - 1) * (width + 6)
                let equipped = index < skills.count
                let skill = equipped ? skills[index] : ""
                let tile = SKShapeNode(rect: CGRect(x: x - width / 2, y: 36,
                                                    width: width, height: 65), cornerRadius: 11)
                tile.fillColor = SKColor(red: 0.10, green: 0.22, blue: 0.28, alpha: 0.97)
                let accent = equipped ? (skillAccents[skill] ?? .systemPurple) : SKColor.gray
                tile.strokeColor = accent
                tile.lineWidth = equipped ? 2 : 1
                overlay.addChild(tile)

                // Distinct geometric skill emblems, not repeated letter badges.
                let emblem = SKShapeNode(circleOfRadius: 13)
                emblem.position = CGPoint(x: x, y: 78)
                emblem.fillColor = accent.withAlphaComponent(equipped ? 0.25 : 0.08)
                emblem.strokeColor = accent
                emblem.lineWidth = 1.4
                overlay.addChild(emblem)
                if equipped {
                    let glyph: SKShapeNode
                    switch skill {
                    case "chain":
                        let p = CGMutablePath()
                        p.move(to: CGPoint(x: -7, y: 6))
                        p.addLine(to: CGPoint(x: 1, y: 6))
                        p.addLine(to: CGPoint(x: -3, y: -1))
                        p.addLine(to: CGPoint(x: 7, y: -1))
                        p.addLine(to: CGPoint(x: -4, y: -8))
                        glyph = SKShapeNode(path: p)
                    case "explosive":
                        glyph = SKShapeNode(rectOf: CGSize(width: 13, height: 13), cornerRadius: 3)
                        glyph.zRotation = .pi / 4
                    case "orbit":
                        glyph = SKShapeNode(ellipseOf: CGSize(width: 19, height: 9))
                        glyph.zRotation = .pi / 5
                    case "incendiary":
                        let p = CGMutablePath()
                        p.move(to: CGPoint(x: 0, y: 9))
                        p.addQuadCurve(to: CGPoint(x: 0, y: -9), control: CGPoint(x: 13, y: -1))
                        p.addQuadCurve(to: CGPoint(x: 0, y: 9), control: CGPoint(x: -12, y: -2))
                        glyph = SKShapeNode(path: p)
                    default:
                        glyph = SKShapeNode(circleOfRadius: 5)
                    }
                    glyph.position = emblem.position
                    glyph.fillColor = accent
                    glyph.strokeColor = .white
                    glyph.lineWidth = 1.4
                    glyph.zPosition = 2
                    overlay.addChild(glyph)
                }
                let label = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
                label.text = equipped ? (names[skill] ?? skill.uppercased()) : "+ EMPTY"
                label.fontSize = 11
                label.fontColor = .white
                label.verticalAlignmentMode = .center
                label.position = CGPoint(x: x, y: 49)
                label.zPosition = 2
                overlay.addChild(label)
            }
            overlayText("MUSIC & GAMEPLAY", y: 9, fontSize: 12)
        } else {
            overlayText("AUDIO & GAMEPLAY", y: 95, fontSize: 13)
        }

        actionButton(ArcadeMusic.shared.isEnabled ? "MUSIC: ON" : "MUSIC: OFF",
                     key: "toggle_music", y: activeRun ? -32 : 42, tint: .systemTeal)
        actionButton(fastForward ? "GAME SPEED: 2×" : "GAME SPEED: 1×",
                     key: "toggle_speed", y: activeRun ? -85 : -16, tint: .systemIndigo)
        if endRunConfirmationVisible && activeRun {
            overlayText("END THIS RUN?", y: -130, fontSize: 16)
            overlayText("BANKED SALVAGE IS SAFE", y: -152, fontSize: 11)
            actionButton("CONFIRM END RUN", key: "confirm_end_run", y: -191, tint: .systemRed)
            actionButton("CANCEL", key: "cancel_end_run", y: -244, tint: .systemBlue)
        } else {
            if activeRun {
                actionButton("EXIT BATTLE", key: "end_run", y: -154, tint: .systemOrange)
            } else {
                overlayText("PREFERENCES SAVED AUTOMATICALLY", y: -83, fontSize: 11)
            }
            actionButton(activeRun ? "CONTINUE" : "BACK",
                         key: "close_settings", y: activeRun ? -216 : -143,
                         tint: .systemGreen)
        }
        updateHUD()
    }

    private func confirmEndRun() {
        guard phase == .settings, endRunConfirmationVisible,
              settingsReturnPhase == .playing || settingsReturnPhase == .gate else { return }
        // Rewards are credited to permanent progression when earned.
        // Do not bank them again here. Remove the recovery snapshot so an
        // abandoned run cannot be resumed and credited a second time.
        recovery.clear()
        endRunConfirmationVisible = false
        restart()
        showHeadquarters()
    }

    private func closeSettings() {
        endRunConfirmationVisible = false
        guard phase == .settings else { return }
        let destination = settingsReturnPhase
        switch destination {
        case .playing, .gate:
            hud.isHidden = false
            arena.isPaused = false
            clearOverlay()
            overlayBackdrop.isHidden = true
            phase = destination
            pilotShieldUntil = max(pilotShieldUntil, combatTime + 1.2)
            updateHUD()
        case .loadout: showLoadout()
        default: showReady()
        }
    }

    // A phone call, app switch or lock must never let enemies damage a
    // stationary pilot. Even after becoming active we remain paused until
    // the player explicitly taps RESUME.
    func setAppActive(_ active: Bool) {
        guard !active && (phase == .playing || phase == .gate) else { return }
        saveRunRecovery()
        interruptedReturnPhase = phase
        phase = .interrupted
        arena.isPaused = true
        lockMenuBriefly()
        clearOverlay()
        // Focused pause card leaves the room visible instead of covering
        // nearly the entire battlefield with a tall black rectangle.
        overlayBackdrop.path = CGPath(roundedRect: CGRect(
            x: -min(size.width - 28, 390) / 2, y: -155,
            width: min(size.width - 28, 390), height: 310),
            cornerWidth: 18, cornerHeight: 18, transform: nil)
        overlayText("RUN PAUSED", y: 92, fontSize: 27)
        overlayText("ROOM \(wave)  •  \(health) HP", y: 45, fontSize: 17)
        overlayText("COMBAT FROZEN UNTIL YOU RESUME", y: -9, fontSize: 12)
        actionButton("RESUME RUN", key: "resume_run", y: -86, tint: .systemTeal)
        updateHUD()
    }

    private func resumeInterruptedRun() {
        guard phase == .interrupted else { return }
        phase = interruptedReturnPhase
        arena.isPaused = false
        clearOverlay()
        overlayBackdrop.isHidden = true
        pilotShieldUntil = max(pilotShieldUntil, combatTime + 1.5)
        updateHUD()
    }

    @discardableResult
    private func enterSelectedWorld() -> Bool {
        guard phase == .ready || phase == .worldSelect,
              WorldCatalog.unlocked(worldMapIndex),
              worldMapIndex < WorldCatalog.playableCount,
              recovery.load() == nil else { return false }
        lockedLoadout = AbilityLoadout()
        draftLoadout = AbilityLoadout()
        recovery.clear()
        // Ensure newly purchased armor is active from the first room.
        health = maximumHealth
        salvageBankedThisRun = 0
        startWave()
        return true
    }

    private var authoredEnvironmentWorldID: Int? {
        guard wave > 0 else { return nil }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-captureBuild342LegacyEnvironment") { return nil }
        #endif
        let id = selectedWorld.id
        let assets: [String]
        switch id {
        case 1: assets = ToxicEnvironmentPlan.productionAssets
        case 3: assets = FrostEnvironmentPlan.productionAssets
        case 2: assets = IronEnvironmentPlan.productionAssets
        default: return nil
        }
        return assets.allSatisfy { worldOneTexture(named: $0) != nil } ? id : nil
    }

    /// A material-connected shoreline for the flagship prototype.
    /// Retain the entire wet warning footprint, but make the visible deep
    /// water break into irregular shallows at the long, cut-off edge.
    /// The authoritative polygon and sprite size are unchanged.
    private func refineFlagshipShoreline(on node:SKShapeNode,patch:TerrainHazards.Patch,
                                          displayWorld:Int) {
        guard wave == 1, !expandedArenaPreview, patch.kind != .rubble else { return }
        let w=patch.frame.width, h=patch.frame.height
        let vertices=patch.outline.map{CGPoint(x:$0.x*w,y:$0.y*h)}
        guard vertices.count >= 3, w>4, h>4 else { return }
        // Locate the two outer bank anchors and sample the actual polygon
        // between them. The bank is no longer one long vertical segment;
        // requiring that segment silently discarded the authored treatment.
        let sign:CGFloat=patch.kind == .water ? 1 : -1
        let outerX=vertices.map { $0.x*sign }.min() ?? 0
        let anchors=vertices.filter { abs($0.x*sign-outerX)<max(0.2,w*0.008) }
        guard let bottom=anchors.map({ $0.y }).min(),
              let top=anchors.map({ $0.y }).max(),
              top-bottom>h*0.48 else { return }
        let edgeX=outerX*sign
        // Find the outermost intersection with the true polygon at this
        // height, including the new recessed bays. No second hit outline.
        func bankX(_ t:CGFloat) -> CGFloat {
            if t<=0 || t>=1 { return edgeX }
            let y=bottom+(top-bottom)*t
            var outer:CGFloat?
            for i in vertices.indices {
                let a=vertices[i], b=vertices[(i+1)%vertices.count]
                guard abs(b.y-a.y)>0.0001,
                      y>=min(a.y,b.y), y<=max(a.y,b.y) else { continue }
                let x=a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y)
                let u=x*sign
                outer=min(outer ?? u,u)
            }
            return (outer ?? outerX)*sign
        }
        // Include the actual contour vertices in the samples, not only
        // uniform intervals, so the dry and wet layers follow each bay.
        func bankSamples(_ count:Int) -> [CGFloat] {
            var ts=(0...count).map { CGFloat($0)/CGFloat(count) }
            ts.append(contentsOf:vertices.compactMap { point -> CGFloat? in
                guard point.y>bottom, point.y<top else { return nil }
                return (point.y-bottom)/(top-bottom)
            })
            return Array(Set(ts)).sorted()
        }
        let span=min(w,h)
        let depth=min(15,max(4,span*0.24))
        let path=patch.outlinePath()
        let format=UIGraphicsImageRendererFormat()
        format.opaque=false
        format.scale=min(2,768/max(w,h))
        let renderer=UIGraphicsImageRenderer(size:CGSize(width:w,height:h),format:format)
        let wet:UIColor
        switch displayWorld {
        case 2: wet=UIColor(red:0.42,green:0.49,blue:0.16,alpha:1)
        case 3: wet=UIColor(red:0.45,green:0.62,blue:0.70,alpha:1)
        default: wet=UIColor(red:0.28,green:0.39,blue:0.38,alpha:1)
        }
        let material=worldOneTexture(named:"world\(displayWorld)_ground_2")?.cgImage()
        let cs=CGColorSpaceCreateDeviceRGB()
        for name in ["dimensionalLiquidIdle","dimensionalLiquidActive"] {
            guard let sprite=node.childNode(withName:name) as? SKSpriteNode,
                  let original=sprite.texture?.cgImage() else { continue }
            let active=name=="dimensionalLiquidActive"
            let composed=renderer.image { context in
                let cg=context.cgContext
                let rect=CGRect(x:0,y:0,width:w,height:h)
                UIImage(cgImage:original).draw(in:rect)
                cg.translateBy(x:w/2,y:h/2)
                cg.scaleBy(x:1,y:-1)
                cg.addPath(path)
                cg.clip()
                // A scalloped wet shelf, tapering to the ends of the
                // edge. Actual terrain detail is visible through it.
                let shelf=CGMutablePath()
                let samples=bankSamples(max(12,min(28,Int(ceil((top-bottom)/4)))))
                shelf.move(to:CGPoint(x:bankX(0),y:bottom))
                for t in samples.dropFirst() {
                    shelf.addLine(to:CGPoint(x:bankX(t),y:bottom+(top-bottom)*t))
                }
                for t in samples.reversed() {
                    let taper=sin(.pi*t)
                    let width=depth*(0.34+0.66*abs(sin(t*13.7+CGFloat(displayWorld))))*taper
                    shelf.addLine(to:CGPoint(x:bankX(t)+sign*width,y:bottom+(top-bottom)*t))
                }
                shelf.closeSubpath()
                // Show a moist, textured material transition inside the
                // boundary. Never present any part as safe dry ground.
                cg.saveGState()
                cg.addPath(shelf)
                cg.clip()
                if let material {
                    cg.setAlpha(0.55)
                    let sample=max(64,span*2.8)
                    cg.draw(material,in:CGRect(x:edgeX-sample/2,y:bottom-sample*0.15,
                                               width:sample,height:max(sample,top-bottom+8)))
                    cg.setAlpha(1)
                }
                cg.setFillColor(wet.withAlphaComponent(active ? 0.62 : 0.46).cgColor)
                cg.fill(CGRect(x:-w/2,y:-h/2,width:w,height:h))
                cg.restoreGState()
                // Soften the join without redrawing the geometric boundary
                // with a bright line. Keep the hazard readable in both states.
                cg.setLineJoin(.round)
                for i in (1...6).reversed() {
                    cg.addPath(shelf)
                    cg.setLineWidth(depth*0.48*CGFloat(i)/6)
                    cg.setStrokeColor(wet.withAlphaComponent(0.055).cgColor)
                    cg.strokePath()
                }
                // Broken small reflections along the submerged shelf,
                // suggesting depth rather than a continuous flat polygon.
                let count=max(4,min(15,Int((top-bottom)/8)))
                for j in 0..<count {
                    let t=(CGFloat(j)+0.45)/CGFloat(count)
                    let taper=sin(.pi*t)
                    let x=bankX(t)+sign*depth*(0.2+0.48*abs(sin(t*13.7+CGFloat(displayWorld))))*taper
                    let y=bottom+(top-bottom)*t
                    guard let glint=CGGradient(colorsSpace:cs,
                        colors:[wet.withAlphaComponent(0.28).cgColor,wet.withAlphaComponent(0).cgColor] as CFArray,
                        locations:[0,1]) else { continue }
                    cg.saveGState()
                    cg.translateBy(x:x,y:y)
                    cg.scaleBy(x:0.6,y:1.4)
                    cg.drawRadialGradient(glint,startCenter:.zero,startRadius:0,
                                          endCenter:.zero,endRadius:max(1.3,depth*0.21),options:[])
                    cg.restoreGState()
                }
            }
            sprite.texture=SKTexture(image:composed)
            sprite.texture?.filteringMode = .linear
        }
        // Add a wide, textured slope on the dry side. Existing ground
        // detail provides the grain; a feathered, asymmetric silhouette
        // is generated in memory and never affects collision or damage.
        if let material {
            let pad=min(26,max(10,span*0.30))
            let canvas=CGSize(width:w+2*pad,height:h+2*pad)
            let bankFormat=UIGraphicsImageRendererFormat()
            bankFormat.opaque=false
            bankFormat.scale=min(2,768/max(canvas.width,canvas.height))
            let image=UIGraphicsImageRenderer(size:canvas,format:bankFormat).image { context in
                let cg=context.cgContext
                let rect=CGRect(origin:.zero,size:canvas)
                cg.translateBy(x:canvas.width/2,y:canvas.height/2)
                cg.scaleBy(x:1,y:-1)
                cg.beginTransparencyLayer(auxiliaryInfo:nil)
                let count=max(5,min(18,Int((top-bottom)/6)))
                for j in 0..<count {
                    let t=(CGFloat(j)+0.5)/CGFloat(count)
                    let radius=pad*(0.45+0.38*abs(sin(t*19.4)))
                    let x=bankX(t)-sign*radius*0.38
                    let y=bottom+(top-bottom)*t
                    let tone=displayWorld==3 ? UIColor(red:0.72,green:0.81,blue:0.86,alpha:1)
                           : displayWorld==2 ? UIColor(red:0.38,green:0.37,blue:0.19,alpha:1)
                           : UIColor(red:0.37,green:0.28,blue:0.21,alpha:1)
                    guard let gradient=CGGradient(colorsSpace:cs,
                        colors:[tone.withAlphaComponent(0.72).cgColor,tone.withAlphaComponent(0.35).cgColor,
                                tone.withAlphaComponent(0).cgColor] as CFArray,locations:[0,0.50,1])
                    else { continue }
                    cg.saveGState()
                    cg.translateBy(x:x,y:y)
                    cg.scaleBy(x:1,y:1.18)
                    cg.drawRadialGradient(gradient,startCenter:.zero,startRadius:0,
                                          endCenter:.zero,endRadius:radius,options:[])
                    cg.restoreGState()
                }
                cg.setBlendMode(.sourceAtop)
                cg.setAlpha(0.65)
                cg.draw(material,in:CGRect(x:-canvas.width/2,y:-canvas.height/2,
                                           width:canvas.width,height:canvas.height))
                cg.setAlpha(1)
                cg.setBlendMode(.normal)
                cg.endTransparencyLayer()
                _=rect
            }
            let bank=SKSpriteNode(texture:SKTexture(image:image))
            bank.texture?.filteringMode = .linear
            bank.name="flagshipTexturedShore"
            bank.size=canvas
            bank.zPosition = -0.08
            node.addChild(bank)
        }
        // The bank needs visible structure, not another translucent wash.
        // Build a low, irregular cut rim out of the existing biome surface.
        // Its entire solid-looking portion sits outside the wet polygon;
        // the submerged shelf inside still communicates the hazard extent.
        if let material {
            let reach=min(19,max(8,span*0.30))
            let pad=reach+5
            let canvas=CGSize(width:w+pad*2,height:h+pad*2)
            let rimFormat=UIGraphicsImageRendererFormat()
            rimFormat.opaque=false
            rimFormat.scale=min(2,768/max(canvas.width,canvas.height))
            let rimImage=UIGraphicsImageRenderer(size:canvas,format:rimFormat).image { context in
                let cg=context.cgContext
                cg.translateBy(x:canvas.width/2,y:canvas.height/2)
                cg.scaleBy(x:1,y:-1)
                // Explicitly exclude every point inside the wet polygon.
                cg.addRect(CGRect(x:-canvas.width/2,y:-canvas.height/2,width:canvas.width,height:canvas.height))
                cg.addPath(path)
                cg.clip(using:.evenOdd)
                let segments=max(5,min(13,Int((top-bottom)/10)))
                let rim=CGMutablePath()
                let samples=bankSamples(segments*2)
                rim.move(to:CGPoint(x:bankX(0),y:bottom))
                for t in samples.dropFirst() {
                    rim.addLine(to:CGPoint(x:bankX(t),y:bottom+(top-bottom)*t))
                }
                for t in samples.reversed() {
                    let width=reach*sin(.pi*t)*(0.48+0.52*abs(sin(t*14.7+CGFloat(displayWorld))))
                    rim.addLine(to:CGPoint(x:bankX(t)-sign*width,y:bottom+(top-bottom)*t))
                }
                rim.closeSubpath()
                let shadow:UIColor
                let highlight:UIColor
                switch displayWorld {
                case 2:
                    shadow=UIColor(red:0.19,green:0.20,blue:0.09,alpha:1)
                    highlight=UIColor(red:0.61,green:0.57,blue:0.32,alpha:1)
                case 3:
                    shadow=UIColor(red:0.19,green:0.31,blue:0.42,alpha:1)
                    highlight=UIColor(red:0.86,green:0.93,blue:0.98,alpha:1)
                default:
                    shadow=UIColor(red:0.16,green:0.12,blue:0.09,alpha:1)
                    highlight=UIColor(red:0.58,green:0.38,blue:0.24,alpha:1)
                }
                cg.saveGState()
                cg.addPath(rim)
                cg.clip()
                let sample=max(64,span*2.1)
                cg.draw(material,in:CGRect(x:edgeX-sample/2,y:bottom-sample*0.15,
                                           width:sample,height:max(sample,top-bottom+8)))
                // Across-bank directional lighting gives a readable slope:
                // illuminated dry surface, darker material at the wet edge.
                if let slope=CGGradient(colorsSpace:cs,colors:[shadow.withAlphaComponent(0.78).cgColor,
                    highlight.withAlphaComponent(0.18).cgColor,
                    highlight.withAlphaComponent(0.48).cgColor] as CFArray,
                    locations:[0,0.45,1]) {
                    cg.drawLinearGradient(slope,start:CGPoint(x:edgeX,y:0),
                        end:CGPoint(x:edgeX-sign*reach,y:0),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
                }
                cg.setLineCap(.round)
                for j in 0..<segments {
                    let t=(CGFloat(j)+0.40)/CGFloat(segments)
                    let y=bottom+(top-bottom)*t
                    let length=reach*sin(.pi*t)*(0.30+0.20*abs(sin(t*23)))
                    let x=bankX(t)
                    cg.move(to:CGPoint(x:x-sign*length*0.20,y:y-1))
                    cg.addQuadCurve(to:CGPoint(x:x-sign*length,y:y+2.5),
                                    control:CGPoint(x:x-sign*length*0.64,y:y+0.8))
                    cg.setLineWidth(0.9)
                    cg.setStrokeColor(shadow.withAlphaComponent(0.40).cgColor)
                    cg.strokePath()
                }
                cg.restoreGState()
                // Break up the outside edge with localized soft contact,
                // leaving the existing floor visible between deposits.
                cg.setLineJoin(.round)
                for step in (1...4).reversed() {
                    cg.addPath(rim)
                    cg.setLineWidth(CGFloat(step)*1.7)
                    cg.setStrokeColor(shadow.withAlphaComponent(0.06).cgColor)
                    cg.strokePath()
                }
            }
            let rimNode=SKSpriteNode(texture:SKTexture(image:rimImage))
            rimNode.name="flagshipMaterialCutBank"
            rimNode.texture?.filteringMode = .linear
            rimNode.size=canvas
            rimNode.zPosition = -0.035
            node.addChild(rimNode)
        }
        #if DEBUG
        print("[BUILD342 SHORELINE] world=\(displayWorld) room=\(wave) vertices=\(vertices.count) bankTreatment=active")
        #endif
    }

    private func rebuildTerrainHazards() {
        hazardScenery.removeAllChildren()
        acidVisualNodes.removeAll()
        displayedAcidActive = nil
        roomHazards = TerrainHazards.patches(
            world: selectedWorld.id, room: wave, bounds: roomBounds,
            preview: ProcessInfo.processInfo.arguments.contains("-captureTerrainHazardsScreenshot"))
        if let layout = worldOneLiveLayout {
            roomHazards += layout.boundaryObstacles.map {
                TerrainHazards.Patch(kind: .rubble,
                    frame: $0.offsetBy(dx: roomBounds.minX, dy: roomBounds.minY), outline: [])
            }
        }
        let authoredWorld = authoredEnvironmentWorldID
        for (hazardIndex, patch) in roomHazards.enumerated() {
            if worldMapIndex == 0 && worldOneLiveLayout?.kind == .passage &&
                !ProcessInfo.processInfo.arguments.contains("-captureTerrainHazardsScreenshot") {
                continue // The unified renderer owns the same solid shoulder footprints.
            }
            // Shared polygon outline drives both visuals and physical
            // slowdown/damage. Only solid rubble retains the block silhouette.
            let shape = SKShapeNode(path: patch.outlinePath())
            shape.name = "terrain_\(patch.kind.rawValue)"
            shape.position = CGPoint(x: patch.frame.midX, y: patch.frame.midY)
            shape.lineWidth = 1.65
            shape.zPosition = 0
            #if DEBUG
            // Preview only; compare actual device-scale captures before replacing
            // the existing production liquid visuals. Physics remains unchanged.
            if patch.kind != .rubble && selectedWorld.id != 0 &&
                ProcessInfo.processInfo.arguments.contains("-previewDimensionalHazards"),
                DimensionalLiquidPreview.install(on: shape, patch: patch, seed: wave*31+hazardIndex) {
                if patch.kind == .acid { acidVisualNodes.append(shape) }
                hazardScenery.addChild(shape)
                continue
            }
            #endif
            if patch.kind == .acid, authoredWorld == 1,
                DimensionalLiquidPreview.install(on: shape, patch: patch,
                    seed: wave*31+hazardIndex, shoreline: .toxic) {
                refineFlagshipShoreline(on:shape,patch:patch,displayWorld:2)
                acidVisualNodes.append(shape)
                hazardScenery.addChild(shape)
                continue
            }
            if patch.kind == .water, let authoredWorld, authoredWorld == 2 || authoredWorld == 3 {
                let shoreline: DimensionalLiquidPreview.Shoreline = authoredWorld == 3 ? .ice : .metal
                if DimensionalLiquidPreview.install(on: shape, patch: patch,
                    seed: wave*31+hazardIndex, shoreline: shoreline) {
                    refineFlagshipShoreline(on:shape,patch:patch,displayWorld:authoredWorld == 3 ? 3 : 4)
                    hazardScenery.addChild(shape)
                    continue
                }
            }
            switch patch.kind {
            case .water:
                shape.fillColor = SKColor(red: 0.035, green: 0.17, blue: 0.25, alpha: 0.96)
                shape.strokeColor = SKColor(red: 0.36, green: 0.66, blue: 0.72, alpha: 0.43)
                decorateLiquidHazard(shape, kind: .water, size: patch.frame.size)
            case .acid:
                shape.fillColor = SKColor(red: 0.10, green: 0.25, blue: 0.07, alpha: 0.96)
                shape.strokeColor = SKColor(red: 0.64, green: 0.72, blue: 0.29, alpha: 0.45)
                decorateLiquidHazard(shape, kind: .acid, size: patch.frame.size)
                acidVisualNodes.append(shape)
            case .rubble:
                // The collision patch stays rectangular, but the illustration
                // reads as a damaged material object instead of a UI warning.
                shape.path = CGPath(roundedRect: CGRect(
                    x: -patch.frame.width / 2, y: -patch.frame.height / 2,
                    width: patch.frame.width, height: patch.frame.height),
                    cornerWidth: 4, cornerHeight: 4, transform: nil)
                shape.fillColor = worldMapIndex == 1
                    ? SKColor(red: 0.20, green: 0.32, blue: 0.35, alpha: 1)
                    : SKColor(red: 0.30, green: 0.33, blue: 0.29, alpha: 1)
                shape.strokeColor = worldMapIndex == 1
                    ? SKColor(red: 0.12, green: 0.23, blue: 0.26, alpha: 1)
                    : SKColor(red: 0.13, green: 0.19, blue: 0.18, alpha: 1)
                shape.lineWidth = 2
                if authoredWorld == 1,
                    let texture = worldOneTexture(named: "world2_prop_wall") {
                    hazardScenery.addChild(authoredRubble(at: shape.position, footprint: patch.frame.size,
                        texture: texture, name: "authoredToxicRubble", asset: "world2_prop_wall",
                        canvasCrop: CGRect(x: 34, y: 25, width: 444, height: 355)))
                    continue
                } else if authoredWorld == 3,
                    let texture = worldOneTexture(named: wave.isMultiple(of: 3)
                        ? "world3_prop_wreckage" : "world3_prop_ruin_wall") {
                    let crop = wave.isMultiple(of: 3)
                        ? CGRect(x: 30, y: 25, width: 452, height: 335)
                        : CGRect(x: 34, y: 29, width: 444, height: 195)
                    hazardScenery.addChild(authoredRubble(at: shape.position, footprint: patch.frame.size,
                        texture: texture, name: "authoredFrostRubble",
                        asset: wave.isMultiple(of: 3) ? "world3_prop_wreckage" : "world3_prop_ruin_wall", canvasCrop: crop))
                    continue
                } else if authoredWorld == 2,
                    let texture = worldOneTexture(named: wave.isMultiple(of: 3)
                        ? "world4_prop_scrap_heap" : "world4_prop_steel_barrier") {
                    let crop = wave.isMultiple(of: 3)
                        ? CGRect(x: 34, y: 29, width: 444, height: 278)
                        : CGRect(x: 34, y: 29, width: 444, height: 254)
                    hazardScenery.addChild(authoredRubble(at: shape.position, footprint: patch.frame.size,
                        texture: texture, name: "authoredIronRubble",
                        asset: wave.isMultiple(of: 3) ? "world4_prop_scrap_heap" : "world4_prop_steel_barrier", canvasCrop: crop))
                    continue
                } else {
                    decorateRubbleObstacle(shape, size: patch.frame.size)
                }
            }
            // Prefer authored transparent terrain illustrations when bundled.
            // They are presentation-only: the exact polygon above remains the
            // authoritative collision and damage boundary.
            if patch.kind != .rubble {
                let material = patch.kind == .acid ? "acid" : "water"
                let biome = worldMapIndex == 1 ? "toxic"
                    : (worldMapIndex == WorldCatalog.ironIndex ? "industrial" : "frost")
                let assetName = "terrain_\(biome)_\(material)_\(hazardIndex)"
                if let illustration = productionImage(named: assetName) {
                    let texture = SKTexture(image: illustration)
                    texture.filteringMode = .linear
                    let art = SKSpriteNode(texture: texture)
                    art.name = "illustratedTerrain"
                    art.size = CGSize(width: patch.frame.width * 1.14,
                                      height: patch.frame.height * 1.22)
                    art.position = CGPoint(x: 0, y: -patch.frame.height * 0.025)
                    art.zPosition = 0.9
                    shape.addChild(art)
                    // Avoid doubling up the placeholder rockwork and veins
                    // underneath a finished transparent terrain illustration.
                    for child in shape.children where child !== art {
                        child.isHidden = true
                    }
                    shape.fillColor = .clear
                    shape.strokeColor = .clear
                }
            }
            // A subdued offset shadow gives solid obstacles a grounded edge.
            // Keep liquid silhouettes unshadowed so their shorelines remain
            // aligned with the gameplay hazard polygon.
            if patch.kind == .rubble, shape.fillColor != .clear, let silhouette = shape.path {
                let groundShadow = SKShapeNode(path: silhouette)
                groundShadow.name = "rubbleContactShadow"
                groundShadow.position = CGPoint(x: shape.position.x + 4,
                                                y: shape.position.y - 6)
                groundShadow.fillColor = .black.withAlphaComponent(0.30)
                groundShadow.strokeColor = .clear
                groundShadow.zPosition = shape.zPosition - 0.1
                hazardScenery.addChild(groundShadow)
            }
            hazardScenery.addChild(shape)
            // No permanent WATER/ACID debug text. Coastline materials and
            // the pulsing hazardous edge communicate the threat in-world.
        }
    }


    private func authoredRubble(at position: CGPoint, footprint: CGSize, texture: SKTexture,
                                name: String, asset: String, canvasCrop: CGRect) -> SKNode {
        let obstacle = SKNode()
        obstacle.name = "terrain_rubble"
        obstacle.position = position
        // Crop only transparent padding. The 512px source coordinates start
        // at the lower left, as expected by SpriteKit's texture rect.
        let rect = canvasCrop.applying(CGAffineTransform(scaleX: 1.0/512, y: 1.0/512))
        let cropped = SKTexture(rect: rect, in: texture)
        cropped.filteringMode = .linear
        let art = SKSpriteNode(texture: cropped)
        art.name = name
        let scale = min(footprint.width/canvasCrop.width, footprint.height/canvasCrop.height)
        art.size = CGSize(width: canvasCrop.width*scale, height: canvasCrop.height*scale)
        art.zPosition = 0.8
        if wave == 1 && !expandedArenaPreview {
            let companion:String
            let companionCrop:CGRect
            switch name {
            case "authoredToxicRubble":
                companion="world2_prop_debris"
                companionCrop=CGRect(x:28,y:24,width:456,height:314)
            case "authoredFrostRubble":
                companion="world3_prop_snowbank"
                companionCrop=CGRect(x:25,y:25,width:462,height:173)
            default:
                companion="world4_prop_debris"
                companionCrop=CGRect(x:25,y:25,width:462,height:260)
            }
            if let detail=worldOneTexture(named:companion) {
                let trimmed=SKTexture(rect:companionCrop.applying(
                    CGAffineTransform(scaleX:1.0/512,y:1.0/512)),in:detail)
                trimmed.filteringMode = .linear
                // Two overlapping ankle-height deposits under the main
                // obstacle communicate its full occupied footprint.
                for sign:CGFloat in [-1,1] {
                    let width=footprint.width*0.47
                    let height=min(footprint.height*0.60,width*companionCrop.height/companionCrop.width)
                    let base=SKSpriteNode(texture:trimmed)
                    base.name="flagshipRubbleFoundation"
                    base.size=CGSize(width:width,height:height)
                    base.position=CGPoint(x:sign*footprint.width*0.24,
                                          y:-footprint.height*0.16)
                    base.xScale=sign
                    base.alpha=0.90
                    base.zPosition=0.32
                    obstacle.addChild(base)
                }
            }
        }
        // Contact profiles use the full source canvas. Convert its measured
        // 32px ground anchor into the cropped sprite's local coordinates.
        let contact = CGPoint(x: (256 - canvasCrop.midX) * scale,
                              y: (32 - canvasCrop.midY) * scale)
        let sourceSize = CGSize(width: 512 * scale, height: 512 * scale)
        AuthoredEnvironmentRenderer.installGroundContact(asset: asset,
            position: contact, size: sourceSize, zPosition: 0.2, in: obstacle)
        obstacle.addChild(art)
        return obstacle
    }

    /// Authored shorelines, shallow bays and reactive industrial runoff use
    /// the same polygon silhouette as game logic; all details are decorative.
    private func decorateLiquidHazard(_ pool: SKShapeNode,
                                      kind: TerrainHazards.Kind, size: CGSize) {
        let acid = kind == .acid
        let w = size.width
        let h = size.height
        let highlight = acid
            ? SKColor(red: 0.65, green: 0.88, blue: 0.29, alpha: 1)
            : SKColor(red: 0.64, green: 0.88, blue: 0.94, alpha: 1)
        let deep = acid
            ? SKColor(red: 0.05, green: 0.29, blue: 0.09, alpha: 1)
            : SKColor(red: 0.025, green: 0.23, blue: 0.36, alpha: 1)

        // Clip the interior weathering to precisely the same polygon as
        // slowdown and damage. One static crop per room section; nothing is
        // sampled or redrawn during movement/combat frames.
        guard let bankPath = pool.path else { return }

        // Recess the pool below the walkable floor. The offset dark shelf and
        // inner bevel create an isometric sidewall without changing the
        // collision polygon or covering combat telegraphs.
        let recessedWall = SKShapeNode(path: bankPath)
        recessedWall.name = "recessedTerrainSidewall"
        recessedWall.position = CGPoint(x: 0, y: -3.5)
        recessedWall.fillColor = .clear
        recessedWall.strokeColor = acid
            ? SKColor(red: 0.12, green: 0.17, blue: 0.08, alpha: 0.86)
            : SKColor(red: 0.06, green: 0.17, blue: 0.21, alpha: 0.83)
        recessedWall.lineWidth = 6.5
        recessedWall.zPosition = -0.25
        pool.addChild(recessedWall)

        // A dark inset shelf reads as the vertical cut beneath the rim,
        // rather than a second flat outline on the arena floor.
        let innerShelf = SKShapeNode(path: bankPath)
        innerShelf.name = "terrainInnerShelf"
        innerShelf.setScale(0.94)
        innerShelf.position = CGPoint(x: 0, y: -1.8)
        innerShelf.fillColor = .clear
        innerShelf.strokeColor = acid
            ? SKColor(red: 0.10, green: 0.20, blue: 0.07, alpha: 0.80)
            : SKColor(red: 0.04, green: 0.19, blue: 0.25, alpha: 0.76)
        innerShelf.lineWidth = 4
        innerShelf.zPosition = 0.08
        pool.addChild(innerShelf)

        let illuminatedRim = SKShapeNode(path: bankPath)
        illuminatedRim.name = "terrainCutEdge"
        illuminatedRim.position = CGPoint(x: 0, y: 1.6)
        illuminatedRim.fillColor = .clear
        illuminatedRim.strokeColor = acid
            ? SKColor(red: 0.56, green: 0.52, blue: 0.22, alpha: 0.58)
            : SKColor(red: 0.40, green: 0.57, blue: 0.58, alpha: 0.50)
        illuminatedRim.lineWidth = 2.3
        illuminatedRim.zPosition = 0.12
        pool.addChild(illuminatedRim)

        // Sparse surface glints break up the flat fill while staying inside
        // the liquid's silhouette. They are purely decorative and static.
        let glints = SKCropNode()
        let glintMask = SKShapeNode(path: bankPath)
        glintMask.fillColor = .white
        glintMask.strokeColor = .clear
        glints.maskNode = glintMask
        glints.zPosition = 0.16
        for index in 0..<3 {
            let glint = SKShapeNode(ellipseOf: CGSize(
                width: max(9, min(w * 0.16, 30)), height: 2.2))
            glint.position = CGPoint(x: w * (CGFloat(index) - 1) * 0.21,
                                     y: h * (index.isMultiple(of: 2) ? 0.12 : -0.16))
            glint.zRotation = -0.12
            glint.fillColor = highlight.withAlphaComponent(0.28)
            glint.strokeColor = .clear
            glints.addChild(glint)
        }
        pool.addChild(glints)

        // Small detached pools need fewer shoreline slabs: eight full-sized
        // slabs overwhelm a pocket and conceal the liquid surface.
        let compactPocket = min(w, h) < 75
        let slabCount = compactPocket ? 5 : 8
        // Directional terrain masonry: raised top faces and shaded sides.
        for index in 0..<slabCount {
            let angle = CGFloat(index) * (2 * .pi / CGFloat(slabCount))
                + (acid ? 0.18 : 0.04)
            let x = cos(angle) * w * 0.43
            let y = sin(angle) * h * 0.43
            let slabWidth = max(7, min(w, h) * (index.isMultiple(of: 3) ? 0.19 : 0.14))
            let slabHeight = max(4, slabWidth * 0.40)
            let topPath = CGMutablePath()
            topPath.move(to: CGPoint(x: -slabWidth * 0.55, y: 0))
            topPath.addLine(to: CGPoint(x: -slabWidth * 0.26, y: slabHeight * 0.65))
            topPath.addLine(to: CGPoint(x: slabWidth * 0.36, y: slabHeight * 0.55))
            topPath.addLine(to: CGPoint(x: slabWidth * 0.54, y: -slabHeight * 0.12))
            topPath.addLine(to: CGPoint(x: slabWidth * 0.12, y: -slabHeight * 0.42))
            topPath.closeSubpath()
            let shadow = SKShapeNode(path: topPath)
            shadow.position = CGPoint(x: x + 2.4, y: y - 5.5)
            shadow.fillColor = SKColor(white: 0.04, alpha: 0.54)
            shadow.strokeColor = .clear
            shadow.zPosition = 0.42
            pool.addChild(shadow)
            let side = SKShapeNode(path: topPath)
            side.position = CGPoint(x: x, y: y - 3.2)
            side.fillColor = acid
                ? SKColor(red: 0.19, green: 0.20, blue: 0.11, alpha: 1)
                : SKColor(red: 0.13, green: 0.24, blue: 0.27, alpha: 1)
            side.strokeColor = .clear
            side.zPosition = 0.43
            pool.addChild(side)
            let top = SKShapeNode(path: topPath)
            top.position = CGPoint(x: x, y: y + 1.4)
            top.fillColor = acid
                ? SKColor(red: 0.42 + CGFloat(index % 3) * 0.035,
                          green: 0.39, blue: 0.25, alpha: 1)
                : SKColor(red: 0.35, green: 0.46 + CGFloat(index % 3) * 0.025,
                          blue: 0.45, alpha: 1)
            top.strokeColor = SKColor(white: 0.80, alpha: 0.20)
            top.lineWidth = 0.8
            top.zPosition = 0.44
            pool.addChild(top)
        }

        // A translucent bank/lip extends a few points beyond the water line.
        // The physical polygon remains exact; this rim is visual sediment and
        // replaces the previous strong, continuous neon-blue/yellow outline.
        let groundBank = SKShapeNode(path: bankPath)
        groundBank.name = "softTerrainBank"
        groundBank.setScale(1.035)
        groundBank.fillColor = .clear
        groundBank.strokeColor = acid
            ? SKColor(red: 0.33, green: 0.28, blue: 0.13, alpha: 0.37)
            : SKColor(red: 0.12, green: 0.25, blue: 0.28, alpha: 0.39)
        groundBank.lineWidth = 7
        groundBank.zPosition = -0.3
        pool.addChild(groundBank)

        let textureMask = SKShapeNode(path: bankPath)
        textureMask.fillColor = .white
        textureMask.strokeColor = .clear
        let interior = SKCropNode()
        interior.name = "liquidSurfaceDetail"
        interior.maskNode = textureMask
        interior.zPosition = 0.15
        pool.addChild(interior)

        // Three broken vertical material veins run along each section.
        // For flooded terrain they are deeper channels and submerged silt;
        // for acid they are corroded runoff and oxidized chemical residue.
        for lane in 0..<3 {
            let laneOffset = CGFloat(lane) - 1
            let middleX = w * laneOffset * 0.22
            let broad: CGFloat = lane == 1 ? 0.16 : 0.12
            let ribbon = CGMutablePath()
            ribbon.move(to: CGPoint(x: middleX - w * broad / 2 - w * 0.05,
                                    y: -h * 0.56))
            ribbon.addLine(to: CGPoint(x: middleX - w * broad / 2,
                                       y: -h * 0.29))
            ribbon.addLine(to: CGPoint(x: middleX - w * broad / 2 + w * 0.06,
                                       y: -h * 0.07))
            ribbon.addLine(to: CGPoint(x: middleX - w * broad / 2 - w * 0.03,
                                       y: h * 0.19))
            ribbon.addLine(to: CGPoint(x: middleX - w * broad / 2 + w * 0.05,
                                       y: h * 0.53))
            ribbon.addLine(to: CGPoint(x: middleX + w * broad / 2 + w * 0.05,
                                       y: h * 0.53))
            ribbon.addLine(to: CGPoint(x: middleX + w * broad / 2 - w * 0.03,
                                       y: h * 0.17))
            ribbon.addLine(to: CGPoint(x: middleX + w * broad / 2 + w * 0.06,
                                       y: -h * 0.08))
            ribbon.addLine(to: CGPoint(x: middleX + w * broad / 2,
                                       y: -h * 0.31))
            ribbon.addLine(to: CGPoint(x: middleX + w * broad / 2 - w * 0.05,
                                       y: -h * 0.56))
            ribbon.closeSubpath()
            let material = SKShapeNode(path: ribbon)
            material.fillColor = (acid
                ? SKColor(red: lane == 1 ? 0.35 : 0.39,
                          green: 0.28, blue: 0.105, alpha: 0.18)
                : SKColor(red: 0.05, green: 0.17,
                          blue: lane == 1 ? 0.31 : 0.27, alpha: 0.23))
            material.strokeColor = .clear
            material.zPosition = 0.1
            interior.addChild(material)
        }

        // Small irregular mineral chips / submerged grit add texture and
        // shape without looking like circular debug markers. Deterministic
        // placement means screenshots are stable across simulator runs.
        for index in 0..<19 {
            let nx = CGFloat((index * 17 + 7) % 43) / 43 - 0.5
            let ny = CGFloat((index * 29 + 11) % 47) / 47 - 0.5
            let chipX = nx * w * 0.92
            let chipY = ny * h * 0.93
            let length = CGFloat(2 + (index % 5)) * (acid ? 1.3 : 1)
            let stroke = CGMutablePath()
            stroke.move(to: CGPoint(x: chipX, y: chipY))
            stroke.addLine(to: CGPoint(x: chipX + length,
                                       y: chipY + CGFloat(index % 3) - 1))
            if index.isMultiple(of: 3) {
                stroke.addLine(to: CGPoint(x: chipX + length * 0.65,
                                           y: chipY + CGFloat(index % 4) + 2))
            }
            let fleck = SKShapeNode(path: stroke)
            fleck.strokeColor = (acid
                ? SKColor(red: 0.85, green: 0.65, blue: 0.28, alpha: 0.27)
                : SKColor(red: 0.56, green: 0.79, blue: 0.78, alpha: 0.18))
            fleck.lineWidth = index.isMultiple(of: 4) ? 1.4 : 0.8
            fleck.fillColor = .clear
            fleck.zPosition = 0.25
            interior.addChild(fleck)
        }

        // Angular shore shelves tie the side-channel to nearby ground and
        // equipment. They render inside the clipped physical polygon, so the
        // movement lane remains open and untouched.
        for index in 0..<7 {
            let y = h * (CGFloat(index) / 6 - 0.5) * 0.75
            let innerX = w * (acid ? -0.19 : 0.17)
            let stagger = CGFloat(index % 3 - 1) * w * 0.025
            let x = innerX + stagger
            let width = w * (index.isMultiple(of: 2) ? 0.14 : 0.105)
            let shelfPath = CGMutablePath()
            shelfPath.move(to: CGPoint(x: x - width * 0.6, y: y - 4))
            shelfPath.addLine(to: CGPoint(x: x - width * 0.26, y: y + 3))
            shelfPath.addLine(to: CGPoint(x: x + width * 0.43, y: y + 2))
            shelfPath.addLine(to: CGPoint(x: x + width * 0.57, y: y - 2))
            shelfPath.closeSubpath()
            let shelf = SKShapeNode(path: shelfPath)
            shelf.fillColor = acid
                ? SKColor(red: 0.53, green: 0.34, blue: 0.18, alpha: 0.29)
                : SKColor(red: 0.38, green: 0.48, blue: 0.46, alpha: 0.25)
            shelf.strokeColor = .clear
            shelf.zPosition = 0.3
            interior.addChild(shelf)
        }

        // A narrow, quiet inner contour suggests depth without outlining the
        // entire playable section in an artificial hazard warning color.
        let shoreline = SKShapeNode(path: bankPath)
        shoreline.setScale(0.92)
        shoreline.fillColor = .clear
        shoreline.strokeColor = highlight.withAlphaComponent(0.12)
        shoreline.lineWidth = 1.3
        shoreline.zPosition = 0.2
        pool.addChild(shoreline)

        // Submerged silt / oily deposit follows the flow direction rather
        // than appearing as another floating circle.
        let depositPath = CGMutablePath()
        depositPath.move(to: CGPoint(x: -w * 0.34, y: -h * 0.32))
        depositPath.addLine(to: CGPoint(x: -w * 0.11, y: -h * 0.29))
        depositPath.addLine(to: CGPoint(x: w * 0.17, y: -h * 0.13))
        depositPath.addLine(to: CGPoint(x: w * 0.07, y: h * 0.06))
        depositPath.addLine(to: CGPoint(x: -w * 0.23, y: -h * 0.09))
        depositPath.closeSubpath()
        let deposit = SKShapeNode(path: depositPath)
        deposit.fillColor = deep.withAlphaComponent(0.27)
        deposit.strokeColor = .clear
        deposit.zPosition = 0.1
        pool.addChild(deposit)

        for index in 0..<5 {
            let span = w * (0.11 + CGFloat(index % 2) * 0.055)
            let centerX = w * (acid ? 0.17 : -0.17)
            let centerY = h * (0.37 - CGFloat(index) * 0.18)
            let line = CGMutablePath()
            line.move(to: CGPoint(x: centerX - span * 0.52,
                                  y: centerY - 1.7))
            line.addQuadCurve(
                to: CGPoint(x: centerX + span * 0.50, y: centerY + 0.2),
                control: CGPoint(x: centerX - span * 0.07,
                                 y: centerY + 3.8))
            let glint = SKShapeNode(path: line)
            glint.strokeColor = highlight.withAlphaComponent(
                index == 1 ? 0.42 : 0.25)
            glint.lineWidth = index == 1 ? 1.7 : 1.1
            glint.fillColor = .clear
            glint.zPosition = 0.4
            pool.addChild(glint)
        }

        if acid {
            // When the six-second pulse enters its damaging phase these
            // branched energy lines appear with the existing red warning rim.
            // Visibility changes only on a phase transition, never each frame.
            let veinsPath = CGMutablePath()
            veinsPath.move(to: CGPoint(x: -w * 0.29, y: h * 0.04))
            veinsPath.addLine(to: CGPoint(x: -w * 0.17, y: h * 0.17))
            veinsPath.addLine(to: CGPoint(x: -w * 0.04, y: h * 0.07))
            veinsPath.addLine(to: CGPoint(x: w * 0.12, y: h * 0.24))
            veinsPath.move(to: CGPoint(x: w * 0.09, y: h * 0.02))
            veinsPath.addLine(to: CGPoint(x: w * 0.27, y: -h * 0.09))
            let veins = SKShapeNode(path: veinsPath)
            veins.name = "acidActiveVeins"
            veins.strokeColor = SKColor(
                red: 0.87, green: 0.97, blue: 0.34, alpha: 0.80)
            veins.lineWidth = 1.8
            veins.glowWidth = 1.4
            veins.fillColor = .clear
            veins.zPosition = 1.3
            veins.isHidden = true
            pool.addChild(veins)
        }
    }

    /// Three material facets sit inside the existing rectangular rubble
    /// footprint. This is artwork only; TerrainHazards still owns collision.
    private func decorateRubbleObstacle(_ obstacle: SKShapeNode, size: CGSize) {
        let w = size.width
        let h = size.height
        let maritime = selectedWorld.biome == 1
        let rim = maritime
            ? SKColor(red: 0.55, green: 0.66, blue: 0.64, alpha: 1)
            : SKColor(red: 0.52, green: 0.57, blue: 0.45, alpha: 1)
        let rust = maritime
            ? SKColor(red: 0.56, green: 0.38, blue: 0.25, alpha: 1)
            : SKColor(red: 0.52, green: 0.32, blue: 0.17, alpha: 1)
        let deep = SKColor(red: 0.09, green: 0.16, blue: 0.17, alpha: 1)

        let upper = CGMutablePath()
        upper.move(to: CGPoint(x: -w * 0.45, y: h * 0.19))
        upper.addLine(to: CGPoint(x: -w * 0.35, y: h * 0.39))
        upper.addLine(to: CGPoint(x: w * 0.28, y: h * 0.39))
        upper.addLine(to: CGPoint(x: w * 0.44, y: h * 0.20))
        upper.addLine(to: CGPoint(x: w * 0.34, y: h * 0.08))
        upper.addLine(to: CGPoint(x: -w * 0.35, y: h * 0.08))
        upper.closeSubpath()
        let top = SKShapeNode(path: upper)
        top.fillColor = rim.withAlphaComponent(0.72)
        top.strokeColor = .clear
        top.zPosition = 0.5
        obstacle.addChild(top)

        let recess = SKShapeNode(rectOf: CGSize(
            width: w * 0.63, height: h * 0.29), cornerRadius: 3)
        recess.position = CGPoint(x: 0, y: -h * 0.17)
        recess.fillColor = deep.withAlphaComponent(0.80)
        recess.strokeColor = rim.withAlphaComponent(0.35)
        recess.lineWidth = 1
        recess.zPosition = 0.6
        obstacle.addChild(recess)

        // Sloped joints and missing corners give the block a silhouette that
        // is readable without a bright white outline or debug text.
        for side: CGFloat in [-1, 1] {
            let brace = SKShapeNode(rectOf: CGSize(
                width: max(4, w * 0.085), height: h * 0.64),
                cornerRadius: 1)
            brace.position = CGPoint(x: side * w * 0.36, y: -h * 0.04)
            brace.zRotation = side * 0.11
            brace.fillColor = rim.withAlphaComponent(side < 0 ? 0.44 : 0.28)
            brace.strokeColor = .clear
            brace.zPosition = 0.7
            obstacle.addChild(brace)

            let bolt = SKShapeNode(circleOfRadius: 2.1)
            bolt.position = CGPoint(x: side * w * 0.34, y: h * 0.17)
            bolt.fillColor = rust
            bolt.strokeColor = deep
            bolt.lineWidth = 0.7
            bolt.zPosition = 1
            obstacle.addChild(bolt)
        }
        let fracture = CGMutablePath()
        fracture.move(to: CGPoint(x: -w * 0.09, y: h * 0.31))
        fracture.addLine(to: CGPoint(x: -w * 0.02, y: h * 0.16))
        fracture.addLine(to: CGPoint(x: -w * 0.06, y: h * 0.07))
        let crack = SKShapeNode(path: fracture)
        crack.strokeColor = deep.withAlphaComponent(0.65)
        crack.lineWidth = 1.5
        crack.zPosition = 0.85
        obstacle.addChild(crack)
    }

    private func updateTerrainHazards() {
        guard !acidVisualNodes.isEmpty else { return }
        let acidOn = TerrainHazards.acidActive(at: waveElapsed)
        if displayedAcidActive != acidOn {
            displayedAcidActive = acidOn
            for shape in acidVisualNodes {
                if DimensionalLiquidPreview.updateAcid(on: shape, active: acidOn) { continue }
                // Illustrated pools must remain transparent above their
                // authored texture when the hazard toggles on/off.
                if let illustration = shape.childNode(withName: "illustratedTerrain")
                    as? SKSpriteNode {
                    shape.fillColor = .clear
                    shape.strokeColor = .clear
                    shape.glowWidth = 0
                    illustration.color = acidOn
                        ? SKColor(red: 0.72, green: 1.0, blue: 0.62, alpha: 1)
                        : .white
                    illustration.colorBlendFactor = acidOn ? 0.22 : 0
                    continue
                }
                shape.fillColor = acidOn
                    ? SKColor(red: 0.24, green: 0.70, blue: 0.16, alpha: 0.77)
                    : SKColor(red: 0.19, green: 0.43, blue: 0.13, alpha: 0.66)
                // Telegraph danger with the same toxic-green language as
                // the pool interior. Red shoreline outlines read like debug
                // collision boundaries and compete with enemy attack cues.
                shape.strokeColor = acidOn
                    ? SKColor(red: 0.77, green: 0.94, blue: 0.31, alpha: 0.86)
                    : SKColor(red: 0.64, green: 0.72, blue: 0.29, alpha: 0.45)
                shape.glowWidth = acidOn ? 1.7 : 0
                shape.childNode(withName: "acidActiveVeins")?.isHidden = !acidOn
            }
        }
        guard phase == .playing else { return }
        if TerrainHazards.acidTouches(pilot.position, patches: roomHazards, at: waveElapsed),
           combatTime >= nextAcidDamageAt {
            nextAcidDamageAt = combatTime + 1.0
            damagePilot(5)
        }
        // Enemies also take acid damage. A pilot can lure them into an active
        // pool, but damage is modest so terrain does not trivialize combat.
        if acidOn {
            var enemyDamaged = false
            for index in enemies.indices {
                let node = enemies[index].node
                let identifier = ObjectIdentifier(node)
                guard enemies[index].health > 0,
                      combatTime >= enemies[index].activeAt, !enemies[index].worldTwoBurrowed,
                      TerrainHazards.acidTouches(node.position, patches: roomHazards,
                                                at: waveElapsed),
                      combatTime >= (enemyAcidDamageAt[identifier] ?? 0) else { continue }
                enemies[index].health -= 2
                enemyDamaged = true
                enemyAcidDamageAt[identifier] = combatTime + 1.0
                impact(at: node.position, color: .systemGreen,
                       destroyed: enemies[index].health <= 0)
                EnemyCombatFeedback.hit(enemies[index].node, from: node.position)
                updateEnemyHealthBar(at: index)
            }
            if enemyDamaged { removeDefeatedEnemies() }
        }
    }

    private var reactorMovementPatch: TerrainHazards.Patch?

    private func resolvePilotMovement(from current: CGPoint, to target: CGPoint) -> CGPoint {
        var patches = roomHazards
        if defenseDevice.parent === arena, let footprint = reactorMovementPatch {
            patches.append(footprint)
            // Old saves allowed standing inside the reactor. Recover to the
            // nearest clear edge before applying ordinary swept movement.
            if footprint.contains(current, margin: 12) {
                let edge = footprint.frame.insetBy(dx: -13, dy: -13)
                let exits = [CGPoint(x: edge.minX, y: current.y),
                             CGPoint(x: edge.maxX, y: current.y),
                             CGPoint(x: current.x, y: edge.minY),
                             CGPoint(x: current.x, y: edge.maxY)]
                if let exit = exits.filter({ roomBounds.contains($0) &&
                    !TerrainHazards.blocksMovement($0, patches: patches, radius: 12)
                }).min(by: { distance($0, current) < distance($1, current) }) {
                    return exit
                }
            }
        }
        return TerrainHazards.resolveMovement(from: current, to: target,
                                               patches: patches, radius: 12)
    }

    private func updateReactorOcclusion() {
        // Health is consistently below the pilot's feet, never across the face.
        pilotHealthTrack.position = CGPoint(x: 0, y: -44)
        guard defenseDevice.parent === arena else { return }
        // Shift sideways only if the reactor occupies the same ground strip.
        if abs(pilot.position.x - defenseDevice.position.x) < 75 &&
           abs(pilot.position.y - defenseDevice.position.y) < 95 {
            let side: CGFloat = pilot.position.x < defenseDevice.position.x ? -1 : 1
            pilotHealthTrack.position.x = side * 38
        }
        // Feet are 27 points below the pilot origin; the reactor base is -37.
        let behind = pilot.position.y - 27 > defenseDevice.position.y - 37
        defenseDevice.zPosition = behind ? 10 : 8
        // Occlude naturally by depth instead of fading the entire reactor.
        // Fade only the housing near the pilot; integrity labels stay opaque.
        defenseDevice.alpha = 1
        defenseDevice.childNode(withName: "fieldReactorHousingArt")?.alpha =
            behind && abs(pilot.position.x - defenseDevice.position.x) < 65 &&
            abs(pilot.position.y - defenseDevice.position.y) < 90 ? 0.58 : 1
    }

    private func installDefenseDevice() {
        // A readable field-power reactor, not a flat blue prototype tile.
        // All parts are visual children of the unchanged objective hit target.
        // Respect the authored defense objective; retain the legacy placement
        // for other worlds, where Build 337 layouts are not active.
        let desired: CGPoint
        if let layout = worldOneLiveLayout, let objective = layout.objective {
            desired = CGPoint(x: roomBounds.minX + objective.x,
                              y: roomBounds.minY + objective.y)
        } else {
            desired = CGPoint(x: roomBounds.midX,
                              y: roomBounds.midY + roomBounds.height * 0.08)
        }
        // Extraction deliberately avoids its `near` argument by >=43 points.
        // A reactor must use the exact authored objective, not that portal rule.
        if worldOneLiveLayout?.kind == .defense {
            defenseDevice.position = desired
        } else {
            defenseDevice.position = TerrainHazards.extractionPosition(
                near: desired, in: roomBounds, patches: roomHazards)
        }
        // Collision in pilot-origin coordinates: the visible feet sit at -27.
        // Only the grounded base blocks walking, not the tall illustration.
        reactorMovementPatch = TerrainHazards.Patch(kind: .rubble,
            frame: CGRect(x: defenseDevice.position.x - 48,
                          y: defenseDevice.position.y - 24,
                          width: 96, height: 28), outline: [])
        defenseDevice.name = "fieldReactorDefenseObjective"
        defenseDevice.fillColor = .clear
        defenseDevice.strokeColor = .clear
        defenseDevice.lineWidth = 0
        defenseDevice.zPosition = 8
        defenseDevice.removeAllChildren()
        if worldMapIndex == 0 {
            let terrace = SKNode()
            terrace.name = "reactorStoneTerrace"
            terrace.zPosition = -3
            for row in 0..<3 {
                for column in 0..<4 {
                    let slab = SKShapeNode(path: BattlefieldArt.terrainShape(
                        width: 35, height: 18, variation: row * 4 + column))
                    slab.position = CGPoint(x: CGFloat(column) * 34 - 51 + CGFloat(row % 2) * 7,
                                            y: CGFloat(row) * 16 - 54)
                    slab.fillColor = SKColor(red: 0.36, green: 0.39, blue: 0.31, alpha: 0.72)
                    slab.strokeColor = SKColor(red: 0.16, green: 0.24, blue: 0.16, alpha: 0.52)
                    slab.lineWidth = 1
                    terrace.addChild(slab)
                }
            }
            defenseDevice.addChild(terrace)
        }

        let shadow = SKShapeNode(ellipseOf: CGSize(width: 110, height: 27))
        shadow.name = "reactorGroundContact"
        shadow.position = CGPoint(x: 6, y: -46)
        shadow.fillColor = .black.withAlphaComponent(0.50)
        shadow.strokeColor = .clear
        shadow.zPosition = -2
        defenseDevice.addChild(shadow)

        // Soft ground-level ambient occlusion ties the reactor to authored
        // terrain without adding an oversized glowing gameplay indicator.
        let contactShade = SKShapeNode(ellipseOf: CGSize(width: 88, height: 17))
        contactShade.name = "reactorContactShade"
        contactShade.position = CGPoint(x: 0, y: -43)
        contactShade.fillColor = .black.withAlphaComponent(0.24)
        contactShade.strokeColor = .clear
        contactShade.zPosition = -1.5
        defenseDevice.addChild(contactShade)

        let footplate = SKShapeNode(rectOf: CGSize(width: 96, height: 23), cornerRadius: 7)
        footplate.position.y = -37
        footplate.fillColor = SKColor(red: 0.17, green: 0.26, blue: 0.29, alpha: 1)
        footplate.strokeColor = SKColor(red: 0.41, green: 0.59, blue: 0.63, alpha: 1)
        footplate.lineWidth = 2
        footplate.zPosition = -1
        defenseDevice.addChild(footplate)

        // Anchoring hardware visually connects the reactor to the floor,
        // instead of leaving the tall sprite floating above its contact shadow.
        for side: CGFloat in [-1, 1] {
            let anchor = SKShapeNode(rectOf: CGSize(width: 18, height: 14), cornerRadius: 3)
            anchor.name = "reactorFloorAnchor"
            anchor.position = CGPoint(x: side * 38, y: -40)
            anchor.fillColor = SKColor(red: 0.29, green: 0.40, blue: 0.43, alpha: 1)
            anchor.strokeColor = SKColor(red: 0.55, green: 0.66, blue: 0.67, alpha: 1)
            anchor.lineWidth = 1.5
            anchor.zPosition = 0
            defenseDevice.addChild(anchor)

            let bolt = SKShapeNode(circleOfRadius: 2.5)
            bolt.position = CGPoint(x: side * 38, y: -40)
            bolt.fillColor = .black.withAlphaComponent(0.8)
            bolt.strokeColor = .clear
            bolt.zPosition = 1
            defenseDevice.addChild(bolt)
        }

        let chassis = SKShapeNode(rectOf: CGSize(width: 67, height: 77), cornerRadius: 12)
        chassis.name = "reactorArmorChassis"
        chassis.fillColor = SKColor(red: 0.13, green: 0.20, blue: 0.25, alpha: 1)
        chassis.strokeColor = SKColor(red: 0.40, green: 0.57, blue: 0.62, alpha: 1)
        chassis.lineWidth = 3
        chassis.zPosition = 1
        defenseDevice.addChild(chassis)

        let upperCap = SKShapeNode(rectOf: CGSize(width: 53, height: 12), cornerRadius: 4)
        upperCap.position = CGPoint(x: 0, y: 30)
        upperCap.fillColor = SKColor(red: 0.50, green: 0.66, blue: 0.69, alpha: 1)
        upperCap.strokeColor = .clear
        upperCap.zPosition = 2
        defenseDevice.addChild(upperCap)

        for side: CGFloat in [-1, 1] {
            let armor = SKShapeNode(rectOf: CGSize(width: 16, height: 61), cornerRadius: 4)
            armor.position = CGPoint(x: side * 34, y: -4)
            armor.zRotation = side * 0.08
            armor.fillColor = SKColor(red: 0.28, green: 0.39, blue: 0.44, alpha: 1)
            armor.strokeColor = SKColor(red: 0.52, green: 0.64, blue: 0.66, alpha: 1)
            armor.lineWidth = 1.5
            armor.zPosition = 3
            defenseDevice.addChild(armor)

            for index in 0..<3 {
                let vent = SKShapeNode(rectOf: CGSize(width: 8, height: 3), cornerRadius: 1)
                vent.position = CGPoint(x: side * 34, y: CGFloat(index * 11) - 17)
                vent.fillColor = SKColor(red: 0.05, green: 0.12, blue: 0.16, alpha: 1)
                vent.strokeColor = .clear
                vent.zPosition = 4
                defenseDevice.addChild(vent)
            }
            let bolt = SKShapeNode(circleOfRadius: 3)
            bolt.position = CGPoint(x: side * 28, y: 31)
            bolt.fillColor = .systemYellow
            bolt.strokeColor = .black
            bolt.lineWidth = 1
            bolt.zPosition = 5
            defenseDevice.addChild(bolt)
        }

        let socket = SKShapeNode(circleOfRadius: 24)
        socket.fillColor = SKColor(red: 0.025, green: 0.10, blue: 0.16, alpha: 1)
        socket.strokeColor = SKColor(red: 0.45, green: 0.75, blue: 0.80, alpha: 1)
        socket.lineWidth = 4
        socket.zPosition = 4
        defenseDevice.addChild(socket)

        let housingImage = productionImage(named: "outpost_zero_reactor_approved_transparent")
            ?? productionImage(named: "field_reactor_polished")
        if let image = housingImage {
            // Keep the old chassis as a fallback, but render the authored
            // housing as one proportional image in the same depth band.
            for child in defenseDevice.children where child !== shadow {
                child.isHidden = true
            }
            let housing = SKSpriteNode(texture: SKTexture(image: image))
            housing.name = "fieldReactorHousingArt"
            // Keep the visible housing close to the 96-point grounded
            // collision base. The previous 150-point sprite overhung the
            // blocking footprint and visually swallowed nearby pilots.
            housing.size = CGSize(width: 124, height: 120)
            // Visible base meets the existing grounded movement footprint.
            housing.position.y = -7
            housing.zPosition = 4
            defenseDevice.addChild(housing)
        }
        let core = SKShapeNode(circleOfRadius: 15)
        core.name = "fieldReactorCore"
        core.position.y = 0
        // The approved artwork already contains the illuminated energy chamber.
        // Do not cover it with a second flat, procedural circle.
        core.isHidden = housingImage != nil
        core.fillColor = SKColor(red: 0.18, green: 0.80, blue: 0.96, alpha: 1)
        core.strokeColor = .white.withAlphaComponent(0.90)
        core.lineWidth = 2
        core.glowWidth = 5
        core.zPosition = 5
        defenseDevice.addChild(core)
        core.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.65, duration: 0.65),
            .fadeAlpha(to: 1, duration: 0.65)
        ])), withKey: "reactorEnergyPulse")

        let lens = SKShapeNode(circleOfRadius: 6)
        lens.fillColor = .white.withAlphaComponent(0.80)
        lens.strokeColor = .clear
        core.addChild(lens)

        let label = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        label.name = "fieldReactorLabel"
        label.text = "REACTOR INTEGRITY"
        label.fontSize = 9
        label.fontColor = .white
        label.position.y = 115
        label.verticalAlignmentMode = .center
        label.zPosition = 7
        defenseDevice.addChild(label)

        let track = SKShapeNode(rectOf: CGSize(width: 76, height: 8), cornerRadius: 4)
        track.name = "fieldReactorIntegrityTrack"
        track.fillColor = .black.withAlphaComponent(0.85)
        track.strokeColor = SKColor(white: 0.63, alpha: 1)
        track.lineWidth = 1.5
        track.position = CGPoint(x: 0, y: 96)
        track.zPosition = 7
        defenseDevice.addChild(track)
        defenseIntegrityBar.position = track.position
        defenseIntegrityBar.zPosition = 8
        defenseIntegrityBar.fillColor = .systemGreen
        defenseIntegrityBar.strokeColor = .clear
        // A prior secured defense hides this reused node; a new mission
        // must always expose its integrity indicator again.
        defenseIntegrityBar.isHidden = false
        defenseIntegrityBar.path = CGPath(
            roundedRect: CGRect(x: -37, y: -3, width: 74, height: 6),
            cornerWidth: 3, cornerHeight: 3, transform: nil)
        defenseDevice.addChild(defenseIntegrityBar)
        // Keep the whole chassis in one depth band relative to pilot artwork.
        // Child z values otherwise cross the pilot even when the parent is behind.
        for child in defenseDevice.children { child.zPosition *= 0.01 }
        arena.addChild(defenseDevice)
        updateReactorOcclusion()
        updateDefenseDeviceDisplay()
    }

    private func markDefenseDeviceResolved() {
        guard activeEncounter == .equipmentDefense else { return }
        defenseDevice.children.filter { $0.name == "fieldReactorHitLabel" }
            .forEach { $0.removeFromParent() }
        let secured = defenseIntegrity > 0
        let core = defenseDevice.childNode(withName: "fieldReactorCore") as? SKShapeNode
        core?.removeAction(forKey: "reactorEnergyPulse")
        core?.removeAction(forKey: "objectiveHit")
        core?.fillColor = secured ? SKColor(red: 0.25, green: 0.78, blue: 0.53, alpha: 1)
            : SKColor(red: 0.25, green: 0.10, blue: 0.08, alpha: 1)
        core?.strokeColor = secured ? .systemGreen : .systemOrange
        core?.alpha = 1
        (defenseDevice.childNode(withName: "fieldReactorLabel") as? SKLabelNode)?
            .text = secured ? "SECURED" : "BONUS LOST"
        (defenseDevice.childNode(withName: "fieldReactorLabel") as? SKLabelNode)?
            .fontColor = secured ? .systemGreen : .systemOrange
        // The approved housing includes a baked-in blue glow. Dim and tint
        // that actual sprite on failure; changing only the hidden core had
        // left a fully powered-looking reactor after destruction.
        if let housing = defenseDevice.childNode(withName: "fieldReactorHousingArt") as? SKSpriteNode {
            housing.color = secured
                ? SKColor(red: 0.12, green: 0.92, blue: 0.43, alpha: 1)
                : SKColor(red: 0.48, green: 0.20, blue: 0.15, alpha: 1)
            housing.colorBlendFactor = secured ? 0.48 : 0.88
            housing.alpha = secured ? 1 : 0.66
        }
        defenseDevice.childNode(withName: "fieldReactorIntegrityTrack")?.isHidden = true
        defenseIntegrityBar.isHidden = true
    }

    private func updateDefenseDeviceDisplay() {
        let ratio = CGFloat(max(0, defenseIntegrity)) /
            CGFloat(EquipmentDefenseRules.maximumIntegrity)
        defenseIntegrityBar.xScale = max(0.001, ratio)
        defenseIntegrityBar.fillColor = ratio > 0.5 ? .systemGreen :
            (ratio > 0.25 ? .systemYellow : .systemRed)
        let critical = EquipmentDefenseRules.criticalIntegrity(defenseIntegrity)
        if let label = defenseDevice.childNode(withName: "fieldReactorLabel") as? SKLabelNode {
            label.text = "\(critical ? "CRITICAL" : "INTEGRITY")  \(defenseIntegrity)/\(EquipmentDefenseRules.maximumIntegrity)"
            label.fontColor = critical ? .systemRed : .white
        }
        if let core = defenseDevice.childNode(withName: "fieldReactorCore") as? SKShapeNode {
            core.fillColor = critical ? .systemOrange :
                SKColor(red: 0.18, green: 0.80, blue: 0.96, alpha: 1)
            core.strokeColor = critical ? .systemRed : .systemCyan
            core.glowWidth = critical ? 6 : 3
            core.alpha = critical ? 0.85 : 1
        }
        // Persistent critical warning remains visible between individual
        // hits; the animation is keyed so repeated HUD refreshes cannot stack.
        if critical {
            if defenseDevice.action(forKey: "criticalReactorPulse") == nil {
                defenseDevice.run(.repeatForever(.sequence([
                    .fadeAlpha(to: 0.72, duration: 0.28),
                    .fadeAlpha(to: 1.0, duration: 0.28)
                ])), withKey: "criticalReactorPulse")
            }
        } else {
            defenseDevice.removeAction(forKey: "criticalReactorPulse")
            defenseDevice.alpha = 1
        }
        updateHUD()
    }

    private func damageDefenseDevice() {
        guard phase == .playing && activeEncounter == .equipmentDefense &&
              combatTime >= nextDefenseHitAt && defenseIntegrity > 0 else { return }
        nextDefenseHitAt = combatTime + EquipmentDefenseRules.hitCooldown
        defenseIntegrity = EquipmentDefenseRules.applyHit(integrity: defenseIntegrity)
        let core = defenseDevice.childNode(withName: "fieldReactorCore")
        // Keep damage feedback on the reactor itself. The former orange
        // ground ring read as a second objective beneath the authored housing.
        core?.removeAction(forKey: "objectiveHit")
        core?.run(.sequence([.fadeAlpha(to: 0.2, duration: 0.08),
                             .fadeAlpha(to: 1, duration: 0.18)]), withKey: "objectiveHit")
        // Make each earned hit conspicuous without flashing the entire screen
        // or altering the reactor's gameplay collision area.
        let hitLabel = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        hitLabel.name = "fieldReactorHitLabel"
        hitLabel.text = "REACTOR -\(EquipmentDefenseRules.hitDamage) HP"
        hitLabel.fontColor = .systemOrange
        hitLabel.fontSize = 12
        hitLabel.position = CGPoint(x: 0, y: 82)
        hitLabel.zPosition = 12
        defenseDevice.addChild(hitLabel)
        hitLabel.run(.sequence([
            .group([.moveBy(x: 9, y: 24, duration: 0.56),
                    .fadeOut(withDuration: 0.56)]),
            .removeFromParent()
        ]))
        updateDefenseDeviceDisplay()
        if EquipmentDefenseRules.fails(integrity: defenseIntegrity) {
            completeWave()
        } else {
            saveRunRecovery()
        }
    }

    private func startWave() {
        arena.isHidden = false
        settingsShortcut.isHidden = false
        hud.isHidden = false
        // Returning from Home/World Map must restore the actual playable
        // pilot, not just the home preview art.
        pilot.isHidden = false
        if wave > 0 && wave < worldWaveCount && !gateUnlocked {
            showZoneGate()
            return
        }
        gateUnlocked = false
        // Keep the exit hidden during combat; the gate only appears after
        // the room is cleared, avoiding a distracting LOCKED banner.
        passageGate.isHidden = true
        passageGate.fillColor = .clear
        (passageGate.children.first(where: { $0 is SKLabelNode }) as? SKLabelNode)?.text = "LOCKED"
        passageGate.childNode(withName: "gateArrow")?.isHidden = true
        passageGate.removeAllActions()
        passageGate.childNode(withName: "portalRecessEnergy")?.removeAllActions()
        passageGate.childNode(withName: "portalRecessEnergy")?.alpha = 1
        passageGate.childNode(withName: "gateArrow")?.removeAllActions()
        passageGate.childNode(withName: "gateArrow")?.position = CGPoint(x: 0, y: -24)
        passageGate.alpha = 1
        guard wave < worldWaveCount else {
            showWorldCompleteSummary()
            return
        }
        phase = .playing
        arena.isPaused = false
        factionBossDefeatUntil = 0
        clearHostileAttacks()
        defenseDevice.removeFromParent()
        // Surviving enemies cannot accompany a departing pilot. Discard
        // without treating them as kills or paying extra XP/coins.
        for enemy in enemies { enemy.node.removeFromParent() }
        enemies.removeAll()
        for drop in xpDrops { drop.node.removeFromParent() }
        xpDrops.removeAll()
        arena.enumerateChildNodes(withName: "enemyDefeatVisual") { node, _ in node.removeFromParent() }
        bossNode = nil
        guardianArmorBroken = false
        guardianSupportDeployed = false
        scrapyardWardenEnraged = false
        guardianTransitionUntil = 0
        pendingFlankSwarm = nil
        qaFlankDue = nil
        arena.children.filter { $0.name == "flankSwarmWarning" }
            .forEach { $0.removeFromParent() }
        burns.removeAll()
        chilledUntil.removeAll()
        lastOrbitalHit.removeAll()
        // Hit throttles are keyed by enemy node identity. Reset them between
        // rooms so no defeated enemy or stale node survives in cooldown maps.
        lastEnergyWheelHit.removeAll()
        enemyAcidDamageAt.removeAll()
        roomCleared = false
        checkpointUsed = false
        checkpointPresented = false
        ArcadeMusic.shared.play(wave + 1 == worldWaveCount ? .boss : .forest)
        heldTouch = nil
        aimPoint = nil
        movementTarget = nil
        movementOrigin = nil
        pilot.position = entryPoint
        pilotGun.zRotation = 0
        pilotShieldUntil = combatTime + 1.2
        lastShot = combatTime
        nextBladeArcAt = combatTime + 0.7
        clearOverlay()
        overlayBackdrop.isHidden = true
        wave += 1
        let scheduled = SurvivalEncounterRules.kind(world: worldMapIndex, room: wave)
        activeEncounter = scheduled == .survival || scheduled == .equipmentDefense
            ? scheduled : .tactical
        // Authored room geometry now drives live movement bounds and camera.
        // Keep the QA outline opt-in; it must not appear in release gameplay.
        #if DEBUG
        arena.childNode(withName: "build337LayoutReview")?.removeFromParent()
        if ProcessInfo.processInfo.arguments.contains("-reviewBuild337Layouts"),
           let planned = worldOneLiveLayout {
            let review = WorldOneLayoutReview.make(planned)
            review.position = roomBounds.origin
            arena.addChild(review)
        }
        #endif
        // Only explicit expanded-arena review fixtures may retain a large
        // camera in a tactical room; live survival -> tactical must reset it.
        let retainQACamera = ProcessInfo.processInfo.arguments.contains {
            $0.hasPrefix("-captureExpandedArena") ||
                $0 == "-captureSurvivalSwarmFrames"
        }
        expandedArenaPreview = activeEncounter == .survival || retainQACamera
        arena.childNode(withName: "expandedArenaPreviewGround")?.removeFromParent()
        if expandedArenaPreview && worldMapIndex != 0 { installArenaPreviewGround() }
        pilot.position = entryPoint
        updateArenaCamera(delta: 1)
        // Seat the exit against the far boundary rather than in the arena center.
        passageGate.position = authoredGatePosition
        extractionPortal.isHidden = true
        checkpointButton.position = CGPoint(
            x: size.width / 2, y: RoomRules.bounds(for: size).minY + 25)
        if !isCaptureMode {
            _ = WorldCatalog.recordBestRoom(worldMapIndex, room: wave)
        }
        roomSalvageEarned = 0
        roomSalvageRecoveredCredit = 0
        roomCoinsEarned = 0
        roomCoinsRecoveredCredit = 0
        roomXPEarned = 0
        roomXPRecoveredCredit = 0
        controlsHint.removeAllActions()
        controlsHint.isHidden = wave != 1
        controlsHint.alpha = 1
        if wave == 1 {
            controlsHint.run(.sequence([.wait(forDuration: 3.0),
                                        .fadeOut(withDuration: 0.5)]))
        }
        warning.removeAllActions()
        warning.isHidden = true
        warning.alpha = 1
        // Extraction banners must never leak into the next tactical room.
        zoneBanner.removeAllActions()
        zoneBanner.text = ""
        zoneBanner.alpha = 0
        zoneBanner.position = CGPoint(x: size.width / 2, y: size.height - 216)
        let activeZone = min((wave - 1) / 5, 3)
        backgroundColor = worldColor(for: activeZone)
        updateZoneScenery(activeZone)
        rebuildTerrainHazards()
        // The authored root is now installed, including on the first room.
        if hasAuthoredTacticalScenery { updateArenaCamera(delta: 1) }
        defenseIntegrity = EquipmentDefenseRules.maximumIntegrity
        nextDefenseHitAt = combatTime + 1.5
        if activeEncounter == .equipmentDefense { installDefenseDevice() }
        if qaStationaryRun || qaMovingRun {
            qaRecordState("enter")
            print("[PHASE4 ROOM] entered=\(wave) encounter=\(activeEncounter) hp=\(health) level=\(progress.level)")
            fflush(stdout)
        }
        nextAcidDamageAt = combatTime + 1.0
        enemyAcidDamageAt.removeAll()
        if wave == 1 || (wave - 1) % 5 == 0 || wave == worldWaveCount || roomBossName != nil ||
           [4, 9, 14, 19].contains(wave) {
            zoneBanner.removeAllActions()
            let labels: [String]
            switch selectedWorld.biome {
            case 2: labels = ["TOXIC PERIMETER", "CORROSIVE PASS", "WASTE PROCESSING", "TYRANT NEST"]
            case 1: labels = ["IRON APPROACH", "COOLANT CHANNEL", "FORGE WORKS", "WARFORGE PLATFORM"]
            case 4: labels = ["FROZEN PASS", "ICEBOUND RELAY", "GLACIAL TRENCH", "WRAITH SANCTUM"]
            default: labels = zoneNames
            }
            zoneBanner.text = wave == worldWaveCount || roomBossName != nil
                ? "BOSS: \(roomBossName ?? selectedWorld.boss)"
                : ([4, 9, 14, 19].contains(wave)
                    ? EncounterDirector.title(room: wave)
                    : labels[activeZone])
            zoneBanner.fontColor = wave == worldWaveCount ? .systemYellow : .white
            zoneBanner.alpha = 1
            zoneBanner.run(.sequence([.wait(forDuration: 1.6), .fadeOut(withDuration: 0.5)]))
        }
        spawned = 0
        // Boss rooms contain exactly one boss. Phase-two escorts are
        // spawned explicitly and must not be counted as extra bosses.
        waveTarget = CampaignPacing.targetEnemies(room: wave, world: worldMapIndex)
        if activeEncounter == .equipmentDefense {
            zoneBanner.text = "PROTECT THE FIELD REACTOR"
            zoneBanner.fontColor = .systemCyan
            zoneBanner.alpha = 1
            zoneBanner.run(.sequence([.wait(forDuration: 2), .fadeOut(withDuration: 0.5)]))
        }
        if activeEncounter == .survival {
            zoneBanner.text = "SURVIVE • HOLD THE ARENA"
            zoneBanner.fontColor = .systemCyan
            zoneBanner.alpha = 1
            zoneBanner.run(.sequence([
                .wait(forDuration: 2.0), .fadeOut(withDuration: 0.5)
            ]))
        }
        survivalSpawnPhaseFinished = false
        // Shorten the empty opening without increasing enemy count or attack damage.
        spawnClock = 0.9
        waveElapsed = 0
        streak = 0
        updateHUD()
        saveRunRecovery()
    }

    private func worldColor(for zone: Int) -> SKColor {
        if worldMapIndex == 0 { return zoneColors[min(3, max(0, zone))] }
        if selectedWorld.biome == 4 { return SKColor(red: 0.16, green: 0.30, blue: 0.44, alpha: 1) }
        let colors: [SKColor] = selectedWorld.biome == 1 ? [
            SKColor(red: 0.11, green: 0.22, blue: 0.29, alpha: 1),
            SKColor(red: 0.10, green: 0.20, blue: 0.25, alpha: 1),
            SKColor(red: 0.13, green: 0.19, blue: 0.24, alpha: 1),
            SKColor(red: 0.13, green: 0.18, blue: 0.27, alpha: 1)
        ] : [
            SKColor(red: 0.22, green: 0.26, blue: 0.13, alpha: 1),
            SKColor(red: 0.25, green: 0.22, blue: 0.12, alpha: 1),
            SKColor(red: 0.21, green: 0.22, blue: 0.17, alpha: 1),
            SKColor(red: 0.21, green: 0.18, blue: 0.18, alpha: 1)
        ]
        return colors[min(3, max(0, zone))]
    }



    /// Edge-only containment machinery. Decorative shapes carry no physics
    /// bodies and cannot interfere with environmental hazard telegraphs.
    private func addToxicEdgeProp(to prop: SKShapeNode, index: Int,
                                  leftSide: Bool, guardian: Bool) {
        prop.fillColor = .clear
        prop.strokeColor = .clear
        let dark = SKColor(red: 0.15, green: 0.21, blue: 0.20, alpha: 1)
        let steel = SKColor(red: 0.34, green: 0.40, blue: 0.36, alpha: 1)
        let light = SKColor(red: 0.52, green: 0.60, blue: 0.46, alpha: 1)
        let rust = SKColor(red: 0.54, green: 0.30, blue: 0.15, alpha: 1)
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 45, height: 12))
        shadow.fillColor = SKColor.black.withAlphaComponent(0.32)
        shadow.strokeColor = .clear
        shadow.position = CGPoint(x: 3, y: -17)
        shadow.zPosition = -0.6
        prop.addChild(shadow)
        if index % 3 == 0 {
            // Faceted containment tank with shaded side and oxidized seam.
            let tank = SKShapeNode(rectOf: CGSize(width: 29, height: 41),
                                   cornerRadius: 5)
            tank.fillColor = steel
            tank.strokeColor = dark
            tank.lineWidth = 2
            tank.zRotation = leftSide ? -0.09 : 0.09
            tank.zPosition = 0.5
            prop.addChild(tank)
            let side = SKShapeNode(rectOf: CGSize(width: 9, height: 34))
            side.fillColor = dark.withAlphaComponent(0.45)
            side.strokeColor = .clear
            side.position.x = 9
            tank.addChild(side)
            let cap = SKShapeNode(ellipseOf: CGSize(width: 29, height: 8))
            cap.fillColor = light
            cap.strokeColor = dark
            cap.lineWidth = 1
            cap.position.y = 19
            tank.addChild(cap)
            let seam = SKShapeNode(rectOf: CGSize(width: 29, height: 6))
            seam.fillColor = rust.withAlphaComponent(0.77)
            seam.strokeColor = .clear
            seam.position.y = -8
            tank.addChild(seam)
        } else if index % 3 == 1 {
            // Broken ventilation box with dark grille and corroded lip.
            let housing = SKShapeNode(rectOf: CGSize(width: 47, height: 29),
                                      cornerRadius: 3)
            housing.fillColor = dark
            housing.strokeColor = light.withAlphaComponent(0.76)
            housing.lineWidth = 2
            housing.zPosition = 0.5
            prop.addChild(housing)
            let grille = SKShapeNode(rectOf: CGSize(width: 32, height: 17),
                                     cornerRadius: 2)
            grille.fillColor = SKColor(red: 0.07, green: 0.13,
                                      blue: 0.12, alpha: 1)
            grille.strokeColor = rust.withAlphaComponent(0.65)
            grille.lineWidth = 1
            housing.addChild(grille)
            for slat in -1...1 {
                let vent = SKShapeNode(rectOf: CGSize(width: 4, height: 13))
                vent.fillColor = steel
                vent.strokeColor = .clear
                vent.position.x = CGFloat(slat) * 9
                grille.addChild(vent)
            }
            let corrosion = SKShapeNode(rectOf: CGSize(width: 26, height: 3))
            corrosion.fillColor = rust
            corrosion.strokeColor = .clear
            corrosion.position = CGPoint(x: leftSide ? -6 : 6, y: 11)
            housing.addChild(corrosion)
        } else {
            // Leaning pipeline fragments, with exposed joint rings.
            let pipe = SKShapeNode(rectOf: CGSize(width: 51, height: 10),
                                   cornerRadius: 2)
            pipe.fillColor = steel
            pipe.strokeColor = dark
            pipe.lineWidth = 1.8
            pipe.zRotation = leftSide ? 0.20 : -0.20
            pipe.zPosition = 0.5
            prop.addChild(pipe)
            let ring = SKShapeNode(rectOf: CGSize(width: 8, height: 17),
                                   cornerRadius: 1)
            ring.fillColor = light
            ring.strokeColor = dark
            ring.lineWidth = 1
            ring.position.x = leftSide ? 16 : -16
            pipe.addChild(ring)
            let stain = SKShapeNode(rectOf: CGSize(width: 28, height: 3))
            stain.fillColor = rust.withAlphaComponent(0.87)
            stain.strokeColor = .clear
            stain.position = CGPoint(x: 2, y: -2)
            pipe.addChild(stain)
        }
        if guardian {
            // Existing guardian warning beacon is layered separately.
            let marking = SKShapeNode(rectOf: CGSize(width: 27, height: 3),
                                      cornerRadius: 1)
            marking.fillColor = SKColor(red: 0.73, green: 0.52,
                                        blue: 0.17, alpha: 0.80)
            marking.strokeColor = .clear
            marking.position.y = -18
            marking.zPosition = 0.8
            prop.addChild(marking)
        }
    }

    /// Maritime silhouettes have a low node count and stay at the sides.
    /// No added collision shapes, touch targets or hazard indicators.
    private func addFloodedEdgeProp(to prop: SKShapeNode, index: Int,
                                    leftSide: Bool) {
        prop.fillColor = .clear
        prop.strokeColor = .clear
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 43, height: 11))
        shadow.fillColor = SKColor.black.withAlphaComponent(0.32)
        shadow.strokeColor = .clear
        shadow.position = CGPoint(x: 4, y: -17)
        shadow.zPosition = -0.6
        prop.addChild(shadow)

        let steel = SKColor(red: 0.29, green: 0.39, blue: 0.41, alpha: 1)
        let edge = SKColor(red: 0.53, green: 0.64, blue: 0.60, alpha: 1)
        let rust = SKColor(red: 0.52, green: 0.32, blue: 0.21, alpha: 1)
        switch index % 3 {
        case 0:
            // Leaning mooring post and its corroded reinforced base.
            let support = SKShapeNode(rectOf: CGSize(width: 13, height: 51),
                                      cornerRadius: 3)
            support.fillColor = steel
            support.strokeColor = SKColor(red: 0.11, green: 0.22,
                                           blue: 0.26, alpha: 1)
            support.lineWidth = 2
            support.position = CGPoint(x: 0, y: 5)
            support.zRotation = leftSide ? -0.10 : 0.10
            support.zPosition = 0.6
            prop.addChild(support)
            let cap = SKShapeNode(rectOf: CGSize(width: 23, height: 8),
                                  cornerRadius: 2)
            cap.fillColor = edge
            cap.strokeColor = .clear
            cap.position = CGPoint(x: 0, y: 25)
            support.addChild(cap)
            let oxidation = SKShapeNode(rectOf: CGSize(width: 8, height: 10),
                                        cornerRadius: 1)
            oxidation.fillColor = rust.withAlphaComponent(0.82)
            oxidation.strokeColor = .clear
            oxidation.position = CGPoint(x: leftSide ? -3 : 3, y: -7)
            support.addChild(oxidation)
        case 1:
            // Broken concrete dock plinth with a chipped raised top.
            let block = SKShapeNode(path: {
                let path = CGMutablePath()
                path.move(to: CGPoint(x: -21, y: -16))
                path.addLine(to: CGPoint(x: -17, y: 7))
                path.addLine(to: CGPoint(x: -5, y: 14))
                path.addLine(to: CGPoint(x: 19, y: 9))
                path.addLine(to: CGPoint(x: 22, y: -13))
                path.closeSubpath()
                return path
            }())
            block.fillColor = SKColor(red: 0.29, green: 0.38,
                                     blue: 0.39, alpha: 1)
            block.strokeColor = SKColor(red: 0.13, green: 0.25,
                                       blue: 0.27, alpha: 1)
            block.lineWidth = 1.5
            block.zPosition = 0.6
            prop.addChild(block)
            let top = SKShapeNode(path: {
                let path = CGMutablePath()
                path.move(to: CGPoint(x: -17, y: 7))
                path.addLine(to: CGPoint(x: -5, y: 14))
                path.addLine(to: CGPoint(x: 19, y: 9))
                path.addLine(to: CGPoint(x: 9, y: 4))
                path.closeSubpath()
                return path
            }())
            top.fillColor = edge.withAlphaComponent(0.82)
            top.strokeColor = .clear
            top.zPosition = 0.7
            prop.addChild(top)
            let crack = SKShapeNode()
            let fracture = CGMutablePath()
            fracture.move(to: CGPoint(x: -1, y: 5))
            fracture.addLine(to: CGPoint(x: 2, y: -1))
            fracture.addLine(to: CGPoint(x: -2, y: -8))
            crack.path = fracture
            crack.strokeColor = SKColor.black.withAlphaComponent(0.33)
            crack.lineWidth = 1.5
            crack.zPosition = 0.8
            prop.addChild(crack)
        default:
            // Driftwood and a rusting metal rail sunk into the waterfront.
            let beam = SKShapeNode(rectOf: CGSize(width: 52, height: 9),
                                   cornerRadius: 2)
            beam.fillColor = SKColor(red: 0.33, green: 0.37,
                                     blue: 0.36, alpha: 1)
            beam.strokeColor = SKColor(red: 0.14, green: 0.24,
                                       blue: 0.27, alpha: 1)
            beam.lineWidth = 1.5
            beam.zRotation = leftSide ? 0.14 : -0.14
            beam.position = CGPoint(x: 0, y: -3)
            beam.zPosition = 0.6
            prop.addChild(beam)
            let corrodedEdge = SKShapeNode(rectOf: CGSize(width: 33, height: 2))
            corrodedEdge.fillColor = rust.withAlphaComponent(0.88)
            corrodedEdge.strokeColor = .clear
            corrodedEdge.position = CGPoint(x: 4, y: -2)
            beam.addChild(corrodedEdge)
        }
        // Small reeds are silhouette accents, not water hazard markers.
        for reedIndex in 0..<3 {
            let reed = SKShapeNode()
            let path = CGMutablePath()
            let baseX = CGFloat(reedIndex * 8 - 12)
            path.move(to: CGPoint(x: baseX, y: -18))
            path.addQuadCurve(
                to: CGPoint(x: baseX + (leftSide ? 5 : -5), y: -7 - CGFloat(reedIndex * 3)),
                control: CGPoint(x: baseX - 4, y: -11))
            reed.path = path
            reed.strokeColor = SKColor(
                red: 0.35, green: 0.50, blue: 0.37, alpha: 0.58)
            reed.lineWidth = 1.4
            reed.zPosition = 0.8
            prop.addChild(reed)
        }
    }

    /// Compose the visible, nonwalkable perimeter using the already-authored
    /// props. Do not add collision, or place large scenery in combat lanes.
    /// Expanded survival rooms reveal different edges while the camera
    /// follows the pilot. Dress the full exterior once, not just the
    /// initial viewport, and never place solid-looking scenery in combat.
    private func installSurvivalExterior(in root: SKNode, displayWorld: Int) {
        let b = roomBounds
        let names: [String]
        switch displayWorld {
        case 2: names = ["world2_prop_vegetation","world2_prop_tank","world2_prop_pipe","world2_prop_boulder","world2_prop_debris"]
        case 3: names = ["world3_prop_ice_crystal","world3_prop_frozen_boulder","world3_prop_ruin_wall","world3_prop_frozen_pillar","world3_prop_snowbank"]
        case 4: names = ["world4_prop_scrap_heap","world4_prop_pipe","world4_prop_rusted_tank","world4_prop_broken_machine","world4_prop_debris"]
        default: return
        }
        var occupied = root.children.filter {
            $0.name?.hasPrefix("unifiedScenery_") == true
        }.map { $0.calculateAccumulatedFrame() }
        let anchor: CGFloat = 32.0/512.0
        func place(x: CGFloat,y: CGFloat,h: CGFloat,index: Int) {
            let frame = CGRect(x:x-h/2,y:y,width:h,height:h)
            guard !b.intersects(frame),
                  !occupied.contains(where: { $0.intersects(frame.insetBy(dx:2,dy:2)) }) else { return }
            AuthoredEnvironmentRenderer.installGroundedProp(asset:names[(wave+index)%names.count],
                position:CGPoint(x:x,y:y+h*anchor),size:CGSize(width:h,height:h),
                anchorY:anchor,bounds:b,in:root,
                texture:{ [weak self] in self?.worldOneTexture(named:$0) })
            root.children.last?.name = "biomeExteriorLandmark"
            occupied.append(frame)
        }
        // Alternate substantial forms and low companions. Centered gaps
        // at the ends maintain visual access to entry/extraction lanes.
        for side in 0..<2 {
            let count = max(3,min(10,Int(ceil(b.height/110))))
            for index in 0..<count {
                let seed = wave*97+side*31+index*19
                let h = CGFloat(68+seed%35)
                let x = side == 0 ? b.minX-h/2-2 : b.maxX+h/2+2
                let y = b.minY+b.height*(CGFloat(index)+0.5)/CGFloat(count)-h/2+CGFloat(seed%19-9)
                place(x:x,y:y,h:h,index:index*3+side)
            }
            let endCount = max(4,min(9,Int(ceil(b.width/105))))
            for index in 0..<endCount {
                let seed = wave*53+side*23+index*17
                let h = CGFloat(74+seed%35)
                let x = b.minX+b.width*(CGFloat(index)+0.5)/CGFloat(endCount)
                guard abs(x-b.midX) >= h/2+42 else { continue }
                let y = side == 0 ? b.minY-h-3 : b.maxY+3
                place(x:x,y:y,h:h,index:index*2+side+1)
            }
        }
        #if DEBUG
        precondition(root.children.filter { $0.name == "biomeExteriorLandmark" }
            .allSatisfy { !b.intersects($0.calculateAccumulatedFrame()) },
            "Survival exterior scenery must not enter playable bounds")
        #endif
    }

    /// Room 1 art-direction prototypes. Explicit scene compositions, not
    /// additional scatter density. No new resources, physics, or room rules.
    /// Keep the experiment isolated until actual phone captures are approved.
    private func installFlagshipComposition(in root: SKNode, displayWorld: Int) {
        let b = roomBounds
        let framing = authoredTacticalFraming
        let viewport = CGRect(x:-framing.offset.x/framing.scale,
                              y:-framing.offset.y/framing.scale,
                              width:size.width/framing.scale,height:size.height/framing.scale)
        let northLimit = (size.height-max(16,view?.safeAreaInsets.top ?? 0)-100-framing.offset.y)/framing.scale
        let southLimit = (max(8,view?.safeAreaInsets.bottom ?? 0)-framing.offset.y)/framing.scale
        let anchor: CGFloat = 32.0/512.0
        let prefix = "world\(displayWorld)_prop_"
        // Each triplet is a deliberate visual motif: large mass, connected
        // secondary form, ground-level detail. Left/right sides differ.
        let motifs: [[String]]
        switch displayWorld {
        case 2:
            motifs = [["vegetation","boulder","debris"], ["tank","pipe","wall"],
                      ["wall","boulder","vegetation"], ["pipe","tank","debris"],
                      ["vegetation","boulder","wall"], ["tank","pipe","debris"]]
        case 3:
            motifs = [["ice_crystal","frozen_boulder","snowbank"], ["ruin_wall","frozen_pillar","snowbank"],
                      ["frozen_boulder","ice_crystal","snowbank"], ["wreckage","frozen_pillar","snowbank"],
                      ["ice_crystal","frozen_boulder","snowbank"], ["ruin_wall","frozen_pillar","snowbank"]]
        case 4:
            motifs = [["scrap_heap","broken_machine","debris"], ["rusted_tank","pipe","steel_barrier"],
                      ["broken_machine","pipe","debris"], ["steel_barrier","scrap_heap","debris"],
                      ["scrap_heap","broken_machine","debris"], ["pipe","rusted_tank","steel_barrier"]]
        default: return
        }
        installFlagshipTerrain(in:root,displayWorld:displayWorld)
        var placed: [SKNode] = []
        var contacts: [CGPoint] = []
        func place(_ kind: String,x:CGFloat,y:CGFloat,h:CGFloat) {
            guard h >= 24, let art = worldOneTexture(named:prefix+kind) else { return }
            let ratio = art.size().width/max(1,art.size().height)
            let width = h*max(0.55,min(1.55,ratio))
            let frame = CGRect(x:x-width/2,y:y,width:width,height:h)
            let visible = viewport.intersection(frame)
            let contact = CGPoint(x:x,y:y+h*anchor)
            guard !b.intersects(frame), !visible.isNull,
                  visible.width >= min(16,width*0.20), visible.height >= min(16,h*0.20),
                  !contacts.contains(where:{ hypot($0.x-contact.x,$0.y-contact.y) < min(14,h*0.22) })
            else { return }
            AuthoredEnvironmentRenderer.installGroundedProp(asset:prefix+kind,
                position:contact,size:CGSize(width:width,height:h),anchorY:anchor,bounds:b,in:root,
                texture:{ [weak self] in self?.worldOneTexture(named:$0) })
            if let node = root.children.last {
                // Retain the normal Toxic renderer's named visible props;
                // Frost/Iron keep their original separate north landmarks.
                if displayWorld != 2 || !placed.isEmpty { node.name = "biomeExteriorLandmark" }
                placed.append(node)
                contacts.append(contact)
            }
        }

        // Two substantial foreground assemblies, like Frontier Forest's
        // framing vegetation. Intentional overlaps are exterior-only and
        // the near approach remains unobstructed.
        for side in 0..<2 {
            let sign: CGFloat = side == 0 ? -1 : 1
            let motif = motifs[side]
            let available = b.minY-southLimit
            let half = max(0,b.width/2-48)
            let h = min(160,half+30,available*1.60)
            if h >= 42 {
                let x = b.midX+sign*(half-6)
                place(motif[0],x:x,y:b.minY-h-4,h:h)
                let second = h*0.73
                place(motif[1],x:x+sign*h*0.36,y:b.minY-second-16,h:second)
                let small = h*0.42
                place(motif[2],x:x-sign*h*0.32,y:b.minY-small-7,h:small)
            }
        }

        // Irregular side shoulders: three planned compositions rather than
        // a fence of uniformly spaced individual props. Sizes and positions
        // adapt to the visible margin, not the player's collision rectangle.
        for side in 0..<2 {
            let sign: CGFloat = side == 0 ? -1 : 1
            let edge = side == 0 ? b.minX : b.maxX
            let margin = side == 0 ? edge-viewport.minX : viewport.maxX-edge
            guard margin >= 16 else { continue }
            let motif = motifs[side+2]
            let fractions: [CGFloat] = side == 0 ? [0.25,0.58,0.81] : [0.18,0.46,0.74]
            for (i,fraction) in fractions.enumerated() {
                let h = min(142,max(68,margin*1.65))*(i == 1 ? 1 : 0.82)
                let centerY = b.minY+b.height*fraction
                let x = edge+sign*(h/2+3)
                place(motif[i%3],x:x,y:centerY-h*0.45,h:h)
                let second = h*0.67
                place(motif[(i+1)%3],x:edge+sign*(second/2+5),
                      y:centerY-h*0.72,h:second)
                let detail = h*0.42
                place(motif[2],x:edge+sign*(detail/2+3),
                      y:centerY+h*0.35,h:detail)
            }
        }

        // Far-wall gate approach: broad asymmetric shoulders supporting
        // the existing portal and north landmark placement. No HUD overlap.
        let northHeight = min(122,max(0,northLimit-b.maxY-6),max(0,b.width/2-46))
        if northHeight >= 34 {
            for side in 0..<2 {
                let sign: CGFloat = side == 0 ? -1 : 1
                let motif = motifs[side+4]
                let x = b.midX+sign*(b.width*0.40)
                place(motif[0],x:x,y:b.maxY+5,h:northHeight)
                let secondary = northHeight*0.72
                place(motif[1],x:x-sign*northHeight*0.30,y:b.maxY+9,h:secondary)
                let detail = northHeight*0.42
                place(motif[2],x:x+sign*northHeight*0.36,y:b.maxY+3,h:detail)
            }
        }
        #if DEBUG
        precondition(placed.allSatisfy{ !b.intersects($0.calculateAccumulatedFrame()) },
                     "Flagship solid art must remain outside combat")
        print("[BUILD342 FLAGSHIP] world=\(displayWorld) room=\(wave) landmarks=\(placed.count)")
        #endif
    }

    /// Replace the flagship's oversized floor modules with consistent
    /// world-space material detail, then blend alternate authored textures
    /// through an irregular multiscale coverage mask. All source art exists.
    private func installFlagshipTerrain(in root: SKNode, displayWorld: Int) {
        let b = roomBounds
        let pad: CGFloat = min(144,max(64,b.width*0.30))
        let canvas = b.insetBy(dx:-pad,dy:-pad)
        let w = b.width, h = b.height
        let cell: CGFloat = displayWorld == 4 ? 256 : 320
        let prefix = "world\(displayWorld)_ground_"
        // Smaller material modules correct the mismatch between floor
        // panel scale and character scale. Keep identical shared tile edges.
        let ground = AuthoredEnvironmentRenderer.tiledGround(
            bounds:b.insetBy(dx:-300,dy:-300),origin:b.origin,cell:cell,
            materialName:{ column,row in
                let parity = (column & 1) ^ (row & 1)
                var hash = UInt64(truncatingIfNeeded:column) &* 0x9E3779B185EBCA87
                hash ^= UInt64(truncatingIfNeeded:row) &* 0xC2B2AE3D27D4EB4F
                hash ^= UInt64(displayWorld) &* 0x165667B19E3779F9
                hash ^= hash >> 30
                hash = hash &* 0xBF58476D1CE4E5B9
                hash ^= hash >> 27
                return prefix+String(parity+2*Int(hash & 1))
            },texture:{ [weak self] in self?.worldOneTexture(named:$0) })
        if displayWorld == 3 {
            for case let tile as SKSpriteNode in ground.children {
                tile.color = SKColor(red:0.24,green:0.32,blue:0.41,alpha:1)
                tile.colorBlendFactor = 0.17
            }
        }
        root.childNode(withName:"unifiedGround")?.removeFromParent()
        root.addChild(ground)
        // Remove the obsolete broad wash in this prototype. Real texture
        // contrast, not another layer of colored fog, defines the banks.
        root.childNode(withName:"authoredCompositionBeds")?.removeFromParent()
        let patches = TerrainHazards.patches(world:selectedWorld.id,room:wave,bounds:b)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = min(1.5,1024/max(1,max(canvas.width,canvas.height)))
        let tint: UIColor
        switch displayWorld {
        case 2: tint = UIColor(red:0.48,green:0.52,blue:0.23,alpha:1)
        case 3: tint = UIColor(red:0.83,green:0.91,blue:0.96,alpha:1)
        default: tint = UIColor(red:0.65,green:0.41,blue:0.23,alpha:1)
        }
        let materials = [1,2,3].compactMap { worldOneTexture(named:prefix+String($0))?.cgImage() }
        guard !materials.isEmpty else { return }
        // Build a deterministic spatial field. The lobes are deliberate
        // compositions (not a fence); coherent noise breaks their silhouettes
        // into material fingers at broad, medium, and fine scales.
        struct Island {
            let x: CGFloat
            let y: CGFloat
            let rx: CGFloat
            let ry: CGFloat
            let weight: CGFloat
        }
        var islands: [Island] = []
        let layout: [[CGFloat]] = [[0.02,0.17,0.39,0.66,0.91,1.05],
                                   [-0.04,0.24,0.51,0.76,0.96,1.06]]
        for side in 0..<2 {
            let sign: CGFloat = side == 0 ? 1 : -1
            let edge: CGFloat = side == 0 ? 0 : w
            for (i,t) in layout[side].enumerated() {
                let reach = [CGFloat(0.07),0.18,0.10,0.20,0.10,0.05][i]
                let rx = w * [CGFloat(0.23),0.27,0.20,0.26,0.21,0.22][i]
                let ry = h * [CGFloat(0.13),0.12,0.11,0.14,0.12,0.12][i]
                islands.append(Island(x:edge+sign*w*reach,y:h*t,rx:rx,ry:ry,weight:1))
            }
        }
        for patch in patches where patch.kind != .rubble {
            let x = patch.frame.midX-b.minX, y = patch.frame.midY-b.minY
            let edge: CGFloat = x < w/2 ? 0 : w
            islands.append(Island(x:x,y:y,rx:patch.frame.width*1.02,
                                  ry:patch.frame.height*0.85,weight:1.12))
            islands.append(Island(x:(edge+x)*0.5,y:y,
                                  rx:abs(edge-x)*0.5+patch.frame.width*0.60,
                                  ry:patch.frame.height*0.72,weight:1))
        }
        func hash(_ x:Int,_ y:Int) -> CGFloat {
            var v = UInt64(truncatingIfNeeded:x) &* 0x9E3779B185EBCA87
            v ^= UInt64(truncatingIfNeeded:y) &* 0xC2B2AE3D27D4EB4F
            v ^= UInt64(displayWorld) &* 0x165667B19E3779F9
            v ^= v >> 30
            v = v &* 0xBF58476D1CE4E5B9
            v ^= v >> 27
            return CGFloat(v & 0xFFFF)/65535
        }
        func smooth(_ x:CGFloat) -> CGFloat { x*x*(3-2*x) }
        func noise(_ x:CGFloat,_ y:CGFloat,_ scale:CGFloat) -> CGFloat {
            let px=x/scale, py=y/scale
            let ix=Int(floor(px)), iy=Int(floor(py))
            let tx=smooth(px-CGFloat(ix)), ty=smooth(py-CGFloat(iy))
            let a=hash(ix,iy)*(1-tx)+hash(ix+1,iy)*tx
            let c=hash(ix,iy+1)*(1-tx)+hash(ix+1,iy+1)*tx
            return a*(1-ty)+c*ty
        }
        // Fixed-resolution alpha field is cheap and independent of camera.
        // Texture detail is drawn at the higher final renderer resolution.
        let maskScale: CGFloat = min(0.75,640/max(canvas.width,canvas.height))
        let mw = max(1,Int(ceil(canvas.width*maskScale)))
        let mh = max(1,Int(ceil(canvas.height*maskScale)))
        var bytes = [UInt8](repeating:0,count:mw*mh*4)
        for row in 0..<mh {
            let y = canvas.height*(1-(CGFloat(row)+0.5)/CGFloat(mh))-pad
            for column in 0..<mw {
                let x = canvas.width*(CGFloat(column)+0.5)/CGFloat(mw)-pad
                var field: CGFloat = 0
                for island in islands {
                    let dx=(x-island.x)/max(1,island.rx)
                    let dy=(y-island.y)/max(1,island.ry)
                    let d=dx*dx+dy*dy
                    if d < 1.65 { field=max(field,(1-d)*island.weight) }
                }
                if field <= 0 { continue }
                let detail = (noise(x,y,54)-0.5)*0.38 +
                             (noise(x,y,19)-0.5)*0.22 +
                             (noise(x,y,6)-0.5)*0.10
                let coverage = min(1,max(0,(field+detail-0.08)/0.50))
                let grain = 0.78+noise(x,y,8)*0.22
                let alpha = UInt8((smooth(coverage)*grain*232).rounded())
                let i=(row*mw+column)*4
                bytes[i]=alpha; bytes[i+1]=alpha; bytes[i+2]=alpha; bytes[i+3]=alpha
            }
        }
        guard let provider = CGDataProvider(data:Data(bytes) as CFData),
              let mask = CGImage(width:mw,height:mh,bitsPerComponent:8,bitsPerPixel:32,
                  bytesPerRow:mw*4,space:CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else { return }
        let image = UIGraphicsImageRenderer(size:canvas.size,format:format).image { context in
            let cg=context.cgContext
            let rect=CGRect(origin:.zero,size:canvas.size)
            // Reuse distinct real painted floor variants at a smaller
            // physical detail scale, rather than stretching one room image.
            let detailCell: CGFloat = cell*0.72
            for row in -1...Int(ceil(canvas.height/detailCell)) {
                for column in -1...Int(ceil(canvas.width/detailCell)) {
                    let index=abs(row*13+column*7+displayWorld)%materials.count
                    let tile=UIImage(cgImage:materials[index])
                    tile.draw(in:CGRect(x:CGFloat(column)*detailCell,y:CGFloat(row)*detailCell,
                                        width:detailCell,height:detailCell))
                }
            }
            cg.setBlendMode(displayWorld == 3 ? .screen : displayWorld == 2 ? .color : .multiply)
            cg.setFillColor(tint.withAlphaComponent(displayWorld == 3 ? 0.52 : displayWorld == 2 ? 0.75 : 0.45).cgColor)
            cg.fill(rect)
            cg.setBlendMode(.normal)
            // Apply alpha once, after composing the actual material. This
            // preserves painted grain while eliminating hard rectangle edges.
            UIImage(cgImage:mask).draw(in:rect,blendMode:.destinationIn,alpha:1)
        }
        let node = SKSpriteNode(texture:SKTexture(image:image))
        node.texture?.filteringMode = .linear
        node.name = "flagshipConnectedTerrain"
        node.position = CGPoint(x:canvas.midX,y:canvas.midY)
        node.size = canvas.size
        node.zPosition = -16.8
        // The procedural material field becomes the supporting layer.
        // Authored granular surface detail, not clouds of tint, is primary.
        node.alpha = 0.48
        root.addChild(node)
        installFlagshipReclamation(in:root,displayWorld:displayWorld,patches:patches)
        installFlagshipGroundDetail(in:root,displayWorld:displayWorld,patches:patches)
    }

    /// Borrow Frontier Forest's proven high-frequency reclamation treatment,
    /// NOT its forest colors or objects. Extract the organic surface mask from
    /// the existing painted ground art, remap the material to this biome, and
    /// preserve the source's irregular fine-grained alpha. No new asset file.
    private func flagshipReclaimedMaterial(source:CGImage,displayWorld:Int) -> SKTexture? {
        let n=384
        let cs=CGColorSpaceCreateDeviceRGB()
        var pixels=[UInt8](repeating:0,count:n*n*4)
        let bitmap=CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let decoded=pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context=CGContext(data:raw.baseAddress,width:n,height:n,bitsPerComponent:8,
                                       bytesPerRow:n*4,space:cs,bitmapInfo:bitmap) else { return false }
            context.interpolationQuality = .high
            context.draw(source,in:CGRect(x:0,y:0,width:n,height:n))
            return true
        }
        guard decoded else { return nil }
        // Dark/bright pairs are physically distinct materials: contaminated
        // moss and mineral crust, compacted snow, or oxidized steel/dust.
        let dark:[CGFloat], light:[CGFloat]
        switch displayWorld {
        case 2:
            dark=[0.20,0.26,0.08]; light=[0.62,0.69,0.24]
        case 3:
            dark=[0.31,0.45,0.55]; light=[0.90,0.96,1.0]
        default:
            dark=[0.25,0.15,0.085]; light=[0.68,0.43,0.22]
        }
        var nonzero=0
        for i in stride(from:0,to:pixels.count,by:4) {
            let a=CGFloat(pixels[i+3])/255
            if a<0.015 { pixels[i]=0;pixels[i+1]=0;pixels[i+2]=0;pixels[i+3]=0;continue }
            let red=min(1,CGFloat(pixels[i])/255/a)
            let green=min(1,CGFloat(pixels[i+1])/255/a)
            let blue=min(1,CGFloat(pixels[i+2])/255/a)
            // Separate moss/reclaimed material from the underlying stone.
            // The actual source stipple defines the coverage at pixel scale.
            let chroma=min(green-red*0.91-0.014,green-blue*0.94-0.026)
            let coverage=max(0,min(1,chroma*11))
            let mask=coverage*coverage*(3-2*coverage)
            let lum=red*0.2126+green*0.7152+blue*0.0722
            let detail=max(0,min(1,(lum-0.10)*1.42))
            let opacity=min(1,a*mask*(displayWorld==3 ? 1.05 : 0.94))
            if opacity>0.08 { nonzero+=1 }
            for k in 0..<3 {
                let channel=dark[k]+(light[k]-dark[k])*detail
                pixels[i+k]=UInt8(max(0,min(255,(channel*opacity*255).rounded())))
            }
            pixels[i+3]=UInt8(max(0,min(255,(opacity*255).rounded())))
        }
        // Do not create an effectively empty layer if an alternate source
        // has no green reclamation pixels.
        guard nonzero>n*n/100,
              let provider=CGDataProvider(data:Data(pixels) as CFData),
              let result=CGImage(width:n,height:n,bitsPerComponent:8,bitsPerPixel:32,
                  bytesPerRow:n*4,space:cs,bitmapInfo:CGBitmapInfo(rawValue:bitmap),
                  provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
        else { return nil }
        let texture=SKTexture(image:UIImage(cgImage:result))
        texture.filteringMode = .linear
        return texture
    }

    private func installFlagshipReclamation(in root:SKNode,displayWorld:Int,
                                            patches:[TerrainHazards.Patch]) {
        let b=roomBounds
        let sourceNames=["build338_reclaim_outpost_0","build338_reclaim_outpost_1",
                         "build338_reclaim_swamp_0","build338_reclaim_swamp_1"]
        let materials=sourceNames.compactMap { name -> SKTexture? in
            guard let source=worldOneTexture(named:name)?.cgImage() else { return nil }
            return flagshipReclaimedMaterial(source:source,displayWorld:displayWorld)
        }
        guard !materials.isEmpty else {
            root.childNode(withName:"flagshipConnectedTerrain")?.alpha=1
            return
        }
        func stamp(x:CGFloat,y:CGFloat,width:CGFloat,height:CGFloat,index:Int,opacity:CGFloat) {
            let art=SKSpriteNode(texture:materials[index%materials.count])
            art.name="flagshipAuthoredReclamation"
            art.position=CGPoint(x:x,y:y)
            art.size=CGSize(width:width,height:height)
            art.xScale=index.isMultiple(of:2) ? 1 : -1
            art.zRotation=CGFloat(index%5-2)*0.12
            art.alpha=opacity
            art.zPosition = -16.5+CGFloat(index%3)*0.015
            root.addChild(art)
        }
        // Compose broad, differently shaped connected banks. Source art's
        // own irregular alpha controls every edge. Keep the center lane quiet.
        let sideRows:[[CGFloat]]=[[0.02,0.16,0.36,0.62,0.87,1.02],
                                  [-0.02,0.24,0.49,0.73,0.94,1.05]]
        let base=min(238,max(132,b.width*0.53))
        for side in 0..<2 {
            let sign:CGFloat=side==0 ? 1 : -1
            let edge=side==0 ? b.minX : b.maxX
            for (i,t) in sideRows[side].enumerated() {
                let index=side*11+i
                let inset=b.width*[CGFloat(0.02),0.11,0.04,0.13,0.06,0.02][i]
                let x=edge+sign*inset
                let y=b.minY+b.height*t
                let width=base*[CGFloat(1.00),0.90,1.08,0.86,1.05,1.10][i]
                let opacity:CGFloat=displayWorld==3 ? 0.97 : displayWorld==2 ? 0.90 : 0.76
                stamp(x:x,y:y,width:width,height:width*0.93,index:index,opacity:opacity)
                // Smaller attached patch, with independently rotated grain
                // and edge reach, creates an asymmetric transition.
                stamp(x:x+sign*width*0.21,y:y+width*0.16,width:width*0.55,height:width*0.70,
                      index:index+19,opacity:opacity*0.76)
            }
        }
        // Add deliberate inward weathering tongues. These are flat
        // surface material, not objects or collision changes. They break
        // up the repeated edge islands while leaving most of the central
        // passage clean enough for actors and attack telegraphs.
        let tongues:[(CGFloat,CGFloat,CGFloat)] = [(0.29,0.29,0.64),(0.67,0.43,0.52),
            (0.32,0.72,0.62),(0.70,0.88,0.46)]
        for (i,tongue) in tongues.enumerated() {
            let width=base*tongue.2
            stamp(x:b.minX+b.width*tongue.0,y:b.minY+b.height*tongue.1,
                  width:width,height:width*1.18,index:43+i,
                  opacity:displayWorld == 3 ? 0.56 : 0.62)
        }
        // Tie every hazard to the surrounding material with real painted
        // granularity. The liquid renderer stays above these flat layers.
        for (i,patch) in patches.enumerated() {
            let x=patch.frame.midX,y=patch.frame.midY
            let edge=x<b.midX ? b.minX : b.maxX
            let width=min(base,max(100,patch.frame.width*2.1))
            stamp(x:(edge+x)*0.5,y:y,width:width,height:max(100,patch.frame.height*1.6),
                  index:i+31,opacity:0.85)
        }
        #if DEBUG
        let reclamationCount = root.children.filter { $0.name == "flagshipAuthoredReclamation" }.count
        print("[BUILD342 RECLAMATION] world=\(displayWorld) textures=\(materials.count) patches=\(reclamationCount)")
        #endif
    }

    /// Small groups of low-profile material, not additional obstacles.
    /// Reuse the verified source crops and retain safe clearance from
    /// hazards, the gate, entry, and the central combat corridor.
    private func installFlagshipGroundDetail(in root:SKNode,displayWorld:Int,
                                             patches:[TerrainHazards.Patch]) {
        let b=roomBounds
        let asset: String
        let crop: CGRect
        switch displayWorld {
        case 2:
            asset="world2_prop_debris"
            crop=CGRect(x:28,y:24,width:456,height:314)
        case 3:
            asset="world3_prop_snowbank"
            crop=CGRect(x:25,y:25,width:462,height:173)
        default:
            asset="world4_prop_debris"
            crop=CGRect(x:25,y:25,width:462,height:260)
        }
        guard let art=worldOneTexture(named:asset) else { return }
        let trimmed=SKTexture(rect:crop.applying(CGAffineTransform(scaleX:1.0/512,y:1.0/512)),in:art)
        trimmed.filteringMode = .linear
        var occupied = root.children.filter {
            ["toxicGroundFragment","frostGroundSnow","ironGroundDebris","biomeFoundationDetail"].contains($0.name ?? "")
        }.map { $0.calculateAccumulatedFrame() }
        let protected=[entryPoint,authoredGatePosition].map {
            CGRect(x:$0.x-66,y:$0.y-66,width:132,height:132)
        }
        for side in 0..<2 {
            let sign: CGFloat = side == 0 ? 1 : -1
            let edge = side == 0 ? b.minX : b.maxX
            let fractions: [CGFloat] = side == 0 ? [0.18,0.37,0.64,0.87] : [0.12,0.31,0.57,0.81]
            for (index,t) in fractions.enumerated() {
                for j in 0..<3 {
                    let width: CGFloat = [46,25,16][j]
                    let height=width*crop.height/crop.width
                    let x=edge+sign*(b.width*(0.16+CGFloat((index+j)%3)*0.035)+CGFloat(j)*8)
                    let y=b.minY+b.height*t+CGFloat(j-1)*22
                    let frame=CGRect(x:x-width/2,y:y-height/2,width:width,height:height)
                    guard b.insetBy(dx:8,dy:8).contains(frame),
                          abs(x-b.midX)>max(44,b.width*0.18)+width/2,
                          !patches.contains(where:{$0.frame.insetBy(dx:-6,dy:-6).intersects(frame)}),
                          !protected.contains(where:{$0.intersects(frame)}),
                          !occupied.contains(where:{$0.intersects(frame.insetBy(dx:-3,dy:-3))})
                    else { continue }
                    let sprite=SKSpriteNode(texture:trimmed)
                    sprite.name="flagshipGroundDetail"
                    sprite.position=CGPoint(x:x,y:y)
                    sprite.size=CGSize(width:width,height:height)
                    sprite.xScale=(index+j).isMultiple(of:2) ? 1 : -1
                    sprite.alpha=j == 0 ? 0.92 : 0.80
                    sprite.zPosition = -12.4
                    root.addChild(sprite)
                    occupied.append(frame)
                }
            }
        }
    }

    private func installVisibleExterior(in root: SKNode, displayWorld: Int) {
        if expandedArenaPreview {
            installSurvivalExterior(in:root,displayWorld:displayWorld)
            return
        }
        if wave == 1 {
            installFlagshipComposition(in:root,displayWorld:displayWorld)
            return
        }
        let bounds = roomBounds
        let framing = authoredTacticalFraming
        let screen = CGRect(origin: .zero, size: size)
        let viewport = CGRect(x: (screen.minX-framing.offset.x)/framing.scale,
                              y: (screen.minY-framing.offset.y)/framing.scale,
                              width: screen.width/framing.scale,
                              height: screen.height/framing.scale)
        let bottom = (max(8, view?.safeAreaInsets.bottom ?? 0)-framing.offset.y)/framing.scale
        let names: [String]
        switch displayWorld {
        case 2: names = ["world2_prop_vegetation", "world2_prop_boulder", "world2_prop_wall", "world2_prop_debris"]
        case 3: names = ["world3_prop_frozen_boulder", "world3_prop_snowbank", "world3_prop_ruin_wall", "world3_prop_ice_crystal"]
        case 4: names = ["world4_prop_scrap_heap", "world4_prop_pipe", "world4_prop_steel_barrier", "world4_prop_broken_machine"]
        default: return
        }
        let anchor: CGFloat = 32.0/512.0
        var occupied = root.children.filter {
            $0.name?.hasPrefix("unifiedScenery_") == true || $0.name == "toxicNorthLandmark"
        }.map { $0.calculateAccumulatedFrame() }
        @discardableResult
        func add(_ name: String, x: CGFloat, y: CGFloat, h: CGFloat,
                 companion: Bool = false) -> Bool {
            guard h >= 24 else { return false }
            let frame = CGRect(x: x-h/2, y: y, width: h, height: h)
            let visible = viewport.intersection(frame)
            // A small companion may overlap transparent margins of a
            // neighboring exterior sprite, but not its central silhouette.
            let clearance = companion ? frame.insetBy(dx: h*0.19, dy: h*0.19)
                                      : frame.insetBy(dx: -2,dy: -2)
            guard !visible.isNull, visible.width >= min(22,h*0.35),
                  visible.height >= min(22,h*0.35), !bounds.intersects(frame),
                  !occupied.contains(where: { $0.intersects(clearance) }) else { return false }
            AuthoredEnvironmentRenderer.installGroundedProp(asset: name,
                position: CGPoint(x: x,y: y+h*anchor), size: CGSize(width: h,height: h),
                anchorY: anchor, bounds: bounds, in: root,
                texture: { [weak self] in self?.worldOneTexture(named: $0) })
            root.children.last?.name = "biomeExteriorLandmark"
            occupied.append(frame)
            return true
        }

        // Frame the approach and far wall with substantial biome-specific
        // scenery. The central gate/entry opening remains clear. These are
        // outside the room in world space, regardless of camera scale.
        let endCaps: [String]
        switch displayWorld {
        case 2: endCaps = ["world2_prop_tank","world2_prop_vegetation",
                           "world2_prop_boulder","world2_prop_pipe"]
        case 3: endCaps = ["world3_prop_ice_crystal","world3_prop_frozen_boulder",
                           "world3_prop_ruin_wall","world3_prop_frozen_pillar"]
        default: endCaps = ["world4_prop_rusted_tank","world4_prop_broken_machine",
                            "world4_prop_scrap_heap","world4_prop_pipe"]
        }
        let opening: CGFloat = 52
        let capWidth = max(0,bounds.width/2-opening/2-4)
        let southDepth = max(0,bounds.minY-bottom-4)
        let northLimit = (size.height-max(16,view?.safeAreaInsets.top ?? 0)-100-framing.offset.y)/framing.scale
        let northDepth = max(0,northLimit-bounds.maxY-4)
        for (index,sign) in [CGFloat(-1),CGFloat(1)].enumerated() {
            // Foreground silhouettes can naturally continue beyond the
            // bottom of the screen. Sizing them to the entire safe strip
            // made the foreground look like a row of miniature props.
            // Their complete frames remain outside the playable rectangle.
            let preferred = min(164,capWidth+12,southDepth*1.55)
            if southDepth >= 30, preferred >= 40 {
                let foreground: [String]
                switch displayWorld {
                case 2: foreground = ["world2_prop_vegetation","world2_prop_boulder"]
                case 3: foreground = ["world3_prop_ice_crystal","world3_prop_frozen_boulder"]
                default: foreground = ["world4_prop_scrap_heap","world4_prop_broken_machine"]
                }
                let asset = foreground[(wave+index)%foreground.count]
                for h in [preferred,preferred*0.82,min(134,capWidth,southDepth)] {
                    let x = bounds.midX+sign*(opening/2+h/2+6)
                    guard add(asset,x:x,y:bounds.minY-h-3,h:h,companion:true) else { continue }
                    let small = max(28,min(64,h*0.48))
                    let outerX = x+sign*(h/2+small/2-10)
                    _ = add(names[(wave+index+1)%names.count],
                            x:outerX,y:bounds.minY-small-5,h:small,companion:true)
                    break
                }
            }
            // Keep the existing north landmarks and fill the adjoining gap
            // with a distinct larger form; never cover HUD or portal space.
            let nh = min(116,capWidth,northDepth)
            if nh >= 40 {
                let x = bounds.midX+sign*(opening/2+nh/2+4)
                let asset = endCaps[(wave+index*2+1)%endCaps.count]
                for shift in [CGFloat(0), nh*0.23, nh*0.46] {
                    let y = bounds.maxY+4+shift
                    guard y+nh*0.48 <= northLimit else { continue }
                    if add(asset,x:x,y:y,h:nh,companion:true) { break }
                }
            }
        }
        // Compose asymmetrical groups: one dominant landmark with a
        // smaller material-related satellite, separated by breathing room.
        // The full sprite frames stay outside combat even when cropped
        // naturally by the viewport. Seeded placement is stable per room.
        let companions: [String]
        switch displayWorld {
        case 2: companions = ["world2_prop_debris", "world2_prop_vegetation"]
        case 3: companions = ["world3_prop_snowbank", "world3_prop_frozen_boulder"]
        default: companions = ["world4_prop_debris", "world4_prop_scrap_heap"]
        }
        for side in 0..<2 {
            let available = side == 0 ? bounds.minX-viewport.minX : viewport.maxX-bounds.maxX
            guard available >= 24 else { continue }
            let count = max(2, min(5, Int(ceil(bounds.height/135))))
            for index in 0..<count {
                let seed = wave*31+side*13+index*19
                // A few larger silhouettes give the edge a hierarchy
                // rather than equal-sized objects at every interval.
                let dominant = (index+side+wave).isMultiple(of:3)
                let base = dominant ? min(142,max(65,available*1.90))
                                    : min(110,max(52,available*1.40))
                let h = base * (0.88+CGFloat(seed%13)/50)
                let gap = CGFloat(2+seed%6)
                let x = side == 0 ? bounds.minX-h/2-gap : bounds.maxX+h/2+gap
                let fraction = (CGFloat(index)+0.5)/CGFloat(count)
                let y = bounds.minY+bounds.height*fraction-h/2+CGFloat(seed%35-17)
                let primary = names[(wave+side+index*3)%names.count]
                // Existing offscreen authored props may occupy the first
                // position. Try a short stagger before omitting the group.
                var placedY: CGFloat? = nil
                for shift in [CGFloat(0), -h*0.30, h*0.30] {
                    if add(primary,x: x,y: y+shift,h: h) {
                        placedY = y+shift
                        break
                    }
                }
                guard let baseY = placedY else { continue }
                let small = max(26,min(54,h*0.56))
                let smallX = side == 0 ? bounds.minX-small/2-2 : bounds.maxX+small/2+2
                let companionName = companions[(seed+index)%companions.count]
                let offsets: [CGFloat] = seed.isMultiple(of: 2) ? [h-6,-small+6] : [-small+6,h-6]
                for offset in offsets {
                    if add(companionName,x: smallX,y: baseY+offset,h: small,companion: true) { break }
                }
            }
        }
        #if DEBUG
        precondition(root.children.filter { $0.name == "biomeExteriorLandmark" }
            .allSatisfy { !bounds.intersects($0.calculateAccumulatedFrame()) },
            "Exterior scenery must not enter playable bounds")
        #endif
    }

    private func updateZoneScenery(_ requestedZone: Int) {
        if worldMapIndex == 0 {
            zoneScenery.removeAllChildren()
            arena.childNode(withName: "campaignExterior")?.removeFromParent()
            arena.childNode(withName: "expandedArenaPreviewGround")?.isHidden = true
            arena.childNode(withName: "roomArtwork")?.isHidden = true
            guard let layout = worldOneLiveLayout else { return }
            let plan = WorldOneEnvironmentPlan.make(room: wave, layout: layout,
                origin: roomBounds.origin, aspect: { [weak self] name in
                    guard let texture = self?.worldOneTexture(named: name) else { return 1 }
                    return texture.size().width/max(1, texture.size().height)
                })
            for name in plan.requiredAssets {
                precondition(worldOneTexture(named: name) != nil, "Missing unified World 1 asset: \(name)")
            }
            zoneScenery.addChild(WorldOneEnvironment.make(plan,
                texture: { [weak self] in self?.worldOneTexture(named: $0) }))
            return
        }
        arena.childNode(withName: "roomArtwork")?.isHidden = false

        // Use the complete pack for this world or fall back to its legacy scenery.
        switch authoredEnvironmentWorldID {
        case 1?:
            let plan = ToxicEnvironmentPlan.make(room: max(1,wave), bounds: roomBounds,
                aspect: { [weak self] name in
                    guard let texture = self?.worldOneTexture(named: name) else { return 1 }
                    return texture.size().width/max(1,texture.size().height)
                })
            zoneScenery.removeAllChildren()
            arena.childNode(withName: "campaignExterior")?.removeFromParent()
            arena.childNode(withName: "expandedArenaPreviewGround")?.isHidden = true
            arena.childNode(withName: "roomArtwork")?.isHidden = true
            let root = ToxicEnvironment.make(plan,
                texture: { [weak self] in self?.worldOneTexture(named: $0) })
            if wave == 1 && !expandedArenaPreview {
                // The pilot room replaces the generic Toxic perimeter;
                // remove its contact layers as well, not just the sprites.
                for child in root.children {
                    let name = child.name ?? ""
                    if name.hasPrefix("unifiedScenery_") || name.hasPrefix("propGroundContact_") ||
                       name.hasPrefix("biomeFoundation") {
                        child.removeFromParent()
                    }
                }
            }
            // In fixed-camera rooms the playable rectangle ends well
            // below the HUD. Use the actual visible nonwalkable north
            // strip, rather than relying on offscreen perimeter counts.
            if !expandedArenaPreview {
                let hudBottom = size.height - max(16, view?.safeAreaInsets.top ?? 0) - 88
                let bandBottom = roomBounds.maxY + 4
                let height = min(78, hudBottom - bandBottom - 8,
                                 max(0, roomBounds.width/2 - 96))
                if height >= 38 {
                    let anchor = ToxicEnvironmentPlan.propAnchorY
                    let names: [String]
                    switch plan.theme {
                    case .containment: names = ["world2_prop_tank", "world2_prop_wall"]
                    case .runoff: names = ["world2_prop_pipe", "world2_prop_vegetation"]
                    case .ruins: names = ["world2_prop_boulder", "world2_prop_wall"]
                    case .boss: names = ["world2_prop_wall", "world2_prop_tank"]
                    }
                    for (index, name) in names.enumerated() {
                        let x = index == 0 ? roomBounds.minX+height/2+3 : roomBounds.maxX-height/2-3
                        let position = CGPoint(x: x,y: bandBottom+height*anchor)
                        let frame = CGRect(x: x-height/2,y: bandBottom,width: height,height: height)
                        guard !frame.intersects(roomBounds),
                              abs(x-roomBounds.midX) >= 80+height/2 else { continue }
                        AuthoredEnvironmentRenderer.installGroundedProp(asset: name,
                            position: position, size: CGSize(width: height,height: height),
                            anchorY: anchor, bounds: roomBounds, in: root,
                            texture: { [weak self] in self?.worldOneTexture(named: $0) })
                        root.children.last?.name = "toxicNorthLandmark"
                    }
                }
            }
            // Flat, nonblocking fragments are the only new art allowed
            // inside the walkable area. Large solid props stay outside.
            let patches = TerrainHazards.patches(world: 1, room: max(1, wave), bounds: roomBounds)
            let reserved = [entryPoint, authoredGatePosition].map {
                CGRect(x: $0.x-64, y: $0.y-64, width: 128, height: 128)
            }
            if let debris = worldOneTexture(named: "world2_prop_debris") {
                // Trim the inspected transparent border from the existing
                // debris image; reuse a single texture for all fragments.
                let crop = CGRect(x: 28,y: 24,width: 456,height: 314)
                let trimmed = SKTexture(rect: crop.applying(CGAffineTransform(scaleX: 1.0/512,y: 1.0/512)), in: debris)
                trimmed.filteringMode = .linear
                var occupied: [CGRect] = []
                func addFragment(x: CGFloat, y: CGFloat, width: CGFloat, facing: Int, angle: CGFloat = 0) {
                    let height = width * 0.65
                    // Reserve the rotated sprite's full envelope, including
                    // a margin so loose fragments never touch hazard rims.
                    let envelope = CGRect(x: x-width*0.65, y: y-width*0.65,
                                          width: width*1.3, height: width*1.3)
                    guard roomBounds.contains(envelope),
                          !patches.contains(where: { $0.frame.insetBy(dx: -8, dy: -8).intersects(envelope) }),
                          !reserved.contains(where: { $0.intersects(envelope) }),
                          !occupied.contains(where: { $0.intersects(envelope.insetBy(dx: -12, dy: -12)) }) else { return }
                    let fragment = SKSpriteNode(texture: trimmed)
                    fragment.name = "toxicGroundFragment"
                    fragment.position = CGPoint(x: x, y: y)
                    let scale = min(width/crop.width,height/crop.height)
                    fragment.size = CGSize(width: crop.width*scale,height: crop.height*scale)
                    fragment.xScale = CGFloat(facing)
                    fragment.zRotation = angle
                    fragment.alpha = 0.94
                    fragment.color = SKColor(red: 0.37,green: 0.32,blue: 0.20,alpha: 1)
                    fragment.colorBlendFactor = 0.12
                    fragment.zPosition = -12
                    let dx = (256-crop.midX)*scale*fragment.xScale
                    let dy = (32-crop.midY)*scale
                    let contact = CGPoint(x: x+dx*cos(angle)-dy*sin(angle),
                                          y: y+dx*sin(angle)+dy*cos(angle))
                    AuthoredEnvironmentRenderer.installGroundContact(asset: "world2_prop_debris",
                        position: contact,size: CGSize(width:512*scale,height:512*scale),
                        zPosition: -12.2,in: root,rotation: angle,mirrored: facing < 0,lowProfile: true)
                    root.addChild(fragment)
                    occupied.append(envelope)
                }
                // Tactical rooms retain their verified edge layout.
                for side in [-1, 1] {
                    for (index, fraction) in [CGFloat(0.12), 0.29, 0.47, 0.65, 0.84].enumerated() {
                        // Alternate larger and smaller edge deposits and
                        // avoid forming identical rows of loose objects.
                        let width: CGFloat = 34+CGFloat((index*2+wave+side+1)%4)*4
                        let inset = max(22, width*0.65+1)+CGFloat((index+wave)%3)*3
                        let x = side < 0 ? roomBounds.minX+inset : roomBounds.maxX-inset
                        let y = roomBounds.minY+roomBounds.height*fraction+CGFloat((index*7+wave)%13-6)
                        addFragment(x: x, y: y, width: width, facing: side,
                                    angle: CGFloat((index+wave)%5-2)*0.10)
                    }
                }
                if expandedArenaPreview {
                    // A survival camera sees only part of the larger map.
                    // Scatter sparse, ankle-height, nonblocking fragments
                    // through interior side lanes as well as the perimeter.
                    // Keep the center approach open and the work bounded.
                    let columns = min(8, max(4, Int(ceil(roomBounds.width/120))))
                    let rows = min(10, max(4, Int(ceil(roomBounds.height/135))))
                    for row in 0..<rows {
                        for column in 0..<columns {
                            let seed = wave*97 + row*37 + column*19
                            let dx = CGFloat(seed%23-11)
                            let dy = CGFloat((seed*7)%31-15)
                            let x = roomBounds.minX + roomBounds.width*(CGFloat(column)+0.5)/CGFloat(columns) + dx
                            let y = roomBounds.minY + roomBounds.height*(CGFloat(row)+0.5)/CGFloat(rows) + dy
                            guard abs(x-roomBounds.midX) >= 46 else { continue }
                            addFragment(x: x, y: y, width: CGFloat(25+seed%10),
                                        facing: seed.isMultiple(of: 2) ? 1 : -1,
                                        angle: CGFloat(seed%7-3)*0.12)
                        }
                    }
                }
            }
            installVisibleExterior(in: root, displayWorld: 2)
            zoneScenery.addChild(root)
            return
        case 3?:
            let bounds = roomBounds
            let hudBottom = size.height - max(16, view?.safeAreaInsets.top ?? 0) - 88
            let band = CGRect(x: 0,y: bounds.maxY,width: size.width,
                              height: max(0,hudBottom-bounds.maxY))
            let reserved = [entryPoint, authoredGatePosition].map {
                CGRect(x: $0.x-64,y: $0.y-64,width: 128,height: 128)
            }
            let plan = FrostEnvironmentPlan.make(room: max(1,wave),bounds: bounds,
                northBand: band,patches: TerrainHazards.patches(world: 3,room: max(1,wave),bounds: bounds),
                reserved: reserved,expanded: expandedArenaPreview)
            zoneScenery.removeAllChildren()
            arena.childNode(withName: "campaignExterior")?.removeFromParent()
            arena.childNode(withName: "expandedArenaPreviewGround")?.isHidden = true
            arena.childNode(withName: "roomArtwork")?.isHidden = true
            let root = FrostEnvironment.make(plan,
                texture: { [weak self] in self?.worldOneTexture(named: $0) })
            installVisibleExterior(in: root, displayWorld: 3)
            zoneScenery.addChild(root)
            return
        case 2?:
            let bounds = roomBounds
            let hudBottom = size.height - max(16, view?.safeAreaInsets.top ?? 0) - 88
            let band = CGRect(x: 0,y: bounds.maxY,width: size.width,
                              height: max(0,hudBottom-bounds.maxY))
            let reserved = [entryPoint, authoredGatePosition].map {
                CGRect(x: $0.x-64,y: $0.y-64,width: 128,height: 128)
            }
            let plan = IronEnvironmentPlan.make(room: max(1,wave),bounds: bounds,
                northBand: band,patches: TerrainHazards.patches(world: 2,room: max(1,wave),bounds: bounds),
                reserved: reserved,expanded: expandedArenaPreview)
            zoneScenery.removeAllChildren()
            arena.childNode(withName: "campaignExterior")?.removeFromParent()
            arena.childNode(withName: "expandedArenaPreviewGround")?.isHidden = true
            arena.childNode(withName: "roomArtwork")?.isHidden = true
            let root = IronEnvironment.make(plan,
                texture: { [weak self] in self?.worldOneTexture(named: $0) })
            installVisibleExterior(in: root, displayWorld: 4)
            zoneScenery.addChild(root)
            return
        default:
            break
        }

        // Legacy scenery covers missing packs and worlds without authored environments.
        let zone = selectedWorld.biome == 1 ? max(1, requestedZone) : max(2, requestedZone)
        zoneScenery.removeAllChildren()
        let roomArt = arena.childNode(withName: "roomArtwork")
        arena.childNode(withName: "campaignExterior")?.removeFromParent()

        if selectedWorld.biome == 4 {
            let frost = SKSpriteNode(texture: FrostFloorArt.texture(for: size))
            frost.name = "frostAmbientBackdrop"
            frost.size = size
            frost.position = CGPoint(x: size.width / 2, y: size.height / 2)
            frost.zPosition = -19
            zoneScenery.addChild(frost)
        }
        arena.childNode(withName: "expandedArenaPreviewGround")?.isHidden = false
        roomArt?.childNode(withName: "forestAmbientBackdrop")?.isHidden = true
        roomArt?.childNode(withName: "floodedAmbientBackdrop")?.isHidden = selectedWorld.biome != 1
        roomArt?.childNode(withName: "toxicAmbientBackdrop")?.isHidden = selectedWorld.biome != 2
        if let floor = roomArt?.childNode(withName: "roomFloor") as? SKShapeNode {
            floor.fillColor = selectedWorld.biome == 2
                ? SKColor(red: 0.18, green: 0.22, blue: 0.14, alpha: 0.13)
                : (selectedWorld.biome == 1
                    ? SKColor(red: 0.10, green: 0.19, blue: 0.23, alpha: 0.14)
                    : (zone == 1
                        ? SKColor(red: 0.16, green: 0.25, blue: 0.20, alpha: 0.16)
                        : SKColor(red: 0.18, green: 0.28, blue: 0.20, alpha: 0.12)))
            floor.strokeColor = .clear
        }
        roomArt?.childNode(withName: "roomContactEdge")?.alpha = 0.32
        // Scrapyard floors need a separate visual identity from the forest.
        // Faded plate seams and scattered bolt heads are purely atmospheric;
        // they do not modify water hazard geometry or movement collision.
        if selectedWorld.biome == 1 {
            let floorDetail = SKNode()
            floorDetail.name = "scrapyardFloorDetail"
            floorDetail.zPosition = -0.75
            zoneScenery.addChild(floorDetail)
            for index in 0..<17 {
                let seed = index * 41 + wave * 23
                let fx = CGFloat((seed * 31 + 7) % 101) / 101
                let fy = CGFloat((seed * 17 + 11) % 97) / 97
                let mark = SKShapeNode(rectOf: CGSize(
                    width: CGFloat(13 + seed % 13), height: 4),
                    cornerRadius: 1)
                mark.name = "scrapyardFloorSeam"
                mark.position = CGPoint(
                    x: roomBounds.minX + 38 + (roomBounds.width - 76) * fx,
                    y: roomBounds.minY + 40 + (roomBounds.height - 80) * fy)
                mark.zRotation = CGFloat(seed % 5 - 2) * 0.27
                mark.fillColor = SKColor(red: 0.38, green: 0.42,
                                         blue: 0.43, alpha: 0.19)
                mark.strokeColor = .clear
                floorDetail.addChild(mark)
                if index.isMultiple(of: 3) {
                    let bolt = SKShapeNode(circleOfRadius: 2)
                    bolt.name = "scrapyardFloorBolt"
                    bolt.position = CGPoint(x: 7, y: 0)
                    bolt.fillColor = SKColor(red: 0.59, green: 0.48,
                                             blue: 0.32, alpha: 0.4)
                    bolt.strokeColor = .clear
                    mark.addChild(bolt)
                }
            }
        }
        // Alternate prop placement between rooms so successive arenas feel less repetitive.
        let count = selectedWorld.biome == 1 ? 6+(wave%2) : (zone <= 1 ? 8+(wave%3) : 5+(wave%3))
        let roomVariant = (((wave-1)%4)+4)%4
        for index in 0..<count {
            let leftSide = (index + roomVariant).isMultiple(of: 2)
            let side: CGFloat = zone == 1 ? (leftSide ? 0.16 : 0.84) : (leftSide ? 0.09 : 0.91)
            let x = size.width*side + CGFloat(((index*7+roomVariant*3)%5)-2)*8
            let spacing = max(18, (roomBounds.height-120)/CGFloat(count))
            let shift = CGFloat(((index*11+wave*7)%19)-9)
            let y = min(roomBounds.maxY-36, max(roomBounds.minY+36,
                roomBounds.minY+60+CGFloat(index)*spacing+shift))
            let prop: SKShapeNode
            // Later worlds retain their existing biome props.
            switch zone {
            case 1: // Dense overgrowth.
                prop = SKShapeNode(ellipseOf: CGSize(width: 30, height: 17))
                prop.fillColor = .systemMint
            case 2: // Ruined concrete blocks.
                prop = SKShapeNode(rectOf: CGSize(width: 27, height: 21), cornerRadius: 2)
                prop.fillColor = .darkGray
            default:
                prop = SKShapeNode(rectOf: CGSize(width: 12, height: 34), cornerRadius: 3)
                prop.fillColor = .systemRed
            }
            prop.strokeColor = .white.withAlphaComponent(0.22)
            prop.lineWidth = 1
            prop.alpha = selectedWorld.biome == 2 ? 0.94 : (zone == 1 ? 0.92 : 0.55)
            prop.position = CGPoint(x: x, y: y)

            zoneScenery.addChild(prop)
            if selectedWorld.biome == 4 {
                prop.fillColor = .clear
                prop.strokeColor = .clear
                prop.alpha = 0.95
                for shard in 0..<3 {
                    let h = CGFloat(24 + (index * 11 + shard * 17) % 35)
                    let path = CGMutablePath()
                    path.move(to: CGPoint(x: -7, y: -8))
                    path.addLine(to: CGPoint(x: -5, y: h * 0.65))
                    path.addLine(to: CGPoint(x: 1, y: h))
                    path.addLine(to: CGPoint(x: 9, y: h * 0.55))
                    path.addLine(to: CGPoint(x: 7, y: -8))
                    path.closeSubpath()
                    let crystal = SKShapeNode(path: path)
                    crystal.fillColor = SKColor(red: 0.18, green: 0.51, blue: 0.74, alpha: 1)
                    crystal.strokeColor = SKColor(red: 0.65, green: 0.90, blue: 1, alpha: 1)
                    crystal.lineWidth = 1.5
                    crystal.position.x = CGFloat(shard - 1) * 12
                    crystal.zRotation = CGFloat(shard - 1) * -0.15
                    prop.addChild(crystal)
                }
                continue
            }
            if zone == 3 {
                // Existing later-world industrial guardian markers remain.
                let beacon = SKShapeNode(circleOfRadius: 5)
                beacon.position.y = 15
                beacon.fillColor = .systemOrange
                beacon.strokeColor = .systemYellow
                beacon.glowWidth = 3
                beacon.zPosition = 2
                prop.addChild(beacon)
                beacon.run(.repeatForever(.sequence([
                    .fadeAlpha(to: 0.25, duration: 0.75),
                    .fadeAlpha(to: 1, duration: 0.75)
                ])))
            }
            if zone == 2 && selectedWorld.biome != 2 {
                // Weathered ruins: cracked capstone and recessed masonry joint.
                let cap = SKShapeNode(rectOf: CGSize(width: 30, height: 6), cornerRadius: 1)
                cap.fillColor = SKColor(red: 0.43, green: 0.47, blue: 0.45, alpha: 1)
                cap.strokeColor = .clear
                cap.position.y = 9
                cap.zPosition = 1
                prop.addChild(cap)
                let seam = SKShapeNode(rectOf: CGSize(width: 2, height: 14))
                seam.fillColor = .black.withAlphaComponent(0.4)
                seam.strokeColor = .clear
                seam.position = CGPoint(x: -3, y: -5)
                seam.zPosition = 1
                prop.addChild(seam)
            }
            if selectedWorld.biome == 2 {
                addToxicEdgeProp(to: prop, index: index,
                                 leftSide: leftSide, guardian: zone == 3)
            }
            if selectedWorld.biome == 1 && index.isMultiple(of: 2) {
                // Iron Wastes scrapyard identity: layered salvaged plating and
                // riveted beams frame the flooded industrial arena. Decorative
                // only: the existing water hazard owns collision and slowdown.
                let scrap = SKShapeNode(rectOf: CGSize(
                    width: CGFloat(26 + index % 3 * 7), height: 15),
                    cornerRadius: 2)
                scrap.name = "scrapyardPlating"
                scrap.fillColor = SKColor(red: 0.31, green: 0.36,
                                         blue: 0.39, alpha: 0.96)
                scrap.strokeColor = SKColor(red: 0.56, green: 0.43,
                                           blue: 0.27, alpha: 0.9)
                scrap.lineWidth = 2
                scrap.zRotation = CGFloat(index % 3 - 1) * 0.18
                scrap.position = CGPoint(x: leftSide ? 8 : -8, y: -13)
                scrap.zPosition = 1.4
                prop.addChild(scrap)
                for side: CGFloat in [-1, 1] {
                    let rivet = SKShapeNode(circleOfRadius: 1.8)
                    rivet.fillColor = .lightGray
                    rivet.strokeColor = .clear
                    rivet.position = CGPoint(x: side * 9, y: 0)
                    scrap.addChild(rivet)
                }
                if index.isMultiple(of: 4) {
                    let beam = SKShapeNode(rectOf: CGSize(width: 9, height: 40),
                                           cornerRadius: 2)
                    beam.name = "scrapyardBeam"
                    beam.fillColor = SKColor(red: 0.28, green: 0.30,
                                             blue: 0.31, alpha: 1)
                    beam.strokeColor = .systemOrange.withAlphaComponent(0.7)
                    beam.lineWidth = 1.5
                    beam.zRotation = leftSide ? -0.12 : 0.12
                    beam.position.y = 11
                    beam.zPosition = 1.2
                    prop.addChild(beam)
                }
            }
            if zone == 1 && selectedWorld.biome == 1 {
                // Flooded Outpost has metal piers, eroded blocks and driftwood,
                // not broadleaf trees borrowed from the forest. These are
                // decorative edge props; water slowdowns come from hazards.
                addFloodedEdgeProp(to: prop, index: index, leftSide: leftSide)
            }
        }
    }

    // Production art takes precedence when a validated PNG is bundled in the app.
    // Until then, existing procedural textures keep the game fully playable.
    // XcodeGen can copy ArtAssets either to the bundle root or into an ArtAssets folder.
    // Resolve both layouts so a successful bundle check also means the game can display the PNG.
    private func productionImage(named name: String) -> UIImage? {
        // Authored assets stay separate so CI generators cannot overwrite them.
        let authored = ["grunt_idle": "grunt_polished",
                        "scout_idle": "scout_polished",
                        "raider_idle": "raider_polished",
                        "heavy_idle": "heavy_polished",
                        "shooter_idle": "shooter_polished",
                        "lobber_idle": "lobber_polished",
                        "forest_pine": "forest_pine_polished",
                        "forest_broadleaf": "forest_broadleaf_polished"]
        if let replacement = authored[name],
           let image = productionImage(named: replacement) { return image }
        if let image = UIImage(named: name) { return image }
        for subdirectory in [nil, "ArtAssets"] as [String?] {
            if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: subdirectory),
               let image = UIImage(contentsOfFile: url.path) {
                return image
            }
        }
        return nil
    }

    private func productionTexture(named name: String, fallback: SKTexture) -> SKTexture {
        guard let image = productionImage(named: name) else { return fallback }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        return texture
    }

    private lazy var pilotArmorTexture: SKTexture = {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 96, height: 112))
        let image = renderer.image { _ in
            let torso = UIBezierPath()
            torso.move(to: CGPoint(x: 31, y: 12))
            torso.addLine(to: CGPoint(x: 65, y: 12))
            torso.addLine(to: CGPoint(x: 80, y: 29))
            torso.addLine(to: CGPoint(x: 73, y: 86))
            torso.addLine(to: CGPoint(x: 60, y: 104))
            torso.addLine(to: CGPoint(x: 36, y: 104))
            torso.addLine(to: CGPoint(x: 23, y: 86))
            torso.addLine(to: CGPoint(x: 16, y: 29))
            torso.close()
            UIColor(red: 0.12, green: 0.26, blue: 0.36, alpha: 1).setFill()
            torso.fill()
            UIColor(red: 0.59, green: 0.88, blue: 0.89, alpha: 1).setStroke()
            torso.lineWidth = 4
            torso.stroke()
            let chest = UIBezierPath(roundedRect: CGRect(x: 32, y: 49, width: 32, height: 33), cornerRadius: 6)
            UIColor(red: 0.07, green: 0.13, blue: 0.22, alpha: 1).setFill()
            chest.fill()
            let helmet = UIBezierPath(roundedRect: CGRect(x: 28, y: 15, width: 40, height: 33), cornerRadius: 10)
            UIColor(red: 0.18, green: 0.35, blue: 0.46, alpha: 1).setFill()
            helmet.fill()
            UIColor(red: 0.60, green: 0.89, blue: 0.95, alpha: 1).setStroke()
            helmet.lineWidth = 2
            helmet.stroke()
            let visor = UIBezierPath(roundedRect: CGRect(x: 32, y: 28, width: 32, height: 9), cornerRadius: 4)
            UIColor(red: 0.24, green: 0.88, blue: 0.98, alpha: 1).setFill()
            visor.fill()
        }
        return SKTexture(image: image)
    }()

    private lazy var enemyChassisTexture: SKTexture = {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 90))
        let image = renderer.image { _ in
            let outline = UIBezierPath()
            outline.move(to: CGPoint(x: 19, y: 17))
            outline.addLine(to: CGPoint(x: 32, y: 7))
            outline.addLine(to: CGPoint(x: 48, y: 7))
            outline.addLine(to: CGPoint(x: 61, y: 17))
            outline.addLine(to: CGPoint(x: 70, y: 47))
            outline.addLine(to: CGPoint(x: 58, y: 78))
            outline.addLine(to: CGPoint(x: 22, y: 78))
            outline.addLine(to: CGPoint(x: 10, y: 47))
            outline.close()
            UIColor(red: 0.20, green: 0.28, blue: 0.32, alpha: 1).setFill()
            outline.fill()
            UIColor(red: 0.65, green: 0.82, blue: 0.84, alpha: 1).setStroke()
            outline.lineWidth = 3
            outline.stroke()
            let panel = UIBezierPath(roundedRect: CGRect(x: 24, y: 24, width: 32, height: 29), cornerRadius: 5)
            UIColor(red: 0.07, green: 0.12, blue: 0.17, alpha: 1).setFill()
            panel.fill()
            let slit = UIBezierPath(roundedRect: CGRect(x: 25, y: 29, width: 30, height: 7), cornerRadius: 3)
            UIColor(red: 0.68, green: 0.96, blue: 0.91, alpha: 1).setFill()
            slit.fill()
        }
        return SKTexture(image: image)
    }()

    /// The Frontier Guardian's illustrated layers are arranged as one
    /// deliberate boss silhouette. Fully opaque rock, dark undercuts, curved
    /// roots and foliage replace the previous stack of see-through rectangles.
    /// Keeping this visual helper separate preserves combat radius/timers.
    private func installFrontierGuardianArtwork(on node: SKShapeNode) {
        let outline = SKColor(red: 0.085, green: 0.17, blue: 0.14, alpha: 1)
        let shadow = SKColor(red: 0.13, green: 0.25, blue: 0.20, alpha: 1)
        let bark = SKColor(red: 0.22, green: 0.34, blue: 0.25, alpha: 1)
        let stone = SKColor(red: 0.38, green: 0.46, blue: 0.35, alpha: 1)
        let highlight = SKColor(red: 0.57, green: 0.60, blue: 0.40, alpha: 1)
        let moss = SKColor(red: 0.27, green: 0.55, blue: 0.29, alpha: 1)
        let darkMoss = SKColor(red: 0.15, green: 0.38, blue: 0.22, alpha: 1)
        let bronze = SKColor(red: 0.76, green: 0.57, blue: 0.32, alpha: 1)

        func plate(_ vertices: [CGPoint], color: SKColor, edge: SKColor,
                   width: CGFloat = 2.3, depth: CGFloat = 1) -> SKShapeNode {
            let contour = CGMutablePath()
            if let first = vertices.first {
                contour.move(to: first)
                for point in vertices.dropFirst() { contour.addLine(to: point) }
                contour.closeSubpath()
            }
            let shape = SKShapeNode(path: contour)
            shape.fillColor = color
            shape.strokeColor = edge
            shape.lineWidth = width
            shape.lineJoin = .round
            shape.zPosition = depth
            node.addChild(shape)
            return shape
        }
        let shadowPad = SKShapeNode(ellipseOf: CGSize(width: 145, height: 25))
        shadowPad.position = CGPoint(x: 0, y: -75)
        shadowPad.fillColor = .black.withAlphaComponent(0.38)
        shadowPad.strokeColor = .clear
        shadowPad.zPosition = -0.5
        node.addChild(shadowPad)

        // The broad legs and hooked root-knuckles anchor a heavyweight boss.
        for side: CGFloat in [-1, 1] {
            plate([CGPoint(x: side * 10, y: -31),
                   CGPoint(x: side * 34, y: -28),
                   CGPoint(x: side * 39, y: -61),
                   CGPoint(x: side * 27, y: -71),
                   CGPoint(x: side * 9, y: -66)],
                  color: shadow, edge: outline, depth: 0.2)
            plate([CGPoint(x: side * 16, y: -58),
                   CGPoint(x: side * 36, y: -53),
                   CGPoint(x: side * 51, y: -72),
                   CGPoint(x: side * 22, y: -76),
                   CGPoint(x: side * 9, y: -67)],
                  color: stone, edge: outline, depth: 1.2)
            plate([CGPoint(x: side * 31, y: 27),
                   CGPoint(x: side * 66, y: 24),
                   CGPoint(x: side * 70, y: -13),
                   CGPoint(x: side * 55, y: -47),
                   CGPoint(x: side * 44, y: -41),
                   CGPoint(x: side * 48, y: 0),
                   CGPoint(x: side * 24, y: -9)],
                  color: bark, edge: outline, depth: 0.3)
            plate([CGPoint(x: side * 53, y: -35),
                   CGPoint(x: side * 64, y: -33),
                   CGPoint(x: side * 75, y: -53),
                   CGPoint(x: side * 69, y: -67),
                   CGPoint(x: side * 56, y: -56)],
                  color: stone, edge: outline, depth: 1.1)
            plate([CGPoint(x: side * 61, y: -54),
                   CGPoint(x: side * 78, y: -71),
                   CGPoint(x: side * 66, y: -73)],
                  color: highlight, edge: outline, width: 1.5, depth: 1.4)
        }
        plate([CGPoint(x: -41, y: 42), CGPoint(x: -22, y: 56),
               CGPoint(x: 19, y: 56), CGPoint(x: 43, y: 34),
               CGPoint(x: 40, y: -32), CGPoint(x: 19, y: -54),
               CGPoint(x: -25, y: -51), CGPoint(x: -45, y: -26)],
              color: shadow, edge: outline, width: 4, depth: 1)
        plate([CGPoint(x: -33, y: 30), CGPoint(x: -18, y: 47),
               CGPoint(x: 17, y: 46), CGPoint(x: 35, y: 29),
               CGPoint(x: 31, y: -26), CGPoint(x: 11, y: -39),
               CGPoint(x: -14, y: -38), CGPoint(x: -34, y: -19)],
              color: stone, edge: highlight, width: 3, depth: 2)
        // Asymmetric cliff-rock shoulder plates read differently from the
        // normal unit sprites even on small mobile screens.
        for side: CGFloat in [-1, 1] {
            let shoulder = plate([
                CGPoint(x: side * 23, y: 42),
                CGPoint(x: side * 44, y: 58),
                CGPoint(x: side * 68, y: 43),
                CGPoint(x: side * 62, y: 10),
                CGPoint(x: side * 35, y: -7),
                CGPoint(x: side * 19, y: 18)],
                color: stone, edge: outline, width: 3, depth: 3)
            shoulder.name = side < 0 ? "guardianArmorLeft" : "guardianArmorRight"
            plate([CGPoint(x: side * 29, y: 36),
                   CGPoint(x: side * 44, y: 50),
                   CGPoint(x: side * 58, y: 37),
                   CGPoint(x: side * 41, y: 26)],
                  color: highlight, edge: .clear, width: 0, depth: 3.1)
            // Branch-like crown points give the silhouette a forest identity.
            plate([CGPoint(x: side * 15, y: 45),
                   CGPoint(x: side * 24, y: 73),
                   CGPoint(x: side * 37, y: 87),
                   CGPoint(x: side * 35, y: 58),
                   CGPoint(x: side * 44, y: 69),
                   CGPoint(x: side * 43, y: 39)],
                  color: bark, edge: outline, width: 3, depth: 1.7)
        }
        // A carved face, separated bright eyes, and heavy upper brow.
        plate([CGPoint(x: -28, y: 42), CGPoint(x: -18, y: 59),
               CGPoint(x: 17, y: 61), CGPoint(x: 30, y: 41),
               CGPoint(x: 21, y: 5), CGPoint(x: 0, y: -3),
               CGPoint(x: -21, y: 8)],
              color: bark, edge: outline, width: 3, depth: 3.2)
        plate([CGPoint(x: -30, y: 44), CGPoint(x: -12, y: 54),
               CGPoint(x: 9, y: 54), CGPoint(x: 28, y: 44),
               CGPoint(x: 17, y: 37), CGPoint(x: -19, y: 35)],
              color: stone, edge: outline, depth: 3.5)
        for side: CGFloat in [-1, 1] {
            let eye = SKShapeNode(ellipseOf: CGSize(width: 12, height: 9))
            eye.position = CGPoint(x: side * 13, y: 27)
            eye.fillColor = .systemGreen
            eye.strokeColor = SKColor(red: 0.79, green: 1, blue: 0.56, alpha: 1)
            eye.lineWidth = 1.5
            eye.glowWidth = 3
            eye.zPosition = 4
            node.addChild(eye)
        }
        // Varied leaf masses and little growths are foreground silhouette
        // details, not a flat horizontal decal over the arena.
        for (index, position) in [
            CGPoint(x: -48, y: 56), CGPoint(x: -32, y: 72),
            CGPoint(x: -8, y: 68), CGPoint(x: 16, y: 74),
            CGPoint(x: 44, y: 58), CGPoint(x: 54, y: 37),
            CGPoint(x: -55, y: 34)
        ].enumerated() {
            let tuft = SKShapeNode(ellipseOf: CGSize(
                width: index.isMultiple(of: 2) ? 25 : 21,
                height: index.isMultiple(of: 3) ? 17 : 14))
            tuft.position = position
            tuft.zRotation = CGFloat(index - 3) * 0.13
            tuft.fillColor = index.isMultiple(of: 2) ? moss : darkMoss
            tuft.strokeColor = SKColor(red: 0.41, green: 0.61,
                                       blue: 0.32, alpha: 1)
            tuft.lineWidth = 1.7
            tuft.zPosition = 5
            node.addChild(tuft)
        }
        // The center reactor is intentionally high-contrast and separately
        // addressable by the existing armor-break visual transition.
        let housing = SKShapeNode(circleOfRadius: 24)
        housing.position = CGPoint(x: 0, y: -14)
        housing.fillColor = outline
        housing.strokeColor = bronze
        housing.lineWidth = 5
        housing.zPosition = 5.2
        node.addChild(housing)
        let reactor = SKShapeNode(circleOfRadius: 16)
        reactor.name = "guardianCore"
        reactor.fillColor = SKColor(red: 0.16, green: 0.95, blue: 0.66, alpha: 1)
        reactor.strokeColor = .white
        reactor.lineWidth = 2.5
        reactor.glowWidth = 7
        reactor.zPosition = 1
        housing.addChild(reactor)
        let glint = SKShapeNode(ellipseOf: CGSize(width: 8, height: 15))
        glint.position = CGPoint(x: -4, y: 5)
        glint.fillColor = .white.withAlphaComponent(0.62)
        glint.strokeColor = .clear
        glint.zPosition = 2
        reactor.addChild(glint)
    }

    /// Visible directional warnings precede fast angled raiders. The SKAction
    /// waits in wall-clock time, and pauses with the arena on interruptions.
    private func scheduleFlankSwarm(count: Int) {
        guard pendingFlankSwarm == nil, count > 0,
              activeEncounter == .tactical, phase == .playing else { return }
        let pending = PendingFlankSwarm(
            room: wave, warnedPilot: pilot.position, count: count)
        pendingFlankSwarm = pending
        let notice = SKNode()
        notice.name = "flankSwarmWarning"
        notice.zPosition = 16
        for index in 0..<count {
            let entry = FlankSwarmRules.entry(bounds: roomBounds,
                warnedPilot: pending.warnedPilot, index: index)
            let fromLeft = entry.x < roomBounds.midX
            // Use vector paths, not text glyphs: the left/right symbols
            // previously rendered as mismatched orange and blue emoji on iOS.
            let arrowPath = CGMutablePath()
            let direction: CGFloat = fromLeft ? 1 : -1
            arrowPath.move(to: CGPoint(x: -20 * direction, y: -5))
            arrowPath.addLine(to: CGPoint(x: -4 * direction, y: -5))
            arrowPath.addLine(to: CGPoint(x: -4 * direction, y: -12))
            arrowPath.addLine(to: CGPoint(x: 19 * direction, y: 0))
            arrowPath.addLine(to: CGPoint(x: -4 * direction, y: 12))
            arrowPath.addLine(to: CGPoint(x: -4 * direction, y: 5))
            arrowPath.addLine(to: CGPoint(x: -20 * direction, y: 5))
            arrowPath.closeSubpath()
            let arrow = SKShapeNode(path: arrowPath)
            arrow.name = "flankIncomingArrow"
            arrow.fillColor = .systemOrange
            arrow.strokeColor = .systemYellow
            arrow.lineWidth = 1.5
            arrow.position = CGPoint(x: entry.x, y: entry.y + 4)
            arrow.zPosition = 2
            notice.addChild(arrow)
            let beam = SKShapeNode(rectOf: CGSize(width: 7, height: 45),
                                   cornerRadius: 3)
            beam.position = CGPoint(x: entry.x, y: entry.y)
            beam.fillColor = .systemOrange.withAlphaComponent(0.52)
            beam.strokeColor = .systemYellow
            beam.lineWidth = 1.4
            notice.addChild(beam)
        }
        let alert = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        alert.name = "flankSwarmAlert"
        alert.text = "FLANK ATTACK!"
        alert.fontSize = 17
        alert.fontColor = .systemOrange
        alert.position = CGPoint(x: roomBounds.midX, y: roomBounds.maxY - 58)
        notice.addChild(alert)
        arena.addChild(notice)
        if qaReplay != nil {
            // Normal play retains its existing SpriteKit scheduling. Replay
            // must not let a render-thread SKAction choose the combat tick.
            qaFlankDue = combatTime + FlankSwarmRules.warningSeconds
        } else {
            notice.run(.sequence([
                .wait(forDuration: FlankSwarmRules.warningSeconds),
                .run { [weak self] in self?.deployFlankSwarm() },
                .removeFromParent()
            ]))
        }
    }

    private func deployFlankSwarm() {
        guard let pending = pendingFlankSwarm else { return }
        pendingFlankSwarm = nil
        guard wave == pending.room, phase == .playing,
              activeEncounter == .tactical, !roomCleared else { return }
        for index in 0..<min(pending.count, max(0, waveTarget - spawned)) {
            spawned += 1
            let before = enemies.count
            spawnEnemy(artReviewType: 2)
            guard enemies.count > before else { continue }
            let target = FlankSwarmRules.entry(bounds: roomBounds,
                warnedPilot: pending.warnedPilot, index: index)
            if TerrainHazards.spawnAllowed(target,
                radius: enemies[enemies.count - 1].radius, patches: roomHazards) {
                enemies[enemies.count - 1].node.position = target
            }
            enemies[enemies.count - 1].node.name = "flankRaider"
            enemies[enemies.count - 1].activeAt = combatTime + 0.35
        }
        spawnClock = 0
    }

    private func spawnEnemy(artReviewType: Int? = nil, factionReviewCharacter: String? = nil) {
        let isBoss = artReviewType == nil &&
            SurvivalEncounterRules.kind(world: worldMapIndex, room: wave) == .boss
        // Shooters arrive in room 6; lobbers join mixed groups from room 11.
        let roll = EncounterDirector.enemyRoll(
            world: selectedWorld.id, room: wave, slot: spawned, isBoss: isBoss)
        let miniBoss = isBoss ? frontierMiniBoss : nil
        let type = artReviewType ?? (isBoss ? (miniBoss?.role ?? 1) : WorldCatalog.enemyType(
            world: worldMapIndex, room: wave, roll: roll))
        let worldTwoCharacter = factionReviewCharacter ?? (worldMapIndex == WorldTwoCampaign.world
            ? (isBoss ? WorldTwoCampaign.bosses[wave] : WorldTwoCampaign.regulars[type])
            : FrontierFactionArt.character(world: worldMapIndex, room: wave, type: type, slot: spawned, boss: isBoss))
        let worldTwoArt = worldTwoCharacter.flatMap { character -> SKSpriteNode? in
            let sprite = SKSpriteNode()
            return WorldOneEnemyAnimation.install(on: sprite, facingLeft: false, character: character) ? sprite : nil
        }
        let usesWorldTwoArt = worldTwoArt != nil
        let radius: CGFloat = isBoss ? 37 : (type == 1 ? 23 : (type == 2 ? 17 : (type == 3 ? 26 : 14)))
        let node = SKShapeNode(circleOfRadius: radius)
        node.fillColor = type == 1 ? .systemRed : (type == 2 ? .systemPurple : (type == 3 ? .systemGray : .systemOrange))
        if type == 4 { node.fillColor = .systemBlue }
        if type == 5 { node.fillColor = .systemOrange }
        node.strokeColor = type == 1 ? .systemYellow : .white
        node.lineWidth = type == 1 ? 4 : 2
        if isBoss {
            node.fillColor = .clear
            node.strokeColor = .clear
        }
        let usesIllustratedEnemy = (!isBoss || miniBoss != nil) && productionImage(named: type == 1 ? "scout_idle" : (type == 2 ? "raider_idle" : (type == 3 ? "heavy_idle" : (type == 4 ? "shooter_idle" : (type == 5 ? "lobber_idle" : "grunt_idle"))))) != nil
        // Textured chassis overlay: preserves collision geometry while changing the visible silhouette.
        if let worldTwoArt {
            node.fillColor = .clear
            node.strokeColor = .clear
            worldTwoArt.name = "enemyArt"
            worldTwoArt.zPosition = 0.8
            node.addChild(worldTwoArt)
        } else if !isBoss || miniBoss != nil {
            // Use class-specific artwork only for matching roles; never recolor finished illustrations.
            let assetName = type == 1 ? "scout_idle" : (type == 2 ? "raider_idle" : (type == 3 ? "heavy_idle" : (type == 4 ? "shooter_idle" : (type == 5 ? "lobber_idle" : "grunt_idle"))))
            let hasProductionArt = productionImage(named: assetName) != nil
            // The collision circle must not show through transparent character art.
            if hasProductionArt {
                node.fillColor = .clear
                node.strokeColor = .clear
            }
            let armor = SKSpriteNode(texture: productionTexture(named: assetName, fallback: enemyChassisTexture))
            // A modest art-only enlargement preserves the threat silhouette
            // without modifying radius, overlap tests or ranged attack rules.
            // Give ordinary illustrated threats more readable screen presence.
            // Keep the underlying collision radius and spawn spacing unchanged.
            let illustrationScale: CGFloat = hasProductionArt ? (type == 3 ? 1.20 : 1.16) : 1
            armor.size = CGSize(
                width: radius * (hasProductionArt ? 2.48 : 2.3) * illustrationScale,
                height: radius * (hasProductionArt ? 2.74 : 2.55) * illustrationScale)
            if hasProductionArt, let image = productionImage(named: assetName) {
                armor.size.width = armor.size.height * image.size.width / max(1, image.size.height)
            }
            if let character = CharacterAnimationCatalog.enemy(world: worldMapIndex,type: type) {
                _ = WorldOneEnemyAnimation.install(on: armor,
                    facingLeft: pilot.position.x < roomBounds.midX,character: character)
            }
            if type == 4 && hasProductionArt && !WorldOneEnemyAnimation.isAnimated(armor) {
                // The long railgun and antennae leave a narrow body inside
                // the square canvas. Enlarge only its visible illustration.
                armor.size.width *= 1.12
                armor.size.height *= 1.12
                armor.position.y = radius * 0.14
            }
            if WorldOneEnemyAnimation.isAnimated(armor) { node.fillColor = .clear; node.strokeColor = .clear }
            armor.color = (type == 1 || type == 2) ? .systemRed : (type == 3 ? .gray : (type == 4 ? .systemBlue : .orange))
            armor.colorBlendFactor = hasProductionArt || WorldOneEnemyAnimation.isAnimated(armor) ? 0 : 0.72
            armor.zPosition = 0.8
            armor.name = "enemyArt"
            // Production sprites carry their own silhouette; do not draw
            // an ellipse around the artwork (it reads as a collision ring).
            node.addChild(armor)
            if hasProductionArt {
                // Ground shadow anchors illustrated enemies without obscuring their silhouette.
                let contactShadow = SKShapeNode(ellipseOf: CGSize(
                    width: radius * 2.15, height: radius * 0.57))
                contactShadow.fillColor = SKColor.black.withAlphaComponent(0.33)
                contactShadow.strokeColor = .clear
                contactShadow.position = CGPoint(x: 3, y: -radius * 0.99)
                contactShadow.name = "enemyGroundShadow"
                contactShadow.zPosition = -0.5
                node.addChild(contactShadow)
            }
            // Silhouette accents distinguish roles even when enemy colors are similar.
            if type == 2 && !hasProductionArt {
                // Fast scouts: swept-back fins, narrow frame.
                armor.xScale = 0.78
                for side: CGFloat in [-1, 1] {
                    let fin = SKShapeNode()
                    let path = CGMutablePath()
                    path.move(to: CGPoint(x: side * radius * 0.45, y: radius * 0.35))
                    path.addLine(to: CGPoint(x: side * radius * 1.5, y: radius * 0.95))
                    path.addLine(to: CGPoint(x: side * radius * 1.1, y: -radius * 0.35))
                    path.closeSubpath()
                    fin.path = path
                    fin.fillColor = .systemRed
                    fin.strokeColor = .white.withAlphaComponent(0.6)
                    fin.lineWidth = 1
                    fin.zPosition = 0.7
                    node.addChild(fin)
                }
            } else if type == 3 && !hasProductionArt {
                // Heavy units: broad angular shoulder armor.
                for side: CGFloat in [-1, 1] {
                    let plate = SKShapeNode(rectOf: CGSize(width: radius * 0.75, height: radius * 1.1), cornerRadius: 3)
                    plate.position = CGPoint(x: side * radius * 0.85, y: 0)
                    plate.fillColor = .darkGray
                    plate.strokeColor = .lightGray
                    plate.lineWidth = 2
                    plate.zPosition = 1.1
                    node.addChild(plate)
                }
            } else if type == 4 && !hasProductionArt {
                // Shooters: narrow antennae distinguish precision threats.
                for side: CGFloat in [-1, 1] {
                    let antenna = SKShapeNode(rectOf: CGSize(width: 3, height: radius * 0.85), cornerRadius: 1)
                    antenna.position = CGPoint(x: side * radius * 0.65, y: radius * 0.9)
                    antenna.fillColor = .cyan
                    antenna.strokeColor = .clear
                    antenna.zPosition = 1.2
                    node.addChild(antenna)
                }
            } else if type == 5 && !hasProductionArt {
                // Lobbers: oversized rear mortar housing.
                let mortar = SKShapeNode(ellipseOf: CGSize(width: radius * 1.55, height: radius * 0.8))
                mortar.position.y = radius * 0.8
                mortar.fillColor = .brown
                mortar.strokeColor = .systemYellow
                mortar.lineWidth = 2
                mortar.zPosition = 1.2
                node.addChild(mortar)
            }
        }
        // Salvage raiders wear mismatched scrap plates in World 2.
        // Overlay-only detail keeps enemy behavior and collision unchanged.
        if worldMapIndex == 1 && !isBoss && !usesWorldTwoArt {
            let shoulder = SKShapeNode(rectOf: CGSize(
                width: radius * 1.7, height: radius * 0.42), cornerRadius: 2)
            shoulder.name = "scrapyardEnemyArmor"
            shoulder.fillColor = SKColor(red: 0.40, green: 0.37,
                                         blue: 0.31, alpha: 0.95)
            shoulder.strokeColor = .systemOrange.withAlphaComponent(0.8)
            shoulder.lineWidth = 1
            shoulder.zPosition = 2.2
            shoulder.position.y = radius * 0.48
            shoulder.zRotation = type.isMultiple(of: 2) ? 0.08 : -0.08
            node.addChild(shoulder)
            let rivet = SKShapeNode(circleOfRadius: 2)
            rivet.fillColor = .lightGray
            rivet.strokeColor = .clear
            rivet.position.x = radius * 0.55
            shoulder.addChild(rivet)
        }
        // Layered armor plates and glowing eyes make silhouettes readable at phone scale.
        if !isBoss && !usesIllustratedEnemy && !usesWorldTwoArt {
            let shoulderWidth = radius * (type == 3 ? 1.5 : 1.25)
            let shoulder = SKShapeNode(rectOf: CGSize(width: shoulderWidth, height: radius * 0.43), cornerRadius: 3)
            shoulder.position.y = radius * 0.45
            shoulder.fillColor = type == 3 ? .darkGray : .black.withAlphaComponent(0.45)
            shoulder.strokeColor = node.strokeColor.withAlphaComponent(0.65)
            shoulder.lineWidth = 1
            shoulder.zPosition = 1.5
            node.addChild(shoulder)
            let visor = SKShapeNode(rectOf: CGSize(width: radius * 0.8, height: max(3, radius * 0.22)), cornerRadius: 2)
            visor.position.y = radius * 0.10
            visor.fillColor = type == 4 ? .cyan : (type == 5 ? .yellow : .systemRed)
            visor.strokeColor = .clear
            visor.glowWidth = 2
            visor.zPosition = 3
            node.addChild(visor)
        }
        let core = SKShapeNode(circleOfRadius: radius * 0.47)
        core.fillColor = type == 1 ? .darkGray : (type == 2 ? .magenta : .brown)
        core.strokeColor = .clear
        core.zPosition = 1
        if !usesIllustratedEnemy && !usesWorldTwoArt && !isBoss {
            node.addChild(core)
        }
        if isBoss && miniBoss == nil && !usesWorldTwoArt { BossArtwork.install(on: node, world: selectedWorld.id) }
        if type >= 4 && !usesIllustratedEnemy && !usesWorldTwoArt && !isBoss {
            let weapon = SKShapeNode(rectOf: CGSize(width: type == 5 ? 22 : 8, height: 26), cornerRadius: 3)
            weapon.fillColor = type == 5 ? .systemYellow : .systemCyan
            weapon.strokeColor = .white
            weapon.position.y = 15
            node.addChild(weapon)
        }
        // Distinct silhouettes help players recognize ranged threats before they attack.
        if type == 4 && !usesIllustratedEnemy && !usesWorldTwoArt && !isBoss {
            let visor = SKShapeNode(rectOf: CGSize(width: radius * 1.55, height: 5), cornerRadius: 2)
            visor.fillColor = .systemCyan
            visor.strokeColor = .white
            visor.position.y = radius * 0.28
            visor.zPosition = 3
            node.addChild(visor)
            let barrel = SKShapeNode(rectOf: CGSize(width: 7, height: radius * 1.7), cornerRadius: 2)
            barrel.fillColor = .systemBlue
            barrel.strokeColor = .white
            barrel.position = CGPoint(x: radius * 0.9, y: 0)
            barrel.zPosition = 2
            node.addChild(barrel)
        } else if type == 5 && !usesIllustratedEnemy && !usesWorldTwoArt && !isBoss {
            let mortar = SKShapeNode(circleOfRadius: radius * 0.5)
            mortar.fillColor = .systemYellow
            mortar.strokeColor = .white
            mortar.lineWidth = 2
            mortar.position.y = radius * 0.25
            mortar.zPosition = 3
            node.addChild(mortar)
            let base = SKShapeNode(rectOf: CGSize(width: radius * 2.2, height: 7), cornerRadius: 3)
            base.fillColor = .systemOrange
            base.strokeColor = .white
            base.position.y = -radius * 0.65
            node.addChild(base)
        }
        if type == 1 && !usesIllustratedEnemy && !usesWorldTwoArt && !isBoss {
            let armor = SKShapeNode(rectOf: CGSize(width: radius * 1.5, height: 7), cornerRadius: 3)
            armor.fillColor = .systemYellow
            armor.strokeColor = .clear
            armor.position.y = radius * 0.52
            node.addChild(armor)
        } else if type == 2 && !usesIllustratedEnemy && !usesWorldTwoArt && !isBoss {
            let wing = SKShapeNode(rectOf: CGSize(width: radius * 2.5, height: 5), cornerRadius: 2)
            wing.fillColor = .systemPurple
            wing.strokeColor = .white
            node.addChild(wing)
        }
        // Telegraphed materialization inside the room, never on the pilot.
        let candidateBounds = roomBounds.insetBy(dx: radius + 10, dy: radius + 18)
        let candidates = (0..<32).compactMap { _ -> CGPoint? in
            // Orchestrated arrival lanes distinguish flanks, crossfire, and
            // mortar groups. Every candidate still respects terrain and
            // the pilot's minimum spawn separation.
            let lane = EncounterDirector.spawnLane(room: wave, slot: spawned, isBoss: isBoss)
            let x: CGFloat
            switch lane {
            case .left: x = CGFloat.random(in: 0.08...0.36, using: &spawnRandom)
            case .right: x = CGFloat.random(in: 0.64...0.92, using: &spawnRandom)
            case .center: x = CGFloat.random(in: 0.34...0.66, using: &spawnRandom)
            }
            let vertical: ClosedRange<CGFloat> = activeEncounter.isTimed
                ? 0.06...0.94 : 0.48...0.94
            let sample = CGPoint(x: x, y: CGFloat.random(in: vertical, using: &spawnRandom))
            let location = CGPoint(
                x: candidateBounds.minX + candidateBounds.width * sample.x,
                y: candidateBounds.minY + candidateBounds.height * sample.y)
            guard TerrainHazards.spawnAllowed(location, radius: radius,
                                              patches: roomHazards) else { return nil }
            return sample
        }
        if activeEncounter == .equipmentDefense {
            // Random lanes are often too short on compact phones. Sample
            // the entire terrain-approved field, including its safe edges.
            let grid = (0...8).flatMap { row in
                (0...8).map { col in
                    CGPoint(x: CGFloat(col) / 8, y: CGFloat(row) / 8)
                }
            }
            let positions = (candidates + grid).map {
                CGPoint(x: candidateBounds.minX + candidateBounds.width * $0.x,
                        y: candidateBounds.minY + candidateBounds.height * $0.y)
            }.filter {
                TerrainHazards.spawnAllowed($0, radius: radius, patches: roomHazards)
            }
            guard let placement = EquipmentDefenseRules.defenseSpawnPosition(
                candidates: positions, pilot: pilot.position,
                reactor: defenseDevice.position, enemyRadius: radius) else {
                // Retry later; an impossible spawn must not count as an arrival.
                spawned = max(0, spawned - 1)
                return
            }
            node.position = placement
        } else {
            node.position = RoomRules.spawnPoint(
                in: roomBounds, radius: radius,
                pilot: pilot.position, candidates: candidates +
                    (worldOneLiveLayout?.kind == .passage
                        ? [CGPoint(x: 0.5, y: 0.80), CGPoint(x: 0.5, y: 0.55),
                           CGPoint(x: 0.5, y: 0.25)] : []))
        }
        if isBoss && miniBoss == nil {
            if let objective = worldOneLiveLayout?.objective {
                node.position = CGPoint(x: roomBounds.minX + objective.x,
                                        y: roomBounds.minY + objective.y)
            } else {
                node.position = CGPoint(x: roomBounds.midX,
                                        y: min(roomBounds.maxY - 140, roomBounds.midY + 70))
            }
        }
        if let art = node.childNode(withName: "enemyArt") as? SKSpriteNode,
           WorldOneEnemyAnimation.isAnimated(art) {
            art.xScale = pilot.position.x < node.position.x ? -1 : 1
        }
        node.alpha = 0.28
        let spawnRing = SKShapeNode(circleOfRadius: radius + 9)
        spawnRing.name = "spawnWarning"
        spawnRing.strokeColor = .systemOrange
        spawnRing.lineWidth = 3
        spawnRing.fillColor = .clear
        node.addChild(spawnRing)
        node.zPosition = 5
        arena.addChild(node)
        if isBoss {
            bossNode = node
            if qaStationaryRun || qaMovingRun {
                print("[PHASE4 BOSS] spawned room=\(wave)")
                fflush(stdout)
            }
        }
        let scaling = max(0, wave - 1)
        // World pacing: a fresh pilot gets breathing room early, while
        // late rooms demand more from upgraded loadouts. Boss health and
        // screenshot capture fixtures retain their established values.
        let baseEnemyHP = CampaignPacing.enemyHealth(world: worldMapIndex, room: wave, type: type)
        let healthFactor: Double
        if isBoss {
            healthFactor = 1
        } else if worldMapIndex == 0 {
            healthFactor = wave <= 5 ? 0.92 : (wave >= 16 ? 1.12 : 1)
        } else if worldMapIndex == 1 {
            healthFactor = wave <= 5 ? 0.95 : (wave >= 16 ? 1.15 : 1)
        } else {
            healthFactor = 1
        }
        let enemyHP = ProcessInfo.processInfo.arguments.contains("-captureRangedCombatFrames")
            ? 70 : max(1, Int((Double(baseEnemyHP) * healthFactor).rounded()))
        let standardSpeed = CGFloat(type == 2 ? 105 : (type == 3 ? 32 : (type == 1 ? 38 : 65))) + CGFloat(min(wave * 3, 45))
        let factionSpeed = worldTwoCharacter.flatMap { FrontierFactionArt.speedScale[$0] } ?? 1
        let speed = miniBoss?.speed ?? (isBoss ? 20 : standardSpeed * factionSpeed)
        // Keep the track and fill together above the larger illustrated sprite.
        let animatedGrunt = (node.childNode(withName: "enemyArt") as? SKSpriteNode)
            .map { WorldOneEnemyAnimation.isMossbot($0) } ?? false
        let animationCharacter = (node.childNode(withName: "enemyArt") as? SKSpriteNode)
            .flatMap { WorldOneEnemyAnimation.character(on: $0) }
        let authoredHealthOffset = animationCharacter.flatMap { CharacterAnimationCatalog.healthBarY($0) }
        let healthBarOffset: CGFloat = isBoss && miniBoss == nil ? 118 : (usesWorldTwoArt ? 64 : (authoredHealthOffset.map { CGFloat($0) } ?? (animatedGrunt ? 47 :
            (usesIllustratedEnemy ? radius * (type == 3 ? 1.66 : 1.60) + 5 : radius + 8))))
        let barWidth: CGFloat = isBoss ? 148 : min(48, radius * 2.0)
        let barHeight: CGFloat = isBoss ? 8 : 4
        let healthTrack = SKShapeNode(rectOf: CGSize(
            width: barWidth, height: barHeight), cornerRadius: barHeight / 2)
        healthTrack.fillColor = SKColor.black.withAlphaComponent(0.7)
        healthTrack.strokeColor = .clear
        healthTrack.name = "enemyHealthTrack"
        healthTrack.position.y = healthBarOffset
        healthTrack.isHidden = !isBoss
        node.addChild(healthTrack)
        // Left-origin fill drains toward a fixed edge, not toward the center.
        let healthBar = SKShapeNode(rect: CGRect(x: 0, y: -barHeight / 2,
            width: barWidth, height: barHeight), cornerRadius: barHeight / 2)
        healthBar.fillColor = .systemGreen
        healthBar.strokeColor = .clear
        healthBar.position = CGPoint(x: -barWidth / 2, y: healthBarOffset)
        healthBar.isHidden = !isBoss
        healthBar.zPosition = 2
        node.addChild(healthBar)
        if isBoss {
            // The named boss bar is legible at iPhone scale, unlike the same
            // tiny anonymous bar used for grunts.
            let nameplate = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            nameplate.name = "guardianBossNameplate"
            nameplate.text = roomBossName ?? selectedWorld.boss
            nameplate.fontSize = 11
            nameplate.fontColor = .systemYellow
            nameplate.position.y = healthBarOffset + 13
            nameplate.zPosition = 2
            node.addChild(nameplate)
        }
        enemies.append(Enemy(node: node, health: enemyHP, maxHealth: enemyHP, healthBar: healthBar, speed: speed, reward: CampaignPacing.killCoins(type: type, isBoss: isBoss), behavior: type, radius: radius, activeAt: combatTime + 0.9, weavePhase: CGFloat.random(in: 0...(2 * .pi), using: &spawnRandom), nextAttack: combatTime + 1.7, worldTwoCharacter: worldTwoCharacter))
        qaRecordState("spawn type=\(type)")
    }

    #if DEBUG
    private var enemyReviewStart: TimeInterval?
    private var enemyReviewStage = -1
    private weak var enemyReviewSubject: SKShapeNode?
    private let enemyReviewEnabled = ProcessInfo.processInfo.arguments.contains("-captureBuild337EnemySequence")

    /// Staged inputs on real gameplay entities. Pursuit, contact damage, rifle
    /// hits and kill cleanup run their production paths; this is not a balance trial.
    private func updateEnemyReview() {
        guard enemyReviewEnabled else { return }
        if enemyReviewStart == nil { enemyReviewStart = clock }
        let elapsed = clock - enemyReviewStart!
        let boundaries: [TimeInterval] = [0.8, 1.8, 3.3, 4.5, 5.3, 6.2, 8.2, 10.2, 12.2, 14.2]
        let stage = boundaries.filter { elapsed >= $0 }.count
        guard stage != enemyReviewStage else { return }
        enemyReviewStage = stage
        let names = ["spawn", "idle", "movement", "attack", "hit", "defeat",
                     "crowded", "survival", "reactor", "boss", "done"]
        func enter(_ room: Int, roles: [Int]) {
            worldMapIndex = 0
            wave = room - 1
            gateUnlocked = true
            startWave()
            pilot.position = worldOneLiveLayout?.kind == .passage
                ? CGPoint(x: roomBounds.midX, y: roomBounds.minY + 12*28)
                : CGPoint(x: roomBounds.midX, y: roomBounds.midY - 145)
            movementTarget = nil
            for (slot, role) in roles.enumerated() {
                spawned += 1
                spawnEnemy(artReviewType: role)
                let index = enemies.count - 1
                let x = CGFloat(slot % 3 - 1) * (room == 7 ? 65 : 100)
                let y = CGFloat(slot / 3) * 90 + (room == 7 ? 65 : 90)
                let candidate = CGPoint(x: pilot.position.x + x, y: pilot.position.y + y)
                if TerrainHazards.spawnAllowed(candidate, radius: enemies[index].radius, patches: roomHazards) {
                    enemies[index].node.position = candidate
                }
                enemies[index].activeAt = combatTime + (room == 7 ? 100 : 0)
            }
            lastShot = combatTime + 1000
            updateArenaCamera(delta: 1)
            zoneBanner.removeAllActions()
            zoneBanner.alpha = 0
            controlsHint.isHidden = true
        }
        switch stage {
        case 0:
            precondition(WorldOneEnemyAnimation.mossbotAvailable)
            enter(7, roles: [0, 0, 0])
            enemyReviewSubject = enemies[0].node
            print("[ENEMY REVIEW READY] frames=40 normalGameplayArt=true")
        case 1:
            for enemy in enemies {
                enemy.node.alpha = 1
                enemy.node.childNode(withName: "spawnWarning")?.removeFromParent()
            }
        case 2:
            for index in enemies.indices { enemies[index].activeAt = combatTime }
        case 3:
            if let subject = enemyReviewSubject {
                subject.position = CGPoint(x: pilot.position.x + 24, y: pilot.position.y)
                pilotShieldUntil = 0
            }
        case 4:
            if let index = enemies.firstIndex(where: { $0.node === enemyReviewSubject }) {
                lastShot = -100
                shoot(at: enemies[index].node.position, selectedIndex: index)
                lastShot = combatTime + 1000
            }
        case 5:
            if let index = enemies.firstIndex(where: { $0.node === enemyReviewSubject }) {
                enemies[index].health = 0
                removeDefeatedEnemies()
                precondition(arena.childNode(withName: "enemyDefeatVisual") != nil)
            }
        case 6:
            precondition(arena.childNode(withName: "enemyDefeatVisual") == nil,
                         "The complete eight-frame defeat must finish before removal")
            enter(6, roles: [0, 0, 0, 0, 0, 1, 2, 3, 4, 5])
        case 7:
            movementTarget = CGPoint(x: pilot.position.x + 70, y: pilot.position.y + 100)
        case 8:
            enter(12, roles: [0, 0, 1, 2, 3, 4, 5])
        case 9:
            enter(20, roles: [])
            pilot.position = CGPoint(x: roomBounds.midX, y: roomBounds.midY - 100)
            spawned = 1
            spawnEnemy()
            updateArenaCamera(delta: 1)
        default:
            print("[ENEMY REVIEW DONE] stages=10")
            holdDefenseQAScreenshot = true
        }
        var label = childNode(withName: "enemyReviewStatus") as? SKLabelNode
        if label == nil {
            let node = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            node.name = "enemyReviewStatus"
            node.fontSize = 12
            node.fontColor = .cyan
            node.zPosition = 100
            addChild(node)
            label = node
        }
        label?.text = "ENEMY QA: \(names[stage].uppercased())"
        label?.position = CGPoint(x: size.width/2,
            y: size.height - (view?.safeAreaInsets.top ?? 0) - 150)
        print("[ENEMY REVIEW] stage=\(names[stage]) room=\(wave) liveEnemies=\(enemies.count)")
        fflush(stdout)
    }
    #endif

    #if DEBUG
    private let build338ReviewEnabled = ProcessInfo.processInfo.arguments.contains("-captureBuild338WorldTour")
    private var build338ReviewStart: TimeInterval?
    private var build338ReviewStage = -1
    private var build338CameraStart: CGPoint?

    private func updateBuild338Review() {
        guard build338ReviewEnabled else { return }
        if build338ReviewStart == nil { build338ReviewStart = clock }
        let elapsed = clock-build338ReviewStart!
        // Let recordVideo finish opening before leaving the entrance. The
        // first capture lost that initial two-second presentation window.
        let boundaries: [TimeInterval] = [5,8,11,14,17,20,23,26,31,34]
        let stage = boundaries.filter { elapsed >= $0 }.count
        guard stage != build338ReviewStage else { return }
        build338ReviewStage = stage
        let names = ["outpost-entry","outpost-combat","swamp","toxic-caves","reactor",
                     "boss","far-wall-portal","portal-approach","long-camera","transition","done"]
        func enter(_ room: Int, center: Bool = true) {
            worldMapIndex = 0
            wave = room-1
            gateUnlocked = true
            startWave()
            if center {
                pilot.position = CGPoint(x: roomBounds.midX,
                    y: roomBounds.midY-(activeEncounter == .equipmentDefense ? 145 : 90))
            }
            if room == worldWaveCount {
                pilot.position = CGPoint(x: roomBounds.midX,y: roomBounds.midY-100)
                spawned = 1
                spawnEnemy()
            } else {
                for kind in [0,1,4] {
                    spawned += 1
                    spawnEnemy(artReviewType: kind)
                }
            }
            lastShot = combatTime+1000
            zoneBanner.removeAllActions()
            zoneBanner.alpha = 0
            controlsHint.isHidden = true
            updateArenaCamera(delta: 1)
        }
        func clearedPassage() {
            enter(1)
            for enemy in enemies { enemy.node.removeFromParent() }
            enemies.removeAll()
            spawned = waveTarget
            showZoneGate()
        }
        switch stage {
        case 0: enter(1,center: false)
        case 1: enter(3)
        case 2: enter(6)
        case 3: enter(11)
        case 4: enter(12)
        case 5: enter(WorldCatalog.roomCount(0))
        case 6:
            clearedPassage()
            pilot.position = CGPoint(x: passageGate.position.x,y: passageGate.position.y-190)
            updateArenaCamera(delta: 1)
            precondition(passageGate.alpha == 1)
        case 7:
            movementTarget = CGPoint(x: passageGate.position.x,y: passageGate.position.y-60)
        case 8:
            clearedPassage()
            pilot.position = entryPoint
            updateArenaCamera(delta: 1)
            build338CameraStart = arena.position
            movementTarget = CGPoint(x: passageGate.position.x,y: passageGate.position.y-60)
        case 9:
            if let start = build338CameraStart {
                precondition(abs(arena.position.y-start.y) > 40,
                    "Long-room capture must exercise actual camera tracking")
            }
            pilot.position = CGPoint(x: passageGate.position.x,y: passageGate.position.y-28)
            movementTarget = passageGate.position
        default:
            precondition(wave == 2, "The tour must cross the real room-exit interaction")
            print("[BUILD338 DONE] room=\(wave) actualTransition=true")
            holdDefenseQAScreenshot = true
        }
        let label = (childNode(withName: "build338ReviewLabel") as? SKLabelNode)
            ?? SKLabelNode(fontNamed: "AvenirNext-Heavy")
        if label.parent == nil {
            label.name = "build338ReviewLabel"
            label.fontSize = 9
            label.horizontalAlignmentMode = .right
            label.fontColor = .cyan
            label.zPosition = 100
            addChild(label)
        }
        label.text = "BUILD 338 QA: \(names[stage].uppercased())"
        label.position = CGPoint(x: size.width-12,y: max(12,(view?.safeAreaInsets.bottom ?? 0)+8))
        print("[BUILD338] stage=\(names[stage]) elapsed=\(elapsed) room=\(wave) pilot=\(pilot.position) camera=\(arena.position)")
        fflush(stdout)
    }
    #endif

    override func update(_ currentTime: TimeInterval) {
        if let replay = qaReplay {
            // Same 1/60 simulation steps, independent of host frame deltas.
            // Different batches exercise render-cadence independence in CI.
            for _ in 0..<replay.configuration.batch {
                updateSimulation(replay.nextTime())
                if phase == .gameOver || phase == .worldComplete { break }
            }
        } else {
            updateSimulation(currentTime)
            #if DEBUG
            updateBuild341Performance(currentTime)
            #endif
        }
    }

    private func updateSimulation(_ currentTime: TimeInterval) {
        if holdDefenseQAScreenshot { return }
        if lastUpdate == 0 { lastUpdate = currentTime; clock = currentTime }
        let dt = min(0.05, max(0, currentTime - lastUpdate))
        let gameDt = dt * (fastForward ? 2.0 : 1.0)
        lastUpdate = currentTime
        clock += dt
        combatClock.advance(gameDt, playing: phase == .playing || extractionCombatActive)
        #if DEBUG
        updateEnemyReview()
        updateBuild338Review()
        #endif
        if let due = qaFlankDue, phase == .playing, combatTime >= due {
            qaFlankDue = nil
            deployFlankSwarm()
            arena.childNode(withName: "flankSwarmWarning")?.removeFromParent()
        }
        updateQAMenus()
        if (qaStationaryRun || qaMovingRun), phase == .playing,
           combatTime >= qaNextTelemetryAt {
            qaNextTelemetryAt = combatTime + 10
            qaRecordState("checkpoint")
            print("[PHASE4 QA] profile=\(qaStationaryRun ? "stationary" : "moving") room=\(wave) elapsed=\(Int(combatTime)) hp=\(health) damage=\(progress.damageTaken) movement=\(Int(playtestMovementDistance)) kills=\(playtestEnemiesDefeated) upgrades=\(playtestUpgradesChosen)")
            fflush(stdout)
        }
        if phase == .playing {
            if let prior = playtestLastPilotPosition {
                let step = hypot(pilot.position.x - prior.x,
                                 pilot.position.y - prior.y)
                // Ignore room-transition teleports; measure actual movement.
                if step < 45 { playtestMovementDistance += step }
            }
            playtestLastPilotPosition = pilot.position
        } else {
            playtestLastPilotPosition = nil
        }
        // Choosing to fight after extraction opens still carries combat risk.
        if (phase == .playing || extractionCombatActive) && health <= 0 {
            endGame()
            return
        }
        if (phase == .playing || extractionCombatActive) &&
           combatTime >= nextRunSaveAt {
            nextRunSaveAt = combatTime + 4.0
            saveRunRecovery()
        }
        if phase == .playing || extractionCombatActive {
            collectXP()
            if progress.pendingChoices > 0 {
                _ = presentPendingLevelUp(
                    returningTo: extractionCombatActive ? .gate : .playing)
                return
            }
        }
        guard phase == .playing || phase == .gate else { return }
        // Presentation continues through a peaceful exit, while combat damage
        // timers remain stopped. Menus return above and freeze this clock.
        pilotAnimationTime += dt
        // QA-only guided movement sweeps across the combat lane so consecutive
        // simulator frames show actual locomotion, dodging and automatic fire.
        // This launch argument is never used in the shipped game.
        let capturePilotMotion = ProcessInfo.processInfo.arguments.contains("-captureGameplayFrames")
        if (qaStationaryRun || qaMovingRun), phase == .gate {
            movementTarget = qaExitTarget()
        } else if qaStationaryRun {
            movementTarget = nil
        } else if qaMovingRun && phase == .playing {
            if combatTime >= qaNextSteeringAt || qaSteeringTarget == nil {
                qaSteeringTarget = qaCombatTarget()
                qaNextSteeringAt = combatTime + 0.15
            }
            movementTarget = qaSteeringTarget
        }
        if (capturePilotMotion && (phase == .playing || phase == .gate)) ||
            (phase == .playing && (
            ProcessInfo.processInfo.arguments.contains("-captureRangedCombatFrames") ||
            ProcessInfo.processInfo.arguments.contains("-captureSurvivalSwarmFrames")
        )) {
            // Keep the real movement path running after room clear so the
            // later frames exercise portal-approach animation as well.
            let t = CGFloat(capturePilotMotion ? pilotAnimationTime : combatTime)
            movementTarget = CGPoint(
                x: roomBounds.midX + sin(t * 0.86) * roomBounds.width * 0.25,
                y: roomBounds.minY + roomBounds.height * (0.28 + 0.11 * sin(t * 0.49))
            )
        }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-cameraReviewMotion"), phase == .gate {
            // Real movement and collision, stopping short of the transition trigger.
            if cameraReviewMotionStartedAt == nil { cameraReviewMotionStartedAt = clock }
            // Let the real scene render its entry before starting traversal.
            // Recorder readiness alone does not mean app initialization ended.
            movementTarget = clock - cameraReviewMotionStartedAt! >= 4
                ? CGPoint(x: roomBounds.midX, y: roomBounds.maxY - 65) : nil
            let fraction = (pilot.position.y-entryPoint.y) /
                max(1,roomBounds.maxY-65-entryPoint.y)
            // Native rendered entry/middle/approach identities let the video
            // gate reject a launch screen followed by one stale game frame.
            (childNode(withName: "cameraTraversalProgress") as? SKShapeNode)?.fillColor =
                fraction < 0.33 ? .red : (fraction < 0.80 ? .green : .blue)
            let second = Int(clock)
            if cameraReviewLastSecond != second {
                cameraReviewLastSecond = second
                print("[CAMERA MOTION] pilotY=\(pilot.position.y) cameraY=\(arena.position.y)")
                fflush(stdout)
            }
        }
        #endif
        if let heldTouch, let movementOrigin {
            let point = heldTouch.location(in: self)
            let dx = point.x - movementOrigin.x
            let dy = point.y - movementOrigin.y
            let length = hypot(dx, dy)
            movementTarget = length > 9 ? CGPoint(x: min(max(pilot.position.x + dx / length * 90, roomBounds.minX), roomBounds.maxX), y: min(max(pilot.position.y + dy / length * 90, roomBounds.minY), roomBounds.maxY)) : nil
        }
        if previewPilotWalk {
            // Two seconds of real locomotion, then two seconds of idle.
            // Review north and south separately, using the same collision path.
            let lap = pilotAnimationTime.truncatingRemainder(dividingBy: 4)
            if lap < dt {
                pilot.position = previewWalkStart
                pilotStridePhase = 0
            }
            movementTarget = lap < 2 ? previewWalkTarget : nil
        }
        let pilotBeforeMovement = pilot.position
        if let movementTarget {
            let dx = movementTarget.x - pilot.position.x
            let dy = movementTarget.y - pilot.position.y
            let distanceToTarget = hypot(dx, dy)
            if distanceToTarget > 2 {
                // Water now blocks movement; it no longer reduces speed.
                let step = min(distanceToTarget, pilotSpeed * CGFloat(gameDt))
                let requested = CGPoint(
                    x: pilot.position.x + dx / distanceToTarget * step,
                    y: pilot.position.y + dy / distanceToTarget * step)
                pilot.position = resolvePilotMovement(from: pilot.position, to: requested)
            }
        }
        // Animate the visible sprite, not its parent collision container.
        // An actual displacement check prevents walking-in-place into rubble.
        updateArenaCamera(delta: dt)
        let movementDX = pilot.position.x - pilotBeforeMovement.x
        let movementDY = pilot.position.y - pilotBeforeMovement.y
        let isMoving = hypot(movementDX, movementDY) > 0.35
        pilotTraveling = isMoving
        // Travel direction takes priority during movement; firing direction is
        // used only when stationary. Keep the collision node unrotated.
        if isMoving {
            pilotHeading = atan2(movementDY, movementDX)
            pilotAimHeading = nil
        } else if let aimHeading = pilotAimHeading {
            pilotHeading = aimHeading
        }
        pilotRenderedHeading = CharacterMotion.turnHeading(
            from: pilotRenderedHeading, toward: pilotHeading, delta: dt)
        // Distance drives stride, so faster travel animates faster while
        // pushing against blocked terrain never advances the walk cycle.
        if isMoving {
            pilotStridePhase = (pilotStridePhase + hypot(movementDX, movementDY) *
                (2 * .pi / 70)).truncatingRemainder(dividingBy: 4 * .pi)
        }
        let walkTarget: CGFloat = isMoving ? 1 : 0
        pilotWalkBlend += (walkTarget - pilotWalkBlend) * CGFloat(1 - exp(-18 * dt))
        let pose = CharacterMotion.pilot(
            time: pilotAnimationTime, moving: isMoving, facing: pilotFacing,
            timeSinceShot: pilotAnimationTime - pilotLastVisualShot,
            stridePhase: pilotStridePhase, movementBlend: pilotWalkBlend)
        pilot.zRotation = 0
        pilot.yScale = 1
        updatePilotPresentation(pose: pose)
        updateReactorOcclusion()
        if let ground = pilot.childNode(withName: "pilotGroundShadow") as? SKShapeNode {
            ground.xScale = pose.shadowScale
        }
        if let bounce = pilot.childNode(withName: "pilotArmorBounce") as? SKShapeNode {
            bounce.xScale = pose.shadowScale
        }
        if let penumbra = pilot.childNode(withName: "pilotGroundPenumbra") as? SKShapeNode {
            penumbra.xScale = pose.shadowScale
            penumbra.alpha = isMoving ? 0.76 : 1.0
        }
        // Low-opacity ground marks follow the actual stride and each biome's
        // floor material. They are visual-only and never obstruct movement.
        if isMoving && clock >= nextFootstepAt {
            nextFootstepAt = clock + 0.23
            let footprint = SKShapeNode(ellipseOf: CGSize(width: 7, height: 3))
            switch selectedWorld.biome {
            case 1:
                footprint.fillColor = SKColor(red: 0.48, green: 0.62, blue: 0.67, alpha: 0.15)
            case 2:
                footprint.fillColor = SKColor(red: 0.60, green: 0.73, blue: 0.36, alpha: 0.15)
            case 4:
                footprint.fillColor = SKColor(red: 0.75, green: 0.88, blue: 0.95, alpha: 0.17)
            default:
                footprint.fillColor = SKColor(red: 0.62, green: 0.64, blue: 0.46, alpha: 0.20)
            }
            footprint.strokeColor = .clear
            footprint.position = CGPoint(
                x: pilot.position.x + (sin(CGFloat(clock) * 15) > 0 ? -6 : 6),
                y: pilot.position.y - 21)
            footprint.zPosition = pilot.zPosition - 1
            arena.addChild(footprint)
            footprint.run(.sequence([.group([
                .scale(to: 1.6, duration: 0.3),
                .fadeOut(withDuration: 0.3)
            ]), .removeFromParent()]))
        }
        if phase == .gate {
            let isExtracting = activeEncounter == .survival
            let exitPosition = isExtracting ? extractionPortal.position : passageGate.position
            let entered = isExtracting
                ? distance(pilot.position, exitPosition) <= 34
                : RoomRules.enteredGate(pilot: pilot.position, gate: exitPosition)
            if entered {
                passageGate.isHidden = true
                extractionPortal.isHidden = true
                gateUnlocked = true
                heldTouch = nil
                movementOrigin = nil
                movementTarget = nil
                startWave()
                return
            }
            // Continue orbiting the moving pilot during peaceful gate approach.
            // The combat clock is intentionally paused here, so advance the visual
            // angle from the live scene clock rather than leaving the orbs frozen.
            if !isExtracting {
                updateOrbitingDefenses()
                return
            }
            // Survival extraction continues combat and normal orbit damage.
        }
        // Scan once per available shot, without allocating an enemy array or
        // rechecking target distance inside the weapon routine.
        if combatTime - lastShot >= 0.42 / Double(fireRate + permanentRateBonus),
           let index = CombatRules.nearestActiveTarget(
                count: enemies.count, origin: pilot.position, range: autoFireRange,
                isActive: { combatTime >= enemies[$0].activeAt && !enemies[$0].worldTwoBurrowed && enemies[$0].health > 0 },
                position: { enemies[$0].node.position }) {
            shoot(at: enemies[index].node.position, selectedIndex: index)
        }
        if phase == .levelUp { return }
        if presentPendingLevelUp(
            returningTo: extractionCombatActive ? .gate : .playing) { return }
        updateOrbitingDefenses()
        if phase != .playing && !extractionCombatActive { return }
        spawnClock += gameDt
        waveElapsed += gameDt
        updateTerrainHazards()
        if health <= 0 { endGame(); return }
        if phase != .playing && !extractionCombatActive { return }
        applyBurns()
        if phase == .levelUp { return }
        if presentPendingLevelUp(
            returningTo: extractionCombatActive ? .gate : .playing) { return }
        if activeEncounter == .equipmentDefense {
            let deadline = SurvivalEncounterRules.duration(world: worldMapIndex, room: wave)
            let defenseCadence = EquipmentDefenseRules.spawnCadence(
                world: worldMapIndex, elapsed: waveElapsed, duration: deadline)
            if EquipmentDefenseRules.maySpawn(elapsed: waveElapsed, duration: deadline,
                integrity: defenseIntegrity, living: enemies.count),
                spawnClock >= defenseCadence {
                spawnClock -= defenseCadence
                spawned += 1
                spawnEnemy(artReviewType: EquipmentDefenseRules.attackerType(
                    world: worldMapIndex, room: wave, slot: spawned))
            }
            if !roomCleared && EquipmentDefenseRules.succeeds(
                elapsed: waveElapsed, duration: deadline, integrity: defenseIntegrity) {
                completeWave()
                return
            }
        } else if activeEncounter.isTimed {
            let interval = SurvivalEncounterRules.spawnInterval(room: wave)
            if !roomCleared && SurvivalEncounterRules.canSpawn(
                world: worldMapIndex, room: wave, elapsed: waveElapsed,
                livingEnemies: enemies.count), spawnClock >= interval {
                spawnClock -= interval
                let available = SurvivalEncounterRules.maxLivingEnemies(
                    room: wave) - enemies.count
                for _ in 0..<min(available, SurvivalEncounterRules.spawnBatch(room: wave)) {
                    spawned += 1
                    spawnEnemy(artReviewType: SurvivalEncounterRules.swarmType(
                        room: wave, slot: spawned))
                }
            }
            if !roomCleared && !survivalSpawnPhaseFinished &&
                SurvivalEncounterRules.extractionActive(
                    world: worldMapIndex, room: wave, elapsed: waveElapsed) {
                survivalSpawnPhaseFinished = true
                // Timer expiry opens extraction without killing the swarm.
                // No additional attack tick or spawn runs afterward.
                completeWave()
                return
            }
        } else {
            let interval = CampaignPacing.spawnInterval(room: wave, world: worldMapIndex)
            if pendingFlankSwarm == nil &&
               spawned < waveTarget && spawnClock >= interval {
                spawnClock -= interval
                if FlankSwarmRules.shouldWarn(
                    world: worldMapIndex, room: wave,
                    nextSlot: spawned + 1) {
                    let count = FlankSwarmRules.arrivalCount(
                        room: wave, remaining: waveTarget - spawned)
                    scheduleFlankSwarm(count: count)
                } else {
                    spawned += 1
                    spawnEnemy()
                }
            }
        }
        for index in enemies.indices.reversed() {
            let enemy = enemies[index]
            guard combatTime >= enemy.activeAt else { continue }
            enemy.node.alpha = 1
            enemy.node.childNode(withName: "spawnWarning")?.removeFromParent()
            let miniBoss = enemy.node === bossNode ? frontierMiniBoss : nil
            if let miniBoss {
                updateFrontierMiniBoss(at: index, configuration: miniBoss)
                if combatTime < enemies[index].nextAttack { continue }
            }
            let ranged = enemy.behavior >= 4 || (enemy.node === bossNode && miniBoss == nil)
            let usesWorldTwoAttack = updateWorldTwoAttack(at: index) || updateFrontierFactionAttack(at: index)
            if enemies[index].worldTwoBurrowed { continue }
            if ranged && !usesWorldTwoAttack { updateRangedAttack(at: index) }
            if usesWorldTwoAttack && (enemies[index].shotTarget != nil || enemy.worldTwoCharacter == "venomspitter") { continue }
            // A committed charge can move the enemy during the attack update.
            let current = enemy.node.position
            // Melee foes attack the device. Shooters still target the pilot.
            let pursuitTarget = activeEncounter == .equipmentDefense &&
                enemy.behavior < 4 ? defenseDevice.position : pilot.position
            let waypoint = TerrainHazards.navigationTarget(
                from: current, toward: pursuitTarget,
                patches: roomHazards, bounds: roomBounds,
                radius: enemy.radius)
            let intent = CombatRules.enemySteering(
                behavior: enemy.behavior, origin: current, pilot: waypoint,
                elapsed: combatTime, phase: enemy.weavePhase,
                ranged: ranged && waypoint == pursuitTarget,
                aiming: enemies[index].shotTarget != nil)
            let chillKey = ObjectIdentifier(enemy.node)
            let chillExpires = chilledUntil[chillKey] ?? 0
            if chillExpires > 0 && chillExpires <= combatTime {
                chilledUntil.removeValue(forKey: chillKey)
                enemy.node.childNode(withName: "frostIndicator")?.removeFromParent()
            }
            let chillMultiplier: CGFloat = chillExpires > combatTime
                ? CGFloat(FrostRoundsRules.speedMultiplier(rank: frostLevel)) : 1
            let step = enemy.speed * CGFloat(gameDt) *
                (enemy.node.name == "flankRaider"
                    ? FlankSwarmRules.speedMultiplier : 1) * chillMultiplier
            let target = RoomRules.clamp(
                CGPoint(x: current.x + intent.dx * step,
                        y: current.y + intent.dy * step),
                to: roomBounds.insetBy(dx: enemy.radius, dy: enemy.radius))
            enemy.node.position = TerrainHazards.resolveMovement(
                from: current, to: target, patches: roomHazards,
                radius: enemy.radius)
            // Different movement silhouettes: heavies lumber, raiders
            // dart, ranged units visibly brace while telegraphing.
            // Only art transforms change; hitboxes and health bars stay fixed.
            let advancing = distance(current, enemy.node.position) > 0.25
            let enemyPose = CharacterMotion.enemy(
                time: combatTime, behavior: enemy.behavior,
                phase: enemy.weavePhase, moving: advancing,
                aiming: enemies[index].shotTarget != nil)
            if let enemyArt = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                WorldOneEnemyAnimation.updateLocomotion(on: enemyArt, moving: advancing,
                    dx: distance(current, pursuitTarget) > enemy.radius + 20
                        ? enemy.node.position.x - current.x : 0)
                // Let momentum register in the illustration without rotating
                // collision geometry, health bars or attack telegraphs.
                let travelDX = enemy.node.position.x - current.x
                let travelDY = enemy.node.position.y - current.y
                let travelLength = max(0.001, hypot(travelDX, travelDY))
                let directionLean = advancing
                    ? max(-0.055, min(0.055, travelDX / travelLength * 0.055))
                    : 0
                if !WorldOneEnemyAnimation.isAnimated(enemyArt) {
                    enemyArt.position.y = enemyPose.verticalOffset
                    enemyArt.zRotation = enemyPose.lean + directionLean
                    enemyArt.yScale = enemyPose.heightScale
                }
            }
            if let ground = enemy.node.childNode(withName: "enemyGroundShadow") as? SKShapeNode {
                ground.xScale = enemyPose.shadowScale
                // A moving chassis shifts subtly away from its grounded
                // contact patch; no extra particles or per-frame nodes.
                ground.alpha = advancing ? 0.82 : 1
            }
            // Build 331: readable melee threat envelope. Only nearby melee
            // enemies telegraph their contact range; the warning remains
            // attached to the enemy and does not alter damage or collisions.
            if enemy.behavior < 4 && enemy.node !== bossNode {
                let proximity = distance(enemy.node.position, pilot.position)
                let threatRange = enemy.radius + 54
                if proximity < threatRange && proximity > enemy.radius + 12 {
                    let warning: SKShapeNode
                    if let existing = enemy.node.childNode(withName: "meleeThreatArc") as? SKShapeNode {
                        warning = existing
                    } else {
                        warning = SKShapeNode()
                        warning.name = "meleeThreatArc"
                        warning.fillColor = .clear
                        warning.strokeColor = SKColor(red:1,green:0.43,blue:0.19,alpha:0.88)
                        warning.lineWidth = 3
                        warning.glowWidth = 2
                        warning.zPosition = -0.4
                        enemy.node.addChild(warning)
                    }
                    let heading = atan2(pilot.position.y - enemy.node.position.y,
                                        pilot.position.x - enemy.node.position.x)
                    let radius = enemy.radius + 18
                    let path = CGMutablePath()
                    path.addArc(center:.zero,radius:radius,
                                startAngle:heading - .pi/4,
                                endAngle:heading + .pi/4,clockwise:false)
                    warning.path = path
                    warning.alpha = 0.55 + 0.25 * CGFloat(sin(combatTime * 11))
                } else {
                    enemy.node.childNode(withName:"meleeThreatArc")?.removeFromParent()
                }
            }
            if activeEncounter == .equipmentDefense && enemy.behavior < 4 &&
                !(enemy.worldTwoCharacter.map { FrontierFactionArt.manifests[$0] != nil } ?? false) &&
                distance(enemy.node.position, defenseDevice.position) < enemy.radius + 28 {
                let previousIntegrity = defenseIntegrity
                damageDefenseDevice()
                if defenseIntegrity < previousIntegrity,
                   let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                    WorldOneEnemyAnimation.attack(on: art,
                        towardX: defenseDevice.position.x - enemy.node.position.x)
                }
                if phase != .playing { return }
            }
            if miniBoss == nil && !(enemy.worldTwoCharacter.map { FrontierFactionArt.manifests[$0] != nil } ?? false) && distance(enemy.node.position, pilot.position) < enemy.radius + 14 {
                let previousHealth = health
                damagePilot(enemy.node === bossNode ? 12 : (enemy.behavior == 3 ? 8 : 5))
                if health < previousHealth,
                   let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                    WorldOneEnemyAnimation.attack(on: art,
                        towardX: pilot.position.x - enemy.node.position.x)
                }
            }
        }
        updateHostileAttacks(delta: gameDt)
        if health == 0 { endGame(); return }
        // Level-up can interrupt combat during damage resolution. Do not clear
        // the room while its upgrade selection is still open.
        guard phase == .playing else { return }
        if activeEncounter == .tactical &&
           RoomRules.isCleared(spawned: spawned, target: waveTarget, living: enemies.count) {
            completeWave()
        }
    }

    private func damagePilot(_ amount: Int) {
        guard (phase == .playing || extractionCombatActive),
              combatTime >= pilotShieldUntil, health > 0 else { return }
        let actual = min(health, CampaignPacing.incomingDamage(
            amount: amount, room: wave))
        health -= actual
        progress.recordDamage(actual)
        pilotShieldUntil = combatTime + CampaignPacing.hitGracePeriod(room: wave)
        pilotHitCount += 1
        if let art = pilot.childNode(withName: "pilotArt") as? SKSpriteNode,
           let character = WorldOneEnemyAnimation.character(on: art) {
            WorldOneEnemyAnimation.play(.hit,enemy: character,on: art)
        }
        // Combat feedback takes precedence over the one-time control hint.
        controlsHint.removeAllActions()
        controlsHint.isHidden = true
        damageFlash.removeAllActions()
        damageFlash.alpha = 0.45
        damageFlash.run(.fadeOut(withDuration: 0.32))
        pilot.removeAction(forKey: "hitFlash")
        pilot.run(.sequence([.fadeAlpha(to: 0.3, duration: 0.1), .fadeAlpha(to: 1, duration: 0.1),
                             .fadeAlpha(to: 0.3, duration: 0.1), .fadeAlpha(to: 1, duration: 0.1)]), withKey: "hitFlash")
        CombatVisuals.playerDamage(in: arena, at: pilot.position, amount: actual)
        updateHUD()
    }

    private func updatePilotPresentation(pose: PilotVisualPose) {
        guard let art = pilot.childNode(withName: "pilotArt") as? SKSpriteNode else { return }
        if let name = CharacterAnimationCatalog.commander(selectedCommander) {
            if WorldOneEnemyAnimation.character(on: art) != name {
                if !WorldOneEnemyAnimation.install(on: art,facingLeft: pilotFacing < 0,character: name) {
                    WorldOneEnemyAnimation.reset(on: art)
                    if let texture = Self.commanderArtwork(selectedCommander) {
                        art.size = CGSize(width: min(58,70*texture.size().width/max(1,texture.size().height)),height: 70)
                    }
                }
            }
            if WorldOneEnemyAnimation.character(on: art) == name {
                WorldOneEnemyAnimation.updateLocomotion(on: art,moving: pilotTraveling,
                    dx: pilotTraveling ? cos(pilotRenderedHeading) : 0)
                art.isHidden = false; pilotLegRigPreview?.isHidden = true
                updatePilotFacingCue()
                return
            }
        }
        let direction = pilotTraveling
            ? CharacterMotion.pilotWalkingDirection(heading: pilotRenderedHeading,
                                                     previous: pilotVisualDirection)
            : CharacterMotion.pilotDirection(heading: pilotRenderedHeading,
                                              previous: pilotVisualDirection)
        pilotVisualDirection = direction
        let hasAuthoredWalk = direction.isMultiple(of: 2)
        let walkFrame = pilotTraveling && hasAuthoredWalk
            ? CharacterMotion.pilotWalkFrame(stridePhase: pilotStridePhase,
                                             moving: pilotTraveling) : nil
        let commanderIllustration = Self.commanderArtwork(selectedCommander)
        if let illustrated = commanderIllustration {
            art.texture = illustrated
        } else if selectedCommander == 0 {
            // Vanguard uses a single illustrated 2.5D sprite in live combat.
            // Movement, aiming and projectiles remain independent of its art.
            art.texture = Self.stylizedVanguardTexture
        } else if let walkFrame {
            if direction == 6 {
                art.texture = pilotWalkNWTextures[walkFrame]
            } else if direction == 14 {
                art.texture = pilotWalkSETextures[walkFrame]
            } else if direction == 10 {
                art.texture = pilotWalkSWTextures[walkFrame]
            } else if direction == 2 {
                art.texture = pilotWalkNETextures[walkFrame]
            } else if direction == 0 {
                art.texture = pilotWalkEastTextures[walkFrame]
            } else if direction == 8 {
                art.texture = pilotWalkWestTextures[walkFrame]
            } else if direction == 4 {
                art.texture = pilotWalkNorthTextures[walkFrame]
            } else {
                art.texture = pilotWalkPrototypeTextures[walkFrame]
            }
        } else {
            // Also restore idle when a walk stops without changing direction.
            art.texture = pilotDirectionalTextures[direction]
        }
        // Authored views must never be mirrored. Recoil follows the actual
        // firing heading while feet and collision stay in world coordinates.
        let kick = CGFloat(max(0, 1 - max(0, pilotAnimationTime - pilotLastVisualShot) / 0.17))
        let recoilHeading = pilotShotHeading
        // Authored steps already contain leg and body motion. Do not stack the
        // static-pose squash, bob and lean on top of them. Keep the same neutral
        // transform on preview idle so stopping cannot introduce a scale jump.
        let authoredWalk = commanderIllustration == nil && selectedCommander != 0 && walkFrame != nil
        let illustratedArt = commanderIllustration != nil
        // The illustrated sprite has no skeletal rig. Give it a gentle
        // breathing cycle at rest and a restrained footfall when moving.
        // This is calculated in the existing animation update, so recoil,
        // direction cues and movement cannot fight a separate SKAction.
        let illustratedMotion = illustratedArt
            ? (pilotTraveling
               ? sin(pilotStridePhase * .pi * 2) * 1.8
               : sin(CGFloat(pilotAnimationTime) * 2.6) * 1.1)
            : 0.0
        let illustratedScale = illustratedArt && !pilotTraveling
            ? 1 + 0.006 * sin(pilotAnimationTime * 2.6)
            : 1.0
        art.position = CGPoint(x: -cos(recoilHeading) * kick * 1.5,
                               y: (authoredWalk ? 0 : pose.verticalOffset) +
                                  illustratedMotion -
                                  sin(recoilHeading) * kick * 1.5 +
                                  (illustratedArt ? 6 : 0))
        art.xScale = (authoredWalk ? 1 : abs(pose.widthScale)) * illustratedScale
        art.yScale = (authoredWalk ? 1 : pose.heightScale) * illustratedScale
        art.zRotation = authoredWalk ? 0 : pose.lean
        art.colorBlendFactor = 0
        updatePilotFacingCue()
        if commanderIllustration == nil && selectedCommander != 0 && previewPilotLegRigSW && direction == 10 && (pilotTraveling || pilotWalkBlend > 0.01) {
            if pilotLegRigPreview == nil || pilotLegRigPreview?.parent == nil {
                let rig = PilotLegRigPreview(texture: pilotDirectionalTextures[10], size: art.size)
                rig.zPosition = art.zPosition
                pilot.addChild(rig)
                pilotLegRigPreview = rig
            }
            pilotLegRigPreview?.position = art.position
            pilotLegRigPreview?.isHidden = false
            pilotLegRigPreview?.update(stridePhase: pilotStridePhase, movementBlend: pilotWalkBlend)
            art.isHidden = true
        } else {
            pilotLegRigPreview?.isHidden = true
            art.isHidden = false
        }
    }

    private func updatePilotFacingCue() {
        if pilot.childNode(withName: "pilotFacingCue") == nil {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 22, y: -5)); path.addLine(to: CGPoint(x: 29, y: 0))
            path.addLine(to: CGPoint(x: 22, y: 5))
            let cue = SKShapeNode(path: path)
            cue.name = "pilotFacingCue"
            cue.strokeColor = .white.withAlphaComponent(0.65)
            cue.lineWidth = 1.8
            cue.zPosition = -0.1
            pilot.addChild(cue)
        }
        pilot.childNode(withName: "pilotFacingCue")?.zRotation = pilotRenderedHeading
        pilot.childNode(withName: "pilotFacingCue")?.alpha = pilotTraveling ? 0.8 : 0.3
    }

    #if DEBUG
    private func captureBuild341LegacyFrontier() {
        let snapshot = RunSnapshot(
            version: 4, worldIndex: 0, room: 20, location: .clearedGate,
            health: 61, coins: 1406, damage: 4, fireRate: 3,
            chainLevel: 1, explosiveLevel: 0, incendiaryLevel: 0,
            orbitLevel: 2, runArmor: 20, checkpointUsed: true,
            checkpointPresented: true, progress: RunProgress(),
            abilities: ["chain", "orbit", "incendiary"],
            earnedSalvage: 290, roomSalvageCredit: 48,
            roomCoinCredit: 250, roomXPCredit: 60)
        UserDefaults.standard.set(try! JSONEncoder().encode(snapshot), forKey: "outpostZeroRunSnapshotV1")
        _ = WorldCatalog.recordVictory(0, stars: 3)
        let cores = availableCores
        recoverSavedRun()
        precondition(wave == 20 && roomCleared && !passageGate.isHidden &&
                     phase == .interrupted && coins == 1406 &&
                     salvageBankedThisRun == 290 && WorldCatalog.unlocked(1))
        precondition(roomSalvageRecoveredCredit == 48 && roomCoinsRecoveredCredit == 250 &&
                     roomXPRecoveredCredit == 60 && availableCores == cores)
        resumeInterruptedRun()
        pilot.position = passageGate.position
        updateSimulation(1)
        precondition(wave == 21 && phase == .playing && availableCores == cores)
        holdDefenseQAScreenshot = true
        arena.isPaused = true
        recovery.clear()
        print("[BUILD341 MIGRATED] Frontier Forest continued from Room 20 to Room 21")
        fflush(stdout)
    }

    private func captureBuild341(_ selection: String) {
        let fields = selection.split(separator: "-")
        guard fields.count == 2 || fields.count == 3,
              let number = Int(fields[0]), (1...WorldCatalog.playableCount).contains(number),
              let room = Int(fields[1]), room >= 0 else {
            preconditionFailure("Invalid campaign review fixture")
        }
        worldMapIndex = number - 1
        precondition(room <= worldWaveCount)
        let result = fields.last == "result"
        let guardianExposed = fields.last == "exposed"
        precondition(fields.count == 2 || result || guardianExposed)
        for prior in 0..<worldMapIndex { _ = WorldCatalog.recordVictory(prior, stars: 1) }
        precondition(WorldCatalog.unlocked(worldMapIndex))

        if room == 0 {
            showReady()
            validateHubNavigation()
            precondition(overlay.childNode(withName: "worldDiorama") != nil &&
                         overlayButtons["start"] != nil)
        } else {
            wave = room - 1
            gateUnlocked = true
            startWave()
            precondition(wave == room && phase == .playing)
            spawned = 1
            spawnEnemy()
            for enemy in enemies {
                enemy.node.alpha = 1
                enemy.node.childNode(withName: "spawnWarning")?.removeFromParent()
            }
            let isBoss = SurvivalEncounterRules.kind(world: worldMapIndex, room: wave) == .boss
            let isFrontierFinal = worldMapIndex == 0 && room == worldWaveCount
            precondition((bossNode != nil) == isBoss && (!guardianExposed || isFrontierFinal))
            if isBoss, !enemies.isEmpty {
                precondition(enemies.count == 1 && waveTarget == 1)
                combatClock.advance(2.2, playing: true)
                if let miniBoss = frontierMiniBoss {
                    let origin = enemies[0].node.position
                    pilot.position = CGPoint(x: origin.x, y: origin.y - min(80, miniBoss.attackRange - 4))
                    updateArenaCamera(delta: 1)
                    updateFrontierMiniBoss(at: 0, configuration: miniBoss)
                    let art = enemies[0].node.childNode(withName: "enemyArt") as? SKSpriteNode
                    precondition(art.flatMap { WorldOneEnemyAnimation.character(on: $0) } == miniBoss.name.lowercased())
                    precondition(lobs.count == 1 && lobs[0].impactAt > combatTime &&
                                 lobs[0].target == (miniBoss.targetsPilot ? pilot.position : origin))
                    let healthBeforeAttack = health
                    updateHostileAttacks(delta: 0)
                    precondition(health == healthBeforeAttack)
                    if result {
                        let target = lobs[0].target
                        pilot.position.x = target.x + miniBoss.impactRadius + 20
                        combatClock.advance(miniBoss.windup + 0.01, playing: true)
                        updateHostileAttacks(delta: 0)
                        precondition(health == healthBeforeAttack && lobs.isEmpty)

                        combatClock.advance(miniBoss.recovery + 0.01, playing: true)
                        pilot.position = origin
                        updateFrontierMiniBoss(at: 0, configuration: miniBoss)
                        precondition(lobs.count == 1)
                        combatClock.advance(miniBoss.windup + 0.01, playing: true)
                        updateHostileAttacks(delta: 0)
                        precondition(health < healthBeforeAttack && lobs.isEmpty)
                    }
                } else if isFrontierFinal && (guardianExposed || result) {
                    let threshold = FrontierGuardianRules.armorBreakHealth(maxHealth: enemies[0].maxHealth)
                    enemies[0].health = threshold
                    updateFrontierGuardianPhase()
                    precondition(guardianArmorBroken && lobs.count == 2)
                    if result {
                        combatClock.advance(FrontierGuardianRules.transitionSeconds + 0.01, playing: true)
                    }
                } else if !updateWorldTwoAttack(at: 0) && !updateFrontierFactionAttack(at: 0) {
                    updateRangedAttack(at: 0)
                }
                precondition(result || enemies[0].shotTarget != nil || !lobs.isEmpty,
                             "Boss fixture must display an avoidable attack warning")
            }
            updateHUD()
            let label = hud.childNode(withName: "combatChrome")?.childNode(withName: "hudRoomLabel") as? SKLabelNode
            precondition(label?.text == "ROOM \(room)/\(worldWaveCount)")
            precondition(pilotHealthTrack.parent === pilot && !pilotHealthTrack.isHidden &&
                         pilotHealthTrack.position.y < 0)
            if result {
                precondition(isBoss)
                if enemies[0].worldTwoCharacter == "warforge" {
                    // The separate phase fixtures exercise each transition.
                    // Stage the final defeat after its exposed-core phase.
                    enemies[0].worldTwoPhase = 3
                }
                for index in enemies.indices { enemies[index].health = 0 }
                removeDefeatedEnemies()
                if factionBossDefeatUntil > combatTime {
                    completeWave()
                    precondition(phase == .playing && !roomCleared)
                    precondition(arena.childNode(withName: "enemyDefeatVisual") != nil)
                    combatClock.advance(factionBossDefeatUntil - combatTime + 0.01, playing: true)
                }
                precondition(bossNode == nil && RoomRules.isCleared(
                    spawned: spawned, target: waveTarget, living: enemies.count))
                completeWave()
                while progress.pendingChoices > 0 { chooseLevelUpgrade(levelChoices[0]) }
                // Wounded pilots legitimately receive the optional repair checkpoint
                // after a milestone clear. Verify it and return to the visible exit.
                if phase == .checkpoint {
                    precondition(room.isMultiple(of: 5) && room < worldWaveCount &&
                                 health < maximumHealth && checkpointPresented)
                    showZoneGate()
                }
                precondition(phase == (room == worldWaveCount ? .worldComplete : .gate))
            }
            holdDefenseQAScreenshot = true
            arena.isPaused = true
        }
        print("[BUILD341 READY] fixture=\(selection) world=\(selectedWorld.title) biome=\(selectedWorld.biome) rooms=\(worldWaveCount) phase=\(phase)")
        fflush(stdout)
    }

    /// Presentation-only QA fixture; the ordinary game never invokes it.
    private func captureBuild342Hazards(_ selection: String) {
        let parts = selection.split(separator: "-")
        precondition(parts.count == 3)
        let state = String(parts[2])
        precondition(["legacy","active","idle","water"].contains(state))
        captureBuild341("\(parts[0])-\(parts[1])")
        let preview = ProcessInfo.processInfo.arguments.contains("-previewDimensionalHazards")
        let legacyEnvironment = ProcessInfo.processInfo.arguments.contains("-captureBuild342LegacyEnvironment")
        precondition(preview == (legacyEnvironment && state != "legacy"))
        let liquids = hazardScenery.children.compactMap { $0 as? SKShapeNode }.filter {
            $0.name == "terrain_acid" || $0.name == "terrain_water"
        }
        precondition(liquids.count == roomHazards.filter { $0.kind != .rubble }.count && !liquids.isEmpty)
        let recessedLiquid = !legacyEnvironment && (1...3).contains(selectedWorld.id)
        if preview || recessedLiquid {
            for node in liquids {
                guard let idle = node.childNode(withName: "dimensionalLiquidIdle") as? SKSpriteNode,
                      let path = node.path, let texture = idle.texture else {
                    preconditionFailure("Requested dimensional liquid did not load")
                }
                precondition(texture.size().width > 0 && texture.size().height > 0)
                let kind: TerrainHazards.Kind = node.name == "terrain_acid" ? .acid : .water
                guard let patch = roomHazards.first(where: { $0.kind == kind &&
                      abs($0.frame.midX-node.position.x) < 0.01 &&
                      abs($0.frame.midY-node.position.y) < 0.01 }) else {
                    preconditionFailure("Liquid node has no authoritative patch")
                }
                // SpriteKit bridges these values through Float-backed geometry.
                // Keep a strict subpixel tolerance; never accept a scaled or
                // displaced damage boundary merely to pass a screenshot test.
                let actual = path.boundingBoxOfPath
                let expected = patch.outlinePath().boundingBoxOfPath
                let deltas = [abs(idle.size.width-patch.frame.width),
                              abs(idle.size.height-patch.frame.height),
                              abs(actual.minX-expected.minX), abs(actual.minY-expected.minY),
                              abs(actual.maxX-expected.maxX), abs(actual.maxY-expected.maxY)]
                precondition(deltas.allSatisfy { $0.isFinite && $0 <= 0.05 },
                    "Liquid geometry mismatch: sprite=\(idle.size) patch=\(patch.frame.size) path=\(actual) expected=\(expected) deltas=\(deltas)")
                if kind == .acid {
                    precondition(state == "active" || state == "idle")
                    precondition(DimensionalLiquidPreview.updateAcid(on: node, active: state == "active"))
                    precondition(idle.isHidden == (state == "active"))
                    precondition(node.childNode(withName: "dimensionalLiquidActive")?.isHidden == (state != "active"))
                } else {
                    precondition(state == "water" && node.childNode(withName: "dimensionalLiquidActive") == nil)
                }
            }
        } else {
            precondition(liquids.allSatisfy { $0.childNode(withName: "dimensionalLiquidIdle") == nil })
            if !legacyEnvironment && selectedWorld.id == 1 {
                precondition(state == "active" || state == "idle")
                waveElapsed = state == "active" ? 2.5 : 0
                phase = .levelUp // Stage the live hazard visuals without applying damage.
                updateTerrainHazards()
                phase = .playing
                precondition(displayedAcidActive == (state == "active"))
            }
        }
        if !legacyEnvironment && selectedWorld.id == 1 {
            guard let root = zoneScenery.childNode(withName: "authoredToxicWorld"),
                  let ground = root.childNode(withName: "unifiedGround") else {
                preconditionFailure("Authored Toxic landscape did not load")
            }
            let props = root.children.filter { $0.name?.hasPrefix("unifiedScenery_") == true }
            precondition(!ground.children.isEmpty && !props.isEmpty)
            precondition(ToxicEnvironmentPlan.productionAssets.allSatisfy { worldOneTexture(named: $0) != nil })
            let fragments = root.children.filter { $0.name == "toxicGroundFragment" }
            let rubble = hazardScenery.children.compactMap { $0.childNode(withName: "authoredToxicRubble") }
            precondition(rubble.count == roomHazards.filter { $0.kind == .rubble }.count)
            precondition(rubble.allSatisfy { !($0.parent is SKShapeNode) },
                         "Authored props must not render a collision shape behind the art")
            // Count actual projected sprite-frame intersections, not simply
            // nodes that may be hidden outside the phone's combat viewport.
            let viewport = RoomRules.bounds(for: size)
            func visible(_ node: SKNode) -> Bool {
                guard let parent = node.parent else { return false }
                let frame = node.calculateAccumulatedFrame()
                let a = convert(CGPoint(x: frame.minX, y: frame.minY), from: parent)
                let b = convert(CGPoint(x: frame.maxX, y: frame.maxY), from: parent)
                let screenFrame = CGRect(x: min(a.x,b.x), y: min(a.y,b.y),
                    width: abs(b.x-a.x), height: abs(b.y-a.y))
                let intersection = viewport.intersection(screenFrame)
                return !intersection.isNull && intersection.width >= 8 && intersection.height >= 8
            }
            let landmarks = root.children.filter { $0.name == "toxicNorthLandmark" }
            let bandTop = size.height - max(16, view?.safeAreaInsets.top ?? 0) - 88
            let band = CGRect(x: 0,y: roomBounds.maxY,width: size.width,
                              height: max(0,bandTop-roomBounds.maxY))
            if !expandedArenaPreview {
                let frames = landmarks.map { $0.calculateAccumulatedFrame() }
                precondition(frames.allSatisfy { band.contains($0) && !$0.intersects(roomBounds) },
                             "North landmarks must stay in the visible nonwalkable strip")
                print("[BUILD342 TOXIC LANDMARKS] room=\(wave) count=\(landmarks.count) band=\(band)")
            }
            if expandedArenaPreview {
                precondition(fragments.filter(visible).count >= 2,
                             "Expanded Toxic arena requires visible low-profile scenery at the actual capture camera")
            }
            print("[BUILD342 AUTHORED TOXIC] room=\(wave) tiles=\(ground.children.count) props=\(props.count) visibleProps=\(props.filter(visible).count) fragments=\(fragments.count) visibleFragments=\(fragments.filter(visible).count) rubble=\(rubble.count) visibleRubble=\(rubble.filter(visible).count)")
        }
        if !legacyEnvironment && selectedWorld.id == 3 {
            precondition(state == "water")
            guard let root = zoneScenery.childNode(withName: "authoredFrostWorld"),
                  let ground = root.childNode(withName: "unifiedGround") else {
                preconditionFailure("Authored Frost landscape did not load")
            }
            precondition(!ground.children.isEmpty)
            precondition(FrostEnvironmentPlan.productionAssets.allSatisfy { worldOneTexture(named: $0) != nil })
            let landmarks = root.children.filter { $0.name?.hasPrefix("unifiedScenery_") == true }
            let snow = root.children.filter { $0.name == "frostGroundSnow" }
            let rubble = hazardScenery.children.compactMap { $0.childNode(withName: "authoredFrostRubble") }
            precondition(rubble.count == roomHazards.filter { $0.kind == .rubble }.count)
            precondition(rubble.allSatisfy { !($0.parent is SKShapeNode) },
                         "Authored props must not render a collision shape behind the art")
            let viewport = RoomRules.bounds(for: size)
            func visible(_ node: SKNode) -> Bool {
                guard let parent = node.parent else { return false }
                let frame = node.calculateAccumulatedFrame()
                let a = convert(CGPoint(x: frame.minX,y: frame.minY),from: parent)
                let b = convert(CGPoint(x: frame.maxX,y: frame.maxY),from: parent)
                let projected = CGRect(x: min(a.x,b.x),y: min(a.y,b.y),
                    width: abs(a.x-b.x),height: abs(a.y-b.y))
                let overlap = viewport.intersection(projected)
                return !overlap.isNull && overlap.width >= 8 && overlap.height >= 8
            }
            if expandedArenaPreview {
                precondition(snow.filter(visible).count >= 2,
                             "Expanded Frost arena must display ground scenery")
            } else {
                let top = size.height - max(16,view?.safeAreaInsets.top ?? 0) - 88
                let band = CGRect(x: 0,y: roomBounds.maxY,width: size.width,
                                  height: max(0,top-roomBounds.maxY))
                precondition(landmarks.allSatisfy { band.contains($0.calculateAccumulatedFrame()) })
                if min(86,band.height-8,roomBounds.width/2-85) >= 36 {
                    precondition(!landmarks.isEmpty, "Frost scenery must populate usable north band")
                }
            }
            print("[BUILD342 AUTHORED FROST] room=\(wave) tiles=\(ground.children.count) landmarks=\(landmarks.count) snow=\(snow.count) visibleSnow=\(snow.filter(visible).count) rubble=\(rubble.count) visibleRubble=\(rubble.filter(visible).count)")
        }
        if !legacyEnvironment && selectedWorld.id == 2 {
            precondition(state == "water")
            guard let root = zoneScenery.childNode(withName: "authoredIronWorld"),
                  let ground = root.childNode(withName: "unifiedGround") else {
                preconditionFailure("Authored Iron landscape did not load")
            }
            precondition(!ground.children.isEmpty)
            precondition(IronEnvironmentPlan.productionAssets.allSatisfy { worldOneTexture(named: $0) != nil })
            let landmarks = root.children.filter { $0.name?.hasPrefix("unifiedScenery_") == true }
            let fragments = root.children.filter { $0.name == "ironGroundDebris" }
            let rubble = hazardScenery.children.compactMap { $0.childNode(withName: "authoredIronRubble") }
            precondition(rubble.count == roomHazards.filter { $0.kind == .rubble }.count)
            precondition(rubble.allSatisfy { !($0.parent is SKShapeNode) },
                         "Authored props must not render a collision shape behind the art")
            let viewport = RoomRules.bounds(for: size)
            func visible(_ node: SKNode) -> Bool {
                guard let parent = node.parent else { return false }
                let frame = node.calculateAccumulatedFrame()
                let a = convert(CGPoint(x: frame.minX,y: frame.minY),from: parent)
                let b = convert(CGPoint(x: frame.maxX,y: frame.maxY),from: parent)
                let projected = CGRect(x: min(a.x,b.x),y: min(a.y,b.y),
                    width: abs(a.x-b.x),height: abs(a.y-b.y))
                let overlap = viewport.intersection(projected)
                return !overlap.isNull && overlap.width >= 8 && overlap.height >= 8
            }
            if expandedArenaPreview {
                precondition(fragments.filter(visible).count >= 2,
                             "Expanded Iron arena must display ground scenery")
            } else {
                let top = size.height - max(16,view?.safeAreaInsets.top ?? 0) - 88
                let band = CGRect(x: 0,y: roomBounds.maxY,width: size.width,
                                  height: max(0,top-roomBounds.maxY))
                precondition(landmarks.allSatisfy { band.contains($0.calculateAccumulatedFrame()) })
                if min(86,band.height-8,roomBounds.width/2-85) >= 36 {
                    precondition(!landmarks.isEmpty, "Iron scenery must populate usable north band")
                }
            }
            print("[BUILD342 AUTHORED IRON] room=\(wave) tiles=\(ground.children.count) landmarks=\(landmarks.count) fragments=\(fragments.count) visibleFragments=\(fragments.filter(visible).count) rubble=\(rubble.count) visibleRubble=\(rubble.filter(visible).count)")
        }
        // This flag is used only on paused QA captures; damage is not applied.
        print("[BUILD342 HAZARDS] fixture=\(selection) liquidCount=\(liquids.count) preview=\(preview)")
        fflush(stdout)
    }

    private func prepareBuild341StonebackLive() {
        worldMapIndex = 0
        wave = 19
        gateUnlocked = true
        startWave()
        spawned = 1
        spawnEnemy()
        precondition(enemies.count == 1 && bossNode != nil && frontierMiniBoss?.name == "STONEBACK")
        enemies[0].node.position = pilot.position.applying(CGAffineTransform(translationX: 0, y: 106))
        pilotShieldUntil = combatTime + 60
        lastShot = combatTime + 60
        updateArenaCamera(delta: 1)
        print("[BUILD341 LIVE] Stoneback ready")
        fflush(stdout)
    }

    private var build341FrameTimes: [TimeInterval] = []
    private var build341PreviousFrame: TimeInterval?
    private var build341PeakHostiles = 0
    private var build341PeakTextureCacheBytes = 0
    private var build341TransitionMS: TimeInterval?

    private func prepareBuild341Performance(world: Int) {
        worldMapIndex = world
        wave = 23
        gateUnlocked = true
        let before = ProcessInfo.processInfo.systemUptime
        startWave()
        build341TransitionMS = (ProcessInfo.processInfo.systemUptime - before) * 1000
        let roster = world == WorldCatalog.frostIndex
            ? FrontierFactionArt.frostRegulars : FrontierFactionArt.ironRegulars
        let encounters = roster.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        let units = world == WorldCatalog.ironIndex
            ? encounters + [(0, "scrapper"), (3, "overclock")] : encounters
        for (role, name) in units + units {
            spawnEnemy(artReviewType: role, factionReviewCharacter: name)
        }
        precondition(enemies.count == units.count * 2)
        spawned = waveTarget
        pilotShieldUntil = combatTime + 120
        lastShot = combatTime + 120
    }

    private func updateBuild341Performance(_ time: TimeInterval) {
        guard let transition = build341TransitionMS else { return }
        if let previous = build341PreviousFrame, time > previous {
            build341FrameTimes.append(time - previous)
        }
        build341PreviousFrame = time
        movementTarget = CGPoint(x: roomBounds.midX + cos(combatTime) * 95,
                                 y: roomBounds.midY + sin(combatTime) * 125)
        build341PeakHostiles = max(build341PeakHostiles, projectiles.count + lobs.count)
        build341PeakTextureCacheBytes = max(build341PeakTextureCacheBytes, WorldOneEnemyAnimation.cachedFactionTextureBytes)
        guard build341FrameTimes.count == 1800 else { return }
        var usage = rusage()
        let resident = getrusage(RUSAGE_SELF, &usage) == 0 ? Int64(usage.ru_maxrss) : -1
        let samples = build341FrameTimes.sorted()
        let p95 = samples[Int(Double(samples.count - 1) * 0.95)] * 1000
        let fps = Double(samples.count) / samples.reduce(0, +)
        precondition(build341PeakHostiles > 0 && fps > 0)
        print("[BUILD341 PERF] world=\(worldMapIndex + 1) frames=\(samples.count) fps=\(fps) p95_ms=\(p95) " +
              "room_setup_ms=\(transition) peak_texture_cache_bytes=\(build341PeakTextureCacheBytes) " +
              "peak_resident_bytes=\(resident) peak_hostile_effects=\(build341PeakHostiles) enemies=\(enemies.count)")
        fflush(stdout)
        build341TransitionMS = nil
    }

    private func captureBuild341Faction(_ selection: String) {
        let parts = selection.split(separator: ":")
        let name = String(parts[0])
        let variant = parts.count > 1 ? String(parts[1]) : ""
        let isFrost = FrontierFactionArt.frostNames.contains(name)
        worldMapIndex = isFrost ? WorldCatalog.frostIndex : WorldCatalog.ironIndex
        let bosses = isFrost ? FrontierFactionArt.frostBosses : FrontierFactionArt.ironBosses
        let regulars = isFrost ? FrontierFactionArt.frostRegulars : FrontierFactionArt.ironRegulars
        let room = bosses.first(where: { $0.value == name })?.key
        let role = regulars.first(where: { $0.value == name })?.key ?? (name == "overclock" ? 3 : 0)
        precondition(FrontierFactionArt.manifests.count == 19)
        guard let manifest = FrontierFactionArt.manifests[name] else { preconditionFailure("Missing manifest " + name) }
        for (sequence, state) in manifest.states.merging(manifest.effects ?? [:], uniquingKeysWith: { first, _ in first }) {
            precondition(WorldOneEnemyAnimation.worldTwoFrames(enemy: name, sequence: sequence)?.count == state.frames.count,
                         "Missing bundled frames: " + name + "/" + sequence)
        }
        wave = (room ?? 23) - 1
        gateUnlocked = true
        startWave()
        spawned = waveTarget
        spawnEnemy(artReviewType: room == nil ? role : nil, factionReviewCharacter: name)
        precondition(enemies.count == 1)
        let enemy = enemies[0]
        guard let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode else {
            preconditionFailure("No faction artwork installed")
        }
        precondition(WorldOneEnemyAnimation.character(on: art) == name)
        enemy.node.alpha = 1
        enemy.node.childNode(withName: "spawnWarning")?.removeFromParent()
        enemy.node.position = CGPoint(x: roomBounds.midX, y: roomBounds.midY + 40)
        pilot.position = CGPoint(x: roomBounds.midX, y: roomBounds.midY - 65)
        pilotShieldUntil = combatTime + 60
        lastShot = combatTime + 60
        combatClock.advance(2.2, playing: true)
        if name == "warforge", let phase = Int(variant), (2...3).contains(phase) {
            enemies[0].health = enemy.maxHealth * (4 - phase) / 3
            updateEnemyHealthBar(at: 0)
        }
        if name == "cryooverlord", variant == "phase2" {
            enemies[0].health = enemy.maxHealth * 2 / 3
            updateEnemyHealthBar(at: 0)
            precondition(updateFrontierFactionAttack(at: 0) && enemies[0].worldTwoPhase == 2)
            precondition(enemies[0].shotTarget == nil)
            combatClock.advance(manifest.states["phase_transition"]!.duration + 0.01, playing: true)
        }
        if variant == "alternate" { enemies[0].worldTwoTurn = 1 }
        if name == "cryooverlord", variant == "freeze" { enemies[0].worldTwoTurn = 2 }
        if name == "frostwyrm", variant == "burrow" {
            enemies[0].worldTwoTurn = 2
            precondition(updateFrontierFactionAttack(at: 0) && enemies[0].worldTwoAction == "burrow")
            precondition(enemies[0].worldTwoBurrowed)
            combatClock.advance(manifest.states["burrow"]!.duration + 0.01, playing: true)
            precondition(updateFrontierFactionAttack(at: 0) && art.isHidden)
            combatClock.advance(max(0, enemies[0].nextAttack - combatTime) + 0.01, playing: true)
            precondition(updateFrontierFactionAttack(at: 0) && enemies[0].worldTwoAction == "emerge" && !art.isHidden)
            combatClock.advance(manifest.states["emerge"]!.duration + 0.01, playing: true)
            precondition(updateFrontierFactionAttack(at: 0) && !enemies[0].worldTwoBurrowed)
            combatClock.advance(max(0, enemies[0].nextAttack - combatTime) + 0.01, playing: true)
        }
        if room != nil || role >= 4 {
            precondition(updateFrontierFactionAttack(at: 0) && enemies[0].shotTarget != nil)
            if name == "warforge", let phase = Int(variant), (2...3).contains(phase) {
                precondition(enemies[0].worldTwoPhase == phase && enemies[0].worldTwoAction == "attack_" + String(phase))
                precondition(enemy.node.childNode(withName: "warforgePhaseNotice") != nil &&
                             art.childNode(withName: "warforgePhaseLayer") != nil)
            }
            let sequence = enemies[0].worldTwoAction
            let warningPose = art.texture
            EnemyCombatFeedback.hit(enemy.node, from: pilot.position)
            precondition(art.texture === warningPose, "Hits must not replace the authored attack pose")
            let groundAttack = FrontierFactionArt.groundAttack(character: name, sequence: sequence)
            let expectedEmissions = FrontierFactionArt.emissionFrames(character: name, sequence: sequence).count
            if groundAttack {
                precondition(lobs.count == 1 && lobs[0].shell.isHidden && lobs[0].impactAt > combatTime)
                pilotShieldUntil = 0
                let before = health
                updateHostileAttacks(delta: 0)
                precondition(health == before)
            }
            // A single late tick crosses all scheduled frames. Each due
            // emission must be dispatched exactly once without stretching the burst.
            let attack = manifest.states[sequence]!
            combatClock.advance(attack.duration + 0.01, playing: true)
            precondition(updateFrontierFactionAttack(at: 0))
            precondition(updateFrontierFactionAttack(at: 0))
            precondition(enemies[0].shotTarget == nil)
            precondition(projectiles.count + lobs.count == expectedEmissions)
            if groundAttack {
                let before = health
                updateHostileAttacks(delta: 0)
                precondition(lobs.isEmpty && health < before)
            }
            if name == "warforge" && variant == "2" {
                precondition(lobs[0].leavesHeat)
                combatClock.advance(max(0, lobs[0].impactAt - combatTime) + 0.01, playing: true)
                updateHostileAttacks(delta: 0)
                precondition(lobs.isEmpty && warforgeHeat.count == 1)
                let zone = warforgeHeat[0]
                pilotShieldUntil = 0
                let before = health
                combatClock.advance(zone.activeAt - combatTime + 0.01, playing: true)
                updateHostileAttacks(delta: 0)
                precondition(health < before)
            }
        } else {
            pilot.position = CGPoint(x: enemy.node.position.x, y: enemy.node.position.y - 20)
            pilotShieldUntil = 0
            let healthBefore = health
            precondition(updateFrontierFactionAttack(at: 0) && enemies[0].shotTarget != nil)
            // Dodge after the target locks and before the active frame.
            pilot.position.y -= 80
            combatClock.advance(max(0, enemies[0].nextAttack - combatTime) + 0.01, playing: true)
            precondition(updateFrontierFactionAttack(at: 0) && enemies[0].shotTarget == nil && health == healthBefore)
            combatClock.advance(max(0, enemies[0].nextAttack - combatTime) + 0.01, playing: true)
            pilot.position.y += 80
            precondition(updateFrontierFactionAttack(at: 0) && enemies[0].shotTarget != nil)
            combatClock.advance(max(0, enemies[0].nextAttack - combatTime) + 0.01, playing: true)
            precondition(updateFrontierFactionAttack(at: 0) && enemies[0].shotTarget == nil && health < healthBefore)
            precondition(projectiles.isEmpty && lobs.isEmpty)
            pilot.position.y -= 80
        }
        // The simulation assertions above use the combat clock. Freeze the
        // actual authored active texture to allow a clean device-scale review.
        let sequence = enemies[0].worldTwoAction
        if let frames = WorldOneEnemyAnimation.worldTwoFrames(enemy: name, sequence: sequence), !frames.isEmpty {
            let active = min(FrontierFactionArt.activeFrame(character: name, sequence: sequence), frames.count - 1)
            art.texture = frames[max(0, active)]
        }
        updateArenaCamera(delta: 1)
        updateHUD()
        holdDefenseQAScreenshot = true
        arena.isPaused = true
        print("[BUILD341 FACTION] name=\(name) variant=\(variant) room=\(wave) frames=loaded attack=verified")
        fflush(stdout)
    }

    private let worldTwoReview = ProcessInfo.processInfo.arguments
        .first { $0.hasPrefix("-captureWorldTwoRoom=") }
        .flatMap { Int($0.split(separator: "=").last ?? "") }
    #endif

    @discardableResult
    private func updateWorldTwoAttack(at index: Int) -> Bool {
        let enemy = enemies[index]
        guard let name = enemy.worldTwoCharacter,
              ["corrosionravager", "blighthydra", "toxictyrant", "toxindrone", "venomspitter"].contains(name) else {
            return false
        }
        guard enemy.health > 0, combatTime >= enemy.nextAttack else { return true }

        let manifest = WorldTwoCampaign.manifests[name]
        func play(_ sequence: String) {
            if let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                if let target = enemies[index].shotTarget, abs(target.x - enemy.node.position.x) > 1 {
                    art.xScale = target.x < enemy.node.position.x ? -1 : 1
                }
                WorldOneEnemyAnimation.play(.attack, enemy: name, on: art, sequence: sequence)
            }
            enemies[index].worldTwoAction = sequence
            enemies[index].worldTwoStep = 0
            #if DEBUG
            if worldTwoReview != nil {
                print("[WORLD2] sequence=\(sequence)")
                fflush(stdout)
            }
            #endif
        }
        func duration(_ sequence: String) -> TimeInterval {
            manifest?.states[sequence]?.duration ?? 1
        }
        func effect(_ sequence: String, at position: CGPoint) {
            guard let state = manifest?.states[sequence],
                  let frames = WorldOneEnemyAnimation.worldTwoFrames(enemy: name, sequence: sequence),
                  let first = frames.first else { return }
            let size: CGFloat = enemy.node === bossNode ? 145 : 84
            let visual = SKSpriteNode(texture: first, size: CGSize(width: size, height: size))
            visual.position = position
            visual.zPosition = 5.5
            arena.addChild(visual)
            visual.run(.sequence([.animate(with: frames, timePerFrame: 1/state.fps), .removeFromParent()]))
        }

        func aim(at target: CGPoint) {
            enemies[index].shotTarget = target
            let line = SKShapeNode()
            let path = CGMutablePath()
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: target.x - enemy.node.position.x, y: target.y - enemy.node.position.y))
            line.path = path
            line.name = "worldTwoAim"
            line.strokeColor = .systemGreen
            line.lineWidth = 2
            line.zPosition = -0.4
            enemy.node.addChild(line)
        }

        let action = enemy.worldTwoAction
        if name == "venomspitter" {
            switch action {
            case "":
                enemies[index].worldTwoBurrowed = true
                play("hidden")
                enemies[index].nextAttack = combatTime + duration("hidden")
            case "hidden", "relocate":
                enemies[index].worldTwoBurrowed = false
                play("emerge")
                effect("soil", at: enemy.node.position)
                enemies[index].nextAttack = combatTime + duration("emerge")
            case "emerge":
                aim(at: pilot.position)
                play("attack")
                enemies[index].nextAttack = combatTime + 0.5
            case "attack" where enemy.worldTwoStep == 0:
                let target = enemy.shotTarget ?? pilot.position
                enemy.node.childNode(withName: "worldTwoAim")?.removeFromParent()
                fireProjectile(from: enemy.node.position, toward: target)
                effect("venom", at: enemy.node.position)
                enemies[index].worldTwoStep = 1
                enemies[index].nextAttack = combatTime + max(0.1, duration("attack") - 0.5)
            case "attack":
                enemies[index].shotTarget = nil
                play("retreat")
                effect("soil", at: enemy.node.position)
                enemies[index].nextAttack = combatTime + duration("retreat")
            default:
                enemies[index].worldTwoBurrowed = true
                play("relocate")
                let point = RoomRules.spawnPoint(in: roomBounds, radius: enemy.radius, pilot: pilot.position,
                    candidates: [CGPoint(x: enemy.node.position.x < roomBounds.midX ? 0.8 : 0.2, y: 0.72)])
                enemy.node.position = TerrainHazards.resolveMovement(from: enemy.node.position, to: point,
                    patches: roomHazards, radius: enemy.radius)
                enemies[index].nextAttack = combatTime + duration("relocate")
            }
            return true
        }

        if let target = enemy.shotTarget {
            enemy.node.childNode(withName: "worldTwoAim")?.removeFromParent()
            let origin = enemy.node.position
            let step = enemy.worldTwoStep
            if name == "toxindrone" {
                let previousCount = projectiles.count
                fireProjectile(from: origin, toward: target)
                #if DEBUG
                if worldTwoReview != nil {
                    precondition(projectiles.count == previousCount + 1)
                    print("[WORLD2] drone shot=\(step + 1)")
                    fflush(stdout)
                }
                #endif
                effect(step == 0 ? "muzzle" : "burst", at: origin)
                if step < 2 {
                    enemies[index].worldTwoStep += 1
                    enemies[index].nextAttack = combatTime + 0.2
                    return true
                }
            } else if name == "blighthydra" && action != "root_strike" {
                for direction in CombatRules.wardenVolleyTargets(origin: origin, target: target) {
                    fireProjectile(from: origin, toward: direction)
                }
                effect("venom", at: origin)
            } else {
                launchLob(from: origin, target: target)
                let visual: String
                switch name {
                case "corrosionravager": visual = action == "charge" ? "trail" : "slash"
                case "blighthydra": visual = "root"
                default: visual = action == "slam" ? "shockwave" : "barrage"
                }
                effect(visual, at: target)
            }
            enemies[index].shotTarget = nil
            enemies[index].nextAttack = combatTime + (name == "toxindrone" ? 2.6 : 1.8)
            return true
        }

        let sequence: String
        switch name {
        case "corrosionravager":
            sequence = enemy.worldTwoTurn.isMultiple(of: 2) ? "sweep" : "charge"
        case "blighthydra":
            sequence = ["head_left", "head_center", "head_right", "root_strike"][enemy.worldTwoTurn % 4]
        case "toxictyrant":
            let phase = enemy.health * 3 <= enemy.maxHealth ? 3 : (enemy.health * 3 <= enemy.maxHealth * 2 ? 2 : 1)
            if phase > enemy.worldTwoPhase {
                enemies[index].worldTwoPhase = phase
                let transition = phase == 3 ? "phase_three" : "phase_two"
                play(transition)
                if phase == 3 { effect("hazard", at: enemy.node.position) }
                enemies[index].nextAttack = combatTime + duration(transition)
                return true
            }
            sequence = enemy.worldTwoTurn.isMultiple(of: 2) ? "attack" : "slam"
        default:
            let threats = enemies.filter { $0.shotTarget != nil }.count + projectiles.count + lobs.count
            guard CombatRules.mayBeginRangedAttack(room: wave, activeThreats: threats) else { return true }
            sequence = "attack"
        }
        aim(at: pilot.position)
        enemies[index].worldTwoTurn += 1
        play(sequence)
        enemies[index].nextAttack = combatTime + 0.4
        return true
    }

    /// World 3/4 ranged and boss attacks use the manifest's timing and the
    /// existing projectile/area-warning collision paths.
    private func updateFrontierFactionAttack(at index: Int) -> Bool {
        let enemy = enemies[index]
        guard let name = enemy.worldTwoCharacter, let manifest = FrontierFactionArt.manifests[name] else { return false }
        let boss = enemy.node === bossNode
        let melee = !boss && enemy.behavior < 4
        let targetIsReactor = melee && activeEncounter == .equipmentDefense
        let currentTarget = targetIsReactor ? defenseDevice.position : pilot.position
        let meleeRange: CGFloat = enemy.radius + (name == "raider" ? 40 : 26)
        let chargeTravel = FrontierFactionArt.chargeTravel[name] ?? 0
        guard enemy.health > 0, combatTime >= enemy.nextAttack else { return true }
        func advanceToward(_ target: CGPoint, limit: CGFloat) {
            let origin = enemy.node.position
            let length = max(1, distance(origin, target))
            let travel = min(limit, max(0, length - enemy.radius))
            let landing = RoomRules.clamp(CGPoint(x: origin.x + (target.x - origin.x) * travel / length,
                y: origin.y + (target.y - origin.y) * travel / length),
                to: roomBounds.insetBy(dx: enemy.radius, dy: enemy.radius))
            enemy.node.position = TerrainHazards.resolveMovement(from: origin, to: landing,
                patches: roomHazards, radius: enemy.radius)
        }
        func effect(_ sequence: String, at position: CGPoint) {
            guard let state = manifest.sequence(sequence),
                  let loaded = WorldOneEnemyAnimation.worldTwoFrames(enemy: name, sequence: sequence) else { return }
            let offset = FrontierFactionArt.ironNames.contains(name) && sequence.hasSuffix("_fx")
                ? min(FrontierFactionArt.activeFrame(character: name, sequence: sequence), loaded.count - 1) : 0
            let frames = Array(loaded.dropFirst(max(0, offset)))
            guard let first = frames.first else { return }
            let size: CGFloat = boss ? 145 : 84
            let sprite = SKSpriteNode(texture: first, size: CGSize(width: size, height: size))
            sprite.position = position
            sprite.zPosition = 5.5
            sprite.speed = fastForward ? 2 : 1
            arena.addChild(sprite)
            let animation: SKAction
            if let durations = state.frame_durations_ms, durations.count == loaded.count {
                animation = .sequence(zip(frames, durations.dropFirst(max(0, offset))).flatMap { texture, milliseconds in
                    [SKAction.setTexture(texture), SKAction.wait(forDuration: milliseconds / 1000)]
                })
            } else { animation = .animate(with: frames, timePerFrame: 1/state.fps) }
            sprite.run(.sequence([animation, .removeFromParent()]))
        }
        let action = enemy.worldTwoAction
        if name == "frostwyrm", ["burrow", "submerged", "emerge"].contains(action) {
            let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode
            switch action {
            case "burrow":
                art?.isHidden = true
                enemies[index].worldTwoAction = "submerged"
                let point = RoomRules.spawnPoint(in: roomBounds, radius: enemy.radius, pilot: pilot.position,
                    candidates: [CGPoint(x: enemy.node.position.x < roomBounds.midX ? 0.72 : 0.28, y: 0.7)])
                enemy.node.position = TerrainHazards.resolveMovement(from: enemy.node.position, to: point,
                    patches: roomHazards, radius: enemy.radius)
                effect("burrow_emergence", at: enemy.node.position)
                enemies[index].nextAttack = combatTime + 0.7
            case "submerged":
                art?.isHidden = false
                if let art { WorldOneEnemyAnimation.play(.attack, enemy: name, on: art, sequence: "emerge") }
                enemies[index].worldTwoAction = "emerge"
                effect("burrow_emergence", at: enemy.node.position)
                enemies[index].nextAttack = combatTime + (manifest.states["emerge"]?.duration ?? 0.6)
            default:
                enemies[index].worldTwoBurrowed = false
                enemies[index].worldTwoAction = ""
                enemies[index].nextAttack = combatTime + 0.6
            }
            return true
        }
        while let target = enemies[index].shotTarget, combatTime >= enemies[index].nextAttack {
            enemy.node.childNode(withName: "factionAim")?.removeFromParent()
            let origin = enemy.node.position
            let frostEffects = ["cryogunner": "muzzle_flash", "blizzarddrone": "freezing_area",
                "frostfang": "claw_slash", "shardstinger": "stinger_strike", "glacierbrute": "ground_slam",
                "permafrostcrusher": action == "charge" ? "charge_trail" : "seismic_stomp",
                "frostwyrm": action == "tail_sweep" ? "tail_sweep" : "frost_breath",
                "cryooverlord": action == "heavy_slam" ? "melee_impact" : (action == "freeze_cast" ? "freezing_hazard" : "muzzle_flash")]
            let effectName = FrontierFactionArt.ironNames.contains(name) ? action + "_fx" : frostEffects[name] ?? ""
            if melee {
                if chargeTravel > 0 { advanceToward(target, limit: chargeTravel) }
                effect(effectName, at: target)
                if distance(enemy.node.position, currentTarget) <= meleeRange &&
                   distance(target, currentTarget) <= 30 {
                    if targetIsReactor { damageDefenseDevice() }
                    else { damagePilot(enemy.behavior == 3 ? 8 : 5) }
                }
            } else if FrontierFactionArt.groundAttack(character: name, sequence: action) {
                // The warning was established at anticipation. Its impact is
                // due at this active frame, with no visible airborne shell.
                if name == "permafrostcrusher" && action == "charge" {
                    advanceToward(target, limit: 96)
                    effect(effectName, at: enemy.node.position)
                } else {
                    effect(effectName, at: target)
                }
            } else if name == "lobber" || (name == "warforge" && action == "attack_2") {
                let releaseOrigin: CGPoint
                if name == "lobber", let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                    releaseOrigin = art.convert(CGPoint(x: (125 / 512.0 - art.anchorPoint.x) * art.size.width,
                        y: (1 - 115 / 512.0 - art.anchorPoint.y) * art.size.height), to: arena)
                } else { releaseOrigin = origin }
                launchLob(from: releaseOrigin, target: target, radius: boss ? 54 : 43,
                          authoredBomb: name == "lobber", leavesHeat: name == "warforge")
                effect(effectName, at: origin)
            } else {
                let projectileName = ["cryogunner": "frost_projectile", "cryooverlord": "cryo_projectile",
                                      "frostwyrm": "ice_shards"][name]
                let projectileArt = projectileName.flatMap { WorldOneEnemyAnimation.worldTwoFrames(enemy: name, sequence: $0) }
                let muzzleOrigin: CGPoint
                if let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                    let offsets: [String: [CGFloat]] = ["cryogunner": [171, -76], "cryooverlord": [155, -327],
                                                       "frostwyrm": [172, -263]]
                    if let offset = offsets[name] {
                        muzzleOrigin = art.convert(CGPoint(x: offset[0] * art.size.width / 512,
                                                          y: -offset[1] * art.size.height / 512), to: arena)
                    } else { muzzleOrigin = origin }
                } else { muzzleOrigin = origin }
                fireProjectile(from: muzzleOrigin, toward: target, authoredTextures: projectileArt)
                effect(effectName, at: muzzleOrigin)
            }
            let emission = FrontierFactionArt.emissionFrames(character: name, sequence: action)
            let shot = min(enemies[index].worldTwoStep, emission.count - 1)
            if shot + 1 < emission.count, let state = manifest.states[action] {
                enemies[index].worldTwoStep = shot + 1
                // Anchor to the attack's start so a late tick neither shifts
                // the burst nor suppresses any emission that is already due.
                enemies[index].nextAttack = enemy.fireAt +
                    FrontierFactionArt.frameTime(emission[shot + 1], state: state)
                continue
            }
            enemies[index].shotTarget = nil
            let recovery = name == "warforge" ? [1.65, 1.20, 0.90][enemy.worldTwoPhase - 1] : 1.2
            enemies[index].nextAttack = max(enemy.fireAt + (manifest.states[action]?.duration ?? 0.5),
                                            combatTime + 0.3) + recovery
            return true
        }
        if enemy.shotTarget != nil { return true }
        if melee && distance(enemy.node.position, currentTarget) > meleeRange + chargeTravel { return true }
        let threats = enemies.filter { $0.shotTarget != nil }.count + projectiles.count + lobs.count
        guard melee || boss || CombatRules.mayBeginRangedAttack(room: wave, activeThreats: threats) else { return true }
        var sequence = "attack"
        if name == "warforge" {
            let phase = enemy.health * 3 <= enemy.maxHealth ? 3 : (enemy.health * 3 <= enemy.maxHealth * 2 ? 2 : 1)
            if phase > enemy.worldTwoPhase {
                enemies[index].worldTwoPhase = phase
                if let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                    WorldOneEnemyAnimation.setWarforgePhase(phase, on: art)
                }
                let label = SKLabelNode(fontNamed: "AvenirNext-Heavy")
                label.text = phase == 2 ? "FURNACE OVERLOAD" : "CORE EXPOSED"
                label.name = "warforgePhaseNotice"
                label.fontSize = 14
                label.fontColor = phase == 2 ? .systemOrange : .systemCyan
                if let nameplate = enemy.node.childNode(withName: "guardianBossNameplate") as? SKLabelNode {
                    nameplate.text = "WARFORGE · " + (phase == 2 ? "OVERLOAD" : "EXPOSED CORE")
                    nameplate.fontColor = label.fontColor
                }
                label.position.y = 150
                label.zPosition = 15
                enemy.node.addChild(label)
                label.run(.sequence([.wait(forDuration: 1.6), .fadeOut(withDuration: 0.3), .removeFromParent()]))
            }
            sequence = phase == 1 ? "attack" : (phase == 2 ? "attack_2" : "attack_3")
        } else if name == "frostwyrm" && enemy.worldTwoTurn % 3 == 2 {
            if let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                WorldOneEnemyAnimation.play(.attack, enemy: name, on: art, sequence: "burrow")
            }
            enemies[index].worldTwoAction = "burrow"
            enemies[index].worldTwoBurrowed = true
            enemies[index].worldTwoTurn += 1
            effect("burrow_emergence", at: enemy.node.position)
            enemies[index].nextAttack = combatTime + (manifest.states["burrow"]?.duration ?? 0.5)
            return true
        } else if name == "cryooverlord" {
            let phase = enemy.health * 3 <= enemy.maxHealth ? 3 : (enemy.health * 3 <= enemy.maxHealth * 2 ? 2 : 1)
            if phase > enemy.worldTwoPhase, let transition = manifest.states["phase_transition"] {
                enemies[index].worldTwoPhase = phase
                if let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                    WorldOneEnemyAnimation.play(.attack, enemy: name, on: art, sequence: "phase_transition")
                }
                effect("phase_pulse", at: enemy.node.position)
                enemies[index].nextAttack = combatTime + transition.duration
                return true
            }
            sequence = ["attack", "heavy_slam", "freeze_cast"][enemy.worldTwoTurn % 3]
        } else if boss && !enemy.worldTwoTurn.isMultiple(of: 2) {
            sequence = ["permafrostcrusher": "charge", "frostwyrm": "tail_sweep", "cryooverlord": "heavy_slam",
                        "press_giant": "attack_2", "gantry_warden": "attack_2"][name] ?? "attack"
        }
        guard let state = manifest.states[sequence] else { return false }
        let target = currentTarget
        enemies[index].shotTarget = target
        enemies[index].worldTwoAction = sequence
        enemies[index].worldTwoTurn += 1
        enemies[index].worldTwoStep = 0
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: target.x - enemy.node.position.x, y: target.y - enemy.node.position.y))
        let warning = SKShapeNode(path: path)
        warning.name = "factionAim"
        warning.strokeColor = FrontierFactionArt.frostNames.contains(name) ? .systemCyan : .systemOrange
        warning.lineWidth = 2
        warning.zPosition = -0.4
        enemy.node.addChild(warning)
        if let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
            art.xScale = target.x < enemy.node.position.x ? -1 : 1
            art.speed = fastForward ? 2 : 1
            WorldOneEnemyAnimation.play(.attack, enemy: name, on: art, sequence: sequence)
        }
        let anticipation = FrontierFactionArt.attackDelay(character: name, sequence: sequence, state: state)
        if FrontierFactionArt.groundAttack(character: name, sequence: sequence) {
            launchLob(from: enemy.node.position, target: target, radius: boss ? 54 : 43,
                      flightTime: max(0.1, anticipation), showsProjectile: false)
        }
        enemies[index].fireAt = combatTime
        enemies[index].nextAttack = combatTime + anticipation
        return true
    }

    private func updateFrontierMiniBoss(at index: Int, configuration: FrontierMiniBoss) {
        let enemy = enemies[index]
        let origin = enemy.node.position
        guard enemy.health > 0, combatTime >= enemy.nextAttack,
              distance(origin, pilot.position) <= configuration.attackRange else { return }
        let target = configuration.targetsPilot ? pilot.position : origin
        if let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
            art.speed = fastForward ? 2 : 1
            let facing = pilot.position.x - origin.x
            WorldOneEnemyAnimation.updateLocomotion(on: art, moving: false, dx: facing)
            WorldOneEnemyAnimation.play(.attack, enemy: configuration.name.lowercased(), on: art,
                                        sequence: configuration.attackSequence,
                                        frameDuration: configuration.attackFrameDuration)
        }
        launchLob(from: origin, target: target, radius: configuration.impactRadius,
                  flightTime: configuration.windup, showsProjectile: false)
        enemies[index].nextAttack = combatTime + configuration.windup + configuration.recovery
    }

    private func updateRangedAttack(at index: Int) {
        let enemy = enemies[index]
        if let target = enemy.shotTarget {
            guard combatTime >= enemy.fireAt else { return }
            enemy.node.childNode(withName: "aimLine")?.removeFromParent()
            enemy.node.childNode(withName: "aimReticle")?.removeFromParent()
            enemy.node.childNode(withName: "attackCharge")?.removeFromParent()
            if let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                WorldOneEnemyAnimation.attack(on: art,towardX: target.x-enemy.node.position.x)
            }
            if enemy.node === bossNode && (selectedWorld.bossStyle == 1 || selectedWorld.bossStyle == 3) {
                for direction in CombatRules.wardenVolleyTargets(
                    origin: enemy.node.position, target: target) {
                    fireProjectile(from: enemy.node.position, toward: direction)
                }
                enemy.node.childNode(withName: "aimLineLeft")?.removeFromParent()
                enemy.node.childNode(withName: "aimLineRight")?.removeFromParent()
            } else {
                fireProjectile(from: enemy.node.position, toward: target)
            }
            enemies[index].shotTarget = nil
            // The scrapyard warden accelerates its already-telegraphed
            // three-lane volley once its armor is badly damaged. This
            // changes attack cadence, not projectile speed or warning time.
            let damagedWarden = enemy.node === bossNode &&
                worldMapIndex == WorldCatalog.ironIndex && selectedWorld.bossStyle == 1 &&
                scrapyardWardenEnraged
            let baseCooldown = CombatRules.shooterCooldown(room: wave)
            enemies[index].nextAttack = combatTime +
                (damagedWarden ? max(1.4, baseCooldown * 0.78) : baseCooldown)
        } else if combatTime >= enemy.nextAttack {
            // In reactor defense, ordinary shooters periodically threaten the
            // objective itself. The opening ten seconds teach positioning;
            // subsequent shots alternate between pilot and reactor.
            let reactorShot = activeEncounter == .equipmentDefense &&
                enemy.behavior == 4 && waveElapsed >= 10 &&
                Int((waveElapsed + Double(enemy.node.position.x) * 0.013) /
                    max(1, CombatRules.shooterCooldown(room: wave))).isMultiple(of: 2)
            let aimedPoint = reactorShot ? defenseDevice.position : pilot.position
            // Aim markers, shots in flight and mortar warnings all count
            // toward the same readable combat-pressure budget.
            let threatening = enemies.filter { $0.shotTarget != nil }.count +
                projectiles.count + lobs.count
            guard CombatRules.mayBeginRangedAttack(
                room: wave, activeThreats: threatening) else { return }
            if enemy.behavior == 5 || (enemy.node === bossNode && selectedWorld.bossStyle == 2) {
                // Once the player has learned the defense encounter, some
                // lobbers target the stationary reactor instead of the pilot.
                // The existing ground marker preserves a readable warning.
                let mortarTargetsReactor = activeEncounter == .equipmentDefense &&
                    enemy.behavior == 5 && waveElapsed >= 20 &&
                    Int((waveElapsed + Double(enemy.node.position.y) * 0.011) /
                        max(1, CombatRules.lobberCooldown(room: wave))).isMultiple(of: 3)
                if let art = enemy.node.childNode(withName: "enemyArt") as? SKSpriteNode {
                    WorldOneEnemyAnimation.attack(on: art,towardX: pilot.position.x-enemy.node.position.x)
                }
                launchLob(from: enemy.node.position,
                          target: mortarTargetsReactor ? defenseDevice.position : pilot.position)
                enemies[index].nextAttack = combatTime +
                    (enemy.node === bossNode ? 2.8 : CombatRules.lobberCooldown(room: wave))
            } else {
                if enemy.node === bossNode && selectedWorld.bossStyle == 3 {
                    let flank = FrontierGuardianRules.flankTarget(pilot: pilot.position, bounds: roomBounds)
                    launchLob(from: enemy.node.position, target: flank)
                }
                // Lock the aim before firing so the player can sidestep it.
                enemies[index].shotTarget = aimedPoint
                enemies[index].fireAt = combatTime + CombatRules.shooterTelegraph(room: wave)
                let aim = SKShapeNode()
                let path = CGMutablePath()
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: aimedPoint.x - enemy.node.position.x,
                                        y: aimedPoint.y - enemy.node.position.y))
                aim.path = path
                aim.name = "aimLine"
                // The scrapyard boss has a distinct orange warning language.
                // Keep all three volley lanes visible for the full wind-up.
                let wardenOverdrive = enemy.node === bossNode &&
                    worldMapIndex == WorldCatalog.ironIndex && scrapyardWardenEnraged
                aim.strokeColor = wardenOverdrive
                    ? .systemOrange.withAlphaComponent(0.95)
                    : (reactorShot ? .systemCyan.withAlphaComponent(0.95)
                                   : .systemPink.withAlphaComponent(0.85))
                aim.lineWidth = wardenOverdrive ? 3.5 : 3
                aim.glowWidth = 2
                aim.zPosition = 6
                enemy.node.addChild(aim)
                // Wind-up halo makes the attacking enemy identifiable even
                // when its target reticle is outside the visible combat cluster.
                let charge = SKShapeNode(circleOfRadius: enemy.radius + 8)
                charge.name = "attackCharge"
                charge.fillColor = .clear
                charge.strokeColor = reactorShot ? .systemCyan : .systemPink
                charge.lineWidth = 2.5
                charge.glowWidth = 3
                charge.alpha = 0.85
                charge.zPosition = 5
                enemy.node.addChild(charge)
                charge.run(.repeatForever(.sequence([
                    .group([.scale(to: 1.18, duration: 0.20),
                            .fadeAlpha(to: 0.4, duration: 0.20)]),
                    .group([.scale(to: 1, duration: 0.20),
                            .fadeAlpha(to: 0.85, duration: 0.20)])
                ])))
                if enemy.node === bossNode && (selectedWorld.bossStyle == 1 || selectedWorld.bossStyle == 3) {
                    let targets = CombatRules.wardenVolleyTargets(
                        origin: enemy.node.position, target: pilot.position)
                    for (index, direction) in [targets[0], targets[2]].enumerated() {
                        let side = SKShapeNode()
                        let sidePath = CGMutablePath()
                        sidePath.move(to: .zero)
                        sidePath.addLine(to: CGPoint(
                            x: direction.x - enemy.node.position.x,
                            y: direction.y - enemy.node.position.y))
                        side.path = sidePath
                        side.name = index == 0 ? "aimLineLeft" : "aimLineRight"
                        side.strokeColor = wardenOverdrive
                            ? .systemOrange.withAlphaComponent(0.9)
                            : .systemCyan.withAlphaComponent(0.78)
                        side.lineWidth = 2.5
                        side.zPosition = 6
                        enemy.node.addChild(side)
                    }
                }
                aim.run(.repeatForever(.sequence([
                    .fadeAlpha(to: 0.35, duration: 0.15),
                    .fadeAlpha(to: 1, duration: 0.15)
                ])))
                // Lock an unmistakable pink target ring to the shooter’s
                // chosen firing point. The player can step away while the
                // short warning is displayed; the ring does not chase them.
                let aimReticle = SKShapeNode(circleOfRadius: 11)
                aimReticle.name = "aimReticle"
                aimReticle.position = CGPoint(x: aimedPoint.x - enemy.node.position.x,
                                             y: aimedPoint.y - enemy.node.position.y)
                aimReticle.strokeColor = reactorShot ? .systemCyan : .systemPink
                aimReticle.lineWidth = 3
                aimReticle.fillColor = .clear
                aimReticle.zPosition = 7
                enemy.node.addChild(aimReticle)
                aimReticle.run(.repeatForever(.sequence([
                    .group([.scale(to: 0.65, duration: 0.18), .fadeAlpha(to: 0.55, duration: 0.18)]),
                    .group([.scale(to: 1.0, duration: 0.18), .fadeAlpha(to: 1.0, duration: 0.18)])
                ])))
                if enemy.node === bossNode && selectedWorld.bossStyle == 0 {
                    launchLob(from: enemy.node.position, target: pilot.position)
                    if worldMapIndex == 0 && guardianArmorBroken {
                        // The exposed guardian sends a second, separately
                        // telegraphed blast down one flank. A lateral dodge
                        // remains possible; there is no instant area damage.
                        let secondary = FrontierGuardianRules.flankTarget(
                            pilot: pilot.position, bounds: roomBounds)
                        launchLob(from: enemy.node.position, target: secondary)
                    }
                }
            }
        }
    }

    // Build 331: an attack must have a readable origin, direction and release.
    // Keep the effect separate from projectile simulation and damage rules.
    private func hostileMuzzleBurst(at origin: CGPoint, toward target: CGPoint,
                                   color: SKColor) {
        let heading = atan2(target.y - origin.y, target.x - origin.x)
        let burst = SKNode()
        burst.position = origin
        burst.zRotation = heading
        burst.zPosition = 13
        arena.addChild(burst)
        let flare = SKShapeNode(circleOfRadius: 9)
        flare.position.x = 13
        flare.fillColor = .white
        flare.strokeColor = color
        flare.lineWidth = 3
        flare.glowWidth = 7
        burst.addChild(flare)
        for index in 0..<5 {
            let spread = CGFloat(index - 2) * .pi / 11
            let ray = SKShapeNode(rectOf:CGSize(width:CGFloat(13 + index % 2 * 7),
                                                 height:2.5),cornerRadius:1)
            ray.position = CGPoint(x:CGFloat(21 + index % 2 * 5),
                                   y:CGFloat(index - 2) * 4)
            ray.zRotation = spread
            ray.fillColor = index.isMultiple(of:2) ? .white : color
            ray.strokeColor = .clear
            burst.addChild(ray)
        }
        burst.setScale(0.65)
        burst.run(.sequence([
            .group([.scale(to:1.35,duration:0.08),.fadeAlpha(to:0.4,duration:0.08)]),
            .group([.scale(to:0.6,duration:0.10),.fadeOut(withDuration:0.10)]),
            .removeFromParent()
        ]))
    }

    private func fireProjectile(from origin: CGPoint, toward target: CGPoint, authoredTextures: [SKTexture]? = nil) {
        let dx = target.x - origin.x
        let dy = target.y - origin.y
        let length = max(1, hypot(dx, dy))
        // High-contrast hostile shots: a luminous core, colored outer ring,
        // and a short directional tail. Collision radius and speed stay intact.
        let node = SKShapeNode(circleOfRadius: 6)
        let hostileColor = wave == worldWaveCount
            ? BossArtwork.colors[min(3, selectedWorld.id)] : .systemPink
        hostileMuzzleBurst(at:origin,toward:target,color:hostileColor)
        node.fillColor = hostileColor
        node.strokeColor = .white
        node.lineWidth = 2
        node.glowWidth = 3
        node.position = origin
        node.zPosition = 11
        let halo = SKShapeNode(circleOfRadius: 10)
        halo.strokeColor = hostileColor.withAlphaComponent(0.75)
        halo.lineWidth = 2
        halo.fillColor = .clear
        halo.zPosition = -1
        node.addChild(halo)
        let tail = SKShapeNode(rectOf: CGSize(width: 15, height: 3), cornerRadius: 1.5)
        tail.fillColor = hostileColor.withAlphaComponent(0.75)
        tail.strokeColor = .clear
        tail.position = CGPoint(x: -12, y: 0)
        tail.zPosition = -2
        node.addChild(tail)
        node.zRotation = atan2(dy, dx)
        // Build 331: hostile rounds carry a directional warning signature.
        // Three staggered luminous tracers clarify travel direction at speed,
        // without modifying projectile physics or hit geometry.
        for index in 0..<3 {
            let streak = SKShapeNode(rectOf: CGSize(width: CGFloat(9 + index * 5),
                                                     height: CGFloat(2 + (index == 0 ? 1 : 0))),
                                     cornerRadius: 1)
            streak.position = CGPoint(x: CGFloat(-21 - index * 10), y: 0)
            streak.fillColor = hostileColor.withAlphaComponent(CGFloat(0.57 - Double(index) * 0.15))
            streak.strokeColor = .clear
            streak.glowWidth = index == 0 ? 2 : 0
            streak.zPosition = -3
            node.addChild(streak)
        }
        let warningCore = SKShapeNode(circleOfRadius: 2.5)
        warningCore.fillColor = .white
        warningCore.strokeColor = .clear
        warningCore.position = CGPoint(x: 2, y: 0)
        warningCore.zPosition = 2
        node.addChild(warningCore)
        if let authoredTextures, let first = authoredTextures.first {
            node.fillColor = .clear
            node.strokeColor = .clear
            node.glowWidth = 0
            node.removeAllChildren()
            let art = SKSpriteNode(texture: first, size: CGSize(width: 42, height: 42))
            art.anchorPoint = CGPoint(x: 336.0 / 512, y: 0.5)
            node.addChild(art)
            art.run(.repeatForever(.animate(with: authoredTextures, timePerFrame: 0.08)))
        }
        node.run(.repeatForever(.sequence([
            .scale(to: 1.12, duration: 0.16),
            .scale(to: 1.0, duration: 0.16)
        ])))
        arena.addChild(node)
        projectiles.append(Projectile(node: node, velocity: CGVector(dx: dx / length * 145, dy: dy / length * 145),
                                      expiresAt: combatTime + 6))
    }

    private func launchLob(from origin: CGPoint, target: CGPoint, radius: CGFloat = 43,
                           flightTime: TimeInterval = 1.4, showsProjectile: Bool = true,
                           authoredBomb: Bool = false, leavesHeat: Bool = false) {
        let marker = SKShapeNode(circleOfRadius: radius)
        marker.position = target
        marker.fillColor = .systemOrange.withAlphaComponent(0.23)
        marker.strokeColor = .systemOrange
        marker.lineWidth = 4
        marker.glowWidth = 2
        marker.zPosition = 4
        // Inner hazard zone reinforces the blast radius without obscuring
        // the ground or changing mortar timing.
        let innerZone = SKShapeNode(circleOfRadius: radius * 0.48)
        innerZone.fillColor = .systemRed.withAlphaComponent(0.14)
        innerZone.strokeColor = .systemYellow.withAlphaComponent(0.8)
        innerZone.lineWidth = 1.5
        innerZone.zPosition = 0
        marker.addChild(innerZone)
        // A shrinking yellow countdown ring indicates *when* the mortar will
        // land; the orange perimeter indicates *where*. Unlike a generic
        // flash, it gives players actionable information while dodging.
        let countdown = SKShapeNode(circleOfRadius: radius * 0.82)
        countdown.name = "mortarCountdown"
        countdown.fillColor = .clear
        countdown.strokeColor = .systemYellow
        countdown.lineWidth = 3
        countdown.zPosition = 1
        marker.addChild(countdown)
        // The countdown scale is advanced from combatTime in
        // updateHostileAttacks; SKAction time is not accelerated at 2× speed.
        countdown.setScale(1)
        marker.run(.repeatForever(.sequence([
            .group([.scale(to: 0.83, duration: 0.35), .fadeAlpha(to: 0.55, duration: 0.35)]),
            .group([.scale(to: 1, duration: 0.35), .fadeAlpha(to: 1, duration: 0.35)])
        ])))
        let cross = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        cross.text = "!"
        cross.fontColor = .systemYellow
        cross.fontSize = 25
        cross.verticalAlignmentMode = .center
        marker.addChild(cross)
        arena.addChild(marker)
        let shell = SKShapeNode(circleOfRadius: 8)
        shell.fillColor = .systemYellow
        shell.strokeColor = .white
        shell.lineWidth = 2.5
        shell.glowWidth = 5
        shell.position = origin
        shell.zPosition = 13
        shell.isHidden = !showsProjectile
        if authoredBomb, let url = Bundle.main.url(forResource: "lobber_bomb", withExtension: "png", subdirectory: "enemies/world4/projectiles"),
           let image = UIImage(contentsOfFile: url.path) {
            shell.fillColor = .clear
            shell.strokeColor = .clear
            shell.glowWidth = 0
            let art = SKSpriteNode(texture: SKTexture(image: image), size: CGSize(width: 30, height: 30))
            shell.addChild(art)
        }
        arena.addChild(shell)
        lobs.append(Lob(marker: marker, shell: shell, origin: origin, target: target,
                        launchedAt: combatTime, impactAt: combatTime + flightTime, radius: radius,
                        leavesHeat: leavesHeat))
    }

    private func updateHostileAttacks(delta: TimeInterval) {
        for index in warforgeHeat.indices.reversed() {
            let zone = warforgeHeat[index]
            if combatTime >= zone.expiresAt {
                zone.node.removeFromParent()
                warforgeHeat.remove(at: index)
            } else if combatTime >= zone.activeAt &&
                        CombatRules.blastHits(center: zone.node.position, pilot: pilot.position, radius: zone.radius) {
                damagePilot(5)
            }
        }
        for index in projectiles.indices.reversed() {
            let shot = projectiles[index]
            let start = shot.node.position
            let end = CGPoint(x: start.x + shot.velocity.dx * CGFloat(delta),
                              y: start.y + shot.velocity.dy * CGFloat(delta))
            shot.node.position = end
            let hit = CombatRules.projectileHits(from: start, to: end, pilot: pilot.position, radius: 20)
            // In defense rooms, enemy rounds can also strike the objective.
            // The shared hit cooldown prevents a single volley from instantly
            // destroying the reactor and preserves the forgiving World 1 pace.
            let hitReactor = !hit && activeEncounter == .equipmentDefense && !roomCleared &&
                defenseIntegrity > 0 && CombatRules.projectileHits(
                    from: start, to: end, pilot: defenseDevice.position, radius: 30)
            if hit { damagePilot(7) }
            if hitReactor { damageDefenseDevice() }
            if hit || hitReactor {
                // Immediate impact confirmation for both pilot and reactor;
                // particles are short-lived and have no collision or damage.
                let flash = SKShapeNode(circleOfRadius: hitReactor ? 17 : 13)
                flash.position = end
                flash.fillColor = .systemYellow.withAlphaComponent(0.38)
                flash.strokeColor = hitReactor ? .systemCyan : .systemPink
                flash.lineWidth = 3
                flash.glowWidth = 4
                flash.zPosition = 14
                arena.addChild(flash)
                flash.run(.sequence([
                    .group([.scale(to: 1.8, duration: 0.16),
                            .fadeOut(withDuration: 0.16)]),
                    .removeFromParent()
                ]))
            }
            if hit || hitReactor || combatTime >= shot.expiresAt || !roomBounds.insetBy(dx: -20, dy: -20).contains(end) {
                shot.node.removeFromParent()
                projectiles.remove(at: index)
            }
        }
        for index in lobs.indices.reversed() {
            let lob = lobs[index]
            let fraction = min(1, max(0, (combatTime - lob.launchedAt) / (lob.impactAt - lob.launchedAt)))
            let t = CGFloat(fraction)
            lob.shell.position = CGPoint(x: lob.origin.x + (lob.target.x - lob.origin.x) * t,
                                         y: lob.origin.y + (lob.target.y - lob.origin.y) * t + sin(t * .pi) * 55)
            lob.marker.alpha = 0.5 + 0.5 * t
            lob.marker.childNode(withName: "mortarCountdown")?.setScale(
                CombatRules.mortarWarningScale(
                    elapsed: combatTime - lob.launchedAt,
                    flightTime: lob.impactAt - lob.launchedAt))
            if combatTime >= lob.impactAt {
                if CombatRules.blastHits(center: lob.target, pilot: pilot.position, radius: lob.radius) { damagePilot(12) }
                // Mortar splash also threatens the objective during defense.
                // Reuse the shared reactor hit cooldown to avoid burst damage.
                if activeEncounter == .equipmentDefense && !roomCleared &&
                    CombatRules.blastHits(center: lob.target, pilot: defenseDevice.position, radius: lob.radius) {
                    damageDefenseDevice()
                }
                impact(at: lob.target, color: .systemOrange, destroyed: true)
                if lob.leavesHeat {
                    let zone = SKShapeNode(circleOfRadius: lob.radius)
                    zone.position = lob.target
                    zone.strokeColor = .systemRed
                    zone.fillColor = .systemOrange.withAlphaComponent(0.22)
                    zone.lineWidth = 3
                    zone.zPosition = 3
                    arena.addChild(zone)
                    warforgeHeat.append(WarforgeHeat(node: zone, radius: lob.radius,
                        activeAt: combatTime + 0.4, expiresAt: combatTime + 2.5))
                }
                lob.marker.removeFromParent()
                lob.shell.removeFromParent()
                lobs.remove(at: index)
            }
        }
    }

    private func clearHostileAttacks() {
        for shot in projectiles { shot.node.removeFromParent() }
        for lob in lobs { lob.marker.removeFromParent(); lob.shell.removeFromParent() }
        projectiles.removeAll()
        lobs.removeAll()
        for zone in warforgeHeat { zone.node.removeFromParent() }
        warforgeHeat.removeAll()
    }

    private func rebuildOrbitingDefenses() {
        for blade in orbitalNodes { blade.removeFromParent() }
        orbitalNodes.removeAll()
        for _ in 0..<orbitLevel {
            let blade = SKShapeNode(circleOfRadius: 10)
            blade.name = "energyOrbit"
            blade.fillColor = SKColor(red: 0.04, green: 0.43, blue: 0.64, alpha: 1)
            blade.strokeColor = SKColor(red: 0.23, green: 0.89, blue: 1, alpha: 0.9)
            blade.lineWidth = 1.2
            blade.glowWidth = 2.5
            blade.zPosition = 11
            let core = SKShapeNode(circleOfRadius: 5)
            core.name = "energyOrbitCore"
            core.fillColor = SKColor(red: 0.72, green: 0.99, blue: 1, alpha: 1)
            core.strokeColor = .clear
            core.glowWidth = 1.5
            core.zPosition = 0.2
            blade.addChild(core)
            let glint = SKShapeNode(circleOfRadius: 1.8)
            glint.position = CGPoint(x: -2.5, y: 2.5)
            glint.fillColor = .white
            glint.strokeColor = .clear
            glint.zPosition = 0.3
            blade.addChild(glint)
            // Local +x follows the tangent set by the orbit updater. A short
            // dotted wake shows travel without painting a persistent ring.
            for index in 0..<3 {
                let wake = SKShapeNode(circleOfRadius: 2.4 - CGFloat(index) * 0.55)
                wake.name = "energyOrbitWake"
                wake.position = CGPoint(x: -13 - CGFloat(index) * 6,
                                        y: CGFloat(index * index))
                wake.fillColor = SKColor.cyan.withAlphaComponent(0.42 - CGFloat(index) * 0.11)
                wake.strokeColor = .clear
                wake.zPosition = -0.1
                blade.addChild(wake)
            }
            blade.isHidden = energyWheelEvolved
            arena.addChild(blade)
            orbitalNodes.append(blade)
        }
    }

    /// Called only after a separately selected, eligible evolution. Existing
    /// Orbit players retain discrete blades until that selection occurs.
    private func activateEnergyWheel(masteryLevel: Int, world: Int,
                                     synergyRank: Int,
                                     restoringSavedEvolution: Bool = false) -> Bool {
        guard !energyWheelEvolved,
              (restoringSavedEvolution
                ? (orbitLevel >= 3 && chainLevel >= 2 && world >= 3)
                : TacticalDraftRules.canEvolve("orbit", rank: orbitLevel,
                                               masteryLevel: masteryLevel,
                                               world: world,
                                               synergyRank: synergyRank)) else { return false }
        energyWheelEvolved = true
        for blade in orbitalNodes { blade.isHidden = true }
        // Defensive cleanup also covers scene restoration/reentry.
        energyWheelNode?.removeFromParent()
        let wheel = SKShapeNode(circleOfRadius: 82)
        wheel.name = "energyWheel"
        wheel.fillColor = .clear
        wheel.strokeColor = SKColor(red: 0.20, green: 0.88, blue: 1, alpha: 0.85)
        wheel.lineWidth = 14
        wheel.glowWidth = 5
        // A perfect circle looks stationary when rotated. Four bright
        // segments give the evolved wheel an unmistakable spinning motion.
        for index in 0..<4 {
            let startAngle = CGFloat(index) * (.pi / 2)
            let endAngle = startAngle + (.pi / 5)
            let arcPath = CGMutablePath()
            arcPath.addArc(center: .zero, radius: 82,
                           startAngle: startAngle, endAngle: endAngle,
                           clockwise: false)
            let accent = SKShapeNode(path: arcPath)
            accent.strokeColor = SKColor(red: 0.88, green: 1, blue: 1, alpha: 1)
            accent.lineWidth = 17
            accent.glowWidth = 7
            accent.zPosition = 1
            wheel.addChild(accent)
        }
        wheel.zPosition = 11
        wheel.position = pilot.position
        arena.addChild(wheel)
        energyWheelNode = wheel
        lastEnergyWheelHit.removeAll()
        return true
    }

    private func updateEnergyWheel() {
        guard energyWheelEvolved, let wheel = energyWheelNode else { return }
        wheel.position = pilot.position
        wheel.zRotation = CGFloat(combatTime * 2.65)
        for index in enemies.indices {
            let enemy = enemies[index]
            guard enemy.health > 0, combatTime >= enemy.activeAt, !enemy.worldTwoBurrowed,
                  CombatRules.energyWheelHits(pilot: pilot.position,
                                              enemy: enemy.node.position,
                                              enemyRadius: enemy.radius,
                                              wheelRadius: 82, bandWidth: 14) else { continue }
            let key = ObjectIdentifier(enemy.node)
            guard combatTime - (lastEnergyWheelHit[key] ?? -100) >= 0.50 else { continue }
            lastEnergyWheelHit[key] = combatTime
            enemies[index].health -= 1 + orbitLevel +
                permanent.rank("orbit") + gearReactorBonus
            impact(at: enemy.node.position, color: .systemCyan,
                   destroyed: enemies[index].health <= 0)
            EnemyCombatFeedback.hit(enemies[index].node, from: pilot.position)
            updateEnemyHealthBar(at: index)
            // Retain the Arc Blades combination when the individual orbiting
            // projectiles evolve. Evolution must not remove earned synergies.
            let reach = AbilitySynergies.bladeArcReach(
                chain: chainLevel, orbit: orbitLevel)
            if reach > 0, combatTime >= nextBladeArcAt,
               let arcIndex = enemies.indices
                .filter({ $0 != index && enemies[$0].health > 0 &&
                    combatTime >= enemies[$0].activeAt && !enemies[$0].worldTwoBurrowed &&
                    distance(enemies[$0].node.position, enemy.node.position) <= reach })
                .min(by: { distance(enemies[$0].node.position, enemy.node.position) <
                            distance(enemies[$1].node.position, enemy.node.position) }) {
                nextBladeArcAt = combatTime + AbilitySynergies.bladeArcCooldown
                let discharge = AbilitySynergies.bladeArcDamage(
                    chain: chainLevel, orbit: orbitLevel)
                let arcPosition = enemies[arcIndex].node.position
                CombatVisuals.chainArc(in: arena, from: enemy.node.position,
                                       to: arcPosition, rank: chainLevel)
                enemies[arcIndex].health -= discharge
                impact(at: arcPosition, color: .systemCyan,
                       destroyed: enemies[arcIndex].health <= 0)
                EnemyCombatFeedback.hit(enemies[arcIndex].node,
                                        from: enemy.node.position)
                updateEnemyHealthBar(at: arcIndex)
            }
        }
        removeDefeatedEnemies()
        updateHUD()
    }

    private func updateOrbitingDefenses() {
        guard orbitLevel > 0,
              (phase == .playing || extractionCombatActive || roomCleared) else { return }
        if energyWheelEvolved {
            updateEnergyWheel()
            return
        }
        guard !orbitalNodes.isEmpty else { return }
        // All positions derive from the same paused combat clock as hostile
        // projectiles. No free orbital strikes while choosing a level-up.
        for (index, blade) in orbitalNodes.enumerated() {
            let angle = CGFloat(phase == .gate && !extractionCombatActive ? clock : combatTime) * 2.65 +
                CGFloat(index) * (2 * .pi / CGFloat(orbitalNodes.count))
            blade.position = CGPoint(
                x: pilot.position.x + cos(angle) * 82,
                y: pilot.position.y + sin(angle) * 82
            )
            blade.zRotation = angle + .pi / 2
            for enemyIndex in enemies.indices {
                let enemy = enemies[enemyIndex]
                guard enemy.health > 0, combatTime >= enemy.activeAt, !enemy.worldTwoBurrowed,
                      CombatRules.orbitalBladeHits(blade: blade.position,
                                                   enemy: enemy.node.position,
                                                   enemyRadius: enemy.radius) else {
                    continue
                }
                let key = ObjectIdentifier(enemy.node)
                guard combatTime - (lastOrbitalHit[key] ?? -100) >= 0.50 else { continue }
                lastOrbitalHit[key] = combatTime
                // Reliable modest contact damage, not projectile invulnerability.
                enemies[enemyIndex].health -= 1 + orbitLevel +
                    permanent.rank("orbit") + gearReactorBonus
                impact(at: blade.position, color: .systemCyan,
                       destroyed: enemies[enemyIndex].health <= 0)
                EnemyCombatFeedback.hit(enemies[enemyIndex].node, from: pilot.position)
                updateEnemyHealthBar(at: enemyIndex)
                // ARC BLADES: limited single-target lightning from the struck
                // enemy, with a global cooldown across all orbiting blades.
                let reach = AbilitySynergies.bladeArcReach(
                    chain: chainLevel, orbit: orbitLevel)
                if reach > 0, combatTime >= nextBladeArcAt,
                   let arcIndex = enemies.indices
                    .filter({ $0 != enemyIndex && enemies[$0].health > 0 &&
                        combatTime >= enemies[$0].activeAt && !enemies[$0].worldTwoBurrowed &&
                        distance(enemies[$0].node.position, enemy.node.position) <= reach })
                    .min(by: { distance(enemies[$0].node.position, enemy.node.position) <
                                distance(enemies[$1].node.position, enemy.node.position) }) {
                    nextBladeArcAt = combatTime + AbilitySynergies.bladeArcCooldown
                    let discharge = AbilitySynergies.bladeArcDamage(
                        chain: chainLevel, orbit: orbitLevel)
                    let arcPosition = enemies[arcIndex].node.position
                    CombatVisuals.chainArc(in: arena, from: enemy.node.position,
                                           to: arcPosition, rank: chainLevel)
                    enemies[arcIndex].health -= discharge
                    impact(at: arcPosition, color: .systemCyan,
                           destroyed: enemies[arcIndex].health <= 0)
                    EnemyCombatFeedback.hit(enemies[arcIndex].node,
                                            from: enemy.node.position)
                    updateEnemyHealthBar(at: arcIndex)
                }
            }
        }
        removeDefeatedEnemies()
        updateHUD()
    }

    private func applyFrost(to index: Int) {
        guard frostLevel > 0, enemies.indices.contains(index),
              enemies[index].health > 0, enemies[index].node !== bossNode else {
            return
        }
        let foe = enemies[index]
        let key = ObjectIdentifier(foe.node)
        chilledUntil[key] = combatTime + FrostRoundsRules.duration(rank: frostLevel)
        let indicator: SKShapeNode
        if let old = foe.node.childNode(withName: "frostIndicator") as? SKShapeNode {
            indicator = old
        } else {
            indicator = SKShapeNode(circleOfRadius: foe.radius + 5)
            indicator.name = "frostIndicator"
            indicator.fillColor = .systemCyan.withAlphaComponent(0.12)
            indicator.strokeColor = SKColor(red: 0.60, green: 0.92,
                                            blue: 1.00, alpha: 0.94)
            indicator.lineWidth = 2.2
            indicator.glowWidth = 2.5
            indicator.zPosition = 4
            foe.node.addChild(indicator)
        }
        indicator.alpha = 1
        impact(at: foe.node.position, color: .systemCyan, destroyed: false)
    }

    private func shoot(at point: CGPoint, selectedIndex index: Int) {
        guard combatTime - lastShot >= 0.42 / Double(fireRate + permanentRateBonus) else { return }
        guard enemies.indices.contains(index), enemies[index].health > 0,
              combatTime >= enemies[index].activeAt, !enemies[index].worldTwoBurrowed,
              distance(enemies[index].node.position, point) < 45 else { return }
        lastShot = combatTime
        pilotLastVisualShot = pilotAnimationTime
        let target = enemies[index].node.position
        let shotAngle = atan2(target.y - pilot.position.y, target.x - pilot.position.x)
        pilotShotHeading = shotAngle
        if !pilotTraveling {
            pilotAimHeading = shotAngle
        }
        if abs(target.x - pilot.position.x) > 10 {
            pilotFacing = target.x < pilot.position.x ? -1 : 1
        }
        pilotGun.zRotation = shotAngle - .pi / 2
        if let art = pilot.childNode(withName: "pilotArt") as? SKSpriteNode {
            WorldOneEnemyAnimation.attack(on: art,towardX: target.x-pilot.position.x)
        }
        CombatVisuals.rifleTracer(in: arena, origin: pilot.position,
                                 target: target, incendiary: incendiaryLevel > 0,
                                 explosive: explosiveLevel > 0)
        if explosiveLevel > 0 {
            CombatVisuals.explosiveBurst(in: arena, at: target,
                                         rank: explosiveLevel,
                                         burning: incendiaryLevel > 0)
        }
        let baseBulletDamage = damage + permanentDamageBonus + gearWeaponBonus + commanderDamageBonus
        let foe = enemies[index]
        let coreExposed = foe.worldTwoCharacter == "warforge" && foe.worldTwoPhase == 3 &&
            foe.shotTarget == nil && combatTime < foe.nextAttack
        let totalBulletDamage = baseBulletDamage + (coreExposed ? max(1, baseBulletDamage / 3) : 0)
        // Elemental hits must read differently from ordinary kinetic shots.
        let hitColor: SKColor = explosiveLevel > 0 ? .systemOrange :
            (incendiaryLevel > 0 ? .systemRed :
             (chainLevel > 0 ? .systemCyan : .systemYellow))
        impact(at: target, color: hitColor,
               destroyed: enemies[index].health <= totalBulletDamage)
        enemies[index].health -= totalBulletDamage
        EnemyCombatFeedback.hit(enemies[index].node, from: pilot.position)
        if incendiaryLevel > 0 {
            burns[ObjectIdentifier(enemies[index].node)] = (damage: incendiaryLevel + permanentReactorBonus + gearReactorBonus + permanent.rank("incendiary"), until: combatTime + AbilitySynergies.burnDuration(
                incendiary: incendiaryLevel, explosive: explosiveLevel),
                nextTick: combatTime + 0.5)
            CombatVisuals.markBurning(enemies[index].node, radius: enemies[index].radius)
        }
        if frostLevel > 0 { applyFrost(to: index) }
        if explosiveLevel > 0 {
            for other in enemies.indices where other != index && combatTime >= enemies[other].activeAt && !enemies[other].worldTwoBurrowed && distance(enemies[other].node.position, target) < CGFloat(35 + explosiveLevel * 15 + permanent.rank("explosive") * 5) {
                let alreadyBurning = (burns[ObjectIdentifier(enemies[other].node)]?.until ?? 0) > combatTime
                let thermiteBonus = AbilitySynergies.thermiteBonus(
                    explosive: explosiveLevel, incendiary: incendiaryLevel,
                    burning: alreadyBurning)
                enemies[other].health -= max(1, damage * explosiveLevel / 3 +
                    permanent.rank("explosive") + gearReactorBonus) + thermiteBonus
                if incendiaryLevel > 0 {
                    burns[ObjectIdentifier(enemies[other].node)] = (damage: incendiaryLevel, until: combatTime + AbilitySynergies.burnDuration(
                incendiary: incendiaryLevel, explosive: explosiveLevel),
                nextTick: combatTime + 0.5)
                    CombatVisuals.markBurning(enemies[other].node,
                                               radius: enemies[other].radius)
                }
                impact(at: enemies[other].node.position, color: .systemOrange,
                       destroyed: enemies[other].health <= 0)
                EnemyCombatFeedback.hit(enemies[other].node, from: target)
                updateEnemyHealthBar(at: other)
            }
        }
        let fraction = CGFloat(max(0, enemies[index].health)) / CGFloat(enemies[index].maxHealth)
        enemies[index].healthBar.xScale = max(0.001, fraction)
        enemies[index].healthBar.fillColor = fraction > 0.5 ? .systemGreen : (fraction > 0.25 ? .systemYellow : .systemRed)
        if chainLevel > 0 {
            chainAttack(from: target, excluding: enemies[index].node)
        }
        removeDefeatedEnemies()
        updateHUD()
    }

    private func chainAttack(from origin: CGPoint, excluding initialNode: SKShapeNode) {
        var previous = origin
        var visited: Set<ObjectIdentifier> = [ObjectIdentifier(initialNode)]
        for _ in 0..<min(chainLevel + permanentSystemsBonus + permanent.rank("chain") / 2, 6) {
            guard let targetIndex = enemies.indices
                .filter({ !visited.contains(ObjectIdentifier(enemies[$0].node)) && combatTime >= enemies[$0].activeAt && !enemies[$0].worldTwoBurrowed && distance(enemies[$0].node.position, previous) <=
                    AbilitySynergies.chainReach(chain: chainLevel,
                                                incendiary: incendiaryLevel) })
                .min(by: { distance(enemies[$0].node.position, previous) < distance(enemies[$1].node.position, previous) }) else { break }
            let enemy = enemies[targetIndex]
            let endpoint = enemy.node.position
            CombatVisuals.chainArc(in: arena, from: previous,
                                   to: endpoint, rank: chainLevel)
            let conductiveBonus = AbilitySynergies.conductiveBonus(
                chain: chainLevel, incendiary: incendiaryLevel,
                burning: (burns[ObjectIdentifier(enemy.node)]?.until ?? 0) > combatTime)
            let chainDamage = max(1, damage / 2 + permanent.rank("chain") +
                gearReactorBonus) + conductiveBonus
            impact(at: endpoint, color: .systemCyan, destroyed: enemy.health <= chainDamage)
            enemies[targetIndex].health -= chainDamage
            EnemyCombatFeedback.hit(enemies[targetIndex].node, from: previous)
            if incendiaryLevel > 0 {
                burns[ObjectIdentifier(enemy.node)] = (damage: incendiaryLevel, until: combatTime + AbilitySynergies.burnDuration(
                incendiary: incendiaryLevel, explosive: explosiveLevel),
                nextTick: combatTime + 0.5)
                CombatVisuals.markBurning(enemy.node, radius: enemy.radius)
            }
            let fraction = CGFloat(max(0, enemies[targetIndex].health)) / CGFloat(enemies[targetIndex].maxHealth)
            enemies[targetIndex].healthBar.xScale = max(0.001, fraction)
            enemies[targetIndex].healthBar.fillColor = fraction > 0.5 ? .systemGreen : (fraction > 0.25 ? .systemYellow : .systemRed)
            visited.insert(ObjectIdentifier(enemy.node))
            previous = endpoint
        }
    }

    private func updateFrontierGuardianPhase() {
        guard worldMapIndex == 0, wave == worldWaveCount, !roomCleared,
              let bossNode,
              let index = enemies.firstIndex(where: { $0.node === bossNode }) else { return }
        let threshold = FrontierGuardianRules.armorBreakHealth(
            maxHealth: enemies[index].maxHealth)
        if FrontierGuardianRules.shouldBreakArmor(
            health: enemies[index].health, maxHealth: enemies[index].maxHealth,
            alreadyBroken: guardianArmorBroken) {
            guardianArmorBroken = true
            // One bounded reinforcement wave at the phase transition.
            // These are ordinary enemies, never duplicate boss entities.
            if !guardianSupportDeployed && !isCaptureMode {
                guardianSupportDeployed = true
                for role in [0, 2, 0] {
                    spawnEnemy(artReviewType: role)
                }
            }
            guardianTransitionUntil = combatTime + FrontierGuardianRules.transitionSeconds
            enemies[index].health = threshold
            BossArtwork.enrage(bossNode)
            let alert = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            alert.name = "guardianCoreAwakened"
            alert.text = "CORE EXPOSED"
            alert.fontColor = .systemYellow
            alert.fontSize = 16
            alert.position.y = 86
            alert.zPosition = 17
            bossNode.addChild(alert)
            alert.run(.sequence([
                .wait(forDuration: 1.8),
                .fadeOut(withDuration: 0.30),
                .removeFromParent()
            ]))
            // Break open two clearly warned, independent impact zones.
            // Neither marker chases the player after the positions lock.
            let primary = pilot.position
            let secondary = FrontierGuardianRules.flankTarget(
                pilot: primary, bounds: roomBounds)
            launchLob(from: bossNode.position, target: primary)
            launchLob(from: bossNode.position, target: secondary)
        }
        // Even a heavily upgraded weapon cannot skip the first phase-two
        // impact. The short safeguard uses the existing paused combat clock,
        // and ends without creating another hidden boss-health pool.
        if guardianArmorBroken && combatTime < guardianTransitionUntil {
            enemies[index].health = max(threshold, enemies[index].health)
        }
        updateEnemyHealthBar(at: index)
    }

    private func updateScrapyardWardenPhase() {
        guard worldMapIndex == WorldCatalog.ironIndex, wave == worldWaveCount,
              !scrapyardWardenEnraged, !roomCleared,
              let bossNode,
              let enemy = enemies.first(where: { $0.node === bossNode }),
              enemy.worldTwoCharacter != "warforge", enemy.health > 0, enemy.health * 2 <= enemy.maxHealth else { return }
        scrapyardWardenEnraged = true
        // The overdrive phase is authoritative for both the visual warning
        // and the faster volley cadence. Avoid a silent speed-up before the
        // player has received the phase-change cue.
        BossArtwork.enrage(bossNode)
        let alert = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        alert.name = "scrapyardOverdriveWarning"
        alert.text = "OVERDRIVE"
        alert.fontSize = 15
        alert.fontColor = .systemOrange
        alert.position.y = 98
        alert.zPosition = 16
        bossNode.addChild(alert)
        alert.run(.sequence([
            .wait(forDuration: 1.7),
            .fadeOut(withDuration: 0.3),
            .removeFromParent()
        ]))
    }

    private func removeDefeatedEnemies() {
        updateFrontierGuardianPhase()
        updateScrapyardWardenPhase()
        if let index = enemies.firstIndex(where: { $0.worldTwoCharacter == "warforge" }),
           enemies[index].worldTwoPhase < 3 {
            // Heavy hits may cross a threshold, but cannot erase the next
            // phase entirely. The next attack uses the new phase's pattern.
            let lowest = enemies[index].worldTwoPhase == 1 ? enemies[index].maxHealth / 3 + 1 : 1
            if enemies[index].health < lowest {
                enemies[index].health = lowest
                updateEnemyHealthBar(at: index)
            }
        }
        var defeatedCount = 0
        var paidXPTotal = 0
        for index in enemies.indices.reversed() where enemies[index].health <= 0 {
            defeatedCount += 1
            playtestEnemiesDefeated += 1
            streak += 1
            awardRoomCoins(enemies[index].reward)
            bankSalvage(PersistentProgression.enemyReward(
                isHeavy: enemies[index].behavior >= 3,
                isBoss: enemies[index].node === bossNode))
            let xpAmount = CampaignPacing.killXP(
                type: enemies[index].behavior, isBoss: enemies[index].node === bossNode)
            // XP belongs to the kill immediately; it must not wait for a pickup or room clear.
            let paidXP = awardRoomXP(xpAmount)
            paidXPTotal += paidXP
            burns.removeValue(forKey: ObjectIdentifier(enemies[index].node))
            chilledUntil.removeValue(forKey: ObjectIdentifier(enemies[index].node))
            lastOrbitalHit.removeValue(forKey: ObjectIdentifier(enemies[index].node))
            enemyAcidDamageAt.removeValue(forKey: ObjectIdentifier(enemies[index].node))
            let defeatedBoss = enemies[index].node === bossNode
            if defeatedBoss {
                bossNode = nil
                if qaStationaryRun || qaMovingRun {
                    print("[PHASE4 BOSS] defeated room=\(wave)")
                    fflush(stdout)
                }
            }
            EnemyCombatFeedback.defeat(in: arena, enemy: enemies[index].node,
                                       radius: enemies[index].radius,
                                       role: enemies[index].behavior,
                                       isBoss: defeatedBoss)
            if let source = enemies[index].node.childNode(withName: "enemyArt") as? SKSpriteNode {
                let showsDefeat = WorldOneEnemyAnimation.defeatCopy(of: source,
                    at: enemies[index].node.position, in: arena,
                    depth: enemies[index].node.zPosition + 0.1)
                if defeatedBoss, showsDefeat, let character = enemies[index].worldTwoCharacter,
                   let defeat = FrontierFactionArt.manifests[character]?.states["defeat"] {
                    clearHostileAttacks()
                    factionBossDefeatUntil = combatTime + defeat.duration
                }
            }
            enemies[index].node.removeFromParent()
            enemies.remove(at: index)
        }
        // Save all kill rewards together to align permanent Salvage
        // with the replay-safe XP and coin credits.
        if paidXPTotal > 0 {
            // One accumulating toast per kill burst keeps XP feedback out
            // of enemy silhouettes. Rewards above are still paid per kill.
            let existing = arena.childNode(withName: "combatXPSummary") as? SKLabelNode
            let toast = existing ?? SKLabelNode(fontNamed: "AvenirNext-DemiBold")
            let total = (toast.userData?["amount"] as? Int ?? 0) + paidXPTotal
            toast.userData = NSMutableDictionary(dictionary: ["amount": total])
            toast.name = "combatXPSummary"
            toast.text = "+\(total) XP"
            toast.fontSize = 11
            toast.fontColor = .systemCyan
            toast.position = CGPoint(x: pilot.position.x, y: pilot.position.y + 57)
            toast.zPosition = 14
            toast.alpha = 1
            toast.removeAction(forKey: "xpToast")
            if existing == nil { arena.addChild(toast) }
            toast.run(.sequence([
                .wait(forDuration: 0.25),
                .group([.moveBy(x: 0, y: 12, duration: 0.35),
                        .fadeOut(withDuration: 0.35)]),
                .removeFromParent()
            ]), withKey: "xpToast")
        }
        if defeatedCount > 0 { saveRunRecovery() }
        // Pause for a level-up as soon as the earned XP crosses a threshold,
        // even when other enemies remain in the current room.
        if (phase == .playing || extractionCombatActive) &&
           progress.pendingChoices > 0 {
            let destination: Phase = extractionCombatActive ? .gate : .playing
            updateHUD()
            _ = presentPendingLevelUp(returningTo: destination)
        }
    }

    private func updateEnemyHealthBar(at index: Int) {
        let fraction = CGFloat(max(0, enemies[index].health)) / CGFloat(enemies[index].maxHealth)
        enemies[index].healthBar.xScale = max(0.001, fraction)
        enemies[index].healthBar.fillColor = fraction > 0.5 ? .systemGreen : (fraction > 0.25 ? .systemYellow : .systemRed)
    }

    private func applyBurns() {
        for index in enemies.indices {
            let key = ObjectIdentifier(enemies[index].node)
            guard var burn = burns[key] else { continue }
            if combatTime >= burn.until {
                burns.removeValue(forKey: key)
                enemies[index].node.childNode(withName: "burnIndicator")?.removeFromParent()
                continue
            }
            if combatTime >= burn.nextTick {
                enemies[index].health -= burn.damage
                burn.nextTick = combatTime + 0.5
                burns[key] = burn
                impact(at: enemies[index].node.position, color: .systemOrange,
                       destroyed: enemies[index].health <= 0)
                EnemyCombatFeedback.hit(enemies[index].node, from: pilot.position)
                updateEnemyHealthBar(at: index)
            }
        }
        removeDefeatedEnemies()
        updateHUD()
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private var repairCost: Int { CampaignPacing.healingCost(room: wave) }

    private func collectXP(collectAll: Bool = false) {
        for index in xpDrops.indices.reversed() {
            let drop = xpDrops[index]
            let distance = hypot(drop.node.position.x - pilot.position.x, drop.node.position.y - pilot.position.y)
            if collectAll || distance < 38 {
                awardRoomXP(drop.amount)
                drop.node.removeFromParent()
                xpDrops.remove(at: index)
            } else if distance < 100 {
                let fraction: CGFloat = 0.12
                drop.node.position.x += (pilot.position.x - drop.node.position.x) * fraction
                drop.node.position.y += (pilot.position.y - drop.node.position.y) * fraction
            }
        }
    }

    private func completeWave() {
        guard !roomCleared, combatTime >= factionBossDefeatUntil else { return }
        roomCleared = true
        if qaStationaryRun || qaMovingRun {
            qaRecordState("clear")
            print("[PHASE4 ROOM] cleared=\(wave) encounter=\(activeEncounter) hp=\(health) level=\(progress.level) integrity=\(defenseIntegrity)")
            fflush(stdout)
        }
        if activeEncounter == .survival {
            survivalSpawnPhaseFinished = true
        }
        clearHostileAttacks()
        let completionSalvage = activeEncounter == .equipmentDefense
            ? EquipmentDefenseRules.completionSalvage(room: wave, integrity: defenseIntegrity,
                                                       finalRoom: worldWaveCount)
            : PersistentProgression.roomReward(room: wave, finalRoom: worldWaveCount)
        bankSalvage(completionSalvage)
        if activeEncounter == .equipmentDefense {
            markDefenseDeviceResolved()
            // Timer completion, never enemy elimination. Remove remaining foes
            // without awarding XP, coins or Salvage for unearned kills.
            for enemy in enemies { enemy.node.removeFromParent() }
            enemies.removeAll()
            for drop in xpDrops { drop.node.removeFromParent() }
            xpDrops.removeAll()
        }
        if activeEncounter != .survival {
            awardRoomCoins(CampaignPacing.clearCoins(room: wave))
            collectXP(collectAll: true)
            awardRoomXP(CampaignPacing.clearXP(room: wave))
        }
        // Survival grants normal kill rewards, never timed-exit XP or coins.
        let destination: Phase = wave == worldWaveCount ? .worldComplete : .gate
        if !isCaptureMode && progress.claimMastery(room: wave, finalRoom: worldWaveCount) {
            _ = playerMastery.awardClearedRoom(wave, finalRoom: worldWaveCount)
        }
        saveRunRecovery()
        if presentPendingLevelUp(returningTo: destination) { return }
        if destination == .worldComplete { completeWorld() } else { showZoneGate() }
    }

    @discardableResult
    private func presentPendingLevelUp(returningTo destination: Phase) -> Bool {
        guard health > 0, progress.pendingChoices > 0,
              combatTime >= factionBossDefeatUntil else { return false }
        levelUpReturnPhase = destination
        showLevelUp()
        return true
    }

    private func showLevelUp() {
        phase = .levelUp
        arena.isPaused = true
        lockMenuBriefly()
        clearOverlay()
        // Reserve separate rows for tactical slots and the resume hint.
        // The old footer crossed the circles at y=-220 on real devices.
        overlayBackdrop.path = CGPath(roundedRect: CGRect(
            x: -min(size.width - 28, 390) / 2, y: -310,
            width: min(size.width - 28, 390), height: 510),
            cornerWidth: 18, cornerHeight: 18, transform: nil)
        let lowerSpace = overlay.position.y - max(16, view?.safeAreaInsets.bottom ?? 0) - 12
        overlay.setScale(min(1, max(0.65, lowerSpace / 310)))
        let choiceLevel = progress.level - progress.pendingChoices + 1
        overlayText("LEVEL \(choiceLevel)!", y: 164, fontSize: 28)
        overlayText("CHOOSE YOUR NEXT ADVANTAGE", y: 132, fontSize: 13)
        // Each filled circle represents an equipped tactical ability, not a
        // stat upgrade. A third slot appears only when mastery permits it.
        let slotIcons = ["chain": "ARC", "explosive": "AOE",
                         "incendiary": "HOT", "orbit": "ORB", "frost": "ICE"]
        let slots = max(2, playerMastery.capacity)
        let slotCaption = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
        slotCaption.name = "tacticalSlotsCaption"
        slotCaption.text = "TACTICAL SLOTS"
        slotCaption.fontSize = 9
        slotCaption.fontColor = SKColor(white: 0.83, alpha: 1)
        slotCaption.position = CGPoint(x: 0, y: -233)
        overlay.addChild(slotCaption)
        for index in 0..<slots {
            let circle = SKShapeNode(circleOfRadius: 16)
            circle.name = "tacticalSlot\(index)"
            circle.position = CGPoint(
                x: CGFloat(index) * 43 - CGFloat(slots - 1) * 21.5,
                y: -265)
            circle.fillColor = index < lockedLoadout.selected.count
                ? SKColor(red: 0.12, green: 0.42, blue: 0.61, alpha: 0.95)
                : SKColor(red: 0.10, green: 0.14, blue: 0.20, alpha: 0.85)
            circle.strokeColor = index < lockedLoadout.selected.count
                ? .systemCyan : SKColor(white: 0.65, alpha: 0.8)
            circle.lineWidth = 2
            let icon = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            icon.fontSize = 9
            icon.fontColor = .white
            icon.verticalAlignmentMode = .center
            icon.text = index < lockedLoadout.selected.count
                ? (slotIcons[lockedLoadout.selected[index]] ?? "●") : "+"
            circle.addChild(icon)
            overlay.addChild(circle)
        }
        // Always offer at least three meaningful *stat* choices even
        // when all tactical ranks and rate/mobility caps are reached.
        var pool = TacticalDraftRules.baseStatChoices
        if fireRate < 5 { pool.append("rate") }
        if mobilityRank < 5 { pool.append("mobility") }
        let tacticalOptions = lockedLoadout.availableTacticalUpgrades(
            chain: chainLevel, explosive: explosiveLevel,
            incendiary: incendiaryLevel, orbit: orbitLevel,
            frost: frostLevel, capacity: playerMastery.capacity)
        pool += tacticalOptions
        let orbitEvolutionAvailable = TacticalDraftRules.evolutionChoices(
            for: lockedLoadout, ranks: ["orbit": orbitLevel],
            masteryLevel: playerMastery.level, world: worldMapIndex + 1,
            synergyRanks: ["orbit": min(chainLevel, orbitLevel)],
            alreadyEvolved: energyWheelEvolved ? Set(["orbit"]) : Set<String>()
        ).contains("orbit")
        if orbitEvolutionAvailable { pool.append("evolveOrbit") }
        if health < maximumHealth { pool.append("heal") }
        // Three weighted nonduplicate cards. Rare/Epic traits are never
        // guaranteed; stat picks remain useful when waiting for a trait.
        var choices: [String] = []
        var available = pool
        while choices.count < 3 && !available.isEmpty {
            guard let next = TacticalDraftRules.pick(
                from: available, roll: Int.random(in: 0..<100_000, using: &upgradeRandom)) else { break }
            choices.append(next)
            available.removeAll { $0 == next }
        }
        levelChoices = choices.shuffled(using: &upgradeRandom)
        qaReplay?.record("offer room=\(wave) level=\(progress.level) cards=\(levelChoices.joined(separator: ",")) rng=\(upgradeRandom.draws)")
        // Module-style choices use role colors rather than highlighting the
        // first random choice. No rarity tiers are implied by these accents.
        // Tappable rectangles match the full illustrated card exactly.
        for (index, choice) in levelChoices.enumerated() {
            let label: String
            let detail: String
            let category: String
            let tint: SKColor
            switch choice {
            case "damage":
                label = "DAMAGE \(damage) → \(damage + 1)"
                detail = "Stronger weapon hits"
                category = "WEAPON"
                tint = SKColor(red: 1, green: 0.67, blue: 0.29, alpha: 1)
            case "rate":
                label = "FIRE RATE \(fireRate) → \(fireRate + 1)"
                detail = "Shoot more often"
                category = "WEAPON"
                tint = SKColor(red: 1, green: 0.67, blue: 0.29, alpha: 1)
            case "mobility":
                label = "MOBILITY \(mobilityRank) → \(mobilityRank + 1)"
                detail = "Speed \(144 + branchLevel(3) * 3 + mobilityRank * 6) → \(150 + branchLevel(3) * 3 + mobilityRank * 6) pts/s"
                category = "MOVEMENT"
                tint = SKColor(red: 0.36, green: 0.83, blue: 0.87, alpha: 1)
            case "supplies":
                label = "SUPPLY CACHE +40 COINS"
                detail = "Bank coins for repairs during this run"
                category = "SUPPLIES"
                tint = SKColor(red: 0.81, green: 0.74, blue: 0.38, alpha: 1)
            case "chain":
                label = "EPIC • CHAIN LIGHTNING  LV \(chainLevel + 1)"
                detail = AbilitySynergies.preview(
                    ability: "chain", chain: chainLevel,
                    explosive: explosiveLevel, incendiary: incendiaryLevel,
                    orbit: orbitLevel) ?? "Hits additional nearby enemies"
                category = "TACTICAL"
                tint = SKColor(red: 0.51, green: 0.74, blue: 1, alpha: 1)
            case "explosive":
                label = "RARE • EXPLOSIVE ROUNDS  LV \(explosiveLevel + 1)"
                detail = AbilitySynergies.preview(
                    ability: "explosive", chain: chainLevel,
                    explosive: explosiveLevel, incendiary: incendiaryLevel,
                    orbit: orbitLevel) ?? "Weapon hits splash nearby enemies"
                category = "ORDNANCE"
                tint = SKColor(red: 1, green: 0.57, blue: 0.38, alpha: 1)
            case "incendiary":
                label = "COMMON • INCENDIARY  LV \(incendiaryLevel + 1)"
                detail = AbilitySynergies.preview(
                    ability: "incendiary", chain: chainLevel,
                    explosive: explosiveLevel, incendiary: incendiaryLevel,
                    orbit: orbitLevel) ?? "Weapon hits inflict lasting burn damage"
                category = "ORDNANCE"
                tint = SKColor(red: 1, green: 0.57, blue: 0.38, alpha: 1)
            case "frost":
                label = "COMMON • FROST ROUNDS  LV \(frostLevel + 1)"
                detail = "Chill targets to slow their approach"
                category = "CONTROL"
                tint = SKColor(red: 0.46, green: 0.84, blue: 1, alpha: 1)
            case "evolveOrbit":
                label = "LEGENDARY • ENERGY WHEEL"
                detail = "Evolve orbiting spheres into a continuous ring"
                category = "EVOLUTION"
                tint = SKColor(red: 0.40, green: 0.94, blue: 1, alpha: 1)
            case "orbit":
                label = "RARE • ENERGY ORBIT  LV \(orbitLevel + 1)"
                detail = AbilitySynergies.preview(
                    ability: "orbit", chain: chainLevel,
                    explosive: explosiveLevel, incendiary: incendiaryLevel,
                    orbit: orbitLevel) ?? "Wide energy orbs strike nearby foes"
                category = "TACTICAL"
                tint = SKColor(red: 0.63, green: 0.70, blue: 1, alpha: 1)
            case "heal":
                label = "RECOVER 40 HP"
                detail = "HP \(health) → \(min(maximumHealth, health + 40)) / \(maximumHealth)"
                category = "DEFENSE"
                tint = SKColor(red: 0.41, green: 0.89, blue: 0.61, alpha: 1)
            default:
                label = "ARMOR +20 MAX HP"
                detail = "Max HP \(maximumHealth) → \(maximumHealth + 20) • heal 20"
                category = "DEFENSE"
                tint = SKColor(red: 0.41, green: 0.89, blue: 0.61, alpha: 1)
            }
            let cardWidth = min(size.width - 52, 342)
            let cardCenterY = CGFloat(60 - index * 112)
            let frame = CGRect(x: -cardWidth / 2, y: cardCenterY - 52,
                               width: cardWidth, height: 104)
            let rimTint: SKColor
            let rarityName: String
            switch TacticalDraftRules.rarity(for: choice) {
            case .common:
                rimTint = SKColor(white: 0.78, alpha: 1); rarityName = "COMMON"
            case .rare:
                rimTint = SKColor(red: 0.32, green: 0.62, blue: 1, alpha: 1); rarityName = "RARE"
            case .epic:
                rimTint = SKColor(red: 0.73, green: 0.44, blue: 1, alpha: 1); rarityName = "EPIC"
            case .legendary:
                rimTint = SKColor(red: 1, green: 0.74, blue: 0.25, alpha: 1); rarityName = "LEGENDARY"
            case nil: rimTint = tint; rarityName = "UPGRADE"
            }
            // A darkened reward stage prevents scenery from competing with choices.
            if index == 0 {
                let rewardScrim = SKShapeNode(rect: CGRect(
                    x: -size.width / 2, y: -size.height / 2,
                    width: size.width, height: size.height))
                rewardScrim.name = "rewardStageScrim"
                rewardScrim.fillColor = SKColor(red: 0.012, green: 0.025, blue: 0.06, alpha: 0.38)
                rewardScrim.strokeColor = .clear
                rewardScrim.zPosition = -0.5
                overlay.addChild(rewardScrim)
            }
            let root = SKNode()
            root.name = "upgradeModuleCard"
            root.position.y = cardCenterY
            root.userData = NSMutableDictionary()
            root.userData?["settledY"] = NSNumber(value: Double(cardCenterY))
            root.userData?["choice"] = choice
            root.zPosition = 1
            overlay.addChild(root)
            let shadow = SKShapeNode(rect: CGRect(x: -cardWidth / 2, y: -56,
                width: cardWidth, height: 104), cornerRadius: 14)
            shadow.fillColor = .black.withAlphaComponent(0.4)
            shadow.strokeColor = .clear
            root.addChild(shadow)
            let card = SKShapeNode(rect: CGRect(x: -cardWidth / 2, y: -52,
                width: cardWidth, height: 104), cornerRadius: 14)
            card.fillColor = SKColor(red: 0.055, green: 0.085, blue: 0.14, alpha: 1)
            card.strokeColor = .clear
            let accent = SKShapeNode(rectOf: CGSize(width: 3, height: 72), cornerRadius: 1.5)
            accent.fillColor = rimTint
            accent.strokeColor = .clear
            accent.position = CGPoint(x: cardWidth/2 - 5, y: 0)
            card.addChild(accent)
            root.addChild(card)
            let light = SKSpriteNode(texture: ProductionPresentation.glow(rimTint.withAlphaComponent(0.24)))
            light.size = CGSize(width: 115, height: 82)
            light.position.x = -cardWidth / 2 + 58
            root.addChild(light)
            let icon = SKSpriteNode(texture: ProductionPresentation.abilityArtwork(choice, tint: tint))
            icon.size = CGSize(width: 72, height: 72)
            icon.position = .zero
            icon.zPosition = 2
            let artworkWindow = SKCropNode()
            artworkWindow.name = "abilityArtworkWindow"
            artworkWindow.position = CGPoint(x: -cardWidth / 2 + 40, y: 0)
            let mask = SKShapeNode(rectOf: CGSize(width: 96, height: 96), cornerRadius: 12)
            mask.fillColor = .white
            mask.strokeColor = .clear
            artworkWindow.maskNode = mask
            root.addChild(artworkWindow)
            let reel = SKNode()
            reel.name = "abilityArtworkReel"
            artworkWindow.addChild(reel)
            reel.addChild(icon)
            // Repeat the actual reward, never fake a higher-rarity near miss.
            if !UIAccessibility.isReduceMotionEnabled {
                let echo = SKSpriteNode(texture: icon.texture)
                echo.name = "reelEcho"
                echo.size = icon.size
                echo.position.y = -90
                reel.addChild(echo)
                reel.position.y = 180
                let scroll = SKAction.moveTo(y: 0, duration: 0.70 + Double(index) * 0.14)
                scroll.timingMode = .easeOut
                reel.run(scroll, withKey: "artworkScroll")
            }
            let textLeft = -cardWidth / 2 + 82
            let textWidth = cardWidth - 98
            let rarity = SKLabelNode(fontNamed: "AvenirNext-Bold")
            let acquisition = AbilityLoadout.catalog.contains(choice)
                ? (lockedLoadout.contains(choice) ? "RANK UP" : "NEW SKILL") : category
            rarity.text = "\(rarityName)  ·  \(acquisition)"
            rarity.fontSize = 10
            rarity.fontColor = rimTint
            rarity.horizontalAlignmentMode = .left
            rarity.position = CGPoint(x: textLeft, y: 34)
            root.addChild(rarity)
            let titleLabel = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            titleLabel.text = (label.components(separatedBy: " • ").last ?? label)
                .replacingOccurrences(of: "  LV ", with: "  +")
            titleLabel.fontSize = 14
            titleLabel.numberOfLines = 2
            titleLabel.lineBreakMode = .byWordWrapping
            titleLabel.preferredMaxLayoutWidth = textWidth
            titleLabel.verticalAlignmentMode = .top
            titleLabel.fontColor = .white
            titleLabel.horizontalAlignmentMode = .left
            titleLabel.position = CGPoint(x: textLeft, y: 28)
            root.addChild(titleLabel)
            let detailLabel = SKLabelNode(fontNamed: "AvenirNext-Medium")
            detailLabel.text = detail
            detailLabel.fontSize = 11
            detailLabel.fontColor = SKColor(white: 0.83, alpha: 1)
            detailLabel.horizontalAlignmentMode = .left
            detailLabel.verticalAlignmentMode = .top
            detailLabel.numberOfLines = 2
            detailLabel.preferredMaxLayoutWidth = textWidth
            detailLabel.position = CGPoint(x: textLeft, y: -12)
            root.addChild(detailLabel)
            let ranks = ["chain": chainLevel, "explosive": explosiveLevel,
                         "incendiary": incendiaryLevel, "orbit": orbitLevel, "frost": frostLevel]
            let context = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
            if let rank = ranks[choice] {
                context.text = "RANK \(rank + 1)/3  ·  " +
                    (lockedLoadout.contains(choice) ? "SLOT KEPT" : "USES 1 SLOT")
            } else if choice == "evolveOrbit" {
                context.text = "EVOLUTION READY  ·  SLOT KEPT"
            } else {
                context.text = "INSTANT  ·  NO SLOT USED"
            }
            context.fontSize = 9.5
            context.fontColor = rimTint
            context.horizontalAlignmentMode = .left
            context.verticalAlignmentMode = .center
            context.position = CGPoint(x: textLeft, y: -46)
            root.addChild(context)
            #if targetEnvironment(simulator)
            precondition(titleLabel.frame.width <= textWidth + 1 &&
                         !titleLabel.frame.intersects(detailLabel.frame) &&
                         !detailLabel.frame.intersects(context.frame),
                         "Ability card text must fit without title/detail/context collisions")
            #endif
            // A short reveal happens outside the paused arena. The draw is
            // already fixed; skipping never rerolls or consumes a choice.
            if !UIAccessibility.isReduceMotionEnabled {
                root.alpha = 0
                root.position.y = cardCenterY - 18
                let rise = SKAction.moveTo(y: cardCenterY, duration: 0.32)
                rise.timingMode = .easeOut
                root.run(.sequence([.wait(forDuration: 0.25 + Double(index) * 0.26),
                    .group([.fadeIn(withDuration: 0.24), rise])]), withKey: "cardReveal")
            }
            overlayButtons[choice] = frame
        }
        abilityRevealActive = qaReplay != nil || !UIAccessibility.isReduceMotionEnabled
        if abilityRevealActive {
            if qaReplay != nil {
                qaRevealUntil = clock + 1.35
            } else {
                overlay.run(.sequence([.wait(forDuration: 1.35), .run { [weak self] in
                    self?.finishAbilityReveal()
                }]), withKey: "abilityRevealCompletion")
            }
        }
        overlayText(abilityRevealActive ? "TAP TO REVEAL ALL" : "COMBAT PAUSED  •  SELECT TO RESUME", y: -298,
                    fontSize: 11, name: "levelUpFooter")
        #if targetEnvironment(simulator)
        if let footer = overlay.childNode(withName: "levelUpFooter") {
            for index in 0..<slots {
                if let slot = overlay.childNode(withName: "tacticalSlot\(index)") {
                    precondition(!slot.calculateAccumulatedFrame().intersects(footer.frame),
                                 "Tactical slots must not overlap the level-up footer")
                }
            }
        }
        #endif
        updateHUD()
        #if targetEnvironment(simulator)
        precondition(zoneBanner.isHidden && controlsHint.isHidden,
                     "Combat banners and movement hints must not obscure reward card title/footer")
        #endif
    }

    // Both profiles accept earned upgrades. Stationary means no movement
    // during active rooms; exit transit is separate from the combat metric.
    private func updateQAMenus() {
        guard qaStationaryRun || qaMovingRun else { return }
        if phase == .playing { qaExitWaypoints.removeAll() }
        guard clock >= qaNextMenuActionAt else { return }
        if phase == .levelUp {
            if qaReplay != nil && abilityRevealActive && clock >= qaRevealUntil { finishAbilityReveal() }
            guard !abilityRevealActive else { return }
            let priorities = health <= maximumHealth - 40
                ? ["heal", "damage", "rate", "orbit", "chain", "explosive", "incendiary", "frost", "armor", "mobility", "supplies"]
                : ["damage", "rate", "orbit", "chain", "explosive", "incendiary", "frost", "armor", "mobility", "heal", "supplies"]
            guard let choice = priorities.first(where: { levelChoices.contains($0) }) ?? levelChoices.first,
                  let frame = overlayButtons[choice] else { return }
            let before = playtestUpgradesChosen
            qaReplay?.record("choose room=\(wave) choice=\(choice) hp=\(health)")
            _ = activateLevelUp(at: CGPoint(x: frame.midX, y: frame.midY))
            print("[PHASE4 QA] choice=\(choice) accepted=\(playtestUpgradesChosen > before) room=\(wave)")
            fflush(stdout)
            qaNextMenuActionAt = clock + 0.5
        } else if phase == .checkpoint {
            if !checkpointUsed && health < maximumHealth && coins >= repairCost {
                purchaseCheckpointRepair()
            } else {
                showZoneGate()
            }
            qaNextMenuActionAt = clock + 0.5
        }
    }

    private func qaRecordState(_ event: String) {
        guard let replay = qaReplay else { return }
        func n(_ v: CGFloat) -> String { QAReplay.number(Double(v)) }
        let foes = enemies.map { "\(n($0.node.position.x)),\(n($0.node.position.y)),\($0.health),\($0.behavior)" }.joined(separator: ";")
        let shots = projectiles.map { "\(n($0.node.position.x)),\(n($0.node.position.y)),\(n($0.velocity.dx)),\(n($0.velocity.dy))" }.joined(separator: ";")
        let fields: [String] = [event, "room=\(wave)", "phase=\(phase)",
            "t=\(QAReplay.number(combatTime))", "pilot=\(n(pilot.position.x)),\(n(pilot.position.y))",
            "hp=\(health)/\(maximumHealth)", "xp=\(progress.xp)", "level=\(progress.level)",
            "damage=\(damage)", "rate=\(fireRate)",
            "ranks=\(chainLevel),\(explosiveLevel),\(incendiaryLevel),\(orbitLevel),\(frostLevel)",
            "spawned=\(spawned)", "integrity=\(defenseIntegrity)",
            "rng=\(spawnRandom.draws),\(upgradeRandom.draws)", "foes=\(foes)", "shots=\(shots)"]
        replay.record(fields.joined(separator: " "))
    }

    private func qaCombatTarget() -> CGPoint {
        var threats = enemies.filter { $0.health > 0 }.map { enemy -> QACombatDriver.Threat in
            // Predict the same visible steering used by combat, including
            // ranged strafing, aiming pauses and accelerated flank raiders.
            let pursuit = activeEncounter == .equipmentDefense && enemy.behavior < 4
                ? defenseDevice.position : pilot.position
            let intent = CombatRules.enemySteering(behavior: enemy.behavior,
                origin: enemy.node.position, pilot: pursuit, elapsed: combatTime,
                phase: enemy.weavePhase, ranged: enemy.behavior >= 4 || enemy.node === bossNode,
                aiming: enemy.shotTarget != nil)
            let speed = enemy.speed * (enemy.node.name == "flankRaider"
                ? FlankSwarmRules.speedMultiplier : 1)
            return QACombatDriver.Threat(position: enemy.node.position,
                velocity: CGVector(dx: intent.dx * speed, dy: intent.dy * speed),
                radius: enemy.radius + 20)
        }
        threats += projectiles.map {
            QACombatDriver.Threat(position: $0.node.position, velocity: $0.velocity, radius: 24)
        }
        // These locked aiming lines are visibly telegraphed in real play.
        // The simulator driver must dodge them BEFORE their shots launch.
        var aimWarnings: [QACombatDriver.AimWarning] = []
        for enemy in enemies where enemy.health > 0 {
            guard let lockedTarget = enemy.shotTarget else { continue }
            let origin = enemy.node.position
            let lanes = enemy.node === bossNode &&
                (selectedWorld.bossStyle == 1 || selectedWorld.bossStyle == 3)
                ? CombatRules.wardenVolleyTargets(origin: origin, target: lockedTarget)
                : [lockedTarget]
            for lane in lanes {
                aimWarnings.append(QACombatDriver.AimWarning(
                    origin: origin, target: lane, radius: 28,
                    firesIn: CGFloat(max(0, enemy.fireAt - combatTime))))
            }
        }
        // Visible mortar warning circles are dangerous throughout the approach.
        threats += lobs.map {
            QACombatDriver.Threat(position: $0.target, velocity: .zero, radius: $0.radius + 16)
        }
        let goal = xpDrops.min(by: {
            distance($0.node.position, pilot.position) < distance($1.node.position, pilot.position)
        })?.node.position ?? CGPoint(x: roomBounds.midX, y: roomBounds.midY)
        qaRecordState("steer")
        let target = QACombatDriver.target(origin: pilot.position, speed: pilotSpeed,
            bounds: roomBounds.insetBy(dx: 16, dy: 16), threats: threats,
            aimWarnings: aimWarnings, goal: goal, previous: qaSteeringTarget,
            resolve: { [unowned self] from, to in self.resolvePilotMovement(from: from, to: to) })
        qaReplay?.record("input x=\(QAReplay.number(Double(target.x))) y=\(QAReplay.number(Double(target.y)))")
        return target
    }

    private func qaExitTarget() -> CGPoint {
        let destination = activeEncounter == .survival
            ? extractionPortal.position : passageGate.position
        if qaExitWaypoints.isEmpty {
            // The central World 1 lane is clear except for defense reactors.
            // Walk around their collision footprint, using normal movement.
            if defenseDevice.parent === arena, let patch = reactorMovementPatch {
                let frame = patch.frame.insetBy(dx: -24, dy: -24)
                if pilot.position.y < frame.maxY && destination.y > frame.maxY {
                    let x = pilot.position.x < frame.midX ? frame.minX : frame.maxX
                    qaExitWaypoints = [CGPoint(x: x, y: pilot.position.y),
                                       CGPoint(x: x, y: frame.maxY)]
                }
            }
            qaExitWaypoints.append(destination)
            print("[PHASE4 QA] exit room=\(wave) extraction=\(activeEncounter == .survival)")
            fflush(stdout)
        }
        while qaExitWaypoints.count > 1,
              distance(pilot.position, qaExitWaypoints[0]) < 8 {
            qaExitWaypoints.removeFirst()
        }
        return qaExitWaypoints[0]
    }

    private func purchaseCheckpointRepair() {
        guard phase == .checkpoint, !checkpointUsed,
              health < maximumHealth, coins >= repairCost else { return }
        coins -= repairCost
        health = min(maximumHealth, health + 40)
        checkpointUsed = true
        showZoneGate()
    }

    private func finishAbilityReveal() {
        guard phase == .levelUp else { return }
        abilityRevealActive = false
        overlay.removeAction(forKey: "abilityRevealCompletion")
        for card in overlay.children where card.name == "upgradeModuleCard" {
            card.removeAction(forKey: "cardReveal")
            card.alpha = 1
            if let reel = card.childNode(withName: "abilityArtworkWindow/abilityArtworkReel") {
                reel.removeAction(forKey: "artworkScroll")
                reel.position.y = 0
                reel.childNode(withName: "reelEcho")?.removeFromParent()
            }
            if let y = card.userData?["settledY"] as? NSNumber { card.position.y = CGFloat(truncating: y) }
            for child in card.children {
                child.removeAction(forKey: "iconReveal")
                child.setScale(1)
            }
        }
        (overlay.childNode(withName: "levelUpFooter") as? SKLabelNode)?.text = "COMBAT PAUSED  •  SELECT TO RESUME"
    }

    /// Single hit-testing path shared by real touches and simulator QA.
    /// Keep the visible card and its tappable region in the same coordinates.
    private func levelChoice(at point: CGPoint) -> String? {
        guard phase == .levelUp else { return nil }
        return levelChoices.first(where: { overlayButtons[$0]?.contains(point) == true })
    }

    @discardableResult
    private func activateLevelUp(at point: CGPoint) -> Bool {
        guard let choice = levelChoice(at: point) else { return false }
        chooseLevelUpgrade(choice)
        return true
    }

    private func chooseLevelUpgrade(_ choice: String) {
        guard phase == .levelUp, levelChoices.contains(choice),
              progress.pendingChoices > 0 else { return }
        finishAbilityReveal()
        // New abilities permanently occupy one of two beginner slots.
        // Existing skills can be ranked without consuming another slot.
        if AbilityLoadout.catalog.contains(choice),
           !lockedLoadout.contains(choice),
           !lockedLoadout.acquire(choice, capacity: playerMastery.capacity) {
            return
        }
        // Never consume an upgrade on a stale or no-longer-eligible evolution.
        if choice == "evolveOrbit" {
            guard TacticalDraftRules.canEvolve(
                "orbit", rank: orbitLevel,
                masteryLevel: playerMastery.level, world: worldMapIndex + 1,
                synergyRank: min(chainLevel, orbitLevel)),
                !energyWheelEvolved else { return }
        }
        guard progress.chooseUpgrade() else { return }
        playtestUpgradesChosen += 1
        let isNewTactical = (choice == "chain" && chainLevel == 0) ||
            (choice == "explosive" && explosiveLevel == 0) ||
            (choice == "incendiary" && incendiaryLevel == 0) ||
            (choice == "orbit" && orbitLevel == 0)
        let unlockedCombo = isNewTactical ? AbilitySynergies.preview(
            ability: choice, chain: chainLevel, explosive: explosiveLevel,
            incendiary: incendiaryLevel, orbit: orbitLevel) : nil
        switch choice {
        case "damage": damage += 1
        case "rate": fireRate = min(5, fireRate + 1)
        case "mobility": mobilityRank = min(5, mobilityRank + 1)
        case "supplies": coins += 40
        case "chain": chainLevel = min(3, chainLevel + 1)
        case "explosive": explosiveLevel = min(3, explosiveLevel + 1)
        case "incendiary": incendiaryLevel = min(3, incendiaryLevel + 1)
        case "frost": frostLevel = min(3, frostLevel + 1)
        case "orbit":
            orbitLevel = min(3, orbitLevel + 1)
            rebuildOrbitingDefenses()
        case "evolveOrbit":
            _ = activateEnergyWheel(masteryLevel: playerMastery.level,
                                    world: worldMapIndex + 1,
                                    synergyRank: min(chainLevel, orbitLevel))
        case "heal": health = min(maximumHealth, health + 40)
        default: runArmor += 20; health = min(maximumHealth, health + 20)
        }
        if let unlockedCombo {
            let banner = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            banner.name = "abilityComboUnlocked"
            banner.text = unlockedCombo.replacingOccurrences(
                of: "COMBO:", with: "NEW COMBO:")
            banner.fontSize = 17
            banner.fontColor = .systemCyan
            banner.position = CGPoint(x: pilot.position.x,
                                      y: pilot.position.y + 48)
            banner.zPosition = 19
            arena.addChild(banner)
            banner.run(.sequence([
                .group([.moveBy(x: 0, y: 33, duration: 1.2),
                        .sequence([.wait(forDuration: 0.6),
                                   .fadeOut(withDuration: 0.6)])]),
                .removeFromParent()
            ]))
        }
        if progress.pendingChoices > 0 {
            saveRunRecovery()
            showLevelUp()
            return
        }
        saveRunRecovery()
        // A final enemy may have died on the same frame as the level-up.
        // Finish that cleared room after the upgrade choice, not before it.
        if levelUpReturnPhase == .playing && !roomCleared &&
           (activeEncounter == .survival
            ? SurvivalEncounterRules.extractionActive(
                world: worldMapIndex, room: wave, elapsed: waveElapsed)
            : (activeEncounter == .equipmentDefense
                ? EquipmentDefenseRules.succeeds(
                    elapsed: waveElapsed,
                    duration: SurvivalEncounterRules.duration(
                        world: worldMapIndex, room: wave),
                    integrity: defenseIntegrity)
                : RoomRules.isCleared(
                    spawned: spawned, target: waveTarget, living: enemies.count))) {
            arena.isPaused = false
            clearOverlay()
            overlayBackdrop.isHidden = true
            completeWave()
            return
        }
        arena.isPaused = false
        clearOverlay()
        overlayBackdrop.isHidden = true
        heldTouch = nil
        movementOrigin = nil
        movementTarget = nil
        switch levelUpReturnPhase {
        case .gate: showZoneGate()
        case .worldComplete: completeWorld()
        default:
            phase = .playing
            pilotShieldUntil = max(pilotShieldUntil, combatTime + 0.5)
            updateHUD()
        }
    }

    private func showCheckpoint() {
        guard phase == .gate, wave.isMultiple(of: 5), !checkpointUsed else { return }
        phase = .checkpoint
        arena.isPaused = true
        lockMenuBriefly()
        clearOverlay()
        overlayText("HEALING STATION", y: 75, fontSize: 23)
        overlayText("\(health)/\(maximumHealth) HP  •  \(coins) COINS", y: 35, fontSize: 17)
        actionButton("HEAL 40 HP  •  \(repairCost) COINS", key: "heal", y: -30, tint: .systemGreen,
                     enabled: health < maximumHealth && coins >= repairCost)
        actionButton("BACK TO EXIT", key: "back", y: -95, tint: .systemTeal)
        overlayText("ONE PURCHASE PER CHECKPOINT", y: -155, fontSize: 12)
        saveRunRecovery()
    }

    private func showExtractionPortal() {
        guard activeEncounter == .survival && roomCleared else { return }
        phase = .gate
        arena.isPaused = false
        clearHostileAttacks()
        heldTouch = nil
        movementOrigin = nil
        movementTarget = nil
        clearOverlay()
        overlayBackdrop.isHidden = true
        passageGate.isHidden = true
        // Spawn within walking distance, but not on top of the pilot, water
        // or rubble. This does not require killing the remaining enemies.
        if extractionPortal.isHidden {
            extractionPortal.position = TerrainHazards.extractionPosition(
                near: pilot.position, in: roomBounds, patches: roomHazards)
        }
        extractionPortal.strokeColor = worldMapIndex == 1 ? .systemTeal :
            (worldMapIndex == WorldCatalog.ironIndex ? .systemGreen : .systemCyan)
        extractionPortal.childNode(withName: "extractionCore")?.removeAllActions()
        extractionPortal.childNode(withName: "extractionCore")?.run(
            .repeatForever(.sequence([
                .scale(to: 1.22, duration: 0.65),
                .scale(to: 1, duration: 0.65)
            ])))
        extractionPortal.isHidden = false
        zoneBanner.removeAllActions()
        zoneBanner.text = "SURVIVAL COMPLETE  •  REACH ORB"
        zoneBanner.fontColor = .systemCyan
        zoneBanner.alpha = 1
        // Keep the status underneath both corner controls, not in their row.
        zoneBanner.position = CGPoint(x: size.width / 2, y: size.height - 275)
        zoneBanner.fontSize = 13
        // Status is already in the HUD and on the illuminated portal. The
        // previous full-screen instruction obscured the portal itself.
        warning.removeAllActions()
        warning.isHidden = true
        controlsHint.isHidden = true
        updateHUD()
        saveRunRecovery()
    }

    private func showZoneGate() {
        if activeEncounter == .survival {
            showExtractionPortal()
            return
        }
        guard (activeEncounter == .equipmentDefense && roomCleared) ||
            RoomRules.isCleared(spawned: spawned, target: waveTarget, living: enemies.count) else { return }
        if activeEncounter == .equipmentDefense { markDefenseDeviceResolved() }
        phase = .gate
        arena.isPaused = false
        heldTouch = nil
        movementOrigin = nil
        movementTarget = nil
        clearOverlay()
        overlayBackdrop.isHidden = true
        // Exactly one exit is visible: tactical and defense rooms use the
        // upright campaign portal, never the timed-survival rescue orb.
        extractionPortal.isHidden = true
        passageGate.isHidden = false
        passageGate.fillColor = .clear
        (passageGate.children.first(where: { $0 is SKLabelNode }) as? SKLabelNode)?.text = "ENTER"
        passageGate.childNode(withName: "gateArrow")?.isHidden = false
        passageGate.alpha = 1
        passageGate.removeAllActions()
        passageGate.childNode(withName: "gateArrow")?.removeAllActions()
        passageGate.childNode(withName: "gateArrow")?.position = CGPoint(x: 0, y: -24)
        passageGate.childNode(withName: "gateArrow")?.run(.repeatForever(.sequence([.moveBy(x: 0, y: 7, duration: 0.45), .moveBy(x: 0, y: -7, duration: 0.45)])))
        // Pulse only the portal energy, keeping its metal doorway solid.
        let energy = passageGate.childNode(withName: "portalRecessEnergy")
        energy?.removeAllActions()
        energy?.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.35, duration: 0.65),
            .fadeAlpha(to: 0.88, duration: 0.65)
        ])))
        warning.text = activeEncounter == .equipmentDefense
            ? (defenseIntegrity > 0 ? "REACTOR SECURED — REACH EXIT"
                : "BONUS LOST — REACH EXIT")
            : (wave == 1 ? "ROOM CLEAR — REACH EXIT" : "ROOM CLEAR — EXIT READY")
        controlsHint.isHidden = true
        warning.fontColor = activeEncounter == .equipmentDefense && defenseIntegrity == 0
            ? .systemOrange : .white
        warning.fontSize = 13
        if warning.frame.width > size.width - 60 {
            warning.fontSize *= (size.width - 60) / warning.frame.width
        }
        if let plate = warning.childNode(withName: "portalInstructionPlate") as? SKShapeNode {
            let width = min(size.width - 36, warning.frame.width + 24)
            plate.path = CGPath(roundedRect: CGRect(x: -width / 2, y: -7, width: width, height: 29),
                                cornerWidth: 10, cornerHeight: 10, transform: nil)
        }
        warning.position = CGPoint(x: size.width / 2,
            y: size.height - max(16, view?.safeAreaInsets.top ?? 0) - 112)
        warning.removeAllActions()
        warning.alpha = 1
        warning.isHidden = false
        updateHUD()
        saveRunRecovery()
        // Make the optional repair opportunity discoverable at milestones;
        // this is NOT an XP upgrade and never grants a free room-clear perk.
        // Only present once, and only to a wounded pilot.
        if wave.isMultiple(of: 5), wave < worldWaveCount,
           !checkpointPresented, !checkpointUsed, health < maximumHealth {
            checkpointPresented = true
            showCheckpoint()
        }
    }

    private var lastWorldCoreReward = 0

    private func awardWorldCompletionCores(stars: Int) {
        guard !coreAwardedThisRun else { return }
        coreAwardedThisRun = true
        lastWorldCoreReward = WorldCatalog.recordVictory(worldMapIndex, stars: stars)
        if lastWorldCoreReward > 0 {
            UserDefaults.standard.set(availableCores + lastWorldCoreReward, forKey: "powerCoresAvailable")
        }
    }

    /// One transition path serves both the next-world button and the simulator
    /// integration check. An unfinished or unreleased world cannot be entered.
    private func advanceToNextWorld() {
        guard phase == .worldComplete, WorldCatalog.unlocked(worldMapIndex + 1),
              recovery.load() == nil else { return }
        worldMapIndex += 1
        restart()
        _ = enterSelectedWorld()
    }

    private func completeWorld() {
        phase = .worldComplete
        ArcadeMusic.shared.play(.headquarters)
        lockMenuBriefly()
        clearOverlay()
        if !isCaptureMode {
            _ = WorldCatalog.recordBestRoom(worldMapIndex, room: worldWaveCount)
        }
        awardWorldCompletionCores(stars: progress.stars(forWorld: worldMapIndex))
        // A completed-world bonus is not replayed enemy/room income.
        // In particular, resuming a cleared final boss room must receive the
        // full bonus, independent of its recorded roomSalvageCredit.
        salvageBankedThisRun += permanent.bank(PersistentProgression.worldCompletionBonus)
        recovery.clear()
        showWorldCompleteSummary()
    }

    private func showWorldCompleteSummary() {
        #if DEBUG
        qaRecordState("terminal=complete")
        print("[PHASE4 PLAYTEST] outcome=complete world=\(worldMapIndex + 1) room=\(wave) elapsed=\(Int(combatTime)) damage=\(progress.damageTaken) movement=\(Int(playtestMovementDistance)) kills=\(playtestEnemiesDefeated) upgrades=\(playtestUpgradesChosen) level=\(progress.level)")
        fflush(stdout)
        #endif
        hud.isHidden = true
        arena.isHidden = true
        settingsShortcut.isHidden = true
        phase = .worldComplete
        ArcadeMusic.shared.play(.headquarters)
        lockMenuBriefly()
        clearOverlay()
        let stars = progress.stars(forWorld: worldMapIndex)
        // Give the title, star reveal, rewards and actions their own bands.
        let cardWidth = min(size.width - 28, 390)
        overlayBackdrop.path = CGPath(roundedRect: CGRect(x: -cardWidth / 2, y: -245,
            width: cardWidth, height: 535), cornerWidth: 24, cornerHeight: 24, transform: nil)
        overlayBackdrop.fillColor = SKColor(red: 0.035, green: 0.085, blue: 0.13, alpha: 0.98)
        // Layered celebratory header and star-stage make the victory screen
        // a reward moment rather than a plain diagnostic summary.
        let victoryGlow = SKSpriteNode(texture: ProductionPresentation.glow(
            SKColor(red: 0.23, green: 0.78, blue: 0.96, alpha: 0.4)))
        victoryGlow.name = "victoryHalo"
        victoryGlow.size = CGSize(width: cardWidth * 0.94, height: 255)
        victoryGlow.position = CGPoint(x: 0, y: 109)
        victoryGlow.zPosition = 0
        overlay.addChild(victoryGlow)
        let headerBand = SKShapeNode(rect: CGRect(x: -cardWidth / 2 + 10,
            y: 119, width: cardWidth - 20, height: 91), cornerRadius: 18)
        headerBand.name = "victoryHeaderBand"
        headerBand.fillColor = SKColor(red: 0.07, green: 0.28, blue: 0.34, alpha: 0.95)
        headerBand.strokeColor = SKColor(red: 0.38, green: 0.89, blue: 0.91, alpha: 0.65)
        headerBand.lineWidth = 2
        headerBand.zPosition = 1
        overlay.addChild(headerBand)
        overlayText("★  WORLD SECURED  ★", y: 183, fontSize: 23, name: "victoryHeading")
        overlayText(selectedWorld.title.uppercased(), y: 155, fontSize: 14, name: "victoryWorld")
        overlayText("LEVEL \(progress.level)  •  \(progress.damageTaken) DAMAGE TAKEN", y: 132, fontSize: 11)
        for name in ["victoryHeading", "victoryWorld"] {
            if let label = overlay.childNode(withName: name) as? SKLabelNode {
                let available = cardWidth - 36
                if label.frame.width > available { label.fontSize *= available / label.frame.width }
                label.fontColor = name == "victoryHeading" ? .white : .systemCyan
            }
        }
        for index in 0..<3 {
            let star = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            star.text = index < stars ? "★" : "☆"
            star.fontSize = 48
            star.fontColor = index < stars ? .systemYellow : .lightGray
            star.position = CGPoint(x: CGFloat(index - 1) * 70, y: 91)
            star.zPosition = 3
            overlay.addChild(star)
            // Reveal earned stars in sequence without changing the
            // underlying WorldCatalog award or completion state.
            star.setScale(0.35)
            star.alpha = 0
            let delay = 0.16 + Double(index) * 0.22
            star.run(.sequence([
                .wait(forDuration: delay),
                .group([
                    .fadeIn(withDuration: 0.18),
                    .scale(to: 1.16, duration: 0.24)
                ]),
                .scale(to: 1.0, duration: 0.12)
            ]))
        }
        overlayText("MISSION COMPLETE  •  \(health) HP REMAINING", y: 43, fontSize: 12)
        let medal = SKShapeNode(circleOfRadius: 29)
        medal.name = "victoryMedal"
        medal.position = CGPoint(x: 0, y: 8)
        medal.fillColor = SKColor(red: 0.18, green: 0.34, blue: 0.32, alpha: 1)
        medal.strokeColor = SKColor(red: 0.96, green: 0.77, blue: 0.32, alpha: 1)
        medal.lineWidth = 4
        medal.zPosition = 2
        overlay.addChild(medal)
        let medalIcon = SKLabelNode(fontNamed: "AvenirNext-Heavy")
        medalIcon.text = "✓"
        medalIcon.fontSize = 33
        medalIcon.fontColor = .systemYellow
        medalIcon.position = CGPoint(x: 0, y: -4)
        medalIcon.zPosition = 3
        overlay.addChild(medalIcon)
        let rewardWidth = min(cardWidth - 32, 320)
        let rewards = SKShapeNode(rect: CGRect(x: -rewardWidth / 2, y: -91,
            width: rewardWidth, height: 66), cornerRadius: 14)
        rewards.fillColor = SKColor(red: 0.075, green: 0.16, blue: 0.22, alpha: 1)
        rewards.strokeColor = .systemCyan.withAlphaComponent(0.24)
        overlay.addChild(rewards)
        // Screenshot fixtures bypass completeWorld(), so they have no
        // banked rewards. Display an explicit preview placeholder rather than
        // misleading +0 rewards; live runs still display actual earnings.
        let previewRewards = isCaptureMode && salvageBankedThisRun == 0 &&
            lastWorldCoreReward == 0
        let rewardItems = [
            (previewRewards ? "—" : "+\(salvageBankedThisRun)", "SALVAGE BANKED"),
            (previewRewards ? "—" : "+\(lastWorldCoreReward)", "NEW POWER CORES")
        ]
        for (index, reward) in rewardItems.enumerated() {
            let x = (index == 0 ? -1 : CGFloat(1)) * rewardWidth / 4
            let value = SKLabelNode(fontNamed: "AvenirNext-Heavy")
            value.text = reward.0
            value.fontSize = 23
            value.fontColor = index == 0 ? .systemYellow : .systemCyan
            value.position = CGPoint(x: x, y: -54)
            value.zPosition = 2
            overlay.addChild(value)
            let caption = SKLabelNode(fontNamed: "AvenirNext-DemiBold")
            caption.text = reward.1
            caption.fontSize = 9
            caption.fontColor = .white
            caption.position = CGPoint(x: x, y: -74)
            caption.zPosition = 2
            overlay.addChild(caption)
        }
        overlayText(previewRewards ? "REWARDS CALCULATED AFTER A FULL RUN"
            : lastWorldCoreReward > 0
                ? "\(availableCores) CORES AVAILABLE TO UPGRADE"
                : "EARN MORE STARS FOR NEW CORES", y: -108, fontSize: 10)
        actionButton("HEADQUARTERS", key: "headquarters", y: -149, tint: .systemIndigo)
        actionButton("PLAY AGAIN", key: "restart", y: -207, tint: .systemTeal)
        if WorldCatalog.unlocked(worldMapIndex + 1) {
            actionButton("NEXT WORLD", key: "next_world", y: -265, tint: .systemGreen)
        }
    }

    private func showRestoration() {
        hud.isHidden = true
        if phase != .restoration { restorationReturnPhase = phase }
        phase = .restoration
        ArcadeMusic.shared.play(.headquarters)
        lockMenuBriefly()
        clearOverlay()
        if restorationReturnPhase != .worldComplete {
            installHubShell(active: "nav_pilot")
        }
        let total = (0..<coreBranches.count).reduce(0) { $0 + branchLevel($1) }
        overlayText("CHARACTER RESTORATION", y: 160, fontSize: 20)
        overlayText("\(total)/50 RESTORED  •  \(availableCores) CORES AVAILABLE", y: 124, fontSize: 14)
        overlayText("Permanent upgrades • each step costs 1 core", y: 99, fontSize: 11)
        overlayText("New world stars earn cores • repeat stars do not", y: 79, fontSize: 11)
        for index in coreBranches.indices {
            let level = branchLevel(index)
            let y = CGFloat(40 - index * 48)
            let enabled = availableCores > 0 && level < 10
            let width = min(size.width - 64, 324)
            let frame = CGRect(x: -width / 2, y: y - 27, width: width, height: 44)
            let card = SKShapeNode(rect: frame, cornerRadius: 10)
            card.name = "restorationBranch\(index)"
            card.fillColor = SKColor(red: 0.07, green: 0.12, blue: 0.19, alpha: 1)
            card.strokeColor = enabled ? .systemCyan.withAlphaComponent(0.55) : .white.withAlphaComponent(0.15)
            overlay.addChild(card)
            let status = level == 10 ? "MAX" : (availableCores > 0 ? "1 CORE" : "NEED 1 CORE")
            overlayText("\(coreBranches[index])  \(level)/10  ·  \(status)", y: y + 1, fontSize: 12)
            overlayText(RestorationBenefits.preview(branch: index, level: level), y: y - 16, fontSize: 10)
            if enabled { overlayButtons["branch_\(index)"] = frame }
        }
        actionButton("BACK", key: "back", y: -222, tint: .systemTeal)
    }

    private func refreshPilotAppearance() {
        // The illustrated character entirely replaces the original cyan
        // prototype body. Restoring a white stroke here drew a square halo
        // around the PNG on real phones.
        if productionImage(named: "pilot_idle") != nil {
            pilot.fillColor = .clear
            pilot.strokeColor = .clear
            pilot.lineWidth = 0
        } else {
            pilot.fillColor = .systemCyan
            pilot.strokeColor = branchLevel(2) > 0 ? .systemGreen : .white
            pilot.lineWidth = branchLevel(3) > 0 ? 4 : 3
        }
        pilotGun.strokeColor = branchLevel(0) > 0 ? .systemOrange : .systemYellow
        pilotGun.lineWidth = branchLevel(4) > 0 ? 4 : 1
        if let visor = pilot.children.first as? SKShapeNode {
            visor.fillColor = branchLevel(1) > 0 ? .systemPurple : .systemBlue
        }
    }

    private func investCore(_ index: Int) {
        guard coreBranches.indices.contains(index), availableCores > 0, branchLevel(index) < 10 else { return }
        UserDefaults.standard.set(availableCores - 1, forKey: "powerCoresAvailable")
        UserDefaults.standard.set(branchLevel(index) + 1, forKey: "coreBranch_\(index)")
        refreshPilotAppearance()
        showRestoration()
        if !UIAccessibility.isReduceMotionEnabled {
            overlay.childNode(withName: "restorationBranch\(index)")?.run(.sequence([
                .fadeAlpha(to: 0.5, duration: 0.12), .fadeAlpha(to: 1, duration: 0.22)]))
        }
    }

    private func endGame(_ reason: String = "PILOT DEFEATED") {
        #if DEBUG
        qaRecordState("terminal=defeat")
        print("[PHASE4 PLAYTEST] outcome=defeat world=\(worldMapIndex + 1) room=\(wave) elapsed=\(Int(combatTime)) damage=\(progress.damageTaken) movement=\(Int(playtestMovementDistance)) kills=\(playtestEnemiesDefeated) upgrades=\(playtestUpgradesChosen) level=\(progress.level)")
        fflush(stdout)
        #endif
        recovery.clear()
        phase = .gameOver
        if let art = pilot.childNode(withName: "pilotArt") as? SKSpriteNode,
           WorldOneEnemyAnimation.isAnimated(art) {
            let holder = SKNode()
            holder.name = "commanderDefeatPresentation"
            holder.position = arena.convert(pilot.position,to: self)
            holder.setScale(arena.xScale); holder.zPosition = 9
            addChild(holder)
            if WorldOneEnemyAnimation.defeatCopy(of: art,at: .zero,in: holder,depth: 0) { art.isHidden = true }
            holder.run(.sequence([.wait(forDuration: 2),.removeFromParent()]))
        }
        arena.isPaused = true
        clearHostileAttacks()
        ArcadeMusic.shared.play(.headquarters)
        heldTouch = nil
        aimPoint = nil
        lockMenuBriefly()
        clearOverlay()
        let best = WorldCatalog.recordBestRoom(worldMapIndex, room: wave)
        overlayText(reason, y: 97)
        overlayText(selectedWorld.title, y: 68, fontSize: 14)
        overlayText("ROOM \(wave)  •  WORLD BEST \(best)", y: 42, fontSize: 15)
        overlayText("+\(salvageBankedThisRun) SALVAGE BANKED", y: 14, fontSize: 17)
        overlayText("TOTAL SALVAGE: \(permanent.salvage)", y: -23, fontSize: 13)
        actionButton("HEADQUARTERS & UPGRADES", key: "headquarters", y: -87, tint: .systemIndigo)
        actionButton("RETRY WORLD", key: "restart", y: -157, tint: .systemTeal)
    }

    private func restart() {
        factionBossDefeatUntil = 0
        for drop in xpDrops { drop.node.removeFromParent() }
        xpDrops.removeAll()
        for enemy in enemies { enemy.node.removeFromParent() }
        enemies.removeAll()
        pendingFlankSwarm = nil
        qaFlankDue = nil
        arena.children.filter { $0.name == "flankSwarmWarning" }
            .forEach { $0.removeFromParent() }
        arena.enumerateChildNodes(withName: "enemyDefeatVisual") { node, _ in node.removeFromParent() }
        bossNode = nil
        guardianArmorBroken = false
        guardianSupportDeployed = false
        scrapyardWardenEnraged = false
        guardianTransitionUntil = 0
        defenseDevice.removeFromParent()
        defenseIntegrity = EquipmentDefenseRules.maximumIntegrity
        nextDefenseHitAt = 0
        activeEncounter = .tactical
        survivalSpawnPhaseFinished = false
        expandedArenaPreview = false
        arena.position = .zero
        arena.childNode(withName: "expandedArenaPreviewGround")?.removeFromParent()
        extractionPortal.isHidden = true
        wave = 0
        progress = RunProgress()
        combatClock = CombatClock()
        runArmor = 0
        roomCleared = false
        checkpointUsed = false
        checkpointPresented = false
        clearHostileAttacks()
        arena.isPaused = false
        coreAwardedThisRun = false
        lastWorldCoreReward = 0
        passageGate.isHidden = true
        warning.isHidden = true
        zoneBanner.removeAllActions()
        zoneBanner.alpha = 0
        backgroundColor = zoneColors[0]
        updateZoneScenery(0)
        roomHazards.removeAll()
        hazardScenery.removeAllChildren()
        acidVisualNodes.removeAll()
        displayedAcidActive = nil
        enemyAcidDamageAt.removeAll()
        nextAcidDamageAt = 0
        pilot.position = entryPoint
        movementTarget = nil
        movementOrigin = nil
        pilotShieldUntil = 0
        pilotHitCount = 0
        playtestMovementDistance = 0
        playtestEnemiesDefeated = 0
        playtestUpgradesChosen = 0
        playtestLastPilotPosition = nil
        pilot.alpha = 1
        pilotFacing = 1
        pilotTraveling = false
        pilotAnimationTime = 0
        pilotLastVisualShot = -10
        pilotRenderedHeading = -.pi / 2
        pilotStridePhase = 0
        pilotWalkBlend = 0
        pilotShotHeading = -.pi / 2
        pilotHeading = -.pi / 2
        pilotAimHeading = nil
        pilotVisualDirection = CharacterMotion.pilotSouthDirection
        childNode(withName: "commanderDefeatPresentation")?.removeFromParent()
        if let art = pilot.childNode(withName: "pilotArt") as? SKSpriteNode {
            WorldOneEnemyAnimation.reset(on: art)
            art.isHidden = false
            art.texture = Self.commanderArtwork(selectedCommander) ?? (selectedCommander == 0 ? Self.stylizedVanguardTexture : pilotDirectionalTextures[CharacterMotion.pilotSouthDirection])
            if let name = CharacterAnimationCatalog.commander(selectedCommander) {
                _ = WorldOneEnemyAnimation.install(on: art,facingLeft: false,character: name)
            }
        }
        nextFootstepAt = 0
        pilot.removeAction(forKey: "hitFlash")
        pilot.childNode(withName: "pilotArt")?.xScale = 1
        pilot.childNode(withName: "pilotArt")?.yScale = 1
        passageGate.removeAllActions()
        passageGate.childNode(withName: "gateArrow")?.removeAllActions()
        passageGate.childNode(withName: "gateArrow")?.position = CGPoint(x: 0, y: -24)
        passageGate.alpha = 1
        gateUnlocked = false
        // Speed is a persistent preference, not a per-run upgrade.
        coins = 0
        salvageBankedThisRun = 0
        roomSalvageEarned = 0
        roomSalvageRecoveredCredit = 0
        roomCoinsEarned = 0
        roomCoinsRecoveredCredit = 0
        roomXPEarned = 0
        roomXPRecoveredCredit = 0
        nextRunSaveAt = 0
        health = maximumHealth
        damage = 1
        fireRate = 1
        mobilityRank = 0
        chainLevel = 0
        explosiveLevel = 0
        incendiaryLevel = 0
        frostLevel = 0
        orbitLevel = 0
        energyWheelEvolved = false
        energyWheelNode?.removeFromParent()
        energyWheelNode = nil
        lastEnergyWheelHit.removeAll()
        chilledUntil.removeAll()
        lastOrbitalHit.removeAll()
        nextBladeArcAt = 0
        rebuildOrbitingDefenses()
        burns.removeAll()
        chilledUntil.removeAll()
        heldTouch = nil
        aimPoint = nil
        lastShot = -100
        streak = 0
        updateHUD()
        draftLoadout = AbilityLoadout()
        lockedLoadout = AbilityLoadout()
        showReady()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: self)
        if !settingsShortcut.isHidden && (settingsShortcut.contains(point) || CGRect(x: settingsShortcut.position.x - 24, y: settingsShortcut.position.y - 24, width: 48, height: 48).contains(point)) {
            showSettings()
            return
        }
        if phase == .playing || phase == .gate {
            if phase == .gate && !checkpointButton.isHidden && checkpointButton.contains(touch.location(in: hud)) {
                showCheckpoint()
                return
            }
            if !speedButton.isHidden && speedButton.contains(touch.location(in: hud)) {
                toggleSpeedPreference()
                return
            }
            guard heldTouch == nil else { return }
            heldTouch = touch
            movementOrigin = point
            movementTarget = nil
            return
        }
        if phase == .levelUp && abilityRevealActive && !awaitingMenuRelease {
            finishAbilityReveal()
            menuUnlockTime = clock + 0.12
            return // A skip touch must never also select a card.
        }
        if clock < menuUnlockTime || awaitingMenuRelease { return }
        let local = touch.location(in: overlay)
        let tapped = overlayButtons.first(where: { $0.value.contains(local) })?.key
        // Profile tiles are real controls, not decorative images. Register
        // the touch for swipe detection and allow a tap to preview a hero.
        if phase == .headquarters, tapped == nil {
            worldMapSwipeStart = point
            worldMapSwipeMoved = false
            for slot in 0..<4 {
                if let tile = overlay.childNode(withName: "commanderProfile_\(slot)"),
                   tile.contains(local) {
                    UserDefaults.standard.set(slot, forKey: "ozViewedCommander")
                    showHeadquarters()
                    return
                }
            }
        }
        if (phase == .worldSelect || phase == .ready), tapped == nil {
            worldMapSwipeStart = point
            worldMapSwipeMoved = false
        }
        menuNeedsFreshTouch = false
        if [Phase.ready, .worldSelect, .headquarters, .gearBay, .abilityLab, .loadout, .restoration].contains(phase) {
            switch tapped {
            case "nav_home": showReady(); return
            case "nav_gear": showGearBay(); return
            case "nav_abilities": showAbilityLab(); return
            case "nav_pilot": showHeadquarters(); return
            default: break
            }
        }
        switch (phase, tapped) {
        case (.settings, "toggle_music"):
            ArcadeMusic.shared.toggle()
            showSettings()
        case (.settings, "toggle_speed"):
            toggleSpeedPreference()
            showSettings()
        case (.settings, "end_run") where settingsReturnPhase == .playing || settingsReturnPhase == .gate:
            endRunConfirmationVisible = true
            showSettings()
        case (.settings, "cancel_end_run"):
            endRunConfirmationVisible = false
            showSettings()
        case (.settings, "confirm_end_run"): confirmEndRun()
        case (.settings, "close_settings"): closeSettings()
        case (.interrupted, "resume_run"): resumeInterruptedRun()
        case (.ready, "recover_run"), (.worldSelect, "recover_run"):
            recoverSavedRun()
        case (.ready, "worlds"): showWorldSelector()
        case (.worldSelect, "home"): showReady()
        case (.ready, "gear_bay"): showGearBay()
        case (.ready, "ability_lab"): showAbilityLab()
        case (.ready, "headquarters"): showHeadquarters()
        case (.headquarters, "activate_commander"):
            let viewed = min(max(UserDefaults.standard.integer(forKey: "ozViewedCommander"), 0), 3)
            if viewed == 0 || WorldCatalog.stars(viewed - 1) > 0 {
                UserDefaults.standard.set(viewed, forKey: "ozSelectedCommander")
                layout() // Keep the HUD portrait in sync with the animated commander.
                showHeadquarters()
            }
        case (.headquarters, "discard_run"): discardSavedRun()
        case (.headquarters, "switch_pilot"):
            profileSwitchArmed = true
            showHeadquarters()
        case (.headquarters, "cancel_pilot_switch"):
            profileSwitchArmed = false
            showHeadquarters()
        case (.headquarters, "confirm_pilot_switch") where profileSwitchArmed:
            switchPilotProfile()
        case (.gameOver, "headquarters"), (.worldComplete, "headquarters"):
            // Failed/completed runs must reset before choosing another world.
            // The already-banked Salvage and purchased gear persist.
            restart()
            showHeadquarters()
        case (.headquarters, "gear_bay"): showGearBay()
        case (.headquarters, "ability_lab"): showAbilityLab()
        case (.headquarters, "restore"): showRestoration()
        case (.headquarters, "hq_back"): showReady()
        case (.gearBay, "hq_back"), (.abilityLab, "hq_back"): showReady()
        case (.gearBay, let key?) where key.hasPrefix("buy_"):
            purchasePermanentUpgrade(String(key.dropFirst(4)))
        case (.abilityLab, let key?) where key.hasPrefix("buy_"):
            purchasePermanentUpgrade(String(key.dropFirst(4)))
        case (.ready, "start"), (.worldSelect, "start")
            where WorldCatalog.unlocked(worldMapIndex) &&
                  worldMapIndex < WorldCatalog.playableCount && recovery.load() == nil:
            _ = enterSelectedWorld()
        case (.ready, "world_prev"), (.worldSelect, "world_prev"):
            worldMapIndex = max(0, worldMapIndex - 1)
            showReady()
        case (.ready, "world_next"), (.worldSelect, "world_next"):
            worldMapIndex = min(WorldCatalog.worlds.count - 1, worldMapIndex + 1)
            showReady()
        case (.ready, "restore"), (.worldComplete, "restore"): showRestoration()
        case (.restoration, "back"):
            if restorationReturnPhase == .worldComplete { showWorldCompleteSummary() }
            else if restorationReturnPhase == .headquarters { showHeadquarters() }
            else { showReady() }
        case (.restoration, let key?) where key.hasPrefix("branch_"):
            if let index = Int(key.dropFirst(7)) { investCore(index) }
        case (.worldComplete, "next_world"): advanceToNextWorld()
        case (.gameOver, "restart"), (.worldComplete, "restart"):
            restart()
            _ = enterSelectedWorld()
        case (.levelUp, _):
            guard overlay.action(forKey: "abilitySelection") == nil,
                  let choice = levelChoice(at: local) else { return }
            finishAbilityReveal()
            if UIAccessibility.isReduceMotionEnabled {
                _ = activateLevelUp(at: local)
            } else {
                for card in overlay.children where card.name == "upgradeModuleCard" {
                    let selected = (card.userData?["choice"] as? String) == choice
                    card.run(selected
                        ? .sequence([.scale(to: 1.025, duration: 0.09), .scale(to: 1, duration: 0.13)])
                        : .fadeAlpha(to: 0.25, duration: 0.16))
                }
                (overlay.childNode(withName: "levelUpFooter") as? SKLabelNode)?.text = "UPGRADE ACQUIRED"
                overlay.run(.sequence([.wait(forDuration: 0.24), .run { [weak self] in
                    _ = self?.activateLevelUp(at: local)
                }]), withKey: "abilitySelection")
            }
        case (.checkpoint, "heal") where !checkpointUsed && health < maximumHealth && coins >= repairCost:
            purchaseCheckpointRepair()
        case (.checkpoint, "back"): showZoneGate()
        default: break
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if (phase == .worldSelect || phase == .ready), let start = worldMapSwipeStart, let touch = touches.first {
            let dx = touch.location(in: self).x - start.x
            if abs(dx) > 30 { worldMapSwipeMoved = true }
            overlay.childNode(withName: "worldDiorama")?.position.x = dx * 0.72
        }
        if (phase == .playing || phase == .gate), let heldTouch, touches.contains(heldTouch) {
            let point = heldTouch.location(in: self)
            if let movementOrigin {
                let dx = point.x - movementOrigin.x
                let dy = point.y - movementOrigin.y
                let length = hypot(dx, dy)
                if length > 9 {
                    let directionX = dx / length
                    let directionY = dy / length
                    movementTarget = CGPoint(x: min(max(pilot.position.x + directionX * 90, roomBounds.minX), roomBounds.maxX), y: min(max(pilot.position.y + directionY * 90, roomBounds.minY), roomBounds.maxY))
                } else { movementTarget = nil }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if phase == .headquarters, let start = worldMapSwipeStart, let touch = touches.first {
            let dx = touch.location(in: self).x - start.x
            if abs(dx) > 65 {
                let viewed = UserDefaults.standard.integer(forKey: "ozViewedCommander")
                UserDefaults.standard.set(min(3, max(0, viewed + (dx < 0 ? 1 : -1))),
                                          forKey: "ozViewedCommander")
                worldMapSwipeStart = nil
                showHeadquarters()
            }
        }
        if (phase == .worldSelect || phase == .ready), let start = worldMapSwipeStart, let touch = touches.first {
            let dx = touch.location(in: self).x - start.x
            if abs(dx) > 65 {
                worldMapIndex = min(WorldCatalog.worlds.count - 1, max(0, worldMapIndex + (dx < 0 ? 1 : -1)))
                if phase == .ready { showReady() } else { showWorldSelector() }
                if let island = overlay.childNode(withName: "worldDiorama"), !UIAccessibility.isReduceMotionEnabled {
                    island.position.x = dx < 0 ? size.width * 0.65 : -size.width * 0.65
                    let settle = SKAction.moveTo(x: 0, duration: 0.28)
                    settle.timingMode = .easeOut
                    island.run(settle)
                }
            } else {
                overlay.childNode(withName: "worldDiorama")?.run(.moveTo(x: 0, duration: 0.18))
            }
        }
        worldMapSwipeStart = nil
        worldMapSwipeMoved = false
        if let heldTouch, touches.contains(heldTouch) {
            self.heldTouch = nil
            movementTarget = nil
            movementOrigin = nil
            aimPoint = nil
        }
        awaitingMenuRelease = false
        if clock >= menuUnlockTime { menuNeedsFreshTouch = false }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        worldMapSwipeStart = nil
        worldMapSwipeMoved = false
        overlay.childNode(withName: "worldDiorama")?.run(.moveTo(x: 0, duration: 0.18))
        if let heldTouch, touches.contains(heldTouch) {
            self.heldTouch = nil
            movementOrigin = nil
            movementTarget = nil
            aimPoint = nil
        }
        awaitingMenuRelease = false
        menuNeedsFreshTouch = false
    }

}

