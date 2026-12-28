# Roadmap

Dovetail is pre-1.0. The core is complete and in use by the example
applications; the public API may still change between minor versions. What has
been built so far is recorded in the [milestone history](milestones.md) and the
[changelog](../CHANGELOG.md).

## Before a first release

- [ ] Self-contained application bundles, so that a packaged app runs on a Mac
      without Homebrew.
- [ ] A tagged release and a package on the DUB registry.

## Next

- [ ] Linux x86_64, then Windows x86_64.
- [ ] Screen readers: connect the existing semantics tree to the accessibility
      API of the operating system.
- [ ] Font fallback per glyph, including emoji.
- [ ] Native application menus.

## Later

- [ ] Virtualized lists with rows of different heights.
- [ ] Popup date and time pickers.
- [ ] Drag and drop between widgets.
- [ ] Multiple windows.
- [ ] Right-to-left text and complete Unicode line breaking.
- [ ] SVG images.

Mobile and web targets are not planned.

## Definition of done

Every change comes with tests, Ddoc on public symbols, a changelog entry,
updated guides where behavior changes, and an
[ADR](decisions/README.md) for significant design decisions.
