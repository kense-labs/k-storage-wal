namespace storage_wal;

import std;
import os;
import .internal.wal_ip;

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

// Raft bootstrap for isolated etcd restores.
struct Voter { node: u64 = 0, cluster: u64 = 0, hex: u8[..16] = "", member: u8[..256] = "", url: u8[..64] = "", name: u8[..63] = "" }
fn rol(v: u32, n: i64) -> u32 { return (v << n) | (v >> (32 - n)); }
// etcd's ID convention takes the first eight bytes of SHA-1.
fn id_prefix(bytes: const u8[:]) -> u64 {
    if bytes.len > 119 { return 0; }
    var message: u8[128] = [0; 128];
    for i in bytes.len { message[i] = bytes[i]; }
    let total = if bytes.len <= 55 { 64 } else { 128 };
    message[bytes.len] = 128; message[total - 2] = (bytes.len >> 5) as u8; message[total - 1] = (bytes.len * 8) as! u8;
    var h: u32[5] = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0];
    for part in total / 64 {
        let chunk = message[part * 64..part * 64 + 64];
        var w: u32[80] = [0; 80];
        for i in 16 { for j in 4 { w[i] = (w[i] << 8) | chunk[i * 4 + j]; } }
        for i in 16..80 { w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1); }
        var a = h[0]; var b = h[1]; var c = h[2]; var d = h[3]; var e = h[4];
        for i in 80 {
            var f = b ^ c ^ d; var k: u32 = 0xca62c1d6;
            if i < 20 { f = (b & c) | ((b ^ 0xffffffff) & d); k = 0x5a827999; }
            else if i < 40 { k = 0x6ed9eba1; }
            else if i < 60 { f = (b & c) | (b & d) | (c & d); k = 0x8f1bbcdc; }
            let v = rol(a, 5) + f + e + k + w[i]; e = d; d = c; c = rol(b, 30); b = a; a = v;
        }
        h[0] += a; h[1] += b; h[2] += c; h[3] += d; h[4] += e;
    }
    return ((h[0] as u64) << 32) | h[1];
}
fn simple(s: const u8[:]) -> bool {
    if s.len == 0 || s.len > 63 { return false; }
    for c in s { if !((c >= 97 && c <= 122) || (c >= 65 && c <= 90) || (c >= 48 && c <= 57) || c == 45 || c == 46 || c == 95) { return false; } }
    return true;
}
fn voter(name: const u8[:], port: i64, token: const u8[:], out: Voter&) -> bool {
    if port < 1 || port > 65535 || !simple(name) || !simple(token) { return false; }
    let peer = str("http://127.0.0.1:", port);
    if peer.len + token.len > 55 { return false; }
    return make_voter(name, peer, token, out);
}
fn make_voter(name: const u8[:], peer: const u8[:], token: const u8[:], out: Voter&) -> bool {
    if !simple(name) || peer.len < 1 || peer.len > 55 || token.len > 63 { return false; }
    let node = id_prefix(str(peer, token)); if node == 0 { return false; }
    var be: u8[8] = [0; 8]; for i in 8 { be[7 - i] = (node >> (8 * i)) as! u8; }
    let cluster = id_prefix(be); if cluster == 0 { return false; }
    var v = Voter { node: node, cluster: cluster, url: peer, name: name, .. };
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
struct Peer { name: const u8[:], port: i64 }
struct Group { count: i64 = 0, voters: Voter[5] = [default<Voter>(); 5], ports: i64[5] = [0; 5] }
fn plan(peers: const Peer[:], token: const u8[:], out: Group&) -> bool {
    if peers.len < 1 || peers.len > 5 { return false; }
    var g = Group { count: peers.len, .. };
    for i in peers.len {
        let p = peers[i]; var v = Voter { .. };
        if !voter(p.name, p.port, token, v) { return false; }
        for j in i { if peers[j].name == p.name || g.voters[j].node == v.node { return false; } }
        insert_voter(g, i, v, p.port);
    }
    return finish_group(g, out);
}
fn insert_voter(g: Group&, i: i64, v: Voter, port: i64) {
    var at = i;
    while at > 0 && g.voters[at - 1].node > v.node {
        g.voters[at] = g.voters[at - 1]; g.ports[at] = g.ports[at - 1]; at -= 1;
    }
    g.voters[at] = v; g.ports[at] = port;
}
fn finish_group(g: Group&, out: Group&) -> bool {
    var ids = str("");
    for i in g.count { for j in 8 { ids.push((g.voters[i].node >> (56 - 8 * j)) as! u8); } }
    let cluster = id_prefix(ids); if cluster == 0 { return false; }
    for i in g.count { g.voters[i].cluster = cluster; }
    out = g; return true;
}
fn group_tree(g: const Group&) -> u8[>..] {
    var children = str("{"); var events = str("");
    if g.count < 1 || g.count > 5 { return str(""); }
    for i in g.count {
        let v = g.voters[i]; let base = str("/0/members/", v.hex); let path = str(base, "/raftAttributes");
        let attr = str("{\\\"peerURLs\\\":[\\\"", v.url, "\\\"]}");
        let leaf = tree(path, i + 1, attr, "null");
        let member = tree(base, i + 1, "", str("{\"raftAttributes\":", leaf, "}"));
        if i > 0 { children.push(44); events.push(44); }
        children.append(str("\"", v.hex, "\":", member));
        events.append(str("{\"action\":\"create\",\"node\":{\"key\":\"", path, "\",\"value\":\"", attr, "\",\"modifiedIndex\":", i + 1, ",\"createdIndex\":", i + 1, "}}"));
    }
    children.push(125);
    let members = tree("/0/members", 1, "", children);
    let zero = tree("/0", 0, "", str("{\"members\":", members, "}"));
    let root = tree("/", 0, "", str("{\"0\":", zero, ",\"1\":", tree("/1", 0, "", "{}"), "}"));
    var doc = str("{\"Root\":", root, ",\"WatcherHub\":{\"EventHistory\":{\"Queue\":{\"Events\":[", events);
    for i in g.count..1000 { doc.append(",null"); }
    doc.append(str("],\"Size\":", g.count, ",\"Front\":0,\"Back\":", g.count, ",\"Capacity\":1000},\"StartIndex\":1,\"LastIndex\":", g.count, "}},\"CurrentIndex\":", g.count, ",\"Stats\":{\"getsSuccess\":0,\"getsFail\":1,\"setsSuccess\":0,\"setsFail\":0,\"deleteSuccess\":0,\"deleteFail\":0,\"updateSuccess\":0,\"updateFail\":0,\"createSuccess\":", g.count, ",\"createFail\":0,\"compareAndSwapSuccess\":0,\"compareAndSwapFail\":0,\"compareAndDeleteSuccess\":0,\"compareAndDeleteFail\":0,\"expireCount\":0,\"watchers\":0},\"CurrentVersion\":2}"));
    return doc;
}
fn membership(v: const Voter&, port: i64) -> u8[>..] {
    var g = Group { count: 1, .. }; g.voters[0] = v; g.ports[0] = port; return group_tree(g);
}
fn bootstrap_group(peers: const Peer[:], local_port: i64, token: const u8[:], out: Voter&, wal: u8[>..]&, snap: u8[>..]&) -> bool {
    var g = Group { .. }; if !plan(peers, token, g) { return false; }
    var v = Voter { .. };
    for i in g.count { if g.ports[i] == local_port { v = g.voters[i]; } }
    if v.node == 0 { return false; }
    return encode_group(g, v, out, wal, snap);
}
fn encode_group(g: const Group&, v: const Voter&, out: Voter&, wal: u8[>..]&, snap: u8[>..]&) -> bool {
    if g.count < 1 || g.count > 5 { return false; }
    var chain: u32 = 0; var buf = str(""); frame(buf, chain, 4, "");
    var meta = str("\x08"); number(meta, v.node); meta.push(16); number(meta, v.cluster); frame(buf, chain, 1, meta);
    frame(buf, chain, 5, "\x08\0\x10\0");
    var conf = str("");
    for i in g.count {
        let peer = g.voters[i];
        var cc = str("\x10\0\x18"); number(cc, peer.node); field(cc, 34, peer.member);
        var entry = str("\x08\x01\x10\x01\x18"); number(entry, (i + 1) as u64); field(entry, 34, cc); frame(buf, chain, 2, entry);
        conf.push(8); number(conf, peer.node);
    }
    let n = g.count as u64;
    var hs = str("\x08\x01\x10"); number(hs, g.voters[0].node); hs.push(24); number(hs, n); frame(buf, chain, 3, hs);
    var mark = str("\x08"); number(mark, n); mark.append("\x10\x01"); field(mark, 26, conf); frame(buf, chain, 5, mark);
    var sm = str(""); field(sm, 10, conf); sm.push(16); number(sm, n); sm.append("\x18\x01");
    var raft = str(""); field(raft, 10, group_tree(g)); field(raft, 18, sm);
    var envelope = str("\x08"); number(envelope, castagnoli(0, raft)); field(envelope, 18, raft);
    wal.clear(); wal.append(buf); snap.clear(); snap.append(envelope); out = v; return true;
}
fn bootstrap(name: const u8[:], port: i64, token: const u8[:], out: Voter&, wal: u8[>..]&, snap: u8[>..]&) -> bool {
    return bootstrap_group([Peer { name, port }], port, token, out, wal, snap);
}
fn publish_single(root: const u8[:], db: const u8[:], name: const u8[:], port: i64, token: const u8[:]) -> bool {
    return publish_group(root, db, [Peer { name, port }], port, token);
}
// Exclusive writer in a trusted parent. Stage the whole tree on the same volume.
fn publish_group(root: const u8[:], db: const u8[:], peers: const Peer[:], port: i64, token: const u8[:]) -> bool {
    var v = Voter { .. }; var wal = str(""); var snap = str("");
    if !bootstrap_group(peers, port, token, v, wal, snap) { return false; }
    return publish_files(root, db, peers.len, wal, snap);
}
fn publish_files(root: const u8[:], db: const u8[:], count: i64, wal: const u8[:], snap: const u8[:]) -> bool {
    if count < 1 || count > 5 || wal.len < 1 || wal.len > 64000000 || snap.len == 0 { return false; }
    if root.len == 0 || root[root.len - 1] == 47 || contains(root, 0) || file_exists(root) || is_dir(root) { return false; }
    if db.len < 4096 || db.len > 67108864 || db.len % 1024 != 0 { return false; }
    let stage = str(root, ".building-", random_seed());
    if file_exists(stage) || is_dir(stage) || !make_dir(stage) { return false; }
    let member = str(stage, "/member"); let logs = str(member, "/wal"); let snaps = str(member, "/snap");
    let dbfile = str(snaps, "/db"); let log = str(logs, "/0000000000000000-0000000000000000.wal"); let shot = str(snaps, "/0000000000000001-000000000000000", count, ".snap");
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

// K3s passes a literal address to net.JoinHostPort and leaves the restore
// token empty. Keep its spelling for the ID, but compare binary IPs for aliases.
struct HttpsPeer { name: const u8[:], address: const u8[:], port: i64 = 2380 }
fn plan_https(peers: const HttpsPeer[:], token: const u8[:], out: Group&) -> bool {
    if peers.len < 1 || peers.len > 5 || (token.len > 0 && !simple(token)) { return false; }
    var ips: u8[16][5] = [[0; 16]; 5]; var sizes: i64[5] = [0; 5];
    var g = Group { count: peers.len, .. };
    for i in peers.len {
        let p = peers[i];
        if !simple(p.name) || p.port < 1 || p.port > 65535 || p.address.len > 39 { return false; }
        let n = wal_ip::parse(p.address, ips[i]);
        if n == 0 { return false; }
        sizes[i] = n;
        var any = false; for j in n { if ips[i][j] != 0 { any = true; } }
        if !any || (n == 4 && ips[i][0] >= 224) || (n == 16 && ips[i][0] == 255) { return false; }
        if n == 16 && ips[i][..12] == "\0\0\0\0\0\0\0\0\0\0\xff\xff" { return false; }
        for j in i {
            if peers[j].name == p.name || (peers[j].port == p.port && sizes[j] == n && ips[j][..] == ips[i][..]) { return false; }
        }
        let url = if n == 4 { str("https://", p.address, ":", p.port) } else { str("https://[", p.address, "]:", p.port) };
        var v = Voter { .. }; if !make_voter(p.name, url, token, v) { return false; }
        for j in i { if g.voters[j].node == v.node { return false; } }
        insert_voter(g, i, v, p.port);
    }
    return finish_group(g, out);
}
fn bootstrap_https(peers: const HttpsPeer[:], local: const u8[:], token: const u8[:], out: Voter&, wal: u8[>..]&, snap: u8[>..]&) -> bool {
    var g = Group { .. }; if !plan_https(peers, token, g) { return false; }
    for i in g.count {
        if g.voters[i].name == local { return encode_group(g, g.voters[i], out, wal, snap); }
    }
    return false;
}
fn publish_https(root: const u8[:], db: const u8[:], peers: const HttpsPeer[:], local: const u8[:], token: const u8[:]) -> bool {
    var v = Voter { .. }; var wal = str(""); var snap = str("");
    if !bootstrap_https(peers, local, token, v, wal, snap) { return false; }
    return publish_files(root, db, peers.len, wal, snap);
}
