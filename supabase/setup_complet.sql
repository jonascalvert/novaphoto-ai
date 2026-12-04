-- NovaPhoto AI — Installation complète d'un nouveau projet Supabase (schema + tables manquantes + crédits + parrainage)

-- ===== schema.sql =====
create table if not exists profiles (id uuid primary key references auth.users on delete cascade, email text, credits int not null default 20, role text not null default 'user', created_at timestamptz default now());
create table if not exists photo_jobs (id uuid primary key default gen_random_uuid(), user_id uuid references auth.users on delete cascade, tool text not null, status text not null default 'pending', input_url text, output_url text, credits_used int default 1, created_at timestamptz default now());
create table if not exists credit_transactions (id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users on delete cascade,amount int not null,kind text not null check(kind in ('purchase','usage','bonus','refund')),payment_provider text,payment_id text unique,created_at timestamptz default now());
alter table profiles enable row level security;alter table photo_jobs enable row level security;alter table credit_transactions enable row level security;
drop policy if exists "profile self read" on profiles;create policy "profile self read" on profiles for select using(auth.uid()=id);
drop policy if exists "profile self insert" on profiles;create policy "profile self insert" on profiles for insert with check(auth.uid()=id);
drop policy if exists "jobs self read" on photo_jobs;create policy "jobs self read" on photo_jobs for select using(auth.uid()=user_id);
drop policy if exists "jobs self insert" on photo_jobs;create policy "jobs self insert" on photo_jobs for insert with check(auth.uid()=user_id);
drop policy if exists "transactions self read" on credit_transactions;create policy "transactions self read" on credit_transactions for select using(auth.uid()=user_id);


create table if not exists photo_assets (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users on delete cascade,
 tool text not null,
 original_name text not null,
 storage_path text not null unique,
 created_at timestamptz not null default now(),
 expires_at timestamptz not null default (now() + interval '24 hours')
);
alter table photo_assets enable row level security;
drop policy if exists "assets self read" on photo_assets;
create policy "assets self read" on photo_assets for select using(auth.uid()=user_id);
drop policy if exists "assets self insert" on photo_assets;
create policy "assets self insert" on photo_assets for insert with check(auth.uid()=user_id);
drop policy if exists "assets self delete" on photo_assets;
create policy "assets self delete" on photo_assets for delete using(auth.uid()=user_id);

insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('private-photos','private-photos',false,10485760,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=false;

drop policy if exists "private photos own select" on storage.objects;
create policy "private photos own select" on storage.objects for select to authenticated
using(bucket_id='private-photos' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "private photos own insert" on storage.objects;
create policy "private photos own insert" on storage.objects for insert to authenticated
with check(bucket_id='private-photos' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "private photos own delete" on storage.objects;
create policy "private photos own delete" on storage.objects for delete to authenticated
using(bucket_id='private-photos' and (storage.foldername(name))[1]=auth.uid()::text);


-- ===== missing_tables.sql =====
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


-- ===== credits.sql =====
-- NovaPhoto AI — Réservation des crédits pour les retouches IA
-- Appelé par /api/enhance/start : reserve_credit avant l'appel IA, refund_reserved_credit en cas d'échec,
-- mark_job_processing quand le traitement a démarré. Peut être relancé sans risque.

alter table public.photo_jobs add column if not exists external_job_id text;

-- Retire 1 crédit et crée la tâche. Lève NO_CREDITS si le solde est épuisé.
create or replace function public.reserve_credit(p_tool text)
returns table (job_id uuid, remaining int)
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  v_email text;
  v_credits int;
  v_job uuid;
begin
  if uid is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  select email into v_email from auth.users where id = uid;
  insert into public.profiles (id, email, credits) values (uid, v_email, 20) on conflict (id) do nothing;

  select credits into v_credits from public.profiles where id = uid for update;
  if coalesce(v_credits, 0) < 1 then
    raise exception 'NO_CREDITS';
  end if;

  update public.profiles set credits = credits - 1 where id = uid returning credits into v_credits;
  insert into public.photo_jobs (user_id, tool, status, credits_used)
  values (uid, coalesce(nullif(p_tool, ''), 'Amélioration Pro'), 'reserved', 1)
  returning id into v_job;
  insert into public.credit_transactions (user_id, amount, kind, payment_provider)
  values (uid, -1, 'usage', 'enhance');

  return query select v_job, v_credits;
end $$;

-- Rend le crédit si le traitement n'a pas pu démarrer (une seule fois par tâche).
create or replace function public.refund_reserved_credit(p_job_id uuid)
returns int
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  v_credits int;
begin
  update public.photo_jobs set status = 'refunded'
  where id = p_job_id and user_id = uid and status = 'reserved';
  if not found then
    return null;
  end if;

  update public.profiles set credits = credits + 1 where id = uid returning credits into v_credits;
  insert into public.credit_transactions (user_id, amount, kind, payment_provider)
  values (uid, 1, 'refund', 'enhance');
  return v_credits;
end $$;

-- Enregistre l'identifiant du traitement IA sur la tâche.
create or replace function public.mark_job_processing(p_job_id uuid, p_external_job_id text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.photo_jobs set status = 'processing', external_job_id = p_external_job_id
  where id = p_job_id and user_id = auth.uid() and status = 'reserved';
end $$;

revoke all on function public.reserve_credit(text) from public, anon;
revoke all on function public.refund_reserved_credit(uuid) from public, anon;
revoke all on function public.mark_job_processing(uuid, text) from public, anon;
grant execute on function public.reserve_credit(text) to authenticated;
grant execute on function public.refund_reserved_credit(uuid) to authenticated;
grant execute on function public.mark_job_processing(uuid, text) to authenticated;

notify pgrst, 'reload schema';


-- ===== referrals.sql =====
-- NovaPhoto AI — Système de parrainage
-- Parrain : +50 crédits au premier achat (ou abonnement actif) de son filleul, 20 filleuls récompensés au maximum.
-- Filleul : +20 crédits bonus quand il s'inscrit avec un lien de parrainage.
-- À exécuter une fois dans Supabase > SQL Editor. Le script peut être relancé sans risque.

-- 1. Colonnes sur les profils
alter table public.profiles add column if not exists referral_code text;
alter table public.profiles add column if not exists referred_by uuid references auth.users on delete set null;
create unique index if not exists profiles_referral_code_key on public.profiles (referral_code);

-- 2. Table des parrainages
create table if not exists public.referrals (
  id uuid primary key default gen_random_uuid(),
  referrer_id uuid not null references auth.users on delete cascade,
  referred_id uuid not null unique references auth.users on delete cascade,
  referred_email_masked text,
  status text not null default 'pending' check (status in ('pending','rewarded','capped')),
  referrer_reward int not null default 0,
  referred_bonus int not null default 20,
  created_at timestamptz not null default now(),
  rewarded_at timestamptz
);
create index if not exists referrals_referrer_idx on public.referrals (referrer_id, status);
alter table public.referrals enable row level security;
drop policy if exists "referrals referrer read" on public.referrals;
create policy "referrals referrer read" on public.referrals for select using (auth.uid() = referrer_id);
-- Aucune politique d'écriture : seules les fonctions ci-dessous modifient cette table.

-- 3. Réglages
create or replace function public.referral_settings()
returns jsonb language sql immutable as $$
  select jsonb_build_object('referrer_reward', 50, 'referred_bonus', 20, 'max_rewarded', 20, 'claim_window_days', 7)
$$;

-- 4. Outils internes
create or replace function public.referral_mask_email(p_email text)
returns text language sql immutable as $$
  select case
    when p_email is null or position('@' in p_email) = 0 then 'Nouveau membre'
    else left(split_part(p_email,'@',1), 2) || '•••@' || split_part(p_email,'@',2)
  end
$$;

create or replace function public.referral_new_code()
returns text language plpgsql volatile set search_path = public as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  c text;
begin
  loop
    c := '';
    for i in 1..7 loop
      c := c || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
    end loop;
    exit when not exists (select 1 from public.profiles where referral_code = c);
  end loop;
  return c;
end $$;

-- 5. Mon code et mes statistiques (appelé par la page Parrainage)
create or replace function public.get_my_referral()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  v_email text;
  v_code text;
  s jsonb := public.referral_settings();
begin
  if uid is null then
    return jsonb_build_object('ok', false, 'reason', 'AUTH_REQUIRED');
  end if;

  select email into v_email from auth.users where id = uid;
  insert into public.profiles (id, email, credits) values (uid, v_email, 20) on conflict (id) do nothing;

  select referral_code into v_code from public.profiles where id = uid for update;
  if v_code is null then
    v_code := public.referral_new_code();
    update public.profiles set referral_code = v_code where id = uid;
  end if;

  return jsonb_build_object(
    'ok', true,
    'code', v_code,
    'settings', s,
    'invited', (select count(*) from public.referrals where referrer_id = uid),
    'pending', (select count(*) from public.referrals where referrer_id = uid and status = 'pending'),
    'rewarded', (select count(*) from public.referrals where referrer_id = uid and status = 'rewarded'),
    'credits_earned', (select coalesce(sum(referrer_reward), 0) from public.referrals where referrer_id = uid),
    'referrals', coalesce((
      select jsonb_agg(jsonb_build_object('email', referred_email_masked, 'status', status, 'created_at', created_at) order by created_at desc)
      from (select * from public.referrals where referrer_id = uid order by created_at desc limit 50) r
    ), '[]'::jsonb)
  );
end $$;

-- 6. Appliquer un code de parrainage (appelé une fois après l'inscription du filleul)
create or replace function public.claim_referral(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  v_referrer uuid;
  v_created timestamptz;
  v_email text;
  v_already uuid;
  v_credits int;
  s jsonb := public.referral_settings();
  v_bonus int := (s->>'referred_bonus')::int;
begin
  if uid is null then
    return jsonb_build_object('ok', false, 'reason', 'AUTH_REQUIRED');
  end if;

  select id into v_referrer from public.profiles where referral_code = upper(trim(coalesce(p_code, '')));
  if v_referrer is null then
    return jsonb_build_object('ok', false, 'reason', 'INVALID_CODE');
  end if;
  if v_referrer = uid then
    return jsonb_build_object('ok', false, 'reason', 'SELF');
  end if;

  select created_at, email into v_created, v_email from auth.users where id = uid;
  if v_created < now() - make_interval(days => (s->>'claim_window_days')::int) then
    return jsonb_build_object('ok', false, 'reason', 'TOO_LATE');
  end if;

  insert into public.profiles (id, email, credits) values (uid, v_email, 20) on conflict (id) do nothing;
  select referred_by into v_already from public.profiles where id = uid for update;
  if v_already is not null or exists (select 1 from public.referrals where referred_id = uid) then
    return jsonb_build_object('ok', false, 'reason', 'ALREADY_REFERRED');
  end if;
  if exists (select 1 from public.credit_transactions where user_id = uid and kind = 'purchase') then
    return jsonb_build_object('ok', false, 'reason', 'ALREADY_CUSTOMER');
  end if;

  insert into public.referrals (referrer_id, referred_id, referred_email_masked, referred_bonus)
  values (v_referrer, uid, public.referral_mask_email(v_email), v_bonus);

  update public.profiles set referred_by = v_referrer, credits = credits + v_bonus
  where id = uid returning credits into v_credits;

  insert into public.credit_transactions (user_id, amount, kind, payment_provider)
  values (uid, v_bonus, 'bonus', 'referral_welcome');

  return jsonb_build_object('ok', true, 'bonus', v_bonus, 'credits', v_credits);
end $$;

-- 7. Récompense du parrain au premier achat du filleul
create or replace function public.reward_referral_for(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  r public.referrals%rowtype;
  v_count int;
  s jsonb := public.referral_settings();
  v_reward int := (s->>'referrer_reward')::int;
begin
  select * into r from public.referrals where referred_id = p_user and status = 'pending' for update;
  if not found then
    return;
  end if;

  perform 1 from public.profiles where id = r.referrer_id for update;
  select count(*) into v_count from public.referrals where referrer_id = r.referrer_id and status = 'rewarded';

  if v_count >= (s->>'max_rewarded')::int then
    update public.referrals set status = 'capped', rewarded_at = now() where id = r.id;
    return;
  end if;

  update public.profiles set credits = credits + v_reward where id = r.referrer_id;
  insert into public.credit_transactions (user_id, amount, kind, payment_provider)
  values (r.referrer_id, v_reward, 'bonus', 'referral_reward');
  update public.referrals set status = 'rewarded', referrer_reward = v_reward, rewarded_at = now() where id = r.id;
end $$;

-- 8. Déclencheurs : achat de crédits, abonnement activé
create or replace function public.trg_referral_on_purchase()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.reward_referral_for(new.user_id);
  return new;
end $$;

drop trigger if exists referral_on_purchase on public.credit_transactions;
create trigger referral_on_purchase
  after insert on public.credit_transactions
  for each row when (new.kind = 'purchase')
  execute function public.trg_referral_on_purchase();

create or replace function public.trg_referral_on_profile_subscription()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.reward_referral_for(new.id);
  return new;
end $$;

create or replace function public.trg_referral_on_subscription_row()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.reward_referral_for(new.user_id);
  return new;
end $$;

do $$
begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'profiles' and column_name = 'subscription_status') then
    execute 'drop trigger if exists referral_on_profile_subscription on public.profiles';
    execute 'create trigger referral_on_profile_subscription
             after update of subscription_status on public.profiles
             for each row when (new.subscription_status = ''active'' and old.subscription_status is distinct from ''active'')
             execute function public.trg_referral_on_profile_subscription()';
  end if;

  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'subscriptions' and column_name = 'status')
     and exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'subscriptions' and column_name = 'user_id') then
    execute 'drop trigger if exists referral_on_subscription_row on public.subscriptions';
    execute 'create trigger referral_on_subscription_row
             after insert or update of status on public.subscriptions
             for each row when (new.status = ''active'')
             execute function public.trg_referral_on_subscription_row()';
  end if;
end $$;

-- 9. Droits
revoke all on function public.reward_referral_for(uuid) from public, anon, authenticated;
revoke all on function public.referral_new_code() from public, anon, authenticated;
revoke all on function public.trg_referral_on_purchase() from public, anon, authenticated;
revoke all on function public.trg_referral_on_profile_subscription() from public, anon, authenticated;
revoke all on function public.trg_referral_on_subscription_row() from public, anon, authenticated;
revoke all on function public.get_my_referral() from public, anon;
revoke all on function public.claim_referral(text) from public, anon;
grant execute on function public.get_my_referral() to authenticated;
grant execute on function public.claim_referral(text) to authenticated;

-- 10. Empêcher un utilisateur de modifier lui-même ses champs de parrainage
create or replace function public.trg_protect_referral_fields()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.referral_code := old.referral_code;
    new.referred_by := old.referred_by;
  end if;
  return new;
end $$;
drop trigger if exists protect_referral_fields on public.profiles;
create trigger protect_referral_fields before update on public.profiles
  for each row execute function public.trg_protect_referral_fields();


notify pgrst, 'reload schema';
