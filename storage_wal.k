namespace storage_wal;

import std;
import os;

fn update(previous: u32, s: const u8[:]) -> u32 {
    var state: u32 = previous ^ 0xffffffff;
    for c in s { state ^= c; for j in 8 { if (state & 1) != 0 { state = (state >> 1) ^ 0xedb88320; } else { state >>= 1; } } }
    return state ^ 0xffffffff;
}
fn checksum(s: const u8[:]) -> u32 { return update(0, s); }
fn verify(s: const u8[:], value: u32) -> bool { return checksum(s) == value; }

fn read32(s: const u8[:], pos: i64) -> u32 {
    var v: u32 = 0; for i in 4 { v = (v << 8) | s[pos + i]; } return v;
}
fn encode(s: const u8[:], out: u8[>..]&) -> bool {
    if s.len > 1048576 { return false; }
    for word in [s.len as u32, checksum(s)] { for j in 4 { out.push((word >> (24 - 8 * j)) as! u8); } }
    out.append(s); return true;
}
fn append_record(path: const u8[:], s: const u8[:]) -> bool {
    var data: u8[>..] = []; return encode(s, data) && append_file(path, data);
}
fn replay(s: const u8[:], out: u8[>..]&) -> i64, bool {
    var p = 0;
    while p < s.len { if p + 8 > s.len { return p, false; }
        let n = read32(s, p) as i64; let end = p + 8 + n;
        if n > 1048576 || end > s.len || checksum(s[p + 8..end]) != read32(s, p + 4) { return p, false; }
        out.append(s[p + 8..end]); p = end; }
    return p, true;
}

