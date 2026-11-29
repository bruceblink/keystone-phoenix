defmodule KeystonePhoenixWeb.HealthControllerTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  @tag :integration
  test "readiness returns dependency state when the application is ready", %{conn: conn} do
    conn = get(conn, "/api/v1/health/ready")

    assert response(conn, 200)

    assert json_response(conn, 200)["data"] == %{
             "status" => "READY",
             "database" => "UP",
             "cache" => "UP",
             "storage" => "UP"
           }
  end
end
