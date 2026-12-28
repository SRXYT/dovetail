# ADR 0002 — C bindings via ImportC inside `dovetail.internal.c`

- Status: Accepted
- Date: 2026-12-24

## Context

Dovetail depends on four C libraries on macOS arm64: SDL3 (windowing/input),
Cairo (2D rendering), and later FreeType and HarfBuzz (text). We need to call
them from D while keeping the public API free of C types and keeping
maintenance and licensing simple.

Options considered:

1. **Third-party D bindings (`bindbc-sdl`, etc.)** — mature, but
   `bindbc-sdl` 2.4.4 is licensed LGPL-3.0-or-later and pulls in
   `bindbc-common` / `bindbc-loader`. That adds a copyleft dependency to a
   permissively licensed framework and means maintaining or tracking
   external packages for every C library.
2. **Hand-written `extern(C)` declarations** — no extra dependency, but a
   large, error-prone maintenance burden that drifts from upstream headers.
3. **Project-owned C shim compiled with clang** — robust but adds a C
   toolchain step, headers, and build complexity.
4. **ImportC (D frontend compiles C headers directly)** — zero binding code
   to maintain, headers stay upstream, and LDC 1.43.0 supports it natively on
   arm64.

## Decision

Use **ImportC** in dedicated internal binding modules:

```
src/dovetail/internal/c/sdl.d      -> public import SDL3.SDL;
src/dovetail/internal/c/cairo.d    -> public import cairo;
src/dovetail/internal/c/freetype.d -> public import freetype;   (M4)
src/dovetail/internal/c/harfbuzz.d -> public import hb;         (M4)
```

Build flags live in the root `dub.json`:

- `-I=<dir>` for each header location so ImportC resolves the module name
  (e.g. `-I=/opt/homebrew/include`, `-I=/opt/homebrew/include/cairo`,
  `-I=/opt/homebrew/include/freetype2/freetype`,
  `-I=/opt/homebrew/include/harfbuzz`).
- `-P-I<dir>` so the C preprocessor finds nested includes.
- `libs`: `SDL3`, `cairo` (plus `freetype`, `harfbuzz` from M4).

### Spike verification (M0)

`ldc2 1.43.0` compiled and ran a D program that imported all four headers and
called `SDL_GetVersion`, `cairo_image_surface_create`, `FT_Init_FreeType`, and
`hb_buffer_create` against the Homebrew arm64 libraries. `examples/hello`
then created a 720x440 logical window (1440x880 physical pixels at 2x DPR),
rendered 60+ animated frames via Cairo, and exited cleanly.

### Known ImportC constraints and rules

- **Header-cwd package collisions:** importing `freetype/freetype.h` as
  `freetype.freetype` fails because `freetype` is both a package and a module
  name. Point `-I=` at the leaf directory and `import freetype;` / `import hb;`
  instead (as shown above).
- **Token-pasting macros:** `SDL_WINDOW_RESIZABLE` expands through
  `SDL_UINT64_C(...)` which ImportC cannot fold in expression position.
  Mirror such values as documented D enum constants in the binding module
  (e.g. `dovetailWindowResizable`, `dovetailWindowHighPixelDensity`) and keep a
  comment naming the original macro.
- **`size_t` alias collision:** importing SDL brings C `size_t` into scope,
  shadowing D's. Internal code casts through `ulong`/`ptrdiff_t` rather than
  using a bare `size_t`.
- **Quarantine:** only `dovetail.internal.*` and renderer/platform backends may
  import `dovetail.internal.c.*`. Public API never exposes C types, pointers, or
  aliases.

## Consequences

- No D binding dependencies, no extra LGPL code; only the system C libraries
  are used (see [THIRD_PARTY_LICENSES.md](../../THIRD_PARTY_LICENSES.md)).
- System headers are the source of truth; updating a C library is a version
  bump, not a binding refresh.
- We depend on LDC's ImportC frontend and its preprocessor flags. Any future
  DMD support on Tier 1 hardware must be re-validated against these headers
  before claiming DMD compatibility.
- ImportC quirks are contained in a small set of wrapper modules and
  documented above.
