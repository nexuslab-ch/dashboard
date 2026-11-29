-- ==========================================================================
-- NexusLab, dashboard interne : migration 022 (29.11.2026)
-- Refonte de la page Tâches (façon Todoist) : priorité, checklist et auteur
-- de chaque tâche. Les commentaires utilisent la table « commentaires »
-- existante (colonne tache_id).
-- Idempotent : peut être relancé sans rien casser.
-- ==========================================================================

alter table public.taches add column if not exists priorite smallint not null default 0
  check (priorite between 0 and 3);
alter table public.taches add column if not exists checklist jsonb not null default '[]'::jsonb;
alter table public.taches add column if not exists cree_par uuid references public.membres(id) on delete set null
  default public.mon_membre_id();

create index if not exists taches_responsable_echeance_idx on public.taches (responsable_id, echeance);
