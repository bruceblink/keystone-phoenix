defmodule KeystonePhoenixWeb.Live.AdminEventsAccountsParams do
  @moduledoc "Normalizes LiveView user form fields before persistence."

  alias KeystonePhoenix.User.RoleChange

  @doc "Aligns LiveView user fields with the Native user write contract."
  def normalize_user_params(params) when is_map(params) do
    params = normalize_enabled(params)
    params = normalize_department(params)

    if Map.has_key?(params, "roleCodes") do
      with {:ok, codes} <- RoleChange.normalize_codes(params["roleCodes"]) do
        {:ok, Map.put(params, "roleCodes", codes)}
      end
    else
      {:ok, params}
    end
  end

  defp normalize_enabled(params) do
    if Map.has_key?(params, "enabled") do
      Map.put(params, "status", if(truthy?(params["enabled"]), do: 1, else: 0))
    else
      params
    end
  end

  defp normalize_department(params) do
    if truthy?(params["clearDept"]), do: Map.put(params, "deptId", ""), else: params
  end

  # 兼容复选框的隐藏 false 值和已选值重复提交。
  defp truthy?(values) when is_list(values), do: Enum.any?(values, &truthy?/1)

  defp truthy?(value), do: value in [true, 1, "1", "true", "on"]
end
