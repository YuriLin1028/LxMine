#!/bin/bash
# Rebuild the shared stage without rewriting the other platforms' tracked files.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
folia=packages/folia-stage
desktop=apps/desktop
harmony=apps/harmony/entry/src/main
vite=$folia/node_modules/vite/bin/vite.js
json5=$desktop/node_modules/json5/dist/index.min.js
if [[ ! -f "$vite" || ! -f "$json5" ]]; then
  echo "请按 docs/APPLE.md 安装 Folia 和桌面端锁定依赖。" >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/$desktop"/{scripts,shared,public/lxmine,node_modules/json5/dist} \
  "$work/$harmony"/{ets/model,resources/base,resources/rawfile} "$work/$folia"
cp "$folia/LICENSE" "$work/$folia/"
cp "$desktop"/{LICENSE,NOTICE.md} "$work/$desktop/"
cp "$desktop/scripts/build-harmony-stage.mjs" "$work/$desktop/scripts/"
cp "$desktop"/shared/lx-{discovery,catalogue,playlists,song-assets}.cjs "$work/$desktop/shared/"
cp "$desktop"/public/lxmine/{pagination.js,logo-{lm,hw,tx,wy,kg,kw}.png} "$work/$desktop/public/lxmine/"
cp "$json5" "$work/$json5"
cp -R "$desktop/public/mine-stage" "$work/$desktop/public/"
cp -R "$harmony/resources/rawfile/lx-runtime" "$work/$harmony/resources/rawfile/"
cp -R "$harmony/resources/base/media" "$work/$harmony/resources/base/"
(
  cd "$folia"
  node "$root/$vite" build --emptyOutDir --outDir "$work/$desktop/public/mine-stage/folia-stage"
)
node "$work/$desktop/scripts/build-harmony-stage.mjs"
node apps/apple/sync-resources.cjs "$work"
apps/apple/verify-assets.sh apps/apple/AppleResources
