# Keystone Phoenix 开发计划

鉴权与授权统一架构见 [`08-auth-authorization-parity-architecture.md`](08-auth-authorization-parity-architecture.md)。本文件同时记录 Phoenix 本地执行顺序和与 Keystone Native 的跨项目验收要求。

## 1.0 发布目标与后续维护

目标已完成。Native、Phoenix 和 admin-web 的 `v1.0.0` 标签与 GitHub Release 已发布，Phoenix 的发布工作流已通过测试、LiveView integration、镜像构建、Cosign、smoke 和 Release 创建。完整证据见 [`1.0-release-candidate.md`](1.0-release-candidate.md)。

1.0 范围内，同一份 admin-web 对两套后端的已支持功能保持接口和可见行为一致；Phoenix LiveView 以 admin-web 为页面和交互基准。Native 1.0 发布后停止新增业务功能，继续修复缺陷、安全问题和依赖兼容问题；后续新功能主要由 Phoenix 开发。共享接口继续保持兼容。

当前主线版本已经进入 1.0 发布后的维护和 Phoenix 后续开发阶段。公网 OIDC、浏览器或硬件 Passkey、生产 CSRF/Cookie、多节点恢复、生产 TLS/代理链、生产数据恢复和发布窗口检查需要在目标环境单独执行。这些检查不改变已完成的 1.0.0 Release 资产状态。

Render 部署不属于 1.0.0 发布范围。此前的临时 Render 服务因外部 Neon 连接失败未上线，相关 Blueprint 已从仓库移除。

## 当前执行路线（2026-12-11，S0—S7）

本节是 2026-12-11 代码审查后的唯一现行开发顺序。取代历史 K0—K5 的执行优先级，但保留原有跨项目接口契约、验收义务和历史证据。S0—S7 是开发阶段，不是 Release 版本号。版本号、Tag、历史 Release 及发布工作流不作为本轮研发的前置条件，不擅自修改或重复发布。

### 发行路线

开发阶段编号与语义化发行版本分开管理；[Release 发布规范](release-policy.md) 为版本、门禁、失败状态、资产和发布职责的唯一权威规范。[v1.1.6 发行说明](14-release-v1.1.6.md) 记录正式发布范围及证据。以 GitHub Release 及已验收摘要判断实际发行，不以源码版本或 main 部署判断。

- v1.1.6（已发布）：S0、S1.1、S1.2 及已验收的 S1.3 删除保护首个切片；已合并的 Neon 优化与锁定依赖安全更新一并交付。
- v1.1.7：目标完成 S1.3、S1.4；v1.1.8：目标完成 S2 会话与事务一致性。两者均为计划版本，可按安全紧迫程度拆分补丁。
- v1.2.0：目标 S3 统一认证授权与 S4 ForgeLab 身份接入；v1.3.0：目标 S5 管理页面；v1.4.0：目标 S6 资源治理；v1.5.0：目标 S7 生产可靠性。只有兼容功能新增才采用 MINOR；单纯修复可继续 PATCH，公共接口不兼容才考虑 MAJOR。安全修复不等待整个路线完成。
- 主线 CI 与 Fly.io 持续部署保持现状；正式发行继续由稳定版本 Tag 触发，生产按同一签名摘要部署的改造留待 S7 独立验收。

### 审查基线和证据边界

