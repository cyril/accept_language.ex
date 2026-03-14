# SPDX-License-Identifier: MIT

defmodule AcceptLanguage.MatcherTest do
  use ExUnit.Case, async: true

  alias AcceptLanguage.Matcher

  # Tests for the Basic Filtering matching scheme defined in RFC 4647 Section 3.3.1.
  #
  # The Matcher expects a list of {downcased_tag, quality} tuples where:
  # - Tags are downcased strings
  # - Quality values are integers 0–1000
  #
  # See: https://www.rfc-editor.org/rfc/rfc4647#section-3.3.1
  # See: https://www.rfc-editor.org/rfc/rfc7231#section-5.3.5

  # ---------------------------------------------------------------------------
  # Type validation
  # ---------------------------------------------------------------------------

  describe "type validation" do
    @range [{"en", 1000}]

    test "raises ArgumentError when passing a string instead of atom" do
      assert_raise ArgumentError, fn -> Matcher.call(@range, ["en"]) end
    end

    test "raises ArgumentError when passing an integer instead of atom" do
      assert_raise ArgumentError, fn -> Matcher.call(@range, [42]) end
    end

    test "raises ArgumentError when passing nil instead of atom" do
      assert_raise ArgumentError, fn -> Matcher.call(@range, [nil]) end
    end

    test "raises ArgumentError when passing mixed types including a non-atom" do
      assert_raise ArgumentError, fn -> Matcher.call(@range, [:en, "fr"]) end
    end

    test "does not raise when passing valid atoms" do
      Matcher.call(@range, [:en, :fr])
    end
  end

  # ---------------------------------------------------------------------------
  # Chinese language matching
  # ---------------------------------------------------------------------------

  describe "when asking for Chinese (Taiwan)" do
    @range [{"zh-tw", 1000}]

    test "does not match generic Chinese" do
      assert Matcher.call(@range, [:zh]) == nil
    end

    test "does not match Chinese (Hong Kong)" do
      assert Matcher.call(@range, [:"zh-HK"]) == nil
    end

    test "matches Chinese (Taiwan)" do
      assert Matcher.call(@range, [:"zh-TW"]) == :"zh-TW"
    end

    test "does not match Uyghur (China)" do
      assert Matcher.call(@range, [:"ug-CN"]) == nil
    end
  end

  describe "when asking for Chinese" do
    @range [{"zh", 1000}]

    test "matches generic Chinese" do
      assert Matcher.call(@range, [:zh]) == :zh
    end

    test "matches Chinese (Hong Kong) via prefix" do
      assert Matcher.call(@range, [:"zh-HK"]) == :"zh-HK"
    end

    test "matches Chinese (Taiwan) via prefix" do
      assert Matcher.call(@range, [:"zh-TW"]) == :"zh-TW"
    end

    test "does not match Uyghur (China)" do
      assert Matcher.call(@range, [:"ug-CN"]) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # Quality values
  # ---------------------------------------------------------------------------

  describe "quality values: prefer Danish, accept British English and English" do
    # "da, en-gb;q=0.8, en;q=0.7"
    @range [{"da", 1000}, {"en-gb", 800}, {"en", 700}]

    test "prefers Danish when all are available" do
      assert Matcher.call(@range, [:da, :"en-GB", :en]) == :da
    end

    test "prefers Danish over British English" do
      assert Matcher.call(@range, [:da, :"en-GB"]) == :da
    end

    test "prefers Danish over English" do
      assert Matcher.call(@range, [:da, :en]) == :da
    end

    test "returns Danish when only Danish is available" do
      assert Matcher.call(@range, [:da]) == :da
    end

    test "prefers British English over English" do
      assert Matcher.call(@range, [:"en-GB", :en]) == :"en-GB"
    end

    test "returns British English when only it is available" do
      assert Matcher.call(@range, [:"en-GB"]) == :"en-GB"
    end

    test "returns English when only it is available" do
      assert Matcher.call(@range, [:en]) == :en
    end

    test "returns nil when none of the preferred languages are available" do
      assert Matcher.call(@range, [:fr, :de]) == nil
    end
  end

  describe "quality values: accept German (Luxembourg) or any language except English" do
    # "de-LU, *;q=0.5, en;q=0"
    @range [{"de-lu", 1000}, {"*", 500}, {"en", 0}]

    test "prefers German (Luxembourg) when all are available" do
      assert Matcher.call(@range, [:"de-LU", :en, :ru]) == :"de-LU"
    end

    test "prefers German (Luxembourg) over excluded English" do
      assert Matcher.call(@range, [:"de-LU", :en]) == :"de-LU"
    end

    test "prefers German (Luxembourg) with Russian available" do
      assert Matcher.call(@range, [:"de-LU", :ru]) == :"de-LU"
    end

    test "returns German (Luxembourg) when only it is available" do
      assert Matcher.call(@range, [:"de-LU"]) == :"de-LU"
    end

    test "returns Russian via wildcard when English is excluded" do
      assert Matcher.call(@range, [:en, :ru]) == :ru
    end

    test "returns nil when only excluded English is available" do
      assert Matcher.call(@range, [:en]) == nil
    end

    test "returns Russian via wildcard" do
      assert Matcher.call(@range, [:ru]) == :ru
    end

    test "returns nil when no languages are available" do
      assert Matcher.call(@range, []) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # Case-insensitive matching
  # ---------------------------------------------------------------------------

  describe "case-insensitive matching" do
    # RFC 4647 Section 2: "Language tags and thus language ranges are to be
    # treated as case-insensitive."
    # Matcher always receives lowercase keys from Parser
    @range [{"en-nz", 1000}]

    test "matches and preserves uppercase tag" do
      assert Matcher.call(@range, [:"EN-NZ"]) == :"EN-NZ"
    end

    test "matches and preserves lowercase tag" do
      assert Matcher.call(@range, [:"en-nz"]) == :"en-nz"
    end

    test "matches and preserves mixed case tag" do
      assert Matcher.call(@range, [:"En-Nz"]) == :"En-Nz"
    end

    test "matches and preserves standard case tag" do
      assert Matcher.call(@range, [:"en-NZ"]) == :"en-NZ"
    end
  end

  # ---------------------------------------------------------------------------
  # Identical quality values (declaration order tie-breaking)
  # ---------------------------------------------------------------------------

  describe "identical quality values: two languages" do
    test "prefers English when declared first" do
      assert Matcher.call([{"en", 800}, {"fr", 800}], [:en, :fr]) == :en
    end

    test "prefers French when declared first" do
      assert Matcher.call([{"fr", 800}, {"en", 800}], [:en, :fr]) == :fr
    end
  end

  describe "identical quality values: three languages" do
    # "de;q=0.8, en;q=0.8, fr;q=0.8"
    @range [{"de", 800}, {"en", 800}, {"fr", 800}]

    test "prefers German (declared first)" do
      assert Matcher.call(@range, [:fr, :en, :de]) == :de
    end

    test "prefers English when German is not available" do
      assert Matcher.call(@range, [:fr, :en]) == :en
    end

    test "returns French when only French is available" do
      assert Matcher.call(@range, [:fr]) == :fr
    end
  end

  describe "identical quality values: mixed with different values" do
    # "da, en;q=0.8, fr;q=0.8, de;q=0.7"
    @range [{"da", 1000}, {"en", 800}, {"fr", 800}, {"de", 700}]

    test "prefers Danish (highest q-value)" do
      assert Matcher.call(@range, [:de, :fr, :en, :da]) == :da
    end

    test "prefers English over French when Danish is unavailable (same q, declared first)" do
      assert Matcher.call(@range, [:de, :fr, :en]) == :en
    end

    test "returns German when it is the only option" do
      assert Matcher.call(@range, [:de]) == :de
    end
  end

  describe "identical quality values: all implicit q=1" do
    # "en, fr, de" (all with q=1.0)
    test "prefers English (declared first)" do
      assert Matcher.call([{"en", 1000}, {"fr", 1000}, {"de", 1000}], [:de, :fr, :en]) == :en
    end
  end

  # ---------------------------------------------------------------------------
  # RFC 4647 Section 3.3.1 Basic Filtering prefix matching
  # ---------------------------------------------------------------------------

  describe "prefix matching: range 'zh'" do
    @range [{"zh", 1000}]

    test "exact match with 'zh'" do
      assert Matcher.call(@range, [:zh]) == :zh
    end

    test "prefix match with 'zh-TW' (followed by hyphen)" do
      assert Matcher.call(@range, [:"zh-TW"]) == :"zh-TW"
    end

    test "prefix match with 'zh-Hans-CN' (nested subtags)" do
      assert Matcher.call(@range, [:"zh-Hans-CN"]) == :"zh-Hans-CN"
    end

    test "does not match 'zhx' (no hyphen boundary)" do
      assert Matcher.call(@range, [:zhx]) == nil
    end

    test "does not match 'zhx-Hans' (different language code)" do
      assert Matcher.call(@range, [:"zhx-Hans"]) == nil
    end
  end

  describe "prefix matching: range 'en'" do
    @range [{"en", 1000}]

    test "does not match 'english' (not a subtag)" do
      assert Matcher.call(@range, [:english]) == nil
    end

    test "matches 'en-US' via prefix" do
      assert Matcher.call(@range, [:"en-US"]) == :"en-US"
    end

    test "matches 'en-Latn-US' via prefix (multiple subtags)" do
      assert Matcher.call(@range, [:"en-Latn-US"]) == :"en-Latn-US"
    end
  end

  describe "prefix matching: range 'en-us'" do
    @range [{"en-us", 1000}]

    test "does not match 'en' (more specific range cannot match less specific tag)" do
      assert Matcher.call(@range, [:en]) == nil
    end

    test "matches 'en-US' exactly" do
      assert Matcher.call(@range, [:"en-US"]) == :"en-US"
    end

    test "does not match 'en-GB' (different region)" do
      assert Matcher.call(@range, [:"en-GB"]) == nil
    end
  end

  describe "prefix matching: range 'de-de' (RFC 4647 Section 3.3.1 example)" do
    @range [{"de-de", 1000}]

    test "matches 'de-DE-1996' via prefix" do
      assert Matcher.call(@range, [:"de-DE-1996"]) == :"de-DE-1996"
    end

    test "does not match 'de-Deva' (de-de is not a prefix of de-Deva)" do
      assert Matcher.call(@range, [:"de-Deva"]) == nil
    end

    test "does not match 'de-Latn-DE' (de-de is not a prefix of de-Latn-DE)" do
      assert Matcher.call(@range, [:"de-Latn-DE"]) == nil
    end
  end

  describe "prefix matching: exclusions (q=0) respecting hyphen boundary" do
    # "*, zh;q=0"
    @range [{"*", 1000}, {"zh", 0}]

    test "excludes 'zh-TW' because it matches the 'zh' prefix" do
      assert Matcher.call(@range, [:"zh-TW"]) == nil
    end

    test "accepts 'zhx-Hans' because 'zhx' does not match 'zh' prefix" do
      assert Matcher.call(@range, [:"zhx-Hans"]) == :"zhx-Hans"
    end
  end

  describe "prefix matching: wildcard respecting hyphen boundary" do
    # "zh, *;q=0.5"
    @range [{"zh", 1000}, {"*", 500}]

    test "matches 'zh-TW' via prefix over wildcard" do
      assert Matcher.call(@range, [:"zh-TW", :"zhx-Hans"]) == :"zh-TW"
    end

    test "matches 'zhx-Hans' via wildcard (not via 'zh' prefix)" do
      assert Matcher.call(@range, [:"zhx-Hans"]) == :"zhx-Hans"
    end
  end

  # ---------------------------------------------------------------------------
  # Wildcard behavior
  # ---------------------------------------------------------------------------

  describe "wildcard as the only range" do
    test "matches the first available language" do
      assert Matcher.call([{"*", 1000}], [:en, :fr, :de]) == :en
    end
  end

  describe "wildcard with lower priority than explicit ranges" do
    # "fr, *;q=0.5"
    @range [{"fr", 1000}, {"*", 500}]

    test "prefers French (explicit match)" do
      assert Matcher.call(@range, [:fr, :en]) == :fr
    end

    test "matches via wildcard when only non-French languages are available" do
      assert Matcher.call(@range, [:en, :de]) == :en
    end
  end

  # ---------------------------------------------------------------------------
  # Wildcard exclusion (q=0)
  # ---------------------------------------------------------------------------

  describe "wildcard exclusion: '*;q=0' alone" do
    test "rejects all languages" do
      assert Matcher.call([{"*", 0}], [:en, :fr, :de]) == nil
    end
  end

  describe "wildcard exclusion: '*;q=0' with explicit preferences" do
    # "en, fr;q=0.8, *;q=0"
    @range [{"en", 1000}, {"fr", 800}, {"*", 0}]

    test "accepts explicitly listed language" do
      assert Matcher.call(@range, [:en]) == :en
    end

    test "accepts prefix of explicitly listed language" do
      assert Matcher.call(@range, [:"en-GB"]) == :"en-GB"
    end

    test "rejects non-listed language" do
      assert Matcher.call(@range, [:de]) == nil
    end

    test "returns best explicitly listed match among mixed options" do
      assert Matcher.call(@range, [:en, :fr, :de, :ja]) == :en
    end
  end

  describe "wildcard exclusion: '*;q=0' with explicit exclusions" do
    # "en, de;q=0, *;q=0"
    @range [{"en", 1000}, {"de", 0}, {"*", 0}]

    test "accepts only the explicitly allowed language" do
      assert Matcher.call(@range, [:en, :de, :fr]) == :en
    end

    test "rejects all when only excluded languages are available" do
      assert Matcher.call(@range, [:de, :fr]) == nil
    end
  end

  describe "wildcard with positive quality and specific exclusions" do
    # "*, en;q=0"
    @range [{"*", 1000}, {"en", 0}]

    test "accepts non-excluded language via wildcard" do
      assert Matcher.call(@range, [:fr]) == :fr
    end

    test "rejects excluded language" do
      assert Matcher.call(@range, [:en]) == nil
    end

    test "rejects prefix of excluded language" do
      assert Matcher.call(@range, [:"en-GB"]) == nil
    end

    test "returns first non-excluded language via wildcard" do
      assert Matcher.call(@range, [:en, :fr, :de]) == :fr
    end
  end

  # ---------------------------------------------------------------------------
  # Edge cases
  # ---------------------------------------------------------------------------

  describe "empty available languages" do
    test "returns nil" do
      assert Matcher.call([{"en", 1000}, {"fr", 1000}], []) == nil
    end
  end

  describe "empty languages_range (no preferences)" do
    test "returns nil" do
      assert Matcher.call([], [:en, :fr]) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # Return type
  # ---------------------------------------------------------------------------

  describe "return type" do
    test "returns an atom" do
      assert is_atom(Matcher.call([{"en", 1000}], [:en]))
    end

    test "returns the exact atom passed in" do
      assert Matcher.call([{"en", 1000}], [:en]) == :en
    end

    test "returns the exact atom passed in for complex tags" do
      assert Matcher.call([{"zh-hant", 1000}], [:"zh-Hant-TW"]) == :"zh-Hant-TW"
    end
  end
end
