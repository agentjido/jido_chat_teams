defmodule Jido.Chat.Teams.AdapterTest do
  use Jido.Chat.AdapterTestKit, adapter: Jido.Chat.Teams.Adapter

  alias Jido.Chat.Teams.{Adapter, ConversationRef}

  defmodule FakeTransport do
    @behaviour Jido.Chat.Teams.Transport

    def send_activity(_, _, opts) do
      if pid = opts[:test_pid], do: send(pid, {:transport_opts, opts})
      {:ok, %{"id" => "a1"}}
    end

    def reply_to_activity(_, _, _, _), do: {:ok, %{"id" => "a2"}}
    def update_activity(_, id, _, _), do: {:ok, %{"id" => id}}
    def delete_activity(_, _, _), do: {:ok, true}
  end

  setup do
    reference =
      ConversationRef.encode(%{
        conversation_id: "conversation-1",
        service_url: "https://smba.trafficmanager.net/amer",
        scope: :personal,
        user_id: "u1",
        bot_id: "b1"
      })

    %{
      client: Jido.Chat.Client.new!(Adapter, id: "teams-test", transport: FakeTransport),
      room: reference
    }
  end

  test "runs activity operations through public Chat Actions", %{client: client, room: room} do
    assert {:ok, sent} = Jido.Chat.send_text(client, room, "hello")
    assert sent.data["result"]["id"] == "a1"
    assert {:ok, edited} = Jido.Chat.edit_message(client, room, "a1", "edited")
    assert edited.data["result"]["id"] == "a1"
    assert {:ok, deleted} = Jido.Chat.delete_message(client, room, "a1")
    assert deleted.data["result"] == %{"acknowledged" => true}
  end

  test "keeps credentials private and gives request options priority", %{room: room} do
    client =
      Jido.Chat.Client.new!(Adapter,
        id: "teams-options",
        transport: FakeTransport,
        config: [test_pid: self(), app_id: "default", scope: "default"],
        credentials: %{
          "ignored" => "unused",
          app_id: "fixture-app",
          app_password: "fixture-password"
        }
      )

    assert {:ok, sent} = Jido.Chat.send_text(client, room, "hello", options: [scope: "request"])
    assert_received {:transport_opts, opts}
    assert Keyword.keyword?(opts)
    assert opts[:app_id] == "fixture-app"
    assert opts[:app_password] == "fixture-password"
    assert opts[:scope] == "request"
    assert opts[:transport] == FakeTransport
    refute inspect(sent.data) =~ "fixture-password"
  end

  test "normalizes Bot Connector activities into routable messages", %{client: client} do
    activity = %{
      "type" => "message",
      "id" => "a1",
      "serviceUrl" => "https://smba.trafficmanager.net/amer",
      "conversation" => %{"id" => "conversation-1", "conversationType" => "personal"},
      "from" => %{"id" => "u1", "name" => "User"},
      "recipient" => %{"id" => "b1"},
      "text" => "hello"
    }

    assert {:ok, first} = Jido.Chat.normalize(client, activity)
    assert {:ok, second} = Jido.Chat.normalize(client, activity)
    assert first.id == second.id

    assert Enum.map(first.signals, &{&1.type, &1.data}) ==
             Enum.map(second.signals, &{&1.type, &1.data})

    assert [signal] = first.signals
    assert signal.data["message_id"] == "a1"
    assert signal.data["conversation_kind"] == "direct"

    assert {:ok, %ConversationRef{conversation_id: "conversation-1"}} =
             ConversationRef.decode(signal.data["room_id"])
  end
end
