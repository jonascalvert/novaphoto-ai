-- NovaPhoto AI — Tables utilisées par l'application mais absentes de schema.sql
-- À exécuter après schema.sql et avant referrals.sql. Peut être relancé sans risque.

-- Abonnement et formule sur le profil (lus par Mon espace et le téléchargement des photos)
alter table public.profiles add column if not exists plan text not null default 'free';
alter table public.profiles add column if not exists subscription_status text not null default 'inactive';

-- Abonnements PayPal enregistrés depuis la page Tarifs, en attente de vérification
create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users on delete cascade,
  plan_key text not null,
  provider_plan_id text,
  provider_subscription_id text,
  status text not null default 'pending_verification',
  created_at timestamptz not null default now()
);
alter table public.subscriptions enable row level security;
drop policy if exists "subscriptions self read" on public.subscriptions;
create policy "subscriptions self read" on public.subscriptions for select using (auth.uid() = user_id);
-- Un client ne peut créer qu'un abonnement en attente : seul le serveur passe le statut à 'active'.
drop policy if exists "subscriptions self insert pending" on public.subscriptions;
create policy "subscriptions self insert pending" on public.subscriptions for insert
  with check (auth.uid() = user_id and status = 'pending_verification');

-- Compte Stripe Connect saisi dans Paramètres > Paiements
create table if not exists public.payment_settings (
  user_id uuid primary key references auth.users on delete cascade,
  stripe_account_id text,
  updated_at timestamptz not null default now()
);
alter table public.payment_settings enable row level security;
drop policy if exists "payment settings self read" on public.payment_settings;
create policy "payment settings self read" on public.payment_settings for select using (auth.uid() = user_id);
drop policy if exists "payment settings self insert" on public.payment_settings;
create policy "payment settings self insert" on public.payment_settings for insert with check (auth.uid() = user_id);
drop policy if exists "payment settings self update" on public.payment_settings;
create policy "payment settings self update" on public.payment_settings for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
