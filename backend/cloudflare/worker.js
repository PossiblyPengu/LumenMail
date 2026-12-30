/**
 * Lumen Cloud — the free AI backend for Lumen Mail.
 *
 * Runs on Cloudflare Workers and calls Workers AI through the built-in AI
 * binding, so no provider API key ever reaches the iPhone app. The endpoint is
 * OpenAI-compatible: POST /v1/chat/completions (or /chat/completions).
 *
 * Free plan: Workers AI includes 10,000 free Neurons a day. The default model
 * is Gemma 4 26B (@cf/google/gemma-4-26b-a4b-it), with Llama 3.3 70B as a
 * fallback. If the backend is slow, unreachable or over its limit, the app
 * falls back to Apple Intelligence on the iPhone, then its built-in tools.
 */

const DEFAULT_MODEL = "@cf/google/gemma-4-26b-a4b-it";
// Used only when the default model is unavailable; it is a reliable, if more expensive, fallback.
const FALLBACK_MODEL = "@cf/meta/llama-3.3-70b-instruct-fp8-fast";
const ALLOWED_ROLES = new Set(["system", "user", "assistant"]);
const MAX_MESSAGES = 24;
const MAX_MESSAGE_CHARS = 12000;
const MAX_TOKENS = 1200;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
};

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    if (request.method === "GET" && (url.pathname === "/" || url.pathname === "/health")) {
      return json(
        {
          ok: true,
          service: "lumen-mail-ai",
          model: env.LUMEN_MODEL || DEFAULT_MODEL,
          endpoint: "/v1/chat/completions",
        },
        200
      );
    }

    const isChatRoute =
      url.pathname === "/v1/chat/completions" || url.pathname === "/chat/completions";

    if (request.method !== "POST" || !isChatRoute) {
      return json({ error: { message: "Not found. POST to /v1/chat/completions." } }, 404);
    }

    if (!env.AI || typeof env.AI.run !== "function") {
      return json(
        { error: { message: "Workers AI binding is missing. Check wrangler.toml and redeploy." } },
        500
      );
    }

    let body;
    try {
      body = await request.json();
    } catch (error) {
      return json({ error: { message: "Request body must be valid JSON." } }, 400);
    }

    const messages = normalizeMessages(body && body.messages);
    if (messages.length === 0) {
      return json({ error: { message: "messages is required." } }, 400);
    }

    const defaultModel = env.LUMEN_MODEL || DEFAULT_MODEL;
    const requestedModel =
      body && typeof body.model === "string" ? body.model.trim() : "";
    const model = requestedModel.startsWith("@cf/") ? requestedModel : defaultModel;
    const models = [model];
    if (model === defaultModel && FALLBACK_MODEL && FALLBACK_MODEL !== defaultModel) {
      models.push(FALLBACK_MODEL);
    }

    let lastError = "Workers AI request failed.";
    for (const candidate of models) {
      try {
        const input = { messages, max_tokens: MAX_TOKENS };
        // Gemma 4 can think before answering; these short, calm tasks do not need it, and skipping it is much faster.
        if (candidate.includes("gemma-4")) {
          input.chat_template_kwargs = { enable_thinking: false };
        }
        const result = await env.AI.run(candidate, input);
        const text = extractText(result);
        if (!text) {
          lastError = "Workers AI returned an empty response.";
          continue;
        }

        return json(
          {
            id: "chatcmpl-lumen",
            object: "chat.completion",
            created: Math.floor(Date.now() / 1000),
            model: candidate,
            choices: [
              {
                index: 0,
                message: { role: "assistant", content: text },
                finish_reason: "stop",
              },
            ],
          },
          200
        );
      } catch (error) {
        if (error && typeof error.message === "string") {
          lastError = error.message;
        }
      }
    }

    return json({ error: { message: lastError } }, 502);
  },
};

function normalizeMessages(raw) {
  if (!Array.isArray(raw)) return [];
  return raw
    .filter((message) => message && ALLOWED_ROLES.has(message.role) && typeof message.content === "string")
    .slice(-MAX_MESSAGES)
    .map((message) => ({
      role: message.role,
      content: message.content.slice(0, MAX_MESSAGE_CHARS),
    }));
}

function extractText(result) {
  if (!result) return "";
  if (typeof result === "string") return result.trim();

  const candidates = [
    result.response,
    result.result && result.result.response,
    result.choices && result.choices[0] && result.choices[0].message && result.choices[0].message.content,
    result.result &&
      result.result.choices &&
      result.result.choices[0] &&
      result.result.choices[0].message &&
      result.result.choices[0].message.content,
  ];

  for (const candidate of candidates) {
    if (typeof candidate === "string" && candidate.trim()) {
      return candidate.trim();
    }
    if (Array.isArray(candidate)) {
      const joined = candidate
        .map((part) => {
          if (typeof part === "string") return part;
          if (part && typeof part.text === "string") return part.text;
          return "";
        })
        .join("")
        .trim();
      if (joined) return joined;
    }
  }
  return "";
}

function json(payload, status) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...CORS_HEADERS,
    },
  });
}
