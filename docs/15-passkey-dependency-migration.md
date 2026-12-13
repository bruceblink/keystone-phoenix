# Passkey 依赖迁移记录

## 决策与事实

2026-12-13，Hex 精确版本元数据 https://hex.pm/api/packages/ithibati/releases/0.11.0 标记 Ithibati 为 retired/deprecated，理由为停止维护。原版本已间接依赖 wax_ 0.7.0。采用直接依赖而不是降级或忽略安全审计。https://hex.pm/packages/wax_/0.7.0 未标记退役；https://github.com/tanguilp/wax 仓库未归档，2026-12-08 有推送记录，Apache-2.0。Wax 上游文档说明未取得独立安全专家审查；此选择不是新的独立安全认证。其他库会增加验证实现或页面集成迁移范围，暂不采用。

## 兼容契约

- 只从 mix.lock 删除 ithibati 条目；Wax 与其他包的精确版本及摘要不变。无 Git 分支替换、审计豁免或新密码学实现。
- 现有 auth_passkey_accounts、auth_passkey_keys 与 auth_passkey_challenges 使用 Keystone Phoenix 的 Ecto 模型。旧 key_id 与 Erlang term 序列化的 COSE map 原样保留，安全解码仅用于数据库内公钥；客户端请求由 Wax 验证。
- 账户 UUID 文本仍为浏览器 user handle；唯一凭据编号决定账户归属，客户端提供 userHandle 时必须匹配，缺省沿用既有兼容行为。账户并发写入后重新读取持久化 UUID，不采用冲突未落库的候选 UUID。
- 保留 discoverable credential、用户验证配置、原有签名和 attestation=none 契约。Challenge 摘要原子删除先于验证，期限及清理规则保持；恢复时核验 RP ID 与 origin 属于当前受控配置。
- 登录仍调用既有 Auth.login_passkey_user，不绕过单会话、账号启用状态或令牌策略。未改变现有可配置 user_verification 与 AAL2 契约；进一步收敛须另行验收。
- 原 Ithibati 0.11.0 未保存或比较签名计数器；本切片不声称具备新的计数器回滚检测能力。后续评估同步 Passkey 与计数器策略。
- 依赖移除要求历史 migration 20261114167000 在空库可独立重放。将其外部调用替换为固定等价 PostgreSQL DDL；已执行版本不会被重新执行。保留 recovery_codes、sessions、bootstrap、setup_codes 等旧兼容表，不删除任何数据。Ithibati 的 MIT 许可见 [原许可证](licenses/ithibati-MIT.txt)。

## 验收记录

在隔离 Sprite PostgreSQL 测试环境，现有数据库与从空库迁移的数据库逐项比较：7 张表、34 个字段、17 个索引及 42 个约束完全一致（包含类型、长度、精度、默认值、可空性、外键和索引定义）。已有数据库执行迁移返回 Migrations already up。两套数据库均通过 Passkey 专项 10 项默认测试及 1 项真实 HTTP 集成。测试使用本地生成的 EC 测试密钥及真实 Wax 注册/签名验证，包括现有格式公钥、重复凭据、错误签名/Origin/Challenge/UV/账户句柄、过期 Challenge、重复消费及 HTTP 重放拒绝。单会话测试先正常注销密码会话再执行 Passkey 登录；没有修改业务会话限制。

严格编译、源码限制与 Hex 审计通过。[PR #47](https://github.com/bruceblink/keystone-phoenix/pull/47) 本地与 [远端 CI 49115285839](https://github.com/bruceblink/keystone-phoenix/actions/runs/49115285839) 均通过 639 项默认与 221 项集成测试，覆盖率 65.25%。已 Rebase 合并至 c4185a2378963ff1ae94dd54ba48eb47c52e4968，源分支已删除；[主线 CI 49118270980](https://github.com/bruceblink/keystone-phoenix/actions/runs/49118270980) 测试及 Fly.io 部署成功，Issue #45 已关闭。未读取或修改生产数据库，未执行实际硬件/浏览器 Passkey 验证，未发布新版本。PR #46 已基于新主线重新验收并合并，保留全成本认证及正式发行门禁。
