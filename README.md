# Keystone Phoenix

基于 Elixir、Phoenix、Phoenix LiveView 和 PostgreSQL 的后台管理与身份授权服务。

Keystone Phoenix 是 Keystone 的后端实现，提供统一的 REST API、内置管理界面、用户与组织管理、身份认证、权限控制、操作审计和后台任务。它以服务端为中心实现管理交互，同时支持独立前端接入。

[管理平台](https://dash.likanug.top) · [最新稳定发行](https://github.com/bruceblink/keystone-phoenix/releases/latest) · [开发计划](docs/01-development-plan.md) · [部署手册](docs/04-deployment-runbook.md) · [变更记录](CHANGELOG.md)

## 版本与开发状态

- **最新稳定版本：** [v1.1.6](https://github.com/bruceblink/keystone-phoenix/releases/tag/v1.1.6)，2026-12-13 发布。该版本包含已验收的 S0、S1.1、S1.2，以及 S1.3 的管理员删除保护首个切片。
- **当前主线：** 正在推进 v1.1.7 目标。系统管理员保护、会话存储和目标范围故障分类、用户/部门/角色分配领域授权已合并；S1.3、S1.4 尚未整体关闭，后续继续收敛列表、权限快照、其他授权入口及实际事务中途故障。
- **开发验收：** [PR #47 CI 49115285839](https://github.com/bruceblink/keystone-phoenix/actions/runs/49115285839) 通过 639 项默认测试、221 项集成测试，覆盖率 65.25%；已合并。[主线 CI 49118270980](https://github.com/bruceblink/keystone-phoenix/actions/runs/49118270980) 测试及 Fly.io 部署成功；[PR #46 CI 49118554568](https://github.com/bruceblink/keystone-phoenix/actions/runs/49118554568) 641 项默认、221 项集成通过，覆盖率 65.24%，已合并。[主线 CI 49119309105](https://github.com/bruceblink/keystone-phoenix/actions/runs/49119309105) 测试及 Fly.io 部署成功；[PR #48 CI 49119669887](https://github.com/bruceblink/keystone-phoenix/actions/runs/49119669887) 646 项默认、221 项集成通过，覆盖率 65.31%，已合并。[主线 CI 49120980622](https://github.com/bruceblink/keystone-phoenix/actions/runs/49120980622) 测试及 Fly.io 部署成功；[PR #49 CI 49121630023](https://github.com/bruceblink/keystone-phoenix/actions/runs/49121630023) 652 项默认、221 项集成通过，覆盖率 65.34%，已合并。[当前主线 CI 49121966744](https://github.com/bruceblink/keystone-phoenix/actions/runs/49121966744) 测试及 Fly.io 部署成功。
- **发行边界：** 应用源码版本见 [mix.exs](mix.exs)，实际稳定版本以 GitHub Release 和对应镜像摘要为准。主线新增修复不属于已经发布的 v1.1.6。
- **依赖维护：** [Issue #45](https://github.com/bruceblink/keystone-phoenix/issues/45) 的 Passkey 依赖修复已通过完整 CI 并合并，直接使用 Wax，保留已有数据库结构。生产部署及真实硬件验收以实际结果为准。

详细证据见 [v1.1.6 发行说明](docs/14-release-v1.1.6.md) 和 [开发计划](docs/01-development-plan.md)。发行已完成与独立签名复验是不同的验收状态。

## 核心功能

### 身份认证与会话

- 本地账号登录、RSA 密码加密传输、RS256 JWT、访问令牌与刷新令牌轮换、会话撤销及首次登录强制修改初始密码。
- 基于 TOTP 的多因素认证、恢复码及敏感操作的二次认证。
- API Key 创建、查询、轮换和撤销；仅在创建或轮换时返回明文，数据库保存摘要，实际权限受当前主体权限约束。
- 提供 OIDC 和 WebAuthn Passkey 接口；默认关闭，启用前必须配置身份提供方或固定的 RP ID 与来源，并单独进行真实环境验收。

### 组织与权限

- 用户、部门、岗位、角色、菜单及权限目录管理。
- 多角色关联、角色权限绑定及按部门、部门子树、本人等策略限制数据访问。
- REST API 与 LiveView 的管理读取遵循精确操作权限和数据范围；菜单用于导航，不作为授权来源。
- 管理员账号删除保护、批量删除预检及失败回滚。角色撤销策略、关联存储故障分类及完整跨事务授权治理仍按开发计划推进。

### 管理界面与业务能力

- 内置 LiveView 管理界面，支持筛选、分页、详情、表单、批量操作及响应式布局。
- 系统配置、数据字典、公告、个人通知及个人资料。
- 文件上传下载、头像管理、用户 Excel 导入及用户、岗位、角色和日志导出。
- 登录日志、操作审计、运行监控、缓存指标、在线会话管理及定时任务执行日志。

### 跨项目集成

- [Keystone Admin Web](https://github.com/bruceblink/keystone-admin-web) 是页面结构、交互和接口行为的基准。Phoenix 在服务端重新实现管理页面，不直接复用 React 页面代码。
- Phoenix 与 Keystone Native 遵循共同的接口契约；替换后端前必须验证对应版本的接口、数据范围、错误码及完整页面流程。
- ForgeLab 接入统一身份和授权服务。接口 /api/v1/forgelab/access 返回当前用户的计划、权限与能力。跨域部署及权限约定见 [ForgeLab 集成指南](docs/12-forgelab-integration.md)。

## 技术架构

- **运行时：** Elixir 与 Erlang/OTP。后台调度、会话清理及监控使用 OTP 进程。
- **服务端：** Phoenix 与 Bandit，统一提供 JSON API 和 LiveView 实时管理界面。
- **持久层：** PostgreSQL 与 Ecto。用户、角色、权限、会话、任务及审计数据由数据库持久化。
- **缓存：** ETS 仅存储可重建的本地数据，例如验证码和字典缓存；数据库仍是会话与授权数据的事实来源。
- **文件：** 通过配置的文件目录持久化上传资源。生产单节点使用持久卷。
- **交付：** GitHub Actions 完成测试和发行镜像构建，GHCR 提供稳定镜像，Fly.io 负责主线持续部署。

当前生产为单节点部署。不能将本地缓存或进程锁视为跨节点协调机制，也不承诺多实例任务恰好执行一次。

## 开发环境

当前 CI 固定 Elixir 1.20.5 和 Erlang/OTP 29.1.2。建议本地使用相同版本。

- Phoenix 1.8.18
- Phoenix LiveView 1.2.16
- Ecto SQL 3.14.0
- Bandit 1.15.0
- PostgreSQL 18.x
- bcrypt_elixir 3.3.2、JOSE 1.11.13

具体依赖版本和 Postgrex 等 Git 依赖提交以 [mix.lock](mix.lock) 为准。需要 Git、Mix、Hex、Rebar3、原生编译工具及 PostgreSQL；Node.js 用于运行 JavaScript 测试。管理界面不需要独立的 Node.js 构建流程。

## 本地启动

以下命令适用于本地开发环境，需要已安装 Elixir、Erlang/OTP、Docker 和 Docker Compose：

~~~bash
git clone https://github.com/bruceblink/keystone-phoenix.git
cd keystone-phoenix

mix local.hex --force
mix local.rebar --force

docker compose up -d postgres
docker compose exec postgres pg_isready -U postgres

mix setup
mix phx.server
~~~

默认管理入口为 <http://localhost:4000>。`mix setup` 获取依赖、创建数据库、执行迁移并加载种子数据。若使用已有 PostgreSQL 实例，通过 `POSTGRES_HOST`、`POSTGRES_PORT`、`POSTGRES_USER`、`POSTGRES_PASSWORD` 和 `POSTGRES_DB` 配置连接，参考 [环境变量示例](.env.example)。

开发种子账号和密码仅用于本地初始化；不得将默认凭据用于公网部署。内置 `admin` 账号首次登录需要修改初始密码。

## 接口约定

业务接口统一使用 `/api/v1` 前缀，响应结构为 `{success, data, message, error}`。

- 管理界面：`/`
- 接口文档：`/swagger`、`/openapi`
- 存活检查：`/api/v1/health`
- 完整就绪检查：`/api/v1/health/ready`
- 本地依赖检查：`/api/v1/health/local`
- 登录、刷新与注销：`/api/v1/auth/login`、`/api/v1/auth/refresh`、`/api/v1/auth/logout`
- JWK Set：`/api/.well-known/jwks.json`
- 用户、角色及组织资源：`/api/v1/users`、`/api/v1/roles`、`/api/v1/departments`、`/api/v1/posts`、`/api/v1/menus`
- 配置、字典、公告、通知、审计及任务接口：详见服务端接口文档。

登录和刷新返回 `data.accessToken`、`data.refreshToken`。权限、资源范围及业务错误码约定见 [身份认证与授权架构](docs/08-auth-authorization-parity-architecture.md) 和 [业务错误码目录](docs/11-business-error-code-catalog.md)。

## 测试与质量门禁

测试数据库必须与开发、生产数据库隔离。使用上述本地 PostgreSQL 容器时，执行：

~~~bash
export MIX_ENV=test
export POSTGRES_DB=keystone_phoenix_test

mix deps.get
git diff --exit-code -- mix.lock
mix hex.audit
mix compile --warnings-as-errors
mix format --check-formatted
mix check.source_lines
node --test test/js/phx_confirm.test.mjs
mix test --cover
mix test --only integration
~~~

默认测试覆盖率门槛为 60%，每个源码文件不得超过 600 行。部分权限故障测试需要在隔离测试数据库中临时创建和切换角色；不要在生产数据库授予相应测试权限。

## 部署与发行

正式发行由稳定版本 Tag 触发，生成 GitHub Release、GHCR 镜像、软件物料清单（SBOM）、构建来源证明（provenance）和 Cosign 签名。

v1.1.6 的正式镜像为 `ghcr.io/bruceblink/keystone-phoenix:1.1.6`。生产部署使用 [Release](https://github.com/bruceblink/keystone-phoenix/releases/tag/v1.1.6) 中记录并完成核验的不可变摘要，不使用可漂移的版本标签。先配置生产环境变量、备份数据库及资源目录，再按照 [部署手册](docs/04-deployment-runbook.md) 执行迁移、启动和验收。

~~~bash
docker pull ghcr.io/bruceblink/keystone-phoenix:1.1.6
~~~

CI 按相关输入路径触发完整测试；纯文档变更不触发。常规 PR/main 的测试专用快速配置仅降低测试夹具密码哈希成本，保留真实生产成本认证回归；本地默认、手动完整测试和正式发行仍使用成本 12。main 中仅测试或已知非部署输入的变更通过完整测试后不重复部署，运行时或部署配置变化仍自动部署到 [Fly.io 管理入口](https://dash.likanug.top)。Fly.io 使用远程构建器并在启动前执行迁移；主线构建与 GHCR 正式镜像是独立交付链路，不能假设两者是同一二进制。

Fly.io 例行探针仅检查 ETS 和文件目录，完整数据库就绪检查由 `/api/v1/health/ready` 提供。生产密钥、数据库连接和上传目录的配置详见部署手册；公网 OIDC、真实硬件 Passkey、生产代理链和多节点恢复仍需在目标环境验收。

## 开发路线

- [x] S0：既有授权和会话修复收敛。
- [x] S1.1：角色变更意图与授权一致性。
- [x] S1.2：管理读取的主体权限与数据范围。
- [ ] S1.3：多角色管理员保护；删除、停用和事务修复已验收，角色撤销保护待完成。
- [ ] S1.4：角色关联查询故障时默认拒绝。
- [ ] S2：会话与事务一致性。
- [ ] S3：统一认证授权策略。
- [ ] S4：ForgeLab 身份接入。
- [ ] S5：管理页面业务闭环。
- [ ] S6：资源与性能治理。
- [ ] S7：生产可靠性。

阶段退出条件、验收记录和优先级以 [开发计划](docs/01-development-plan.md) 为准；版本号、正式 Tag、发行门禁及失败处理以 [Release 发布规范](docs/release-policy.md) 为准。

## 项目文档

- [开发计划](docs/01-development-plan.md)
- [身份认证与授权架构](docs/08-auth-authorization-parity-architecture.md)
- [Native 与 Phoenix 接口验收矩阵](docs/09-native-phoenix-interface-acceptance-matrix.md)
- [Admin Web 后端互换验收](docs/10-admin-web-backend-interchangeability-acceptance.md)
- [业务错误码目录](docs/11-business-error-code-catalog.md)
- [ForgeLab 集成指南](docs/12-forgelab-integration.md)
- [Neon 数据库成本优化](docs/13-neon-database-cost-optimization.md)
- [部署手册](docs/04-deployment-runbook.md)
- [Release 发布规范](docs/release-policy.md)
- [v1.1.6 发行说明](docs/14-release-v1.1.6.md)
- [变更记录](CHANGELOG.md)
