-- =====================================================================
--  Elikya Gestion — FACTURES : TVA COMPRISE dans le prix (au choix)
--  À lancer APRÈS factures.sql. Relançable sans risque.
--
--  Par défaut, le prix saisi par l'agent CONTIENT déjà la TVA (16 %) :
--  la facture montre le prix hors taxe, la TVA, et un total égal au prix saisi.
--  L'agent peut aussi choisir « TVA en plus » (ancien calcul) ou « Sans TVA » (taux 0).
--
--  - tva_comprise = vrai : l'application envoie le TOTAL (prix saisi) et le sous-total
--    hors taxe ; la base garde le total et calcule TVA = total − sous-total (au centime près).
--  - tva_comprise = faux (anciennes factures, « TVA en plus », « Sans TVA ») : inchangé,
--    TVA = sous-total × taux, total = sous-total + TVA.
-- =====================================================================

alter table factures add column if not exists tva_comprise boolean not null default false;

create or replace function public.facture_numero_tva()
returns trigger language plpgsql security definer set search_path = public as $$
declare m text; n int;
begin
  if tg_op = 'INSERT' then
    m := to_char(now() at time zone 'Africa/Lubumbashi', 'MM-YYYY');
    insert into facture_compteurs (mois, dernier) values (m, 1)
      on conflict (mois) do update set dernier = facture_compteurs.dernier + 1
      returning dernier into n;
    new.numero := 'EG' || lpad(n::text, 3, '0') || '-' || m;
    new.cree_le := now();
  else
    new.numero := old.numero;    -- le numéro ne change jamais
  end if;
  if new.tva_comprise and new.total is not null and new.total >= new.sous_total then
    new.tva := new.total - new.sous_total;          -- le total = le prix saisi, TVA comprise
  else
    new.tva_comprise := false;
    new.tva   := round(new.sous_total * new.taux_tva / 100, 2);
    new.total := new.sous_total + new.tva;
  end if;
  return new;
end $$;

-- vérification : doit afficher tva_comprise
select column_name, data_type, column_default
  from information_schema.columns
 where table_name = 'factures' and column_name = 'tva_comprise';
