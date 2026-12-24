defmodule Jido.Chat.Teams.Auth.TokenCacheTest do
  use ExUnit.Case, async: false

  alias Jido.Chat.Teams.Auth.TokenCache

  @tenant_a "8f2a6c1e-3b4d-4e5f-9a7b-1c2d3e4f5a6b"
  @tenant_b "contoso.onmicrosoft.com"

  defmodule FakeReq do
    def request(opts) do
      send(Process.get(:test_pid), {:request, opts})

      {:ok,
       %Req.Response{
         status: 200,
         headers: %{},
         body: %{"access_token" => "token-for-" <> opts[:url], "expires_in" => 3600}
       }}
    end
  end

  setup do
    TokenCache.clear()
    Process.put(:test_pid, self())
    :ok
  end

  test "keeps a separate token for each app tenant of one app" do
    assert {:ok, token_a} = TokenCache.fetch(opts(app_tenant_id: @tenant_a))
    assert {:ok, token_b} = TokenCache.fetch(opts(app_tenant_id: @tenant_b))

    assert token_a =~ @tenant_a
    assert token_b =~ @tenant_b
    assert_received {:request, _request_a}
    assert_received {:request, _request_b}

    assert {:ok, ^token_a} = TokenCache.fetch(opts(app_tenant_id: @tenant_a))
    refute_received {:request, _request}
  end

  test "invalidates the token cached for an app tenant" do
    assert {:ok, _token} = TokenCache.fetch(opts(app_tenant_id: @tenant_a))
    assert_received {:request, _request}

    assert :ok = TokenCache.invalidate(opts(app_tenant_id: @tenant_a))

    assert {:ok, _token} = TokenCache.fetch(opts(app_tenant_id: @tenant_a))
    assert_received {:request, _request}
  end

  test "keeps tokens apart for apps configured through the application env" do
    on_exit(fn -> Application.delete_env(:jido_chat_teams, :app_id) end)
    opts = [req: FakeReq, app_password: "secret"]

    Application.put_env(:jido_chat_teams, :app_id, "app-a")
    assert {:ok, _token} = TokenCache.fetch(opts)
    assert_received {:request, request_a}
    assert request_a[:form][:client_id] == "app-a"

    Application.put_env(:jido_chat_teams, :app_id, "app-b")
    assert {:ok, _token} = TokenCache.fetch(opts)
    assert_received {:request, request_b}
    assert request_b[:form][:client_id] == "app-b"
  end

  test "reports whether the caller supplied an access token" do
    assert TokenCache.explicit?(access_token: "token")
    refute TokenCache.explicit?(access_token: "")
    refute TokenCache.explicit?([])
  end

  defp opts(extra), do: [req: FakeReq, app_id: "app-1", app_password: "secret"] ++ extra
end
