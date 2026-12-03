# SPDX-License-Identifier: MIT

defmodule AcceptLanguage.ParserTest do
  use ExUnit.Case, async: true

  alias AcceptLanguage.Parser

  doctest Parser

  # Unit tests for the internal representation produced by the parser:
  # `%{range => {quality, position}}`. See Section 3 of SPECIFICATION.md.

  describe "absent or empty field" do
    test "yields no ranges" do
      assert Parser.parse(nil) == %{}
      assert Parser.parse("") == %{}
      assert Parser.parse(" \t ") == %{}
      assert Parser.parse(",, ,") == %{}
    end
  end

  describe "ranges" do
    test "are lowercased" do
      assert Parser.parse("EN-us, ZH-Hant-TW") == %{
               "en-us" => {1000, 0},
               "zh-hant-tw" => {1000, 1}
             }
    end

    test "include the wildcard" do
      assert Parser.parse("*") == %{"*" => {1000, 0}}
      assert Parser.parse("fr, *;q=0.5") == %{"fr" => {1000, 0}, "*" => {500, 1}}
    end

    test "accept 1 to 8 letters, then subtags of 1 to 8 letters or digits" do
      for range <- ~w(a abcdefgh en-a en-abcdefgh de-ch-1996 es-419 sl-rozaj-biske x-1-2-3) do
        assert Parser.parse(range) == %{range => {1000, 0}}
      end
    end

    test "reject everything else" do
      for range <-
            ~w(abcdefghi en-abcdefghi 123 e1 1en en--us -en en- en_us en.us en* ** *-en en-*) do
        assert Parser.parse(range) == %{}
      end
    end
  end

  describe "quality values" do
    test "default to 1000" do
      assert Parser.parse("en") == %{"en" => {1000, 0}}
    end

    test "are scaled to integers from 0 to 1000" do
      for {qvalue, quality} <- [
            {"0", 0},
            {"0.", 0},
            {"0.0", 0},
            {"0.00", 0},
            {"0.000", 0},
            {"0.001", 1},
            {"0.01", 10},
            {"0.1", 100},
            {"0.12", 120},
            {"0.123", 123},
            {"0.5", 500},
            {"0.50", 500},
            {"0.500", 500},
            {"0.999", 999},
            {"1", 1000},
            {"1.", 1000},
            {"1.0", 1000},
            {"1.00", 1000},
            {"1.000", 1000}
          ] do
        assert Parser.parse("en;q=" <> qvalue) == %{"en" => {quality, 0}}
      end
    end

    test "accept an uppercase Q" do
      assert Parser.parse("en;Q=0.5") == %{"en" => {500, 0}}
    end

    test "are rejected with their element when invalid" do
      for qvalue <- ~w(1.001 1.5 2 10 0.1234 1.0000 -0.5 +1 .5 01 00.5 0.5x 1e0 0x1) ++ [""] do
        assert Parser.parse("en;q=" <> qvalue) == %{}
      end
    end
  end

  describe "parameters" do
    test "other than a single weight invalidate the element" do
      for element <- ~w(en; en;q en;level=1 en;q=0.5; en;q=0.5;q=0.9 en;;q=0.5 en;level=1;q=0.5) do
        assert Parser.parse(element) == %{}
      end
    end
  end

  describe "whitespace" do
    test "is optional around elements, ranges and the semicolon" do
      assert Parser.parse(" en \t;\t q=0.5 ,\tfr\t") == %{"en" => {500, 0}, "fr" => {1000, 1}}
    end

    test "is not allowed inside a range or a weight" do
      for element <- ["e n", "en -us", "en- us", "en;q =0.5", "en;q= 0.5", "en;q=0 .5"] do
        assert Parser.parse(element) == %{}
      end
    end

    test "is limited to space and horizontal tab" do
      for byte <- [?\n, ?\r, 0x0B, 0x0C, 0x00] do
        assert Parser.parse(<<byte, "en">>) == %{}
        assert Parser.parse(<<"en", byte>>) == %{}
      end

      assert Parser.parse("\u00A0en") == %{}
    end
  end

  describe "positions" do
    test "count valid and invalid elements, not empty ones" do
      assert Parser.parse("en, 123, , fr,, de;q=2, ja") ==
               %{"en" => {1000, 0}, "fr" => {1000, 2}, "ja" => {1000, 4}}
    end
  end

  describe "repeated ranges" do
    test "retain an exclusion, wherever it is" do
      assert Parser.parse("en;q=0, en") == %{"en" => {0, 0}}
      assert Parser.parse("en, en;q=0") == %{"en" => {0, 1}}
      assert Parser.parse("en;q=0.5, en;q=0, en") == %{"en" => {0, 1}}
      assert Parser.parse("*, *;q=0") == %{"*" => {0, 1}}
    end

    test "retain the first exclusion" do
      assert Parser.parse("en;q=0, en;q=0.0") == %{"en" => {0, 0}}
    end

    test "otherwise retain the highest quality" do
      assert Parser.parse("en;q=0.5, en;q=0.9") == %{"en" => {900, 1}}
      assert Parser.parse("en;q=0.9, en;q=0.5") == %{"en" => {900, 0}}
    end

    test "retain the earliest occurrence of the highest quality" do
      assert Parser.parse("en;q=0.9, fr, EN;q=0.9") == %{"en" => {900, 0}, "fr" => {1000, 1}}
    end
  end

  describe "field size limit" do
    test "a field of 4096 bytes is parsed" do
      field = "en" <> String.duplicate(" ", 4094)

      assert byte_size(field) == 4096
      assert Parser.parse(field) == %{"en" => {1000, 0}}
    end

    test "a field of 4097 bytes yields no ranges" do
      assert Parser.parse("en" <> String.duplicate(" ", 4095)) == %{}
    end
  end

  describe "element limit" do
    test "only the first 50 elements are considered" do
      ranges = Enum.map(1..60, &"aa-#{&1}")
      parsed = ranges |> Enum.join(",") |> Parser.parse()

      assert map_size(parsed) == 50

      assert parsed ==
               ranges
               |> Enum.take(50)
               |> Enum.with_index()
               |> Map.new(fn {r, i} -> {r, {1000, i}} end)
    end
  end

  describe "argument type" do
    test "raises ArgumentError for anything but a string or nil" do
      for field <- [42, :en, ["en"], %{}] do
        assert_raise ArgumentError, fn -> Parser.parse(field) end
      end
    end
  end

  describe "arbitrary bytes" do
    test "never raise and only yield valid ranges" do
      :rand.seed(:exsss, {4, 5, 6})

      for _ <- 1..2_000 do
        field = :rand.bytes(:rand.uniform(64))

        for {range, {quality, position}} <- Parser.parse(field) do
          assert range =~ ~r/\A(?:\*|[a-z]{1,8}(?:-[a-z0-9]{1,8})*)\z/
          assert quality in 0..1000
          assert position in 0..49
        end
      end
    end
  end
end
