# AGENTS.md

dgui is a modern declarative GUI framework for D (MIT © 2026 Liam Pegus).
This file tells coding agents and AI-assisted contributors the essentials.
The full rules are in [docs/ai-rules.md](docs/ai-rules.md); read
[docs/architecture.md](docs/architecture.md) before changing structure.

## Commands

```sh
./scripts/check.sh                    # format check + dscanner + tests + builds
./scripts/format.sh                   # format D sources in place
./scripts/coverage.sh                 # tests + coverage gate (>= 90%)
dub test --compiler=ldc2              # unit tests
(cd examples/hello && dub run --compiler=ldc2 -- --frames=60)
(cd examples/events && dub run --compiler=ldc2)
(cd examples/render_demo && dub run --compiler=ldc2 -- --frames=60)
(cd bench && dub run -b release --compiler=ldc2)   # layout + render benchmarks
./scripts/update-goldens.sh           # only after intentional render changes
```

Toolchain is **LDC 1.43.0 (`ldc2`)** on macOS arm64 — not DMD. Do not add
third-party D packages.

## Hard rules

- Use modern D2 idioms only (`writeln`, `std.algorithm`, `std.range`, `!()`
  templates, UFCS). Format with `dfmt`; `-w` turns warnings into errors.
- C headers are imported only inside `src/dgui/internal/c/*.d` (ImportC).
  Never expose C types in the public API; never import C headers elsewhere.
- `SDL_*` token-pasting macros are mirrored as documented `dgui*` constants
  in `dgui.internal.c.sdl` (see `dguiWindowResizable`). When `dgui.internal.c.sdl`
  is imported, C `size_t` shadows D's — use `ulong`/`ptrdiff_t`.
- Every public declaration needs Ddoc and a test; every behavior change needs
  a `unittest` that fails without it. Tests must be deterministic and headless.
- Add `// Copyright (c) 2026 Liam Pegus` + `// SPDX-License-Identifier: MIT`
  to new D files.
- Update `CHANGELOG.md` (`[Unreleased]`), the relevant docs, and an ADR in
  `docs/decisions/` for significant design decisions.
- Current milestone is **M4** (complete); next is M5 (see `docs/roadmap.md`).
- Adding a new public module requires a layering rule in
  `src/dgui/internal/testing/architecture.d`.
- Golden images live in `tests/golden/`; never hand-edit them. Run
  `./scripts/update-goldens.sh`, inspect the PNG diffs, and commit intentional
  changes. Golden tolerance is 8/255 per channel and 1% pixels.

## Layout

- `src/dgui/package.d` — public API entry point
- `src/dgui/internal/c/` — ImportC bindings (internal)
- `examples/hello/` — M0 SDL3 + Cairo spike
- `docs/` — architecture, roadmap, ADRs, AI rules
- `scripts/` — quality gates
