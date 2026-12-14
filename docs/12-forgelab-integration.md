# ForgeLab 接入说明

## 当前版本边界

ForgeLab 身份接入已有 v1.1.0 的功能基线。v1.1.6 已发行；v1.1.7 主线候选包含后续授权读取、会话快照和 ForgeLab 错误传播安全修复，不新增 ForgeLab 支付、远程实验或权益协议。S4 仍须验收安全注销、来源/CSRF、真实浏览器登录刷新退出及匿名、普通、付费、管理员和撤权矩阵；不得将当前代码存在或 Fly 部署成功解释为跨站生产链路已验收。参见 [开发计划](01-development-plan.md) 与 [发行说明](14-release-v1.1.6.md)。

## 术语和命名

| 术语 | English | 职责 | 不负责的内容 |
|---|---|---|---|
| ForgeLab | ForgeLab | 浏览器内的本地系统工程实验室 | 不执行远程代码，不保存浏览器实验数据 |
| Keystone Phoenix | Keystone Phoenix | 账号、会话、角色、权限和 MFA 服务 | 不执行 Unkernel Guest 实验 |
| Guest | Guest | 未登录访问者，可以运行公开的本地实验 | 不能访问受保护接口、付费内容或管理员操作 |
| 登录用户 | Authenticated user | 持有有效 Keystone Bearer access token 的用户 | 不自动获得付费或管理员能力 |
| 付费用户 | Paid user | 拥有 `forgelab:premium` 权限的登录用户 | 不能修改目录或发布配置 |
| 管理员 | Administrator | 拥有 `permission:manage` 或 `forgelab:admin` 权限的登录用户 | 不改变浏览器本地实验的执行边界 |
| entitlement | Entitlement | 服务端计算出的 ForgeLab 能力标识 | 不是浏览器自行提交的可信结果 |

## 数据流和信任边界

```mermaid
flowchart LR
  guest[Guest 浏览器] -->|公开页面和本地实验| forge[ForgeLab 静态应用]
  forge -->|打开受控登录页| login[Keystone /login]
  login -->|session bridge postMessage| forge
  forge -->|Bearer access token| access[Keystone /api/v1/forgelab/access]
  access --> policy[(sys_user / sys_role / sys_permission)]
  forge -->|本地执行| worker[Unkernel Web Worker]
```

ForgeLab 的 Guest 模式只在浏览器内运行公开实验。浏览器的 IndexedDB、运行日志和实验结果不能作为付费或管理员凭据。需要保护的接口必须验证 Keystone access token，并从 Keystone 当前角色和权限表重新计算能力。

Keystone 的现有 OIDC 模块用于把外部身份提供商接入 Keystone。它不是 ForgeLab 的令牌发行服务。ForgeLab 使用 Keystone 现有的登录会话、session bridge、刷新、注销和 JWK 令牌体系，避免在两个系统中维护不同的角色结果。bridge 只向已登记的 `https://lab.likanug.top` 来源发送短期 access token，浏览器只在页面内存中保存该 token。

## ForgeLab 权限目录

| 权限 | 用途 |
|---|---|
| `forgelab:read` | 读取需要登录的 ForgeLab 资源 |
| `forgelab:run` | 调用需要登录的实验服务能力 |
| `forgelab:premium` | 计算 `plan=pro` 和 `premium` entitlement |
| `forgelab:admin` | 允许 ForgeLab 管理操作 |
| `permission:manage` | 现有 Keystone 全局管理员能力，也允许进入 ForgeLab 管理页面 |

新权限由 `20261129130000_add_forgelab_permissions` 登记。管理员可以在 Keystone 管理界面将权限绑定到角色，再将角色绑定到用户。默认登录用户只有 `free` 计划，权限绑定变化会递增用户权限版本并使旧 access token 失效。

## 接口约定

`GET /api/v1/forgelab/access` 使用 `Authorization: Bearer <accessToken>`。接口拒绝 API Key 和匿名请求，并返回 `cache-control: no-store`。

成功响应中的 `data` 包含以下字段。

