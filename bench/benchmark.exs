# bench/benchmark.exs
#
# Run with: mix run bench/benchmark.exs
#
# Automatically generates benchmark reports in bench/results/:
#   - bench/results/accept_language/parser.md
#   - bench/results/accept_language/matcher.md
#   - bench/results/accept_language.md
#
# Each report includes system information, run-time statistics,
# and memory usage in a Markdown table format. Reports are
# overwritten on each run so they always reflect the latest results.

alias AcceptLanguage.Parser
alias AcceptLanguage.Matcher

# ---------------------------------------------------------------------------
# Report helpers
# ---------------------------------------------------------------------------

defmodule BenchReport do
  @moduledoc false

  @doc """
  Extracts system information from a Benchee suite and formats it
  as a Markdown table.
  """
  def system_info(%{system: sys}) do
    jit = if sys.jit_enabled?, do: "yes", else: "no"

    """
    | Property | Value |
    |---|---|
    | Elixir | #{sys.elixir} |
    | Erlang/OTP | #{sys.erlang} |
    | OS | #{sys.os} |
    | CPU | #{sys.cpu_speed} |
    | Cores | #{sys.num_cores} |
    | RAM | #{sys.available_memory} |
    | JIT | #{jit} |\
    """
  end

  @doc """
  Formats a Benchee suite's scenarios as a Markdown table with
  run-time statistics and memory usage.
  """
  def results_table(%{scenarios: scenarios}) do
    header = """
    | Scenario | ips | average | median | 99th % | memory |
    |---|---|---|---|---|---|\
    """

    rows =
      scenarios
      |> Enum.map(fn scenario ->
        rt = scenario.run_time_data.statistics
        mem = scenario.memory_usage_data.statistics

        "| #{scenario.name} | #{format_ips(rt.ips)} | #{format_duration(rt.average)} | #{format_duration(rt.median)} | #{format_duration(rt.percentiles[99])} | #{format_memory(mem.average)} |"
      end)
      |> Enum.join("\n")

    header <> "\n" <> rows
  end

  @doc """
  Writes a complete Markdown report to the given path.
  """
  def write!(path, title, suite) do
    path |> Path.dirname() |> File.mkdir_p!()

    content = """
    # #{title}

    > Generated on #{Date.utc_today()}

    ## System

    #{system_info(suite)}

    ## Results

    #{results_table(suite)}
    """

    File.write!(path, content)
    IO.puts("  → #{path}")
  end

  # -- Formatting helpers ---------------------------------------------------

  defp format_ips(ips) when ips >= 1_000_000, do: "#{Float.round(ips / 1_000_000, 2)} M"
  defp format_ips(ips) when ips >= 1_000, do: "#{Float.round(ips / 1_000, 2)} K"
  defp format_ips(ips), do: "#{Float.round(ips * 1.0, 2)}"

  defp format_duration(ns) when ns >= 1_000_000_000,
    do: "#{Float.round(ns / 1_000_000_000, 2)} s"

  defp format_duration(ns) when ns >= 1_000_000, do: "#{Float.round(ns / 1_000_000, 2)} ms"
  defp format_duration(ns) when ns >= 1_000, do: "#{Float.round(ns / 1_000, 2)} μs"
  defp format_duration(ns), do: "#{Float.round(ns * 1.0, 2)} ns"

  defp format_memory(bytes) when bytes >= 1_048_576,
    do: "#{Float.round(bytes / 1_048_576, 2)} MB"

  defp format_memory(bytes) when bytes >= 1_024, do: "#{Float.round(bytes / 1_024, 2)} KB"
  defp format_memory(bytes), do: "#{Float.round(bytes * 1.0, 2)} B"
end

# ---------------------------------------------------------------------------
# Benchee options (shared across all suites)
# ---------------------------------------------------------------------------

benchee_opts = [
  warmup: 2,
  time: 5,
  memory_time: 2,
  print: [configuration: false]
]

# ---------------------------------------------------------------------------
# Test data
# ---------------------------------------------------------------------------

# Scenario 1: Simple — single language, common in API clients
simple_header = "en-US"
simple_available = [:en, :"en-US", :fr, :de]

# Scenario 2: Typical browser — Chrome/Firefox default pattern
browser_header = "en-US,en;q=0.9,fr;q=0.8,fr-FR;q=0.7"
browser_available = [:en, :"en-US", :"en-GB", :fr, :"fr-FR", :de, :ja]

