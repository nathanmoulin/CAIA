-- Caia · à coller une seule fois dans Supabase (SQL Editor > New query > Run),
-- si vous avez déjà installé la base avant l'ajout des conversations.
-- ————————————————————————————————————————————————————————————————
-- Conversations avec Caia (toutes, même sans numéro laissé)
-- Elles servent à améliorer Caia et à voir ce que les commerçants demandent.
-- Le site ne peut que les enregistrer, via la fonction ci-dessous ; seule l'équipe peut les lire.
create table if not exists public.conversations (
  id uuid primary key,
  secret text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  metier text, ville text, commerce text,
  premiere_question text,
  messages jsonb not null default '[]',
  nb_questions integer not null default 0,
  a_laisse_numero boolean not null default false,
  avis text not null default '',   -- 'bonne' ou 'a_ameliorer', choisi par l'équipe
  notes text not null default ''
);
alter table public.conversations enable row level security;

drop policy if exists "équipe : lecture conversations" on public.conversations;
create policy "équipe : lecture conversations" on public.conversations for select to authenticated
  using (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')));
drop policy if exists "équipe : avis conversations" on public.conversations;
create policy "équipe : avis conversations" on public.conversations for update to authenticated
  using (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')))
  with check (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')));
drop policy if exists "équipe : suppression conversations" on public.conversations;
create policy "équipe : suppression conversations" on public.conversations for delete to authenticated
  using (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')));
grant select, update, delete on public.conversations to authenticated;

-- Le site enregistre ou met à jour SA conversation, grâce à un code secret connu de lui seul.
create or replace function public.save_conversation(p_id uuid, p_secret text, p_messages jsonb, p_metier text, p_ville text, p_commerce text, p_lead boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_id is null or p_secret is null or length(p_secret) < 20 or length(p_secret) > 100
     or jsonb_typeof(p_messages) <> 'array' or jsonb_array_length(p_messages) > 120 or octet_length(p_messages::text) > 80000 then
    raise exception 'conversation invalide';
  end if;
  insert into public.conversations as c (id, secret, messages, metier, ville, commerce, premiere_question, nb_questions, a_laisse_numero)
  values (p_id, p_secret, p_messages, left(p_metier, 60), left(p_ville, 60), left(p_commerce, 80),
          left(p_messages -> 0 ->> 't', 300),
          (select count(*) from jsonb_array_elements(p_messages) m where m ->> 'r' = 'me'),
          coalesce(p_lead, false))
  on conflict (id) do update set
    messages = excluded.messages,
    metier = coalesce(nullif(excluded.metier, ''), c.metier),
    ville = coalesce(nullif(excluded.ville, ''), c.ville),
    commerce = coalesce(nullif(excluded.commerce, ''), c.commerce),
    nb_questions = excluded.nb_questions,
    a_laisse_numero = c.a_laisse_numero or excluded.a_laisse_numero,
    updated_at = now()
  where c.secret = p_secret;
end $$;
revoke all on function public.save_conversation(uuid, text, jsonb, text, text, text, boolean) from public;
grant execute on function public.save_conversation(uuid, text, jsonb, text, text, text, boolean) to anon, authenticated;
