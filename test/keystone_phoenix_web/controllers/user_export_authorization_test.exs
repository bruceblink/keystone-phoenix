defmodule KeystonePhoenixWeb.UserExportAuthorizationTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport

  alias KeystonePhoenix.Excel
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.User
  alias KeystonePhoenixWeb.UserController

  test "shared workbook checks export permission without relying on an HTTP or LiveView caller" do
    {actor, _role} = create_scoped_user()

    manager = Map.put(actor, :permissions, ["permission:manage", "user:read"])

    assert {:error, :permission_denied} = User.list_users_for_export(%{}, manager)
    assert {:error, :permission_denied} = UserController.export_workbook(%{}, manager)
    assert {:error, :authorization_required} = UserController.export_workbook(%{}, nil)
  end

  test "export-only principal receives scoped rows and no out-of-scope audit actor names" do
    {actor, role} = create_scoped_user()
    Repo.update!(Ecto.Changeset.change(role, data_scope: "DEPARTMENT"))

    {_inside, outside} = insert_test_departments()
    {:ok, peer} = create_user(%{"dept_id" => actor.dept_id})
    {:ok, foreign} = create_user(%{"dept_id" => outside.dept_id})

    peer =
      Repo.update!(
        Ecto.Changeset.change(peer, creator_id: actor.user_id, updater_id: foreign.user_id)
      )

    principal = Map.put(actor, :permissions, ["user:export"])

    assert {:ok, page} = User.list_users_for_export(%{"pageSize" => 100}, principal)
    assert page.total == 2

    assert MapSet.new(Enum.map(page.rows, & &1["userId"])) ==
             MapSet.new([actor.user_id, peer.user_id])

    row = Enum.find(page.rows, &(&1["userId"] == peer.user_id))
    assert row["creatorName"] == actor.username
    assert row["updaterName"] == ""

    assert {:ok, binary} = UserController.export_workbook(%{}, principal)
    path = Path.join(System.tmp_dir!(), "#{unique("user_export_scope")}.xlsx")
    File.write!(path, binary)
    on_exit(fn -> File.rm(path) end)

    assert {:ok, [headers | rows]} = Excel.import_rows(path)
    assert MapSet.new(Enum.map(rows, &hd/1)) == MapSet.new([actor.user_id, peer.user_id])

    values = Enum.find(rows, &(hd(&1) == peer.user_id))
    exported = Map.new(Enum.zip(headers, values))
    assert exported["创建者"] == actor.username
    assert exported["修改者"] in [nil, ""]
    assert exported["修改者ID"] == foreign.user_id

    # Scoped list and detail use the same audit-name projection as export.
    reader = Map.put(actor, :permissions, ["user:read"])
    assert User.list_users(%{"userId" => peer.user_id}, reader).rows == [row]

    assert {:ok, record} = User.get_user(peer.user_id, reader)
    assert User.user_to_map_with_relations(record, reader)["updaterName"] == ""
  end
end
