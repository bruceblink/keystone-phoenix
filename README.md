# Keystone Phoenix

Keystone Phoenix 是 Keystone 的 Elixir、Phoenix 和 Phoenix LiveView 后端。项目从第一版开始使用 PostgreSQL，并提供 JSON API、LiveView 管理页面、认证、权限、审计和后台任务能力。

Phoenix 以 [Keystone Admin Web](https://github.com/bruceblink/keystone-admin-web) 为页面和交互基准。LiveView 在 Phoenix 内重新实现 admin-web 的页面结构、布局、查询、表单、通知和响应式行为，不直接复用 React 页面代码。

## Toolchain

- Elixir 1.20.x（CI：1.20.5）
- Erlang/OTP 29.x（CI：29.1.2）
- Phoenix 1.8.18
- Ecto SQL 3.14.0
- Postgrex（以 mix.lock 固定的 Git 提交为准）
- bcrypt_elixir 3.3.2
- JOSE 1.11.13
- Phoenix LiveView 1.2.16
- Bandit 1.15.0
- PostgreSQL 18.x

The dependency versions are locked in [`mix.lock`](mix.lock). `mix.exs` keeps
the compatible minor version ranges so security and patch releases can be
updated with the normal Mix workflow.

## 版本与开发状态

应用源码版本以 [mix.exs](mix.exs) 为唯一来源；稳定发行状态以 [最新 GitHub Release](https://github.com/bruceblink/keystone-phoenix/releases/latest) 及对应镜像摘要为准。源码版本更新或 main 自动部署不代表该版本已经正式发布。

v1.1.6 是授权安全维护版本，包含 S0、S1.1、S1.2 的验收成果、S1.3 的管理员删除保护切片及已合并的数据库资源优化。安装前必须确认 [正式 Release](https://github.com/bruceblink/keystone-phoenix/releases) 存在，并核验签名和镜像摘要。版本功能、兼容性和验收记录见 [v1.1.6 发行说明](docs/14-release-v1.1.6.md)。

开发状态与历史证据由 [S0—S7 开发计划](docs/01-development-plan.md) 管理；发布节奏、版本策略、不可变资产和失败处理见 [Release 发布规范](docs/release-policy.md)，升级步骤见 [部署手册](docs/04-deployment-runbook.md)。S1.3 仍在推进，S1.4—S7 不属于 v1.1.6 已完成范围。

## 管理界面与前端接入

Phoenix 提供 `/api/v1`、LiveView 管理页面、数据库迁移和运行时能力。部署后可从 `/` 打开内置管理页面。使用独立的 [Keystone Admin Web](https://github.com/bruceblink/keystone-admin-web) 时，将前端 API 代理或基地址指向选定的后端，再核验登录、接口、权限、通知、查询、写操作和窄屏布局。

原有三端 `v1.0.0` 配套结果见 [1.0 发布验收记录](docs/1.0-release-candidate.md)。

## Local development

```bash
cp .env.example .env
docker compose up -d postgres
mix setup
mix phx.server
```

The API listens on <http://localhost:4000>.

Useful Mix commands:

```bash
mix format
mix check.source_lines
mix test
mix precommit
mix ecto.create
mix ecto.migrate
mix ecto.rollback
MIX_ENV=prod mix release
```

生产镜像由 GitHub Actions 发布工作流构建。准备 [部署手册](docs/04-deployment-runbook.md) 中的运行环境后，使用对应版本的镜像执行迁移并启动服务。

```bash
# 以下以 v1.1.6 为例；仅在对应正式 Release 已通过验收后使用。
# 生产部署优先使用 Release Notes 中记录的不可变镜像摘要。
image=ghcr.io/bruceblink/keystone-phoenix:1.1.6
docker pull "$image"
docker run --rm --env-file .env --entrypoint /app/bin/migrate "$image"
docker run -d --name keystone-phoenix --env-file .env -p 4000:4000 \
  -v keystone_resources:/var/lib/keystone/resources "$image" start
```

GitHub Actions 只为稳定语义版本标签发布
`ghcr.io/bruceblink/keystone-phoenix`。镜像使用不带 `v` 的 `X.Y.Z` 标签，例如
`1.1.6`。工作流校验标签和版本，构建候选镜像，生成 SBOM 和 provenance，按摘要验收，签名后发布正式镜像标签并创建 GitHub Release。BuildKit 层使用 GitHub Actions 缓存。签名验证和不可变摘要复核是发布验收项，不能以 Tag 已创建代替发布成功。

## Fly.io 自动部署

`.github/workflows/test.yml` 的 `deploy-fly` 作业在 `main` 分支通过测试后部署到 Fly.io。作业使用 `flyctl 0.5.27` 校验 `fly.toml`，再通过远程构建器构建同一提交。Fly.io 在应用启动前执行数据库迁移。

当前正式入口为 `https://dash.likanug.top`。生产配置通过 `PHX_HOST` 和 `PHX_ALLOWED_HOSTS` 限制入口主机名，Fly 默认的 `keystone-phoenix.fly.dev` 会返回 `404`。Cloudflare DNS 使用指向 Fly Anycast IPv6 的 AAAA 记录，应用不分配专用 IPv4。

当前 Fly 运行配置使用新加坡单节点 `shared-cpu-1x`、512MB 内存和 5GB 加密卷。卷挂载到 `/var/lib/keystone/resources`，用于保存头像和普通上传文件。最小运行实例设为 1，确保定时任务调度器持续运行。

Fly 例行 readiness check 每 60 秒访问 `/api/v1/health/local`，仅检查 ETS 和文件目录，不访问 PostgreSQL。`/api/v1/health/ready` 保留用于按需检查全部依赖，不再作为 CI 部署后的独立公网探测步骤。数据库异常不再由例行 Fly 检查直接判定。Fly 探针通过 `Host: dash.likanug.top` 发送请求。上传目录持久化检查可以使用 `fly volumes list --app keystone-phoenix` 和一次受控的 `fly machine restart` 完成。

启用工作流前，在 Fly.io 创建只允许部署 `keystone-phoenix` 的 token，并把完整 token 保存为 GitHub 仓库 Secret `FLY_API_TOKEN`。token 只保存于 GitHub Secret，不写入仓库或工作流日志：

```bash
fly tokens create deploy -a keystone-phoenix
```

工作流不会为 Pull Request 自动部署。修改 `main` 后，先完成测试，再由部署工作流更新线上应用。

The release reads `DATABASE_URL`, `SECRET_KEY_BASE`, `JWT_PRIVATE_KEY`, and
`PHX_HOST` at runtime. Use `/api/v1/health` for liveness; rebuildable cache
data is kept in the local ETS store.
Production enables PostgreSQL TLS by default. Set `DATABASE_SSL_ALLOW_INSECURE=true` only for a trusted local test network; optionally set
`DATABASE_SSL_CA` to a CA bundle path. `POOL_SIZE`, `POOL_COUNT`, and
`POOL_IDLE_INTERVAL_MS` control the PostgreSQL connection pools. `AUTH_SESSION_CLEANUP_INTERVAL_MS` and
`MONITOR_SNAPSHOT_INTERVAL_MS` control the OTP cleanup and monitoring workers.
Scheduler polling and task concurrency can be adjusted with `JOB_SCHEDULER_INTERVAL_MS`,
`JOB_SCHEDULER_EMPTY_INTERVAL_MS`, `JOB_TASK_MAX_CHILDREN`, and `JOB_EXECUTION_TIMEOUT_MS`.

空任务结果最长缓存 600 秒，应用内成功启用任务会唤醒调度器。直接数据库写入或丢失通知可能延迟到下一次复查；不提供跨节点执行权或自动补跑保证。Fly 本地探针、空闲连接检测、会话/MFA/Passkey 清理及会话统计的资源优化边界见 [Neon 数据库成本优化](docs/13-neon-database-cost-optimization.md)。理论 SQL 次数下降不等于已测量的生产费用下降。

Phoenix LiveView 是 Phoenix 的正式管理页面实现。admin-web 是页面结构、文案、交互和 `/api/v1` 行为的基准，LiveView 必须在 Phoenix 中重新实现这些页面。发布验收需要覆盖导航、登录、通知、查询条件、分页、加载、空数据、错误、重试、编辑、删除、批量操作、详情和响应式布局。

Native 与 Phoenix 共用 admin-web 的后端接口约定。两套后端可以替换同一份 admin-web，但替换前需要验证版本对应的接口、权限范围、业务错误码和页面闭环。Phoenix LiveView 的样式和布局也必须与 admin-web 的验收基准保持一致。

Implemented API slices currently include health checks, dictionary type/data
CRUD, ETS-backed dictionary lookups, and system configuration CRUD with
validated option values and cache refresh support. User list/detail queries and
default local accounts are also available as the foundation for authentication.
Local login, RS256 access/refresh tokens, refresh rotation, single-account
session control, and protected user queries are now available through
`/api/v1/auth/login`, `/api/v1/auth/refresh`, `/api/v1/profile`, and
`/api/v1/users`. The `/api/v1/auth/rsa-public-key` endpoint returns a
Base64 encoded X.509 public key; clients encrypt the login password with
RSA/PKCS#1 before sending `/api/v1/auth/login`.

ForgeLab uses the same Keystone session and authorization model. The
`/api/v1/forgelab/access` endpoint returns the current user's ForgeLab plan,
entitlements, and capabilities after checking the live role and permission
tables. `forgelab:read`, `forgelab:run`, `forgelab:premium`, and
`forgelab:admin` are registered permissions. The browser deployment origin
`https://lab.likanug.top` must be included in `CORS_ALLOWED_ORIGINS` before
cross-origin requests are enabled. See `docs/12-forgelab-integration.md` for
the endpoint contract and deployment sequence.

具有对应精确权限和数据范围的认证主体可通过 `/api/v1/users` 创建、更新、软删除、停用本地用户及重置密码。密码通过 bcrypt 哈希后保存；停用、删除和重置密码具有会话撤销逻辑。当前保护覆盖首选角色和真实多角色关联中的系统 `admin` 角色，批量删除先校验全部目标；会话撤销失败传播及跨事务并发一致性仍由 S2 收敛。

规范权限目录和角色权限绑定（`sys_permission`、`sys_role_permission`）是授权来源，菜单绑定用于导航展示。多角色权限和范围按现行策略合并；`permission:manage` 不替代精确动作权限或数据范围。LiveView 与 HTTP 的受保护读取、详情、分页和导出均执行当前主体范围检查。明确授权拒绝会清理失效页面缓存，普通读取故障保留可重试状态。角色分配或清空需要 `role:assign`，不得将缺失或无效字段解释为清空。参见 [授权架构](docs/08-auth-authorization-parity-architecture.md)。

The organization and permission foundation now includes PostgreSQL-backed
departments, posts, roles, menus, role-menu assignments, and the authenticated
`/api/v1/menus` menu tree. Read endpoints are available under
`/api/v1/departments`, `/api/v1/posts`, `/api/v1/roles`, and
`/api/v1/menus`. Departments and posts also
support role-permission checked create, update, and soft-delete commands; role
and menu resources also support permission checked update, status, data scope,
menu assignment, and soft-delete commands. Data-scope checks cover all data,
custom departments, the current department tree, the current department, and
the current user. Role users can be queried and assigned or unassigned in bulk
under the role grant endpoints.

HTTP 个人资料入口 `/api/v1/profile` 按既有 SELF 资源规则和人类凭据限制执行。已认证 LiveView 人类会话的本人资料读取由服务端主体唯一确定，不接受客户端目标 ID，无管理角色的用户也能读取本人资料。个人资料更新、旧密码校验改密及头像更新保留现有认证策略；`PUT /api/v1/profile/avatar` 支持 `avatarfile` multipart 上传，文件存储于 `FILE_BASE_DIR`。API Key 不能调用人类资料入口。用户写入验证引用的部门、岗位和角色。

Public clients read published and enabled notices from `/api/v1/notices`.
Administrators read scoped notice metadata from `/api/v1/notices/manage` and
use `/api/v1/notices`, `/api/v1/notices/{id}`, and
`/api/v1/notices/{id}/publish` for create, update, publish, and delete
operations.

Generic file upload/download endpoints, user/post/role/log Excel export, and user
Excel import are available
under the `/api/v1` prefix. `/api/v1/auth/logout` revokes the current access
token's PostgreSQL-backed session.

The log foundation now provides permission-protected login and operation log
queries and cleanup under `/api/v1/login-logs` and `/api/v1/operation-logs`; authenticated users can submit operation log
records for their own actions. All authenticated POST, PUT, PATCH, and DELETE
management requests also create an operation record on the server, with
passwords, tokens, captcha values, and upload paths redacted. Login success and
failure results are recorded without passwords or tokens.

Initial-password recovery uses `/api/v1/auth/change-initial-password`. It verifies
the current password, requires the stored initial-password flag, updates the password,
and revokes the user's active sessions.

MFA HTTP endpoints use the same `/api/v1/auth` namespace. A password login for an
account that requires MFA returns a short-lived challenge; the client completes it
with `POST /api/v1/auth/mfa/verify`. Authenticated administrators can enroll a TOTP factor,
verify enrollment, rotate recovery codes, update a user's MFA policy, and create or
verify a session-bound step-up challenge through the corresponding `/mfa/*` endpoints.
Recovery codes and TOTP secrets are returned only from the enrollment or rotation
request that creates them.

API Key 管理使用 `/api/v1/api-keys`。创建、读取、轮换和撤销分别需要 `api-key:create`、
`api-key:read`、`api-key:rotate` 和 `api-key:revoke`。密钥使用 `ks_live_<prefix>_<secret>`
格式，明文只在创建或轮换响应中返回；数据库只保存 SHA-256 摘要。每次 API Key 认证都会
把密钥批准范围与用户当前权限求交集。

Administrator monitoring endpoints now cover ETS cache metrics at
`/api/v1/monitor/cacheInfo`, BEAM host metrics at `/api/v1/monitor/serverInfo`,
current online sessions backed by PostgreSQL at `/api/v1/monitor/onlineUsers`,
and forced logout at `DELETE /api/v1/monitor/onlineUser/:tokenId`.

Scheduled job management is available through `/api/v1/jobs`, including
allow-listed invocation targets, job definition CRUD, enable/disable status,
manual execution, and execution logs at `/api/v1/jobs/logs`. Manual execution
uses the same persisted log format that the scheduler will use for automatic
Cron triggers.

RSA public-key endpoints use ETS-backed per-node rate limits. Notice creation uses
a per-user repeat-submission guard;
expired authentication sessions are removed by an OTP worker.

The LiveView login page is available at `/`. It keeps the authenticated user
and refresh session on the LiveView process and provides a server-side logout
action. The dashboard is split into organization, account, system, and
operations components, covering departments, posts, roles, menus, users,
profiles, configuration, dictionaries, notices, logs, scheduled jobs, and
monitoring. Phoenix and LiveView browser assets are served from their Mix
dependencies, so the page does not need a separate Node.js build step. Every
source file is kept at 600 lines or fewer and the limit is checked by CI.

## 页面和接口验收

LiveView 管理壳从 `/` 登录页进入，使用侧边导航访问运行监控、用户、角色、部门、岗位、菜单与权限、API Key、接口文档、配置、字典、通知、登录日志、操作审计、定时任务和个人资料。通知铃铛只显示当前用户的站内通知，点击列表项后显示通知详情。

操作审计记录业务写入、导入、导出和手动任务执行等已登记操作。列表显示操作人、业务动作、目标资源 ID、来源和操作结果。普通查询和调度器空轮询不写入操作审计，定时任务的执行结果在任务日志中查看。旧授权记录仍可查询，并标记为“旧版授权检查”。

JSON API 统一使用 `/api/v1` 前缀和 `{success, data, message, error}` 响应结构。登录和刷新使用 `data.accessToken`、`data.refreshToken`，API Key 只在创建或轮换响应中返回明文。业务错误使用唯一业务错误码，HTTP 状态码保持接口约定不变。

发布前至少执行以下检查：

```bash
mix format --check-formatted
mix check.source_lines
MIX_ENV=test mix compile --warnings-as-errors
mix hex.audit
node --test test/js/phx_confirm.test.mjs
mix test --cover
mix test --only integration
```

发布工作流还会验证正式标签、数据库迁移可重复执行、备份恢复、认证、刷新令牌轮换、JWK、API Key 范围、文件和健康检查，随后执行镜像 smoke、Cosign、SBOM、provenance 和 GitHub Release 资产核验。公网 IdP、硬件 Passkey、多节点恢复、生产 TLS/代理链和生产发布窗口仍需在目标环境单独验收。

## PostgreSQL and ETS configuration

Development and test configuration reads `POSTGRES_*` environment variables.
Dictionary lookups by type use ETS with a five-minute TTL; writes invalidate
the corresponding key. Refresh token sessions are stored in the PostgreSQL
`auth_sessions` table, so sessions survive application restarts and can be
shared by multiple application instances. Production releases require
`DATABASE_URL` and `SECRET_KEY_BASE` from the runtime environment. Production
authentication also requires the PEM encoded
`JWT_PRIVATE_KEY` value; `JWT_PUBLIC_KEY` is optional and is derived from the
private key when omitted. The private key signs JWTs and decrypts RSA login
passwords. Development generates an ephemeral RSA key pair when those values
are omitted. No database password is committed to the repository.

ETS is local to one BEAM node and is used only for data that can be rebuilt,
such as captcha challenges and dictionary/configuration caches. The session
table remains the source of truth for authentication and online-user control.

The seeded development users use password `123456`; replace those credentials
before exposing a deployment outside local development. The built-in `admin`
account is marked to require a password change before it receives an authenticated session.
