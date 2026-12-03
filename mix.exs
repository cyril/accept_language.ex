defmodule AcceptLanguage.MixProject do
  use Mix.Project

  @version "0.2.0"
  @source_url "https://github.com/cyril/accept_language.ex"

  def project do
    [
      app: :accept_language,
      version: @version,
      elixir: "~> 1.16",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      name: "AcceptLanguage",
      description: "Parser for Accept-Language request HTTP header",
      source_url: @source_url,
      package: package(),
      docs: docs(),
      dialyzer: [plt_local_path: "priv/plts"]
    ]
  end

  def application do
    []
  end

  defp docs do
    [
      main: "AcceptLanguage",
      source_ref: "v#{@version}",
      extras: ["README.md", "SPECIFICATION.md", "CHANGELOG.md", "LICENSE"]
    ]
  end

  defp deps do
    [
      {:benchee, "~> 1.5", only: :dev, runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib .formatter.exs mix.exs README.md SPECIFICATION.md CHANGELOG.md LICENSE)
    ]
  end
end
