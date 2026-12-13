#!/usr/bin/env bash
# Download the pinned Codex release into bin/<platform>/ and configure API keys.
# This also repairs home/ so `codex --profile tencent` uses Tencent TokenHub.
# It never runs `codex login`. That command stores an OpenAI credential and
# leaves people who do not use OpenAI stuck.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
VERSION=${1:-$(tr -d '\r\n' < "$ROOT/VERSION")}

strip_bom() {
  local f="$1" sig tmp
  [ -f "$f" ] || return 0
  sig=$(od -An -t x1 -N 3 "$f" | tr -d ' \n')
  if [ "$sig" = "efbbbf" ]; then
    tmp=$(mktemp)
    tail -c +4 "$f" > "$tmp"
    mv "$tmp" "$f"
    echo "Stripped UTF-8 BOM from ${f#"$ROOT"/}"
  fi
}

rewrite_if_changed() {
  local dest="$1" tmp="$2" message="$3"
  if cmp -s "$dest" "$tmp"; then
    rm -f "$tmp"
  else
    mv "$tmp" "$dest"
    echo "$message"
  fi
}

repair_config() {
  local f="$ROOT/home/config.toml" tmp tmp2
  [ -f "$f" ] || { echo "setup: missing home/config.toml" >&2; exit 1; }
  tmp=$(mktemp)
  awk '
    { sub(/\r$/, "") }
    $0 == "[model_providers.openai]" { print "[model_providers.openai-api]"; next }
    { gsub("https://tokenhub-intl.tencentcloudmaas.com/plan/openai/v1", "https://tokenhub-intl.tencentcloudmaas.com/plan/v3"); print }
  ' "$f" > "$tmp"
  tmp2=$(mktemp)
  awk '
    function flush() {
      if (inside && !saw) print "requires_openai_auth = false"
    }
    { sub(/\r$/, "") }
    /^\[model_providers\./ {
      flush()
      inside = 1
      saw = 0
      print
      next
    }
    inside && /^\[/ {
      flush()
      inside = 0
    }
    inside && $0 == "requires_openai_auth = false" { saw = 1 }
    inside && $0 == "" && !saw {
      print "requires_openai_auth = false"
      saw = 1
    }
    { print }
    END { flush() }
  ' "$tmp" > "$tmp2"
  mv "$tmp2" "$tmp"
  if ! grep -q '^\[model_providers\.tencent\]$' "$tmp"; then
    cat >> "$tmp" <<'EOF'

[model_providers.tencent]
name = "Tencent TokenHub Token Plan"
base_url = "https://tokenhub-intl.tencentcloudmaas.com/plan/v3"
env_key = "TENCENT_API_KEY"
wire_api = "responses"
requires_openai_auth = false
stream_idle_timeout_ms = 300000
EOF
  fi
  rewrite_if_changed "$f" "$tmp" "Updated home/config.toml. Custom providers do not require an OpenAI login."
}

repair_openai_profile() {
  local f="$ROOT/home/openai.config.toml" tmp
  [ -f "$f" ] || return 0
  tmp=$(mktemp)
  awk '
    { sub(/\r$/, "") }
    $0 == "model_provider = \"openai\"" { print "model_provider = \"openai-api\""; next }
    { print }
  ' "$f" > "$tmp"
  rewrite_if_changed "$f" "$tmp" "Pointed the openai profile at openai-api. The id openai is reserved and blocks every profile."
}

repair_tencent_profile() {
  local f="$ROOT/home/tencent.config.toml" tmp
  tmp=$(mktemp)
  if [ -f "$f" ]; then
    awk '
      { sub(/\r$/, "") }
      /^\[model_provider_config\.openapi\]/ { skip = 1; next }
      skip && /^\[/ { skip = 0 }
      skip { next }
      { gsub("https://tokenhub-intl.tencentcloudmaas.com/plan/openai/v1", "https://tokenhub-intl.tencentcloudmaas.com/plan/v3"); print }
    ' "$f" > "$tmp"
  fi
  if ! grep -q '^model_provider = "tencent"$' "$tmp"; then
    cat > "$tmp" <<'EOF'
model = "hy4"
model_provider = "tencent"
model_reasoning_effort = "high"

[tui]
screen_reader_detection_done = true
EOF
  fi
  if [ -f "$f" ]; then
    rewrite_if_changed "$f" "$tmp" "Rewrote home/tencent.config.toml. --profile tencent uses Tencent TokenHub, not OpenAI."
  else
    mv "$tmp" "$f"
    echo "Wrote home/tencent.config.toml for --profile tencent."
  fi
}

verify_provider() {
  local id="$1" url="$2" envname="$3"
  awk -v id="$id" -v url="$url" -v envname="$envname" '
    $0 == "[model_providers." id "]" { inside = 1; next }
    inside && /^\[/ { inside = 0 }
    inside && index($0, url) { saw_url = 1 }
    inside && $0 == "env_key = \"" envname "\"" { saw_env = 1 }
    inside && $0 == "wire_api = \"responses\"" { saw_wire = 1 }
    inside && $0 == "requires_openai_auth = false" { saw_auth = 1 }
    END { exit (saw_url && saw_env && saw_wire && saw_auth) ? 0 : 1 }
  ' "$ROOT/home/config.toml"
}

require_profile() {
  local file="$1" provider="$2"
  if ! grep -q "^model_provider = \"$provider\"$" "$ROOT/home/$file"; then
    echo "setup: home/$file must set model_provider = \"$provider\"." >&2
    exit 1
  fi
}

ensure_home() {
  local f
  shopt -s nullglob
  for f in "$ROOT/home"/*.toml "$ROOT/home"/*.json; do
    strip_bom "$f"
  done
  shopt -u nullglob
  repair_config
  repair_openai_profile
  repair_tencent_profile
  verify_provider tencent "https://tokenhub-intl.tencentcloudmaas.com/plan/v3" TENCENT_API_KEY || {
    echo "setup: home/config.toml Tencent provider is incomplete." >&2
    exit 1
  }
  verify_provider alibaba "https://token-plan.ap-southeast-1.maas.aliyuncs.com/compatible-mode/v1" ALIBABA_API_KEY || {
    echo "setup: home/config.toml Alibaba provider is incomplete." >&2
    exit 1
  }
  verify_provider openrouter "https://openrouter.ai/api/v1" OPENROUTER_API_KEY || {
    echo "setup: home/config.toml OpenRouter provider is incomplete." >&2
    exit 1
  }
  verify_provider openai-api "https://api.openai.com/v1" OPENAI_API_KEY || {
    echo "setup: home/config.toml OpenAI provider is incomplete." >&2
    exit 1
  }
  require_profile tencent.config.toml tencent
  require_profile alibaba.config.toml alibaba
  require_profile openrouter.config.toml openrouter
  require_profile openai.config.toml openai-api
  shopt -s nullglob
  for f in "$ROOT/home"/*.model_catalog.json; do
    if ! grep -q '"supported_reasoning_levels"' "$f"; then
      echo "setup: ${f#"$ROOT"/} is missing supported_reasoning_levels. Codex will not start." >&2
      exit 1
    fi
  done
  shopt -u nullglob
}

setup_keys() {
  mkdir -p "$ROOT/secrets"
  local provider keyfile current entered
  for provider in tencent alibaba openrouter openai; do
    keyfile="$ROOT/secrets/$provider.key"
    current=""
    if [ -f "$keyfile" ]; then current=$(tr -d '\r\n' < "$keyfile"); fi
    case "$current" in
      ""|YOUR_*)
        entered=""
        printf "Paste your %s API key (input hidden). Press Enter to skip if you don't use this provider: " "$provider"
        if [ -t 0 ]; then
          read -r -s entered || entered=""
          echo
        else
          read -r entered || entered=""
        fi
        if [ -n "$entered" ]; then
          printf '%s\n' "$entered" > "$keyfile"
          echo "Saved $provider key to secrets/$provider.key"
        else
          if [ ! -s "$keyfile" ]; then
            printf 'YOUR_%s_API_KEY\n' "$(printf '%s' "$provider" | tr '[:lower:]' '[:upper:]')" > "$keyfile"
          fi
          echo "Skipped $provider. The other profiles still launch, and none of them sign in to OpenAI unless you chose the openai profile."
        fi
        ;;
      *) echo "$provider key already configured." ;;
    esac
  done
}

print_next() {
  echo "Tencent does not use an OpenAI account. Start it with:"
  echo "  ./launch.sh --profile tencent"
  echo "Other profiles: alibaba, openrouter, openai"
}

ensure_home

os=$(uname -s); arch=$(uname -m)
case "$os:$arch" in
  Linux:x86_64) plat=linux-x64; target=x86_64-unknown-linux-musl; bwrap_arch=x86_64 ;;
  Linux:aarch64|Linux:arm64) plat=linux-arm64; target=aarch64-unknown-linux-musl; bwrap_arch=aarch64 ;;
  Darwin:arm64) plat=macos-arm64; target=aarch64-apple-darwin; bwrap_arch= ;;
  Darwin:x86_64) plat=macos-x64; target=x86_64-apple-darwin; bwrap_arch= ;;
  *) echo "setup: unsupported platform $os $arch" >&2; exit 1 ;;
esac

dest="$ROOT/bin/$plat"
if [ -x "$dest/codex" ]; then
  echo "Codex already installed at $dest (delete it to reinstall)."
  setup_keys
  print_next
  exit 0
fi

base="https://github.com/openai/codex/releases/download/rust-v$VERSION"
asset="codex-package-$target.tar.gz"
work=$(mktemp -d "${TMPDIR:-/tmp}/codex-setup.XXXXXX")
trap 'rm -rf "$work"' EXIT

echo "Downloading $asset (rust-v$VERSION)..."
curl -fL --retry 3 -o "$work/$asset" "$base/$asset"
curl -fL --retry 3 -o "$work/SHA256SUMS" "$base/codex-package_SHA256SUMS"
expected=$(grep " $asset\$" "$work/SHA256SUMS" | awk '{print $1}' || true)
[ -n "$expected" ] || { echo "setup: no checksum for $asset" >&2; exit 1; }
if command -v sha256sum >/dev/null 2>&1; then
  actual=$(sha256sum "$work/$asset" | awk '{print $1}')
else
  actual=$(shasum -a 256 "$work/$asset" | awk '{print $1}')
fi
[ "$actual" = "$expected" ] || { echo "setup: SHA256 mismatch for $asset" >&2; exit 1; }
echo "SHA256 verified."

mkdir -p "$work/stage"
tar -xzf "$work/$asset" -C "$work/stage"
if [ -d "$work/stage/bin" ]; then
  mv "$work/stage/bin/"* "$work/stage/"
  rmdir "$work/stage/bin"
fi
mkdir -p "$dest"
cp -R "$work/stage/." "$dest/"
[ -f "$dest/codex" ] || { echo "setup: expected $dest/codex after install" >&2; exit 1; }
chmod +x "$dest/codex"

if [ -n "$bwrap_arch" ]; then
  bwrap_name="bwrap-$bwrap_arch-unknown-linux-musl"
  if curl -fL --retry 3 -o "$work/$bwrap_name.tar.gz" "$base/$bwrap_name.tar.gz"; then
    mkdir -p "$work/bwrap-stage"
    tar -xzf "$work/$bwrap_name.tar.gz" -C "$work/bwrap-stage"
    if [ -f "$work/bwrap-stage/$bwrap_name" ]; then
      cp "$work/bwrap-stage/$bwrap_name" "$dest/bwrap"
      chmod +x "$dest/bwrap"
    else
      echo "setup: warning: bwrap binary not found in archive; sandboxed execution may be unavailable." >&2
    fi
  else
    echo "setup: warning: could not fetch bwrap; sandboxed execution may be unavailable." >&2
  fi
fi

echo "Installed Codex $VERSION to $dest"
setup_keys
print_next
