"""Synthetic geometry-only fixtures, never actual native execution."""
import hashlib
import importlib.util
from pathlib import Path
import struct
import unittest

spec = importlib.util.spec_from_file_location("geometry", Path(__file__).with_name("verify_geometry.py"))
g = importlib.util.module_from_spec(spec)
spec.loader.exec_module(g)


def elf(kind, machine, align, *, offset=0, va=0, filesz=512,
        memsz=512, phnum=1, phoff=None, phsize=None):
    eh, ph = (52,32) if kind == 1 else (64,56)
    data = bytearray(1024)
    data[:7] = b"\x7fELF" + bytes((kind,1,1))
    hdr = "<HHIIIIIHHHHHH" if kind == 1 else "<HHIQQQIHHHHHH"
    struct.pack_into(hdr, data, 16, 3,machine,1,0,
                     eh if phoff is None else phoff,0,0,eh,
                     ph if phsize is None else phsize,phnum,0,0,0)
    if kind == 1:
        struct.pack_into("<8I", data, eh, 1,offset,va,0,filesz,memsz,5,align)
    else:
        struct.pack_into("<2I6Q", data, eh, 1,5,offset,va,0,filesz,memsz,align)
    return bytes(data)


def macho(*, platform=2, minimum=15<<16, sdk=26<<16, duplicate=False,
          segment_fileoff=0, segment_filesize=512, segment_vmsize=4096,
          subtype=0, buildsize=24, section=None, legacy=False):
    build = struct.pack("<6I", 0x32,buildsize,platform,minimum,sdk,0)
    if duplicate:
        build += build
    if legacy:
        build += struct.pack("<4I", 0x25,16,minimum,sdk)
    segname = b"__TEXT".ljust(16,b"\0")
    seg = struct.pack("<2I16s4Q4I", 0x19,72+(80 if section else 0),
                      segname,0,segment_vmsize,segment_fileoff,segment_filesize,
                      5,5,1 if section else 0,0)
    if section:
        addr,length,fileoff,align,flags = section
        seg += struct.pack("<16s16sQQ8I",b"__text".ljust(16,b"\0"),segname,
                           addr,length,fileoff,align,0,0,flags,0,0,0)
    commands = build + seg
    count = 2 + int(duplicate) + int(legacy)
    hdr = struct.pack("<8I",0xfeedfacf,0x0100000C,subtype,6,count,len(commands),0,0)
    return (hdr + commands).ljust(1024,b"\0")


class StaticGeometryTests(unittest.TestCase):
    def test_elf_exact_target_geometries(self):
        for kind,machine,page in ((1,40,4096),(2,183,16384),(2,62,16384)):
            with self.subTest(machine=machine):
                g.elf_geometry(elf(kind,machine,page),kind,machine,page)

    def test_elf_false_class_machine_endian_type(self):
        data = elf(2,183,16384)
        wrong_endian = bytearray(data); wrong_endian[5] = 2
        wrong_type = bytearray(data); wrong_type[16] = 2
        for row,kind,machine in ((data,1,40),(data,2,62),(wrong_endian,2,183),(wrong_type,2,183)):
            with self.subTest(kind=kind,machine=machine):
                with self.assertRaises(ValueError):
                    g.elf_geometry(row,kind,machine,16384)

    def test_elf_short_table_bad_count_entry_and_bounds(self):
        for data in (elf(2,183,16384)[:80], elf(2,183,16384,phnum=0),
                     elf(2,183,16384,phnum=65535), elf(2,183,16384,phoff=(1<<64)-8),
                     elf(2,183,16384,phsize=55), elf(2,183,16384,filesz=2048,memsz=2048),
                     elf(2,183,16384,filesz=512,memsz=511)):
            with self.assertRaises(ValueError):
                g.elf_geometry(data,2,183,16384)

    def test_elf_64_four_k_alignment_or_bad_geometry_refused(self):
        for data in (elf(2,183,4096),elf(2,183,12288),elf(2,183,16384,va=4096),
                     elf(2,183,16384,offset=8),elf(2,183,16384,memsz=0)):
            with self.assertRaises(ValueError):
                g.elf_geometry(data,2,183,16384)

    def test_elf_duplicate_load_overlap(self):
        data = bytearray(elf(2,183,16384,phnum=2))
        data[120:176]=data[64:120]
        with self.assertRaises(ValueError):
            g.elf_geometry(data,2,183,16384)

    def test_macho_device_target_and_fileless_section(self):
        g.ios_geometry(macho())
        g.ios_geometry(macho(minimum=14<<16,section=(256,32,256,4,0)))
        g.ios_geometry(macho(section=(1024,32,0,4,1)))

    def test_macho_simulator_duplicate_legacy_or_high_minos(self):
        for data in (macho(platform=7),macho(duplicate=True),macho(legacy=True),
                     macho(minimum=(15<<16)+1),macho(minimum=0),macho(minimum=1,sdk=1),
                     macho(minimum=1,sdk=26<<16),macho(sdk=1),macho(sdk=14<<16),macho(subtype=2)):
            with self.assertRaises(ValueError):
                g.ios_geometry(data)

    def test_macho_truncation_segment_and_section_bounds(self):
        for data in (macho()[:100],macho(buildsize=32),
                     macho(segment_fileoff=1000),macho(segment_filesize=1025),
                     macho(segment_vmsize=256),
                     macho(section=(4090,32,256,1,0)),
                     macho(section=(256,32,500,4,0)),
                     macho(section=(256,32,32,4,1)),
                     macho(section=(257,32,256,4,0))):
            with self.assertRaises(ValueError):
                g.ios_geometry(data)

    def test_hash_exact_before_parser(self):
        data = elf(2,183,16384)
        # Real target pin must reject this synthetic binary.
        with self.assertRaises(ValueError):
            g.verify_bytes(data,"android-arm64-v8a")
        key = "synthetic-only"
        g.TARGETS[key] = ("none",hashlib.sha256(data).hexdigest(),2,183,16384)
        try:
            g.verify_bytes(data,key)
            with self.assertRaises(ValueError):
                g.verify_bytes(data[:-1]+b"x",key)
        finally:
            del g.TARGETS[key]


if __name__ == "__main__":
    unittest.main()
