# SPDX-License-Identifier: MIT

defmodule AcceptLanguage.ParserTest do
  use ExUnit.Case, async: true

  alias AcceptLanguage.Parser

  # Tests for the Accept-Language header parser.
  #
  # The Parser returns an ordered list of {downcased_tag, quality} tuples
  # where quality is an integer 0–1000. List order preserves declaration
  # order from the original header.
  #
  # See: https://www.rfc-editor.org/rfc/rfc7231#section-5.3.5
  # See: https://www.rfc-editor.org/rfc/rfc7231#section-5.3.1
  # See: https://www.rfc-editor.org/rfc/rfc4647#section-2.1

  # ---------------------------------------------------------------------------
  # Edge cases
  # ---------------------------------------------------------------------------

  describe "edge cases" do
    test "nil input returns empty list" do
      assert Parser.parse(nil) == []
    end

    test "empty string returns empty list" do
      assert Parser.parse("") == []
    end

    test "excessive spaces are handled correctly" do
      assert Parser.parse("  en-US  ;  q=0.8  ,  fr  ;  q=0.7  ") == [
               {"en-us", 800},
               {"fr", 700}
             ]
    end

    test "horizontal tabs are stripped per RFC 7230 Section 3.2.3 OWS" do
      assert Parser.parse("en-US\t;\tq=0.8\t,\tfr\t;\tq=0.7") == [
               {"en-us", 800},
               {"fr", 700}
             ]
    end

    test "mixed spaces and tabs are stripped" do
      assert Parser.parse(" \ten-US \t; \tq=0.8 ,\t fr ; q=0.7\t") == [
               {"en-us", 800},
               {"fr", 700}
             ]
    end

    test "malformed ranges are ignored" do
      assert Parser.parse(";q=0.8, fr;q=0.7, ;q=0.6, en-US") == [
               {"fr", 700},
               {"en-us", 1000}
             ]
    end

    test "uppercase Q parameter is handled correctly" do
      assert Parser.parse("en-US;Q=0.8, fr;Q=0.7") == [
               {"en-us", 800},
               {"fr", 700}
             ]
    end
  end

  # ---------------------------------------------------------------------------
  # Valid quality values
  # ---------------------------------------------------------------------------

  describe "valid quality values" do
    # RFC 7231 Section 5.3.1:
    #   qvalue = ( "0" [ "." 0*3DIGIT ] ) / ( "1" [ "." 0*3("0") ] )

    test "full decimal notation" do
      assert Parser.parse("en-US;q=0.8, fr;q=0.123, de;q=1.0") == [
               {"en-us", 800},
               {"fr", 123},
               {"de", 1000}
             ]
    end

    test "implicit quality value defaults to 1.0" do
      assert Parser.parse("en-US, fr;q=0.8") == [
               {"en-us", 1000},
               {"fr", 800}
             ]
    end

    test "zero quality value is preserved" do
      # RFC 7231 Section 5.3.1: "a value of 0 means 'not acceptable'"
      assert Parser.parse("en-US;q=0.8, fr;q=0, de;q=0.7") == [
               {"en-us", 800},
               {"fr", 0},
               {"de", 700}
             ]
    end

    test "multiple zero quality values are preserved" do
      assert Parser.parse("en-US;q=0.8, fr;q=0, de;q=0, it;q=0.7") == [
               {"en-us", 800},
               {"fr", 0},
               {"de", 0},
               {"it", 700}
             ]
    end

    test "boundary values are accepted" do
      assert Parser.parse("en;q=0, fr;q=0.001, de;q=0.999, it;q=1, ja;q=1.000") == [
               {"en", 0},
               {"fr", 1},
               {"de", 999},
               {"it", 1000},
               {"ja", 1000}
             ]
    end
  end

  # ---------------------------------------------------------------------------
  # Invalid quality values
  # ---------------------------------------------------------------------------

  describe "invalid quality values" do
    test "value greater than 1 is rejected" do
      assert Parser.parse("en-US;q=1.1, fr;q=0.8") == [{"fr", 800}]
    end

    test "too many decimal places is rejected" do
      # RFC 7231 Section 5.3.1: maximum of 3 decimal places
      assert Parser.parse("en-US;q=0.8888, fr;q=0.8") == [{"fr", 800}]
    end

    test "negative value is rejected" do
      assert Parser.parse("en-US;q=-0.8, fr;q=0.8") == [{"fr", 800}]
    end

    test "malformed format is rejected" do
      assert Parser.parse("en-US;q=1., fr;q=0.8, de;q=01.0") == [{"fr", 800}]
    end

    test "shorthand notation is rejected per RFC 7231 Section 5.3.1" do
      # RFC 7231 requires: qvalue = ("0" ["." 0*3DIGIT]) | ("1" ["." 0*3("0")])
      # Shorthand ".8" is not valid; must be "0.8"
      assert Parser.parse("en-US;q=.8, fr;q=.123, de;q=1") == [{"de", 1000}]
    end

    test "mix of valid and invalid values keeps only valid entries" do
      # en-GB;q=1.5 invalid (>1), en;q=.7 invalid (shorthand),
      # fr;q=0.8888 invalid (>3 decimals)
      assert Parser.parse("da;q=1.0, en-GB;q=1.5, en;q=.7, fr;q=0.8888, de;q=0.9") == [
               {"da", 1000},
               {"de", 900}
             ]
    end

    test "1.x values where x is not all zeros are rejected" do
      assert Parser.parse("en;q=1.001, fr;q=1.1, de;q=0.8") == [{"de", 800}]
    end
  end

  # ---------------------------------------------------------------------------
  # Wildcards
  # ---------------------------------------------------------------------------

  describe "wildcards" do
    # RFC 4647 Section 2.1: The wildcard "*" is a valid basic language range

    test "wildcard with regular entries" do
      assert Parser.parse("fr, fr-CH;q=0.9, en;q=0.8, de;q=0.7, *;q=0.5") == [
               {"fr", 1000},
               {"fr-ch", 900},
               {"en", 800},
               {"de", 700},
               {"*", 500}
             ]
    end

    test "wildcard alone gets default quality" do
      assert Parser.parse("*") == [{"*", 1000}]
    end

    test "wildcard with zero quality" do
      assert Parser.parse("en, *;q=0") == [
               {"en", 1000},
               {"*", 0}
             ]
    end
  end

  # ---------------------------------------------------------------------------
  # Regex special characters (security)
  # ---------------------------------------------------------------------------

  describe "regex special characters" do
    # These tests ensure the parser safely handles potentially malicious input

    test "dot star pattern is rejected" do
      assert Parser.parse(".*") == []
    end

    test "dot in tag is rejected" do
      assert Parser.parse("en.US") == []
    end

    test "capturing group is rejected" do
      assert Parser.parse("(en)") == []
    end

    test "character class is rejected" do
      assert Parser.parse("[a-z]") == []
    end

    test "alternation is rejected" do
      assert Parser.parse("en|fr") == []
    end

    test "mixed valid and invalid ranges keeps only valid ranges" do
      assert Parser.parse("en, .*;q=0.8, fr;q=0.7") == [
               {"en", 1000},
               {"fr", 700}
             ]
    end
  end

  # ---------------------------------------------------------------------------
  # Field size limit (denial-of-service protection)
  # ---------------------------------------------------------------------------

  describe "field size limit" do
    # The parser rejects fields exceeding 4096 bytes to prevent processing
    # adversarially large headers.

    test "accepts a field at the size limit" do
      # Build a valid header just under 4096 bytes
      header = String.duplicate("en,", 1364) <> "fr"
      assert byte_size(header) <= 4096
      assert Parser.parse(header) != []
    end

    test "rejects a field exceeding the size limit" do
      header = String.duplicate("a", 4097)
      assert Parser.parse(header) == []
    end

    test "rejects a very large field" do
      header = String.duplicate("en, ", 2000)
      assert byte_size(header) > 4096
      assert Parser.parse(header) == []
    end
  end

  # ---------------------------------------------------------------------------
  # Range cap (denial-of-service protection)
  # ---------------------------------------------------------------------------

  describe "range cap" do
    # The parser limits the number of entries to @max_ranges (50) to bound
    # CPU and memory consumption on adversarial inputs.

    # Generates a valid 2-letter language tag from an index (0 → "aa", 1 → "ab", …)
    defp tag_at(i), do: <<div(i, 26) + ?a, rem(i, 26) + ?a>>

    test "accepts up to 50 entries" do
      header = Enum.map_join(0..49, ", ", fn i -> "#{tag_at(i)};q=0.5" end)
      result = Parser.parse(header)
      assert length(result) == 50
    end

    test "discards entries beyond the cap" do
      header = Enum.map_join(0..59, ", ", fn i -> "#{tag_at(i)};q=0.5" end)
      result = Parser.parse(header)
      assert length(result) == 50
    end

    test "preserves declaration order of retained entries" do
      # With 55 entries and a cap of 50, the tokenizer returns all 55 in
      # reverse order; Enum.take(50) keeps the last 50 declared (indices
      # 5–54); the reduce reverses them back to declaration order.
      header = Enum.map_join(0..54, ", ", fn i -> "#{tag_at(i)};q=0.5" end)
      result = Parser.parse(header)
      {first_tag, _} = List.first(result)
      {last_tag, _} = List.last(result)
      assert first_tag == "af"
      assert last_tag == "cc"
    end
  end

  # ---------------------------------------------------------------------------
  # RFC 4647 Section 2.1 Basic Language Range syntax
  # ---------------------------------------------------------------------------

  describe "RFC 4647 Section 2.1 Basic Language Range syntax" do
    # language-range = (1*8ALPHA *("-" 1*8alphanum)) / "*"
    # alphanum       = ALPHA / DIGIT

    test "variant subtags with numbers" do
      assert Parser.parse("de-CH-1996;q=0.9, de-CH;q=0.8") == [
               {"de-ch-1996", 900},
               {"de-ch", 800}
             ]
    end

    test "4-letter script subtags" do
      assert Parser.parse("zh-Hans-CN, zh-Hant-TW;q=0.9") == [
               {"zh-hans-cn", 1000},
               {"zh-hant-tw", 900}
             ]
    end

    test "dialect variant subtags" do
      assert Parser.parse("sl-IT-nedis;q=0.8, sl-nedis;q=0.7, sl;q=0.6") == [
               {"sl-it-nedis", 800},
               {"sl-nedis", 700},
               {"sl", 600}
             ]
    end

    test "year-based variant subtags" do
      # 1996 = German orthography reform, 1901 = traditional orthography
      assert Parser.parse("de-1996, de-1901;q=0.5") == [
               {"de-1996", 1000},
               {"de-1901", 500}
             ]
    end

    test "UN M.49 numeric region codes" do
      # 419 = Latin America and the Caribbean
      assert Parser.parse("es-419;q=0.9, es;q=0.8") == [
               {"es-419", 900},
               {"es", 800}
             ]
    end

    test "subtag exceeding 8 characters is rejected" do
      assert Parser.parse("en-verylongsubtag") == []
    end

    test "primary subtag exceeding 8 characters is rejected" do
      assert Parser.parse("verylongprimary-US") == []
    end

    test "primary subtag containing digits is rejected" do
      # Primary subtag must be ALPHA only
      assert Parser.parse("e2-US") == []
    end

    test "numeric primary subtag is rejected" do
      assert Parser.parse("123-US") == []
    end

    test "empty subtag (double hyphen) is rejected" do
      assert Parser.parse("en--US") == []
    end

    test "single character primary subtag is accepted" do
      assert Parser.parse("a") == [{"a", 1000}]
    end

    test "8 character primary subtag is accepted (maximum allowed)" do
      assert Parser.parse("abcdefgh") == [{"abcdefgh", 1000}]
    end
  end

  # ---------------------------------------------------------------------------
  # Input type validation
  # ---------------------------------------------------------------------------

  describe "input type validation" do
    test "raises ArgumentError for integer" do
      assert_raise ArgumentError, fn -> Parser.parse(42) end
    end

    test "raises ArgumentError for list" do
      assert_raise ArgumentError, fn -> Parser.parse(["en"]) end
    end

    test "raises ArgumentError for atom" do
      assert_raise ArgumentError, fn -> Parser.parse(:en) end
    end

    test "raises ArgumentError for map" do
      assert_raise ArgumentError, fn -> Parser.parse(%{en: 1}) end
    end

    test "accepts a string" do
      Parser.parse("en")
    end

    test "accepts nil" do
      Parser.parse(nil)
    end

    test "accepts an empty string" do
      Parser.parse("")
    end
  end
end