```json
{
  "authenticated": true,
  "provider": "keystone",
  "userId": "<uuid>",
  "username": "<username>",
  "roles": ["forgelab-user"],
  "plan": "free",
  "entitlements": ["read", "run"],
  "capabilities": {
    "read": true,
    "run": true,
    "premium": false,
    "admin": false
  }
}
```

`plan`、`entitlements` 和 `capabilities` 由 Keystone 当前数据库状态计算。ForgeLab 前端只使用它们更新界面。真正的受保护资源仍必须在服务端重复执行权限检查。

### 能力读取和会话桥接故障契约（v1.1.7 主线候选）

有效人类会话且权限读取成功时，正常响应为 HTTP 200。没有有效角色或权限的用户仍是已登录的 free 用户，不能将策略存储故障作为此成功结果。角色或权限存储读取失败时，能力接口返回 HTTP 503、标准错误码 `authorization_unavailable`、`data: null`，保留 `cache-control: no-store`。API Key 继续返回 403，匿名或失效 Bearer 会话继续返回 401。

浏览器 `/forgelab/session` 桥接保留 HTTP 200 HTML 消息载体、来源校验和现有安全响应头。成功、缺失或无效会话、显式注销保持原消息类型和状态。故障消息使用 `authenticated: false`，不附带 `accessToken`、`access` 或 refresh token：

- `status: unavailable`，`errorCode: authorization_unavailable`：会话恢复成功，当前权限存储读取失败。
- `status: unavailable`，`errorCode: service_unavailable`：会话恢复服务不可用。
- `status: denied`，`errorCode: permission_denied`：明确拒绝非人类主体；正常浏览器恢复只产生人类主体。
- `status: signed_out`：缺少或无效刷新凭据，不表示存储故障。

