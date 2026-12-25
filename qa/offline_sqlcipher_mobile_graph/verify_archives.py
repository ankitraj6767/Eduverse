"""QA-only verified archive metadata inventory. Never executes package code."""
import argparse
import zlib
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import sys
import tarfile
import unicodedata

LOCK_SHA = "08dec7102ad2ea4ea9a8f7f6d08080ae4ce7f212d93f8d01d1939034033f219b"
LOCK_RUN = 51786695990
LOCK_JOB = 160098362513
LOCK_TRIGGER = "ff46abe61afcf7aa48653d0ac93b022dbd80bcdd"
LOCK_SOURCE = "4011286ba726fc323850af43815f64328ad9d576"
LOCK_TREE = "5ca4e31d3a5208fac66a9cc3c4d91fe782119a13"
ROWS = {"args":["transitive","hosted","2.7.0","d0481093c50b1da8910eb0bb301626d4d8eb7284aa739614d2b394ee09e3ea04"],"async":["transitive","hosted","2.13.1","e2eb0491ba5ddb6177742d2da23904574082139b07c1e33b8503b9f46f3e1a37"],"boolean_selector":["transitive","hosted","2.1.2","8aab1771e1243a5063b8b0ff68042d67334e3feab9e95b9490f9a6ebf73b42ea"],"characters":["transitive","hosted","1.4.1","faf38497bda5ead2a8c7615f4f7939df04333478bf32e4173fcb06d428b5716b"],"clock":["transitive","hosted","1.1.3","e51d50bca3217c9a9fa2b41a30e4a38971133f5f9ec7a3d57bae095007f1d28e"],"code_assets":["transitive","hosted","2.2.0","1ef22a0be3af9370bd9481ac76db114db92bfe75d5ca2b2d7bc911764478a4d9"],"collection":["transitive","hosted","1.19.1","2f5709ae4d3d59dd8f7cd309b4e023046b57d8a6c82130785d2b0e5868084e76"],"convert":["transitive","hosted","3.1.2","b30acd5944035672bc15c6b7a8b47d773e41e2f17de064350988c5d02adb1c68"],"crypto":["direct main","hosted","3.0.8","e3626ae6270383c9e3a549f34c9e4cd26c09ae6a9adaab2bf4737a00340efdc4"],"cupertino_ui":["transitive","hosted","1.1.7","c3eaf7f5bdfee36deb0b14a4cbf7602f1b6b8d8b8576b81f38fc08c25881c94c"],"dio":["direct main","hosted","5.11.1","852ec3b48cc431ac04fff978413c541502b67ffc3e26921e74e3d994694192c1"],"dio_web_adapter":["transitive","hosted","2.2.2","3a1b2cd7be71086f38504956e3ebcd2837288d231ff454bafa78021244102bfc"],"drift":["direct main","hosted","2.36.0","3b39fd2295fde089c0f7d7d5798ff53b75eea8155c808d9b37a345a1c0123f8d"],"fake_async":["transitive","hosted","1.3.3","5368f224a74523e8d2e7399ea1638b37aecfca824a3cc4dfdf77bf1fa905ac44"],"ffi":["transitive","hosted","2.2.0","6d7fd89431262d8f3125e81b50d3847a091d846eafcd4fdb88dd06f36d705a45"],"ffi_leak_tracker":["transitive","hosted","0.1.2","4093d4ef9ca06ffe2786e73bfb25e22aa92112b9bb4ec941f11e3e6b61489a97"],"file":["transitive","hosted","7.0.1","a3b4f84adafef897088c160faf7dfffb7696046cb13ae90b508c2cbc95d3b8d4"],"fixnum":["transitive","hosted","1.1.1","b6dc7065e46c974bc7c5f143080a6764ec7a4be6da1285ececdc37be96de53be"],"flutter":["direct main","sdk","0.0.0",None],"flutter_appauth":["direct main","hosted","13.1.0","0508c98ac15392bf572060d042ea0f52f3a92c42ebdd909867110e667c810e24"],"flutter_appauth_platform_interface":["transitive","hosted","13.1.0","69dd2ab937a995e17428173bcbf97a11ca5be568f6e2518c3fcf28afb5a7148c"],"flutter_lints":["direct dev","hosted","6.0.0","3105dc8492f6183fb076ccf1f351ac3d60564bff92e20bfc4af9cc1651f4e7e1"],"flutter_localizations":["transitive","sdk","0.0.0",None],"flutter_riverpod":["direct main","hosted","3.5.0","2ae1a93a868ae5f2d5358f521a4bfae0da7a3bfe77a60515ab5c28953b50557f"],"flutter_secure_storage":["direct main","hosted","11.2.0","d4e1fb6b2cb524868929e78dc0282fa000554b22060fb53789dc481c9fc95bb8"],"flutter_secure_storage_darwin":["transitive","hosted","0.4.3","a031ceac9b070e62ef183cd7f7d1a8798ebde402d5049f0fe6eb3a51bd797a21"],"flutter_secure_storage_linux":["transitive","hosted","3.0.3","caa75bd78f017422912e3a904933113b2428eb79f981ac37acd2dd2a700458ea"],"flutter_secure_storage_platform_interface":["transitive","hosted","2.1.1","64951127f001f546891c86f414972bf49ef2c4c8a4c92c65f5790cc0c9100045"],"flutter_secure_storage_web":["transitive","hosted","2.1.1","073a62b3aeb866ab4ce795f960413948e51e5a42a9b0c8333b6daf5bb3208a1c"],"flutter_secure_storage_windows":["transitive","hosted","4.2.2","471951813a97006d899db4948acc654a4f28c440083ea08178935ce20b173ec1"],"flutter_test":["direct dev","sdk","0.0.0",None],"flutter_web_plugins":["transitive","sdk","0.0.0",None],"glob":["transitive","hosted","2.2.0","218aeb56050c714f62a3182775320dfa04602b55074873e24e31bbd39bda96fb"],"go_router":["direct main","hosted","18.1.4","d4105f50c438c37d0d1372b1fbf1617fe9be398b559fa29d2067756ebbd42b69"],"hooks":["transitive","hosted","2.2.0","eaac480a35ec0814146c2c48d96aaa829e0e44a7662c88ae84c9edf4bc35651f"],"http_parser":["transitive","hosted","4.1.2","178d74305e7866013777bab2c3d8726205dc5a4dd935297175b19a23a2e66571"],"intl":["transitive","hosted","0.20.3","1ca20c894b1717686a2319b8548763d812bc0aabdac580420a44c5178c57a867"],"jni":["transitive","hosted","1.2.1","19764f78f6b9e0d40f6395b04649d1046eb57f5ccf05afce50cc63e5a82777b0"],"jni_flutter":["transitive","hosted","1.1.0","586594ad345b403bda8a794b0b8a9e34298238b86c2a7d7f15160b092fe9ef3d"],"jni_util":["transitive","hosted","1.0.0","1ba86da04a5f2bf18fde2edb235587e70c5b0fc5bd4ba955f46b00942c3fc35f"],"leak_tracker":["transitive","hosted","11.0.2","33e2e26bdd85a0112ec15400c8cbffea70d0f9c3407491f672a2fad47915e2de"],"leak_tracker_flutter_testing":["transitive","hosted","3.0.10","1dbc140bb5a23c75ea9c4811222756104fbcd1a27173f0c34ca01e16bea473c1"],"leak_tracker_testing":["transitive","hosted","3.0.2","8d5a2d49f4a66b49744b23b018848400d23e54caf9463f4eb20df3eb8acb2eb1"],"lints":["transitive","hosted","6.1.0","12f842a479589fea194fe5c5a3095abc7be0c1f2ddfa9a0e76aed1dbd26a87df"],"listen":["transitive","hosted","1.0.1","47501a08016a43fcad79252439d723f50f14f88fa7bfd8a177e0a417e5c9e1f2"],"logging":["transitive","hosted","1.3.0","c8245ada5f1717ed44271ed1c26b8ce85ca3228fd2ffdb75468ab01979309d61"],"matcher":["transitive","hosted","0.12.20","31bd099b47c10cd1aeb55146a2d46ce0277630ecef3f7dae54ad7873f36696cd"],"material_color_utilities":["transitive","hosted","0.13.0","9c337007e82b1889149c82ed242ed1cb24a66044e30979c44912381e9be4c48b"],"material_ui":["direct main","hosted","1.11.1","a6b19012df437a356cbc01f8ea22a105e07194c47c9a6009da0032a0ce35c4ab"],"meta":["transitive","hosted","1.19.0","307249ce4ff29d58a18e97f6345f539382eb9c9c29ecda628900f31de0443dd9"],"mime":["transitive","hosted","2.1.0","bd47de35f07e27267e69c8c8b22edf9473bfee170a60d60fcc93730c5144b7f6"],"native_toolchain_c":["transitive","hosted","0.19.7","6c049c1ca4854a8dc0f118042eefef3e3eac572ad9e5f4047e44cf3dcb9191f0"],"objective_c":["transitive","hosted","9.6.4","c965d264fd4b0b4dd402dce9d049b70656bf98d3ca108b9bc55d2544ceadbe5e"],"package_config":["transitive","hosted","3.0.0","ffcf4cf3d6c0b74ac43708d9f56625506e8a68aa935abe9d267a7330f320eb5d"],"path":["transitive","hosted","1.9.1","75cca69d1490965be98c73ceaea117e8a04dd21217b37b292c9ddbec0d955bc5"],"path_provider":["transitive","hosted","2.1.6","a7f4874f987173da295a61c181b8ee71dab59b332a486b391babf26a1b884825"],"path_provider_android":["transitive","hosted","2.3.1","69cbd515a62b94d32a7944f086b2f82b4ac40a1d45bebfc00813a430ab2dabcd"],"path_provider_foundation":["transitive","hosted","2.6.0","2a376b7d6392d80cd3705782d2caa734ca4727776db0b6ec36ef3f1855197699"],"path_provider_linux":["transitive","hosted","2.2.2","58c2005f147315b11e9b4a7bc889cd5203e250cba8e3f012dae259b4972b5c16"],"path_provider_platform_interface":["transitive","hosted","2.1.3","484838772624c3a4b94f1e44a3e19897fee738f2d5c4ce448443b0417f7c9dda"],"path_provider_windows":["transitive","hosted","2.3.0","bd6f00dbd873bfb70d0761682da2b3a2c2fccc2b9e84c495821639601d81afe7"],"platform":["transitive","hosted","3.2.0","a36d119c13416516a7b5913fbe8af8531e11633d784c550b2125f76c758524ec"],"plugin_platform_interface":["transitive","hosted","2.1.8","4820fbfdb9478b1ebae27888254d445073732dae3d6ea81f0b7e06d5dedc3f02"],"process":["transitive","hosted","5.0.6","4242ba3508d37e01808bdf71ad1d5bb93a8d671bf2e7450e6b1b353fb0808891"],"pub_semver":["transitive","hosted","2.2.1","261236774e8b1d69cfc6b9eabbc96c40f25e7a2d6b171f3385d4f65d5734fb24"],"record_use":["transitive","hosted","1.1.1","1cb8564af8d43b464294411db9217f5ec04891c6f22ee2c32d73ae05e88a6bd2"],"riverpod":["transitive","hosted","3.5.0","24cbce92e87088cae0dd06caac3876c0b3abfd084901e7a93a3254d6daf4937d"],"sky_engine":["transitive","sdk","0.0.0",None],"source_span":["transitive","hosted","1.10.2","56a02f1f4cd1a2d96303c0144c93bd6d909eea6bee6bf5a0e0b685edbd4c47ab"],"sqlite3":["direct main","hosted","3.9.4","6739b101e64a0e7c882e64aae4bbba985a655a59cbb0fac7d67765e29ae35e24"],"stack_trace":["transitive","hosted","1.12.2","277654b3034d17ac6f9f1cb5595db011b1d5d41e8806866db28e0abaa101c490"],"state_notifier":["transitive","hosted","1.0.0","b8677376aa54f2d7c58280d5a007f9e8774f1968d1fb1c096adcb4792fba29bb"],"stream_channel":["transitive","hosted","2.1.4","969e04c80b8bcdf826f8f16579c7b14d780458bd97f56d107d3950fdbeef059d"],"string_scanner":["transitive","hosted","1.4.1","921cd31725b72fe181906c6a94d987c78e3b98c2e205b397ea399d4054872b43"],"term_glyph":["transitive","hosted","1.2.2","7f554798625ea768a7518313e58f83891c7f5024f88e46e7182a4558850a4b8e"],"test_api":["transitive","hosted","0.7.14","0a10344e901e5b2e63819567951cb6a06673ed6b84f40462188ff5a0c41f371f"],"typed_data":["transitive","hosted","1.4.0","f9049c039ebfeb4cf7a7104a675823cd72dba8297f264b6637062516699fa006"],"uuid":["transitive","hosted","4.6.0","9b129329f58692f6e6578329498a8fe9fbe98f090beb764ffbb8ee2eadd01dcd"],"vector_math":["transitive","hosted","2.4.4","fa49e1674cb84acb900141714e6c6e1f9ae099827c24d141430ff6819db4e1bc"],"vm_service":["transitive","hosted","15.4.0","89b11d62e1040ee681af3b4f1c97a803ecbf010c6e8b9c5896ee5b08c3bf7b78"],"web":["transitive","hosted","1.1.2","e119e82ac4795c7925103b7cf3768191f33941b99e7ccffbd6c645201d9f606b"],"win32":["transitive","hosted","6.4.0","a0b93865d5644f11cf6a8c3f6db909f1ec168958b5805f6cc684adea957cd63d"],"xdg_directories":["transitive","hosted","1.1.0","7a3f37b05d989967cdddcbb571f1ea834867ae2faa29725fd085180e0883aa15"],"yaml":["transitive","hosted","3.1.4","f67cdd8e07d3c6329146aaef1ba043542b3134c12489f553ca9a7435d1068aea"]}
ROOT = "eduverse_mobile"
MAX_ARCHIVE = 64 * 1024 * 1024
MAX_EXPANDED = 256 * 1024 * 1024
MAX_METADATA = 512 * 1024
LEGAL = re.compile(r"(?:licen[cs]e|copying|notice|copyright|third[-_ ]party[-_ ]notices)(?:[._-].*)?", re.I)


