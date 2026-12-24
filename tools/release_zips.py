#!/usr/bin/env python3
"""release_zips.py <repo> <commit> <out dir> <pack name>: the downloads of a release, from what is committed.

Makes <pack name>.zip with everything (LICENSE, README.md, resources/, sql/), one <resource>-<version>.zip per
resource (LICENSE, README.md and that resource's folder), and SHA256SUMS.txt with the hash of every zip.
Tests, bench files and hidden files stay out; the same commit always gives the same files.
The files in a zip carry the date of the commit. Stops with an error when a resource has no version or when two
resources share a name. Used by .github/workflows/release-zips.yml; run it by hand to see what a release will hold."""
import hashlib, io, os, re, subprocess, sys, tarfile, time, zipfile

KEEP_TOP = ("LICENSE", "README.md", "resources", "sql")
SKIP = ("tests", "test", "__pycache__")


def git():
    return os.environ.get("GIT", "git")


def stamp(repo, commit):
    """The commit's own date (UTC), so the same commit always gives the same zip."""
    t = int(subprocess.run([git(), "-C", repo, "log", "-1", "--format=%ct", commit], check=True, capture_output=True, text=True).stdout)
    return max(time.gmtime(t)[:6], (1980, 1, 1, 0, 0, 0))


def committed(repo, commit):
    tar = subprocess.run([git(), "-C", repo, "archive", "--format=tar", commit], check=True, capture_output=True).stdout
    files = {}
    with tarfile.open(fileobj=io.BytesIO(tar)) as t:
        for m in t.getmembers():
            p = m.name.split("/")
            if not m.isfile() or p[0] not in KEEP_TOP: continue
            if any(x.startswith(".") or x in SKIP for x in p): continue
            files[m.name] = t.extractfile(m).read()
    return files


def pick(files, only):
    """All files, or those of one resource (and the pack's LICENSE and README.md)."""
    if not only: return files
    return {n: b for n, b in files.items() if not (n.split("/")[0] in ("resources", "sql") and only not in n.split("/")[1:3])}


def write_zip(path, files, when):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for n in sorted(files):
            i = zipfile.ZipInfo(n, when); i.compress_type = zipfile.ZIP_DEFLATED; i.external_attr = 0o644 << 16
            z.writestr(i, files[n])


def resources(files):
    found = {}
    for n in sorted(files):
        m = re.match(r"(resources/(?:\[[^/]+\]/)?([^/]+))/resource\.lua$", n)
        if not m: continue
        s = files[n].decode("utf-8", "replace")
        v = re.search(r"^\s*version\s*[=(]?\s*['\"]([^'\"]+)", s, re.M)
        if m[2] in found: sys.exit(f"error: two resources are named {m[2]}")
        if not v: sys.exit(f"error: {n} has no version")
        if not re.fullmatch(r"[\w.+-]+", v[1]): sys.exit(f"error: {n}: version {v[1]!r} cannot be a file name")
        found[m[2]] = v[1]
    return found


def main():
    if len(sys.argv) != 5: sys.exit(__doc__)
    repo, commit, out, pack = sys.argv[1:5]
    if not re.fullmatch(r"[\w.+-]+", pack): sys.exit(f"error: pack name {pack!r} cannot be a file name")
    files = committed(repo, commit)
    when = stamp(repo, commit)
    found = resources(files)
    if not found: sys.exit("error: no resource.lua found")
    os.makedirs(out, exist_ok=True)
    made = [(pack + ".zip", files)] + [(f"{r}-{v}.zip", pick(files, r)) for r, v in sorted(found.items())]
    sums = []
    for name, part in made:
        path = os.path.join(out, name)
        write_zip(path, part, when)
        data = open(path, "rb").read()
        sums.append(f"{hashlib.sha256(data).hexdigest()}  {name}")
        print(f"{name}: {len(part)} files, {len(data)} bytes")
    with open(os.path.join(out, "SHA256SUMS.txt"), "w", newline="\n") as f:
        f.write("\n".join(sums) + "\n")
    print(f"SHA256SUMS.txt: {len(sums)} zips")


if __name__ == "__main__":
    main()
