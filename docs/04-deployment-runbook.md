# Keystone Phoenix 部署手册

本文用于验证 release image、初始化 PostgreSQL 和执行回滚前检查。生产 secret 只通过环境变量或 secret manager 注入，不写入仓库。

## Fly.io 低成本运行配置

当前生产应用运行在新加坡单节点。Machine 使用 `shared-cpu-1x`、512MB 内存和 512MB swap，上传目录挂载到 5GB 加密 Fly Volume `keystone_resources`。卷区域必须与 Machine 区域一致，当前区域为 `sin`。

最小运行实例为 1，定时任务调度器可以持续轮询。单卷绑定一台 Machine。机器、卷和快照费用以 [Fly.io 价格](https://fly.io/docs/about/pricing/) 为准。

`main` 的自动部署作业使用 `flyctl 0.5.27` 和 Fly.io 远程构建器。CI 优化在完整测试通过后按 push 前后 Git 树决定是否部署：运行时及部署配置变化、无法确认的历史或路径仍部署；已知测试/非部署输入（含 config/test.exs 和 config/dev.exs）变化不重复部署；生产配置及运行时配置仍触发部署。维护者必须在下一次合并前核验前序适用的部署成功；此前部署失败时先重跑，不能以之后的部署跳过作为恢复证据。已有部署权限时，可以从通过验收的提交手动执行同一套命令。`fly.toml` 中的 `release_command` 会在更新 Machine 前执行 Ecto 迁移。迁移失败时，Fly.io 停止本次部署。

```bash
flyctl version
flyctl config validate --config fly.toml
flyctl deploy --config fly.toml --remote-only --ha=false --yes
```

部署后检查资源配置：

```bash
fly volumes list --app keystone-phoenix
fly machine list --app keystone-phoenix
curl --fail https://dash.likanug.top/api/v1/health/ready
```

`/api/v1/health/ready` 必须返回 `status=READY`，并显示 `database=UP`、`cache=UP` 和 `storage=UP`。该接口保留用于按需诊断；CI 不再在 Fly.io 部署后自动执行独立公网检查。Cloudflare 机器人防护可能挑战命令行客户端，此类 403 不等同于数据库故障。Fly 例行检查通过 `Host: dash.likanug.top` 每 60 秒访问 `/api/v1/health/local`，检查 ETS 和文件目录，不探测 PostgreSQL；数据库故障需要按需执行完整检查或通过真实业务错误发现。卷重启持久化检查应在维护窗口执行，验证上传目录中的测试文件在 Machine 重启后仍存在，再删除测试文件。

## 构建和迁移

GitHub Actions 为正式版本标签构建并发布 GHCR 镜像。发布状态以 [GitHub Releases](https://github.com/bruceblink/keystone-phoenix/releases) 为准，[Release 发布规范](release-policy.md) 定义验收门禁。镜像标签省略 `v` 前缀。v1.1.6 已正式发布；详见 [GitHub Release](https://github.com/bruceblink/keystone-phoenix/releases/tag/v1.1.6)。生产应使用 Release 中的不可变摘要，核对仓库、签名、SBOM 和 provenance 后再启动。独立签名复验尚待完成，详见本版发行说明。

```bash
image=ghcr.io/bruceblink/keystone-phoenix:1.1.6
docker pull "$image"
docker image inspect "$image" --format '{{json .RepoDigests}}'
# 将 image 设置为已核验的 ghcr.io/bruceblink/keystone-phoenix@sha256:... 再执行后续命令。
```

v1.1.6 的功能范围、依赖变更、测试证据与升级限制见 [发行说明](14-release-v1.1.6.md)。main 的 Fly.io 自动构建与 GHCR 正式镜像是两条交付链路；当前并未保证生产镜像等于正式镜像摘要，按签名摘要部署由 S7 单独验收。

默认从 Docker Hub 官方地址读取 Elixir 和 Debian 基础镜像，从 Hex 官方地址读取依赖，并在两个阶段从 Debian 官方软件源读取软件包。Hex 包继续按 `mix.lock` 校验，Debian 软件包继续验证软件源签名。

Excel 依赖使用已固定提交的兼容版本；`vendor/xlsxir` 只保留必要的编译 warning 修正。构建阶段使用 `mix compile --warnings-as-errors`，不会通过关闭全局 warning 检查来隐藏依赖问题。

GitHub Actions 默认使用 Docker Hub、Hex 和 Debian 官方源。只有 CI runner 的组织级配置明确要求国内镜像时，才在工作流参数中切换镜像源；本机不执行生产镜像构建。

准备生产环境文件，至少包含 `DATABASE_URL`、`SECRET_KEY_BASE`、`JWT_PRIVATE_KEY`、`PHX_HOST` 和 `FILE_BASE_DIR`。生产默认启用数据库 SSL；只有在可信本地网络测试时才显式设置 `DATABASE_SSL_ALLOW_INSECURE=true`。生产运行时默认要求 `PHX_FORCE_SSL=true`。如果通过反向代理传入 `x-forwarded-proto`，必须同时配置 `TRUSTED_PROXY_CIDRS`，应用只信任这些来源地址。直接使用 HTTPS 时不需要配置代理来源。如果必须在本地使用 HTTP，必须同时设置 `PHX_FORCE_SSL=false` 和 `PHX_ALLOW_INSECURE_HTTP=true`；这两个设置不能用于生产流量。`CORS_ALLOWED_ORIGINS` 使用逗号分隔的完整来源地址，生产来源必须使用 `https://`，留空表示不允许跨域读取。应用启动前会检查 `FILE_BASE_DIR` 可创建、可写和可删除，也会拒绝无效的 CORS 来源、代理 CIDR 和不安全的 HTTP 配置。PostgreSQL 已经可用后，先执行迁移：

```bash
docker run --rm \
  --env-file .env \
  --entrypoint /app/bin/migrate \
  "$image"
```

迁移脚本只执行尚未完成的 Ecto migration，重复执行是安全的。新数据库需要显式执行种子数据；生产环境不要直接使用开发种子密码。

从 `v1.0.0` 升级时，迁移 `20261206140000` 将 `sys_operation_log.username` 扩展到 64 个字符。保留已有数据，待迁移成功后启动新版本。遇到表锁超时，先检查正在占用审计表的事务，待事务结束后重试部署。

从 v1.1.5 升级到 v1.1.6 的正式发行差异没有新增数据库迁移；仍须执行迁移和启动检查，先备份数据库及上传目录。对于显式拒绝的权限或范围，不通过恢复旧版本的越权读取行为处理；重新配置正确权限及数据范围。单节点、既有代理链和密钥要求保持不变。Neon 维护定时器与本地探针的代价和恢复配置见 [数据库成本优化](13-neon-database-cost-optimization.md)。

## 启动和验收检查

启动应用并暴露 4000 端口。使用下方命令时，将 `.env` 中的 `FILE_BASE_DIR` 设置为 `/var/lib/keystone/resources`，使上传文件进入挂载的卷。生产环境必须提供 `JWT_PRIVATE_KEY`、`MFA_MASTER_KEY` 和至少 16 字节的
`MFA_RECOVERY_PEPPER`；MFA 密钥版本使用 `MFA_MASTER_KEY_VERSION` 管理：

```bash
docker run -d --name keystone-phoenix \
  --env-file .env \
  -p 4000:4000 \
  -v keystone_resources:/var/lib/keystone/resources \
  "$image" start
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

从 v1.1.6 回退时先确认上一可用签名摘要、数据库兼容性和文件目录备份。v1.1.5 不包含本次授权安全修复，回退会重新暴露已修复风险，优先向前修复；必须回退时记录审批、风险、影响范围及恢复计划。不得移动历史 Tag 或覆盖已发布摘要。历史 1.1.2 的审计用户名列扩展不需要回退；升级和回滚均保留原数据库和资源卷。