ARCHIVE_DIAGNOSTIC_CATEGORIES = frozenset(["ARCHIVE_HASH","GZIP_DECODE","GZIP_FRAMING","METADATA_INVENTORY","METADATA_LENGTH","METADATA_ROOT_LEGAL","METADATA_SIZE","PUBSPEC_CONTINUATION","PUBSPEC_CONTROL","PUBSPEC_ENCODING","PUBSPEC_IDENTITY","PUBSPEC_TAG","PUBSPEC_TOP_KEY","TAR_BLOCK_LENGTH","TAR_CHECKSUM","TAR_COUNT","TAR_END","TAR_GNU_EXTENSION","TAR_HEADER_ENCODING","TAR_HEADER_FIELD","TAR_LINK","TAR_LONGNAME","TAR_MAGIC","TAR_MEMBER_HEADERS","TAR_MEMBER_PATH","TAR_MEMBER_SIZE","TAR_MEMBER_TYPE","TAR_NAME","TAR_OCTAL","TAR_PADDING","TAR_RAW_PATH","TAR_SIZE","TAR_TYPE"])


class ArchiveRefusal(ValueError):
    """Fixed diagnostic category only; no archive names, paths or contents."""
    def __init__(self, category):
        super().__init__("archive/graph witness refused")
        self.category = category


