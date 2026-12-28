# ADR 0005 — Rendering, text, and golden images (M4)

- Status: Accepted
- Date: 2026-12-24

## Context

M4 makes the display list real: a renderer backend must draw shapes, text,
gradients, transforms, clips, and images; the text subsystem must shape with
HarfBuzz, rasterize with FreeType, and wrap lines; and rendering changes need
reviewable visual regression coverage. The API must still leave room for the
M6 GPU backend to replace Cairo without changing callers.

## Decision

### Cairo reference backend + SDL presentation

- `dovetail.render.cairo.CairoRenderer` implements the public `Renderer`
  interface in two modes:
  - **Offscreen** (`new CairoRenderer()`): renders into an ARGB32 image
    surface backed by a `ubyte[]` buffer; `savePng(path)` writes the frame;
    `framePixels`/`framePixelSize` (package-scoped) expose pixels for golden
    tests.
  - **On screen** (`new CairoRenderer(platform, vsync)`): renders into the
    same image buffer and presents it through an SDL3 streaming texture in
    the `SdlPlatform` window (`SDL_CreateRenderer`, `SDL_UpdateTexture`,
    `SDL_RenderTexture`, `SDL_RenderPresent`), with `SDL_SetRenderVSync`
    controlling pacing. `close()` destroys SDL/Cairo resources and must be
    called before closing the platform.
- Frames are logical-pixel display lists; `beginFrame(pixelSize, dpr)`
  creates a physical-pixel surface, clears it, and applies `dpr` with
  `cairo_scale`, so shapes and text render sharply at HiDPI resolutions.
- Display list extensions in M4:
  - `Paint` supports solid colors and linear gradients (`GradientStop`s).
  - `pushTransform(Mat2D)` / `popTransform()`; `Mat2D` (2D affine) lives in
    `dovetail.geometry`. Clip and transform pushes share a nested state stack in
    the backend and must be balanced within one `draw` call.
  - `drawText(ShapedText, origin, paint)` stores shaped glyph runs; renderers
    never receive raw strings. `drawText` accepts `const ShapedText` via a
    trusted read-only view helper because `ShapedText` holds a `FontFace`
    reference used as a glyph-cache key (the display list never mutates it).
  - `drawImage(imageId, srcRect, dstRect)` uses backend-owned image handles
    registered with `CairoRenderer.addImage(width, height, rgba)` (RGBA8
    input premultiplied into Cairo ARGB32). Surface patterns use
    `CAIRO_EXTEND_PAD` so bilinear filtering does not fade image borders.
- Errors are reported as `RenderException` (invalid frame lifecycle, SDL
  failures, bad image data). Unknown image IDs and non-positive rectangles
  are skipped defensively; unbalanced push state is asserted in debug builds
  and restored safely.

### Text: FreeType + HarfBuzz through ImportC

- `dovetail.internal.c.freetype` (`public import freetype;`) and
  `dovetail.internal.c.harfbuzz` (public imports the project shim
  `src/dovetail/internal/c/harfbuzz_shim.h`, which includes `<harfbuzz/hb.h>` and
  `<harfbuzz/hb-ot.h>`) complete the C binding layer. HarfBuzz's header
  `hb-ot.h` has a hyphen and cannot be named by a D module identifier, hence
  the tiny MIT-licensed shim header; `hb_ot_font_set_funcs` enables OpenType
  shaping without depending on `hb-ft`.
- `dovetail.text`:
  - `FontFace.load(path)` loads the font with FreeType (`FT_New_Face`) and
    creates a scaled HarfBuzz font (`hb_blob_create_from_file` → face →
    font, `hb_ot_font_set_funcs`, scale set to upem). Missing/broken fonts
    raise `TextException`.
  - `shapeText(TextStyle, text, maxWidth)` shapes each line with HarfBuzz
    (glyph IDs, x/y advances and offsets scaled to logical pixels), wraps
    greedily at ASCII spaces with hard breaks inside over-long words at UTF-8
    codepoint boundaries, honors `\n` (and strips `\r` before it), and returns
    a `ShapedText` containing positioned `PlacedGlyph`s, width, height
    (lines × font line height), and the first baseline. Empty input returns a
    zero-sized glyph-free result. Full UAX #14 line breaking and bidi are out
    of scope for 0.1.
  - `FontFace.rasterizeGlyph(glyphId, sizePx)` sets the FreeType pixel size
    (cached per integer pixel height), loads/renders the glyph with
    `FT_LOAD_RENDER`, and returns a `GlyphBitmap` (8-bit coverage, left/top
    bearings, dimensions; empty for whitespace). Non-gray FreeType pixel
    modes are treated as empty bitmaps.
