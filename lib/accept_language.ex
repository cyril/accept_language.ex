# SPDX-License-Identifier: MIT

defmodule AcceptLanguage do
  @moduledoc """
  Negotiates a language from the `Accept-Language` HTTP header field
  ([RFC 9110 Section 12.5.4](https://www.rfc-editor.org/rfc/rfc9110#section-12.5.4)).

  `negotiate/2` takes the value of the header and the languages your
  application supports, and returns the supported language the user prefers:

      iex> AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", [:en, :da])
      :da

      iex> AcceptLanguage.negotiate("da, en-GB;q=0.8, en;q=0.7", ["en", "fr"])
      "en"

      iex> AcceptLanguage.negotiate("ja, zh;q=0.9", [:en, :fr])
      nil

  The library has no dependencies, keeps no state, and never turns a part of
  the header into an atom.

  ## Rules

    * **Matching.** A language range matches a tag it equals, or that it
      prefixes at a hyphen: `en` matches `en` and `en-US`, not `eng`
      (Basic Filtering,
      [RFC 4647 Section 3.3.1](https://www.rfc-editor.org/rfc/rfc4647#section-3.3.1)).
      The comparison ignores case. `*` matches every tag.
    * **Quality.** When several ranges match a tag, the longest one decides
      its quality value, so that a specific range overrides a general one.
      `*` is the shortest range.
    * **Exclusion.** A tag with a quality of `0`, or that no range matches,
      is never returned.
    * **Selection.** The tag with the highest quality wins. Ties go to the
      range declared first in the header, then to the tag listed first in
      the available languages.

  For example:

      iex> AcceptLanguage.negotiate("en-US, en;q=0", [:"en-GB", :"en-US"])
      :"en-US"

      iex> AcceptLanguage.negotiate("*, en;q=0", [:en, :fr])
      :fr

      iex> AcceptLanguage.negotiate("fr;q=0.8, en;q=0.8", [:en, :fr])
      :fr

  ## Robustness

  The header is sent by the client, so it is handled as untrusted bytes:

    * an element that does not follow the grammar (an invalid range, an
      invalid quality value, whitespace where none is allowed) is ignored,
      and the rest of the header is still used;
    * a header longer than 4096 bytes is treated as absent;
    * only the first 50 elements of a header are considered.

  The complete behavior, including repeated ranges and the exact tie-breaking
  rule, is defined in the
  [specification](https://github.com/cyril/accept_language.ex/blob/main/SPECIFICATION.md)
  shared with the
  [Ruby implementation](https://github.com/cyril/accept_language.rb).
  """

  alias AcceptLanguage.Matcher
  alias AcceptLanguage.Parser

  @typedoc """
  A language tag supported by the application, such as `:en`, `:"pt-BR"` or
  `"zh-Hant-TW"`.
  """
  @type langtag :: atom() | String.t()

  @doc """
  Returns the element of `available_langtags` that best matches the
  `Accept-Language` header value `field`, or `nil` when none is acceptable.

  `field` is the value of the header, or `nil` when the request has none. A
  request may carry the header on several lines, which are to be joined with
  commas: with Plug, pass
  `Enum.join(Plug.Conn.get_req_header(conn, "accept-language"), ",")`.

  `available_langtags` lists the languages the application supports, as
  atoms or strings. The result is one of its elements, exactly as given:

      iex> AcceptLanguage.negotiate("EN-gb", ["en-GB", "fr"])
      "en-GB"

      iex> AcceptLanguage.negotiate("fr-CH, fr;q=0.9", [:fr, :"fr-CH"])
      :"fr-CH"

      iex> AcceptLanguage.negotiate("de, *;q=0.5", [:ja])
      :ja

      iex> AcceptLanguage.negotiate(nil, [:en, :fr])
      nil

  Use `||` to fall back to a default language:

      iex> AcceptLanguage.negotiate("ja", ["en", "fr"]) || "en"
      "en"

  ## Errors

  The arguments are checked on every call, including when `field` is `nil`,
  so that a misuse shows up on the first request:

    * `ArgumentError` if `field` is neither a string nor `nil`
    * `ArgumentError` if an element of `available_langtags` is neither an
      atom nor a string, or is `nil`
    * `FunctionClauseError` if `available_langtags` is not a list
  """
  @spec negotiate(String.t() | nil, [langtag()]) :: langtag() | nil
  def negotiate(field, available_langtags) when is_list(available_langtags) do
    field
    |> Parser.parse()
    |> Matcher.call(available_langtags)
  end
end
