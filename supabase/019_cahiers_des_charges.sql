-- ==========================================================================
-- NexusLab, dashboard interne : entretiens et cahier des charges
-- Un cahier des charges est rattaché à une fiche client. Il garde les
-- questions préparées, les réponses notées pendant l'entretien, les notes
-- libres et le document final, modifiable.
-- Idempotent : peut être relancé sans casser ni dupliquer quoi que ce soit.
-- ==========================================================================

create table if not exists public.cahiers_charges (
  id              uuid primary key default gen_random_uuid(),
  client_id       uuid not null references public.clients(id) on delete cascade,
  membre_id       uuid references public.membres(id) on delete set null,
  titre           text not null default 'Cahier des charges',
  type_projet     text not null default 'autre',
  objectif        text,                                  -- noté avant l'entretien (facultatif)
  etape           text not null default 'preparation',
  date_entretien  date,
  questions       jsonb not null default '[]'::jsonb,    -- questions, réponses et points à clarifier
  notes           text,                                  -- notes libres de l'entretien
  document        jsonb,                                 -- sections du cahier des charges
  cree_le         timestamptz not null default now(),
  modifie_le      timestamptz not null default now()
);

alter table public.cahiers_charges drop constraint if exists cahiers_charges_type_check;
alter table public.cahiers_charges add constraint cahiers_charges_type_check check (type_projet in ('site','outil','erp','autre'));
alter table public.cahiers_charges drop constraint if exists cahiers_charges_etape_check;
alter table public.cahiers_charges add constraint cahiers_charges_etape_check check (etape in ('preparation','entretien','redaction','termine'));

create index if not exists cahiers_charges_client_idx on public.cahiers_charges (client_id, modifie_le desc);

drop trigger if exists cahiers_charges_modifie_le on public.cahiers_charges;
create trigger cahiers_charges_modifie_le before update on public.cahiers_charges
  for each row execute function public.maj_modifie_le();

alter table public.cahiers_charges enable row level security;
revoke all on public.cahiers_charges from anon;
grant select, insert, update, delete on public.cahiers_charges to authenticated;
drop policy if exists membres_seulement on public.cahiers_charges;
create policy membres_seulement on public.cahiers_charges for all to authenticated
  using (public.est_membre()) with check (public.est_membre());
