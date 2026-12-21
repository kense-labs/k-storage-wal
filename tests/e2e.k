import std;
import storage_wal from "..";
import os;

fn main() {
    let path = str("test-", random_seed());

    assert(storage_wal::append_record(path, "one") && storage_wal::append_record(path, "two"));
    var b: u8[>..] = []; assert(read_file(path, b) && delete_file(path)); var out: u8[>..] = [];
    let n, ok = storage_wal::replay(b, out); assert(ok && n == 22 && out[..] == "onetwo");
    var partial: u8[>..] = []; let at, good = storage_wal::replay(b[..21], partial); assert(!good && at == 11 && partial[..] == "one");
    var w16:     u8[>..] = []; var r16: u8[>..] = [];
    assert(storage_wal::encode("0123456789abcdef!", w16));
    let n16, ok16 = storage_wal::replay(w16, r16); assert(ok16 && n16 == 25 && r16[..] == "0123456789abcdef!");
    check_bootstrap();
    check_https();
    print("E2E OK");
}
fn check_bootstrap() {
    let root = str("single-", random_seed());
    var db = str(""); for i in 4096 { db.push(i as! u8); }
    assert(!storage_wal::publish_single(root, db, "test", 0, "etcd-cluster") && !is_dir(root));
    assert(storage_wal::publish_single(root, db, "test", 34792, "etcd-cluster"));
    let base = str(root, "/member"); let logs = str(base, "/wal"); let snap = str(base, "/snap");
    let f = str(snap, "/db"); let s = str(snap, "/0000000000000001-0000000000000001.snap"); let w = str(logs, "/0000000000000000-0000000000000000.wal");
    defer { delete_file(w); delete_file(s); delete_file(f); delete_dir(logs); delete_dir(snap); delete_dir(base); delete_dir(root); }
    db[3] ^= 1; assert(!storage_wal::publish_single(root, db, "test", 34792, "etcd-cluster"));
    var back = str(""); assert(read_file(f, back) && back.len == 4096 && back[3] == 3);
    var bytes = str(""); assert(read_file(w, bytes) && bytes.len == 64000000 && bytes[8] == 8 && bytes[9] == 4 && bytes[63999999] == 0);
    var shot = str(""); assert(read_file(s, shot) && shot.len == 6489);
}

fn check_https() {
    let root = str("secure-", random_seed());
    let peers = [storage_wal::HttpsPeer { "server-a", "::1", 2380 }];
    var db = str(""); for i in 4096 { db.push(i as! u8); }
    assert(!storage_wal::publish_https(root, db, peers, "absent", "") && !is_dir(root));
    assert(storage_wal::publish_https(root, db, peers, "server-a", ""));
    let base = str(root, "/member"); let logs = str(base, "/wal"); let snap = str(base, "/snap");
    let f = str(snap, "/db"); let s = str(snap, "/0000000000000001-0000000000000001.snap"); let w = str(logs, "/0000000000000000-0000000000000000.wal");
    defer { delete_file(w); delete_file(s); delete_file(f); delete_dir(logs); delete_dir(snap); delete_dir(base); delete_dir(root); }
    db[3] ^= 1; assert(!storage_wal::publish_https(root, db, peers, "server-a", ""));
    var back = str(""); assert(read_file(f, back) && back.len == 4096 && back[3] == 3);
    var bytes = str(""); assert(read_file(w, bytes) && bytes.len == 64000000 && bytes[8] == 8 && bytes[9] == 4 && bytes[63999999] == 0);
    var shot = str(""); assert(read_file(s, shot) && shot.len > 0);
    let peers2 = [storage_wal::HttpsPeer { "server-b", "127.0.0.1", 2380 }, storage_wal::HttpsPeer { "server-a", "127.0.0.2", 2380 }];
    let peers3 = [storage_wal::HttpsPeer { "server-a", "127.0.0.2", 2380 }, storage_wal::HttpsPeer { "server-b", "127.0.0.1", 2380 }];
    var g_out = storage_wal::Group { .. };
    assert(storage_wal::plan_https(peers2, "", g_out) && storage_wal::plan_https(peers3, "", g_out));
    // Trigger defer cleanup in publish_files when stage succeeds but inner path exceeds PATH_MAX
    var deep = str("wdeep-", random_seed()); assert(make_dir(deep));
    var seg = str("/"); for j in 75 { seg.push(97); }
    var made = 0;
    for i in 12 { deep.append(seg); if !make_dir(deep) { deep.resize(deep.len - 76); break; } made += 1; }
    var leaf = str("/p"); for j in 24 { leaf.push(98); }
    assert(!storage_wal::publish_single(str(deep, leaf), db, "test", 34792, "etcd-cluster"));
    for i in made { let _ = delete_dir(deep); deep.resize(deep.len - 76); }
    let _ = delete_dir(deep);
}
