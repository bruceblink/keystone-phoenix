defmodule KeystonePhoenixWeb.Live.AdminPages.MonitorSnapshot do
  @moduledoc """
  按管理权限独立读取监控资源。

  每项读取结果包含数据和状态，单项失败不会丢弃其他资源的成功结果。
  """

  require Logger

  alias KeystonePhoenix.Monitor
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure

  @resources [:server, :network, :cache, :online_users]

  # 只在资源读取之间响应取消，确保正在使用的数据库连接正常归还。
  def load(admin?, permissions, page_num, page_size, options, cancelled?) do
    Enum.reduce_while(@resources, %{resource_states: %{}}, fn resource, snapshot ->
      if cancelled?.() do
        {:halt, :cancelled}
      else
        result = load_resource(resource, admin?, permissions, page_num, page_size, options)
        {:cont, merge(snapshot, result)}
      end
    end)
  end

  # 兼容旧调用形状；布尔管理员标记及独立权限列表不能代替显式主体授权。
  def load_resource(resource, _admin?, _permissions, page_num, page_size, options \\ []) do
    case resource do
      :server -> load_server(options)
      :network -> load_network(options)
      :cache -> load_cache(options)
      :online_users -> load_online_users(page_num, page_size, options)
      _ -> %{}
    end
  end

  defp load_server(options) do
    read_resource(
      :server,
      "主机信息",
      %{server_info: %{}},
      fn ->
        case Monitor.server_info(options) do
          {:ok, info} -> %{server_info: info}
          {:error, reason} -> {:error, reason}
          _ -> {:error, :unavailable}
        end
      end
    )
  end

  defp load_network(options) do
    read_resource(
      :network,
      "网络状态",
      %{network_status: %{}},
      fn ->
        case Monitor.network_status(options) do
          {:error, reason} -> {:error, reason}
          status when is_map(status) -> %{network_status: status}
          _ -> {:error, :unavailable}
        end
      end
    )
  end

  defp load_cache(options) do
    read_resource(
      :cache,
      "缓存统计",
      %{cache_info: %{}},
      fn ->
        case Monitor.cache_info(options) do
          {:ok, info} -> %{cache_info: info}
          {:error, reason} -> {:error, reason}
          _ -> {:error, :unavailable}
        end
      end
    )
  end

  defp load_online_users(page_num, page_size, options) do
    read_resource(
      :online_users,
      "在线会话",
      %{online_users: [], online_user_total: 0},
      fn ->
        params = %{"pageNum" => page_num, "pageSize" => page_size}

        case Monitor.online_users(params, options) do
          {:ok, %{rows: rows, total: total}} ->
            %{online_users: rows, online_user_total: total, online_users_page: page_num}

          {:error, reason} ->
            {:error, reason}

          _ ->
            {:error, :unavailable}
        end
      end
    )
  end

  # 所有资源通过带主体的领域查询；缺失或失败的授权不能继续显示旧值。
  defp read_resource(resource, title, defaults, read) do
    result =
      try do
        read.()
      rescue
        error -> {:error, error}
      end

    case result do
      attrs when is_map(attrs) ->
        resource_result(resource, :available, nil, attrs)

      {:error, :authorization_unavailable} ->
        resource_result(resource, :unavailable, "#{title}授权暂不可用，已清空旧数据。", defaults)
        |> put_in([:resource_states, resource, :reason], :authorization_unavailable)

      {:error, reason} ->
        if ReadFailure.authorization_failure?(reason) do
          resource_result(resource, :forbidden, "当前账号没有读取#{title}的权限。", defaults)
          |> put_in([:resource_states, resource, :reason], reason)
        else
          Logger.warning("monitor snapshot resource read failed",
            resource: resource,
            reason: safe_error_reason(reason)
          )

          resource_result(resource, :unavailable, "#{title}暂不可用，请重试。", defaults)
        end

      _other ->
        Logger.warning("monitor snapshot resource returned an invalid result", resource: resource)
        resource_result(resource, :unavailable, "#{title}暂不可用，请重试。", defaults)
    end
  end

  defp resource_result(resource, status, message, attrs) do
    attrs
    |> Map.put(:resource_states, %{resource => %{status: status, message: message}})
  end

  defp safe_error_reason(reason) when is_atom(reason), do: reason
  defp safe_error_reason(_reason), do: :unexpected

  defp merge(snapshot, resource_snapshot) do
    states = Map.merge(snapshot.resource_states, resource_snapshot.resource_states)

    snapshot
    |> Map.merge(Map.delete(resource_snapshot, :resource_states))
    |> Map.put(:resource_states, states)
  end
end
