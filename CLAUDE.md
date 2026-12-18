# Elikya Gestion — guide projet (Claude Code)

Application interne de **suivi d'activité** pour **Elikya Group** (Lubumbashi, RDC) :
agence de voyage + fourniture de biens + mobile money. Multi-modules, base partagée en ligne.

> **Nature de l'app : SUIVI, pas de manipulation d'argent.** On enregistre et on consulte
> des transactions (ventes, commandes, mobile money, caisse) pour le reporting. L'app ne
> traite aucun paiement réel — c'est un **journal**. Donc : pas de logique financière atomique,
> pas de backend lourd.

## Pile technique
- **Site propriétaire** (`web/`) : HTML/CSS/JS vanilla, aucun build.
- **App agents** (`agents/`) : **Flutter** Windows desktop, base locale **SQLite (drift)**.
- **Données** : **Supabase** (PostgreSQL + Auth + RLS). Les deux applis parlent **directement** à Supabase.
- **Pas de serveur** intermédiaire (ni FastAPI).
- UI en **français**, **charte Elikya Group** (`Elikya-Group-Dossier/03_brief`) : marine `#0B1F3A` dominant, marine `#16325C`, orange `#F2882A` en accent seulement (boutons d'action, repère actif, petits libellés — ≤ 10 %), fond `#EEF2F7`, texte `#5B6B82`, police **Plus Jakarta Sans** (pas de serif), logo officiel (`web/assets/brand`, `agents/assets/brand`, ne pas recolorer ni déformer). Tokens : `web/assets/styles.css` et `agents/lib/ui/theme.dart` (mêmes valeurs). Bouton orange → texte marine (contraste).

## Architecture (détails dans `docs/architecture.md`)
- **Propriétaire** → **site web JS** (`web/`), **réservé à la direction** : vue globale.
- **Agents** → **app bureau Flutter** (`agents/`) : saisie quotidienne, modules selon le rôle.
- **Une base en ligne Supabase = prioritaire.** L'app agents garde une **base locale SQLite**
  utilisée **seulement si Supabase est inaccessible** ; les saisies hors ligne sont mises en file
  et synchronisées au retour du réseau. La base en ligne reste la source de vérité.
```
Site propriétaire (web/, JS) ──────┐
                                   ├─HTTPS─► Supabase (PostgreSQL, Auth, RLS par rôle)
App agents (agents/, Flutter) ─────┘   ▲
   └─ SQLite drift (secours) ── synchro ┘
```
- **Rôles** : `db/roles.sql`. Droits = `roles.permissions` (`{"all":true}` = direction, sinon
  `voyage`/`caisse`/`momo`/`fourniture`/`clients`). La RLS les applique via `has_perm()`.
  Les applis lisent le profil par `rpc('mon_profil')`.

## Structure du dépôt
```
db/roles.sql            # rôles : RLS par permission + mon_profil (à lancer après schema.sql)
db/superadmin.sql       # super admin : rôle + RLS users/roles réservée (cf. docs/super-admin.md)
db/location.sql         # location de véhicules : tables vehicules + locations, anti-chevauchement, droit « location »
db/momo_soldes.sql      # mobile money : le solde des opérateurs suit les opérations réussies (déclencheur)
db/momo_fc.sql          # mobile money en FRANCS : un compte par opérateur ET par monnaie (momo_comptes.devise_id), l'opération prend la monnaie de son compte (déclencheur)
db/stock_auto.sql       # fourniture : le stock baisse tout seul quand une commande passe « livrée » (déclencheur)
db/factures.sql         # FACTURES : table + numéro EG001-MM-AAAA donné par la base (déclencheur), TVA 16 % calculée, coordonnées dans parametres
db/factures_tva.sql     # FACTURES : TVA COMPRISE dans le prix par défaut (colonne tva_comprise : la base garde le total envoyé, TVA = total − sous-total)
db/numeros.sql          # NUMÉROS dossiers / commandes / locations donnés par la base (ELK-2026-0001, CMD-…, LOC-…, compteur par année) ; les applis envoient un numéro provisoire (refProvisoire) que la base remplace toujours
db/realtime.sql         # TEMPS RÉEL (facultatif, interrupteur temps_reel) : tables ajoutées à la publication supabase_realtime (la base prévient les applis)
db/nettoyage_prod.sql   # MISE EN PROD : vide les données de test + signal « nouveau départ » (parametres.donnees_version) — cf. docs/mise-en-production.md
db/voyage.sql           # voyage complété : dates, détails par service, étapes visa, encaissements (paiements)
supabase/functions/admin-comptes/ # Edge Function : création / gestion des comptes (super admin seul)
scripts/build-site.js   # prépare dist/site pour l'hébergeur (vérifie la clé anon, CSP) — cf. docs/mise-en-ligne.md
scripts/publier-agents.js  # MISE À JOUR À DISTANCE : construit + publie la version (GitHub Releases, manifeste agents.json)
scripts/build-installer.js # installeur Windows de l'app agents (NSIS) → dist/Elikya-Agents-Setup-<version>.exe
scripts/make-icon.js    # assemble l'icône de l'app agents depuis le logo officiel (agents/assets/brand)
agents/installer/       # script NSIS de l'installeur
agents/                 # app agents Flutter (voir agents/README.md)
db/schema.sql           # 15 tables + contraintes + index + RLS + jeu de test
web/index.html          # shell de l'app (login + sidebar + zone module)
web/config.example.js   # à copier en web/config.js et compléter (clé anon)
web/assets/styles.css   # design system (tokens, composants)
web/js/core.js          # registre des modules + helpers (money, pill, toast)
web/js/supabaseClient.js# init du client Supabase
web/js/data.js          # Elikya.data : en ligne prioritaire + IndexedDB secours + synchro
web/js/stats.js         # calculs tableau de bord / rapports (fonctions pures, testées : node --test web/tests/stats.test.js)
web/js/charts.js        # graphique SVG colonnes empilées (légende, info-bulle, tableau des valeurs)
web/vendor/supabase.js  # copie locale de supabase-js (hors ligne)
web/js/app.js           # boot : auth, sidebar, routage des modules
web/js/modules/*.js     # un fichier par module : aujourdhui (accueil = vue globale du jour), dashboard, rapports, voyage, location, caisse, momo, fourniture, clients, admin
docs/                   # architecture.md, roadmap.md, mise-en-production.md, Guide-agents-Elikya.pdf (source guide-agents.html)
```

## Comment lancer (dev)
1. Appliquer dans Supabase (SQL Editor → Run), dans l'ordre : `db/schema.sql`, `db/roles.sql`, `db/location.sql`, `db/voyage.sql`, `db/momo_soldes.sql`, `db/momo_fc.sql`, `db/stock_auto.sql`, `db/factures.sql`, `db/factures_tva.sql`, `db/numeros.sql`, puis `db/superadmin.sql` (et plus tard, si on le décide, `db/realtime.sql`).
2. Créer un utilisateur : Supabase → Authentication → Users → Add user (Auto Confirm), avec le
   **même e-mail** qu'une fiche `users` (ex. `dg@elikyagroup.cd` pour le site), puis relancer `db/roles.sql`.
3. `cp web/config.example.js web/config.js` puis coller la **clé anon** (Settings → API).
4. Ouvrir `web/index.html` dans Chrome, se connecter.
   (Pour les ES modules on reste en scripts classiques → marche en `file://`, sans serveur.)

## Modèle de module (convention à suivre pour en ajouter un)
Chaque module s'auto-enregistre via `Elikya.registerModule(...)` :
```js
Elikya.registerModule({
  id: 'fourniture',          // identifiant unique (= hash de route)
  label: 'Fourniture',       // libellé sidebar
  group: 'Activités',        // 'Pilotage' | 'Activités' | 'Référentiel' | 'Système'
  async render(root){        // root = élément DOM à remplir
    const store = Elikya.data; // en ligne prioritaire, secours local
    // 1) afficher un squelette  2) charger via store.select('table', {...})
    // 3) rendre tableau/cartes avec Elikya.h (money, pill, toast)
  }
});
```
`web/js/modules/voyage.js` est l'exemple de référence (KPIs, liste, création) ; `fourniture.js` montre un
formulaire à lignes multiples, `dashboard.js` / `rapports.js` les calculs (`stats.js`) et graphiques (`charts.js`).

### Correspondance modules ↔ tables
| Module       | Tables principales |
|--------------|--------------------|
| Voyage       | `dossiers` (+ dates, détails, étape visa), `paiements` (encaissements), `clients`, `devises` — règles : `web/js/stats.js` (voy*) = `agents/lib/data/voyage_logic.dart` |
| Fourniture   | `produits`, `commandes`, `commande_lignes` — stock ajusté à la livraison par déclencheur (`db/stock_auto.sql`) |
| Mobile Money | `momo_comptes`, `momo_transactions` — solde ajusté par déclencheur (`db/momo_soldes.sql`) : dépôt/transfert −, retrait + ; même règle : `effetMomo` (app). **Deux monnaies** (`db/momo_fc.sql`) : un compte par opérateur et par monnaie ; montants dans la monnaie du compte, jamais de $ + FC additionnés (`totalParMonnaie` / `parMonnaie`), convertis en $ seulement dans `stats.js` (`toUsd`) |
| Caisse       | `caisse_sessions`, `mouvements_caisse`, `paiements` |
| Location     | `vehicules`, `locations` (+ `clients`) — règles : `web/js/stats.js` (loc*) = `agents/lib/data/location_logic.dart` |
| Clients      | `clients` |
| Rapports     | vues d'agrégation (à créer) |

## Conventions
- **Vanilla JS**, pas de framework, pas d'étape de build (doit tourner en `file://`).
- Textes et libellés **en français**. Montants : `Elikya.h.money(n, codeDevise)`.
- Statuts → pastilles via `Elikya.h.pill(label, kind)` (`ok|warn|crit|info|neutral`).
- Couleurs et espacements : **uniquement** via les tokens de `styles.css` (clair + sombre).
- **Suivi only** : ne pas introduire de logique de paiement/compensation d'argent.
- **Site = vue globale, sur téléphone ET ordinateur** : page d’accueil « Aujourd’hui » (`aujourdhui.js`). Sous 820 px la barre
  latérale devient un menu qui glisse (`.mtop` + `body.menu-ouvert`) ; aucun écran ne doit déborder en largeur. Liens internes : `<a href="#module">`.
- **Tout est dynamique** : chiffres calculés par la base (déclencheurs) ; écran ouvert relu toutes les 30 s PAR DÉFAUT.
  **Temps réel FACULTATIF** (interrupteur `parametres.temps_reel = oui`, posé par `db/realtime.sql`, lu au démarrage) : la base PRÉVIENT des changements
  (Supabase Realtime, `db/realtime.sql`, canal `elikya-changements`) et l’écran ouvert se relit ~0,7 s après, sans sablier ;
  relecture de secours toutes les 3 min — app : `Remote.changements()` écouté par `shell.dart` → `Rafraichir.tick` ;
  pages : mixin `AutoRafraichi` (`navigation.dart`, `_load(silencieux: true)`, rien si une fenêtre est ouverte) ;
  site : `ecouterTempsReel()` + `relirePage()` dans `app.js` (`root.rafraichir` ou bouton `#refreshBtn` du module ;
  onglet caché → relecture au retour ; rien pendant une saisie).
- **Site = lecture seule** (`Elikya.readOnly`) : tout bouton / formulaire de saisie d'un module du site porte `data-ecriture` (masqué).
- **Super admin** (`Elikya.superAdmin`, permission `admin`, un seul compte) : entrée cachée `#admin`
  (Ctrl+Maj+A ; module `admin.js` avec `hidden:true` + `superAdmin:true`), saisie réactivée.
  Page « Mise en route » `#demarrage` (`demarrage.js`) : taux FC, soldes opérateurs, catalogue/stock, véhicules, comptes.
  Comptes créés via l'Edge Function `admin-comptes` — **jamais** la clé service_role dans le site.
  La protection réelle = RLS (`db/superadmin.sql`) + contrôle dans la fonction. Voir `docs/super-admin.md`.
- **Nouveau départ** : si `parametres.donnees_version` change (posé par `db/nettoyage_prod.sql`), l’app (`DataService._nouveauDepart`)
  et le site (`data.js nouveauDepart`) vident copie locale + file d’attente au début de la synchro.
- **Données : toujours via `Elikya.data`** (select/insert/update), jamais `Elikya.db.from(...)` dans un module — sinon pas de mode hors ligne. Nouvelle table → l'ajouter dans `TABLES` de `web/js/data.js` et incrémenter `DB_VERSION`.

## Sécurité (important)
- `web/config.js` ne contient que la clé **anon** (publique côté client). **OK** à embarquer.
- **Ne jamais** committer/coller la clé **`service_role`** ni le mot de passe de la base.
- `.gitignore` exclut déjà `web/config.js` et `.env`.

## Roadmap
Voir `docs/roadmap.md`. Rôles ✅, app agents Flutter complète (Voyage, Caisse, Mobile Money, Fourniture, Clients) ✅. Site direction complet (tableau de bord, rapports, tous les modules) ✅. Site en ligne : https://elikya0travel.netlify.app — dépôt GitHub `Kenny-19/elikya_travel` (branche main), Netlify reconstruit via `netlify.toml` (variables SUPABASE_URL / SUPABASE_KEY). Installeur agents ✅ (`node scripts/build-installer.js` → `dist/Elikya-Agents-Setup-<version>.exe`, voir `agents/README.md`). ⚠ Ne pas changer CompanyName / ProductName dans `agents/windows/runner/Runner.rc` : ils fixent le dossier des données locales (`%APPDATA%\Elikya Group\Elikya Agents`).



## App agents Flutter (`agents/`)
- Écrans dans `agents/lib/ui/pages/`, déclarés dans `agents/lib/ui/modules.dart` avec leur permission
  (`voyage`, `caisse`, `momo`, `fourniture`, `clients`). `voyage_page.dart` / `caisse_page.dart` / `momo_page.dart` / `fourniture_page.dart` = modèles (tous les écrans sont en cartes, plus de tableaux).
- **Interface très simple** (agents peu à l’aise avec l’ordinateur) : l’app s’ouvre sur `accueil_page.dart`
  (gros boutons + « À faire aujourd’hui »). Un bouton d’accueil ouvre un module avec une action via
  `Navigation.aller(module, action)` ; la page la consomme après chargement avec `Navigation.prendreAction(module)`.
  Règles : mots simples, un gros bouton d’action, choix en pastilles plutôt que listes, pas de hauteur fixe
  qui coupe le texte (zoom Windows), statut toujours écrit.
- Briques communes dans `agents/lib/ui/widgets.dart` (PageHeader, Kpi, TableCard, AmountField, dropdown, toast).
- **Factures** (commandes, dossiers voyage, locations ; jamais le mobile money) : bouton « Facture » → `faireFacture`
  (`lib/ui/facture_ui.dart`), contenu figé (`lib/data/facture_logic.dart`) ; **TVA 16 % COMPRISE dans le prix saisi par défaut** (total = prix saisi, lignes ramenées HT ÷ 1,16), ou « TVA en plus » / « Sans TVA » (pastilles, `ModeTva`, `calculerFacture`), PDF modèle papier
  (`lib/ui/facture_pdf.dart`) enregistré sur le **Bureau**, dossier `Elikya factures`, nommé `EG001-12-2026 - 10-12-2026.pdf`
  (numéro + date, traçabilité ; vrai Bureau lu dans le registre, OneDrive compris) ; une facture par transaction (refaire = rouvrir).
  Facture en **dollars ou en francs** au choix (pastilles dans l’aperçu ; `convertirLignes`, taux CDF de la table `devises`).
  **Plusieurs voyageurs** par dossier : noms un par ligne dans `dossiers.passager` (`voyageursDe`, `nbPersonnes`, `prixParPersonne` dans `voyage_logic.dart`) ; l’agent saisit le **prix par personne**, `montant` = prix × nombre ; facture = **une ligne par voyageur**.
  Voyage : bouton « Facture » **toujours visible** sur un dossier facturable (à côté d’« Encaisser »), « Revoir la facture » + numéro une fois émise.
  Il faut internet pour créer (le numéro vient de la base). Coordonnées et banque imprimées = table `parametres`, saisies dans
  « Mise en route » (étape 6) — **jamais** de numéro de compte, e-mail ou téléphone dans le dépôt (public). Site : page `factures.js` (liste du mois, aperçu imprimable).
- **Jamais de message technique à l’écran** : les erreurs de la base sont traduites une seule fois (`lib/data/erreurs.dart` → `messageClair` ;
  site : `clair()` dans `data.js`, le code est gardé, le détail part dans la console). Session expirée (jeton refusé) :
  retour calme à l’écran de connexion (`DataService.sessionExpiree` / événement `elikya:session-expiree`), saisies gardées en attente.
- **Données : toujours via `DataService`** (`agents/lib/data/data_service.dart`), jamais Supabase directement.
  Messages de saisie : `savedSuffix(res.offline)` ajoute « hors ligne, sera synchronisé ».
- `flutter analyze` et `flutter test` doivent passer (faux Supabase : `agents/test/fake_remote.dart`).
  Après modif de `local_db.dart` : `dart run build_runner build`.
- **Mise à jour à distance** : l’app lit `releases/latest/download/agents.json` (au démarrage + toutes les 3 h,
  `lib/data/mise_a_jour.dart`). **Depuis la 1.8.1, installation AUTOMATIQUE** (`MiseAJourAuto`, `lib/ui/mise_a_jour_ui.dart`) :
  au démarrage avant la connexion, ou app ouverte après 10 min sans clic ni touche et sans fenêtre ouverte ; un essai par lancement.
  Le bandeau propose aussi « Mettre à jour maintenant », vérifie le SHA-256 puis lance l’installeur en `/S`
  (il attend la fermeture de l’app, installe, la relance). Publier : augmenter `version:` (le +build DOIT augmenter)
  dans `agents/pubspec.yaml`, pousser, puis `node scripts/publier-agents.js --notes "…"` (outil `gh` connecté).
  `lib/version.dart` est généré par build-installer.js (un test vérifie qu’il suit pubspec.yaml).
- `agents/lib/config.dart` (clé anon) est ignoré par git ; modèle : `config.example.dart`.
- Nouvelle table → `agents/lib/data/tables.dart` **et** `web/js/data.js` **et** politiques dans `db/roles.sql`.
