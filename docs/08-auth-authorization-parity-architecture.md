# Keystone Native 与 Keystone Phoenix 鉴权授权统一架构

更新日期：2026-11-14。本文是两个项目的共同架构基线。实现语言、数据库和 Web 框架可以不同，但外部行为、数据约定和安全边界必须一致。项目采用一次性重构，旧设计、旧接口和旧数据结构不进入新系统。

## 术语和命名规则

| 术语 | English | 职责 | 不负责的内容 |
| --- | --- | --- | --- |
| 主体 | Subject | 表示人类用户或服务主体，使用稳定 ID。 | 不表示一次登录，不保存明文凭据。 |
| 凭据 | Credential | 表示密码、刷新令牌、API Key 或外部身份凭据。 | 不直接决定业务权限。 |
| 规范主体 | Principal | 表示当前请求已经验证的主体、凭据类型、会话、权限和认证强度。 | 不负责查询业务记录。 |
| 会话 | Session | 保存一次登录的状态、客户端、令牌族和撤销状态。 | 不替代令牌签名。 |
| 权限 | Permission | 表示稳定的 `resource:action` 动作标识。 | 不表示菜单路径或角色名称。 |
| 数据范围 | Data scope | 限制主体可以访问的租户、部门、所有者或成员关系。 | 不授予动作权限。 |
| 授权决策点 | Policy Decision Point（PDP） | 根据 Principal、Permission、资源和请求上下文返回允许或拒绝。 | 不渲染页面，不直接处理 HTTP。 |
| 授权执行点 | Policy Enforcement Point（PEP） | 在 HTTP、LiveView 或领域命令入口执行 PDP 决策。 | 不复制另一套权限规则。 |
| 安全事件 | Security event | 记录登录、令牌、API Key、MFA 和授权结果。 | 不保存密码、令牌或完整 API Key。 |

新系统只使用两段权限格式：`resource:action`，例如 `user:read`、`user:update`、`api-key:create`、`session:revoke`。三段权限、菜单权限字段和角色名称不属于新接口、数据库或授权输入。权限目录使用固定 UUIDv5，角色只保存权限目录 ID。

## 主键和标识符

用户、角色、部门、岗位、菜单、配置、字典、公告、任务、任务日志、登录日志、操作日志、权限、会话、刷新令牌、刷新令牌事件、服务主体、API Key、MFA 请求和安全事件的逻辑主键统一使用规范小写连字符 UUID。接口和领域层使用字符串；Native 的 MySQL 持久化使用 `BINARY(16)`，Phoenix 的 PostgreSQL 使用原生 `uuid`。新业务实体默认使用 UUIDv7，以便保留创建时间排序特征；权限目录和固定种子使用 UUIDv5，并固定命名空间和名称规则。UUIDv5 不用于随机业务实体。

两个项目都禁止把 UUID 转回整数、使用自增整数或在接口中同时暴露整数和 UUID。Native 的 MySQL 使用 `BINARY(16)` 保存 UUID 原始 16 字节：SQL 写入使用 `UUID_TO_BIN(?, 0)`，文本结果使用 `BIN_TO_UUID(id, 0)`；按 ID 过滤时在参数侧使用 `UUID_TO_BIN(:uuid, 0)`，不在过滤列上调用 `BIN_TO_UUID`，以保持索引可用。ORM 直接把规范字符串转换为同样的 16 字节值，不再叠加 SQL 转换。`0` 保持 UUIDv7 的时间字段顺序，不使用 UUIDv1 专用的字节交换。应用层和 HTTP 接口只接受或返回 36 字符的规范 UUID 字符串。Phoenix 的 PostgreSQL 使用原生 `uuid` 类型。迁移阶段一次性替换旧整数主键、外键、索引、缓存键、日志字段、令牌 Claim 和测试数据。

UUID 生成规则必须集中在基础模块。UUIDv7 生成失败时请求失败，不使用时间戳拼接、随机字符串或整数回退。UUIDv5 固定使用命名空间 `eb754ae2-49de-5e5f-87ef-1fa5eded86d8`，名称使用 UTF-8 小写规范权限前缀 `permission:<resource>:<action>`。例如 `permission:user:read` 的 UUIDv5 是 `950c8856-7230-5a63-937f-472185c3a8c4`。两个项目必须共享该向量和完整权限目录向量。

