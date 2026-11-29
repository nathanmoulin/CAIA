-- Caia · base de données des demandes
-- À coller dans Supabase : SQL Editor > New query > Run.
-- Remplacez TON-EMAIL@exemple.fr (en bas) par l'e-mail de chaque membre de l'équipe.

create table if not exists public.demandes (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  statut text not null default 'nouveau',
  notes text not null default '',
  soucis text, probleme text, type_commerce text, deja_en_place text, delai text,
  prenom text, nom text, commerce text, ville text, telephone text, email text, creneau text,
  pistes text, estimation_mois integer, appels integer, panier integer, plateformes integer, clients integer,
  detail jsonb,
  source text,          -- d'où vient le commerçant (vide = diagnostic du site)
  rappel_le timestamptz, -- date et heure de rappel programmées
  supprime_le timestamptz -- rempli quand la fiche est dans la corbeille
);

-- Liste des personnes autorisées à voir les demandes
create table if not exists public.equipe (email text primary key);

-- Already created the table before? This adds the new column without touching your data.
alter table public.demandes add column if not exists detail jsonb;
alter table public.demandes add column if not exists source text;
alter table public.demandes add column if not exists rappel_le timestamptz;
alter table public.demandes add column if not exists supprime_le timestamptz;

alter table public.demandes enable row level security;
alter table public.equipe enable row level security;

-- Le formulaire public peut seulement AJOUTER une demande (jamais lire, modifier ni supprimer)
drop policy if exists "formulaire public : ajout" on public.demandes;
create policy "formulaire public : ajout" on public.demandes for insert to anon
  with check (statut = 'nouveau' and notes = '' and rappel_le is null and supprime_le is null and char_length(coalesce(probleme, '')) <= 1000 and char_length(coalesce(telephone, '')) <= 30);

-- Seuls les membres de l'équipe connectés peuvent lire et modifier
drop policy if exists "équipe : lecture" on public.demandes;
create policy "équipe : lecture" on public.demandes for select to authenticated
  using (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')));
drop policy if exists "équipe : modification" on public.demandes;
create policy "équipe : modification" on public.demandes for update to authenticated
  using (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')))
  with check (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')));
-- L'équipe peut aussi ajouter un commerçant à la main et vider la corbeille
drop policy if exists "équipe : ajout" on public.demandes;
create policy "équipe : ajout" on public.demandes for insert to authenticated
  with check (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')));
drop policy if exists "équipe : suppression" on public.demandes;
create policy "équipe : suppression" on public.demandes for delete to authenticated
  using (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')));
drop policy if exists "équipe : se voir" on public.equipe;
create policy "équipe : se voir" on public.equipe for select to authenticated
  using (lower(email) = lower(auth.jwt() ->> 'email'));

grant insert on public.demandes to anon;
grant select, insert, update, delete on public.demandes to authenticated;
grant select on public.equipe to authenticated;

-- Membres de l'équipe (une ligne par personne)
insert into public.equipe (email) values ('TON-EMAIL@exemple.fr') on conflict do nothing;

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
