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
