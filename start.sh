#!/bin/bash
set -e

REPO="prabathlk/prabath-md-next"
TAG="stable"

echo "1. Fetching GHCR token..."
TOKEN=$(curl -s "https://ghcr.io/token?scope=repository:${REPO}:pull" | python3 -c "import sys, json; print(json.load(sys.stdin)['token'])")

echo "2. Fetching image manifest..."
MANIFEST=$(curl -s -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json" \
  "https://ghcr.io/v2/${REPO}/manifests/${TAG}")

AMD64_DIGEST=$(echo "$MANIFEST" | python3 -c "
import sys, json
data = json.load(sys.stdin)
for m in data.get('manifests', []):
    p = m.get('platform', {})
    if p.get('architecture') == 'amd64' and p.get('os') == 'linux':
        print(m['digest'])
        break
")

if [ -n "$AMD64_DIGEST" ]; then
  echo "Found linux/amd64 digest: $AMD64_DIGEST"
  MANIFEST=$(curl -s -H "Authorization: Bearer $TOKEN" \
    -H "Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json" \
    "https://ghcr.io/v2/${REPO}/manifests/${AMD64_DIGEST}")
fi

# Image config එකෙන් Entrypoint / Cmd / WorkingDir බැලීම
CONFIG_DIGEST=$(echo "$MANIFEST" | python3 -c "import sys, json; print(json.load(sys.stdin).get('config', {}).get('digest', ''))")
if [ -n "$CONFIG_DIGEST" ]; then
  echo "Image config details:"
  curl -sL -H "Authorization: Bearer $TOKEN" \
    "https://ghcr.io/v2/${REPO}/blobs/${CONFIG_DIGEST}" | python3 -c "
import sys, json
cfg = json.load(sys.stdin).get('config', {})
print('  WorkingDir:', cfg.get('WorkingDir'))
print('  Entrypoint:', cfg.get('Entrypoint'))
print('  Cmd:', cfg.get('Cmd'))
"
fi

mkdir -p app_rootfs

echo "3. Downloading and extracting image layers..."
LAYERS=$(echo "$MANIFEST" | python3 -c "
import sys, json
data = json.load(sys.stdin)
for l in data.get('layers', []):
    print(l['digest'])
")

for LAYER in $LAYERS; do
  echo "Extracting layer: $LAYER"
  curl -sL -H "Authorization: Bearer $TOKEN" \
    "https://ghcr.io/v2/${REPO}/blobs/${LAYER}" | tar -xzf - -C app_rootfs 2>/dev/null || true
done

# ELF binary files (/lib, /usr/lib, /usr/share හැර) සෙවීම
BIN_PATH=$(python3 -c "
import os
candidates = []
skip_prefixes = ('app_rootfs/lib', 'app_rootfs/usr/lib', 'app_rootfs/usr/share', 'app_rootfs/var/lib', 'app_rootfs/etc')
for root, _, files in os.walk('app_rootfs'):
    if any(root.startswith(p) for p in skip_prefixes):
        continue
    for name in files:
        path = os.path.join(root, name)
        if os.path.islink(path) or not os.path.isfile(path):
            continue
        try:
            with open(path, 'rb') as f:
                if f.read(4) == b'\x7fELF':
                    candidates.append((os.path.getsize(path), path))
        except OSError:
            pass
candidates.sort(reverse=True)
print(candidates[0][1] if candidates else '')
")

if [ -z "$BIN_PATH" ]; then
  echo "Error: ELF binary not found!"
  exit 1
fi

echo "4. Starting PRABATH-MD Go Binary ($BIN_PATH)..."
chmod +x "$BIN_PATH"
cd app_rootfs/app 2>/dev/null || cd "$(dirname "$BIN_PATH")"
exec "$(realpath --relative-to=. "$BIN_PATH")"
