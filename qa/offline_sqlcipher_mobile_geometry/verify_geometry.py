"""QA-only static geometry of exact attested mobile SQLCipher native assets.

No target loading, package/toolchain invocation, extraction, product copy or
device claim. The separate reviewed host control must machine-verify both
prior qualification receipts and frozen input pins before this entry point.
"""
import hashlib
import os
from pathlib import Path
import stat
import struct
import sys

MAX_BYTES = 12_000_000
MAX_COUNT = 1024
MAX_U64 = (1 << 64) - 1
TARGETS = {
    "android-armeabi-v7a": ("libsqlcipher4.arm.android.so",
        "05a19f280abf1826efde2a2bf137ff96fc4d580a8ae069e2e6b6bad30ec9b020", 1, 40, 4096),
    "android-arm64-v8a": ("libsqlcipher4.arm64.android.so",
        "3bf44cf74b12b0fca8d03db67b8c9f1698cdc88f0459cc4543837669888fe44e", 2, 183, 16384),
    "android-x86_64": ("libsqlcipher4.x64.android.so",
        "a0754b0ea73603beb5361c90c4b91e5386cfec2244506e4da3c9a707b14dec12", 2, 62, 16384),
    "ios-device-arm64": ("libsqlcipher4.arm64.ios.dylib",
        "e5946fbb87eef722357928c488814e27f495f2d1ac2811e6763dae5f8a190652", 0, 0, 0),
}
# Exact immutable evidence to bind in the separate one-use control, not an
# assertion that these receipts have been verified by this standalone script.
PRIOR_TARGET = (51779708026, 160076055451, "dfbbcc06fb688ab92dddbcd771ea22c065f6f177")
PRIOR_ARCHIVE = (51818853537, 160200827869, "92cea91926511f7c27593046c1a7979c4094f61d")
ARCHIVE_SUMMARY_SHA = "1e767d0ab71e76a297dffcd18f63f94f428f7e18d702cfaeda6de6d42181d800"
PRODUCT_PINS = {
    "apps/mobile/pubspec.yaml": "abae1c342e05c9e14c8f65eaa7736f1086dbcf39",
    "apps/mobile/pubspec.lock": "f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57",
    "apps/mobile/android/app/build.gradle.kts": "128f5bc537fd08c9d3c437ff01e6dbe03685e364",
    "apps/mobile/android/settings.gradle.kts": "989ac5e463b472d59780570a3616e969e3a728f0",
    "apps/mobile/android/gradle/wrapper/gradle-wrapper.properties": "d094e3c4a0e99950c0fd1b2ec484c9600ef78e87",
    "apps/mobile/ios/Runner.xcodeproj/project.pbxproj": "48d5c0bf7c285b2ae8399113296311743644d8ba",
}
IOS_MAX_MINOS = 15 << 16


def require(ok):
    if not ok:
        raise ValueError("native static geometry refused")


def range_in(offset, size, limit):
    return 0 <= offset <= limit and 0 <= size <= limit - offset


def power_of_two(value):
    return value > 0 and value & (value - 1) == 0


def no_overlap(ranges):
    # Empty spans have no occupied bytes. A repeated or overlapping nonempty
    # segment span is ambiguous for this conservative preflight.
    spans = sorted((start, end) for start, end in ranges if end > start)
    return all(a[1] <= b[0] for a,b in zip(spans, spans[1:]))


def elf_geometry(data, elf_class, machine, page):
    require(0 < len(data) <= MAX_BYTES and elf_class in (1, 2))
    eh, ph, fmt, pfmt = ((52, 32, "<HHIIIIIHHHHHH", "<IIIIIIII")
                         if elf_class == 1 else
                         (64, 56, "<HHIQQQIHHHHHH", "<IIQQQQQQ"))
    require(len(data) >= eh and data[:7] == b"\x7fELF" + bytes((elf_class, 1, 1)))
    (kind, actual_machine, version, _, phoff, _, _, ehsize, phentsize,
     phnum, _, _, _) = struct.unpack_from(fmt, data, 16)
    require((kind, actual_machine, version, ehsize, phentsize) ==
            (3, machine, 1, eh, ph))
    require(1 <= phnum <= MAX_COUNT and phoff >= eh
            and phoff % (4 if elf_class == 1 else 8) == 0
            and range_in(phoff, ph * phnum, len(data)))
    limit = (1 << (32 if elf_class == 1 else 64)) - 1
    loads, file_ranges, memory_ranges = [], [], []
    for index in range(phnum):
        row = struct.unpack_from(pfmt, data, phoff + index * ph)
        if elf_class == 1:
            typ, off, va, _, filesz, memsz, flags, alignment = row
        else:
            typ, flags, off, va, _, filesz, memsz, alignment = row
        if typ == 0:  # PT_NULL has no interpreted segment.
            continue
        require(range_in(off, filesz, len(data)) and range_in(va, memsz, limit))
        if typ != 1:  # Only PT_LOAD specifies loader page geometry.
            continue
        require(memsz > 0 and filesz <= memsz and flags & ~7 == 0)
        require(power_of_two(alignment) and alignment >= page
                and off % alignment == va % alignment
                and off % page == va % page)
        loads.append((off, filesz, flags))
        file_ranges.append((off, off + filesz))
        memory_ranges.append((va, va + memsz))
    require(loads and no_overlap(file_ranges) and no_overlap(memory_ranges))
    require(any(off == 0 and size >= phoff + ph * phnum and flags & 4
                for off,size,flags in loads))
    require(any(size > 0 and flags & 1 for _,size,flags in loads))


