defmodule KeystonePhoenix.User.Profile do
  @moduledoc "Separate the HTTP profile resource from the authenticated session's own profile."

  alias KeystonePhoenix.Authz.Command
  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenix.Authz.QueryScope
  alias KeystonePhoenix.Authz.ResourceScope
  alias KeystonePhoenix.Identity
  alias KeystonePhoenix.User

  def read(id, options) when is_list(options) do
    with {:ok, principal} <- Command.principal(options),
         subject = Principal.from_user(principal),
         :ok <- ResourceScope.authorize(subject, :profile, %{target_id: id}) do
      read_principal(subject)
    end
  end

  def read(_id, _options), do: {:error, :authorization_required}

  # A validated human LiveView session may always read its own account, including roleless users.
  # Derive the target from the trusted server principal, never from event parameters.
  def read_self(options) when is_list(options) do
    with {:ok, principal} <- Command.principal(options) do
      read_principal(Principal.from_user(principal))
    end
  end

  def read_self(_options), do: {:error, :authorization_required}

  defp read_principal(principal) do
    user_id = Principal.scope_subject_id(principal)

    cond do
      not Identity.canonical?(user_id) ->
        {:error, :authorization_required}

      Principal.api_key?(principal) ->
        {:error, :permission_denied}

      not Principal.roles_available?(principal) ->
        {:error, :authorization_unavailable}

      true ->
        QueryScope.read(fn ->
          with {:ok, user} <- User.get_user(user_id),
               {:ok, profile} <- User.Presentation.scoped_detail(user, principal) do
            {:ok,
             %{
               "user" => profile,
               "roleName" => profile["roleName"] || "",
               "postName" => profile["postName"] || ""
             }}
          end
        end)
    end
  end
end
