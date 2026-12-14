# Keystone Phoenix 开发冻结与退役规范

生效方向：维护者于 2026-12-14 确认 Keylo 为唯一长期产品研发主线。本文件待合并生效。Keystone Phoenix 不再作为独立功能研发项目。

## 冻结范围
停止新增功能、独立路线推进、重复认证授权重构、一般依赖升级和常规版本发行。历史开发计划仅供追溯和迁移清点，不作为继续研发的授权。仅允许在现有生产消费者仍依赖本服务期间，为必要的高风险安全修复、生产故障恢复、迁移兼容和证据留存提交有明确理由的独立 PR；继续执行原安全、CI 与发布门禁。冻结不授权停服、删除数据、关闭 CI、删除历史分支/Tag/Release 或立即归档。

## 迁移主线
- [Keylo](https://github.com/bruceblink/Keylo) 是唯一新增产品能力的实现仓库。
- [Keylo Platform 3.0 总体架构设计规范](https://github.com/bruceblink/Keylo/blob/main/docs/design/KEYLO_PLATFORM_3_ARCHITECTURE.md)
- [Keylo 与 Keystone Phoenix 合并迁移开发计划](https://github.com/bruceblink/Keylo/blob/main/docs/plans/KEYLO_KEYSTONE_MIGRATION_PLAN.md)
上述主线链接在对应 Keylo PR 合并后生效；不得将尚未合并的目标设计视为已交付。
ForgeLab 定位为后期接入 Keylo 3.0 的独立 SaaS 应用。无需现在切换；保留既有登录、权益、会话和生产入口，直到独立迁移验收。首次 Keylo 3.0 发行不以 ForgeLab 迁移为前提。

## 在途工作
基线 main: 4ab1989481ea50f306adf1bcb220998d7b30867a；稳定版本 v1.1.6（实际生产部署需独立核验）。盘点时 PR #60 为 ForgeLab 注销和续期并发测试，须按必要安全/迁移维护分类；不自动合并、关闭或删除。其他开放 PR 同样适用。停止独立开发调度；共享审计任务可保留必要的迁移与安全核查，不继续常规功能开发。

## 最终退役
逐一核对使用者，完成身份、权限、文件、审计及数据库迁移和恢复演练，完成真实客户端验证；保留旧镜像、密钥、配置及回滚证据。所有仍在用的消费者完成迁移或有获准的替代方案，生产入口退役并结束回滚窗口后，才执行 GitHub 归档。Keystone Native 和 Keystone Admin Web 不在本次冻结范围，另行盘点依赖。禁止为了减少仓库数量而提前破坏生产可用性。
