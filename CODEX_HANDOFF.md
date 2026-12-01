# Outpost Zero — World 2 authored landscape handoff
Target build 342; repository JPaulus04/invasion-front-app; draft PR 28; branch fix/terrain-integration. Last observed baseline 4f1bb93f1814170bf9d2d12f2d36bc3064a45532. Recheck head before changes.

## Assets
30 original PNG candidates, manifest with SHA-256 and fixed room assignments, comparison sheets. Preserve original dimensions and artwork. Room 1 pilot is already integrated; verify its hash before replacing anything. Rooms 10, 20, 30 are Demolition Yard, Mutated Nest, Acid Throne Room. Room 29 Tyrant Approach is intended, subject to campaign verification.

## Integration sequence
1. Locate actual SurvivalEncounterRules and campaign mode schedule; map all 30 candidates to actual encounter types, without changing progression. Manifest blank room assignments are intentionally unresolved.
2. Inspect every asset at full resolution for camera consistency, title overlays, baked characters, duplicate compositions and inaccessible regions. Reject or correct only evidenced defects.
3. Extend AuthoredRoomLandscape and AuthoredRoomGeometry from the existing Room 1 pilot. Use per-room geometry, normalized coordinates and a consistent aspect-preserving transform for artwork and geometry. Never stretch images. Disable procedural static terrain/props/hazard skins only for successfully loaded authored rooms. Preserve dynamic portal, reactor, actors, HUD and effects.
4. Trace visible obstacle footprints and acid polygons individually. Decorative stains are not automatically hazards. Exclude unreachable scenery, behind-tower stream, pits and blocked regions from spawns and drops. Verify connected navigable space, player clearance, enemy pursuit and attackability, safe entry/exit and reactor access.
5. Survival arenas must provide approximately six standard rooms of connected playable area, at unchanged character scale; verify camera travel and texture detail, do not simply stretch a normal arena. Acid tower is unique, not a recurring landmark.
6. Validate every room with focused fixtures and geometry tests; capture representative devices and all boss/defense/survival transitions. Verify no legacy overlays, no exposed edges, no inaccessible enemies or rewards, no performance regression. Visual acceptance >=9/10 per room, with actual screenshots. Do not weaken tests.
7. Commit focused changes to draft branch only. No merge, main changes or TestFlight without user approval. Report remaining failures and evidence.

## Known limitations
Only Room 1 has prior gameplay validation. Other assets are candidates, not integrated rooms. Actual encounter schedule and geometry remain unresolved. This package is ready for Codex to begin integration, not for release.
