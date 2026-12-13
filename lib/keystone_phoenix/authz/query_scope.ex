defmodule KeystonePhoenix.Authz.QueryScope do
  @moduledoc """
  Strict scoped reads for lists, details, pagination and exports.

  A failed policy query is not an empty predicate. The read boundary also
  distinguishes ordinary row-storage failures from unavailable authorization.
  """

  alias KeystonePhoenix.Authz.{PolicyStore, Principal}
  alias KeystonePhoenix.User.RoleResolution

  defmodule UnavailableError do
    defexception message: "query authorization scope unavailable"
  end

  def users(query, actor),
    do: build(fn -> PolicyStore.scope_query(query, Principal.from_user(actor)) end)

  def departments(query, actor),
    do: build(fn -> PolicyStore.scope_departments(query, Principal.from_user(actor)) end)

  defp build(fun) do
    fun.()
  rescue
    _error in [
      RoleResolution.UnavailableError,
      DBConnection.ConnectionError,
      DBConnection.OwnershipError,
      Postgrex.Error
    ] ->
      raise UnavailableError
  end

  @doc "Returns not_found only for a successfully executed scoped query."
  def one(query, actor, scope) do
    read(fn ->
      case query |> scope.(actor) |> KeystonePhoenix.Repo.one() do
        nil -> {:error, :not_found}
        row -> {:ok, row}
      end
    end)
  end

  @doc "Preserves the successful read shape and classifies known storage failures."
  def read(fun) when is_function(fun, 0) do
    fun.()
  rescue
    _error in [UnavailableError, RoleResolution.UnavailableError] ->
      {:error, :authorization_unavailable}

    _error in [DBConnection.ConnectionError, DBConnection.OwnershipError, Postgrex.Error] ->
      {:error, :service_unavailable}
  end
end
