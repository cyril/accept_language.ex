# SPDX-License-Identifier: MIT

defmodule AcceptLanguage.Parser do
  @moduledoc false

  # Parses an Accept-Language field value (RFC 9110 Section 12.5.4) into the
  # ranges `AcceptLanguage.Matcher` works with, as specified by Section 3 of
  # SPECIFICATION.md.
  #
  # The result maps each language range, lowercased, to `{quality, position}`:
  #
  #   * `quality` is the qvalue as an integer from 0 to 1000 (1000 when the
  #     weight is omitted), which keeps comparisons exact;
  #   * `position` is the zero-based index of the element in the field, the
  #     tie-breaker between ranges of equal quality.
  #
  # The field is handled as bytes. Invalid elements are ignored, and no
  # binary makes the parser raise.

  # A field longer than this is treated as absent.
  @max_field_bytes 4_096

  # Only the first elements of a field are considered.
  @max_elements 50

  # Quality of a range that carries no weight.
  @default_quality 1_000

  # Separator of the elements of a field.
  @element_separator ","

  # Separator of a language range and its weight.
  @weight_separator ";"

  # Prefix of the qvalue in a weight.
  @weight_prefix "q="

  # Separator of the subtags of a language range.
  @subtag_separator "-"

  # The range that matches every tag.
  @wildcard "*"

  @typedoc "A lowercased language range, or `*`."
  @type range :: String.t()

  @typedoc "Quality (0 to 1000) and position of a range."
  @type weight :: {quality :: 0..1_000, position :: non_neg_integer()}

  @typedoc "The ranges of a field, each of them unique."
  @type ranges :: %{optional(range()) => weight()}

  @doc """
  Parses an Accept-Language field value.

      iex> AcceptLanguage.Parser.parse("da, en-GB;q=0.8, en;q=0.7")
      %{"da" => {1000, 0}, "en-gb" => {800, 1}, "en" => {700, 2}}

      iex> AcceptLanguage.Parser.parse("en;q=0.5, fr, en;q=0")
      %{"en" => {0, 2}, "fr" => {1000, 1}}

      iex> AcceptLanguage.Parser.parse("en, e n, fr;q=2")
      %{"en" => {1000, 0}}

      iex> AcceptLanguage.Parser.parse(nil)
      %{}

  """
  @spec parse(String.t() | nil) :: ranges()
  def parse(nil), do: %{}

  def parse(field) when is_binary(field) and byte_size(field) > @max_field_bytes, do: %{}

  def parse(field) when is_binary(field) do
    field
    |> String.downcase(:ascii)
    |> :binary.split(@element_separator, [:global])
    |> Enum.map(&trim_ows/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.take(@max_elements)
    |> Enum.with_index()
    |> Enum.reduce(%{}, &put_element/2)
  end

  def parse(other) do
    raise ArgumentError, "field must be a string or nil, got: #{inspect(other)}"
  end

  # Adds the range of a valid element to the ranges, and ignores an invalid
  # element.
  #
  # When the range is already there, a single occurrence is retained: an
  # exclusion (quality 0) if there is one, otherwise the highest quality, at
  # its earliest position.
  @spec put_element({String.t(), non_neg_integer()}, ranges()) :: ranges()
  defp put_element({element, position}, ranges) do
    case parse_element(element) do
      {:ok, range, quality} ->
        Map.update(ranges, range, {quality, position}, &retain(&1, {quality, position}))

      :error ->
        ranges
    end
  end

  @spec retain(weight(), weight()) :: weight()
  defp retain({0, _position} = current, _candidate), do: current
  defp retain(_current, {0, _position} = candidate), do: candidate
  defp retain({quality, _} = current, {candidate, _}) when candidate <= quality, do: current
  defp retain(_current, candidate), do: candidate

  # element = OWS language-range [ OWS ";" OWS "q=" qvalue ] OWS
  #
  # The element reaches this function lowercased and without its leading and
  # trailing whitespace.
  @spec parse_element(String.t()) :: {:ok, range(), 0..1_000} | :error
  defp parse_element(element) do
    case :binary.split(element, @weight_separator, [:global]) do
      [range] ->
        if valid_range?(range), do: {:ok, range, @default_quality}, else: :error

      [range, weight] ->
        range = trim_ows(range)

        with true <- valid_range?(range),
             @weight_prefix <> qvalue <- trim_ows(weight),
             {:ok, quality} <- parse_qvalue(qvalue) do
          {:ok, range, quality}
        else
          _invalid -> :error
        end

      _several_parameters ->
        :error
    end
  end

  # language-range = (1*8ALPHA *("-" 1*8alphanum)) / "*"
  @spec valid_range?(binary()) :: boolean()
  defp valid_range?(@wildcard), do: true

  defp valid_range?(range) do
    [primary | subtags] = :binary.split(range, @subtag_separator, [:global])

    alpha?(primary) and Enum.all?(subtags, &alphanum?/1)
  end

  # 1*8ALPHA, already lowercased
  @spec alpha?(binary()) :: boolean()
  defp alpha?(subtag) do
    byte_size(subtag) in 1..8 and all_bytes?(subtag, &(&1 in ?a..?z))
  end

  # 1*8alphanum, already lowercased
  @spec alphanum?(binary()) :: boolean()
  defp alphanum?(subtag) do
    byte_size(subtag) in 1..8 and all_bytes?(subtag, &(&1 in ?a..?z or &1 in ?0..?9))
  end

  @spec all_bytes?(binary(), (byte() -> boolean())) :: boolean()
  defp all_bytes?(binary, valid?), do: binary |> :binary.bin_to_list() |> Enum.all?(valid?)

  # qvalue = ( "0" [ "." 0*3DIGIT ] ) / ( "1" [ "." 0*3("0") ] )
  @spec parse_qvalue(binary()) :: {:ok, 0..1_000} | :error
  defp parse_qvalue("0"), do: {:ok, 0}
  defp parse_qvalue("0."), do: {:ok, 0}
  defp parse_qvalue("1"), do: {:ok, 1_000}
  defp parse_qvalue("1."), do: {:ok, 1_000}
  defp parse_qvalue("1.0"), do: {:ok, 1_000}
  defp parse_qvalue("1.00"), do: {:ok, 1_000}
  defp parse_qvalue("1.000"), do: {:ok, 1_000}

  defp parse_qvalue(<<"0.", a>>) when a in ?0..?9 do
    {:ok, (a - ?0) * 100}
  end

  defp parse_qvalue(<<"0.", a, b>>) when a in ?0..?9 and b in ?0..?9 do
    {:ok, (a - ?0) * 100 + (b - ?0) * 10}
  end

  defp parse_qvalue(<<"0.", a, b, c>>) when a in ?0..?9 and b in ?0..?9 and c in ?0..?9 do
    {:ok, (a - ?0) * 100 + (b - ?0) * 10 + (c - ?0)}
  end

  defp parse_qvalue(_invalid), do: :error

  # OWS = *( SP / HTAB )
  #
  # `String.trim/1` is not used: it also removes line feeds, non-breaking
  # spaces and other characters that are not optional whitespace.
  @spec trim_ows(binary()) :: binary()
  defp trim_ows(<<byte, rest::binary>>) when byte in [?\s, ?\t], do: trim_ows(rest)
  defp trim_ows(binary), do: trim_trailing_ows(binary, byte_size(binary))

  @spec trim_trailing_ows(binary(), non_neg_integer()) :: binary()
  defp trim_trailing_ows(binary, size)
       when size > 0 and binary_part(binary, size - 1, 1) in [" ", "\t"] do
    trim_trailing_ows(binary, size - 1)
  end

  defp trim_trailing_ows(binary, size), do: binary_part(binary, 0, size)
end
