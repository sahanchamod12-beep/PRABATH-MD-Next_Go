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

echo "Files inside app_rootfs/app:"
ls -laR app_rootfs/app 2>/dev/null || true

# /app ඇතුළේ තියෙන ලොකුම regular file එක (compiled binary) හොයාගැනීම
BIN_PATH=$(find app_rootfs/app -type f -printf '%s %p\n' 2>/dev/null | sort -nr | awk 'NR==1{print $2}')

# /app ඇතුළේ නැත්නම් rootfs එකේ වෙන තැනක තියෙනවද බැලීම
if [ -z "$BIN_PATH" ]; then
  BIN_PATH=$(find app_rootfs -maxdepth 3 -type f ! -path "*/bin/*" ! -path "*/usr/*" ! -path "*/lib/*" ! -path "*/etc/*" ! -path "*/dev/*" ! -path "*/proc/*" ! -path "*/sys/*" -printf '%s %p\n' 2>/dev/null | sort -nr | awk 'NR==1{print $2}')
fi

if [ -z "$BIN_PATH" ]; then
  echo "Error: Binary not found in extracted layers!"
  exit 1
fi

echo "4. Starting PRABATH-MD Go Binary ($BIN_PATH)..."
chmod +x "$BIN_PATH"
cd "$(dirname "$BIN_PATH")"
./"$(basename "$BIN_PATH")"