def require(condition, category="GUARD"):
    if not condition:
        raise ArchiveRefusal(category)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read(path, limit):
    require(path.is_absolute() and path.is_file() and not path.is_symlink()
            and path.resolve(strict=True) == path)
    with path.open("rb") as stream:
        data = stream.read(limit + 1)
    require(0 < len(data) <= limit)
    return data


def unique(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result)
        result[key] = value
    return result


def tar_framing(expanded):
    # Exact plain formats plus one authenticated publisher longname shape.
    # No PAX, sparse, symlink, GNU longlink, generic extensions or extraction.
    require(len(expanded) % 512 == 0, "TAR_BLOCK_LENGTH")
    offset = 0
    headers = []
    pending = None
    records = 0
    observed_magic = b"ustar\x000 "
    plain = (b"0", b"\0", b"5")
    def field(raw):
        value, sep, tail = raw.partition(b"\0")
        require(not sep or not any(tail), "TAR_HEADER_FIELD")
        try:
            return value.decode("ascii")
        except UnicodeError:
            raise ArchiveRefusal("TAR_HEADER_ENCODING") from None
    def octal(raw):
        value = raw.rstrip(b"\0 ").lstrip(b" ")
        require(re.fullmatch(rb"[0-7]+", value) is not None, "TAR_OCTAL")
        return int(value, 8)
    def canonical(path, directory):
        require(not path.endswith("//"), "TAR_RAW_PATH")
        if path.endswith("/"):
            require(directory, "TAR_RAW_PATH")
            path = path[:-1]
        require(all(part not in ("", ".", "..") for part in path.split("/")), "TAR_RAW_PATH")
        return path
    while offset + 512 <= len(expanded):
        block = expanded[offset:offset+512]
        if not any(block):
            require(pending is None, "TAR_LONGNAME")
            require(offset + 1024 <= len(expanded)
                    and not any(expanded[offset:]), "TAR_END")
            return headers
        require(records < 20000, "TAR_COUNT")
        records += 1
        magic = block[257:265]
        require(magic in (b"ustar\x0000", b"ustar  \x00", observed_magic), "TAR_MAGIC")
        kind = block[156:157]
        require(kind in plain or (kind == b"L" and magic == observed_magic), "TAR_TYPE")
        require(not any(block[157:257]), "TAR_LINK")
        require(octal(block[148:156]) == sum(block[:148]) + 8*32 + sum(block[156:]), "TAR_CHECKSUM")
        size = octal(block[124:136])
        require(0 <= size <= MAX_EXPANDED and (kind != b"5" or size == 0), "TAR_SIZE")
        end = offset + 512 + size
        next_offset = (end + 511) // 512 * 512
        require(next_offset <= len(expanded) and not any(expanded[end:next_offset]), "TAR_PADDING")
        if kind == b"L":
            # Every authenticated observed L record has this one marker,
            # exactly 100..1024 ASCII bytes and no in-size NUL. CPython
            # consumes the padded record; require actual nonempty zero
            # padding so the full length-delimited path has a terminator.
            require(pending is None and block[:100] == b"././@LongLink".ljust(100, b"\0")
                    and not any(block[345:512]) and 100 <= size <= 1024
                    and next_offset > end, "TAR_LONGNAME")
            require(octal(block[100:108]) <= 0o7777, "TAR_LONGNAME")
            for lo, hi in ((108,116),(116,124),(136,148)):
                octal(block[lo:hi])
            payload = expanded[offset+512:end]
            require(all(32 <= char <= 126 for char in payload) and b"\\" not in payload
                    and not payload.endswith(b"/"), "TAR_LONGNAME")
            path = payload.decode("ascii")
            require(canonical(path, False) == path, "TAR_LONGNAME")
            pending = payload
            offset = next_offset
            continue
        directory = kind == b"5"
        if pending is not None:
            # Only the authenticated observed placeholder spelling is allowed:
            # exactly first 99 effective bytes + NUL, empty prefix/extra,
            # immediately followed by one plain regular/directory member.
            require(magic == observed_magic and block[:100] == pending[:99] + b"\0"
                    and not any(block[345:512]), "TAR_LONGNAME")
            require(octal(block[100:108]) <= 0o7777, "TAR_LONGNAME")
            for lo, hi in ((108,116),(116,124),(136,148)):
                octal(block[lo:hi])
            path = pending.decode("ascii")
            pending = None
        else:
            name = field(block[:100])
            if magic == b"ustar  \x00":
                require(not any(block[345:512]), "TAR_GNU_EXTENSION")
                prefix = ""
            else:
                if magic == observed_magic:
                    require(not any(block[500:512]), "TAR_HEADER_FIELD")
                prefix = field(block[345:500])
            require(name != "", "TAR_NAME")
            path = prefix + "/" + name if prefix else name
            path = canonical(path, directory)
        require(len(headers) < 20000, "TAR_COUNT")
        headers.append((path, size, directory))
        offset = next_offset
    require(False, "TAR_END")


