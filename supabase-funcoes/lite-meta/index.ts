// lite-meta: busca na Meta o gasto, as visualizações e os cliques do anúncio, dia a dia,
// e guarda na tabela lite_meta_diario (o painel do AI Node Lite lê de lá).
// Roda sozinha de hora em hora (cron no banco). A chave da Meta fica no cofre do Supabase
// como META_TOKEN, colada pelo próprio Arnold. Ninguém vê a chave.
import { createClient } from "npm:@supabase/supabase-js@2";

const CONTA = "act_1499399898834198"; // Studio Evolution Tech - Anúncios
const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

Deno.serve(async (req) => {
  // só o cron do banco pode chamar
  const { data: cfg } = await sb.from("lite_cfg").select("cron_token").eq("id", true).single();
  if (!cfg || req.headers.get("x-cron") !== cfg.cron_token) return new Response("nao", { status: 401 });

  const token = Deno.env.get("META_TOKEN");
  if (!token) return Response.json({ ok: false, erro: "META_TOKEN ainda não foi colado no cofre" });

  const url = new URL(`https://graph.facebook.com/v21.0/${CONTA}/insights`);
  url.searchParams.set("level", "campaign");
  url.searchParams.set("time_increment", "1");
  url.searchParams.set("date_preset", "last_30d");
  url.searchParams.set("fields", "campaign_name,spend,impressions,reach,clicks,inline_link_clicks");
  url.searchParams.set("limit", "500");
  url.searchParams.set("access_token", token);

  const linhas: Record<string, unknown>[] = [];
  let prox: string | null = url.toString();
  while (prox) {
    const r = await fetch(prox);
    const j = await r.json();
    if (j.error) return Response.json({ ok: false, erro: j.error.message?.slice(0, 200) });
    for (const x of j.data ?? []) {
      linhas.push({
        dia: x.date_start,
        campanha: String(x.campaign_name ?? "sem nome").slice(0, 80),
        gasto: Number(x.spend ?? 0),
        impressoes: Number(x.impressions ?? 0),
        alcance: Number(x.reach ?? 0),
        cliques: Number(x.inline_link_clicks ?? x.clicks ?? 0),
        atualizado_em: new Date().toISOString(),
      });
    }
    prox = j.paging?.next ?? null;
  }
  if (linhas.length) {
    const { error } = await sb.from("lite_meta_diario").upsert(linhas, { onConflict: "dia,campanha" });
    if (error) return Response.json({ ok: false, erro: error.message });
  }
  return Response.json({ ok: true, linhas: linhas.length });
});
