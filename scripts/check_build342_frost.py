"""Capture the production Frost renderer, enemies and portal approach on iOS."""
import argparse
from pathlib import Path

from check_world2_simulator import capture_verified_screenshot, wait_for_log
from run_phase4_simulator import BUNDLE, command, focused_simulator


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--floors", default="1-30")
    inputs = parser.parse_args()
    selections = set()
    for part in inputs.floors.split(","):
        first, _, last = part.partition("-")
        selections.update(range(int(first), int(last or first) + 1))
    assert selections and selections <= set(range(1, 31))
    output = Path("build342-frost-review").resolve()
    output.mkdir(exist_ok=True)
    entries = [str(room) for room in sorted(selections)]
    gates = [f"{room}-gate" for room in (7, 8, 9, 17, 29) if room in selections]
    failures = []
    with focused_simulator("build342-frost", output) as device:
        for fixture in entries + gates:
            log = output / f"frost-{fixture}.log"
            stderr = output / f"frost-{fixture}-stderr.log"
            try:
                command("xcrun", "simctl", "launch", "--terminate-running-process",
                        f"--stdout={log}", f"--stderr={stderr}", device, BUNDLE,
                        f"-captureFrostAuthoredFloor={fixture}", timeout=90)
                wait_for_log(log, lambda text: f"[FROST AUTHORED READY] fixture={fixture} " in text)
                capture_verified_screenshot(device, output / f"frost-{fixture}.png",
                                            battlefield=True, min_band_entropy=4)
            except Exception as error:
                failures.append(fixture)
                print(f"::error::Frost fixture {fixture}: {error}", flush=True)
                if stderr.exists():
                    print(stderr.read_text(errors="replace")[-4000:], flush=True)
    if failures:
        raise RuntimeError("Frost fixtures failed: " + ", ".join(failures))
    print(f"Frost captured {len(entries)} encounters and {len(gates)} portal approaches.")


if __name__ == "__main__":
    main()
