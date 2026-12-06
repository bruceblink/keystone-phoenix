defmodule KeystonePhoenix.AuthzAuditTest do
  use KeystonePhoenix.DataCase, async: false

  alias KeystonePhoenix.Authz
  alias KeystonePhoenix.Log
  alias KeystonePhoenix.Log.SysOperationLog
  alias KeystonePhoenix.Identity

  test "授权结果发出监控事件，成功和拒绝均不产生独立操作记录" do
    caller = self()
    handler_id = {__MODULE__, :decisions}

    :ok =
      :telemetry.attach(
        handler_id,
        [:keystone_phoenix, :authz, :decision],
        &__MODULE__.send_decision/4,
        caller
      )

    on_exit(fn -> :telemetry.detach(handler_id) end)

    actor = %{permissions: ["job:read"], data_scope: "ALL"}
    before_count = Repo.aggregate(SysOperationLog, :count)

    assert :ok = Authz.authorize(actor, "job:read")
    assert_receive {:decision, :allow, "job:read"}

    assert {:error, :permission_denied} = Authz.authorize(actor, "job:delete")
    assert_receive {:decision, :permission_denied, "job:delete"}

    assert Repo.aggregate(SysOperationLog, :count) == before_count
  end

  test "旧的通过记录仅在历史授权筛选中显示，目标编号和拒绝原因可追查" do
    actor = %{user_id: nil, username: "authz"}
    target = Identity.v7()

    for {outcome, status} <- [{"allow", 1}, {"data_scope_denied", 0}] do
      assert {:ok, _log} =
               Log.create_operation_log(
                 %{
                   request_module: "KeystonePhoenix.Authz",
                   called_method: "user:update",
                   operation_param: Jason.encode!(%{"resourceId" => target}),
                   operation_result: outcome,
                   status: status
                 },
                 actor,
                 "/authz/decision",
                 ""
               )
    end

    assert %{total: 1, rows: [denied]} = Log.list_operation_logs(%{"actor" => "authz"})
    assert denied["resourceId"] == target
    assert denied["businessTypeStr"] == "权限检查"
    assert denied["detail"] == "没有数据权限（user:update）"

    assert %{total: 2, rows: rows} =
             Log.list_operation_logs(%{"actor" => "authz", "action" => "AUTHZ"})

    assert Enum.any?(rows, &(&1["detail"] == "权限检查通过（user:update）"))
  end

  # 监控回调只将权限名和结果返回测试进程。
  def send_decision(_event, %{count: 1}, decision, caller) do
    send(caller, {:decision, decision.outcome, decision.permission})
  end
end