主键迁移顺序固定为：主体和权限主表、角色与权限关系、部门和组织关系、其他业务主表、刷新令牌和安全事件、外键与联合索引、ORM 实体和仓储、DTO 与路由参数、数据范围和测试夹具。迁移前必须备份并检查整数外键孤儿、`parent_id=0` 哨兵、权限种子和组织祖先字段；迁移后必须检查所有主键/外键类型、索引、UUID 往返和孤儿记录。

## 目标架构

```mermaid
flowchart LR
  C[客户端] --> E[认证入口]
  E --> V[凭据验证]
  V --> P[规范 Principal]
  P --> T[访问令牌与会话]
  C --> H[HTTP 或 LiveView 请求]
  H --> F[PEP 执行点]
  F --> D[PDP 授权决策]
  D --> S[数据范围查询]
  S --> R[领域与数据库]
  D --> A[安全事件与 Telemetry]
```

受保护请求必须按相同顺序处理：验证凭据、建立 Principal、检查 Permission、检查 Data scope、执行领域动作、写入安全事件。菜单、按钮和前端状态只影响展示，不承担安全边界。

## Principal 和令牌约定

两个项目的 Principal 至少包含：

```text
subject_id / subject_type
credential_type / credential_id
session_id / client_id
tenant_id / role_ids
permissions / approved_scopes
data_scope / permission_version
authentication_level
```

系统不使用 `is_admin` 字段旁路。管理员能力由系统角色和权限目录授予；角色失效、权限关系删除或数据范围不允许时，即使客户端声明管理员也必须拒绝。

访问令牌必须校验 `iss`、`aud`、`sub`、`jti`、`sid`、`iat`、`exp`、令牌类型、签名算法和 `permission_version`。令牌头部使用 `kid`。访问令牌建议五分钟有效，刷新令牌建议十四天绝对期限和二十四小时非活动期限。刷新令牌每次使用都轮换；旧令牌重用时撤销整个令牌族。签发失败时撤销刚创建或刚轮换的会话。

## 权限、范围和审计

权限目录是唯一权限来源。角色绑定权限 ID，不绑定菜单名称。菜单可以引用权限用于展示，但菜单变化不能改变角色权限。

统一范围策略为 `ALL`、`TENANT`、`SELF`、`DEPARTMENT`、`DEPARTMENT_AND_CHILDREN`、`CUSTOM`、`OWNER` 和 `MEMBER`。列表、详情、更新、删除、导出、批量操作和异步任务都必须使用同一范围策略。批量操作逐个检查目标；任一目标越界时整个事务回滚。

资源适用规则固定如下：用户资源支持 `ALL`、`TENANT`、`SELF`、`DEPARTMENT`、`DEPARTMENT_AND_CHILDREN`、`CUSTOM`；部门资源支持 `ALL`、`TENANT`、`DEPARTMENT`、`DEPARTMENT_AND_CHILDREN`、`CUSTOM`；具有明确所有者或成员关系的资源支持 `ALL`、`OWNER`、`MEMBER`。当前系统为单租户部署，用户和部门资源中的 `TENANT` 等同当前租户的全部数据。没有租户、所有者或成员上下文的资源不得使用对应范围；未登记的范围名称和资源组合默认拒绝。

### v1.1.6 实施边界（S1.2 已验收）

本节上方为目标架构，不应被解释为 S1—S7 全部已实现。Phoenix 已完成 S0、S1.1 和 S1.2；已合并并通过主线验收 S1.3 管理员删除保护及账号删除、停用事务一致性切片。详细证据见 [开发计划](01-development-plan.md) 和 [v1.1.6 发行说明](14-release-v1.1.6.md)。

