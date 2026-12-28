# Design decisions

Architecture decision records (ADRs) explain significant choices: the context,
the decision and its consequences. Add one, with the next number, when a change
affects the structure, a dependency or the public API in a lasting way.

| ADR | Decision |
| --- | -------- |
| [0001](0001-license-mit.md) | License: MIT |
| [0002](0002-importc-binding-strategy.md) | C bindings via ImportC inside `dovetail.internal.c` |
| [0003](0003-toolchain-baseline.md) | Toolchain baseline (macOS arm64) |
| [0004](0004-platform-backend-sdl3.md) | Platform backend: SDL3 |
| [0005](0005-renderer-text-and-goldens.md) | Rendering, text, and golden images |
| [0006](0006-ui-runtime-widgets-and-testing.md) | UI runtime, widgets, custom-widget protocol, and testing toolkit |
| [0007](0007-gpu-backend-animations-images-debug.md) | GPU backend (wgpu-native), animations, image decoding, debug overlay |
| [0008](0008-extended-widgets-and-overlays.md) | Extended widgets, overlays, text editing, lists, and pickers |
| [0009](0009-app-essentials-resources-and-editing.md) | App essentials: fonts, shortcuts, lifecycle, dialogs, resources, editing |
| [0010](0010-persistent-component-state.md) | Persistent component state |
| [0011](0011-custom-title-bars.md) | Custom title bars |
| [0012](0012-widget-polish-and-motion.md) | Widget polish, motion and icons |
| [0013](0013-drawing-during-live-resize.md) | Drawing while the window is resized |
| [0014](0014-text-editor-support.md) | Support for text editors |
| [0015](0015-dub-package.md) | Dovetail as a DUB package |
| [0016](0016-application-bundles.md) | Self-contained application bundles |
