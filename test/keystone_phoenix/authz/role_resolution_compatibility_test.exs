defmodule KeystonePhoenix.Authz.RoleResolutionCompatibilityTest do
  use KeystonePhoenix.DataCase, async: false

  alias KeystonePhoenix.Authz
  alias KeystonePhoenix.Authz.{PolicyCache, Principal}
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.{RoleMembership, RoleResolution, SysUser}

  test "only a successful empty relation uses legacy role compatibility" do
    admin = Repo.get_by!(SysRole, role_key: "admin", deleted: false)

    ordinary =
      %SysRole{}
      |> SysRole.changeset(%{
        role_key: "resolution_ordinary_#{System.unique_integer([:positive])}",
        role_name: "普通角色",
        role_sort: 1,
        data_scope: "SELF",
        status: 1
      })
      |> Repo.insert!()

    user =
      %SysUser{}
      |> SysUser.create_changeset(%{
        username: "resolution_user_#{System.unique_integer([:positive])}",
        password: "Strong!123",
        role_id: admin.role_id,
        status: 1
      })
      |> Repo.insert!()

    actor = %{user_id: user.user_id, role_id: admin.role_id}
    PolicyCache.invalidate()
    on_exit(&PolicyCache.invalidate/0)

    assert {:ok, [admin.role_id]} == RoleResolution.resolve(actor)
    assert Principal.roles_available?(Principal.from_user(actor))
    assert :ok == Authz.authorize(actor, "user:read")

    RoleMembership.replace_user_roles([user.user_id], [ordinary.role_id])
    assert {:ok, [ordinary.role_id]} == RoleResolution.resolve(actor)
    assert {:error, :permission_denied} == Authz.authorize(actor, "user:read")
  end
end
