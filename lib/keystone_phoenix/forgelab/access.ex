defmodule KeystonePhoenix.ForgeLab.Access do
  @moduledoc "计算 ForgeLab 当前登录用户的角色、计划和实验能力。"

  alias KeystonePhoenix.Auth.LoginAuthorization
  alias KeystonePhoenix.Authz.Principal

  @doc "返回由 Keystone 当前权限表计算出的 ForgeLab 访问结果。"
  @spec for_user(map()) ::
          {:ok, map()} | {:error, :permission_denied | :authorization_unavailable}
  def for_user(user) when is_map(user) do
    if Principal.api_key?(user) do
      {:error, :permission_denied}
    else
      with {:ok, {_preferred_role, roles, permissions}} <-
             LoginAuthorization.role_permissions_result(user) do
        {:ok, access(user, roles, permissions)}
      end
    end
  end

  # Derive all capabilities from the same fresh, enabled-role permission union.
  # A second boolean authorization read could hide a storage failure or reuse
  # a stale policy-cache entry.
  defp access(user, roles, permissions) do
    administrator? = "permission:manage" in permissions or "forgelab:admin" in permissions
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
