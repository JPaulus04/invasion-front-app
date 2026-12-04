#!/usr/bin/env python3
"""Fast, dependency-free repository sanity checks before Xcode compilation."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sources = sorted((root / "OutpostZero").glob("*.swift"))
required = {"OutpostZeroApp.swift", "GameView.swift", "OutpostScene.swift", "BattlefieldArt.swift", "RoomRules.swift", "RunProgress.swift", "CombatRules.swift", "AbilityLoadout.swift", "PersistentProgression.swift", "RunRecovery.swift", "TerrainHazards.swift", "WorldCatalog.swift", "CampaignPacing.swift", "FrontierFloorArt.swift", "CombatVisuals.swift", "CharacterMotion.swift", "EnemyCombatFeedback.swift", "ProductionPresentation.swift"}
errors = []
if not required.issubset({p.name for p in sources}):
    errors.append("Missing required Swift source files")
for file in sources:
    text = file.read_text(encoding="utf-8")
    if not text.strip():
        errors.append(f"Empty source file: {file.name}")
    if any(line.startswith(("<<<<<<< ", ">>>>>>> ", "=======")) for line in text.splitlines()):
        errors.append(f"Merge conflict marker: {file.name}")
    if text.count("{") != text.count("}"):
        errors.append(f"Unbalanced braces: {file.name}")
scene = (root / "OutpostZero" / "OutpostScene.swift").read_text(encoding="utf-8")
for feature in ("spawnEnemy()", "shoot(at:", "completeWave()", "endGame()", "restart()", "actionButton(", "overlayButtons", "impact(at:", "healthBar.xScale", "damageFlash.run", "warning.text", "waveElapsed", "heldTouch = touch", "override func touchesMoved", "chainAttack(from: target", "chainLevel", "progress.earnXP", "showLevelUp()", "updateHostileAttacks", "repairCost", "BattlefieldArt.install"):
    if feature not in scene:
        errors.append(f"Missing gameplay feature: {feature}")
# The shared authored camera now supplies bounded tracking at the actual combat scale.
# Preserve the moving-floor check and verify the replacement camera's clamp and range cap.
geometry = (root / "OutpostZero" / "AuthoredRoomGeometry.swift").read_text(encoding="utf-8")
room_rules = (root / "OutpostZero" / "RoomRules.swift").read_text(encoding="utf-8")
if not all(marker in scene for marker in (
    'AuthoredRoomGeometry(frame: roomBounds).camera(viewport: safe',
    'WorldOneFraming.combatScale(proposed: 1',
    'installArenaPreviewGround()',
    'ArenaLayout.follow(',
)) or not all(marker in geometry for marker in (
    'viewport.maxX - frame.maxX * zoom',
    'viewport.maxY - frame.maxY * zoom',
)) or '2 * firingRange + 40' not in room_rules:
    errors.append("Expanded arenas require bounded camera tracking, combat visibility and moving floor")
if 'arenaCaptureIdentity' not in scene:
    errors.append("Arena simulator captures must identify the actual camera view")
if 'zoneBanner.fontSize = 13' not in scene:
    errors.append("Arena labels must not cover the center of combat")
for direction in ("Left", "Center", "Right"):
    if f"-captureExpandedArena{direction}Screenshot" not in scene:
        errors.append(f"Missing expanded arena camera screenshot: {direction}")
if 'FrontierFloorArt.texture(' not in (root / "OutpostZero" / "BattlefieldArt.swift").read_text(encoding="utf-8"):
    errors.append("Frontier Forest needs a pre-rendered ground-lighting layer")
if 'child.name != "pilotGroundShadow"' not in scene:
    errors.append("Do not accidentally hide the pilot's ground shadow with placeholder shapes")
if 'forestAmbientBackdrop' not in scene or 'worldMapIndex != 0' not in scene:
    errors.append("Full-screen forest ground must be hidden in the later worlds")
if '"frontierFloorSurface"' in (root / "OutpostZero" / "BattlefieldArt.swift").read_text(encoding="utf-8"):
    errors.append("Do not reintroduce a second forest texture inside the room")
pacing = (root / "OutpostZero" / "CampaignPacing.swift").read_text(encoding="utf-8")
if "enum SurvivalEncounterRules" not in pacing or "fastExtractionBonusXP = 0" not in pacing:
    errors.append("Timed survival rules must prevent extra spawns and extraction farming")
if 'activeEncounter.isTimed' not in scene or '-captureSurvivalSwarmFrames' not in scene:
    errors.append("Timed survival must run the shared live combat spawn loop")
# Survival and equipment defense now share a schedule but not an exit:
# survival uses a small orb; defense uses a normal upright campaign portal.
if not all(fragment in scene for fragment in (
        "let scheduled = SurvivalEncounterRules.kind(",
        "scheduled == .survival || scheduled == .equipmentDefense",
        "showExtractionPortal()",
        "activeEncounter == .survival",
        "activeEncounter == .equipmentDefense",
        "EquipmentDefenseRules.succeeds(",
        "defenseDevice.removeFromParent()")):
    errors.append("Campaign must route playable survival and device defense independently")
if not all(fragment in scene for fragment in (
        "private func installDefenseDevice()",
        "private func damageDefenseDevice()",
        "private func markDefenseDeviceResolved()",
        "EquipmentDefenseRules.completionSalvage(room: wave, integrity: defenseIntegrity,",
        "defenseObjectiveIntegrity:",
        "-captureEquipmentDefenseScreenshot",
        "-captureEquipmentDefenseClearScreenshot")):
    errors.append("Equipment defense must have a damaged objective, recovery and simulator captures")
if '-captureSurvivalExtractionScreenshot' not in scene or 'extractionPortal.isHidden = false' not in scene:
    errors.append("Simulator must capture extraction with enemies alive")
if '-captureSurvivalTransitionScreenshot' not in scene or 'TerrainHazards.extractionPosition(' not in scene:
    errors.append("Simulator must verify reachable extraction and tactical-room transition")
if 'campaignExitPortal' not in scene or 'survivalExtractionOrb' not in scene or 'circleOfRadius: 21' not in scene:
    errors.append("Campaign exit must use its own visible portal separate from the survival extraction orb")
# The campaign exit is now a recessed doorway in the far wall, rather
# Build 338: the exact transparent approved ring owns its silhouette.
portal_renderer = Path("OutpostZero/WorldOneEnvironment.swift").read_text()
if not all(token in scene+portal_renderer for token in (
        'approvedCampaignPortalArt', 'portalRecessEnergy', 'exitPortalLabel',
        'outpost_zero_portal_approved_transparent', 'WorldOneEnvironment.installPortal')):
    errors.append("Campaign exit must retain the approved transparent round portal and its interaction label")
if any(token in scene+portal_renderer for token in ('portalWallJamb', 'portalWallLintel', 'portalWallMortar')):
    errors.append("Rectangular portal overlays must not obscure the approved ring")
if 'for vineIndex in 0..<2' in scene or 'floor.strokeColor = .clear' not in scene:
    errors.append("Stray tree wisps or rectangular survival floor lines remain")
if 'zoneBanner.text = ""' not in scene:
    errors.append("Survival extraction banner must reset on the next room")
if 'timedEncounterElapsed:' not in scene or 'waveElapsed = min(snapshot.timedEncounterElapsed' not in scene:
    errors.append("Saved survival runs must preserve timer progress")
if 'timedEncounterLiving:' not in scene or 'timedEncounterSpawned:' not in scene:
    errors.append("Interrupted swarms must preserve the live count and reinforcement index")
if 'extractionCombatActive' not in scene or 'foeCountBefore - 1' not in scene:
    errors.append("Simulator must verify earned kills after extraction with no new spawns")
if "flankIncomingArrow" not in scene or "SKShapeNode(path: arrowPath)" not in scene:
    errors.append("Flank warnings must use consistent vector arrows, never system emoji")
if "TacticalDraftRules.baseStatChoices" not in scene or 'case "mobility"' not in scene or 'case "supplies"' not in scene:
    errors.append("Late-game draws must retain three useful non-tactical stat choices")
if "FlankSwarmRules.shouldWarn(" not in scene or "scheduleFlankSwarm(count:" not in scene or "deployFlankSwarm()" not in scene:
    errors.append("World 1 tactical swarms must show warning lanes before arrival")
if "-captureFrostRoundsScreenshot" not in scene or "applyFrost(to:" not in scene:
    errors.append("Common Frost Rounds must apply a real chilled status and have a simulator screenshot")
if "-captureFlankWarningScreenshot" not in scene or "-captureFlankArrivalScreenshot" not in scene:
    errors.append("Flank swarms must have separate live simulator warning/arrival scenes")
if "CombatVisuals.rifleTracer(in: arena" not in scene:
    errors.append("Rifle attacks must use layered, short-lived tracer artwork")
if "CombatVisuals.explosiveBurst(in: arena" not in scene or "CombatVisuals.markBurning(" not in scene or "CombatVisuals.chainArc(in: arena" not in scene:
    errors.append("Tactical abilities must have unique explosive, burning and chain effects")
if "AbilitySynergies.thermiteBonus(" not in scene or "AbilitySynergies.conductiveBonus(" not in scene or "AbilitySynergies.bladeArcDamage(" not in scene:
    errors.append("Combined abilities must change damage, not just visuals")
if "AbilitySynergies.preview(" not in scene:
    errors.append("Level-up cards must identify synergistic upgrade opportunities")
if "TacticalDraftRules.pick(" not in scene or 'abilityComboUnlocked' not in scene:
    errors.append("Weighted in-run skill choices must retain combat combo feedback")
if "facing: pilotFacing" not in scene or "pilotFacing = 1" not in scene:
    errors.append("Pilot combat-facing animation must reset safely between runs")
if "CharacterMotion.pilot(" not in scene or "CharacterMotion.enemy(" not in scene:
    errors.append("Character motion must use shared art-only pose timing")
if "let isMoving = hypot(movementDX, movementDY) > 0.35" not in scene:
    errors.append("Pilot must not show a walking animation when blocked by rubble")
if 'childNode(withName: "pilotGroundShadow")' not in scene:
    errors.append("The pilot shadow must stay grounded during sprite motion")
if "EnemyCombatFeedback.hit(enemies[index].node" not in scene:
    errors.append("Rifle impacts must recoil the visible sprite only")
if "EnemyCombatFeedback.defeat(in: arena" not in scene:
    errors.append("Enemy destruction must retain an illustrated visual echo")
if "scale(to: 1.2, duration: 0.06)" in scene:
    errors.append("Hit feedback must not scale collision containers")
if "-captureCombatFeedbackScreenshot" not in scene:
    errors.append("Simulator review must include combat-hit artwork")
# The published pilot PNG must not be outlined by the old rectangle.
pilot_visual = scene.split("private func refreshPilotAppearance()", 1)[-1].split("private func drawRestorationRobot()", 1)[0]
if 'productionImage(named: "pilot_idle") != nil' not in pilot_visual or "pilot.strokeColor = .clear" not in pilot_visual:
    errors.append("Illustrated pilot must never restore the prototype white outline")
# Home and World Selector now deploy directly, with no ability selection.
start_route = scene.split('case (.ready, "start"), (.worldSelect, "start")', 1)
if (len(start_route) != 2 or
        "WorldCatalog.unlocked(worldMapIndex)" not in start_route[1][:320] or
        "recovery.load() == nil" not in start_route[1][:320] or
        "_ = enterSelectedWorld()" not in start_route[1][:320]):
    errors.append("Home/world must enter directly without tactical preselection")
if ('case (.ready, "worlds"): showWorldSelector()' not in scene or
        'case (.worldSelect, "home"): showReady()' not in scene or
        'case (.ready, "gear_bay"): showGearBay()' not in scene or
        'case (.ready, "ability_lab"): showAbilityLab()' not in scene):
    errors.append("Home dock and world selector must have live navigation handlers")
if ("-captureHomeNavigationScreenshot" not in scene or
        "-captureWorldSelectorScreenshot" not in scene):
    errors.append("Home and world chooser need independent simulator reviews")
if "lockedLoadout.acquire(choice, capacity: playerMastery.capacity)" not in scene:
    errors.append("Random tactical draws must commit newly selected abilities")
if "lockedLoadout.availableTacticalUpgrades(" not in scene:
    errors.append("XP choices must include eligible new and existing abilities")
if "private func updateOrbitingDefenses()" not in scene:
    errors.append("Orbital blade must have a real contact damage effect")
if "private func showSettings()" not in scene or "key: \"toggle_music\"" not in scene:
    errors.append("Player-facing settings and music toggle must be visible")
if "settingsShortcut.contains(point)" not in scene or "key: \"close_settings\"" not in scene:
    errors.append("Settings shortcut must have a touch route and exit")
if "private func toggleSpeedPreference()" not in scene or "outpostZeroDoubleSpeed" not in scene:
    errors.append("Speed selector must be player-accessible and persistent")
if "qaFastForwardEnabled" in scene:
    errors.append("Speed control must not depend on a QA launch argument")
if "func setAppActive(_ active: Bool)" not in scene or "case (.interrupted, \"resume_run\")" not in scene:
    errors.append("Interruption must pause combat until explicit resume")
if 'ProcessInfo.processInfo.arguments.contains("-captureSettingsScreenshot")' not in scene:
    errors.append("Simulator must verify settings and interruption recovery")
if 'ProcessInfo.processInfo.arguments.contains("-capturePausedRunScreenshot")' not in scene:
    errors.append("Simulator must validate the focused pause card")
if ('WorldShowcase.island(' not in scene or
        'permanent.salvage' not in scene or
        'validateHubNavigation()' not in scene):
    errors.append("World selection needs floating diorama, resource status and simulator-checked navigation")
if "COMBAT FROZEN UNTIL YOU RESUME" not in scene:
    errors.append("Pause message must not promise unsaved progress protection")
if "settingsShortcut.position = CGPoint(" not in scene or "y: overlay.position.y + 155" not in scene:
    errors.append("World-map settings button must remain inside its panel")
if "CombatRules.orbitalBladeHits(" not in scene:
    errors.append("Orbital combat must use tested physical contact rules")
if 'ProcessInfo.processInfo.arguments.contains("-captureOvergrownScreenshot")' not in scene:
    errors.append("Overgrown Path must have a simulator art-review scene")
if 'ProcessInfo.processInfo.arguments.contains("-captureLoadoutScreenshot")' not in scene:
    errors.append("Simulator must verify in-game draws without pre-run selection")
if "private func enterSelectedWorld() -> Bool" not in scene or "_ = enterSelectedWorld()" not in scene:
    errors.append("World entry must use the guarded no-loadout route")
if "bankSalvage(completionSalvage)" not in scene or "PersistentProgression.roomReward(room: wave, finalRoom: worldWaveCount)" not in scene:
    errors.append("Cleared rooms must bank Salvage, respecting optional defense outcome")
if 'endGame("DEFENSE OBJECTIVE LOST")' in scene:
    errors.append("Optional reactor loss must not end the campaign run")
if "salvageBankedThisRun += permanent.bank(PersistentProgression.worldCompletionBonus)" not in scene:
    errors.append("World-completion Salvage must bypass recovered-room reward caps")
if "bankSalvage(PersistentProgression.enemyReward(" not in scene:
    errors.append("Enemy defeats must bank Salvage immediately")
if '(.gameOver, "headquarters")' not in scene or 'restart()\n            showHeadquarters()' not in scene:
    errors.append("Defeated players must reach upgrade headquarters")
if 'private func showGearBay()' not in scene or 'private func showAbilityLab()' not in scene:
    errors.append("Permanent gear and ability masteries need usable menus")
if not all(fragment in scene for fragment in (
        'PersistentProgression.gearBenefit("weapon", rank: permanent.rank("weapon"))',
        'PersistentProgression.gearBenefit("reactor", rank: permanent.rank("reactor"))',
        'PersistentProgression.gearBenefit("armor", rank: permanent.rank("armor"))')):
    errors.append("Purchased gear and purchase previews must share the live benefit calculation")
if 'ProcessInfo.processInfo.arguments.contains("-captureHeadquartersScreenshot")' not in scene:
    errors.append("Simulator must capture the headquarters upgrade menu")
if 'private func recoverSavedRun()' not in scene or 'key: "recover_run"' not in scene:
    errors.append("Saved runs must be recoverable from the world map")
if "saveRunRecovery()" not in scene or "recovery.clear()" not in scene:
    errors.append("Run recovery must be saved and cleared deliberately")
if "awardRoomXP(xpAmount)" not in scene or "awardRoomCoins(enemies[index].reward)" not in scene:
    errors.append("Recovered rooms must not double-pay XP or coins")
if 'ProcessInfo.processInfo.arguments.contains("-captureRecoveryScreenshot")' not in scene:
    errors.append("Simulator must test run-recovery lifecycle")
if "checkpointPresented: checkpointPresented" not in scene or "checkpointPresented = snapshot.checkpointPresented" not in scene:
    errors.append("Checkpoint presentation state must persist across app termination")
if "CombatRules.mayBeginRangedAttack(" not in scene:
    errors.append("Concurrent ranged attacks must respect a tested readable threat cap")
if "CombatRules.mortarWarningScale(" not in scene:
    errors.append("2x game speed must accelerate the mortar warning clock with the impact")
if "checkpointPresented = true" not in scene or "showCheckpoint()" not in scene:
    errors.append("Milestone healing stations must be presented to wounded pilots")
if "TerrainHazards.resolveMovement(" not in scene or "updateTerrainHazards()" not in scene:
    errors.append("Terrain hazards must control real movement and damage, not just scenery")
if 'ProcessInfo.processInfo.arguments.contains("-captureTerrainHazardsScreenshot")' not in scene:
    errors.append("Simulator must include a hazardous arena preview")
if "TerrainHazards.acidTouches(" not in scene or "TerrainHazards.blocksMovement(" not in scene:
    errors.append("Deep water must physically block movement and acid must remain damaging")
if "TerrainHazards.waterSpeed(" in scene:
    errors.append("Do not restore the traversable-water slowdown mechanic")
if 'CombatRules.enemySteering(' not in scene or 'TerrainHazards.navigationTarget(' not in scene:
    errors.append("Enemy archetypes must flank and navigate around deep water")
if 'EncounterDirector.enemyRoll(' not in scene or 'EncounterDirector.spawnLane(' not in scene:
    errors.append("Combat rooms must use directed unit compositions and approach lanes")
if "CampaignPacing.incomingDamage(" not in scene or "CampaignPacing.hitGracePeriod(" not in scene:
    errors.append("Early room incoming damage and recovery time must use tested pacing")
if 'decorateLiquidHazard(shape, kind: .water' not in scene or 'decorateLiquidHazard(shape, kind: .acid' not in scene:
    errors.append("Hazard artwork must visually differentiate slow water and pulsing acid")
if 'let shape = SKShapeNode(path: patch.outlinePath())' not in scene:
    errors.append("Hazards must use their physical polygon boundaries for drawing")
if 'interior.name = "liquidSurfaceDetail"' not in scene or 'interior.maskNode = textureMask' not in scene:
    errors.append("Water and acid section detail must be clipped to the exact hazard outline")
if 'groundBank.name = "softTerrainBank"' not in scene or 'for index in 0..<7' not in scene:
    errors.append("Terrain sections need softened environmental banks and material shelves")
if 'for index in 0..<19' not in scene or 'for lane in 0..<3' not in scene:
    errors.append("Terrain-section surfaces must have distinct runoff and submerged-material detailing")
if 'caption.text = patch.kind == .water' in scene or 'shape = SKShapeNode(ellipseOf: patch.frame.size)' in scene:
    errors.append("Do not reintroduce labeled circular hazard markers")
if 'shape.childNode(withName: "acidActiveVeins")?.isHidden = !acidOn' not in scene:
    errors.append("Acid pulse visuals must update alongside actual damage timing")
if '-captureAcidActiveScreenshot' not in scene or 'displayedAcidActive == true' not in scene:
    errors.append("Simulator must exercise and photograph the damaging acid phase")
if "WorldCatalog.recordVictory(worldMapIndex, stars: stars)" not in scene:
    errors.append("Each world must award its own stars and power cores")
if "WorldCatalog.enemyType(" not in scene or "world: worldMapIndex, room: wave, roll: roll" not in scene:
    errors.append("World-specific enemies must be drawn from tested rules")
if 'ProcessInfo.processInfo.arguments.contains("-captureWorldExpansionScreenshot")' not in scene:
    errors.append("Simulator must capture an actual unlocked Flooded Outpost arena")
if 'ProcessInfo.processInfo.arguments.contains("-captureWorldTransitionScreenshot")' not in scene:
    errors.append("Simulator must validate the World 2 -> World 3 transition and new loadout")
if "private func advanceToNextWorld()" not in scene:
    errors.append("World-completion buttons must use a guarded next-world transition")
if 'aimLineLeft' not in scene or 'aimLineRight' not in scene or "wardenVolleyTargets(" not in scene:
    errors.append("Tidal Warden fan must warn visibly before firing three shots")
if not all(flag in scene for flag in ("-captureRootLordScreenshot", "-captureToxicMatriarchScreenshot", "-captureWarforgeScreenshot", "-captureFrostWraithScreenshot")):
    errors.append("Both new worlds must have simulator boss-spawn and attack coverage")
if '? selectedWorld.title : "OUTPOST ZERO"' not in scene and 'selectedWorld.title : "OUTPOST ZERO")' not in scene:
    if 'wave > 0 && phase != .ready && phase != .loadout' not in scene:
        errors.append("Combat HUD must identify the selected world during upgrades")
if "WorldCatalog.recordBestRoom(worldMapIndex, room: wave)" not in scene:
    errors.append("Best room must be tracked as each new room begins")
if "WorldCatalog.recordBestRoom(worldMapIndex, room: worldWaveCount)" not in scene:
    errors.append("Completed worlds must record their configured final room as their best result")
if 'key: "recover_run"' not in scene or 'WORLD \\(saved.worldIndex + 1) · FLOOR \\(saved.room)' not in scene:
    errors.append("Saved runs from later worlds must be directly resumable on the default world map")
if "CampaignPacing.targetEnemies(room: wave, world: worldMapIndex)" not in scene or "CampaignPacing.enemyHealth(world: worldMapIndex" not in scene:
    errors.append("Campaign QA tests must use the same enemy pacing as actual gameplay")
if "CampaignPacing.clearCoins(room: wave)" not in scene or "CampaignPacing.clearXP(room: wave)" not in scene:
    errors.append("Full-run XP and coin tests must match the game")
if "guard health > 0, progress.pendingChoices > 0" not in scene:
    errors.append("A lethal hit must end the run before a level-up can interrupt death")
if "if displayedAcidActive != acidOn" not in scene or "guard !acidVisualNodes.isEmpty else { return }" not in scene:
    errors.append("Acid artwork must update only on phase transitions and skip water-only rooms")
if "if subtitle.text != subtitleText" not in scene or "if info.text != infoText" not in scene:
    errors.append("Combat HUD should not rerender labels whose values have not changed")
if "if enemyDamaged { removeDefeatedEnemies() }" not in scene:
    errors.append("Hazard updates must avoid full enemy-death sweeps without actual damage")
if "CombatRules.nearestActiveTarget(" not in scene or "selectedIndex: index" not in scene:
    errors.append("Auto-fire must reuse a single tested nearest-target scan")
if "let reachable = enemies.filter" in scene:
    errors.append("Auto-fire must not allocate a filtered enemy array every combat frame")
# Guard the XP-on-kill and mid-room level-up contract against regressions.
kill_section = scene.split("private func removeDefeatedEnemies()", 1)[-1].split("private func updateEnemyHealthBar", 1)[0]
choice_section = scene.split("private func chooseLevelUpgrade", 1)[-1].split("private func showCheckpoint", 1)[0]
if "awardRoomXP(xpAmount)" not in kill_section:
    errors.append("Kills must grant replay-safe XP immediately")
if "presentPendingLevelUp(returningTo: destination)" not in kill_section or "extractionCombatActive ? .gate : .playing" not in kill_section:
    errors.append("Kills must still trigger level-up choices, returning to combat or extraction")
if not all(fragment in choice_section for fragment in (
        "RoomRules.isCleared(", "SurvivalEncounterRules.extractionActive(",
        "levelUpReturnPhase == .playing && !roomCleared")):
    errors.append("Level-up completion must recheck tactical clear AND timed extraction")
if 'levelChoices = choices.shuffled(using: &upgradeRandom)' not in scene or 'TacticalDraftRules.pick(' not in scene:
    errors.append("Level-up must use three weighted, nonduplicate random options")
# Ranged attacks must communicate both the selected shot target and
# the mortar's time-to-impact without changing actual combat damage.
ranged_attack = scene.split("private func updateRangedAttack(at index: Int)", 1)[-1].split("private func fireProjectile", 1)[0]
lob_attack = scene.split("private func launchLob(from origin: CGPoint, target: CGPoint)", 1)[-1].split("private func updateHostileAttacks", 1)[0]
if 'aimReticle.name = "aimReticle"' not in ranged_attack:
    errors.append("Shooters need a visible, fixed target reticle before firing")
if 'childNode(withName: "aimReticle")?.removeFromParent()' not in ranged_attack:
    errors.append("Shooter reticle must be removed when its shot fires")
if 'countdown.name = "mortarCountdown"' not in lob_attack or "countdown.setScale(1)" not in lob_attack:
    errors.append("Mortar attack must install a readable time-to-impact countdown")
if "CombatRules.mortarWarningScale(" not in scene:
    errors.append("Mortar warning must advance from combat time even at 2x speed")
# Room transitions must remain player-driven: no exit during combat,
# and a visible exit only after the room-clear condition is satisfied.
start_wave = scene.split("private func startWave()", 1)[-1].split("private func worldColor(for zone: Int)", 1)[0]
gate_section = scene.split("private func showZoneGate()", 1)[-1].split("private func ", 1)[0]
if "passageGate.isHidden = true" not in start_wave:
    errors.append("Exit gate must stay hidden during active combat")
if "RoomRules.isCleared(spawned: spawned, target: waveTarget, living: enemies.count)" not in gate_section:
    errors.append("Exit gate must require a cleared room")
if "passageGate.isHidden = false" not in gate_section or "phase = .gate" not in gate_section:
    errors.append("Cleared rooms must expose a walk-through exit gate")
for sprite in ("grunt_idle", "scout_idle", "raider_idle", "heavy_idle", "shooter_idle", "lobber_idle"):
    if sprite not in scene:
        errors.append(f"Missing illustrated enemy mapping: {sprite}")
# CI snapshots must stage all six distinct enemy silhouettes for review.
if "for (index, kind) in [1, 2, 3, 0, 4, 5].enumerated()" not in scene:
    errors.append("Combat screenshot must stage all six enemy classes")
if 'ProcessInfo.processInfo.arguments.contains("-captureGateScreenshot")' not in scene:
    errors.append("Missing gate-open screenshot mode")
# CI must exercise the real XP-on-kill -> upgrade menu -> combat resume transition.
for flag in ("-captureLevelUpScreenshot", "-captureLevelUpResumeScreenshot"):
    if flag not in scene:
        errors.append(f"Missing level-up simulator capture: {flag}")
qa_scene = scene.split("// CI-only level-up integration review:", 1)[-1].split("// CI-only launch flag:", 1)[0]
for statement in ("removeDefeatedEnemies()", "progress.pendingChoices == 1", "activateLevelUp(at: CGPoint(x: rect.midX, y: rect.midY))", "progress.pendingChoices == 0"):
    if statement not in qa_scene:
        errors.append(f"Level-up integration regression: {statement}")
# The same upgrade-card hit testing must be used by simulator QA and real taps.
if "private func levelChoice(at point: CGPoint)" not in scene:
    errors.append("Level-up hit-test helper missing")
if "private func activateLevelUp(at point: CGPoint)" not in scene:
    errors.append("Level-up tap action helper missing")
if "_ = self?.activateLevelUp(at: local)" not in scene or "_ = activateLevelUp(at: local)" not in scene:
    errors.append("Touch selection must use tested card hitboxes")
if "activateLevelUp(at: CGPoint(x: rect.midX, y: rect.midY))" not in qa_scene:
    errors.append("Simulator must trigger the production level-up tap route")
if "controlsHint.text = \"DRAG TO MOVE  •  AUTO-FIRE\"" not in scene:
    errors.append("First room needs concise touch and auto-fire guidance")
if "ROOM CLEAR — REACH EXIT" not in scene:
    errors.append("First-room exit must direct the pilot to the exit beacon")
# Finished enemy illustrations must not be covered by prototype geometry.
enemy_section = scene.split("private func spawnEnemy(artReviewType: Int? = nil)", 1)[-1].split("// Telegraphed materialization inside the room", 1)[0]
for guard in (
    "if type >= 4 && !usesIllustratedEnemy",
    "if type == 4 && !usesIllustratedEnemy",
    "if type == 5 && !usesIllustratedEnemy",
    "if type == 1 && !usesIllustratedEnemy",
    "if type == 2 && !usesIllustratedEnemy",
):
    if guard not in enemy_section:
        errors.append(f"Illustrated enemy has an unguarded prototype overlay: {guard}")
if (root / "project.yml").is_file() and "CODE_SIGNING_ALLOWED: NO" in (root / "project.yml").read_text(encoding="utf-8"):
    errors.append("Device signing must not be disabled in project.yml")
art = (root / "OutpostZero" / "BattlefieldArt.swift").read_text(encoding="utf-8")
if ("room = RoomRules.bounds" not in art or
        'contactEdge.name = "roomContactEdge"' not in art):
    errors.append("Missing room boundary artwork")
if "let entrance = SKShapeNode" in art:
    errors.append("Static horizontal entrance stripe must not return")
if "behind.addChild(" in art:
    errors.append("BattlefieldArt references an undefined behind node")
if "gameplay.addChild(" not in art:
    errors.append("BattlefieldArt must attach its nodes to gameplay")
# Protect the mobile art pass from returning to round terrain stamps and
# evenly spaced left-to-right floor markings.
if "static func terrainShape(width: CGFloat, height: CGFloat, variation: Int)" not in art:
    errors.append("Organic floor silhouette helper missing")
if "let patches: [(CGFloat, CGFloat, CGFloat, CGFloat)]" in art:
    errors.append("Old circular floor patches must not return")
if "SKShapeNode(ellipseOf:" in art:
    errors.append("Large ellipse terrain stamps must not return")
if 'flooded.name = "floodedAmbientBackdrop"' not in art:
    errors.append("World 2 must have its own prerendered maritime surface")
if 'if zone == 1 && selectedWorld.biome == 1' not in scene:
    errors.append("Flooded Outpost must not reuse forest broadleaf props")
if 'room.landscape.makeNode(texture: room.texture)' not in scene:
    errors.append("Toxic Crossing must install the approved room map")
if any((root / "OutpostZero" / "ArtAssets").glob("world2_ground_*.png")) or any(
        (root / "OutpostZero" / "ArtAssets").glob("world2_prop_*.png")):
    errors.append("Retired Toxic Crossing resources must stay out of the app")
if '"BLOCKED"' in scene:
    errors.append("Placeholder BLOCKED UI must not cover rubble obstacles")
if 'decorateRubbleObstacle(shape, size: patch.frame.size)' not in scene:
    errors.append("Rubble collision patches must use dimensional artwork")
# Build 338 replaces scattered procedural litter with one World-1-only owner.
if 'WorldOneEnvironment.make(plan,' not in scene:
    errors.append("World 1 must install its unified authored renderer")
if 'build338_ground_' not in Path("OutpostZero/WorldOneEnvironmentPlan.swift").read_text():
    errors.append("World 1 must use fixed-density authored materials rather than procedural floor marks")
if "let fraction = CGFloat(index + 1) / 13" in scene:
    errors.append("Equidistant horizontal ground marks must not return")
if "upgradeConfirmed ? 35 : 140" in scene:
    errors.append("Legacy upgrade touch bands must not return")
# Regression gate: authored pilot locomotion must be visible in signed builds,
# not silently restricted to simulator-only QA launch arguments.
if "let walkFrame = pilotTraveling && hasAuthoredWalk" not in scene:
    errors.append("Production pilot walking must use authored movement textures")
if "let walkFrame = previewPilotWalk" in scene:
    errors.append("Pilot walk animation must not be gated by simulator previews")
for heading in ("pilotWalkNorthTextures", "pilotWalkSouthTextures", "pilotWalkEastTextures"):
    if heading == "pilotWalkSouthTextures":
        continue  # South art uses pilotWalkPrototypeTextures.
    if heading not in scene:
        errors.append(f"Missing authored pilot walk art: {heading}")
for direction in ("n", "s", "e", "w", "ne", "nw", "se", "sw"):
    for frame in range(4):
        asset = root / "OutpostZero" / "ArtAssets" / f"pilot_walk_{direction}_{frame}.png"
        if not asset.is_file():
            errors.append(f"Missing authored walking frame: {asset.name}")
# Keep the manual TestFlight flow in parity with the simulator workflow:
# otherwise a green debug build can release placeholder artwork.
release_workflow = root / ".github" / "workflows" / "testflight.yml"
if release_workflow.is_file():
    release = release_workflow.read_text(encoding="utf-8")
    for command in ("scripts/generate_forest_art.py", "scripts/generate_pilot_art.py",
                    "scripts/generate_enemy_art.py", "scripts/check_art_sprites.py"):
        if command not in release:
            errors.append(f"TestFlight workflow missing art preparation: {command}")
    if "Exported IPA missing production artwork" not in release:
        errors.append("TestFlight export must verify all bundled artwork")
if not (root / "project.yml").is_file():
    errors.append("Missing XcodeGen project.yml")
if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print(f"Sanity checks passed: {len(sources)} Swift files")
