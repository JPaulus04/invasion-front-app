"""Run focused Debug encounters in the compiled Outpost Zero app."""

from pathlib import Path
import re
import subprocess
import time
from PIL import Image

from run_phase4_simulator import BUNDLE, command, focused_simulator


def wait_for_log(path, check, timeout=45):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        log = path.read_text(errors="replace") if path.exists() else ""
        if check(log):
            return
        time.sleep(0.25)
    raise AssertionError(f"Missing expected simulator events in {path}\n{log}")


def capture_verified_screenshot(device, path):
    """Retry a failed read-only capture on the same running encounter."""
    for attempt in (1, 2):
        candidate = path.with_name(f"{path.stem}-attempt{attempt}.png")
        try:
            command("xcrun", "simctl", "io", device, "screenshot",
                    str(candidate), timeout=55)
            with Image.open(candidate) as image:
                if image.format != "PNG" or image.width <= 0 or image.height <= image.width:
                    raise ValueError("Expected portrait PNG from the active simulator")
                image.verify()
            with Image.open(candidate) as image:
                image.load()
                colors = image.convert("RGB").resize((120, 200)).getcolors(24000)
                if not colors or len(colors) <= 200:
                    raise ValueError("Screenshot has no usable rendered surface")
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError, OSError, ValueError) as exc:
            print(f"::warning::Screenshot attempt {attempt} failed: {exc}", flush=True)
            if attempt == 2:
                raise
            time.sleep(2)
            continue
        candidate.replace(path)
        return


def capture_authored_pilot(device, output):
    """Capture only the real Room 1 presentation, independently of boss tests."""
    pilot_log = output / "authored-pilot.log"
    stderr = output / "authored-pilot-stderr.log"
    failure = None
    try:
        command("xcrun", "simctl", "launch",
                f"--stdout={pilot_log}", f"--stderr={stderr}",
                device, BUNDLE, "-captureAuthoredRoomPilot", timeout=90)
    except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as exc:
        failure = exc
    # A simctl timeout does not prove the app never launched. Observe the
    # original process and preserve its evidence; never blindly relaunch.
    try:
        wait_for_log(pilot_log, lambda log: "[AUTHORED PILOT READY]" in log, timeout=60)
    except AssertionError as exc:
        if stderr.exists():
            print(stderr.read_text(errors="replace")[-4000:], flush=True)
        raise exc from failure
    path = output / "authored-pilot-room01.png"
    capture_verified_screenshot(device, path)
    # A compact copy in CI logs allows visual review even when the connector
    # can list binary artifacts but cannot retrieve their image bytes.
    import base64
    import io
    with Image.open(path) as im:
        im = im.convert("RGB")
        im.thumbnail((500, 750))
        encoded_image = io.BytesIO()
        im.save(encoded_image, format="JPEG", quality=85)
    encoded = base64.b64encode(encoded_image.getvalue()).decode("ascii")
    for start in range(0, len(encoded), 1600):
        print("AUTHORED_SIM_THUMB " + encoded[start:start+1600], flush=True)
    print("Room 1 frozen presentation captured; collision unverified", flush=True)


def run_encounters(device, output):
    encounters = [
        (10, "corrosionravager", r"sweep.*charge"),
        (20, "blighthydra", r"head_left.*head_center.*head_right.*root_strike"),
        (30, "toxictyrant", r"sequence=attack.*sequence=slam"),
        (9, "venomspitter", r"hidden.*emerge.*attack.*retreat.*relocate.*emerge"),
        (6, "toxindrone", r"drone shot=1.*drone shot=2.*drone shot=3.*drone shot=1"),
    ]
    for room, enemy, events in encounters:
        log_path = output / f"{room}-{enemy}.log"
        command("xcrun", "simctl", "launch", "--terminate-running-process",
                f"--stdout={log_path}", f"--stderr={output / f'{room}-stderr.log'}",
                device, BUNDLE, f"-captureWorldTwoRoom={room}", timeout=90)
        expected_spawn = f"room={room} enemy={enemy}" + (" target=1\n" if room in (10, 20, 30) else "")
        wait_for_log(log_path, lambda log: (
            expected_spawn in log and
            (room != 10 or "all eight manifests and frames loaded" in log) and
            re.search(events, log, re.DOTALL)
        ))
        capture_verified_screenshot(device, output / f"{room}-{enemy}.png")
        print(f"Room {room}: {enemy} passed", flush=True)


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--pilot-only", action="store_true")
    args = parser.parse_args()
    output = Path("authored-pilot-review" if args.pilot_only else "world2-review").resolve()
    output.mkdir(exist_ok=True)
    with focused_simulator("authored-pilot" if args.pilot_only else "world2", output) as device:
        if args.pilot_only:
            capture_authored_pilot(device, output)
        else:
            run_encounters(device, output)
