# 预写日志接口草案

建议导入名为 `storage_wal`。以下为讨论用伪签名，未承诺 K ABI。

```text
append_record(input, options) -> Result
wal_diagnostic(error) -> Diagnostic
```

| 契约 | 含义 |
| --- | --- |
| 输入 | 数据页与更新序列，首个夹具使用「为预写日志构造最小有效数据页与更新序列，调用 append_record。对照组覆盖跨页记录和重启回放」 |
| 成功 | 返回记录及恢复状态，可按[验收用例](ACCEPTANCE.md)复核 |
| 失败 | 保留错误分类和出错上下文。损坏页不得当作有效记录 |
| 生命周期 | 调用方持有输入。跨调用保存的数据须显式复制或转移所有权 |

## etcd 单投票成员恢复

voter(name, port, token, out) 从 HTTP 回环 peer 地址和集群 token 计算成员及集群 ID，编码成员 JSON。端口 1–65535，名称与 token 各 1–63 个 ASCII 字母、数字或点、短横线、下划线。完整 peer 地址与 token 拼接后最多 55 字节。SHA-1 前缀仅用于兼容 etcd 标识约定。

bootstrap(name, port, token, out, wal, snap) 返回同一身份、六帧 WAL 的有效前缀和带 CRC32C 的 Raft 快照。失败返回 false 并保持输出。固定索引、任期和投票成员数为 1。

publish_single(root, db, name, port, token) 要求受信父目录、单写入者及尚不存在的目标。db 必须是调用方已校验并为同一成员重置一致性索引和任期的无尾部数据库，建议先用 k-storage-bplus 的 prepare_single。此接口只检查长度和对齐，不验证数据库语义。在同卷临时目录生成数据库、快照和补零至 64000000 字节的 WAL，再重命名发布。若被中断可能遗留临时目录。未提供 fsync、并发排他、恶意路径防护或多成员恢复。
