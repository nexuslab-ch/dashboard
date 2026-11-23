-- ==========================================================================
-- NexusLab, dashboard interne : migration 021 (23.11.2026)
-- « Vue jury » : la page de présentation du projet pour le jury BTA.
--  - lots de travail (WBS) et heures prévues / réalisées par personne et par lot ;
--  - plusieurs personnes sur une tâche, et le lot de chaque tâche ;
--  - champs « jury » sur les projets, décisions (pourquoi, base, effet) et situations ;
--  - documents à montrer au jury ;
--  - versions figées de la vue jury : lisibles par lien sans compte, jamais modifiables.
-- Idempotent : peut être relancé sans rien casser.
-- ==========================================================================

-- ---------- Lots de travail (WBS) ----------
create table if not exists public.lots (
  id             uuid primary key default gen_random_uuid(),
  code           text not null unique,          -- ex. « L1 »
  nom            text not null,
  responsable_id uuid references public.membres(id) on delete set null,
  description    text,
  livrables      text,                          -- un livrable par ligne
  ordre          int not null default 0,
  cree_le        timestamptz not null default now(),
  modifie_le     timestamptz not null default now()
);

-- Heures par personne et par lot (estimations, avec la base de calcul)
create table if not exists public.heures_lots (
  id               uuid primary key default gen_random_uuid(),
  lot_id           uuid not null references public.lots(id) on delete cascade,
  membre_id        uuid not null references public.membres(id) on delete cascade,
  heures_prevues   numeric(6,1),
  heures_realisees numeric(6,1),
  base             text,                        -- comment l'estimation a été faite
  cree_le          timestamptz not null default now(),
  modifie_le       timestamptz not null default now(),
  unique (lot_id, membre_id)
);

-- ---------- Tâches : plusieurs personnes et un lot ----------
alter table public.taches add column if not exists equipe uuid[] not null default '{}';
alter table public.taches add column if not exists lot_id uuid references public.lots(id) on delete set null;
create index if not exists taches_lot_idx on public.taches (lot_id);

-- ---------- Projets : ce que voit le jury ----------
alter table public.projets add column if not exists jury_visible  boolean not null default false;
alter table public.projets add column if not exists jury_besoin   text;
alter table public.projets add column if not exists jury_livrable text;
alter table public.projets add column if not exists jury_demo     text;   -- lien de démo montrable
alter table public.projets add column if not exists date_livree   date;   -- date réelle de livraison

-- ---------- Décisions : pivots argumentés ----------
alter table public.decisions add column if not exists pivot    boolean not null default false;
alter table public.decisions add column if not exists pourquoi text;
alter table public.decisions add column if not exists base     text;     -- sur quelle base (entretiens, concurrent...)
alter table public.decisions add column if not exists effet    text;
alter table public.decisions add column if not exists relu     boolean not null default true;   -- false : brouillon à relire

-- ---------- Situations apprenantes : ce qui n'a pas marché ----------
alter table public.situations add column if not exists echec      text;
alter table public.situations add column if not exists changement text;
alter table public.situations add column if not exists relu       boolean not null default true;  -- false : brouillon à relire

-- ---------- Documents montrés au jury ----------
alter table public.documents add column if not exists jury boolean not null default false;

-- ---------- Indicateurs : mandats signés, internes compris ----------
alter table public.indicateurs drop constraint if exists indicateurs_source_check;
alter table public.indicateurs add constraint indicateurs_source_check
  check (source in ('manuel','clients_contactes','rendez_vous','devis_envoyes','mandats_signes','mandats_tous','ca_facture','ca_encaisse','taches_faites'));

-- ---------- Déclencheurs et sécurité (membres, comme les autres tables) ----------
do $$
declare t text;
begin
  foreach t in array array['lots','heures_lots']
  loop
    execute format('drop trigger if exists %I on public.%I', t || '_modifie_le', t);
    execute format('create trigger %I before update on public.%I for each row execute function public.maj_modifie_le()', t || '_modifie_le', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('drop policy if exists %I on public.%I', 'membres_seulement', t);
    execute format(
      'create policy %I on public.%I for all to authenticated using (public.est_membre()) with check (public.est_membre())',
      'membres_seulement', t);
  end loop;
end;
$$;

-- ---------- Versions figées de la vue jury ----------
-- Une version = une photo complète de la page (texte, chiffres, images), datée.
-- Personne ne peut la modifier : seule la case « publiee » peut être décochée pour retirer le lien.
create table if not exists public.vues_jury (
  id        uuid primary key default gen_random_uuid(),
  version   int generated always as identity unique,
  fige_le   timestamptz not null default now(),
  fige_par  text default (auth.jwt() ->> 'email'),
  contenu   jsonb not null,
  publiee   boolean not null default true
);

alter table public.vues_jury enable row level security;
revoke all on public.vues_jury from anon, authenticated;
grant select on public.vues_jury to anon, authenticated;
grant insert (contenu) on public.vues_jury to authenticated;
grant update (publiee) on public.vues_jury to authenticated;

drop policy if exists jury_lecture_publique on public.vues_jury;
create policy jury_lecture_publique on public.vues_jury
  for select to anon using (publiee);

drop policy if exists jury_lecture_associes on public.vues_jury;
create policy jury_lecture_associes on public.vues_jury
  for select to authenticated using (publiee or public.est_associe());

drop policy if exists jury_figer on public.vues_jury;
create policy jury_figer on public.vues_jury
  for insert to authenticated with check (public.est_associe());

drop policy if exists jury_retirer on public.vues_jury;
create policy jury_retirer on public.vues_jury
  for update to authenticated using (public.est_associe()) with check (public.est_associe());