def pubspec_identity(data, name, version):
    # Fail-closed top-level plain-key subset, not a general YAML parser.
    # Quoted/explicit/flow keys, whitespace-before-colon, alias/merge and
    # document directives are not accepted at the top level. Indented
    # values are opaque; only unambiguous top-level identity is asserted.
    try:
        text = data.decode("utf-8")
    except UnicodeError:
        raise ArchiveRefusal("PUBSPEC_ENCODING") from None
    require("\r" not in text and "\t" not in text
            and all(char == "\n" or (unicodedata.category(char) not in ("Cc", "Zl", "Zp")
                    and char != "\ufeff") for char in text), "PUBSPEC_CONTROL")
    top = {}
    previous_key = None
    for line in text.split("\n"):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if line.startswith(" "):
            require(previous_key not in ("name", "version"), "PUBSPEC_CONTINUATION")
            continue
        match = re.fullmatch(r"([A-Za-z_][A-Za-z0-9_-]*):(?: (.*))?", line)
        require(match is not None and match[1] not in top, "PUBSPEC_TOP_KEY")
        key, value = match[1], match[2] or ""
        require(not value.lstrip().startswith(("&", "*", "!")), "PUBSPEC_TAG")
        top[key] = value
        previous_key = key
    for key, expected in (("name", name), ("version", version)):
        value = top.get(key)
        spellings = (expected, "'" + expected + "'", '"' + expected + '"')
        # Exact scalar followed only by ASCII space and a YAML line comment.
        require(value is not None and any(value == spelling or
                re.fullmatch(re.escape(spelling) + r" +#.*", value) is not None
                for spelling in spellings), "PUBSPEC_IDENTITY")