- 审查主线：[`e5c089ba5c80d046d1bc40f3f53c00c2476d3c91`](https://github.com/bruceblink/keystone-phoenix/commit/e5c089ba5c80d046d1bc40f3f53c00c2476d3c91)。
- 正式发布基线：[v1.1.5](https://github.com/bruceblink/keystone-phoenix/releases/tag/v1.1.5)，[发布 CI](https://github.com/bruceblink/keystone-phoenix/actions/runs/48663595311) 成功。
- 主线 [CI 48666534743](https://github.com/bruceblink/keystone-phoenix/actions/runs/48666534743)：默认测试 523 项、集成测试 214 项通过；默认测试覆盖率 61.44%；Hex 审计、严格编译、格式、源码行数、JS 测试及 Fly.io 部署通过。
- [PR #8](https://github.com/bruceblink/keystone-phoenix/pull/8) 多角色快照：head `1c5fb23398520efe273252d27beeeea0bd662a90`，[CI 48681602330](https://github.com/bruceblink/keystone-phoenix/actions/runs/48681602330) 成功，527 项默认测试、214 项集成测试通过，默认覆盖率 61.50%；审查时尚未合并。
- [PR #9](https://github.com/bruceblink/keystone-phoenix/pull/9) 会话到期竞争：head `8fb6cac5cd773650d19e677c90edfddf52f918da`，[CI 48682084693](https://github.com/bruceblink/keystone-phoenix/actions/runs/48682084693) 未通过格式门禁，尚无新增并发用例的真实结果。
- 审查读取完整 Git 文件树（553 个文件）、关键源码、架构规范和 CI 日志；并非逐行安全审计、渗透测试或生产认证。已确认的静态缺陷、待复现风险、已实现、已合并、已验收必须分别记录。

### 约束与验收规则

1. 保留 Elixir 1.20、Erlang/OTP 29、Phoenix、LiveView、PostgreSQL 18、ETS 可重建本地缓存；不重新引入 Redis，不进行微服务拆分或全量重写。
2. REST、LiveView 与领域服务使用相同的认证主体、权限、数据范围、敏感操作策略及业务错误码；管理员能力不得替代资源范围。Native 继续维护接口兼容，不新增 Native 业务功能。
3. ForgeLab 只使用 Keystone 身份与授权服务；保持浏览器本地实验边界。支付和远程实验执行不在本路线范围。
4. 保留所有源码文件不超过 600 行、严格编译、格式、JS、默认测试覆盖率至少 60%、完整集成测试和锁定依赖安全审计门禁。文档类变更不触发 CI；纯文档 PR 检查 diff、链接、结构和事实准确性。不得把跳过文档 CI 表述为代码测试成功。
5. 代码 PR 应先复现或定义明确回归条件，再执行最小修复。合并前核对精确 head、当前 main、完整 CI 和未解决的审查意见；基线代码或依赖变化必须重新验收。只有文档变化时可复用相同非文档文件树的 CI 证据，并记录等价性。优先 Rebase；包含已验证合并提交且不适合 Rebase 时使用 Squash。合并后核验远端源分支已删除、主线 CI 和实际部署结果。
6. 同一文件和功能不得存在并行写入者。与现有 GitHub 项目维护任务协调；不覆盖其他执行者的提交，不修改发布交接。未通过的测试不能跳过、固定种子掩盖或降低断言。
7. 只在实际证据齐备后勾选验收项。独立 PostgreSQL 连接、真实浏览器、外部 IdP、硬件 Passkey、生产代理链及恢复实验均须按实际执行环境记录，不能以静态审查或单元测试替代。
8. 先完成 S0，再依 S1—S7 顺序推进。安全阻塞优先；独立准备可以提前进行，但不能以新任务掩盖未验收前置任务。每轮更新本节状态及证据，历史章节只用于追溯。

### 审查问题登记（KP-008—KP-020）

- **KP-008，P0，S1：角色分配权限与写入解释不一致。** [PolicyStore](../lib/keystone_phoenix/authz/policy_store.ex)、[User.Authorization](../lib/keystone_phoenix/user/authorization.ex)、[User](../lib/keystone_phoenix/user.ex)、[NativeContract](../lib/keystone_phoenix_web/native_contract.ex)。已确认字符串角色编码和清空语义与 UUID/列表检查不一致；外部端到端越权影响待复现。统一角色变更意图、规范化和授权，所有实际关联变更须有 role:assign。
- **KP-009，P0，S1：LiveView 管理员无范围读取。** [AdminSupport](../lib/keystone_phoenix_web/live/admin_support.ex)、[AdminReadSupport](../lib/keystone_phoenix_web/live/admin_read_support.ex)、[LoginEvents](../lib/keystone_phoenix_web/live/login_events.ex)。已确认部分读取按 admin_socket? 走无主体查询；使用统一动作权限和数据范围，保留真实全域管理员能力，验证受限管理员跨入口一致性。
- **KP-010，P1，S2：权限版本并发更新。** [User](../lib/keystone_phoenix/user.ex)。已确认基于旧版本加一且部门变化未明确纳入；数据库原子递增、用户行锁及单调版本，验证两个独立事务及旧令牌失效。
- **KP-011，P1，S2：会话撤销事务和错误语义。** [Session](../lib/keystone_phoenix/auth/session.ex)。已确认部分撤销非原子、吞掉错误或在账号提交后处理；统一事务、锁序、回滚与失败响应，撤销会话及刷新族必须可证明。
- **KP-012，P1，S0/S2：刷新和浏览器恢复到期竞争。** [Session](../lib/keystone_phoenix/auth/session.ex)、[BrowserSession](../lib/keystone_phoenix/auth/browser_session.ex)。PR #9 未验收；锁后和签发/写入边界重新检查时钟、JWT、数据库空闲和绝对期限，保留重用策略。
- **KP-013，P1，S1：多角色管理员保护。** [User](../lib/keystone_phoenix/user.ex)。已确认仅首选 role_id 判断保护；检查真实关联集合及批量事务，覆盖非首选管理员角色、撤销和删除。
- **KP-014，P1，S4：ForgeLab 会话注销跨站请求风险。** [ForgeLabSessionController](../lib/keystone_phoenix_web/controllers/forgelab_session_controller.ex)。GET 修改会话且来源参数不等于请求来源；浏览器复现待完成，读写分离，状态修改使用 CSRF/来源保护，保持已登记 origin 和 postMessage 精确目标。
- **KP-015，P1，S1：角色关联存储故障回退旧权限。** [Principal](../lib/keystone_phoenix/authz/principal.ex)、[RoleAccess](../lib/keystone_phoenix/menu/role_access.ex)、[Authz](../lib/keystone_phoenix/authz.ex)。已确认异常与真实空集合混淆；故障时默认拒绝并保留 unavailable 语义，仅在合法兼容条件下回退。
- **KP-016，P1，S3：敏感操作策略分散。** REST 和 LiveView 各自维护 MFA 清单；差异矩阵待专项验收。统一权限、范围、凭据类型、MFA 条件、近期认证期限和错误码。
- **KP-017，P2，S6：用户展示 N+1 查询。** [Presentation](../lib/keystone_phoenix/user/presentation.ex)。已确认重复角色和逐用户关联查询；先测量查询数量/延迟，再批量加载及映射，保持顺序、分页和 DTO。
- **KP-018，P2，S7：任务调度为单节点互斥。** [Scheduler](../lib/keystone_phoenix/job/scheduler.ex)、[Lock](../lib/keystone_phoenix/job/lock.ex)。当前为明确架构边界；多实例前设计 PostgreSQL 持久触发、执行权和恢复，不引入 Redis，不承诺无条件 exactly-once。
- **KP-019，P2，S7：高风险审计持久性。** [OperationEvent](../lib/keystone_phoenix/log/operation_event.ex)。后台审计可能丢失，已确认设计风险；高风险安全操作采用事务记录或 Transactional Outbox，验证故障、幂等和恢复。
- **KP-020，P2，S6：文件生命周期和 Excel 资源预算。** [Upload](../lib/keystone_phoenix/upload.ex)、[Excel](../lib/keystone_phoenix/excel.ex)。头像路径映射问题已确认；解压、行列和内存压力待实验。统一路径/所有权、清理、资源预算和有界导入导出。

### S0｜现有 PR 收敛（已验收）

- [x] 核验当前主线、正式版本及主线 CI。
- [x] PR #8 同步最新主线，完整 CI 527 + 214 项通过，默认覆盖率 61.50%。
- [x] PR #8 已合并，源分支已删除；合并提交 `2a56c80bfd5ca517a3aaa002459dfecc1b400d69`。合并前仅开发计划文档变化，复用精确 head 的完整 CI 证据。
- [x] PR #8 合并后的 [主线 CI 48684684637](https://github.com/bruceblink/keystone-phoenix/actions/runs/48684684637) 成功：527 项默认测试、214 项集成测试通过，默认覆盖率 61.45%，Fly.io 部署通过。
- [x] PR #9 按真实 Formatter 差异修复测试格式，并同步 PR #8 合并后的主线；两项变更源码无重叠。新增并发测试仍须真实执行。
- [x] PR #9 精确 head `e7154105370ed49a424dee0e4e883e1b0e360022` 的 [CI 48684825731](https://github.com/bruceblink/keystone-phoenix/actions/runs/48684825731) 成功：529 项默认测试（含两项新增独立 PostgreSQL 连接锁等待测试）、214 项集成测试通过，默认覆盖率 61.54%；安全审计、严格编译、格式、源码行数和 JS 门禁均通过。
- [x] PR #9 已 Squash 合并，合并提交 `e8e8d4fa6759b51c1c80dcc233da330c146cb48a`；确认源分支删除，远端仅剩 main，无开放 PR。
- [x] PR #9 合并后的 [主线 CI 48688407786](https://github.com/bruceblink/keystone-phoenix/actions/runs/48688407786) 完整复验成功，529 项默认测试、214 项集成测试通过，默认覆盖率 61.49%，Fly.io 部署成功；S0 退出门禁满足。后续主线仅增加验收文档。

退出门禁：两个 PR 均完成实际验收与合并；没有未解决的实质缺陷。记录独立连接竞争测试和主线实际证据。

### S1｜授权安全边界（P0 优先，进行中）

- [x] S1.1 / KP-008：统一角色变更意图。区分 absent、preserve、replace、clear，支持规范角色编码列表/字符串和兼容 UUID；无 role:assign 时拒绝任何实际关联变更，包括清空。输入格式错误不得解释为清空。三入口同一授权结果，数据库写入失败不改变关系。
- [x] S1.2 / KP-009：删除 LiveView 无主体管理员读取旁路；受保护管理查询、详情、分页、导出及异步加载使用主体和资源范围。受限 permission:manage 与全域管理员回归通过；2026-12-13 完成主线测试及 Fly.io 部署验收，详见下方最终验收记录。
- [ ] S1.3 / KP-013：首选与非首选管理员角色保护一致；批量删除原子回滚。
- [ ] S1.4 / KP-015：统一关联查询的成功空集和故障语义；失败不能触发兼容权限回退，区分 deny 与 unavailable。

S1.1 实施记录：领域层 RoleChange 解析一次，授权与实际写入共享 intent；更新时显式替换或清空一律要求 role:assign（即使值未变化），创建无角色账号不增加权限要求。roleCodes null 或缺省保持更新语义；存在 roleCodes 时优先于旧 roleId，保留时不写入旧字段。兼容空字符串与表单空值清空，拒绝非字符串数组元素、非法类型。REST、LiveView 和导入复用领域授权。REST 创建入口先调用同一领域授权检查，保持既有 HTTP 403 优先于身份字段校验的契约；领域写入仍独立检查权限。

- [x] [PR #12](https://github.com/bruceblink/keystone-phoenix/pull/12) 完整 CI [48704914497](https://github.com/bruceblink/keystone-phoenix/actions/runs/48704914497) 成功：533 项默认测试、214 项集成测试通过，默认覆盖率 61.53%；安全审计、严格编译、格式、源码行数和 JS 门禁均通过。修复了早期 CI 的格式问题与授权/身份字段校验顺序回归。
- [x] Rebase 合并提交 `1b387d3e6d3185d1f8445fa14ed692d1f7717446`；已核验源分支删除、无开放 PR。
- [x] 合并后的 [主线 CI 48707678201](https://github.com/bruceblink/keystone-phoenix/actions/runs/48707678201) 及 Fly.io 部署成功，533 项默认测试、214 项集成测试通过，默认覆盖率 61.53%；S1.1 已完成主线验收。

S1.2 首个切片（PR #14 已合并）：取消登录初始化、列表/分页、组织目录、审计读取、面板访问和监控事件中的管理员读取旁路，保留领域查询的数据范围与明确权限。专项回归覆盖受限 permission:manage 与仅有 permission:manage 的全域主体。PR #14 [CI 48783055618](https://github.com/bruceblink/keystone-phoenix/actions/runs/48783055618) 535 项默认测试、214 项集成测试通过，默认覆盖率 61.33%；Rebase 合并提交 `a1e522058105e14443d93cf8ac05ef87df82830e`，源分支已删除。主线 [CI 48794070028](https://github.com/bruceblink/keystone-phoenix/actions/runs/48794070028) 完整复验和 Fly.io 部署成功：535 项默认测试、214 项集成测试通过，默认覆盖率 61.35%。

S1.2 第二个切片（PR #15 已合并）：任务完成消息仅消费当前登录登记的请求，注销和新登录清空登记，重复或旧会话消息不触发刷新；当前登记消息在处理前通过真实会话认证守卫；按当前主体读取任务分页、选中任务及日志，权限拒绝清除旧数据。角色成员详情/分页/写入后刷新统一检查 role:read、角色全局范围和目标存在性，角色编辑菜单目录不再使用管理员旁路。新增 OWNER 与全局资源范围的回归测试。CI 48797096666：539 项默认测试通过，集成测试 213/214，失败为既有 OWNER 任务完成自动刷新行为。修复未选择任务时按本次完成的任务 ID 查询授权日志，保持选中详情优先刷新，保留原集成测试断言并新增无详情场景的同主体其他任务/外部主体日志隔离测试。PR #15 [CI 48802588918](https://github.com/bruceblink/keystone-phoenix/actions/runs/48802588918) 成功：540 项默认测试、214 项集成测试通过，默认覆盖率 61.93%；Rebase 合并提交 `1abf1a8cb91aaf78f623e41547e94fa771714d75`，源分支已删除。主线 [CI 48806371912](https://github.com/bruceblink/keystone-phoenix/actions/runs/48806371912) 完整复验和 Fly.io 部署成功：540 项默认测试、214 项集成测试通过，默认覆盖率 61.94%。

S1.2 第三个切片（PR #16 已合并）：用户与部门编辑详情的页面缓存只用于选择目标；每次打开详情必须重新检查 read 权限，在主体数据范围内查询最新目标并映射表单。范围外或已删除目标按不存在处理，移除对应缓存行、清空旧表单及关闭编辑窗口；存储故障不作为授权成功。新增真实数据库的用户部门变化、部门子树移出范围回归。PR #16 [CI 48807135384](https://github.com/bruceblink/keystone-phoenix/actions/runs/48807135384) 成功：542 项默认测试、214 项集成测试通过，默认覆盖率 62.24%；Rebase 合并提交 `54abe9cd53698ca12429ff6d5d398e5facd9fbaa`，源分支已删除。主线 [CI 48810879061](https://github.com/bruceblink/keystone-phoenix/actions/runs/48810879061) 完整复验和 Fly.io 部署成功：542 项默认测试、214 项集成测试通过，默认覆盖率 62.21%。

S1.2 第四个切片（PR #17 已合并）：公告、配置、岗位、字典类型和数据、角色及菜单编辑窗口统一通过当前主体授权的领域查询重新加载详情；缓存只负责选择目标。权限或数据范围拒绝清除不可见缓存，目标消失时清除目标行与旧表单。新增 OWNER 公告所有者变更、全局资源范围拒绝和配置详情变更回归；CI 48811730451 已通过依赖审计和严格编译，仅格式门禁失败；按实际 Formatter 输出修复 ResourceDetails 资源映射与测试函数头，未改变授权逻辑和测试断言。PR #17 [CI 48814552523](https://github.com/bruceblink/keystone-phoenix/actions/runs/48814552523) 成功：545 项默认测试、214 项集成测试通过，默认覆盖率 62.68%；Rebase 合并提交 `e8761c1077d93b63c44f477377879a95cb5e7517`，源分支已删除。主线 [CI 48815848009](https://github.com/bruceblink/keystone-phoenix/actions/runs/48815848009) 完整复验及 Fly.io 部署成功：545 项默认测试、214 项集成测试通过，默认覆盖率 62.68%。

S1.2 第五个切片（PR #18 已合并）：共享用户导出服务调用领域层 list_users_for_export，每页检查精确 user:export 权限并执行用户数据范围过滤，使用结果型分页避免授权拒绝时生成部分工作簿。移除重复的无主体关联名称补充查询。用户列表、授权详情与导出统一限制创建者及修改者名称为当前主体可见用户；保留已授权记录本身的部门、岗位、角色显示标签和既有 ID 字段，不新增全局资源目录权限或变更 Excel 列契约。回归覆盖仅 permission:manage/user:read 不得导出、仅 user:export 的受限用户可以导出、范围外审计关联名称为空。岗位、角色及审计日志导出已核对领域授权查询。[PR #18](https://github.com/bruceblink/keystone-phoenix/pull/18) [CI 48817721226](https://github.com/bruceblink/keystone-phoenix/actions/runs/48817721226) 成功：547 项默认测试、214 项集成测试通过，默认覆盖率 62.79%；Rebase 合并提交 `88a6eb8b31f7ff555705a56c8ddb4ba111f2a8da`，源分支已删除。主线 [CI 48818957997](https://github.com/bruceblink/keystone-phoenix/actions/runs/48818957997) 默认测试 547 项、集成测试 214 项通过，覆盖率 62.79%；Fly.io 部署成功。

S1.2 第六个切片（PR #19 已合并）：角色成员完整字段投影使用成员查询的同一主体范围，保留现有 identity 最小字段模式及 HTTP ID/分页契约；角色成员选择、分页和写入后刷新复用失败处理，授权拒绝、授权不可用、目标不存在时清除旧成员、总数、页码及选中角色，并在角色页面显示错误；仅明确的临时服务故障允许同一角色保留旧成员以便重试。增加受限主体关联名称、两栏正向分页、拒绝及软删除目标回归，完整 S1.2 不提前勾选。 PR #19 [CI 48821306542](https://github.com/bruceblink/keystone-phoenix/actions/runs/48821306542) 因 Hex 安全审计检测到 Decimal 3.2.0 的 [CVE-2026-137152](https://osv.dev/vulnerability/EEF-CVE-2026-137152) 而失败；编译与测试未执行。优先升级锁定的 Decimal 至 3.2.1，使用 Hex 官方 API 与包归档独立核验内外 SHA-256，保持其余依赖、依赖审计和全部门禁不变；[CI 48876390916](https://github.com/bruceblink/keystone-phoenix/actions/runs/48876390916) 已通过依赖解析与锁文件稳定性检查，Decimal 不再出现在审计结果中；但新增 HPAX 1.1.0 的 CVE-2026-129527、CVE-2026-139970、CVE-2026-144493 三项安全公告。逐一核对当前锁文件的 35 个 Hex 包，确认仅 HPAX 尚存在公告；按官方修复范围升级至 1.1.1，独立核验官方包内外 SHA-256，无新增传递依赖。保留 Bandit 及其他锁定依赖、审计门禁和完整测试。[PR #19](https://github.com/bruceblink/keystone-phoenix/pull/19) [CI 48876662413](https://github.com/bruceblink/keystone-phoenix/actions/runs/48876662413) 全部成功：548 项默认测试、215 项集成测试通过，覆盖率 62.83%；Rebase 合并提交 `4f77ad528ecc7f87be4b7c80149052d4755cdab6`，源分支已删除；[主线 CI 48878426248](https://github.com/bruceblink/keystone-phoenix/actions/runs/48878426248) 完整复验及 Fly.io 部署成功：548 项默认测试、215 项集成测试通过，覆盖率 62.82%。

S1.2 第七个切片（待 CI）：统一用户、部门、菜单、岗位、角色列表在明确授权拒绝、授权缺失或授权不可用时的缓存清理，保留普通读取故障的重试与岗位部分成功反馈；角色目录失败阻止使用旧目录修改角色，成功重读恢复目录状态。清理相关分页、总数、选择和编辑状态，保留其他资源及筛选条件。真实数据库权限/范围拒绝回归、共享失败分类与成功空列表回归；不将尚未区分的存储故障语义视为已完成 S1.4，不提前勾选 S1.2。CI 48907623072 仅格式门禁失败，已按实际输出修复；CI 48908543418 通过严格编译、格式和安全审计，默认测试 551/552，失败为既有最小 socket 缺少分页字段，且原断言要求权限拒绝保留旧角色列表。清理逻辑支持缺省分页状态，并将原拒绝回归改为清空缓存、保留稳定错误码；保留普通读取故障及真实 PostgreSQL 部分成功回归，等待新 head 完整验收。

S1.2 第七个切片验收补记：PR #20 已合并至 `f686c93897d6c33b259467a5165cf8fdd47d2f0f`；后续主线 `39a431919e6763c155edf85b95b0b5206dbc1934` 的 [CI 48927496645](https://github.com/bruceblink/keystone-phoenix/actions/runs/48927496645) 完整测试、安全审计、格式及 Fly.io 部署均成功。原“待 CI”记录仅表示当时状态。

S1.2 第八个切片（待 CI）：配置、公告分页及写后刷新读取失败统一复用 ReadFailure；明确授权拒绝或授权不可用时清空旧列表、总数、分页、关联编辑和公告选择，不清空其他资源或筛选；普通服务读取失败保留既有重试语义。新增真实数据库授权拒绝和共享失败分类回归。初次 CI 48929318903 已通过锁定依赖安全审计和严格编译，仅 Formatter 门禁失败；根据实际输出修复两处格式，未修改授权逻辑或断言。等待精确提交完整 CI、审查和合并后的主线复验；不提前关闭 S1.2。

S1.2 第八个切片验收补记：[PR #23](https://github.com/bruceblink/keystone-phoenix/pull/23) 精确 head `101475bcc33aa42a0b7e4e3172a8a8a09c592fab` 的 [CI 48929435761](https://github.com/bruceblink/keystone-phoenix/actions/runs/48929435761) 成功。实际使用 Merge Commit 合并至 `e5837536338a3f5a1368791a2ea2bb2b034b69e1`，源分支已删除；[主线 CI 48937653870](https://github.com/bruceblink/keystone-phoenix/actions/runs/48937653870) 完整复验及 Fly.io 部署成功。不改写历史合并提交。

S1.2 第九个切片（待 CI）：字典类型和条目共享 dictionary:read 及全局范围，统一明确授权失败后的缓存、选择、表单、分页和总数清理。刷新、选择、筛选、分页及写后刷新使用现有带主体的领域查询返回具体授权错误；移除仅对字典读事件的重复布尔权限预检，保留已登录检查和选择目标必须来自现有目录的约束。字典详情拒绝复用同一清理规则。保留普通服务故障重试及其他面板状态；新增真实数据库权限、范围、恢复和错误分类回归。初次 CI 48941856151 通过锁定依赖安全审计和严格编译，仅新增测试文件两处 Formatter 格式未通过；按实际日志修复，不改变断言。等待精确 head 完整 CI、审查及主线复验；不提前关闭 S1.2。

S1.2 第九个切片验收补记：[PR #24](https://github.com/bruceblink/keystone-phoenix/pull/24) 精确 head `80e52205db477bbf1682ef9e0a53f8400f7e6b3e` 的 [CI 48941993160](https://github.com/bruceblink/keystone-phoenix/actions/runs/48941993160) 成功：565 项默认测试、215 项集成测试，覆盖率 63.57%。Rebase 合并至 `bfca79a2d3c78f35baa80d89c490c2d4abbafcdb`，源分支已删除；[主线 CI 48945079509](https://github.com/bruceblink/keystone-phoenix/actions/runs/48945079509) 主线复验及 Fly.io 部署尚未结束；本切片仅作独立准备，不允许在前序门禁未通过时合并。

S1.2 第十个切片（待 CI）：登录日志与操作审计的单独读取由领域授权返回明确拒绝，不将缺少权限解释为成功空页；独立清理对应列表、总数及分页，保留另一类日志数据和筛选。合并刷新独立处理两类结果，保留单侧授权成功与普通故障语义；深链接普通读取故障保持原请求页码和既有空态反馈，明确授权失败重置缓存页码，不推送被拒绝的分页地址。新增真实 PostgreSQL 权限/范围拒绝、单侧刷新与恢复回归。初次 CI 48945549462 通过依赖安全审计和严格编译，两个文件共七处 Formatter 格式未通过；按实际日志修复，不改变授权逻辑及测试断言。必须完成前序主线验收及当前精确 head 全部门禁后再合并；不提前关闭 S1.2。

S1.2 第十个切片验收补记：[PR #25](https://github.com/bruceblink/keystone-phoenix/pull/25) 精确 head `7319812f37dddb7b9cc4d92398e292a24fea100a` 的 [CI 48945672603](https://github.com/bruceblink/keystone-phoenix/actions/runs/48945672603) 成功：569 项默认测试、215 项集成测试，覆盖率 63.84%。Rebase 合并至 `8768ad7ebdeedf672f82e0b63cec60f44fe99797`，源分支已删除；[主线 CI 48949313983](https://github.com/bruceblink/keystone-phoenix/actions/runs/48949313983) 主线复验及 Fly.io 部署尚未结束；本切片仅作独立准备，不允许在前序门禁未通过时合并。

S1.2 第十一个切片（待 CI）：任务列表、详情、日志刷新/分页、深链接和异步完成统一明确授权拒绝的缓存清理；任务日志读取先通过当前主体的任务详情查询，再查询同范围日志，防止 OWNER 范围内目标不可见但保留旧详情。单个目标 not_found 仅移除目标旧行、选择、详情及关联表单，保留同步详情重试 ID 和其他可见任务；普通读取失败维持既有重试行为。不改变 REST、调度执行语义或单节点边界。新增权限/范围拒绝、真实 PostgreSQL 所有者变更及普通失败回归。初次 CI 48949677861 已通过依赖安全审计与严格编译，三文件 Formatter 门禁失败；按实际日志修复格式。静态复核同时补充两处边界：已有匹配缓存页码的深链接仍须重核当前任务范围，异步列表明确授权拒绝后不再读取日志；追加同一 OWNER 转移用例中的深链接断言，保留原断言。先前主线与本 PR 精确 head 全部门禁通过后才能合并，S1.2 不提前关闭。

S1.2 第十一个切片验收补记：[PR #26](https://github.com/bruceblink/keystone-phoenix/pull/26) 精确 head `91f0e08d4e6fb7769ed0e7cda93bbe204725c290` 的 [CI 48949847350](https://github.com/bruceblink/keystone-phoenix/actions/runs/48949847350) 成功：572 项默认测试、215 项集成测试，覆盖率 64.21%。Rebase 合并至 `b5dd9eaa6f5e5d85d76fdbcef2e0a0912cb6e604`，源分支已删除；[主线 CI 48951138959](https://github.com/bruceblink/keystone-phoenix/actions/runs/48951138959) 主线复验及 Fly.io 部署尚未结束；本切片仅作独立准备，不允许在前序门禁未通过时合并。

S1.2 第十二个切片（待 CI）：API Key 列表刷新、筛选、分页及到期重读统一保留领域本人权限与数据范围授权结果；明确授权拒绝或授权不可用时清空旧元数据、总数、页码、创建表单、一次性明文和到期计时器；保留其他面板状态、原筛选条件、普通读取故障重试、分页回退专用错误码及现有写入权限。拒绝旧或空计时令牌，不在普通全状态到期更新中额外发起 SQL 查询。新增真实 PostgreSQL 权限及范围拒绝、恢复后仅本人元数据、计时消息隔离和失败分类回归。此切片不修改签发/轮换事务、写入成功但列表读取失败时的一次性响应策略、HTTP 契约或 MFA 策略；监控分项边界留待后续切片。先完成前序主线验收及当前精确 head 全部门禁再合并，S1.2 不提前关闭。

S1.2 第十二个切片验收补记：[PR #27](https://github.com/bruceblink/keystone-phoenix/pull/27) 精确 head `3b24f84670092ed334a748a125856a893de240be` 的 [CI 48951437087](https://github.com/bruceblink/keystone-phoenix/actions/runs/48951437087) 成功：576 项默认测试、215 项集成测试，覆盖率 64.29%。Rebase 合并至 `71337397e1695a5e87c2862f1410122ba33d5d83`，源分支已删除；[主线 CI 48952191962](https://github.com/bruceblink/keystone-phoenix/actions/runs/48952191962) 主线复验及 Fly.io 部署尚未结束；本切片仅作独立准备，不允许在前序门禁未通过时合并。

S1.2 第十三个切片（待 CI）：移除监控快照的无主体查询与布尔管理员旁路，保留兼容调用形状但只接受领域显式授权决策。主机、网络、缓存、在线会话独立处理拒绝、授权不可用与普通采集故障；授权失败清空相应旧值和在线分页，普通失败仅在已有成功数据时标记 stale 并保持旧页。在线页码只在对应读取成功时提交；当前页面撤权后的刷新仍执行拒绝清理，不扩大导航能力。快照仅接受当前监控面板的非空匹配请求令牌，保留真实会话复验与取消语义。新增真实 PostgreSQL 权限、数据范围、授权存储故障及单资源恢复、分页和旧快照隔离回归；不改变 HTTP 契约、采集方式、生产配置或调度。初次 CI 48952650721 通过依赖审计和严格编译，两个文件四处 Formatter 格式未通过；按实际日志修复，不改变授权逻辑及测试断言。不提前关闭 S1.2，前序主线验收及本 PR 精确 head 全部门禁通过后才合并。

S1.2 第十三个切片验收补记：[PR #28](https://github.com/bruceblink/keystone-phoenix/pull/28) 精确 head `400049564e6a6715e37721ff8054dbdb7b170b5c` 的 [CI 48952780228](https://github.com/bruceblink/keystone-phoenix/actions/runs/48952780228) 成功：581 项默认测试、215 项集成测试，覆盖率 64.38%。Rebase 合并至 `1cb56a9b236cb50c8bd727b652587b7731929986`，源分支已删除；[主线 CI 48961177958](https://github.com/bruceblink/keystone-phoenix/actions/runs/48961177958) 完整复验及 Fly.io 部署成功。

S1.2 第十四个切片（待 CI）：初次 CI 48962725073 通过依赖审计，但严格编译因两个 warnings-as-errors 失败：load_users_for_user 默认参数多子句定义不规范，以及 load_all 的默认参数未使用。按 Elixir 编译器提示修正函数头和私有函数签名，不改变测试断言。第二次 CI 48962967611 仅因 authorize_self 移除管理员旁路后留下未使用 Principal alias 而未通过严格编译，已移除该 alias。CI 48963265761 的严格编译通过，Formatter 指出 OrganizationData、AdminSupport、ProfileController 和一项测试存在格式差异；已按实际输出修正，不改动断言。CI 48963405257 再次确认 OrganizationData、OrganizationData 回归测试及 panel_access 测试的三处格式差异，已修正前三项；panel_access 测试的 assert 表达式继续按 CI 的缩进提示修正。最终静态审计增加规范 UUID 主体检查：即使请求携带权限快照，缺少合法主体 ID 的空主体也不能调用 LiveView 读接口或生成领域授权 options。第二次静态复核确认 ProfileController 的两个头像分支均使用带主体 get_user/2；本次进一步让 User.Authorization.authorize_self 完全复用 HTTP profile 资源范围，并增加 DEPARTMENT 范围下本人资料拒绝回归。移除 AdminSupport 旧版无主体仪表盘、用户、部门、岗位、角色、菜单、配置、字典、公告及任务读取入口；OrganizationData 对缺少主体或空授权 options 明确拒绝，不再回退到无主体查询。仪表盘初始化、用户/部门列表和角色目录均使用带权限的主体；无主体 panel_access 关闭所有面板。LiveView 与 ProfileController 的个人资料读取及头像更新前读取使用当前主体的 SELF 范围；Role 成员读取目标复核使用带授权 options 的 Role.get_role/2。新增真实 PostgreSQL 个人资料自读、跨主体拒绝、SELF 资源范围拒绝及空 options fail-closed 回归。该切片为 S1.2 最终读取旁路审计，不扩大权限或改变 HTTP 成功响应字段。

S1.2 第十四个切片续审：CI 48964184302 已通过严格编译、格式及 JavaScript 门禁，但默认测试编译因新增断言写法失败，且旧反馈测试使用无主体权限快照。CI 48964995862 指出改用赋值断言后仍有一处 Formatter 差异。按实际格式输出修复，并将测试权限拒绝/业务反馈夹具补充合法主体 ID（原业务断言保持）。为防止读取收敛影响首次改密及历史本人写入契约，将个人资料资源范围检查限定在 profile/2 读取入口，恢复共享 authorize_self 写入契约；写入策略统一仍由 S3 管理。详情读取的五类显式授权失败统一复用 ReadFailure，清理关联表单、列表、总数与分页；个人资料授权失败清除旧表单与密码草稿，普通读取失败保留可重试状态。新增详情与个人资料清理回归。S1.2 不提前关闭；S1.4 的底层角色关联故障分类、S2/S3 的会话/事务并发和敏感写入策略不视为本阶段已完成。

S1.2 最终兼容性复验：CI 48967932937 的安全审计、严格编译、格式、源码行数及 JS 已通过，默认测试 591/593。失败分别为无管理角色的本人资料表单不可用、旧领域测试仍调用无主体 profile/1。保持两项原业务断言：新增 User.Profile 模块，REST profile/2 保留既有 SELF 资源范围检查；已认证人类 LiveView 通过 self_profile/1 由服务端主体推导唯一目标，无需管理角色，不接受目标参数，拒绝 API Key；禁止无主体 profile/1。保留首次改密及已有写入策略，登录资料投影的创建者/修改者名称使用当前主体范围。角色成员 REST 目标读取使用领域授权；角色权限详情、角色编辑的菜单目录及角色成员授权失败统一清理相应缓存，不改变普通故障重试。新增无角色本人资料、服务凭据拒绝和角色目录失效断言。CI 48968496918 通过安全审计和严格编译，仅角色编辑及新增测试两处 Formatter 差异未通过；按实际输出修正。CI 48968653601 已通过全部 597 项默认测试及 64.53% 覆盖率门禁，集成测试 214/215。唯一失败为直接调用 ProfileController.show 的删除目标测试，旧夹具只有用户 ID 而没有已认证角色范围；补充真实已认证主体快照，保留原 HTTP 404/resource_not_found 断言，不放宽领域授权。后续退出验收必须使用当前精确 head，不能用旧成功结果代替；不得提前标记 S1.2 完成。

S1.2 第十四个切片及最终退出验收（2026-12-13，已完成）：

- [x] [PR #29](https://github.com/bruceblink/keystone-phoenix/pull/29) 精确候选 head `f67a8813a1d0903951b1d81d304c414885786d0d` 的 [CI 48969334387](https://github.com/bruceblink/keystone-phoenix/actions/runs/48969334387) 完整通过：597 项默认测试、215 项集成测试、64.53% 覆盖率（门禁 60%）；依赖安全审计、严格编译、格式、源码行数和 JS 均通过。
- [x] Rebase 合并至 `2859af3f9a553096cf5ad486ad79fc07d4020abf`，无未解决的内联审查意见或变更请求，源分支删除；[合并前审计](https://github.com/bruceblink/keystone-phoenix/pull/29#issuecomment-7662678277)。
- [x] [主线 CI 49044881482](https://github.com/bruceblink/keystone-phoenix/actions/runs/49044881482) 对上述合并 SHA 完整复验成功：597 项默认测试、215 项集成测试、64.53% 覆盖率，Fly.io deploy-fly 作业成功（2026-12-13 08:25:33 UTC+8）。本次为工作流部署验收，不替代独立生产渗透、真实浏览器、外部 IdP 或多节点恢复实验。
- [x] 前序 13 个切片 PR #14、#15、#16、#17、#18、#19、#20、#23、#24、#25、#26、#27、#28 的主线测试与 Fly.io 部署均已核验成功；历史“待 CI”“部署尚未结束”保留为当时执行记录，以本最终验收为准。
- [x] 阶段行为边界：管理列表、详情、分页、导出、异步任务和监控采用当前主体及资源范围；明确授权拒绝清理旧数据，普通存储故障保留既有重试机制；本人资料是经认证人类会话的固定主体入口，不允许客户端选择目标或 API Key 调用，REST 保持既有资源范围策略。最终 CI 保留无角色用户本人资料、HTTP 404、受限主体和授权拒绝回归。

S1.2 / KP-009 正式关闭。此结论不意味着 S1 整体、KP-013、KP-015、S2 或 S3 已完成。角色关联存储故障的完整分类、跨事务授权一致性、会话撤销失败传播及敏感操作策略仍由后续阶段验收。本文档变更不修改非文档文件，复用相同代码树的上述主线 CI 与部署证据，不额外运行或声称运行代码 CI。

S1.3 首个切片：[PR #31](https://github.com/bruceblink/keystone-phoenix/pull/31) 精确 head `8802a0fbee7d501e44831924cba90a428fd208b0` 的 [CI 49045745192](https://github.com/bruceblink/keystone-phoenix/actions/runs/49045745192) 完整通过：599 项默认测试、216 项集成测试、64.57% 覆盖率。Rebase 合并至 `3bf3a2360461899b90417a5cc07ac6824305483c`；[主线 CI 49046922398](https://github.com/bruceblink/keystone-phoenix/actions/runs/49046922398) 以实际结果为准。检查系统 admin 角色的首选字段与真实关联并集，删除批次先验证全部目标；增加领域、REST 和 LiveView 回归。纳入 v1.1.6 候选，角色撤销保护及会话并发一致性仍待后续审查，不能提前勾选 S1.3。

S1.3 第二个切片：[PR #34](https://github.com/bruceblink/keystone-phoenix/pull/34) 精确 head `fd905d6e54194d5626d7c19ca5a160f172483c4a` 的 [CI 49055349243](https://github.com/bruceblink/keystone-phoenix/actions/runs/49055349243) 成功，本地精确代码树 `256e7f691331e064c5fedd8e75676d151cc84a30` 完成 603 项默认测试、216 项集成测试及 5 项 JavaScript 测试，默认测试覆盖率 64.60%。v1.1.6 正式发布后 Rebase 合并至 `af2f97f671b751507203d2971e4d27e00fec88f3`，源分支已删除。[主线 CI 49062846793](https://github.com/bruceblink/keystone-phoenix/actions/runs/49062846793) 完整通过：603 项默认测试、216 项集成测试，覆盖率 64.56%，Fly.io 部署成功。删除、停用及会话撤销事务失败回滚，等待锁后重新读取账号，拒绝已删除账号的角色替换。管理员角色显式撤销保护仍待完成，S1.3 不提前关闭，完整权限版本和跨事务授权治理仍由 S2/S3 继续验收。

S1.3 第三个切片（PR #36 已合并，待合并后主线验收）：常规角色管理命令不得移除已有系统 admin 角色关联，以首选字段和规范关联表并集判定保护，停用角色仍受保护。用户编辑的显式替换/清空、指定角色撤销、批量清空以及旧字段替换/追加均在用户行锁内预检结果；混合批次整体拒绝，普通角色仍可操作。历史仅首选字段 admin 的账号不得通过追加普通角色隐式解除保护，也不自动把旧字段补成实际 admin 权限；明确保留或选择 admin 的授权操作可以建立规范关联。撤销不相关角色保持原状态。REST 与 LiveView 复用 role_protected（HTTP 422）。该规则暂不提供管理员降权、交接或回收流程，也不修改已有角色授予权限、系统角色编码/状态管理及跨事务主体授权策略；相关边界另行收敛，不提前关闭 S1.3。

S1.3 第三个切片验收补记：[PR #36](https://github.com/bruceblink/keystone-phoenix/pull/36) 精确 head dbad4335871285583b1bdb933f371a36a1d3d5b0 的 [CI 49065392629](https://github.com/bruceblink/keystone-phoenix/actions/runs/49065392629) 完整成功：608 项默认测试、218 项集成测试、64.61% 覆盖率，本地完整测试结果一致。Rebase 合并至 b438fb09c7d6beed2fb85007e86351d57f9a385b，源分支已删除。[主线 CI 49066717437](https://github.com/bruceblink/keystone-phoenix/actions/runs/49066717437) 以实际结果为准。

S1.3 第四个切片（PR #37 已合并并通过主线验收）：系统管理员角色由种子数据稳定 UUID 或历史 admin 编码识别，常规写命令不得改变为普通编码、停用系统管理员角色或创建/重命名普通角色占用保留 admin 编码。允许恢复已异常的系统角色编码和状态，允许普通显示字段更新；角色更新和删除在事务中重新锁定当前记录，数据范围更新复用保护，状态更新不重写菜单关联。既有角色权限、数据范围和管理员授予/交接策略仍保留，完整治理继续由后续阶段验收；不宣称防止所有管理员失权情形。

S1.3 第四个切片验收补记：[PR #37](https://github.com/bruceblink/keystone-phoenix/pull/37) 已通过完整 [CI 49067110196](https://github.com/bruceblink/keystone-phoenix/actions/runs/49067110196)，611 项默认测试、220 项集成测试通过，覆盖率 64.80%；Rebase 合并至 5a5f3de2b3756bdfe27c03e45b95d1560511a43b，源分支已删除。[主线 CI 49069712705](https://github.com/bruceblink/keystone-phoenix/actions/runs/49069712705) 测试及 Fly.io 部署通过，覆盖率 64.77%。管理员交接等剩余边界另行验收。

S1.4 首个切片（PR #38 已合并，主线复验以实际结果为准）：共享 RoleResolution 区分成功读取空关联与查询失败；Principal 保留关联故障状态，权限快照、旧角色兼容、权限缓存及资源范围检查不能覆盖该状态。领域授权与资源范围入口保留 authorization_unavailable 语义。测试包括正常空关联、非空关联优先、显式不可用主体以及未取得 SQL Sandbox 连接导致的真实 DBConnection 所有权错误。后者不等同于生产 PostgreSQL 查询错误注入；仍需完成菜单、API Key、认证入口和其他错误传播边界，S1.4 不提前关闭。

S1.4 首个切片验收补记：[PR #38](https://github.com/bruceblink/keystone-phoenix/pull/38) 精确提交 d3c9158357a1e115191bd82b5c401742d8859652 的 [CI 49084963194](https://github.com/bruceblink/keystone-phoenix/actions/runs/49084963194) 完整通过，614 项默认、220 项集成测试成功，覆盖率 64.80%；本地完整测试结果一致，覆盖率 64.81%。Rebase 合并至 c8b99491060375a0136f1d9b77d44295eea9559b，源分支已删除。[主线 CI 49085623329](https://github.com/bruceblink/keystone-phoenix/actions/runs/49085623329) 测试及 Fly.io 部署通过。

S1.4 第二个切片（PR #39 已通过完整 CI 并合并，主线复验以实际结果为准）：菜单读取和权限并集复用 RoleResolution，保留规范 Principal 的查询结果；读取失败返回 authorization_unavailable，兼容列表调用方抛出类型化错误而非空列表。菜单过滤入口返回 503；API Key 签发、轮换的事务边界将数据库连接及授权读取异常映射为不可用，认证故障不会作为无效凭据计数，HTTP 返回 503。19 项领域专项、15 项 HTTP 集成专项及 5 项 JavaScript 测试已通过。新增测试使用实际 SQL Sandbox 连接所有权错误和显式故障主体，不能替代事务中途的 PostgreSQL 故障注入及恢复矩阵。Bearer、登录和 LiveView 的其他错误传播仍待收敛，S1.4 不提前关闭。

S1.4 第二个切片验收补记：[PR #39](https://github.com/bruceblink/keystone-phoenix/pull/39) 精确提交 86a81addad8657c2957f9f6598da3f6632f2ae0a 的 [CI 49086238131](https://github.com/bruceblink/keystone-phoenix/actions/runs/49086238131) 完整通过，本地与远端均为 617 项默认、220 项集成，覆盖率 64.85%。Rebase 合并至 3ac5d7d3fc663e2c84efc2d0dacccb7ae36da570，源分支已删除。[主线 CI 49089478525](https://github.com/bruceblink/keystone-phoenix/actions/runs/49089478525) 测试及 Fly.io 部署通过。

S1.4 第三个切片（PR #40 已通过完整 CI 并合并，主线复验以实际结果为准）：共享 Authenticate HTTP 守卫在需要授权时先解析 Principal；保留关联不可用错误，使用 Authz.authorize 决策区分允许、拒绝和不可用。多权限任选其一时保留确定允许优先，无允许且有不可用则返回 503；管理员限制、未登记动作拒绝、批量参数校验及既有数据范围检查保持不变。纯认证入口不额外要求角色读取。5 项守卫专项、25 项真实 HTTP 集成专项已通过。会话存储核验、目标范围二次读取故障、登录和 LiveView 错误传播及真实 PostgreSQL 事务中途故障矩阵仍需独立验收，S1.4 不提前关闭。

S1.4 第三个切片验收补记：[PR #40](https://github.com/bruceblink/keystone-phoenix/pull/40) 精确提交 ea0d79b524acb170cd8ef198860679deb9b052e1 的 [CI 49089833860](https://github.com/bruceblink/keystone-phoenix/actions/runs/49089833860) 完整通过，622 项默认、220 项集成测试成功，远端覆盖率 64.90%，本地 64.93%。Rebase 合并至 4165b14846bc188acfa2a105d4b9b16797de5d74，源分支已删除。[主线 CI 49090880634](https://github.com/bruceblink/keystone-phoenix/actions/runs/49090880634) 测试及 Fly.io 部署通过。

S1.4 第四个切片（PR #41 已通过完整 CI 并合并，主线测试及部署通过）：SessionAccess 提供结构化会话核验结果，非法 UUID、缺失或失效会话返回 invalid_token，连接与 PostgreSQL 查询故障返回 authorization_unavailable；布尔兼容接口默认拒绝。Auth 的 Bearer、会话上下文及 MFA step-up 保留故障分类。LiveView 在会话存储故障时阻止受保护操作、清除连接敏感缓存和本地令牌，保留深链接且不主动撤销共享服务端会话；故障页面不立即依赖数据库读取验证码，提示刷新重试。16 项领域及守卫专项、15 项真实 HTTP 集成专项通过。新增故障测试使用实际 SQL Sandbox 连接所有权错误及本地签名测试令牌；实际 PostgreSQL 事务中途故障矩阵、目标范围二次读取、登录和 LiveView 角色/权限快照查询的错误传播仍待完成。S1.4 不提前关闭。

S1.4 第四个切片验收补记：[PR #41](https://github.com/bruceblink/keystone-phoenix/pull/41) 初始完整验收 622/624 默认测试通过，两项并发刷新断言未取得独立数据库连接。修正连接夹具且保留原业务断言后，精确提交 3c6c3c7f281b093fcde9e60597eada3376468a8d 的 [CI 49092490302](https://github.com/bruceblink/keystone-phoenix/actions/runs/49092490302) 完整通过，624 项默认、220 项集成测试成功，远端覆盖率 64.97%，本地 64.98%。Rebase 合并至 59110acd1fef63add21918696a4ca69664385314，源分支已删除。[主线 CI 49093817777](https://github.com/bruceblink/keystone-phoenix/actions/runs/49093817777) 测试及 Fly.io 部署通过。

S1.4 第五个切片（PR #42 已通过完整 CI 并合并，主线重跑测试和部署成功）：Permission.scope_decision、PolicyStore.scope_decision 与 Authz.authorize_scope 统一目标、启用角色及部门树查询的结构化决策；HTTP Authenticate 守卫传播明确拒绝与不可用状态。已解析的 Principal 保留当前角色解析结果，既有布尔接口继续默认拒绝，正常缺失目标仍交给业务层处理。23 项领域/守卫专项、25 项 HTTP 集成专项通过；补充正常数据范围契约断言后权限测试 8 项通过。初始候选 9bce70745432d112b84f74dc9d4ceb6fe4e35ef9 的 [CI 49094794910](https://github.com/bruceblink/keystone-phoenix/actions/runs/49094794910) 与本地完整复验均通过，624 项默认测试、220 项集成测试，覆盖率均为 64.98%。追加 4 项目标范围故障回归：无 SQL Sandbox 连接时的目标和启用角色读取、组合授权传播，以及成功读取启用角色后释放当前测试连接导致部门树查询失败。部门树回归使用成功读取正向对照及查询遥测确认连接释放和部门查询异常；不修改表结构或共享数据库设置。4 项专项通过，追加回归后的精确提交完整测试和远端 CI 已通过。领域二次授权和列表查询的错误传播、登录/LiveView 权限快照读取及真实 PostgreSQL 事务中途故障恢复仍待验收。不提前关闭 S1.4。

S1.4 第五个切片验收补记：[PR #42](https://github.com/bruceblink/keystone-phoenix/pull/42) 精确提交 5381721a64d3fc54abfc19344325ce0224474027 的 [CI 49097707987](https://github.com/bruceblink/keystone-phoenix/actions/runs/49097707987) 完整通过，628 项默认、220 项集成测试成功，远端覆盖率 65.00%，本地 64.97%。Rebase 合并至 e63bbd93b3feff1a12d1b5501600fdb56e5c3814，源分支已删除。[主线 CI 49098469975](https://github.com/bruceblink/keystone-phoenix/actions/runs/49098469975) 首次运行在集成测试期间取消，默认测试 628 项通过，覆盖率 65.00%，部署跳过；重新运行被取消的测试任务后，测试及 Fly.io 部署均成功。

S1.4 第六个切片（PR #43 已通过完整 CI 并合并，主线复验待核验）：用户写入权限、角色变更权限及目标范围检查、部门写入范围检查、角色分配的目标范围检查改用结构化决策，保留原有明确角色分配权限不足及其他拒绝语义；用户与部门 HTTP 写入错误映射明确区分 403 与 503，通用 LiveView 反馈保留 authorization_unavailable 稳定错误码。新增 5 项领域故障及拒绝回归，其中角色分配回归通过成功资源范围读取后释放当前测试进程的 SQL Sandbox 连接，结合查询遥测证明下游目标读取失败；正向对照通过，不修改生产数据、表结构、权限或共享池配置。61 项领域及反馈专项、33 项 HTTP 集成专项、5 项 JavaScript 测试通过；严格编译、格式、安全审计、600 行源码门禁通过。完整精确提交 CI 与前序主线重跑均已通过。本人资料写入兼容策略、角色元数据授权、LiveView 前置布尔守卫、列表及权限快照查询的故障传播与实际 PostgreSQL 事务中途故障恢复仍需独立验收；不提前关闭 S1.4。

S1.4 第六个切片验收补记：[PR #43](https://github.com/bruceblink/keystone-phoenix/pull/43) 的 [CI 49101032382](https://github.com/bruceblink/keystone-phoenix/actions/runs/49101032382) 与本地完整测试均通过，633 项默认测试、220 项集成测试，覆盖率 65.00%。Rebase 合并至 a87bfc0ceb8a13bd744966a3847013d0176affe6，源分支已删除。[主线 CI 49101769037](https://github.com/bruceblink/keystone-phoenix/actions/runs/49101769037) 测试及 Fly.io 部署通过。

CI 治理第一轮（PR #44 已合并）：基于实际日志审计，CI 49097707987 测试任务约 7 分 19 秒，默认测试和集成测试主体耗时分别为 158.1 秒和 234.3 秒；CI 49098469975 首次运行默认测试耗时 760.6 秒，约 20 分钟任务上限附近取消，重跑完成约 6 分 36 秒。不能将超时附近取消直接归因于并发策略，也不能通过跳过测试降低耗时。优化将 PR 限定到 main、按构建和测试输入过滤、精确稳定 Tag 触发、仅 PR 可取消旧运行，按前后 Git 树分类 Fly.io 部署并在未知情况保守部署；复用严格编译产物，部署只获取当前提交，删除独立版本输出。保留全部既有测试、覆盖率、锁文件、安全、签名及发行门禁。部署范围脚本通过独立 Git 仓库回归，actionlint v1.7.12 检查通过；最终候选 [CI 49102361558](https://github.com/bruceblink/keystone-phoenix/actions/runs/49102361558) 与 [主线 CI 49103067606](https://github.com/bruceblink/keystone-phoenix/actions/runs/49103067606) 均通过 633 项默认及 220 项集成测试，主线覆盖率 65.01%，Fly.io 部署成功。第二轮 CI 优化 PR #46 保持 Draft，依赖退役阻塞按 Issue #45 独立处理。具体规则见 [Release 发布规范](release-policy.md)。

依赖维护独立切片：[Issue #45](https://github.com/bruceblink/keystone-phoenix/issues/45)；2026-12-13T12:29:52Z Hex 标记 ithibati 0.11.0 停止维护。直接依赖已有 wax_ 0.7.0，仅删除 ithibati 锁条目；Hex 审计通过。账户、凭据和 Challenge 使用本地 Ecto 模型，WebAuthn 注册与签名验证仍调用 Wax。历史迁移固化等价 PostgreSQL DDL；已有与新建测试数据库的 7 张表、34 个字段、17 个索引、42 个约束一致；两套数据库 Passkey 专项 10 项默认和 1 项 HTTP 集成均通过，包含新注册、已有格式凭据真实签名登录、错误签名、Origin、Challenge、账户句柄、重复凭据及登录 Challenge 重放。保留现有会话策略，不删除旧数据；生产数据库及真实浏览器/硬件 Passkey 未执行。本切片已通过完整 CI 并合并，不提前解除 PR #46 的合并门禁。详见 [Passkey 依赖迁移记录](15-passkey-dependency-migration.md)。

依赖维护验收补记：[PR #47](https://github.com/bruceblink/keystone-phoenix/pull/47) 精确候选 [CI 49115285839](https://github.com/bruceblink/keystone-phoenix/actions/runs/49115285839) 与本地完整测试均通过，639 项默认、221 项集成、覆盖率 65.25%。Rebase 合并至 c4185a2378963ff1ae94dd54ba48eb47c52e4968，源分支已删除。[主线 CI 49118270980](https://github.com/bruceblink/keystone-phoenix/actions/runs/49118270980) 测试及 Fly.io 部署成功，Issue #45 已关闭；真实浏览器/硬件和签名计数器策略仍为独立验收边界。

CI 治理第二轮（PR #46 已合并）：常规 PR/main 使用测试专用 bcrypt 成本 4，保留本地默认、手动测试及稳定发行成本 12，并新增配置隔离及真实成本 12 认证/改密/会话撤销回归。测试与开发配置单独变化不触发部署；生产配置、运行时配置及未知路径继续保守部署。上一候选 635 项默认及 220 项集成通过，测试耗时 92.4 秒，较前轮 375.2 秒降低约 75.4%，仅为同一 Sprite 观测。初始远端 CI 49113556352 因 Ithibati 退役审计失败，现基于 PR #47 合并后的主线恢复依赖审计；精确新候选 [CI 49118554568](https://github.com/bruceblink/keystone-phoenix/actions/runs/49118554568) 通过 641 项默认、221 项集成，远端覆盖率 65.24%，测试主体 34.7+38.3 秒，任务日志跨度约 2 分 40 秒。本地完整测试 79.1 秒，覆盖率 65.25%，全成本认证专项 2 项通过。PR #47 主线部署已成功；PR #46 Rebase 合并至 01d7dc8fad6667a50c1b99fcbfad0f11879be26a，源分支已删除。[主线 CI 49119309105](https://github.com/bruceblink/keystone-phoenix/actions/runs/49119309105) 测试及 Fly.io 部署成功。19 项部署范围断言保留，不调整生产密码配置、不删除测试、不跳过发行门禁。

S1.4 第七个切片（角色元数据授权，PR #48 已合并）：PolicyStore.role_metadata_decision 与 Authz.authorize_role_metadata 区分允许、明确拒绝及授权不可用。角色基础字段编辑保留原业务权限与资源范围门禁；受保护元数据保留原管理员与 role:manage 并集语义，不把 API Key 的 permission:manage 当作人类管理员授权。角色解析失败优先拒绝旧快照；已确定的委托允许可覆盖另一不可用分支。角色领域写入、HTTP 与 LiveView 保留错误分类，布尔接口默认拒绝。新增 5 项专项回归，包括基础权限及明确全局资源范围通过后策略存储不可用的领域入口测试。28 项领域专项、27 项 HTTP/LiveView 集成专项通过；基于依赖修复和第二轮 CI 优化的代码完整本地快速配置测试 646 项默认、221 项集成通过，覆盖率 65.32%。严格编译、格式、Hex 审计、600 行限制通过；[PR #48 CI 49119669887](https://github.com/bruceblink/keystone-phoenix/actions/runs/49119669887) 646 项默认、221 项集成通过，覆盖率 65.31%，任务日志跨度约 1 分 45 秒。Rebase 合并至 b0f3560d6e12721f2dc8d72584e9edcc4ef95efc，源分支已删除。[主线 CI 49120980622](https://github.com/bruceblink/keystone-phoenix/actions/runs/49120980622) 测试及 Fly.io 部署通过。不提前关闭 S1.4。

S1.4 第八个切片（菜单元数据授权，PR #49 已合并）：PolicyStore 共用角色/菜单元数据三态决策，保留确定允许优先、主体解析失败阻断和既有管理员/API Key/委托权限边界。Authz.authorize_menu_metadata 区分拒绝与不可用；Menu.create_menu/update_menu 在命令权限与资源范围通过后执行元数据门禁，避免仅依赖控制器或 LiveView 的检查。HTTP 创建/更新和 LiveView 保存反馈保留结构化错误。普通字段编辑不要求 menu:manage，含权限字段的修改仍需明确管理权限。新增 6 项回归，包括基础权限与范围通过后的策略读取故障、实际数据库绑定写入拒绝和正向管理授权；38 项领域专项、22 项 HTTP/LiveView 集成及 22 项默认 LiveView 专项通过。严格编译、格式、Hex 审计、600 行限制通过，锁文件不变。[PR #49 CI 49121630023](https://github.com/bruceblink/keystone-phoenix/actions/runs/49121630023) 与本地均通过 652 项默认及 221 项集成测试，覆盖率 65.34%，本地测试主体 72.6 秒、远端任务日志跨度约 108 秒。Rebase 合并至 a3ab25ce06decd5cfd168e849f925e6b581a89ed，源分支已删除。[主线 CI 49121966744](https://github.com/bruceblink/keystone-phoenix/actions/runs/49121966744) 测试及 Fly.io 部署成功。

S1.4 第九个切片（列表查询故障传播，PR #50 已合并）：新增 Authz.QueryScope 严格查询边界，将角色关联、启用角色及部门树查询的已知存储故障保留为 authorization_unavailable，普通结果集查询的已知连接/数据库故障返回 service_unavailable；成功空范围仍返回正常空列表。用户、部门和角色成员列表、分页及用户导出采用严格构造；用户和角色成员完整投影的关联用户名称查询不再吞没授权异常。LiveView 交互分页及分批读取传播结构化错误，分批用户读取每页重新校验主体；HTTP 用户/部门列表与角色成员分页保留原成功契约，错误映射为 503。新增 7 项回归：角色解析失败、启用角色读取失败、正常空范围、角色读取成功后的部门树故障、全局范围读取成功后的普通数据故障、关联名称范围失败，以及控制器错误映射。测试使用独立 SQL Sandbox 连接及遥测验证，不改变共享池或表结构。41 项原领域和页面专项、19 项 HTTP 集成专项通过；新增 7 项回归通过，最后一次 19 项故障与页面专项通过。严格编译、格式、Hex 审计、600 行限制、19 项部署路由及 JS 5 项通过；锁文件不变。旧详情及登录/个人资料投影、LiveView 初始页面加载的列表兼容接口尚未迁移；初始加载仍安全返回空列表，不声称可见错误传播已覆盖该路径。其他资源列表、前置守卫、登录权限快照、菜单角色绑定事务及实际 PostgreSQL 事务中途故障仍待独立收敛。本切片已完整验收并合并，不提前关闭 S1.4。

S1.4 第九个切片验收补记：[PR #50 CI 49125143267](https://github.com/bruceblink/keystone-phoenix/actions/runs/49125143267) 通过 659 项默认、221 项集成测试，覆盖率 65.49%；Rebase 合并至 a79a0a6afd16a337a57d20e329ed3c82e0a03443，源分支已删除。[主线 CI 49125513048](https://github.com/bruceblink/keystone-phoenix/actions/runs/49125513048) 默认及集成测试、Fly.io 部署均通过。

S1.4 第十个切片（详情查询故障传播，PR #51 已合并）：Authz.QueryScope.one 复用列表严格范围边界；User.get_user/2、Department.get_dept/2 不把授权存储失败解释为不存在。保留正常缺失和范围外 404；用户详情、头像预读区分授权与普通数据读取的 503。用户详情关联名称投影采用严格范围查询；LiveView 编辑前置权限检查保留不可用结果并清空对应缓存、表单及选择，普通读取错误保留既有重试行为。新增 7 项回归，包含真实 SQL Sandbox 连接所有权错误、查询遥测、投影和直接控制器错误映射、LiveView 编辑清理；22 项授权专项通过。隔离 worktree 使用 Elixir 1.20.5、OTP 29、测试专用快速哈希配置，完整本地 666 项默认及 221 项集成通过，覆盖率 65.55%；锁文件不变，格式、严格编译、安全审计、600 行限制和 JS 门禁通过。远端完整 CI、准确基线及审查已通过。登录和本人资料投影、其他资源列表、初始页面加载、权限快照、其他前置布尔守卫及真实 PostgreSQL 事务中途故障仍待独立验收，不提前关闭 S1.4。

S1.4 第十个切片验收补记：[PR #51 CI 49128333835](https://github.com/bruceblink/keystone-phoenix/actions/runs/49128333835) 通过 666 项默认、221 项集成测试，覆盖率 65.55%；Rebase 合并至 4c41a1f767d0819a07a43a0dc2eca424728685a1，源分支已删除。[主线 CI 49186075640](https://github.com/bruceblink/keystone-phoenix/actions/runs/49186075640) 测试及部署均成功。

S1.4 第十一个切片（本人资料读取故障传播，PR #52 已合并）：User.Profile.read 使用规范化主体和 ResourceScope.authorize，read_self 继续从可信主体取得本人 UUID，拒绝 API Key，不增加管理角色要求。角色解析故障返回 authorization_unavailable；用户记录和普通展示关联读取故障返回 service_unavailable；严格关联名称投影保留授权范围故障，正常缺失保持 not_found。HTTP 资料控制器传播两类 503；LiveView 授权失败清理资料基线、草稿和密码表单，普通读取故障保留草稿。新增 5 项回归，包括真实 SQL Sandbox 无连接所有权、成功角色读取后释放连接的查询遥测、HTTP 控制器映射和 LiveView 状态。Elixir 1.20.5 / OTP 29 隔离测试库、测试专用快速哈希配置：16 项专项、671 项默认和 221 项集成通过，覆盖率 65.59%；严格编译、Hex 审计、格式、600 行限制和 JS 5 项通过，锁文件不变。远端完整 CI、准确基线及审查已通过。登录投影、其他资源列表、初始加载、资料写入、权限快照及真实事务中途故障仍待独立验收。

S1.4 第十一个切片验收补记：[PR #52 CI 49186646558](https://github.com/bruceblink/keystone-phoenix/actions/runs/49186646558) 通过 671 项默认、221 项集成测试，覆盖率 65.59%；Rebase 合并至 40c7e1cb884f3b0302f4d67053274526257be2d6，源分支已删除。[主线 CI 49194798893](https://github.com/bruceblink/keystone-phoenix/actions/runs/49194798893) 测试及 Fly.io 部署均成功。

S1.4 第十二个切片（LiveView 权限快照故障传播，PR #53 已合并）：LoginAuthorization.role_permissions_result、current_login_authorization_result 与 Authentication.context_result 区分成功空授权和授权存储不可用，复用 RoleResolution 并保留旧首选角色字段兼容。受保护回调先检查有效会话，再读取完整权限和角色策略快照；角色关联、角色目录或权限目录读取失败进入既有授权不可用处理，停止回调并清理当前连接敏感缓存、保留深链接，不主动撤销共享会话。正常权限快照变化处理保持不变。新增 5 项 SQL Sandbox 故障回归，覆盖正常空角色、角色及权限目录故障、会话验证成功后的角色关联读取失败及第二次角色策略读取失败；查询遥测确认故障后未执行后续数据库查询。Elixir 1.20.5 / OTP 29 独立测试库：专项 5 项通过，严格编译、格式、Hex 审计、600 行限制、JS 5 项通过。首次全量默认测试 675/676 通过，另一次组合专项 17/18 通过，均为既有 RefreshConcurrencyTest 锁等待观测条件失败；未修改或放宽该测试。未修改 main 基线及候选分别独立复跑并发专项均 7 项通过；候选按首次失败种子复跑完整默认测试 676 项通过、覆盖率 65.58%，集成测试 221 项通过。间歇失败根因当时尚未确认，独立远端完整 CI 与基线复核已通过。此切片不涵盖初始会话构建及登录完整展示投影、ForgeLab 调用方错误映射、资料写入、其他资源列表、其他前置布尔守卫及真实 PostgreSQL 事务中途故障。

S1.4 第十二个切片验收补记：[PR #53 CI 49212461296](https://github.com/bruceblink/keystone-phoenix/actions/runs/49212461296) 通过 676 项默认、221 项集成测试，覆盖率 65.58%；Rebase 合并至 2183d07d3ab9f3ff67dcb370a02f299455b46f4b，源分支已删除。[主线 CI 49214829459](https://github.com/bruceblink/keystone-phoenix/actions/runs/49214829459) 测试及 Fly.io 部署均成功。

S1.4 第十三个切片（登录完整投影与会话初始化故障传播，PR #54 已合并）：LoginAuthorization.current_login_user_result 与 Auth.current_login_user_result 复用严格关联名称投影，区分授权存储不可用、普通展示读取失败及正常空授权；认证签发入口维持既有 unavailable 结果，OIDC 补齐 503 映射。密码、MFA、OIDC、Passkey 的 issue_pair 在会话写入前完成投影；Session.rotate 在持久化轮换前完成投影，并在投影后复核到期时间。LiveView 浏览器恢复及初始快照读取故障清理当前连接与敏感状态，保留深链接，不主动撤销共享会话；成功登录审计语义保留。新增 8 项回归：正常空授权及角色关联失败、展示关系失败、关联操作人范围故障、Passkey 本地会话未创建、强制密码登录保留既有会话、失败刷新保留旧令牌、浏览器恢复清理且不撤销共享会话、初始快照故障阻断面板初始化。展示关系故障通过连接局部临时 PostgreSQL 表注入真实查询错误，不改生产表；角色故障通过 SQL Sandbox 连接所有权及查询遥测验证。已有 RefreshConcurrencyTest 在完整回归中再次出现锁等待观测失败，审查发现刷新请求可能在锁持有者确认取得行锁前开始、持锁窗口短于观察窗口；先确认行锁取得且实际锁定一条记录，再启动等待者，调整持锁超时使其覆盖原有观察窗口，不删除或放宽等待数、并发、到期、令牌族与回滚断言。另一轮全量中新增浏览器恢复专项偶发进入无效令牌分支，根因未确认；使用串行 SQL Sandbox 隔离共享 JWT 运行时状态，并在注入前确认正常恢复。Elixir 1.20.5 / OTP 29 独立测试库、CI 专用快速 bcrypt：最终并发和投影专项 15 项通过；按先前失败种子 938570 完整默认测试 684 项通过、覆盖率 65.66%，集成测试 221 项通过；严格编译、格式、Hex 审计、600 行限制、JS 5 项通过。远端精确候选完整 CI、基线及审查已通过。真实 WebAuthn/OIDC 外部认证故障注入、初始 LiveView 快照与已签发新会话的事务原子边界、JWT 运行时懒初始化并发风险、ForgeLab 调用方错误映射、其他资源列表及写入守卫、真实事务中途故障仍待独立验收。本轮不提前关闭 S1.4，不创建发行标签。

S1.4 第十三个切片验收补记：[PR #54 CI 49216726883](https://github.com/bruceblink/keystone-phoenix/actions/runs/49216726883) 通过 684 项默认、221 项集成测试，覆盖率 65.66%；Rebase 合并至 dc1fc3657cbaa802025d4437d4d23f4a93934764，源分支已删除。[主线 CI 49217076109](https://github.com/bruceblink/keystone-phoenix/actions/runs/49217076109) 测试成功，部署以最终运行结果为准。

S1.4 第十四个切片（节点内 JWT 临时密钥初始化并发安全，PR #55 已合并）：Token.generated_private_jwk 冷缓存分支原先无同步，多个进程可各自生成 RSA 密钥并覆盖 persistent_term，造成早期签发令牌与最终公钥不匹配。新增 3 项回归，以同步屏障同时启动 12 个公钥读取进程或 12 个签发进程；未修改 main 基线实际产生 12 个不同公钥指纹、11/12 个令牌不能通过最终公钥 JOSE 验签，配置 PEM 兼容测试通过。采用节点本地 :global.trans 锁和锁内二次缓存检查，锁的 requester 为调用进程，热缓存读取不获取锁；锁失败不返回伪造密钥。修复后并发读取只有一个指纹，12 个令牌均通过最终公钥验签及 Token.verify 应用验签，8 个并发配置 PEM 读取保持配置密钥为权威来源。测试串行隔离并恢复应用配置及 persistent_term 缓存，使用 SQL Sandbox 核验应用验签；不修改生产配置、密钥材料、数据库结构、依赖锁文件及 CI。Elixir 1.20.5 / OTP 29 独立测试库、CI 快速 bcrypt 配置：JWT 初始化、令牌契约与公钥注册专项 11 项通过，完整默认 687 项、集成 221 项通过，覆盖率 65.75%；严格编译、格式、Hex 审计、600 行限制、JS 5 项通过。该修复只证明单 BEAM 节点、静态配置下的冷启动临时密钥一致性；生产必须提供 PEM 私钥的约束不变，不提供跨节点临时密钥共享、在线配置热切换或密钥轮换验收证据。此前浏览器恢复偶发失败不能据此认定全部根因已关闭。远端精确候选完整 CI、基线及审查已通过。新登录会话与 LiveView 初始化原子边界、ForgeLab 错误映射、其他授权入口、实际事务中途故障及外部认证真实故障仍待独立验收。不提前关闭 S1.4，不创建发行标签。

S1.4 第十四个切片验收补记：[PR #55 CI 49217645383](https://github.com/bruceblink/keystone-phoenix/actions/runs/49217645383) 通过 687 项默认、221 项集成测试，覆盖率 65.75%；Rebase 合并至 be84cfe8e3ede9908920de7e3d9b2bea95bbb513，源分支已删除。[主线 CI 49218082546](https://github.com/bruceblink/keystone-phoenix/actions/runs/49218082546) 测试及 Fly.io 部署均成功。

S1.4 第十五个切片（LiveView 新登录初始授权快照事务边界，PR #56 已合并）：将原 LiveView 策略快照读取抽取至领域层 AuthorizationSnapshot，保持角色关联、角色策略字段、权限排序及正常空集合语义，受保护回调继续复用同一结果契约。LoginAuthorization.prepare_session 明确区分 api 与 liveview 服务端调用模式：普通 API 仍只读取完整投影，LiveView 密码、强制登录及 MFA 完成在已有用户锁事务内，在令牌签发和 Session.occupy 之前完成投影与初始授权快照，任何一个读取失败返回既有 unavailable 并回滚；LiveView 消费事务内准备的 auth_context，不再在会话提交后重复读取初始快照。auth_context 为内部字段，不进入 AuthTokenResponse 公共响应。浏览器恢复对既有共享会话继续读取快照，故障只清理当前连接。新增 4 项回归，覆盖正常快照和 API 兼容、首次登录故障后无会话及刷新记录、强制登录故障保留原会话与刷新族、MFA 完成故障回滚挑战消耗和恢复码使用且原凭据可重试。测试通过 SQL Sandbox 连接局部临时 sys_user_role 表及事务局部 search_path，在完整投影的第三次角色关联读取后注入真实 PostgreSQL undefined_column 错误，查询遥测确认故障在认证事务内、后续快照读取处发生，回读数据库验证结果；不改变真实表、生产配置或其他连接。Elixir 1.20.5 / OTP 29 独立测试数据库及 CI 快速 bcrypt 配置：新增专项 4 项通过，完整默认 691 项、集成 221 项通过，覆盖率 65.75%；严格编译、格式、Hex 审计、600 行限制及 JS 5 项通过，依赖锁文件与 CI 不变。远端精确候选完整 CI、主线及审查已通过。本切片只收敛新会话写入与初始授权快照的事务边界，不把 UI 渲染、面板数据加载、通知刷新、既有会话恢复空闲期限写入和外部认证纳入同一原子事务；仍需治理 ForgeLab 授权错误映射、初始面板列表、其他资源读写守卫、真实写入中途故障及批量回滚。此前间歇性测试失败根因仍未全部确认。不提前关闭 S1.4，不创建发行标签。

S1.4 第十五个切片验收补记：[PR #56 CI 49218815954](https://github.com/bruceblink/keystone-phoenix/actions/runs/49218815954) 通过 691 项默认、221 项集成测试，覆盖率 65.75%；Rebase 合并至 db14069d3223bbdaf9337f53ae10697a3b1d7f11，源分支已删除。[主线 CI 49222240871](https://github.com/bruceblink/keystone-phoenix/actions/runs/49222240871) 测试及 Fly.io 部署均成功。

S1.4 第十六个切片（ForgeLab 授权错误映射，PR #57 已合并）：ForgeLab.Access.for_user 统一返回结构化结果，明确拒绝 API Key，复用 LoginAuthorization.role_permissions_result；计划、entitlements、管理员及其他 capabilities 由同一次有效权限并集生成，去除第二次布尔管理员检查及其缓存陈旧风险。正常空角色仍返回 free 和空能力；成功 HTTP 数据形状不变。REST 角色或权限存储不可用返回 HTTP 503 authorization_unavailable、data 为 nil、no-store；原匿名和 API Key 认证边界不变。浏览器 session bridge 在已有会话恢复和授权读取均成功后才返回访问令牌和能力，正常无效或缺失会话为 signed_out；授权故障为 unavailable + authorization_unavailable，会话存储故障为 unavailable + service_unavailable，明确拒绝为 denied + permission_denied。桥接继续使用 HTTP 200 HTML 消息载体及原来源白名单、CSP 和 no-store；故障不发送访问或刷新令牌及能力，不清除或主动撤销共享会话。新增 7 项默认回归：无角色正常读取、管理员权限绑定变化不受缓存陈旧影响、API Key 域拒绝、关联读取故障、Bearer 成功后的权限目录故障 503、桥接权限目录故障、桥接会话存储故障及正常无效凭据区别。连接局部临时表注入真实 PostgreSQL 缺列错误，回读会话确认仍有效；桥接故障测试使用 Phoenix 测试会话并断言会话值保留，原有真实加密 Cookie 集成测试不变。Elixir 1.20.5 / OTP 29 独立测试库及 CI 快速 bcrypt：新增 7 项、原 ForgeLab 集成 8 项通过；完整默认 698 项、集成 221 项通过，覆盖率 65.80%；严格编译、格式、Hex 审计、600 行限制及 JS 5 项通过。远端精确候选完整 CI、基线及审查已通过。本切片只修改 Keystone Phoenix；随后 ForgeLab PR #76 实现故障提示和内存权限快照清理，待该仓库完整远端验收及生产浏览器联调。桥接会话空闲期限可能在授权读取失败前已更新，不宣称其与能力查询原子；JWT 验签底层不可用分类、显式注销故障及其他认证入口仍须独立治理。后续初始面板列表、其他资源读写授权及真实写入中途故障、批量回滚验收不变。不提前关闭 S1.4，不创建发行标签。

S1.4 第十六个切片验收补记：[PR #57 CI 49223141613](https://github.com/bruceblink/keystone-phoenix/actions/runs/49223141613) 通过 698 项默认、221 项集成测试，覆盖率 65.80%；Rebase 合并至 ce9b09a18b0eff2b07bc498be93f9e65a7d2c7d0，源分支已删除。[主线 CI 49223748943](https://github.com/bruceblink/keystone-phoenix/actions/runs/49223748943) 测试及 Fly.io 部署成功。联合消费方 [ForgeLab PR #76](https://github.com/bruceblink/forgelab/pull/76) 的精确候选 c619b2955a95077283f6bbda9f34b9fac21ddb47 已完成本地认证及受控 Chromium 专项，完整 Browser Runtime 远端验收以实际运行结果为准。

S1.4 第十七个切片（ForgeLab 共享会话注销确认及原子撤销，PR #58 已合并）：原桥接直接调用容错 Auth.logout 并无条件清除 Cookie、返回 logged_out；旧 Session.revoke_target 的 rescue 可吞掉数据库故障。抽取 SessionRevocation 复用原有刷新族撤销与审计写入实现，独立 browser_logout 通过加密 Cookie 中刷新凭据的精确 SHA-256 摘要定位已持久化凭据；在现有用户 advisory lock 事务内重新读取并锁定同一用户、会话与刷新族关联，完成整族撤销、会话失效和 REVOKED 审计写入。存储失败返回 unavailable，任何一次写入失败均不确认注销。摘要匹配仅用于撤销，不作为身份认证或令牌签发许可；允许仍有持久化记录的轮换前或过期凭据撤销原族，不影响另一 session/family 的替代登录。缺失或未知凭据、已经完整撤销的会话幂等成功；重复请求不重复写 REVOKED 事件。HTTP 200 HTML 桥接和原消息契约保持；成功才清除浏览器共享 Cookie 中的刷新凭据字段，故障返回 unavailable + service_unavailable 且保留 Cookie、无凭据响应。新增 6 项回归，覆盖实际撤销和幂等、轮换、替代登录隔离、缺失/未知凭据、摘要存储失败、实际 PostgreSQL 审计写入中途失败与恢复后重试；查询遥测确认刷新族和会话更新在事务内成功后审计写入失败，数据库回读证明完整回滚。Elixir 1.20.5 / OTP 29 独立测试库、CI 快速 bcrypt：新增 6 项通过，完整默认 704、集成 221 项通过，覆盖率 65.87%；严格编译、格式、Hex 审计、600 行限制及 JS 5 项通过。独立远端精确候选 CI、基线及审查已通过。该切片仅处理 ForgeLab 共享浏览器 Cookie 注销，不改变现有 REST/LiveView/后台其他撤销调用方的容错契约，不改变 legacy GET 注销方式；跨站注销方法及 CSRF 保护必须与 ForgeLab 独立协调迁移，仍未验收。Cookie 的实际跨站传输、浏览器故障端到端及并发刷新/注销时序需后续联合验收。不提前关闭 S1.4 或 S4，不创建发行标签。

S1.4 第十七个切片验收补记：[PR #58 CI 49230542585](https://github.com/bruceblink/keystone-phoenix/actions/runs/49230542585) 通过 704 项默认、221 项集成测试，覆盖率 65.87%；Rebase 合并至 70b16ca16368dbe079010c619aa59c5c932a8d9f，源分支已删除。[主线 CI 49275436984](https://github.com/bruceblink/keystone-phoenix/actions/runs/49275436984) 测试及 Fly.io 部署均成功。ForgeLab [PR #76](https://github.com/bruceblink/forgelab/pull/76) 已通过 PR 四项 CI、73 项带制品 Web 及 35 项完整浏览器测试，并 Rebase 至 4137a51fbbdfeeab708513495b133879cd6d2884；其合并后主线 Browser Runtime 以实际最终结果为准。

S1.4 第十八个切片（ForgeLab 安全 POST 注销与 CSRF 迁移，PR #59 已合并）：生产固定 ForgeLab 来源 https://lab.likanug.top，Keystone 来源 https://dash.likanug.top；已核对仓库 fly.toml 的 CORS_ALLOWED_ORIGINS 精确包含前者，不修改部署配置。新增 POST /forgelab/session/logout，只接受 application/json 请求体 target_origin 与唯一实际 Origin 严格相同且来源是配置允许的完整 HTTPS 来源；拒绝无、null、重复、错误来源、简单表单和仅 URL 查询目标。只为该精确路径开放 credentialed CORS、POST/OPTIONS 与 content-type，不放宽其他 API Cookie 访问；CORS 不替代服务端校验。复用第十七切片事务，200 logged_out 确认、503 unavailable/service_unavailable 保留 Cookie，来源不符返回 403；no-store，响应无令牌。旧 GET action=logout 为兼容窗口，必须匹配实际浏览器 Referer 的来源，Origin 如存在也须匹配；拒绝无 Referer 或不可信来源。旧客户端可能因浏览器隐私策略不发送 Referer 而被安全拒绝，这是兼容限制，不回退弱校验。ForgeLab 新客户端采用 credentials:include 的 JSON POST、严格确认状态、5 秒超时、拒绝重定向、无 GET fallback。服务端先合并并确认可用，再允许客户端生产迁移，最后独立删除 GET 注销分支；尚未关闭 S4，不提前部署 ForgeLab。新增 6 项协议测试，原 6 项原子撤销与故障回滚改走 POST，原加密 Cookie/桥接集成及安全头测试保留；21 项专项通过，完整默认 710 项、集成 221 项、覆盖率 65.98%，严格编译、格式、Hex 审计、600 行限制、JS 5 项通过。前端候选本地认证专项 39/39、Web 84 通过/1 项缺制品跳过、TypeScript、Chromium 模拟 HTTPS 同站点跨来源测试 2/2 通过；后者验证测试 Cookie 发送、503 保留及 200 清除，不访问生产服务。远端精确候选完整 CI、基线及审查已通过。实际生产双站点 Cookie/COOP/COEP、会话刷新并发和注销竞态、部署迁移及其他撤销入口仍需独立验收。POST 成功确认仅针对实际收到的 Cookie 绑定会话；不证明缺失 Cookie 时其他设备会话已撤销。不创建发行标签。

S1.4 第十八个切片验收补记：[PR #59 CI 49277809510](https://github.com/bruceblink/keystone-phoenix/actions/runs/49277809510) 通过 710 项默认、221 项集成测试，远端覆盖率 65.99%；Rebase 合并至 4ab1989481ea50f306adf1bcb220998d7b30867a，源分支已删除。[主线 CI 49301111698](https://github.com/bruceblink/keystone-phoenix/actions/runs/49301111698) 测试及 Fly.io 部署均成功。ForgeLab PR #77 的 CI 49277958100 / Browser Runtime 49277958146 四项通过、完整 Web 85/85、浏览器 36/36、四候选 12 个身份摘要及五份 notice 摘要一致，PR inventory 16747554728；正式 dash 域无 Cookie/令牌探针已通过：lab 来源 OPTIONS 204（精确 ACAO、credentials=true、POST/OPTIONS、content-type），匿名 JSON POST 200 logged_out，未授权来源 POST 403 且无 credentialed CORS，无可信来源的 legacy GET 403。ForgeLab PR #77 已据此 Rebase 合并至 3d1203b420afdaa49c9d8eb428fcf60439b09cf8，源分支已删除；准确 main [CI 49302380270](https://github.com/bruceblink/forgelab/actions/runs/49302380270) / [Browser Runtime 49302380297](https://github.com/bruceblink/forgelab/actions/runs/49302380297) 尚待最终复验。已只读确认实际 lab 首页响应为 COOP same-origin、COEP require-corp；现有跨来源 popup/iframe 通道是否受隔离策略阻断须用真实浏览器复现，不在本次匿名接口探针验收范围。

S1.4 第十九个切片（共享会话注销与恢复并发验收，候选）：新增 ForgeLabLogoutConcurrencyTest 六项真实 PostgreSQL 独立连接回归。测试在独立测试数据库提交唯一用户及会话 fixture，持锁事务先获取实际 Session.lock_user advisory lock，另一独立连接开始真实 Auth.refresh、BrowserSession.restore 或 SessionRevocation.browser_logout 调用；以各自 pg_backend_pid、pg_stat_activity 和 pg_blocking_pids 确认准确阻塞关系后才允许持锁操作执行并提交；短轮询仅观察锁状态，不以固定 sleep 决定业务顺序。分别验证刷新先提交/注销先提交、恢复先提交/注销先提交、两次重叠注销幂等、强制替代登录先提交时旧 Cookie 不能撤销新会话；回读原会话及全部刷新族、访问令牌失效与单条 REVOKED 审计，替代登录仍有效。每项回归清理自身 fixture 和审计记录。Elixir 1.20.5 / OTP 29 独立测试数据库及 CI 快速 bcrypt：新增 6 项通过，固定种子 101、202、303、404、505 重复累计 30/30；完整默认 716 项、集成 221 项通过，覆盖率 65.98%，严格编译、格式、Hex 审计、600 行限制及 JS 5 项通过。候选仅修改测试与文档，未改变生产实现、数据库结构、CI、依赖锁或部署配置。待独立远端精确候选验收。结论限定于已验证的同用户数据库事务顺序；浏览器真实 Cookie、COOP/COEP、页面迟到响应、跨站部署和旧 GET 删除仍须按联合门禁验收，不关闭 S1.4/S4 或创建发行标签。

退出门禁：无角色分配权限主体不能改变关联；REST、LiveView、领域服务受限主体的数据范围一致；正向授权、非法输入、存储故障、批量回滚均有真实回归。

### S2｜会话与事务一致性（待开发）

- [ ] S2.1 / KP-010：原子权限版本递增，角色、部门、账号状态、MFA 策略变化纳入统一版本机制；保持普通展示字段更新语义。
- [ ] S2.2 / KP-011：账号停用、删除、MFA 策略变化和会话撤销在明确事务边界执行；统一用户 advisory lock、账号行锁、会话行锁及令牌族操作顺序，避免锁序反转。
- [ ] S2.3 / KP-011：会话撤销与安全事件原子落库，成功/已撤销/不存在/存储故障语义明确。
- [ ] S2.4 / KP-012：在 PR #9 基础上补齐并发刷新、注销、强制登录、密码重置、角色变化、到期与重用回归。

退出门禁：独立 PostgreSQL 连接与可观察的锁竞争；旧令牌不复活，版本单调，失败回滚，存储故障不报告成功。记录并发顺序和实际断言，不仅依赖 sleep。

### S3｜统一认证授权架构（待开发）

- [ ] S3.1：统一 Principal 构建、规范角色来源、可信授权快照及当前版本。
- [ ] S3.2：统一权限、资源和数据范围决策，保留权限并集契约与错误语义。
- [ ] S3.3 / KP-016：统一敏感操作策略目录，生成 REST 与 LiveView 的权限、凭据类型、MFA 条件、近期认证和错误矩阵。
- [ ] S3.4：清理无实际调用者的兼容分支，按领域小步迁移；异步结果按当前主体、会话、授权版本及请求身份隔离。

退出门禁：三入口共享策略并通过正负矩阵，API Key 不进入人类认证、密码及 MFA 管理；异步迟到结果不能覆盖新会话或已撤销的授权。

### S4｜ForgeLab 身份接入验收（待验收）

- [ ] S4.1 / KP-014：安全注销、来源校验和 CSRF。
- [ ] S4.2：真实浏览器完成登录、刷新、退出、Cookie、短期 access token 和精确 postMessage 来源。
- [ ] S4.3：普通、付费、管理员、匿名、失效会话及撤销权限能力矩阵；权益以服务端计算为准。

退出门禁：使用隔离账号验证 [ForgeLab](https://lab.likanug.top) 与 [Keystone](https://dash.likanug.top) 的真实浏览器链路；不得使用浏览器上报的 plan/entitlements 作为可信授权。保留 [12-forgelab-integration.md](12-forgelab-integration.md) 契约。支付接入不在本阶段范围。

### S5｜管理页面业务闭环（待开发）

- [ ] S5.1：用户管理：查询、分页、详情、编辑、角色分配、停用、删除、导入和导出。
- [ ] S5.2：角色管理：权限/菜单绑定、数据范围、成员分配与批量操作。
- [ ] S5.3：部门、岗位、菜单树：防环、状态、数据范围及错误恢复。
- [ ] S5.4：配置、字典、通知：读写、分页和失败恢复。
- [ ] S5.5：API Key：签发、批准范围、过期、轮换、撤销及 MFA。
- [ ] S5.6：监控、在线会话、任务执行、审计查询和导出。

退出门禁：按资源验证成功、拒绝、数据范围、加载/空态、网络/数据库故障、重复提交、编辑、批量、详情返回、刷新重试和窄屏。Native 与 admin-web 共享契约验收依 [09-native-phoenix-interface-acceptance-matrix.md](09-native-phoenix-interface-acceptance-matrix.md) 和 [10-admin-web-backend-interchangeability-acceptance.md](10-admin-web-backend-interchangeability-acceptance.md)；不把无头测试描述为可视浏览器验收。

### S6｜性能与资源治理（待开发）

- [ ] S6.1 / KP-017：测量并消除用户关联 N+1；控制 LiveView 重复鉴权查询。
- [ ] S6.2：服务端分页、查询延迟、连接池、ETS 资源上限与过期清理。
- [ ] S6.3 / KP-020：头像与上传文件生命周期、所有权和安全路径；失败补偿。
- [ ] S6.4 / KP-020：Excel 解压大小、行列数、内存、执行时间和导出容量的明确预算。

退出门禁：固定数据集、可复跑命令、查询次数/延迟/内存的前后对照，满足定义的容量和安全边界。不得用估算代替测量，不因性能优化扩大数据范围。

### S7｜生产可靠性与安全验收（待验收）

- [ ] S7.1：公网 OIDC、真实硬件 Passkey、生产 CSRF/Cookie/TLS/代理链与错误码。
- [ ] S7.2：PostgreSQL 备份恢复、迁移、回滚、卷、重启、健康/readiness 和运行指标。
- [ ] S7.3：多实例权限缓存失效、限流和认证恢复；当前单节点保持原边界。
- [ ] S7.4 / KP-018：跨实例调度执行权、去重、节点崩溃及恢复的可重复实验。
- [ ] S7.5 / KP-019：高风险审计事务性记录或 Outbox、故障注入和恢复证据。

退出门禁：目标环境、独立数据、真实证据和明确故障恢复策略。多实例配置必须在实际验收后才能启用；保留单节点 Fly.io 配置，生产变更需按授权执行。发布任务独立管理。

## 历史路线（2026-11-29，K0—K5，仅追溯）

以下为原路线和历史状态，不再作为现行阶段顺序。对应关系：K0 → S0—S3/S6；K1 → S4；K2 → S7；K3 → S5；K4 → S1—S4/S7；K5 → 独立发布维护。

当前基线是 `main` 提交 `64b9c05`。Phoenix 已完成 ForgeLab 权限目录、能力接口、登录会话 bridge、CORS 来源、生产主机限制、Fly readiness 检查、持久化卷配置和调度机器保持运行配置。ForgeLab 的正式入口是 `https://lab.likanug.top`，Keystone 正式入口是 `https://dash.likanug.top`。

| 阶段 | 目标 | 主要工作 | 验收条件 | 状态 |
|---|---|---|---|---|
| K0 | 1.0 维护基线 | 保持现有 Native/Phoenix/admin-web 接口兼容，修复安全、依赖和发布缺陷 | 定向测试、构建、迁移重放和发布 smoke 通过 | 已完成基线，继续维护 |
| K1 | ForgeLab 身份接入 | 维护 `forgelab:read`、`forgelab:run`、`forgelab:premium`、`forgelab:admin`，提供 `/api/v1/forgelab/access` 和 session bridge | 真实浏览器完成登录、刷新、注销、目标来源校验、能力读取和管理员页面访问 | 已完成代码与定向测试，生产登录链路待复核 |
| K2 | Fly 生产运行 | 保持 readiness、CORS、主机限制、持久化卷和 scheduler 机器配置 | 生产健康检查、默认域名拒绝、自定义域名访问、迁移执行、卷路径可写和服务重启核验 | 已完成配置，需按发布窗口复核 |
| K3 | 管理页面闭环 | 按账号能力完成用户、角色、菜单、配置、通知、任务、审计、API Key 等页面的读取、分页、编辑、删除、批量和失败恢复矩阵 | Phoenix、Native、admin-web 分别完成真实 HTTP、数据库和浏览器闭环，记录每个接口差异 | 进行中 |
| K4 | 安全与兼容收尾 | 完成公网 OIDC、浏览器/硬件 Passkey、CSRF/Cookie、TLS/代理链、多节点恢复、备份恢复和敏感错误码差异核查 | 在目标环境使用独立数据和真实浏览器完成检查，失败项有回退和修复记录 | 待验收 |
| K5 | 发布维护 | 生成维护版本变更记录，验证镜像、迁移、health/readiness、备份和回滚 | 发布窗口检查通过，镜像与数据库迁移可重复执行，回滚边界明确 | 待执行 |

当时的后续执行顺序为 K1 生产端到端复核、K3 页面操作矩阵、K4 生产安全与恢复检查、K5 维护版本发布。支付系统写入 ForgeLab 付费权益前，必须先确定服务端权益记录、撤销时效和重复 webhook 处理规则；浏览器提交的 `plan` 和 `entitlements` 不作为可信来源。

下方按日期排列的章节保留历史过程和证据。历史章节中的“待完成”只表示当时的状态，此历史路线已被上方 S0—S7 取代。

## 2026-12-09 维护版本 1.1.3

- PR #2 CI/CD 优化已合并，默认测试 517 项与集成测试 212 项通过，覆盖率 61.34%。
- PR #3 用户删除 MFA 修复已合并，主线提交 `1f45e21782c032619bfa2e4b65229e8dec363fd4` 的 CI 与 Fly 部署已通过。
- PR #5 安全依赖升级已合并，默认测试 517 项、集成测试 214 项通过，覆盖率 61.36%，Hex 安全审计通过。见 [CI 48094323209](https://github.com/bruceblink/keystone-phoenix/actions/runs/48094323209)。
- PR #4 补齐会话恢复、导航及异步认证检查；集成测试发现未知权限版本变化不应恢复会话，已收窄至有服务端 MFA 登记证明的精确版本递增，保留原拒绝策略。维护版本号与发布说明随本 PR 更新。完整回归及镜像发布以实际 GitHub Actions 结果为准。
- K1 生产浏览器端到端、K3 完整页面矩阵、K4 目标环境安全与恢复检查仍待验收，本次维护版本不代表这些阶段全部完成。

## 2026-11-21 站内通知刷新

- Phoenix `0dd3d14` 为已登录的 LiveView 增加 30 秒站内通知刷新。面板关闭或查看详情时刷新未读数；列表打开时重新读取当前页。读取失败保留旧列表和未读数，并提供重试入口；打开详情时取消正在进行的列表刷新，避免迟到结果覆盖详情。注销或连接结束时取消计时器。
- PostgreSQL 18 隔离测试库的通知 LiveView 集成测试 7 项通过；格式检查和两项源码行数检查通过。Codex 内置浏览器在独立端口和测试账号下，验证面板关闭、列表打开及查看详情时的自动刷新，并在最终版本上复验列表和未读数更新。刷新期间打开详情的迟到结果由集成测试直接构造验证，尚未在浏览器中人为延迟真实请求复现。
- admin-web `579789b` 将角色列表、权限目录及角色成员缓存按账号和认证版本隔离；身份变化时不再复用旧列表占位数据，未取得角色读取权限时不请求成员。角色页测试 29 项、App 测试 4 项、类型检查和构建通过；测试输出 React 异步 `act(...)` 警告。Codex 内置浏览器连接隔离 Phoenix，将测试账号的旧访问令牌设为失效后，验证 401、刷新 200、角色列表重读和旧编辑草稿关闭。角色缓存对应流程尚未在 Native 上完成浏览器验收。
- 角色管理的写入闭环仍有缺口：公共权限守卫在令牌刷新后、权限数据暂缺时会卸载页面。若角色保存或 MFA 二次验证正在进行，失败或部分成功提示可能丢失。需要在拒绝未授权访问的同时保留操作结果；上述缓存修复未解决该问题。
- 双后端接口差异、其余页面的完整操作矩阵和 1.0 发布验收仍未完成。

## 2026-11-21 API Key 分页错误码

- Phoenix `a46f4bc`、Native `b159a02` 和 admin-web `21c9e45` 登记 `api_key_page_changed`，用于标识 API Key 分页回退期间结果再次变化、无法确认有效页码的情况。三端保持 HTTP 409；该错误可重试，admin-web 提示“API Key 列表已变化，请刷新后重试”。
- 跨仓库静态检查确认 Phoenix、Native、admin-web 和主目录的 42 个服务端错误码及默认 HTTP 状态一致；admin-web 的 4 个客户端本地错误码仍单独维护。
- 本轮补齐的是错误码登记与用户提示，不代表分页冲突的所有错误和重试路径均已验收。双后端接口及错误差异、其他页面操作矩阵、正式产物和部署验收仍未完成，1.0 发布验收仍未通过。

## 2026-11-20 收尾

- admin-web `3ce2906` 修复访问令牌失效后的会话恢复：刷新请求不再携带旧访问令牌，能力查询触发刷新时也更新认证版本，多个请求共用一次刷新。前端全量测试 342 项和构建通过。内置浏览器连接隔离 Native：将测试会话的访问令牌设为过期后，菜单请求返回 401，刷新和重试均返回 200；未保存的菜单草稿关闭，重新打开后显示服务端原有角色绑定。内置浏览器连接隔离 Phoenix：令测试会话原访问令牌失效后，同样完成刷新和菜单重读。Phoenix 另用隔离 PostgreSQL 测试真实 JWT 到期后不带 Authorization 刷新，结果通过。能力查询作为首个刷新请求及并发请求的缓存版本行为由前端自动化测试覆盖。
- 继续开发：Phoenix `8d703a0` 修复移动侧边栏遮罩的悬停颜色，内置浏览器验证遮罩保持半透明深色且点击可关闭。`8ef1ed2` 修复任务批量删除确认和当前日志清理，隔离 PostgreSQL 18 定向测试 17 项通过；内置浏览器验证最终版本的取消、Escape 和焦点返回，并在焦点调整前验证删除后详情和地址清理。
- Phoenix `bb9b6a5` 为原先使用 `phx-confirm` 的操作接入共享确认弹窗。相关 JavaScript 测试和 22 项 LiveView 回归通过；内置浏览器验证会话下线的取消、Escape 和确认。其他操作仍须逐项完成真实页面验收。
- Phoenix `a6a72b0`、`afbbb6f` 和 Native `71c5e5e` 支持角色成员服务端分页；未传分页参数时保留旧数组响应。admin-web `d4651cd` 支持两栏独立分页和旧数组兼容。Native 的隔离 MySQL 8.4 全量测试及构建通过；admin-web 的 78 项定向测试和构建通过。内置浏览器分别连接隔离 Phoenix 和 Native，验证翻页、分配后总数更新和返回第一页；Native 还验证了第一页分配后的刷新。权限差异、错误重试和其他页面仍须继续逐项验收。
- admin-web `1bbc10c` 将菜单目录和菜单角色绑定缓存按账号及认证版本区分。菜单页测试 21 项及构建通过；内置浏览器连接隔离 Phoenix，验证真实令牌刷新关闭未保存草稿，重新打开后显示服务端角色绑定。Native 后端的相同流程已按本节上方记录完成验收。
- Phoenix `768d05a` 按 Native 的实际 Java 空白判断和修剪规则处理 API Key 名称。隔离 MySQL 8.4、PostgreSQL 18 的双后端真实 HTTP 与持久化检查覆盖 Unicode 空白、ASCII 边界空白、空名称及 128/129 码点边界；对应 Phoenix 定向测试 21 项通过。该结果只覆盖本次名称输入矩阵，不代表其他 API Key 接口差异全部完成。
- 用户和角色等其他列表的缓存隔离需要另行核查。三端页面闭环、接口差异及 1.0 发布验收仍按上方清单继续，不以本次定向测试代替完整验收。
- Phoenix `9e0cb15` 修复 LiveView 管理表单的复选框和单选框尺寸、标签对齐与键盘焦点样式，保留 API Key 权限选择的网格布局。内置浏览器检查桌面和 390px 窄屏，控件保持对齐且可操作。
- Phoenix `efe1296` 将用户列表按 UUID 升序，与 Native 用户列表及 Excel 导出顺序一致。隔离 PostgreSQL 的用户接口 HTTP 回归 9 项通过；Native 隔离 MySQL 的 HTTP/XLSX 验收 1 项通过。
- Phoenix `c894987` 为 LiveView API Key 列表按当前页最近到期时间安排一次性计时。全部状态筛选在密钥到期后更新状态并禁用轮换；有效筛选会重读并移除过期密钥。读取失败时保留旧行并显示重试提示；切页、注销和 LiveView 结束时取消计时。Phoenix HTTP/LiveView 的 API Key 到期相关测试 6 项通过；内置浏览器在桌面视口验证页面停留跨过到期时间后的状态更新。390px 窄屏验收仅覆盖表单控件布局，不包括 API Key 到期行为。
- Phoenix `48c41c4` 修复有效筛选当前末页记录到期后页码越界：读取结果的总数已缩小时，系统只重读新的末页一次，并更新页码、记录数和列表；如果重读期间结果再次变化，则显示冲突提示并允许用户重试。PostgreSQL LiveView 相关测试 9 项通过。内置浏览器验证有效筛选第 2/2 页仅剩一条密钥，到期后自动回到第 1 页并显示 20 条有效记录。
- 上述提交只完成各自记录的功能和验收范围。双后端全部接口及错误差异、其他页面操作矩阵、正式产物和部署验收仍未完成，不能据此宣布 1.0 发布验收通过。

## 2026-11-19 页面与二次验证进度

- 当日收尾：Phoenix 的任务日志删除处理已修改，删除当前查看的任务时会清理详情和地址；隔离 PostgreSQL 18 的任务深链接测试 10 项通过。改动仍留在工作区，尚未进行内置浏览器验收或提交。继续时需在独立环境验证删除所选任务后日志面板和地址均清空，并确认删除其他任务不影响当前查看的日志。
- 当日收尾：admin-web 菜单目录查询已修改为随账号和认证版本区分缓存；菜单页测试 20 项及构建通过。改动仍留在工作区，尚未进行内置浏览器验收或提交。继续时需验证权限变化、令牌刷新后菜单目录按当前授权重新读取，并检查读取失败时的提示。
- API Key 名称两端带 Unicode 空白时的修剪方式存在源码级差异：Native 使用 Java `String.trim()`，Phoenix 使用 `String.trim/1`。实际 HTTP 响应和持久化结果尚未复现，暂不认定运行验收通过。
- 双后端用户名筛选差异已用隔离 MySQL 8.4、PostgreSQL 18 和真实 HTTP 接口复现：相同 ASCII 用户名使用精确输入及大写 ASCII 查询时两端均匹配；用 `café` 或 `CAFÉ` 查询时 Native 匹配、Phoenix 不匹配。Native 的数据库排序规则忽略重音，Phoenix 的查询使用 `ILIKE`。PostgreSQL 18 的 ICU 非确定性排序规则配合 `LIKE` 可处理该重音示例，但对 `æ`、`œ`、`ß` 的部分匹配与 Native 仍不同，不能据此认定完全兼容。本轮保留两端既有行为，尚未决定兼容处理方式。
- Phoenix `368f886` 在用户编辑表单中显示已有停用角色，未修改角色时保留绑定；明确取消后可选择启用角色，未绑定的停用角色不能新增。隔离 PostgreSQL 18 的相关 LiveView 测试 18 项通过；内置浏览器验证了只改资料保留绑定，以及取消停用角色、选择启用角色并保存。
- Phoenix `9b6f423` 将角色目录读取失败反馈传给用户表单。隔离数据库的真实 LiveView 测试验证错误提示、禁止创建和未写入用户；同一权限表故障会先影响浏览器会话，本次没有自然浏览器故障复现证据。
- Phoenix `4e0fb0c` 修复用户筛选按钮被拉伸的问题。内置浏览器验证桌面及 390 宽度：查询按钮尺寸正常，窄屏页面没有整体横向溢出，表格独立横向滚动。
- admin-web `38a3b37` 按当前地址中的任务选择读取日志，避免浏览器历史切换时沿用旧任务。定向测试 18 项及生产构建通过；内置浏览器连接隔离 Native，验证任务甲、任务乙和未选择状态的前进、后退。
- Native `1dcc846` 对 API Key 管理接口统一拒绝 API Key，列表、签发、轮换和撤销均返回 HTTP 403 `permission_denied`，与 Phoenix 一致；此前写操作的业务码为 `mfa_step_up_required`，HTTP 状态未变。隔离 MySQL 8.4 的定向 HTTP 测试 2 项通过。
- Native `a7b9896` 在用户管理接口返回已绑定的停用角色，认证信息继续只包含启用角色。隔离 MySQL 8.4 的用户角色 HTTP 测试 3 项通过，覆盖保留、移除、替换、拒绝新增停用角色和认证权限。Codex 内置浏览器连接隔离 Native，确认停用绑定可见并可移除，重新选择启用角色后保存成功。
- Native `a7b9896` 的隔离源码副本使用独立 MySQL 8.4 执行全量回归：294 项通过、无失败或跳过；Quarkus 构建通过。共享开发构建目录和其他进程未参与本次测试。
- Phoenix `c39549b` 在用户表单中同时检查角色数据范围与读取、分配权限。没有角色范围时不加载角色目录，允许创建未分配角色的用户。隔离 PostgreSQL 18 的定向 LiveView 和页面测试 13 项通过；内置浏览器验证提示和角色入口，实际提交及无角色绑定由 LiveView 集成测试验证。
- admin-web `d602a18` 为列表查询、分页及部分列表选择保留浏览器历史，输入过程不会逐字增加历史记录。前端全量测试 330 项及构建通过；内置浏览器连接隔离 Native 验证用户筛选、分页、后退和前进。其他页面的实际浏览器历史操作仍须按页面验收。
- 隔离 Native 的个人资料页面已在内置浏览器验证资料保存；本人改密接口验证了成功后旧令牌失效、新密码可登录。Native 连接下的改密页面提交尚未完成浏览器验收。
- Phoenix `8f63e5c` 修复用户列表刷新：保留筛选、页码和选择，读取失败时保留旧数据并允许重试。事件认证仍核验会话、用户和权限，但不再依赖岗位及部门名称的读取；基本用户资料继续更新。隔离 PostgreSQL 定向集成测试 6 项通过，内置浏览器验证了岗位表暂时不可用时的失败提示、旧数据保留及恢复后的重试。
- admin-web `5fa0d71` 允许移除用户已有的停用角色，移除后可选择启用角色，不能重新添加停用角色。内置浏览器连接隔离 Phoenix 完成移除、重新分配和保存；尚未在 Native 上完成同一页面流程。
- admin-web `1d119d8` 在本人密码更新成功后清除本地会话并返回登录页；更新失败或返回未更新时保留会话。内置浏览器连接隔离 Phoenix 验证弱密码失败、更新成功及使用新密码重新登录；尚未在 Native 上完成同一页面流程。前端本轮全量测试 329 项及生产构建通过。
- Native `fdb65f8` 将敏感操作需要二次验证的业务错误码改为 `mfa_step_up_required`，HTTP 403 保持不变。隔离 MySQL 8.4 的定向 HTTP 测试 17 项和构建通过；内置浏览器连接隔离 Native 验证导入触发二次验证、验证后继续并成功导入。当时共享构建目录被占用，后续已在隔离副本完成全量测试，结果见本节上方。

## 2026-11-18 恢复开发与验收进度

- Phoenix `8238ba8` 按监控资源分别处理读取失败、权限拒绝和重试，临时失败保留已读取的数据，权限拒绝清除数据。隔离 PostgreSQL 的 22 项定向测试通过；Codex 内置浏览器验证缓存统计失败时顶部显示部分不可用，主机与在线会话仍可用，恢复数据库后单项重试恢复正常。故障测试表已恢复原名。
- Phoenix `a73025d` 和 admin-web `da0b6e0` 按 `config:create` 与 `config:update` 控制配置页操作。隔离 PostgreSQL 测试和 Codex 内置浏览器验证了只读账号的入口，以及更新账号在 LiveView 和 admin-web 中保存配置；admin-web 连接隔离 Native 后也验证了同样的只读和更新操作。
- Phoenix `d40830e` 为用户导入的用户名重复和格式错误增加代码；Native `49bdf87` 增加用户名重复代码，并登记格式错误代码，保留原有可接受用户名规则。两端均保留逐行导入响应的 HTTP 状态。隔离 PostgreSQL、MySQL 8.4 和 HTTP 回归通过。admin-web `18e9116` 展示错误代码和中文说明，兼容旧服务未返回代码的结果；Codex 内置浏览器连接隔离 Phoenix 验证一行成功、一行重复失败及列表更新。跨项目目录核对包含 41 个服务端代码和 4 个客户端本地代码；其他通用错误仍须逐项拆分。
- Phoenix `bbd27db` 和 Native `8d3edb5` 允许已认证用户退出自己的会话，无需 `session:revoke`；撤销其他用户会话仍须相应权限，API Key 仍被拒绝。隔离 PostgreSQL 的 14 项及独立 MySQL 8.4 的 12 项 HTTP 测试通过，覆盖旧访问令牌和刷新令牌失效、其他会话不受影响。Native 保留 API Key 原有 401/403 状态与拒绝审计。admin-web `81a0b41` 在访问令牌过期时先刷新后退出，并在无法确认服务端会话撤销时清除本地令牌并提示用户；前端全量测试 325 项和构建通过。Codex 内置浏览器分别连接两套隔离后端，验证低权限账号退出后可直接重新登录；还在 Phoenix 修复前验证了服务端拒绝时的失败提示。
- Phoenix `c378ae2` 修复角色权限数量，并按具体角色权限显示操作。隔离 PostgreSQL 定向集成测试 25 项通过。Codex 内置浏览器使用仅有 `role:read` 和 `role:manage` 的账号，将目标角色权限由 0 改为 1；保存及刷新后均显示 1。
- Phoenix `c7df38b` 按账号权限选择登录后的页面，并在已登录状态验证深链接。角色账号进入角色管理，监控账号进入监控，没有管理页权限的账号进入个人资料。隔离 PostgreSQL 定向集成测试 43 项通过；内置浏览器验证角色账号登录后进入 `/roles`。
- Native `2f75801` 完成 V63 权限目录状态、菜单权限关系及旧字段兼容。独立 MySQL 8.4.13 验证了空库迁移、成功后重跑、部分执行恢复和三类冲突拒绝。菜单权限 HTTP 定向测试 4 项、Quarkus 构建与真实 OpenAPI 请求模型检查通过；历史 V59 的 MySQL 弃用提示保持原样。旧的 18091 验收实例曾返回部门列表 503，原因仍未确认。
- Phoenix `94bb51c`、Native `91322b7` 和 admin-web `7fc9c8d` 统一过期 API Key 处理：有效筛选排除已过期项，轮换过期项返回 HTTP 409 和 `api_key_expired`，不撤销旧记录或创建新记录。Phoenix API Key 集成测试和 Native 独立 MySQL HTTP 测试通过。
- Native `3c27140`、Phoenix `462547b` 和 admin-web `681e33f` 对齐 API Key 轮换范围。新密钥只保留旧范围与当前用户权限的交集；交集为空时两端均返回 HTTP 422 和 `api_key_scope_unavailable`，保留旧记录且不新增密钥。真实数据库和 HTTP 测试覆盖权限减少、恢复后范围不扩张、空交集与原记录状态。密钥认证阶段仍有差异：全部已授权范围失效时，Phoenix 返回 401，Native 的业务接口返回 403；为保持已有 HTTP 状态，本轮未修改该行为。
- admin-web `a5da6d9` 按权限显示 API Key 操作，并处理过期状态及列表结果跨越到期时间的边界。Codex 内置浏览器分别连接隔离 Phoenix 和 Native，验证动态权限选择、签发、轮换、撤销和过期筛选；只读账号入口在 Phoenix 上验证。前端全量测试 316 项、类型检查和构建通过。
- Native `bf5777c`、Phoenix `df7e694` 和 admin-web `01cd33b` 修复菜单已有停用角色绑定：替换角色时可保留或明确移除已有绑定，不能新增未绑定的停用角色，失败时原绑定保持不变。独立 MySQL 8.4.13 的 Native 菜单 HTTP 测试 5 项、Phoenix 菜单专项测试 9 项通过。Codex 内置浏览器分别验证 admin-web 连接两套后端，以及 Phoenix LiveView 编辑菜单时保留和移除停用角色。
- Phoenix `3e01d3d` 修复按权限跳转后的筛选、分页和操作反馈回归；PostgreSQL 全量集成测试 650 项通过，包含首次加载和同一页面地址参数切换。admin-web 更新后的全量测试 319 项、类型检查和构建通过。用户导入结果存在 `code` 字段的测试预期已由 `123b708` 修正；当时用户名重复与格式错误仍共用 `validation_failed`，后续已按本节上方记录处理。
- 其余管理页面的完整写操作矩阵、全部业务错误原因的唯一错误码、生产环境及正式发布验收仍未完成；不能据此宣布两套后端可以完整互换。

## 当前执行：按账号能力显示导航和读取监控

1. Native 和 Phoenix 增加同一路径的当前人类会话能力查询。返回当前有效权限和各资源的数据范围是否允许列表入口；不返回部门明细，不依赖权限版本缓存。拒绝 API Key，查询失败时返回原有授权错误。已有业务接口继续逐次鉴权。
2. admin-web 根据两端能力结果控制导航和路由，保留有权访问的原目标；无可访问页面或能力读取失败时提供明确提示和重试。Phoenix LiveView 同步核对普通账号的入口及操作权限。
3. admin-web 将监控数据分项读取，单项失败时保留其他可读取资源；权限拒绝不得显示为模拟数据。各项重试和原有敏感操作验证保持独立。
4. 验收使用独立 MySQL、PostgreSQL 和 Codex 内置浏览器，覆盖多角色、数据范围、无权限、权限变更、依赖失败、低权限登录及部分监控可用。两端分别执行定向接口测试，前端执行定向测试、全量测试和生产构建。

回退时分别回退各项目本次能力接口、导航和监控改动的提交；不回退现有数据迁移或关闭其他测试服务。上述内容包含已完成项与待完成项，不代表替换验收已经通过。

admin-web `1134aa8` 已拆分服务器、缓存和在线会话读取与重试。服务器接口返回真实内存数据时，页面只保存打开期间最近 30 分钟、最多 120 个采样点；读取失败和开发模拟数据不会生成采样。前端全量测试 250 项和生产构建通过。Codex 内置浏览器通过隔离 Phoenix 和临时代理验证缓存持续返回 403 时，服务器和在线会话仍可见、缓存独立提示和重试；图表实际采样点随刷新增加。120 点上限和读取失败时不生成新点由自动化测试覆盖。

Phoenix `b729358` 按用户新增、编辑、删除和导入的具体权限显示入口。无法读取或分配角色时，编辑资料不提交角色变更；具备角色配置权限但目录读取失败时禁止新增。用户表单也正确提交启用和停用状态。隔离 PostgreSQL 定向集成及组件测试 28 项通过、2 项排除；内置浏览器验证低权限账号编辑、停用、启用并保留原角色，以及有新增权限但无角色权限时创建未分配角色的账号。React 对后一种新增权限组合的行为仍需对齐。

Phoenix `a75ff1d` 对齐本人资源范围：个人资料和 API Key 除要求目标为本人外，还要求启用角色具有 `SELF`、`ALL` 或 `TENANT` 范围；单独 `OWNER` 范围按 Native 行为拒绝。隔离 PostgreSQL 真实 HTTP 与范围测试共 10 项通过；拒绝仍返回 HTTP 403。

Native `52bc082` 和 Phoenix `d4fc446` 提供当前账号能力接口。Phoenix 隔离 PostgreSQL 的真实 HTTP 与范围测试共 35 项通过，覆盖多角色、数据范围、拒绝 API Key 和数据库故障。admin-web `21666bb` 按能力过滤侧栏和页面，监控分项按权限读取；全量测试 276 项和生产构建通过。Codex 内置浏览器分别连接两套隔离后端，验证低权限登录和默认落点；Phoenix 验证无权地址登录后进入可访问页面，并通过本地代理验证能力接口返回 503 时显示错误、重试和退出。其他页面的操作权限仍需逐项验收。

admin-web `f8892ac` 将侧栏固定的“API 正常”改为能力读取状态。组件测试和 Codex 内置浏览器验证了正常、失败及服务恢复后的重试；该状态只说明能力接口的读取结果，不代表其他接口均正常。

admin-web `0b5ebf9` 按具体权限控制用户新增、编辑、删除和导入导出；无法读取并分配角色时，新增不绑定角色，编辑保留原角色。用户页定向测试 30 项和构建通过；Codex 内置浏览器连接两套隔离后端验证无角色创建和低权限入口，并在 Phoenix 上验证编辑后角色保留。`2837b35` 同样按权限控制岗位新增、编辑、删除和导出；定向测试 8 项通过，内置浏览器连接隔离 Native 验证只读账号的列表与操作入口。其他管理页面仍需处理细分权限。

admin-web `9627197` 按角色操作权限控制入口，提供独立权限编辑，并在角色资料保存成功、权限保存失败后只重试权限写入。角色页定向测试 27 项通过，全量测试 287 项和构建通过。Codex 内置浏览器连接隔离 Native，验证只读账号、仅有角色权限管理能力的账号，以及本地代理模拟权限保存失败后的提示和恢复。Phoenix LiveView 角色页的细分入口仍在处理。

admin-web `634e38a` 按部门新增、编辑和删除权限显示操作，并保留后端针对具体节点的数据范围拒绝。部门页定向测试 13 项、全量测试 291 项及构建通过。Codex 内置浏览器连接当前源码启动的隔离 Native，验证只读账号可读取部门、筛选和重置，且不显示写操作。另一个先前启动的 Native 验收实例对管理员和只读账号均返回部门列表 503；该实例运行较早构建，且缺少异常日志，尚不能确认故障根因。当前源码在新实例和新数据库可正常读取，该对比不证明旧实例故障已修复。

admin-web `f4faaf0` 按菜单权限控制入口；无权限时不提交权限标识或角色绑定，未修改绑定时不重写。角色绑定失败后保留已保存的菜单和草稿，只重试绑定；没有 `menu:update` 的创建账号也可完成重试。定向测试 23 项通过；本切片最终提示修改前全量测试 302 项和构建通过，提示修改后定向测试通过。Codex 内置浏览器连接隔离 Native，验证低权限创建提示、绑定失败和恢复重试。

两端读取菜单角色绑定时包含停用角色，但替换绑定只接受启用角色。前端暂时阻止改动含停用角色的绑定，并说明原因；完整后端修复仍未完成。菜单权限标识的字段权限、清空和有效目录校验也存在差异；Native 的历史字符串字段与菜单权限关联表正在一起处理。

API Key 审查发现，两端 `active` 筛选目前只检查撤销状态，可能包含已过期密钥；轮换也可能沿用已过期的到期时间，两端对旧权限范围的处理还不一致。前端正在区分过期状态并阻止产生立即失效的轮换结果；后端筛选、轮换及权限范围仍需对齐并验收。

Native `b523522` 将密码策略拆分为 8 个原因，HTTP 状态保持 422，Excel 行错误保留原有字段并补充代码；隔离 MySQL 全量测试 278 项和构建通过。admin-web `01a2ea5` 显示各原因的中文提示；内置浏览器连接隔离 Native，验证长度和缺少大写字母的提示及诊断代码。Phoenix `328e17d` 对齐密码策略、用户创建字段校验及用户编辑密码行为；隔离 PostgreSQL 的 53 项测试和格式、编译、行数检查通过，三端目录核对为 37 个服务端代码。内置浏览器连接隔离 Phoenix，验证弱密码错误、失败时原资料不变，以及合规密码更新后使用新密码登录。其他业务错误原因和入口仍需逐项拆分与验收。

Native `87608c8` 要求创建、更新和导入用户时，非空角色列表必须具有 `role:assign`；空角色列表保持 Phoenix 的既有行为。隔离 MySQL 的 28 项相关接口测试和构建通过，覆盖有权限、无权限、无角色和导入时的 MFA 流程。角色成员操作的两端入口都要求 `ALL` 或 `TENANT`；在当前范围规则下，满足此条件的主体同时具有全量用户范围。隔离 Native 的真实 HTTP 验证了 `SELF` 范围返回 403 且不写入，以及 `ALL` 范围允许绑定，因此没有增加不可达的重复检查。

## 2026-11-18 相同密码业务错误码

- Native `21f2790`、Phoenix `f5823aa` 和 admin-web `c2fa656` 登记 `password_same_as_current`，用于已验证当前密码后，新密码与当前密码相同的情况。首次改密接口保持 HTTP 422；Phoenix 个人改密接口也使用该代码，保持原有 422。
- Native 在独立 MySQL 8.4 测试库运行全量构建，97 个测试套件、269 项测试通过。Phoenix 在独立 PostgreSQL 18 测试库运行密码接口和目录定向测试，25 项通过，并验证被拒绝时密码哈希与会话不变。前端错误提示与反查测试通过，生产构建通过；三端静态目录检查为 29 个服务端代码和 4 个客户端本地代码。
- 本轮前端初始改密会先在本地拦截相同密码，因此没有以该页面声称服务端错误提示的浏览器验收。密码策略其他原因已在两端拆分；其他通用错误仍需按具体原因拆分。

## 2026-11-18 用户编辑与角色目录权限

- admin-web `58f8c40` 允许具备用户编辑权限但无法读取角色目录的人员保存基础资料。角色目录读取中禁止保存；读取失败时提示原角色会保留，提交时不包含角色变更。新增用户仍须先成功读取角色目录。全量测试 240 项和生产构建通过。
- Codex 内置浏览器使用独立 PostgreSQL 18 的低权限账号验证：账号仅有 `user:read` 和 `user:update`，角色目录返回 403；修改测试用户展示名后保存成功，列表显示原有 `common` 角色。重试、读取中及新增用户的行为由组件测试覆盖。
- Native 全量测试曾使用本轮浏览器验收使用的 3314 隔离 MySQL 库。测试报告为 269 项通过，但由于没有运行前快照，无法证明全量测试没有改变该库的其他验收数据；后续全量测试改用单独的新库。

## 2026-11-18 LiveView 深链接与审计刷新

- Phoenix `1d1b862` 在登录后恢复菜单、组织、登录日志和操作审计的筛选与有效页码；无权限时仍返回监控页。会话失效后保留原地址，再次登录后回到原列表。目标列表读取失败时保留地址并显示错误，非目标审计数据暂不可用不再阻断登录。
- 登录日志刷新复用状态转换，避免 `SUCCESS` 等筛选被忽略。隔离 PostgreSQL 的 36 项定向集成测试通过，覆盖四种登录状态、目标及非目标审计表故障、第二页刷新和会话失效后重新登录。格式、编译告警和源码行数检查通过。
- Codex 内置浏览器验证了菜单和组织筛选深链接、两个审计列表的第二页，以及会话被另一登录接管后重新登录并恢复操作审计筛选与第二页。登录日志第二页刷新后仍保留筛选、页码和地址。浏览器数据为隔离测试数据；其他页面和生产环境验收仍未完成。

## 2026-11-18 部门归属与审计显示

- Phoenix `4bf4400` 对齐用户更新时的部门参数：未提供有效部门且未要求清除时保留原部门；明确清除时删除归属；同时提供有效部门和清除标记时以有效部门为准。隔离 MySQL 与 PostgreSQL 的真实 HTTP 请求验证了上述组合，Phoenix 定向集成测试通过。
- admin-web `752c852` 在勾选清除部门后清空并禁用部门输入，提交明确的清除请求。全量测试 232 项和生产构建通过。Codex 内置浏览器分别连接隔离 Phoenix 与 Native，验证清除后列表和编辑表单的回读；连接 Phoenix 时也验证了未勾选清除而留空输入会保留原部门。
- Phoenix `f599616` 让 LiveView 操作审计复用接口的字段映射，显示业务动作、资源编号和详情。定向测试 7 项通过；Codex 内置浏览器验证更新操作显示为“修改”。
- Phoenix `db9970d` 修复用户管理更新 `displayName:null` 时的数据库错误，与 Native 一样保留原展示名，同时允许更新其他字段。隔离 PostgreSQL 真实 HTTP 集成测试与部门更新测试共 2 项通过；个人资料接口的展示名校验保持原有行为。
- Native `73d598f` 将无效格式或不存在的部门编号改为 HTTP 422 `validation_failed`，与 Phoenix 对齐；修复前这些请求返回 503。隔离 MySQL 的真实 HTTP 测试覆盖新增、更新、失败后原资料不变和有效部门更新，相关范围及用户测试共 17 项通过，构建通过。其他通用错误码和完整页面写操作矩阵仍需处理。

## 2026-11-18 审计日志过期页码

- admin-web `3dd5910` 在登录日志和操作审计读取成功后，将超出总页数的书签恢复到最后有效页；读取失败时保留原地址。全量测试 234 项和生产构建通过。Codex 内置浏览器连接隔离 Native，验证登录日志回到第 1 页、操作审计回到第 2/2 页；失败后重试的结果由组件测试覆盖。

## 2026-11-18 任务日志失败恢复与用户筛选核查

- admin-web `1abf699` 在任务日志非首页读取失败时提供返回上一页的入口；第一页首次读取失败仍显示重试。全量测试 229 项和生产构建通过。Codex 内置浏览器连接隔离 Native，并通过本地代理让第二页持续返回 503；页面显示错误，返回第一页后地址和日志一致。
- 两套新建数据库的真实 HTTP 查询确认：用户名大小写和 `%`、`_` 通配符的已测行为一致；Native 的 `utf8mb4_0900_ai_ci` 对重音不敏感，Phoenix 的 `ILIKE` 对重音敏感。已测 NFC/NFD、`ß`/`SS` 和 `ﬃ`/`ffi` 均保持区分。
- 在独立 Native 测试库改用 `utf8mb4_0900_as_ci` 后，常见重音结果与 Phoenix 接近，但土耳其语 `İ`/`i` 仍有差异；对两边输入做小写比较的补充结果仅为 SQL 表达式证据。更改 Native 排序规则或通配符语义会改变现有查询行为，本轮未修改两端实现，不能将 Unicode 筛选判定为一致。

## 2026-11-18 用户深链接和配置校验

- Phoenix `84dd33c` 在用户有权限时，于登录后恢复用户列表的用户名、展示名筛选和服务端页码。读取失败时保留地址并显示错误；无权限时返回监控页。隔离 PostgreSQL 测试覆盖登录、读取失败、无权限和首次改密后的重新登录，与任务深链接回归合计 12 项通过。Codex 内置浏览器验证了 21 条筛选结果的第 2 页及原地址。
- admin-web `264cdf5` 在配置键或值真正修正后清除对应必填提示，空格和修改其他字段不会隐藏当前错误。全量测试 227 项、生产构建通过；Codex 内置浏览器连接隔离 Native 验证了键和值的空白输入及修正行为。
- 两端其他页面的完整深链接和写操作矩阵、Unicode 用户筛选一致性，以及生产环境验收仍未完成。

## 2026-11-18 站内通知分页验收

- Phoenix `034a1d9` 和 Native `67afa57` 的通知接口按每页 50 条返回数据；显式页码响应包含 `page`、`hasMore` 和全部未读数。未传页码时保留原有响应字段。两端仍按当前用户隔离通知。
- Phoenix LiveView `b3db95e` 和 admin-web `767afec` 支持翻页、通知详情、已读和返回当前页。admin-web 在下一页加载期间保留当前账号最近一次读取的未读数，避免铃铛红点短暂消失。
- 隔离 PostgreSQL 18 中，Phoenix 通知控制器和 LiveView 定向集成测试共 12 项通过；admin-web 30 个测试文件、226 项测试及生产构建通过。Codex 内置浏览器分别验证 Phoenix LiveView、admin-web 接 Phoenix、admin-web 接 Native：超过 50 条通知时可打开第 2 页，查看旧通知后未读数减少，返回列表时保留第 2 页。Native 中文通知在测试数据按 UTF-8 正确写入后正常显示。
- 本次测试曾误用已有的 Native 浏览器测试数据库，在其 `keystone` 库执行 Flyway V60–V62 并写入 60 条测试通知。已核对插入前后记录和本次写入标识，删除这 60 条通知并确认通知表恢复为空；该数据库的迁移未回滚。后续测试改用新建的独立 MySQL 8.4 测试库。此前的完整页面写操作矩阵、OIDC、硬件 Passkey、多节点和生产代理链验收仍未完成。

## 2026-11-18 私有站内通知

- Phoenix 和 Native 均提供当前用户通知列表、详情和幂等已读接口，拒绝 API Key 读取。API Key 签发、轮换和首次撤销会在业务事务内生成通知；通知和公告分别存储，通知不包含密钥明文或摘要。
- admin-web 切换 Native 和 Phoenix 后，Codex 内置浏览器均验证了通知列表、三种密钥事件、详情与已读数；Phoenix LiveView 也验证了登录时未读提示、签发后刷新、详情和本地时间。通知在加载后被删除时，两种界面均可从错误提示刷新列表。
- Phoenix 本轮全量集成回归为 561 项通过；之后针对已删除通知的恢复入口补充的定向测试为 45 项通过。Native 全量测试为 258 项通过，admin-web 全量测试为 185 项通过；恢复入口随后另通过组件与浏览器定向测试。完整页面写操作矩阵和生产环境验收仍未完成。

## 2026-11-18 任务最近运行状态对齐

- Phoenix 在任务和执行日志写入时同步保存最近状态和时间，并从已有日志回填。接口返回 `lastStatus` 和 UTC `lastRunAt`；LiveView 按浏览器本地时区显示，与 admin-web 保持一致。
- PostgreSQL 18 定向测试覆盖成功、失败、跳过及迁移重放。Codex 内置浏览器核验了任务列表中的“最近成功”和本地时间；隔离测试服务和数据库在验收后清理。Phoenix 在保存最近状态失败时会回滚同事务的日志；Native 当前的失败处理不同，该差异仍需后续评估。
- 其他页面的写操作矩阵、硬件 Passkey、多节点和生产代理链验收仍未完成。

## 2026-11-18 批量删除参数错误回归

用户批量删除缺少规范 `ids` 参数时，认证入口仍检查操作权限，再由控制器返回原有的 HTTP 422 参数错误。存在目标时继续检查数据范围。真实 PostgreSQL HTTP 定向测试为 10 项通过，覆盖无权限、越权目标和旧参数的处理。

批量删除的无效 UUID、空值和非字符串参数也返回 HTTP 422 `validation_failed`；有效编号允许首尾空格，与 Native 一致。权限检查先于参数检查，合法目标仍逐项检查数据范围。PostgreSQL HTTP 回归为 12 项通过，覆盖混合无效目标不发生部分删除。

旧服务测试此前只提供权限标识，没有有效角色范围；现使用测试数据库中启用的 `admin` / `ALL` 角色构造测试主体，保留 SELF 范围及无权限拒绝断言。授权相关 PostgreSQL 测试为 53 项通过，包含角色删除与密码重置并发测试。

## 2026-11-18 MFA 最近认证与页面策略回归

- Phoenix 新增会话 MFA 认证时间、强度和方式字段。TOTP/恢复码登录记录本次验证时间；step-up 在会话行锁事务内同时更新验证记录和当前 access token ID。敏感操作要求当前会话、用户、客户端和 token ID 一致，账号因子仍启用，验证时间不超过 600 秒，token AAL 为 `AAL2`，AMR 为 `otp` 或 `recovery`。`webauthn` Passkey 登录虽为 AAL2，但不满足这项敏感操作检查。
- REST 和 LiveView 普通敏感操作、MFA 管理、Passkey 注册都按账号策略检查。用户导入继续强制 step-up。策略关闭时，普通用户写操作不要求 MFA。MFA 管理端点仍独立检查 `mfa:manage`；Passkey 注册要求有效人类会话和账号策略，但不要求 `mfa:manage`。REST 拒绝保持 403，认证状态读取失败使用既有 503 和 `authorization_unavailable`。
- 新迁移 `20261118150000_add_mfa_session_verification_state` 使用 `add_if_not_exists`。隔离 PostgreSQL 18 测试库验证了缺少一列时重放迁移、列已存在时再次重放；两次均成功，最后只存在一个迁移版本记录和三列。
- 真实 PostgreSQL 定向集成测试覆盖了策略关闭时的 AAL1 写入、恢复码登录、OTP step-up、600 秒期限、刷新后的 AAL1、用户/会话/客户端/token ID 绑定、已撤销会话、因子停用、Passkey `webauthn` 拒绝，以及 token ID 冲突时会话字段整体回滚。LiveView 测试覆盖策略关闭时普通敏感事件放行和导入强制 step-up。启用策略的旧 LiveView 用例已显式设置 MFA 策略，并保留原操作断言。
- Codex 内置浏览器在独立 PostgreSQL 18 测试库中完成实际窗口验收：MFA 策略关闭时，管理员创建角色并在列表中看到新角色；用户导入开始后显示需要二次认证。测试服务已停止，临时数据库已删除。未验证硬件 Passkey 仪式。
- Native/Phoenix 仍有已确认的状态码差异：未登记 MFA 时创建 step-up 请求，Phoenix 返回 422，Native 返回 409。本轮保持现有 HTTP 状态，不统一错误映射；登录和 verify 的上下文差异也未在此处合并。step-up 认证请求会先被消费，再签发 token 和更新会话；后续失败时需重新创建认证请求，Native 当前采用相同顺序。Phoenix 在验证前检查会话有效，但最终替换 token 的行锁查询没有再次检查到期时间；Native 会在最终替换时检查。该到期边界本轮未扩展处理。
- API Key 的 `permission:manage` + `SELF` 数据范围绕过已由 Phoenix `409f9de` 修复；本轮继续让人类用户按角色范围访问，并将 API Key 的 `ServiceSubject` ID 与所属用户的 `OWNER` 范围和数据库用户外键区分。真实 PostgreSQL 范围测试分别为 56 项和 43 项通过；同一账号的 API Key 与人类会话可交叉访问各自创建的任务和公告，其他账号被拒绝。认证主体与凭据 ID 仍保留在认证上下文，授权审计记录同时保存所属用户和服务主体标识。

隔离 PostgreSQL 18 测试库中的全量集成回归在最后一次 Passkey 权限测试调整前为 `541 passed`。该测试调整后，MFA 定向集成回归为 `4 passed`。本地没有执行硬件 Passkey 仪式、多节点恢复、CSRF/Cookie 浏览器行为或生产代理链验收；这些检查仍需单独安排。

## 2026-11-16 业务错误码目录基线

跨项目错误码目录见 [`11-business-error-code-catalog.md`](11-business-error-code-catalog.md)。Phoenix `56ba348`、Native `aea1a35`/`7cb6533` 和 admin-web `33c20ff`/`dd1b280`/`9e6e5e9` 当前登记相同的 21 个服务端代码；其中 Phoenix `56ba348` 补齐了 `mfa_invalid_code`、`mfa_state_conflict` 和 `https_required`，admin-web `9e6e5e9` 补齐了缺少业务码的失败响应兜底。admin-web 另有 4 个客户端本地代码，不能进入服务端响应。目录规则明确了代码到业务条件的反查、HTTP 状态保持和 `authorization_unavailable`、`invalid_credentials` 的兼容范围。

本轮静态验证：`python3 scripts/check_error_code_catalog.py --native-root ../keystone-native --admin-root ../keystone-admin-web` 通过，规范服务端代码 `21` 个、客户端本地代码 `4` 个，Phoenix/Native/admin-web 集合和默认状态 `21/21` 一致；Python 语法检查和 `git diff --check` 通过。该静态结果不替代真实 HTTP、数据库、浏览器和生产代理验收。

## 2026-11-16 错误码反查与读取失败闭环增量

- 错误码反查入口已在三端统一。Phoenix `27fd9bd` 增加 `ErrorCatalog.lookup/1` 和 `ApiResponse.error_lookup/1`；Native `f282c99` 增加 `ErrorCode.find(String)`，未知代码返回空结果并保留原兼容降级；admin-web `adc3db0` 增加 `lookupBusinessError(code)`，`errorDiagnostic` 同时输出错误码、业务含义和请求标识。三端都可以从稳定错误码找到唯一业务条件，不依赖可读 `message` 猜测。
- Phoenix `b45e40d` 补齐用户列表、任务列表和任务日志的读取失败结果。刷新失败时保留旧数据，显示带业务错误码的重试反馈；成功刷新后清除反馈。admin-web `e1fc667` 补齐通知公告旧数据刷新失败反馈，保留原列表并支持重试。
- 本轮验证：Phoenix `MIX_ENV=test mix test --include integration` 为 `422 passed`；admin-web `pnpm test:run` 为 `21 files / 107 tests passed`，`pnpm typecheck` 和 `pnpm build` 通过；Native `./gradlew test --no-daemon --rerun-tasks` 与 `./gradlew quarkusBuild -x test --no-daemon` 均 `BUILD SUCCESSFUL`；跨项目错误码静态检查继续通过。

本轮完成了错误码反查、Phoenix 两类 LiveView 读取失败和 admin-web 公告刷新失败。其余页面的完整加载失败、编辑、分页、批量写入和详情返回矩阵仍需逐页补齐；错误反馈目录验证不替代真实浏览器、OIDC、硬件 Passkey、CSRF/Cookie、多节点和生产代理链验收。

## 2026-11-16 第二批页面读取闭环增量

- Phoenix `4cbfcdf` 将系统公告、字典类型和字典条目的 LiveView 刷新与选择事件改为结果式读取。读取失败时保留已有 rows，反馈使用稳定业务错误码；成功读取后清除反馈。
- admin-web `8b302f0` 补齐字典类型和字典条目的旧数据刷新失败状态，并新增字典条目刷新入口；`d090f13` 将错误码、业务含义和请求标识接入所有已有旧数据刷新面板；`db884f3` 继续补齐字典页面的诊断标识。
- 本批定向验证：Phoenix 系统和 LiveView 回归 `21 passed, 1 excluded`；admin-web StaleQueryError、用户、公告和字典页面回归 `20 passed`，类型检查通过；跨项目错误码静态检查通过。

第二批关闭了 Phoenix 系统字典/公告和 admin-web 字典的读取刷新缺口。仍未完成的范围是其他页面逐页的编辑、分页、批量写入、详情返回矩阵，以及真实可视浏览器、OIDC、硬件 Passkey、CSRF/Cookie、多节点和生产代理链验收。

## 2026-11-16 第三批页面读取闭环增量

- Phoenix `61617bf` 补齐岗位列表刷新失败处理。失败时保留旧数据和筛选条件，显示稳定错误码反馈；成功重试后清除反馈。
- admin-web `c79a1b0` 和 `acee1c3` 补齐菜单、角色和组织的旧数据刷新失败处理。页面保留原菜单树、角色列表或组织树，并提供带错误码诊断的重试入口；首次读取失败仍显示原错误态。
- 本批定向验证：Phoenix 岗位和组织 LiveView 回归通过；admin-web 菜单 8 项、角色/组织 10 项通过，类型检查和差异检查通过。剩余页面矩阵和外部验收边界保持不变。

## 2026-11-16 错误反馈与接口集合增量

- admin-web `3d28cee` 将所有页面的初次读取错误统一为安全提示、错误码、业务含义、请求标识和重试入口；`2df33b3` 将 API Key 签发、轮换、撤销和批量删除确认接入同一诊断组件，保留表单和确认上下文。
- Phoenix `339d2b6` 将登录日志和操作审计的刷新、筛选读取失败改为保留旧 rows、筛选条件和稳定错误码反馈；成功重试后清除反馈。
- Phoenix `b365483` 新增跨项目 API 路由静态检查，当前确认 admin-web 使用 74 条 API 路由，Native/Phoenix 均提供 108 条 `/api/v1` 路由和 1 条 JWK 路由，无旧路径标识和重复路由。
- 最新全量验证：Phoenix `425 passed`；admin-web `23 files / 118 tests passed`，类型检查和构建通过；Native Gradle 测试与 Quarkus 构建成功；错误码和接口集合静态检查通过。

API Key 权限目录模态框和其他写操作仍有少量页面使用旧错误提示组件；监控、系统配置和剩余页面的 LiveView 读取失败仍需继续补齐。

## 2026-11-16 第五批查询状态增量

- Phoenix `06b4708` 补齐监控快照和系统配置的结果式读取，`9245e78` 将鉴权辅助逻辑拆分以保持源文件不超过 600 行。刷新失败时保留旧快照或配置列表，显示稳定错误码反馈；成功读取后清除反馈。
- admin-web `e0d84f6` 为角色和组织页面保存并恢复命名 URL 查询参数。刷新、重置和角色页面前进/后退均已通过定向测试，未改变 API。
- 本批定向验证：Phoenix 监控、配置和只读面板回归 `26 passed`；admin-web 组织 URL 状态回归 `13 passed`。真实可视浏览器和外部安全链验收仍保持未完成状态。

## 2026-11-16 第六批写操作诊断增量

- admin-web `720f301` 将配置、公告、字典类型、字典条目表单和角色导出错误接入 `ActionError`。页面显示安全提示、业务错误码、业务含义和 `requestId`，保留校验错误、输入内容和关闭行为。
- 本批全量验证：admin-web `23 files / 116 tests passed`，类型检查、构建和差异检查通过。剩余少量表单和导出入口仍需按同一组件继续核对。

## 2026-11-16 第七批错误闭环增量

- admin-web `bd14dde` 将用户/角色保存失败、用户导出和角色删除接入统一 ActionError，失败时保留表单和确认上下文。
- Phoenix `a8489cb` 将组织、岗位、角色、菜单缺失记录统一映射为 `resource_not_found`，保持原文案和 LiveView 行为。
- 本批验证：admin-web `23 files / 118 tests passed`，类型检查和构建通过；Phoenix 定向反馈与编辑回归 `16 passed`。剩余岗位、任务、菜单等写操作仍需继续核对。

## 2026-11-16 闭环修复增量

- Phoenix API Key 已将已撤销和不存在的资源错误分别统一为 `resource_conflict` 与 `resource_not_found`，保留原有 409/404 状态；任务并发跳过仍返回 `200` 和 `triggered=true`，与 Native 一致。对应提交为 `f9edf97`、`a5de81e`。
- Phoenix 字典条目、登录日志、操作审计和任务日志的空结果只显示空态，不再渲染空表头；对应提交为 `84b7b8e`，全量集成测试为 414 项通过。
- admin-web 菜单角色目录和菜单角色绑定读取失败时显示明确错误、提供重试并禁止保存；已有数据刷新失败时保留旧数据并显示重试入口。对应提交为 `7a88836`、`2c79ff7`，当前全量测试为 95 项通过，并通过类型检查和构建。

当前仍有发布证据缺口：LiveView 部分事件反馈仍未覆盖所有事件入口；其余页面的完整加载、错误、编辑、分页和批量写操作矩阵，以及 URL 查询状态、可视浏览器窗口、OIDC、硬件 Passkey、CSRF/Cookie、多节点和生产代理检查仍需独立验收。

admin-web `4ccc35d` 已为 Users、Jobs、LoginLogs、OperationsAudit 保存筛选、分页和任务详情状态到命名 URL 参数；其余页面仍需按同一规则评估。Phoenix LiveView 事件反馈错误码已在 `2a0f785`/`da169cb` 增加稳定字符串代码，后续仍需覆盖所有事件入口。

## 2026-11-15 当前审查与下一轮主线

本轮审查以 Phoenix `79ce1dc`、admin-web `86ea75a` 和 Native `779d80b` 为代码基线。`/api/v1` 接口集合共 108 条，包含 `/api/v1/health`，业务方法分布为 `GET 42`、`POST 29`、`PUT 20`、`DELETE 17`；标准 JWK Set 另有 1 条路径。归一化后 Native-only、Phoenix-only 和重复 `HTTP method + path` 均为 0。admin-web 当前调用的接口全部存在于两个后端，Swagger 文档入口不计入 `/api/v1` 接口集合。

前端闭环要求已写入全局记忆并作为本阶段验收条件：每个页面必须完成入口、查询或筛选、加载、成功、错误、空态、分页、编辑/删除/批量操作、详情和结果回到当前页面的完整逻辑；按钮不能只改变视觉状态，也不能跳转到错误的管理页面。通知铃铛只展开站内通知列表，点击列表项显示详情；登录在当前浏览器已有有效会话时直接进入 dashboard，其他活动会话返回 409 时显示取消/强制登录弹窗，强制选项继续传递到 API 和 MFA 流程。

本轮已完成通知列表/详情、通知读取错误重试、活动会话登录确认、MFA 阶段活动会话强制接管、严格 Native DTO 字段、API Key 重复配置入口清理、旧审计删除权限与迁移清理、无对应接口的审计权限标识清理、Swagger Try-it-out 地址和 CSP 修复，以及 LiveView 来源徽标和 admin-web 窄屏标题布局修复。Phoenix 集成测试当前为 410 项通过；admin-web `pnpm test:run` 为 86 项通过，并已通过 `pnpm typecheck` 和 `pnpm build`。Native `./gradlew test --no-daemon --rerun-tasks` 返回 `BUILD SUCCESSFUL`。

Native 和 Phoenix 的同一份 admin-web 已通过 Chrome CDP 页面验收：活动会话 409 的取消/强制接管、MFA 继续、注销、站内通知列表/详情和通知铃铛不跳公告管理均通过；280、320、390、768 和 1280 宽度没有横向溢出。Codex 内置浏览器已优先打开页面，但当前会话只能排队打开、不能保持交互，因此本轮记录为 headless 实际页面证据，不声称可视窗口通过。

下一轮按以下顺序执行：

1. 按页面矩阵补齐剩余页面的加载、错误、分页、编辑、批量写入和详情返回验收，并记录每个后端的结果；未具备真实页面证据的项目保持未完成状态。
2. 复核菜单类型选项、角色与用户分配入口，以及保留的头像专用接口是否属于正式发布范围；未确认过时前不删除可被其他客户端使用的接口。
3. 安装或接入 Playwright 与 axe-core 后，执行登录、侧栏抽屉、通知弹层、菜单树和表单焦点的自动化回归；工具不可用时只报告代码和组件测试证据。
4. 继续执行公网 IdP、浏览器/硬件 Passkey、CSRF/Cookie、多节点恢复、生产代理链和正式发布窗口验收。这些检查不由本地代码测试替代。

当前回滚边界：通知和登录确认可按提交独立回退；接口路径、权限标识、响应字段和数据库迁移不因 UI 回退恢复旧重复接口。

更新日期：2026-11-15。本次文档审查基于已推送代码基线 `2459df9`。认证会话、MFA、API Key、标准 JWK Set、持久化 JWK 注册表、入口级资源范围矩阵、运行时 HTTPS 检查、OIDC Authorization Code + PKCE 和 Phoenix Passkey 已完成代码实现及本地数据库测试；step-up 使用短时 AAL2 access token，刷新后重新回到 AAL1。当前默认测试为 320 项通过、43 项排除，集成测试为 363 项通过；严格编译、格式和源码行数检查通过。OIDC 使用服务端生成的 state、nonce 和 verifier，Passkey 使用一次性 challenge、受控 RP/origin、公钥和签名计数器。PostgreSQL 18 迁移、重复迁移、认证 HTTP 链路、并发边界、单进程崩溃重启后的旧访问令牌恢复、非用户资源入口范围矩阵、本地 OIDC provider 实际重定向链、临时 TLS 终止代理和最新镜像 release smoke 已有真实验收。`b60a7fe` 又将角色、岗位、登录日志、操作日志和岗位导出查询接入显式授权上下文；`fff0bf3` 将相同授权上下文继续传入 LiveView 的查询、刷新、监控、任务执行和面板显示入口；`6d537f4` 又将角色创建、更新、删除、状态变更、角色用户分配和菜单元数据读取接入资源范围检查，并对 `OWNER` 公告和任务保留范围过滤；`e85c2a7`、`e4e28c2` 修正并验证 release smoke 的 refresh 重放检查顺序，最后一份本机验收镜像 `sha256:35496b973457c8105778439bed17e8e8cd1ff22318cd069f49c0adc2d1e0ac30` 已通过生产烟测和 macOS 浏览器真实窗口验收；后续生产镜像只由 GitHub Actions 构建。`a176c0b` 使用户 XLSX 批量导入与 Native 对齐，要求人类会话完成 AAL2 step-up，并继续拒绝 API Key；该入口的 7 项集成回归通过。`d9f5309` 将登录日志和操作日志的批量删除放入事务，混合有效/不存在 ID 时整体回滚；`6c86e30` 补齐未知用户名与错误密码的统一 401 响应回归；定向回归和全量测试通过。越权任务执行统一返回“找不到指定任务”以避免资源存在性泄露。Native 的 REST 资源范围矩阵、owner 资源 HTTP 回归和用户 XLSX 导入导出已核对通过，两个项目的资源约束保持一致。当前未完成的是真实公网 IdP、浏览器 Passkey/硬件仪式、浏览器 CSRF/Cookie 实际行为、多节点恢复、全部资源的真实 owner/member 数据过滤、全部批量/异步范围和跨项目生产端到端一致性验收；四类导出接口已有真实 HTTP 范围回归。历史审查记录和后续计划已经合并到本文并删除原文件。`04-deployment-runbook.md` 和 `05-image-performance-2026-11-08.md` 保留为独立的运维与性能证据，不承担开发计划职责。本文是唯一主线开发计划。新实现采用一次性重构，不保留旧接口、旧权限格式、旧响应封装或旧整数主键。

本轮最新基线为 `3129e90`。新增 OWNER 任务/公告 HTTP 回归、角色成员批量 HTTP 回归、批量文件上传 HTTP 回归和自动调度系统主体授权；修复角色取消分配的混合目标 500 错误和模态框定位上下文。当前非集成测试为 308 项通过、30 项排除，集成测试为 338 项通过；严格编译、源码行数和差异检查通过。模态框已在 macOS Chrome 桌面和 390px 窄屏真实窗口完成新增场景验收。

历史审查记录中的“全部资源 owner/member 过滤未完成”只适用于当时尚未定义全局资源关系的阶段。当前实现对没有稳定 owner/member 关系的角色、岗位、菜单、配置、字典、审计和会话按 `ALL`/`TENANT` 执行；用户、部门按主体查询范围过滤，公告和任务按 `OWNER` 过滤。本地导出、批量和异步入口已有范围回归；多节点、生产数据恢复和跨租户报表属于外部运维验收。

本轮最新基线为 `326d0c0`。任务日志查询增加真实 PostgreSQL HTTP 范围回归：两个 OWNER 主体只能读取各自任务日志，指定其他主体任务时返回空结果；LiveView 异步任务完成后改为按当前主体范围刷新任务和任务日志，避免 OWNER 页面显示全局或过期数据。当前非集成测试为 308 项通过、32 项排除，集成测试为 340 项通过；严格编译、源码行数和差异检查通过。

本轮补充基线为 `c8aac14`。受保护资料下载增加真实 HTTP 范围回归：OWNER 主体只能读取自己的资料文件，读取其他主体文件返回 `403`；测试使用独立文件目录并在结束后清理。集成测试为 341 项通过，严格编译、源码行数和差异检查通过。

本轮补充基线为 `4b7f40b`。API Key 生命周期增加真实 HTTP 集成回归：人类会话签发后列表不返回明文，轮换会撤销旧 key，随后可撤销新 key，最终记录 `revokedAt`。集成测试为 342 项通过，开发和生产严格编译、源码行数和差异检查通过。

本轮补充基线为 `504f957`。修复角色成员查询的关联映射错误，成员列表不再返回嵌套空数组；真实 PostgreSQL HTTP 回归覆盖已分配、未分配、用户名筛选和 UUID 返回。集成测试为 343 项通过，开发和生产严格编译、源码行数和差异检查通过。

本轮补充基线为 `79ab935`。登录日志和操作日志的混合删除增加真实 PostgreSQL HTTP 回归：有效 ID 与缺失 ID 同时提交时返回 `404 validation_failed`，有效记录保持未软删除，证明事务整体回滚。集成测试为 344 项通过，开发和生产严格编译、源码行数和差异检查通过。

本轮补充基线为 `624fa69`。配置、字典和管理公告增加真实 PostgreSQL HTTP 查询回归；字典类型和条目创建后可按类型读取，测试结束后清理临时数据。集成测试为 346 项通过，开发和生产严格编译、源码行数和差异检查通过。

本轮补充基线为 `0fe8b8e`。配置新增、更新、读取以及公告新增、更新、删除增加真实 PostgreSQL HTTP 回归，临时配置在测试结束后软删除清理。集成测试为 347 项通过，开发和生产严格编译、源码行数和差异检查通过。

本轮补充基线为 `26faa4a`。岗位批量删除增加真实 PostgreSQL HTTP 回归：有效 ID 与缺失 UUID 混合提交时返回 `404 validation_failed`，事务整体回滚；单独删除有效岗位成功。集成测试为 348 项通过，开发和生产严格编译、源码行数和差异检查通过。

本轮补充基线为 `c1afd44`。四个导出接口增加真实 PostgreSQL HTTP 文件真实性回归，验证 Excel MIME、`.xlsx` 文件名、Open XML `[Content_Types].xml` 和 `xl/workbook.xml`，并保持数据范围拒绝回归。集成测试为 348 项通过，开发和生产严格编译、源码行数和差异检查通过。

本轮补充基线（2026-11-14）。用户批量删除增加真实 PostgreSQL HTTP 回归：混合有效与缺失 UUID 时返回 `404 validation_failed` 并保持原记录及会话不变；混合本范围与越权用户时返回 `403 data_scope_denied` 并保持原记录不变；单目标删除成功后，目标用户的活动会话被撤销。集成测试为 349 项通过，默认测试为 308 项通过，开发和生产严格编译、源码行数和差异检查通过。

本轮补充基线为 `df6bf51`。角色新增 `DELETE /api/v1/roles?role_ids=...` 批量删除入口；历史记录中的 `roless` 是路径拼写错误。领域层先去重并在事务中锁定全部目标，任一 UUID 无效、角色缺失、管理员角色或仍有用户时整体回滚，成功响应返回实际删除数量。`RoleScopeControllerTest` 已通过真实 PostgreSQL HTTP 验证混合缺失目标回滚和重复 ID 去重；默认测试、集成测试、开发和生产严格编译、源码行数及差异检查均通过。

本地功能验收基线（2026-11-14）：Phoenix 当前 `main` 已完成用户、角色、岗位、部门、菜单、配置、字典、公告、任务、登录日志、操作日志、API Key、会话和文件管理的统一权限入口。用户、部门和个人资料使用主体查询范围；公告和任务使用 `OWNER` 字段；角色、岗位、菜单、配置、字典、审计、会话等没有稳定 owner/member 关系的全局资源要求 `ALL` 或 `TENANT`。`mix test --include integration` 当前通过 350 项，开发/生产严格编译、源码行数和差异检查通过。生产公网 IdP、浏览器/硬件 Passkey、多节点、生产代理链和发布窗口继续作为外部运维验收，不阻塞本地功能完成。

本轮跨项目对齐基线（2026-11-14）：`7c01765` 统一登录和刷新响应字段为 `accessToken`、`refreshToken`、`tokenType`、`sessionId` 和 `clientId`，并删除旧 `token`、`currentUser` 字段；`79e5a11` 使 OIDC 入口拒绝 API Key；`98165af`、`aeecab5` 将角色写入和权限元数据保护统一到规范 `resource:action` 权限码；`37b5598` 对齐 USER/PASSWORD 与 SERVICE_SUBJECT/API_KEY 的 Principal 字段；`9234e0a`、`a86b530`、`b6000aa` 和 `c8e3226` 增加安全指标、脱敏事件报告、API Key 生命周期统计、90 天时间范围限制和非法筛选校验，入口为 `GET /api/v1/monitor/security` 与 `GET /api/v1/monitor/security/report`；`fb6806b` 增加跨项目响应字段、错误分类、权限码和角色权限路由契约回归。安全报告当前使用 Phoenix 操作日志作为用户会话事件来源，API Key 只返回生命周期统计；Phoenix 尚未持久化与 Native 完全相同的 API Key 安全事件明细，因此 `credentialType` 和 `credentialId` 筛选明确返回 `validation_failed`。

本轮 UI 与最终回归基线：`7925d5e` 将安全指标、API Key 轮换计数和脱敏事件表接入 LiveView 监控页面，缺少 `audit:read` 时不加载报告。`mix test` 通过 320 项、排除 43 项；`mix test --include integration` 通过 363 项；LiveView 定向测试通过 14 项；严格编译、源码行数和差异检查通过。当前代码仍保留生产真实窗口、浏览器 Passkey、CSRF/Cookie、多节点和生产数据恢复等外部验收边界。

本轮补充基线为 `25c6c7e`。公告新增独立 `owner_id` 字段和外键，创建者审计字段继续使用 `creator_id`；OWNER 查询改用 `owner_id`，并通过真实集成测试和约束基线检查。当前 Phoenix 全量普通测试为 308 项通过、30 项排除，集成测试为 338 项通过；严格编译和源码行数检查通过。

本轮任务范围基线为 `d6a584e`。任务新增独立 `created_by` 字段和外键，创建审计字段继续保留，任务及任务日志 OWNER 查询统一使用 `created_by`，与 Native 约定一致。普通测试、集成测试、严格编译、源码行数和差异检查均通过。

当前阶段范围（2026-11-14）：本阶段只以本地功能开发、已知问题修复和本机或隔离数据库验收为完成标准。公网 IdP、硬件 Passkey 仪式、多节点恢复、生产反向代理链和生产发布窗口属于后续外部运维验收记录，不作为当前功能开发或本地验收的阻塞项。

当前结论：本地功能开发和隔离 PostgreSQL 验收已完成。用户、角色、岗位、部门、菜单、配置、字典、公告、任务、审计、API Key、会话和文件管理入口均已使用统一权限与范围约束；导出和批量操作已有真实 HTTP 回归。该结论不等同生产发布通过。公网 IdP、浏览器/硬件 Passkey、多节点恢复、生产 TLS/代理链、生产数据恢复和发布窗口仍属于外部运维验收。Phoenix 应用代码在 dev/test/prod 严格编译中无 warning；依赖上游的 13 条 warning 继续在发布记录中单独说明。

本文较早的功能和验收记录只用于识别需要替换的范围，不代表新系统已经完成。一次性重构从 U0 阶段重新实现和验收；现有实体、迁移、接口和测试只有在符合统一架构后才能继续使用。

## 目标与范围

将 Keystone 的账号、组织权限、系统管理、监控、定时任务和管理前端迁移到 Elixir、Phoenix、Ecto、PostgreSQL 和 LiveView。保留已确定的 HTTP 路径、有效输入、响应字段和业务行为。`keystone-admin-web` 是 Phoenix LiveView 的页面结构、交互、文案和响应式布局基准；LiveView 可以使用不同的实现方式，但不能保留与 admin-web 冲突的可见页面。

当前采用单节点部署。PostgreSQL 保存业务数据与认证会话。Erlang 运行时内置表存储（Erlang Term Storage / ETS）只保存可以重建的验证码、缓存和本节点限流记录。它不负责跨节点同步。

2026-11-14 clean-break 实施进度：权限目录、用户、角色、部门、岗位、菜单、公告、配置、字典、任务、任务日志、登录日志、操作日志和刷新令牌关联已完成 PostgreSQL UUID 主键迁移；新业务主键使用 UUIDv7，固定权限和启动种子使用 UUIDv5。生产代码已删除 `is_admin` 字段、管理员旁路、旧三段权限和旧错误响应封装，HTTP 错误统一为 `{success,data,message,error}`。`f7d410d` 之前的授权、认证、管理页面、数据库切片和 clean-break 测试清理已分别提交并推送。本段为 clean-break 历史快照；当前测试和发布结论以本文顶部及“完备性验收矩阵”为准。

以下 2026-11-08 至 2026-11-13 记录只用于追溯已经完成的功能切片，不覆盖本节的当前状态和验收结论。

2026-11-08 至 2026-11-10 已将限流、批量角色写入、用户数据范围、认证、页面、镜像构建和前端交互优化修复提交并推送。`492205d` 已完成角色分配授权、Excel multipart 导入和逐行范围检查；`72472fd` 完成登录页与管理外壳视觉整理；`3fc626c` 增加管理表单提交锁定；`e483870` 记录最新前端验收状态。`3568a95` 将 Dockerfile 默认 Hex 源切换为标准 registry，并显式配置 CA 路径和 UTF-8 运行参数。发布验收仍有环境限制。功能验收和发布验收分别记录。

2026-11-10 审查修复进度：`7787589` 增加 HTTP 与 LiveView 登录限流；`e19b4a6` 阻止非管理员通过用户字段分配高权限角色并保护导入模板；`f6dac6b` 隔离公开头像和受保护资源、清理待上传状态与批量文件；`a6ca3e7` 限制角色、菜单和部门写入口；`7ad1786` 使镜像发布等待测试工作流；`9a66be3` 使用非 root runtime 用户和容器健康检查；`d1a4b91` 保护监控 SSE 并在限流表故障时拒绝请求；`a620aef` 限制手动任务执行；`a9de97f` 修正调度进程监控匹配；`f6fec70` 将管理面板列表加载上限提升到 API 允许的 500 条；`1fbd2ac` 校验生产运行时数值配置；`d9c6bdd` 使任务取消和超时只写一条最终日志；`963b10c` 为管理删除和强制下线操作增加确认；`5969050` 为导航按钮提供当前面板状态；`a512597` 和 `a3e3360` 保护角色与菜单权限元数据；`1c7b886` 和 `a1adb59` 完善管理表格可访问性和完整数据集加载；`af6a627` 和 `e5d9fc5` 增加发布镜像 smoke；`6d162e8` 报告覆盖率基线；`f900b99` 和 `1c566f3` 增加 SBOM、provenance 和 Cosign 签名；`c38916c` 增加外键和孤儿数据检查；`bffb56d` 增加 controller contract matrix；`7dd078b` 拆分 LiveView 静态资源；`963b182` 和 `71cec22` 增加 LiveView 分页控件和刷新重置；`5e85b28` 将集成覆盖率 60% 作为 CI 门槛。当前默认测试为 151 项通过、20 项排除，集成测试为 171 项通过；集成覆盖率为 65.35%，CI 门槛为 60%。

2026-11-10 后续计划切片已完成：`c12935d` 扩大刷新并发测试观察窗口；`2e5642a` 为字典缓存刷新使用独立动作权限；`2c48bcd` 增加 `FILE_BASE_DIR` 启动可写性检查并锁定 release smoke 的 PostgreSQL digest；`6650a8b` 清空角色保存、状态切换和用户分配后的旧状态并移除角色用户 500 条静默截断；`94bb456` 固定 GitHub Actions 到提交 SHA；`7bd3990` 补齐 LiveView 集成测试辅助函数；`740bf6e` 为监控在线会话增加服务端分页，并在刷新和强制下线后重置页码；`a4aac22` 移除 LiveView 角色主列表的 500 条静默上限；`e985f1a` 在 release smoke 中加入 PostgreSQL 故障、应用 `unhealthy` 和数据库恢复检查。

2026-11-11 当前轮次：`fc3d93a` 和 `18de114` 完成管理后台的侧栏、顶栏、页面上下文、分组导航、状态卡片、表格和窄屏布局打磨，标题与描述使用正式产品用语；`aa2e6be` 固定兼容 Elixir 1.20 的 Excel 依赖并修复依赖编译 warning；`49da75b` 让 Dockerfile 默认使用 Docker Hub、Hex 和 Debian 官方源，只有显式传入构建参数时才切换本地国内镜像；`d25a9d4` 增加普通连接池、`DBConnection.Ownership` 和分区连接池的 Telemetry 容量与等待队列指标；`da81c15` 增加连接池等待队列告警事件和生产阈值配置；`33c25b8` 增加默认关闭、可通过 `TELEMETRY_CONSOLE_REPORTER=true` 启用的指标报告组件。默认全量测试 155 项通过、20 项排除，集成全量测试 175 项通过，当前提交的报告组件启动检查通过。该轮构建镜像摘要为 `sha256:a4e5a0705d73ce14df304c1135519735b6c182702694005f09d533566457c05d`，运行用户为 `keystone`；后续当前代码镜像已重新构建并记录在 2026-11-12 基线中。本轮没有创建 tag 或 release。Computer Use 工具当前不可用，因此最新侧栏视觉只完成代码、静态和 LiveView 证据，真实窗口截图仍待工具恢复后补验。

2026-11-12 当前轮次：`620d596` 将发布烟测从领域层令牌生成扩展为真实 HTTP RSA 登录、refresh token 轮换、旧 refresh token 拒绝、新 access token 访问受保护接口和 logout 撤销检查；`958dfb7` 为定时任务和任务日志增加正常、暂停、成功、失败、跳过和未知状态徽标，保留既有事件、数据字段和只读权限行为；`117eaa9` 让调度器区分预期的取消/超时退出与未知异常，消除测试中的预期 `:killed` warning 并保留异常 warning；`3621ab8` 复用 `KeystonePhoenix.Params`，消除用户模块重复的整数参数解析；`c0b1803` 降低表格行操作按钮的视觉权重，保留危险操作、焦点和只读权限语义；`8e5a452` 将账号、组织和系统列表的状态显示统一为语义徽标；`5588eab` 将监控网络状态统一为正常、异常和未知语义徽标；`e444ad2` 为管理表格补充具体的区域标签和隐藏标题；`10b1558` 集中管理各管理页面的状态徽标映射，保持现有状态文字和页面行为；`dd37538` 将中心化表单、监控和个人资料失败反馈包装为错误级别，统一使用红色样式、`role="alert"` 和 `aria-live="assertive"`；`d95851e` 将账号、组织、系统和运维事件中的直接失败反馈也统一为错误级别，覆盖不存在记录、无效编号、任务启动失败和空文件提交；`1647870` 将表单默认值从接近 600 行的 `AdminSupport` 拆分到独立模块，并保留原有转发入口；`d95c420` 将监控快照查询和错误聚合拆分到独立模块，保留 `assign_monitor/2` 入口、权限分项加载和在线会话分页；`c6b7acf` 将管理模块标题映射从 `LoginLive` 抽取到导航模块，保持现有标题文案和面板标识；`2be5487` 将组织字段映射抽取到独立模块并保留兼容入口；`1ab8f98` 将 LiveView 内存列表分页集中到 `AdminPages.Pagination`，页面模板使用共享实现并保留 `AdminSupport.page_rows/3` 兼容入口；`6fee973` 移除 `LoginLive` 中仅转发到 `AdminSupport` 的私有函数，直接调用现有支持 API，保持登录、面板切换、分页和任务反馈行为不变。定向登录、认证状态和管理页面测试 28 项通过，调度器定向测试 3 项通过，参数与用户定向测试 10 项通过，默认全量测试 163 项通过、20 项排除，集成全量测试 183 项通过；当前源代码镜像上的发布烟测已通过。本机 macOS Chrome 已完成本地开发服务的真实窗口验收，生产镜像窗口验收仍按第 07 项保留。 `407d85c` 将部门、岗位、角色、菜单、用户、配置、字典、公告和定时任务的新增/编辑表单移入共享模态框；管理页面默认只显示查询列表，保存、取消、刷新和 Escape 关闭模态框。

## 当前状态

### 已有实现

- 健康检查、数据库迁移、种子数据和 PostgreSQL 认证会话。
- RSA 登录、RS256 access/refresh token、会话占用、刷新、退出和强制下线。
- 用户、组织、角色、菜单、公告、配置、字典、文件和 Excel 接口。
- 登录与操作日志、定时任务、运行监控和 LiveView 管理页面。
- Redis 移除、ETS 临时数据、运行时指标、组合索引、测试工作流和 release 镜像构建工作流。
- OIDC Authorization Code + PKCE：服务端保存短期 state、nonce 和 verifier；回调校验 JWKS、RS256、issuer、audience、`azp`、nonce、时间窗口和完整 issuer/subject 映射。
- Passkey：Wax 校验注册与认证数据，数据库保存账户映射、凭据、公钥、最后使用时间和 challenge 摘要；原 Ithibati schema 未保存签名计数器，计数器策略尚待独立验收。注册按账号 MFA 策略检查，登录沿用 AAL2 会话契约，challenge 单次消费并定期清理。

2026-11-14 服务层授权切片：`40e8a37` 将岗位列表、详情、创建、更新和删除接入显式授权上下文；`5f2b898` 将菜单和配置的查询、写入及缓存刷新接入同一边界；`4a939ee` 将字典类型、字典数据和公告的查询、写入及缓存刷新接入同一边界；`6973751` 将任务、任务日志、登录日志和操作日志的查询、导出、执行、取消及删除接入同一边界；`0e8c0b8` 将会话和文件操作接入同一边界；`8736c1a` 将 API Key 签发、列表、轮换和撤销接入同一边界；`68d693f` 为公告和任务增加真实 owner 字段、`OWNER` 查询过滤和混合删除回滚；`b60a7fe` 将角色、岗位、登录日志和操作日志的列表、详情及导出查询接入授权上下文；`6d537f4` 将角色写操作、角色用户批量分配和菜单元数据读取接入同一边界。用户、部门、个人资料、公告和任务使用实际主体关系；角色、岗位、菜单、配置、字典、审计、会话等全局资源要求 `ALL` 或 `TENANT`，不虚构不存在的 owner/member 关系。全部本地批量和导出入口已有 HTTP 回归；多节点和生产数据恢复仍属于外部运维验收。

这些实现的主要功能范围已覆盖。较早测试数字和镜像结果只作为历史证据；它们不替代 clean-break 后的当前验证。当前验收必须分别记录：编译和格式、非集成测试、集成测试、PostgreSQL 迁移与重复迁移、认证 HTTP 链路、管理页面真实窗口、生产镜像 smoke。功能清单已经合并到本节“已有实现”和“后续执行顺序”，不再维护单独的 Java parity 文档。

2026-11-14 LiveView 范围补齐：`fff0bf3` 将当前主体和权限列表封装为统一授权上下文，传入组织、角色、菜单、配置、字典、公告、任务、任务日志、审计日志和监控查询；刷新、保存、删除和任务执行后的重新加载也使用相同上下文。面板显示先检查权限，再检查资源范围。无范围权限的面板不向有范围主体展示全局数据；任务越界执行按资源不存在处理。`6d537f4` 又将角色写操作、角色用户批量分配和菜单元数据读取接入同一范围边界。对应的 Native 行为已由 `DataScopeResourceHttpTest` 和 `OwnerScopeResourceHttpTest` 覆盖，暂无需要新增的 Native 代码缺口。

2026-11-14 发布烟测修正：`e85c2a7` 和 `e4e28c2` 调整 refresh 重放断言顺序。系统在旧 refresh token 重放时会撤销整个令牌族；烟测先完成新 access token 的业务访问、文件持久化和退出登录，再验证旧 refresh token 返回 `401`。最新候选镜像 `sha256:c5ade29d1084a30b29d2866d81465e7f37f7dd5e5c23de700547520eeda63de7` 的完整 release smoke 通过。

2026-11-14 任务与公告范围审计：`owner_resource_scope_test.exs`、`job_audit_scope_test.exs` 和 `dictionary_notice_scope_test.exs` 的集成回归共 11 项通过。任务和公告的批量删除在事务内逐个检查 owner，混合目标越界时整体回滚；任务日志通过任务 owner 关联查询，手动执行、取消、更新和详情读取使用同一范围；自动调度只使用明确的系统主体。当前两个项目的接口约定均未定义任务或公告导出权限和路由，因此没有对应的导出实现可绕过范围；如果后续增加导出入口，必须复用现有 owner 查询条件并增加真实 HTTP 范围回归。

2026-11-14 调度主体边界：`Job.Scheduler.enabled_jobs/1` 在读取启用任务和启动自动执行前，使用 `Job.Authorization.system_options/0` 进行 `job:read`、`job:run` 和 `ALL` 范围检查。自动调度不会继承 HTTP 请求主体；缺少运行权限或全局范围时轮询失败并保持当前调度状态。新增回归覆盖权限缺失、OWNER 范围和系统主体配置。该切片仍不证明多节点调度、生产容量或跨资源异步范围。

### 2026-11-08 修复进度

| 执行项 | 状态 | 证据或剩余工作 |
| --- | --- | --- |
| 01：认证与会话（R01、R03、R04） | 已提交并推送 | `01656cd` 和 `b0efb18`；认证定向测试及此前的 LiveView 数据库和浏览器检查通过 |
| 02：用户数据范围（R02） | 已提交并推送 | `53a21ca` 和 `492205d`；查询、分页、详情、导出、角色分配和目标部门范围已测试 |
| 03：限流（R05） | 已提交并推送 | `cc4ced0`；过期窗口、ETS 清理、并发和 plug 响应测试通过 |
| 04：Excel 上传（R06） | 已提交并推送 | `492205d`；真实 multipart、客户端文件名、逐行部门范围和非管理员角色字段限制已测试 |
| 05：常用页面（R07、R08） | 已提交并推送 | `5c7c3bc` 和 `b0efb18`；编辑保存、只读权限和内置浏览器检查有本地证据 |
| 06：批量写入与任务（R09、V01） | 已提交并推送 | `2917acf` 修复 R09；`d727113` 加入调度与手动执行互斥、进程监控锁和任务回归测试 |
| 07：发布前检查 | 部分完成 | 当前代码的 prod release、迁移、健康检查、RSA 登录、文件上传下载、持久化、备份恢复、非用户资源入口范围矩阵、本地 OIDC provider、临时 TLS 终止代理、OIDC/Passkey 边界和最新镜像 release smoke 已通过；公网 IdP、浏览器 Passkey 仪式、浏览器 CSRF/Cookie、真实 owner/member 数据过滤、导出/批量/异步范围仍待执行 |

## 后续执行顺序

### 01：认证和 LiveView 会话失效处理（P1）

负责模块：`Auth`、`Auth.Session`、`LoginLive` 和 LiveView 事件入口。对应 R01、R03、R04。

实施决策（2026-11-08）：

- LiveView 在每次受保护事件和任务完成回调前重新核验 access token、当前会话、账号和权限。访问令牌到期后要求重新登录，不在页面进程中自动刷新。
- 权限、管理员身份、所属部门、角色或角色数据范围变化后，旧连接拒绝下一次操作，并清空认证、列表与表单数据。
- 页面验证码使用服务器保存在当前连接中的 key。客户端不能用另一个 key 替换它。失败后生成新验证码，沿用既有一次性消费规则。
- 认证表单参数采用 Phoenix 日志过滤，覆盖密码、令牌与验证码字段。
- 数据库测试使用独立 PostgreSQL 18 容器。Codex 内置浏览器使用独立验收库，不复用已有开发库。

验收结果（2026-11-08）：原实现的重复登录异常和刷新并发失败已由真实数据库路径复现。修复后，首次、重复、强制登录、刷新、退出、旧令牌重放和验证码拒绝测试通过。保持浏览器页面连接并撤销其会话后，下一次点击返回登录页，显示失效原因并清空原页面数据。详细命令与限制见审查记录末尾的本轮补充。

后续修复（2026-11-08）：`01656cd` 将登录验密、刷新轮换、密码更新和会话撤销按用户数据库事务锁串行化。独立连接回归覆盖密码重置与刷新、旧密码登录重叠，以及密码写入失败时的事务回滚。定向认证测试 13 项通过。受控并发测试不能推算线上发生频率。

范围：

- 完整传递重复登录的已有错误值。HTTP 返回现有 `409/10210`；LiveView 显示错误且保持连接。
- 管理操作和个人资料操作执行前，核验当前会话与账号状态。会话撤销、账号停用、密码重置或权限变化后，旧连接不能继续使用旧权限。
- 使 LiveView 登录遵守验证码开关和一次性消费规则。继续保留领域层明文密码入口，供已经完成入口校验的调用方使用。
- 将刷新轮换的旧会话核验、撤销和新会话占用纳入一个明确的数据库事务边界。先补充真实并发测试，再调整实现。
- 明确 access token 到期后 LiveView 是刷新会话还是要求重新登录；不能直接复用过期认证状态。

验收条件：

- 覆盖首次、重复、强制登录，以及刷新、退出、旧 refresh token 重放。
- 同一 refresh token 并发刷新时最多一个请求成功；失败请求不返回 `500`。
- 密码重置与刷新重叠时，密码重置返回成功后，旧会话和该次刷新产生的新会话均不可继续使用。
- 保持 LiveView 连接，在另一入口撤销会话、停用账号、重置密码或变更角色；下一次受保护事件拒绝操作，数据库不变。
- 验证码启用时，HTTP 与 LiveView 均拒绝缺少、错误、过期及重复使用的验证码。

验证：认证数据库测试、HTTP 登录测试、LiveView 事件集成测试和真实浏览器会话失效检查。

回滚边界：认证与 LiveView 入口作为一个功能切片；保留会话表，不删除既有用户数据。

### 02：用户数据范围和角色分配规则（P1）

负责模块：`Permission`、`User`、用户与角色控制器、`AdminSupport`。对应 R02、R08。

实施状态（2026-11-09）：`53a21ca` 的用户查询范围、详情检查和目标部门检查已通过数据库与 HTTP 回归测试。`492205d` 明确管理员可以分配和取消角色；非管理员只能读取其数据范围内的角色用户列表，不能修改角色分配。使用 60 个范围外用户验证了先应用范围、再计数与分页。

范围：

- 将当前账号允许读取的数据范围加入查询，再执行计数、分页和导出。HTTP 与 LiveView 使用同一范围规则。
- 为用户详情增加目标范围检查；编辑用户时同时检查原目标和修改后的部门。
- 明确有用户编辑权限的账号可以分配哪些角色。角色存在性校验不能代替角色分配授权规则；规则未明确前，不扩大普通角色的可分配权限。
- Excel 导入修复前先补充范围测试设计；修复后每行执行部门与角色分配检查。
- 复查角色用户查询、批量分配和取消接口，确保它们不会绕开已确定的数据范围规则。

验收条件：

- 覆盖 `ALL`、`TENANT`、`SELF`、`DEPARTMENT`、`DEPARTMENT_AND_CHILDREN`、`CUSTOM` 的用户范围，以及资源关系明确时的 `OWNER`、`MEMBER`；同时覆盖未指定 `deptId`、当前部门及下级、自定义部门、仅本人和越界用户。
- `rows`、`total`、详情和导出结果采用同一范围；不能先取全局最新 50 条再过滤。
- 越界读取不返回目标数据；越界写入返回既有权限错误，数据库保持不变。
- 至少准备 60 个跨部门用户，验证较早的范围内用户仍可被分页查询。
- 覆盖创建、更新、导入和角色分配的允许与拒绝场景。

验证：权限数据库测试、受限角色 HTTP 测试、跨部门导出和导入测试、LiveView 普通用户测试。

回滚边界：统一查询范围与入口授权一起交付；不得通过恢复无范围查询来处理兼容问题。

### 03：限流到期处理（P1）

负责模块：`RateLimiter`、`RuntimeStore` 与限流、防重复提交 plug。对应 R05。

范围：修正过期记录重置时的到期时间；保留当前单节点 ETS 方案，不引入外部缓存服务。

验收条件：

- 首个窗口达到上限后返回 `429`。
- 人工插入过期记录后，第一个请求建立新的有效窗口；后续请求仍受上限限制。
- 验证 ETS 清理前后、相邻窗口和同键并发请求，不通过真实长时间等待制造测试。

验证：直接测试真实 `RateLimiter`，再通过 plug 核验状态码和 `Retry-After`。

回滚边界：仅限流算法与测试，不改变公开接口的限额和单节点适用范围。

### 04：Excel 上传导入（P2）

负责模块：`Excel`、`UserController`。对应 R06，并依赖切片 02 的授权规则。

实施状态（2026-11-09）：`492205d` 已在上传入口区分客户端文件名与服务器临时路径。真实 multipart 测试通过；非管理员导入时每行必须满足部门范围，且不能设置角色 ID。管理员可以导入有效角色 ID，最终关系校验仍由用户领域层处理。

范围：在上传入口区分客户端文件名与服务器临时路径。客户端文件名必须使用 `.xlsx`；服务器临时路径可以没有扩展名，但仍必须按 Excel Open XML 工作簿解析并通过内容与大小检查。

验收条件：

- 通过真实 multipart 解析上传 `.xlsx`，正常读取并写入允许的用户。
- 拒绝错误格式、损坏工作簿、超限文件、无效表头和范围外数据。
- 导入失败结果不含密码或文件系统路径；按现有逐行结果语义报告成功和失败。

验证：Excel 单元测试和包含真实上传解析步骤的 HTTP 数据库测试；只调用带 `.xlsx` 后缀的本地文件不算入口验收。

回滚边界：上传解析与导入测试；不改变现有用户 ID 和导出字段。

### 05：LiveView 常用操作修复（P2）

负责模块：组织、账号、系统和运维页面及其事件处理模块。对应 R07、R08。

实施状态（2026-11-08）：`5c7c3bc` 和 `b0efb18` 修复了编辑 ID 覆盖、字典默认值、操作日志删除 ID、任务结束时间、普通用户页面入口和只读刷新。日志和监控按单项读取权限加载，管理写入仍只允许管理员。数据库和 LiveView 回归测试通过。此前使用 Codex 内置浏览器验证了配置保存、字典“否”值保留、普通用户资料、只读刷新和失效会话，并在 `1280×900` 与 `390×844` 复测页头布局。

实施状态（2026-11-14）：`fff0bf3` 将 LiveView 的查询、刷新、监控、任务执行和面板显示统一接入服务层授权上下文。普通主体只能看到其资源范围内的数据；公告和任务继续按 `OWNER` 过滤；越权任务执行返回统一的资源不存在反馈。`6d537f4` 又将角色写操作、角色用户批量分配和菜单元数据读取接入服务层范围检查。新增的 LiveView 回归覆盖了有 `role:read` 但数据范围为 `DEPARTMENT` 的主体，确认其不能看到全局角色数据或打开角色面板。Native 对应的 REST 范围行为已由 `DataScopeResourceHttpTest` 和 `OwnerScopeResourceHttpTest` 验证。

范围：

- 配置、角色、菜单编辑保留原 ID 和已保存字段，默认值只能填补缺失字段。
- 字典 `isDefault=0/1` 显式转换；操作日志删除使用 `operationId`；任务日志结束时间使用 `endTime`。
- 普通用户可以进入个人资料与概览。具有读取权限的用户可以读取和刷新已授权面板。
- 普通角色仍按当前规则只读。监控按各项权限分别加载，不因面板可见而一次加载全部监控数据。

验收条件：

- 每个编辑场景先创建数据，点击编辑，提交修改；数据库行数不增加，ID 不变，字段正确更新。
- 默认值为否的字典数据经过编辑后仍为否；操作日志删除确实改变目标记录。
- 覆盖管理员、无管理权限用户及只有单项读取权限的用户；刷新有效，未授权事件被拒绝。
- 使用 Computer Use 验证实际页面。本轮按用户指定使用 Codex 内置浏览器；不把该证据描述为外部 Chrome 的 Windows 窗口验收。

验证：页面组件测试、LiveView 事件与数据库集成测试、真实窗口操作。

回滚边界：按可独立验收的页面操作拆分；不同时重设计页面或改动接口字段。

### 06：批量写入和任务执行边界（P2）

负责模块：`Role`、`Job`、`Job.Scheduler`、`Job.Runner`。对应 R09 和待验证项 V01。

本轮批量写入切片（2026-11-08）：只调整 `Role.assign_users/2` 和 `Role.unassign_users/1` 的事务边界，保持角色可用性、重复 ID、成功与失败返回值的既有规则。先在独立 PostgreSQL 18 测试库运行混合目标测试，确认原实现在报错后仍改变有效用户；再把更新和数量检查纳入同一事务，数量不符时回滚。验收要求分配与取消在有效、不存在、已软删除目标混合时均不改变用户，包括 `update_time`。验证命令为目标测试、格式检查、`mix check.source_lines`、dev/prod 严格编译和包含集成测试的完整测试。回滚只涉及角色模块与该测试，不改迁移、角色分配授权规则或任务系统。

任务执行切片（2026-11-09）：`d727113` 已提交调度与手动执行的非并发跳过逻辑、运行日志、控制器反馈和 `KeystonePhoenix.Job.Lock`。锁管理器由 GenServer 监控锁持有进程；正常返回、异常、超时、取消和持有进程被终止后，锁都可以释放。`RunnerTest` 的 5 项测试通过，覆盖自动与手动重叠、超时、取消、进程终止、日志保存失败和允许并发任务。默认全量测试为 126 项通过、8 项排除；包含集成测试为 134 项通过。

剩余边界：资源上限和发布镜像中的任务执行仍需按第 07 项复核。当前测试证明单节点任务锁和主要执行路径，不证明多节点调度或生产容量。

性能报告分别记录了被测镜像、工作区输入和后续国内镜像源构建。不能用包含未提交代码的镜像测量证明干净发布候选已经通过容器验收。

范围：

- 批量角色分配与取消在同一事务内核验目标和执行写入；任一目标无效时，整批保持原状态。
- 复查其他使用“先批量写、后比较数量”的删除入口，统一失败后的数据库状态。
- 补充定时任务手动执行、自动执行、并发禁止、资源上限、超时、取消、任务进程异常和日志写入失败的测试。
- 明确手动执行是否必须遵守自动执行的超时、取消和并发限制。当前两条执行路径不同，不能仅凭自动调度实现声称全部执行受控。

验收条件：

- 混合有效、不存在和已软删除用户 ID 时，分配与取消均失败且没有部分写入。
- 任务测试直接调用真实执行链，检查执行次数、进程退出、运行状态清理及日志结果。
- 测试结束后无残留任务进程；不把一次状态清理单元测试当作调度并发验收。

回滚边界：批量写入和任务执行分别交付，不修改已经共享的迁移。

### 07：发布前检查

范围：

- 运行全量测试和生产严格编译；生产 release 镜像只由 GitHub Actions 构建，本机不执行生产 Docker 构建。
- 使用独立 PostgreSQL 18 测试容器执行空库迁移、重复迁移、受控初始化和升级验证；不要向已有开发库或生产库直接写开发种子账号。
- 完成就绪检查、登录、重复登录、刷新、退出、普通角色权限、LiveView 失效会话和文件上传下载检查。
- 验证上传目录的持久化挂载、运行用户写权限，以及数据库和文件备份恢复。
- 核查质量检查和镜像发布的依赖关系；镜像构建成功不能替代测试通过或启动成功。

验收条件：记录提交、镜像摘要、数据库版本、端口、启动与清理步骤、测试结果和回滚步骤。实际镜像及数据恢复检查未通过时，不创建 `v0.3.0` 标签或声称发布成功。`9457759` 的实际镜像、重复迁移、文件卷重启持久化和数据库备份恢复已通过；当前镜像的认证上传下载、HTTP RSA 登录、refresh token 轮换、旧 token 拒绝、新 access token 访问和 logout 撤销检查已通过。本机 macOS Chrome 已完成本地开发服务窗口验收；当前生产镜像已在独立 PostgreSQL 18 容器和 `localhost:4001` 端口完成真实 Chrome 窗口验收，健康检查、正式登录页、管理员概览、部门查询与模态框、运行监控、退出登录以及 `390×844` 窄屏无横向溢出均通过。

2026-11-09 历史验收结果：提交 `492205d` 的 `MIX_ENV=prod` release 通过严格编译。使用临时 PostgreSQL 18 数据库完成空库迁移和重复迁移。运行时镜像当时通过 `/health`、`/health/ready`、RSA 登录、refresh token 刷新、退出、通用文件 multipart 上传、下载和路径遍历拒绝。当前健康接口已统一为 `/api/v1/health`，历史 `/health/ready` 结果不作为当前接口证据。上传目录使用独立 Docker volume，容器重启后文件仍存在。数据库使用 `pg_dump` 和 `pg_restore` 完成恢复，恢复库包含 9 个 migration 记录。临时数据库、容器和 volume 已清理；验证镜像摘要为 `sha256:1fd3131867e03b6d0ee718dd9c9546576fe1d1a0213d39c30b4c855368db8227`，大小为 160873155 字节。

标准 `Dockerfile` 已在 `3568a95` 中默认使用 `repo.hex.pm`，并设置 `HEX_CACERTS_PATH`、`LC_ALL` 和 `ELIXIR_ERL_OPTIONS`。历史记录中的本机 Docker 构建仅作为旧验收证据保留；当前生产镜像统一由 GitHub Actions 构建，本机不执行生产 Docker 构建。历史候选镜像 `keystone-phoenix:acceptance-e4e28c2` 的 digest 为 `sha256:c5ade29d1084a30b29d2866d81465e7f37f7dd5e5c23de700547520eeda63de7`。`scripts/release_smoke.sh` 已通过空库迁移、重复迁移、RSA 登录、refresh 轮换、旧 refresh 重放拒绝、API Key 业务访问和撤销、数据库停止/恢复、文件上传下载、卷持久化、容器重启和退出登录检查。生产镜像窗口验收仍需使用真实浏览器完成。

用户已要求评估并发布本阶段版本。对已知 P1 问题及未完成的验收，不得因取得发布请求而隐去或标记为通过。发布工作流执行后应核验对应标签、镜像和发布记录；非发布任务不监测 GitHub CI。

### 08：前端美化和交互优化（P4，功能验收完成后）

前置条件：第 01 至第 07 项的功能验收完成，已知功能缺陷关闭，接口和权限约定冻结。前端优化不改变 HTTP 路径、响应字段、权限规则和 LiveView 事件语义。

范围：

- 统一登录页、概览页、管理面板、表单、表格、反馈信息和危险操作的视觉层级。
- 优化桌面和窄屏布局、间距、滚动区域、表格可读性和页面空状态。
- 为加载、保存、刷新、失败、无数据和会话失效提供明确反馈。
- 优化键盘焦点、按钮禁用状态、表单错误提示和重复提交防护。
- 按页面切片执行真实窗口验收。截图、无头渲染或组件测试不能单独代替真实窗口证据。

验收条件：

- 现有功能测试和集成测试继续通过。
- 桌面和窄屏页面无横向溢出，主要操作有明确成功和失败反馈。
- 中心化表单、监控、个人资料和管理事件失败反馈显示为错误样式，并使用警示语义。
- 只读用户、管理员和会话失效场景保持现有权限行为。
- 每个独立页面切片单独验证、提交和推送。

回滚边界：只回退对应页面切片的模板、样式和交互代码，不回退已完成的后端功能或数据库迁移。

2026-11-10 前端切片进度：`1c7b886` 增加表格 caption、键盘可用横向滚动、空状态和焦点样式；`a1adb59` 将管理列表改为分页聚合加载，避免 500 条上限造成静默截断。`905844f` 的提交锁定和上传错误提示继续生效。前端定向测试通过。本机开发服务真实窗口验收已在后续记录完成；生产镜像窗口验收仍待执行。

2026-11-12 前端状态反馈切片：`958dfb7` 为定时任务和任务日志状态增加语义徽标。任务状态区分正常与暂停，执行日志区分成功、失败、跳过和未知；状态文本保持原字段输出，按钮事件、任务 ID 和只读权限条件未改变。相关 LiveView 测试 19 项通过，`operations.ex` 和 CSS 文件均不超过 600 行。本机开发服务真实窗口验收已在后续记录完成；生产镜像窗口验收仍待执行。

2026-11-12 前端操作层级切片：`c0b1803` 将表格内的编辑、启用、执行和删除按钮改为轻量行内样式，危险操作使用浅红警示样式。按钮文字、焦点环、禁用状态、键盘顺序、LiveView 事件和只读权限条件保持不变。相关 LiveView 测试 19 项通过，CSS 文件仍不超过 600 行。本机开发服务真实窗口验收已在后续记录完成；生产镜像窗口验收仍待执行。

2026-11-12 前端状态一致性切片：`8e5a452` 将账号、部门、岗位、角色、菜单、字典、公告和登录/操作日志的状态文本统一包裹为语义徽标。状态文字、事件属性、数据字段和只读权限条件保持不变。相关 LiveView 测试 19 项通过，三个页面源文件均不超过 600 行。本机开发服务真实窗口验收已在后续记录完成；生产镜像窗口验收仍待执行。

2026-11-12 前端监控反馈切片：`5588eab` 将监控面板的网络状态统一包裹为语义徽标，明确区分 `ONLINE`、`OFFLINE` 和未知状态。状态字段、检查时间、刷新事件和只读权限条件保持不变。相关 LiveView 组件测试 5 项通过，`operations.ex` 未超过 600 行。本机开发服务真实窗口验收已在后续记录完成；生产镜像窗口验收仍待执行。

2026-11-12 前端表格语义切片：`e444ad2` 将用户、部门、岗位、角色、菜单、配置、字典、公告、任务、会话和日志表格的区域标签与隐藏标题改为具体业务名称。表格字段、分页、LiveView 事件和权限条件保持不变。管理页面定向测试 5 项通过，相关源文件均不超过 600 行。本机开发服务真实窗口验收已在后续记录完成；生产镜像窗口验收仍待执行。

2026-11-12 前端状态映射维护切片：`10b1558` 新增共享状态徽标映射模块，统一普通记录、日志、任务日志和网络状态的 CSS 类选择。状态字段、显示文字、事件、权限和页面布局保持不变。映射回归测试与管理页面定向测试共 6 项通过，相关源文件均不超过 600 行。本机开发服务真实窗口验收已在后续记录完成；生产镜像窗口验收仍待执行。

2026-11-12 前端表头语义切片：`d3d7c84` 为用户、组织、任务、系统和日志表格的所有列标题补充 `scope="col"`。表格字段、区域标签、分页、事件、权限和布局保持不变。管理页面定向测试 5 项通过，相关源文件均不超过 600 行。本机开发服务真实窗口验收已在后续记录完成；生产镜像窗口验收仍待执行。

2026-11-12 前端错误反馈语义切片：`dd37538` 新增共享反馈级别映射，将中心化表单错误、监控不可用和个人资料不可用反馈包装为错误值；`d95851e` 将账号、组织、系统和运维事件中的直接失败反馈也包装为错误值，覆盖不存在记录、无效编号、任务启动失败和空文件提交。错误反馈使用红色样式、`role="alert"` 和 `aria-live="assertive"`；成功或提示字符串继续使用原有绿色样式和 `role="status"`。管理页面定向测试 5 项通过，事件集成测试 1 项通过，相关源文件均不超过 600 行。本机开发服务真实窗口验收已在后续记录完成；生产镜像窗口验收仍待执行。

2026-11-12 前端响应式验收记录：使用本机 Chrome DevTools 页面渲染，在 `1280×900` 和 `390×844` 视口检查登录入口。正式标题、业务描述、安全标识、能力标签、表单输入和提交按钮均显示；通过设备指标检查确认 `document.documentElement.scrollWidth` 与视口宽度一致，登录卡片和输入控件未超出页面边界。该检查属于无头浏览器证据；后续 macOS Chrome 真实窗口验收已补充，生产镜像窗口验收仍未完成。

2026-11-12 浏览器窗口启动记录：通过 macOS Chrome 实际活动标签页加载 `http://localhost:4000/`，读取到页面标题 `Keystone Phoenix`。首次屏幕捕获返回黑屏，随后通过真实页面结构和截图重新完成验收。生产镜像窗口验收仍未完成。

2026-11-12 macOS Chrome 真实窗口验收：在桌面视口宽度 `1728px` 和窄屏 `390×844` 视口完成登录页、管理员概览、部门管理和运行监控检查。登录使用开发种子账号完成登录并在结束时退出；桌面与移动端均确认 `scrollWidth === innerWidth`，移动端主内容宽度为 `366px`。真实窗口读取到正式标题、分组导航、统计卡片、部门表单与表格、监控指标和在线会话表格。该证据覆盖本地开发服务，不替代生产镜像窗口验收。

2026-11-12 管理后台交互重构：`407d85c` 新增共享模态框组件和遮罩样式。部门、岗位、角色、菜单、用户、配置、字典类型、字典数据、公告和定时任务的新增与编辑表单不再默认展开；查询页只显示操作栏、表格和分页，新增/编辑按钮打开对应模态框，保存成功、取消、刷新和 Escape 关闭模态框。个人资料、登录日志、任务日志和运行监控保持查询或账号设置页面。相关默认测试 163 项通过、20 项排除，集成测试 183 项通过；macOS Chrome 实窗确认部门查询页、部门新增/编辑模态框、关闭交互和 `390px` 移动端无横向溢出。

2026-11-12 生产镜像真实窗口验收：使用本地 `keystone-phoenix:0.3.0` 镜像（摘要 `sha256:0a75c3d16a1987e720b3a00a7eafdaa3df8e1d9b6dbd5923ca86dcae7b7be692`）和独立 PostgreSQL 18 容器，在 `localhost:4001` 通过 macOS Chrome 完成登录页、管理员概览、部门查询与新增模态框、运行监控、退出登录和 `390×844` 窄屏检查。生产容器健康检查通过，真实窗口读取到正式标题和导航，窄屏 `scrollWidth` 为 `390`；测试结束后已清理容器、网络和数据卷。

### 09：可维护性和可选优化（P3）

在前述问题关闭后，再抽取已经重复使用的参数解析、分页和字段映射，拆分接近 600 行的模块。为现有 Telemetry 指标接入报告组件、数据库连接池指标和告警。按真实迁移需求决定 MySQL 数据导入工具；多节点方案需要单独评估调度重复执行、验证码、缓存失效和限流共享，不在单节点修复中提前实现。

2026-11-12 参数解析复用切片：`3621ab8` 让用户模块复用 `KeystonePhoenix.Params` 的整数和正整数解析，移除关系 ID、用户 ID 和整数筛选的重复 `Integer.parse`。保留正整数、`"0"`、空字符串、负数和非法筛选值的既有边界行为。参数与用户定向测试 10 项通过，默认测试 159 项通过、20 项排除，集成测试 179 项通过。

2026-11-12 管理表单职责拆分切片：`1647870` 将各管理页面和登录状态共用的空表单默认值集中到 `AdminPages.Forms`，`AdminSupport` 保留原有函数入口以兼容现有调用方。相关 LiveView 测试 14 项通过，`admin_support.ex` 从 592 行降至 471 行，新增表单模块为 144 行；默认测试 160 项通过、20 项排除，集成测试 180 项通过。

2026-11-12 监控快照职责拆分切片：`d95c420` 将服务器、ETS 缓存、在线会话和网络状态的查询与错误反馈聚合集中到 `AdminPages.MonitorSnapshot`。`AdminSupport.assign_monitor/2` 保留原有 socket 赋值入口，并继续按权限加载数据、传递在线会话页码和返回错误级别反馈。监控权限定向测试 9 项通过，相关 LiveView 集成测试 1 项通过，`admin_support.ex` 降至 417 行；默认测试 160 项通过、20 项排除，集成测试 180 项通过。

2026-11-12 导航标题映射切片：`c6b7acf` 将管理模块标题映射集中到 `AdminPages.Navigation`，`LoginLive` 继续使用相同的面板标识和正式中文标题。登录与管理页面定向测试 7 项通过，`login_live.ex` 从 563 行降至 547 行；默认测试 160 项通过、20 项排除，集成测试 180 项通过。

2026-11-12 组织字段映射职责拆分：`2be5487` 将部门层级、角色数据范围与用户数量、菜单层级与类型映射集中到 `AdminPages.OrganizationData`，`AdminSupport` 保留兼容转发入口。字段名称、状态文案、菜单递归深度、权限加载和角色用户计数保持不变；新增纯函数回归覆盖数据范围、菜单类型、部门深度和循环菜单保护。组织数据、管理支持、登录页面定向测试 13 项通过，默认测试 162 项通过、20 项排除，集成测试 182 项通过，相关源文件均不超过 600 行。

2026-11-12 分页职责复用切片：`1ab8f98` 将内存列表分页实现集中到 `AdminPages.Pagination`，账号、组织、系统和运维页面直接复用共享 `page_rows/3`；`AdminSupport.page_rows/3` 保留兼容转发。页码、页大小、空列表和无效输入行为保持不变；分页组件回归测试 3 项通过，相关源文件均不超过 600 行。

2026-11-12 登录入口维护切片：`6fee973` 删除 `LoginLive` 中仅转发到 `AdminSupport` 的私有函数，登录初始化、管理面板切换、任务完成反馈和权限判断直接调用既有支持 API。事件名称、认证状态、权限条件和页面输出保持不变；相关登录、认证状态和管理页面测试 28 项通过，`login_live.ex` 降至 526 行。

## 通用验收条件

- 所有新增或修改的源代码文件不超过 600 行。
- 数据库迁移只追加，不修改已经共享的迁移；验证空库和已有数据库的升级。
- 未登录返回既有 `40101`；缺少操作权限返回 `40302`；数据范围拒绝返回 `40303`。
- 输入只在负责入口校验一次；领域函数接收已确认类型的值，负责事务与状态变更。
- 不在响应、日志、测试结果或文档中输出密码、令牌、验证码答案和服务器文件路径。
- 运行格式、源文件行数、严格编译、默认测试和相关集成测试。失败时修复根因，不降低检查要求。
- 每个功能切片单独验收和提交。提交、推送和发布按当次授权执行，不自动扩大范围。

## 本机验证方式

### 镜像与性能整理（2026-11-08 新增）

范围：历史记录曾按现有 `Dockerfile` 构建本地生产 release 镜像并记录性能。当前生产镜像统一由 GitHub Actions 构建；本机只运行开发或测试镜像，不再执行生产 Docker 构建。结果见 [`05-image-performance-2026-11-08.md`](05-image-performance-2026-11-08.md)。

验收条件：记录宿主资源、容器 CPU 与内存限额、预热、并发数、时长、重复次数、请求错误、吞吐和延迟分位数。区分镜像展开大小与本地压缩归档、应用与数据库资源、容器内存与进程 RSS。短时本机结果不能代表真实业务容量或长时间稳定性。

验证命令：生产镜像由 GitHub Actions 执行构建、摘要记录和 smoke；本机只执行代码测试、开发/测试镜像运行、HTTP 就绪检查和 Docker Engine stats 采样。完整命令与原始数据位置写入测量报告。回滚边界：停止本轮测试容器，保留 CI 镜像摘要和测量结果，不修改持久开发数据库或服务。

### 构建与测试环境

Docker 和 Docker 测试依赖服务通过 macOS Docker Desktop 执行。先读取 Docker 状态、已有容器、健康状态和映射端口。每次执行前重新检查服务和端口，不要直接重建已有容器：

```bash
docker info
docker ps
docker compose ps
# 仅在确认需要启动项目开发服务时执行
docker compose up -d postgres
elixir --version
mix deps.get
mix format --check-formatted
mix check.source_lines
mix compile --warnings-as-errors
mix test
mix test --include integration
```

依赖获取必须遵守 `mix.lock`。执行测试前，将 `POSTGRES_*` 指向已核实的本地 Docker 测试实例和测试库；不要复用开发库名。历史环境曾使用 PostgreSQL 18 容器完成格式检查、源码行数检查、严格编译和测试；历史审查快照已合并并删除。运行时可选的系统库或第三方依赖 warning 必须单独记录，不能改写为业务编译通过。

## 回滚边界

文档更新可以单独撤销。一次性重构切片以应用版本和数据库备份作为回滚边界；失败时恢复应用版本或备份，不增加旧接口、旧权限格式或旧整数字段。生产迁移回退和数据恢复必须先在独立环境验证。

### 2026-11-12 当前基线

该段记录的是 2026-11-12 的历史基线 `ccc4e03`，不代表当前主线。该历史提交包含 `407d85c` 的管理表单模态框交互重构；当前主线基线、测试结果和运行验收以本文顶部的 2026-11-14 记录为准。

当前本机验证已完成：用户级 Elixir `1.20.5`、Erlang/OTP `29`、Mix、Hex 和 Rebar 可用；默认测试为 163 项通过、20 项排除，集成测试为 183 项通过；格式、源码行数、严格编译、`bash -n` 和 `git diff --check` 均通过。当前源代码生产镜像摘要为 `sha256:0a75c3d16a1987e720b3a00a7eafdaa3df8e1d9b6dbd5923ca86dcae7b7be692`，大小为 379930776 字节，架构为 `linux/arm64`，运行用户为 `keystone`，构建没有产生 warning，且已通过 `scripts/release_smoke.sh keystone-phoenix:0.3.0`。Docker 构建保持 TLS 证书校验，代理 CA secret 不进入运行时镜像。

GitHub Test 工作流运行 `43107017286` 的 test job `130813004766` 已通过。该运行的 release-image job `130814561487` 已成功完成 GHCR 构建与推送、Cosign 签名、远端镜像拉取和 release smoke；镜像发布地址为 `ghcr.io/bruceblink/keystone-phoenix`，manifest 摘要为 `sha256:3e62f5178ca87234de6246e58ff4461b1913bae1bfc24ed551a9e2c3500b1104`。后续发布工作流仅由 `vX.Y.Z` 正式版本标签触发，在构建前校验标签格式，并只推送不带 `v` 的 `X.Y.Z` 镜像标签。本机 macOS Chrome 已完成生产镜像真实窗口验收。


### 2026-11-10 计划实施收尾

本轮已按独立功能切片完成并推送：

- `0117c5d`：权限映射、配置不可变校验、字典孤儿数据、Excel 表头、外链 URL、角色 ID 和任务异常边界。
- `83f8b84`：数据库与 ETS 就绪检查、容器健康检查、LiveView 客户端地址、上传请求体边界和手动任务超时竞态。
- `2f5d111`：HTTP 与 LiveView 统一使用显式动作权限；角色、菜单和部门写接口采用委派权限模型。该模型允许拥有对应写权限的普通账号执行权限元数据写入，后续若产品要求管理员专属，需要另行收紧权限范围并更新接口测试。
- `45cc1a1`、`a9d45f0`：限流条目容量上限、过期清理和故障关闭。
- `cc2cef9`：批量上传总大小限制。
- `24ea1da`：路由 ID 统一正整数解析，非法参数不会进入 Ecto 查询。
- `2475b54`：审计日志字段截断、写入异常保护和客户端日志字段隔离。
- `edb068b`：生产环境默认启用数据库 TLS，并禁止未显式授权的生产 seeds。
- `905844f`：管理页面提交锁定、上传错误提示和角色选择状态清理。
- `ed6de79`：监控输出隐藏服务器路径、进程参数和磁盘挂载点。
- `a512597`、`a3e3360`：角色和菜单权限元数据使用独立委派权限，防止普通写权限修改角色授权或植入新的权限标识。
- `1c7b886`、`a1adb59`：管理表格增加可访问语义、空状态，并分页加载完整数据集。
- `af6a627`、`e5d9fc5`：发布工作流增加镜像 smoke，覆盖重复迁移、就绪检查、非 root、认证上传下载和 volume 重启持久化。
- `6d162e8`：CI 报告覆盖率基线，不改变当前测试阻断规则。
- `f900b99`、`1c566f3`：发布镜像生成 SBOM、provenance，并按镜像 digest 执行 Cosign keyless 签名。

最终验证：`mix check.source_lines`、格式检查、严格编译通过；默认测试 146 项通过、16 项排除；集成测试 162 项通过；覆盖率基线为 57.78%，当前只记录，不阻断 CI。`main`、`work`、`origin/main` 和 `origin/work` 已同步到 `1c566f3`。发布镜像 smoke、SBOM、provenance 和 Cosign 签名已加入 CI；真实生产窗口验收仍属于发布前工作，不因本轮代码测试通过而自动标记完成。
### 2026-11-11 发布工作流结果

此前记录的发布工作流 `42962608932` 已完成并通过。其 GHCR 镜像 `ghcr.io/bruceblink/keystone-phoenix:main` 摘要为 `sha256:3656759d40477f944fb773ef91394bfb3a73492fc3bcc81bd4ec7070f3a2082b`；Cosign 签名、SBOM/provenance 和远端 release smoke 均通过。该摘要早于当前 `958dfb7` 管理后台状态徽标代码，仅保留作历史发布证据。当前只剩真实生产浏览器窗口验收，版本标签暂不创建。

## 跨项目统一鉴权授权主线

本节合并原跨项目计划。Phoenix 与 Keystone Native 分别实现，但必须遵守 [`08-auth-authorization-parity-architecture.md`](08-auth-authorization-parity-architecture.md) 的公共数据约定和安全边界。

### 当前差异与处理顺序

| 能力 | Phoenix | Native | 处理方式 |
| --- | --- | --- | --- |
| 密码登录、刷新和注销 | 重新实现 | 重新实现 | 统一会话状态、令牌字段和错误分类 |
| 权限格式 | 重新实现两段权限 | 重新实现两段权限 | 只使用 `resource:action`，角色只绑定权限目录 ID |
| API Key 与服务主体 | 领域、迁移、HTTP PEP 已实现 | 已实现 | 两项目补真实 HTTP、撤销和并发运行验收 |
| MFA、step-up、恢复码 | 领域与 HTTP 接口已实现；AAL2 使用短时 access token | 已实现第一版 | 补统一 Principal、敏感写 step-up 和跨项目并发验收 |
| JWK Set 与 `kid` | 已实现并完成 HTTP 验收 | 已实现基础发布与 HTTP 验收 | 统一外部密钥配置和轮换规则 |
| 管理界面 | LiveView | 当前无管理界面 | Native 只对齐后端接口，不复制 LiveView |

### 阶段一：公共接口和 UUID 主键冻结

- 固定 Principal、凭据类型、认证强度、权限版本和错误分类。
- 固定权限目录、权限 UUIDv5 向量和 `resource:action` 约定。
- 用户、角色、部门、菜单、权限、会话、令牌族、API Key、MFA 请求和安全事件统一使用 UUID。
- 新业务实体使用 UUIDv7；权限目录和固定种子使用固定命名空间的 UUIDv5。
- 外部接口使用规范小写连字符 UUID 字符串。Native 的 MySQL 使用 `BINARY(16)`；写入和按 ID 过滤使用参数侧 `UUID_TO_BIN(?, 0)`，文本结果使用 `BIN_TO_UUID(id, 0)`，不得在过滤列上调用 `BIN_TO_UUID`。Phoenix 的 PostgreSQL 使用原生 `uuid` 类型。
- 删除整数主键、整数外键、整数路径参数和整数兼容转换。

验收必须覆盖 UUIDv7 生成、固定 UUIDv5 测试向量、MySQL 二进制往返、索引可用性、非法 UUID、空值、全量主键/外键类型检查和重复迁移。旧整数输入必须拒绝，不提供兼容转换。

新系统固定使用 `ALL`、`TENANT`、`SELF`、`DEPARTMENT`、`DEPARTMENT_AND_CHILDREN`、`CUSTOM`、`OWNER` 和 `MEMBER` 八种数据范围。每个资源必须登记支持的范围；未登记的范围和缺少 `tenant_id` 的请求默认拒绝。错误码由集中目录登记，并按业务条件唯一反查；HTTP 状态码保持现有接口约定。新增入口使用 `authentication_required`、`invalid_credential`、`mfa_required`、`mfa_challenge_invalid`、`mfa_step_up_required`、`active_session_conflict`、`permission_denied`、`data_scope_denied`、`session_revoked`、`resource_not_found`、`resource_conflict`、`rate_limited`、`precondition_required`、`payload_too_large`、`validation_failed`、`service_unavailable`、`authorization_unavailable` 和 `internal_error`；旧兼容代码必须记录迁移范围。

当前 `authorization_unavailable` 仅保留在 HTTPS、旧限流、JWK/Passkey/OIDC、任务与监控服务、个人资料/用户认证会话及 API Key 授权服务的旧边界映射。迁移时保持原 HTTP 状态，只替换边界错误码；领域层的内部原子错误名不作为外部错误码。

### 阶段二：收紧角色授权

- 管理员能力必须从系统角色和权限目录读取。
- 删除 `is_admin` 和无角色管理员旁路；没有角色权限的主体必须拒绝。
- HTTP、LiveView、领域命令和 Native REST 拦截器使用同一决策结果。
- 缺少权限、范围越界、主体无效和策略存储不可用时默认拒绝。

### 阶段三：Phoenix API Key

增加服务主体、哈希存储、范围交集、签发、列表、轮换、撤销、过期、限流和安全事件。明文只返回一次，API Key 不得进入密码、MFA 或 API Key 管理路径。

### 阶段四：Phoenix MFA 和 JWK

增加 TOTP、一次性恢复码、短期认证请求、敏感写操作 step-up、JWK Set 和 `kid`。并发消费必须只有一个成功，密钥配置缺失必须在启动或就绪检查阶段失败。

### 阶段五：资源范围矩阵

Phoenix 已实现控制器入口的统一资源范围检查。`user` 和 `department` 保留现有查询、详情、写入和导出范围过滤；`profile` 和 `api_key` 使用 `SELF`；具有明确关系的资源使用 `OWNER/MEMBER`；`role`、`post`、`menu`、`config`、`dictionary`、`audit`、`session` 和通用 `file` 入口只接受 `ALL/TENANT`，`job` 和 `notice` 的领域查询使用真实 `OWNER` 过滤。角色写操作、角色用户批量分配和菜单元数据读取同样要求资源范围通过。缺少角色范围或关系时默认拒绝。管理员仍通过 `permission:manage` 保持原有能力，API Key 继续由人类管理入口拒绝。

实现位置：`KeystonePhoenix.Authz.ResourceScope`、`KeystonePhoenixWeb.Plugs.RequireResourceScope` 和各资源控制器。矩阵单元测试位于 `test/keystone_phoenix/authz/resource_scope_test.exs`，控制器入口集成测试位于 `test/keystone_phoenix_web/controllers/resource_scope_controller_test.exs`。定向测试命令为 `mix test --include integration test/keystone_phoenix/authz/resource_scope_test.exs test/keystone_phoenix_web/controllers/resource_scope_controller_test.exs`；当前结果为 6 项通过。未知资源、缺少主体、非法范围和缺少 owner/member 上下文均有默认拒绝断言。

### 阶段六：接口差异收口与运行验收

- 新接口统一使用 `/api/v1` 和 `{success,data,message,error}`；旧接口、旧路由和旧响应封装全部删除。
- Native 需要记录作业取消和网络 SSE 的替代接口或实现计划。
- 两项目分别完成迁移、重复迁移、刷新并发、API Key 并发、MFA 并发、故障回滚、备份恢复、真实 HTTP 和安全事件检查。
- 静态编译不能替代数据库、HTTP 或浏览器运行证据。

2026-11-14 Phoenix 运行验收已覆盖健康检查、就绪检查、标准 JWK Set、持久化 JWK 注册表、RSA 登录、刷新令牌轮换、旧刷新令牌重放撤销、Bearer API Key 签发、API Key 业务资源访问、登录、API Key 管理、密码路径拒绝、本地 OIDC provider 和临时 TLS 终止代理；最新镜像的迁移重复执行、容器健康状态和 API Key/MFA 边界 smoke 已通过。Native 已完成 MySQL V55、JWK 注册表、登录、刷新、重放撤销、注销、统一错误响应、API Key/MFA 生命周期、资源范围 HTTP、真实 MySQL 并发、备份还原、进程存活恢复、API Key 猜测限流、密钥轮换、本地 OIDC provider 和临时 TLS 终止代理验收。剩余边界是公网 IdP、浏览器/硬件 Passkey、浏览器 CSRF/Cookie、整进程崩溃和多节点恢复。

## 历史计划合并说明

原归档后续计划的审查结论、实施顺序、验收约束和收尾证据已并入本文的当前状态、执行顺序和历史实施记录。原文件已删除；后续开发只从本文件的“当前状态”和“后续执行顺序”继续。
### 2026-11-11 资源上限切片

提交 `6435fac` 完成第 06 项剩余的手动任务资源耗尽边界：`Task.Supervisor` 达到 `max_children` 时，`Job.run_job/1` 返回稳定的 `{:error, :resource_exhausted}`，不会把监督器的 `RuntimeError` 冒泡到 HTTP 或 LiveView 调用方。回归测试使用独立的单任务监督器，不影响全局任务监督器。

本切片验证结果：定向任务测试 7 项通过；默认测试 152 项通过、20 项排除；集成测试 172 项通过；开发/生产严格编译、格式、源码行数和 `git diff --check` 均通过。

### 2026-11-11 Telemetry 会话计数优化

提交 `dc8f872` 将运行时活跃会话指标从读取全部活动会话后计算 `length/1` 改为数据库 `COUNT(*)`。会话列表接口保持不变，指标输出保持 `keystone_phoenix.runtime.auth_sessions`，大数据量下减少应用进程内存和传输量。新增会话计数回归断言，默认测试 152 项通过、20 项排除，集成测试 172 项通过。

### 2026-11-11 分页实现优化

提交 `5e50608` 新增共享 `KeystonePhoenix.Pagination`，统一任务和日志列表的页码解析、500 条上限、总数查询、偏移和行映射。现有响应字段、默认页大小和排序保持不变。默认测试 152 项通过、20 项排除，集成测试 172 项通过，开发/生产严格编译、格式和源码行数检查通过。

提交 `deaed69` 将配置和字典列表也接入共享分页模块，移除重复的页码解析、总数查询和 500 条上限逻辑。管理页配置和字典定向测试、默认测试 152/20 排除和集成测试 172 均通过。

提交 `a054f1f` 将角色列表、角色用户分配列表和岗位列表接入共享分页模块，保留数据范围、用户映射和既有响应结构。默认测试 152 项通过、20 项排除，集成测试 172 项通过。

提交 `fc5dad8` 将公告列表和用户列表接入共享分页模块，并通过 `page_rows` 保留公告创建人批量映射和用户关系名称批量加载。默认测试 152 项通过、20 项排除，集成测试 172 项通过。

提交 `7417e35` 增加共享内存列表分页接口，并让监控在线会话使用相同的页码解析和 500 条上限。监控批量查询回归、默认测试 152 项通过、20 项排除和集成测试 172 项通过。

### 2026-11-11 Telemetry 指标、告警和报告组件切片

提交 `d25a9d4` 增加 `keystone_phoenix.repo.pool.ready_connections`、`checkout_queue_length`、`pool_size` 和 `pool_count` 指标。提交 `da81c15` 增加 `keystone_phoenix.repo.pool.alert.count` 和 `REPO_POOL_QUEUE_ALERT_THRESHOLD`。提交 `33c25b8` 增加可选的 `Telemetry.Metrics.ConsoleReporter`，通过 `TELEMETRY_CONSOLE_REPORTER=true` 启用。采集器从 `Ecto.Repo.Registry` 读取实际连接池模块，兼容普通连接池、`DBConnection.Ownership` 和分区连接池；连接池进程退出或仓库未就绪时输出零值，不影响请求处理。等待队列达到阈值时发送结构化告警事件，供报告组件订阅。

验证结果：Telemetry 定向测试 4 项通过；调度器定向测试 3 项通过；参数与用户定向测试 10 项通过；LiveView 定向测试 19 项通过；网络状态组件测试 5 项通过；管理页面表格语义测试 5 项通过；状态映射测试 1 项通过；表头语义测试包含在管理页面定向测试中；错误反馈语义测试包含在管理页面定向测试中；事件失败反馈集成测试 1 项通过；表单默认值相关 LiveView 测试 14 项通过；监控权限定向测试 9 项通过；导航标题相关 LiveView 测试 7 项通过；组织字段映射回归测试 2 项通过；分页组件回归测试 3 项通过；默认全量测试 163 项通过、20 项排除；集成全量测试 183 项通过；dev/prod 严格编译、格式、源码行数和 `git diff --check` 均通过。当前源代码镜像摘要为 `sha256:a102e6724f864200efd39832ffa8e30c85373f7ff9ddaa3102d387adb67d48d6`，运行用户为 `keystone`，构建没有产生 warning；`scripts/release_smoke.sh keystone-phoenix:0.3.0` 已通过迁移、重复迁移、备份恢复、非 root、数据库故障恢复、认证文件上传下载、HTTP 认证生命周期和卷重启检查。

### 2026-11-11 当前轮次收尾

本轮先同步 `origin/main`，再在 macOS 原生环境完成开发库和功能验证。提交 `8bab43e` 将无角色种子用户 `ag2` 的 `role_id` 从哨兵值 `0` 改为 `NULL`，与可选外键和领域层约定一致。使用 PostgreSQL 18 容器执行 `MIX_ENV=dev mix ecto.reset`，迁移和种子初始化均成功。

提交 `4b8310a` 完成登录入口和管理概览的第一批视觉重设计：登录标题改为“企业运营管理平台”，说明文字改为面向生产用户的业务描述；登录卡片增加安全登录标识、能力标签和状态反馈；管理壳增加正式的平台标识、模块导航层级和概览统计卡片；窄屏保留可访问的横向模块导航。所有 `phx-*` 事件、表单字段、权限判断和状态反馈语义保持不变。

验证结果：默认测试 163 项通过、20 项排除；集成测试 183 项通过；格式检查、源码行数检查、严格编译和 `git diff --check` 通过。真实浏览器窗口已在本地开发服务完成桌面和窄屏检查，覆盖正式登录页、管理员概览、统计卡片、模块导航和会话失效反馈。生产镜像窗口验收仍按第 07 项执行，版本标签暂不创建。

### 2026-11-13 授权主线延续

本轮继续完成规范权限目录与审计补强：`3c290d3` 将完整 `PermissionCatalog` 绑定到系统管理员角色，`33e039a`、`9e09f6e` 补齐已有数据库的权限目录和管理员权限，`01d3c1c` 补齐管理员菜单可见性，`12646b4` 统一测试夹具，`70c1755` 持久化授权审计上下文并增加 `sys_permission.version`。

历史记录：提交 `4c105fa` 曾让 canonical 管理员角色优先驱动登录权限和菜单展示映射，并保留无角色账号的旧旁路。该记录只用于说明重构起点；新实现删除旁路，统一由系统角色和权限目录授予能力。Docker 中使用 Elixir 1.20.5 / OTP 29、代理 CA 和 PostgreSQL 18 完成严格编译与默认测试：192 项通过，20 项集成测试排除。提交 `dfb7407` 修正 canonical 权限集成夹具后，`mix test --include integration` 通过 212 项；`main` 与 `origin/main` 已同步。严格编译、格式和源码行数检查均通过。当前生产镜像 `keystone-phoenix:acceptance-20261113`（`sha256:2b12f980e316f9d19c0ca47c3b6445879235cf7c4bfcc92d200640dcbc4de42d`，252432406 字节，amd64）已通过 release smoke，覆盖空库/重复迁移、备份恢复、非 root、健康检查、RSA 登录、refresh token 轮换、logout 撤销和文件链路。


### 2026-11-14 部门详情范围与生产窗口验收

`17c543f` 将部门详情查询的主体数据范围下沉到 `Department.get_dept/2`，越界部门按不存在处理，并覆盖本部门、子部门和其他部门的回归测试。`4115a14` 让 Excel 导出工具拒绝 `.xls`、`.csv` 和空文件名；`a176c0b` 使用户导入要求 AAL2 step-up。最后一份本机验收镜像使用官方 Docker、Debian 和 Hex 源构建，镜像架构为 `linux/arm64`，镜像 ID 为 `sha256:35496b973457c8105778439bed17e8e8cd1ff22318cd069f49c0adc2d1e0ac30`；后续生产镜像由 GitHub Actions 构建。`scripts/release_smoke.sh keystone-phoenix:acceptance-d9f5309` 已通过空库迁移、重复迁移、RSA 登录、刷新令牌轮换、旧令牌重放、API Key、文件持久化、数据库重启和卷恢复。macOS 真实浏览器已完成登录、管理概览、用户列表、新建用户模态框和退出登录。

### 2026-11-14 服务层范围复核

当前主线已推进到 `d9f5309`。`40e8a37`、`5f2b898`、`4a939ee`、`6973751`、`0e8c0b8` 和 `8736c1a` 分别补齐岗位、菜单/配置、字典/公告、任务/审计日志、会话/文件以及 API Key 的服务命令授权上下文，`b60a7fe` 又补齐角色、岗位、登录日志和操作日志的列表、详情及导出查询授权，`79faba3` 让导出分页错误继续返回授权失败；`d9f5309` 让登录日志和操作日志的混合删除在事务中整体回滚。该证据证明这些资源在绕过 Controller 的领域调用中也会拒绝缺失主体和越界范围，但不证明真实 owner/member 关系、全部批量和异步任务已经完成。后续验收必须继续使用真实 PostgreSQL 数据和服务层调用，不得只依据入口注解。

### 2026-11-12 授权架构复核（历史记录）

该记录的代码基线为 `b0d3c29`，远端 `v0.3.0` 标签已存在，不代表当前主线。该阶段模型采用 RBAC 角色绑定权限字符串，并由数据范围限制目标资源；当前主线的统一架构和入口规则见 [`08-auth-authorization-parity-architecture.md`](08-auth-authorization-parity-architecture.md)。

历史记录：本轮曾修复 LiveView 用户范围、HTTP Plug、领域授权、权限目录和策略缓存问题。该记录只用于识别待替换行为；新实现不保留旧三段权限、旧菜单回退或旧管理员旁路。当前默认测试为 192 项通过、20 项排除，集成测试为 20 项通过；格式、源码行数和 dev/prod 严格编译通过。

### 2026-11-16 业务错误码闭环增量

提交 `4bdcf12`、`5709a50` 和 `cef74fc` 继续收口 LiveView 事件反馈。用户导入、任务执行与取消、系统字典与公告、登录任务回调、个人资料、API Key、配置、审计导出、组织导出和在线会话反馈均改为使用集中目录中的稳定业务错误码，并保留原有中文提示。当前 LiveView 代码中不再直接使用未登记错误码的 `Feedback.error("...")` 入口；错误码可以通过目录反查业务含义和排错元数据。

本轮验证结果：Phoenix `MIX_ENV=test mix test --include integration` 为 432 项通过；错误反馈定向测试和操作事件定向测试通过；`mix format --check-formatted`、源码行数不超过 600 行、`git diff --check` 通过。跨项目错误码目录检查确认 21 个服务端代码和 4 个 admin-web 本地代码一致；接口路由检查确认 admin-web 使用的 74 条路由均存在于 Native 和 Phoenix，两个后端均暴露 108 条 `/api/v1` 路由。admin-web `pnpm test:run` 为 23 个测试文件、121 项通过，类型检查和构建通过；Native Gradle 测试和生产构建成功。

本轮没有扩大 HTTP 状态码或接口字段约定。逐页面的真实错误反馈、编辑、批量写入、加载状态和详情返回矩阵仍需继续补齐；OIDC、公钥硬件 Passkey、CSRF/Cookie、多节点恢复和生产代理链仍属于发布证据缺口。

### 2026-11-16 组织与 API Key 刷新闭环增量

提交 `3a359f0` 将组织部门、岗位、角色、菜单、角色成员和 API Key 的 LiveView 刷新及写入后重新读取改为结果型加载。读取失败时保留已有列表和筛选条件，并显示稳定错误码；成功写入后的重新读取失败不会覆盖旧数据或伪装成空态。新增共享的刷新结果处理模块和组织读取回归测试。

本轮 Phoenix 集成测试为 433 项通过，格式、源码行数和 `git diff --check` 通过。账号页和登录入口仍有少量旧的兼容加载调用，下一批继续收口；分页覆盖和逐页面真实操作矩阵仍未完成。

### 2026-11-16 admin-web 操作错误诊断增量

admin-web 提交 `4cc82f6` 将配置、字典、公告、个人资料、登录日志和操作审计的保存、删除、发布和导出失败统一接入 `ActionError`。错误区域显示安全业务文案、业务错误码、业务含义和 `requestId`；删除确认和表单上下文保持不变。admin-web 全量测试为 24 个测试文件、127 项通过，类型检查、构建和差异检查通过。Phoenix 最新集成测试为 434 项通过；Native 测试和构建保持成功。

剩余主线仍是分页覆盖、账号页和其他页面的逐项真实操作矩阵，以及 OIDC、硬件 Passkey、CSRF/Cookie、多节点恢复和生产代理链证据。

### 2026-11-16 分页审计结论

本轮只读审计确认：Phoenix 当前用户、任务、岗位、配置、字典、公告和日志查询会通过 `Excel.all_rows` 递归加载所有结果，再由 LiveView 内存切片；现有分页事件主要只修改页码，未向后端重新发起当前页查询。admin-web 只有 Users、Jobs、Posts、LoginLogs 和 OperationsAudit 使用服务端分页，Configs、Dictionaries、Notices、Roles、Menus、Departments 和 API Keys 仍为全量读取或内存过滤。

下一分页切片必须逐资源核对后端过滤字段与现有页面语义，再保存 `pageNum`、`pageSize` 和 `total`。树结构的 Departments/Menus 不能直接打散分页；API Keys 需要 Native 和 Phoenix 同步增加分页接口。当前审计只记录缺口，没有把内存分页误写成服务端分页通过。

### 2026-11-16 配置与 API Key 服务端分页增量

本轮完成两个列表资源的三端分页闭环。配置列表提交为 Native `a9d0f97`、Phoenix `2fba076`、admin-web `1360c7a`，API Key 列表提交为 Native `d5e6540`、Phoenix `5576d95`/`2ee3b59`、admin-web `4f9152e`。请求带 `page`/`size` 时统一返回 `{items,page,size,total}`；省略分页参数时继续返回旧数组，保证尚未迁移的调用方兼容。配置支持 `keyword`，API Key 支持 `keyword`/`query` 与 `status=all|active|revoked`，权限和数据范围检查保持不变。

Phoenix LiveView 和 admin-web 都保存筛选、页码和总数；筛选、写入、轮换、撤销后回到第 1 页；刷新失败保留上一次成功数据并显示可重试的业务错误反馈。Native 与 Phoenix 的 HTTP 控制器均覆盖分页、筛选和旧数组兼容测试。

验证结果：Phoenix 全量测试 `382 passed, 53 excluded`，API Key 集成测试 `16 passed`；admin-web 全量测试 `24 files / 133 tests passed`，类型检查和构建通过；Native 全量 Gradle 测试和 `quarkusBuild` 通过。错误码目录检查仍为 21 个服务端代码和 4 个客户端本地代码；路由检查为 admin-web 74 条调用、Native/Phoenix 各 108 条 `/api/v1` 路由，JWK 集合一致。

本轮同时修复 `scripts/check_api_route_contract.py` 对 Native 多行方法声明的识别问题，提交为 Phoenix `968f8de`。GitHub Actions 运行 `43870913581` 的失败原因为 `mix check.source_lines` 将 `admin_support.ex` 识别为 601 行；该文件已随 `5576d95` 压到限制以内，本地 `mix format --check-formatted` 和 `mix check.source_lines` 已通过。修复后的推送运行 `43873433545` 和文档更新运行 `43874290343` 均已通过格式、源码行数、严格编译、单元/数据库测试、覆盖率报告和 LiveView 集成测试。

当前未完成项仍包括其他页面的完整服务端分页和逐页编辑/批量写入/详情返回矩阵，以及 OIDC、公钥硬件 Passkey、CSRF/Cookie、多节点恢复、生产代理链和可视浏览器窗口证据。

### 2026-11-16 公告分页与重复读取路由收口

公告管理列表已完成三端分页闭环：Native `76685eb`、Phoenix `a86783c`、admin-web `d316150`。带 `page`/`size` 时返回 `{items,page,size,total}`，无分页参数时保留旧数组响应；筛选支持关键词、标题/内容、类型、发布状态和启用状态。Phoenix LiveView 与 admin-web 保存筛选和页码，翻页、刷新、写入、发布和删除后回到第一页；刷新失败保留旧页并显示业务错误反馈。

为保持接口检查可反查，admin-web 的 API Key 和公告数组/分页读取已合并到单一客户端路由入口，提交为 `092f472`。静态路由检查重新通过：admin-web 74 条调用，Native/Phoenix 各 108 条 `/api/v1` 路由，JWK 路由一致，无旧路径标识。

本轮验证：Phoenix 默认测试 `382 passed, 54 excluded`，含集成测试 `436 passed`；admin-web 公告分页后 `24 files / 135 tests passed`，类型检查和构建通过；Native 公告分页全量测试和 `quarkusBuild` 通过。CI 修复后的 Phoenix 运行 `43875384260` 已完整通过。

### 2026-11-16 字典条目分页闭环

字典条目列表已完成三端服务端分页：Native `e28e98c`、Phoenix `8a6fe46`、admin-web `a62ded7`。无 `page`/`size` 时保留旧数组响应；带分页参数时返回 `{items,page,size,total}`，默认每页 20 条，服务端上限 100 条。查询继续要求字典类型启用，但保留条目自身的启用状态；Phoenix 和 admin-web 支持关键词筛选。

Phoenix LiveView 和 admin-web 在选择字典类型后使用服务端分页，刷新、选择切换、写入和删除后回到第 1 页；刷新失败保留旧条目并显示错误反馈。Native/Phoenix 保留 `dictionary:read` 权限和数据范围。

验证结果：Phoenix 默认测试 `382 passed, 54 excluded`，集成测试 `436 passed`；admin-web 全量测试 `24 files / 137 tests passed`，类型检查和构建通过；Native 全量测试和 `quarkusBuild` 通过。跨项目错误码、路由集合和源码行数检查继续通过。

下一阶段继续处理登录日志、操作审计和其他尚未完成的逐页面写入、详情返回及真实浏览器矩阵；OIDC、公钥硬件 Passkey、CSRF/Cookie、多节点恢复和生产代理链仍单独保留为发布证据缺口。

### 2026-11-16 登录日志与操作审计 LiveView 分页闭环

Phoenix 提交 `b9d8530` 将登录日志和操作审计的 LiveView 刷新、筛选、翻页改为按当前页调用服务端查询。页面使用服务端 `total`，不再把完整日志加载后在内存中切页；刷新和筛选会回到第 1 页，读取失败保留原列表并显示可重试反馈。导出继续读取完整结果，不受页面分页限制。

验证结果：Phoenix 默认测试 `382 passed, 54 excluded`，集成测试 `436 passed`；严格编译、格式、源码行数和 `git diff --check` 均通过。Native 和 admin-web 已有对应的登录日志、操作审计服务端分页接口和页面状态，三端查询参数、总数和筛选语义保持一致。

剩余主线继续覆盖其他页面的服务端分页、逐页面编辑/批量写入/详情返回矩阵，以及 OIDC、公钥硬件 Passkey、CSRF/Cookie、多节点恢复、生产代理链和可视浏览器窗口证据。

### 2026-11-16 任务列表分页闭环

任务列表分页已完成三端同步：Native `819f5b7`、admin-web `9dfcb1a`、Phoenix `6f6776e`。Native 和 Phoenix 在请求带 `page`/`size` 或筛选条件时返回 `{items,page,size,total}`，省略分页和筛选时保留旧数组响应；三端统一支持 `keyword`，并保留任务名称、分组和状态筛选。Phoenix LiveView 的刷新、筛选、翻页、任务详情和执行日志读取现在按当前页访问服务端，跨页编辑不再依赖当前列表缓存。

验证结果：Phoenix 默认测试 `384 passed, 54 excluded`，集成测试 `438 passed`；admin-web `24 files / 137 tests passed`，类型检查和生产构建通过；Native 测试和 `quarkusBuild` 通过。错误码目录、路由集合、源码行数和差异检查继续通过。

下一阶段继续处理岗位、角色和其他页面的服务端分页与逐页面写入/详情矩阵，并保留 OIDC、公钥硬件 Passkey、CSRF/Cookie、多节点恢复、生产代理链和可视浏览器窗口为独立发布证据项。

### 2026-11-16 岗位列表分页闭环

岗位列表已完成三端服务端分页：Native `cec66b0`、admin-web `de58b4f`、Phoenix `6447e0c`，Phoenix 兼容修复为 `487fa9e`。Native 和 Phoenix 在请求带 `page`/`size` 或 `keyword`、状态筛选时返回 `{items,page,size,total}`；旧的无分页岗位名称查询继续返回数组。Phoenix LiveView 现在按当前页读取岗位，筛选和翻页使用服务端总数，页面不再对完整岗位列表做内存切页。

验证结果：Phoenix 默认测试 `385 passed, 54 excluded`，集成测试 `439 passed`；admin-web `24 files / 137 tests passed`，类型检查和生产构建通过；Native 全量测试和 `quarkusBuild` 通过。源码行数、差异检查、错误码目录和路由集合继续通过。

### 2026-11-17 角色列表后端替换对齐

角色列表已完成 Native、Phoenix HTTP、Phoenix LiveView 和 admin-web 的分页对齐。Native `5b75636`、admin-web `6756234` 支持 `page`、`size`、`keyword` 和状态筛选，并保持无参数旧数组响应兼容。Phoenix HTTP 同步返回 `items/page/size/total`，角色关键词同时匹配名称和标识，状态支持启用、停用及布尔/数字表达；LiveView 角色列表按当前页读取并保留角色菜单、成员管理所需的完整角色目录。

验证结果：Native 角色 HTTP 定向测试、全量 Gradle 测试和 `quarkusBuild` 通过；admin-web `24 files / 140 tests passed`，类型检查和生产构建通过；Phoenix 角色 HTTP 集成测试 10 项、LiveView 组织测试 18 项通过。Phoenix 全量测试和 CI 在本次提交后继续执行。角色成员、角色权限和菜单树语义未在本轮改变。

角色分页写入闭环随后由 Phoenix `93efb71` 补齐：角色保存、状态变更、批量删除和成员分配成功后重新读取完整角色目录和第 1 页，并更新 `total`；翻页成功会清空上一页选择，失败时保留旧页并显示错误反馈。Phoenix 默认测试为 `386 passed, 55 excluded`，集成测试为 `441 passed`。

菜单筛选状态随后完成三端对齐：admin-web `b4c6c46` 和 Phoenix `8cd0295` 将菜单关键词查询写入命名 URL，直接打开菜单深链接可以恢复筛选，重置会清除查询参数；菜单树仍保持完整读取和祖先链展示，不进行破坏层级的分页。

组织结构筛选随后由 Phoenix `05f148e` 补齐，使用与 admin-web 一致的 `departments_keyword` 深链接；菜单参数统一为 `menus_keyword`。树数据继续完整读取，查询和重置行为已通过 LiveView 集成测试。

CI 稳定性修复：Phoenix `034cc5b` 曾在覆盖率步骤中因测试环境后台清理进程访问已退出的 SQL sandbox owner，导致 `upload_test.exs` 失败。`f7cf392` 将会话和 Passkey 清理间隔在测试环境延后到 1 小时，不改变生产配置；本地和 CI 覆盖率、LiveView 集成测试均恢复为 `442 passed`，且日志不再包含该 ownership 错误。

### 2026-11-17 用户管理和审计深链接增量

Phoenix `bdbad56` 完成 LiveView 用户管理服务端分页。筛选、刷新、翻页和用户写入后的重新读取使用当前页查询，并显示服务端 `total`；页码切换会清空当前页选择，读取失败保留旧页并显示错误码。Phoenix `7f03904` 完成登录日志和操作审计的命名 URL 状态恢复，筛选、页码、重置和直接打开深链接的行为与 admin-web 对齐。admin-web `b9da92a` 修复非法分页 URL 值的默认回退。

验证结果：Phoenix 全量集成回归 `443 passed`，严格编译、格式、源码行数和差异检查通过；admin-web 分页状态定向测试 `2 passed`，全量测试 `25 files / 143 tests passed`，类型检查和生产构建通过。

主线下一步仍按页面补齐其余编辑、批量写入、详情返回和真实错误反馈矩阵。OIDC、公钥硬件 Passkey、CSRF/Cookie、多节点恢复、生产代理链以及真实可视浏览器窗口验收继续单独记录为发布证据缺口。

Phoenix `e2231de` 又完成用户管理的 `users_username`、`users_displayName` 和 `users_page` 深链接。LiveView 直接打开、查询、翻页和重置时与 admin-web 保持同一 URL 状态。

### 2026-11-17 任务日志深链接与详情恢复增量

Phoenix `238c32d` 将任务页面的筛选、任务列表页、任务日志页和选中任务写入与 admin-web 一致的 `jobs_keyword`、`jobs_jobPage`、`jobs_logPage`、`jobs_selectedJobId` 命名参数。LiveView 直接打开任务深链接时会重新读取选中任务及其日志；筛选、翻页、刷新和重置会同步更新 URL，并在切换任务后重置日志页。任务日志分页组件使用服务端页码和总数，保持当前任务详情。

admin-web `e9b7b05` 增加 `GET /jobs/:id` 详情读取。当深链接选中的任务不在当前列表页时，前端会单独读取任务详情，不把当前页空列表误判为任务不存在。admin-web API 调用数由 72 条增至 73 条；Native 和 Phoenix 仍分别提供 108 条 `/api/v1` 路由，接口契约检查通过。admin-web `3b6225e` 同时补齐 API Key 动态权限目录读取失败的业务错误码、含义、请求标识和重试入口。

验证结果：Phoenix 集成全量测试 `444 passed`，严格编译、格式、源码行数和差异检查通过；任务深链接定向集成测试 `3 passed`。admin-web 全量测试 `25 files / 145 tests passed`，类型检查和生产构建通过。三端错误码目录检查确认 21 个服务端业务错误码和 4 个 admin-web 本地错误码保持约定，路由集合检查确认 admin-web 使用的 73 条调用均存在于 Native 和 Phoenix。

本切片仍不替代真实可视浏览器窗口验收。Codex 内置浏览器当前不能保持交互，新增证据限于自动化 LiveView/前端测试和静态契约检查；其余逐页面编辑、批量写入、详情返回、加载失败和发布环境浏览器矩阵，以及 OIDC、公钥硬件 Passkey、CSRF/Cookie、多节点恢复和生产代理链继续作为未完成发布证据项。

### 2026-11-17 字典写入分页和监控会话错误诊断

Phoenix `81586f6` 修复字典类型新增、编辑和删除后的重新读取路径。写入成功后改为调用服务端字典分页接口，保留 `items`、`total`、页码和页大小；重新读取失败时保留已有条目并显示稳定业务错误反馈，不再使用会吞掉错误的全量兼容读取。新增 51 条条目的集成测试确认写入后页面最多显示 50 条而总数保持 51，类型删除路径也保持分页结构。

admin-web `2179f8d` 将运行监控的强制下线失败接入统一 `ActionError`。页面显示安全业务文案、业务错误码、业务含义和 `requestId`，成功下线继续刷新快照。新增失败诊断和成功刷新测试。

验证结果：Phoenix 集成全量测试 `445 passed`，严格编译、格式、源码行数、差异、错误码和路由检查通过；admin-web 全量测试 `26 files / 147 tests passed`，类型检查和生产构建通过。当前 admin-web 使用 73 条 API 调用，Native 和 Phoenix 各提供 108 条 `/api/v1` 路由。

### 2026-11-17 组织操作错误诊断和字典筛选分页

admin-web `d210b11` 将组织保存/删除、用户导入/批量删除、菜单角色目录和菜单角色绑定的失败反馈统一接入 `ActionError`。页面保留原表单、删除确认和重试入口，并显示安全业务文案、业务错误码、业务含义和 `requestId`；用户列表刷新失败也不再直接显示异常原文。

Phoenix `c00101c` 修复字典类型筛选后的服务端分页。筛选会重新读取当前字典类型页并更新 `dict_data_rows`、`dict_data_total`、页码和页大小；筛选读取失败时保留原条目页和总数，显示稳定业务错误。新增 51 条条目的集成测试确认筛选后当前页最多 50 条、总数为 51。

验证结果：Phoenix 集成全量测试 `446 passed`，严格编译、源码行数、差异、错误码和路由检查通过；admin-web 全量测试 `26 files / 151 tests passed`，类型检查和生产构建通过。当前 admin-web 使用 73 条 API 调用，Native 和 Phoenix 各提供 108 条 `/api/v1` 路由。

### 2026-11-17 查询失败安全反馈收口

admin-web `b548361` 将 Jobs、Profile、LoginLogs 和 OperationsAudit 的旧数据刷新失败统一改为 `formatApiError` 安全文案，并保留 `StaleQueryError` 中的业务错误码和请求标识。新增测试覆盖任务、资料、登录日志和操作审计刷新失败时保留旧数据的行为。

验证结果：admin-web 全量测试 `26 files / 155 tests passed`，类型检查和生产构建通过。当前页面代码中不再直接把这些查询失败的原始异常文本作为用户提示。

Native 当前主线复核：`./gradlew test quarkusBuild` 在 `5b75636` 基线通过，测试和 Quarkus 生产构建均成功。测试日志包含限流事件和任务删除与调度触发时序交错产生的 `job not found` 记录，但未导致测试失败；该日志噪声保留为后续调度可观测性优化项，不影响当前构建结果。

Native `bb832b1` 已收口该调度日志问题：删除任务与调度触发交错时按已删除任务跳过处理，不再输出误导性的失败堆栈。定向 `JobOrmPersistenceTest`、Quarkus 构建和全量 `./gradlew test` 均通过。

### 2026-11-17 主线继续推进：权限目录、字典筛选和短屏登录

本轮完成四项可替换后端和页面闭环：

- Native `7d6d692` 让字典条目接口接收 `keyword`，按 `value` 或 `label` 在数据库分页查询，并按筛选结果计算 `total`；无关键词的旧数组和分页响应继续兼容。
- Native `f388199` 为 `/api/v1/permissions/catalog` 增加任一权限边界：`api-key:create`、`permission:read` 或 `role:manage`。角色权限页面不再依赖 API Key 签发权限才能读取动态目录。
- admin-web `720aa70` 在角色新增和编辑表单中读取动态权限目录，支持逐项选择并通过 MFA step-up 调用 `PUT /roles/{id}/permissions`；权限写入失败保留角色 ID 和表单，支持重试。
- Phoenix `cb07dbe` 将字典条目关键词筛选补到 LiveView，筛选、重置、翻页、刷新和写入继续使用服务端 `keyword` 查询；筛选失败保留旧页和总数。
- Phoenix `62abb75` 与 admin-web `e4fc38d` 删除顶部“管理工作台”标题，保留 `Keystone /` 上下文。
- admin-web `21b994d` 与 Phoenix `723b67f` 针对短屏压缩登录布局。真实 Chrome CDP 验收覆盖 320×568、360×667、390×844、480×736、768×844 和 1024×768；两端均无水平或垂直溢出，登录按钮可见。当前会话没有可保持交互的 Codex 内置浏览器，因此该证据属于 Chrome 回退验收。

验证结果：Phoenix 集成测试 `447 passed`，严格编译、源码行数和差异检查通过；admin-web 全量测试 `27 files / 158 tests passed`，类型检查和生产构建通过；Native 字典定向测试、全量测试和 `quarkusBuild` 通过。接口路由集合为 admin-web 74 条调用、Native/Phoenix 各 108 条 `/api/v1` 路由；错误码目录检查继续通过。

下一步按页面继续补齐真实编辑、批量写入、详情返回和加载失败矩阵，并验证角色管理的真实权限组合。OIDC、公钥硬件 Passkey、CSRF/Cookie、多节点恢复、生产代理链和发布环境验收仍属于未完成证据项。

Phoenix `7af6e6d` 将权限目录接口的访问条件与 Native 对齐，`api-key:create`、`permission:read` 或 `role:manage` 任一权限均可读取 `/api/v1/permissions/catalog`。Phoenix `4f205a9` 又将角色新增和编辑表单改为动态权限目录选择，支持资源分组、搜索、逐项勾选和编辑预选；隐藏字段继续提交逗号分隔的兼容格式。`de28fd9` 将角色用户事件拆分到独立模块，保持源码行数限制。

本批次验证：Phoenix 全量集成测试 `449 passed`；角色权限 LiveView 定向测试 `14 passed`；严格编译、源码行数和差异检查通过。admin-web `720aa70` 与 Phoenix 的角色权限选择语义一致，Native `f388199` 与 Phoenix 的动态目录授权边界一致。

### 2026-11-17 角色成员和注销权限继续收口

admin-web `0f66cd3` 新增角色成员管理入口。角色行可以打开已分配和可分配用户面板，页面支持客户端分页、刷新、读取失败重试、MFA step-up 分配和取消分配，并使用 Native/Phoenix 统一的用户 ID 数组接口。admin-web 本轮测试为 `27 files / 160 tests passed`，类型检查、生产构建和差异检查通过。

Phoenix `85e9d7e` 修复角色成员撤销时忽略 URL `role_id` 的错误。撤销只清除目标角色的用户绑定；用户属于其他角色时保持原绑定；缺失用户仍返回稳定的 `resource_not_found`。Phoenix `b460ad3` 将 HTTP 注销接口权限与 Native 对齐为 `session:revoke`，无该权限返回 `permission_denied`，有该权限才注销会话。

Phoenix 角色成员定向 HTTP、领域和权限回归共 `27 passed`；`mix format`、`mix check.source_lines` 和 `git diff --check` 通过。Native 角色成员 HTTP 定向测试仍为 `BUILD SUCCESSFUL`。

该替换验收阻塞项已由后续多角色切片关闭。Phoenix 已使用 `sys_user_role` 关联表读取和维护全部角色成员；两端角色成员接口继续使用相同的用户 ID 数组约定。统一用户详情和服务端分页 DTO 可以作为后续页面体验增强，但不再是 Native/Phoenix 后端替换的前置条件。

### 多角色兼容路线与当前状态

本路线记录 Native 与 Phoenix 在用户角色、权限、菜单和数据范围上的兼容实施过程。阶段完成状态以提交和回归证据为准；成员详情 DTO 不属于后端替换前置条件。

1. **阶段 A：增加关联表并回填（已完成）。** 新增 `sys_user_role`，使用 UUID 用户 ID、UUID 角色 ID、复合主键和双向级联外键；按现有 `sys_user.role_id` 回填，重复数据安全跳过。保留旧 `role_id` 字段并完成一致性检查。
2. **阶段 B：领域层双读和写入事务（已完成）。** 用户新增、用户更新、角色成员分配和角色成员移除统一在关联表事务中执行，并为每个受影响用户递增 `permission_version`。旧 `role_id` 作为兼容字段保留并同步首选角色；`allocated=false` 按是否存在目标角色关联判断。
3. **阶段 C：鉴权、菜单和数据范围使用全部角色（已完成）。** `Principal`、权限查询、菜单查询、API Key scope 和资源范围按启用角色合并结果；数据范围并集和缓存版本检查已完成。
4. **阶段 D：认证和页面字段完整返回（核心语义已完成）。** 登录、个人资料、用户管理和 LiveView 表单支持完整 `roles`/`roleCodes`；`null` 保留原值，空数组清空角色，数组去重并拒绝停用或未知角色。旧 `roleId` 作为兼容字段保留。角色成员接口继续采用 Native/Phoenix 共同的用户 ID 数组约定，统一用户详情和分页 DTO 仅作为可选增强。
5. **阶段 E：切换、核对和清理（发布前持续检查）。** 继续执行旧字段与关联表的一致性检查，并在发布前保留备份、回滚脚本和多角色数据核对结果；该阶段不再阻塞开发环境的后端替换验收。

阶段 A-D 的最低验收包括：迁移可重复执行、单角色兼容、多角色新增/更新/清空、未知或停用角色原子回滚、跨角色分配和移除、权限并集、菜单并集、数据范围并集、旧令牌失效、MFA/Passkey/OIDC 返回完整角色、Native/Phoenix HTTP 字段一致，以及 admin-web 与 LiveView 的真实后端切换。核心数据和接口语义已完成；真实窗口、逐页面写操作和发布证据仍按下方未完成项执行。

阶段 A 已完成结构切片：Phoenix `5712702` 新增 `sys_user_role` UUID 复合主键关联表、角色反向索引、旧 `sys_user.role_id` 回填和回填一致性检查；新增只读 `RoleMembership` 查询边界及 schema 校验测试。该切片随后与阶段 B-D 的领域、鉴权、菜单、数据范围和认证切片合并，不再把单角色兼容差异作为后端替换阻塞项。

阶段 B 的兼容写入切片已完成：Phoenix `56f6021` 将用户创建、用户更新、角色成员分配和角色成员撤销接入 `RoleMembership` 事务辅助；关联表可以保留多个角色，旧 `sys_user.role_id` 继续同步首选角色，写入失败时两者一起回滚。后续切片已完成鉴权、菜单、数据范围和多个 `roleCodes` 的切换。

阶段 C 的权限并集切片已完成：Phoenix `5b00f33` 让 `Principal` 在存在用户关联记录时读取全部角色；`Permission` 使用启用角色集合判断权限；`PolicyStore` 为每个角色分别使用现有缓存键，再合并 `allow/error/deny` 结果，避免把多角色结果压到单一 `role_id` 缓存。新增双角色权限和撤销角色后的权限回归，定向权限/鉴权测试 `15 passed`，迁移、双写和权限并集后的 Phoenix 全量集成测试 `458 passed`。API Key 或 LiveView 中已有 `permissions` 快照仍按快照判断，登录 payload、菜单树和数据范围并集继续由后续阶段处理。

阶段 C/D 的后续切片已完成：Phoenix `66e15a1` 将菜单树、按钮权限和路由树改为全部启用角色的并集；`f0cbc13` 将用户、部门、详情和写入范围检查改为全部角色的 OR 并集，`ALL/TENANT` 任一角色可以访问全域；`15e8838` 补充部门列表的双角色范围回归。Phoenix `63b228c` 让普通登录、MFA、刷新、Passkey 和 OIDC 的认证响应返回完整 `roles` 数组，并保留首选 `roleKey`。三组定向测试分别通过菜单 `5 + 4`、数据范围 `21`、认证 `9`，合并后的 Phoenix 全量集成测试为 `462 passed`。API Key 或 LiveView 的显式 `permissions` 快照仍保持原语义；多角色核心语义已完成，后续重点转为真实后端切换和发布证据。

阶段 D 的用户写入和会话失效切片已完成：Phoenix `1bd757d` 支持用户创建、更新、清空和保留 `roleCodes`，旧 `roleId` 继续同步首选角色；角色成员分配追加目标角色，按目标角色撤销时保留其他角色。admin-web `dc80ebc` 在用户表单中动态读取启用角色目录，支持多选、编辑预选、`null` 保留和空数组清空。Phoenix `bb8f446` 使角色权限变更递增所有关联用户的 `permission_version`，并让 LiveView 会话快照比较完整排序后的角色集合，非首选角色变更、新增角色关联和移除角色都会使旧连接失效。

本批验证：Phoenix 多角色用户、角色成员、HTTP 和 LiveView 定向回归 `37 passed`，会话快照定向回归 `33 passed`，API Key 多角色领域和 HTTP 回归 `17 passed`，全量集成测试 `469 passed`；严格编译、源码行数、差异检查、路由集合和业务错误码集合均通过。admin-web `pnpm test:run` 为 `27 files / 162 tests passed`，类型检查、生产构建和差异检查通过。当前不再要求成员详情分页 DTO 才能替换后端；仍需完成 admin-web 切换 Native/Phoenix 的真实后端窗口验收，以及 OIDC、公钥硬件 Passkey、浏览器 CSRF/Cookie、多节点恢复、生产代理链和正式发布证据。

### 2026-11-17 角色成员读取、LiveView 入口和登录界面细节

本轮已完成以下提交：

- Phoenix `edfc549` 按 `sys_user_role` 关联读取已分配和可分配成员，非首选角色也能正确出现在已分配列表；缺失角色返回 `404 resource_not_found`，空 `userIds` 分配和移除返回成功结果。
- Phoenix `7825d23` 在角色列表行显示“成员”入口，LiveView 可以打开对应的成员管理面板。
- Phoenix `a886aa7` 将用户表单的角色字段改为从当前启用角色目录生成的多选框；编辑时保留已选角色，未选择角色时清空角色。
- Phoenix `1e135dd` 将窄屏侧栏抽屉断点统一为 `850px`，点击“接口文档”打开 `/api/swagger` 前关闭抽屉。
- Phoenix `2b9dca8` 对齐登录默认值为 `operator`/`keystone`，并将 MFA 字段文案统一为“一次性验证码”。

本轮只记录已提交代码和文档状态，不重复运行应用测试。该时点未完成项包括：Codex 内置浏览器无法保持交互；Phoenix 与 admin-web 仍有部分细节差异；通知页面 loading 状态未闭环；其余页面的逐页写操作、加载失败、错误反馈和完整错误矩阵、分页、编辑、批量操作结果及正式发布证据仍需继续补齐。

### 2026-11-17 通知状态和响应式壳层增量

- Phoenix `4314f75` 为站内通知增加异步读取状态，通知铃铛打开后先显示 loading，再显示列表；错误、重试、详情、返回和关闭状态继续保持闭环，关闭弹层会取消过期读取结果。
- admin-web `308269a` 清理响应式壳层的旧 `68.75rem` 断点，统一使用 `850px` 抽屉断点，避免中等窄屏仍保留固定侧栏而挤压主内容。
- Phoenix `988ec65` 更新用户表单组件测试，反映动态角色多选字段，避免测试继续依赖已删除的单角色文本输入。

本轮验证：Phoenix `mix test --include integration` 为 `474 passed`；通知、登录和角色页面定向测试通过，严格编译、源码行数和差异检查通过。admin-web `pnpm test:run` 为 `27 files / 162 tests passed`，类型检查、生产构建和差异检查通过。跨项目接口路由检查为 admin-web 77 条调用、Native/Phoenix 各 108 条 `/api/v1` 路由；21 个服务端业务错误码和 4 个 admin-web 本地错误码保持一致。

当前仍未完成真实可视浏览器窗口验收。其余页面的逐页写操作、加载失败、错误反馈和完整错误矩阵、分页、编辑、批量操作结果，以及 OIDC、公钥硬件 Passkey、浏览器 CSRF/Cookie、多节点恢复、生产代理链和正式发布证据继续按未完成项推进。

### 2026-11-17 导航图标对齐

Phoenix `3d9776c` 将 LiveView 侧栏中的 Unicode 字符图标替换为可复用的 SVG 图标组件，并补齐与 admin-web 一致的图标容器、颜色和 hover/active 样式；导航权限、事件和 `850px` 抽屉断点保持不变。

本轮追加验证：Phoenix 全量集成测试 `474 passed`，导航 LiveView 定向测试 `3 passed`，严格编译、源码行数和差异检查通过。真实浏览器窗口验收仍未新增。

### 2026-11-17 页面图标细节继续对齐

Phoenix `c8e771d` 将用户、监控、组织、角色和菜单页面中的旧 Unicode 标记替换为同一套 SVG 图标组件，并保留原有状态颜色、尺寸和表格布局。

本轮页面组件和集成回归通过；Phoenix 全量集成测试仍为 `474 passed`。该切片没有新增真实浏览器窗口证据。

### 2026-11-17 admin-web CI 验收入口

admin-web `eba91c7` 新增固定 Action SHA 的 GitHub Actions CI，统一执行 `pnpm install --frozen-lockfile`、前端测试、TypeScript 检查和生产构建。该工作流只负责代码级验证，不替代真实浏览器窗口和 Native/Phoenix 后端切换验收。

本地验证：YAML 静态检查通过，`pnpm test:run` 为 `27 files / 162 tests passed`，`pnpm typecheck` 和 `pnpm build` 通过。

### 2026-11-17 角色成员详情关闭闭环

Phoenix `467f486` 为角色成员详情补充“关闭”按钮和 `close-role-users` 事件。关闭后清理当前角色、已分配/可分配成员、反馈和成员分页状态，与 admin-web 的成员面板关闭行为一致。

本轮验证：角色页面定向测试 `19 passed`，Phoenix 全量集成测试 `474 passed`，严格编译、源码行数和差异检查通过。

### 2026-11-17 首屏监控读取失败反馈

Phoenix `31771cb` 在登录后读取默认运行监控。首次读取失败显示警示和“重试”按钮；已有快照刷新失败时保留旧数据并显示刷新反馈。监控读取职责拆分到 `MonitorSupport`，`AdminSupport` 保持兼容入口。非管理员账号收到 `permission_denied` 时转为可恢复的监控不可用状态，LiveView 不再崩溃。

本轮验证：监控组件和页面定向测试 `13 passed`；Phoenix 全量集成测试 `476 passed`；`mix compile --warnings-as-errors`、`mix check.source_lines`、格式检查和 `git diff --check` 通过。

监控读取目前仍在事件处理中同步执行。组件已提供 loading 状态，但需要异步读取后才能在等待期间展示。其他页面的首次读取错误、真实浏览器窗口、Native/Phoenix 后端切换窗口验收，以及 OIDC、公钥硬件 Passkey、浏览器 CSRF/Cookie、多节点恢复、生产代理链和正式发布证据仍未完成。

### 2026-11-17 路由检查和页面图标补充

Phoenix `df43ebb` 修复路由检查脚本遗漏三元表达式路径的问题，并覆盖模板路径参数、重复项和请求体中的非路由字符串。检查结果更新为 admin-web 使用 79 条 API 路由；Native 和 Phoenix 的 108 条 `/api/v1` 路由仍一致。

Phoenix `6129e6a` 将任务、岗位和公告表格及空状态中的旧字符标记改为 SVG 图标，并对齐图标尺寸。组件定向测试 `13 passed`；严格编译、源码行数、格式和差异检查通过。本轮没有新增真实浏览器窗口证据。

### 2026-11-17 个人资料和监控错误状态补充

Phoenix `0c22693` 区分个人资料的首次读取失败和已有资料刷新失败。首次失败时隐藏资料和密码表单，保留刷新入口；已有资料刷新失败时保留旧表单和错误提示。数据库读取异常也进入可重试状态。

Phoenix `a30f4c5` 将监控首次读取错误状态从 LiveView 传入页面组件，并增加页面级测试，确认错误和重试入口可见。完整 Phoenix 集成测试 `484 passed`；个人资料定向测试 `16 passed`，监控页面定向测试 `14 passed`，严格编译、源码行数、格式和差异检查通过。

监控异步读取试验尚未提交。集成测试发现取消正在使用 SQL 测试连接的任务会影响同一会话的后续操作，该试验已撤回。监控读取仍同步执行，等待期间的 loading 展示仍需完成。真实浏览器窗口和后端切换窗口验收仍未完成。

### 2026-11-17 登录样式、页面只读验收和后续主线

本轮基线提交：admin-web `a489ba0` 更新通用管理标题；Phoenix `095a830` 对齐 LiveView 登录样式，`f807d81` 补齐角色成员返回的用户 ID，`99980fe` 在用户导入后展示失败明细。Phoenix 当前基线为 `99980fe`。

Phoenix 全量集成测试 `486 passed`；严格编译、格式、源码行数和差异检查通过。对应检查为 `mix compile --warnings-as-errors`、`mix format --check-formatted`、`mix check.source_lines` 和 `git diff --check`。

Chrome 真实窗口回退验收已在 `320`、`390`、`768` 和 `1200` 宽度对照 admin-web 与 Phoenix LiveView 登录页面。同一份 admin-web 连接 Phoenix 后，对 13 个主要页面完成只读检查。Codex 内置浏览器本轮无法交互，因此 Chrome 结果记录为回退证据。该结果不覆盖 Native 后端切换，也不覆盖页面写操作验收。

下一轮按以下顺序推进：

1. 核对 Native 与 Phoenix 的角色 HTTP 筛选参数、筛选结果和分页行为；核对多角色数据范围合并结果。完成相同请求和数据条件下的接口及测试对照后，再记录是否一致。
2. 在同一份 admin-web 构建中切换到 Native 后端，按页面矩阵执行写操作、错误反馈和结果刷新验收；当前 Phoenix 的 13 页只读检查不能替代该项。
3. 将监控读取改为能在读取期间渲染 loading 的处理，并验证失败、取消和重试边界；当前读取仍同步执行。
4. 继续补齐未完成页面的编辑、批量写入、详情返回和读取失败矩阵，并保留 OIDC、公钥硬件 Passkey、CSRF/Cookie、多节点恢复、生产代理链和正式发布验收为独立未完成项。

角色 HTTP 筛选和多角色数据范围差异仍在核查；Native 后端切换与完整写操作矩阵仍未完成。本轮不宣称 Native/Phoenix 全面一致。

### 2026-11-17 多角色资源范围修复与待对齐接口

Phoenix `02eee98` 修复多角色主体的资源范围入口判断。`Permission.active_data_scopes/1` 返回全部启用角色的数据范围；`ResourceScope` 按角色范围并集合并判断资源访问，避免只使用首选角色范围。新增真实 HTTP 集成覆盖：一个角色为 `DEPARTMENT`、另一个启用角色为 `TENANT` 或 `ALL` 时允许读取角色成员；只有 `DEPARTMENT`/`SELF` 或带有已停用的 `ALL` 角色时拒绝读取，返回 `403 data_scope_denied`。

Phoenix 全量集成测试为 `488 passed`。该结果验证 Phoenix 内的多角色入口规则和 HTTP 允许/拒绝结果，不代表 Native/Phoenix 跨后端范围行为已完全一致。

Native 与 Phoenix 的角色成员查询仍待对齐：Phoenix 支持 `username` 和 `phoneNumber` 筛选，使用大小写不敏感的包含匹配；Native 目前只接收 `allocated`，不应用这两个筛选参数。两端返回的用户 ID 数组排序方向也不同，Phoenix 按 UUID 降序，Native 按 ID 升序。下一步核对筛选参数、空值语义和数组顺序，并补齐两端 HTTP/ORM 回归后再更新替换结论。

### 2026-11-17 Native 隔离环境只读窗口验收

在隔离 MySQL `8.4.13` 数据库上执行 Native 迁移 `V1`–`V58` 后，使用 Vite 代理连接 admin-web，并通过 Chrome 真实窗口以临时凭据登录成功。验收覆盖 14 个路径，其中 `monitor` 和 `dashboard` 指向同一视图，因此共检查 13 个独立视图。检查期间没有出现页面 alert；捕获到的 15 个 API 响应均为 HTTP `200`。该轮只读，不包含页面写操作。

本轮没有覆盖完整写操作矩阵、生产环境或新库初始账号开箱流程。审查发现：在只执行 Native `V1`–`V58` 的新库上，README 中的首次登录步骤无法登录，且强制改密标记丢失。Native `V59` 修复正在进行，尚未完成验收；在修复通过新库迁移、README 登录和强制改密状态检查前，不将首次启动流程标记为通过。

临时登录凭据不写入计划或验收记录。后续仍需完成 Native 写操作和发布环境验收，并核实 `V59` 的全新数据库初始化结果。

### 2026-11-17 Native 初始化修复和角色筛选对齐进展

Native `2c4ff2d` 增加 `V59` 管理员初始化修复，用于处理 `V46` 新库迁移导致 README 首次登录失败及强制改密标记丢失的问题。隔离 MySQL/HTTP 定向检查 2 项通过，`quarkusBuild` 通过。全新数据库实际执行 `V1`–`V59` 后，首次登录返回 428；通过改密接口更新密码后，真实 Chrome 窗口使用新密码登录成功。验收同时发现 admin-web 尚无首次改密表单，页面只显示通用提示；因此页面流程仍未闭环。

角色成员筛选已完成初步对齐：Phoenix `dcd206b` 修复 username 和 phoneNumber 的空白输入处理；Native `c937cf6` 增加不区分大小写的包含筛选、首尾空白处理、多个条件同时生效及完整 ID 数组，并将数组顺序改为 UUID 降序。Native 角色 HTTP 定向测试 `5 passed`，角色仓库定向测试 `3 passed`。

Unicode 边界仍有限制：MySQL 排序规则可能忽略重音，和 PostgreSQL `ILIKE` 的结果可能不同。目前只确认了两端的筛选结构、空白处理和排序约定，不宣称所有 Unicode 字符匹配完全一致。Native `c937cf6` 全量测试通过，共 92 个套件、241 项测试，失败和跳过均为 0；`quarkusBuild` 通过。

### 2026-11-17 首次改密页面闭环验收

Native `36007f4` 拒绝把原密码再次设为新密码。Phoenix `888d10f` 强制账号先完成初始改密，并在事务内更新密码和清除标记；`2e7c11f` 修复过期时间比较。Phoenix `0c8a7e7` 增加 LiveView 首次改密页面。admin-web `1017f2f` 增加相同流程的登录页面。

Chrome 真实窗口回退验收覆盖两种后端。admin-web 连接全新 Native `V1`–`V59` 数据库后，登录按预期返回 `428 precondition_required`；页面完成确认值检查、旧密码错误反馈、改密和新密码登录。视口 `320×568` 与 `1200×893` 均没有页面溢出。admin-web 连接隔离 Phoenix 后，也完成首次改密和新密码登录。Phoenix LiveView 同样完成改密；确认不一致后，页面保留浏览器 DOM 输入值，且不将密码写入 socket assigns。

admin-web 全量测试为 `27 files / 167 passed`，类型检查和生产构建通过。Phoenix 全量集成测试 `492 passed`，严格编译、格式、源码行数和差异检查通过。

仍需处理密码策略对齐和 Unicode 筛选差异。其他页面的写操作矩阵、生产环境及正式发布验收仍未完成。首次改密闭环的 Chrome 验收使用回退浏览器证据；Codex 内置浏览器恢复交互后，应优先用其复验。

### 2026-11-17 角色删除保护和后续检查

Phoenix `bdfc7de` 增加角色批量删除确认框。Codex 内置浏览器验证了确认框打开、取消、窄屏布局和未完成二次认证时的提示。Phoenix `a708353` 修复次要角色成员未阻止删除；Native `8efe396` 增加成员和管理员角色保护。两端真实数据库测试覆盖有成员角色和混合批次回滚。Phoenix 全量测试 524 项通过，Native 全量测试 251 项通过。

角色删除原先将成员冲突和管理员角色保护都返回 `resource_conflict`。Native `d574c48` 和 Phoenix `0d48983` 分别使用 `role_has_members` 与 `role_protected`，保持 HTTP 422。admin-web `32db064` 增加两种错误提示和诊断信息。三端错误码目录检查为 23 个共享服务端代码；其他通用错误仍需要逐项拆分为可唯一定位的业务错误码。

代码检查曾确认：REST 请求需要二次认证时，两个后端的认证创建与核验接口均要求 `mfa:manage`，因此只有业务权限的 AAL1 用户无法完成 step-up。2026-11-18 Phoenix 将 step-up 路由改为只要求有效 Bearer 会话；enrollment、恢复码轮换和 MFA 策略变更继续要求 `mfa:manage`。真实 HTTP 和 PostgreSQL 定向测试 5 项通过。Native 要求最近 10 分钟内完成二次认证；Phoenix 检查令牌的 AAL2 状态和有效期，但未单独检查最近认证时间。两端的最近二次认证时间检查差异仍需单独处理。

后续应继续完成：角色删除经真实二次认证后的浏览器写操作；任务最近执行状态和时间的跨后端持久化差异；Native 与 Phoenix 的最近二次认证时间检查差异；角色成员服务端分页；其余页面逐项写操作、错误反馈与生产环境验收。以上项目不能用本次定向测试替代。

### 2026-11-18 列表布局和二次认证进展

admin-web `e04d1a2` 将列表操作放入对应卡片，并修复岗位表格窄屏滚动。Phoenix LiveView 已按同一顺序调整列表操作、图标和卡片间距。Codex 内置浏览器在独立 PostgreSQL 数据库上检查了用户、角色、岗位和字典页面；用户查询及新增弹窗打开、关闭正常。320、375 和 1280 宽度的相关检查没有发现整页横向溢出；未在本次执行真实新增或删除。

Phoenix `097d8ef` 让 TOTP、恢复码和 Passkey 令牌记录实际认证方式。Native `69f4556` 允许已登记 MFA 的有效人类会话完成自身 step-up，并对同一会话的认证请求增加限速和过期清理。Native 真实 MySQL 全量测试为 254 项通过；V60 迁移重跑通过。

Phoenix 本轮已完成同一用户/会话每 60 秒最多签发 10 个 `STEP_UP` 请求。服务端在现有用户事务锁内读取 PostgreSQL 持久化请求计数，再创建请求；达到上限时继续返回 HTTP 429 和 `rate_limited`。已消费或已过期、但仍在 60 秒计数窗口内的请求继续占用额度。新增清理任务每分钟最多处理 500 条过期请求，使用 `SKIP LOCKED` 让多个 Phoenix 实例分批领取；清理会保留窗口内的 `STEP_UP` 记录。新增 migration `20261118130000_add_mfa_challenge_rate_limit_indexes` 只增加计数与过期查询索引，没有修改历史 migration。

真实 PostgreSQL 18.6 定向集成测试为 `8 passed`，覆盖 10 次成功、第 11 次 HTTP 429、同用户新会话的独立额度、计数窗口到期、过期且已消费请求仍计数，以及 batch size 为 1 时的清理和保留条件。新 migration 在测试库状态为 `up`；全量集成测试、严格编译、格式、源码行数和差异检查通过。该结果没有覆盖两个独立 Phoenix 节点同时请求的运行测试。

最近二次认证时间、Passkey 是否满足敏感写操作、真实硬件 Passkey 认证、双节点限速和清理验收、跨后端完整写操作与生产环境验收仍未完成。列表布局的局部浏览器检查不能替代全部页面和交互的验收。
### 2026-11-18 个人资料字段兼容

Phoenix 个人资料更新接口支持 admin-web 和 Native 使用的 `displayName` 字段，并保留已有字段的兼容行为。真实数据库 HTTP 测试覆盖更新响应、数据库记录和再次读取；Codex 内置浏览器验证 admin-web 修改、保存和刷新后的展示名一致。admin-web 同时在刷新时保留未保存的表单内容。

随后已对齐缺失或空白 `displayName`：Phoenix 原先接受该输入，现在与 Native 一样返回 422 和 `validation_failed`；既有昵称别名继续受支持。LiveView 在资料表单显示错误并保留输入。Codex 内置浏览器验证空白拒绝和有效值保存；隔离 PostgreSQL 全量集成测试 570 项通过。其他既有错误的 HTTP 状态保持不变。

### 2026-11-18 LiveView API Key 到期时间

LiveView 在浏览器中将本地日期时间转换为 UTC，选择或筛选权限后保留到期时间。定向集成测试覆盖权限选择后提交；Codex 内置浏览器和隔离数据库验证本地时间正确保存为 UTC。超过现有 90 天期限时，签发弹窗显示具体限制和业务错误码；HTTP 状态码和响应保持原有行为。

### 2026-11-18 Native 用户导入状态

Native `3dd12da` 修复 Excel 导入忽略启用状态的问题。在本地 MySQL 8.4 的隔离数据库上，真实 HTTP 测试验证禁用用户无法登录，未填写状态的用户默认启用并可以登录，导入同时报告逐行失败。Codex 内置浏览器使用 admin-web 上传两份表格，完成 MFA 二次验证，确认导入结果和列表中的启用、停用状态。

### 2026-11-18 路由与错误码集合复核

当前静态检查通过：admin-web 使用 82 条 API 路由，Native 与 Phoenix 各有 111 条 `/api/v1` 路由，JWK 路由集合一致；三端共有 23 个服务端错误码，admin-web 另有 4 个客户端本地错误码。路由脚本的定向测试通过。这些结果只核对集合，不证明响应字段、错误条件和数据库效果一致。`validation_failed` 等通用代码仍覆盖多种不同错误，尚未满足每种错误都可通过唯一错误码定位的要求。

### 2026-11-18 任务执行记录和页面删除

Native `953d164` 将任务日志和最近执行状态放在同一事务，并按完成时间保留较新结果。V62 将最近运行时间升级到微秒精度；隔离 MySQL 8.4 测试覆盖日志写入失败回滚、同秒结果排序和迁移重跑。admin-web `116bc87` 在删除当前查看的任务后清除日志详情和地址栏选择；Codex 内置浏览器连接 Native，验证删除后的列表和详情状态。Native 全量测试 262 项通过，生产构建通过。并发结果测试使用倒序写入真实仓储，没有覆盖两个独立 HTTP 请求的并发调度。

### 2026-11-18 API Key 错误原因和到期时间

三端将签发时的名称错误、日期格式错误和到期范围错误拆为 `api_key_name_invalid`、`api_key_expiry_invalid`、`api_key_expiry_out_of_range`，保持现有 HTTP 422。跨项目目录检查为 26 个共享服务端代码和 4 个前端本地代码。Codex 内置浏览器分别验证 Phoenix LiveView 和 admin-web 的名称及期限错误；admin-web 在选择权限后保留日期，有效本地时间写入数据库时转换为对应 UTC 时间。其余通用错误码仍需逐项拆分。

API Key 名称上限现按数据库使用的 Unicode 码点数计算。Native 原先按 UTF-16 单元计数，Phoenix 原先按字素簇计数；两端真实数据库 HTTP 测试覆盖表情和组合字符，验证 128 个码点可保存、129 个码点返回 `api_key_name_invalid`。两端对部分 Unicode 空白字符的处理仍需单独核对。

### 2026-11-18 资料草稿和筛选深链接

Phoenix `3fbb618` 在刷新资料时保留未保存草稿，并与 admin-web 一样提示用户；Codex 内置浏览器验证两端刷新行为以及 LiveView 保存后的重新读取。admin-web `3e8f28d` 在登录后安全返回原站内页面，`72b36fe` 将字典类型筛选条件写入 URL。连接隔离 Native 的内置浏览器测试覆盖查询、刷新、活动会话确认、重新登录和筛选恢复；返回地址校验拒绝外部跳转。admin-web 全量测试和生产构建通过。

### 2026-11-18 用户分页和公告类型

admin-web `42abae8` 在用户列表最后一页失效时返回有效页，并保留筛选条件；读取失败不会改写页码。Codex 内置浏览器连接隔离 Native，验证删除第二页唯一用户后回到第 1/1 页。admin-web 全量测试 209 项通过，生产构建通过。

Phoenix 公告类型改为 Native 支持的自由字符串。迁移将历史数字类型 1/2 转为原接口返回的 `notification`/`announcement`，并验证重跑和部分执行恢复。真实数据库测试覆盖创建、更新、空值、筛选及历史值；内置浏览器验证自定义类型新增、编辑、筛选和 32 个表情字符的保存与回读。全量 integration 测试在最后一项输入框调整前为 577 项通过；调整后的定向测试 2 项通过。

该边界已在后续迭代完成对齐：Native 和 Phoenix 对超过 32 个 Unicode 码点的公告类型都返回 HTTP 422 和 `notice_type_invalid`。旧的 HTTP 503 差异不再作为当前验收约定。

### 2026-11-18 用户末页与菜单绑定恢复

Phoenix `e5e0d3b` 在删除用户后重新读取有效页，并在回退时保留用户名和展示名筛选、更新地址栏。隔离 PostgreSQL 定向集成测试 1 项通过；Codex 内置浏览器验证筛选出 21 个测试用户、删除第二页唯一用户后显示剩余 20 人，地址栏保留筛选并移除第二页参数。

admin-web `fde55bd` 在菜单保存成功、角色绑定失败时保留表单与角色选择，并刷新已保存的菜单；两步提交期间禁止重复提交和关闭。全量测试 211 项、类型检查和生产构建通过。Codex 内置浏览器连接隔离 MySQL 的 Native，通过本地代理仅对首次角色绑定返回 503；页面保留两个已选角色，重试成功后再次打开表单确认两个绑定均已保存。测试菜单、专用数据库和测试服务已清理。

### 2026-11-18 角色权限与任务读取恢复

admin-web `52218e8` 在权限目录未成功读取时禁止保存角色；角色本体保存后权限保存失败时，刷新角色列表并保留权限选择供重试。`5ff6d49` 在任务启停和手动执行之间切换时清除上一操作的错误。前端全量测试 214 项、类型检查和生产构建通过。Codex 内置浏览器连接隔离 Native，通过本地代理分别注入一次权限保存、任务执行和状态更新失败；验证角色权限重试并回读，以及两种任务操作失败后另一操作成功时旧错误消失。

Phoenix `1f727b1` 在切换任务详情读取失败时清除旧任务日志，显示错误和重试入口；刷新或翻页失败时保留日志并提示数据来自上次成功读取。隔离 PostgreSQL 的定向集成测试 4 项通过。Codex 内置浏览器验证切换失败、任务恢复后重试，以及日志读取失败和恢复。测试服务、测试库和临时数据已清理。

本轮只读数据库比较确认，当前 Native MySQL 的排序规则让 `Jose` 匹配 `José`，Phoenix PostgreSQL 的 `ILIKE` 不匹配。该结果尚未通过两端真实 HTTP 和页面查询验证，也未统一重音、Unicode 归一化及通配符语义；不能将用户筛选判定为完全兼容。

后续在专用 PostgreSQL 18.6 数据库实测 ICU `und-u-ks-level1` 非确定性排序规则，并与 MySQL 8.4.13 的 `utf8mb4_0900_ai_ci` 比较。样本中的大小写、重音、NFC/NFD、全角字符及 `%`、`_` 和反斜线转义结果一致；但 ICU 会让 `STRASSE` 匹配 `Straße`、`AEgir` 匹配 `Ægir`、`OEuvre` 匹配 `Œuvre`，MySQL `LIKE` 在这三项中不匹配。因此不能直接采用该排序规则并宣称两端行为一致。测试库已删除；以上是数据库表达式比较，不是 HTTP 或完整 Unicode 验收。

### 2026-11-18 资料校验和公告刷新恢复

Native `d7b441d`、Phoenix `c23cde9` 和 admin-web `466a26e` 为个人资料展示名缺失或空白增加 `profile_display_name_required`，保留原 HTTP 422。隔离 MySQL 真实 HTTP 测试覆盖字段缺失、`null`、空白和原资料不变；Native 定向测试共 4 项通过。隔离 PostgreSQL 接口、目录和 LiveView 定向测试 30 项通过；内置浏览器确认 LiveView 显示新错误码。三端目录静态检查为 27 个服务端代码和 4 个前端本地代码；其他通用错误仍需继续拆分。

admin-web `4b5bcd9` 在资料或密码保存期间只禁用对应表单的输入，避免成功响应覆盖用户等待期间输入的内容。前端全量测试 217 项、类型检查和生产构建通过。内置浏览器连接隔离 Phoenix，使用本地代理延迟资料保存，确认资料输入暂时禁用、密码输入仍可用，保存成功后恢复编辑；密码保存期间的禁用行为由组件测试覆盖。

Phoenix `d78d712` 在公告写入成功但列表刷新失败时关闭已完成的表单，保留旧列表和刷新入口，避免重复创建。隔离 PostgreSQL 定向测试 6 项通过；内置浏览器通过隔离数据库中的一次性故障验证写入成功、旧列表保留及恢复刷新后新公告只有一条。故障触发器、测试库和服务已清理。

### 2026-11-18 列表分页选择和岗位写入刷新

admin-web `5a17904` 在公告和任务列表切换页码后清除批量选择，避免删除不在当前页显示的记录。前端全量测试 30 个文件、219 项通过，类型检查和生产构建通过。Codex 内置浏览器连接隔离 Native 和 MySQL 8.4.13，分别验证选中公告、任务后翻页，删除按钮恢复为零项并禁用。

Phoenix `6160d96` 修复公告分页按钮未分发事件的问题；公告和任务在目标页读取成功后清除批量选择，读取失败时保留原页和选择。隔离 PostgreSQL 18.6 定向集成测试 11 项和 Operations 单元测试 2 项通过；公告成功及失败测试通过页面渲染的分页按钮触发。Codex 内置浏览器验证两个列表的选中和成功翻页。读取失败由真实数据库集成测试覆盖，本次未通过浏览器注入读取故障。

Phoenix `9eba376` 在岗位新增、编辑、状态变更和删除后按当前筛选重新读取第一页。写入成功但读取失败时，保留原列表和页码，关闭已提交表单，并提示刷新失败。隔离 PostgreSQL 18.6 定向测试 23 项通过、1 项排除，覆盖四种写操作及数据库读取失败。Codex 内置浏览器验证筛选后新增不匹配岗位时原筛选和数量保持正确，并按新编码回读新增岗位。格式、源码行数与差异检查通过。

上述验证限于列出的功能和测试环境，不能替代其他页面的完整操作矩阵、跨后端 Unicode 查询一致性或正式生产验收。

### 2026-11-18 密钥范围、头像地址和任务日志

Native `f82b200` 在服务层同时检查 API Key 所属主体的权限和该密钥批准的范围。真实 MySQL 8.4.13 测试先复现未批准的角色创建可执行，修复后检查返回 403 `permission_denied` 且没有写入角色；Native 全量测试 266 项及生产构建通过。

Native `887eb70`、Phoenix `e32d381` 和 admin-web `6a83d77` 为单独更新头像时缺失或空白地址增加业务错误码 `profile_avatar_required`。Native 对这些请求原有的 HTTP 422 保持不变；Phoenix 对缺失地址保持 422，也不再允许空字符串覆盖已有头像。两个隔离数据库的接口测试检查了拒绝后头像不变；Phoenix 的显式 `null` 仍没有匹配的服务处理分支，本次未改其既有错误状态，不能将该输入判定为后端行为一致。空白字符的跨语言范围和其他头像地址校验差异也尚未完整核对。三端静态目录检查为 28 个服务端代码及 4 个前端本地代码，其他通用错误仍需拆分。

admin-web `1b51cb9` 在任务日志深链接的页码超过总页数时回到最后一页，读取失败时保留地址。Codex 内置浏览器连接隔离 Native，验证第 3 页回到第 2/2 页、地址更新并显示最后 5 条日志。admin-web 全量测试 221 项、类型检查和生产构建通过。浏览器测试导入时 MySQL 客户端使用了 latin1，导致测试数据中文乱码；该结果可验证分页，不作为中文显示验收。

Phoenix `daea2da` 允许菜单权限标识留空，并支持清空已有权限。菜单保存成功但角色绑定失败时，表单保留已创建菜单的编号和角色选择，用户可以修正后更新同一菜单；错误提示和错误码显示在弹窗内。隔离 PostgreSQL 18 的两个定向 LiveView 测试通过，现有编辑测试 12 项通过、1 项排除。Codex 内置浏览器验证了留空新增、清空已有权限，以及角色停用导致绑定失败、恢复后重试；数据库确认重试只产生一条菜单并绑定指定角色。当前角色不可用仍使用通用 `resource_not_found`，尚未满足所有业务错误均有唯一错误码的目标。

### 2026-11-22 公告边界与 MFA 会话收口

Native `46b66e5`、Phoenix `ed4f5d7` 和 admin-web `a97056f` 已将公告类型超过 32 个 Unicode 码点的处理统一为 HTTP 422 和 `notice_type_invalid`。Native 创建/更新入口在数据库写入前校验，Phoenix changeset 使用相同码点规则，admin-web 已登记目录和用户提示。Native 错误码、响应结构、编译、构建检查通过；真实 MySQL HTTP 测试因本机 Docker/MySQL 未启动未执行。Phoenix 格式、严格编译和源码行数检查通过；真实 PostgreSQL HTTP 测试因本机数据库未启动未执行。admin-web 相关测试 23 项、类型检查和生产构建通过。

Phoenix `223a9c3` 已在 MFA step-up 最终行锁替换 access token 时重新检查 refresh 和 idle 到期时间，并增加两种到期回归。静态验证通过，PostgreSQL 集成回归因本机数据库未启动未执行。下一步继续补齐其他页面的逐页写入矩阵、真实数据库验收和生产环境安全边界证据。

Phoenix `c10adfd` 已将个人资料不存在和在线会话不存在的 HTTP 404 错误码统一为 `resource_not_found`，与 Native 和 admin-web 的替换约定一致。新增两个控制器回归测试；格式、严格编译和源码行数检查通过。PostgreSQL 未启动，因此真实 HTTP 集成测试仍待补跑。

Phoenix `56f5e7f` 已将缺失文件下载的 HTTP 404 错误码统一为 `resource_not_found`，与 Native 的文件资源接口一致；接口契约矩阵已增加已认证缺失文件回归。静态检查通过，PostgreSQL 集成测试仍待数据库启动后补跑。

Phoenix `28a7eeb` 已将字典项创建时不存在或停用的字典类型统一为 HTTP 404 `resource_not_found`，与 Native 后端可替换约定一致；管理接口回归已覆盖缺失类型。静态检查通过，PostgreSQL 集成测试仍待数据库启动后补跑。

Phoenix `7063f57` 已将 LiveView 任务执行的权限错误对齐 admin-web：权限不足返回 `permission_denied`，数据范围不足返回 `data_scope_denied`，不再误报为任务不存在。事件回归和无数据库运行验证通过；LiveView 测试套件仍待 PostgreSQL 启动后补跑。

Phoenix `656de7c` 已将任务编辑读取的权限和数据范围错误同步对齐；编辑与执行入口均保留准确错误码。四条事件分支通过无数据库运行验证，PostgreSQL 集成测试仍待补跑。

2026-11-22 文档校正：角色成员当前实现已支持 `username`、`phoneNumber` 筛选、`include=identity`、`page/size` 分页和旧数组兼容；Native 与 Phoenix 均按 UUID 降序返回。此前关于成员分页和筛选未完成的历史记录不再代表当前代码状态。

Phoenix `c39f3f2` 已将头像更新的 `null` 和非字符串输入统一为 `422/profile_avatar_required`，与 Native 一致，避免函数子句错误。回归覆盖缺失、空值、数字和空白输入；PostgreSQL 集成测试仍待数据库启动后补跑。

Phoenix `12f9696` 已将 LiveView 公告类型超长校验映射为 `notice_type_invalid`，与 HTTP 控制器、Native 和 admin-web 的错误目录一致；普通表单校验继续使用 `validation_failed`。无数据库反馈验证通过，LiveView 测试仍待 PostgreSQL 启动后补跑。

2026-11-22 状态校正：Native 和 Phoenix 当前都检查最近 600 秒内的 MFA step-up；Phoenix `223a9c3` 还补充了最终 token 替换时的 refresh/idle 到期检查。历史章节中的“最近认证时间差异”不再代表当前实现。

### 2026-11-22 API Key 授权范围失效状态对齐

- Native `ec75cb3` 增加真实 HTTP 回归：有效 API Key 的全部 approved scopes 被当前角色撤销后，业务接口仍返回 HTTP 403 和 `permission_denied`；撤销前请求返回 200。Native 原有认证失败条件不变，非法、过期或已撤销的 API Key 仍返回 HTTP 401 和 `invalid_credential`。
- Phoenix `842cd4a` 将有效 API Key 与当前用户权限的空交集映射为 `permission_denied`，API Key 插件返回 HTTP 403；用户、服务主体、密钥状态无效时仍返回 HTTP 401 和 `invalid_credential`。直接领域测试和 HTTP 合约测试已同步更新。
- Native 编译和测试类检查、Phoenix 格式、严格编译、源码行数和差异检查通过。Native HTTP 定向测试因本机 Docker/MySQL 不可用未完成；Phoenix HTTP/集成测试因本机 PostgreSQL `localhost:5432` 不可用未完成。启动数据库后必须补跑两端真实 HTTP 回归，再把结果纳入 1.0 发布证据。

### 2026-11-22 API Key 范围失效回归收口

- Phoenix `b2b3436` 修复有效 API Key 在权限交集为空时的后处理分支。`permission_denied` 不再被异常包装为 `authorization_unavailable`，也不会增加错误凭据限流计数。Phoenix API Key 领域与 HTTP 定向集成测试 `21 passed`。
- Native `ec75cb3` 的 `ApiKeyScopeRotationHttpTest` 在独立 MySQL 8.4 容器中 `3 passed`，覆盖全部 approved scopes 被撤销后的 403、旧密钥范围不扩张和轮换交集为空时不创建替代密钥。
- Phoenix 完整集成回归 `699 passed`。修正跨项目错误目录、任务编辑权限前提和用户刷新失败测试的数据库故障注入方式，提交为 `f839885`。Phoenix 格式、严格编译、源码行数和差异检查继续通过。

### 2026-11-22 公告发布参数错误码对齐

- Native `fc9ef59`、Phoenix `b34e870` 和 admin-web `9957023` 将公告发布接口缺失或非布尔 `published` 参数统一为 HTTP 422、`notice_published_invalid`。合法布尔值的发布和取消发布行为保持不变。
- Native 将发布请求字段按 JSON 节点校验，补充 3 项 HTTP、错误目录和跨项目契约测试；Phoenix 增加控制器专用映射和管理接口回归，相关定向测试 13 项通过；admin-web 增加错误目录、用户提示和公告页面诊断测试 30 项通过，类型检查通过。
- 三端业务错误码目录和 HTTP 路由检查待本轮最终回归后确认，Native/Phoenix/admin-web 的真实页面发布按钮继续发送布尔值。

### 2026-11-22 公告批量删除参数错误码对齐

- Native `fac95f7`、Phoenix `b4ba5db` 和 admin-web `9871282` 将公告批量删除的 `notice_ids` 缺失、空白或包含非法 UUID 统一为 HTTP 422、`notice_ids_invalid`。旧参数名和格式错误也进入同一专用代码，合法 UUID 列表和重复 UUID 的删除语义保持不变。
- Native OwnerBatchResource HTTP、错误目录和跨项目契约测试通过；Phoenix 管理接口定向回归 `14 passed`；admin-web 公告删除错误诊断测试 `32 passed`，类型检查通过。三端目录检查已扩展到 46 个共享服务端错误码。

### 2026-11-22 API Key 过期筛选回归校正

- Native 和 Phoenix 当前 `status=active` 都排除已过期密钥，轮换已过期密钥返回 `409/api_key_expired`，轮换前重新计算权限交集。此前文档中关于后端仍可能返回过期 active 密钥的记录属于历史审查时点。
- admin-web `d398187` 修复开发环境 mock fallback 的 active 筛选，使其同时检查 `revokedAt` 和 `expiresAt`。新增过期模拟密钥和客户端回归，客户端定向测试 `52 passed`，类型检查通过。
- 最新三端回归结果为 Phoenix `699 passed`，Native `./gradlew test quarkusBuild` 成功，admin-web `362 passed`、类型检查和生产构建通过。

### 2026-11-22 1.0 发布 readiness 审查

结论：当前版本 **NO-GO，暂缓发布 1.0**。功能开发和本地自动化回归属于条件通过，发布候选和生产验收证据尚未形成。

- 当前版本仍为 Phoenix `0.3.0`、Native `0.1.0-SNAPSHOT`、admin-web `0.1.0`。三个仓库没有统一的 `v1.0.0` 候选提交、标签、版本清单和校验信息。Native `b061e72` 与 admin-web `cf0e12b` 已增加 Release 资产工作流，但尚未执行真实 release tag，镜像或前端资产、校验和、缓存、回滚和后端切换仍待验证。
- 当前代码基线的自动化证据为 Phoenix `699 passed`，Native `./gradlew test quarkusBuild` 成功，admin-web `38 files / 363 passed`、类型检查和生产构建通过。静态契约为 46 个共享业务错误码、Native/Phoenix 各 112 条 `/api/v1` 路由和一致的 JWK 路由集合。这些结果不能替代候选版本的真实切换验收。
- 逐页面新增、编辑、删除、筛选、分页、加载失败、重试、批量写入和详情返回矩阵仍未完整关闭。Phoenix LiveView 与 admin-web 的 1:1 页面基准仍缺少逐页证明。当前没有最新候选版本的 Codex 内置浏览器可视窗口证据，历史 Chrome 或无头证据不能代替该检查。
- 公网 OIDC、真实浏览器和硬件 Passkey、浏览器 CSRF/Cookie、生产 TLS/代理链、多节点恢复、正式备份恢复、生产数据升级和发布窗口演练仍未完成。当前 Native 任务锁也只能证明单节点行为。

发布前的 P0 项目是统一三端 `1.0.0` 版本和候选提交，建立 admin-web 正式产物，冻结接口、迁移和错误码目录，使用同一候选分别连接 Native 与 Phoenix 完成真实数据库和可视窗口验收，并执行正式镜像、备份恢复和回滚检查。若 1.0 明确限制为单节点、无公网 IdP、无硬件 Passkey 的支持范围，可以移除对应外部范围，但必须在发布说明和运行手册中明确记录。未完成 P0 前不创建 `v1.0.0` 标签或 Release。

admin-web `cf0e12b` 已增加 `vX.Y.Z` 标签触发的正式发布工作流，`36b8f3a` 新增 CHANGELOG 基线。工作流会运行全量测试、类型检查和生产构建，生成 `dist` 压缩包与 SHA-256 校验和并创建 GitHub Release。当前尚未运行真实 release tag，因此产物下载、Release 资产和后端切换验收仍属于待验证证据。

Native `b061e72`、`f76355d` 已将发布工作流扩展为 GitHub Release 资产流程。正式标签会在 GHCR 镜像、SBOM、provenance、Cosign 和 smoke 之外生成 JVM fast-jar 压缩包与 SHA-256 校验和，并创建 Release notes。Native 同步新增 CHANGELOG 基线。当前尚未运行真实 release tag，镜像 digest、Release 资产和候选后端切换仍待验证。

Native GitHub Actions 运行 `44985272194` 已通过 `build-and-test` 和 `native-image` 两个作业。该运行验证了完整 Gradle 测试、JVM 构建和 Native 容器镜像构建。该结果仍属于 main 分支验证，不代表 `v1.0.0` 候选或 Release 资产已经发布。

Phoenix `869c94a` 已将 release-image 工作流扩展为 GitHub Release 记录流程。正式标签会在 GHCR 镜像签名和 release smoke 成功后生成双语 Release notes，记录镜像标签和 digest，并创建 GitHub Release。当前尚未运行真实 release tag，镜像 digest、Release 记录和候选后端切换仍待验证。

Phoenix GitHub Actions 运行 `44986338608`、`44987248724`、`44990665388` 和最新运行 `44991345534` 均通过格式、严格编译、单元/数据库测试、覆盖率基线和 LiveView integration 测试。最新运行同时验证了质量工作流的超时和同分支互斥配置。

本轮完成未创建标签的本地资产演练：admin-web 生产包 SHA-256 为 `ff2e33c44fad7dab3e9aa5880d50b3b08ee59dbe896e0d76ed3a30ded042614b`，Native JVM fast-jar 包 SHA-256 为 `641bb00e82c5eb19ea70ad34400544ba31e74353dee2fe53958d45294d2bd533`。该演练只证明本地产物和校验和可生成，不证明 GitHub Release、GHCR 镜像或真实候选切换已通过。

### 2026-11-22 菜单停用角色绑定审查校正

Native、Phoenix LiveView 和 admin-web 当前都支持读取已有停用角色绑定、保留或明确移除已有绑定、只新增启用角色，并在绑定失败时保留菜单资料和角色草稿后重试。Native HTTP、Phoenix 控制器与 LiveView、admin-web 菜单测试均覆盖该矩阵。旧记录中“完整后端修复仍未完成”的描述属于历史审查时点，当前不再作为发布缺口。菜单无效角色和权限标识仍使用通用校验错误码，属于独立错误码切片。

### 2026-11-22 admin-web 用户权限组合验收校正

- admin-web `0b5ebf9` 已处理用户新增、编辑、删除、导入导出和角色分配的细分权限。没有 `role:read` 与 `role:assign` 时，新用户保存不发送角色绑定，编辑用户保留已有角色。现有 `UsersPageCapabilities` 覆盖无角色权限、只有角色读取、只有角色分配和无角色数据范围四种组合。
- admin-web 最新全量测试为 `38 files / 363 passed`，类型检查和生产构建通过。此前“React 对无角色新增组合仍需对齐”的记录属于旧审查时点，当前实现已覆盖。
