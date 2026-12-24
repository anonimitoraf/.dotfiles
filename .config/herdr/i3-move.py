#!/usr/bin/env python3
import json
import os
import subprocess
import sys

DIRECTIONS = ("left", "right", "up", "down")
HERDR = os.environ.get("HERDR_BIN_PATH", "herdr")


def herdr(*args):
    proc = subprocess.run([HERDR, *args], capture_output=True, text=True)
    try:
        payload = json.loads(proc.stdout or proc.stderr)
    except json.JSONDecodeError:
        raise RuntimeError(f"herdr {' '.join(args)}: {proc.stderr or proc.stdout}")
    if proc.returncode != 0 or "error" in payload:
        raise RuntimeError(f"herdr {' '.join(args)}: {payload}")
    return payload["result"]


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in DIRECTIONS:
        return 2
    direction = sys.argv[1]

    pane_id = os.environ.get("HERDR_ACTIVE_PANE_ID")
    layout_args = ["--pane", pane_id] if pane_id else []
    layout = herdr("pane", "layout", *layout_args)["layout"]
    pane_id = pane_id or layout["focused_pane_id"]

    panes = layout["panes"]
    splits = layout["splits"]
    desired = "right" if direction in ("left", "right") else "down"

    if (
        len(panes) != 2
        or len(splits) != 1
        or layout.get("zoomed")
        or splits[0]["direction"] == desired
        or pane_id not in {p["pane_id"] for p in panes}
    ):
        herdr("pane", "swap", "--pane", pane_id, "--direction", direction)
        return 0

    current_split = splits[0]
    other_id = next(p["pane_id"] for p in panes if p["pane_id"] != pane_id)
    rects = {p["pane_id"]: p["rect"] for p in panes}
    axis = "x" if current_split["direction"] == "right" else "y"
    current_first = rects[pane_id][axis] < rects[other_id][axis]
    old_ratio = current_split.get("ratio", 0.5)
    current_fraction = old_ratio if current_first else 1.0 - old_ratio
    current_becomes_first = direction in ("left", "up")
    ratio = current_fraction if current_becomes_first else 1.0 - current_fraction
    ratio = min(0.9, max(0.1, ratio))

    # pane move always appends the moved pane after its target, so move the
    # other pane when the focused one must end up first.
    if current_becomes_first:
        moved_id, target_id, focus_flag = other_id, pane_id, "--no-focus"
    else:
        moved_id, target_id, focus_flag = pane_id, other_id, "--focus"

    original_tab_id = layout["tab_id"]
    old_direction = current_split["direction"]
    herdr("pane", "move", moved_id, "--new-tab", "--no-focus")
    try:
        herdr(
            "pane",
            "move",
            moved_id,
            "--tab",
            original_tab_id,
            "--target-pane",
            target_id,
            "--split",
            desired,
            "--ratio",
            str(ratio),
            focus_flag,
        )
    except Exception:
        try:
            herdr(
                "pane",
                "move",
                moved_id,
                "--tab",
                original_tab_id,
                "--target-pane",
                target_id,
                "--split",
                old_direction,
                "--ratio",
                str(old_ratio),
                "--focus",
            )
        except Exception:
            pass
        raise
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        sys.stderr.write(f"i3-move: {exc}\n")
        sys.exit(1)
