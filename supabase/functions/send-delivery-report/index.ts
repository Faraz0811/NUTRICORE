/// <reference lib="deno.ns" />

const RESEND_API_KEY = Deno.env.get("RESEND_API_KEY");
const EMAIL_FROM = Deno.env.get("EMAIL_FROM") ?? "NutriCore <onboarding@resend.dev>";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  // Handle CORS preflight
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    if (!RESEND_API_KEY) {
      return new Response(
        JSON.stringify({ error: "Missing RESEND_API_KEY secret" }),
        { status: 500, headers: jsonHeaders() },
      );
    }

    const body = await req.json();

    // Accept array OR comma/newline-separated string
    const to = normalizeRecipients(body.to);

    if (to.length === 0) {
      return new Response(
        JSON.stringify({ error: 'Missing "to" recipients' }),
        { status: 400, headers: jsonHeaders() },
      );
    }

    const dateStr = String(body.dateStr ?? body.date ?? "").trim();
    const subject =
      String(body.subject ?? `Delivery Report – ${dateStr || ""}`).trim();

    const pdfBase64 = body.pdfBase64;
    if (!pdfBase64 || typeof pdfBase64 !== "string") {
      return new Response(
        JSON.stringify({ error: 'Missing "pdfBase64"' }),
        { status: 400, headers: jsonHeaders() },
      );
    }

    const filename = `delivery-report-${dateStr || "report"}.pdf`;

    const resendResp = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${RESEND_API_KEY}`,
      },
      body: JSON.stringify({
        from: EMAIL_FROM,
        to,
        subject,
        html: `<p>Please find the delivery report attached.</p>`,
        attachments: [
          {
            filename,
            content: pdfBase64,
          },
        ],
      }),
    });

    const result = await resendResp.json();

    if (!resendResp.ok) {
      return new Response(
        JSON.stringify({ error: "Resend failed", details: result }),
        { status: resendResp.status, headers: jsonHeaders() },
      );
    }

    return new Response(JSON.stringify({ ok: true, result }), {
      status: 200,
      headers: jsonHeaders(),
    });
  } catch (err) {
    return new Response(
      JSON.stringify({ error: "Unhandled error", message: String(err) }),
      { status: 500, headers: jsonHeaders() },
    );
  }
});

function jsonHeaders() {
  return { ...corsHeaders, "Content-Type": "application/json" };
}

function normalizeRecipients(input: unknown): string[] {
  if (Array.isArray(input)) {
    return input.map(String).map((s) => s.trim()).filter(Boolean);
  }

  return String(input ?? "")
    .split(/[,\n;]+/)
    .map((s) => s.trim())
    .filter(Boolean);
}