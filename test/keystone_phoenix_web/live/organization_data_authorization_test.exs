defmodule KeystonePhoenixWeb.Live.OrganizationDataAuthorizationTest do
  use ExUnit.Case, async: true

  alias KeystonePhoenix.Authz.Principal
  alias KeystonePhoenixWeb.Live.AdminPages.OrganizationData
  alias KeystonePhoenixWeb.Live.AdminSupport

  test "organization data loaders never fall back to unscoped reads" do
    assert {:error, :authorization_required} = OrganizationData.load_depts_result(nil)
    assert {:error, :authorization_required} = OrganizationData.load_roles_result([])
    assert {:error, :authorization_required} = OrganizationData.load_roles_page_result([], %{})
    assert {:error, :authorization_required} = OrganizationData.load_menus_result([])

    assert OrganizationData.load_depts(nil) == []
    assert OrganizationData.load_roles([]) == []
    assert OrganizationData.load_menus([]) == []
  end

  test "dashboard and dictionary loaders fail closed without a principal" do
    assert AdminSupport.load_dashboard_for_permissions(nil, ["user:read"]) ==
             AdminSupport.empty_dashboard()

    assert AdminSupport.load_dictionary("system_status", []) == %{
             types: [],
             selected: "",
             data: []
           }

    assert AdminSupport.load_dict_data("system_status", []) == []
  end

  test "a permission snapshot without a canonical subject is rejected" do
    options = [
      authorization: %{
        principal: %{permissions: ["role:read", "menu:read"], data_scope: "ALL"}
      }
    ]

    assert {:error, :authorization_required} = OrganizationData.load_roles_result(options)
    assert {:error, :authorization_required} = OrganizationData.load_menus_result(options)

    assert AdminSupport.load_posts(options) == []

    assert AdminSupport.load_users_for_user(%{permissions: ["user:read"], data_scope: "ALL"}) ==
             []

    assert AdminSupport.load_depts_for_user(%{
             permissions: ["department:read"],
             data_scope: "ALL"
           }) == []
  end

  test "department loader requires the department read permission" do
    # This case has no SQL Sandbox checkout. A completed role lookup isolates
    # the permission denial; an unresolved raw actor must retain storage failure.
    id = "00000000-0000-7000-8000-000000000001"

    assert {:error, :permission_denied} =
             OrganizationData.load_depts_result(%Principal{
               subject_id: id,
               scope_subject_id: id,
               role_lookup: :ok,
               permissions: [],
               data_scope: "ALL"
             })

    assert {:error, :authorization_unavailable} =
             OrganizationData.load_depts_result(%{
               user_id: id,
               permissions: [],
               data_scope: "ALL"
             })
  end
end
