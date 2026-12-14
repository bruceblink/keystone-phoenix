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

故障不主动撤销共享会话，也不清除其 Cookie。桥接恢复可能先更新会话空闲期限；不保证恢复写入与后续授权读取属于同一事务。ForgeLab 应在失败后清除内存中的访问令牌及受保护能力，区分服务不可用与正常退出并允许重试。服务端 [PR #57](https://github.com/bruceblink/keystone-phoenix/pull/57) 已合并及部署；消费方 [ForgeLab PR #76](https://github.com/bruceblink/forgelab/pull/76) 实现结构化故障处理与本地权限清理，远端与生产跨站验收独立执行。

### 共享会话注销确认契约（第十七个切片候选）

现有 `action=logout` 桥接仍使用原 HTTP 200 HTML 载体。服务端根据加密 Cookie 中刷新凭据的精确持久化摘要定位原会话与刷新族，在同一用户锁事务内撤销会话、全部族内刷新记录并记录 REVOKED 审计。只有已提交撤销、已完整撤销或没有对应的持久化会话才确认 `logged_out` 并清除刷新凭据字段；重复请求幂等。轮换前或过期的已保存凭据只允许撤销其原族，不授予认证能力，也不撤销替代登录。

存储读取、会话/刷新族更新或审计写入失败时，返回 `authenticated: false`、`status: unavailable`、`errorCode: service_unavailable`，保留 Cookie 供重试；不能发送令牌或宣称已退出。ForgeLab PR #76 的注销状态机已经支持未确认注销时清理本地状态且不自动恢复，并允许重试注销。服务端新增真实 PostgreSQL 中途写入故障回归，不代表浏览器 Cookie 与生产双站点链路已经验收。

本轮未改 GET 注销方法。来源白名单及 CSP 不是请求发起者的 CSRF 证明；GET 状态变更仍需跨项目协调迁移至明确的安全请求协议。不能将本切片验收解释为已关闭 S4 注销或 CSRF 门禁。其他 REST/LiveView 容错撤销调用方仍待治理。

## 部署要求

Keystone Phoenix 的生产环境必须将 `CORS_ALLOWED_ORIGINS` 包含 `https://lab.likanug.top`。该变量只接受完整的 HTTPS 来源地址。ForgeLab 的静态页面不保存 Keystone client secret、JWT 私钥或 refresh token。

部署顺序如下。

1. 执行 Keystone 数据库迁移。
2. 为普通账号绑定 `forgelab:read` 和 `forgelab:run`。
3. 为付费账号绑定 `forgelab:premium`。
4. 为 ForgeLab 运维账号绑定 `forgelab:admin`，或继续使用已有的 `permission:manage` 管理员账号。
5. 将 `https://lab.likanug.top` 加入 CORS 来源，并使用真实浏览器验证登录 bridge、刷新、注销和能力接口。

支付系统尚未接入本仓库。接入支付后，支付服务必须在服务端更新 `forgelab:premium` 的角色权限或独立权益记录。浏览器提交的 `plan` 和 `entitlements` 不得写回 Keystone。
