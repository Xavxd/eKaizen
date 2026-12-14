import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "content-type, x-api-key",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
};

function respond(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function sha256(value: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "GET") return respond({ error: "Method not allowed." }, 405);

  const apiKey = request.headers.get("x-api-key");
  if (!apiKey) return respond({ error: "API key required." }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    console.error("Open API is missing its Supabase service configuration.");
    return respond({ error: "API is not configured." }, 500);
  }

  const db = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: credential, error: credentialError } = await db
    .from("api_credencial")
    .select("id, organizacion_id")
    .eq("api_key_hash", await sha256(apiKey))
    .eq("activa", true)
    .gt("expira_en", new Date().toISOString())
    .maybeSingle();

  if (credentialError) {
    console.error("Could not validate API credential.", credentialError);
    return respond({ error: "Credential validation failed." }, 500);
  }
  if (!credential) return respond({ error: "Invalid or expired API key." }, 401);

  const url = new URL(request.url);
  const endpoint = url.pathname.replace(/\/+$/, "").split("/").pop();
  const permission = endpoint === "campaigns"
    ? "campaigns:read"
    : endpoint === "impact"
    ? "impact:read"
    : null;
  if (!permission) return respond({ error: "Endpoint not found." }, 404);

  const { data: grant, error: permissionError } = await db
    .from("api_credencial_permiso")
    .select("permiso")
    .eq("credencial_id", credential.id)
    .eq("permiso", permission)
    .maybeSingle();
  if (permissionError) {
    console.error("Could not validate API permission.", permissionError);
    return respond({ error: "Permission validation failed." }, 500);
  }
  if (!grant) return respond({ error: "Permission denied." }, 403);

  const { data: organization, error: organizationError } = await db
    .from("organizacion")
    .select("actor_id, nombre, tipo, estado")
    .eq("actor_id", credential.organizacion_id)
    .eq("estado", "aprobada")
    .maybeSingle();
  if (organizationError) {
    console.error("Could not load API organization.", organizationError);
    return respond({ error: "Organization lookup failed." }, 500);
  }
  if (!organization) return respond({ error: "Organization is not active." }, 403);

  if (endpoint === "campaigns") {
    const now = new Date().toISOString();
    const { data, error } = await db
      .from("campana")
      .select("id, nombre, descripcion, fecha_inicio, fecha_fin")
      .eq("organizacion_id", organization.actor_id)
      .eq("estado", "activa")
      .lte("fecha_inicio", now)
      .gte("fecha_fin", now)
      .order("fecha_inicio", { ascending: true });
    if (error) {
      console.error("Could not read campaigns for open API.", error);
      return respond({ error: "Could not load campaigns." }, 500);
    }
    return respond({ organization: organization.nombre, campaigns: data });
  }

  const { data: actions, error: actionsError } = await db
    .from("accion_sostenible")
    .select("id, tipo_accion_id, tipo_accion(nombre)")
    .eq("organizacion_id", organization.actor_id);
  if (actionsError) {
    console.error("Could not read organization actions for open API.", actionsError);
    return respond({ error: "Could not load impact." }, 500);
  }

  const actionIds = (actions ?? []).map((action) => action.id);
  if (actionIds.length === 0) {
    return respond({
      organization: organization.nombre,
      verifiedActivities: 0,
      pointsAwarded: 0,
      byActivity: [],
    });
  }

  const { data: gains, error: gainsError } = await db
    .from("ganancia")
    .select("accion_id, transaccion_id")
    .in("accion_id", actionIds);
  if (gainsError) {
    console.error("Could not read points gains for open API.", gainsError);
    return respond({ error: "Could not load impact." }, 500);
  }
  const transactionIds = (gains ?? []).map((gain) => gain.transaccion_id);
  const { data: transactions, error: transactionsError } = transactionIds.length
    ? await db.from("transaccion_puntos").select("id, puntos").in("id", transactionIds)
    : { data: [], error: null };
  if (transactionsError) {
    console.error("Could not read point transactions for open API.", transactionsError);
    return respond({ error: "Could not load impact." }, 500);
  }

  const pointsByTransaction = new Map(
    (transactions ?? []).map((transaction) => [transaction.id, transaction.puntos]),
  );
  const namesByAction = new Map<string, string>();
  for (const action of actions ?? []) {
    const relation = Array.isArray(action.tipo_accion)
      ? action.tipo_accion[0]
      : action.tipo_accion;
    namesByAction.set(String(action.id), String(relation?.nombre ?? "accion"));
  }
  const totals = new Map<string, { count: number; points: number }>();
  for (const gain of gains ?? []) {
    const name = namesByAction.get(String(gain.accion_id)) ?? "accion";
    const total = totals.get(name) ?? { count: 0, points: 0 };
    total.count += 1;
    total.points += Number(pointsByTransaction.get(gain.transaccion_id) ?? 0);
    totals.set(name, total);
  }
  return respond({
    organization: organization.nombre,
    verifiedActivities: (gains ?? []).length,
    pointsAwarded: [...totals.values()].reduce((sum, total) => sum + total.points, 0),
    byActivity: [...totals].map(([activity, total]) => ({
      activity,
      count: total.count,
      points: total.points,
    })),
  });
});
