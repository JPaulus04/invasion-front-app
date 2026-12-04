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


def capture_verified_screenshot(device, path, *, battlefield=False, min_band_entropy=5):
    """Retry a failed read-only capture on the same running encounter."""
    max_attempts = 4 if battlefield else 2
    for attempt in range(1, max_attempts + 1):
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
                if battlefield:
                    frame = image.convert("RGB").resize((120, 240))
                    bands = (frame.crop((6, 75, 114, 108)), frame.crop((6, 155, 114, 221)))
                    # Require the debug-only framebuffer proof, not just a colorful screen.
                    proof = frame.crop((0, 108, 12, 132))
                    pixels = list(proof.getdata())
                    magenta = sum(r > 210 and g < 45 and b > 210 for r, g, b in pixels)
                    cyan = sum(r < 45 and g > 210 and b > 210 for r, g, b in pixels)
                    if min(magenta, cyan) < 2:
                        raise ValueError("Missing authored fixture framebuffer identity")
                    if min(band.entropy() for band in bands) < min_band_entropy:
                        raise ValueError("Gameplay has not replaced the launch surface")
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError, OSError, ValueError) as exc:
            print(f"::warning::Screenshot attempt {attempt} failed: {exc}", flush=True)
            if attempt == max_attempts:
                raise
            time.sleep(2)
            continue
        candidate.replace(path)
        return


def capture_authored_live(device, output):
    """Real auto-fire, movement, damage, rewards, gate entry and Room 2 transition."""
    log = output / "authored-live.log"
    stderr = output / "authored-live-stderr.log"
    failure = None
    try:
        command("xcrun", "simctl", "launch", f"--stdout={log}", f"--stderr={stderr}",
                device, BUNDLE, "-captureAuthoredPilotLive", "-qaMovingRun",
                "-qaSeed", "342", "-qaTicksPerRender", "2", timeout=90)
    except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as exc:
        failure = exc
    try:
        wait_for_log(log, lambda t: "[AUTHORED LIVE] entered room=1" in t, timeout=60)
        wait_for_log(log, lambda t: "[AUTHORED LIVE] combat" in t or "outcome=defeat" in t,
                     timeout=90)
        assert "outcome=defeat" not in log.read_text(errors="replace"), "Pilot defeated before combat capture"
        capture_verified_screenshot(device, output / "authored-live-combat.png")
        wait_for_log(log, lambda t: "[AUTHORED LIVE] completed room=1 entered=2" in t or
                     "outcome=defeat" in t, timeout=180)
        evidence = log.read_text(errors="replace")
        assert "[PHASE4 ROOM] cleared=1" in evidence, "No genuine Room 1 clear"
        assert "[AUTHORED LIVE] completed room=1 entered=2" in evidence, "No genuine portal transition"
        assert "outcome=defeat" not in evidence, "Pilot defeated"
        capture_verified_screenshot(device, output / "authored-live-room02.png")
        for line in evidence.splitlines():
            if "[AUTHORED LIVE]" in line or "[PHASE4 ROOM]" in line:
                print(line, flush=True)
    except (AssertionError, subprocess.SubprocessError) as exc:
        if stderr.exists():
            print(stderr.read_text(errors="replace")[-4000:], flush=True)
        raise exc from failure


def capture_authored_pilot(device, output):
    """Capture real mapped Room 1 fixture states; no campaign replay."""
    import base64
    import io
    for index, state in enumerate(("overview", "entry", "collision", "acid", "gate", "map")):
        pilot_log = output / f"authored-pilot-{state}.log"
        stderr = output / f"authored-pilot-{state}-stderr.log"
        args = ["xcrun", "simctl", "launch"]
        args.append("--terminate-running-process")
        args.extend([f"--stdout={pilot_log}", f"--stderr={stderr}", device,
                     BUNDLE, "-captureAuthoredRoomPilot", f"-authoredPilotState={state}"])
        if state in ("overview", "map"):
            args.append("-authoredPilotOverview")
        failure = None
        try:
            command(*args, timeout=90)
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as exc:
            failure = exc
        try:
            wait_for_log(pilot_log, lambda log: f"[AUTHORED PILOT READY] state={state}" in log, timeout=60)
        except AssertionError as exc:
            if stderr.exists():
                print(stderr.read_text(errors="replace")[-4000:], flush=True)
            raise exc from failure
        path = output / f"authored-pilot-{state}.png"
        capture_verified_screenshot(device, path)
        with Image.open(path) as im:
            im = im.convert("RGB")
            im.thumbnail((500, 750))
            buf = io.BytesIO()
            im.save(buf, format="JPEG", quality=85)
        encoded = base64.b64encode(buf.getvalue()).decode("ascii")
        for start in range(0, len(encoded), 1600):
            print(f"AUTHORED_SIM_THUMB {state} " + encoded[start:start+1600], flush=True)
        print(f"Room 1 {state} runtime fixture captured", flush=True)


