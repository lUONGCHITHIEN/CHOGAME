import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ success: false, error: "method_not_allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const webhookKey = Deno.env.get("SEPAY_WEBHOOK_API_KEY");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");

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

  if (!webhookKey || !supabaseUrl || !serviceRoleKey) {
    return new Response(JSON.stringify({ success: false, error: "webhook_not_configured" }), {
      status: 503,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  // SePay's API Key authentication sends: Authorization: Apikey <key>
  const authorization = req.headers.get("authorization") || "";
  if (authorization !== `Apikey ${webhookKey}`) {
    return new Response(JSON.stringify({ success: false, error: "unauthorized" }), {
      status: 401,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  let payload: Record<string, unknown>;
  try {
    payload = await req.json();
  } catch {
    return new Response(JSON.stringify({ success: false, error: "invalid_json" }), {
      status: 400,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const response = await fetch(`${supabaseUrl}/rest/v1/rpc/chogame_process_sepay_inbound`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "apikey": serviceRoleKey,
      "Authorization": `Bearer ${serviceRoleKey}`,
    },
    body: JSON.stringify({ p_payload: payload }),
  });

  if (!response.ok) {
    const detail = await response.text();
    console.error("CHOGAME webhook processing failed", response.status, detail.slice(0, 500));
    return new Response(JSON.stringify({ success: false, error: "processing_failed" }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  // A valid event is acknowledged even when unmatched/mismatched; it is logged
  // for Admin reconciliation and must not be retried as a duplicate credit.
  await response.text();
  return new Response(JSON.stringify({ success: true }), {
    status: 200,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
});
