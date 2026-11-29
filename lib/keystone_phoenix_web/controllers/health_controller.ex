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

  @doc "检查生产依赖是否可用，供 Fly HTTP readiness check 使用。"
  def ready(conn, _params) do
    readiness = Health.readiness()

    if readiness["status"] == "READY" do
      json(conn, ApiResponse.ok(readiness))
    else
      conn
      |> put_status(:service_unavailable)
      |> json(ApiResponse.error(:service_unavailable, "服务依赖尚未就绪", readiness))
    end
  end
end
