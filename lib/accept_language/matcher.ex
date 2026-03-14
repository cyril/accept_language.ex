# SPDX-License-Identifier: MIT

defmodule AcceptLanguage.Matcher do
  @moduledoc false

  # Implements the Basic Filtering matching scheme defined in
  # RFC 4647 Section 3.3.1. Takes parsed language preferences (from `Parser`)
  # and determines the optimal language choice from a set of available languages.
  #
  # ## Matching process
  #
  # 1. **Quality values**: Higher q-values indicate stronger user preference
  # 2. **Declaration order**: Tie-breaker when q-values are equal
  # 3. **Prefix matching**: `en` matches `en-US`, `en-GB`, etc.
  # 4. **Wildcards**: `*` matches any otherwise unmatched language
  # 5. **Exclusions**: Languages with `q=0` are explicitly unacceptable
  #
  # ## Internal module
  #
  # This module is used internally by `AcceptLanguage.negotiate/2`.
  # Use `AcceptLanguage.negotiate/2` instead of calling this module
  # directly.
  #
  # See: https://www.rfc-editor.org/rfc/rfc4647#section-3.3.1

  # The wildcard character that matches any language not explicitly listed.
  # Per RFC 4647 Section 3.3.1, it has special semantics in HTTP: it matches
  # any language not matched by other ranges in the header.
  @wildcard "*"

  # The hyphen byte value used as subtag delimiter in BCP 47 language tags.
  # Per RFC 4647 Section 3.3.1, prefix matching must respect hyphen
  # boundaries: `en` matches `en-US` but not `eng`.
  @hyphen_byte ?-

  @doc """
  Finds the best matching language from available options.

  ## Algorithm

  1. Partition ranges in a single pass: excluded (q=0) vs preferred (q>0)
  2. Sort preferred ranges by descending quality value (stable sort
     preserves declaration order for equal qualities)
  3. Compute the explicit preferred list (preferred minus wildcard)
  4. Validate that all available tags are atoms
  5. Downcase each available tag once, filtering out tags matching any
     excluded range via prefix match (all subsequent comparisons use
     downcased strings to avoid repeated allocations)
  6. Iterate preferred ranges in descending quality order:
     - Wildcard: return the first available tag not matched by any explicit
       preferred range
     - Specific range: return the first available tag matching via exact
       or prefix match
  7. Return `nil` if no acceptable match exists

  The returned atom preserves the exact form passed in `available_langtags`.

  ## Parameters

    * `languages_range` — Ordered list of `{downcased_tag, quality}` tuples
      where quality is an integer 0–1000, as returned by
      `AcceptLanguage.Parser.parse/1`. List order represents declaration
      order from the Accept-Language header.
    * `available_langtags` — List of atoms representing supported languages

  ## Complexity

  Time: O(n log n + p x a) where n = length(languages_range),
  p = preferred count, a = available count. Dominated by sorting when n
  is large, by matching when a is large. Wildcard matching uses a
  `MapSet` for O(1) exact-match short-circuit, reducing the constant
  factor in practice. In typical use, all factors are small constants
  (typical headers have 2–5 ranges, applications support 5–20 locales).
  Space: O(n + a) for the sorted preferred list, explicit set, and
  downcased available tags.

  ## Raises

    * `ArgumentError` if any element in `available_langtags` is not an atom

  ## Examples

      iex> AcceptLanguage.Matcher.call([{"en", 1000}, {"fr", 800}], [:en, :fr, :de])
      :en

      iex> AcceptLanguage.Matcher.call([{"en", 1000}], [:"en-US", :"en-GB"])
      :"en-US"

      iex> AcceptLanguage.Matcher.call([{"*", 500}, {"en", 0}], [:en, :fr])
      :fr

  """
  @spec call([{String.t(), non_neg_integer()}], [atom()]) :: atom() | nil
  def call(languages_range, available_langtags)
      when is_list(languages_range) and is_list(available_langtags) do
    # Single-pass partition: separate excluded (q=0) from preferred (q>0),
    # and track whether a wildcard is present.
    # Wildcard with q=0 is neither excluded nor preferred — it simply means
    # "no other languages are acceptable", handled implicitly by the absence
    # of a wildcard in the preferred list.
    {excluded, preferred_reversed, has_wildcard} =
      Enum.reduce(languages_range, {[], [], false}, fn
        {@wildcard, 0}, acc -> acc
        {tag, 0}, {exc, pref, hw} -> {[tag | exc], pref, hw}
        {@wildcard, _} = entry, {exc, pref, _hw} -> {exc, [entry | pref], true}
        entry, {exc, pref, hw} -> {exc, [entry | pref], hw}
      end)

    # Sort by descending quality. `:desc` avoids the arithmetic negation
    # `-quality` per element. Stable sort preserves declaration order for
    # equal qualities. Extract tags in the same traversal via `Enum.map/1`.
    preferred =
      preferred_reversed
      |> Enum.reverse()
      |> Enum.sort_by(fn {_tag, quality} -> quality end, :desc)
      |> Enum.map(fn {tag, _quality} -> tag end)

    # When no wildcard is present (the common case for most browser headers),
    # `explicit` is identical to `preferred` — we reuse the same list
    # reference and skip the `Enum.reject` traversal entirely.
    explicit = if has_wildcard, do: List.delete(preferred, @wildcard), else: preferred

    # Pre-compute a set of explicit ranges for O(1) exact-match lookups
    # in `any_other_langtag/3`. This avoids O(a x e) linear scans when
    # the wildcard matches tags that are also explicitly listed.
    # Only built when a wildcard is present; in the common case (no
    # wildcard), the set is never consulted so we skip the allocation.
    explicit_set = if has_wildcard, do: MapSet.new(explicit), else: nil

    available_langtags
    |> drop_unacceptable(excluded)
    |> find_best_match(preferred, explicit, explicit_set)
  end

  # Validates, downcases, and filters available language tags in a single
  # pass.
  #
  # Each atom is converted to a `{downcased_string, original_atom}` tuple.
  # Tags matching any excluded range (via prefix match) are immediately
  # discarded without creating an intermediate tuple, avoiding a second
  # traversal.
  #
  # Uses `ascii_downcase/1` instead of `String.downcase/1` because BCP 47
  # language tags are ASCII-only (RFC 4647 Section 2.1), avoiding the
  # overhead of Unicode-aware downcasing.
  #
  # When `excluded` is empty (the common case — most headers have no
  # `q=0` entries), a dedicated clause skips the `Enum.any?/2` check
  # entirely for each available tag.
  #
  # Raises `ArgumentError` if any tag is not an atom or is `nil`.
  # Note: `nil` is an atom in Elixir (`:nil`), so it must be excluded
  # explicitly from the guard.
  @spec drop_unacceptable([atom()], [String.t()]) :: [{String.t(), atom()}]
  defp drop_unacceptable(available_langtags, []) do
    available_langtags
    |> Enum.reduce([], fn
      tag, acc when is_atom(tag) and not is_nil(tag) ->
        downcased = tag |> Atom.to_string() |> ascii_downcase()
        [{downcased, tag} | acc]

      other, _acc ->
        raise ArgumentError,
              "language tag must be an atom, got: #{inspect(other)}"
    end)
    |> Enum.reverse()
  end

  defp drop_unacceptable(available_langtags, excluded) do
    available_langtags
    |> Enum.reduce([], fn
      tag, acc when is_atom(tag) and not is_nil(tag) ->
        downcased = tag |> Atom.to_string() |> ascii_downcase()

        if Enum.any?(excluded, &prefix_match?(&1, downcased)) do
          acc
        else
          [{downcased, tag} | acc]
        end

      other, _acc ->
        raise ArgumentError,
              "language tag must be an atom, got: #{inspect(other)}"
    end)
    |> Enum.reverse()
  end

  # Iterates preferred ranges in quality order to find the first match.
  # The pre-computed `explicit` list and `explicit_set` (preferred minus
  # wildcard) are passed through to avoid recomputing on each wildcard
  # encounter. `explicit_set` provides O(1) exact-match lookups;
  # `explicit` is retained for prefix-only matching fallback.
  @spec find_best_match(
          [{String.t(), atom()}],
          [String.t()],
          [String.t()],
          MapSet.t(String.t()) | nil
        ) :: atom() | nil
  defp find_best_match(_available, [], _explicit, _explicit_set), do: nil

  defp find_best_match(available, [@wildcard | rest], explicit, explicit_set) do
    case any_other_langtag(available, explicit, explicit_set) do
      {_downcased, original} -> original
      nil -> find_best_match(available, rest, explicit, explicit_set)
    end
  end

  defp find_best_match(available, [tag | rest], explicit, explicit_set) do
    case find_matching_tag(tag, available) do
      {_downcased, original} -> original
      nil -> find_best_match(available, rest, explicit, explicit_set)
    end
  end

  # Finds the first available tag matching a specific range via exact or
  # prefix match per RFC 4647 Section 3.3.1.
  @spec find_matching_tag(String.t(), [{String.t(), atom()}]) ::
          {String.t(), atom()} | nil
  defp find_matching_tag(preferred_tag, available) do
    Enum.find(available, fn {downcased, _} ->
      prefix_match?(preferred_tag, downcased)
    end)
  end

  # Finds the first available tag not matched by any explicit preferred range.
  #
  # Implements HTTP-specific wildcard semantics from RFC 4647 Section 3.3.1:
  # the wildcard `*` matches "any language not matched by another range".
  # This ensures explicit preferences always take priority over the wildcard.
  #
  # Uses a two-tier matching strategy to reduce the O(a x e) worst case:
  #
  #   1. **Exact match** via `MapSet.member?/2` — O(1) average. Handles the
  #      common case where available tags directly correspond to preferred
  #      ranges (e.g., `:en` against `"en"`).
  #   2. **Prefix-only fallback** — linear scan of `explicit`, restricted to
  #      ranges strictly shorter than the tag (the only case where a proper
  #      prefix match is possible). This avoids redundant checks against
  #      same-length or longer ranges already ruled out by step 1.
  @spec any_other_langtag(
          [{String.t(), atom()}],
          [String.t()],
          MapSet.t(String.t())
        ) :: {String.t(), atom()} | nil
  defp any_other_langtag(available, explicit, explicit_set) do
    Enum.find(available, fn {downcased, _} ->
      not matched_by_explicit?(downcased, explicit, explicit_set)
    end)
  end

  # Checks whether a downcased available tag is matched by any explicit
  # preferred range, using the MapSet for O(1) exact match and falling
  # back to prefix matching only for ranges shorter than the tag.
  @spec matched_by_explicit?(String.t(), [String.t()], MapSet.t(String.t())) :: boolean()
  defp matched_by_explicit?(tag, explicit, explicit_set) do
    MapSet.member?(explicit_set, tag) or
      Enum.any?(explicit, fn range ->
        byte_size(range) < byte_size(tag) and prefix_match?(range, tag)
      end)
  end

  # ASCII-only binary downcasing for BCP 47 language tags.
  #
  # Language tags are restricted to ASCII (RFC 4647 Section 2.1:
  # ALPHA / DIGIT / "-"), so byte-level downcasing of A–Z is sufficient.
  # This avoids the overhead of `String.downcase/1` which handles full
  # Unicode case folding.
  #
  # For typical language tags (2–10 bytes), the recursive binary
  # construction is efficient as the BEAM optimizes this pattern.
  @spec ascii_downcase(binary()) :: binary()
  defp ascii_downcase(<<>>), do: <<>>

  defp ascii_downcase(<<c, rest::binary>>) when c in ?A..?Z do
    <<c + 32, ascii_downcase(rest)::binary>>
  end

  defp ascii_downcase(<<c, rest::binary>>) do
    <<c, ascii_downcase(rest)::binary>>
  end

  # RFC 4647 Section 3.3.1 Basic Filtering prefix matching rule.
  #
  # A language range matches a language tag if it exactly equals the tag,
  # or if it exactly equals a prefix of the tag such that the first
  # character following the prefix is "-".
  #
  # Both `range` and `tag` must be downcased before calling this function.
  # BCP 47 tags are ASCII-only, so `byte_size` equals character count and
  # `binary_part/3` operates at character boundaries.
  #
  # Uses function clauses with guards instead of `cond` for more direct
  # BEAM dispatch. The hyphen check uses `:binary.at/2` which returns an
  # integer directly, compared against the `?-` byte literal. This avoids
  # allocating a 1-byte sub-binary that `binary_part/3` would produce.
  #
  # Examples:
  #   prefix_match?("en", "en")           => true   (exact)
  #   prefix_match?("en", "en-us")        => true   (prefix + hyphen)
  #   prefix_match?("en", "eng")          => false  (no hyphen boundary)
  #   prefix_match?("en-us", "en")        => false  (range longer than tag)
  #
  # Time complexity: O(n) where n = byte_size(range).
  @spec prefix_match?(String.t(), String.t()) :: boolean()
  defp prefix_match?(range, tag) when byte_size(range) == byte_size(tag) do
    range == tag
  end

  defp prefix_match?(range, tag) when byte_size(tag) > byte_size(range) do
    range_size = byte_size(range)

    binary_part(tag, 0, range_size) == range and
      :binary.at(tag, range_size) == @hyphen_byte
  end

  defp prefix_match?(_range, _tag), do: false
end
