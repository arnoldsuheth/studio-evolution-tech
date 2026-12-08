// lite-pagar: pagamento automático do AI Node Lite pelo Mercado Pago.
// /criar  -> cria a venda e o link de pagamento (Pix ou cartão)
// /aviso  -> o Mercado Pago avisa aqui quando alguém paga; conferimos na API e criamos a chave
// /renovar_admin -> o painel do dono cria um link para o cliente renovar
// /pix    -> Pix pelo QR Code do dono, com desconto; o dono confirma no painel
// /status -> a página "Pagamento aprovado" pergunta se a chave já saiu
// v12: WhatsApp opcional no /criar e no /pix; páginas de teste (origem com "teste") marcam a venda como teste
// v11: compra "com instalação" (inst:true soma R$ 49,90); checkout só no cartão (sem boleto), centavos diferentes no Pix, aviso de cobrança em dobro, /status mostra menos dados
import postgres from 'npm:postgres@3.4.5';

const sql = postgres(Deno.env.get('SUPABASE_DB_URL'), { prepare: false, max: 1, idle_timeout: 20, connect_timeout: 15 });
const SITE = 'https://www.studioevolutiontech.com.br';
const FUNC = 'https://mgqwzaizkllkqqqbbcna.supabase.co/functions/v1/lite-pagar';
const PLANOS = {
  mensal: { valor: 19.90, dias: 30, titulo: 'AI Node Lite · 1 mês' },
  anual: { valor: 199.00, dias: 365, titulo: 'AI Node Lite · 1 ano' },
  suporte: { valor: 49.90, dias: 0, titulo: 'AI Node Lite · Instalação com suporte' },
};
const cors = {
  'Access-Control-Allow-Origin': SITE,
  'Access-Control-Allow-Headers': 'content-type',
  'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
  'Content-Type': 'application/json',
  'Cache-Control': 'no-store',
  'Vary': 'Origin',
};
const resp = (d, s = 200) => new Response(JSON.stringify(d), { status: s, headers: cors });
const uuidOk = (s) => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(s || ''));
const limpa = (s, n) => String(s || '').replace(/[\u0000-\u001f<>]/g, '').trim().slice(0, n);
const hash = async (s) => Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)))).map((x) => x.toString(16).padStart(2, '0')).join('');

function token() {
  const t = Deno.env.get('MP_ACCESS_TOKEN') || '';
  return t.length > 20 ? t : '';
}

async function criar(req) {
  const b = await req.json().catch(() => ({}));
  const plano = PLANOS[b.plano] ? b.plano : 'mensal';
  const nome = limpa(b.nome, 80);
  const whats = String(b.whats || '').replace(/\D/g, '').slice(0, 13);
  const email = limpa(b.email, 120).toLowerCase();
  const origem = limpa(b.origem, 40);
  if (nome.length < 2) return resp({ ok: false, erro: 'Escreva o seu nome.' }, 400);
  if (whats && whats.length < 10) return resp({ ok: false, erro: 'Confira o WhatsApp com DDD.' }, 400); // v12: WhatsApp opcional (o cliente manda no comprovante)
  if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return resp({ ok: false, erro: 'Confira o e-mail.' }, 400);
  const ip = req.headers.get('x-forwarded-for')?.split(',')[0] || 'x';
  const [lim] = await sql`select public.lite_limite(${'pagar:' + (await hash(ip)).slice(0, 24)}, 6, interval '15 minutes') as estourou`;
  if (lim.estourou) return resp({ ok: false, erro: 'Muitas tentativas. Espere 15 minutos.' }, 429);
  const tk = token();
  if (!tk) return resp({ ok: false, erro: 'O pagamento automático ainda está sendo ligado. Fale com a gente no WhatsApp.' }, 503);
  const inst = comInst(b, plano);
  const p = inst ? somaInst(PLANOS[plano]) : PLANOS[plano];
  const [v] = await sql`insert into public.lite_vendas(plano, valor, dias, origem, cliente_nome, cliente_whats, cliente_email, teste)
    values (${plano}, ${p.valor}, ${p.dias}, ${origem + (inst ? ' +instalacao' : '')}, ${nome}, ${whats || null}, ${email || null}, ${tk.startsWith('TEST-') || /teste/.test(origem)}) returning ref, plano`;
  const url = ipHandle() ? await linkInfinite(v, p, nome, email, whats) : await preferencia(tk, v, p, nome, email);
  if (!url) { await sql`update public.lite_vendas set status='erro' where ref=${v.ref}`; return resp({ ok: false, erro: 'Não consegui abrir o pagamento. Tente de novo em 1 minuto.' }, 502); }
  return resp({ ok: true, ref: v.ref, url });
}

