#!/usr/bin/env bash
# Download the pinned Codex release into bin/<platform>/ and configure API keys.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
VERSION=${1:-$(tr -d '\r\n' < "$ROOT/VERSION")}

setup_keys() {
  mkdir -p "$ROOT/secrets"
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
          echo "setup: skipped $provider - edit secrets/$provider.key before launching." >&2
        fi
        ;;
      *) echo "$provider key already configured." ;;
    esac
  done
}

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