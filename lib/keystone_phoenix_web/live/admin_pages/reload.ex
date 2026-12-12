defmodule KeystonePhoenixWeb.Live.AdminPages.Reload do
  @moduledoc "管理页面刷新和写入后重新读取的统一结果处理。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure

  @doc "刷新列表；授权失败清空缓存，临时读取失败保留旧列表。"
  def refresh(socket, loader, rows_key, feedback_key, message, extra \\ []) do
    case loader.(socket) do
      {:ok, rows} ->
        assign(socket, Keyword.merge(extra, [{rows_key, rows}, {feedback_key, nil}]))

      {:error, reason} ->
        ReadFailure.handle(socket, rows_key, feedback_key, reason, message, extra)
    end
  end

  @doc "写入后重新读取列表；授权失败清空缓存，保留其他读取失败的反馈。"
  def after_success(socket, loader, rows_key, feedback_key, success, message, extra \\ []) do
    case loader.(socket) do
      {:ok, rows} ->
        assign(socket, Keyword.merge(extra, [{rows_key, rows}, {feedback_key, success}]))

      {:error, reason} ->
        ReadFailure.handle(socket, rows_key, feedback_key, reason, message, extra)
    end
  end
end
