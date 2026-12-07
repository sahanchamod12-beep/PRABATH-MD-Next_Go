#!/bin/bash
set -e

REPO="prabathlk/prabath-md-next"
TAG="stable"

echo "1. Fetching GHCR token..."
TOKEN=$(curl -s "https://ghcr.io/token?scope=repository:${REPO}:pull" | grep -o '"token":"[^"]*' | cut -d'"' -f4)

echo "2. Fetching image manifest..."
MANIFEST=$(curl -s -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json" \
  "https://ghcr.io/v2/${REPO}/manifests/${TAG}")

# Multi-arch image එකක් නම් linux/amd64 digest එක ගැනීම
AMD64_DIGEST=$(echo "$MANIFEST" | tr -d '\n ' | grep -o '{"digest":"sha256:[^"]*","mediaType":"[^"]*","platform":{"architecture":"amd64","os":"linux"}}' | grep -o 'sha256:[^"]*' | head -n 1)

if [ -n "$AMD64_DIGEST" ]; then
  MANIFEST=$(curl -s -H "Authorization: Bearer $TOKEN" \
    -H "Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json" \
    "https://ghcr.io/v2/${REPO}/manifests/${AMD64_DIGEST}")
fi

mkdir -p app_rootfs

echo "3. Downloading and extracting image layers..."
LAYERS=$(echo "$MANIFEST" | grep -o '"digest":"sha256:[^"]*' | cut -d'"' -f4 | tail -n +2)

for LAYER in $LAYERS; do
  curl -sL -H "Authorization: Bearer $TOKEN" \
    "https://ghcr.io/v2/${REPO}/blobs/${LAYER}" | tar -xzf - -C app_rootfs 2>/dev/null || true
done

# Image config එකෙන් Entrypoint/Cmd හෝ executable binary එක හොයාගැනීම
BIN_PATH=$(find app_rootfs -maxdepth 3 -type f -executable ! -path "*/bin/*" ! -path "*/usr/*" ! -path "*/lib/*" ! -path "*/etc/*" | head -n 1)

if [ -z "$BIN_PATH" ]; then
  echo "Error: Binary not found in extracted layers!"
  ls -la app_rootfs
  exit 1
fi

echo "4. Starting PRABATH-MD Go Binary ($BIN_PATH)..."
chmod +x "$BIN_PATH"
cd "$(dirname "$BIN_PATH")"
./"$(basename "$BIN_PATH")"
