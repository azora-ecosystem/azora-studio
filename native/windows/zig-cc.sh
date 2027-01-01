#!/usr/bin/env bash
set -eu
source_file="${!#}"
exec zig cc -target x86_64-windows-gnu "$@" -o "$(basename "$source_file" .c).o"
