defmodule KeystonePhoenixWeb.Live.AdminEvents.Profile do
  @moduledoc "已登录用户的个人资料 LiveView 事件。"

  import Phoenix.Component, only: [assign: 2]

  alias KeystonePhoenix.{Upload, User}
  alias KeystonePhoenixWeb.Live.AdminPages.Feedback
  alias KeystonePhoenixWeb.Live.AdminPages.ReadFailure
  alias KeystonePhoenixWeb.Live.AdminSupport, as: Support
  alias KeystonePhoenixWeb.Live.OperationAudit

  def change_form(params, socket) do
    if Support.authenticated_socket?(socket) do
      {:noreply, assign_profile_form(socket, normalize_profile_params(params), nil)}
    else
      {:noreply, socket}
    end
  end

  def handle_event(params, socket) do
    if Support.authenticated_socket?(socket) do
      user_id = socket.assigns.current_user["userId"]
      profile_params = normalize_profile_params(params)

      result = User.update_profile(user_id, profile_params, Support.authorization_options(socket))

      case OperationAudit.record(result, socket, {"profile", "update"}, user_id) do
        {:ok, _user} ->
          refresh_profile(socket, user_id)

        {:error, :display_name_required} ->
          {:noreply,
           assign_profile_form(
             socket,
             profile_params,
             Feedback.error(:profile_display_name_required, "展示名不能为空")
           )}

        error ->
          {:noreply, assign_profile_form(socket, profile_params, Support.form_error(error))}
      end
    else
      {:noreply, socket}
    end
  end

  @doc "保存新头像并更新用户资料。数据库更新失败时删除新文件。"
  def store_avatar(socket, upload, user_id, previous_avatar) do
    with {:ok, avatar_url} <- Upload.store_avatar(upload) do
      case User.update_avatar(user_id, avatar_url, Support.authorization_options(socket)) do
        {:ok, _user} ->
          if is_binary(previous_avatar) and previous_avatar != avatar_url,
            do: Upload.delete_avatar(previous_avatar)

          {:ok, avatar_url}

        {:error, _reason} = error ->
          Upload.delete_avatar(avatar_url)
          error
      end
    end
  end

  # 保存成功后使用服务端资料刷新表单和顶栏身份。
  defp refresh_profile(socket, user_id) do
    case User.profile(user_id, Support.authorization_options(socket)) do
      {:ok, profile} ->
        profile_user = profile["user"] || profile

        {:noreply,
         assign(socket,
           current_user: profile_user,
           profile_form: profile_user,
           profile_baseline_form: profile_user,
           profile_dirty: false,
           profile_feedback: "个人资料已保存"
         )}

      {:error, reason} ->
        socket =
          if ReadFailure.authorization_failure?(reason) do
            Support.profile_read_failure(socket, reason, "个人资料已保存，但授权读取失败，请重试")
          else
            assign(socket, profile_feedback: "个人资料已保存")
          end

        {:noreply, socket}
    end
  end

  # 将空性别选项映射为 Phoenix 数据模型使用的未知值 2。
  defp normalize_profile_params(params) when is_map(params) do
    case Map.get(params, "sex") do
      "" -> Map.put(params, "sex", "2")
      _ -> params
    end
  end

  # 变更事件在 socket 中保存草稿，并按服务端基线计算是否仍有未保存字段。
  defp assign_profile_form(socket, params, feedback) do
    profile_form = Map.merge(socket.assigns.profile_form, params)
    baseline = socket.assigns[:profile_baseline_form] || %{}

    assign(socket,
      profile_form: profile_form,
      profile_dirty: profile_values(profile_form) != profile_values(baseline),
      profile_feedback: feedback
    )
  end

  defp profile_values(profile) do
    %{
      "nickname" => profile["nickname"] || profile["displayName"] || "",
      "email" => profile["email"] || "",
      "phoneNumber" => profile["phoneNumber"] || "",
      "avatar" => profile["avatar"] || "",
      "sex" => to_string(profile["sex"] || "2")
    }
  end
end
