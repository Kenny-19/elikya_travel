-- =====================================================================
--  Elikya Gestion — NUMÉROS des dossiers, commandes et locations donnés PAR LA BASE
--  À lancer APRÈS schema.sql, roles.sql et location.sql (Supabase → SQL Editor → Run).
--  Relançable sans risque : n'efface rien, ne renumérote pas l'existant.
--
--  Avant : chaque poste fabriquait le numéro avec les derniers chiffres de l'heure
--  (ELK-12345, CMD-123456…). Il n'y avait que 100 000 numéros possibles pour les dossiers :
--  deux saisies finissaient par tomber sur le même, et la base refusait la seconde.
--
--  Maintenant : la base donne le numéro au moment de l'enregistrement, à la suite, par année :
--     dossiers voyage   ELK-2026-0001, ELK-2026-0002…
--     commandes         CMD-2026-0001…
--     locations         LOC-2026-0001…
--  Le compteur repart à 1 chaque 1er janvier (heure de Lubumbashi). Jamais deux fois le même.
--  L'app et le site envoient encore un numéro « provisoire » (utile hors ligne) : la base le
--  remplace toujours. Les anciennes versions de l'app en profitent donc aussi, sans mise à jour.
--  Le numéro ne change plus jamais ensuite (une modification ne peut pas le toucher).
--  Un numéro peut être « sauté » (saisie refusée, renvoi après coupure) : sans conséquence,
--  ce ne sont pas des factures (elles ont leur propre série, db/factures.sql).
-- =====================================================================

create table if not exists numero_compteurs (
  serie   text not null,            -- 'ELK', 'CMD', 'LOC'
  annee   int  not null,
  dernier int  not null default 0,
  primary key (serie, annee)
);
alter table numero_compteurs enable row level security;   -- aucune politique : invisible aux applis

create or replace function public.numero_suivant(p_serie text) returns text
language plpgsql security definer set search_path = public as $$
declare a int := extract(year from now() at time zone 'Africa/Lubumbashi'); n int;
begin
  insert into numero_compteurs (serie, annee, dernier) values (p_serie, a, 1)
    on conflict (serie, annee) do update set dernier = numero_compteurs.dernier + 1
    returning dernier into n;
  return p_serie || '-' || a || '-' || lpad(n::text, 4, '0');
end $$;
revoke execute on function public.numero_suivant(text) from public, anon, authenticated;

-- déclencheur commun : la série est passée en argument (tg_argv[0])
create or replace function public.ref_par_la_base() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.ref := public.numero_suivant(tg_argv[0]);
  else
    new.ref := old.ref;      -- le numéro ne change jamais (renvoi après coupure compris)
  end if;
  return new;
end $$;

drop trigger if exists dossiers_ref on dossiers;
create trigger dossiers_ref before insert or update on dossiers
  for each row execute function public.ref_par_la_base('ELK');

drop trigger if exists commandes_ref on commandes;
create trigger commandes_ref before insert or update on commandes
  for each row execute function public.ref_par_la_base('CMD');

drop trigger if exists locations_ref on locations;
create trigger locations_ref before insert or update on locations
  for each row execute function public.ref_par_la_base('LOC');

-- vérification : doit renvoyer 3 lignes
select tgname from pg_trigger where tgname in ('dossiers_ref','commandes_ref','locations_ref');
