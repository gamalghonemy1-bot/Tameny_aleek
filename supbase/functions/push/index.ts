// Edge Function: push
// Called by a database trigger (pg_net) when a row is inserted into geofence_events or sos_alerts.
// Sends two FCM messages to every device of the family's parent:
//   1) a visible notification (shown by Android even when the app is closed),
//   2) a short-lived data message with `speak`, read aloud by the app's background handler.
// Secrets needed (Supabase > Edge Functions > Secrets): FCM_SERVICE_ACCOUNT, PUSH_SECRET.

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const PUSH_SECRET = Deno.env.get("PUSH_SECRET") ?? "";
const TZ = Deno.env.get("APP_TZ") ?? "Africa/Cairo";

// ---------- Firebase auth (service account -> OAuth access token) ----------
type ServiceAccount = { project_id: string; client_email: string; private_key: string; token_uri?: string };

function loadServiceAccount(): ServiceAccount {
  const raw = (Deno.env.get("FCM_SERVICE_ACCOUNT") ?? "").trim();
  if (!raw) throw new Error("FCM_SERVICE_ACCOUNT is not set");
  let text = raw;
  if (!raw.startsWith("{")) text = atob(raw); // also accept base64 of the JSON file
  const sa = JSON.parse(text) as ServiceAccount;
  sa.private_key = String(sa.private_key).replace(/\\n/g, "\n");
  return sa;
}

function b64url(data: ArrayBuffer | string): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

let cached: { token: string; exp: number } | null = null;

async function accessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.exp - 60 > now) return cached.token;
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const uri = sa.token_uri ?? "https://oauth2.googleapis.com/token";
  const head = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: uri, iat: now, exp: now + 3600,
  }));
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${head}.${claims}`));
  const res = await fetch(uri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${head}.${claims}.${b64url(sig)}`,
    }),
  });
  const j = await res.json();
  if (!res.ok) throw new Error(`oauth failed: ${JSON.stringify(j)}`);
  cached = { token: j.access_token, exp: now + (j.expires_in ?? 3600) };
  return cached.token;
}

// ---------- Database access (REST with the service key) ----------
function dbHeaders(): Record<string, string> {
  const h: Record<string, string> = { apikey: SERVICE_KEY };
  if (SERVICE_KEY.startsWith("eyJ")) h.Authorization = `Bearer ${SERVICE_KEY}`;
  return h;
}

async function dbGet(path: string): Promise<any[]> {
  const r = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, { headers: dbHeaders() });
  if (!r.ok) throw new Error(`db ${path}: ${r.status} ${await r.text()}`);
  return await r.json();
}

async function dropToken(token: string) {
  await fetch(`${SUPABASE_URL}/rest/v1/device_tokens?token=eq.${encodeURIComponent(token)}`, {
    method: "DELETE", headers: dbHeaders(),
  });
}

// ---------- Message text ----------
function clock(iso: string): string {
  try {
    return new Date(iso).toLocaleTimeString("ar-EG", { timeZone: TZ, hour: "numeric", minute: "2-digit" });
  } catch (_) {
    return "";
  }
}

function compose(table: string, r: any) {
  if (table === "sos_alerts") {
    return {
      kind: "sos",
      title: `استغاثة من ${r.child_name}`,
      body: String(r.message ?? "محتاج التواصل معكم"),
      speak: `استغاثة من ${r.child_name}`,
      at: r.created_at as string,
    };
  }
  const enter = r.type === "ENTER";
  const verb = enter ? "وصل إلى" : "غادر";
  return {
    kind: "event",
    title: `${r.child_name} ${enter ? "وصل" : "غادر"}`,
    body: `${r.child_name} ${verb} ${r.place_name} الساعة ${clock(r.occurred_at)}`,
    speak: `${r.child_name} ${verb} ${r.place_name}`,
    at: r.occurred_at as string,
  };
}

// ---------- Handler ----------
Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("method not allowed", { status: 405 });
  if (!PUSH_SECRET || req.headers.get("x-push-secret") !== PUSH_SECRET) {
    return new Response("forbidden", { status: 403 });
  }
  try {
    const { table, record } = await req.json();
    if (!record?.family_id || !["geofence_events", "sos_alerts"].includes(table)) {
      return new Response(JSON.stringify({ skipped: "unsupported payload" }), { status: 200 });
    }
    const fam = await dbGet(`families?id=eq.${record.family_id}&select=parent_id`);
    const parentId = fam[0]?.parent_id;
    if (!parentId) return new Response(JSON.stringify({ skipped: "no parent" }), { status: 200 });
    const toks = (await dbGet(`device_tokens?user_id=eq.${parentId}&select=token`)).map((t) => t.token as string);
    if (toks.length === 0) return new Response(JSON.stringify({ skipped: "no tokens" }), { status: 200 });

    const msg = compose(table, record);
    const ageMs = Date.now() - new Date(msg.at).getTime();
    const sa = loadServiceAccount();
    const at = await accessToken(sa);
    const url = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;
    const urgent = msg.kind === "sos";

    const send = async (message: Record<string, unknown>) => {
      const r = await fetch(url, {
        method: "POST",
        headers: { Authorization: `Bearer ${at}`, "Content-Type": "application/json" },
        body: JSON.stringify({ message }),
      });
      return { status: r.status, body: r.ok ? "" : await r.text() };
    };

    let sent = 0, failed = 0;
    for (const token of toks) {
      // 1) visible notification: kept up to 2 days if the parent's phone is off or offline
      const a = await send({
        token,
        notification: { title: msg.title, body: msg.body },
        data: { kind: msg.kind, child: String(record.child_name ?? "") },
        android: { priority: "HIGH", ttl: urgent ? "259200s" : "172800s" },
      });
      if (a.status === 200) sent++;
      else {
        failed++;
        console.log("fcm notification failed", a.status, a.body);
        if (a.status === 404 || a.body.includes("UNREGISTERED")) await dropToken(token);
      }
      // 2) spoken alert: only if fresh (a stale spoken alert would mislead), expires after 10 minutes
      if (ageMs < 10 * 60 * 1000) {
        const b = await send({
          token,
          data: { speak: msg.speak },
          android: { priority: "HIGH", ttl: "600s" },
        });
        if (b.status !== 200) console.log("fcm speak failed", b.status, b.body);
      }
    }
    return new Response(JSON.stringify({ tokens: toks.length, sent, failed }), {
      status: 200, headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    console.log("push error", String(e));
    return new Response(JSON.stringify({ error: String(e) }), { status: 500 });
  }
});
