#!/bin/sh
# Puts the latest release of llx and lua-midi in a directory and, in a
# GitHub Actions job, adds it to LUA_PATH for the steps that follow.
set -eu
deps=$1
mkdir -p "$deps"
for name in llx lua-midi; do
  url="https://github.com/alexames/$name.git"
  tag=$(git ls-remote --tags --refs --sort=-v:refname "$url" 'v*' \
    | sed 's|.*refs/tags/||' | grep -E '^v[0-9.]+$' | head -n 1)
  echo "$name $tag"
  git clone --quiet --depth 1 --branch "$tag" "$url" "$deps/$name-checkout"
  mv "$deps/$name-checkout/src" "$deps/$name"
done
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "LUA_PATH=$deps/?.lua;$deps/?/init.lua;;" >> "$GITHUB_ENV"
fi
