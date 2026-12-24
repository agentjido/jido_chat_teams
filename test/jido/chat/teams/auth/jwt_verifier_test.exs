defmodule Jido.Chat.Teams.Auth.JwtVerifierTest do
  use ExUnit.Case, async: true

  alias Jido.Chat.Teams.Auth.JwtVerifier
  alias Jido.Chat.WebhookRequest

  @app_id "00000000-0000-0000-0000-000000000001"
  @service_url "https://smba.trafficmanager.net/amer/"
  @now 1_787_137_200

  setup do
    private_key = JOSE.JWK.generate_key({:rsa, 2048})
    {_key_info, public_key} = JOSE.JWK.to_public_map(private_key)
    public_key = Map.merge(public_key, %{"kid" => "test-key", "alg" => "RS256", "use" => "sig"})

    {:ok, private_key: private_key, jwks: [public_key]}
  end

  test "accepts a valid Bot Connector token", ctx do
    request = request(token(ctx.private_key, valid_claims()))

    assert {:ok, claims} =
             JwtVerifier.verify_with_claims(request,
               app_id: @app_id,
               jwks: ctx.jwks,
               now: @now
             )

    assert claims["aud"] == @app_id
    assert claims["serviceurl"] == @service_url
  end

  test "rejects a wrong audience", ctx do
    claims = Map.put(valid_claims(), "aud", "another-app")

    assert {:error, :invalid_audience} =
             JwtVerifier.verify(request(token(ctx.private_key, claims)),
               app_id: @app_id,
               jwks: ctx.jwks,
               now: @now
             )
  end

  test "rejects a service URL mismatch", ctx do
    claims = Map.put(valid_claims(), "serviceurl", "https://smba.trafficmanager.net/emea/")

    assert {:error, :service_url_mismatch} =
             JwtVerifier.verify(request(token(ctx.private_key, claims)),
               app_id: @app_id,
               jwks: ctx.jwks,
               now: @now
             )
  end

  test "rejects an expired token", ctx do
    claims = Map.put(valid_claims(), "exp", @now - 301)

    assert {:error, :expired_token} =
             JwtVerifier.verify(request(token(ctx.private_key, claims)),
               app_id: @app_id,
               jwks: ctx.jwks,
               now: @now
             )
  end

  test "rejects a request with no authorization header", ctx do
    request = WebhookRequest.new(%{payload: %{"serviceUrl" => @service_url}})

    assert {:error, :missing_authorization} =
             JwtVerifier.verify(request, app_id: @app_id, jwks: ctx.jwks, now: @now)
  end

  describe "signing key rotation" do
    setup ctx do
      new_private_key = JOSE.JWK.generate_key({:rsa, 2048})
      {_key_info, new_public_key} = JOSE.JWK.to_public_map(new_private_key)
      new_public_key = Map.merge(new_public_key, %{"kid" => "new-key", "alg" => "RS256"})

      Process.put(:fake_keys, [ctx.jwks, [new_public_key]])
      Process.put(:fake_fetches, 0)

      opts = [
        app_id: @app_id,
        req: __MODULE__.FakeReq,
        openid_keys_url: "https://keys.test/#{System.unique_integer([:positive])}",
        now: @now
      ]

      # The first fetch caches the old key set.
      assert :ok =
               JwtVerifier.verify(request(token(ctx.private_key, valid_claims())), opts)

      assert Process.get(:fake_fetches) == 1

      {:ok, new_private_key: new_private_key, opts: opts}
    end

    test "refetches keys for an unknown kid", ctx do
      rotated = request(token(ctx.new_private_key, valid_claims(), "new-key"))
      opts = Keyword.put(ctx.opts, :openid_refetch_seconds, 0)

      assert :ok = JwtVerifier.verify(rotated, opts)
      assert Process.get(:fake_fetches) == 2
    end

    test "rate limits refetches per key URL", ctx do
      Process.put(:fake_keys, [[]])
      rotated = request(token(ctx.new_private_key, valid_claims(), "new-key"))
      eager = Keyword.put(ctx.opts, :openid_refetch_seconds, 0)

      assert {:error, :invalid_signature} = JwtVerifier.verify(rotated, eager)
      assert {:error, :invalid_signature} = JwtVerifier.verify(rotated, eager)
      assert Process.get(:fake_fetches) == 3

      # The default interval blocks another refetch right after the last one.
      assert {:error, :invalid_signature} = JwtVerifier.verify(rotated, ctx.opts)
      assert Process.get(:fake_fetches) == 3
    end

    test "does not refetch when the kid is known but the signature is bad", ctx do
      forged = request(token(ctx.new_private_key, valid_claims(), "test-key"))
      opts = Keyword.put(ctx.opts, :openid_refetch_seconds, 0)

      assert {:error, :invalid_signature} = JwtVerifier.verify(forged, opts)
      assert Process.get(:fake_fetches) == 1
    end
  end

  defmodule FakeReq do
    def request(_opts) do
      [keys | rest] = Process.get(:fake_keys)
      Process.put(:fake_keys, if(rest == [], do: [keys], else: rest))
      Process.put(:fake_fetches, Process.get(:fake_fetches) + 1)
      {:ok, %Req.Response{status: 200, body: %{"keys" => keys}}}
    end
  end

  defp valid_claims do
    %{
      "iss" => "https://api.botframework.com",
      "aud" => @app_id,
      "exp" => @now + 600,
      "nbf" => @now - 10,
      "serviceurl" => @service_url
    }
  end

  defp token(private_key, claims, kid \\ "test-key") do
    private_key
    |> JOSE.JWT.sign(%{"alg" => "RS256", "kid" => kid}, claims)
    |> JOSE.JWS.compact()
    |> elem(1)
  end

  defp request(token) do
    WebhookRequest.new(%{
      adapter_name: :teams,
      headers: %{"authorization" => "Bearer #{token}"},
      payload: %{"serviceUrl" => @service_url}
    })
  end
end