- 角色变更意图只解析一次，授权与写入共享 intent。更新中的显式替换或清空需要 role:assign，缺省/null 保留，非法类型拒绝。管理员能力不替代动作权限和资源范围。
- LiveView 读取使用当前认证主体、权限及范围；旧缓存只用于定位选择，不作为授权证明。明确拒绝和授权不可用清理对应缓存，普通读取故障保留既有重试机制。用户导出每页检查范围，范围外审计关联名称不暴露。
- 本人资料：HTTP profile 继续遵循矩阵中的 SELF 资源规则；已认证 LiveView 人类会话的 self_profile 固定从服务端主体读取本人账号，无需管理角色，不接受目标参数，拒绝 API Key。第十一个切片将本人读取迁移到严格范围及投影边界：授权不可用与普通读取失败分别映射为 503，LiveView 授权失败清理资料草稿，普通故障保留草稿。现有本人写入与首次改密规则不变。
- 系统 admin 角色删除保护检查首选字段与全部真实用户角色关联；混合批量删除在第一次写入及会话撤销前预检全部目标。删除、停用与会话及刷新令牌族撤销在同一事务执行，撤销失败回滚；等待锁后重新读取账号，已删除账号不能继续角色替换。PR #36 已通过独立 PR CI 并合并：常规角色管理入口保护已有管理员关联不被移除。稳定角色 UUID、编码与启用状态保护已通过 PR #37 完整 CI 及主线复验；管理员交接、完整跨事务权限范围及权限版本一致性仍待验收。
- S1.4 首个切片以 RoleResolution 统一主体角色解析：成功空关联允许既定旧字段兼容，查询失败返回 authorization_unavailable；Principal 保留故障状态并拒绝权限快照和旧角色回退。PR #38 已通过完整 CI 并合并；第二个切片统一菜单权限查询、API Key 事务及 HTTP 认证不可用状态，PR #39 已通过完整 CI 并合并。第三个切片统一共享 HTTP 权限守卫的三态决策及任选其一语义，PR #40 已通过完整 CI 并合并。第四个切片区分会话失效与存储不可用，Bearer 与 MFA 会话上下文保留故障分类，LiveView 清除当前连接的受保护状态而不主动撤销共享会话，PR #41 已通过完整 CI 并合并。第五个切片引入共享目标范围结构化决策及 HTTP 错误传播，正常读取、目标/角色连接故障及角色读取成功后的部门树连接故障回归通过；PR #42 已通过完整 CI 并合并。第六个切片将用户、部门及角色分配的领域写入授权切换为结构化决策，用户/部门 HTTP 写入及通用 LiveView 反馈保留不可用错误，PR #43 已通过完整 CI 并合并。第七个切片将角色元数据授权切换为三态决策，角色领域写入及 HTTP/LiveView 反馈保留策略读取不可用，PR #48 已通过完整 CI 并合并。第八个切片复用同一元数据决策，菜单领域创建和更新直接执行权限绑定门禁，HTTP/LiveView 保留不可用错误，PR #49 已通过完整 CI、合并及部署。第九个切片通过严格查询边界保留用户、部门、角色成员列表及用户导出的授权范围故障，区分普通读取故障与成功空列表，并迁移列表关联用户名称投影、HTTP 和 LiveView 交互分页/分批读取；PR #50 已通过完整 CI、合并及部署。第十个切片复用严格详情查询边界，用户/部门正常缺失保持 404，授权与普通数据故障保留结构化分类，迁移用户详情投影、HTTP 用户详情及头像预读和 LiveView 编辑入口；PR #51 已通过完整 CI 并合并。第十一个切片迁移本人资料读取与严格投影，PR #52 已完整验收、合并及部署。第十二个切片迁移 LiveView 受保护回调的登录角色权限与策略快照读取，故障时停止回调并清理当前连接，不主动撤销共享会话；正常空角色与真实快照变化语义不变，PR #53 已完整验收、合并及部署。第十三个切片在会话签发和刷新持久化之前完成严格完整登录投影，并在 LiveView 浏览器恢复及初始快照故障时清理当前连接；既有认证接口的不可用契约保持，OIDC 补齐 503，PR #54 已通过完整 CI 并合并。第十四个切片修复无配置私钥时节点内 JWT 临时密钥并发冷启动，锁内二次检查保证同一节点的并发读取及签发使用同一密钥，热缓存无锁；生产必须配置 PEM 私钥，跨节点共享及在线轮换不在本切片验收范围，PR #55 已完整验收、合并及部署。第十五个切片抽取领域层 AuthorizationSnapshot，LiveView 密码和 MFA 新登录在用户锁事务内、会话写入前完成初始授权快照，故障回滚会话和 MFA 挑战及恢复码消耗；REST 公共令牌响应不增加内部快照字段，PR #56 已完整验收、合并及部署。第十六个切片将 ForgeLab 能力计算切换至结构化授权读取，同一权限并集生成全部能力；REST 授权不可用返回 503，桥接故障为 unavailable 而非 signed_out，不传递凭据、不主动撤销共享会话，PR #57 已完整验收、合并及部署。ForgeLab 消费方 PR #76 已通过完整 PR CI 并合并，准确主线与生产跨站验收独立执行。第十七个切片（PR #58 已完整验收、合并及部署）在用户锁事务内以持久化刷新凭据摘要绑定原会话族，原子撤销及写审计后才确认浏览器注销；存储失败保留 Cookie 供重试。第十八个切片（PR #59 已通过完整 CI、合并及部署，生产无凭据协议探针通过）新增严格实际 Origin 与 JSON 目标匹配的 credentialed POST 注销，只在该路径开放 Cookie CORS；旧 GET 注销要求真实 Referer 匹配以保持有限兼容，客户端不回退 GET。第十九个切片候选使用独立 PostgreSQL 连接和精确 advisory lock 阻塞关系验收刷新、恢复及注销的两种顺序、重复注销及替代登录隔离；新增六项实际回归，不修改生产业务。迁移与生产浏览器验收后才删除旧 GET，其他撤销入口仍待治理。浏览器恢复仍保留共享会话，面板加载、通知和 UI 渲染尚不属于新会话事务；外部认证真实故障、初始页面列表兼容加载、其他资源列表、本人资料写入及其他前置布尔守卫仍待独立处理。
- S1.4 仍须完整区分关联空集与存储故障，S2 仍须统一权限版本、事务与锁序，S3 仍须统一 Principal 和敏感策略。不存在全部底层授权故障分类或多节点安全已经验收的结论。

