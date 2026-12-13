defmodule KeystonePhoenixWeb.AuthenticateAuthorizationDecisionTest do
  use ExUnit.Case, async: true

  import Plug.Conn

  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenix.Identity
  alias KeystonePhoenixWeb.Plugs.Authenticate

  test "unavailable membership halts authorization without admitting the subject" do
    subject = %Principal{
      credential_type: "API_KEY",
      subject_id: Identity.v7(),
      scope_subject_id: Identity.v7(),
      roles: [Identity.v7()],
      role_lookup: {:error, :authorization_unavailable},
      permissions: ["user:read", "permission:manage"]
    }

    for opts <- [
          [permissions: %{list: "user:read"}],
          [permissions: %{list: ["user:read", "role:read"]}],
          [data_scope: %{list: {:user, "id"}}]
        ] do
      response = Authenticate.call(connection(subject), opts)
      assert_error(response, 503, "authorization_unavailable")
    end
  end

  test "a failed policy lookup is not converted into a definite permission denial" do
    # No SQL Sandbox checkout. A resolved role with a unique ID cannot have a warm
    # policy decision; its permission query reports connection ownership failure.
    subject = %Principal{
      credential_type: "API_KEY",
      subject_id: Identity.v7(),
      scope_subject_id: Identity.v7(),
      roles: [Identity.v7()]
    }

    response =
      Authenticate.call(connection(subject),
        permissions: %{list: ["user:read", "role:read"]}
      )

    assert_error(response, 503, "authorization_unavailable")
  end

  test "explicit permission alternatives retain their any-of semantics" do
    subject = %Principal{
      credential_type: "API_KEY",
      subject_id: Identity.v7(),
      scope_subject_id: Identity.v7(),
      permissions: ["user:read"]
    }

    response =
      Authenticate.call(connection(subject),
        permissions: %{list: ["role:read", "user:read"]}
      )

    refute response.halted
    assert response.assigns.current_user == subject

    for permissions <- [
          %{list: ["role:read", "role:update"]},
          %{list: []},
          %{other: "user:read"}
        ] do
      response = Authenticate.call(connection(subject), permissions: permissions)
      assert_error(response, 403, "permission_denied")
    end

    assert_error(Authenticate.call(connection(subject), admin: true), 403, "permission_denied")
  end

  test "a known allow still satisfies any-of authorization when another policy is unavailable" do
    role_id = Identity.v7()

    assert :allow =
             KeystonePhoenix.Authz.PolicyCache.decision(role_id, "user:read", fn -> :allow end)

    subject = %Principal{
      credential_type: "API_KEY",
      subject_id: Identity.v7(),
      scope_subject_id: Identity.v7(),
      roles: [role_id]
    }

    response =
      Authenticate.call(connection(subject),
        permissions: %{list: ["role:read", "user:read"]}
      )

    refute response.halted
    assert response.assigns.current_user == subject
  end

  test "authentication-only routes do not require a successful role query" do
    subject = %Principal{
      credential_type: "API_KEY",
      subject_id: Identity.v7(),
      scope_subject_id: Identity.v7(),
      role_lookup: {:error, :authorization_unavailable}
    }

    response = Authenticate.call(connection(subject), [])
    refute response.halted
    assert response.assigns.current_user == subject
  end

  defp connection(subject) do
    Plug.Test.conn(:get, "/api/v1/users")
    |> put_private(:phoenix_action, :list)
    |> assign(:api_key_principal, subject)
  end

  defp assert_error(response, status, code) do
    assert response.halted
    assert response.status == status
    assert get_in(Jason.decode!(response.resp_body), ["error", "code"]) == code
    refute Map.has_key?(response.assigns, :current_user)
  end
end