# Scenario 3: Complex — multiple scripts, wildcards, exclusions
complex_header = "zh-Hant,zh-Hans;q=0.9,zh;q=0.8,en-US;q=0.7,en;q=0.6,*;q=0.5,ko;q=0"
complex_available = [:"zh-Hant-TW", :"zh-Hans-CN", :zh, :"en-US", :"en-GB", :en, :ja, :ko, :de, :fr]

# Scenario 4: Worst case — no match, forces full traversal
nomatch_header = "da,sv;q=0.9,nb;q=0.8,nn;q=0.7,fi;q=0.6"
nomatch_available = [:en, :fr, :de, :ja, :ko, :zh, :es, :pt, :it, :ru]

# Scenario 5: Many languages — stress test with 15+ entries
many_header = "de-DE,de;q=0.95,en-US;q=0.9,en;q=0.85,fr-FR;q=0.8,fr;q=0.75,es-ES;q=0.7,es;q=0.65,it;q=0.6,pt-BR;q=0.55,pt;q=0.5,nl;q=0.45,pl;q=0.4,ru;q=0.35,ja;q=0.3,zh;q=0.25"
many_available = [:en, :"en-US", :"en-GB", :fr, :"fr-FR", :de, :"de-DE", :es, :"es-ES", :it, :"pt-BR", :pt, :nl, :pl, :ru, :ja, :zh, :ko, :sv, :da]

# Pre-parsed data for Matcher-only benchmarks
simple_parsed = Parser.parse(simple_header)
browser_parsed = Parser.parse(browser_header)
complex_parsed = Parser.parse(complex_header)
nomatch_parsed = Parser.parse(nomatch_header)
many_parsed = Parser.parse(many_header)

# ---------------------------------------------------------------------------
# Run benchmarks and write reports
# ---------------------------------------------------------------------------

IO.puts("\n#{IO.ANSI.bright()}=== Parser Benchmark ===#{IO.ANSI.reset()}\n")

parser_suite =
  Benchee.run(
    %{
      "simple (1 entry)" => fn -> Parser.parse(simple_header) end,
      "browser (4 entries)" => fn -> Parser.parse(browser_header) end,
      "complex (7 entries)" => fn -> Parser.parse(complex_header) end,
      "many (15 entries)" => fn -> Parser.parse(many_header) end
    },
    benchee_opts
  )

IO.puts("\n#{IO.ANSI.bright()}=== Matcher Benchmark ===#{IO.ANSI.reset()}\n")

matcher_suite =
  Benchee.run(
    %{
      "simple (1 range x 4 tags)" => fn -> Matcher.call(simple_parsed, simple_available) end,
      "browser (4 ranges x 7 tags)" => fn -> Matcher.call(browser_parsed, browser_available) end,
      "complex (7 ranges x 10 tags)" => fn -> Matcher.call(complex_parsed, complex_available) end,
      "no match (5 ranges x 10 tags)" => fn -> Matcher.call(nomatch_parsed, nomatch_available) end,
      "many (15 ranges x 20 tags)" => fn -> Matcher.call(many_parsed, many_available) end
    },
    benchee_opts
  )

IO.puts("\n#{IO.ANSI.bright()}=== Full negotiate/2 Benchmark ===#{IO.ANSI.reset()}\n")

negotiate_suite =
  Benchee.run(
    %{
      "simple" => fn -> AcceptLanguage.negotiate(simple_header, simple_available) end,
      "browser" => fn -> AcceptLanguage.negotiate(browser_header, browser_available) end,
      "complex" => fn -> AcceptLanguage.negotiate(complex_header, complex_available) end,
      "no match" => fn -> AcceptLanguage.negotiate(nomatch_header, nomatch_available) end,
      "many (15 langs)" => fn -> AcceptLanguage.negotiate(many_header, many_available) end
    },
    benchee_opts
  )

# ---------------------------------------------------------------------------
# Generate reports
# ---------------------------------------------------------------------------

IO.puts("\n#{IO.ANSI.bright()}=== Writing reports ===#{IO.ANSI.reset()}\n")

BenchReport.write!(
  "bench/results/accept_language/parser.md",
  "AcceptLanguage.Parser Benchmark",
  parser_suite
)

BenchReport.write!(
  "bench/results/accept_language/matcher.md",
  "AcceptLanguage.Matcher Benchmark",
  matcher_suite
)

BenchReport.write!(
  "bench/results/accept_language.md",
  "AcceptLanguage.negotiate/2 Benchmark",
  negotiate_suite
)

IO.puts("\n#{IO.ANSI.bright()}Done!#{IO.ANSI.reset()}\n")
