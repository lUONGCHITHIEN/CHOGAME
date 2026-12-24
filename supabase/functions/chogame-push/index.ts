import { createClient } from "npm:@supabase/supabase-js@2";
import * as WebPush from "npm:@portable/web-push@0.2.0";

type NotificationRow = {
  id: string;
  recipient_user_id: string | null;
  recipient_role: "user" | "admin";
  title: string;
  body: string;
  notification_type: string;
  reference_id: string | null;
};

type WebhookPayload = {
  type: string;
  table: string;
  schema: string;
  record: NotificationRow;
};

const EMAIL_TYPES = new Set([
  "order_new_admin",
  "order_paid_buyer",
  "escrow_created_admin",
  "escrow_status_admin",
  "escrow_seller_confirmed",
  "escrow_buyer_confirmed",
  "order_handover_completed",
  "order_refunded",
  "order_violation_penalty_seller",
  "order_violation_refund_buyer",
  "deposit_reported",
  "deposit_confirmed",
  "deposit_rejected",
  "withdrawal_new",
  "withdrawal_paid",
  "support_new_ticket",
  "support_reply",
  "support_user_reply",
  "support_resolution_pending",
]);

function escapeHtml(value: string) {
  return value.replace(/[&<>"']/g, char => ({
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#39;",
  })[char] ?? char);
}

async function saveDelivery(
  admin: any,
  notificationId: string,
  userId: string,
  channel: "push" | "email",
  status: "pending" | "sent" | "failed" | "skipped",
  endpointCount = 0,
  errorMessage: string | null = null,
) {
  await admin.from("chogame_notification_deliveries").upsert({
    notification_id: notificationId,
    user_id: userId,
    channel,
    status,
    endpoint_count: endpointCount,
    error_message: errorMessage,
    delivered_at: status === "sent" ? new Date().toISOString() : null,
    updated_at: new Date().toISOString(),
  }, { onConflict: "notification_id,user_id,channel" });
}

async function sendEmail(
  admin: any,
  userId: string,
  notification: NotificationRow,
) {
  const apiKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("EMAIL_FROM");
  if (!apiKey || !from || !EMAIL_TYPES.has(notification.notification_type)) {
    await saveDelivery(admin, notification.id, userId, "email", "skipped");
    return "skipped";
  }

  const { data: previous } = await admin
    .from("chogame_notification_deliveries")
    .select("status")
    .eq("notification_id", notification.id)
    .eq("user_id", userId)
    .eq("channel", "email")
    .maybeSingle();

  if (previous?.status === "sent") return "already-sent";

  const { data, error: userError } = await admin.auth.admin.getUserById(userId);
  const email = data?.user?.email;
  if (userError || !email) {
    await saveDelivery(admin, notification.id, userId, "email", "failed", 0,
      userError?.message || "Không tìm thấy email tài khoản.");
    return "failed";
  }

  const appUrl = Deno.env.get("CHOGAME_APP_URL") || "";
  const safeTitle = escapeHtml(notification.title);
  const safeBody = escapeHtml(notification.body);
  const button = appUrl
    ? '<p style="margin:24px 0"><a href="' + escapeHtml(appUrl) +
      '" style="background:#a92e20;color:#fff;padding:12px 18px;border-radius:8px;text-decoration:none;font-weight:700">Mở CHỢGAME</a></p>'
    : "";

  const response = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      "Authorization": "Bearer " + apiKey,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      from,
      to: [email],
      subject: "[CHỢGAME] " + notification.title,
      html: '<div style="font-family:Arial,sans-serif;background:#130e0c;color:#f7eee3;padding:28px;border-radius:12px;max-width:620px">' +
        '<div style="font-size:22px;font-weight:800;color:#f2c46f">CHỢGAME</div>' +
        '<h2 style="color:#fff">' + safeTitle + '</h2>' +
        '<p style="line-height:1.7;color:#e4d5c7">' + safeBody + '</p>' +
        button +
        '<p style="font-size:12px;color:#a99483">Đây là email thông báo tự động. Vui lòng đăng nhập CHỢGAME để xem chi tiết.</p></div>',
    }),
  });

  if (!response.ok) {
    const details = (await response.text()).slice(0, 700);
    await saveDelivery(admin, notification.id, userId, "email", "failed", 0, details);
    return "failed";
  }

  await saveDelivery(admin, notification.id, userId, "email", "sent");
  return "sent";
}