def capture_authored_campaign(device, output, floors):
    """Capture authored floors at gameplay scale, with survival camera coverage."""
    pending = [(floor, False) for floor in floors]
    pending.extend((floor, True) for floor in (5, 11, 17) if floor in floors)
    for attempt in (1, 2):
        failures = []
        for floor, far_side in pending:
            name = f"authored-floor-{floor:02d}" + ("-far-side" if far_side else "")
            log = output / f"{name}-launch{attempt}.log"
            stderr = output / f"{name}-launch{attempt}-stderr.log"
            args = ["xcrun", "simctl", "launch", "--terminate-running-process",
                    f"--stdout={log}", f"--stderr={stderr}", device, BUNDLE,
                    f"-captureToxicAuthoredFloor={floor}"]
            if far_side:
                args.append("-toxicCaptureFarSide")
            launch_error = None
            try:
                command(*args, timeout=90)
            except subprocess.SubprocessError as exc:
                launch_error = exc
            try:
                wait_for_log(log, lambda t: f"[TOXIC AUTHORED READY] floor={floor} " in t,
                             timeout=20)
                capture_verified_screenshot(device, output / f"{name}.png", battlefield=True)
                print(f"{name}: captured", flush=True)
            except (AssertionError, subprocess.SubprocessError, OSError, ValueError) as exc:
                error_text = stderr.read_text(errors="replace") if stderr.exists() else ""
                if any(marker in error_text for marker in ("Precondition failed", "Fatal error")):
                    raise AssertionError(f"{name}: application assertion in {stderr}") from exc
                failures.append((floor, far_side))
                print(f"::warning::{name} attempt {attempt}: {launch_error or exc}", flush=True)
        if not failures:
            return
        pending = failures
    raise AssertionError(f"Unverified authored fixtures: {pending}")


def measure_authored_survival(device, output):
    log = output / "authored-survival-performance.log"
    stderr = output / "authored-survival-performance-stderr.log"
    launch_error = None
    try:
        command("xcrun", "simctl", "launch", "--terminate-running-process",
                f"--stdout={log}", f"--stderr={stderr}", device, BUNDLE,
                "-captureBuild341Performance=2", timeout=90)
    except subprocess.SubprocessError as exc:
        launch_error = exc
    try:
        wait_for_log(log, lambda t: "[TOXIC PERFORMANCE READY] room=17" in t and
                     "[BUILD341 PERF] world=2 frames=" in t, timeout=150)
    except AssertionError as exc:
        if stderr.exists():
            print(stderr.read_text(errors="replace")[-4000:], flush=True)
        raise exc from launch_error
    for line in log.read_text(errors="replace").splitlines():
        if "[BUILD341 PERF]" in line:
            print(line, flush=True)
    capture_verified_screenshot(device, output / "authored-survival-performance.png")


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
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--pilot-only", action="store_true")
    mode.add_argument("--performance-only", action="store_true")
    parser.add_argument("--floors", default="1-30")
    args = parser.parse_args()
    floors = set()
    try:
        for item in args.floors.split(","):
            start, _, end = item.partition("-")
            first, last = int(start), int(end or start)
            if not 1 <= first <= last <= 30:
                raise ValueError(item)
            floors.update(range(first, last + 1))
    except ValueError:
        parser.error("--floors must list floors or ranges within 1-30")
    output = Path("authored-pilot-review" if args.pilot_only else "world2-review").resolve()
    output.mkdir(exist_ok=True)
    with focused_simulator("authored-pilot" if args.pilot_only else "world2", output) as device:
        if args.pilot_only:
            # Always retain the staged visual evidence, even if live combat fails.
            # Run live first on a fresh install, then collect the fixture captures.
            live_failure = None
            try:
                capture_authored_live(device, output)
            except Exception as exc:
                live_failure = exc
                print(f"::error::Authored live play failed: {exc}", flush=True)
            capture_authored_pilot(device, output)
            if live_failure is not None:
                raise live_failure
        elif args.performance_only:
            measure_authored_survival(device, output)
        else:
            capture_authored_campaign(device, output, sorted(floors))
            run_encounters(device, output)
