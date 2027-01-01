#!/usr/bin/env bash
# Launch the Codex binary that matches this machine.
# CODEX_HOME and the API keys stay on this drive.
# If the volume is mounted noexec, the binary is copied to a temp dir,
# run from there, and removed when the session exits.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

has_profile=0
profile=""
next_is_profile=0
for arg in "$@"; do
  if [ "$next_is_profile" -eq 1 ]; then
    profile="$arg"
    next_is_profile=0
    continue
  fi
  case "$arg" in
    --profile|-p)
      has_profile=1
      next_is_profile=1
      ;;
    --profile=*)
      has_profile=1
      profile="${arg#--profile=}"
      ;;
  esac
done
if [ "$has_profile" -ne 1 ] || [ -z "$profile" ]; then
  profiles=""
  for f in "$ROOT/home"/*.config.toml; do
    [ -e "$f" ] || continue
    name=$(basename "$f" .config.toml)
    profiles="${profiles:+$profiles }$name"
  done
  echo "codex: pass --profile. Choices: ${profiles:-tencent alibaba openrouter openai pluto-qwen4 pluto-cascade3}" >&2
  exit 1
fi

os=$(uname -s)
arch=$(uname -m)
case "$os:$arch" in
  Linux:x86_64) plat=linux-x64 ;;
  Linux:aarch64|Linux:arm64) plat=linux-arm64 ;;
  Darwin:arm64) plat=macos-arm64 ;;
  Darwin:x86_64) plat=macos-x64 ;;
  *)
    echo "codex: unsupported platform ${os} ${arch}" >&2
    exit 1
    ;;
esac

src="$ROOT/bin/$plat/codex"
if [ ! -f "$src" ]; then
  echo "codex: missing $src" >&2
  exit 1
fi

load_key() {
  local file="$1" var="$2" pass_path="$3" val=""
  if [ -s "$file" ]; then
    val=$(tr -d '\r\n' < "$file")
  elif command -v pass >/dev/null 2>&1; then
    val=$(pass show "$pass_path" 2>/dev/null | head -n1 | tr -d '\r') || true
  fi
  if [ -z "$val" ]; then
    echo "codex: no ${var}. Expected ${file} or pass ${pass_path}." >&2
    exit 1
  fi
  export "${var}=${val}"
}

case "$profile" in
  tencent) load_key "$ROOT/secrets/tencent.key" TENCENT_API_KEY tencent/api-key ;;
  alibaba) load_key "$ROOT/secrets/alibaba.key" ALIBABA_API_KEY alibaba-cloud/api-key ;;
  openrouter) load_key "$ROOT/secrets/openrouter.key" OPENROUTER_API_KEY openrouter/api-key ;;
  openai) load_key "$ROOT/secrets/openai.key" OPENAI_API_KEY openai/api-key ;;
  pluto-qwen4) load_key "$ROOT/secrets/pluto-qwen4.key" PLUTO_API_KEY pluto-qwen4/api-key ;;
  pluto-cascade3) load_key "$ROOT/secrets/pluto-cascade3.key" PLUTO_CASCADE3_API_KEY pluto-cascade3/api-key ;;
  *)
    echo "codex: unknown profile $profile. Choices: tencent alibaba openrouter openai pluto-qwen4 pluto-cascade3" >&2
    exit 1
    ;;
esac
# A leftover OpenAI key or base URL must not redirect Tencent, Alibaba, or OpenRouter.
if [ "$profile" != "openai" ]; then
  unset OPENAI_API_KEY OPENAI_BASE_URL
fi
export CODEX_HOME="$ROOT/home"

active_var="$(printf '%s' "$profile" | tr '[:lower:]' '[:upper:]')_API_KEY"
active_val=$(printenv "$active_var" || true)
case "$active_val" in
  YOUR_*) echo "codex: secrets/$profile.key still holds the placeholder. Run ./setup.sh or edit it." >&2; exit 1 ;;
esac

run="$src"
bwrap_dir="$ROOT/bin/$plat"
if ! "$src" --version >/dev/null 2>&1; then
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/codex-ventoy.XXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  cp "$src" "$tmp/codex"
  chmod 0755 "$tmp/codex"
  if [ -f "$ROOT/bin/$plat/bwrap" ]; then
    cp "$ROOT/bin/$plat/bwrap" "$tmp/bwrap"
    chmod 0755 "$tmp/bwrap"
  fi
  bwrap_dir="$tmp"
  run="$tmp/codex"
fi
if [ -x "$bwrap_dir/bwrap" ]; then
  export PATH="$bwrap_dir:${PATH}"
fi

catalog=""
if [ -n "$profile" ] && [ -f "$CODEX_HOME/${profile}.model_catalog.json" ]; then
  catalog="$CODEX_HOME/${profile}.model_catalog.json"
elif [ -f "$CODEX_HOME/model_catalog.json" ]; then
  catalog="$CODEX_HOME/model_catalog.json"
fi

if [ -n "$catalog" ]; then
  exec "$run" -c "model_catalog_json=\"$catalog\"" "$@"
fi

exec "$run" "$@"

