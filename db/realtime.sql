-- =====================================================================
--  Elikya Gestion — TEMPS RÉEL (Supabase Realtime) — FACULTATIF, à lancer quand on le décide
--  À lancer APRÈS les autres scripts (Supabase → SQL Editor → Run). Relançable sans risque.
--
--  La base PRÉVIENT l'app des agents et le site dès qu'une donnée change (au lieu que chaque
--  écran redemande tout toutes les 30 s) : une saisie apparaît partout en ~1 seconde, et la charge
--  suit l'activité réelle, pas le nombre d'écrans ouverts. Une relecture de secours a lieu toutes
--  les 3 minutes si la connexion temps réel tombe.
--  Chaque utilisateur ne reçoit que ce que ses droits (RLS) lui permettent de lire.
-- =====================================================================
do $$
declare t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  foreach t in array array[
    'dossiers','paiements','caisse_sessions','mouvements_caisse','momo_transactions','momo_comptes',
    'commandes','commande_lignes','produits','clients','locations','vehicules','factures',
    'devises','parametres'
  ] loop
    if to_regclass('public.' || t) is not null
       and not exists (select 1 from pg_publication_tables
                       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- INTERRUPTEUR : tant que ce paramètre n'existe pas, l'app et le site relisent toutes les 30 s (comme avant).
-- Lancer ce script l'allume : ils passent au temps réel tout seuls, sans nouvelle version à publier.
-- (Pour revenir en arrière : update parametres set valeur = 'non' where cle = 'temps_reel';)
insert into parametres (cle, valeur) values ('temps_reel', 'oui')
on conflict (cle) do update set valeur = 'oui', maj_le = now();

-- vérification : la liste des tables suivies en temps réel
select tablename from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' order by 1;
