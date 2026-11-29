#!/usr/bin/env python3
"""Patch a darwin-arm64 Mach-O binary to run on iOS arm64.

Rewrites LC_BUILD_VERSION platform macos->ios (and LC_VERSION_MIN_MACOSX if
present), keeping minos/sdk versions valid for iOS.
Usage: patch_macho.py <binary>
"""
import struct
import sys

LC_VERSION_MIN_MACOSX = 0x24
LC_BUILD_VERSION = 0x32
PLATFORM_MACOS = 1
PLATFORM_IOS = 2


def ver_tuple(v):
    return f"{v >> 16}.{(v >> 8) & 255}.{v & 255}"


def main(path):
    with open(path, "rb") as f:
        data = bytearray(f.read())
    magic = struct.unpack_from("<I", data, 0)[0]
    if magic != 0xFEEDFACF:
        print(f"ERROR: not a 64-bit Mach-O (magic=0x{magic:x})")
        return 1
    _, _, _, _, ncmds, _, _ = struct.unpack_from("<IiiIIII", data, 0)
    off = 32
    changed = 0
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == LC_BUILD_VERSION:
            platform, minos, sdk = struct.unpack_from("<III", data, off + 8)
            print(f"LC_BUILD_VERSION: platform={platform} minos={ver_tuple(minos)} sdk={ver_tuple(sdk)}")
            if platform == PLATFORM_MACOS:
                new_minos = max((minos >> 16) << 16, 0x0E0000)  # at least iOS 14.0
                struct.pack_into("<III", data, off + 8, PLATFORM_IOS, new_minos, min(sdk, 0x110000))
                changed += 1
                print("  -> platform=2(ios)")
        elif cmd == LC_VERSION_MIN_MACOSX:
            ver, sdk = struct.unpack_from("<II", data, off + 8)
            print(f"LC_VERSION_MIN_MACOSX: {ver_tuple(ver)} -> converting to IPHONEOS")
            # rewrite cmd to LC_VERSION_MIN_IPHONEOS keeping versions
            struct.pack_into("<I", data, off, 0x25)
            changed += 1
        off += cmdsize
    if changed == 0:
        print("nothing to patch (already iOS or no version commands)")
    with open(path, "wb") as f:
        f.write(data)
    print(f"patched {changed} load command(s) in {path} ({len(data)} bytes)")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
