# k-storage-wal

K0661 · 预写日志 · **实验性实现** · [MIT](LICENSE) · [生态目录](https://github.com/kense-labs/kense/tree/main/ecosystem)

单写入者的长度前缀与 CRC32 日志。回放到最后完整记录并报告损坏或截断偏移。未提供 fsync 持久化承诺。 增加独立 etcd 1–5 个回环投票成员的引导 WAL 与 Raft 快照，不含数据库语义、在线追加或多主机。 HTTPS 地址支持 IPv4 与 IPv6 字面量，验证限于离线文件。

## 使用与验证

在消费项目运行 `k add kense-labs/k-storage-wal` 和 `k lock`，然后在源码中使用 `import storage_wal;`。

[实现](storage_wal.k) · [端到端示例](tests/e2e.k) · [验证记录与反例](verification/README.md)

~~~sh
k install --locked --offline
k test --locked --offline
k verify
k build --locked --offline
~~~

两条记录的全部字节截断及正文逐位翻转。 保留 47 项。另测 7 端口、5 名称、4 token 的 140 种组合，按预计算 ID 和独立帧解析器核对结果与失败隔离。对 1–257 字节负载核对 CRC32C 链、长度及填充。文件发布另做端到端测试。 保留 978e369 的 444 项，增加 288 项三成员排列、本机选择与故障组合，对照独立 etcdutl 的 WAL 有效前缀校验值并检查快照一致。另测 0–6 个成员的 7 项边界。未证明任意选举过程。 新增 314 项，包括 HTTPS 双栈三节点的 288 项排列和故障、10 项独立 SHA-1 标识向量及 16 项非法输入。未穷举地址或 TLS 协议。

[设计](DESIGN.md)、[接口草案](API.md)和[验收规划](ACCEPTANCE.md)保留立项时的约定。已验证边界以当前证据为准。
