# Keystone Phoenix 当前主线

## 尚未发行（Unreleased，目标 v1.1.7）

- S1.4 第十九个切片候选：新增 6 项真实 PostgreSQL 独立连接的共享会话并发验收；在实际用户 advisory lock 上确认等待者及阻塞者身份后才执行持锁操作，覆盖刷新轮换/注销与浏览器恢复/注销的两种顺序、并发重复注销、替代登录隔离。固定种子 101/202/303/404/505 专项累计 30/30，完整默认 716 项、集成 221 项通过，覆盖率 65.98%。本切片只新增测试和验收记录，不改变生产业务实现；远端 CI 待验收。

- S1.4 第十八个切片：新增受控 JSON POST /forgelab/session/logout，要求单一浏览器 Origin、HTTPS 配置白名单及请求体目标严格匹配，只对该路径开放 credentialed CORS。确认撤销返回 200 logged_out，存储故障返回 503 unavailable 并保留 Cookie。旧 GET 注销仅在实际 Referer 来源匹配且 Origin 不冲突时临时兼容，缺失或不可信来源返回 403；迁移完成后再删除旧路径的注销分支。新增 6 项协议回归，原 6 项原子回滚测试切换至 POST；定向 21 项、完整默认 710 项、集成 221 项通过，覆盖率 65.98%，[PR #59](https://github.com/bruceblink/keystone-phoenix/pull/59) 已通过完整 CI（远端覆盖率 65.99%）、Rebase 合并及 Fly.io 部署，正式域匿名协议探针通过。

- S1.4 第十七个切片：ForgeLab 浏览器注销基于加密 Cookie 中刷新凭据的精确持久化摘要，在用户锁事务内重新绑定会话及刷新族，同时撤销并记录 REVOKED 审计；只有确认撤销或不存在对应会话后才清除 Cookie 并返回 logged_out，存储或审计失败返回 unavailable + service_unavailable，保留 Cookie 以重试。轮换前凭据仅撤销原族，不影响替代登录，重复注销不重复写审计。新增 6 项回归，其中实际 PostgreSQL 审计写入错误发生在会话和刷新族更新之后并验证完整回滚；完整默认 704 项、集成 221 项通过，覆盖率 65.87%，[PR #58](https://github.com/bruceblink/keystone-phoenix/pull/58) 已通过完整 CI、Rebase 合并及主线部署。

- S1.4 第十六个切片：ForgeLab 能力计算复用结构化授权读取，所有能力从同一次权限并集产生，域入口拒绝 API Key；REST 授权存储故障返回 503 authorization_unavailable，不返回空能力或降级成功；浏览器桥接区分 signed_out 与 unavailable，并传递 errorCode，不在故障响应中附带凭据或撤销共享会话。新增 7 项故障及兼容回归，原有 8 项 ForgeLab 集成测试通过；完整 698 项默认、221 项集成通过，覆盖率 65.80%，[PR #57](https://github.com/bruceblink/keystone-phoenix/pull/57) 已通过完整 CI、Rebase 合并及主线部署；ForgeLab 接收方见 PR #76。

- S1.4 第十五个切片：抽取共享 AuthorizationSnapshot，LiveView 密码及 MFA 新登录在用户锁事务内、会话持久化前完成完整投影和初始授权快照，服务端传递已准备的快照，不在提交后重复执行初始快照读取。普通 API 登录保持原响应契约，浏览器恢复与受保护回调保留既有故障处理。新增 4 项回归，实际 PostgreSQL 查询故障验证无孤立会话、强制登录保留旧会话、MFA 挑战与恢复码消耗回滚且可重试；隔离环境 691 项默认、221 项集成通过，覆盖率 65.75%，[PR #56](https://github.com/bruceblink/keystone-phoenix/pull/56) 已通过完整 CI、Rebase 合并及主线部署。

- S1.4 第十四个切片：开发与测试环境未配置私钥时，节点内临时 RSA 密钥使用冷缓存双重检查及节点本地锁，避免并发生成不同密钥；热缓存保持无锁，生产 PEM 配置要求不变。新增 3 项回归；未修复基线 12 个并发公钥读取出现 12 个指纹，12 个并发令牌中 11 个无法由最终保留公钥验签；修复后全部一致并通过应用验签，隔离环境 687 项默认、221 项集成通过，覆盖率 65.75%，[PR #55](https://github.com/bruceblink/keystone-phoenix/pull/55) 已通过完整 CI、Rebase 合并及主线部署。

- S1.4 第十三个切片：完整登录投影采用严格用户关联范围与结构化读取结果；密码、MFA、OIDC、Passkey 会话创建及刷新令牌轮换在会话写入前完成投影，失败不提交对应会话变更；LiveView 浏览器恢复和初始授权快照故障清理本地状态，不主动撤销共享会话。新增 8 项回归；修正已有刷新并发测试锁获取顺序，保留全部断言。隔离环境最终 684 项默认、221 项集成测试通过，覆盖率 65.66%，[PR #54](https://github.com/bruceblink/keystone-phoenix/pull/54) 已通过完整 CI 并 Rebase 合并。

- S1.4 第十二个切片：登录角色与权限查询、LiveView 角色策略快照采用显式授权不可用结果；受保护回调在角色关联、角色目录或权限目录读取失败时停止并清理当前连接缓存，不将故障当作权限变化，不主动撤销共享会话。正常空角色及既有权限快照比较语义不变。新增 5 项回归，完整复跑 676 项默认、221 项集成通过，覆盖率 65.58%；首次全量及一次专项出现已有刷新并发锁等待观测失败，主线与候选单独复跑均通过 7 项，根因未确认。[PR #53](https://github.com/bruceblink/keystone-phoenix/pull/53) 已通过完整 CI 并 Rebase 合并，主线测试及部署成功。

- S1.4 第十一个切片：HTTP 本人资料与 LiveView 本人资料读取使用严格范围及关联名称投影，保留授权不可用与普通数据读取故障；已加载资料及密码草稿在授权故障时清理，普通读取失败保留草稿。保留本人边界、无角色人类会话及 API Key 拒绝规则。新增 5 项回归，本地 671 项默认、221 项集成通过，覆盖率 65.59%，[PR #52](https://github.com/bruceblink/keystone-phoenix/pull/52) 已通过完整 CI 并 Rebase 合并，主线测试及部署成功。

- S1.4 第十个切片：用户和部门详情采用严格范围查询，正常缺失与越界保留 404，授权不可用与普通读取故障区分 503；用户详情关联名称投影、HTTP 详情和头像预读、LiveView 编辑授权不可用清理均采用结构化结果。新增 7 项回归，完整本地快速配置 666 项默认及 221 项集成通过，覆盖率 65.55%；[PR #51](https://github.com/bruceblink/keystone-phoenix/pull/51) 已通过完整 CI 并 Rebase 合并。

- S1.4 第九个切片：用户、部门、角色成员列表与用户导出的严格查询边界区分正常空结果、授权范围不可用和普通数据读取故障；列表关联用户名称投影保留授权错误，HTTP 与 LiveView 交互读取传播结构化结果。新增 7 项回归，[PR #50](https://github.com/bruceblink/keystone-phoenix/pull/50) 已通过完整 CI、合并及主线部署。
- S1.4 第八个切片：角色与菜单元数据复用三态授权决策，菜单领域创建和更新入口直接执行元数据门禁，HTTP 与 LiveView 保留不可用错误。新增 6 项领域回归，实际数据库验证基础菜单权限不能修改绑定，普通字段编辑和委托管理保持既有契约；[PR #49](https://github.com/bruceblink/keystone-phoenix/pull/49) 已通过完整 CI、合并及主线部署。
- S1.4 第七个切片：角色元数据授权区分明确拒绝与策略存储不可用，领域写入、HTTP 与 LiveView 保留结构化错误；普通字段编辑、管理员及委托管理权限边界保持原契约。新增 5 项专项回归，[PR #48](https://github.com/bruceblink/keystone-phoenix/pull/48) 已通过完整 CI 并合并。
- 第二轮 CI 优化候选：常规 PR/main 测试使用测试专用 bcrypt 成本 4，保留本地默认、手动完整验证、正式发行及新增真实认证回归的成本 12；测试/开发配置单独变化不重复部署。[PR #46](https://github.com/bruceblink/keystone-phoenix/pull/46) 已通过完整 CI 并合并。
- Passkey 依赖维护：[Issue #45](https://github.com/bruceblink/keystone-phoenix/issues/45) 移除已退役的 ithibati 0.11.0，直接使用原锁定的 wax_ 0.7.0；保留账户、凭据、Challenge、现有 COSE 公钥序列化和 HTTP 契约。历史迁移改为等价 PostgreSQL DDL，已应用数据库无需执行新迁移。Hex 审计恢复通过，真实签名及 HTTP 回归与空库结构对比通过；[PR #47](https://github.com/bruceblink/keystone-phoenix/pull/47) 已通过完整 CI 并合并。
- CI 优化：PR/main 触发路径白名单、稳定版本 Tag 精确匹配、仅 PR 可取消旧运行、按实际 Git 树决定 main 是否需要 Fly.io 部署，复用已严格编译结果并移除部署的完整历史获取与冗余版本输出。保留完整测试、安全、覆盖率及正式发布门禁；[PR #44](https://github.com/bruceblink/keystone-phoenix/pull/44) 已合并，主线测试及部署通过。
- S1.4 第六个切片：用户、部门和角色分配领域授权保留明确拒绝与授权不可用的区别，用户/部门 HTTP 错误映射和 LiveView 通用写入反馈保留稳定错误码；[PR #43](https://github.com/bruceblink/keystone-phoenix/pull/43) 已通过完整 CI 并合并。
- S1.4 第五个切片：共享目标数据范围决策区分正常拒绝与查询不可用；HTTP 守卫传播结构化错误，布尔兼容接口仍默认拒绝。正常读取与目标、角色、部门树连接故障专项通过；[PR #42](https://github.com/bruceblink/keystone-phoenix/pull/42) 已通过完整 CI 并合并。
- S1.4 第四个切片：会话存储核验区分失效和不可用，Bearer 与 MFA 会话上下文保留 authorization_unavailable；LiveView 在会话存储故障时清理当前连接的敏感状态，不主动撤销共享服务端会话。[PR #41](https://github.com/bruceblink/keystone-phoenix/pull/41) 已通过完整 CI 并合并。
- S1.4 第三个切片：共享 HTTP 认证守卫保留允许、拒绝和授权不可用决策；权限任选其一仍保留既有并集语义，确定授权不可用时返回 503。纯认证入口不增加角色查询依赖；[PR #40](https://github.com/bruceblink/keystone-phoenix/pull/40) 已通过完整 CI 并合并。
- S1.4 第二个切片：菜单与权限查询复用角色解析结果，明确区分空集合和授权不可用；API Key 签发、轮换遇到数据库连接或授权读取故障时回滚并返回 authorization_unavailable，API Key HTTP 认证故障返回 503。[PR #39](https://github.com/bruceblink/keystone-phoenix/pull/39) 已通过完整 CI 并合并。
- S1.4 首个切片：区分角色关联正常空集合与存储不可用。主体解析、权限决策和资源范围检查在关联读取失败时拒绝旧角色兼容回退及权限快照，保留 authorization_unavailable 错误语义。[PR #38](https://github.com/bruceblink/keystone-phoenix/pull/38) 已通过完整 CI 并合并。
- 系统管理员角色保护增加稳定 UUID 身份判断，拒绝常规命令改写系统角色编码、停用或将普通角色改为 admin；允许恢复历史编码异常和启用状态。角色元数据更新在事务锁内检查，状态修改不覆盖菜单绑定。[PR #37](https://github.com/bruceblink/keystone-phoenix/pull/37) 已合并，主线测试及 Fly.io 部署均通过。
- 新增常规角色变更的系统管理员关联保护：显式替换、清空、指定角色撤销和兼容写入不得移除现有 admin 关联；混合批次原子拒绝，REST 和 LiveView 使用既有 role_protected 错误码。[PR #36](https://github.com/bruceblink/keystone-phoenix/pull/36) 已通过完整 CI 并合并；合并后主线复验以实际结果为准。
- PR #34：用户更新、删除及角色关联写入使用一致的事务锁序；删除后拒绝等待中的角色替换。账号停用、删除与会话及刷新令牌族撤销在同一事务内执行，存储故障回滚并传播错误。
- [主线 CI 49062846793](https://github.com/bruceblink/keystone-phoenix/actions/runs/49062846793)：603 项默认测试、216 项集成测试通过，覆盖率 64.56%，Fly.io 部署成功。S1.3 尚未全部关闭；本节修复不属于 v1.1.6 正式发行范围。

## Keystone Phoenix 1.1.6

对比范围：`v1.1.5..v1.1.6`。授权安全维护版本；实际发布日期、镜像摘要及状态以正式 GitHub Release 为准。

### 安全与修复

- 修复非首选角色数据范围变化后仍使用旧 LiveView 权限快照的问题；刷新令牌及浏览器会话恢复在数据库锁后重新检查有效期。
- 统一用户角色变更意图和授权。区分缺省、保留、替换与清空；明确替换或清空要求 `role:assign`，无效字段不能成为清空请求。
- 移除管理页面无主体及管理员旁路读取。按精确权限和资源范围查询用户、组织、角色、菜单、岗位、配置、字典、公告、任务、审计日志、API Key 和监控；分页、详情、导出和异步结果遵循相应资源边界。
- 明确授权拒绝或授权不可用时清理对应列表、详情、选择、页码、总数、表单和一次性 API Key 明文；普通服务故障保留已授权的重试语义。拒绝旧异步任务、监控快照和到期令牌。
- 本人资料使用固定认证主体；LiveView 保留无管理角色用户的本人资料能力，HTTP 保留现有 SELF 资源规则及不存在目标的 404 契约。API Key 不进入人类资料入口。
- 管理员删除保护覆盖首选角色和真实多角色关联；混合批量删除先检查全部目标，保留原有 REST、LiveView 错误契约及会话回归。
- 升级 Decimal 至 3.2.1、HPAX 至 1.1.1，保留锁定依赖安全审计。

### 性能与运维

- 空任务成功结果最长缓存 600 秒；应用启用任务后唤醒下一次正常 tick，非空任务不缓存。直接 SQL 变更可能延迟到定期复查，不承诺跨节点调度或补跑。
- Fly 例行探针改为每 60 秒检查本地 ETS 和文件目录；按需全依赖就绪检查继续可用。连接池空闲检测、会话/MFA/Passkey 清理及活动会话 SQL 统计降低频率，不改变认证有效期。
- 移除重复的 CI 部署后公网探测；保留主线完整测试、Fly 迁移与部署门禁。生产数据库故障需使用完整就绪检查及业务监控发现。尚无实测费用降幅结论。

### 兼容性、验证与后续

- 与 v1.1.5 的代码差异不包含新的数据库迁移；升级前备份数据库和上传目录，仍执行迁移并验证健康状态。不将跨项目完整页面矩阵、生产 OIDC、硬件 Passkey、多节点恢复或并发事务治理标记为已完成。
- S0、S1.1、S1.2 已验收；S1.3 仅包含管理员删除保护切片，角色撤销保护、S1.4 存储故障语义、S2 会话事务与后续阶段仍待验收。
- 发行验收继续要求安全审计、严格编译、格式、600 行门禁、JavaScript、至少 60% 默认覆盖率、全部集成测试、候选镜像摘要 smoke、Cosign 签名及 SBOM/provenance。详见 [发行说明](docs/14-release-v1.1.6.md) 和 [Release 发布规范](docs/release-policy.md)。

[Full Changelog](https://github.com/bruceblink/keystone-phoenix/compare/v1.1.5...v1.1.6)

## Keystone Phoenix 1.1.5

对比范围：`v1.1.4..v1.1.5`

### 问题修复

- 为 JWT token contract 测试启用 SQL Sandbox owner，避免完整测试套件中的数据库连接所有者提前退出。

[Full Changelog](https://github.com/bruceblink/keystone-phoenix/compare/v1.1.4...v1.1.5)

## Keystone Phoenix 1.1.4

对比范围：`v1.1.3..v1.1.4`

### 安全与修复

- 升级 Phoenix、Phoenix LiveView、Plug 和 DBConnection 到已修复安全公告的版本。
- 恢复发布工作流的 Hex 依赖安全审计。

[Full Changelog](https://github.com/bruceblink/keystone-phoenix/compare/v1.1.3...v1.1.4)

## Keystone Phoenix 1.1.3

对比范围：`v1.1.2..v1.1.3`

### 安全与修复

- 在实际用户删除写入事件执行账号 MFA 策略，验证成功后要求重新确认。
- 仅在有服务端 MFA 登记证明且权限版本精确递增一次时恢复仍有效的同一浏览器会话，保持 AAL1；拒绝未知权限变化及过期、撤销、替换的令牌。
- 在 LiveView 导航与异步回调前检查当前认证及授权快照。
- 升级 DBConnection 2.10.3、Phoenix 1.8.17、Phoenix LiveView 1.2.15、Plug 1.20.4，修复已登记的五项安全告警。

### CI/CD 与发布

- 默认测试与集成测试分开执行，保留 60% 覆盖率门禁，增加 Hex 安全审计。
- 分离依赖源码和编译产物缓存；仅文档变更不触发 CI。
- 正式版本标签触发发布；候选镜像按摘要进行 smoke 验收、签名后才获得正式镜像标签。
- 修正 smoke 测试回环地址 Host 白名单并增加健康检查诊断。
- 补充会话恢复回归，移除部分管理测试对相邻 TOTP 时间步的依赖。

[Full Changelog](https://github.com/bruceblink/keystone-phoenix/compare/v1.1.2...v1.1.3)

## Keystone Phoenix 1.1.2

对比范围：`v1.1.1..v1.1.2`　发布日期：2026-12-08

### 🐛 修复 / Bug Fixes

- 修复启用 MFA 后 LiveView 使用旧 access token 时无法继续操作的问题。权限版本变化后，LiveView 使用仍有效的浏览器 refresh token 恢复当前会话。
- 修复角色删除确认测试在完整测试顺序下的会话失效问题。

### 🧰 维护、文档与测试 / Maintenance, Docs & Tests

- 重新运行默认测试和 LiveView 集成测试，确保发布工作流使用新的稳定版本号。

[Full Changelog](https://github.com/bruceblink/keystone-phoenix/compare/v1.1.1...v1.1.2)

## Keystone Phoenix 1.1.1

对比范围：`v1.1.0..v1.1.1`　发布日期：2026-12-08

### 🐛 修复 / Bug Fixes

- 修复 LiveView 集成测试仍断言旧版本号的问题，确保发布工作流可以完成集成测试。

### 🧰 维护、文档与测试 / Maintenance, Docs & Tests

- 重新发布包含 Phoenix 1.1.0 功能修复的正式镜像，并生成对应的 SBOM、provenance 和签名资产。

[Full Changelog](https://github.com/bruceblink/keystone-phoenix/compare/v1.1.0...v1.1.1)

## Keystone Phoenix 1.1.0

对比范围：`v1.0.0..v1.1.0`　发布日期：2026-12-06

### 🚀 新增 / Features

- 增加 ForgeLab 会话接入与权限检查。
- 增加 Fly.io 就绪检查，报告 PostgreSQL、ETS 和文件目录状态。

### 🐛 修复 / Bug Fixes

- 修复 LiveView 登录接管后无法进入管理台的问题。有效会话刷新后保留当前页面，登录表单初始为空。
- 修复审计列表把操作者 ID 显示为资源 ID 的问题。列表和导出显示操作人、动作、目标、来源和结果，旧权限检查标记为“旧版授权检查”。

### 🔒 安全 / Security

- 强化私有资料文件的访问范围、ForgeLab 会话响应的缓存控制、Neon TLS 主机名校验和 Fly.io 入口主机名限制。
- 内置管理员首次登录需要修改初始密码。

### ⚡ 优化 / Performance

- 优化 LiveView 菜单切换和页面加载，减少导航等待。
- 将日常权限检查保留在 Telemetry。HTTP 和 LiveView 在实际业务审计点提交记录，由后台任务写入 PostgreSQL。调度器空轮询不写操作审计，自动执行结果继续写入任务日志。

### 🧰 维护、文档与测试 / Maintenance, Docs & Tests

- Fly.io 远程构建使用 `flyctl 0.5.27`。部署前校验配置并执行数据库迁移。
- 扩大操作审计用户名列至 64 个字符，兼容已有审计记录。更新安装、升级和回滚说明。

[Full Changelog](https://github.com/bruceblink/keystone-phoenix/compare/v1.0.0...v1.1.0)

## Keystone Phoenix 1.0.0

对比范围：`v0.3.0..v1.0.0`　发布日期：2026-11-22

### 修复

- 修复发布 smoke 使用旧登录令牌字段的问题，统一读取 `data.accessToken`。
- 修复发布 smoke 密码长度和代理信任配置，确保正式镜像可以完成启动、登录和受保护接口检查。

### 新增

- 发布 Phoenix `v1.0.0` 正式镜像、GitHub Release、Cosign 签名、SBOM 和 provenance。
- 完成 Phoenix JSON API 和 LiveView 管理页面与 admin-web 的 1.0 配套说明。

### 优化

- 补充数据库迁移、认证、刷新令牌、JWK、API Key、文件和健康检查的正式镜像 smoke 验收。

### 维护、文档与测试

- 完成 Phoenix、Native 和 admin-web 三端 1.0 发布证据和资产摘要记录。
- 更新 README、发布验收清单、生产配套关系和 Native 后续维护边界。

## 历史未发布记录（1.0.0 前，保留原记录）

### 修复 / Bug Fixes

- 生产运行时拒绝未明确允许的 HTTP 配置、无效的 CORS 来源和缺失的 `PHX_HOST`。
- 统一 API、LiveView、静态资源和错误响应的安全头；未登记的跨域来源不返回 CORS 授权头。

### 新增 / Features

- 增加标准 `/api/.well-known/jwks.json` smoke 校验，确认 RSA JWK 的 `kid`、`alg`、`use`、`n` 和 `e` 字段。
- 增加 API Key 的业务访问、元数据脱敏、MFA/人类会话入口拒绝和撤销后失效检查。
- 增加生产 HTTPS、HSTS、CORS 来源和安全头的运行时启动检查。

### 优化 / Performance

- 将跨域预检处理限制在显式允许的来源，避免为跨域请求启用凭据。

### 维护、文档与测试 / Maintenance, Docs & Tests

- 补充 release smoke 的 MFA、JWK、API Key 和资源范围验收边界；非管理员范围矩阵继续由集成测试和真实 HTTP 验收覆盖。
- 更新部署手册、环境变量示例和当前主线发布记录；本节不对应 Git tag 或 GitHub Release。

# Keystone Phoenix 0.3.0

对比范围：`v0.2.0..v0.3.0`　发布日期：2026-11-12

## 修复

- 完善认证会话、refresh token 轮换、退出登录、权限校验、数据范围和生产运行时边界。
- 修复上传下载、数据库故障恢复、重复迁移、备份恢复、定时任务异常退出和无效路由参数处理。
- 修复 Elixir 1.20 依赖编译 warning，以及预期调度任务终止产生的 warning。

## 新增

- 增加完整的 LiveView 管理后台，覆盖账号、组织、角色、菜单、配置、字典、公告、定时任务和运行监控。
- 新增表格分页、状态徽标、无障碍语义、错误反馈和响应式窄屏布局。
- 新增共享模态框交互。管理表格默认进入查询页面，新增和编辑表单在模态框中完成。

## 优化

- 统一管理后台导航、页面标题、状态表达和表格操作层级，采用正式的产品文案和现代化视觉样式。
- 优化连接池、在线会话、任务列表和监控数据的分页与 Telemetry 指标。

## 调整

- Dockerfile 默认使用 Docker Hub、Hex 和 Debian 官方镜像源；本地构建可显式传入镜像参数切换源。
- 运行时镜像使用非 root 用户，并保留健康检查、TLS 校验和启动可写性检查。

## 构建

- 后续 GitHub Actions 仅在 `vX.Y.Z` 正式版本标签发布时，将镜像推送到 `ghcr.io/bruceblink/keystone-phoenix`，并只生成相同的 `vX.Y.Z` 镜像标签。
- 发布镜像生成 SBOM 和 provenance，并使用 Cosign keyless 签名；发布烟测覆盖迁移、认证、文件、持久化、备份恢复和数据库故障恢复。
- 本地 `linux/arm64` 生产镜像 smoke 和 macOS Chrome 真实窗口验收均已通过。生产容器使用独立 PostgreSQL 18 和 `localhost:4001`，覆盖登录、管理员概览、部门查询与新增模态框、运行监控、退出登录及 `390×844` 窄屏无横向溢出。