export default {
  fetch: async (req: Request) => {
    if (req.method !== "POST") {
      return Response.json({ error: "Method not allowed" }, { status: 405 });
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceRoleKey) {
      return Response.json({ error: "Thiếu cấu hình Supabase service role trong Edge Function." }, { status: 500 });
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: pushConfig, error: pushConfigError } = await admin.rpc("chogame_get_push_secrets");
    if (pushConfigError || !pushConfig?.webhook_token) {
      console.error("Không đọc được cấu hình Push từ Vault", pushConfigError);
      return Response.json({ error: "Không đọc được cấu hình Push." }, { status: 500 });
    }

    const suppliedHookToken = req.headers.get("x-chogame-hook-token");
    if (!suppliedHookToken || suppliedHookToken !== pushConfig.webhook_token) {
      return Response.json({ error: "Unauthorized" }, { status: 401 });
    }

    let payload: WebhookPayload;
    try {
      payload = await req.json();
    } catch {
      return Response.json({ error: "Invalid JSON payload" }, { status: 400 });
    }

    if (
      payload?.type !== "INSERT" ||
      payload?.schema !== "public" ||
      payload?.table !== "chogame_notifications" ||
      !payload?.record?.id
    ) {
      return Response.json({ ignored: true, reason: "Not a CHOGAME notification insert" });
    }

    const notification = payload.record;
    let recipientIds: string[] = [];

    if (notification.recipient_user_id) {
      recipientIds = [notification.recipient_user_id];
    } else if (notification.recipient_role === "admin") {
      const { data, error } = await admin
        .from("profiles")
        .select("id")
        .eq("role", "admin");
      if (error) {
        return Response.json({ error: error.message }, { status: 500 });
      }
      recipientIds = (data || []).map((row: { id: string }) => row.id);
    }

    const uniqueRecipients = [...new Set(recipientIds)];
    const vapidPublic = pushConfig.vapid_public_key;
    const vapidPrivate = pushConfig.vapid_private_key;
    const vapidSubject = pushConfig.vapid_subject;
    const appUrl = Deno.env.get("CHOGAME_APP_URL") || "/?notifications=1";
    let pushSent = 0;
    let emailSent = 0;
    let pushFailed = 0;

    for (const userId of uniqueRecipients) {
      const { data: previousPush } = await admin
        .from("chogame_notification_deliveries")
        .select("status")
        .eq("notification_id", notification.id)
        .eq("user_id", userId)
        .eq("channel", "push")
        .maybeSingle();

      if (previousPush?.status !== "sent") {
        const { data: subscriptions, error: subscriptionError } = await admin
          .from("chogame_push_subscriptions")
          .select("id,endpoint,p256dh,auth")
          .eq("user_id", userId)
          .is("disabled_at", null);

        if (subscriptionError) {
          pushFailed += 1;
          await saveDelivery(admin, notification.id, userId, "push", "failed", 0,
            subscriptionError.message);
        } else if (!vapidPublic || !vapidPrivate || !vapidSubject) {
          await saveDelivery(admin, notification.id, userId, "push", "skipped", 0,
            "Chưa cấu hình đủ VAPID secrets.");
        } else if (!subscriptions?.length) {
          await saveDelivery(admin, notification.id, userId, "push", "skipped");
        } else {
          let delivered = 0;
          const message = JSON.stringify({
            notificationId: notification.id,
            title: notification.title,
            body: notification.body,
            url: appUrl,
            tag: "chogame-" + notification.id,
          });

          for (const sub of subscriptions) {
            try {
              const result = await WebPush.send({
                subscription: {
                  endpoint: sub.endpoint,
                  keys: { p256dh: sub.p256dh, auth: sub.auth },
                },
                payload: message,
                vapid: {
                  subject: vapidSubject,
                  publicKey: vapidPublic,
                  privateKey: vapidPrivate,
                },
                ttl: 60 * 60 * 24,
                urgency: "high",
              });

              if (result.kind === "sent") delivered += 1;
              if (result.kind === "gone") {
                await admin.from("chogame_push_subscriptions")
                  .update({ disabled_at: new Date().toISOString(), updated_at: new Date().toISOString() })
                  .eq("id", sub.id);
              }
            } catch (error) {
              const status = Number((error as { status?: number })?.status || 0);
              if (status === 404 || status === 410) {
                await admin.from("chogame_push_subscriptions")
                  .update({ disabled_at: new Date().toISOString(), updated_at: new Date().toISOString() })
                  .eq("id", sub.id);
              } else {
                console.error("Push delivery failed", sub.id, error);
              }
            }
          }

          if (delivered > 0) {
            pushSent += delivered;
            await saveDelivery(admin, notification.id, userId, "push", "sent", delivered);
          } else {
            pushFailed += 1;
            await saveDelivery(admin, notification.id, userId, "push", "failed", 0,
              "Không gửi được tới thiết bị nào đã đăng ký.");
          }
        }
      }

      const emailResult = await sendEmail(admin, userId, notification);
      if (emailResult === "sent") emailSent += 1;
    }

    return Response.json({
      ok: true,
      notification_id: notification.id,
      recipients: uniqueRecipients.length,
      push_deliveries: pushSent,
      push_failed_users: pushFailed,
      emails_sent: emailSent,
    });
  },
};
