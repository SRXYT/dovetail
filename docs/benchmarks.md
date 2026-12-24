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
