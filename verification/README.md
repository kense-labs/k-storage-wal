# 有限域契约验证

- 实现提交 `68443df6af4fbbcb551262efd23edf8ba70287bb`，工具 `k v0.2.2-1-gad64ed9-dirty (runtime 2f7840622c2e)`
- [端到端程序](../tests/e2e.k) 通过。验证范围为单写入者的长度前缀与 CRC32 日志。回放到最后完整记录并报告损坏或截断偏移。未提供 fsync 持久化承诺。
- [独立判据及枚举](model.k) 生成 47 个观察值，期望为真的有 3 个，为假的有 44 个。
- 输入边界为两条记录的全部字节截断及正文逐位翻转。
- 契约文件 SHA-256 为 `a6492bcf870d6fde54b7bf2f511fe030f4d96f4a51f11a4069c68e312b29f1b3`。

## 结果

```text
states: 93 generated, 47 distinct, 0 left on queue, depth 2
actions (times enabled): Done=46 Evaluate=46
VERDICT: PASS
states: 95 generated, 48 distinct, 0 left on queue, depth 2
actions (times enabled): Done=47 Evaluate=47
VERDICT: PASS
```

TLC 穷举前 N−1 和全部 N 个观察值。每个编号由 K 测试程序的循环确定。每行包含编号、独立预期、实际判定与后置条件。模型校验判定相符且后置条件成立。检查对象是实际 K 代码在有限域内的结果表，不覆盖未枚举输入、真实并发交错、编译器正确性或外部服务行为。

## 反例

在临时副本把 `        if n > 1048576 || end > s.len || checksum(s[p + 8..end]) != read32(s, p + 4) { return p, false; }` 改为 `        if n > 1048576 || end > s.len || checksum(s[p + 8..end]) == read32(s, p + 4) { return p, false; }` 后，第 11 号观察值出现反例。预期 1，实际 0，后置条件 0。模型中反转 Observed 判断也触发 ContractHolds 违规。原始源码未被更改。

## 复核

运行 `k run tests/e2e.k` 和 `k run verification/model.k`。正式复核使用 kense 主仓库的 [验证脚本](https://github.com/kense-labs/kense/blob/main/ecosystem/verify.py) 和 dmoka/skills 的 model-check-design 工具。