故障不主动撤销共享会话，也不清除其 Cookie。桥接恢复可能先更新会话空闲期限；不保证恢复写入与后续授权读取属于同一事务。ForgeLab 应在失败后清除内存中的访问令牌及受保护能力，区分服务不可用与正常退出并允许重试。服务端 [PR #57](https://github.com/bruceblink/keystone-phoenix/pull/57) 已合并及部署；消费方 [ForgeLab PR #76](https://github.com/bruceblink/forgelab/pull/76) 已通过完整 PR CI 并合并，实现结构化故障处理与本地权限清理；准确主线及生产跨站验收独立执行。

### 共享会话注销确认契约（第十七个切片已合并）

现有 `action=logout` 桥接仍使用原 HTTP 200 HTML 载体。服务端根据加密 Cookie 中刷新凭据的精确持久化摘要定位原会话与刷新族，在同一用户锁事务内撤销会话、全部族内刷新记录并记录 REVOKED 审计。只有已提交撤销、已完整撤销或没有对应的持久化会话才确认 `logged_out` 并清除刷新凭据字段；重复请求幂等。轮换前或过期的已保存凭据只允许撤销其原族，不授予认证能力，也不撤销替代登录。

存储读取、会话/刷新族更新或审计写入失败时，返回 `authenticated: false`、`status: unavailable`、`errorCode: service_unavailable`，保留 Cookie 供重试；不能发送令牌或宣称已退出。ForgeLab PR #76 的注销状态机已经支持未确认注销时清理本地状态且不自动恢复，并允许重试注销。服务端新增真实 PostgreSQL 中途写入故障回归，不代表浏览器 Cookie 与生产双站点链路已经验收。

### 安全 POST 注销迁移（第十八个切片已合并）

正式 ForgeLab 地址为 `https://lab.likanug.top`，Keystone Phoenix 地址为 `https://dash.likanug.top`。两者均为 HTTPS、同站点但不同来源；仓库 fly.toml 的 `CORS_ALLOWED_ORIGINS` 已配置前者，本轮不修改配置。

新客户端通过 `POST /forgelab/session/logout` 发送 JSON 请求体 `{"target_origin":"https://lab.likanug.top"}`，浏览器自动发送实际 Origin，并通过 fetch 的 credentials:include 携带共享 Cookie。服务端要求唯一实际 Origin 与请求体目标完全相同且为允许的 HTTPS 来源、Content-Type 为 application/json。预检允许 credentialed CORS 仅限此精确路径，其他 API 不新增 Cookie CORS。实际 Origin 缺失、null、重复、目标不符或简单表单请求一律 403，不进入会话撤销事务。

成功为 HTTP 200 + `status: logged_out`，存储故障为 HTTP 503 + `status: unavailable` / `errorCode: service_unavailable`，沿用 authenticated:false、type、targetOrigin 字段及 no-store。服务端不返回凭据。新客户端只接受确切确认，拒绝重定向，5 秒超时或失败不回退 GET。503 保留 Cookie 供重试。

旧 GET action=logout 暂时保留原 HTML 消息契约，但必须有与白名单目标完全匹配的实际 Referer 来源；如 Origin 存在也须匹配。缺失或错误 Referer 返回 403。某些隐私策略可能导致旧客户端退出失败；不放宽校验。先验收和部署新服务端，再按 ForgeLab 自身发布门禁切换新客户端，最后单独删除 GET 注销分支。不要将浏览器禁止读取响应（CORS/CSP）视为阻止状态变更。缺少 Cookie 的幂等成功不表示其他会话已经撤销。

本地服务端协议及事务专项 21 项通过；消费方模拟同站点 HTTPS Chromium 验证测试 Cookie 发送、503 保留和 200 清除。真实生产登录、Cookie、COOP/COEP 与跨站链路、并发刷新/注销及其他 REST/LiveView 撤销入口仍待验收，不关闭 S4。

服务端 PR #59 已合并并部署，准确主线 CI 49301111698 通过。正式域无凭据探针验证允许来源预检 204、匿名 POST 200、非法来源 POST 403、缺可信来源旧 GET 403。ForgeLab PR #77 已完整 PR 验收并合并，准确主线 CI/Browser Runtime 待复验；未部署 ForgeLab 新版本。生产 lab 首页实际响应为 COOP same-origin、COEP require-corp，仍须在真实浏览器验收当前跨来源 popup/iframe 会话通道；不得为登录降低 Unkernel 运行所需隔离策略。匿名探针不证明已登录用户的 Cookie、刷新或注销已完成生产端到端验收。

### 并发事务验收（第十九个切片候选）

服务端新增六项真实 PostgreSQL 独立连接回归，使用实际 user advisory lock、pg_backend_pid、pg_stat_activity 与 pg_blocking_pids 确定两个事务的等待关系和提交顺序。刷新或恢复先完成时，后续注销使该会话及新签发访问令牌失效；注销先完成时，等待中的刷新或恢复不能重新激活旧族。两个重叠注销只记录一次 REVOKED；强制替代登录先提交时，旧 Cookie 注销不能撤销新会话。专项 6 项通过，5 个固定随机种子累计 30/30；完整 716 项默认、221 项集成测试通过。此处是数据库并发回归，不证明生产浏览器已联调或跨设备会话撤销。真实浏览器迁移及旧 GET 删除门禁不变。

## 部署要求

Keystone Phoenix 的生产环境必须将 `CORS_ALLOWED_ORIGINS` 包含 `https://lab.likanug.top`。该变量只接受完整的 HTTPS 来源地址。ForgeLab 的静态页面不保存 Keystone client secret、JWT 私钥或 refresh token。

部署顺序如下。

1. 执行 Keystone 数据库迁移。
2. 为普通账号绑定 `forgelab:read` 和 `forgelab:run`。
3. 为付费账号绑定 `forgelab:premium`。
4. 为 ForgeLab 运维账号绑定 `forgelab:admin`，或继续使用已有的 `permission:manage` 管理员账号。
5. 将 `https://lab.likanug.top` 加入 CORS 来源，并使用真实浏览器验证登录 bridge、刷新、注销和能力接口。

支付系统尚未接入本仓库。接入支付后，支付服务必须在服务端更新 `forgelab:premium` 的角色权限或独立权益记录。浏览器提交的 `plan` 和 `entitlements` 不得写回 Keystone。