async function preferencia(tk, v, p, nome, email) {
  const volta = v.plano === 'suporte' ? 'suporte.html' : 'pago.html';
  const pref = {
    items: [{ id: 'ainodelite-' + v.plano, title: p.titulo, quantity: 1, unit_price: p.valor, currency_id: 'BRL' }],
    payer: { name: nome, ...(email ? { email } : {}) },
    external_reference: v.ref,
    notification_url: FUNC + '/aviso',
    back_urls: {
      success: SITE + '/ainodelite/' + volta + '?ref=' + v.ref,
      pending: SITE + '/ainodelite/' + volta + '?ref=' + v.ref,
      failure: SITE + '/ainodelite/' + volta + '?ref=' + v.ref + '&f=1',
    },
    auto_return: 'approved',
    statement_descriptor: 'AINODELITE',
    // só cartão: boleto e lotérica ficam de fora (o boleto demora dias e a página diz "cartão")
    payment_methods: { installments: 1, excluded_payment_types: [{ id: 'ticket' }, { id: 'atm' }] },
  };
  const r = await fetch('https://api.mercadopago.com/checkout/preferences', {
    method: 'POST',
    headers: { Authorization: 'Bearer ' + tk, 'Content-Type': 'application/json', 'X-Idempotency-Key': v.ref },
    body: JSON.stringify(pref),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.id) { console.error('preferencia falhou', r.status, j?.message || ''); return null; }
  await sql`update public.lite_vendas set mp_preferencia=${j.id}, status='aguardando' where ref=${v.ref}`;
  return j.init_point;
}

// Assinatura no cartão: o Mercado Pago cobra sozinho todo mês (precisa do e-mail do cliente)
async function assinar(req) {
  const b = await req.json().catch(() => ({}));
  const nome = limpa(b.nome, 80);
  const whats = String(b.whats || '').replace(/\D/g, '').slice(0, 13);
  const email = limpa(b.email, 120).toLowerCase();
  const origem = limpa(b.origem, 40);
  if (nome.length < 2) return resp({ ok: false, erro: 'Escreva o seu nome.' }, 400);
  if (whats.length < 10) return resp({ ok: false, erro: 'Escreva o WhatsApp com DDD.' }, 400);
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return resp({ ok: false, erro: 'Para pagar todo mês no cartão, escreva o seu e-mail.' }, 400);
  const ip = req.headers.get('x-forwarded-for')?.split(',')[0] || 'x';
  const [lim] = await sql`select public.lite_limite(${'pagar:' + (await hash(ip)).slice(0, 24)}, 6, interval '15 minutes') as estourou`;
  if (lim.estourou) return resp({ ok: false, erro: 'Muitas tentativas. Espere 15 minutos.' }, 429);
  const tk = token();
  if (!tk) return resp({ ok: false, erro: 'O pagamento automático ainda está sendo ligado. Fale com a gente no WhatsApp.' }, 503);
  const p = PLANOS.mensal;
  const [v] = await sql`insert into public.lite_vendas(plano, valor, dias, origem, cliente_nome, cliente_whats, cliente_email, teste)
    values ('mensal', ${p.valor}, ${p.dias}, ${origem + ' (assinatura)'}, ${nome}, ${whats}, ${email}, ${tk.startsWith('TEST-')}) returning ref`;
  const r = await fetch('https://api.mercadopago.com/preapproval', {
    method: 'POST',
    headers: { Authorization: 'Bearer ' + tk, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      reason: 'AI Node Lite · todo mês', external_reference: v.ref, payer_email: email,
      auto_recurring: { frequency: 1, frequency_type: 'months', transaction_amount: p.valor, currency_id: 'BRL' },
      back_url: SITE + '/ainodelite/pago.html?ref=' + v.ref, status: 'pending',
    }),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.id || !j.init_point) {
    console.error('assinatura falhou', r.status, j?.message || '');
    await sql`update public.lite_vendas set status='erro' where ref=${v.ref}`;
    return resp({ ok: false, erro: 'Não consegui abrir a assinatura. Tente pagar com Pix ou fale com a gente.' }, 502);
  }
  await sql`update public.lite_vendas set mp_assinatura=${j.id}, status='aguardando' where ref=${v.ref}`;
  return resp({ ok: true, ref: v.ref, url: j.init_point });
}

// Renovar pelo app do cliente (Pix ou cartão, uma vez): soma os dias na mesma chave
async function renovar(req) {
  const b = await req.json().catch(() => ({}));
  const plano = PLANOS[b.plano] && b.plano !== 'suporte' ? b.plano : 'mensal';
  if (!uuidOk(b.cel) || typeof b.segredo !== 'string' || b.segredo.length < 16) return resp({ ok: false, erro: 'Abra pelo app.' }, 400);
  const [pc] = await sql`select public.lite_cel_pc(${b.cel}::uuid, ${b.segredo}) as id`;
  if (!pc?.id) return resp({ ok: false, erro: 'Este celular não está ligado a um PC.' }, 403);
  const [k] = await sql`select c.id, c.cliente from public.lite_pcs p join public.lite_chaves c on c.id=p.chave_id where p.id=${pc.id}`;
  if (!k) return resp({ ok: false, erro: 'Este PC não tem chave.' }, 400);
  const [ant] = await sql`select cliente_nome, cliente_whats, cliente_email from public.lite_vendas where (chave_id=${k.id} or renova_chave=${k.id}) and status='aprovada' order by criado_em desc limit 1`;
  if (!ant) return resp({ ok: false, erro: 'Para renovar esta chave, fale com a gente no WhatsApp.' }, 400);
  const tk = token();
  if (!tk) return resp({ ok: false, erro: 'O pagamento automático ainda está sendo ligado. Fale com a gente no WhatsApp.' }, 503);
  const p = PLANOS[plano];
  const [v] = await sql`insert into public.lite_vendas(plano, valor, dias, origem, cliente_nome, cliente_whats, cliente_email, renova_chave, teste)
    values (${plano}, ${p.valor}, ${p.dias}, 'app (renovar)', ${ant.cliente_nome}, ${ant.cliente_whats}, ${ant.cliente_email}, ${k.id}, ${tk.startsWith('TEST-')}) returning ref, plano`;
  const url = ipHandle() ? await linkInfinite(v, p, ant.cliente_nome || k.cliente, ant.cliente_email, ant.cliente_whats) : await preferencia(tk, v, p, ant.cliente_nome || k.cliente, ant.cliente_email);
  if (!url) return resp({ ok: false, erro: 'Não consegui abrir o pagamento. Tente de novo em 1 minuto.' }, 502);
  return resp({ ok: true, ref: v.ref, url });
}

// Painel do dono: gera um link de pagamento que soma dias na chave do cliente
async function renovarAdmin(req) {
  const b = await req.json().catch(() => ({}));
  const plano = PLANOS[b.plano] && b.plano !== 'suporte' ? b.plano : 'mensal';
  if (!uuidOk(b.chave) || typeof b.senha !== 'string' || !b.senha) return resp({ ok: false, erro: 'Dados incompletos.' }, 400);
  let ok = false;
  try { [{ ok }] = await sql`select public.lite_admin_ok(${b.senha}) as ok`; } catch (_) { return resp({ ok: false, erro: 'Muitas tentativas. Espere 15 minutos.' }, 429); }
  if (!ok) return resp({ ok: false, erro: 'Senha errada.' }, 403);
  const [k] = await sql`select id, cliente from public.lite_chaves where id=${b.chave}`;
  if (!k) return resp({ ok: false, erro: 'Chave não encontrada.' }, 404);
  const [ant] = await sql`select cliente_nome, cliente_whats, cliente_email from public.lite_vendas where (chave_id=${k.id} or renova_chave=${k.id}) and status='aprovada' order by criado_em desc limit 1`;
  const tk = token();
  if (!tk) return resp({ ok: false, erro: 'Pagamento ainda não ligado.' }, 503);
  const p = PLANOS[plano];
  const [v] = await sql`insert into public.lite_vendas(plano, valor, dias, origem, cliente_nome, cliente_whats, cliente_email, renova_chave, teste)
    values (${plano}, ${p.valor}, ${p.dias}, 'painel (link)', ${ant?.cliente_nome || k.cliente}, ${ant?.cliente_whats || null}, ${ant?.cliente_email || null}, ${k.id}, ${tk.startsWith('TEST-')}) returning ref, plano`;
  const url = ipHandle() ? await linkInfinite(v, p, ant?.cliente_nome || k.cliente || 'Cliente', ant?.cliente_email, ant?.cliente_whats) : await preferencia(tk, v, p, ant?.cliente_nome || k.cliente || 'Cliente', ant?.cliente_email);
  if (!url) return resp({ ok: false, erro: 'Não consegui criar o link. Tente de novo.' }, 502);
  return resp({ ok: true, url, whats: ant?.cliente_whats || '' });
}

// Diagnóstico: quais formas de pagamento a conta tem liberadas (só nomes, nada secreto)
async function metodos() {
  const tk = token();
  if (!tk) return resp({ ok: false });
  const r = await fetch('https://api.mercadopago.com/v1/payment_methods', { headers: { Authorization: 'Bearer ' + tk } });
  const j = await r.json().catch(() => []);
  return resp({ ok: r.ok, metodos: Array.isArray(j) ? j.map((m) => m.id + ':' + m.status) : [] });
}

// ---------- InfinitePay (Pix taxa zero e cartão): liga quando o segredo INFINITEPAY_HANDLE existe ----------
function ipHandle() { return (Deno.env.get('INFINITEPAY_HANDLE') || '').replace(/^\$/, '').trim(); }
async function linkInfinite(v, p, nome, email, whats) {
  const corpo = {
    handle: ipHandle(),
    items: [{ description: p.titulo, quantity: 1, price: Math.round(p.valor * 100) }],
    order_nsu: v.ref,
    redirect_url: SITE + '/ainodelite/pago.html?ref=' + v.ref,
    webhook_url: FUNC + '/aviso_ip',
    customer: { name: nome, ...(email ? { email } : {}), ...(whats ? { phone_number: '+55' + String(whats).replace(/^55/, '') } : {}) },
  };
  const r = await fetch('https://api.checkout.infinitepay.io/links', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(corpo) });
  const j = await r.json().catch(() => ({}));
  const url = j.url || j.link || j.checkout_url || j.payment_url || '';
  if (!r.ok || !url) { console.error('infinitepay link falhou', r.status, JSON.stringify(j).slice(0, 200)); return null; }
  await sql`update public.lite_vendas set mp_preferencia=${'ip:' + (j.slug || j.invoice_slug || '')}, status='aguardando' where ref=${v.ref}`;
  return url;
}
// O aviso da InfinitePay não tem assinatura: sempre conferimos no payment_check antes de liberar a chave
async function avisoInfinite(req) {
  const b = await req.json().catch(() => ({}));
  const ref = b.order_nsu, tnsu = String(b.transaction_nsu || ''), slug = String(b.invoice_slug || b.slug || '');
  if (!uuidOk(ref) || !ipHandle()) return resp({ ok: true });
  const r = await fetch('https://api.checkout.infinitepay.io/payment_check', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ handle: ipHandle(), order_nsu: ref, transaction_nsu: tnsu, slug }) });
  const c = await r.json().catch(() => ({}));
  if (!r.ok) { console.error('infinitepay check falhou', r.status); return resp({ ok: false }, 500); }
  if (!c.success || !c.paid) return resp({ ok: true });
  const [v] = await sql`select cliente_nome, cliente_email from public.lite_vendas where ref=${ref}`;
  const valor = (Number(c.paid_amount || c.amount) || 0) / 100;
  const [res] = await sql`select public.lite_venda_aprovar(${ref}::uuid, ${'ip:' + tnsu}, ${v?.cliente_nome || ''}, ${v?.cliente_email || ''}, ${valor}) as r`;
  if (!res.r?.ok) console.error('aprovar ip falhou', res.r?.erro || '');
  return resp({ ok: true });
}

