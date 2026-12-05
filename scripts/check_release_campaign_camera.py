"""Release-config simulator evidence for the actual four-world campaign renderer."""
import json
from pathlib import Path
from run_phase4_simulator import BUNDLE, command, focused_simulator
from check_world2_simulator import wait_for_log, capture_verified_screenshot

ROOT = Path(__file__).resolve().parents[1]

def main():
    output = Path("release-campaign-review").resolve()
    output.mkdir(exist_ok=False)
    toxic = {r["floor"]: r["asset"] for r in json.loads(
        (ROOT / "OutpostZero/ToxicLandscapes/toxic_room_maps.json").read_text())}
    toxic[1] = "world2_room01_authored"
    frost = {r["floor"]: r["asset"] for r in json.loads(
        (ROOT / "OutpostZero/FrostLandscapes/frost_room_maps.json").read_text())}
    with focused_simulator("release-campaign-camera", output) as device:
        for world in range(1, 5):
            for floor in (1, 5, 10, 12, 30):
                stem = f"world{world}-room{floor:02d}"
                log = output / f"{stem}.log"
                stderr = output / f"{stem}-stderr.log"
                command("xcrun", "simctl", "launch", "--terminate-running-process",
                        f"--stdout={log}", f"--stderr={stderr}", device, BUNDLE,
                        f"-captureReleaseCampaign={world}-{floor}", timeout=90)
                root = {1: "build338World", 2: "authoredRoomLandscape",
                        3: "authoredRoomLandscape", 4: "authoredIronWorld"}[world]
                asset = {2: toxic, 3: frost}.get(world, {}).get(floor, root)
                expected = f"[RELEASE CAMPAIGN READY] world={world} floor={floor} root={root} asset={asset} "
                wait_for_log(log, lambda s: expected in s, timeout=45)
                capture_verified_screenshot(device, output / f"{stem}.png", battlefield=True)
                print(next(line for line in log.read_text().splitlines() if expected in line), flush=True)

if __name__ == "__main__":
    main()
