#!/usr/bin/env python3
# Package a .app into a roothide-compatible deb (installs to /var/jb/Applications).
# Usage: make_deb_local.py <path-to-.app> <out-dir> --version X.Y.Z
import argparse, gzip, io, os, shutil, subprocess, sys, tarfile, time

def tar_bytes(members):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tf:
        for arcname, path, is_dir in members:
            ti = tarfile.TarInfo(arcname)
            ti.mtime = 1767225600  # 2026-01-01
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = "root"
            if is_dir:
                ti.type = tarfile.DIRTYPE
                ti.mode = 0o755
                ti.size = 0
                tf.addfile(ti)
            else:
                with open(path, "rb") as f:
                    data = f.read()
                ti.mode = 0o755 if arcname.endswith(("/postinst", "/prerm")) else 0o644
                ti.size = len(data)
                tf.addfile(ti, io.BytesIO(data))
    return buf.getvalue()

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("app")
    ap.add_argument("outdir")
    ap.add_argument("--version", required=True)
    ap.add_argument("--name", default="ZCodeLocal")
    ap.add_argument("--package", default="com.zcode.local")
    args = ap.parse_args()

    app = os.path.abspath(args.app)
    outdir = os.path.abspath(args.outdir)
    os.makedirs(outdir, exist_ok=True)
    base = f"Applications/{args.name}.app"

    data_members = [(f"{base}", None, True)]
    for root, dirs, files in os.walk(app):
        rel = os.path.relpath(root, app)
        dirs.sort()
        for d in dirs:
            p = os.path.join(root, d)
            arc = f"{base}/{rel if rel != '.' else ''}" + ("/" + d if rel != "." else "/" + d)
            arc = f"{base}/{os.path.relpath(p, app)}"
            data_members.append((arc, None, True))
        for fn in sorted(files):
            p = os.path.join(root, fn)
            arc = f"{base}/{os.path.relpath(p, app)}"
            data_members.append((arc, p, False))

    postinst = f"""#!/bin/sh
JB=/var/jb
[ -d "$JB" ] || JB=""
chown -R mobile:mobile "$JB/{base}" 2>/dev/null || true
uicache -p "$JB/{base}" 2>/dev/null || true
exit 0
"""
    prerm = f"""#!/bin/sh
JB=/var/jb
[ -d "$JB" ] || JB=""
uicache -p "$JB/{base}" 2>/dev/null || true
exit 0
"""

    control = f"""Package: {args.package}
Name: {args.name}
Version: {args.version}
Architecture: iphoneos-arm64
Author: zcode-local
Maintainer: zcode-local
Section: Applications
Description: ZCode local agent runtime (embedded node24 + zcode CLI)
"""

    os.makedirs("/tmp/debbuild/DEBIAN", exist_ok=True)
    with open("/tmp/debbuild/DEBIAN/control", "w") as f: f.write(control)
    with open("/tmp/debbuild/DEBIAN/postinst", "w") as f: f.write(postinst)
    with open("/tmp/debbuild/DEBIAN/prerm", "w") as f: f.write(prerm)
    os.chmod("/tmp/debbuild/DEBIAN/postinst", 0o755)
    os.chmod("/tmp/debbuild/DEBIAN/prerm", 0o755)

    ctl_members = [
        ("control", "/tmp/debbuild/DEBIAN/control", False),
        ("postinst", "/tmp/debbuild/DEBIAN/postinst", False),
        ("prerm", "/tmp/debbuild/DEBIAN/prerm", False),
    ]

    with gzip.GzipFile("/tmp/debbuild/control.tar.gz", "wb", mtime=1767225600) as g:
        g.write(tar_bytes(ctl_members))
    with gzip.GzipFile("/tmp/debbuild/data.tar.gz", "wb", mtime=1767225600) as g:
        g.write(tar_bytes(data_members))

    out = os.path.join(outdir, f"{args.package}_{args.version}_iphoneos-arm64.deb")
    with open(out, "wb") as f:
        f.write(b"2.0\n")
        f.write(open("/tmp/debbuild/control.tar.gz", "rb").read())
        f.write(open("/tmp/debbuild/data.tar.gz", "rb").read())
    print("deb written:", out)

if __name__ == "__main__":
    main()
