#!/usr/bin/env sh
set -eu

# Install awesome-raymarch-plugins into Raymarch's Linux plugins directory.
# Usage: ./install.sh [plugin-id ...]

SRC_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/raymarch/plugins"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  printf '%s\n' "Usage: ./install.sh [plugin-id ...]"
  printf '%s\n' "Installs all plugins (or only the named ones) into: $DEST"
  exit 0
fi

mkdir -p -- "$DEST"

if [ "$#" -eq 0 ]; then
  cp -R -- "$SRC_DIR"/plugins/* "$DEST"/
  printf '%s\n' "Installed all plugins to $DEST"
else
  for name in "$@"; do
    case "$name" in
      ''|*[!A-Za-z0-9_-]*)
        printf 'error: invalid plugin name: %s\n' "$name" >&2
        exit 1
        ;;
    esac
    if [ ! -e "$SRC_DIR/plugins/$name" ]; then
      printf 'error: plugin not found: %s\n' "$name" >&2
      exit 1
    fi
    rm -rf -- "${DEST:?}/$name"
    cp -R -- "$SRC_DIR/plugins/$name" "$DEST/$name"
    printf 'Installed %s to %s/%s\n' "$name" "$DEST" "$name"
  done
fi

if command -v raymarch >/dev/null 2>&1; then
  raymarch --check
fi
