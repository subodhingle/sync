# SyncWave measurement report template

Copy this form per test run. Leave missing observations blank or mark them **unmeasured**. No result in this template represents a device test.

## Run record

| Field | Record |
| --- | --- |
| Run ID, date, operator alias | |
| App revision and build mode | |
| Host alias, OS and model | |
| Client aliases, OS and models | |
| Group size requested and actually connected | |
| Transport, router or hotspot, band, internet disabled | |
| Source format, duration, sample rate, channels and transfer mode | |
| Routes, speaker models, room, distances and listening position | |
| Manual offsets and calibration method | |
| Measurement instrument, common sample rate and uncertainty | |
| Relative observation interval and run duration | |
| Power settings, screen state, battery start and finish | |
| Excluded observations and reason | |

Keep each route, calibration state and group composition in a separate run. Do not include personal identifiers, credentials, filenames or recordings.

## Results

Use separate tables for measured acoustic arrivals, software estimates and simulation. Use absolute errors for the distribution and preserve signed errors for bias and drift. For each simultaneous observation the reference has zero signed error. The group spread is the latest arrival minus the earliest across **all** outputs including the reference. This can exceed the largest individual absolute reference error. Include missed or late starts and incomplete observations in failure counts.

### Acoustic arrivals from a common recording clock

| Event and device or group | Valid / attempted | Median abs (ms) | P95 abs (ms) | Maximum abs (ms) | Signed bias (ms) | Drift (ms/h) |
| --- | --- | --- | --- | --- | --- | --- |
| Start | | | | | | |
| Resume | | | | | | |
| Seek | | | | | | |
| Late join | | | | | | |
| Steady playback | | | | | | |
| Reconnect | | | | | | |

### Software estimates from the sync dashboard

| Device | Samples | Median abs (ms) | P95 abs (ms) | Maximum abs (ms) | RTT P95 (ms) | Jitter (ms) | Clock skew (ppm) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| | | | | | | | |

### Simulated timing only

| Scenario, seed, loss, skew and latency | Samples | Median abs (ms) | P95 abs (ms) | Maximum abs (ms) | Model assumptions |
| --- | --- | --- | --- | --- | --- |
| | | | | | |

### Reliability and responsiveness

| Metric | Result |
| --- | --- |
| Selection to completion of file transfer | |
| Transfer complete to all devices READY | |
| All devices READY to first audible output | |
| Preparation time once data is available | |
| Underruns, missed commands and audible artifacts | |
| Disconnect detection and recovery times | |
| Late join success count and time to converge | |
| Sixty-minute drift, uncertainty and interruptions | |
| Battery change, thermal state and memory | |
| Maximum stable group size observed | |

## Calculating timing summaries

Install Python 3.10 or later. Save local observations as UTF-8 CSV with this header.

```csv
run,kind,event,elapsed_s,device,error_ms
```

- `run` identifies a constant lineup and measurement configuration.
- `kind` is `acoustic`, `estimated` or `simulated`. The script keeps them separate.
- `event` groups comparable observations, for example `start` or `steady`. Use different labels for simultaneous, sequential and geometry-corrected observations.
- `elapsed_s` is relative to the beginning of the run. Give all phones in a simultaneous observation the **same** value. Distinct observations must have distinct times.
- `device` is a client alias. Do not enter a reference row. For five total phones, supply four client rows per observation.
- `error_ms` is signed milliseconds relative to the reference. Positive means later. Use measured arrivals as described in [the physical checklist](DEVICE_TESTS.md). Do not insert zeroes for missing samples.

Run from the project root with the actual count of clients excluding the reference.

```sh
python scripts/timing_report.py observations.csv --clients 4 > summary.csv
python -B scripts/test_timing_report.py
```

The script outputs a per-client median absolute error, nearest-rank P95, maximum absolute error, median signed error and least-squares slope of signed error over time. It also outputs group spread for complete batches and counts omitted observations. Report entirely missing batches separately because the script cannot infer them. Interpret slope on steady, continuous runs. Seek, route changes and reconnects can distort it. Small samples make P95 coarse.

## Interpretation

Evaluate the engineering goals on stable LAN with built-in speakers first. Report the fraction of **measured** group spreads below 10 ms and below 5 ms, plus uncertainty and worst cases. A measurement whose uncertainty overlaps a threshold cannot establish that threshold. Document 1–3 second preparation separately from transfer time. Check for trends over a full hour and test groups of two through ten. For external speakers, compare uncalibrated and calibrated distributions at the same listener position. Record all deviations, regressions and unresolved issues. Software or simulated measurements alone cannot establish acoustic performance.
