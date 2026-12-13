defmodule KeystonePhoenixWeb.Plugs.ApiKeyAuthenticate do
  @moduledoc "使用 ApiKey Authorization 头建立服务主体 Principal。"

  import Plug.Conn

  alias KeystonePhoenix.Auth.ApiKey
  alias KeystonePhoenixWeb.ApiResponse

  def init(opts), do: opts

  def call(conn, _opts) do
    case get_req_header(conn, "authorization") do
      ["ApiKey " <> value] -> authenticate(conn, value)
      _ -> conn
    end
  end

  defp authenticate(conn, value) do
    case ApiKey.authenticate(value, conn.remote_ip) do
      {:ok, principal} ->
        assign(conn, :api_key_principal, principal)

      {:error, :permission_denied} ->
        conn
        |> put_status(:forbidden)
        |> Phoenix.Controller.json(ApiResponse.error(:permission_denied, "没有操作权限"))
        |> halt()

      {:error, :authorization_unavailable} ->
        conn
        |> put_status(:service_unavailable)
        |> Phoenix.Controller.json(ApiResponse.error(:authorization_unavailable, "授权服务暂不可用"))
        |> halt()

      _ ->
        conn
        |> put_status(:unauthorized)
        |> Phoenix.Controller.json(ApiResponse.error(:invalid_credential, "API Key 无效或已过期"))
        |> halt()
    end
  end
end
