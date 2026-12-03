# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.0] - 2026-12-03

This release aligns the library with its
[Ruby counterpart](https://github.com/cyril/accept_language.rb): both now
implement the same [specification](SPECIFICATION.md) and pass the same test
vectors.

### Added

- Available language tags can be strings as well as atoms, and both can be
  mixed. `negotiate/2` returns the matching element exactly as it was given,
  so Gettext locales can be passed without converting them to atoms.
- `SPECIFICATION.md`, the normative description of the behavior, and
  `test/vectors.tsv`, the test vectors shared by every implementation.
- The `t:AcceptLanguage.langtag/0` type.
- Doctests are now executed by the test suite.
- ex_doc configuration in `mix.exs`; `CHANGELOG.md` and `SPECIFICATION.md` are
  shipped in the Hex package.

### Removed

- **Breaking**: support for Elixir 1.14 and 1.15, which no longer receive
  security patches. Elixir 1.16 or later is required.

### Changed

- **Breaking**: when several ranges match an available tag, the longest one
  now decides the tag's q-value (the rule of RFC 2616 Section 14.4, dropped
  without replacement by later HTTP revisions). Previously exclusions were
  applied by prefix before any matching, and a less specific range could
  promote a more specific tag. Results change only when a header lists a range
  and one of its prefixes with different q-values, for example:
  - `"en-US, en;q=0"` with `[:"en-US"]` now returns `:"en-US"` (was `nil`)
  - `"en;q=0.9, en-US;q=0.5"` with `[:"en-US", :"en-GB"]` now returns
    `:"en-GB"` (was `:"en-US"`)

  Ties on equal q-values are still broken by declaration order, measured at
  the earliest range that matches the tag with its q-value, so adding a more
  specific range for an already preferred language never demotes it.
- **Breaking**: whitespace is accepted only where the grammar allows it,
  around `,` and `;`. Previously every space and tab was removed before
  parsing, so `e n` was read as `en` and `en;q = 0.8` as `en;q=0.8`. Such
  elements are now ignored.
- **Breaking**: a range listed more than once now has a specified meaning: an
  exclusion (`q=0`) wins over any other occurrence, otherwise the highest
  q-value is retained. For specific ranges this was already the behavior; it
  now applies to the wildcard too (`"*, *;q=0"` previously behaved as `"*"`).
- **Breaking** for callers already violating the `@spec`: `negotiate/2` now
  validates `available_langtags` even when `field` is `nil`. It raises
  `FunctionClauseError` when `available_langtags` is not a list and
  `ArgumentError` when an element is neither an atom nor a string, where it
  previously returned `nil` without looking at the argument. Misuse now
  surfaces on the first request instead of the first request that carries an
  `Accept-Language` header.
- Quality values with a trailing dot and no digits (`q=0.`, `q=1.`) are now
  accepted, as allowed by the `0*3DIGIT` production in RFC 9110 Section 12.4.2.
  They were previously rejected.
- The internal modules were rewritten for simplicity: the parser returns a map
  of unique ranges, and the matcher looks up each available tag and its
  prefixes in that map instead of scanning the ranges. The hand-written
  tokenizer, the sort and the early exit are gone.
- Documentation references updated to RFC 9110, which obsoletes RFC 7231.

### Fixed

- The limit of 50 elements now keeps the **first** 50 elements of the header
  instead of the last 50. Since declaration order is the tie-breaker for equal
  quality values, the earliest elements are the most important ones.
- The Plug example in the README read only the first `Accept-Language`
  header line of a request. It now joins the lines with commas, as HTTP
  allows for list-based fields.
- The README example on variant subtags (`"de-1996, de;q=0.9"`) suggested
  that `de-1996` matches `de-CH-1996`. It does not under Basic Filtering; the
  example has been replaced.

## [0.1.0] - 2026-03-14

### Added

- Initial release: `AcceptLanguage.negotiate/2` with RFC 4647 Basic Filtering,
  quality values, wildcards, exclusions, prefix matching and BCP 47 tags.

[0.2.0]: https://github.com/cyril/accept_language.ex/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/cyril/accept_language.ex/releases/tag/v0.1.0
