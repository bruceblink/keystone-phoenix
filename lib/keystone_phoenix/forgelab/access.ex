defmodule KeystonePhoenix.ForgeLab.Access do
  @moduledoc "计算 ForgeLab 当前登录用户的角色、计划和实验能力。"

  alias KeystonePhoenix.Auth.LoginAuthorization
  alias KeystonePhoenix.Authz

  @doc "返回由 Keystone 当前权限表计算出的 ForgeLab 访问结果。"
  @spec for_user(map()) :: map()
  def for_user(user) when is_map(user) do
    {_preferred_role, roles, permissions} = LoginAuthorization.role_permissions(user)
    administrator? = Authz.admin?(user) or "forgelab:admin" in permissions
    premium? = "forgelab:premium" in permissions

    %{
      "authenticated" => true,
      "provider" => "keystone",
      "userId" => user.user_id,
      "username" => user.username,
      "roles" => roles,
      "plan" => if(premium?, do: "pro", else: "free"),
      "entitlements" => entitlements(permissions, premium?),
      "capabilities" => %{
        "read" => "forgelab:read" in permissions,
        "run" => "forgelab:run" in permissions,
        "premium" => premium?,
        "admin" => administrator?
      }
    }
  end

  defp entitlements(permissions, premium?) do
    permissions
    |> Enum.filter(&String.starts_with?(&1, "forgelab:"))
    |> Enum.map(&String.replace_prefix(&1, "forgelab:", ""))
    |> Kernel.++(if(premium?, do: ["pro"], else: []))
    |> Enum.uniq()
    |> Enum.sort()
  end
end
