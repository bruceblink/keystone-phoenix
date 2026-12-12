defmodule KeystonePhoenixWeb.Live.AdminDictionaryReadFailureTest do
  use KeystonePhoenix.DataCase, async: false

  import KeystonePhoenixWeb.LiveAuthenticationTestSupport, only: [create_scoped_user: 0]

  alias KeystonePhoenix.Dictionary.{DictData, DictType}
  alias KeystonePhoenix.Repo
  alias KeystonePhoenixWeb.Live.AdminEvents.Audit
  alias KeystonePhoenixWeb.Live.AdminEvents.System
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.Forms
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure

  test "dictionary read events clear both cached lists on permission or scope denial" do
    {actor, role} = create_scoped_user()
    {type, data} = dictionary_fixture()
    socket = cached_socket(actor, type, data, [])

    for {module, event, params} <- read_events(type) do
      assert {:noreply, rejected} = module.handle_event(event, params, socket)
      assert_cleared(rejected, socket, "permission_denied")
    end

    Repo.update!(Ecto.Changeset.change(role, data_scope: "DEPARTMENT"))
    scoped = Phoenix.Component.assign(socket, permissions: ["dictionary:read"])

    for {module, event, params} <- read_events(type) do
      assert {:noreply, rejected} = module.handle_event(event, params, scoped)
      assert_cleared(rejected, scoped, "data_scope_denied")
    end
  end

  test "dictionary detail read denial invalidates both lists and edit forms" do
    {actor, _role} = create_scoped_user()
    {type, data} = dictionary_fixture()
    socket = cached_socket(actor, type, data, ["dictionary:update"])

    for {event, params} <- [
          {"edit-dict-type", %{"dict-id" => type.dict_id}},
          {"edit-dict-data", %{"dict-code" => data.dict_code}}
        ] do
      assert {:noreply, rejected} = System.handle_event(event, params, socket)
      assert_cleared(rejected, socket, "permission_denied")
    end
  end

  test "authorized retry reloads both lists after denial" do
    {actor, _role} = create_scoped_user()
    {type, data} = dictionary_fixture()
    socket = cached_socket(actor, type, data, [])

    assert {:noreply, rejected} = System.handle_event("refresh-dicts", %{}, socket)
    assert_cleared(rejected, socket, "permission_denied")

    authorized = Phoenix.Component.assign(rejected, permissions: ["dictionary:read"])

    assert {:noreply, restored} =
             Audit.handle_event(
               "filter-dict-types",
               %{"dictTypeKeyword" => type.dict_type},
               authorized
             )

    assert restored.assigns.dict_feedback == nil
    assert restored.assigns.selected_dict_type == type.dict_type
    assert restored.assigns.dict_data_total == 1
    assert Enum.any?(restored.assigns.dict_type_rows, &(&1["dictId"] == type.dict_id))
    assert [%{"dictCode" => code}] = restored.assigns.dict_data_rows
    assert code == data.dict_code
    assert restored.assigns.page_nums["dict-data"] == 1
  end

  test "ordinary service read failure retains dictionary cache while authorization failure clears it" do
    {actor, _role} = create_scoped_user()
    {type, data} = dictionary_fixture()
    socket = cached_socket(actor, type, data, ["dictionary:read"])

    failed =
      ReadFailure.handle(socket, :dict_data_rows, :dict_feedback, :service_unavailable, "读取失败")

    assert failed.assigns.dict_type_rows == socket.assigns.dict_type_rows
    assert failed.assigns.dict_data_rows == socket.assigns.dict_data_rows
    assert failed.assigns.selected_dict_type == type.dict_type
    assert failed.assigns.page_nums == socket.assigns.page_nums

    rejected =
      ReadFailure.handle(
        socket,
        :dict_data_rows,
        :dict_feedback,
        :authorization_unavailable,
        "读取失败"
      )

    assert_cleared(rejected, socket, "service_unavailable")
  end

  defp read_events(type) do
    [
      {System, "refresh-dicts", %{}},
      {System, "select-dict-type", %{"dict-type" => type.dict_type}},
      {System, "filter-dict-data", %{"dictDataKeyword" => "fixture"}},
      {System, "paginate-dict-data", %{"page" => "2"}},
      {Audit, "filter-dict-types", %{"dictTypeKeyword" => type.dict_type}}
    ]
  end

  defp assert_cleared(rejected, original, code) do
    assert rejected.assigns.dict_type_rows == []
    assert rejected.assigns.dict_data_rows == []
    assert rejected.assigns.dict_data_total == 0
    assert rejected.assigns.selected_dict_type == ""
    assert rejected.assigns.dict_type_form == Forms.empty_dict_type_form()
    assert rejected.assigns.dict_data_form == Forms.empty_dict_data_form()
    assert rejected.assigns.active_modal == nil
    assert rejected.assigns.page_nums["dict-data"] == 1
    assert rejected.assigns.page_nums["configs"] == original.assigns.page_nums["configs"]
    assert rejected.assigns.config_rows == original.assigns.config_rows
    assert Feedback.code(rejected.assigns.dict_feedback) == code
  end

  defp dictionary_fixture do
    key = "dictionary.read.failure.#{Elixir.System.unique_integer([:positive])}"

    type =
      %DictType{}
      |> DictType.changeset(%{dict_name: "回归字典", dict_type: key, status: 1})
      |> Repo.insert!()

    data =
      %DictData{}
      |> DictData.changeset(%{
        dict_type: key,
        dict_label: "fixture",
        dict_value: "value",
        status: 1
      })
      |> Repo.insert!()

    {type, data}
  end

  defp cached_socket(actor, type, data, permissions) do
    %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        current_user: actor,
        permissions: permissions,
        active_modal: "dict-data",
        dict_type_rows: [%{"dictId" => type.dict_id, "dictType" => type.dict_type}],
        dict_data_rows: [%{"dictCode" => data.dict_code, "dictType" => type.dict_type}],
        dict_data_total: 4,
        selected_dict_type: type.dict_type,
        dict_type_form: %{"dictId" => type.dict_id},
        dict_data_form: %{"dictCode" => data.dict_code},
        dict_type_filter: %{"keyword" => ""},
        dict_data_filter: %{"keyword" => "fixture"},
        config_rows: [%{"configId" => "keep"}],
        page_nums: %{"dict-data" => 2, "configs" => 3},
        page_sizes: %{"dict-data" => 50}
      }
    }
  end
end
