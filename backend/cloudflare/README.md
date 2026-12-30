# Lumen Cloud backend (Cloudflare Workers AI)

This Worker gives Lumen Mail cloud AI without putting any provider API key in the app. It exposes an OpenAI-compatible `POST /v1/chat/completions` endpoint and calls Cloudflare Workers AI through the Worker's `AI` binding.

Workers AI has a free daily allocation on the Workers Free plan, so the backend can run at no cost for personal use. When the backend is not configured, unreachable, or over its limit, the app falls back to its on-device engine.

## Deploy

### Option A — GitHub Actions (no terminal needed)

1. Create a Cloudflare API token at <https://dash.cloudflare.com/profile/api-tokens> using the **Edit Cloudflare Workers** template, and copy your Account ID from the Cloudflare dashboard.
2. Add them as repository secrets on GitHub: `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`.
3. Run the **Deploy Lumen Cloud backend** workflow from the repository's Actions tab (it also runs on pushes that touch `backend/cloudflare/**`).
4. Copy the printed `https://lumen-mail-ai.<your-subdomain>.workers.dev` URL.

### Option B — Wrangler from a computer

```bash
cd backend/cloudflare
npx wrangler deploy
```

## Connect the app

In Lumen Mail, open **Settings → Lumen Cloud**, turn on **Use Lumen Cloud**, and paste the Worker URL (for example `https://lumen-mail-ai.yourname.workers.dev/v1`). Either the base URL or the `/v1` URL works. Leave the model as the default unless you want another Workers AI chat model.

## Endpoints

- `GET /health` — confirms the Worker is up and shows the default model.
- `POST /v1/chat/completions` (also `POST /chat/completions`) — accepts `{ "model", "messages" }` and returns an OpenAI-style completion.

The endpoint is public by default so the iPhone app can call it without embedding a secret. For a private deployment, put Cloudflare Access or rate limiting in front of it and add an auth header in `AIEngine.callProvider`.