// Single-voter bootstrap for isolated etcd restores.
struct Voter { node: u64 = 0, cluster: u64 = 0, hex: u8[..16] = "", member: u8[..256] = "" }
fn rol(v: u32, n: i64) -> u32 { return (v << n) | (v >> (32 - n)); }
// etcd's ID convention takes the first eight bytes of SHA-1. One chunk only.
fn id_prefix(bytes: const u8[:]) -> u64 {
    if bytes.len > 55 { return 0; }
    var chunk: u8[64] = [0; 64];
    for i in bytes.len { chunk[i] = bytes[i]; }
    chunk[bytes.len] = 128; chunk[62] = (bytes.len >> 5) as u8; chunk[63] = (bytes.len * 8) as! u8;
    var w: u32[80] = [0; 80];
    for i in 16 { for j in 4 { w[i] = (w[i] << 8) | chunk[i * 4 + j]; } }
    for i in 16..80 { w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1); }
    var a: u32 = 0x67452301; var b: u32 = 0xefcdab89; var c: u32 = 0x98badcfe; var d: u32 = 0x10325476; var e: u32 = 0xc3d2e1f0;
    for i in 80 {
        var f = b ^ c ^ d; var k: u32 = 0xca62c1d6;
        if i < 20 { f = (b & c) | ((b ^ 0xffffffff) & d); k = 0x5a827999; }
        else if i < 40 { k = 0x6ed9eba1; }
        else if i < 60 { f = (b & c) | (b & d) | (c & d); k = 0x8f1bbcdc; }
        let v = rol(a, 5) + f + e + k + w[i]; e = d; d = c; c = rol(b, 30); b = a; a = v;
    }
    return (((a + 0x67452301) as u64) << 32) | (b + 0xefcdab89);
}
fn simple(s: const u8[:]) -> bool {
    if s.len == 0 || s.len > 63 { return false; }
    for c in s { if !((c >= 97 && c <= 122) || (c >= 65 && c <= 90) || (c >= 48 && c <= 57) || c == 45 || c == 46 || c == 95) { return false; } }
    return true;
}
fn voter(name: const u8[:], port: i64, token: const u8[:], out: Voter&) -> bool {
    if port < 1 || port > 65535 || !simple(name) || !simple(token) { return false; }
    let peer = str("http://127.0.0.1:", port);
    let node = id_prefix(str(peer, token)); if node == 0 { return false; }
    var be: u8[8] = [0; 8]; for i in 8 { be[7 - i] = (node >> (8 * i)) as! u8; }
    let cluster = id_prefix(be); if cluster == 0 { return false; }
    var v = Voter { node: node, cluster: cluster, .. };
    let digits = "0123456789abcdef";
    for i in 16 { let x = ((node >> (60 - 4 * i)) & 15) as i64; if x != 0 || v.hex.len != 0 { v.hex.push(digits[x]); } }
    v.member.append(str("{\"id\":", node, ",\"peerURLs\":[\"", peer, "\"],\"name\":\"", name, "\"}"));
    out = v; return true;
}
fn number(dst: u8[>..]&, value: u64) {
    var x = value; while x >= 128 { dst.push((x | 128) as! u8); x >>= 7; } dst.push(x as u8);
}
fn field(dst: u8[>..]&, tag: u8, bytes: const u8[:]) {
    dst.push(tag); number(dst, bytes.len as u64); dst.append(bytes);
}
fn castagnoli(previous: u32, bytes: const u8[:]) -> u32 {
    var h = previous ^ 0xffffffff;
    for c in bytes { h ^= c; for j in 8 { h = if (h & 1) == 0 { h >> 1 } else { (h >> 1) ^ 0x82f63b78 }; } }
    return h ^ 0xffffffff;
}
fn frame(dst: u8[>..]&, chain: u32&, kind: u8, payload: const u8[:]) {
    chain = castagnoli(chain, payload);
    var rec = str("\x08"); rec.push(kind); rec.push(16); number(rec, chain);
    if payload.len > 0 { field(rec, 26, payload); }
    let fill_count = (8 - rec.len % 8) % 8;
    for i in 7 { dst.push((rec.len >> (8 * i)) as! u8); }
    dst.push(if fill_count == 0 { 0 } else { (128 + fill_count) as u8 });
    dst.append(rec); for i in fill_count { dst.push(0); }
}
fn tree(path: const u8[:], idx: i64, value: const u8[:], children: const u8[:]) -> u8[>..] {
    return str("{\"Path\":\"", path, "\",\"CreatedIndex\":", idx, ",\"ModifiedIndex\":", idx, ",\"ExpireTime\":\"0001-01-01T00:00:00Z\",\"Value\":\"", value, "\",\"Children\":", children, "}");
}
fn membership(v: const Voter&, port: i64) -> u8[>..] {
    let base = str("/0/members/", v.hex);
    let path = str(base, "/raftAttributes");
    let attr = str("{\\\"peerURLs\\\":[\\\"http://127.0.0.1:", port, "\\\"]}");
    let leaf = tree(path, 1, attr, "null");
    let member = tree(base, 1, "", str("{\"raftAttributes\":", leaf, "}"));
    let members = tree("/0/members", 1, "", str("{\"", v.hex, "\":", member, "}"));
    let zero = tree("/0", 0, "", str("{\"members\":", members, "}"));
    let root = tree("/", 0, "", str("{\"0\":", zero, ",\"1\":", tree("/1", 0, "", "{}"), "}"));
    var doc = str("{\"Root\":", root, ",\"WatcherHub\":{\"EventHistory\":{\"Queue\":{\"Events\":[{\"action\":\"create\",\"node\":{\"key\":\"", path, "\",\"value\":\"", attr, "\",\"modifiedIndex\":1,\"createdIndex\":1}}");
    for i in 999 { doc.append(",null"); }
    doc.append("],\"Size\":1,\"Front\":0,\"Back\":1,\"Capacity\":1000},\"StartIndex\":1,\"LastIndex\":1}},\"CurrentIndex\":1,\"Stats\":{\"getsSuccess\":0,\"getsFail\":1,\"setsSuccess\":0,\"setsFail\":0,\"deleteSuccess\":0,\"deleteFail\":0,\"updateSuccess\":0,\"updateFail\":0,\"createSuccess\":1,\"createFail\":0,\"compareAndSwapSuccess\":0,\"compareAndSwapFail\":0,\"compareAndDeleteSuccess\":0,\"compareAndDeleteFail\":0,\"expireCount\":0,\"watchers\":0},\"CurrentVersion\":2}");
    return doc;
}
fn bootstrap(name: const u8[:], port: i64, token: const u8[:], out: Voter&, wal: u8[>..]&, snap: u8[>..]&) -> bool {
    var v = Voter { .. }; if !voter(name, port, token, v) { return false; }
    var chain: u32 = 0; var buf = str(""); frame(buf, chain, 4, "");
    var meta = str("\x08"); number(meta, v.node); meta.push(16); number(meta, v.cluster); frame(buf, chain, 1, meta);
    frame(buf, chain, 5, "\x08\0\x10\0");
    var cc = str("\x10\0\x18"); number(cc, v.node); field(cc, 34, v.member);
    var entry = str("\x08\x01\x10\x01\x18\x01"); field(entry, 34, cc); frame(buf, chain, 2, entry);
    var hs = str("\x08\x01\x10"); number(hs, v.node); hs.append("\x18\x01"); frame(buf, chain, 3, hs);
    var conf = str("\x08"); number(conf, v.node);
    var mark = str("\x08\x01\x10\x01"); field(mark, 26, conf); frame(buf, chain, 5, mark);
    var sm = str(""); field(sm, 10, conf); sm.append("\x10\x01\x18\x01");
    var raft = str(""); field(raft, 10, membership(v, port)); field(raft, 18, sm);
    var envelope = str("\x08"); number(envelope, castagnoli(0, raft)); field(envelope, 18, raft);
    wal.clear(); wal.append(buf); snap.clear(); snap.append(envelope); out = v; return true;
}
// Exclusive writer in a trusted parent. Stage the whole tree on the same volume.
fn publish_single(root: const u8[:], db: const u8[:], name: const u8[:], port: i64, token: const u8[:]) -> bool {
    if root.len == 0 || root[root.len - 1] == 47 || contains(root, 0) || file_exists(root) || is_dir(root) { return false; }
    if db.len < 4096 || db.len > 67108864 || db.len % 1024 != 0 { return false; }
    var v = Voter { .. }; var wal = str(""); var snap = str("");
    if !bootstrap(name, port, token, v, wal, snap) { return false; }
    let stage = str(root, ".building-", random_seed());
    if file_exists(stage) || is_dir(stage) || !make_dir(stage) { return false; }
    let member = str(stage, "/member"); let logs = str(member, "/wal"); let snaps = str(member, "/snap");
    let dbfile = str(snaps, "/db"); let log = str(logs, "/0000000000000000-0000000000000000.wal"); let shot = str(snaps, "/0000000000000001-0000000000000001.snap");
    var done = false;
    defer {
        if !done {
            delete_file(dbfile); delete_file(log); delete_file(shot);
            delete_dir(logs); delete_dir(snaps); delete_dir(member); delete_dir(stage);
        }
    }
    if !chmod(stage, 448) || !make_dir(member) || !chmod(member, 448) || !make_dir(logs) || !chmod(logs, 448) || !make_dir(snaps) || !chmod(snaps, 448) { return false; }
    if !write_file(dbfile, db) || !chmod(dbfile, 384) || !write_file(shot, snap) || !chmod(shot, 384) || !write_file(log, wal) || !chmod(log, 384) { return false; }
    var zeros: u8[64000] = [0; 64000]; var remain = 64000000 - wal.len;
    while remain > 0 { let take = min(remain, zeros.len); if !append_file(log, zeros[..take]) { return false; } remain -= take; }
    if file_exists(root) || is_dir(root) { return false; }
    done = rename_file(stage, root); return done;
}
