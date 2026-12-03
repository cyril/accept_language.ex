# AcceptLanguage

[![CI](https://github.com/cyril/accept_language.ex/actions/workflows/elixir.yml/badge.svg?branch=main)](https://github.com/cyril/accept_language.ex/actions)
[![Hex Version](https://img.shields.io/hexpm/v/accept_language.svg)](https://hex.pm/packages/accept_language)
[![Hex Docs](https://img.shields.io/badge/hex-docs-lightgreen.svg)](https://hexdocs.pm/accept_language/)
[![Elixir](https://img.shields.io/badge/elixir-~>_1.16-blueviolet.svg)](https://elixir-lang.org/)
[![License](https://img.shields.io/hexpm/l/accept_language.svg)](https://github.com/cyril/accept_language.ex/blob/main/LICENSE)

A lightweight, zero-dependency Elixir library for parsing the `Accept-Language` HTTP header field.

This implementation conforms to:

- [RFC 9110 Section 12.5.4](https://www.rfc-editor.org/rfc/rfc9110#section-12.5.4) — Accept-Language header field definition
- [RFC 9110 Section 12.4.2](https://www.rfc-editor.org/rfc/rfc9110#section-12.4.2) — Quality values syntax
- [RFC 4647 Section 3.3.1](https://www.rfc-editor.org/rfc/rfc4647#section-3.3.1) — Basic Filtering matching scheme
- [BCP 47](https://www.rfc-editor.org/info/bcp47) — Tags for Identifying Languages

Its behavior is defined by a [specification](SPECIFICATION.md) and a set of test vectors shared with the [Ruby implementation](https://github.com/cyril/accept_language.rb): both return the same result for the same input.

## Installation

Add `accept_language` to your list of dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:accept_language, "~> 0.2.0"}
  ]
end
```

## Usage

`AcceptLanguage.negotiate/2` takes the value of the header and the languages your application supports. It returns the supported language the user prefers, or `nil` when none is acceptable:

```elixir
AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", [:en, :da])
# => :da

AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", [:fr, :de])
# => nil

AcceptLanguage.negotiate(nil, [:en, :da]) || :en
# => :en  (no header: fall back to a default)
```

The supported languages are atoms or strings. The result is one of them, exactly as given:

```elixir
AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", ["en", "da"])
# => "da"
```

No part of the header is ever turned into an atom.

## Behavior

### Quality values

Quality values (q-values) indicate relative preference, ranging from `0` (not acceptable) to `1` (most preferred). When omitted, the default is `1`.

```elixir
AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", [:en, :da])
# => :da       (q=1 beats q=0.8)

AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", [:en, :"en-GB"])
# => :"en-GB"  (q=0.8 beats q=0.7)
```

Per RFC 9110 Section 12.4.2, a q-value has at most three decimal places: `0`, `0.7`, `0.85`, `1.000`. A trailing dot without digits (`0.`, `1.`) is allowed by the grammar and accepted.

### Basic Filtering

A language range matches a language tag if, in a case-insensitive comparison, it exactly equals the tag, or if it exactly equals a prefix of the tag such that the first character following the prefix is `-` (RFC 4647 Section 3.3.1).

```elixir
AcceptLanguage.negotiate("zh", [:"zh-TW"])
# => :"zh-TW"  ("zh" matches "zh-TW")

AcceptLanguage.negotiate("zh", [:zhx])
# => nil  ("zh" does not match "zhx", a different language)

AcceptLanguage.negotiate("zh-TW", [:zh])
# => nil  (a specific range does not match a less specific tag)

AcceptLanguage.negotiate("de-de", [:"de-DE-1996"])
# => :"de-DE-1996"

AcceptLanguage.negotiate("de-de", [:"de-Latn-DE"])
# => nil  ("de-de" is not a prefix of "de-Latn-DE")
```

### Longest match

When several ranges match the same tag, the longest one decides the tag's q-value, so that a specific range overrides a general one.

```elixir
AcceptLanguage.negotiate("en-US, en;q=0", [:"en-GB", :"en-US"])
# => :"en-US"  ("en-US" takes q=1 from its own range, "en-GB" takes q=0 from "en")

AcceptLanguage.negotiate("en;q=0.9, en-US;q=0.5", [:"en-US", :"en-GB"])
# => :"en-GB"  ("en-US" takes q=0.5 from its own range, "en-GB" takes q=0.9 from "en")
```

This is the rule RFC 2616 Section 14.4 spelled out ("the quality value of the longest language-range in the field that matches the language-tag"). Later revisions of HTTP dropped the sentence without replacing it.

### Wildcards

The wildcard `*` matches every tag and counts as the shortest range: it only speaks for the tags no other range matches.

```elixir
AcceptLanguage.negotiate("de, *;q=0.5", [:ja])
# => :ja  (matched by the wildcard)

AcceptLanguage.negotiate("de, *;q=0.5", [:ja, :de])
# => :de  ("de" has q=1, "ja" has q=0.5)
```

### Exclusions

A q-value of `0` marks a language as not acceptable. It applies to the tags the range matches, unless a longer range claims them (see [Longest match](#longest-match)).

```elixir
AcceptLanguage.negotiate("*, en;q=0", [:en, :"en-GB"])
# => nil  (English is excluded, with its variants)

AcceptLanguage.negotiate("*, en;q=0", [:en, :ja])
# => :ja

AcceptLanguage.negotiate("*, en;q=0, en-GB", [:en, :"en-GB"])
# => :"en-GB"  ("en-GB" is the longest match and takes q=1)
```

### Ties

Among acceptable tags, the highest q-value wins. When several tags share it, the one whose range comes first in the header wins:

```elixir
AcceptLanguage.negotiate("en;q=0.8, fr;q=0.8", [:fr, :en])
# => :en  (declared first)

AcceptLanguage.negotiate("fr;q=0.8, en;q=0.8", [:en, :fr])
# => :fr  (declared first)
```

A tag is ranked by the earliest range that matches it with its q-value, so adding a more specific range for a language the header already prefers never demotes that language. If a tie remains, the order of the available languages decides:

```elixir
AcceptLanguage.negotiate("en, fr, en-US", [:fr, :"en-US"])
# => :"en-US"  (q=1 was stated for "en-US" by "en", first in the header)

AcceptLanguage.negotiate("en", [:"en-GB", :"en-US"])
# => :"en-GB"  (same range, same q-value: first available)
```

### Case insensitivity

Matching ignores case, and the result keeps the case of the available tag:

```elixir
AcceptLanguage.negotiate("EN-GB", [:"en-gb"])
# => :"en-gb"

AcceptLanguage.negotiate("en-gb", ["EN-GB"])
# => "EN-GB"
```

### Repeated ranges

HTTP gives no meaning to a range listed more than once. A single occurrence is retained: an exclusion (`q=0`) if there is one, otherwise the highest q-value.

```elixir
AcceptLanguage.negotiate("en;q=0, fr, en", [:en, :fr])
# => :fr  (the exclusion of "en" wins)

AcceptLanguage.negotiate("en;q=0.5, fr;q=0.8, en;q=0.9", [:en, :fr])
# => :en  ("en" is considered at q=0.9)

AcceptLanguage.negotiate("*, *;q=0", [:fr])
# => nil
```

### Malformed elements

The header comes from the client and is handled as untrusted bytes. An element that does not follow the grammar is ignored, and the rest of the header is still used. This is the case when:

- its language range is not a valid basic language range (`en_US`, `123`, `toolongprimary`, any non-ASCII character)
- its q-value is out of range, has more than three decimals, or is abbreviated (`1.5`, `0.1234`, `.5`)
- its q-value is empty (`en;q=`), or it carries anything but a single weight (`en;q=0.8;q=0.1`, `en;level=1`)
- it contains whitespace where the grammar allows none (`e n`, `en;q= 0.8`); spaces and tabs are only allowed around `,` and `;`

```elixir
AcceptLanguage.negotiate("en;q=, fr;q=0.5", [:en, :fr])
# => :fr  ("en;q=" is ignored; it does not default to q=1)
```

### Limits

Two limits bound the work done for a single header. They are far above legitimate usage (browsers send 2 to 10 ranges in under 200 bytes):

- a header longer than 4096 bytes is treated as absent, and `negotiate/2` returns `nil`
- only the first 50 elements of a header are considered

### BCP 47 language tags

Script, region and variant subtags are supported:

```elixir
# Script subtags
AcceptLanguage.negotiate("zh-Hant, zh-Hans;q=0.9", [:"zh-Hans-CN", :"zh-Hant-TW"])
# => :"zh-Hant-TW"

# Variant subtags
AcceptLanguage.negotiate("de-CH-1996, de-CH;q=0.9", [:"de-CH", :"de-CH-1996"])
# => :"de-CH-1996"
```

The available tags are not validated: they are compared as they are. A tag such as the Gettext locale `pt_BR`, which no language range can equal or prefix, can only be matched by `*`.

## Integration with Phoenix

Create a module plug that negotiates the locale from the `Accept-Language` header and configures Gettext for the current request.

Place the file in `lib/my_app_web/plugs/locale.ex`:

```elixir
defmodule MyAppWeb.Plugs.Locale do
  import Plug.Conn

  @locales Gettext.known_locales(MyAppWeb.Gettext)

  def init(default), do: default

  def call(conn, default) do
    # A request may carry the header on several lines: join them with commas.
    header = conn |> get_req_header("accept-language") |> Enum.join(",")
    locale = AcceptLanguage.negotiate(header, @locales) || default

    Gettext.put_locale(MyAppWeb.Gettext, locale)
    assign(conn, :locale, locale)
  end
end
```

Then add it to the `:browser` pipeline in `lib/my_app_web/router.ex`:

```elixir
pipeline :browser do
  plug :accepts, ["html"]
  plug :fetch_session
  plug :fetch_live_flash
  plug :put_root_layout, html: {MyAppWeb.Layouts, :root}
  plug :protect_from_forgery
  plug :put_secure_browser_headers
  plug MyAppWeb.Plugs.Locale, "en"
end
```

The default locale (`"en"`) is used when the header is absent or matches none of the known locales. The list of supported locales is read from Gettext at compile time, so adding a translation makes it available for negotiation.

> **Note:** This plug does not depend on Phoenix — it uses only `Plug.Conn` and can be used in any Plug-based application. Remove the `Gettext.put_locale/2` call if your application does not use Gettext.

## Standards compliance

### Supported specifications

| Specification | Description | Status |
|---------------|-------------|--------|
| RFC 9110 §12.5.4 | Accept-Language header field | ✅ Supported |
| RFC 9110 §12.4.2 | Quality values (qvalues) | ✅ Supported |
| RFC 9110 §5.6.3 | Optional whitespace (OWS) | ✅ Supported |
| RFC 4647 §2.1 | Basic Language Range syntax | ✅ Supported |
| RFC 4647 §3.3.1 | Basic Filtering scheme | ✅ Supported |
| RFC 2616 §14.4 | Longest matching range decides a tag's q-value | ✅ Followed (the rule was dropped from later HTTP revisions without replacement) |
| BCP 47 | Language tag structure | ✅ Supported |

RFC 9110 obsoletes [RFC 7231](https://www.rfc-editor.org/rfc/rfc7231), which itself obsoleted [RFC 2616](https://www.rfc-editor.org/rfc/rfc2616). The header syntax is unchanged across these revisions.

### Not implemented

| Specification | Description | Reason |
|---------------|-------------|--------|
| RFC 4647 §2.2 | Extended Language Range | Not used by HTTP |
| RFC 4647 §3.3.2 | Extended Filtering | Not used by HTTP |
| RFC 4647 §3.4 | Lookup scheme | Design choice — Basic Filtering is the scheme HTTP has always described |

## Documentation

- [API documentation on HexDocs](https://hexdocs.pm/accept_language)
- [Specification](SPECIFICATION.md) and [test vectors](https://github.com/cyril/accept_language.ex/blob/main/test/vectors.tsv) shared with the Ruby implementation
- [RFC 9110 — HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110)
- [RFC 4647 — Matching of Language Tags](https://www.rfc-editor.org/rfc/rfc4647)
- [BCP 47 — Tags for Identifying Languages](https://www.rfc-editor.org/info/bcp47)

## See also

- [accept_language.rb](https://github.com/cyril/accept_language.rb) — Ruby equivalent of this library

## Versioning

This library follows [Semantic Versioning 2.0](https://semver.org/).

## License

Available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
