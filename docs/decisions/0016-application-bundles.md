# ADR 0016 — Self-contained application bundles

- Status: Accepted
- Date: 2026-12-28

## Context

An application links SDL3, Cairo, FreeType and HarfBuzz from Homebrew, which need
about 17 more libraries. The example bundles did not include them, so they ran
only on a Mac with the same Homebrew packages.

## Decision

- **`scripts/bundle-macos.sh` copies every library that is not part of macOS** into
  `Contents/Frameworks`, and changes the paths by which they find each other. It
  fails if any path still leads outside the bundle.
- **The libraries stay dynamic.** Static linking would give one file, but Homebrew
  has no static build of all of them, and the LGPL asks that people can replace
  Cairo, GLib and gettext.
- **It is a shell script that uses only tools from Apple's command line tools**,
  which every Dovetail developer has, and is part of the DUB package.
- **`LSMinimumSystemVersion` is the newest version that any part was built for.**
  A lower number would let the application start on a Mac where it may crash.
- **`scripts/test-package.sh` runs the bundle in a sandbox that cannot read
  `/opt/homebrew`**, and first checks that the unbundled application fails there.

## Consequences

- A bundle is about 14 MB with Cairo, and 21 MB with wgpu.
- It needs the macOS version of the Mac that made it. Supporting older versions
  means building the libraries instead of taking them from Homebrew.
- Signing with a Developer ID and notarizing need a paid Apple account. The
  script has the option, but the tests cover only ad-hoc signatures.
