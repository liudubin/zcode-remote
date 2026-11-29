#!/bin/bash
# Assemble the embedded runtime: patched node24 (darwin-arm64) + zcode CLI bundle.
# Usage: assemble_runtime.sh <output-runtime-dir>
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="$1"
mkdir -p "$RUNTIME"
RUNTIME="$(cd "$RUNTIME" && pwd)"
NODE_VER="24.9.0"

echo "== [1/4] fetch node v${NODE_VER} darwin-arm64"
mkdir -p "$RUNTIME"
TGZ=/tmp/node-darwin-arm64.tar.gz
for i in 1 2 3 4 5; do
  curl -fsSL --max-time 300 -o "$TGZ" "https://nodejs.org/dist/v${NODE_VER}/node-v${NODE_VER}-darwin-arm64.tar.gz" && break
  echo "retry $i"; sleep 5
done
rm -rf /tmp/node-extract && mkdir /tmp/node-extract
tar xzf "$TGZ" -C /tmp/node-extract "node-v${NODE_VER}-darwin-arm64/bin/node"
cp /tmp/node-extract/node-v${NODE_VER}-darwin-arm64/bin/node "$RUNTIME/node24"
chmod +x "$RUNTIME/node24"

echo "== [2/4] patch Mach-O platform macos->ios"
python3 "$HERE/patch_macho.py" "$RUNTIME/node24"

echo "== [3/4] fake-sign node with jailbreak entitlements"
ldid -S"$HERE/entitlements.plist" "$RUNTIME/node24"

echo "== [4/4] install zcode-community-cli (bundled deps) + prune"
rm -rf /tmp/zci && mkdir -p /tmp/zci
npm install -g --prefix /tmp/zci zcode-community-cli@0.18.0 --loglevel=error --no-fund --no-audit
SRC=/tmp/zci/lib/node_modules/zcode-community-cli
NM="$SRC/node_modules"
# drop TUI/dev-only heavy deps (proven unused in headless --prompt mode)
for d in typescript react-devtools-core playwright-core react react-reconciler yoga-layout; do
  rm -rf "$NM/$d"
done
rm -rf "$NM/@mbears"
# koffi: keep only darwin_arm64 prebuild + package essentials
K="$NM/koffi"
for d in "$K"/build/koffi/*/; do
  name="$(basename "$d")"
  if [ "$name" != "darwin_arm64" ]; then rm -rf "$d"; fi
done
rm -rf "$K/src" "$K/vendor" "$K/doc" "$K/build/koffi.mk"
cp -R "$SRC" "$RUNTIME/zcode"
# drop dangling symlinks left by pruning (e.g. .bin/* -> removed pkgs)
find "$RUNTIME/zcode" -type l | while IFS= read -r l; do
  [ -e "$l" ] || rm -f "$l"
done

echo "== runtime assembled:"
du -sh "$RUNTIME"/*
du -sh "$RUNTIME"
