# SPDX-License-Identifier: MIT

defmodule AcceptLanguage.Matcher do
  @moduledoc false

  # Selects the best available language tag for the ranges of an
  # Accept-Language field, as specified by Sections 4 and 5 of
  # SPECIFICATION.md.
  #
  # Every available tag is scored on its own, then the best score wins:
  #
  #   1. A range matches a tag it equals, or that it prefixes at a hyphen
  #      (Basic Filtering, RFC 4647 Section 3.3.1). `*` matches every tag.
  #   2. The quality of a tag is the quality of the longest range matching
  #      it. `*` is the shortest range, so it only speaks for the tags no
  #      other range matches.
  #   3. A tag is acceptable when a range matches it and its quality is
  #      positive.
  #   4. The rank of a tag is the lowest position among the ranges that
  #      match it and carry its quality.
  #   5. The acceptable tag with the highest quality wins. Ties go to the
  #      lowest rank, then to the earliest tag in the available list.
  #
  # The ranges of a field are unique, so the ranges matching a tag are found
  # by looking up the tag and each of its prefixes, without scanning them.

  alias AcceptLanguage.Parser

  # The range that matches every tag.
  @wildcard "*"

  # Separator of the subtags of a language tag.
  @subtag_separator "-"

  # The score of an acceptable tag: its quality, then its rank negated so
  # that the best score is the greatest term.
  @typep score :: {quality :: 1..1_000, negated_rank :: neg_integer() | 0}

  @doc """
  Returns the best match among `available_langtags`, or `nil`.

      iex> AcceptLanguage.Matcher.call(%{"en" => {1000, 0}, "fr" => {800, 1}}, [:fr, :en])
      :en

      iex> AcceptLanguage.Matcher.call(%{"en-us" => {1000, 0}, "en" => {0, 1}}, ["en-GB", "en-US"])
      "en-US"

      iex> AcceptLanguage.Matcher.call(%{"*" => {500, 0}, "en" => {0, 1}}, [:en, :fr])
      :fr

      iex> AcceptLanguage.Matcher.call(%{}, [:en])
      nil

  """
  @spec call(Parser.ranges(), [AcceptLanguage.langtag()]) :: AcceptLanguage.langtag() | nil
  def call(ranges, available_langtags) when is_map(ranges) and is_list(available_langtags) do
    # The comprehension visits every tag, so an invalid one raises whatever
    # the ranges are. Unacceptable tags (a `nil` score) are filtered out.
    candidates =
      for langtag <- available_langtags,
          score = score(ranges, normalize(langtag)),
          do: {score, langtag}

    # `Enum.max_by/3` returns the first of several maximal elements: the
    # earliest tag in the available list.
    case Enum.max_by(candidates, &elem(&1, 0), fn -> nil end) do
      nil -> nil
      {_score, langtag} -> langtag
    end
  end

  # The form of a tag used for matching: a lowercased string.
  @spec normalize(AcceptLanguage.langtag()) :: String.t()
  defp normalize(langtag) when is_binary(langtag), do: String.downcase(langtag, :ascii)

  defp normalize(langtag) when is_atom(langtag) and not is_nil(langtag) do
    langtag |> Atom.to_string() |> String.downcase(:ascii)
  end

  defp normalize(other) do
    raise ArgumentError, "language tag must be an atom or a string, got: #{inspect(other)}"
  end

  # The score of a tag is `{quality, -rank}`, so that the best score is the
  # greatest term. An unacceptable tag has no score.
  @spec score(Parser.ranges(), String.t()) :: score() | nil
  defp score(ranges, tag) do
    case matching(ranges, tag) do
      [] ->
        nil

      [{0, _position} | _shorter] ->
        nil

      [{quality, _position} | _shorter] = weights ->
        rank = Enum.min(for {^quality, position} <- weights, do: position)
        {quality, -rank}
    end
  end

  # The weights of the ranges matching a tag, longest range first. The
  # wildcard is one of them only when no other range matches.
  @spec matching(Parser.ranges(), String.t()) :: [Parser.weight()]
  defp matching(ranges, tag) do
    case for prefix <- prefixes(tag), weight = ranges[prefix], do: weight do
      [] -> List.wrap(ranges[@wildcard])
      weights -> weights
    end
  end

  # The tag and its prefixes ending before a hyphen, longest first:
  # "zh-hant-tw" gives ["zh-hant-tw", "zh-hant", "zh"]. These are the only
  # ranges that can match the tag.
  @spec prefixes(String.t()) :: [String.t(), ...]
  defp prefixes(tag) do
    shorter =
      for {index, 1} <- :binary.matches(tag, @subtag_separator), do: binary_part(tag, 0, index)

    [tag | Enum.reverse(shorter)]
  end
end
