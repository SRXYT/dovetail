# Contributing to Dovetail

Thanks for helping build Dovetail. This project values clear APIs, thorough tests,
good documentation, and long-term maintainability.

## Ground rules

- **License:** by contributing you agree your contribution is licensed under
  the project's MIT License (inbound = outbound). Sign off your commits with
  `git commit -s` (Developer Certificate of Origin).
- **Conduct:** participation is governed by [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
- **Security:** report vulnerabilities privately as described in
  [SECURITY.md](SECURITY.md).
- **AI-assisted work is welcome.** Read [docs/ai-rules.md](docs/ai-rules.md)
  first; you remain responsible for understanding and verifying anything you
  submit.

## Development setup (macOS arm64)

```sh
brew install ldc dub sdl3 cairo freetype harfbuzz dfmt dscanner
git clone <repository-url> dovetail && cd dovetail
./scripts/check.sh
```

`./scripts/check.sh` runs every quality gate: formatting, lint, unit tests,
library build, and example build. Set `DOVETAIL_SMOKE=1` to also launch the hello
window for three frames.

## Making a change

1. Open or reference an issue for anything non-trivial so design can be
   discussed first.
2. Create a topic branch from `main`.
3. Implement the change in the smallest coherent scope. Keep the public API
   surface as small as possible.
4. Add or update tests (see below).
5. Update documentation: Ddoc on any public symbol you add or change;
   `docs/architecture.md` if structure or data flow changes; an ADR in
   `docs/decisions/` for significant design decisions; a cookbook/guide page
   when behavior changes; a `CHANGELOG.md` entry under `[Unreleased]` for
   every user-visible change.
6. Run `./scripts/check.sh` and make sure it is green.
7. Commit with a signed-off commit (`git commit -s`) and open a pull request.
   Fill in the PR template, including which quality gates you ran.

## Coding standards

- **Formatting:** run `./scripts/format.sh` (dfmt with the repository
  `.editorconfig`) before committing; `./scripts/format.sh --check` verifies.
- **Lint:** `dscanner --styleCheck src examples` must be clean.
- **Warnings are errors** (`-w` is enabled for the library and examples).
- **Attributes:** pure-D modules start with `@safe:`; layout and render hot
  paths are `@nogc` where the roadmap requires. Keep unsafe code (C interop)
  inside `dovetail.internal.c.*`, `dovetail.platform.*`, and renderer backends.
- **Module dependencies:** follow the layering rules in
  [docs/architecture.md](docs/architecture.md). Architecture tests enforce
  them from M1.
- **C interop:** use the ImportC modules under `src/dovetail/internal/c/`; never
  add third-party D binding packages (see
  [ADR 0002](docs/decisions/0002-importc-binding-strategy.md)), never expose
  C types publicly.
- **License header:** every D source file begins with:
  ```d
  // Copyright (c) 2026 Liam Pegus
  // SPDX-License-Identifier: MIT
  ```
- **Documentation:** use Ddoc (`///`) for every public declaration, including
  parameters and return values where non-obvious. Documentation builds must
  stay warning-free.

## Testing requirements

Every change needs tests appropriate to its risk:

- New pure-D logic: `unittest` blocks in the module (or an adjacent test
  module) covering normal, boundary, and error cases.
- Layout/widget behavior: exact rect assertions and headless widget tests
  (from M5 via `dovetail.testing`).
- Rendering: golden-image tests with documented tolerance and the
  `--update-goldens` workflow (from M4).
- Bug fixes: a regression test that fails before the fix and passes after.
- Tests must be deterministic: no wall-clock sleeps, no unseeded randomness,
  no dependence on a visible window or display server.

Coverage is tracked from M1. New code is expected to keep the core/layout/
reactive modules at high coverage (target ≥ 90% lines); reviewers may ask for
tests when a branch is uncovered.

## Documentation requirements

Developer-facing tools depend on documentation as much as code. A change is
not complete until:

- public API changes have Ddoc, and
- user-visible behavior has a guide/cookbook/changelog note.

## AI-assisted contributions

See [docs/ai-rules.md](docs/ai-rules.md). In short: constrain the model to
modern D2 idioms, give it the repository's interfaces, let it run
`./scripts/check.sh` after every unit, and review every generated line.
Generated code is held to the same standards as hand-written code.

## Releases and compatibility

While Dovetail is pre-1.0, the public API may change between minor versions.
After 1.0, Dovetail follows Semantic Versioning: public API removals require a
deprecation cycle (`deprecated` attribute + changelog + migration note).
The compiler baseline and Tier 1 platform are documented in the README and
may only be raised deliberately, with a changelog note.
