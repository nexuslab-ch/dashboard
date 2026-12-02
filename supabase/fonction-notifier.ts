// NexusLab, fonction Edge « notifier » (02.12.2026) : prolonge une notification du dashboard
// par un e-mail (Resend) et par une notification push sur les appareils de la personne.
// Déployée SANS vérification JWT : elle contrôle elle-même le membre connecté (comme envoyer-mail).
// Aucune clé à coller : les clés VAPID du push sont créées par la fonction au premier appel
// et gardées dans la table `cles_serveur` (migration 024), lisible seulement côté serveur.
// Secrets déjà en place : RESEND_API_KEY, MAIL_FROM. Facultatif : APP_URL.
import webpush from "npm:web-push@3.6.7";

const BASE = Deno.env.get("SUPABASE_URL")!;
const SECRETS = (() => { try { return JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}"); } catch { return {}; } })();
const CLE: string = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || SECRETS.default || Object.values(SECRETS)[0] as string;
const SERVEUR: Record<string, string> = CLE.startsWith("eyJ") ? { apikey: CLE, Authorization: `Bearer ${CLE}` } : { apikey: CLE };
const PUBLIQUE = Deno.env.get("SUPABASE_ANON_KEY") || (() => { try { const p = JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}"); return p.default || Object.values(p)[0]; } catch { return ""; } })() as string;
const RESEND = Deno.env.get("RESEND_API_KEY") ?? "";
const FROM = Deno.env.get("MAIL_FROM") || "contact@nexus-lab.ch";
const APP = (Deno.env.get("APP_URL") || "https://dashboard-nexuslab.netlify.app").replace(/\/$/, "");
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (o: unknown, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
const echap = (t: string) => String(t ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));

async function rest(chemin: string, init: RequestInit = {}) {
  const r = await fetch(`${BASE}/rest/v1/${chemin}`, { ...init, headers: { ...SERVEUR, "Content-Type": "application/json", Prefer: "return=representation", ...(init.headers || {}) } });
  if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
  const t = await r.text();
  return t ? JSON.parse(t) : null;
}

let vapid: { publicKey: string; privateKey: string } | null = null;
async function clesVapid() {
  if (vapid) return vapid;
  const [x] = await rest("cles_serveur?select=valeur&nom=eq.vapid&limit=1");
  if (x?.valeur?.publicKey) { vapid = x.valeur; return vapid!; }
  const k = webpush.generateVAPIDKeys();
  await rest("cles_serveur?on_conflict=nom", { method: "POST", headers: { Prefer: "resolution=ignore-duplicates,return=representation" }, body: JSON.stringify({ nom: "vapid", valeur: k }) });
  const [y] = await rest("cles_serveur?select=valeur&nom=eq.vapid&limit=1");
  vapid = y.valeur;
  return vapid!;
}

function mailHtml(n: Record<string, string>, url: string) {
  return `<div style="font-family:-apple-system,Segoe UI,Helvetica,Arial,sans-serif;font-size:15px;line-height:1.55;color:#1D1D1F;max-width:520px">
<div style="margin:0 0 18px;line-height:1;white-space:nowrap"><span style="color:#1D1D1F;font-size:11px">&#9679;</span><span style="color:#FF5F57;font-size:15px">&#9679;</span><span style="padding-left:6px;font-size:20px;font-weight:800;letter-spacing:-0.5px">nexus</span></div>
<p style="margin:0 0 8px;font-size:17px;font-weight:700">${echap(n.titre)}</p>
${n.texte ? `<p style="margin:0 0 20px;padding:12px 14px;background:#F4F3F0;border-radius:12px;color:#3A3A3C">${echap(n.texte)}</p>` : ""}
<p style="margin:0 0 24px"><a href="${url}" style="display:inline-block;background:#FF5F57;color:#fff;text-decoration:none;font-weight:700;padding:11px 18px;border-radius:999px">Ouvrir dans le dashboard</a></p>
<p style="margin:0;font-size:12px;color:#8E8E93">Tu reçois ce mail parce que les notifications par e-mail sont activées dans le dashboard NexusLab (Réglages, Notifications).</p></div>`;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ erreur: "Méthode non autorisée." }, 405);
  try {
    // 1. Qui appelle ? (jeton de la personne connectée, membre actif)
    const auth = req.headers.get("Authorization") || "";
    const u = await fetch(`${BASE}/auth/v1/user`, { headers: { Authorization: auth, apikey: PUBLIQUE || CLE } });
    if (!u.ok) return json({ erreur: "Session expirée." }, 401);
    const email = String((await u.json()).email || "").toLowerCase();
    const auj = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Zurich" }).format(new Date());
    const [m] = await rest(`membres?select=id,actif,acces_jusquau&email=ilike.${encodeURIComponent(email)}&limit=1`);
    if (!m || !m.actif || (m.acces_jusquau && m.acces_jusquau < auj)) return json({ erreur: "Accès refusé." }, 403);

    const corps = await req.json().catch(() => ({}));
    // 2. Clé publique pour abonner un appareil au push
    if (corps.action === "cle") return json({ cle: (await clesVapid()).publicKey });

    // 3. Prolonger des notifications que cette personne vient de créer (10 minutes au plus)
    const ids = (Array.isArray(corps.ids) ? corps.ids : []).filter((x: unknown) => typeof x === "string" && /^[0-9a-f-]{36}$/i.test(x)).slice(0, 20);
    if (!ids.length) return json({ envoyes: 0 });
    const depuis = new Date(Date.now() - 10 * 60000).toISOString();
    const notifs = await rest(`notifications?select=*&id=in.(${ids.join(",")})&auteur_id=eq.${m.id}&cree_le=gte.${encodeURIComponent(depuis)}`);
    const v = await clesVapid();
    webpush.setVapidDetails("mailto:" + FROM, v.publicKey, v.privateKey);
    let mails = 0, push = 0;
    for (const n of notifs) {
      const url = `${APP}/#/notif/${n.id}`;
      const [dest] = await rest(`membres?select=id,email,nom,actif&id=eq.${n.membre_id}&limit=1`);
      if (!dest || !dest.actif) continue;
      const [pref] = await rest(`reglages_notifs?select=par_mail&membre_id=eq.${dest.id}&limit=1`);
      // Push sur chaque appareil abonné
      const abos = await rest(`abonnements_push?select=*&membre_id=eq.${dest.id}`);
      for (const a of abos) {
        try {
          await webpush.sendNotification({ endpoint: a.endpoint, keys: { p256dh: a.p256dh, auth: a.auth } }, JSON.stringify({ id: n.id, titre: n.titre, texte: n.texte || "", url }), { TTL: 86400 });
          push++;
        } catch (e) {
          const s = (e as { statusCode?: number }).statusCode;
          if (s === 404 || s === 410) await rest(`abonnements_push?id=eq.${a.id}`, { method: "DELETE" }).catch(() => {});
        }
      }
      // E-mail, sauf si la personne l'a coupé dans ses réglages
      if (RESEND && dest.email && pref?.par_mail !== false) {
        const r = await fetch("https://api.resend.com/emails", {
          method: "POST",
          headers: { Authorization: `Bearer ${RESEND}`, "Content-Type": "application/json" },
          body: JSON.stringify({ from: `NexusLab <${FROM}>`, to: [dest.email], subject: n.titre, html: mailHtml(n, url), text: `${n.titre}\n\n${n.texte || ""}\n\nOuvrir : ${url}` }),
        });
        if (r.ok) mails++;
      }
    }
    return json({ mails, push });
  } catch (e) {
    return json({ erreur: String((e as Error).message || e) }, 500);
  }
});