def archive_metadata(data, name, version, digest):
    require(0 < len(data) <= MAX_ARCHIVE and sha(data) == digest, "ARCHIVE_HASH")
    # Authenticate the compressed bytes before decompression. Bound the
    # entire expansion before tar handling; never extract or execute members.
    inflater = zlib.decompressobj(16 + zlib.MAX_WBITS)
    try:
        expanded = inflater.decompress(data, MAX_EXPANDED + 1)
    except zlib.error:
        raise ArchiveRefusal("GZIP_DECODE") from None
    require(0 < len(expanded) <= MAX_EXPANDED and inflater.eof
            and not inflater.unused_data and not inflater.unconsumed_tail, "GZIP_FRAMING")
    headers = tar_framing(expanded)
    seen = set()
    legal = {}
    pubspec = None
    hooks = []
    with tarfile.open(fileobj=io.BytesIO(expanded), mode="r:") as archive:
        actual_headers = []
        for member in archive:
            path = member.name
            actual_headers.append((path, member.size, member.isdir()))
            require(0 < len(path) <= 1024 and "\\" not in path
                    and all(32 <= ord(char) <= 126 for char in path), "TAR_MEMBER_PATH")
            pure = PurePosixPath(path)
            require(not pure.is_absolute() and ".." not in pure.parts
                    and str(pure) == path.rstrip("/") and str(pure) != "."
                    and str(pure) not in seen and len(seen) < 20000, "TAR_MEMBER_PATH")
            seen.add(str(pure))
            require(member.isfile() or member.isdir(), "TAR_MEMBER_TYPE")
            if member.isdir():
                require(member.size == 0, "TAR_MEMBER_SIZE")
                continue
            require(0 <= member.size <= MAX_EXPANDED, "TAR_MEMBER_SIZE")
            is_legal = LEGAL.fullmatch(pure.name) is not None
            if str(pure) == "pubspec.yaml" or is_legal:
                require(0 < member.size <= MAX_METADATA, "METADATA_SIZE")
                with archive.extractfile(member) as stream:
                    content = stream.read(member.size+1)
                require(len(content) == member.size, "METADATA_LENGTH")
                if str(pure) == "pubspec.yaml":
                    pubspec = content
                else:
                    legal[str(pure)] = sha(content)
            if pure.parts[0] == "hook" or pure.name in ("build.dart", "link.dart"):
                hooks.append(str(pure))
    require(actual_headers == headers, "TAR_MEMBER_HEADERS")
    require(pubspec is not None and len(legal) >= 1 and len(legal) <= 128, "METADATA_INVENTORY")
    require(any("/" not in path and LEGAL.fullmatch(path) for path in legal), "METADATA_ROOT_LEGAL")
    pubspec_identity(pubspec, name, version)
    return {"name": name, "version": version, "archiveSha256": digest,
            "pubspecSha256": sha(pubspec), "legalFiles": legal,
            "possibleNativeHookPaths": sorted(hooks)}


