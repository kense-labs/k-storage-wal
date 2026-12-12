import std;
import storage_wal from "..";
import os;

fn main() {
    let path = str("test-", random_seed());

    assert(storage_wal::append_record(path, "one") && storage_wal::append_record(path, "two"));
    var b: u8[>..] = []; assert(read_file(path, b) && delete_file(path)); var out: u8[>..] = [];
    let n, ok = storage_wal::replay(b, out); assert(ok && n == 22 && out[..] == "onetwo");
    var partial: u8[>..] = []; let at, good = storage_wal::replay(b[..21], partial); assert(!good && at == 11 && partial[..] == "one");
    print("E2E OK");
}