### Phoenix 资源范围矩阵

Phoenix 的 `RequireResourceScope` 是控制器入口的统一 PEP。它在 `Authenticate` 完成后执行；管理员能力只由 `permission:manage` 授予。用户和部门入口继续使用各自的查询范围过滤，不重复套用本矩阵。其余入口按下表执行，缺少主体、角色范围或关系时返回 `data_scope_denied`：

| 资源标识 | 入口示例 | 支持范围 | 执行规则 |
| --- | --- | --- | --- |
| `user` | `/api/v1/users` | `ALL`、`TENANT`、`SELF`、`DEPARTMENT`、`DEPARTMENT_AND_CHILDREN`、`CUSTOM` | 使用现有列表、详情、写入和导出范围检查；先过滤再计数和分页。 |
| `department` | `/api/v1/departments` | `ALL`、`TENANT`、`DEPARTMENT`、`DEPARTMENT_AND_CHILDREN`、`CUSTOM` | 使用现有部门层级范围检查；目标部门和子部门关系在写入前核验。 |
| `profile` | `/api/v1/profile` | `SELF` | 目标固定为当前主体；API Key 主体由人类用户入口拒绝。 |
| `api_key` | `/api/v1/api-keys` | `SELF` | 只能操作当前主体拥有的密钥；签发、列表、轮换和撤销不接受其他主体 ID。 |
| `owned` | 受保护的用户资源文件 | `OWNER`、`MEMBER` | 入口必须提供明确 `owner_id` 或成员列表；当前用户资源文件使用 `OWNER`。 |
| `role`、`post`、`menu`、`config`、`dictionary` | `/api/v1/{roles,posts,menus,configs,dictionaries}` | `ALL`、`TENANT` | 资源没有稳定的主体关系；角色数据范围不是 `ALL` 或 `TENANT` 时默认拒绝。 |
| `audit`、`session`、`file` | 日志、监控和通用文件入口 | `ALL`、`TENANT` | 资源没有稳定的所有者或成员关系；只接受全局或当前租户范围。 |
| `job`、`notice` | 任务和公告入口 | `ALL`、`TENANT`、`OWNER` | 公告使用 `owner_id`，任务使用 `created_by`；`OWNER` 主体只能读取和操作自己的记录。 |

