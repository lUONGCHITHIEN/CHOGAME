-- CHOGAME initial database schema for Supabase.
-- Run in Supabase SQL Editor. Review security and local legal requirements before production.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  phone text,
  zalo text,
  bank_name text,
  bank_account text,
  bank_holder text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create sequence if not exists public.product_code_seq start 100001;

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  product_code text unique not null default ('CG-SP-' || lpad(nextval('public.product_code_seq')::text, 6, '0')),
  user_id uuid not null references auth.users(id),
  game_name text not null,
  server text,
  character_name text,
  level text,
  details text,
  description text not null,
  price bigint not null check (price > 0),
  image_paths text[] not null default '{}',
  status text not null default 'pending' check (status in ('pending','approved','rejected','sold','hidden')),
  review_note text,
  created_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  order_code text unique not null,
  product_id uuid not null references public.products(id),
  buyer_id uuid not null references auth.users(id),
  amount bigint not null check (amount > 0),
  status text not null default 'awaiting_payment' check (status in ('awaiting_payment','payment_review','paid','handover','completed','disputed','refunded','cancelled')),
  payment_reference text,
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;

create policy "Users read own profile" on public.profiles for select to authenticated using (auth.uid() = id);
create policy "Users insert own profile" on public.profiles for insert to authenticated with check (auth.uid() = id);
create policy "Users update own profile" on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

create policy "Public can read approved products" on public.products for select using (status = 'approved' or auth.uid() = user_id);
create policy "Users can submit own products" on public.products for insert to authenticated with check (auth.uid() = user_id and status = 'pending');
create policy "Users can read own orders" on public.orders for select to authenticated using (auth.uid() = buyer_id or exists (select 1 from public.products p where p.id = product_id and p.user_id = auth.uid()));
create policy "Buyers can create own orders" on public.orders for insert to authenticated with check (auth.uid() = buyer_id and status = 'awaiting_payment');

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('product-images','product-images',false,10485760,array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create policy "Authenticated users upload product images to own folder"
on storage.objects for insert to authenticated
with check (bucket_id = 'product-images' and (storage.foldername(name))[1] = auth.uid()::text);

-- IMPORTANT:
-- Add a server-side admin role and secure admin-only RPC/Edge Functions before launch.
-- Never place Supabase service_role keys in browser code.
-- Do not store game passwords/OTP in these tables. Use a dedicated encrypted vault and audited handover flow.
-- Payment status must be changed only by trusted server-side admin/payment-provider integration.
