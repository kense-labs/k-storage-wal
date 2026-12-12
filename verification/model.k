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
    bootstrap_cases();
    group_cases();
    https_cases();
}
fn ref_crc(prior: u32, bytes: const u8[:]) -> u32 {
    var table: u32[256] = [0; 256];
    for i in 256 { var v = i as u32; for bit in 8 { let low = v & 1; v >>= 1; if low != 0 { v ^= 0x82f63b78; } } table[i] = v; }
    var state = prior ^ 0xffffffff;
    for byte in bytes { state = (state >> 8) ^ table[((state ^ byte) & 255) as i64]; }
    return state ^ 0xffffffff;
}
fn parse(data: const u8[:], pos: i64&) -> i64 {
    var value: i64 = 0;
    for i in 5 { if pos >= data.len { return -1; } let b = data[pos]; pos += 1; value |= ((b & 127) as i64) << (7 * i); if b < 128 { return value; } }
    return -1;
}
fn check_frame(data: const u8[:], pos: i64&, kind: i64, crc: u32&) -> bool {
    if pos + 12 > data.len { return false; }
    let n = data[pos] + 256 * (data[pos + 1] as i64);
    for i in 2..7 { if data[pos + i] != 0 { return false; } }
    let align = ((n + 7) / 8) * 8 - n;
    if data[pos + 7] != (if align == 0 { 0 } else { 128 + align }) { return false; }
    pos += 8; let end = pos + n;
    if end + align > data.len || data[pos] != 8 || data[pos + 1] != kind || data[pos + 2] != 16 { return false; }
    pos += 3; let got = parse(data, pos);
    if kind != 4 {
        if pos >= end || data[pos] != 26 { return false; } pos += 1;
        let size = parse(data, pos); if size < 1 || size != end - pos { return false; }
        crc = ref_crc(crc, data[pos..end]); pos = end;
    }
    if pos != end || got != crc { return false; }
    for i in align { if data[end + i] != 0 { return false; } }
    pos += align; return true;
}
fn check_log(w: const u8[:], s: const u8[:]) -> bool {
    var pos = 0; var h: u32 = 0;
    for k in [4, 1, 5, 2, 3, 5] { if !check_frame(w, pos, k, h) { return false; } }
    if pos != w.len || s.len < 8 || s[0] != 8 { return false; }
    pos = 1; let crc = parse(s, pos); if s[pos] != 18 { return false; } pos += 1;
    let n = parse(s, pos); return n == s.len - pos && crc == ref_crc(0, s[pos..]);
}
fn bootstrap_cases() {
    assert(ref_crc(0, "123456789") == 0xe3069283);
    let ports = [1, 2379, 2380, 34792, 65535, 0, 65536];
    let ids:      u64[5] = [0x58a88bf978398f80, 0xad36cf1840ae6a39, 0xb71f75320dc06a6c, 0x3a2ec0950b61fb48, 0x61ce1b7a094d6fcb];
    let clusters: u64[5] = [0xa2624dd56e655037, 0xea89937783a7a3fe, 0x1c45a069f3a1d796, 0xfe00dbac495d7be9, 0x84c612b573e6ab44];
    let names = ["test", "server-1", "", "a\"b", "a\0b"];
    let tokens = ["etcd-cluster", "", "bad\n", "0123456789012345678901234567890123456789"];
    var index = 47;
    for p in ports.len { for a in names.len { for b in tokens.len {
        var v = storage_wal::Voter { node: 99, .. }; var w = str("old"); var s = str("old");
        let ok = storage_wal::bootstrap(names[a], ports[p], tokens[b], v, w, s);
        let want = p < 5 && a < 2 && b == 0;
        var post = v.node == 99 && w[..] == "old" && s[..] == "old";
        if want { post = v.node == ids[p] && v.cluster == clusters[p] && check_log(w, s); }
        law(index, want, ok, post); index += 1;
    } } }
    var bytes = str("");
    for i in 257 {
        bytes.push(i as! u8);
        var w = str(""); var h: u32 = 123; storage_wal::frame(w, h, 2, bytes);
        var prior: u32 = 123; var pos = 0;
        let ok = check_frame(w, pos, 2, prior);
        law(index, true, ok, pos == w.len && h == ref_crc(123, bytes)); index += 1;
    }
}
fn group_cases() {
    let sequences = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]];
    let original = [storage_wal::Peer { "a", 34802 }, storage_wal::Peer { "b", 34804 }, storage_wal::Peer { "c", 34806 }];
    let ids: u64[3] = [0x85ac4a267b4e3ace, 0xfb85e5a35478506d, 0xb343bea34516dfd4];
    // IEEE CRC-32 of the active prefixes of the three etcdutl v3.7.4-k3s1 WAL files.
    let sums: u32[3] = [1277323072, 2690605806, 2410261140];
    var reference = str(""); var index = 444;
    for seq in sequences { for node in 3 { for mask in 16 {
        var peers = [original[seq[0]], original[seq[1]], original[seq[2]]];
        if (mask & 1) != 0 { peers[1].name = peers[0].name; }
        if (mask & 2) != 0 { peers[2].port = peers[1].port; }
        let port = if (mask & 4) == 0 { original[node].port } else { 34808 };
        let token = if (mask & 8) == 0 { "etcd-cluster" } else { "" };
        var v = storage_wal::Voter { node: 42, .. }; var wal = str("prior"); var snap = str("original");
        let ok = storage_wal::bootstrap_group(peers, port, token, v, wal, snap);
        var post = v.node == 42 && wal[..] == "prior" && snap[..] == "original";
        if mask == 0 && ok {
            if reference.len == 0 { reference.append(snap); }
            post = v.node == ids[node] && v.cluster == 0xaf32f1a8b7634230 && wal.len == 544 && storage_wal::checksum(wal) == sums[node] && snap[..] == reference[..];
            var pos = 0; var h: u32 = 0;
            for k in [4, 1, 5, 2, 2, 2, 3, 5] { post = post && check_frame(wal, pos, k, h); }
            post = post && pos == wal.len;
        }
        law(index, mask == 0, ok, post); index += 1;
    } } }
    let more = [original[0], original[1], original[2], storage_wal::Peer { "d", 34808 }, storage_wal::Peer { "e", 34810 }, storage_wal::Peer { "f", 34812 }];
    for n in 7 {
        var g = storage_wal::Group { count: 99, .. }; let ok = storage_wal::plan(more[..n], "etcd-cluster", g);
        var post = g.count == 99;
        if ok { post = g.count == n; for j in 1..n { post = post && g.voters[j - 1].node < g.voters[j].node && g.voters[j - 1].cluster == g.voters[j].cluster; } }
        law(index, n > 0 && n <= 5, ok, post); index += 1;
    }
}
fn https_cases() {
    let sequences = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]];
    let original = [storage_wal::HttpsPeer { "a", "127.0.0.1", 2380 }, storage_wal::HttpsPeer { "b", "::1", 2380 }, storage_wal::HttpsPeer { "c", "127.0.0.1", 34806 }];
    let ids: u64[3] = [0x7491363104cad2a0, 0x0cb50928e4e77073, 0x6b83174270d556f5];
    // etcdutl v3.7.4-k3s1, eight frames per voter, IEEE CRC-32.
    let sums: u32[3] = [609827878, 1012380940, 492101220];
    let lengths = [520, 520, 520];
    var reference = str(""); var index = 739;
    for seq in sequences { for node in 3 { for mask in 16 {
        var peers = [original[seq[0]], original[seq[1]], original[seq[2]]];
        if (mask & 1) != 0 { peers[1].name = peers[0].name; }
        if (mask & 2) != 0 { peers[2].address = peers[1].address; peers[2].port = peers[1].port; }
        let local = if (mask & 4) == 0 { original[node].name } else { "absent" };
        let token = if (mask & 8) == 0 { "" } else { "/" };
        var v = storage_wal::Voter { node: 42, .. }; var wal = str("prior"); var snap = str("original");
        let ok = storage_wal::bootstrap_https(peers, local, token, v, wal, snap);
        var post = v.node == 42 && wal[..] == "prior" && snap[..] == "original";
        if mask == 0 && ok {
            if reference.len == 0 { reference.append(snap); }
            post = v.node == ids[node] && v.cluster == 0x41da508480c41682 && wal.len == lengths[node] && storage_wal::checksum(wal) == sums[node] && snap[..] == reference[..];
            var pos = 0; var h: u32 = 0;
            for k in [4, 1, 5, 2, 2, 2, 3, 5] { post = post && check_frame(wal, pos, k, h); }
            post = post && pos == wal.len;
        }
        law(index, mask == 0, ok, post); index += 1;
    } } }
    let addresses = ["127.0.0.1", "::1", "10.42.0.1", "2001:db8::1", "abcd:abcd:abcd:abcd:abcd:abcd:abcd:abcd"];
    let urls = ["https://127.0.0.1:65535", "https://[::1]:65535", "https://10.42.0.1:65535", "https://[2001:db8::1]:65535", "https://[abcd:abcd:abcd:abcd:abcd:abcd:abcd:abcd]:65535"];
    let tokens = ["", "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"];
    let members:  u64[10] = [0x478e7ba3b19564cf, 0xe242f866d339db22, 0xf3d1b232fa3fc81f, 0x3ef59ca4bb2102e7, 0x7f30f32d01cf79b3, 0x71d8865a0b02db86, 0x85e370303bfca622, 0xe82246e3fe3377e0, 0x298bbe4557932bd5, 0xc6b436c77776dee0];
    let clusters: u64[10] = [0xf756153b700db0b6, 0x0db42636a965f66f, 0xfe43e0fbb669f184, 0x0e866dd4adfd8976, 0xe0bf9dbdf7d9ae3f, 0xc8458e46e5143c79, 0x3e5fa9e73de60af5, 0xba23102b3bbaf00b, 0x63d12c5f3838a546, 0x3baad0d6d64e2d74];
    for t in 2 { for i in 5 {
        var g = storage_wal::Group { .. }; let j = t * 5 + i;
        let ok = storage_wal::plan_https([storage_wal::HttpsPeer { "server-a", addresses[i], 65535 }], tokens[t], g);
        let v = g.voters[0];
        law(index, true, ok, g.count == 1 && v.url[..] == urls[i] && v.node == members[j] && v.cluster == clusters[j]); index += 1;
    } }
    for ip in ["", "localhost", "0.0.0.0", "::", "ff02::1", "224.1.2.3", "[::1]", "fe80::1%en0", "::ffff:7f00:1", "127.0.0.256", "1::2::3"] {
        var g = storage_wal::Group { count: 99, .. };
        let ok = storage_wal::plan_https([storage_wal::HttpsPeer { "a", ip, 2380 }], "", g);
        law(index, false, ok, g.count == 99); index += 1;
    }
    for i in 5 {
        var peers = [original[0], original[1]];
        if i == 0 { peers[0].address = "0:0:0:0:0:0:0:1"; }
        if i == 1 { peers[0].port = 0; }
        if i == 2 { peers[0].port = 65536; }
        if i == 3 { peers[0].name = ""; }
        if i == 4 { peers[0].name = "a/b"; }
        var g = storage_wal::Group { count: 99, .. };
        let ok = storage_wal::plan_https(peers, "", g);
        law(index, false, ok, g.count == 99); index += 1;
    }
}
