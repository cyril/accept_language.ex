# SPDX-License-Identifier: MIT

defmodule AcceptLanguage.MatcherTest do
  use ExUnit.Case, async: true

  alias AcceptLanguage.Matcher

  doctest Matcher

  # Unit tests for the matcher, fed with the internal representation of the
  # ranges: `%{range => {quality, position}}`. See Sections 4 and 5 of
  # SPECIFICATION.md.

  describe "Basic Filtering" do
    @ranges %{"zh" => {1000, 0}}

    test "a range matches the tag it equals" do
      assert Matcher.call(@ranges, [:zh]) == :zh
    end

    test "a range matches a tag it prefixes at a hyphen" do
      assert Matcher.call(@ranges, [:"zh-TW"]) == :"zh-TW"
      assert Matcher.call(@ranges, [:"zh-Hans-CN"]) == :"zh-Hans-CN"
    end

    test "a range does not match a tag it prefixes elsewhere" do
      assert Matcher.call(@ranges, [:zhx, :"zhx-Hans"]) == nil
    end

    test "a range does not match a shorter tag" do
      assert Matcher.call(%{"zh-tw" => {1000, 0}}, [:zh, :"zh-HK"]) == nil
    end

    test "matching ignores the case of the tag" do
      assert Matcher.call(%{"en-gb" => {1000, 0}}, [:"EN-gb"]) == :"EN-gb"
    end

    test "hyphens at odd places in a tag are harmless" do
      assert Matcher.call(@ranges, [:"-zh", :"zh-", :"zh--tw", :-, :""]) == :"zh-"
    end
  end

  describe "quality of a tag" do
    test "comes from the longest matching range" do
      ranges = %{"zh" => {900, 0}, "zh-hant" => {200, 1}, "zh-hant-tw" => {1000, 2}}

      assert Matcher.call(ranges, [:"zh-Hant-HK", :"zh-Hans-CN", :"zh-Hant-TW"]) == :"zh-Hant-TW"
      assert Matcher.call(ranges, [:"zh-Hant-HK", :"zh-Hans-CN"]) == :"zh-Hans-CN"
      assert Matcher.call(ranges, [:"zh-Hant-HK"]) == :"zh-Hant-HK"
    end

    test "is 0 when the longest matching range is an exclusion" do
      ranges = %{"en" => {1000, 0}, "en-us" => {0, 1}}

      assert Matcher.call(ranges, [:"en-US"]) == nil
      assert Matcher.call(ranges, [:"en-US", :"en-GB"]) == :"en-GB"
    end

    test "is positive when a longer range overrides an exclusion" do
      ranges = %{"en" => {0, 0}, "en-us" => {1000, 1}}

      assert Matcher.call(ranges, [:"en-GB", :en, :"en-US"]) == :"en-US"
    end

    test "comes from the wildcard only when no other range matches" do
      ranges = %{"*" => {1000, 0}, "en" => {100, 1}}

      assert Matcher.call(ranges, [:en, :fr]) == :fr
      assert Matcher.call(ranges, [:"en-GB"]) == :"en-GB"
      assert Matcher.call(%{"*" => {0, 0}, "en" => {100, 1}}, [:fr, :en]) == :en
      assert Matcher.call(%{"*" => {0, 0}}, [:fr, :en]) == nil
    end
  end

  describe "rank of a tag" do
    test "is the position of its range when a single range matches" do
      assert Matcher.call(%{"en" => {800, 0}, "fr" => {800, 1}}, [:fr, :en]) == :en
      assert Matcher.call(%{"en" => {800, 1}, "fr" => {800, 0}}, [:en, :fr]) == :fr
    end

    test "is the lowest position among the matching ranges carrying its quality" do
      # "en, fr, en-US"
      ranges = %{"en" => {1000, 0}, "fr" => {1000, 1}, "en-us" => {1000, 2}}

      assert Matcher.call(ranges, [:fr, :"en-US"]) == :"en-US"
    end

    test "ignores matching ranges carrying another quality" do
      # "en;q=0.9, fr, en-US"
      ranges = %{"en" => {900, 0}, "fr" => {1000, 1}, "en-us" => {1000, 2}}

      assert Matcher.call(ranges, [:"en-US", :fr]) == :fr
    end

    test "ignores the wildcard when another range matches" do
      # "*, fr": "fr" ranks at 1, "de" ranks at 0
      assert Matcher.call(%{"*" => {1000, 0}, "fr" => {1000, 1}}, [:fr, :de]) == :de
    end
  end

  describe "selection" do
    test "prefers the highest quality" do
      assert Matcher.call(%{"en" => {999, 0}, "fr" => {1000, 1}}, [:en, :fr]) == :fr
    end

    test "prefers the first available tag when quality and rank are equal" do
      assert Matcher.call(%{"en" => {1000, 0}}, [:"en-GB", :"en-US"]) == :"en-GB"
      assert Matcher.call(%{"*" => {1000, 0}}, ["fr", :en]) == "fr"
    end

    test "returns nil without ranges or without available tags" do
      assert Matcher.call(%{}, [:en]) == nil
      assert Matcher.call(%{"en" => {1000, 0}}, []) == nil
    end
  end

  describe "available tags" do
    test "are returned as given" do
      assert Matcher.call(%{"en" => {1000, 0}}, ["EN"]) === "EN"
      assert Matcher.call(%{"en" => {1000, 0}}, [:EN]) === :EN
    end

    test "are all checked, even after the best one and without ranges" do
      assert_raise ArgumentError, fn -> Matcher.call(%{"en" => {1000, 0}}, [:en, 42]) end
      assert_raise ArgumentError, fn -> Matcher.call(%{}, [:en, nil]) end
      assert_raise ArgumentError, fn -> Matcher.call(%{"*" => {0, 0}}, [~c"en"]) end
    end
  end
end
