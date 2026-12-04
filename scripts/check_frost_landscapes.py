"""Validate all Frost Expanse room textures and their traversable collision traces."""
import argparse
import json
from pathlib import Path

from check_build342_toxic_maps import inspect_map, verify_image


SURVIVAL = {5, 11, 17}
LANDMARKS = {
    1: "glacier_ruin",
    10: "crushers_crucible",
    20: "wyrms_hollow",
    30: "ice_sovereigns_court",
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("bundle", nargs="?", type=Path)
    bundle = parser.parse_args().bundle
    directory = Path(__file__).resolve().parents[1] / "OutpostZero" / "FrostLandscapes"
    source = directory / "frost_room_maps.json"
    traces = json.loads(source.read_text())
    assert [trace["floor"] for trace in traces] == list(range(1, 31))
    assert len({trace["asset"] for trace in traces}) == 30
    assert len({trace["sha256"] for trace in traces}) == 30
    assert {p.stem for p in directory.glob("*.png")} == {trace["asset"] for trace in traces}
    if bundle:
        copies = list(bundle.rglob(source.name))
        assert len(copies) == 1 and copies[0].read_bytes() == source.read_bytes()
    for trace in traces:
        floor, asset = trace["floor"], trace["asset"]
        assert asset.startswith(f"world3_room{floor:02d}_"), (floor, asset)
        if floor in LANDMARKS:
            assert asset == f"world3_room{floor:02d}_{LANDMARKS[floor]}"
        assert not trace["acid"] and len(trace["solid"]) == 3
        assert (trace["width"], trace["height"]) == (1024, 1536)
        verify_image(directory / f"{asset}.png", (1024, 1536), trace["sha256"], bundle)
        inspect_map(trace, survival_floors=SURVIVAL, standard_height=1040, survival_height=1480)
        print(f"Frost floor {floor:02d} checked: {asset}")


if __name__ == "__main__":
    main()
