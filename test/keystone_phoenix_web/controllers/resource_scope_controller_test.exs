defmodule KeystonePhoenixWeb.ResourceScopeControllerTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  alias KeystonePhoenix.Auth
  alias KeystonePhoenix.Authz.{PolicyCache, SysPermission, SysRolePermission}
  alias KeystonePhoenix.Identity
  alias KeystonePhoenix.Repo
  alias KeystonePhoenix.Role.SysRole
  alias KeystonePhoenix.User.SysUser

  @tag :integration
  test "global resource entries require ALL or TENANT", %{conn: conn} do
    role = insert_role("DEPARTMENT")
    link_permission(role.role_id, "role:read")
    user = insert_user(role.role_id)
    {:ok, tokens} = Auth.login_plaintext(user.username, "Strong!123")

    response = get(authorized(conn, tokens.token), "/api/v1/roles")

    assert get_in(json_response(response, 403), ["error", "code"]) == "data_scope_denied"

    Repo.update!(Ecto.Changeset.change(role, data_scope: "TENANT"))
    {:ok, refreshed} = Auth.login_plaintext(user.username, "Strong!123", true)

    response = get(authorized(build_conn(), refreshed.token), "/api/v1/roles")
    assert response.status == 200
    assert json_response(response, 200)["success"] == true
  end

  @tag :integration
  test "role list supports the shared Native page response", %{conn: conn} do
    {token, _ids} = authenticated_scope_user("TENANT")

    response =
      get(
        authorized(conn, token),
        "/api/v1/roles",
        %{"page" => "1", "size" => "1", "keyword" => "role"}
      )

    assert %{
             "success" => true,
             "data" => %{
               "items" => items,
               "page" => 1,
               "size" => 1,
               "total" => total
             }
           } = json_response(response, 200)

    assert is_list(items)
    assert is_integer(total)
  end

  @tag :integration
  test "non-global scopes reject read, detail, write and delete resource entrances" do
    {token, ids} = authenticated_scope_user("DEPARTMENT")

    for {label, method, path, params} <- operation_cases(ids) do
      response = request(authorized(build_conn(), token), method, path, params)

      assert response.status == 403, "#{label} returned #{response.status}"
      assert json_response(response, 403)["error"]["code"] == "data_scope_denied", label
    end
  end

  @tag :integration
  test "tenant scope passes every non-user resource gate" do
    {token, ids} = authenticated_scope_user("TENANT")

    for {label, path, params} <- list_cases(ids) do
      response = get(authorized(build_conn(), token), path, params)

      refute data_scope_denied?(response), "#{label} was rejected by the resource scope gate"
    end
  end

  @tag :integration
  test "owner-scoped file upload uses the authenticated user namespace" do
    directory =
      Path.join(System.tmp_dir!(), "keystone-http-upload-#{System.unique_integer([:positive])}")

    old_directory = Application.get_env(:keystone_phoenix, :file_base_dir)
    Application.put_env(:keystone_phoenix, :file_base_dir, directory)

    on_exit(fn ->
      if old_directory,
        do: Application.put_env(:keystone_phoenix, :file_base_dir, old_directory),
        else: Application.delete_env(:keystone_phoenix, :file_base_dir)

      File.rm_rf!(directory)
    end)

    {token, ids} = authenticated_scope_user("TENANT")

    source =
      Path.join(
        System.tmp_dir!(),
        "keystone-http-upload-#{System.unique_integer([:positive])}.txt"
      )

    File.write!(source, "http upload")
    on_exit(fn -> File.rm(source) end)

    upload = %Plug.Upload{path: source, filename: "http.txt", content_type: "text/plain"}
    response = post(authorized(build_conn(), token), "/api/v1/file/upload", %{"file" => upload})

    assert %{"data" => %{"newFileName" => filename, "url" => url}} = json_response(response, 200)
    assert url == "/profile/upload/#{ids.user_id}/#{filename}"
    assert File.exists?(Path.join([directory, "upload", ids.user_id, filename]))
  end

  @tag :integration
  test "owner-scoped multipart batch upload stores every file in the owner namespace" do
    directory =
      Path.join(
        System.tmp_dir!(),
        "keystone-http-batch-upload-#{System.unique_integer([:positive])}"
      )

    old_directory = Application.get_env(:keystone_phoenix, :file_base_dir)
    Application.put_env(:keystone_phoenix, :file_base_dir, directory)

    on_exit(fn ->
      if old_directory,
        do: Application.put_env(:keystone_phoenix, :file_base_dir, old_directory),
        else: Application.delete_env(:keystone_phoenix, :file_base_dir)

      File.rm_rf!(directory)
    end)

    {token, ids} = authenticated_scope_user("TENANT")

    sources =
      Enum.map([{"first.txt", "first file"}, {"second.pdf", "second file"}], fn {filename, body} ->
        path = Path.join(System.tmp_dir!(), "keystone-http-#{System.unique_integer([:positive])}")
        File.write!(path, body)
        on_exit(fn -> File.rm(path) end)
        %Plug.Upload{path: path, filename: filename, content_type: "application/octet-stream"}
      end)

    response =
      post(authorized(build_conn(), token), "/api/v1/file/uploads", %{"files" => sources})

    assert %{"data" => stored} = json_response(response, 200)
    assert length(stored) == 2

    Enum.each(stored, fn %{"url" => url, "newFileName" => filename} ->
      assert String.starts_with?(url, "/profile/upload/#{ids.user_id}/")
      assert File.exists?(Path.join([directory, "upload", ids.user_id, filename]))
    end)
  end

  @tag :integration
  test "owner-scoped profile download only serves the authenticated owner" do
    directory =
      Path.join(
        System.tmp_dir!(),
        "keystone-http-profile-download-#{System.unique_integer([:positive])}"
      )

    old_directory = Application.get_env(:keystone_phoenix, :file_base_dir)
    Application.put_env(:keystone_phoenix, :file_base_dir, directory)

    on_exit(fn ->
      if old_directory,
        do: Application.put_env(:keystone_phoenix, :file_base_dir, old_directory),
        else: Application.delete_env(:keystone_phoenix, :file_base_dir)

      File.rm_rf!(directory)
    end)

    {owner_token, owner_ids} = authenticated_scope_user("OWNER")
    {other_token, _other_ids} = authenticated_scope_user("OWNER")
    relative_path = "upload/#{owner_ids.user_id}/owner.txt"
    absolute_path = Path.join(directory, relative_path)
    File.mkdir_p!(Path.dirname(absolute_path))
    File.write!(absolute_path, "owner profile file")
    url = "/profile/#{relative_path}"

    owner_response = get(authorized(build_conn(), owner_token), url)
    assert owner_response.status == 200
    assert owner_response.resp_body == "owner profile file"
    assert get_resp_header(owner_response, "cache-control") == ["private, no-store"]

    other_response = get(authorized(build_conn(), other_token), url)
    assert other_response.status == 403
  end

  @tag :integration
  test "owner job and notice HTTP commands filter and roll back mixed deletes" do
    {owner_token, _owner_ids} = authenticated_scope_user("OWNER")
    {other_token, _other_ids} = authenticated_scope_user("OWNER")
    job_name = "owner_http_job_#{System.unique_integer([:positive])}"
    notice_title = "owner_http_notice_#{System.unique_integer([:positive])}"

    assert json_response(
             post(authorized(build_conn(), owner_token), "/api/v1/jobs", %{
               "jobName" => job_name,
               "jobGroup" => "owner-http",
               "invokeTarget" => "demoJobTask.printHeartbeat()",
               "cronExpression" => "*/5 * * * * *",
               "concurrent" => 0,
               "status" => 0
             }),
             201
           )["success"]

    assert json_response(
             post(authorized(build_conn(), other_token), "/api/v1/jobs", %{
               "jobName" => job_name <> "_other",
               "jobGroup" => "owner-http",
               "invokeTarget" => "demoJobTask.printHeartbeat()",
               "cronExpression" => "*/5 * * * * *",
               "concurrent" => 0,
               "status" => 0
             }),
             201
           )["success"]

    assert json_response(
             post(authorized(build_conn(), owner_token), "/api/v1/notices", %{
               "noticeTitle" => notice_title,
               "noticeType" => 1,
               "noticeContent" => "owner http notice",
               "status" => 1
             }),
             201
           )["success"]

    assert json_response(
             post(authorized(build_conn(), other_token), "/api/v1/notices", %{
               "noticeTitle" => notice_title <> "_other",
               "noticeType" => 1,
               "noticeContent" => "other owner http notice",
               "status" => 1
             }),
             201
           )["success"]

    owner_job_id = owner_id(owner_token, "/api/v1/jobs", %{"jobName" => job_name}, "id")

    other_job_id =
      owner_id(other_token, "/api/v1/jobs", %{"jobName" => job_name <> "_other"}, "id")

    owner_notice_id = owner_notice_id(owner_token, %{"title" => notice_title})

    other_notice_id = owner_notice_id(other_token, %{"title" => notice_title <> "_other"})

    assert %{"success" => true, "data" => [%{"id" => ^owner_job_id}]} =
             json_response(
               get(authorized(build_conn(), owner_token), "/api/v1/jobs", %{
                 "jobName" => "owner_http_job"
               }),
               200
             )

    assert %{
             "success" => true,
             "data" => [%{"id" => ^owner_notice_id}]
           } =
             json_response(
               get(authorized(build_conn(), owner_token), "/api/v1/notices/manage", %{
                 "title" => "owner_http_notice"
               }),
               200
             )

    assert json_response(
             get(authorized(build_conn(), owner_token), "/api/v1/jobs/#{other_job_id}"),
             404
           )["error"]["code"] == "resource_not_found"

    assert json_response(
             delete(authorized(build_conn(), owner_token), "/api/v1/notices/#{other_notice_id}"),
             404
           )["error"]["code"] == "resource_not_found"

    assert json_response(
             delete(
               authorized(build_conn(), owner_token),
               "/api/v1/jobs?jobIds=#{owner_job_id},#{other_job_id}",
               %{}
             ),
             404
           )["error"]["code"] == "resource_not_found"

    assert json_response(
             delete(
               authorized(build_conn(), owner_token),
               "/api/v1/notices?notice_ids=#{owner_notice_id},#{other_notice_id}",
               %{}
             ),
             404
           )["error"]["code"] == "resource_not_found"

    assert get(authorized(build_conn(), owner_token), "/api/v1/jobs/#{owner_job_id}").status ==
             200

    assert get(authorized(build_conn(), owner_token), "/api/v1/notices/manage").status == 200
  end

  @tag :integration
  test "owner task log HTTP queries only return logs for owned tasks" do
    {owner_token, _owner_ids} = authenticated_scope_user("OWNER")
    {other_token, _other_ids} = authenticated_scope_user("OWNER")

    owner_job_id = create_http_job(owner_token, "owner_log_job")
    other_job_id = create_http_job(other_token, "other_log_job")

    assert json_response(
             post(
               authorized(build_conn(), owner_token),
               "/api/v1/jobs/#{owner_job_id}/trigger",
               %{}
             ),
             200
           )["success"]

    assert json_response(
             post(
               authorized(build_conn(), other_token),
               "/api/v1/jobs/#{other_job_id}/trigger",
               %{}
             ),
             200
           )["success"]

    logs_response =
      json_response(
        get(authorized(build_conn(), owner_token), "/api/v1/jobs/logs", %{}),
        200
      )

    assert %{
             "success" => true,
             "data" => %{"items" => [%{"jobId" => ^owner_job_id}], "total" => 1}
           } =
             logs_response

    refute Map.has_key?(logs_response["data"], "rows")

    empty_logs_response =
      json_response(
        get(authorized(build_conn(), owner_token), "/api/v1/jobs/logs", %{
          "jobId" => other_job_id
        }),
        200
      )

    assert %{"success" => true, "data" => %{"items" => [], "total" => 0}} = empty_logs_response

    refute Map.has_key?(empty_logs_response["data"], "rows")
  end

  @tag :integration
  test "export endpoints enforce scope and render an authorized workbook" do
    export_cases = export_cases()
    {department_token, _ids} = authenticated_scope_user("DEPARTMENT")

    for {label, method, path, _filename} <- export_cases do
      response = request(file_authorized(build_conn(), department_token), method, path, %{})

      assert response.status == 403, "#{label} returned #{response.status}"
      assert json_response(response, 403)["error"]["code"] == "data_scope_denied", label
    end

    {tenant_token, _ids} = authenticated_scope_user("TENANT")

    for {label, method, path, filename} <- export_cases do
      response = request(file_authorized(build_conn(), tenant_token), method, path, %{})

      assert response.status == 200, "#{label} returned #{response.status}"

      assert [content_type] = get_resp_header(response, "content-type")

      assert String.starts_with?(
               content_type,
               "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
             )

      assert byte_size(response.resp_body) > 100, label

      # 导出响应必须是真实可读取的 Open XML 工作簿，并使用 `.xlsx` 文件名。
      assert [content_disposition] = get_resp_header(response, "content-disposition")
      assert content_disposition == ~s(attachment; filename="#{filename}")

      assert {:ok, entries} = :zip.unzip(response.resp_body, [:memory])
      entry_names = Enum.map(entries, fn {name, _content} -> to_string(name) end)
      assert "[Content_Types].xml" in entry_names
      assert "xl/workbook.xml" in entry_names
    end
  end

  defp authorized(conn, token), do: put_req_header(conn, "authorization", "Bearer #{token}")

  defp file_authorized(conn, token) do
    conn
    |> authorized(token)
    |> put_req_header(
      "accept",
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    )
  end

  defp authenticated_scope_user(data_scope) do
    permissions = resource_permissions()
    role = insert_role(data_scope)
    Enum.each(permissions, &link_permission(role.role_id, &1))
    user = insert_user(role.role_id)
    token = step_up_token(user)

    ids = %{
      uuid: Identity.v7(),
      file_name: "missing-scope-#{System.unique_integer([:positive])}.txt",
      user_id: user.user_id
    }

    {token, ids}
  end

  defp resource_permissions do
    ~w(
      role:read role:export
      post:read post:export post:create post:update post:delete
      menu:read menu:create menu:update menu:delete
      config:read config:create config:update config:refresh
      dictionary:read dictionary:create dictionary:update dictionary:delete dictionary:refresh
      login-log:read login-log:export
      operation-log:read operation-log:export
      cache:refresh server:read online-session:read online-session:revoke
      job:read job:create job:update job:update-status job:run job:delete
      notice:read notice:create notice:update notice:delete
      file:read file:write
    )
  end

  defp operation_cases(%{uuid: uuid, file_name: file_name}) do
    [
      {"role export", :get, "/api/v1/roles/export", %{}},
      {"post list", :get, "/api/v1/posts", %{}},
      {"post write", :post, "/api/v1/posts", %{}},
      {"post delete", :delete, "/api/v1/posts/#{uuid}", %{}},
      {"menu list", :get, "/api/v1/menus", %{}},
      {"menu write", :post, "/api/v1/menus", %{}},
      {"menu delete", :delete, "/api/v1/menus/#{uuid}", %{}},
      {"config list", :get, "/api/v1/configs", %{}},
      {"config detail", :get, "/api/v1/configs/#{uuid}", %{}},
      {"config write", :post, "/api/v1/configs", %{}},
      {"config update", :put, "/api/v1/configs/#{uuid}", %{}},
      {"dictionary list", :get, "/api/v1/dictionaries", %{}},
      {"dictionary write", :post, "/api/v1/dictionaries", %{}},
      {"dictionary delete", :delete, "/api/v1/dictionaries/types/#{uuid}", %{}},
      {"audit list", :get, "/api/v1/login-logs", %{}},
      {"audit detail", :get, "/api/v1/operation-logs", %{}},
      {"session list", :get, "/api/v1/monitor/onlineUsers", %{}},
      {"session detail", :get, "/api/v1/monitor/serverInfo", %{}},
      {"session write", :get, "/api/v1/monitor/cacheInfo", %{}},
      {"session delete", :delete, "/api/v1/monitor/onlineUser/#{uuid}", %{}},
      {"job list", :get, "/api/v1/jobs", %{}},
      {"job detail", :get, "/api/v1/jobs/#{uuid}", %{}},
      {"job write", :post, "/api/v1/jobs", %{}},
      {"job delete", :delete, "/api/v1/jobs?jobIds=#{uuid}", %{}},
      {"notice list", :get, "/api/v1/notices/manage", %{}},
      {"notice write", :post, "/api/v1/notices", %{}},
      {"notice delete", :delete, "/api/v1/notices?notice_ids=#{uuid}", %{}},
      {"file detail", :get, "/api/v1/file/download?fileName=#{file_name}", %{}},
      {"file write", :post, "/api/v1/file/upload", %{}},
      {"file batch write", :post, "/api/v1/file/uploads", %{}}
    ]
  end

  defp export_cases do
    [
      {"post export", :get, "/api/v1/posts/export", "posts.xlsx"},
      {"role export", :get, "/api/v1/roles/export", "roles.xlsx"},
      {"login log export", :get, "/api/v1/login-logs/export", "login-logs.xlsx"},
      {"operation log export", :get, "/api/v1/operation-logs/export", "operation-logs.xlsx"}
    ]
  end

  defp owner_id(token, path, params, field) do
    response = get(authorized(build_conn(), token), path, params)

    assert %{"data" => [%{^field => id}]} =
             json_response(response, 200)

    id
  end

  defp owner_notice_id(token, params) do
    response = get(authorized(build_conn(), token), "/api/v1/notices/manage", params)

    assert %{"data" => [%{"id" => id}]} = json_response(response, 200)
    id
  end

  defp create_http_job(token, name_prefix) do
    name = "#{name_prefix}_#{System.unique_integer([:positive])}"

    assert json_response(
             post(authorized(build_conn(), token), "/api/v1/jobs", %{
               "jobName" => name,
               "jobGroup" => "owner-log-http",
               "invokeTarget" => "demoJobTask.printHeartbeat()",
               "cronExpression" => "*/5 * * * * *",
               "concurrent" => 0,
               "status" => 1
             }),
             201
           )["success"]

    owner_id(token, "/api/v1/jobs", %{"jobName" => name}, "id")
  end

  defp list_cases(%{file_name: file_name}) do
    [
      {"post", "/api/v1/posts", %{}},
      {"menu", "/api/v1/menus", %{}},
      {"config", "/api/v1/configs", %{}},
      {"dictionary", "/api/v1/dictionaries", %{}},
      {"audit", "/api/v1/login-logs", %{}},
      {"session", "/api/v1/monitor/onlineUsers", %{}},
      {"job", "/api/v1/jobs", %{}},
      {"notice", "/api/v1/notices/manage", %{}},
      {"file", "/api/v1/file/download?fileName=#{file_name}", %{}}
    ]
  end

  defp request(conn, :get, path, params), do: get(conn, path, params)
  defp request(conn, :post, path, params), do: post(conn, path, params)
  defp request(conn, :put, path, params), do: put(conn, path, params)
  defp request(conn, :delete, path, params), do: delete(conn, path, params)

  defp data_scope_denied?(%Plug.Conn{status: 403} = conn),
    do: json_response(conn, 403)["error"]["code"] == "data_scope_denied"

  defp data_scope_denied?(_conn), do: false

  defp insert_role(data_scope) do
    %SysRole{}
    |> SysRole.changeset(%{
      role_name: "资源范围测试",
      role_key: "resource_scope_#{System.unique_integer([:positive])}",
      role_sort: 1,
      data_scope: data_scope,
      status: 1
    })
    |> Repo.insert!()
  end

  defp link_permission(role_id, permission) do
    entry = Repo.get_by!(SysPermission, permission: permission)

    Repo.insert!(%SysRolePermission{role_id: role_id, permission_id: entry.permission_id})
    PolicyCache.invalidate()
  end

  defp insert_user(role_id) do
    %SysUser{}
    |> SysUser.create_changeset(%{
      user_id: Identity.v7(),
      role_id: role_id,
      username: "resource_scope_#{System.unique_integer([:positive])}",
      password: "Strong!123",
      status: 1
    })
    |> Repo.insert!()
  end
end
