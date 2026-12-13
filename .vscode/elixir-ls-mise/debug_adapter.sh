#!/bin/sh
exec "$(dirname -- "$0")/run.sh" debug_adapter.sh "$@"
