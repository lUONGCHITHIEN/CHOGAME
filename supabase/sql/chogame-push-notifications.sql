-- CHOGAME Web Push notification storage
-- This same additive schema was already applied to the connected CHOGAME project.
create table if not exists public.chogame_push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  expiration_time bigint,
  user_agent text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_used_at timestamptz,
  disabled_at timestamptz
);

create index if not exists chogame_push_subscriptions_user_active_idx
  on public.chogame_push_subscriptions(user_id, disabled_at);

alter table public.chogame_push_subscriptions enable row level security;

drop policy if exists chogame_push_subscriptions_select_own on public.chogame_push_subscriptions;
create policy chogame_push_subscriptions_select_own
  on public.chogame_push_subscriptions
  for select to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists chogame_push_subscriptions_insert_own on public.chogame_push_subscriptions;
create policy chogame_push_subscriptions_insert_own
  on public.chogame_push_subscriptions
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

drop policy if exists chogame_push_subscriptions_update_own on public.chogame_push_subscriptions;
create policy chogame_push_subscriptions_update_own
  on public.chogame_push_subscriptions
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists chogame_push_subscriptions_delete_own on public.chogame_push_subscriptions;
create policy chogame_push_subscriptions_delete_own
  on public.chogame_push_subscriptions
  for delete to authenticated
  using ((select auth.uid()) = user_id);

grant select, insert, update, delete on public.chogame_push_subscriptions to authenticated;

create table if not exists public.chogame_notification_deliveries (
  notification_id uuid not null references public.chogame_notifications(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  channel text not null check (channel in ('push','email')),
  status text not null default 'pending' check (status in ('pending','sent','failed','skipped')),
  endpoint_count integer not null default 0,
  error_message text,
  delivered_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key (notification_id, user_id, channel)
);

alter table public.chogame_notification_deliveries enable row level security;
revoke all on public.chogame_notification_deliveries from anon, authenticated;
grant all on public.chogame_notification_deliveries to service_role;
