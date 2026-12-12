namespace storage_wal;

import std;
import os;

fn update(previous: u32, s: const u8[:]) -> u32 {
    var state: u32 = previous ^ 0xffffffff;
    for c in s { state ^= c as u32; for j in 8 { if (state & 1) != 0 { state = (state >> 1) ^ 0xedb88320; } else { state >>= 1; } } }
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
