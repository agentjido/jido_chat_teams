# Jido Chat Teams



`jido_chat_teams` provides the `Jido.Chat.Teams.Adapter` adapter for the public Chat Signal contract.

## Release status

This branch proposes version 0.2. It changes the public communication API.
Use the immutable PR source commits for review and tests. The new Hex releases
are not yet published. Production requires Chat 2.0 and compatible upstream
Signal releases. The dependency helpers keep source pins in development and test.

## Create a client

A client holds the Bot Framework app credentials. Building it performs no I/O.

```elixir
client =
  Jido.Chat.Client.new!(Jido.Chat.Teams.Adapter,
    id: "teams",
    credentials: %{app_id: app_id, app_password: app_password}
  )
```

Credentials can also use the `microsoft_app_id` and `microsoft_app_password`
names, or come from the `:jido_chat_teams` application environment. A
single-tenant bot also sets `app_tenant_id` (or `microsoft_app_tenant_id`) to
its Microsoft Entra tenant GUID or domain, and tokens then come from that
tenant's endpoint. Without it the adapter uses the multi-tenant
`botframework.com` endpoint. An explicit `token_url` overrides both. Transport
options such as `:allowed_service_hosts`, `:token_url` and `:scope` go in
`config:`.

## Receive activities

Verify the Bot Connector JWT before you trust an activity or its `serviceUrl`.
Pass the request headers and the decoded activity:

```elixir
:ok =
  Jido.Chat.Teams.Auth.JwtVerifier.verify(
    %{headers: %{"authorization" => authorization}, payload: activity},
    app_id: app_id
  )

{:ok, delivery} = Jido.Chat.normalize(client, activity)
[%Jido.Signal{type: "jido.chat.message.received", data: message}] = delivery.signals
```

A `message` activity becomes `MessageReceived` and a `messageUpdate` activity
becomes `MessageUpdated`. Any other activity type gives a `NormalizationFailed`
signal with code `"unsupported_item"`, and an unreadable activity gives
`"invalid_item"`. A list of activities normalizes into one delivery that keeps
the order and each item's failure.

## Send messages

The `room_id` of a normalized message is an encoded
`Jido.Chat.Teams.ConversationRef`. It holds the conversation ID and the verified
service URL that Bot Connector needs, and no secrets. Use it to reply:

```elixir
{:ok, sent} = Jido.Chat.send_text(client, message["room_id"], "Hello")
sent.data["result"]["id"]
```

To start from a stored conversation, build the room ID with
`Jido.Chat.Teams.ConversationRef.encode/1`. A bare conversation ID fails
because it has no service URL.

`send_text/4` accepts `reply_to_id:` to reply to an activity. Errors return
`{:error, %Jido.Chat.Error{code: code}}`, for example `:unsupported`.

## Operation support

Native: `send_message`, `edit_message`, `delete_message`, `start_typing` and
`fetch_metadata`. `fetch_metadata` returns the conversation ID and its kind
(`direct`, `group`, `channel` or `unknown`).

`Jido.Chat.capabilities/1` reports every other operation as unsupported, and
calling one returns an `:unsupported` error.

## Provider setup

Teams uses the Activity Protocol for messages. Outbound calls go only to HTTPS
service URLs on the Bot Connector hosts, unless `:allowed_service_hosts` says
otherwise. Microsoft Graph remains optional and is not used to send. Access
tokens stay inside the client and transport. Do not commit captured
conversation references. `Jido.Chat.Teams.CardRenderer` and
`Jido.Chat.Teams.ModalRenderer` render cards and modals as Adaptive Cards.

## Checks and migration

Run `mix test` and `mix quality`. Live tests stay excluded by default. The fixed
provider fixtures do not need credentials or live traffic.

See the [migration guide](https://github.com/agentjido/jido_chat/blob/codex/public-signal-v3/docs/migration/MIGRATION_GUIDE.md)
for API mappings, the complete runnable local example, limits, release order and
rollback pins. Run `mix docs` to build this package's API documentation.
