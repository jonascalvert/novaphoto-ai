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
