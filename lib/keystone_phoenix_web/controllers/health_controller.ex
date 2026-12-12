defmodule KeystonePhoenixWeb.HealthController do
  use KeystonePhoenixWeb, :controller

  alias KeystonePhoenix.Health
  alias KeystonePhoenixWeb.ApiResponse

  @doc """
  Returns the same lightweight liveness response as Keystone's Java service.
  """
  def show(conn, _params) do
    json(conn, ApiResponse.ok("is alive"))
  end

  @doc "按需检查包括 PostgreSQL 在内的全部生产依赖。"
  def ready(conn, _params), do: respond_readiness(conn, Health.readiness())

  @doc "检查本地依赖，不为例行 Fly 探针唤醒数据库。"
  def local(conn, _params), do: respond_readiness(conn, Health.local_readiness())

  defp respond_readiness(conn, readiness) do
    if readiness["status"] == "READY" do
      json(conn, ApiResponse.ok(readiness))
    else
      conn
      |> put_status(:service_unavailable)
      |> json(ApiResponse.error(:service_unavailable, "服务依赖尚未就绪", readiness))
    end
  end
end
