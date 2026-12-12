defmodule KeystonePhoenixWeb.HealthControllerTest do
  use KeystonePhoenixWeb.ConnCase, async: false

  test "local readiness does not query PostgreSQL", %{conn: conn} do
    handler = {__MODULE__, make_ref()}

    :ok =
      :telemetry.attach(
        handler,
        [:keystone_phoenix, :repo, :query],
        &__MODULE__.observe_query/4,
        self()
      )

    on_exit(fn -> :telemetry.detach(handler) end)

    local = get(conn, "/api/v1/health/local")

    assert json_response(local, 200)["data"] == %{
             "status" => "READY",
             "cache" => "UP",
             "storage" => "UP"
           }

    refute_received :health_query

    assert response(get(conn, "/api/v1/health/ready"), 200)
    assert_received :health_query
  end

  def observe_query(_event, _measurements, _metadata, owner) do
    if self() == owner, do: send(owner, :health_query)
  end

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
