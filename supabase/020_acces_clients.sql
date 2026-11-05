-- ==========================================================================
-- NexusLab, dashboard interne : migration 020 (05.11.2026)
-- « Accès clients » : identifiants des comptes Supabase (ou autres) des clients.
-- Réservé aux associés (membre actif SANS date de fin d'accès, voir est_associe()).
-- Les mots de passe et les notes sont chiffrés dans le navigateur avec le code
-- du coffre avant d'être envoyés : la base ne contient que du texte illisible.
-- Idempotent : peut être relancé sans rien casser.
-- ==========================================================================

-- Même définition que les migrations 014 et 015 (recréée ici au cas où)
create or replace function public.est_associe()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.membres m
    where m.actif
      and m.email is not null
      and m.acces_jusquau is null
      and lower(m.email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;
revoke all on function public.est_associe() from public, anon;
grant execute on function public.est_associe() to authenticated;

-- ---------- Le coffre : un seul enregistrement, pour vérifier le code ----------
create table if not exists public.coffre (
  id          smallint primary key default 1 check (id = 1),
  sel         text not null,   -- sel aléatoire pour dériver la clé du code
  verif       text not null,   -- texte connu chiffré : sert à vérifier que le code est juste
  cree_le     timestamptz not null default now(),
  modifie_le  timestamptz not null default now()
);

drop trigger if exists coffre_modifie_le on public.coffre;
create trigger coffre_modifie_le before update on public.coffre
  for each row execute function public.maj_modifie_le();

-- ---------- Les accès, un par compte ----------
create table if not exists public.acces_clients (
  id           uuid primary key default gen_random_uuid(),
  client_id    uuid not null references public.clients(id) on delete cascade,
  service      text not null default 'Supabase',
  url          text,
  identifiant  text,
  secret       text,           -- mot de passe chiffré
  notes        text,           -- notes chiffrées (clés, projet, remarques)
  modifie_par  text,
  cree_le      timestamptz not null default now(),
  modifie_le   timestamptz not null default now()
);
create index if not exists acces_clients_client_idx on public.acces_clients (client_id);

drop trigger if exists acces_clients_modifie_le on public.acces_clients;
create trigger acces_clients_modifie_le before update on public.acces_clients
  for each row execute function public.maj_modifie_le();

-- ---------- Sécurité : associés uniquement ----------
alter table public.coffre enable row level security;
alter table public.acces_clients enable row level security;
revoke all on public.coffre, public.acces_clients from anon;
grant select, insert, update, delete on public.coffre, public.acces_clients to authenticated;

drop policy if exists associes_seulement on public.coffre;
create policy associes_seulement on public.coffre
  for all to authenticated using (public.est_associe()) with check (public.est_associe());

drop policy if exists associes_seulement on public.acces_clients;
create policy associes_seulement on public.acces_clients
  for all to authenticated using (public.est_associe()) with check (public.est_associe());
