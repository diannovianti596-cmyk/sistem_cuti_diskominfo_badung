// Dipanggil Vercel Cron setiap hari (lihat vercel.json) agar Supabase free tidak di-pause.
// URL & publishable key sama dengan assets/config.js (aman publik, dibatasi RLS).
const URL = "https://wyyrowhpvzjpmwhlnvdg.supabase.co";
const KEY = "sb_publishable_cp130lElT-KRryfAPIrIiQ_15ugpO36";

export default async function handler(req, res) {
  const r = await fetch(URL + "/rest/v1/rpc/ping", {
    method: "POST",
    headers: { apikey: KEY, "Content-Type": "application/json" },
    body: "{}",
  });
  res.status(r.ok ? 200 : 502).json({ ok: r.ok, status: r.status, at: await r.text() });
}
