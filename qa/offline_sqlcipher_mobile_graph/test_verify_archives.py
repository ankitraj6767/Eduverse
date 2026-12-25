"""Offline synthetic tests only; no package execution/network."""
import gzip
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import tarfile
import unittest

spec = importlib.util.spec_from_file_location("witness", Path(__file__).with_name("verify_archives.py"))
witness = importlib.util.module_from_spec(spec)
spec.loader.exec_module(witness)


def fixture(entries):
    output = io.BytesIO()
    with tarfile.open(fileobj=output, mode="w", format=tarfile.USTAR_FORMAT) as archive:
        for name, content, symlink in entries:
            member = tarfile.TarInfo(name)
            if symlink:
                member.type = tarfile.SYMTYPE
                member.linkname = "elsewhere"
                archive.addfile(member)
            else:
                member.size = len(content)
                archive.addfile(member, io.BytesIO(content))
    return gzip.compress(output.getvalue())


class ArchiveTests(unittest.TestCase):
    def test_closed_metadata(self):
        raw = fixture([("pubspec.yaml", b"name: sample\nversion: 1.2.3\n", False),
                       ("LICENSE", b"Synthetic license test only", False),
                       ("hook/build.dart", b"not executed", False)])
        result = witness.archive_metadata(raw,"sample","1.2.3",hashlib.sha256(raw).hexdigest())
        self.assertEqual(set(result["legalFiles"]), {"LICENSE"})
        self.assertEqual(result["possibleNativeHookPaths"], ["hook/build.dart"])
        self.assertNotIn("Synthetic license test only", str(result))

    def test_refuses_malformed_or_unverified(self):
        base = [("pubspec.yaml", b"name: sample\nversion: 1.2.3\n", False),
                ("LICENSE", b"synthetic", False)]
        for entries in (base + [("LICENSE", b"duplicate", False)],
                        base + [("../escape", b"x", False)],
                        base + [("link", b"", True)],
                        [("pubspec.yaml", b"name: wrong\nversion: 1.2.3\n", False),base[1]],
                        base[:1]):
            raw = fixture(entries)
            with self.assertRaises(ValueError):
                witness.archive_metadata(raw,"sample","1.2.3",hashlib.sha256(raw).hexdigest())
        raw = fixture(base)
        with self.assertRaises(ValueError):
            witness.archive_metadata(raw,"sample","1.2.3","0"*64)


    def test_matching_hash_malformed_framing_and_alternate_yaml(self):
        base = [("pubspec.yaml", b"name: sample\nversion: 1.2.3\n", False),
                ("LICENSE", b"synthetic", False)]
        raw = gzip.decompress(fixture(base))
        for malformed in (raw + b"X"*512, raw + raw, raw[:2048],
                          raw[:2048] + b"X"*512 + raw[2560:]):
            packed = gzip.compress(malformed)
            with self.assertRaises(ValueError):
                witness.archive_metadata(packed,"sample","1.2.3",hashlib.sha256(packed).hexdigest())
        # Create raw malformed directory spelling and recompute the tar
        # checksum so the rejection is not merely a checksum mismatch.
        original = bytearray(raw)
        offset = 2048
        member = tarfile.TarInfo("dir")
        member.type = tarfile.DIRTYPE
        block = bytearray(member.tobuf(format=tarfile.USTAR_FORMAT))
        for spelling in (b"dir//", b"dir//nested", b"dir/./nested"):
            changed = bytearray(block)
            changed[:100] = spelling.ljust(100, b"\0")
            changed[148:156] = b"        "
            changed[148:156] = ("%06o\0 " % sum(changed)).encode("ascii")
            malformed = bytes(original[:offset]) + bytes(changed) + bytes(original[offset:])
            packed = gzip.compress(malformed)
            with self.assertRaises(ValueError):
                witness.archive_metadata(packed,"sample","1.2.3",hashlib.sha256(packed).hexdigest())
        for content in (b"name: sample\n  extra\nversion: 1.2.3\n",
                        b"name: sample\nversion: 1.2.3\n  extra\n"):
            packed = fixture([("pubspec.yaml",content,False),base[1]])
            with self.assertRaises(ValueError):
                witness.archive_metadata(packed,"sample","1.2.3",hashlib.sha256(packed).hexdigest())
        concatenated = fixture(base) + gzip.compress(b"\0"*512)
        with self.assertRaises(ValueError):
            witness.archive_metadata(concatenated,"sample","1.2.3",hashlib.sha256(concatenated).hexdigest())
        for extra in (b'"name": wrong\n', b'name : wrong\n', b"'version': 2.0.0\n",
                      b"name: wrong\n", b"---\n"):
            entries = [("pubspec.yaml", base[0][1]+extra,False),base[1]]
            packed = fixture(entries)
            with self.assertRaises(ValueError):
                witness.archive_metadata(packed,"sample","1.2.3",hashlib.sha256(packed).hexdigest())


    def test_fixed_metadata_diagnostic_categories(self):
        raw = fixture([("pubspec.yaml", b"name: sample\nversion: 1.2.3\n", False),
                       ("LICENSE", b"Synthetic license", False)])
        expanded = bytearray(gzip.decompress(raw))
        expanded[257:265] = b"unknown!"
        # Unsupported header is refused before any extraction, regardless of
        # its checksum. SHA is recomputed so this reaches the metadata parser.
        malformed = gzip.compress(expanded)
        with self.assertRaises(witness.ArchiveRefusal) as err:
            witness.archive_metadata(malformed, "sample", "1.2.3", hashlib.sha256(malformed).hexdigest())
        self.assertEqual(err.exception.category, "TAR_MAGIC")
        self.assertIn(err.exception.category, witness.ARCHIVE_DIAGNOSTIC_CATEGORIES)
        self.assertEqual(str(err.exception), "archive/graph witness refused")
        with self.assertRaises(witness.ArchiveRefusal) as err:
            witness.pubspec_identity(b"name: wrong\nversion: 1.2.3\n", "sample", "1.2.3")
        self.assertEqual(err.exception.category, "PUBSPEC_IDENTITY")
        self.assertNotIn("wrong", str(err.exception))


    def test_plain_gnu_regular_and_directory_only(self):
        output = io.BytesIO()
        with tarfile.open(fileobj=output, mode="w", format=tarfile.GNU_FORMAT) as archive:
            directory = tarfile.TarInfo("docs/")
            directory.type = tarfile.DIRTYPE
            archive.addfile(directory)
            for name, data in (("pubspec.yaml", b"name: sample\nversion: 1.2.3\n"),
                               ("LICENSE", b"Synthetic legal metadata"),
                               ("docs/notice.txt", b"Synthetic nested notice")):
                member = tarfile.TarInfo(name)
                member.size = len(data)
                archive.addfile(member, io.BytesIO(data))
        plain = output.getvalue()
        self.assertEqual(plain[257:265], b"ustar  \x00")
        raw = gzip.compress(plain)
        result = witness.archive_metadata(raw, "sample", "1.2.3", hashlib.sha256(raw).hexdigest())
        self.assertEqual(set(result["legalFiles"]), {"LICENSE", "docs/notice.txt"})
        # All these mutations retain a valid header checksum and archive hash;
        # they must still fail the restricted format/type/extra/path controls.
        def reject(offset, data, expected):
            changed = bytearray(plain)
            changed[offset:offset+len(data)] = data
            changed[148:156] = b"        "
            changed[148:156] = ("%06o\0 " % sum(changed[:512])).encode("ascii")
            packed = gzip.compress(changed)
            with self.assertRaises(witness.ArchiveRefusal) as failure:
                witness.archive_metadata(packed, "sample", "1.2.3", hashlib.sha256(packed).hexdigest())
            self.assertEqual(failure.exception.category, expected)
        for kind in (b"L", b"K", b"S", b"x", b"g", b"V", b"M"):
            reject(156, kind, "TAR_TYPE")
        for offset in (345, 369, 386, 482, 483, 511):
            reject(offset, b"1", "TAR_GNU_EXTENSION")
        reject(257, b"ustar  X", "TAR_MAGIC")
        reject(0, b"docs//".ljust(100, b"\0"), "TAR_RAW_PATH")


    def test_exact_observed_noncanonical_version_only(self):
        # Synthetic USTAR regular/directory records with an actual prefix
        # split, then change only version bytes and recalculate checksum.
        output = io.BytesIO()
        long_path = "docs/" + "a"*95 + "/notice.txt"
        with tarfile.open(fileobj=output, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            directory = tarfile.TarInfo("docs/")
            directory.type = tarfile.DIRTYPE
            archive.addfile(directory)
            for name, data in (("pubspec.yaml", b"name: sample\nversion: 1.2.3\n"),
                               ("LICENSE", b"Synthetic legal metadata"),
                               (long_path, b"Synthetic nested notice")):
                member = tarfile.TarInfo(name)
                member.size = len(data)
                archive.addfile(member, io.BytesIO(data))
        def checksum(block):
            block[148:156] = b"        "
            block[148:156] = ("%06o\0 " % sum(block)).encode("ascii")
        raw = bytearray(output.getvalue())
        offset = 0
        while any(raw[offset:offset+512]):
            header = bytearray(raw[offset:offset+512])
            size = int(header[124:136].strip(b"\0 "),8)
            header[257:265] = b"ustar\x000 "
            checksum(header)
            raw[offset:offset+512] = header
            offset += 512 + ((size+511)//512)*512
        packed = gzip.compress(raw)
        result = witness.archive_metadata(packed, "sample", "1.2.3", hashlib.sha256(packed).hexdigest())
        self.assertEqual(set(result["legalFiles"]), {"LICENSE", long_path})
        # Matching compressed hash cannot excuse a wrong raw checksum.
        invalid_checksum = bytearray(raw)
        invalid_checksum[148:156] = b"000000\x00 "
        bad = gzip.compress(invalid_checksum)
        with self.assertRaises(witness.ArchiveRefusal) as failure:
            witness.archive_metadata(bad, "sample", "1.2.3", hashlib.sha256(bad).hexdigest())
        self.assertEqual(failure.exception.category, "TAR_CHECKSUM")
        def reject(offset, data, expected):
            changed = bytearray(raw)
            header = changed[:512]
            header[offset:offset+len(data)] = data
            checksum(header)
            changed[:512] = header
            malformed = gzip.compress(changed)
            with self.assertRaises(witness.ArchiveRefusal) as failure:
                witness.archive_metadata(malformed, "sample", "1.2.3", hashlib.sha256(malformed).hexdigest())
            self.assertEqual(failure.exception.category, expected)
        for version in (b"ustar\x0001", b"ustar\x000\x00", b"ustar\x00  ", b"ustar\x001 "):
            reject(257, version, "TAR_MAGIC")
        for kind in (b"K", b"S", b"x", b"g", b"V", b"M"):
            reject(156, kind, "TAR_TYPE")
        reject(156, b"L", "TAR_LONGNAME")
        reject(345, b"..".ljust(155, b"\0"), "TAR_RAW_PATH")
        reject(500, b"X", "TAR_HEADER_FIELD")


    def test_exact_observed_longname_shapes_and_refusals(self):
        def block(name, kind, size):
            member = tarfile.TarInfo(name)
            member.type = kind
            member.size = size
            raw = bytearray(member.tobuf(format=tarfile.USTAR_FORMAT))
            raw[257:265] = b"ustar\x000 "
            return raw
        def checksum(raw):
            raw[148:156] = b"        "
            raw[148:156] = ("%06o\0 " % sum(raw)).encode("ascii")
            return bytes(raw)
        def padded(data):
            return data + b"\0"*((-len(data))%512)
        def extension(path, *, payload=None, raw_name=None, prefix=None, pad_fault=False,
                      chained=False, following_kind=b"0", following_magic=None):
            payload = path if payload is None else payload
            header = block("././@LongLink", b"L", len(payload))
            payload_block = bytearray(padded(payload))
            if pad_fault:
                payload_block[-1] = 1
            following = block("placeholder", following_kind, 0 if following_kind==b"5" else 1)
            following[:100] = path[:99]+b"\0" if raw_name is None else raw_name
            if prefix is not None:
                following[345:500] = prefix
            if following_magic is not None:
                following[257:265] = following_magic
            first = checksum(header) + bytes(payload_block)
            data = b"" if following_kind==b"5" else padded(b"x")
            return first + (first if chained else b"") + checksum(following) + data
        base = gzip.decompress(fixture([("pubspec.yaml", b"name: sample\nversion: 1.2.3\n",False),
                                        ("LICENSE",b"Synthetic license",False)]))
        prefix = base[:2048]
        def packed(record):
            return gzip.compress(prefix + record + b"\0"*1024)
        def verify(record):
            raw = packed(record)
            return witness.archive_metadata(raw,"sample","1.2.3",hashlib.sha256(raw).hexdigest())
        for n in (100,101,150):
            effective = (b"d/" + b"a"*(n-2))
            for kind in (b"0",b"5"):
                verify(extension(effective,following_kind=kind))
        # 99-byte field is a fixed placeholder, not a general prefix.
        effective = b"d/" + b"a"*120
        for record in (
            extension(effective, raw_name=b"z"+effective[1:99]+b"\0"),
            extension(effective, raw_name=effective[:98]+b"\0\0"),
            extension(b"a"*99,raw_name=b"a"*99+b"\0"),
            extension(effective, payload=effective[:20]+b"\0"+effective[21:]),
            extension(effective, payload=effective+b"\0"),
            extension(b"a"*512),
            extension(effective,pad_fault=True),
            extension(effective,chained=True),
            extension(effective,following_kind=b"K"),
            extension(effective,following_magic=b"ustar\x0000"),
            extension(effective,prefix=b"x".ljust(155,b"\0")),
            extension(b"../"+b"a"*110),
            extension(b"/"+b"a"*110),
            extension(b"d//"+b"a"*110),
        ):
            with self.assertRaises(ValueError):
                verify(record)

    def test_exact_identity_inline_comments_only(self):
        for content in (b"name: sample # note\nversion: 1.2.3 # note\n",
                        b"name: 'sample' # note\nversion: \"1.2.3\" # note\n"):
            witness.pubspec_identity(content,"sample","1.2.3")
        for content in (b"name: sample#wrong\nversion: 1.2.3\n",
                        b"name: sample\nversion: 1.2.3#wrong\n",
                        b"name: sample\nversion: wrong # 1.2.3\n",
                        b"name: sample\nversion: 1.2.3 # note\n  extra\n",
                        b"name: sample\n\"version\": 1.2.3 # note\n",
                        b"name: sample\nversion : 1.2.3 # note\n",
                        b"name: sample\nversion: 1.2.3 # note\nversion: 1.2.3\n"):
            with self.assertRaises(ValueError):
                witness.pubspec_identity(content,"sample","1.2.3")


class GraphTests(unittest.TestCase):
    def fixture(self):
        direct = [name for name,row in witness.ROWS.items() if row[0] != "transitive"]
        transitive = [name for name,row in witness.ROWS.items() if row[0] == "transitive"]
        rows = [{"name":witness.ROOT,"version":"0.1.0+1","kind":"root","source":"root","dependencies":direct}]
        for name,row in witness.ROWS.items():
            rows.append({"name":name,"version":row[2],"source":row[1],
                         "kind":{"direct main":"direct","direct dev":"dev","transitive":"transitive"}[row[0]],
                         "dependencies":transitive if name == direct[0] else []})
        return {"root":witness.ROOT,"packages":rows}

    def test_exact_closed_reachable_graph(self):
        self.assertEqual(len(witness.graph_metadata(json.dumps(self.fixture()).encode())),85)

    def test_graph_refuses_mutations(self):
        for fault in ("duplicate","unknown","kind","version","root","unreachable","duplicate-edge"):
            graph = self.fixture()
            rows = graph["packages"]
            if fault == "duplicate": rows[-1] = dict(rows[1])
            if fault == "unknown": rows[-1]["name"] = "unknown"
            if fault == "kind": rows[1]["kind"] = "root"
            if fault == "version": rows[1]["version"] = "0.0.0"
            if fault == "root": graph["root"] = "unknown"
            if fault == "unreachable":
                next(row for row in rows[1:] if row["dependencies"])["dependencies"] = []
            if fault == "duplicate-edge":
                rows[0]["dependencies"].append(rows[0]["dependencies"][0])
            with self.assertRaises(ValueError):
                witness.graph_metadata(json.dumps(graph).encode())


if __name__ == "__main__":
    unittest.main()
