# SPDX-License-Identifier: MIT

defmodule AcceptLanguageTest do
  use ExUnit.Case, async: true

  # Integration tests for the AcceptLanguage module.
  #
  # These tests verify the complete parsing and matching flow as defined in:
  # - RFC 7231 Section 5.3.5 (Accept-Language header)
  # - RFC 7231 Section 5.3.1 (Quality values)
  # - RFC 4647 Section 3.3.1 (Basic Filtering)
  #
  # See: https://www.rfc-editor.org/rfc/rfc7231#section-5.3.5
  # See: https://www.rfc-editor.org/rfc/rfc4647#section-3.3.1

  # ---------------------------------------------------------------------------
  # Absent or empty header
  # ---------------------------------------------------------------------------

  describe "absent or empty header" do
    test "nil input matches no languages" do
      assert AcceptLanguage.negotiate(nil, [:en, :fr]) == nil
    end

    test "empty string matches no languages" do
      assert AcceptLanguage.negotiate("", [:en, :fr]) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # negotiate/2 without wildcards (ported from Ruby Parser#match specs)
  # ---------------------------------------------------------------------------

  describe "negotiate/2 without wildcards" do
    @header "da, en-GB;q=0.8, en;q=0.7"

    test "returns exact match" do
      assert AcceptLanguage.negotiate(@header, [:"en-GB"]) == :"en-GB"
    end

    test "returns prefix match with single option" do
      assert AcceptLanguage.negotiate(@header, [:en]) == :en
    end

    test "returns best quality match with multiple options" do
      assert AcceptLanguage.negotiate(@header, [:en, :"en-GB"]) == :"en-GB"
    end

    test "returns nil when no match is available" do
      assert AcceptLanguage.negotiate(@header, [:fr]) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # negotiate/2 with wildcards (ported from Ruby Parser#match specs)
  # ---------------------------------------------------------------------------

  describe "negotiate/2 with wildcards" do
    @header "fr, fr-CH;q=0.9, en;q=0.8, de;q=0.7, *;q=0.5"

    test "returns preferred language" do
      assert AcceptLanguage.negotiate(@header, [:fr]) == :fr
    end

    test "returns wildcard match when only unmatched language is available" do
      assert AcceptLanguage.negotiate(@header, [:ja]) == :ja
    end

    test "returns specific match over wildcard" do
      assert AcceptLanguage.negotiate(@header, [:ja, :fr]) == :fr
    end
  end

  # ---------------------------------------------------------------------------
  # Integration: RFC 7231 Section 5.3.5 example
  # ---------------------------------------------------------------------------

  describe "RFC 7231 Section 5.3.5 example" do
    # "da, en-gb;q=0.8, en;q=0.7"
    # "I prefer Danish, but will accept British English and other types of English."
    @header "da, en-gb;q=0.8, en;q=0.7"

    test "prefers Danish when available" do
      assert AcceptLanguage.negotiate(@header, [:da, :en, :"en-GB"]) == :da
    end

    test "falls back to British English when Danish is unavailable" do
      assert AcceptLanguage.negotiate(@header, [:en, :"en-GB"]) == :"en-GB"
    end

    test "falls back to English when neither Danish nor British English is available" do
      assert AcceptLanguage.negotiate(@header, [:en, :fr]) == :en
    end

    test "returns nil when no preferred language is available" do
      assert AcceptLanguage.negotiate(@header, [:fr, :de]) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # Integration: wildcard and exclusion
  # ---------------------------------------------------------------------------

  describe "wildcard and exclusion" do
    # "*, en;q=0" means "any language except English"
    @header "*, en;q=0"

    test "accepts any language except English" do
      assert AcceptLanguage.negotiate(@header, [:fr]) == :fr
    end

    test "rejects English" do
      assert AcceptLanguage.negotiate(@header, [:en]) == nil
    end

    test "rejects English variants via prefix matching" do
      assert AcceptLanguage.negotiate(@header, [:"en-US", :"en-GB"]) == nil
    end

    test "prefers non-English when both are available" do
      assert AcceptLanguage.negotiate(@header, [:en, :fr, :de]) == :fr
    end
  end

  # ---------------------------------------------------------------------------
  # Integration: script subtags
  # ---------------------------------------------------------------------------

  describe "script subtags" do
    # Chinese with script subtags for Traditional vs Simplified
    @header "zh-Hant, zh-Hans;q=0.9, zh;q=0.8"

    test "prefers Traditional Chinese" do
      assert AcceptLanguage.negotiate(@header, [:"zh-Hant-TW", :"zh-Hans-CN"]) == :"zh-Hant-TW"
    end

    test "falls back to Simplified Chinese" do
      assert AcceptLanguage.negotiate(@header, [:"zh-Hans-CN", :zh]) == :"zh-Hans-CN"
    end

    test "falls back to generic Chinese" do
      assert AcceptLanguage.negotiate(@header, [:zh, :en]) == :zh
    end
  end

  # ---------------------------------------------------------------------------
  # Integration: variant subtags
  # ---------------------------------------------------------------------------

  describe "variant subtags" do
    # German orthography variants
    @header "de-1996, de;q=0.9"

    test "prefers 1996 orthography" do
      assert AcceptLanguage.negotiate(@header, [:"de-CH-1996", :"de-CH"]) == :"de-CH-1996"
    end

    test "falls back to generic German" do
      assert AcceptLanguage.negotiate(@header, [:"de-AT", :"de-CH"]) == :"de-AT"
    end
  end

  # ---------------------------------------------------------------------------
  # Integration: quality value ordering
  # ---------------------------------------------------------------------------

  describe "quality value ordering" do
    test "respects quality value ordering" do
      assert AcceptLanguage.negotiate("fr;q=0.7, en;q=0.8, de;q=0.9", [:fr, :en, :de]) == :de
    end
  end

  # ---------------------------------------------------------------------------
  # Integration: declaration order tie-breaking
  # ---------------------------------------------------------------------------

  describe "declaration order tie-breaking" do
    # When quality values are equal, declaration order wins
    test "prefers first declared language when qualities are equal" do
      assert AcceptLanguage.negotiate("en;q=0.8, fr;q=0.8, de;q=0.8", [:de, :fr, :en]) == :en
    end
  end

  # ---------------------------------------------------------------------------
  # Integration: case-insensitive matching
  # ---------------------------------------------------------------------------

  describe "case-insensitive matching" do
    @header "EN-US"

    test "matches regardless of case" do
      assert AcceptLanguage.negotiate(@header, [:"en-us"]) == :"en-us"
    end

    test "preserves the case of available language tags" do
      assert AcceptLanguage.negotiate(@header, [:"en-US"]) == :"en-US"
    end
  end

  # ---------------------------------------------------------------------------
  # Integration: prefix matching
  # ---------------------------------------------------------------------------

  describe "prefix matching" do
    # RFC 4647 Section 3.3.1
    @header "en"

    test "matches exact tag" do
      assert AcceptLanguage.negotiate(@header, [:en]) == :en
    end

    test "matches via prefix" do
      assert AcceptLanguage.negotiate(@header, [:"en-US"]) == :"en-US"
    end

    test "does not match different language with similar prefix" do
      assert AcceptLanguage.negotiate(@header, [:eng]) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # Integration: real-world browser headers
  # ---------------------------------------------------------------------------

  describe "real-world browser headers" do
    test "Chrome on macOS (US)" do
      assert AcceptLanguage.negotiate("en-US,en;q=0.9", [:"en-US", :"en-GB", :en]) == :"en-US"
    end

    test "Firefox with multiple languages — prefers French (France)" do
      result =
        AcceptLanguage.negotiate(
          "fr-FR,fr;q=0.9,en-US;q=0.8,en;q=0.7",
          [:en, :fr, :"fr-FR", :"en-US"]
        )

      assert result == :"fr-FR"
    end

    test "Firefox with multiple languages — falls back appropriately" do
      result =
        AcceptLanguage.negotiate(
          "fr-FR,fr;q=0.9,en-US;q=0.8,en;q=0.7",
          [:en, :"en-US"]
        )

      assert result == :"en-US"
    end

    test "Safari with Chinese variants — prefers Taiwan Chinese" do
      result =
        AcceptLanguage.negotiate(
          "zh-TW,zh-Hant;q=0.9,zh;q=0.8,en-US;q=0.7,en;q=0.6",
          [:"zh-TW", :"zh-CN", :en]
        )

      assert result == :"zh-TW"
    end

    test "Safari with Chinese variants — falls back to Traditional Chinese" do
      result =
        AcceptLanguage.negotiate(
          "zh-TW,zh-Hant;q=0.9,zh;q=0.8,en-US;q=0.7,en;q=0.6",
          [:"zh-Hant-HK", :"zh-Hans-CN", :en]
        )

      assert result == :"zh-Hant-HK"
    end
  end
end
