defmodule Jido.Chat.Teams.AdapterTest do
  use Jido.Chat.AdapterTestKit, adapter: Jido.Chat.Teams.Adapter

  alias Jido.Chat.Client
  alias Jido.Chat.Signal.{MessageUpdated, NormalizationFailed}
  alias Jido.Chat.Teams
  alias Jido.Chat.Teams.{Adapter, ConversationRef}

  defmodule FakeTransport do
    @behaviour Jido.Chat.Teams.Transport

    def send_activity(_, activity, opts) do
      if pid = opts[:test_pid], do: send(pid, {:transport_opts, opts})
      if pid = opts[:test_pid], do: send(pid, {:sent, activity})
      opts[:send_result] || {:ok, %{"id" => "a1"}}
    end

    def reply_to_activity(_, id, _, opts) do
      if pid = opts[:test_pid], do: send(pid, {:reply_to, id})
      {:ok, %{}}
    end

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
      client: Client.new!(Adapter, id: "teams-test", transport: FakeTransport),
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
      Client.new!(Adapter,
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

  test "exposes the adapter and the Teams operation support" do
    assert Teams.adapter() == Adapter

    native =
      Adapter.capabilities() |> Enum.filter(&(elem(&1, 1) == :native)) |> Keyword.keys()

    assert Enum.sort(native) ==
             [:delete_message, :edit_message, :fetch_metadata, :send_message, :start_typing]
  end

  test "sends typing and replies to a parent activity", %{room: room} do
    client =
      Client.new!(Adapter,
        id: "teams-reply",
        transport: FakeTransport,
        config: [test_pid: self()]
      )

    assert {:ok, typing} = Jido.Chat.start_typing(client, room)
    assert typing.data["result"] == %{"acknowledged" => true}
    assert_received {:sent, %{"type" => "typing"}}

    assert {:ok, reply} = Jido.Chat.send_text(client, room, "hi", reply_to_id: "parent-1")
    assert_received {:reply_to, "parent-1"}
    assert reply.data["result"]["id"] == "parent-1"
    assert reply.data["result"]["status"] == "sent"
  end

  test "fetches conversation metadata that matches the conversation result schema" do
    client = Client.new!(Adapter, id: "teams-meta", transport: FakeTransport)

    for {scope, kind} <- [
          personal: "direct",
          group_chat: "group",
          channel: "channel",
          nil: "unknown"
        ] do
      room =
        ConversationRef.encode(%{
          conversation_id: "conversation-#{kind}",
          service_url: "https://smba.trafficmanager.net/amer",
          scope: scope,
          team_id: "team-1",
          channel_id: "channel-1"
        })

      assert {:ok, signal} = Jido.Chat.fetch_metadata(client, room)
      assert signal.type == "jido.chat.query.fetch_metadata.completed"
      assert signal.data["result"] == %{"id" => "conversation-#{kind}", "kind" => kind}
    end
  end

  test "reports unsupported operations, bad rooms and invalid provider results", %{room: room} do
    client =
      Client.new!(Adapter,
        id: "teams-errors",
        transport: FakeTransport,
        config: [send_result: {:ok, %{}}]
      )

    assert {:error, %{code: :unsupported}} = Jido.Chat.add_reaction(client, room, "a1", "👍")
    assert {:error, %{code: :invalid_provider_result}} = Jido.Chat.send_text(client, room, "x")

    client = Client.new!(Adapter, id: "teams-bad-room", transport: FakeTransport)

    assert {:error, %{code: :provider_failure}} =
             Jido.Chat.send_text(client, "conversation-1", "x")
  end

  test "rejects requests for another adapter or an unknown operation", %{client: client} do
    request = %{type: "jido.chat.command.send_message", data: %{}}

    assert {:error, {:not_attempted, :unsupported}} =
             Adapter.invoke(%{client | adapter: Jido.Chat.Adapter}, request, [])

    assert {:error, {:not_attempted, :unsupported}} =
             Adapter.invoke(client, %{request | type: "jido.chat.command.unknown"}, [])
  end

  test "normalizes edits, group and channel messages with optional fields", %{client: client} do
    base = %{
      "id" => 7,
      "serviceUrl" => "https://smba.trafficmanager.net/amer",
      "from" => %{"id" => "29:u1", "aadObjectId" => "aad-1"},
      "recipient" => %{"id" => "b1"}
    }

    edit =
      Map.merge(base, %{
        "type" => "messageUpdate",
        "conversation" => %{"id" => "c1", "conversationType" => "groupChat"},
        "replyToId" => 3,
        "localTimestamp" => "2026-12-24T10:00:00Z"
      })

    channel = %{
      type: "message",
      id: "m2",
      serviceUrl: "https://smba.trafficmanager.net/amer",
      from: %{id: "u2", name: "Ada"},
      conversation: %{"id" => "c2", "conversationType" => "channel"},
      channelData: %{"team" => %{"id" => "t1"}, "channel" => %{"id" => "ch1"}},
      replyToId: "parent-1",
      text: "hello"
    }

    assert {:ok, delivery} = Jido.Chat.normalize(client, [edit, channel])
    assert [updated, received] = delivery.signals

    assert updated.type == MessageUpdated.type()
    assert updated.data["message_id"] == "7"
    assert updated.data["sender"] == %{"id" => "aad-1"}
    refute Map.has_key?(updated.data, "reply_to_id")
    assert updated.data["timestamp"] == "2026-12-24T10:00:00Z"
    assert updated.data["text"] == ""
    refute Map.has_key?(updated.data, "conversation_kind")

    assert received.data["conversation_kind"] == "channel"
    assert received.data["reply_to_id"] == "parent-1"
    assert received.data["sender"] == %{"id" => "u2", "display_name" => "Ada"}

    assert {:ok, %ConversationRef{team_id: "t1", channel_id: "ch1", scope: :channel}} =
             ConversationRef.decode(received.data["room_id"])
  end

  test "records item failures without dropping the rest of the delivery", %{client: client} do
    no_sender = %{
      "type" => "message",
      "id" => "a1",
      "serviceUrl" => "https://smba.trafficmanager.net/amer",
      "conversation" => %{"id" => "c1"}
    }

    assert {:ok, delivery} =
             Jido.Chat.normalize(client, [%{"type" => "conversationUpdate"}, no_sender, "x"])

    assert Enum.map(delivery.signals, &{&1.data["item_index"], &1.data["code"]}) ==
             [{0, "unsupported_item"}, {1, "invalid_item"}, {2, "invalid_item"}]

    assert Enum.all?(delivery.signals, &(&1.type == NormalizationFailed.type()))
  end

  test "rejects input that is not an activity or that cannot be read", %{client: client} do
    assert {:error, _} = Jido.Chat.normalize(client, "not an activity")

    malformed = %{
      "type" => "message",
      "id" => "a1",
      "serviceUrl" => "https://smba.trafficmanager.net/amer",
      "conversation" => %{"id" => "c1"},
      "from" => %{"id" => "u1"},
      "channelData" => %{"tenant" => "not-a-map"}
    }

    assert {:error, _} = Jido.Chat.normalize(client, malformed)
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
