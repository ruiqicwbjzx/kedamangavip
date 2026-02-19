#!/usr/bin/env python3
"""
KedamangaVIP - 二进制直接 Patch 工具
直接修改 kedamanga 可执行文件的 ARM64 指令

用法: python3 patch.py /path/to/kedamanga.app/kedamanga
"""

import sys
import os
import struct
import shutil

# ARM64 指令常量
NOP         = bytes.fromhex("1F2003D5")   # NOP
MOV_W9_1    = bytes.fromhex("29008052")   # MOV W9, #1

# 补丁定义: (文件偏移, 原始字节, 替换字节, 说明)
PATCHES = [
    # A) init: 阻止 purchasedAsOldUser = false
    (0xAF55B0, bytes.fromhex("9F6A2838"), NOP,      "init: NOP purchasedAsOldUser=0"),
    # A) init: 阻止 purchasedAsNormalUser = false
    (0xAF55BC, bytes.fromhex("9F6A2838"), NOP,      "init: NOP purchasedAsNormalUser=0"),
    # B) restore: 强制 purchasedAsOldUser = true
    (0xAF1190, bytes.fromhex("09000012"), MOV_W9_1, "restore: force purchasedAsOldUser=true"),
    # B) restore: 强制 purchasedAsNormalUser = true
    (0xAF11C8, bytes.fromhex("09000012"), MOV_W9_1, "restore: force purchasedAsNormalUser=true"),
    # C) reset: 阻止重置 purchasedAsOldUser = false
    (0xAF4888, bytes.fromhex("7F6A2838"), NOP,      "reset: NOP purchasedAsOldUser=0"),
    # C) reset: 阻止重置 purchasedAsNormalUser = false
    (0xAF4894, bytes.fromhex("7F6A2838"), NOP,      "reset: NOP purchasedAsNormalUser=0"),
]

def main():
    if len(sys.argv) < 2:
        # 默认路径
        binary = "/Users/macos/Desktop/Payload/kedamanga.app/kedamanga"
    else:
        binary = sys.argv[1]

    if not os.path.isfile(binary):
        print(f"❌ 文件不存在: {binary}")
        sys.exit(1)

    # 备份
    backup = binary + ".bak"
    if not os.path.exists(backup):
        shutil.copy2(binary, backup)
        print(f"📦 已备份: {backup}")
    else:
        print(f"📦 备份已存在: {backup}")

    # 验证 Mach-O
    with open(binary, "rb") as f:
        magic = struct.unpack("<I", f.read(4))[0]
        if magic != 0xFEEDFACF:
            print(f"❌ 不是 Mach-O 64-bit 文件 (magic: 0x{magic:08X})")
            sys.exit(1)

    # 打补丁
    with open(binary, "r+b") as f:
        ok = 0
        total = len(PATCHES)

        for offset, expected, patch, desc in PATCHES:
            f.seek(offset)
            current = f.read(4)

            if current == patch:
                print(f"⏭️  已打补丁  @ 0x{offset:06X}: {desc}")
                ok += 1
                continue

            if current != expected:
                print(f"❌ 字节不匹配 @ 0x{offset:06X}: {desc}")
                print(f"   期望: {expected.hex()}")
                print(f"   实际: {current.hex()}")
                continue

            f.seek(offset)
            f.write(patch)
            print(f"✅ 已修补     @ 0x{offset:06X}: {desc}")
            ok += 1

    print(f"\n{'='*50}")
    print(f"📊 结果: {ok}/{total} 成功")

    if ok == total:
        print(f"🎉 全部补丁已应用!")
        print(f"\n下一步:")
        print(f"  1. 对 app 重签名")
        print(f"  2. 通过巨魔安装")
    else:
        print(f"⚠️  部分补丁失败，请检查二进制版本")
        print(f"   如需恢复: cp '{backup}' '{binary}'")

if __name__ == "__main__":
    main()

