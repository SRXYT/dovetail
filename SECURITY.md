# Security policy

## Supported versions

Dovetail is pre-1.0 and has no released versions yet. Once releases exist, only
the latest release on `main` will receive security fixes.

## Reporting a vulnerability

Please do **not** open a public issue for security problems. Report them
privately through GitHub's private vulnerability reporting on the repository
(**Security → Report a vulnerability**), or contact the maintainer, Liam
Pegus, through the repository's listed contact options.

Include:

- a description of the issue and its impact,
- steps to reproduce or a proof of concept,
- affected commit/version and platform,
- any suggested mitigation.

You can expect an acknowledgement within a few days. We aim to agree on a
disclosure timeline (typically up to 90 days) and credit reporters in the
release notes unless you prefer to stay anonymous.

## Scope

In scope:

- memory-safety bugs in Dovetail code, including `@safe` guarantee violations,
- bugs in the C interop layer (`dovetail.internal.c.*`) that could lead to memory
  corruption or undefined behavior,
- once parsers are added (image decoding, font loading, text input), crashes,
  hangs, or memory corruption triggered by untrusted input,
- vulnerabilities in the build, packaging, or documentation site.

Out of scope:

- issues that exist only in the upstream system libraries (SDL3, Cairo,
  FreeType, HarfBuzz) — report those upstream, though we still want to know
  if they affect Dovetail,
- denial of service by an application against itself through its own UI code,
- vulnerabilities requiring an already-compromised local machine.
