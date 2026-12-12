defmodule KeystonePhoenixWeb.Live.AdminPages.AccountReload do
  @moduledoc "账号写入后关联角色列表的结果型重新读取。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure
  alias KeystonePhoenixWeb.Live.AdminReadSupport

  @doc "重新读取角色目录；授权失败清理缓存，读取失败阻止使用旧目录编辑角色。"
  def after_user_write(socket, success) do
    case AdminReadSupport.roles(socket) do
      {:ok, rows} ->
        assign(socket, role_rows: rows, role_feedback: success, role_directory_feedback: nil)

      {:error, reason} ->
        socket =
          ReadFailure.handle(
            socket,
            :role_rows,
            :role_feedback,
            reason,
            "角色目录读取失败，请重试"
          )

        assign(socket, role_directory_feedback: socket.assigns.role_feedback)
    end
  end
end
