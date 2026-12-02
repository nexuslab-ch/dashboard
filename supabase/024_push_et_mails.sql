-- 024 : notifications par e-mail et sur le téléphone (push). 02.12.2026
-- abonnements_push : un appareil abonné par ligne (téléphone, ordinateur). Chacun gère les siens.
create table if not exists public.abonnements_push (
  id uuid primary key default gen_random_uuid(),
  membre_id uuid not null references public.membres(id) on delete cascade default public.mon_membre_id(),
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  appareil text,
  cree_le timestamptz not null default now()
);
alter table public.abonnements_push enable row level security;
drop policy if exists "push : les siens" on public.abonnements_push;
create policy "push : les siens" on public.abonnements_push
  for all using (public.est_membre() and membre_id = public.mon_membre_id())
  with check (public.est_membre() and membre_id = public.mon_membre_id());

-- reglages_notifs : chacun choisit s'il reçoit aussi un e-mail (oui par défaut).
create table if not exists public.reglages_notifs (
  membre_id uuid primary key references public.membres(id) on delete cascade default public.mon_membre_id(),
  par_mail boolean not null default true,
  modifie_le timestamptz not null default now()
);
alter table public.reglages_notifs enable row level security;
drop policy if exists "réglages notifs : les siens" on public.reglages_notifs;
create policy "réglages notifs : les siens" on public.reglages_notifs
  for all using (public.est_membre() and membre_id = public.mon_membre_id())
  with check (public.est_membre() and membre_id = public.mon_membre_id());

-- cles_serveur : clés créées et lues uniquement par les fonctions Edge (aucune règle = aucun accès depuis le dashboard).
create table if not exists public.cles_serveur (
  nom text primary key,
  valeur jsonb not null,
  cree_le timestamptz not null default now()
);
alter table public.cles_serveur enable row level security;
