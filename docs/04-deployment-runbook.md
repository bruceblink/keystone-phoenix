# Keystone Phoenix 0.3.0 部署手册

本文用于验证 release image、初始化 PostgreSQL 和执行回滚前检查。生产 secret 只通过环境变量或 secret manager 注入，不写入仓库。

## Fly.io 低成本运行配置

当前生产应用运行在新加坡单节点。Machine 使用 `shared-cpu-1x`、512MB 内存和 512MB swap，上传目录挂载到 5GB 加密 Fly Volume `keystone_resources`。卷区域必须与 Machine 区域一致，当前区域为 `sin`。

按当前 Fly 价格，512MB 共享 CPU 机器约 $3.32/月，5GB 卷约 $0.75/月，基础资源预计约 $4.07/月。快照前 10GB/月免收快照存储费。自动挂起会减少实际计算费用，但任务调度器在机器挂起时不会运行。单卷只绑定一个 Machine，不提供跨节点复制。

部署后检查资源配置：

```bash
fly volumes list --app keystone-phoenix
fly machine list --app keystone-phoenix
curl --fail https://dash.likanug.top/api/v1/health/ready
```

`/api/v1/health/ready` 必须返回 `status=READY`，并显示 `database=UP`、`cache=UP` 和 `storage=UP`。Fly check 通过 `Host: dash.likanug.top` 访问该路径。卷重启持久化检查应在维护窗口执行，验证上传目录中的测试文件在 Machine 重启后仍存在，再删除测试文件。

## 构建和迁移

生产镜像由 GitHub Actions 的正式版本工作流构建并发布。不要在本机执行生产 Docker 构建。创建并推送 `vX.Y.Z` 标签后，先从 GHCR 拉取与标签对应的无 `v` 镜像：

```bash
docker pull ghcr.io/bruceblink/keystone-phoenix:0.3.0
```

默认从 Docker Hub 官方地址读取 Elixir 和 Debian 基础镜像，从 Hex 官方地址读取依赖，并在两个阶段从 Debian 官方软件源读取软件包。Hex 包继续按 `mix.lock` 校验，Debian 软件包继续验证软件源签名。

Excel 依赖使用已固定提交的兼容版本；`vendor/xlsxir` 只保留必要的编译 warning 修正。构建阶段使用 `mix compile --warnings-as-errors`，不会通过关闭全局 warning 检查来隐藏依赖问题。

GitHub Actions 默认使用 Docker Hub、Hex 和 Debian 官方源。只有 CI runner 的组织级配置明确要求国内镜像时，才在工作流参数中切换镜像源；本机不执行生产镜像构建。

准备生产环境文件，至少包含 `DATABASE_URL`、`SECRET_KEY_BASE`、`JWT_PRIVATE_KEY`、`PHX_HOST` 和 `FILE_BASE_DIR`。生产默认启用数据库 SSL；只有在可信本地网络测试时才显式设置 `DATABASE_SSL_ALLOW_INSECURE=true`。生产运行时默认要求 `PHX_FORCE_SSL=true`。如果通过反向代理传入 `x-forwarded-proto`，必须同时配置 `TRUSTED_PROXY_CIDRS`，应用只信任这些来源地址。直接使用 HTTPS 时不需要配置代理来源。如果必须在本地使用 HTTP，必须同时设置 `PHX_FORCE_SSL=false` 和 `PHX_ALLOW_INSECURE_HTTP=true`；这两个设置不能用于生产流量。`CORS_ALLOWED_ORIGINS` 使用逗号分隔的完整来源地址，生产来源必须使用 `https://`，留空表示不允许跨域读取。应用启动前会检查 `FILE_BASE_DIR` 可创建、可写和可删除，也会拒绝无效的 CORS 来源、代理 CIDR 和不安全的 HTTP 配置。PostgreSQL 已经可用后，先执行迁移：

```bash
docker run --rm \
  --env-file .env \
  --entrypoint /app/bin/migrate \
  keystone-phoenix:0.3.0
```

迁移脚本只执行尚未完成的 Ecto migration，重复执行是安全的。新数据库需要显式执行种子数据；生产环境不要直接使用开发种子密码。

