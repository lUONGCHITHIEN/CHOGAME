import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-sepay-signature, x-sepay-timestamp",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const encoder = new TextEncoder();

function jsonResponse(body: Record<string, unknown>, status: number) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function constantTimeTextEqual(left: string, right: string): boolean {
  const a = encoder.encode(left);
  const b = encoder.encode(right);
  if (a.length !== b.length) return false;
  let mismatch = 0;
  for (let i = 0; i < a.length; i++) mismatch |= a[i] ^ b[i];
  return mismatch === 0;
}

async function verifySePayHmac(
  rawBody: Uint8Array,
  signatureHeader: string,
  timestampHeader: string,
  secret: string,
): Promise<boolean> {
  if (!/^\d{1,12}$/.test(timestampHeader)) return false;

  const timestamp = Number(timestampHeader);
  if (!Number.isSafeInteger(timestamp)) return false;
  if (Math.abs(Math.floor(Date.now() / 1000) - timestamp) > 300) return false;

  const signatureMatch = /^sha256=([a-f0-9]{64})$/i.exec(signatureHeader);
  if (!signatureMatch) return false;

  const prefix = encoder.encode(timestampHeader + ".");
  const signedBytes = new Uint8Array(prefix.length + rawBody.length);
  signedBytes.set(prefix, 0);
  signedBytes.set(rawBody, prefix.length);

  const signatureHex = signatureMatch[1];
  const signatureBytes = new Uint8Array(32);
  for (let i = 0; i < signatureBytes.length; i++) {
    signatureBytes[i] = Number.parseInt(signatureHex.slice(i * 2, i * 2 + 2), 16);
  }

  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["verify"],
  );

  return await crypto.subtle.verify("HMAC", key, signatureBytes, signedBytes);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ success: false, error: "method_not_allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const hmacSecret = Deno.env.get("SEPAY_WEBHOOK_SECRET");
  const webhookKey = Deno.env.get("SEPAY_WEBHOOK_API_KEY");

  // Supabase's current runtime exposes the new secret-key dictionary.
  // Keep a legacy fallback for projects still using service_role until the
  // migration to the new API keys is complete.
  let serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!serviceRoleKey) {
    try {
      const secretKeys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}");
      serviceRoleKey = secretKeys.default;
    } catch {
      serviceRoleKey = undefined;
    }
  }

  if (!supabaseUrl || !serviceRoleKey || (!hmacSecret && !webhookKey)) {
    return jsonResponse({ success: false, error: "webhook_not_configured" }, 503);
  }

  const declaredLength = Number(req.headers.get("content-length") || "0");
  if (Number.isFinite(declaredLength) && declaredLength > 65536) {
    return jsonResponse({ success: false, error: "payload_too_large" }, 413);
  }

  let rawBody: Uint8Array;
  try {
    rawBody = new Uint8Array(await req.arrayBuffer());
  } catch {
    return jsonResponse({ success: false, error: "body_unreadable" }, 400);
  }
  if (rawBody.length === 0 || rawBody.length > 65536) {
    return jsonResponse({ success: false, error: "invalid_body_size" }, 400);
  }

  // Prefer HMAC-SHA256 whenever its secret is configured. API Key is a
  // compatibility fallback only; a failed HMAC must never fall back to API Key.
  if (hmacSecret) {
    const signature = req.headers.get("x-sepay-signature") || "";
    const timestamp = req.headers.get("x-sepay-timestamp") || "";
    let verified = false;
    try {
      verified = await verifySePayHmac(rawBody, signature, timestamp, hmacSecret);
    } catch (error) {
      console.error("CHOGAME HMAC verification error", String(error).slice(0, 200));
      return jsonResponse({ success: false, error: "signature_verification_failed" }, 401);
    }
    if (!verified) {
      return jsonResponse({ success: false, error: "invalid_signature_or_expired_timestamp" }, 401);
    }
  } else {
    const authorization = req.headers.get("authorization") || "";
    if (!constantTimeTextEqual(authorization, "Apikey " + webhookKey)) {
      return jsonResponse({ success: false, error: "unauthorized" }, 401);
    }
  }

  let payload: Record<string, unknown>;
  try {
    const parsed: unknown = JSON.parse(new TextDecoder().decode(rawBody));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return jsonResponse({ success: false, error: "invalid_payload" }, 400);
    }
    payload = parsed as Record<string, unknown>;
  } catch {
    return jsonResponse({ success: false, error: "invalid_json" }, 400);
  }

  const response = await fetch(
    supabaseUrl.replace(/\/$/, "") + "/rest/v1/rpc/chogame_process_sepay_inbound",
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "apikey": serviceRoleKey,
        "Authorization": "Bearer " + serviceRoleKey,
      },
      body: JSON.stringify({ p_payload: payload }),
    },
  );

  if (!response.ok) {
    const detail = await response.text();
    console.error("CHOGAME webhook processing failed", response.status, detail.slice(0, 500));
    return jsonResponse({ success: false, error: "processing_failed" }, 500);
  }

  // A valid event is acknowledged even when it is unmatched, duplicated or
  // mismatched; those events are logged for Admin reconciliation and must not
  // be retried as a duplicate credit.
  await response.text();
  return jsonResponse({ success: true }, 200);
});
