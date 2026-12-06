defmodule KeystonePhoenixWeb.OperationAuditWorkbook do
  @moduledoc "为 HTTP 和 LiveView 导出同一组操作审计字段。"

  @headers [
    "ID",
    "业务类型",
    "请求方法",
    "资源",
    "请求路径",
    "操作代码",
    "操作人类型",
    "操作人 ID",
    "用户名",
    "IP 地址",
    "IP 地点",
    "部门 ID",
    "部门",
    "审计上下文",
    "操作结果",
    "状态",
    "操作时间",
    "资源 ID",
    "来源"
  ]

  def headers, do: @headers

  @doc "只导出经过筛选的新审计元数据。早期请求正文和内部堆栈留在数据库中。"
  def row(row) do
    [
      row["operationId"],
      row["businessTypeStr"],
      row["requestMethod"],
      row["requestModule"],
      row["requestUrl"],
      row["calledMethod"],
      row["operatorTypeStr"],
      row["userId"],
      row["username"],
      row["operatorIp"],
      row["operatorLocation"],
      row["deptId"],
      row["deptName"],
      encode_metadata(row["auditMetadata"]),
      row["detail"],
      row["statusStr"],
      row["operationTime"],
      row["resourceId"],
      row["auditSource"]
    ]
  end

  defp encode_metadata(nil), do: nil
  defp encode_metadata(metadata), do: Jason.encode!(metadata)
end
