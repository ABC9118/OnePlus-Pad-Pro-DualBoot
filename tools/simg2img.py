#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Android sparse 镜像 → raw 镜像转换器（纯标准库，无第三方依赖）。

用法：
    python3 simg2img.py sparse.img raw.img            # 文件 → 文件
    python3 simg2img.py sparse.img - > raw.img        # 输出走 stdout
    cat *.part-* | python3 simg2img.py - - | dd ...   # 流式：输入/输出都走管道，不落临时盘
    python3 simg2img.py --selftest                    # 内置自检

支持 sparse v1.0 全部四种 chunk：RAW / FILL / DONT_CARE / CRC32。
DONT_CARE 段按全 0 写出（dd/fastboot 只要求地址连续、内容为合法扇区）。
"""
import argparse
import io
import os
import struct
import sys

SPARSE_MAGIC = 0xED26FF3A
CHUNK_RAW = 0xCAC1
CHUNK_FILL = 0xCAC2
CHUNK_DONT_CARE = 0xCAC3
CHUNK_CRC32 = 0xCAC4

COPY_BUF = 4 * 1024 * 1024  # 流式拷贝缓冲


def fail(msg):
    sys.exit("simg2img: " + msg)


def _convert_stream(fin, fout):
    """核心转换：fin/fout 都是二进制流（可为 stdin/stdout 管道，不要求可 seek）。"""
    header = fin.read(28)
    if len(header) < 28:
        fail("输入不足 28 字节，不是 sparse 镜像")
    (magic, major, _minor, file_hdr_sz, chunk_hdr_sz,
     blk_sz, total_blks, total_chunks, _image_crc) = struct.unpack("<IHHHHIIII", header)
    if magic != SPARSE_MAGIC:
        fail("magic 不对（0x%08X），不是 Android sparse 镜像" % magic)
    if major != 1:
        fail("不支持的 sparse 主版本 %d" % major)
    if file_hdr_sz != 28 or chunk_hdr_sz != 12:
        fail("头尺寸异常（file=%d chunk=%d）" % (file_hdr_sz, chunk_hdr_sz))

    done_blks = 0
    for i in range(total_chunks):
        raw = fin.read(12)
        if len(raw) < 12:
            fail("第 %d 个 chunk 头不完整" % (i + 1))
        ctype, _res, chunk_sz, total_sz = struct.unpack("<HHII", raw)
        body = total_sz - 12

        if ctype == CHUNK_RAW:
            if body != chunk_sz * blk_sz:
                fail("第 %d 个 RAW chunk 数据长度异常" % (i + 1))
            left = body
            while left > 0:
                data = fin.read(min(COPY_BUF, left))
                if not data:
                    fail("RAW chunk 数据提前结束")
                fout.write(data)
                left -= len(data)
            done_blks += chunk_sz

        elif ctype == CHUNK_FILL:
            if body != 4:
                fail("第 %d 个 FILL chunk 数据长度异常" % (i + 1))
            fill = fin.read(4)
            # fill 4 字节按块大小重复（blk_sz 恒为 4 的倍数）
            fout.write(fill * (blk_sz // 4) * chunk_sz)
            done_blks += chunk_sz

        elif ctype == CHUNK_DONT_CARE:
            if body != 0:
                fail("第 %d 个 DONT_CARE chunk 数据长度异常" % (i + 1))
            left = chunk_sz * blk_sz
            zero = b"\x00" * COPY_BUF
            while left > 0:
                n = min(COPY_BUF, left)
                fout.write(zero[:n])
                left -= n
            done_blks += chunk_sz

        elif ctype == CHUNK_CRC32:
            if body != 4:
                fail("第 %d 个 CRC32 chunk 数据长度异常" % (i + 1))
            fin.read(4)  # 数据块 CRC，raw 输出不适用，跳过

        else:
            fail("第 %d 个 chunk 类型未知（0x%04X）" % (i + 1, ctype))

    if done_blks != total_blks:
        fail("块数不符（头声明 %d，实际 %d）" % (total_blks, done_blks))


def _close(f, std):
    if f is not std:
        f.close()


def selftest():
    """构造一个含 RAW/FILL/DONT_CARE/CRC32 的 sparse 镜像，转换后逐字节断言。"""
    blk_sz = 4096
    blk0 = bytes(range(256)) * (blk_sz // 256)          # 0,1,2,...
    blk1 = bytes(reversed(range(256))) * (blk_sz // 256)  # 255,254,...
    fill = struct.pack("<I", 0x11223344)
    blk5 = b"\xAB" * blk_sz

    chunks = []
    # RAW × 2 块
    chunks.append(struct.pack("<HHII", CHUNK_RAW, 0, 2, 12 + 2 * blk_sz) + blk0 + blk1)
    # FILL × 2 块
    chunks.append(struct.pack("<HHII", CHUNK_FILL, 0, 2, 16) + fill)
    # DONT_CARE × 1 块
    chunks.append(struct.pack("<HHII", CHUNK_DONT_CARE, 0, 1, 12))
    # CRC32 × 1（占位，raw 输出应跳过）
    chunks.append(struct.pack("<HHII", CHUNK_CRC32, 0, 1, 16) + b"\x00\x00\x00\x00")
    # RAW × 1 块
    chunks.append(struct.pack("<HHII", CHUNK_RAW, 0, 1, 12 + blk_sz) + blk5)

    header = struct.pack("<IHHHHIIII", SPARSE_MAGIC, 1, 0, 28, 12,
                         blk_sz, 6, len(chunks), 0)
    sparse = header + b"".join(chunks)

    fin, fout = io.BytesIO(sparse), io.BytesIO()
    _convert_stream(fin, fout)
    raw = fout.getvalue()

    expect = blk0 + blk1 + fill * (blk_sz // 4) * 2 + b"\x00" * blk_sz + blk5
    if raw != expect:
        fail("自检失败：输出 %d 字节，与期望 %d 字节不一致" % (len(raw), len(expect)))
    print("selftest PASS: %d bytes，RAW/FILL/DONT_CARE/CRC32 四种 chunk 全部正确" % len(raw))


def main():
    if "--selftest" in sys.argv[1:]:
        selftest()
        return
    ap = argparse.ArgumentParser(description="Android sparse → raw 镜像转换（支持管道流式）")
    ap.add_argument("src", help="sparse 输入，'-' = stdin")
    ap.add_argument("dst", help="raw 输出，'-' = stdout")
    args = ap.parse_args()

    stdin, stdout = sys.stdin.buffer, sys.stdout.buffer
    fin = stdin if args.src == "-" else open(args.src, "rb")
    fout = stdout if args.dst == "-" else open(args.dst, "wb")
    try:
        _convert_stream(fin, fout)
    finally:
        _close(fin, stdin)
        _close(fout, stdout)
        if args.dst != "-":
            print("simg2img: 完成 → %s" % args.dst, file=sys.stderr)


if __name__ == "__main__":
    main()
