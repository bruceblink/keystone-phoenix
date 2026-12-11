defmodule KeystonePhoenix.User.RoleChange do
  @moduledoc """
  Canonical role mutation intent shared by authorization and user writes.

  Explicit replacement (including clearing) requires role:assign on update.
  An omitted field or null roleCodes preserves existing roles on update.
  Role codes take precedence over the legacy roleId field.
  """

  alias KeystonePhoenix.Params
  alias KeystonePhoenix.User.RoleMembership

  @doc "Parses the request without resolving role records or changing the database."
  def parse(attrs, mode) when is_map(attrs) and mode in [:create, :update] do
    case fetch_role_codes(attrs) do
      :error ->
        parse_legacy(attrs, mode)

      {:ok, nil} ->
        {:ok, default_intent(mode)}

      {:ok, value} ->
        with {:ok, codes} <- normalize_codes(value), do: {:ok, {:codes, codes}}
    end
  end

  @doc "Normalizes supported form and API representations without coercing invalid values."
  def normalize_codes(nil), do: {:ok, nil}

  def normalize_codes(value) when is_binary(value),
    do: normalize_codes(String.split(value, ",", trim: true))

  def normalize_codes(values) when is_list(values) do
    if Enum.all?(values, &is_binary/1) do
      codes =
        values
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))
        |> Enum.uniq()

      {:ok, codes}
    else
      {:error, :role_codes_unsupported}
    end
  end

  def normalize_codes(_value), do: {:error, :role_codes_unsupported}

  @doc "Requires role assignment authority for any explicit update, even a no-op replacement."
  def requires_permission?(:preserve, _mode), do: false
  def requires_permission?({_kind, []}, :create), do: false
  def requires_permission?(_intent, _mode), do: true

  @doc "Uses the authorized intent as the only source for the compatibility field and memberships."
  def resolve(attrs, :preserve), do: {:ok, Map.delete(attrs, :role_id), :preserve}

  def resolve(attrs, {:ids, ids}), do: {:ok, Map.put(attrs, :role_id, List.first(ids)), ids}

  def resolve(attrs, {:codes, codes}) do
    with {:ok, ids} <- RoleMembership.resolve_role_codes(codes) do
      resolve(attrs, {:ids, ids})
    end
  end

  defp fetch_role_codes(attrs), do: fetch_field(attrs, "roleCodes", :role_codes)

  defp parse_legacy(attrs, mode) do
    case fetch_field(attrs, "roleId", :role_id) do
      :error ->
        {:ok, default_intent(mode)}

      {:ok, value} when value in [nil, ""] ->
        {:ok, {:ids, []}}

      {:ok, value} ->
        case Params.parse_uuid(value) do
          {:ok, id} -> {:ok, {:ids, [id]}}
          :error -> {:error, :role_not_found}
        end
    end
  end

  defp default_intent(:create), do: {:ids, []}
  defp default_intent(:update), do: :preserve

  defp fetch_field(attrs, string_key, atom_key) do
    case Map.fetch(attrs, string_key) do
      :error -> Map.fetch(attrs, atom_key)
      result -> result
    end
  end
end
