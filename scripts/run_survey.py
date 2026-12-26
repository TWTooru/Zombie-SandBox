"""Runs tests/survey.tscn over many seeds and checks the whole-game targets.

Usage: python3 scripts/run_survey.py --godot <path> --seeds 24 --days 100 --infected 0
"""

from __future__ import annotations

import argparse
import json
import os
import statistics
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FIRST_SEED = 20261221


def run_one(godot: str, seed: int, days: int, infected: int) -> dict:
    command = [godot, "--headless", "--path", str(ROOT), "res://tests/survey.tscn", "--",
               f"--seed={seed}", f"--days={days}", f"--infected={infected}"]
    done = subprocess.run(command, capture_output=True, text=True)
    output = done.stdout + done.stderr
    lines = [line for line in done.stdout.splitlines() if line.startswith("SURVEY ")]
    if done.returncode != 0 or "SCRIPT ERROR" in output or not lines:
        raise RuntimeError(f"seed {seed} failed:\n{output[-3000:]}")
    return json.loads(lines[-1][len("SURVEY "):])


def verdict(ok: bool, text: str) -> None:
    print(f"  [{'PASS' if ok else 'FAIL'}] {text}")


def report_life(runs: list[dict], days: int) -> None:
    for run in runs:
        humans = run["humans"]
        print(f"seed {run['seed']}: day1 {humans[0]} d20 {humans[min(19, len(humans) - 1)]} "
              f"d40 {humans[min(39, len(humans) - 1)]} end {humans[-1]} | first starved d{run['first_starved']} "
              f"| extinct d{run['extinct_day']} | food {run['food'][0]}->{run['food'][-1]} | deaths {run['deaths']}")
        print(f"    raids {run['raids']}/{run['raids_called']} (deadly {run['raids_deadly']}) thefts {run['thefts']} "
              f"risings {run['risings']} overthrows {run['overthrows']} exiles {run['exiles']} "
              f"strongholds stood {run['stood']} collapsed {run['collapsed']}")


def check_peace(runs: list[dict]) -> None:
    alive = [r for r in runs if not r["extinct_day"]]
    in_range = sum(1 for r in runs if 60 <= r["humans"][-1] <= 300)
    ends = sorted(r["humans"][-1] for r in alive) or [0]
    both = sum(1 for r in runs if r["stood"] and r["collapsed"])
    raids = sum(r["raids"] for r in runs)
    deadly = sum(r["raids_deadly"] for r in runs)
    deaths = sum(sum(r["deaths"].values()) for r in runs)
    by_people = sum(r["deaths"].get("killed_by_people", 0) for r in runs)
    print("\nPeaceful targets (3b spec, section 10):")
    verdict(len(alive) >= 22, f"10: towns still alive: {len(alive)}/{len(runs)} (need 22)")
    verdict(in_range >= 20, f"10: 60-300 alive on day 100 in {in_range}/{len(runs)} runs (need 20)")
    verdict(ends[-1] >= 2 * ends[0], f"11: survivors differ between runs: {ends[0]}..{ends[-1]} (need max >= 2 x min)")
    verdict(both >= 20, f"12: a stronghold that stood and one that fell from within: {both}/{len(runs)} runs (need 20)")
    share = deadly / raids if raids else 0.0
    verdict(0.10 <= share <= 0.35, f"13: raids that cost a life: {deadly}/{raids} = {share:.0%} (need 10%..35%)")
    share = by_people / deaths if deaths else 0.0
    verdict(0.03 <= share <= 0.25, f"13: deaths by human hands: {by_people}/{deaths} = {share:.0%} (need 3%..25%)")
    for key in ("raids", "thefts", "overthrows", "exiles", "stood", "collapsed"):
        print(f"  median {key} per run: {statistics.median(r[key] for r in runs)}")
    print(f"  alive at the end: min {ends[0]}, median {statistics.median(ends)}, max {ends[-1]}")
    starved = [r["first_starved"] for r in runs]
    print(f"  first starvation on day {min(starved)}..{max(starved)}")


def check_outbreak(runs: list[dict], days: int) -> None:
    """Upper-floor targets: spec 2026-12-27, section 10, items 11 to 13."""
    wiped = [r["extinct_day"] or days for r in runs]
    bites = sum(r["flee_bites"] for r in runs)
    toward = sum(r["flee_bites_toward"] for r in runs)
    share = toward / bites if bites else 0.0
    print("\nOutbreak targets (upper floors spec, items 11-13):")
    verdict(statistics.median(wiped) > 26, f"median day the town falls: {statistics.median(wiped)} (need > 26)")
    verdict(share < 0.15, f"bitten while running at the biter: {toward}/{bites} = {share:.0%} (need < 15%)")
    fallen = sum(1 for r in runs if r["extinct_day"])
    verdict(fallen <= 6, f"towns that fell: {fallen}/{len(runs)} (need at most 6)")
    lingering = sum(1 for r in runs if len(r["zombies"]) > 29 and r["zombies"][29] > 0)
    verdict(lingering >= 8, f"zombies still about on day 30: {lingering}/{len(runs)} runs (need 8)")
    fled = sum(r["fled_upstairs"] for r in runs)
    for key, text in (("fled_upstairs_lived", "alive the next day"), ("fled_upstairs_died", "lost up there")):
        count = sum(r[key] for r in runs)
        share = count / fled if fled else 0.0
        verdict(share >= 0.15, f"ran upstairs and {text}: {count}/{fled} = {share:.0%} (need 15%)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--godot", required=True)
    parser.add_argument("--seeds", type=int, default=24)
    parser.add_argument("--days", type=int, default=100)
    parser.add_argument("--infected", type=int, default=0)
    parser.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 4) - 3))
    parser.add_argument("--out", type=Path, help="also save the raw results as JSON")
    args = parser.parse_args()

    seeds = range(FIRST_SEED, FIRST_SEED + args.seeds)
    with ThreadPoolExecutor(args.jobs) as pool:
        runs = list(pool.map(lambda s: run_one(args.godot, s, args.days, args.infected), seeds))
    if args.out:
        args.out.write_text(json.dumps(runs))
    report_life(runs, args.days)
    if args.infected:
        check_outbreak(runs, args.days)
    else:
        check_peace(runs)


if __name__ == "__main__":
    sys.exit(main())
