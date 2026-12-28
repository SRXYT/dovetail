# ADR 0001 — License: MIT

- Status: Accepted
- Date: 2026-12-24

## Context

Dovetail is a library meant for other programmers to build desktop applications
with. The license must be permissive enough for closed-source and open-source
adoption, easy to understand, and compatible with links against system C
libraries (SDL3, Cairo, FreeType, HarfBuzz).

Options considered:

- **MIT** — permissive, universally recognized; requires the copyright and
  permission notice in copies and substantial portions.
- **BSL-1.0** — permissive; D ecosystem convention (Phobos); explicitly
  exempts compiled binaries from notice requirements, but less familiar
  outside the D/C++ community.
- **Apache-2.0** — permissive with an express patent grant; more formal
  (NOTICE file, change statements).
- **MPL-2.0 / LGPL / GPL** — copyleft variants; rejected as they add
  adoption friction for a UI framework that applications embed.

## Decision

Dovetail is released under the **MIT License**, copyright © 2026 **Liam Pegus**.

- Every source file starts with:
  ```d
  // Copyright (c) 2026 Liam Pegus
  // SPDX-License-Identifier: MIT
  ```
- `dub.json` records `"license": "MIT"`, `"authors": ["Liam Pegus"]`, and the
  copyright line.
- Contributions are accepted under the same license (inbound = outbound)
  with a DCO `Signed-off-by` trailer; no separate CLA.
- End users distributing binaries should include the copyright notice and
  permission text (for example in an about box, `LICENSES` file, or docs);
  the License page on the docs site will spell this out.
- Dependencies are dynamically linked system libraries and keep their own
  licenses; see [THIRD_PARTY_LICENSES.md](../../THIRD_PARTY_LICENSES.md).

## Consequences

- Maximum familiarity and frictionless use in both open and closed source
  projects.
- No express patent grant (same as BSL-1.0 and BSD); acceptable for this
  project. If that changes, a future major version may relicense with
  contributor agreement.
- Contributors must not paste code under incompatible licenses into the
  repository.
