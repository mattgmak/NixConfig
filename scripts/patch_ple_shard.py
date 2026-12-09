#!/usr/bin/env python3
"""Give a standalone PLE GGUF the split metadata of a shard 2.

gufo accepts a PLE table only as IQ4_NL, Q8_0 or BF16, and it opens split files
by name. Unbound ships Q4_K_M with a Q5_0 PLE shard and a separate engram/
table. This tool copies the engram table and adds split.no, split.count and
split.tensors.count, so the pair loads as trunk plus PLE. Tensor bytes and
offsets stay untouched, so the result holds the published weights.

Usage: patch_ple_shard.py <src.gguf> <dst.gguf> <trunk.gguf>
       patch_ple_shard.py --check <src.gguf> <trunk.gguf>
           (exit 0 when src already declares shard 2 of the trunk's split)
"""
import shutil
import struct
import sys

MAGIC = b"GGUF"
FIXED = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8}
FORMAT = {
    0: "<B",
    1: "<b",
    2: "<H",
    3: "<h",
    4: "<I",
    5: "<i",
    6: "<f",
    7: "<?",
    10: "<Q",
    11: "<q",
    12: "<d",
}


def read_str(f):
    (n,) = struct.unpack("<Q", f.read(8))
    return f.read(n).decode("utf-8", "replace")


def write_str(s):
    b = s.encode()
    return struct.pack("<Q", len(b)) + b


def read_value(f, t):
    if t == 8:
        return read_str(f)
    if t == 9:
        (et,) = struct.unpack("<I", f.read(4))
        (n,) = struct.unpack("<Q", f.read(8))
        return (et, [read_value(f, et) for _ in range(n)])
    return struct.unpack(FORMAT[t], f.read(FIXED[t]))[0]


def skip_value(f, t):
    if t == 8:
        (n,) = struct.unpack("<Q", f.read(8))
        f.seek(n, 1)
    elif t == 9:
        (et,) = struct.unpack("<I", f.read(4))
        (n,) = struct.unpack("<Q", f.read(8))
        for _ in range(n):
            skip_value(f, et)
    else:
        f.seek(FIXED[t], 1)


def dump_value(t, v):
    if t == 8:
        return write_str(v)
    if t == 9:
        et, items = v
        return struct.pack("<IQ", et, len(items)) + b"".join(
            dump_value(et, i) for i in items)
    return struct.pack(FORMAT[t], v)


def parse(path):
    with open(path, "rb") as f:
        if f.read(4) != MAGIC:
            raise SystemExit(f"{path}: not a GGUF file")
        version, n_tensors, n_kv = struct.unpack("<IQQ", f.read(20))
        kvs, raw = [], 0
        for _ in range(n_kv):
            start = f.tell()
            name = read_str(f)
            (t,) = struct.unpack("<I", f.read(4))
            value = read_value(f, t)
            kvs.append((name, t, value, start, f.tell() - start))
            raw += f.tell() - start
        info_start = f.tell()
        tensors = []
        for _ in range(n_tensors):
            name = read_str(f)
            (n_dims,) = struct.unpack("<I", f.read(4))
            dims = struct.unpack("<" + "Q" * n_dims, f.read(8 * n_dims))
            t, offset = struct.unpack("<IQ", f.read(12))
            tensors.append((name, dims, t, offset))
        info_end = f.tell()
        align = next((v for n, _, v, _, _ in kvs if n == "general.alignment"),
                     32)
        data_start = (info_end + align - 1) // align * align
        return dict(version=version, kvs=kvs, tensors=tensors,
                    info_start=info_start, info_end=info_end, align=align,
                    data_start=data_start)


def main():
    if len(sys.argv) == 4 and sys.argv[1] == "--check":
        # The engram tables ship split.no=0, split.count=1, so the keys alone
        # prove nothing. Compare against the trunk's shard count.
        want = next((v for n, _, v, _, _ in parse(sys.argv[3])["kvs"]
                     if n == "split.count"), 2)
        got = {n: v for n, _, v, _, _ in parse(sys.argv[2])["kvs"]}
        ok = got.get("split.no") == 1 and got.get("split.count") == want
        raise SystemExit(0 if ok else 1)
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    src, dst, trunk = sys.argv[1:4]
    here = parse(src)
    t = parse(trunk)
    total = len(t["tensors"]) + len(here["tensors"])
    split_count = next((v for n, _, v, _, _ in t["kvs"] if n == "split.count"), 2)

    keep = [(n, ty, v) for n, ty, v, _, _ in here["kvs"]
            if n not in ("split.no", "split.count", "split.tensors.count")]
    keep.append(("split.no", 4, 1))
    keep.append(("split.count", 4, split_count))
    keep.append(("split.tensors.count", 10, total))

    def header(extra_pad):
        body = b""
        for name, ty, v in keep:
            body += write_str(name) + struct.pack("<I", ty) + dump_value(ty, v)
        if extra_pad:
            body += (write_str("pi.align.pad") + struct.pack("<I", 9) +
                     struct.pack("<IQ", 0, extra_pad) + b"\0" * extra_pad)
        infos = b""
        for name, dims, ty, offset in here["tensors"]:
            infos += (write_str(name) + struct.pack("<I", len(dims)) +
                      struct.pack("<" + "Q" * len(dims), *dims) +
                      struct.pack("<IQ", ty, offset))
        return (MAGIC + struct.pack("<IQQ", here["version"],
                                    len(here["tensors"]), len(keep) +
                                    (1 if extra_pad else 0)) + body + infos)

    align = here["align"]
    pad = 0
    for _ in range(align + 1):
        head = header(pad)
        if (len(head) + align - 1) // align * align == len(head):
            break
        pad += 1
    else:
        raise SystemExit("could not align the new header")
    head = header(pad)
    delta = len(head) - here["info_end"]

    with open(src, "rb") as f, open(dst, "wb") as out:
        out.write(head)
        f.seek(here["data_start"])
        shutil.copyfileobj(f, out, 1 << 24)

    after = parse(dst)
    got = {n: v for n, _, v, _, _ in after["kvs"]}
    print(f"wrote {dst}")
    print(f"  tensors={len(after['tensors'])} shift={delta}B "
          f"split.no={got.get('split.no')} split.count={got.get('split.count')} "
          f"split.tensors.count={got.get('split.tensors.count')}")
    print(f"  arch={got.get('general.architecture')}")


if __name__ == "__main__":
    main()
