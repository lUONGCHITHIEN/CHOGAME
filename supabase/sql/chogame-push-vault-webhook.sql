-- CHOGAME Web Push webhook and Vault configuration access.
-- Store the six required values in Supabase Vault before applying this file:
-- chogame_push_project_url, chogame_push_anon_key,
-- chogame_vapid_public_key, chogame_vapid_private_key,
-- chogame_vapid_subject, chogame_push_webhook_token.
-- Never commit secret values to source control.

create extension if not exists pg_net with schema extensions;

grant select, insert, update, delete
  on public.chogame_push_subscriptions to service_role;

grant select, insert, update, delete
  on public.chogame_notification_deliveries to service_role;

create or replace function public.chogame_get_push_secrets()
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'webhook_token', (select decrypted_secret from vault.decrypted_secrets where name = 'chogame_push_webhook_token'),
    'vapid_public_key', (select decrypted_secret from vault.decrypted_secrets where name = 'chogame_vapid_public_key'),
    'vapid_private_key', (select decrypted_secret from vault.decrypted_secrets where name = 'chogame_vapid_private_key'),
    'vapid_subject', (select decrypted_secret from vault.decrypted_secrets where name = 'chogame_vapid_subject')
  );
$$;

revoke all on function public.chogame_get_push_secrets() from public, anon, authenticated;
grant execute on function public.chogame_get_push_secrets() to service_role;

create or replace function public.chogame_notification_push_webhook()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  project_url text;
  anon_key text;
  hook_token text;
begin
  select decrypted_secret into project_url
  from vault.decrypted_secrets
  where name = 'chogame_push_project_url';

  select decrypted_secret into anon_key
  from vault.decrypted_secrets
  where name = 'chogame_push_anon_key';

  select decrypted_secret into hook_token
  from vault.decrypted_secrets
  where name = 'chogame_push_webhook_token';

  if project_url is null or anon_key is null or hook_token is null then
    raise warning 'CHOGAME push webhook secrets are not configured';
    return new;
  end if;

  perform net.http_post(
    url := project_url || '/functions/v1/chogame-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', anon_key,
      'x-chogame-hook-token', hook_token
    ),
    body := jsonb_build_object(
      'type', tg_op,
      'table', tg_table_name,
      'schema', tg_table_schema,
      'record', to_jsonb(new),
      'old_record', null
    )
  );

  return new;
end;
$$;

drop trigger if exists chogame_notification_push_webhook on public.chogame_notifications;
create trigger chogame_notification_push_webhook
after insert on public.chogame_notifications
for each row
execute function public.chogame_notification_push_webhook();
