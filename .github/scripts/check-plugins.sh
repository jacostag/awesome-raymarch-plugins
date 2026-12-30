#!/usr/bin/env bash
set -euo pipefail

# Validate Lua syntax, Raymarch plugin headers/IDs, and run all Lua 5.4 tests.

if ! command -v lua5.4 >/dev/null 2>&1; then
  echo "error: lua5.4 is required on PATH" >&2
  exit 1
fi

check_syntax() {
  local file="$1"
  CHECK_FILE="$file" lua5.4 -e 'local _, err = loadfile(os.getenv("CHECK_FILE")); if err then io.stderr:write(err .. "\n"); os.exit(1) end'
}

echo "==> Checking Lua 5.4 syntax"
while IFS= read -r -d '' file; do
  check_syntax "$file"
done < <(find plugins lua Tests/Lua -type f -name '*.lua' -print0 | sort -z)

echo "==> Checking Raymarch plugin headers and runner compilation"
checked=0
while IFS= read -r -d '' file; do
  if grep -q '\[\[[[:space:]]*raymarch' < <(head -n 5 "$file"); then
    rel="${file#./}"
    stripped="${rel#plugins/}"
    dir_part="$(dirname "$stripped")"
    base_part="$(basename "$stripped" .lua)"

    if [[ "$dir_part" == "." ]]; then
      stem="$base_part"
    elif [[ "$base_part" == "init" ]]; then
      stem="${dir_part//\//-}"
    else
      stem="${dir_part//\//-}-${base_part}"
    fi

    if [[ ! "$stem" =~ ^[A-Za-z0-9_-]+$ ]]; then
      echo "error: invalid plugin stem '$stem' derived from $rel" >&2
      exit 1
    fi

    mapfile -t cmds < <(awk '
      /^--\[\[raymarch/ { in_hdr=1; next }
      in_hdr && /^\]\]/ { exit }
      in_hdr && /^\[commands\.[^]]+\]/ {
        line=$0
        sub(/^\[commands\./, "", line)
        sub(/\].*$/, "", line)
        print line
      }
    ' "$file")

    if [[ "${#cmds[@]}" -eq 0 ]]; then
      echo "error: no [commands.<name>] entry found in $rel" >&2
      exit 1
    fi

    for cmd in "${cmds[@]}"; do
      if [[ ! "$cmd" =~ ^[A-Za-z0-9_-]+$ ]]; then
        echo "error: invalid command id '$cmd' in $rel" >&2
        exit 1
      fi
    done

    # shellcheck disable=SC2094
    RAYMARCH_LUA_FILE="$rel" \
      RAYMARCH_COMMAND_ID="plugin:${stem}:${cmds[0]}" \
      RAYMARCH_CHECK=1 \
      lua5.4 lua/runner.lua < "$rel"
    checked=$((checked + 1))
  fi
done < <(find plugins -type f -name '*.lua' -print0 | sort -z)
echo "    Checked ${checked} headered plugin file(s)."

echo "==> Running Lua 5.4 test suites"
for test_file in Tests/Lua/*.lua; do
  echo "    -> $test_file"
  lua5.4 "$test_file"
done

echo "==> All plugin checks and tests passed."