## 启动和 smoke 检查

启动应用并暴露 4000 端口。生产环境必须提供 `JWT_PRIVATE_KEY`、`MFA_MASTER_KEY` 和至少 16 字节的
`MFA_RECOVERY_PEPPER`；MFA 密钥版本使用 `MFA_MASTER_KEY_VERSION` 管理：

```bash
docker run -d --name keystone-phoenix \
  --env-file .env \
  -p 4000:4000 \
  keystone-phoenix:0.3.0 start
```

依次检查存活、数据库就绪、LiveView 首页和安全响应头：

```bash
curl --fail http://127.0.0.1:4000/api/v1/health
curl --fail http://127.0.0.1:4000/
curl --fail --include http://127.0.0.1:4000/api/v1/health | grep -E 'x-content-type-options|x-frame-options|referrer-policy|content-security-policy'
```

容器健康检查和数据库恢复由部署平台执行；应用接口使用 `/api/v1/health` 验证存活。仓库中的 `scripts/release_smoke.sh` 会在重启后复核容器健康状态和文件持久化。

认证 smoke 流程应覆盖：获取 `/api/v1/auth/rsa-public-key`，使用 RSA 公钥登录，调用 `/api/v1/profile` 和 `/api/v1/menus`，刷新 `/api/v1/auth/refresh`，最后调用 `/api/v1/auth/logout`。还必须检查标准 `/api/.well-known/jwks.json` 返回唯一的 RSA JWK，并确认 `kid`、`alg`、`use`、`n` 和 `e` 字段有效。`scripts/release_smoke.sh` 会验证 MFA 管理入口对 API Key 和未认证请求的拒绝；完整 TOTP enrollment、恢复码一次性消费和 step-up 成功链路由集成测试和独立运行验收覆盖。

API Key smoke 流程应使用具有 `api-key:create`、`api-key:read`、`api-key:revoke`、`user:read` 和 `mfa:manage` 的 Bearer 用户调用 `/api/v1/api-keys`，确认创建响应只返回一次明文，列表不返回明文或摘要，使用 API Key 的业务用户查询成功，MFA、人类会话和 API Key 管理路径返回 `403 permission_denied`，撤销后认证失败。轮换行为由集成测试和独立运行验收覆盖。

资源范围 smoke 使用管理员的 `ALL` 范围验证一条允许的业务路径。管理员 smoke 不代表非管理员拒绝规则已经通过镜像链路验证；`data_scope_denied` 的 `SELF`、`DEPARTMENT`、`DEPARTMENT_AND_CHILDREN`、`CUSTOM` 和资源组合矩阵由集成测试和真实 HTTP 验收覆盖。

文件 smoke 流程应上传一个允许的头像和一个普通文本/PDF 文件，确认头像可以通过 `/profile/...` 内联返回，普通文件可以下载，并确认不存在路径穿越。

## PostgreSQL 备份和恢复

备份应在发布前和数据库迁移前执行：

```bash
pg_dump --format=custom "$DATABASE_URL" > keystone-$(date -u +%Y%m%dT%H%M%SZ).dump
```

恢复到临时数据库后再切换流量：

```bash
createdb keystone_restore_check
pg_restore --clean --if-exists --dbname=keystone_restore_check keystone-*.dump
```

恢复检查至少确认迁移版本、`sys_user`、`sys_role`、`sys_menu`、`auth_sessions` 和文件目录仍然可读。文件目录需要单独备份；数据库备份不包含 `FILE_BASE_DIR` 中的上传文件。

## 回滚

先停止新容器并保留数据库和上传目录，再启动上一版本镜像。不要回滚已经执行过的迁移，除非对应 migration 有经过验证的 down 操作；优先使用向前兼容的应用版本修复。认证会话表保留，必要时用户重新登录即可。

`v0.3.0` 已完成 smoke、签名和生产窗口验收。后续版本沿用同一流程：完成独立环境 smoke 后创建并推送对应的 `vX.Y.Z` tag，由 GitHub Actions 构建并发布 GHCR 镜像。
