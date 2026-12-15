"""Restricted, offline inspection of reviewed Dockerfile build inputs."""
import hashlib
import re

PLATFORMS = ("linux/amd64", "linux/arm64")
# Docker Distribution repository components have internal separators only.
COMPONENT = r"[a-z0-9]+(?:(?:[._]|__|-+)[a-z0-9]+)*"
DOMAIN_LABEL = r"[a-z0-9]+(?:-+[a-z0-9]+)*"
DOMAIN = rf"{DOMAIN_LABEL}(?:\.{DOMAIN_LABEL})*"
TAG = r"[a-z0-9_][a-z0-9_.-]{0,127}"
PIN = rf"(?:{DOMAIN}(?::[0-9]+)?/)?{COMPONENT}(?:/{COMPONENT})*(?::{TAG})?@sha256:[0-9a-f]{{64}}"
STAGE = r"[a-z][a-z0-9_.-]*"
FROM = re.compile(r"(\S+)\s+AS\s+(" + STAGE + r")\Z", re.IGNORECASE)
PARSER_DIRECTIVE = re.compile(r"^\s*#\s*(syntax|escape)\s*=\s*(.*?)\s*$", re.IGNORECASE)


class PlanRefused(ValueError):
    pass


def inspect_recipe(data):
    """Record the repo's supported explicit stages, not a full Docker parser."""
    frontier = {"kind": "builder-bundled", "needs_reviewed_builder_identity": True}
    blockers, stages, aliases = [], [], set()
    current, continued = None, ""
    text = data.decode("utf-8")
    if text.startswith("\ufeff"):
        raise PlanRefused("Dockerfile byte-order mark requires separate review")
    for line_num, line in enumerate(text.split("\n"), 1):
        line = line.removesuffix("\r")
        if any(ord(char) < 32 and char != "\t" for char in line):
            raise PlanRefused("unsupported Dockerfile control characters")
        if directive := PARSER_DIRECTIVE.fullmatch(line):
            key, value = directive.groups()
            if line_num != 1 or key.lower() != "syntax":
                raise PlanRefused("unsupported or misplaced Dockerfile parser directive")
            if re.fullmatch(PIN, value):
                frontier = {"kind": "pinned-external", "reference": value}
            else:
                frontier = {"kind": "unpinned-external"}
                blockers.append("external Dockerfile syntax frontend must use a reviewed SHA-256 reference")
            continue
        line = line.strip()
        if not line or line.startswith("#"):
            if continued:
                raise PlanRefused("unsupported blank or comment within a continuation")
            continue
        if line.endswith("\\"):
            continued += line[:-1] + " "
            continue
        instruction = continued + line
        continued = ""
        parts = instruction.split(None, 1)
        op, payload = parts[0], parts[1] if len(parts) == 2 else ""
        op, payload = op.upper(), payload.strip()
        if "<<" in payload:
            raise PlanRefused("Dockerfile heredoc requires separately reviewed planning support")
        if op == "FROM":
            match = FROM.fullmatch(payload)
            if not match:
                raise PlanRefused("expected a literal FROM source and explicit stage alias")
            source, alias = match.groups()
            alias = alias.lower()
            if alias in aliases:
                raise PlanRefused("repeated Dockerfile stage alias")
            if source.lower() in aliases:
                kind, source = "local-stage", source.lower()
            elif re.fullmatch(PIN, source):
                kind = "pinned-external"
            else:
                raise PlanRefused("external FROM source must use a literal reviewed SHA-256 reference")
            stages.append({"alias": alias, "source": source, "kind": kind})
            aliases.add(alias)
            current = alias
        elif op == "RUN":
            # The reviewed web compiler runs with network disabled. Other
            # frontend options require independent builder and input review.
            if payload.startswith("--"):
                option, *command = payload.split(None, 1)
                if option != "--network=none" or not command or command[0].startswith("--"):
                    raise PlanRefused("RUN frontend option requires separately reviewed builder planning")
            if re.search(r"(?:^|\s)--mount(?=[=\s]|$)", payload):
                raise PlanRefused("Dockerfile instruction requires separately reviewed source planning")
        elif op in {"ADD", "ONBUILD"}:
            raise PlanRefused("Dockerfile instruction requires separately reviewed source planning")
        elif op == "COPY":
            markers = re.findall(r"(?i)(?:^|\s)--from(?=[=\s]|$)", payload)
            sources = re.findall(r"(?i)(?:^|\s)--from=(" + STAGE + r")(?=\s|$)", payload)
            if markers and (len(markers) != 1 or len(sources) != 1
                            or sources[0].lower() not in aliases or sources[0].lower() == current):
                raise PlanRefused("COPY --from must refer to an earlier reviewed local stage")
    if continued or not stages:
        raise PlanRefused("missing or incomplete Dockerfile stage list")
    return {"frontend": frontier, "stages": stages, "blockers": blockers}


def plan_for(platform, commit, source_receipt, blobs):
    """Create an input plan only; never consult Docker, a registry, or ambient state."""
    if platform not in PLATFORMS:
        raise PlanRefused("unsupported image target platform")
    files = {rel: (oid, content) for rel, _, oid, content in blobs}
    plan = {
        "kind": "image-build-input-plan-not-build-evidence",
        "commit": commit,
        "platform": platform,
        "source_receipt_sha256": hashlib.sha256(source_receipt).hexdigest(),
        "recipes": {},
        "blockers": [],
        "requires_on_approved_builder": [
            "verify builder and selected Dockerfile frontend identity",
            "verify selected platform manifest for each external base digest and approved dependency provenance",
            "reverify protected source contexts immediately before actual authorized build",
        ],
    }
    for component in ("api", "web"):
        path = f"apps/{component}/Dockerfile"
        oid, content = files[path]
        item = {"dockerfile": path, "git_blob": oid, "sha256": hashlib.sha256(content).hexdigest()}
        try:
            result = inspect_recipe(content)
        except (PlanRefused, UnicodeError) as error:
            why = str(error) if isinstance(error, PlanRefused) else "Dockerfile encoding is unsupported"
            plan["blockers"].append(f"{component}: {why}")
        else:
            plan["blockers"].extend(f"{component}: {why}" for why in result.pop("blockers"))
            item.update(result)
        plan["recipes"][component] = item
    if not plan["blockers"]:
        # Keep local aliases for different reviewed revisions and platforms
        # distinct. These tags are not registry digests or provenance.
        local_suffix = f"local-{platform.replace('/', '-')}-{commit}"
        plan["proposed_build_argvs"] = {
            c: ["docker", "build", "--platform", platform, "-f", f"apps/{c}/Dockerfile",
                "-t", f"eduverse-{c}:{local_suffix}", f"apps/{c}"]
            for c in ("api", "web")
        }
    return plan