// Pix pelo QR Code do dono (10% de desconto): a venda fica "pix_aguardando" até o dono conferir o banco e confirmar no painel
const PIX = { mensal: 17.90, anual: 179.00, suporte: 49.90 };
const INST = 49.90; // instalação com suporte comprada junto com o plano
const comInst = (b, plano) => b.inst === true && plano !== 'suporte';
const somaInst = (p) => ({ ...p, valor: Math.round((p.valor + INST) * 100) / 100, titulo: p.titulo + ' + instalação com suporte' });
async function pix(req) {
  const b = await req.json().catch(() => ({}));
  const plano = PIX[b.plano] ? b.plano : 'mensal';
  const nome = limpa(b.nome, 80);
  const whats = String(b.whats || '').replace(/\D/g, '').slice(0, 13);
  const email = limpa(b.email, 120).toLowerCase();
  const origem = limpa(b.origem, 40);
  if (nome.length < 2) return resp({ ok: false, erro: 'Escreva o seu nome.' }, 400);
  if (whats && whats.length < 10) return resp({ ok: false, erro: 'Confira o WhatsApp com DDD.' }, 400); // v12: WhatsApp opcional (o cliente manda no comprovante)
  if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return resp({ ok: false, erro: 'Confira o e-mail.' }, 400);
  const ip = req.headers.get('x-forwarded-for')?.split(',')[0] || 'x';
  const [lim] = await sql`select public.lite_limite(${'pagar:' + (await hash(ip)).slice(0, 24)}, 6, interval '15 minutes') as estourou`;
  if (lim.estourou) return resp({ ok: false, erro: 'Muitas tentativas. Espere 15 minutos.' }, 429);
  // centavos diferentes para cada Pix esperando (17,90, 17,89, 17,88...): o dono acha quem pagou pelo valor no extrato.
  // o cliente nunca paga mais que o preço anunciado, só alguns centavos a menos.
  const inst = comInst(b, plano);
  const usados = await sql`select valor from public.lite_vendas where status='pix_aguardando' and plano=${plano} and criado_em > now() - interval '30 days'`;
  const ocup = new Set(usados.map((x) => Math.round(Number(x.valor) * 100)));
  let centavos = Math.round((PIX[plano] + (inst ? INST : 0)) * 100);
  for (let k = 0; k < 50; k++) { if (!ocup.has(centavos - k)) { centavos -= k; break; } }
  const valor = centavos / 100;
  const [v] = await sql`insert into public.lite_vendas(plano, valor, dias, origem, cliente_nome, cliente_whats, cliente_email, status, mp_status, teste)
    values (${plano}, ${valor}, ${PLANOS[plano].dias}, ${origem + ' (pix)' + (inst ? ' +instalacao' : '')}, ${nome}, ${whats || null}, ${email || null}, 'pix_aguardando', 'pix', ${/teste/.test(origem)}) returning ref`;
  return resp({ ok: true, ref: v.ref, valor, codigo: String(v.ref).slice(0, 8).toUpperCase() });
}

