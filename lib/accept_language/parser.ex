# SPDX-License-Identifier: MIT

defmodule AcceptLanguage.Parser do
  @moduledoc false

  # Parses Accept-Language HTTP header field values as defined in
  # RFC 7231 Section 5.3.5. Extracts language ranges and their associated
  # quality values, validates them according to the specification, and
  # returns them as an ordered list for subsequent matching via
  # `AcceptLanguage.Matcher`.
  #
  # ## Quality values (q-values)
  #
  # Per RFC 7231 Section 5.3.1:
  #
  #     qvalue = ( "0" [ "." 0*3DIGIT ] ) | ( "1" [ "." 0*3("0") ] )
  #
  # Valid: `0`, `0.5`, `0.75`, `0.123`, `1`, `1.0`, `1.000`
  # Invalid (silently skipped): `1.5`, `0.1234`, `-0.5`, `.5`
  #
  # Internally, quality values are stored as integers 0–1000 (multiplied
  # by 1000) to avoid floating-point comparison issues.
  #
  # ## Language ranges
  #
  # Per RFC 4647 Section 2.1 (Basic Language Range):
  #
  #     language-range = (1*8ALPHA *("-" 1*8alphanum)) / "*"
  #     alphanum       = ALPHA / DIGIT
  #
  # This syntax is compatible with BCP 47 language tags (script subtags,
  # region codes, variant subtags).
  #
  # ## Performance
  #
  # The initial tokenization (downcase, space stripping, comma splitting)
  # is performed in a single pass over the input binary, avoiding
  # intermediate string allocations. Language range validation and quality
  # value parsing use binary pattern matching instead of regular
  # expressions.
  #
  # ## Error handling
  #
  # The parser is lenient by design to handle real-world headers:
  # - Invalid language ranges are silently skipped
  # - Invalid quality values cause the entry to be skipped
  # - `nil` input (header absent) results in an empty list
  #
  # The parser is strict about input types: only `String.t()` or `nil`
  # are accepted.
  #
  # ## Internal module
  #
  # This module is used internally by `AcceptLanguage.negotiate/2`.
  # Use `AcceptLanguage.negotiate/2` instead of calling this module
  # directly.
  #
  # See: https://www.rfc-editor.org/rfc/rfc7231#section-5.3.5
  # See: https://www.rfc-editor.org/rfc/rfc7231#section-5.3.1
  # See: https://www.rfc-editor.org/rfc/rfc4647#section-2.1

  # Default quality value (q=1.0) scaled to internal integer representation.
  @default_quality 1_000

  # Binary pattern for the quality value separator, used by
  # `:binary.match/2` in `parse_entry/1`. Since Accept-Language entries
  # are already downcased by the tokenizer, "Q=" (e.g., ";Q=0.8")
  # arrives as ";q=0.8" and matches this pattern.
  @quality_separator ";q="

  # @quality_separator_len byte_size(@quality_separator)

  # Maximum number of language ranges to process from a single header.
  # Real-world browsers send 2–10 ranges; 50 is generous while bounding
  # the cost of sorting (O(n log n)) and matching (O(p × a)) against
  # adversarial inputs. Once reached, the tokenizer stops scanning the
  # remaining bytes entirely.
  @max_ranges 50

  # Maximum byte size of the Accept-Language header field value.
  # Cowboy defaults to 8 KB for the entire header block, but that limit
  # is configurable and may be raised. This guard provides defense-in-depth
  # independent of the HTTP server: if the field exceeds this size, it is
  # treated as absent (empty list). 4 KB accommodates ~600 language ranges,
  # well beyond any legitimate use.
  # Cost: one `byte_size/1` call, which is O(1) on BEAM (size is stored
  # in the binary header).
  @max_field_bytes 4_096

  @doc """
  Parses an Accept-Language header field value.

  ## Parsing process

  1. Convert `nil` to empty list (absent header)
  2. Reject fields exceeding `@max_field_bytes` (defense-in-depth
     against oversized headers)
  3. Tokenize the field in a single binary pass: downcase each byte,
     strip spaces, and split on commas — cap at `@max_ranges` entries
     to bound work on adversarial inputs
  4. For each entry, split on `;q=` to separate range from quality
  5. Validate the language range per RFC 4647 Section 2.1
  6. Validate and parse the quality value per RFC 7231 Section 5.3.1
  7. Collect valid entries preserving declaration order

  ## Parameters

    * `field` — The Accept-Language header field value. Accepts `String.t()`
      or `nil`. Common sources: `Plug.Conn.get_req_header(conn, "accept-language")`.
      When `nil` is passed, an empty list is returned.

  ## Return value

  An ordered list of `{downcased_tag, quality}` tuples where quality is an
  integer 0–1000. List order preserves declaration order from the original
  header, which serves as tie-breaker when quality values are equal.

  At most `@max_ranges` entries are returned. Any entries beyond the cap
  in the original header are silently discarded.

  ## Complexity

  Time: O(min(n, m)) where n = byte_size(field) and m = bytes consumed
  before `@max_ranges` entries are reached. Each byte is visited at most
  once during tokenization, then once during validation.
  Space: O(k) where k = number of valid language entries, at most
  `@max_ranges`.

  ## Raises

    * `ArgumentError` if `field` is neither a binary nor `nil`

  ## Examples

      iex> AcceptLanguage.Parser.parse("en-US, en;q=0.9, fr;q=0.8")
      [{"en-us", 1000}, {"en", 900}, {"fr", 800}]

      iex> AcceptLanguage.Parser.parse(nil)
      []

      iex> AcceptLanguage.Parser.parse("en, invalid;;q=0.5, fr;q=0.8")
      [{"en", 1000}, {"fr", 800}]

  """
  @spec parse(String.t() | nil) :: [{String.t(), non_neg_integer()}]
  def parse(nil), do: []

  def parse(field) when is_binary(field) and byte_size(field) > @max_field_bytes do
    []
  end

  def parse(field) when is_binary(field) do
    parse_field(field)
  end

  def parse(other) do
    raise ArgumentError,
          "field must be a string or nil, got: #{inspect(other)}"
  end

  # Parses the raw header field value into an ordered list of
  # {downcased_tag, quality_integer} tuples.
  #
  # Tokenization (downcase, space stripping, comma splitting) is performed
  # in a single binary pass by `downcase_strip_split/3`, eliminating the
  # intermediate string allocations that three separate `String` calls
  # would produce. Each entry is then validated independently.
  #
  # After tokenization, `Enum.take(@max_ranges)` caps the number of entries
  # to bound the cost of downstream sorting (O(n log n)) and matching
  # (O(p × a)) against adversarial inputs. The cap is applied after
  # tokenization rather than inside the tokenizer to preserve the BEAM's
  # binary append optimization in `downcase_strip_split/3` — adding a
  # counter parameter to the tokenizer was measured to break that
  # optimization, causing 3–6× memory regression.
  #
  # `downcase_strip_split/3` returns entries in reverse declaration order.
  # `Enum.take(@max_ranges)` therefore retains the last declared entries
  # from the header. Since `Enum.reduce/3` prepends each result (also
  # reversing), the final list preserves declaration order of the retained
  # entries. For headers within the cap (the common case), all entries are
  # retained in their original order.
  @spec parse_field(String.t()) :: [{String.t(), non_neg_integer()}]
  defp parse_field(field) do
    field
    |> downcase_strip_split(<<>>, [])
    |> Enum.take(@max_ranges)
    |> Enum.reduce([], fn entry, acc ->
      case parse_entry(entry) do
        {:ok, tag, quality} -> [{tag, quality} | acc]
        :skip -> acc
      end
    end)
  end

  # Single-pass tokenizer: downcases ASCII letters, strips optional
  # whitespace (OWS), and splits on commas in one traversal of the
  # input binary.
  #
  # Per RFC 7230 Section 3.2.3, OWS (optional whitespace) is defined as
  # `*( SP / HTAB )`. Both space (0x20) and horizontal tab (0x09) are
  # stripped to fully comply with the `weight = OWS ";" OWS "q=" qvalue`
  # production from RFC 7231 Section 5.3.1.
  #
  # Accept-Language values are ASCII-only (RFC 7231 Section 5.3.5 and
  # RFC 4647 Section 2.1), so byte-level downcasing of A–Z is sufficient
  # and avoids the overhead of Unicode-aware `String.downcase/1`.
  #
  # Parameters:
  #   - `binary` — remaining input bytes to process
  #   - `current` — accumulator for the current entry being built
  #   - `acc` — list of completed entries (in reverse order)
  #
  # Returns entries in reverse declaration order. The caller
  # (`parse_field/1`) relies on this reverse order so that its
  # `Enum.reduce/3` prepend naturally restores declaration order.
  @spec downcase_strip_split(binary(), binary(), [String.t()]) :: [String.t()]
  defp downcase_strip_split(<<>>, <<>>, acc) do
    acc
  end

  defp downcase_strip_split(<<>>, current, acc) do
    [current | acc]
  end

  defp downcase_strip_split(<<c, rest::binary>>, current, acc)
       when c == ?\s or c == ?\t do
    downcase_strip_split(rest, current, acc)
  end

  defp downcase_strip_split(<<?,, rest::binary>>, <<>>, acc) do
    downcase_strip_split(rest, <<>>, acc)
  end

  defp downcase_strip_split(<<?,, rest::binary>>, current, acc) do
    downcase_strip_split(rest, <<>>, [current | acc])
  end

  defp downcase_strip_split(<<c, rest::binary>>, current, acc)
       when c in ?A..?Z do
    downcase_strip_split(rest, <<current::binary, c + 32>>, acc)
  end

  defp downcase_strip_split(<<c, rest::binary>>, current, acc) do
    downcase_strip_split(rest, <<current::binary, c>>, acc)
  end

  # Parses a single comma-separated entry (e.g., "en-us;q=0.8" or "fr").
  #
  # Func `match_quality_separator/2` locates ";q=" via a single-pass binary
  # scan. On a match, `binary_part/3` extracts sub-binaries that share
  # memory with original binary (no copy).
  @spec parse_entry(String.t()) :: {:ok, String.t(), non_neg_integer()} | :skip
  defp parse_entry(entry) do
    case match_quality_separator(entry, 0) do
      {:found, pos} ->
        tag = binary_part(entry, 0, pos)
        quality_str = binary_part(entry, pos + 3, byte_size(entry) - pos - 3)
        parse_range_with_quality(tag, quality_str)

      :nomatch ->
        if valid_range?(entry), do: {:ok, entry, @default_quality}, else: :skip
    end
  end

  # Scans for the ";q=" delimiter and returns its starting byte offset.
  #
  # For a 3-byte needle this works faster then :binary.match/2` with a pre-compiled pattern.
  @spec match_quality_separator(binary(), non_neg_integer()) ::
          {:found, non_neg_integer()} | :nomatch
  defp match_quality_separator(<<@quality_separator, _::binary>>, pos), do: {:found, pos}

  defp match_quality_separator(<<_, rest::binary>>, pos),
    do: match_quality_separator(rest, pos + 1)

  defp match_quality_separator(<<>>, _pos), do: :nomatch

  # Validates the language range and its associated quality value.
  # Returns `:skip` if either component is invalid.
  @spec parse_range_with_quality(String.t(), String.t()) ::
          {:ok, String.t(), non_neg_integer()} | :skip
  defp parse_range_with_quality(tag, quality_str) do
    case valid_range?(tag) && parse_quality(quality_str) do
      {:ok, quality} -> {:ok, tag, quality}
      _ -> :skip
    end
  end

  # Parses and validates a quality value string per RFC 7231 Section 5.3.1.
  #
  # Uses binary pattern matching instead of regex for zero allocation
  # validation and direct integer arithmetic instead of string manipulation
  # for the conversion to 0–1000 scale.
  #
  # RFC 7231 Section 5.3.1:
  #   qvalue = ( "0" [ "." 0*3DIGIT ] ) | ( "1" [ "." 0*3("0") ] )
  #
  # Returns `{:ok, integer}` with the quality scaled to 0–1000,
  # or `:error` if the value is invalid.
  @spec parse_quality(String.t()) :: {:ok, non_neg_integer()} | :error
  defp parse_quality("0"), do: {:ok, 0}
  defp parse_quality("1"), do: {:ok, 1000}
  defp parse_quality("1.0"), do: {:ok, 1000}
  defp parse_quality("1.00"), do: {:ok, 1000}
  defp parse_quality("1.000"), do: {:ok, 1000}

  defp parse_quality(<<"0.", d1>>) when d1 in ?0..?9 do
    {:ok, (d1 - ?0) * 100}
  end

  defp parse_quality(<<"0.", d1, d2>>) when d1 in ?0..?9 and d2 in ?0..?9 do
    {:ok, (d1 - ?0) * 100 + (d2 - ?0) * 10}
  end

  defp parse_quality(<<"0.", d1, d2, d3>>)
       when d1 in ?0..?9 and d2 in ?0..?9 and d3 in ?0..?9 do
    {:ok, (d1 - ?0) * 100 + (d2 - ?0) * 10 + (d3 - ?0)}
  end

  defp parse_quality(_), do: :error

  # Validates a language range against RFC 4647 Section 2.1.
  #
  # Uses single-pass binary pattern matching instead of regex. Each byte
  # is inspected exactly once, with no intermediate string allocations.
  #
  # The grammar (applied after downcasing):
  #
  #     language-range = (1*8ALPHA *("-" 1*8alphanum)) / "*"
  #     alphanum       = ALPHA / DIGIT
  #
  # The primary subtag accepts only lowercase alpha characters (a–z).
  # Subsequent subtags accept lowercase alpha and digits (a–z, 0–9).
  @spec valid_range?(String.t()) :: boolean()
  defp valid_range?(""), do: false
  defp valid_range?("*"), do: true
  defp valid_range?(<<c, rest::binary>>) when c in ?a..?z, do: valid_primary(rest, 1)
  defp valid_range?(_), do: false

  # Validates the remainder of the primary subtag (1–8 ALPHA characters total).
  # Transitions to subtag validation on encountering a hyphen.
  @spec valid_primary(binary(), pos_integer()) :: boolean()
  defp valid_primary(<<>>, _len), do: true

  defp valid_primary(<<c, rest::binary>>, len) when c in ?a..?z and len < 8 do
    valid_primary(rest, len + 1)
  end

  defp valid_primary(<<"-", c, rest::binary>>, _len)
       when c in ?a..?z or c in ?0..?9 do
    valid_subtag(rest, 1)
  end

  defp valid_primary(_, _), do: false

  # Validates subsequent subtags (1–8 alphanumeric characters each,
  # separated by hyphens).
  @spec valid_subtag(binary(), pos_integer()) :: boolean()
  defp valid_subtag(<<>>, _len), do: true

  defp valid_subtag(<<c, rest::binary>>, len)
       when (c in ?a..?z or c in ?0..?9) and len < 8 do
    valid_subtag(rest, len + 1)
  end

  defp valid_subtag(<<"-", c, rest::binary>>, _len)
       when c in ?a..?z or c in ?0..?9 do
    valid_subtag(rest, 1)
  end

  defp valid_subtag(_, _), do: false
end
