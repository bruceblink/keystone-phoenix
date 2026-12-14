defmodule KeystonePhoenixWeb.ForgeLabOrigin do
  @moduledoc "Exact HTTPS origin checks for the ForgeLab browser integration."

  import Plug.Conn, only: [get_req_header: 2]

  def allowed?(origin) when is_binary(origin) do
    origin in Application.get_env(:keystone_phoenix, :cors_allowed_origins, []) and
      valid_origin?(origin)
  end

  def allowed?(_origin), do: false

  @doc "A state-changing cross-origin request must carry one exact browser Origin."
  def request_matches?(conn, origin),
    do: allowed?(origin) and get_req_header(conn, "origin") == [origin]

  @doc "Temporary compatibility for old GET clients; absent or mismatched Referer fails closed."
  def legacy_matches?(conn, origin) do
    with true <- allowed?(origin),
         [referer] <- get_req_header(conn, "referer"),
         {:ok, %URI{scheme: "https", host: host, userinfo: nil} = uri} when is_binary(host) <-
           URI.new(referer),
         true <- URI.to_string(%{uri | path: nil, query: nil, fragment: nil}) == origin do
      get_req_header(conn, "origin") in [[], [origin]]
    else
      _ -> false
    end
  end

  defp valid_origin?(origin) do
    case URI.new(origin) do
      {:ok,
       %URI{
         scheme: "https",
         host: host,
         userinfo: nil,
         path: path,
         query: nil,
         fragment: nil
       }}
      when is_binary(host) and host != "" and path in [nil, ""] ->
        true

      _ ->
        false
    end
  end
end
