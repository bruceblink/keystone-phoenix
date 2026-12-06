defmodule KeystonePhoenixWeb.Plugs.OperationLogTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Ecto.Query

  alias KeystonePhoenix.{Auth, Identity, Log, Repo}
  alias KeystonePhoenix.Log.OperationEvent
  alias KeystonePhoenix.Log.SysOperationLog
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser

  test "一个 HTTP 写入保存一条带真实目标的审计，读取及令牌刷新不写入审计" do
    actor = create_actor("admin")

    create = fn conn ->
      post(conn, "/api/v1/configs", %{
        "configName" => "审计测试配置",
        "configKey" => unique("operation"),
        "configValue" => "do-not-persist",
        "isAllowChange" => true
      })
    end

    assert {:ok, tokens} = Auth.login_plaintext(actor.username, "Strong!123", true)

    response = create.(authenticate(tokens.token))
    assert %{"data" => %{"id" => config_id}} = json_response(response, 201)

    for _ <- 1..3 do
      assert get(authenticate(tokens.token), "/api/v1/configs").status == 200
      assert get(authenticate(tokens.token), "/api/v1/operation-logs").status == 200
    end

    assert post(authenticate(tokens.token), "/api/v1/auth/refresh", %{
             "refreshToken" => tokens.refresh_token
           }).status == 200

    assert [log] = Repo.all_by(SysOperationLog, user_id: actor.user_id)
    assert log.username == actor.username
    assert log.request_module == "config"
    assert log.called_method == "config:create"
    assert log.request_url == "/api/v1/configs"
    assert log.request_method == 2
    assert log.business_type == 1
    assert log.status == 1
    assert log.operation_result == "操作成功"
    assert %{"resourceId" => ^config_id, "source" => "HTTP"} = Jason.decode!(log.operation_param)
    refute log.operation_param =~ "do-not-persist"
  end

  test "鉴权拒绝保留发起人与目标，失败路径不保存请求正文" do
    actor = create_actor("no_permissions")
    config_id = Identity.v7()
    assert {:ok, tokens} = Auth.login_plaintext(actor.username, "Strong!123", true)

    response =
      put(authenticate(tokens.token), "/api/v1/configs/#{config_id}", %{
        "configValue" => "do-not-persist"
      })

    assert %{"error" => %{"code" => "permission_denied"}} = json_response(response, 403)
    assert [log] = Repo.all_by(SysOperationLog, user_id: actor.user_id)
    assert log.request_url == "/api/v1/configs/:config_id"
    assert log.operation_result == "没有操作权限"
    assert log.status == 0

    assert %{"resourceId" => ^config_id, "outcome" => "permission_denied"} =
             Jason.decode!(log.operation_param)

    refute log.operation_param =~ "do-not-persist"
  end

  test "后台写入和任务占用时的回退都保留审计记录" do
    writer = KeystonePhoenix.OperationAuditWriter
    Application.put_env(:keystone_phoenix, :operation_audit_async, true)
    on_exit(fn -> Application.put_env(:keystone_phoenix, :operation_audit_async, false) end)

    actor = create_actor("admin")
    caller = self()
    handler = {__MODULE__, :background_insert}

    :ok =
      :telemetry.attach(
        handler,
        [:keystone_phoenix, :repo, :query],
        &__MODULE__.audit_inserted/4,
        caller
      )

    on_exit(fn -> :telemetry.detach(handler) end)
    target = Identity.v7()

    assert :ok = OperationEvent.record(:http, actor, {"config", "update"}, target, :ok)
    assert_receive {:audit_insert, task_pid}, 1_000
    refute task_pid == self()

    assert [%{called_method: "config:update"}] =
             Repo.all_by(SysOperationLog, user_id: actor.user_id)

    wait_for_writer(writer)
    {:ok, worker} = Task.Supervisor.start_child(writer, fn -> receive do: (:release -> :ok) end)
    Process.monitor(worker)

    try do
      OperationEvent.record(:http, actor, {"config", "delete"}, target, :ok)
      assert_receive {:audit_insert, ^caller}

      assert Repo.get_by!(SysOperationLog, called_method: "config:delete").username ==
               actor.username
    after
      send(worker, :release)
      assert_receive {:DOWN, _, :process, ^worker, :normal}, 1_000
    end
  end

  test "bounds operation and login log fields before persistence" do
    user_id = "018f2a7e-5d3c-7b01-8a11-000000000132"

    user =
      %SysUser{user_id: user_id}
      |> SysUser.create_changeset(%{username: unique("operation_bounds"), password: "Strong!123"})
      |> Repo.insert!()
      |> Map.put(:username, String.duplicate("u", 100))

    assert {:ok, log} =
             Log.create_operation_log(
               %{
                 "requestModule" => String.duplicate("m", 100),
                 "operationParam" => String.duplicate("p", 3_000),
                 "operationResult" => String.duplicate("r", 3_000),
                 "errorStack" => String.duplicate("e", 3_000)
               },
               user,
               String.duplicate("/", 300),
               "POST"
             )

    assert byte_size(log.request_module) <= 64
    assert byte_size(log.request_url) <= 256
    assert byte_size(log.username) == 64
    assert byte_size(log.operation_param) <= 2_048
    assert byte_size(log.operation_result) <= 2_048
    assert byte_size(log.error_stack) <= 2_048

    assert :ok = Log.record_login_event(String.duplicate("u", 100), 0, String.duplicate("m", 300))

    login =
      Repo.one!(from entry in KeystonePhoenix.Log.SysLoginInfo, order_by: [desc: entry.info_id])

    assert byte_size(login.username) <= 50
    assert byte_size(login.msg) <= 255
  end

  # 使用真实 Repo 的监控事件确认 INSERT 发生在哪个进程。
  def audit_inserted(_event, _measurements, metadata, caller) do
    if String.starts_with?(metadata.query, ~s(INSERT INTO "sys_operation_log")),
      do: send(caller, {:audit_insert, self()})
  end

  defp wait_for_writer(writer) do
    for pid <- Task.Supervisor.children(writer) do
      ref = Process.monitor(pid)
      assert_receive {:DOWN, ^ref, :process, ^pid, _reason}, 1_000
    end
  end

  defp authenticate(token), do: put_req_header(build_conn(), "authorization", "Bearer #{token}")

  defp create_actor(role_key) do
    role_id =
      case role_key do
        "admin" -> Repo.get_by!(SysRole, role_key: role_key, deleted: false).role_id
        "no_permissions" -> nil
      end

    %SysUser{}
    |> SysUser.create_changeset(%{
      username: unique("operator"),
      password: "Strong!123",
      role_id: role_id,
      status: 1
    })
    |> Repo.insert!()
  end

  defp unique(prefix), do: "#{prefix}_#{System.unique_integer([:positive])}"
end
