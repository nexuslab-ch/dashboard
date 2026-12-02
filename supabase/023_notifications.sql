-- 023 : notifications (mentions @Prénom, tâche confiée, tâche à valider). 02.12.2026
-- Chaque membre ne voit que ses propres notifications. Tout membre peut en créer une pour un autre membre.
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  membre_id uuid not null references public.membres(id) on delete cascade,
  auteur_id uuid references public.membres(id) on delete set null default public.mon_membre_id(),
  type text not null default 'mention' check (type in ('mention', 'assignation', 'validation', 'autre')),
  titre text not null,
  texte text,
  objet text,
  objet_id uuid,
  lien text,
  lu boolean not null default false,
  cree_le timestamptz not null default now()
);
create index if not exists notifications_membre_idx on public.notifications (membre_id, lu, cree_le desc);
alter table public.notifications enable row level security;

drop policy if exists "notifications : lire les siennes" on public.notifications;
create policy "notifications : lire les siennes" on public.notifications
  for select using (public.est_membre() and membre_id = public.mon_membre_id());
drop policy if exists "notifications : créer" on public.notifications;
create policy "notifications : créer" on public.notifications
  for insert with check (public.est_membre() and auteur_id = public.mon_membre_id());
drop policy if exists "notifications : marquer lue" on public.notifications;
create policy "notifications : marquer lue" on public.notifications
  for update using (membre_id = public.mon_membre_id()) with check (membre_id = public.mon_membre_id());
drop policy if exists "notifications : supprimer les siennes" on public.notifications;
create policy "notifications : supprimer les siennes" on public.notifications
  for delete using (membre_id = public.mon_membre_id());

-- Temps réel : la cloche se met à jour sans recharger la page
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'notifications') then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;
