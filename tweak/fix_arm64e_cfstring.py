#!/usr/bin/env python3
"""
Convert arm64e __DATA_CONST,__cfstring chained bind fixups from unauthenticated
dyld_chained_ptr_arm64e_bind to Apple's authenticated dyld_chained_ptr_arm64e_auth_bind
(key=DA(2), addrDiv=1, diversity=0x6ae1 for ObjC isa).

Required when building arm64e Mach-O tweaks on Linux with upstream LLVM 20 + ld64,
because upstream LLVM 20 does not emit Apple's ObjC isa ptrauth relocations for CFStrings.
"""
import struct
import sys

FAT_MAGIC = 0xCAFEBABE
FAT_CIGAM = 0xBEBAFECA
MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_ARM64 = 0x0100000C
CPU_SUBTYPE_ARM64E = 2
LC_SEGMENT_64 = 0x19

ISA_DIVERSITY = 0x6AE1  # ptrauth_string_discriminator("isa")
KEY_DA = 2


def patch_slice(buf: bytearray, slice_off: int, slice_size: int) -> int:
    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, _ = struct.unpack_from(
        "<IIIIIIII", buf, slice_off
    )
    if magic != MH_MAGIC_64:
        raise ValueError(f"Unexpected Mach-O magic 0x{magic:x} at 0x{slice_off:x}")
    if cputype != CPU_TYPE_ARM64 or (cpusubtype & 0x00FFFFFF) != CPU_SUBTYPE_ARM64E:
        return 0

    patched = 0
    off = slice_off + 32
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", buf, off)
        if cmd == LC_SEGMENT_64:
            segname = buf[off + 8 : off + 24].split(b"\x00", 1)[0].decode("ascii", "ignore")
            nsects = struct.unpack_from("<I", buf, off + 64)[0]
            if segname == "__DATA_CONST":
                sect_off = off + 72
                for _ in range(nsects):
                    sectname = buf[sect_off : sect_off + 16].split(b"\x00", 1)[0].decode("ascii", "ignore")
                    _, sect_size, fileoff = struct.unpack_from("<QQI", buf, sect_off + 32)
                    if sectname == "__cfstring":
                        if sect_size % 32 != 0:
                            raise ValueError(f"Unexpected __cfstring size {sect_size}")
                        for entry_rel in range(0, sect_size, 32):
                            pos = slice_off + fileoff + entry_rel
                            val = struct.unpack_from("<Q", buf, pos)[0]
                            auth = (val >> 63) & 1
                            bind = (val >> 62) & 1
                            if bind != 1:
                                raise ValueError(f"Expected bind=1 at __cfstring+0x{entry_rel:x}, got 0x{val:016x}")
                            if auth == 1:
                                continue
                            ordinal = val & 0xFFFF
                            next_field = val & (0x7FF << 51)
                            new_val = (
                                (1 << 63)
                                | (1 << 62)
                                | next_field
                                | (KEY_DA << 49)
                                | (1 << 48)
                                | (ISA_DIVERSITY << 32)
                                | ordinal
                            )
                            struct.pack_into("<Q", buf, pos, new_val)
                            patched += 1
                    sect_off += 80
        off += cmdsize
    return patched


def main() -> int:
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <dylib_path>", file=sys.stderr)
        return 2
    path = sys.argv[1]
    with open(path, "rb") as f:
        buf = bytearray(f.read())

    magic_be = struct.unpack_from(">I", buf, 0)[0]
    total_patched = 0
    if magic_be == FAT_MAGIC:
        nfat = struct.unpack_from(">I", buf, 4)[0]
        for i in range(nfat):
            cputype, cpusubtype, offset, size, align = struct.unpack_from(">IIIII", buf, 8 + i * 20)
            if cputype == CPU_TYPE_ARM64 and (cpusubtype & 0x00FFFFFF) == CPU_SUBTYPE_ARM64E:
                total_patched += patch_slice(buf, offset, size)
    else:
        total_patched += patch_slice(buf, 0, len(buf))

    if total_patched > 0:
        with open(path, "wb") as f:
            f.write(buf)
        print(f"[fix_arm64e_cfstring] Patched {total_patched} __cfstring isa auth_bind entries in {path}")
    else:
        print(f"[fix_arm64e_cfstring] 0 unpatched entries in {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
