defmodule Jido.Chat.Teams do
  @moduledoc """
  Microsoft Teams adapter support for `Jido.Chat`.

  Use `Jido.Chat.Teams.Adapter` for normalized inbound and outbound operations.
  Verify each inbound request with `Jido.Chat.Teams.Auth.JwtVerifier.verify/2`
  before normalizing it. Room IDs are encoded `Jido.Chat.Teams.ConversationRef`
  values; build one with `Jido.Chat.Teams.ConversationRef.encode/1`.
  """

  alias Jido.Chat.Teams.Adapter

  @doc "Returns the canonical adapter module."
  @spec adapter() :: module()
  def adapter, do: Adapter

  @doc "Returns the incoming facts normalized by Teams."
  @spec event_definitions() :: [module()]
  def event_definitions do
    [
      Jido.Chat.Signal.MessageReceived,
      Jido.Chat.Signal.MessageUpdated,
      Jido.Chat.Signal.NormalizationFailed
    ]
  end
end