async function aviso(req) {
  // o Mercado Pago manda o número do pagamento; nunca confiamos no aviso: buscamos o pagamento na API
  const u = new URL(req.url);
  let id = u.searchParams.get('data.id') || u.searchParams.get('id');
  let tipo = u.searchParams.get('type') || u.searchParams.get('topic');
  if (req.method === 'POST') {
    const b = await req.json().catch(() => ({}));
    id = id || b?.data?.id;
    tipo = tipo || b?.type || b?.topic;
  }
  if (id && tipo === 'subscription_authorized_payment') return await mensalidade(String(id));
  if (!id || (tipo && tipo !== 'payment')) return resp({ ok: true });
  if (!/^\d{1,20}$/.test(String(id))) return resp({ ok: true });
  const tk = token();
  if (!tk) return resp({ ok: true });
  const r = await fetch('https://api.mercadopago.com/v1/payments/' + id, { headers: { Authorization: 'Bearer ' + tk } });
  if (r.status === 404) return resp({ ok: true, ignorado: 'nao existe' });
  if (!r.ok) { console.error('consulta pagamento falhou', r.status); return resp({ ok: false }, 500); }
  const pg = await r.json();
  const ref = pg.external_reference;
  if (!uuidOk(ref)) return resp({ ok: true });
  if (['refunded', 'charged_back', 'cancelled'].includes(pg.status) || pg.status_detail === 'refunded') {
    // devolvido ou contestado: a chave é pausada sozinha
    await sql`select public.lite_venda_estornar(${ref}::uuid, ${String(pg.status)}, ${String(pg.id)})`;
    return resp({ ok: true });
  }
  if (pg.status !== 'approved' || pg.currency_id !== 'BRL') {
    await sql`update public.lite_vendas set mp_status=${String(pg.status || '').slice(0, 30)}, mp_pagamento=${String(pg.id)} where ref=${ref} and chave_id is null`;
    return resp({ ok: true });
  }
  const nome = [pg.payer?.first_name, pg.payer?.last_name].filter(Boolean).join(' ');
  const [res] = await sql`select public.lite_venda_aprovar(${ref}::uuid, ${String(pg.id)}, ${nome}, ${pg.payer?.email || ''}, ${Number(pg.transaction_amount) || 0}) as r`;
  if (!res.r?.ok) console.error('aprovar falhou', res.r?.erro || '');
  if (res.r?.ja) await pagouDuasVezes(ref, pg);
  return resp({ ok: true });
}

