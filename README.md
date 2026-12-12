# k-storage-wal

K 语言的预写日志库。**实验性实现** · [MIT](LICENSE) · [生态目录](https://github.com/kense-labs/kense/tree/main/ecosystem)

单写入者的长度前缀与 CRC32 日志。回放到最后完整记录并报告损坏或截断偏移。未提供 fsync 持久化承诺。

## 使用

```k
import storage_wal from "kense-labs/k-storage-wal@main";
```

[实际接口](storage_wal.k) · [端到端调用示例](tests/e2e.k) · [有限域验证与反例](verification/README.md)

```sh
k run tests/e2e.k
k run verification/model.k
```

验证域为两条记录的全部字节截断及正文逐位翻转。 [原始设计](DESIGN.md)、[接口提案](API.md)与[验收规划](ACCEPTANCE.md)用于追踪后续工作，未覆盖的能力不计为已实现。