`ResourceScope` 只登记可用资源。未知资源和未登记组合默认拒绝。`OWNER`、`MEMBER` 只在入口显式提供关系上下文时生效，不能从请求参数缺失推断为允许。公告和任务必须在查询、详情、更新、删除、执行、日志和导出入口传入 owner 关系；缺少关系时返回 `data_scope_denied` 或空结果，不能退化为全局查询。通用文件入口使用 `ALL/TENANT`；用户资源文件通过 `owned` 规则单独检查。API Key 仍可访问已经批准的业务资源，但不能进入人类认证、密码、MFA 或 API Key 管理路径。

角色、岗位、菜单、配置和字典没有主体关系。它们的创建、更新、删除、状态变更、权限元数据读取和角色用户分配都必须先通过对应资源的 `ALL/TENANT` 范围检查。只有管理页面隐藏或前端权限判断不能替代领域命令的范围检查。

所有导入和导出统一使用 Excel Open XML 工作簿（`.xlsx`）。导出必须先完成权限和数据范围过滤，再序列化完整结果集；导入必须校验工作簿、表头和每一行数据。用户批量导入属于敏感批量写操作，必须使用人类会话完成 AAL2 step-up，即使用户没有启用强制 MFA 策略也不能使用 AAL1 令牌；API Key 不能调用导入入口。接口使用 Excel MIME 类型和 `.xlsx` 文件名，不提供 CSV 或旧式 `.xls` 作为替代格式。

PDP 固定提供：

```text
authorize(principal, permission, resource, context)
allowed(principal, permission, context)
scope_allowed(principal, scope, resource, context)
```

缺少权限映射、主体无效、资源上下文不完整或策略存储不可用时默认拒绝。策略缓存键至少包含版本、租户、主体 ID、凭据 ID、主体角色、批准范围摘要、数据范围摘要和权限。权限目录、角色权限、角色状态、用户角色、凭据范围或数据范围变化时增加版本并清理缓存。

安全事件至少记录主体、会话、凭据类型和 ID、权限、资源、范围、决策、原因、请求 ID 和时间。禁止保存密码、访问令牌、刷新令牌、验证码、完整 API Key 和敏感请求体。授权 Telemetry 至少区分允许、权限拒绝、范围拒绝和策略不可用。

## 凭据能力

- 密码会话：只用于人类用户登录，创建独立会话和刷新令牌族。
- API Key：使用 `ks_live_<prefix>_<secret>` 格式。数据库只保存哈希、前缀、主体、范围、过期和撤销状态。明文只返回一次。有效范围是请求范围、签发者可授予范围和主体当前权限的交集。API Key 不能访问密码修改、MFA 或 API Key 管理路径。
- MFA：第一版使用 TOTP、一次性恢复码和短期认证请求。账号启用 MFA 策略时，普通敏感写操作和 MFA 管理操作需要最近 600 秒内完成 OTP 或恢复码 step-up；同一用户、当前活动会话、客户端和 access token ID 必须一致，TOTP 因子必须仍启用。Passkey 的 `webauthn` 认证方法不能替代该 step-up。用户批量导入即使策略关闭也要求 step-up。并发消费必须只有一次成功。同一用户、同一会话默认每 60 秒最多签发 10 个 `STEP_UP` 请求；超限返回 HTTP 429 和 `rate_limited`。
- 外部身份：OIDC 使用 Authorization Code + PKCE。服务端生成并保存 `state`、`nonce` 和 verifier，回调只接受一次性 `code` 与 `state`，并校验 JWKS、RS256、issuer、audience、`azp`、nonce 和时间窗口。外部主体按完整 issuer 与 subject 绑定本地用户。
- Passkey：WebAuthn 使用一次性 challenge、受控 RP ID/origin、凭据公钥、算法、签名计数器和账户映射。注册按账号 MFA 策略检查；登录成功签发 AAL2 会话，但 `webauthn` 不满足策略要求的敏感操作最近认证。API Key 不能进入注册和登录入口。

