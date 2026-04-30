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
  2. Sort preferred ranges by descending quality value
  3. Compute the explicit preferred list (preferred minus wildcard)
  4. Validate, downcase, and filter available tags matching excluded ranges
  5. Iterate preferred ranges in descending quality order to find a match
  6. Return `nil` if no acceptable match exists

  ## Parameters

    * `languages_range` — Ordered list of `{downcased_tag, quality}` tuples
      where quality is an integer 0–1000, as returned by
      `AcceptLanguage.Parser.parse/1`. List order represents declaration
      order from the Accept-Language header.
    * `available_langtags` — List of atoms representing supported languages

  ## Complexity
  Time: O(n log n + p x a) where n = length(languages_range),
  p = preferred count, a = available count. Since typical headers have
  2–5 ranges and applications support 5–20 locales, list overhead is kept
  minimal by relying on fast linear scans rather than allocating Maps/Sets.
  Space: O(n + a)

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
    {excluded, preferred_reversed, has_wildcard} =
      Enum.reduce(languages_range, {[], [], false}, fn
        {@wildcard, 0}, acc -> acc
        {tag, 0}, {exc, pref, hw} -> {[tag | exc], pref, hw}
        {@wildcard, _} = entry, {exc, pref, _hw} -> {exc, [entry | pref], true}
        entry, {exc, pref, hw} -> {exc, [entry | pref], hw}
      end)

    preferred =
      preferred_reversed
      |> Enum.reverse()
      |> Enum.sort_by(&elem(&1, 1), :desc)
      |> Enum.map(&elem(&1, 0))

    explicit = if has_wildcard, do: List.delete(preferred, @wildcard), else: preferred

    available_langtags
    |> drop_unacceptable(excluded)
    |> find_best_match(preferred, explicit)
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
    for tag <- available_langtags do
      (is_atom(tag) and tag != nil) ||
        raise ArgumentError, "language tag must be an atom, got: #{inspect(tag)}"

      {tag |> Atom.to_string() |> ascii_downcase(), tag}
    end
  end

  defp drop_unacceptable(available_langtags, excluded) do
    for tag <- available_langtags,
        (is_atom(tag) and tag != nil) ||
          raise(ArgumentError, "language tag must be an atom, got: #{inspect(tag)}"),
        downcased = tag |> Atom.to_string() |> ascii_downcase(),
        not Enum.any?(excluded, &prefix_match?(&1, downcased)) do
      {downcased, tag}
    end
  end

  # Iterates preferred ranges in quality order to find the first match.
  # The pre-computed `explicit` list contains preferred ranges excluding
  # wildcards. It is used to ensure wildcard only selects languages that
  # were not matched by explicit preferred ranges.
  @spec find_best_match([{String.t(), atom()}], [String.t()], [String.t()]) :: atom() | nil
  defp find_best_match(_available, [], _explicit), do: nil

  defp find_best_match(available, [@wildcard | rest], explicit) do
    case any_other_langtag(available, explicit) do
      {_downcased, original} -> original
      nil -> find_best_match(available, rest, explicit)
    end
  end

  defp find_best_match(available, [tag | rest], explicit) do
    case find_matching_tag(tag, available) do
      {_downcased, original} -> original
      nil -> find_best_match(available, rest, explicit)
    end
  end

  @spec find_matching_tag(String.t(), [{String.t(), atom()}]) :: {String.t(), atom()} | nil
  defp find_matching_tag(preferred_tag, available) do
    Enum.find(available, fn {downcased, _} ->
      prefix_match?(preferred_tag, downcased)
    end)
  end

  @spec any_other_langtag([{String.t(), atom()}], [String.t()]) :: {String.t(), atom()} | nil
  defp any_other_langtag(available, explicit) do
    Enum.find(available, fn {downcased, _} ->
      not matched_by_explicit?(downcased, explicit)
    end)
  end

  # Checks whether a downcased available tag is matched by any explicit
  # preferred range
  @spec matched_by_explicit?(String.t(), [String.t()]) :: boolean()
  defp matched_by_explicit?(tag, explicit) do
    Enum.any?(explicit, fn range ->
      range == tag or (byte_size(range) < byte_size(tag) and prefix_match?(range, tag))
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