def graph_metadata(raw):
    graph = json.loads(raw.decode("utf-8"), object_pairs_hook=unique,
                       parse_constant=lambda _: (_ for _ in ()).throw(ValueError("invalid number")))
    require(type(graph) is dict and graph.get("root") == ROOT)
    packages = graph["packages"]
    require(type(packages) is list and len(packages) == 85)
    index = {}
    for row in packages:
        require(type(row) is dict and type(row.get("name")) is str)
        name = row["name"]
        require(name not in index and name in ({ROOT} | set(ROWS)))
        version = "0.1.0+1" if name == ROOT else ROWS[name][2]
        source = "root" if name == ROOT else ROWS[name][1]
        kind = "root" if name == ROOT else {"direct main":"direct","direct dev":"dev","transitive":"transitive"}[ROWS[name][0]]
        require(row["version"] == version and row["source"] == source and row["kind"] == kind)
        deps = row["dependencies"]
        require(type(deps) is list and all(type(x) is str and x in ROWS for x in deps)
                and len(set(deps)) == len(deps))
        index[name] = sorted(deps)
    require(set(index) == ({ROOT} | set(ROWS)))
    require(set(index[ROOT]) == {name for name,row in ROWS.items() if row[0] != "transitive"})
    reached = set()
    todo = [ROOT]
    while todo:
        name = todo.pop()
        if name in reached: continue
        reached.add(name)
        todo.extend(index[name])
    require(reached == set(index))
    return index


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--lock", required=True, type=Path)
    parser.add_argument("--archives", required=True, type=Path)
    parser.add_argument("--graph", required=True, type=Path)
    args = parser.parse_args()
    require(sha(read(args.lock,65536)) == LOCK_SHA)
    root = args.archives
    require(root.is_absolute() and root.is_dir() and root.resolve(strict=True) == root
            and root.stat().st_mode & 0o077 == 0)
    hosted = {name:row for name,row in ROWS.items() if row[1] == "hosted"}
    require(len(hosted) == 79 and len(ROWS) == 84)
    paths = {name: root / (name + "-" + row[2] + ".tar.gz") for name,row in hosted.items()}
    require(set(root.iterdir()) == set(paths.values()))
    inventory = [archive_metadata(read(paths[name], MAX_ARCHIVE),name,row[2],row[3])
                 for name,row in sorted(hosted.items())]
    graph = graph_metadata(read(args.graph,2*1024*1024))
    # The inventory is metadata for human review, not an approval or a
    # statement that a legal file is the sole applicable license.
    print(json.dumps({"lockSha256":LOCK_SHA,"archives":inventory,"graph":graph},sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit("Archive/graph witness refused; no dependency or license qualification claim.")
