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

# Dashboard (port 8080) permanent URL ekak hadanna tunnel start kirima
if [ -n "$NGROK_AUTHTOKEN" ] && [ -n "$NGROK_DOMAIN" ]; then
  echo "4. Starting Ngrok static tunnel for Dashboard (port 8080)..."
  curl -sL "https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-linux-amd64.tgz" | tar -xz -C "$ROOT_DIR"
  "$ROOT_DIR/ngrok" config add-authtoken "$NGROK_AUTHTOKEN"
  "$ROOT_DIR/ngrok" http --url="$NGROK_DOMAIN" 8080 > "$ROOT_DIR/tunnel.log" 2>&1 &
  echo "=========================================================="
  echo "🌐 PERMANENT DASHBOARD URL: https://$NGROK_DOMAIN"
  echo "=========================================================="
else
  echo "4. NGROK variables not set — falling back to Cloudflare quick tunnel..."
  curl -sL "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64" -o "$ROOT_DIR/cloudflared"
  chmod +x "$ROOT_DIR/cloudflared"
  "$ROOT_DIR/cloudflared" tunnel --url http://localhost:8080 --no-autoupdate > "$ROOT_DIR/tunnel.log" 2>&1 &
  sleep 5
  TUNNEL_URL=$(grep -o 'https://[a-zA-Z0-9-]*\.trycloudflare\.com' "$ROOT_DIR/tunnel.log" | head -n 1)
  echo "=========================================================="
  echo "🌐 TEMPORARY DASHBOARD URL: ${TUNNEL_URL:-Check tunnel.log}"
  echo "=========================================================="
fi

mkdir -p "$ROOT_DIR/app_rootfs/app"
cd "$ROOT_DIR/app_rootfs/app"

echo "5. Starting PRABATH-MD Go Binary ($BIN_PATH)..."
exec "$BIN_PATH"
