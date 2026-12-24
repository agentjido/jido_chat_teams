defmodule Jido.Chat.Teams.MixProject do
  use Mix.Project

  @version "0.1.0"
  @jido_chat_ref "69d737245b9fd7bbe22dd494502118ecffde1362"
  @source_url "https://github.com/agentjido/jido_chat_teams"
  @description "Microsoft Teams adapter package for Jido.Chat"

  def project do
    [
      app: :jido_chat_teams,
      version: @version,
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      aliases: aliases(),
      name: "Jido Chat Teams",
      description: @description,
      source_url: @source_url,
      homepage_url: @source_url,
      package: package(),
      docs: docs(),
      test_coverage: [tool: ExCoveralls, summary: [threshold: 0], export: "cov"]
    ]
  end

  def application do
    [extra_applications: [:logger, :crypto, :public_key, :ssl]]
  end

  def cli do
    [
      preferred_envs: [
        quality: :test,
        q: :test,
        cover: :test,
        coveralls: :test,
        "coveralls.github": :test,
        "coveralls.html": :test
      ]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Set JIDO_CHAT_PATH to develop against a local Jido Chat checkout.
  defp chat_dependency do
    case {Mix.env(), System.get_env("JIDO_CHAT_PATH")} do
      {env, path} when env in [:dev, :test] and is_binary(path) and path != "" ->
        {:jido_chat, path: Path.expand(path, __DIR__), override: true}

      {env, _path} when env in [:dev, :test] ->
        {:jido_chat, github: "agentjido/jido_chat", ref: @jido_chat_ref, override: true}

      _ ->
        {:jido_chat, "~> 3.0.0-dev"}
    end
  end

  defp deps do
    [
      chat_dependency(),
      {:req, "~> 0.7"},
      {:jason, "~> 1.4"},
      {:jose, "~> 1.11"},
      {:dotenvy, "~> 1.2"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:doctor, "~> 0.21", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      {:excoveralls, "~> 0.18", only: [:dev, :test]},
      {:git_hooks, "~> 0.8", only: [:dev, :test], runtime: false},
      {:git_ops, "~> 2.9", only: :dev, runtime: false},
      {:plumbline, "1.0.0-rc.1", only: plumbline_envs(), runtime: false}
    ]
  end

  # Plumbline requires Elixir 1.20. Keep the dependency in the lock on older versions.
  defp plumbline_envs do
    if Version.match?(System.version(), "~> 1.20"), do: [:dev, :test], else: []
  end

  defp aliases do
    [
      setup: ["deps.get"],
      install_hooks: ["git_hooks.install"],
      q: ["quality"],
      cover: ["coveralls"],
      quality: [
        "format --check-formatted",
        "compile --warnings-as-errors",
        "credo --min-priority higher",
        "test"
      ]
    ]
  end

  defp package do
    [
      files: ["lib", "appPackage", "mix.exs", "README.md", "LICENSE", "usage-rules.md"],
      maintainers: ["Mike Hostetler"],
      licenses: ["Apache-2.0"],
      links: %{
        "Discord" => "https://jido.run/discord",
        "Documentation" => "https://hexdocs.pm/jido_chat_teams",
        "GitHub" => @source_url,
        "Website" => "https://jido.run"
      }
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      source_url: @source_url,
      extras: ["README.md", "usage-rules.md"],
      groups_for_modules: [
        Adapter: [Jido.Chat.Teams, Jido.Chat.Teams.Adapter, Jido.Chat.Teams.ConversationRef],
        Rendering: [Jido.Chat.Teams.CardRenderer, Jido.Chat.Teams.ModalRenderer],
        Authentication: [
          Jido.Chat.Teams.Auth,
          Jido.Chat.Teams.Auth.JwtVerifier,
          Jido.Chat.Teams.Auth.TokenCache
        ],
        Transport: [Jido.Chat.Teams.Transport, Jido.Chat.Teams.Transport.ReqClient]
      ]
    ]
  end
end
