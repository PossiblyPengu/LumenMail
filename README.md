# Lumen Mail

A calm, simple email app for people with ADHD and autism. Every screen is built to lower load: plain words, one clear next step, and less shown by default. This repository is the iOS app; the web client comes after.

## Design

- **One thing at a time.** The inbox starts with a single email and one button. The rest waits below.
- **Plain and literal.** Summaries keep the key facts and asks in a few clear sentences. Copy says exactly what is happening and what to do.
- **Quiet by default.** A crisp editorial page: near-white canvas, deep charcoal ink, one muted moss accent, a warm clay highlight, hairline borders, large serif headings over clean sans body text, and rounded cards with only a hint of depth. Still no red badges, no counts on the tab bar, and no pressure language.
- **Details on request.** "Can wait" is folded away, the full email is shown, and connection settings sit behind a disclosure.
- **Works offline.** The same calm tools work with no network and no account.

## What is in this basis

- **Calm inbox** — one "Start here" email, up to three more that need a reply, and a folded "Can wait" section.
- **In short** — each incoming email gets a detailed summary that keeps the key facts and asks, one next step, a deadline when there is one, and three quick replies. The full email is always shown, with the summary in a pop-up at the bottom next to "What does this mean?".
- **Focus mode** — open any email in a distraction-free full-screen view with only the short version, one next step, and a Reply button. Done returns to the inbox without marking the email read or archiving it.
- **Snooze and gentle reminders** — snooze any conversation from its action menu until later today, tomorrow, next week, or a chosen time. Snoozed mail waits in the Snoozed folder and returns to the inbox quietly, with optional local notifications; sent mail can get a single quiet follow-up reminder when no reply has arrived.
- **Sender cleanup** — Settings groups mail by sender and lists the senders with the most unread or skipped mail. Unsubscribe in one tap to hide that sender from the inbox; unsubscribed senders are remembered on the device and can be shown again at any time.
- **What does this mean?** — one tap in an email explains the sender's likely intent and tone in two or three short sentences, points out any indirect ask or social cue, and says clearly whether a reply is expected.
- **Threads and folders** — Inbox, Starred, Sent, Drafts, Archive, and Trash, with search, swipe actions, and a simple detail view.
- **Compose and reply** — short AI drafts, tone controls (Shorter, Friendlier, Formal), save draft, and send. A small microphone button adds speech to the body: tap to start and tap again to stop, or hold while you speak, with a plain "Listening…" state and a quiet note when voice input is unavailable.
- **Ask Lumen** — three one-tap questions ("Catch me up", "What needs a reply?", "What can wait?"), plain-language inbox search, and conversational follow-ups like "Tell me more about the first one" or "What should I say?" using the earlier messages.
- **Calm display** — Settings → Calm display adjusts text size, a softer low-contrast palette, animations, counts, and how many emails show before Show more. Choices apply across the app and are saved between launches.
- **Accounts** — Settings → Accounts connects Gmail, iCloud, Outlook, or a custom IMAP/SMTP server. Gmail and Outlook can sign in with one tap using Google or Microsoft OAuth 2.0 in the system browser (PKCE, no app password needed), and app passwords still work for every provider. The sample mailbox stays as a demo account. Mail syncs quietly on launch and while the app is open, with no badges or unread counts; cached mail stays readable offline, offline changes queue for the next sync, and sent mail goes out over SMTP.
- **Local persistence** — each mailbox is saved on this iPhone as JSON in Application Support, with account passwords and OAuth tokens in the keychain.
- **No keys required** — real AI runs free: Apple Intelligence on the iPhone when available, and your own Cloudflare Worker (Workers AI) when connected. The built-in rules are the last fallback.

## How the AI works

Every AI feature asks the best available free model, in this order:

1. **Lumen Cloud (Cloudflare Workers AI) — connected by default**
   The app comes connected to the live Worker at `https://lumen-mail-ai.andrewcalabrese86.workers.dev/v1` (a different URL can be set in **Settings → Lumen Cloud → Connection details**). `backend/cloudflare/` holds its source: a Cloudflare Worker using the Workers AI binding (10,000 free Neurons per day on the Workers Free plan) with an OpenAI-compatible endpoint. The default model is `@cf/google/gemma-4-26b-a4b-it` (Gemma 4 26B), with `@cf/meta/llama-3.3-70b-instruct-fp8-fast` as a fallback if it is unavailable. Thinking is turned off for speed, so most answers take about 1–4 seconds. No provider key lives in the app.

2. **Apple Intelligence (free, on-device)**
   When Lumen Cloud is not set up (or can't be reached), `LumenMail/AI/OnDeviceModel.swift` runs Apple's Foundation Models language model on the iPhone. It works offline, has no quota, and keeps mail on the device. It needs an Apple Intelligence–capable iPhone with Apple Intelligence turned on.

3. **Built-in on-device tools (always works)**
   `LumenMail/AI/Analyzer.swift` and `LocalAssistant.swift` still provide short summaries, suggested replies, rewriting, and inbox answers if no model is available. The thread's "In short" card names the engine that answered: Lumen Cloud, Apple Intelligence, or Simple on-device.

## Project layout

```
LumenMail/                  SwiftUI app (iOS 26+)
  Models.swift              Mail, thread, and AI analysis models
  SeedData.swift            Sample mailbox
  MailStore.swift           Local persistence and mail actions
  Theme.swift               Design language: palette, type, and helpers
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
