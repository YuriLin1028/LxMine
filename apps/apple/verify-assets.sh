#!/bin/bash
set -euo pipefail
manifest="$(cd "$(dirname "$0")" && pwd)/Config/resources.sha256"
base="$1"
if [[ -d "$base/Contents/Resources" ]]; then base="$base/Contents/Resources"; fi
resources="$base/AppleResources"
if [[ "$(basename "$base")" == AppleResources ]]; then resources="$base"; fi
cmp "$manifest" "$resources/resources.sha256"
(cd "$resources"; shasum -a 256 -c "$manifest" >/dev/null)
if [[ -n "$(find "$resources" -type l -print -quit)" ]]; then echo "资源目录中存在链接"; exit 1; fi
while IFS= read -r -d '' file; do
  case "$file" in
    */sources/*|*/音源/*|*/dev-source.js|*/lx-sources-default.json|*/private-test-sources.json) echo "禁止打包 $file"; exit 1;;
  esac
  if [[ "$file" == "$resources/"* ]]; then
    rel=${file#"$resources/"}
    [[ "$rel" == resources.sha256 ]] && continue
    grep -Fqx -- "$rel" <(cut -c67- "$manifest") || { echo "非共享资源 $file"; exit 1; }
  elif [[ "$file" =~ \.[cCmM]?[jJ][sS]$ ]]; then echo "非共享脚本 $file"; exit 1
  fi
done < <(find "$base" -type f -print0)
echo "共享资源校验通过"
