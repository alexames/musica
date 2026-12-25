#!/bin/bash
# Installs musica and what it depends on with LuaRocks, on a stock Lua, and
# runs the tests.
# Usage: test_versions.sh <5.1.5|5.2.4|5.3.6|5.4.8|5.5.0|luajit>
# Needs a C++20 compiler, CMake, git, curl, unzip and libz3-dev.
set -euo pipefail
version=$1
luarocks=3.13.0
server=${SERVER:-https://alexames.github.io/luarocks-repository}
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
prefix=$work/prefix interpreter=lua
cd "$work"

quietly() {
  "$@" > step.log 2>&1 || { tail -n 40 step.log; exit 1; }
}

mkdir lua luarocks
if [ "$version" = luajit ]; then
  interpreter=luajit
  quietly git clone --depth 1 --branch v2.1 https://github.com/LuaJIT/LuaJIT.git lua
  quietly make -C lua -j4 PREFIX="$prefix"
  quietly make -C lua install PREFIX="$prefix"
  [ -e "$prefix/bin/luajit" ] || ln -s luajit-* "$prefix/bin/luajit"
else
  curl --fail --silent --show-error --location --retry 3 \
    "https://www.lua.org/ftp/lua-$version.tar.gz" | tar -xz --strip-components=1 -C lua
  # As "make linux" does, without readline.
  quietly make -C lua/src all -j4 \
    MYCFLAGS="-DLUA_USE_POSIX -DLUA_USE_DLOPEN" MYLIBS="-Wl,-E -ldl"
  quietly make -C lua install INSTALL_TOP="$prefix"
fi

curl --fail --silent --show-error --location --retry 3 \
  "https://luarocks.github.io/luarocks/releases/luarocks-$luarocks.tar.gz" \
  | tar -xz --strip-components=1 -C luarocks
cd luarocks
quietly ./configure --prefix="$prefix" --with-lua="$prefix" \
  --with-lua-interpreter="$interpreter"
quietly make
quietly make install
export PATH="$prefix/bin:$PATH"
export HOME=$work  # Leaves out the rocks of the user.
unset LUA_PATH LUA_CPATH LUA_INIT
"$interpreter" -v

cp -r "$root" "$work/checkout"
cd "$work/checkout"
quietly luarocks make --server="$server" musica-scm-1.rockspec
rm -f step.log
luarocks list --porcelain
eval "$(luarocks path)"

echo "=== the installed rock ==="
cd "$work"
cat > example.lua <<'EOF'
local musica = require 'musica'
local generation = require 'musica.generation'
local figure = generation.Generator{
  seed=1,
  context={num_notes=4},
  rules={
    generation.InScaleRule{scale=musica.Scale{
      tonic=musica.Pitch.d4, mode=musica.Mode.dorian}},
    generation.StartOnPitchRule{pitch=musica.Pitch.d4},
    generation.TotalDurationRule{exact_total=4},
  },
}:generate_one()
assert(figure and figure.notes[1].pitch == musica.Pitch.d4)
print('generated a melody')
EOF
"$interpreter" example.lua

cd "$work/checkout/tests"
status=0
for f in test_*.lua; do
  echo "=== $f ==="
  LUA_INIT=@support/use_sources.lua "$interpreter" "$f" || status=1
done
exit $status
