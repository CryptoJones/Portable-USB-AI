# Portable USB AI

Portable Codex setup for a USB drive (Windows / Linux / macOS), with Tencent
TokenHub, Alibaba Model Studio, and OpenRouter profiles.

## Setup

1. Download the Codex binaries (pinned to the version in `VERSION`):
   - Windows: `powershell -ExecutionPolicy Bypass -File setup.ps1`
   - Linux/macOS: `./setup.sh`

   The scripts fetch the official `openai/codex` GitHub release packages,
   verify SHA256 checksums, and install into `bin/` (gitignored).
2. The setup scripts prompt for your API keys (input hidden) and save them
   to `secrets/tencent.key`, `secrets/alibaba.key`, and `secrets/openrouter.key`
   on this drive only.
   Press Enter to skip and edit those files later. The committed files are
   placeholders, and the launchers refuse to start on a placeholder key.
   Never commit real keys.
3. Launch with a profile:
   - Windows: `launch.bat --profile tencent`
   - Linux/macOS: `./launch.sh --profile alibaba`
   - OpenRouter: `--profile openrouter` (default model `anthropic/claude-sonnet-4.5`)

## Layout

- `launch.bat` / `launch.sh` - load keys from `secrets/`, set `CODEX_HOME`
  to `home/`, and run the binary for the current platform.
- `home/` - `CODEX_HOME`: provider configs, model catalogs, skills.
- `secrets/` - API key files (placeholders in git).
- `bin/` - per-platform binaries, created by the setup scripts, not committed.
- `VERSION` - pinned Codex version used by the setup scripts.
