#!/bin/bash
set -euo pipefail

project_root=$(cd "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$project_root"
eval "$(/usr/bin/mise env -s bash)"
exec elixir "$@"
