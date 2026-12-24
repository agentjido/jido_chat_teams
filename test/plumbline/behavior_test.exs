# Plumbline requires Elixir 1.20. Older test lanes run these requirements as
# ordinary tests.
unless Code.ensure_loaded?(Plumbline.BehaviorCase) do
  defmodule Plumbline.BehaviorCase do
    @moduledoc false
    defmacro __using__(opts) do
      quote do
        use ExUnit.Case, unquote(opts)
        import Plumbline.BehaviorCase
      end
    end

    defmacro requirement(name, do: body) do
      quote do: test(unquote("requirement " <> name), do: unquote(body))
    end
  end
end

defmodule Jido.Chat.Teams.BehaviorTest do
  use Plumbline.BehaviorCase, async: true

  alias Jido.Chat.Teams.Auth.JwtVerifier
  alias Jido.Chat.Teams.ConversationRef
  alias Jido.Chat.Teams.Transport.ReqClient

  @app_id "app-1"
  @service_url "https://smba.trafficmanager.net/amer"

  requirement "reject a JWT whose serviceUrl differs from the activity" do
    key = JOSE.JWK.generate_key({:rsa, 2048})
    {_, public_key} = JOSE.JWK.to_public_map(key)

    claims = %{
      "iss" => "https://api.botframework.com",
      "aud" => @app_id,
      "exp" => System.system_time(:second) + 600,
      "serviceurl" => "https://attacker.example/connector"
    }

    {_, token} = key |> JOSE.JWT.sign(%{"alg" => "RS256"}, claims) |> JOSE.JWS.compact()

    request = %{
      headers: %{"authorization" => "Bearer " <> token},
      payload: %{"serviceUrl" => @service_url}
    }

    assert {:error, :service_url_mismatch} =
             JwtVerifier.verify(request, app_id: @app_id, jwks: [public_key])
  end

  requirement "send activities only to trusted Bot Connector hosts" do
    reference =
      ConversationRef.new(
        conversation_id: "c1",
        service_url: "https://smba.trafficmanager.net.evil.test"
      )

    assert {:error, :untrusted_service_url} =
             ReqClient.send_activity(reference, %{"type" => "message"},
               access_token: "token",
               req: __MODULE__
             )
  end

  # The transport must reject the URL before any request reaches this stub.
  def request(_opts), do: flunk("sent a request to an untrusted host")
end
