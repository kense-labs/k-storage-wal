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
