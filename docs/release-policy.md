# Keystone Phoenix Release 发布规范

本文件定义发行规则；[开发计划](01-development-plan.md) 定义研发阶段和完成证据。两者不得互相替代。GitHub Release、远端稳定 Tag、经测试的提交、GHCR 镜像摘要和发行验收记录共同证明发行状态。

## 版本与发布节奏

使用 Semantic Versioning 2.0.0（https://semver.org/）。PATCH 交付兼容修复、安全更新及不改变公共接口的内部优化；MINOR 交付向后兼容的公共能力新增；MAJOR 用于公共接口、身份协议或受支持部署契约的不兼容变更。不能按提交数量、阶段编号或架构重构规模机械增加版本。已发布内容不得原地修改。

主干开发、独立 PR、串行合并；每次阶段退出评估是否发行。关键安全修复在独立验收后优先交付，不等待整个阶段；无重大价值的单个提交不单独发行。保留稳定版本及明确的兼容范围，不承诺长期维护多个版本分支。必要时建立受控安全补丁分支并回合主线。

计划路线（版本号是目标，实际按照变更与紧急程度调整）：

- v1.1.6（已发布）：S0、S1.1、S1.2、S1.3 已验收删除保护首个切片，以及已合并的依赖与数据库优化。
- v1.1.7：S1.3 与 S1.4 安全收敛。
- v1.1.8：S2 会话与事务一致性。
- v1.2.0：S3 统一认证授权与 S4 ForgeLab 接入。
- v1.3.0：S5 管理页面业务闭环。
- v1.4.0：S6 性能与资源治理。
- v1.5.0：S7 生产可靠性。仅在实际多实例验收通过后启用相应配置。

## 版本来源与状态

