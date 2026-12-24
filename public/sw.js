const APP_NOTIFICATION_ICON = "/icons/chogame.svg";

self.addEventListener("install", event => {
  event.waitUntil(self.skipWaiting());
});

self.addEventListener("activate", event => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener("push", event => {
  event.waitUntil((async () => {
    let payload = {};
    try {
      payload = event.data ? event.data.json() : {};
    } catch {
      payload = { body: event.data ? event.data.text() : "" };
    }

    const title = payload.title || "Thông báo mới từ CHỢGAME";
    const options = {
      body: payload.body || "Bạn có cập nhật giao dịch cần xem.",
      icon: APP_NOTIFICATION_ICON,
      badge: APP_NOTIFICATION_ICON,
      tag: payload.tag || "chogame-notification",
      renotify: false,
      data: {
        url: payload.url || "/",
        notificationId: payload.notificationId || null
      }
    };

    await self.registration.showNotification(title, options);
  })());
});

self.addEventListener("notificationclick", event => {
  event.notification.close();
  event.waitUntil((async () => {
    const target = new URL(event.notification.data?.url || "/", self.location.origin);
    if (target.origin !== self.location.origin) target.href = self.location.origin + "/";

    const windows = await self.clients.matchAll({
      type: "window",
      includeUncontrolled: true
    });

    for (const client of windows) {
      if ("focus" in client) {
        await client.focus();
        if ("navigate" in client && client.url !== target.href) {
          await client.navigate(target.href);
        }
        return;
      }
    }

    if (self.clients.openWindow) {
      await self.clients.openWindow(target.href);
    }
  })());
});