## Phoenix 适配边界

Phoenix 使用 Controller、Plug、LiveView 事件和领域命令作为 PEP；`KeystonePhoenix.Authz`、`PolicyStore` 和 `Principal` 作为 PDP 适配层。Ecto、PostgreSQL 和 Ecto migration 负责持久化。

Phoenix 只提供 `/api/v1` 接口，并统一返回 `{success,data,message,error}`。旧路由、旧三段权限和 `{code,msg,data}` 响应不进入新系统。跨项目 21 个业务错误码、反查条件、默认状态和兼容范围见 [`11-business-error-code-catalog.md`](11-business-error-code-catalog.md)，由 `KeystonePhoenixWeb.ErrorCatalog` 集中登记。错误码用于日志、接口响应和排错索引；可读 `message` 只用于展示，不能用于反向猜码。HTTP 状态码沿用现有接口约定；代码迁移必须保持原状态。Native 和 admin-web 使用同一服务端代码集合，客户端本地错误码单独管理。

当前保留的 `authorization_unavailable` 兼容范围如下：`NoRepeat` 的旧限流服务失败分支、JWK/Passkey/OIDC 外部认证配置或服务不可用分支、任务执行与监控服务的旧不可用分支、个人资料和用户控制器的认证会话不可用分支，以及 API Key 控制器接收授权服务不可用结果的兼容映射。HTTPS 前置检查现在使用专用的 `https_required`。后续迁移其他入口时，只替换响应错误码，不改变既有 HTTP 状态码；领域层内部的 `:invalid_credentials` 和 `:authorization_unavailable` 原子错误保持不变，由边界层映射为目录中的稳定代码。

Phoenix 的 MFA 基础能力由 `KeystonePhoenix.Auth.Mfa` 提供。该领域服务保存加密的
TOTP 因子、短期 `LOGIN`/`STEP_UP`/`ENROLL`/`RECOVERY` 请求、一次性恢复码摘要和
失败限流状态。TOTP 使用 RFC 6238 的 30 秒窗口和前后各一个时间步；认证请求、因子
和恢复码在同一数据库事务中加行锁，重复消费只能有一个成功。认证入口仍负责调用该
服务并把成功结果写入 Principal 的 `authentication_level=AAL2` 和 `amr`；API Key
不得调用 MFA 管理和 step-up 路径。密钥主键和恢复码 pepper 必须从运行时配置读取，
配置缺失时 enrollment 和恢复码生成失败关闭。

REST step-up 创建和核验只要求有效的 Bearer 人类会话及已登记因子；目标业务接口仍独立检查业务权限。MFA enrollment、恢复码轮换和 MFA 策略变更按账号策略执行 step-up，并独立检查 `mfa:manage`。Passkey 注册要求有效人类会话并按账号策略执行 step-up，但路由不检查 `mfa:manage`。策略关闭时，这些入口不额外要求 AAL2；用户导入仍使用显式强制 step-up。

step-up 签发在现有 PostgreSQL 用户事务锁内统计当前会话的 `STEP_UP` 记录并创建新记录。计数窗口按请求创建时间计算，不排除已经消费或已经过期的记录。`ChallengeCleanup` 每分钟分批处理最多 500 条过期认证请求；只有请求已过期，且 `STEP_UP` 请求已离开计数窗口时才会删除。清理查询使用 `FOR UPDATE SKIP LOCKED`，多个 Phoenix 实例可以从同一数据库领取不同记录。migration `20261118130000_add_mfa_challenge_rate_limit_indexes` 为计数和过期查询增加索引。

真实 PostgreSQL 18.6 定向测试 `8 passed`，验证了 10 次成功、第 11 次 `429/rate_limited`、新会话额度隔离、窗口到期、窗口内过期请求保留计数和分批清理。该验证没有启动两个 Phoenix 实例同时请求，因此多节点运行验收仍未完成。Native 与 Phoenix 的最近二次认证时间规则仍有差异；Passkey 是否满足敏感写操作和真实硬件 Passkey 认证也仍需验收。