// o cliente pagou de novo uma venda que já estava paga: registra a cobrança em dobro para o painel avisar o dono (devolver no Mercado Pago)
async function pagouDuasVezes(ref, pg) {
  const [v] = await sql`select plano, mp_pagamento, cliente_nome, cliente_whats, cliente_email, teste from public.lite_vendas where ref=${ref}`;
  if (!v || v.mp_pagamento === String(pg.id)) return; // o mesmo pagamento avisado 2 vezes não é cobrança em dobro
  await sql`insert into public.lite_vendas(plano, valor, dias, origem, cliente_nome, cliente_whats, cliente_email, status, mp_status, mp_pagamento, teste)
    values (${v.plano}, ${Number(pg.transaction_amount) || 0}, 0, ${'pago 2 vezes (venda ' + String(ref).slice(0, 8).toUpperCase() + ')'}, ${v.cliente_nome}, ${v.cliente_whats}, ${v.cliente_email}, 'pago_2x', 'approved', ${String(pg.id)}, ${v.teste})
    on conflict (mp_pagamento) do nothing`;
  console.error('cobranca em dobro', String(ref).slice(0, 8), String(pg.id));
}

// cada mensalidade da assinatura: confere na API e soma 30 dias na chave
async function mensalidade(id) {
  if (!/^\d{1,20}$/.test(id)) return resp({ ok: true });
  const tk = token();
  if (!tk) return resp({ ok: true });
  const r = await fetch('https://api.mercadopago.com/authorized_payments/' + id, { headers: { Authorization: 'Bearer ' + tk } });
  if (r.status === 404) return resp({ ok: true, ignorado: 'nao existe' });
  if (!r.ok) { console.error('consulta mensalidade falhou', r.status); return resp({ ok: false }, 500); }
  const ap = await r.json();
  const pag = ap.payment || {};
  if (pag.status !== 'approved' || !ap.preapproval_id) return resp({ ok: true });
  const [res] = await sql`select public.lite_assinatura_pagou(${String(ap.preapproval_id)}, ${String(pag.id)}, ${Number(ap.transaction_amount) || 0}) as r`;
  if (!res.r?.ok) console.error('mensalidade falhou', res.r?.erro || '');
  return resp({ ok: true });
}

