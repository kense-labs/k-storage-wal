import std;
import storage_wal from "..";
import os;

fn law(index: i64, expected: bool, actual: bool, post: bool) {
    print(index, " ", if expected { 1 } else { 0 }, " ", if actual { 1 } else { 0 }, " ", if post { 1 } else { 0 });
}
fn main() {
    for i in 47 { var data: u8[>..] = []; storage_wal::encode("one", data); storage_wal::encode("two", data);
        let n = min(i, 22); if i > 22 { let j = i - 23; data[19 + j / 8] ^= (1 << (j % 8)) as u8; }
        var b: u8[>..] = []; let at, ok = storage_wal::replay(data[..n], b);
        law(i, i == 0 || i == 11 || i == 22, ok, if i < 11 { at == 0 && b.len == 0 } else if i == 22 { at == 22 && b[..] == "onetwo" } else { at == 11 && b[..] == "one" }); }
}
