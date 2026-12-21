#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"

VIMRUNTIME=$(nvim --headless --clean -c 'lua io.write(vim.env.VIMRUNTIME)' -c 'qa!' 2>/dev/null)
if [ -z "$VIMRUNTIME" ] || [ ! -d "$VIMRUNTIME" ]; then
  echo "scripts/check.sh: failed to resolve VIMRUNTIME from nvim" >&2
  exit 1
fi
export VIMRUNTIME

exec lua-language-server --configpath .luarc.json --check=.