- 应用源码版本以 mix.exs 为准；Tag 必须为 vX.Y.Z 且与源码版本和 CHANGELOG.md 的精确标题一致。镜像使用 X.Y.Z，不使用 latest。当前工作流不接受 rc/beta 标签；候选通过摘要验收。
- 最新正式发行以 [GitHub Releases](https://github.com/bruceblink/keystone-phoenix/releases/latest) 为准。README 不把候选源码版本写成已发行版本。
- PLANNED：范围和版本目标确定；PREPARED：版本准备 PR 已创建；VALIDATED：精确提交完整测试和前序主线部署通过；TAGGED：远端 Tag 已核验；PUBLISHED：原有发布工作流成功并创建 Release；VERIFIED：独立核验正式标签摘要、签名、SBOM、provenance、Release 内容和部署证据。任何未通过的强制项记录 FAILED 与原因；仅 Tag 存在不等于发行。
- 发布责任主体一次仅一名，发布冻结精确 SHA；检查并行发布者、远端分支、Tag、Release 及正在运行的工作流。仅经维护者明确授权才创建正式 Tag；不得移动历史 Tag、重复发行、覆盖已有稳定镜像为不同摘要或绕过门禁。

## 执行步骤与验收

1. 确定发布范围：对比上一成功正式版本和候选，记录全部安全、兼容性、迁移、配置和未完成项。同步 mix.exs、CHANGELOG.md、README、版本说明与部署手册；历史记录不伪装成新证据。
2. 独立准备 PR；核验精确 head、当前 main、审查及所有测试（锁定依赖安全审计、严格编译、格式、600 行限制、JS、默认覆盖率至少 60%、全部集成测试）。合并后核验源分支清理、当前主线测试与适用的 Fly.io 部署。纯文档变更按 CI 路径过滤规则复用经核验相同非文档树的证据，不声称运行过代码 CI。只有已知非部署输入的变更才允许部署跳过，且须有前序成功部署及相同运行时输入的证据。
3. 核验候选 SHA、版本、变更日志及远端不存在目标 Tag/Release。使用具备正常 Git 写权限的环境创建唯一注释 Tag，再向 origin 推送该 Tag。不得用移动分支或伪造 Release 替代。示例：git tag -a vX.Y.Z <validated-sha> -m "Keystone Phoenix X.Y.Z"；git push origin refs/tags/vX.Y.Z。实际执行必须使用经核验的具体值。
4. 现有 .github/workflows/release-image.yml 由 Tag 触发，复用完整 test 工作流，构建候选镜像并生成 SBOM/provenance，按 digest 执行 scripts/release_smoke.sh，Cosign 签名后将同一 digest 发布为稳定镜像标签，并检查标签摘要，最后创建 GitHub Release。禁止直接创建空 Release、跳过 smoke 或替换稳定摘要。
5. 发行人核对 Release 指向实际 Tag、候选/正式镜像摘要一致、签名有效且证书身份属于指定仓库发布工作流、SBOM 和 provenance 与该摘要关联。工作流生成/签名成功和独立复验是不同证据；未取得独立结果时记录待验证，不虚构通过。Release Notes 记录上一成功正式版本、完整差异、精确镜像 digest、实际日期和升级风险。发布后以仅文档提交保存实际运行 ID、提交 SHA、摘要、失败与恢复记录，不变更已发布 Tag。

## CI 范围与成本治理

以 .github/workflows/test.yml 为触发规则来源：仅面向 main 的 PR、main push 的源码、配置、资源、依赖、测试、脚本、构建部署文件与工作流/Action 路径触发完整测试；纯 Markdown 与 docs 变更、无关元数据不触发。新增运行时输入目录必须同时维护触发白名单和部署分类，禁止通过迁移文件位置逃避 CI。GitHub 路径过滤存在差异文件数量限制；大型变更、过滤不确定或维护者要求额外验证时手动触发完整测试。被路径过滤跳过的检查在某些分支保护配置下可能保持 Pending，不通过删除必需检查解决。本次不修改分支保护。

所有被触发的代码 CI 仍保留锁文件检查、安全审计、严格编译、格式与源码行数、JS、默认覆盖率门禁和完整集成测试。常规 PR/main push 在 MIX_ENV=test 下显式设置 KEYSTONE_CI_FAST_BCRYPT=1，仅 config/test.exs 采用 bcrypt log_rounds=4；本地默认、手动触发及正式 Tag 的完整测试保持依赖默认成本 12。每套默认测试包括隔离的成本 12 真实账户创建、登录、密码重置、会话撤销及非 test 配置隔离回归，不改生产或开发哈希配置。快速配置不作为生产认证性能或正式发行证据。测试命令在严格编译后使用 --no-compile；保留数据库准备、缓存及测试隔离，禁止复用不明代码树结果。正式发行继续通过全成本完整可复用测试，Tag 触发器仅匹配 vX.Y.Z；保留版本/变更日志精确校验、候选镜像 smoke、签名和供应链证明。

仅 PR 同一并发组自动取消旧运行；main/正式发行不主动取消正在执行的任务，main 仍串行验收合并。主线的部署判定比较 push 的前后完整 Git 树（包括多提交、删除与重命名）；只允许确认是已知非部署输入时跳过 Fly.io。config/test.exs 和 config/dev.exs 属于非生产输入；config/config.exs、config/prod.exs、config/runtime.exs 及其他运行时/部署配置变化仍要求部署。未知分类或历史读取失败默认部署。按串行主线策略，每次合并前必须确认前序适用的部署成功；若先前运行时部署失败或取消，先恢复该部署，不能以随后测试-only 提交的跳过替代。手动测试不自动发布或部署。

## 部署、回滚及失败处理

main 中运行时或部署配置变更通过 CI 后仍由 Fly.io 远程构建部署；GHCR/Release 是独立发行链路。两者不能视为同一二进制。短期保留原流程；S7 评估按签名 digest 部署、生产健康检查、备份与恢复、部署回滚。应用/数据库/上传目录必须单独处理；回退旧安全版本会恢复风险，优先向前修复。不得修改生产数据或密钥来取得发布通过。

临时基础设施失败且未正式发布稳定摘要时，只允许重试完全相同候选；已经正式发布的稳定摘要不可覆盖。若需要修复源码/依赖或无法证明重试不会覆盖已发布资产，使用新 PATCH 和新 Tag；记录原失败版本，不删除历史、不回移 Tag。现有发布流程可生成签名和证明，但仍需独立核验；后续另行完善发布前稳定标签不存在检查、签名与证明自动验证、审计账本、公开 RC 和同摘要生产部署，不因此改变本次既有工作流。

## 历史发行台账

截至 v1.1.6 准备前：正式发行 v1.1.0、v1.1.3、v1.1.5；v1.1.1、v1.1.2、v1.1.4 已存在 Tag 但无对应 Release，分别因 [测试失败](https://github.com/bruceblink/keystone-phoenix/actions/runs/47893757102)、[镜像 smoke 失败](https://github.com/bruceblink/keystone-phoenix/actions/runs/47966306201)、[测试失败](https://github.com/bruceblink/keystone-phoenix/actions/runs/48659114537)。保留原记录，不补发被后续版本替代的失败版本。

v1.1.5 的 [正式发布 CI](https://github.com/bruceblink/keystone-phoenix/actions/runs/48663595311) 成功，正式镜像 digest 为 sha256:6ae97d5f3337c68a98b6d72ad222c1ca60536db894812bf449fbe3360d3f5e44。后续实际状态以最新 Release 和各版本验收记录为准。

v1.1.6 于 2026-12-13 正式发布，[发布 CI 49061696746](https://github.com/bruceblink/keystone-phoenix/actions/runs/49061696746) 成功。发行状态为 PUBLISHED，正式镜像摘要及关联证明存在性已独立核验，独立签名复验尚未完成。完整发行记录及边界见 [v1.1.6 发行说明](14-release-v1.1.6.md)。
