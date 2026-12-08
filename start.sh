#!/bin/bash
set -e

REPO="prabathlk/prabath-md-next"
TAG="stable"
ROOT_DIR="$(pwd)"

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

BIN_PATH="$ROOT_DIR/app_rootfs/usr/local/bin/prabath-md"

if [ ! -f "$BIN_PATH" ]; then
  echo "Error: Binary not found at $BIN_PATH"
  exit 1
fi

chmod +x "$BIN_PATH"

# Dashboard (port 8080) public URL ekak hadanna cloudflared download kirima
echo "4. Starting tunnel for Dashboard (port 8080)..."
curl -sL "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64" -o "$ROOT_DIR/cloudflared"
chmod +x "$ROOT_DIR/cloudflared"
"$ROOT_DIR/cloudflared" tunnel --url http://localhost:8080 --no-autoupdate > "$ROOT_DIR/tunnel.log" 2>&1 &

# Tunnel URL eka generate wenakam thappara 5k balala log eke print kirima
sleep 5
TUNNEL_URL=$(grep -o 'https://[a-zA-Z0-9-]*\.trycloudflare\.com' "$ROOT_DIR/tunnel.log" | head -n 1)
echo "=========================================================="
echo "🌐 DASHBOARD URL: ${TUNNEL_URL:-Check tunnel.log}"
echo "=========================================================="

mkdir -p "$ROOT_DIR/app_rootfs/app"
cd "$ROOT_DIR/app_rootfs/app"

echo "5. Starting PRABATH-MD Go Binary ($BIN_PATH)..."
exec "$BIN_PATH"
