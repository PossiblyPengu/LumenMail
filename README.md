# Lumen Mail — iOS basis

A calm, AI-powered email client for iPhone and iPad. This repository is the iOS foundation; the web client comes after.

## What is in this basis

- **Inbox with AI triage** — a Lumen Brief card, Focus / All mail toggle, and separate **Needs you** and **Can wait** sections.
- **Lumen Insight** — every incoming conversation gets an on-device summary, a short to-do checklist, a deadline, a priority, a category, and three ready-to-send suggested replies.
- **Threads and folders** — Inbox, Starred, Sent, Drafts, Archive, and Trash, with search, swipe actions, and a detail view.
- **Compose, reply, and drafts** — AI-drafted replies, AI drafting for new messages, tone controls (Shorter, Friendlier, Formal), save draft, and send. Replies and sent messages are stored in the conversation.
- **Lumen assistant** — ask "Catch me up", "What needs a reply?", "Any deadlines?", "What can wait?", or search your inbox in plain language.
- **Local persistence** — the sample mailbox and every change are saved as JSON in Application Support.
- **No keys required** — the app works offline on the on-device engine. Cloud AI is optional, keyless, and runs on your own Cloudflare Worker.

## How the AI works

1. **On-device engine (default, free, offline)**
   `LumenMail/AI/Analyzer.swift` and `LocalAssistant.swift` handle triage, summaries, action items, suggested replies, rewriting, and inbox questions. Every cloud feature falls back to this layer.

2. **Lumen Cloud (optional, free, your Cloudflare backend)**
   `backend/cloudflare/` is a Cloudflare Worker that uses the Workers AI binding (free daily allocation on the Workers Free plan) and exposes an OpenAI-compatible `POST /v1/chat/completions` endpoint. No provider API key lives in the app. Paste your deployed Worker URL into **Settings → Lumen Cloud** to turn it on. If the backend is unreachable, rate-limited, or out of free allocation, the app falls back on-device and tells you.

   Deployment options (GitHub Actions or Wrangler) are in [`backend/cloudflare/README.md`](backend/cloudflare/README.md). The default model is `@cf/meta/llama-3.3-70b-instruct-fp8-fast`.

## Project layout

```
LumenMail/                  SwiftUI app (iOS 26+)
  Models.swift              Mail, thread, and AI analysis models
  SeedData.swift            Sample mailbox
  MailStore.swift           Local persistence and mail actions
  Theme.swift               Brand colours and helpers
  AI/
    Analyzer.swift          On-device triage and rewriting
    LocalAssistant.swift    On-device inbox assistant
    AIEngine.swift          Cloudflare transport, prompts, fallbacks
  Views/                    Inbox, thread detail, compose, assistant, settings
  Assets.xcassets/          App icon and accent colour
backend/cloudflare/         Free Workers AI backend (worker.js, wrangler.toml, README)
.github/workflows/          iOS release pipeline and Cloudflare Worker deploy
Tools/                      Release scripts (publish-release.sh, make-altstore-source.py, make-update-feed.py)
LumenMailTests/             Unit tests for the analyzer, store, and config
```

## Install with FlareStore

Every push to `main` builds an unsigned IPA and publishes it as a GitHub release tagged `v1.0.<run>` — the project's major.minor plus the workflow run number, which is also the build number — marked **Latest**, carrying `LumenMail.ipa`, `update.json`, and `altstore.json`. The same three files are copied to the rolling `ios-latest` prerelease.

In FlareStore, open App Repositories, tap add, and paste the source:

```
https://raw.githubusercontent.com/PossiblyPengu/LumenMail/flarestore/apps.json
```

This is the generated `apps.json` on the `flarestore` branch, replaced on every release. Use the `raw.githubusercontent.com` URL: FlareStore reads a `github.com/.../releases/...` URL as a GitHub releases feed, which lists each release as a separate app.

Pull requests and manual runs of the **iOS release** workflow build the IPA without publishing it. The pipeline follows Vivarium Reader's release setup: `Tools/publish-release.sh` versions and publishes each build, `make-altstore-source.py` writes the FlareStore source with every release newest first (also stored as `altstore.json` on each release and on `ios-latest`), and `make-update-feed.py` writes the update feed. The app's bundle identifier is `io.github.possiblypengu.lumenmail`.

## Try it

Tap **Run** to build and open the app in the simulator. It opens with a sample mailbox and the on-device engine already working.

The earlier web prototype is kept in the surrounding project folder for the web milestone.
