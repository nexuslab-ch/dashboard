// NexusLab dashboard : service worker des notifications push (02.12.2026).
// Aucun cache : il sert seulement à afficher les notifications, même dashboard fermé.
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (e) => e.waitUntil(self.clients.claim()));
self.addEventListener("push", (e) => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch { d = { titre: "NexusLab", texte: e.data ? e.data.text() : "" }; }
  e.waitUntil((async () => {
    const fenetres = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    // Le dashboard est ouvert et regardé : la cloche et le petit message suffisent.
    if (fenetres.some((c) => c.visibilityState === "visible" && c.focused)) return;
    await self.registration.showNotification(d.titre || "NexusLab", { body: d.texte || "", tag: d.id || undefined, icon: "icon-192.png", badge: "icon-192.png", data: { url: d.url || "./" } });
  })());
});
self.addEventListener("notificationclick", (e) => {
  e.notification.close();
  const url = (e.notification.data && e.notification.data.url) || "./";
  e.waitUntil((async () => {
    const fenetres = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    for (const c of fenetres) {
      if ("focus" in c) { await c.focus(); c.postMessage({ nxUrl: url }); return; }
    }
    await self.clients.openWindow(url);
  })());
});
