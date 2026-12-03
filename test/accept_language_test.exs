# SPDX-License-Identifier: MIT

defmodule AcceptLanguageTest do
  use ExUnit.Case, async: true

  doctest AcceptLanguage

  # The negotiation rules themselves are covered by the shared vectors (see
  # `AcceptLanguage.VectorsTest`). This file covers what the vectors cannot
  # express: an absent field, argument types, the two limits, and bytes that
  # are not text.

  describe "absent field" do
    test "returns nil" do
      assert AcceptLanguage.negotiate(nil, [:en, :fr]) == nil
      assert AcceptLanguage.negotiate(nil, ["en", "fr"]) == nil
      assert AcceptLanguage.negotiate(nil, []) == nil
    end
  end

  describe "result" do
    test "is the available element itself, atom or string" do
      assert AcceptLanguage.negotiate("en-gb", [:"en-GB"]) === :"en-GB"
      assert AcceptLanguage.negotiate("en-gb", ["en-GB"]) === "en-GB"
      assert AcceptLanguage.negotiate("EN-GB", ["en-gb"]) === "en-gb"
    end

    test "comes from a list mixing atoms and strings" do
      assert AcceptLanguage.negotiate("fr, en;q=0.5", [:en, "fr"]) === "fr"
      assert AcceptLanguage.negotiate("fr;q=0.5, en", [:en, "fr"]) === :en
    end

    test "is the first of two spellings of the same tag" do
      assert AcceptLanguage.negotiate("en", ["en", :en]) === "en"
      assert AcceptLanguage.negotiate("en", [:en, "en"]) === :en
    end
  end

  describe "argument types" do
    test "raises ArgumentError when the field is neither a string nor nil" do
      for field <- [42, :en, ["en"], ~c"en", %{}, 1.0, <<1::size(3)>>] do
        assert_raise ArgumentError, ~r/field must be a string or nil/, fn ->
          AcceptLanguage.negotiate(field, [:en])
        end
      end
    end

    test "raises ArgumentError when an available tag is neither an atom nor a string" do
      for langtag <- [42, nil, ~c"en", {:en}, %{}] do
        assert_raise ArgumentError, ~r/language tag must be an atom or a string/, fn ->
          AcceptLanguage.negotiate("en", [:en, langtag])
        end
      end
    end

    test "checks the available tags whatever the field" do
      for field <- [nil, "", "*;q=0", "fr", String.duplicate("a", 5000)] do
        assert_raise ArgumentError, fn -> AcceptLanguage.negotiate(field, [:fr, 42]) end
      end
    end

    test "raises FunctionClauseError when the available tags are not a list" do
      for available <- [:en, "en", nil, %{}, {:en, :fr}] do
        assert_raise FunctionClauseError, fn -> AcceptLanguage.negotiate("en", available) end
        assert_raise FunctionClauseError, fn -> AcceptLanguage.negotiate(nil, available) end
      end
    end
  end

  describe "field size limit" do
    # "en" followed by commas: empty elements are ignored, whatever their number.
    defp field_of(size), do: "en" <> String.duplicate(",", size - 2)

    test "a field of 4096 bytes is parsed" do
      assert byte_size(field_of(4096)) == 4096
      assert AcceptLanguage.negotiate(field_of(4096), [:en]) == :en
    end

    test "a field of 4097 bytes is treated as absent" do
      assert byte_size(field_of(4097)) == 4097
      assert AcceptLanguage.negotiate(field_of(4097), [:en]) == nil
    end

    test "a very large field is treated as absent" do
      assert AcceptLanguage.negotiate(String.duplicate("en,", 1_000_000), [:en]) == nil
    end
  end

  describe "element limit" do
    # 49 distinct valid ranges: "aa-a", "aa-b", ...
    @filler Enum.map_join(1..49, ",", &"aa-#{Integer.to_string(&1, 36)}")

    test "the 50th element is considered" do
      assert AcceptLanguage.negotiate(@filler <> ",fr", [:fr]) == :fr
    end

    test "the 51st element is ignored" do
      assert AcceptLanguage.negotiate(@filler <> ",en,fr", [:fr]) == nil
      assert AcceptLanguage.negotiate(@filler <> ",en,fr", [:fr, :en]) == :en
    end

    test "the first elements are the ones that are kept" do
      assert AcceptLanguage.negotiate("fr," <> @filler <> ",en", [:en, :fr]) == :fr
    end

    test "an invalid element counts toward the limit" do
      assert AcceptLanguage.negotiate("123," <> @filler <> ",fr", [:fr]) == nil
    end

    test "an empty element does not count toward the limit" do
      assert AcceptLanguage.negotiate(", ,\t," <> @filler <> ",fr", [:fr]) == :fr
    end

    test "a repeated range counts each time" do
      assert AcceptLanguage.negotiate(String.duplicate("en,", 50) <> "fr", [:fr]) == nil
    end
  end

  describe "bytes that are not text" do
    test "an element that is not valid UTF-8 is ignored, the others are used" do
      assert AcceptLanguage.negotiate("en, \xFF", [:en]) == :en
      assert AcceptLanguage.negotiate(<<0xFF, ", en">>, [:en]) == :en
      assert AcceptLanguage.negotiate(<<"en", 0xFF>>, [:en]) == nil
      assert AcceptLanguage.negotiate(<<0xC3, 0x28>>, [:en]) == nil
    end

    test "control characters are not whitespace" do
      for byte <- [0x00, ?\n, ?\r, 0x0B, 0x0C, 0x1F, 0x7F] do
        assert AcceptLanguage.negotiate(<<"en", byte>>, [:en]) == nil
        assert AcceptLanguage.negotiate(<<byte, "en">>, [:en]) == nil
        assert AcceptLanguage.negotiate(<<"en;q=0.5", byte>>, [:en]) == nil
      end
    end

    test "Unicode whitespace is not whitespace" do
      for space <- ["\u00A0", "\u2003", "\u3000", "\uFEFF"] do
        assert AcceptLanguage.negotiate(space <> "en", [:en]) == nil
        assert AcceptLanguage.negotiate("en" <> space, [:en]) == nil
      end
    end

    test "non-ASCII letters are not folded to ASCII" do
      # U+212A KELVIN SIGN and U+017F LATIN SMALL LETTER LONG S lowercase or
      # case-fold to "k" and "s" under Unicode rules.
      assert AcceptLanguage.negotiate("\u212A", [:k]) == nil
      assert AcceptLanguage.negotiate("s", ["\u017F"]) == nil
      assert AcceptLanguage.negotiate("k", ["\u212A"]) == nil
      assert AcceptLanguage.negotiate("s, k", [:"\u017F", :"\u212A"]) == nil
    end

    test "an available tag that is not valid UTF-8 only matches the wildcard" do
      assert AcceptLanguage.negotiate("en", [<<0xFF>>]) == nil
      assert AcceptLanguage.negotiate("*", [<<0xFF>>]) == <<0xFF>>
    end

    test "no binary makes negotiation raise" do
      :rand.seed(:exsss, {1, 2, 3})
      alphabet = ~c"enfr-*;q=01.,, \t" ++ [0x00, 0xFF, ?\n, ?E, ?Q]

      for _ <- 1..2_000 do
        field = for _ <- 1..:rand.uniform(40), into: <<>>, do: <<Enum.random(alphabet)>>

        assert AcceptLanguage.negotiate(field, [:en, "fr", :"en-US"]) in [
                 nil,
                 :en,
                 "fr",
                 :"en-US"
               ]
      end
    end
  end
end