- Cairo text rendering caches A8 alpha surfaces per (face cache id, integer
  **physical** pixel height, glyph id) and draws each glyph with
  `cairo_mask_surface` in the paint's solid color. Glyph bitmaps are
  rasterized at `text.size * devicePixelRatio` and drawn under an inverse-DPR
  local scale with pen/baseline snapped to the physical pixel grid, so
  Retina/HiDPI text is true 2x-resolution glyphs blitted 1:1 (not logical-size
  bitmaps stretched by Cairo's DPR transform). Gradient text paints fall back
  to the paint's solid color in M4. The cache is cleared on `close()`.

### Golden-image testing

- `dovetail.internal.testing.golden.expectGolden(name, renderer)` compares the
  renderer's frame with `tests/golden/<name>.png`:
  - generated by Cairo (`cairo_surface_write_to_png`); decoded with
    `cairo_image_surface_create_from_png` (no new PNG decoder dependency);
  - per-pixel maximum channel difference tolerance: **8/255**;
  - allowed mismatched pixels: **1%** of the image;
  - size mismatch always fails.
- `scripts/update-goldens.sh` runs `DOVETAIL_UPDATE_GOLDENS=1 dub test` to rewrite
  goldens; docs require inspecting the PNGs and committing intentional
  changes. CI runs the comparison mode only. Goldens depend on the pinned
  Cairo/FreeType/HarfBuzz versions; intentional upgrades regenerate them.
- Test font: DejaVu Sans (`tests/fonts/DejaVuSans.ttf`, test-only; license in
  `tests/fonts/LICENSE_DEJAVU.txt`) is committed so goldens are deterministic
  across machines and OS font updates. It is not part of the Dovetail library.
- Scenes (`dovetail.internal.testing.render_tests`): `shapes.png` covers
  gradients, rounded fills/strokes, strokeRect, clipping, rotation via
  `Mat2D`, and images; `text.png` covers shaping, Unicode (em dash, check
  mark), wording wrapping, and layout; `text_hidpi.png` renders the same text
  scene at DPR 2 into 520×248 physical pixels.

### Demo and benchmark

- `examples/render_demo` presents an animated frame combining gradients,
  rounded rectangles, clipped content, shaped text, and orbiting transformed
  dots through `SdlPlatform` + `CairoRenderer` (real window on macOS arm64;
  `--frames=N` for bounded runs; runs under `SDL_VIDEO_DRIVER=dummy` in
  headless smoke checks).
- `bench/` records a render microbenchmark alongside the layout benchmark:
  300 frames at 1280×720 physical pixels (640×360 logical @ 2x) with
  gradients, rounded shapes, two shaped text runs, and a clip took 841.7 ms
  total, **2.81 ms/frame** in release LDC.

## Consequences

- Rendering and text are fully functional on macOS arm64 with pure system
  libraries; no new D packages or LGPL bindings were added.
- Cairo text rasterization is CPU-side; subpixel positioning/color glyphs
  and GPU glyph atlases are M6 concerns. The display-list contract (logical
  pixels, shaped glyph runs, nested transforms/clips) is the compatibility
  surface the GPU backend must satisfy.
- Golden tests are deterministic on a pinned toolchain but intentionally
  tolerate small anti-aliasing/library-version differences; they are not a
  cross-version pixel-exact hash.
- DejaVu Sans adds a permissive test-only font asset to the repository and
  is documented in THIRD_PARTY_LICENSES.md.
