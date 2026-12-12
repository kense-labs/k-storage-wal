# 有限域契约验证

- 实现提交 `e99614546d5ed83191a2e9b4428bd266dd544ef3`，工具 `k v0.4.1-65-gaa152f5 (runtime ad0b647c1a57)`
- [端到端程序](../tests/e2e.k) 通过。验证范围为单写入者的长度前缀与 CRC32 日志。回放到最后完整记录并报告损坏或截断偏移。未提供 fsync 持久化承诺。 增加独立 etcd 1–5 个回环投票成员的引导 WAL 与 Raft 快照，不含数据库语义、在线追加或多主机。
- [独立判据及枚举](model.k) 生成 739 个观察值，期望为真的有 293 个，为假的有 446 个。
- 输入边界为两条记录的全部字节截断及正文逐位翻转。 保留 47 项。另测 7 端口、5 名称、4 token 的 140 种组合，按预计算 ID 和独立帧解析器核对结果与失败隔离。对 1–257 字节负载核对 CRC32C 链、长度及填充。文件发布另做端到端测试。 保留 978e369 的 444 项，增加 288 项三成员排列、本机选择与故障组合，对照独立 etcdutl 的 WAL 有效前缀校验值并检查快照一致。另测 0–6 个成员的 7 项边界。未证明任意选举过程。
- 契约文件 SHA-256 为 `49c4ff28bf1e00e74b64c36442fd25aacef051dfed8c9f0ae13962f37d8eeefb`。

## 结果

```text
states: 1477 generated, 739 distinct, 0 left on queue, depth 2
actions (times enabled): Done=738 Evaluate=738
VERDICT: PASS
states: 1479 generated, 740 distinct, 0 left on queue, depth 2
actions (times enabled): Done=739 Evaluate=739
VERDICT: PASS
```

TLC 穷举前 N−1 和全部 N 个观察值。每个编号由 K 测试程序的循环确定。每行包含编号、独立预期、实际判定与后置条件。模型校验判定相符且后置条件成立。检查对象是实际 K 代码在有限域内的结果表，不覆盖未枚举输入、真实并发交错、编译器正确性或外部服务行为。

## 反例

在临时副本把 `number(hs, g.voters[0].node);` 改为 `number(hs, v.node);` 后，第 460 号观察值出现反例。预期 1，实际 1，后置条件 0。模型中反转 Observed 判断也触发 ContractHolds 违规。原始源码未被更改。

## 复核

运行 `k run tests/e2e.k` 和 `k run verification/model.k`。正式复核使用 kense 主仓库的 [验证脚本](https://github.com/kense-labs/kense/blob/main/ecosystem/verify.py) 和 dmoka/skills 的 model-check-design 工具。
