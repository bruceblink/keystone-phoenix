defmodule KeystonePhoenixWeb.LiveViewPermissionRecoveryTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Auth.{Mfa, Session, Token}
  alias KeystonePhoenix.Auth.Mfa.Totp
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.User
  alias KeystonePhoenix.User.SysUser

  setup do
    ensure_captcha_config()
    disable_captcha()
    on_exit(&clear_config_cache/0)
    {:ok, user} = create_user(%{})
    {:ok, user: user}
  end

  test "MFA enrollment refreshes only the same active session at AAL1", %{conn: conn, user: user} do
    {:ok, view, _html} = login_view(conn, user)
    old_token = live_socket(view).assigns.access_token
    {:ok, claims} = Token.verify(old_token, Token.access_type())

    {:ok, enrollment} =
      Mfa.begin_enrollment(user.user_id, user.username, claims["client_id"], claims["sid"])

    {:ok, _verification} =
      Mfa.verify_enrollment(
        user.user_id,
        enrollment.challenge_id,
        claims["client_id"],
        claims["sid"],
        Totp.code(enrollment.secret, System.system_time(:second))
      )

    assert {:error, :invalid_token} = Auth.authenticate_access_token(old_token)
    render_submit(view, "save-profile", %{"nickname" => "恢复后保存"})

    assigns = live_socket(view).assigns
    assert authenticated?(assigns)
    refute assigns.access_token == old_token

    assert {:ok, %{session_id: session_id, authentication_level: "AAL1"}} =
             Auth.session_context(assigns.access_token)

    assert session_id == claims["sid"]
    assert {:ok, updated} = User.get_user(user.user_id)
    assert updated.nickname == "恢复后保存"

    # 登记证明只允许精确的一次版本递增，不授权后续未知权限版本变化。
    Repo.update!(
      Ecto.Changeset.change(updated, permission_version: updated.permission_version + 1)
    )

    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})
    assert_expired(view, html)
    assert Repo.get!(SysUser, user.user_id).nickname == "恢复后保存"
  end

  test "unknown permission version changes invalidate an active session", %{
    conn: conn,
    user: user
  } do
    {:ok, view, _html} = login_view(conn, user)
    current = Repo.get!(SysUser, user.user_id)

    Repo.update!(
      Ecto.Changeset.change(current, permission_version: current.permission_version + 1)
    )

    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})
    assert_expired(view, html)
    assert Repo.get!(SysUser, user.user_id).nickname == user.nickname
  end

  test "permission version changes cannot restore a revoked session", %{conn: conn, user: user} do
    {:ok, view, _html} = login_view(conn, user)
    current = Repo.get!(SysUser, user.user_id)

    Repo.update!(
      Ecto.Changeset.change(current, permission_version: current.permission_version + 1)
    )

    assert :ok = Session.revoke_account(user.user_id)
    html = render_submit(view, "save-profile", %{"nickname" => "不应保存"})
    assert_expired(view, html)
    assert {:ok, unchanged} = User.get_user(user.user_id)
    assert unchanged.nickname == user.nickname
  end

  test "navigation after revocation clears the authenticated view", %{conn: conn, user: user} do
    {:ok, view, _html} = login_view(conn, user)
    assert :ok = Session.revoke_account(user.user_id)
    html = render_patch(view, "/profile?refresh=1")
    assert_expired(view, html)
  end
end
