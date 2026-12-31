#!/usr/bin/env bash
set -euo pipefail

# These two public 3D Valley library assets are CC0 and need no API key.
# The download endpoint redirects to the asset CDN; curl follows that redirect.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

mkdir -p assets/characters assets/environment

curl -fL --retry 3 --retry-delay 2 \
  "https://3dvalley.com/api/v1/assets/oga:byzmod3d.MODELO_ZE/download?format=glb" \
  -o assets/characters/modele_ze.glb

curl -fL --retry 3 --retry-delay 2 \
  "https://3dvalley.com/api/v1/assets/cd:retro-industrial-psx.Leanto_B/download?format=glb" \
  -o assets/environment/leanto_camp.glb

for asset in assets/characters/modele_ze.glb assets/environment/leanto_camp.glb; do
  test -s "$asset"
  magic="$(head -c 4 "$asset")"
  if [ "$magic" != "glTF" ]; then
    echo "::error::Downloaded file is not a GLB: $asset"
    exit 1
  fi
  printf '%s %s bytes\n' "$asset" "$(stat -c '%s' "$asset")"
done
