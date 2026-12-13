#!/bin/sh
set -eu

script_name=${1:?ElixirLS script name is required}
shift

case "$script_name" in
  elixir_check.sh|language_server.sh|debug_adapter.sh) ;;
  *)
    echo "Unsupported ElixirLS entrypoint: $script_name" >&2
    exit 2
    ;;
esac

project_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
extension_release=$(printf '%s\n' "$HOME"/.vscode-server/extensions/jakebecker.elixir-ls-*/elixir-ls-release | sort -V | tail -n 1)

if [ ! -d "$extension_release" ]; then
  echo "Could not find the installed ElixirLS release" >&2
  exit 1
fi

cd "$project_root"
exec "$extension_release/$script_name" "$@"
