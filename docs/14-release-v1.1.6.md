# Keystone Phoenix v1.1.6 发行说明

状态：已发布（PUBLISHED），2026-12-13 03:38:15 UTC（北京时间 11:38:15）。[正式 GitHub Release](https://github.com/bruceblink/keystone-phoenix/releases/tag/v1.1.6) 已创建。独立镜像摘要及证明存在性核验通过；独立 Cosign 密码学签名复验仍待完成，因此不标记为 VERIFIED。

## 发布评估

本次为兼容性安全维护 PATCH，不改变公共身份协议，不新增数据库迁移。相较 v1.1.5 的准备基线 `3bf3a2360461899b90417a5cc07ac6824305483c`，GitHub compare 显示 63 个后续提交、110 个差异文件，且基线为上一正式 Tag 的后代；包含 S0、S1.1、S1.2 和 S1.3 首个切片、依赖修复及 Neon 优化。版本准备 PR 在该基线上只更新 mix.exs 版本与文档。具体发布范围以精确 Tag 对应的最终 compare 为准。

不等待 S1.3、S1.4 或 S2 全部结束后才交付安全修复。当前尚有已知后续改进项，不能宣称系统已完成完整安全审计。采用现行稳定 Tag 发布工作流，禁止为发布放宽任何验收门禁。

## 已包含的功能与修复

### 身份、会话及角色

- S0：多角色授权快照变化后失效；刷新和浏览器恢复在锁后核验期限。
- S1.1：角色变更 intent 统一，缺省/null 保留、合法空集合清空、明确替换需要 role:assign（更新）；未知角色、非法字段不进入写入。保留 HTTP 权限错误优先级和 Native 契约。
- S1.3 首个切片：删除保护检查 sys_user.role_id 与 sys_user_role 关联并集中的系统 admin 角色，不因停用该角色解除保护；批量删除预检全部目标，混合批次拒绝时原账户、成员关系和普通用户会话保留。该切片不定义全部管理员角色撤销策略，不保证跨事务授权原子性。

### 管理读取与失败恢复

- S1.2：用户、部门、角色、岗位、菜单、配置、字典、公告、任务及日志、审计、API Key、监控通过精确权限、当前主体及资源范围读取；受限 permission:manage 不扩大范围。分页先过滤，导出使用同一领域权限和范围。
- 缓存不提供授权或详情内容。明确权限、范围、缺失授权及授权不可用时，清除受影响数据和选择；目标不存在时按具体入口清理对应目标；普通读取故障保留已有成功数据以便重试。异步任务、监控请求、API Key 到期读取检查当前会话或请求身份。
- 个人资料：固定人类认证主体的 LiveView 自读保留无管理角色用户能力，HTTP 保留 SELF 资源规则及 404 错误契约，API Key 不访问人类资料。API Key 元数据和一次性明文在明确授权失败时清除，不改变签发轮换事务。

### 依赖、性能与生产运行

- Decimal 3.2.0 → 3.2.1、HPAX 1.1.0 → 1.1.1。以 mix.lock 为准，保留 Hex 安全审计。
- 空任务成功结果最长缓存十分钟，应用启用任务触发下一次普通 tick 重读。直接 SQL 或遗漏通知存在延迟和精确秒匹配错过的风险；有严格外部写入发现要求时设置 JOB_SCHEDULER_EMPTY_INTERVAL_MS 等于 JOB_SCHEDULER_INTERVAL_MS。
- Fly 例行本地探针 60 秒，不执行 PostgreSQL 查询；完整 readiness 按需使用。过期记录清理、会话统计及连接池空闲检测降低频率，不改变授权或令牌有效期。实际生产休眠及账单降幅未独立测量。
- 当前单节点、PostgreSQL 18、ETS 本地缓存与上传卷不变。正式 GHCR 镜像与 Fly 远程构建分开验收。

## 验收证据（发布前实际记录）

- [S1.2 最终 PR #29](https://github.com/bruceblink/keystone-phoenix/pull/29)，[完整 CI 48969334387](https://github.com/bruceblink/keystone-phoenix/actions/runs/48969334387)：597 默认 + 215 集成全部通过，64.53% 覆盖率。
- [S1.2 主线 CI 49044881482](https://github.com/bruceblink/keystone-phoenix/actions/runs/49044881482) 完整测试及 Fly.io 部署通过；[文档 PR #30](https://github.com/bruceblink/keystone-phoenix/pull/30) 已正式关闭 KP-009。
- [S1.3 PR #31](https://github.com/bruceblink/keystone-phoenix/pull/31)，[CI 49045745192](https://github.com/bruceblink/keystone-phoenix/actions/runs/49045745192)：599 默认 + 216 集成全部通过，64.57% 覆盖率；已 Rebase 合并至上述准备基线。[基线主线 CI 49046922398](https://github.com/bruceblink/keystone-phoenix/actions/runs/49046922398) 以实际最终状态为准。
- [Neon 优化](13-neon-database-cost-optimization.md) PR #21、#22 与前序主线验收记录已核验。已知前序 Release v1.1.5 完整成功。
- 版本准备提交 `bf49b3fda1ebfa68b6836af5b6d6f74970b37aac` 的 [主线 CI 49048310350](https://github.com/bruceblink/keystone-phoenix/actions/runs/49048310350) 及 Fly.io 部署均成功。

## 正式发布与独立核验

- 注释 Tag `v1.1.6` 指向提交 `bf49b3fda1ebfa68b6836af5b6d6f74970b37aac`，Tag 对象 `74111ac07bf50a8cee16173f6a74486297a7309d`。
- [发布工作流 49061696746](https://github.com/bruceblink/keystone-phoenix/actions/runs/49061696746) 成功：完整测试、候选镜像构建、按摘要烟雾测试、Cosign 签名、正式镜像标签和 GitHub Release 创建均通过。
- 正式镜像 `ghcr.io/bruceblink/keystone-phoenix:1.1.6`；不可变摘要 `sha256:69447b455220359d8514317edef6472361bea1508923c91dddf61c3513ffcd76`。独立读取 GHCR 标签返回的 manifest，响应摘要和实际内容 SHA-256 均与 Release 一致。
- 已独立确认镜像索引关联 SPDX SBOM（`https://spdx.dev/Document`）和 SLSA provenance（`https://slsa.dev/provenance/v1`）层；未完成完整证明内容与签名的独立验证。Cosign 工具的官方二进制资产摘要不可用，独立密码学签名验证暂未执行；不能用工作流签名步骤替代该结果。
- 发布后的 PR #34 属于 v1.1.7 主线开发，不修改本版本 Tag、镜像或 Release。

## 升级与使用

先阅读 [部署手册](04-deployment-runbook.md)，备份数据库及资源卷，核对正式镜像签名与 digest，执行已有迁移并验证启动、登录、刷新、注销、用户范围、API Key、文件及完整 readiness。没有新的 migration 文件不等于无需备份或无需运行迁移；不要恢复旧的宽松授权规则来消除正确的拒绝反馈。回退至 v1.1.5 会恢复已知安全风险，仅作有审批的故障恢复，优先向前修复。

## 未完成与版本路线

S1.3 角色撤销及完整保护，S1.4 关联查询故障语义，S2 权限版本与撤销事务/锁序，S3 统一 Principal 与敏感策略，S4 ForgeLab 浏览器/CSRF，S5 完整管理页面矩阵，S6 性能与资源治理，S7 生产可靠性继续按 [开发计划](01-development-plan.md) 推进。真实硬件 Passkey、外部 OIDC、生产代理链、独立备份恢复和多实例验收不能由本次工作流代替。后续目标版本按 [Release 发布规范](release-policy.md) 评估。
