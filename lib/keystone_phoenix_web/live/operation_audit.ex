defmodule KeystonePhoenixWeb.Live.OperationAudit do
  @moduledoc "在 LiveView 业务调用返回时记录操作结果，保留原返回值供页面处理。"

  alias KeystonePhoenix.Log.OperationEvent
  alias KeystonePhoenixWeb.ErrorCatalog

  @id_fields %{
    "api-key" => :id,
    "config" => :config_id,
    "department" => :dept_id,
    "job" => :job_id,
    "menu" => :menu_id,
    "notice" => :notice_id,
    "post" => :post_id,
    "role" => :role_id,
    "user" => :user_id
  }

  @doc "从业务结果提取已保存资源的编号。批量操作和失败结果使用审计点传入的目标。"
  def record(result, socket_or_actor, {resource, _action} = operation, targets \\ nil, opts \\ []) do
    {actor, ip} = actor_context(socket_or_actor)
    targets = result_id(result, resource) || targets

    OperationEvent.record(
      :liveview,
      actor,
      operation,
      targets,
      outcome(result),
      Keyword.put(opts, :ip, ip)
    )

    result
  end

  @doc "提取异步操作需要的身份字段，避免后台任务保留整个页面状态。"
  def actor_context(%{assigns: assigns}) do
    actor = Map.take(assigns.current_user, [:user_id, :username, "userId", "username"])
    {actor, ip_address(assigns[:remote_ip])}
  end

  def actor_context({actor, ip}), do: {actor, ip}

  # 字典类型与字典条目使用不同的主键字段。
  defp result_id({:ok, entity}, "dictionary") when is_map(entity),
    do: Map.get(entity, :dict_id) || Map.get(entity, :dict_code)

  defp result_id({:ok, entity}, resource) when is_map(entity),
    do: Map.get(entity, @id_fields[resource])

  defp result_id(_result, _resource), do: nil

  defp ip_address(nil), do: ""
  defp ip_address(address), do: address |> :inet.ntoa() |> to_string()

  defp outcome(:ok), do: :ok
  defp outcome({:ok, _result}), do: :ok
  defp outcome({:skipped, _reason}), do: :skipped
  defp outcome(:not_found), do: "resource_not_found"
  defp outcome({:error, :not_found}), do: "resource_not_found"
  defp outcome({:error, %Ecto.Changeset{}}), do: "validation_failed"

  defp outcome({:error, reason}) when is_atom(reason) do
    if ErrorCatalog.valid?(reason), do: Atom.to_string(reason), else: "operation_failed"
  end

  defp outcome(_result), do: "operation_failed"
end
