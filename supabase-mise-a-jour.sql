-- Caia · mise à jour de sécurité + conversations
-- À coller en une fois dans Supabase (SQL Editor > New query > Run). Sans risque si vous le relancez.
-- Remplace supabase-conversations.sql : inutile de lancer les deux.

-- 1. Supprime l'adresse d'exemple de la liste de l'équipe, si elle y est restée.
delete from public.equipe where email ilike 'ton-email%';

-- 2. Demandes : le site public peut seulement AJOUTER une demande, et seulement certaines colonnes.
revoke all on public.demandes from anon;
grant insert (soucis, probleme, type_commerce, deja_en_place, delai, prenom, nom, commerce, ville, telephone, email, creneau,
  pistes, estimation_mois, appels, panier, plateformes, clients, detail) on public.demandes to anon;

-- Contrôle de chaque demande venant du site public : tailles, numéro, date forcée à maintenant.
create or replace function public.demandes_controle() returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user = 'anon' then
    new.id := gen_random_uuid(); new.created_at := now(); new.statut := 'nouveau'; new.notes := '';
    new.rappel_le := null; new.supprime_le := null; new.source := null;
    if char_length(coalesce(new.soucis, '')) > 300 or char_length(coalesce(new.probleme, '')) > 1000
       or char_length(coalesce(new.type_commerce, '')) > 60 or char_length(coalesce(new.deja_en_place, '')) > 500
       or char_length(coalesce(new.delai, '')) > 60 or char_length(coalesce(new.prenom, '')) > 60 or char_length(coalesce(new.nom, '')) > 60
       or char_length(coalesce(new.commerce, '')) > 80 or char_length(coalesce(new.ville, '')) > 60 or char_length(coalesce(new.email, '')) > 120
       or char_length(coalesce(new.creneau, '')) > 30 or char_length(coalesce(new.pistes, '')) > 100
       or coalesce(new.estimation_mois, 0) not between 0 and 100000 or coalesce(new.appels, 0) not between 0 and 1000
       or coalesce(new.panier, 0) not between 0 and 10000 or coalesce(new.plateformes, 0) not between 0 and 100000
       or coalesce(new.clients, 0) not between 0 and 1000000 or octet_length(coalesce(new.detail::text, '')) > 40000
       or new.telephone is null or new.telephone !~ '^(0[1-9]( [0-9]{2}){4}|\+[0-9]{9,15})$' then
      raise exception 'demande invalide';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists demandes_controle on public.demandes;
create trigger demandes_controle before insert on public.demandes for each row execute function public.demandes_controle();

-- 3. Conversations avec Caia (toutes, même sans numéro laissé). Seule l'équipe peut les lire.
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
  avis text not null default '',
  notes text not null default ''
);
alter table public.conversations enable row level security;
revoke all on public.conversations from anon;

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

-- Le site enregistre SA conversation grâce à un code secret (stocké seulement sous forme d'empreinte).
-- Les conversations sans coordonnées de plus de 12 mois sont effacées au passage, comme promis dans les mentions légales.
create or replace function public.save_conversation(p_id uuid, p_secret text, p_messages jsonb, p_metier text, p_ville text, p_commerce text, p_lead boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare h text;
begin
  if p_id is null or p_secret is null or length(p_secret) < 20 or length(p_secret) > 100
     or jsonb_typeof(p_messages) <> 'array' or jsonb_array_length(p_messages) > 120 or octet_length(p_messages::text) > 80000
     or exists (select 1 from jsonb_array_elements(p_messages) m
                where jsonb_typeof(m) <> 'object' or jsonb_typeof(m -> 't') <> 'string' or coalesce(m ->> 'r', '') not in ('me', 'bot')) then
    raise exception 'conversation invalide';
  end if;
  h := md5('caia:' || p_secret) || md5(p_secret || ':caia');
  insert into public.conversations as c (id, secret, messages, metier, ville, commerce, premiere_question, nb_questions, a_laisse_numero)
  values (p_id, h, p_messages, left(p_metier, 60), left(p_ville, 60), left(p_commerce, 80),
          left(p_messages -> 0 ->> 't', 300),
          (select count(*) from jsonb_array_elements(p_messages) m where m ->> 'r' = 'me'),
          coalesce(p_lead, false))
  on conflict (id) do update set
    messages = excluded.messages,
    metier = coalesce(nullif(excluded.metier, ''), c.metier),
    ville = coalesce(nullif(excluded.ville, ''), c.ville),
    commerce = coalesce(nullif(excluded.commerce, ''), c.commerce),
    premiere_question = coalesce(c.premiere_question, excluded.premiere_question),
    nb_questions = excluded.nb_questions,
    a_laisse_numero = c.a_laisse_numero or excluded.a_laisse_numero,
    updated_at = now()
  where c.secret = h;
  delete from public.conversations where not a_laisse_numero and updated_at < now() - interval '12 months';
end $$;
revoke all on function public.save_conversation(uuid, text, jsonb, text, text, text, boolean) from public;
grant execute on function public.save_conversation(uuid, text, jsonb, text, text, text, boolean) to anon, authenticated;

-- 4. Amélioration continue : rapports d'analyse et leçons validées par l'équipe.
create table if not exists public.rapports (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  periode text not null default '',
  stats jsonb not null default '{}',
  contenu jsonb not null default '{}'
);
alter table public.rapports enable row level security;
revoke all on public.rapports from anon;
drop policy if exists "équipe : rapports" on public.rapports;
create policy "équipe : rapports" on public.rapports for all to authenticated
  using (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')))
  with check (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')));
grant select, insert, delete on public.rapports to authenticated;

-- Leçons : règles courtes ajoutées aux consignes de Caia, seulement quand l'équipe les active.
create table if not exists public.lecons (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  texte text not null check (char_length(texte) between 5 and 300),
  pourquoi text not null default '',
  active boolean not null default true
);
alter table public.lecons enable row level security;
revoke all on public.lecons from anon;
grant select (texte, active) on public.lecons to anon;
drop policy if exists "public : leçons actives" on public.lecons;
create policy "public : leçons actives" on public.lecons for select to anon using (active);
drop policy if exists "équipe : leçons" on public.lecons;
create policy "équipe : leçons" on public.lecons for all to authenticated
  using (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')))
  with check (exists (select 1 from public.equipe e where lower(e.email) = lower(auth.jwt() ->> 'email')));
grant select, insert, update, delete on public.lecons to authenticated;
