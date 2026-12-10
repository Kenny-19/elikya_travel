  -- =====================================================================
  --  Elikya Gestion — FACTURES (commandes fourniture, dossiers voyage, locations)
  --  À lancer APRÈS schema.sql, roles.sql, location.sql et voyage.sql. Relançable sans risque.
  --
  --  - Une facture par transaction (refaire « Facture » rouvre la même, même numéro).
  --  - Numéro donné PAR LA BASE au moment de l'enregistrement : EG001-06-2026
  --    (EG + compteur sur 3 chiffres + mois-année, le compteur repart à 1 chaque mois,
  --     une seule série pour tout Elikya Group, jamais deux fois le même numéro).
  --  - Les montants saisis sont HORS TAXE : la base calcule TVA (16 %) et total.
  --  - Le contenu (client, lignes, montants) est figé dans la facture : si la commande change
  --    ensuite, la facture déjà émise ne bouge pas.
  --  - Le mobile money n'a pas de facture.
  -- =====================================================================
  
  create table if not exists factures (
    id           uuid primary key default gen_random_uuid(),
    numero       text unique,                          -- rempli par la base (déclencheur)
    source_type  text not null check (source_type in ('commande','dossier','location')),
    source_id    uuid not null,
    client_id    uuid references clients(id),
    client_nom   text not null,
    appel_offre  text,                                 -- N° d'appel d'offre (facultatif)
    lignes       jsonb not null,                       -- [{quantite, description, unite, prix_unitaire, montant}]
    devise       text not null default 'USD' check (devise in ('USD','CDF')),
    sous_total   numeric(14,2) not null check (sous_total >= 0),
    taux_tva     numeric(5,2)  not null default 16,
    tva          numeric(14,2),                        -- calculée par la base
    total        numeric(14,2),                        -- calculé par la base
    agent_id     uuid references users(id),
    cree_le      timestamptz not null default now(),
    unique (source_type, source_id)
  );
  create index if not exists idx_factures_cree on factures(cree_le);
  
  -- compteur par mois (utilisé seulement par le déclencheur)
  create table if not exists facture_compteurs (
    mois    text primary key,          -- '06-2026'
    dernier int  not null default 0
  );
  alter table facture_compteurs enable row level security;   -- aucune politique : invisible aux applis
  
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
    new.tva   := round(new.sous_total * new.taux_tva / 100, 2);
    new.total := new.sous_total + new.tva;
    return new;
  end $$;
  
  drop trigger if exists factures_numero on factures;
  create trigger factures_numero before insert or update on factures
    for each row execute function public.facture_numero_tva();
  
  -- coordonnées imprimées sur les factures : cases créées VIDES ici (ce dépôt est public :
  -- jamais de numéro de compte, e-mail ou téléphone dans le code). On les remplit sur le site :
  -- entrée super admin → « Mise en route » → « Coordonnées sur les factures ».
  insert into parametres (cle, valeur) values
    ('ville',          'R.D. CONGO - HAUT KATANGA - LUBUMBASHI'),
    ('adresse',        ''),
    ('email',          ''),
    ('telephones',     ''),
    ('banque',         ''),
    ('compte_intitule',''),
    ('compte_numero',  '')
  on conflict (cle) do nothing;
  
  -- droits : tout le personnel lit ; on facture ce que son rôle permet de vendre ; la direction corrige / supprime
  create or replace function pg_temp._pol(t text, sel text, ins text, upd text, del text)
  returns void language plpgsql as $$
  declare p record;
  begin
    for p in select policyname from pg_policies where schemaname = 'public' and tablename = t loop
      execute format('drop policy %I on %I', p.policyname, t);
    end loop;
    execute format('alter table %I enable row level security', t);
    execute format('create policy lecture on %I for select to authenticated using (%s)', t, sel);
    execute format('create policy ajout on %I for insert to authenticated with check (%s)', t, ins);
    execute format('create policy modification on %I for update to authenticated using (%s) with check (%s)', t, upd, upd);
    execute format('create policy suppression on %I for delete to authenticated using (%s)', t, del);
  end $$;
  
  select pg_temp._pol('factures', 'is_staff()',
    $$has_perm(case source_type when 'commande' then 'fourniture' when 'dossier' then 'voyage' else 'location' end)$$,
    'is_dg()', 'is_dg()');
  
  -- vérification : doit renvoyer 1 ligne « factures_numero »
  select tgname from pg_trigger where tgname = 'factures_numero';