Phoenix 的 API Key 领域服务使用 `ks_live_<prefix>_<secret>` 格式，保存服务主体、密钥摘要、批准范围、过期和撤销状态。`/api/v1/api-keys` 由 Bearer 会话和 `api-key:*` 权限保护；API Key 认证入口单独建立服务主体 Principal，认证时再次计算当前权限与批准范围的交集。API Key 不能调用密码、MFA 或 API Key 管理路径。

两个项目的管理资源统一使用 `/api/v1/{users,roles,departments,posts,menus,configs,dictionaries,notices,jobs,login-logs,operation-logs,profile}`，并共享 Principal、权限、范围、错误和审计语义；旧 `/system/*` 与 `/logs/*` 路径已删除。公告公开读取使用 `/api/v1/notices`，管理读取使用受保护的 `/api/v1/notices/manage`，发布使用 `/api/v1/notices/{id}/publish`。认证统一使用 `/api/v1/auth/*`；OIDC 入口为 `/api/v1/auth/oidc/{authorize,callback}`，两个项目的 WebAuthn 入口统一为 `/api/v1/auth/webauthn/{register,register/options,login,login/options}`。Native 的 `POST /api/v1/auth/change-initial-password` 也由 Phoenix 提供相同的初始密码标记、密码校验和会话撤销行为。JWK Set 保留标准路径 `/api/.well-known/jwks.json`。两项目均把公开 RSA key 登记到持久化 registry，使用 `ACTIVE/RETIRING` 保留窗口、过期清理和未知 `kid` 拒绝；私钥只由运行时密钥配置提供。

Phoenix 的 MFA 登录和 step-up 会把认证时间、强度和方法写入 `auth_sessions`。最近认证查询绑定当前 `user_id`、`session_id`、`client_id` 和 `access_token_id`，并检查会话有效、因子启用、时间在 600 秒内、AAL 为 `AAL2`，AMR 为 `otp` 或 `recovery`。新增迁移 `20261118150000_add_mfa_session_verification_state` 为会话表添加这些状态字段，并使用 `add_if_not_exists` 支持部分完成后的重放。

Phoenix 的 step-up 成功后签发短时 `AAL2` access token；会话行锁事务同时替换当前 `access_token_id` 和保存最近认证结果，因此旧 `jti` 立即失效，同时保留 refresh token 族和到期状态。刷新流程重新签发 `AAL1` access token，客户端需要再次完成 step-up。该边界避免把短时二次认证结果延长到整个刷新令牌生命周期。

已知状态差异：未登记 MFA 时创建 step-up 请求，Phoenix 返回 HTTP 422，Native 返回 HTTP 409。现有状态在差异解决前保持不变；登录和 verify 的上下文状态差异也不能共用一张映射表直接替换。step-up 的一次性认证请求在签发 token 和替换会话 ID 前已被消费；后续失败时必须创建新请求，Native 当前顺序相同。Phoenix 在验证前检查会话有效，但最终替换 token 的行锁查询没有再次检查到期时间；Native 会在最终替换时检查。该边界仍需单独验收。

## Native 适配边界

Native 使用 Quarkus REST、`HttpAuthenticationMechanism`、`PermissionInterceptor`、`AuthorizationService` 和 `DataScopeService` 作为 PEP/PDP 适配层；Hibernate ORM with Panache、MySQL 和 Flyway 负责持久化。`AuthResource`、`ApiKeyResource`、`MfaService` 和 `JwkSetService` 必须共享同一 Principal 和权限目录。

Phoenix 的 LiveView 事件总线属于管理界面能力。Native 当前只提供后端 API；若后续需要管理界面，单独定义客户端和事件协议，不把 LiveView 行为强行复制到 Quarkus 服务。

## 设计决策

1. 两项目使用同一权限语义、错误代码、HTTP 状态和响应字段。
2. 两项目使用同一 Principal 字段集合，允许 Java record 和 Elixir struct 不同。
3. 两项目使用各自数据库事务和锁机制，但必须证明相同状态转换和并发结果。
4. 新功能先写公共接口约定和跨项目测试向量，再写语言适配代码。
5. 一次性迁移允许破坏性数据库更新。新环境从新 schema 初始化，既有环境先备份再执行新版本迁移；旧接口、旧字段和旧整数主键不保留。