def ios_geometry(data):
    require(32 <= len(data) <= MAX_BYTES and data[:4] == b"\xcf\xfa\xed\xfe")
    cpu, subtype, filetype, ncmds, cmdbytes, _, reserved = struct.unpack_from("<7I", data, 4)
    require(cpu == 0x0100000C and subtype in (0, 1)
            and filetype == 6 and reserved == 0)
    require(1 <= ncmds <= MAX_COUNT and cmdbytes % 8 == 0
            and range_in(32, cmdbytes, len(data)) and cmdbytes >= 8 * ncmds)
    end = 32 + cmdbytes
    offset, versions, segments = 32, [], []
    for _ in range(ncmds):
        require(range_in(offset, 8, end))
        cmd, size = struct.unpack_from("<II", data, offset)
        require(size >= 8 and size % 8 == 0 and range_in(offset, size, end))
        if cmd == 0x32:  # LC_BUILD_VERSION, iOS device only.
            require(size >= 24)
            platform, minimum, sdk, tools = struct.unpack_from("<4I", data, offset + 8)
            require(size == 24 + tools * 8 and tools <= MAX_COUNT
                    and platform == 2 and 0 < minimum <= IOS_MAX_MINOS
                    and minimum >> 16 > 0 and sdk >> 16 > 0
                    and sdk >= minimum)
            versions.append(minimum)
        elif cmd in (0x1, 0x24, 0x25, 0x2F, 0x30):  # Legacy alternative platform/minOS.
            require(False)
        elif cmd == 0x19:  # LC_SEGMENT_64.
            require(size >= 72)
            name, va, vm, off, fs, maxprot, initprot, nsect, _ = struct.unpack_from(
                "<16s4Q4I", data, offset + 8)
            require(nsect <= MAX_COUNT and size == 72 + 80 * nsect
                    and fs <= vm and range_in(off, fs, len(data))
                    and range_in(va, vm, MAX_U64)
                    and maxprot & ~7 == 0 and initprot & ~maxprot == 0)
            for j in range(nsect):
                at = offset + 72 + 80 * j
                _, segname, addr, length, fileoff, align, reloc, nreloc, flags, _, _, _ = (
                    struct.unpack_from("<16s16sQQ8I", data, at))
                require(segname == name and align <= 31 and addr >= va
                        and range_in(addr - va, length, vm)
                        and addr % (1 << align) == 0
                        and (nreloc == 0 or range_in(reloc, nreloc * 8, len(data))))
                if flags & 0xff in (1, 0x0C, 0x12):  # Zero-fill fileless sections.
                    require(fileoff == 0)
                else:
                    require(fileoff >= off and range_in(fileoff - off, length, fs))
            segments.append((va, vm, off, fs, initprot))
        offset += size
    require(offset == end and len(versions) == 1 and segments)
    require(no_overlap([(va, va + vm) for va,vm,_,_,_ in segments])
            and no_overlap([(off, off + fs) for _,_,off,fs,_ in segments]))
    require(any(off == 0 and fs >= end and prot & 5 == 5 for _,_,off,fs,prot in segments))
    require(any(fs > 0 and prot & 4 for _,_,_,fs,prot in segments))


def verify_bytes(data, target):
    require(target in TARGETS)
    _, digest, kind, machine, page = TARGETS[target]
    require(0 < len(data) <= MAX_BYTES and hashlib.sha256(data).hexdigest() == digest)
    if kind:
        elf_geometry(data, kind, machine, page)
    else:
        ios_geometry(data)


def git_blob(data):
    return hashlib.sha1(f"blob {len(data)}\0".encode("ascii") + data).hexdigest()


def read_plain(path, limit):
    # No path aliases/symlink redirects, unbounded reads, or extracted data.
    require(path.is_absolute() and path.resolve(strict=True) == path
            and not path.is_symlink())
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(stream.fileno())
        require(stat.S_ISREG(info.st_mode) and 0 < info.st_size <= limit)
        data = stream.read(limit + 1)
        require(len(data) == info.st_size)
    return data


def main(private, repository):
    require(private.is_absolute() and private.resolve(strict=True) == private
            and private.is_dir() and stat.S_IMODE(private.stat().st_mode) & 0o077 == 0)
    require(repository.is_absolute() and repository.resolve(strict=True) == repository
            and repository.is_dir() and private != repository
            and private not in repository.parents and repository not in private.parents)
    for path, digest in PRODUCT_PINS.items():
        require(git_blob(read_plain(repository / path, 2_000_000)) == digest)
    require({entry.name for entry in private.iterdir()} == {row[0] for row in TARGETS.values()})
    for target, row in TARGETS.items():
        verify_bytes(read_plain(private / row[0], MAX_BYTES), target)
        print("NATIVE_STATIC_GEOMETRY_VERIFIED " + target, flush=True)
    for path, digest in PRODUCT_PINS.items():
        require(git_blob(read_plain(repository / path, 2_000_000)) == digest)
    # Final qualification marker belongs to outer strict cleanup control only.
    print("NATIVE_STATIC_GEOMETRY_INPUTS_COMPLETE four exact artifacts; no runtime or packaging claim.")


if __name__ == "__main__":
    try:
        require(len(sys.argv) == 3)
        main(Path(sys.argv[1]), Path(sys.argv[2]))
    except Exception:
        sys.exit("Native static geometry refused; no qualification claim.")