async function status(req) {
  const ref = new URL(req.url).searchParams.get('ref');
  if (!uuidOk(ref)) return resp({ status: 'desconhecida' }, 400);
  const [r] = await sql`select public.lite_venda_status(${ref}::uuid) as s`;
  const s = r.s || {};
  // WhatsApp e e-mail do cliente só voltam nos 3 primeiros dias depois de aprovada (a página "Pagamento aprovado" usa para mandar a chave para ele mesmo)
  const [a] = await sql`select aprovado_em > now() - interval '3 days' as novo, coalesce(origem,'') like '%+instalacao%' as inst from public.lite_vendas where ref=${ref}::uuid`;
  const ve = !!a?.novo;
  return resp({ status: s.status, plano: s.plano, inst: !!a?.inst, codigo: s.codigo || null, vence_em: s.vence_em || null, nome: String(s.nome || '').split(' ')[0], whats: ve ? s.whats || '' : '', email: ve ? s.email || '' : '' });
}

Deno.serve(async (req) => {
  try {
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
    const rota = new URL(req.url).pathname.split('/').pop();
    if (rota === 'aviso') return await aviso(req);
    if (rota === 'aviso_ip' && req.method === 'POST') return await avisoInfinite(req);
    if (rota === 'status' && req.method === 'GET') return await status(req);
    if (rota === 'criar' && req.method === 'POST') return await criar(req);
    if (rota === 'pix' && req.method === 'POST') return await pix(req);
    if (rota === 'assinar' && req.method === 'POST') return await assinar(req);
    if (rota === 'renovar' && req.method === 'POST') return await renovar(req);
    if (rota === 'metodos' && req.method === 'GET') return await metodos();
    if (rota === 'renovar_admin' && req.method === 'POST') return await renovarAdmin(req);
    return resp({ erro: 'Não encontrado' }, 404);
  } catch (e) {
    console.error('lite-pagar erro', e?.message || e);
    return resp({ ok: false, erro: 'Não foi possível concluir. Tente de novo.' }, 500);
  }
});
