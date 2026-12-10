-- =====================================================================
--  Elikya Gestion — VIDER LES DONNÉES DE TEST avant la mise en production
--  Supabase → SQL Editor → coller tout le fichier → Run.
--
--  ⚠ IRRÉVERSIBLE : toutes les opérations saisies jusqu'ici sont effacées
--    (dossiers, paiements, caisses, mobile money, commandes, locations, clients,
--     produits, véhicules). À lancer UNE fois, juste avant de démarrer pour de vrai.
--
--  CONSERVÉ : les rôles, les devises (et le taux), les 3 comptes opérateurs (solde remis à 0,
--  à saisir dans « Mise en route »), les paramètres de la société, et toutes les fiches
--  employés reliées à un compte de connexion (les vôtres et celles des agents déjà créés).
--  SUPPRIMÉ en plus : les fiches employés de démonstration sans compte de connexion.
--
--  Les postes des agents et le site videront aussi leur copie locale tout seuls
--  (paramètre « donnees_version » ci-dessous) : pas de vieilles données hors ligne,
--  et aucune saisie de test en attente ne sera renvoyée.
-- =====================================================================
begin;

-- factures de test (si db/factures.sql est installé) : supprimées, et la numérotation repart à EG001
do $$ begin
  if to_regclass('public.factures') is not null then
    delete from factures;
    delete from facture_compteurs;
  end if;
end $$;

delete from mouvements_caisse;
delete from paiements;
delete from caisse_sessions;
delete from momo_transactions;      -- (le déclencheur ajuste les soldes : remis à 0 juste après)
delete from commande_lignes;
delete from commandes;
delete from locations;
delete from dossiers;
delete from clients;
delete from produits;               -- le vrai catalogue se saisit dans « Mise en route »
delete from vehicules;              -- les vrais véhicules aussi
delete from audit_log;

update momo_comptes set solde = 0;  -- vrais soldes à saisir dans « Mise en route »

-- fiches employés de démonstration jamais reliées à un compte de connexion
delete from users where auth_id is null;

-- signal « nouveau départ » : l'app et le site vident leur copie locale à la prochaine connexion
insert into parametres (cle, valeur, maj_le) values ('donnees_version', to_char(now(), 'YYYYMMDDHH24MISS'), now())
on conflict (cle) do update set valeur = excluded.valeur, maj_le = now();

commit;

-- résultat : tout doit être à 0 sauf les lignes « gardé »
select 'dossiers' as table_, count(*) from dossiers
union all select 'paiements', count(*) from paiements
union all select 'caisse_sessions', count(*) from caisse_sessions
union all select 'mouvements_caisse', count(*) from mouvements_caisse
union all select 'momo_transactions', count(*) from momo_transactions
union all select 'commandes', count(*) from commandes
union all select 'locations', count(*) from locations
union all select 'clients', count(*) from clients
union all select 'produits', count(*) from produits
union all select 'vehicules', count(*) from vehicules
union all select 'gardé : employés avec compte', count(*) from users
union all select 'gardé : rôles', count(*) from roles
union all select 'gardé : comptes opérateurs (solde 0)', count(*) from momo_comptes;
