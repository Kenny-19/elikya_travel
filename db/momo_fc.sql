-- =====================================================================
--  Elikya Gestion — MOBILE MONEY EN FRANCS CONGOLAIS (FC) en plus des dollars
--  À lancer APRÈS schema.sql, roles.sql et momo_soldes.sql (Supabase → SQL Editor → Run).
--  Relançable sans risque : n'efface rien.
--
--  Chez chaque opérateur, l'argent électronique en dollars et celui en francs sont deux
--  soldes séparés (le client choisit son « porte-monnaie » USD ou CDF sur son téléphone).
--  Donc : un compte par opérateur ET par monnaie (Airtel $, Airtel FC, Orange $…).
--    - les comptes existants deviennent les comptes en dollars (soldes inchangés) ;
--    - trois comptes en francs sont créés, solde 0 (à saisir dans « Mise en route ») ;
--    - chaque opération garde la monnaie de son compte (colonne devise_id, remplie par la base),
--      pour que les totaux du site puissent tout convertir en dollars au taux du jour.
--  Le déclencheur des soldes (db/momo_soldes.sql) ne change pas : il suit le compte.
--
--  ⚠ Publier d'abord l'app des agents 1.8.0 (elle sait choisir la monnaie) : les versions
--    plus anciennes verraient deux « Airtel Money » sans savoir lequel est en francs.
-- =====================================================================

do $$ begin
  if not exists (select 1 from devises where code = 'CDF') or not exists (select 1 from devises where code = 'USD') then
    raise exception 'Les devises USD et CDF doivent exister dans la table devises.';
  end if;
end $$;

-- 1. Comptes : une monnaie par compte -------------------------------------
alter table momo_comptes add column if not exists devise_id int references devises(id);
update momo_comptes set devise_id = (select id from devises where code = 'USD') where devise_id is null;
alter table momo_comptes alter column devise_id set not null;

alter table momo_comptes drop constraint if exists momo_comptes_operateur_key;   -- un seul compte par opérateur : fini
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'momo_comptes_operateur_devise_key') then
    alter table momo_comptes add constraint momo_comptes_operateur_devise_key unique (operateur, devise_id);
  end if;
end $$;

-- le compteur des id peut être en retard si des comptes ont été ajoutés avec un id fixé
select setval(pg_get_serial_sequence('momo_comptes', 'id'), (select coalesce(max(id), 1) from momo_comptes));

insert into momo_comptes (operateur, solde, devise_id)
select o, 0, (select id from devises where code = 'CDF')
  from unnest(array['airtel', 'orange', 'mpesa']) as o
on conflict (operateur, devise_id) do nothing;

-- 2. Opérations : la monnaie suit le compte ---------------------------------
alter table momo_transactions add column if not exists devise_id int references devises(id);
update momo_transactions t set devise_id = c.devise_id
  from momo_comptes c where c.id = t.compte_id and t.devise_id is null;

create or replace function public.momo_devise_du_compte()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.devise_id := (select devise_id from momo_comptes where id = new.compte_id);
  return new;
end $$;

drop trigger if exists momo_transactions_devise on momo_transactions;
create trigger momo_transactions_devise
  before insert or update of compte_id, devise_id on momo_transactions
  for each row execute function public.momo_devise_du_compte();

-- vérification : 6 comptes (3 opérateurs × USD / CDF)
select c.id, c.operateur, d.code as devise, c.solde
  from momo_comptes c join devises d on d.id = c.devise_id order by c.operateur, d.code desc;
