"""Summarize signed timing observations without combining measurement methods."""

import argparse
import csv
import math
import statistics
import sys
from collections import defaultdict


COLUMNS = ("run", "kind", "event", "elapsed_s", "device", "error_ms")
KINDS = {"acoustic", "estimated", "simulated"}


def read_samples(stream):
    reader = csv.DictReader(stream)
    if reader.fieldnames is None or not set(COLUMNS).issubset(reader.fieldnames):
        raise ValueError("Expected CSV columns " + ", ".join(COLUMNS))
    groups = defaultdict(lambda: defaultdict(dict))
    for row in reader:
        try:
            run, kind, event, elapsed, device, error = (
                (row[key] or "").strip() for key in COLUMNS
            )
            if not all((run, kind, event, device)) or kind not in KINDS:
                raise ValueError("Missing label or invalid measurement kind")
            t, offset = float(elapsed), float(error)
            if t < 0 or not math.isfinite(t) or not math.isfinite(offset):
                raise ValueError("Non-finite timing or negative elapsed time")
            batch = groups[(run, kind, event)][t]
            if device in batch:
                raise ValueError("Duplicate observation for the same device and time")
            batch[device] = offset
        except (TypeError, ValueError) as exc:
            raise ValueError(f"Line {reader.line_num} — {exc}") from exc
    if not groups:
        raise ValueError("No observations supplied")
    return groups


def summary(values):
    """Absolute median, nearest-rank P95 and maximum. All units are ms."""
    absolute = sorted(abs(value) for value in values)
    size = len(absolute)
    return (
        size,
        statistics.median(absolute),
        absolute[math.ceil(0.95 * size) - 1],
        absolute[-1],
    )


def slope(samples):
    """Least-squares slope of signed error against elapsed time in ms/hour."""
    ts, deviations = zip(*samples)
    t_mean, d_mean = statistics.mean(ts), statistics.mean(deviations)
    variance = sum((t - t_mean) ** 2 for t in ts)
    if variance == 0:
        return None
    covariance = sum((t - t_mean) * (d - d_mean) for t, d in samples)
    return covariance / variance * 3600


def rows(groups, clients):
    for (run, kind, event), batches in sorted(groups.items()):
        devices = {device for batch in batches.values() for device in batch}
        if len(devices) > clients:
            raise ValueError(f"{run} has more than {clients} clients. Split runs at lineup changes.")
        per_device = defaultdict(list)
        spread, omitted = [], 0
        for elapsed, batch in sorted(batches.items()):
            for device, value in batch.items():
                per_device[device].append((elapsed, value))
            if len(batch) < clients:
                omitted += 1
                continue
            # The reference output has signed error 0 by definition.
            offsets = [0.0, *batch.values()]
            spread.append(max(offsets) - min(offsets))
        for device, samples in sorted(per_device.items()):
            errors = [offset for _, offset in samples]
            yield (run, kind, event, "reference", device, *summary(errors),
                   statistics.median(errors), slope(samples), len(batches) - len(errors))
        metrics = summary(spread) if spread else (0, None, None, None)
        yield (run, kind, event, "group_spread", "", *metrics, None, None, omitted)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("observations", help="CSV described in docs/PERFORMANCE.md")
    parser.add_argument("--clients", type=int, required=True,
                        help="number of measured outputs excluding the reference")
    args = parser.parse_args()
    if args.clients <= 0:
        parser.error("Specify at least one client")
    try:
        with open(args.observations, newline="", encoding="utf-8-sig") as source:
            records = list(rows(read_samples(source), args.clients))
    except (OSError, ValueError, csv.Error) as exc:
        parser.error(str(exc))
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(("run", "kind", "event", "metric", "device", "n",
                     "median_abs_ms", "p95_abs_ms", "max_abs_ms",
                     "median_signed_ms", "slope_ms_per_hour", "omitted"))
    for record in records:
        writer.writerow(f"{v:.4f}" if isinstance(v, float) else v for v in record)


if __name__ == "__main__":
    main()
