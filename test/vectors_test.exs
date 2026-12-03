# SPDX-License-Identifier: MIT

defmodule AcceptLanguage.VectorsTest do
  use ExUnit.Case, async: true

  # Runs the test vectors shared by every implementation of accept_language.
  # Their format is described in Section 7 of SPECIFICATION.md.

  @path Path.expand("vectors.tsv", __DIR__)
  @external_resource @path

  vectors =
    for {line, number} <- @path |> File.read!() |> String.split("\n") |> Enum.with_index(1),
        line != "" and not String.starts_with?(line, "#") do
      [field, available, expected] = String.split(line, "\t")

      {number, String.replace(field, "\\t", "\t"), String.split(available, " ", trim: true),
       if(expected != "-", do: expected)}
    end

  for {number, field, available, expected} <- vectors do
    atoms = Enum.map(available, &String.to_atom/1)
    expected_atom = if expected, do: String.to_atom(expected)

    test "line #{number} with strings: #{inspect(field)}" do
      assert AcceptLanguage.negotiate(unquote(field), unquote(available)) == unquote(expected)
    end

    test "line #{number} with atoms: #{inspect(field)}" do
      assert AcceptLanguage.negotiate(unquote(field), unquote(atoms)) == unquote(expected_atom)
    end
  end

  test "the file holds vectors" do
    assert unquote(length(vectors)) > 200
  end
end
