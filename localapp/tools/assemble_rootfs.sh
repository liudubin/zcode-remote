#!/bin/bash
# Build the Alpine aarch64 rootfs image embedded in the app (iSH-style emulator FS).
# Runs on ubuntu-x64 CI: JS/native-neutral content installed with the runner's npm;
# aarch64 binaries are only fetched and laid out, never executed.
# Output: dist/zcode-rootfs.tar.gz
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$1"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
R="$OUT/rootfs"
rm -rf "$R" && mkdir -p "$R"
NODE_VER="24.9.0"

echo "== [1/6] alpine minirootfs aarch64"
MR=/tmp/alpine-mini.tar.gz
for i in 1 2 3 4 5; do
  curl -fsSL --max-time 300 -o "$MR" "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/alpine-minirootfs-3.21.3-aarch64.tar.gz" && break
  echo "retry $i"; sleep 5
done
tar xzf "$MR" -C "$R"

echo "== [2/6] libgcc (node needs libgcc_s.so.1)"
APK=/tmp/libgcc.apk
for i in 1 2 3 4 5; do
  curl -fsSL --max-time 120 -o "$APK" "https://dl-cdn.alpinelinux.org/alpine/v3.21/main/aarch64/libgcc-14.2.0-r4.apk" && break
  echo "retry $i"; sleep 5
done
tar xzf "$APK" -C "$R" "./usr/lib/libgcc_s.so.1" 2>/dev/null || tar xzf "$APK" -C "$R"

echo "== [3/6] node v${NODE_VER} linux-arm64-musl"
NT=/tmp/node-musl.tar.xz
for i in 1 2 3 4 5; do
  curl -fsSL --max-time 600 -o "$NT" "https://registry.npmmirror.com/-/binary/node-unofficial-builds/v${NODE_VER}/node-v${NODE_VER}-linux-arm64-musl.tar.xz" && break
  echo "retry $i"; sleep 5
done
mkdir -p "$R/opt"
tar xJf "$NT" -C "$R/opt"
mv "$R/opt/node-v${NODE_VER}-linux-arm64-musl" "$R/opt/node24"

echo "== [4/6] zcode-community-cli + prune (host npm, pure JS)"
rm -rf /tmp/zci && mkdir -p /tmp/zci
npm install -g --prefix /tmp/zci zcode-community-cli@0.18.0 --loglevel=error --no-fund --no-audit
SRC=/tmp/zci/lib/node_modules/zcode-community-cli
NM="$SRC/node_modules"
for d in typescript react-devtools-core playwright-core react react-reconciler yoga-layout; do
  rm -rf "$NM/$d"
done
rm -rf "$NM/@mbears"
K="$NM/koffi"
for d in "$K"/build/koffi/*/; do
  name="$(basename "$d")"
  case "$name" in
    *arm64*) ;; # keep musl+glibc arm64 prebuilds, drop x86/others
    *) rm -rf "$d" ;;
  esac
done
rm -rf "$K/src" "$K/vendor" "$K/doc" "$K/build/koffi.mk"
mkdir -p "$R/usr/lib/node_modules" "$R/usr/bin"
cp -R "$SRC" "$R/usr/lib/node_modules/zcode-community-cli"
ln -sf ../lib/node_modules/zcode-community-cli/dist/zcode.cjs "$R/usr/bin/zcode"

echo "== [5/6] fetch_patch.cjs + config dir"
mkdir -p "$R/root/.zcode/v2"
cat > "$R/root/.zcode/fetch_patch.cjs" <<'FETCHEOF'
// fetch_patch.cjs — musl unofficial node24 patches:
// 1) undici Headers not iterable -> wrap with iterable headers
// 2) fetch response has no .body stream -> synthesize ReadableStream from buffered text
const origFetch = globalThis.fetch;
if (origFetch && !globalThis.__fetchPatched) {
  globalThis.__fetchPatched = true;
  globalThis.fetch = async function (input, init) {
    const r = await origFetch.call(this, input, init);
    let headersArr = [];
    try { r.headers.forEach((v, k) => headersArr.push([k, v])); } catch {}
    let bodyStream = null;
    const target = {
      get body() {
        if (bodyStream) return bodyStream;
        const rs = new ReadableStream({
          async start(c) {
            try {
              const t = await r.text();
              const enc = new TextEncoder();
              for (let i = 0; i < t.length; i += 4096) c.enqueue(enc.encode(t.slice(i, i + 4096)));
            } catch (e) { /* noop */ }
            try { c.close(); } catch {}
          },
        });
        bodyStream = rs;
        return rs;
      },
    };
    return new Proxy(r, {
      get(t, p) {
        if (p === 'body') return target.body;
        if (p === 'headers') {
          const h = new Map(headersArr);
          return {
            forEach: (cb, thisArg) => headersArr.forEach(([k, v]) => cb.call(thisArg, v, k, h)),
            entries: () => h.entries(),
            keys: () => h.keys(),
            values: () => h.values(),
            [Symbol.iterator]: () => h[Symbol.iterator](),
            get: (k) => { const kk = String(k).toLowerCase(); const f = headersArr.find(([x]) => x.toLowerCase() === kk); return f ? f[1] : null; },
            has: (k) => headersArr.some(([x]) => x.toLowerCase() === String(k).toLowerCase()),
          };
        }
        const v = t[p];
        return typeof v === 'function' ? v.bind(t) : v;
      },
    });
  };
}
FETCHEOF

echo "== [6/6] pack"
# drop dangling symlinks, caches, package-manager noise
find "$R" -type l | while IFS= read -r l; do
  [ -e "$l" ] || rm -f "$l"
done
rm -rf "$R/var/cache/apk/"* "$R/tmp/"* "$R/etc/motd"
( cd "$R" && tar czf "$OUT/zcode-rootfs.tar.gz" --numeric-owner . )
du -sh "$OUT/zcode-rootfs.tar.gz" "$R"
echo "== rootfs built: $OUT/zcode-rootfs.tar.gz"
