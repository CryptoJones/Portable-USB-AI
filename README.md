# Portable USB AI

Portable Codex setup for a USB drive (Windows / Linux / macOS), with Tencent
TokenHub, Alibaba Model Studio, OpenRouter, and OpenAI profiles, plus two local
Pluto profiles (Qwen4-35B-A3B and Nemotron Cascade-3 30B-A3B) served by
llama.cpp on the local network — one binary for local and cloud inference.

## Setup

1. Download the Codex binaries (pinned to the version in `VERSION`):
   - Windows: `powershell -ExecutionPolicy Bypass -File setup.ps1`
   - Linux/macOS: `./setup.sh`

   The scripts fetch the official `openai/codex` GitHub release packages,
   verify SHA256 checksums, and install into `bin/` (gitignored).
2. The setup scripts prompt for your API keys (input hidden) and save them
   to `secrets/tencent.key`, `secrets/alibaba.key`, `secrets/openrouter.key`, and `secrets/openai.key`
   on this drive only.
   Press Enter to skip any provider you do not use; edit its key file later. Skipping one
   provider does not block the others. Tencent, Alibaba, and OpenRouter do not sign in to
   OpenAI. The committed files are placeholders, and the launchers refuse to start on a
   placeholder key for the profile you selected. Never commit real keys. Setup never runs
   `codex login`.
3. Launch with a profile:
   - Windows: `launch.bat --profile tencent`
   - Linux/macOS: `./launch.sh --profile alibaba`
   - OpenRouter: `--profile openrouter` (default model `anthropic/claude-sonnet-4.5`)
   - OpenAI: `--profile openai` (default model `gpt-6.2-sol`)
   - Local Pluto: `--profile pluto-qwen4` or `--profile pluto-cascade3`
     (see "Local Pluto profiles" below)

## Models

Each profile has a catalog (`home/<profile>.model_catalog.json`) that feeds
the in-app `/model` picker. Pick a model at launch with `-m <slug>`:

    launch.bat --profile openrouter -m anthropic/claude-opus-4.5
    ./launch.sh --profile openai -m gpt-6.2-astra

Any slug your provider serves works with `-m`, even if it is not in the
catalog; add catalog entries to make models appear in `/model`.

## Local Pluto profiles

`pluto-qwen4` and `pluto-cascade3` point at the two llama.cpp `llama-server`
instances on the local Pluto host (`172.16.28.254`, ports 8086 and 8085). Both
speak the OpenAI Responses API, so Codex drives them exactly like the cloud
profiles — the same binary covers local and cloud inference.

The Pluto servers do not enforce auth, so these profiles ship with committed
placeholder keys (`secrets/pluto-qwen4.key`, `secrets/pluto-cascade3.key`) and
need no setup. They do require network access to the Pluto host.

Both catalogs expose `low` / `medium` / `high` / `xhigh` reasoning levels; the
default is `high`. Change it in `home/pluto-qwen4.config.toml` or
`home/pluto-cascade3.config.toml` (`model_reasoning_effort`).

## Layout

- `launch.bat` / `launch.sh` - load keys from `secrets/`, set `CODEX_HOME`
  to `home/`, and run the binary for the current platform.
- `home/` - `CODEX_HOME`: provider configs, model catalogs, skills.
- `secrets/` - API key files (placeholders in git).
- `bin/` - per-platform binaries, created by the setup scripts, not committed.
- `VERSION` - pinned Codex version used by the setup scripts.
