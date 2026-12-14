# Quest 3 OVR Metrics recording - December 13, 2026

## Preserved sources

- Main recording: [quest3-20261213-125309.csv](quest3-20261213-125309.csv).
  Original device filename: `com.moonwho101.dungeonstomp#GodotApp-20261213_125309.csv`.
  Device modification time: December 13, 2026, 13:21.
- Preceding short session: [quest3-20261213-125239.csv](quest3-20261213-125239.csv).
  It contains 12 samples covering 12 seconds and is not included in the statistics below.
- Source directory: `/sdcard/Android/data/com.oculus.ovrmonitormetricsservice/files/CapturedMetrics/`.
- Device identified by ADB as Quest 3. Raw CSV files were copied without modification.
- Main CSV size: 698,147 bytes.
- Main CSV SHA-256: `324716E623E20C5B41E5B40DB7A02E5FBD455178F6BE8AC76C0D647AC7CD410F`.

## Recorded duration and settings

The main recording contains 1,696 approximately one-second samples. Its final relative
timestamp is 1,696,000 ms: **28 minutes 16 seconds**, not the approximately 40 minutes
reported for the overall play session. There are no inter-sample gaps greater than
1.1 seconds. The available logs do not explain the difference in duration.

All main-session samples report:

- Display refresh: **72 Hz**.
- Eye buffers: **2100 x 2200**.
- Render scale: **125** (1.25x).
- Dynamic foveation enabled.

## Application FPS

| Metric | Result |
|---|---:|
| Arithmetic mean of OVR FPS samples | **62.59 FPS** |
| Timestamp-weighted mean | **62.59 FPS** |
| Median | **63 FPS** |
| 5th percentile | **50 FPS** |
| Minimum / maximum | **12 / 73 FPS** |
| Samples below 60 FPS | **656 / 1,696 (38.68%)** |
| Approximate represented time below 60 FPS | **655.9 seconds (10m 56s)** |
| Longest consecutive sub-60 run | **21 seconds** |
| Longest run's relative interval | **13m 35s to 13m 56s** |

The OVR `average_frame_rate` field is already an aggregate sampled metric. These are
statistics of those samples, not raw per-frame timings or a guarantee of actual
per-frame minima. Percentiles use nearest rank on sorted samples.

For represented durations, each row is weighted by the difference between its
`Time Stamp` and the previous timestamp, starting at zero. Interval boundaries
are approximate because the FPS readings are sampled aggregates.

## GPU and thermal evidence

| Metric | Result |
|---|---:|
| App GPU time, mean | **14.19 ms** |
| App GPU time, median | **14.27 ms** |
| App GPU time, p95 / p99 | **17.97 / 19.30 ms** |
| App GPU time, maximum | **33.12 ms** |
| GPU utilization, mean / median | **94.83% / 98%** |
| CPU utilization, mean / maximum | **31.81% / 75%** |
| Reported battery temperature, start / end | **27 / 51 C** |

At 72 Hz the frame interval is **13.89 ms**. App GPU time often exceeds this,
and GPU utilization is very high: this is strong evidence of GPU-bound rendering
in the recorded experience. It does not isolate lights, glare, normal maps,
resolution, or another GPU contributor.

CPU utilization is not a measurement of main-thread execution time. The CSV's
main/render-thread CPU-time fields are zero/unavailable, not proof of zero CPU cost.
Battery temperature is not GPU junction temperature; its increase alone does not
prove thermal throttling.

| Relative segment | Samples | Mean FPS | Mean app GPU time |
|---|---:|---:|---:|
| First 10 minutes | 600 | **63.20** | **13.96 ms** |
| Next 10 minutes | 600 | **64.05** | **13.69 ms** |
| Remaining 8m 16s | 496 | **60.09** | **15.06 ms** |

Later performance is worse, but changing gameplay workload and temperature are
confounded. A fixed repeatable route is needed to determine the cause.

## Interpretation and next measurement

The game is running around **63 FPS on average at a 72 Hz display refresh**, with
substantial stretches below 60. This recording does **not establish a Meta store
performance pass**.

The CSV has no reliable scene/loading/menu annotations, so do not label every low
sample as a gameplay violation: loading, fades, system overlays and recording
exceptions need separate identification. The 28m 16s capture also cannot establish
performance for the entire reported 40-minute play session.

Next, compare the same dense-lighting/combat route with lamp lights, lamp glare,
normal maps and render scale changed one at a time using the opt-in diagnostics.
Keep release visual defaults unchanged until those comparisons identify the cost.
Run a complete policy-length validation after optimization, including Quest 3S.
