defmodule KeystonePhoenixWeb.Live.AdminEvents.OrganizationRolePagination do
  @moduledoc "角色列表服务端分页的读取事件。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenixWeb.Live.AdminReadSupport
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure

  @doc "按当前筛选条件读取角色当前页，并写入总数量。"
  def refresh(socket, page, success \\ nil) do
    with {:ok, socket} <- refresh_directory(socket) do
      refresh_page(socket, page, success)
    else
      {:error, socket} -> socket
    end
  end

  # A rejected directory must be reloaded before cached-row selection can recover.
  defp refresh_directory(socket) do
    if is_nil(socket.assigns[:role_directory_feedback]) do
      {:ok, socket}
    else
      case AdminReadSupport.roles(socket) do
        {:ok, rows} ->
          {:ok, assign(socket, role_rows: rows, role_directory_feedback: nil)}

        {:error, reason} ->
          socket =
            ReadFailure.handle(
              socket,
              :role_rows,
              :role_feedback,
              reason,
              "角色目录读取失败，请重试"
            )

          {:error, assign(socket, role_directory_feedback: socket.assigns.role_feedback)}
      end
    end
  end

  defp refresh_page(socket, page, success) do
    filter = Map.get(socket.assigns, :role_filter, %{"keyword" => "", "status" => "all"})

    params =
      filter
      |> Map.put("pageNum", page)
      |> Map.put("pageSize", get_in(socket.assigns, [:page_sizes, "roles"]) || 20)

    case AdminReadSupport.roles_page(socket, params) do
      {:ok, result} ->
        assign(socket,
          role_page_rows: result.rows,
          role_total: result.total,
          page_nums: Map.put(socket.assigns.page_nums, "roles", page),
          selected_role_ids: [],
          role_feedback: success
        )

      {:error, reason} ->
        ReadFailure.handle(socket, :role_page_rows, :role_feedback, reason, "角色列表刷新失败，请重试")
    end
  end
end
