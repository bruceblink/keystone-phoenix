defmodule KeystonePhoenixWeb.LiveAuthenticationTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Auth.Captcha
  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Auth.Session
  alias KeystonePhoenix.Authz.{PolicyCache, SysPermission, SysRolePermission}
  alias KeystonePhoenix.Job
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.Role.SysRoleMenu
  alias KeystonePhoenix.User
  alias KeystonePhoenix.User.SysUserRole

  @password "Strong!123"

  setup do
    ensure_captcha_config()
    clear_config_cache()
    on_exit(&clear_config_cache/0)

    admin_role = create_admin_role()

    {:ok, admin} =
      create_user(%{
        "username" => unique("live_auth_admin"),
        "nickname" => "认证管理员",
        "role_id" => admin_role.role_id
      })

    {:ok, admin: admin}
  end

  test "first login succeeds and a second connection keeps the first session", %{
    conn: conn,
    admin: admin
  } do
    disable_captcha()
    {:ok, first, _html} = live(conn, "/")

    render_submit(first, "login", login_params(admin))
    refute has_element?(first, "nav[aria-label='主导航']")
    assert has_element?(first, ".profile-page")

    {:ok, second, _html} = live(conn, "/")
    html = render_submit(second, "login", login_params(admin))

    assert html =~ "账号已有活动会话"
    refute has_element?(first, "nav[aria-label='主导航']")
    assert has_element?(first, ".profile-page")
    assert has_element?(second, "#login-form")
  end

  test "captcha rejects a missing code, an invalid code, and an expired code", %{
    conn: conn,
    admin: admin
  } do
    enable_captcha()

    {:ok, missing_view, _html} = live(conn, "/")
    missing_html = render_submit(missing_view, "login", login_params(admin))
    assert missing_html =~ "请输入验证码"
    refute has_element?(missing_view, "nav[aria-label='主导航']")

    {:ok, invalid_view, _html} = live(conn, "/")
    seed_captcha(invalid_view, "7")
    invalid_html = render_submit(invalid_view, "login", login_params(admin, "wrong"))
    assert invalid_html =~ "验证码错误，请重试"
    refute has_element?(invalid_view, "nav[aria-label='主导航']")

    {:ok, expired_view, _html} = live(conn, "/")
    seed_captcha(expired_view, "7", System.monotonic_time(:millisecond) - 1)
    expired_html = render_submit(expired_view, "login", login_params(admin, "7"))
    assert expired_html =~ "验证码已过期，请重试"
    refute has_element?(expired_view, "nav[aria-label='主导航']")
  end

  test "a successful login consumes the captcha exactly once", %{conn: conn, admin: admin} do
    enable_captcha()
    {:ok, view, _html} = live(conn, "/")
    key = seed_captcha(view, "7")

    render_submit(view, "login", login_params(admin, "7"))

    refute has_element?(view, "nav[aria-label='主导航']")
    assert has_element?(view, ".profile-page")
    assert {:error, :captcha_expired} = Captcha.validate("7", key)
  end

  test "client captcha keys cannot replace the refreshed connection key", %{
    conn: conn,
    admin: admin
  } do
    enable_captcha()
    {:ok, view, _html} = live(conn, "/")
    old_key = seed_captcha(view, "7")

    render_click(view, "refresh-captcha")
    new_key = seed_captcha(view, "8")

    unless old_key != new_key, do: flunk("captcha key did not rotate")

    html = render_submit(view, "login", login_params(admin, "7", old_key))

    assert html =~ "验证码错误，请重试"
    refute has_element?(view, "nav[aria-label='主导航']")
    assert :ok = Captcha.validate("7", old_key)
  end

  test "a consumed captcha cannot be replayed through the login event", %{
    conn: conn,
    admin: admin
  } do
    enable_captcha()
    {:ok, view, _html} = live(conn, "/")
    old_key = seed_captcha(view, "7")

    assert :ok = Captcha.validate("7", old_key)
    html = render_submit(view, "login", login_params(admin, "7"))

    assert html =~ "验证码已过期，请重试"
    refute has_element?(view, "nav[aria-label='主导航']")
  end

  test "a normal profile update leaves the session valid for later events", %{conn: conn} do
    disable_captcha()
    {:ok, user} = create_user(%{"nickname" => "初始昵称"})
    {:ok, view, _html} = login_view(conn, user)
    render_click(view, "show-panel", %{"panel" => "profile"})

    render_submit(view, "save-profile", %{"nickname" => "第一次更新"})
    assert render(view) =~ "个人资料已保存"

    render_submit(view, "save-profile", %{
      "nickname" => "第一次更新",
      "email" => "second@example.com"
    })

    assert authenticated?(live_socket(view).assigns)
    refute render(view) =~ "登录状态已失效，请重新登录"
    assert {:ok, updated} = User.get_user(user.user_id)
    assert updated.nickname == "第一次更新"
    assert updated.email == "second@example.com"
  end

  @tag :integration
  test "refresh profile preserves unsaved edits and reloads server values after save", %{
    conn: conn
  } do
    disable_captcha()
    {:ok, user} = create_user(%{"nickname" => "原展示名", "email" => "before@example.com"})
    {:ok, view, _html} = login_view(conn, user)
    render_click(view, "show-panel", %{"panel" => "profile"})

    draft = %{
      "nickname" => "未保存展示名",
      "email" => "before@example.com",
      "phoneNumber" => "",
      "avatar" => "",
      "sex" => "2"
    }

    render_change(view, "change-profile-form", draft)
    assert live_socket(view).assigns.profile_dirty

    Repo.update!(Ecto.Changeset.change(user, email: "server@example.com"))
    render_click(view, "refresh-profile")

    assert live_socket(view).assigns.profile_form["nickname"] == "未保存展示名"
    assert live_socket(view).assigns.profile_form["email"] == "before@example.com"
    assert live_socket(view).assigns.profile_feedback == "资料已重新读取；未保存的修改仍保留。"
    assert has_element?(view, "#profile-feedback[role='status']", "未保存的修改仍保留")
    assert {:ok, persisted_before_save} = User.get_user(user.user_id)
    assert persisted_before_save.nickname == "原展示名"
    assert persisted_before_save.email == "server@example.com"

    render_submit(view, "save-profile", draft)

    assert live_socket(view).assigns.profile_dirty == false
    assert live_socket(view).assigns.profile_feedback == "个人资料已保存"
    assert {:ok, saved} = User.get_user(user.user_id)
    assert saved.nickname == "未保存展示名"
    assert saved.email == "before@example.com"

    Repo.update!(Ecto.Changeset.change(saved, email: "after-save@example.com"))
    render_click(view, "refresh-profile")

    assert live_socket(view).assigns.profile_form["email"] == "after-save@example.com"
    assert live_socket(view).assigns.profile_dirty == false
    assert live_socket(view).assigns.profile_feedback == "个人资料已刷新。"
  end

  test "a whitespace-only profile display name is rejected and kept in the form", %{conn: conn} do
    disable_captcha()
    {:ok, user} = create_user(%{"nickname" => "原展示名", "email" => "before@example.com"})
    {:ok, view, _html} = login_view(conn, user)
    render_click(view, "show-panel", %{"panel" => "profile"})

    # 空白展示名必须阻止保存，并让用户在同一表单里修正输入。
    render_submit(view, "save-profile", %{
      "nickname" => " \t ",
      "email" => "after@example.com"
    })

    assert has_element?(
             view,
             "form[phx-submit='save-profile'] #profile-feedback[role='alert']",
             "展示名不能为空"
           )

    assert has_element?(view, "#profile-feedback", "错误码：profile_display_name_required")
    assert live_socket(view).assigns.profile_form["nickname"] == " \t "
    assert {:ok, persisted} = User.get_user(user.user_id)
    assert persisted.nickname == "原展示名"
    assert persisted.email == "before@example.com"
  end

  test "revoked sessions cannot submit a profile event", %{conn: conn, admin: admin} do
    disable_captcha()
    {:ok, view, _html} = login_view(conn, admin)
    {:ok, before} = User.get_user(admin.user_id)

    assert :ok = Session.revoke_account(admin.user_id)
    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(admin.user_id)
    assert after_user.nickname == before.nickname
  end

  test "a disabled account cannot submit a profile event", %{conn: conn, admin: admin} do
    disable_captcha()
    {:ok, view, _html} = login_view(conn, admin)

    {:ok, _disabled} =
      User.change_status(admin.user_id, 0,
        authorization: %{
          principal: admin_principal(admin),
          permission: "user:update"
        }
      )

    {:ok, before} = User.get_user(admin.user_id)

    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(admin.user_id)
    assert after_user.nickname == before.nickname
  end

  test "a password reset invalidates an existing LiveView session", %{conn: conn, admin: admin} do
    disable_captcha()
    {:ok, view, _html} = login_view(conn, admin)

    assert {:ok, _reset} =
             User.reset_password(admin.user_id, %{"password" => "Reset!456"},
               authorization: %{
                 principal: admin_principal(admin),
                 permission: "user:reset-password"
               }
             )

    {:ok, before} = User.get_user(admin.user_id)

    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(admin.user_id)
    assert after_user.nickname == before.nickname
  end

  test "a role data-scope change invalidates the session", %{conn: conn} do
    disable_captcha()
    {user, role} = create_scoped_user()
    {:ok, view, _html} = login_view(conn, user)

    assert {:ok, _role} =
             Repo.update(
               Ecto.Changeset.change(role, data_scope: "CUSTOM", dept_id_set: user.dept_id)
             )

    {:ok, before} = User.get_user(user.user_id)
    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(user.user_id)
    assert after_user.nickname == before.nickname
  end

  test "a role department-set change invalidates the session", %{conn: conn} do
    disable_captcha()
    {user, role} = create_scoped_user()
    {:ok, view, _html} = login_view(conn, user)

    assert {:ok, _role} =
             Repo.update(
               Ecto.Changeset.change(role,
                 dept_id_set: Enum.join([user.dept_id, user.dept_id], ",")
               )
             )

    {:ok, before} = User.get_user(user.user_id)
    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(user.user_id)
    assert after_user.nickname == before.nickname
  end

  test "a role-key change invalidates the session", %{conn: conn} do
    disable_captcha()
    {user, role} = create_scoped_user()
    {:ok, view, _html} = login_view(conn, user)

    assert {:ok, _role} =
             Repo.update(Ecto.Changeset.change(role, role_key: role.role_key <> "_changed"))

    {:ok, before} = User.get_user(user.user_id)
    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(user.user_id)
    assert after_user.nickname == before.nickname
  end

  test "an account department change invalidates the session", %{conn: conn} do
    disable_captcha()
    {user, _role} = create_scoped_user()
    {:ok, view, _html} = login_view(conn, user)

    assert {:ok, _updated_user} = Repo.update(Ecto.Changeset.change(user, dept_id: nil))
    {:ok, before} = User.get_user(user.user_id)
    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(user.user_id)
    assert after_user.nickname == before.nickname
  end

  test "a changed role menu permission invalidates the session", %{conn: conn} do
    disable_captcha()
    {user, role} = create_scoped_user()
    first_menu = create_menu("user:read")
    Repo.insert!(%SysRoleMenu{role_id: role.role_id, menu_id: first_menu.menu_id})
    link_permission(role.role_id, first_menu, "user:read")
    {:ok, view, _html} = login_view(conn, user)

    second_permission = "menu:read"
    second_menu = create_menu(second_permission)
    Repo.insert!(%SysRoleMenu{role_id: role.role_id, menu_id: second_menu.menu_id})
    link_permission(role.role_id, second_menu, second_permission)
    {:ok, before} = User.get_user(user.user_id)
    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(user.user_id)
    assert after_user.nickname == before.nickname
  end

  test "a newly linked secondary role invalidates the LiveView snapshot", %{conn: conn} do
    disable_captcha()
    {user, preferred_role} = create_scoped_user()

    secondary_role =
      %SysRole{}
      |> SysRole.changeset(%{
        role_name: unique("Live 次要角色"),
        role_key: unique("live_secondary_role"),
        role_sort: 11,
        data_scope: "ALL",
        status: 1
      })
      |> Repo.insert!()

    Repo.insert!(%SysUserRole{user_id: user.user_id, role_id: preferred_role.role_id})

    {:ok, view, _html} = login_view(conn, user)

    Repo.insert!(%SysUserRole{user_id: user.user_id, role_id: secondary_role.role_id})

    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
  end

  test "admin privilege removal blocks a management write", %{conn: conn, admin: admin} do
    disable_captcha()
    {:ok, target} = create_user(%{"nickname" => "目标用户"})
    {:ok, view, _html} = login_view(conn, admin)
    assert {:ok, _updated_admin} = Repo.update(Ecto.Changeset.change(admin, role_id: nil))
    {:ok, before} = User.get_user(target.user_id)

    html =
      render_submit(view, "save-user", %{
        "userId" => to_string(target.user_id),
        "username" => target.username,
        "nickname" => "不应保存"
      })

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(target.user_id)
    assert after_user.nickname == before.nickname
  end

  test "forced login invalidates the previous view before a management write", %{
    conn: conn,
    admin: admin
  } do
    disable_captcha()
    {:ok, target} = create_user(%{"nickname" => "目标用户"})
    {:ok, view, _html} = login_view(conn, admin)

    assert elem(Auth.login_plaintext(admin.username, @password, true), 0) == :ok
    {:ok, before} = User.get_user(target.user_id)

    html =
      render_submit(view, "save-user", %{
        "userId" => to_string(target.user_id),
        "username" => target.username,
        "nickname" => "不应保存"
      })

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(target.user_id)
    assert after_user.nickname == before.nickname
  end

  test "an expired access token requires login again", %{conn: conn, admin: admin} do
    disable_captcha()
    previous_ttl = Application.get_env(:keystone_phoenix, :jwt_access_ttl)
    Application.put_env(:keystone_phoenix, :jwt_access_ttl, -1)

    on_exit(fn ->
      Application.put_env(:keystone_phoenix, :jwt_access_ttl, previous_ttl)
    end)

    # 导航及异步回调也会验证令牌；已过期的初始令牌可在登录回调后立即被拒绝。
    {:ok, view, _html} = live(conn, "/")
    render_submit(view, "login", login_params(admin))
    {:ok, before} = User.get_user(admin.user_id)
    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})

    assert_expired(view, html)
    assert {:ok, after_user} = User.get_user(admin.user_id)
    assert after_user.nickname == before.nickname
  end

  test "handle_info is also rejected after the session is revoked", %{conn: conn, admin: admin} do
    disable_captcha()
    {:ok, view, _html} = login_view(conn, admin)
    assert :ok = Session.revoke_account(admin.user_id)

    send(view.pid, {:admin_job_finished, 0, :ok})
    html = render(view)

    assert_expired(view, html)
  end

  @tag :integration
  test "owner async job completion reloads scoped task logs", %{conn: conn} do
    disable_captcha()
    {owner, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "OWNER"))

    permissions = ["job:read", "job:create", "job:run"]
    grant_permissions(role.role_id, permissions)

    {:ok, view, _html} = login_view(conn, owner)
    render_click(view, "show-panel", %{"panel" => "jobs"})

    job_name = "Live OWNER 任务 #{System.unique_integer([:positive])}"

    render_submit(view, "save-job", %{
      "jobId" => "",
      "jobName" => job_name,
      "jobGroup" => "OWNER",
      "invokeTarget" => "demoJobTask.printHeartbeat()",
      "jobParams" => "",
      "cronExpression" => "* * * * * *",
      "concurrent" => "0",
      "status" => "1",
      "remark" => ""
    })

    assert render(view) =~ "任务已创建"
    job = Job.list_jobs(%{"jobName" => job_name, "pageSize" => 10}).rows |> List.first()
    assert job["jobId"]

    render_click(view, "run-job", %{"job-id" => to_string(job["jobId"])})
    assert render(view) =~ "任务已提交"

    assert_eventually(fn ->
      html = render(view)

      html =~ "任务已执行并写入运行日志" and
        Enum.any?(live_socket(view).assigns.job_log_rows, &(&1["jobId"] == job["jobId"]))
    end)
  end

  test "Phoenix logger filters credentials, tokens, secrets, and captcha fields recursively" do
    values = %{
      "username" => "visible",
      "password" => "hidden",
      "oldPassword" => "hidden",
      "newPassword" => "hidden",
      "refreshToken" => "hidden",
      "captchaCode" => "hidden",
      "captchaCodeKey" => "hidden",
      "nested" => [%{"password" => "hidden", "username" => "visible"}]
    }

    filtered = Phoenix.Logger.filter_values(values)

    assert filtered["username"] == "visible"
    assert filtered["nested"] == [%{"password" => "[FILTERED]", "username" => "visible"}]

    for key <- ~w(password oldPassword newPassword refreshToken captchaCode captchaCodeKey) do
      assert filtered[key] == "[FILTERED]"
    end
  end

  defp grant_permissions(role_id, permissions) do
    Enum.each(permissions, fn permission ->
      permission = Repo.get_by!(SysPermission, permission: permission)

      Repo.insert!(%SysRolePermission{
        role_id: role_id,
        permission_id: permission.permission_id
      })
    end)

    PolicyCache.invalidate()
  end

  defp assert_eventually(fun, attempts \\ 100)

  defp assert_eventually(fun, attempts) when attempts > 0 do
    if fun.() do
      :ok
    else
      Process.sleep(20)
      assert_eventually(fun, attempts - 1)
    end
  end

  defp assert_eventually(_fun, 0), do: flunk("expected LiveView event to complete")
end
