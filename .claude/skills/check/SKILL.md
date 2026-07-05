---
name: check
description: Run the full Pinchflat pre-commit/CI gate (mix check — compiler warnings, mix format, sobelow, prettier, ExUnit). Use before committing, opening a PR, or when the user asks to verify/lint/check the code.
---

# check

Run this repo's canonical quality gate. CI runs `mix check --no-fix --no-retry`, so match that intent locally.

## Steps

1. From the repo root, run:
   ```bash
   mix check
   ```
   Locally this auto-fixes formatting (`.check.exs` sets `fix: true`). `mix check` bundles: compiler (warnings), `mix format`, sobelow (security), prettier (`yarn run lint:check`), and ExUnit.

2. If you want the exact CI behavior (no auto-fix, no retries):
   ```bash
   mix check --no-fix --no-retry
   ```

3. To run pieces individually when debugging a failure:
   - Tests only: `mix test` (single: `mix test test/pinchflat/media_test.exs:42`)
   - Elixir format: `mix format`
   - Credo (not part of `mix check`): `mix credo --config-file=tooling/.credo.exs`
   - Prettier fix: `yarn run lint:fix`
   - Security: `mix sobelow --config`

## Notes
- Tests mock `yt-dlp`/`ffmpeg`/`deno` — no real binaries required.
- `TODO`/`FIXME` tags fail Credo (`exit_status: 2`) but Credo is separate from `mix check`.
- Report the outcome faithfully: if a stage fails, show the failing output; don't claim success on a failing gate.
