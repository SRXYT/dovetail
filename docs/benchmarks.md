# Benchmarks

Benchmarks are tracked to catch performance regressions in the core. Run them
in release mode with LDC and record results here with the environment details.

## Environment

- Machine: Apple Silicon (arm64), macOS 27.3
- Compiler: LDC 1.43.0, `-b release --compiler=ldc2`
- Date: 2026-12-24

## Layout microbenchmark (`bench/`)

Command:

```sh
cd bench && dub run -b release --compiler=ldc2
```

Workload: ~582 nodes arranged as a tight 1280x720 tree of nested
`Padding`, `Column`, `Row`, `Expanded`, and `SizedBox` nodes. Each pass is
one `measure` + `arrange` of the whole tree, including the per-pass allocation
of cached child size arrays.

| Date       | Nodes | Passes | Total    | Average per pass |
| ---------- | ----- | ------ | -------- | ---------------- |
| 2026-12-24 | ~582  | 2000   | 16.75 ms | 8.4 µs           |

Notes:

- Baseline recorded at the end of M2 (2026-12-24). Numbers are machine
  specific; compare only runs from the same hardware.
- Optimization opportunities for later: reuse child-size buffers in `Flex` /
  `Stack` to remove per-pass allocations, and store layout data in flat arrays.

## Render microbenchmark (`bench/`, run together with layout)

Command (same run as the layout benchmark):

```sh
cd bench && dub run -b release --compiler=ldc2
```

Workload: 300 frames rendered offscreen through `CairoRenderer` at
1280x720 physical pixels (640x360 logical pixels at DPR 2). Each frame
records a background gradient, rounded card fill/stroke, 12 rounded chips,
two shaped text runs (title at 32px and wrapped body at 16px from DejaVu
Sans), and a clipped gradient bar.

| Date       | Frames | Resolution | Total    | Average per frame |
| ---------- | ------ | ---------- | -------- | ----------------- |
| 2026-12-24 | 300    | 1280x720 @2x | 841.7 ms | 2.81 ms           |

Notes:

- Baseline recorded at the end of M4. Glyph rasterization is cached after
  the first frame; per-frame cost is Cairo path/gradient rasterization plus
  glyph mask composition.
- The layout benchmark rerun in the same invocation measured 9.3 µs/pass
  (vs 8.4 µs at M2), within normal run-to-run noise on a shared machine.
