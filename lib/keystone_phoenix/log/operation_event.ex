defmodule KeystonePhoenix.Log.OperationEvent do
  @moduledoc "保存实际操作的审计结果，并提供列表和导出使用的字段映射。"

  require Logger

  alias KeystonePhoenix.Log
  alias KeystonePhoenix.Params

  @writer KeystonePhoenix.OperationAuditWriter
  @sources %{http: "HTTP", liveview: "LiveView"}
  @actions %{
    "assign" => {4, "分配"},
    "cancel" => {9, "取消执行"},
    "create" => {1, "新增"},
    "delete" => {3, "删除"},
    "export" => {5, "导出"},
    "grant" => {4, "配置权限"},
    "import" => {6, "导入"},
    "publish" => {2, "变更发布状态"},
    "reset-password" => {2, "重置密码"},
    "revoke" => {4, "撤销授权"},
    "revoke-session" => {7, "强制退出"},
    "rotate" => {2, "轮换密钥"},
    "run" => {9, "手动执行"},
    "update" => {2, "修改"},
    "update-avatar" => {2, "修改头像"},
    "update-password" => {2, "修改密码"},
    "update-policy" => {2, "设置二次认证策略"},
    "update-status" => {2, "变更状态"},
    "upload" => {1, "上传"}
  }

  @doc "审计点提交经过筛选的操作结果。记录失败时报告固定错误类型，由业务入口继续返回原结果。"
  def record(source, actor, {resource, action}, targets, outcome, opts \\ []) do
    {business_type, _label} = Map.fetch!(@actions, action)
    operation = resource <> ":" <> action
    ids = resource_ids(targets)
    status = if outcome in [:ok, :skipped], do: 1, else: 0

    metadata =
      %{
        "auditVersion" => 1,
        "source" => Map.fetch!(@sources, source),
        "resourceId" => if(length(ids) == 1, do: hd(ids)),
        "resourceIds" => Enum.take(ids, 20),
        "targetCount" => length(ids),
        "outcome" => to_string(outcome)
      }
      |> Map.merge(credential_metadata(actor))
      |> put_member_ids(Keyword.get(opts, :members))

    attrs = %{
      business_type: business_type,
      request_module: resource,
      called_method: operation,
      operator_ip: Keyword.get(opts, :ip, ""),
      operator_type: if(source == :liveview, do: 2, else: 1),
      operation_param: Jason.encode!(metadata),
      operation_result: outcome_text(outcome),
      operation_time: DateTime.utc_now(),
      status: status
    }

    user = %{
      user_id: uuid(Map.get(actor, :user_id) || Map.get(actor, "userId")),
      username: Map.get(actor, :username) || Map.get(actor, "username") || ""
    }

    method = Keyword.get(opts, :method, "")
    path = Keyword.get(opts, :path, "")
    submit(fn -> persist(attrs, user, path, method) end)
  end

  # 后台任务满时由调用方写入。控制后台写入并发的同时保留本次记录。
  defp submit(write) do
    if Application.get_env(:keystone_phoenix, :operation_audit_async, true) do
      case start_writer(write) do
        {:ok, _pid} -> :ok
        {:error, _reason} -> write.()
      end
    else
      write.()
    end
  end

  defp start_writer(write) do
    Task.Supervisor.start_child(@writer, write)
  catch
    :exit, _reason -> {:error, :writer_unavailable}
  end

  @doc "从记录中读取审计点保存的资源编号，兼容旧授权记录。"
  def details(log) do
    action = action_label(log.request_module, log.called_method)

    case Jason.decode(log.operation_param || "") do
      {:ok, %{"auditVersion" => 1, "source" => source} = metadata}
      when is_binary(action) and source in ["HTTP", "LiveView"] ->
        %{
          resource_id: uuid(metadata["resourceId"]),
          action: action,
          detail:
            result_with_count(
              log.operation_result,
              metadata["targetCount"],
              metadata["memberCount"]
            ),
          source: source,
          metadata: metadata
        }

      decoded
      when log.request_module == "KeystonePhoenix.Authz" and
             log.request_url == "/authz/decision" ->
        metadata =
          case decoded do
            {:ok, value} when is_map(value) -> value
            _ -> %{}
          end

        %{
          resource_id: uuid(metadata["resourceId"]),
          action: "权限检查",
          detail: outcome_text(log.operation_result) <> "（" <> log.called_method <> "）",
          source: "旧版授权检查",
          metadata: nil
        }

      _ ->
        %{resource_id: nil, action: nil, detail: log.operation_result, source: nil, metadata: nil}
    end
  end

  # 主体与凭据编号仅用于追查 API Key 操作。审计点不接收请求正文或凭据明文。
  defp credential_metadata(%{credential_type: "API_KEY"} = actor) do
    %{
      "credentialType" => "API_KEY",
      "subjectId" => uuid(actor[:subject_id]),
      "credentialId" => uuid(actor[:credential_id])
    }
  end

  defp credential_metadata(_actor), do: %{}

  # 角色仍是分配操作的目标；成员编号单独保存，供导出追查。
  defp put_member_ids(metadata, nil), do: metadata

  defp put_member_ids(metadata, members) do
    ids = resource_ids(members)
    Map.merge(metadata, %{"memberIds" => Enum.take(ids, 10), "memberCount" => length(ids)})
  end

  defp persist(attrs, user, path, method) do
    case Log.create_operation_log(attrs, user, path, method) do
      {:ok, _entry} -> :ok
      {:error, _reason} -> Logger.warning("操作审计写入失败，操作=#{attrs.called_method}")
    end
  end

  defp resource_ids(targets) do
    targets
    |> List.wrap()
    |> Enum.flat_map(fn
      target when is_binary(target) -> String.split(target, ",", trim: true)
      _ -> []
    end)
    |> Enum.map(&uuid(String.trim(&1)))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp uuid(value) do
    case Params.parse_uuid(value) do
      {:ok, id} -> id
      :error -> nil
    end
  end

  defp action_label(resource, operation) when is_binary(operation) do
    case String.split(operation, ":", parts: 2) do
      [^resource, action] ->
        case Map.get(@actions, action) do
          {_business_type, label} -> label
          nil -> nil
        end

      _ ->
        nil
    end
  end

  defp action_label(_resource, _operation), do: nil

  defp result_with_count(result, _count, members) when is_integer(members) and members > 0,
    do: "#{result}（#{members} 名成员）"

  defp result_with_count(result, count, _members) when is_integer(count) and count > 1,
    do: "#{result}（#{count} 个目标）"

  defp result_with_count(result, _count, _members), do: result

  defp outcome_text(:ok), do: "操作成功"
  defp outcome_text(:skipped), do: "本次执行已跳过"
  defp outcome_text("allow"), do: "权限检查通过"
  defp outcome_text("permission_denied"), do: "没有操作权限"
  defp outcome_text("data_scope_denied"), do: "没有数据权限"
  defp outcome_text("mfa_step_up_required"), do: "需要二次认证"
  defp outcome_text("resource_not_found"), do: "找不到目标资源"
  defp outcome_text("resource_conflict"), do: "资源状态冲突"
  defp outcome_text("authorization_unavailable"), do: "授权服务暂不可用"
  defp outcome_text("service_unavailable"), do: "服务暂不可用"
  defp outcome_text("validation_failed"), do: "参数校验失败"
  defp outcome_text("operation_failed"), do: "操作失败"
  defp outcome_text("ok"), do: "操作成功"
  defp outcome_text(nil), do: "结果未记录"
  defp outcome_text(code) when is_binary(code), do: "操作失败（#{code}）"
end
