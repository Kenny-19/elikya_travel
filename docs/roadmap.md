# Roadmap

Cible : **site web propriétaire** en JS (`web/`) + **app bureau agents** en Flutter (`agents/`),
base en ligne Supabase prioritaire, base locale en secours. Détails dans `architecture.md`.

| # | Lot | État |
|---|-----|------|
| 1 | Base Supabase (schéma + seed) | ✅ fait |
| 2 | Site : shell + Auth + module **Voyage** | ✅ fait |
| 3 | Site : module **Caisse** (sessions, mouvements, solde, clôture) | ✅ fait |
| 4 | Site : module **Mobile Money** (soldes relevés + transactions) | ✅ fait |
| 5 | Site : couche données `data.js` (IndexedDB + synchro) | ✅ fait |
| 6 | **Rôles** : `db/roles.sql` (RLS par permission + `mon_profil`), site réservé à la direction | ✅ fait |
| 7 | **App agents Flutter** : projet Windows, DataService (Supabase + SQLite drift + synchro), connexion, menu par rôle, bandeau réseau, écran **Voyage** | ✅ fait |
| 8 | App agents : **Caisse** et **Mobile Money** portés (+ tests d'écran) | ✅ fait |
| 9 | App agents : **Fourniture** (catalogue, réservé/disponible, commandes) et **Clients** (fiche, CA cumulé) | ✅ fait |
| 10 | Site : **tableau de bord** (période, variations, activité par jour, alertes, float, top clients) + **rapports** mensuels (journalier, par agent, top clients, export Excel, impression PDF) | ✅ fait |
| 10c | Site direction en **lecture seule** (consultation ; saisie dans l'app agents) | ✅ fait |
| 10d | **Super admin** : entrée cachée du site (comptes agents, rôles, saisie) — `db/superadmin.sql` + Edge Function `admin-comptes` | ✅ installé (SQL + fonction déployée, refus vérifiés) |
| 10e | **Location de véhicules** (avec ou sans chauffeur) : parc, locations, anti-double réservation en base, états du jour, retards ; app agents (cartes simples, 1 bouton) + site + tableau de bord / rapports — `db/location.sql` | ✅ installé (tables + RLS vérifiées) |
| 10f | **Voyage complété** : encaissements (acompte / solde / reste, ajout à la caisse du jour), dates départ-retour, compagnie / PNR, pays + étapes visa, voyageur ; alertes départs non soldés ; écran simplifié (app + site) — `db/voyage.sql` | ✅ installé (colonnes + RLS vérifiées) |
| 10g | **Interface simplifiée** (agents peu à l’aise avec l’ordinateur) : écran **Accueil** (« Bonjour … », gros boutons selon le rôle, « À faire aujourd’hui » cliquable), **Ma caisse** en mots simples (Argent reçu / Argent sorti, choix tout faits, « Il manque X »), **Mobile money** en 3 gros boutons (Dépôt / Retrait / Transfert, opérateur en pastilles, « C’est passé » / « Ça n’a pas marché »), texte et boutons agrandis — app 1.3.0 | ✅ |
| 10h | **Fourniture et Clients simplifiés** : Fourniture s’ouvre sur les commandes à livrer (carte + « C’est livré », annulation confirmée, devis « pas encore confirmée »), nouvelle commande en 2 étapes avec − / + et alerte de stock, onglet Stock (« À recommander », « Compter le stock ») ; Clients en cartes (grande recherche, « A acheté pour », meilleurs clients), fiche courte (personne / entreprise, nom, téléphone, le reste facultatif) — app 1.4.0 | ✅ |
| 11a | **Site direction : vue globale « Aujourd’hui »** (page d’accueil, lecture seule) : ventes du jour toutes activités + comparaison avec hier, une tuile cliquable par activité, à traiter, caisse de chaque agent (ouverte / fermée avec écart / pas fermée / pas ouverte), « qui a fait quoi aujourd’hui » filtrable par agent, rafraîchie toutes les 2 min ; **site utilisable sur téléphone** (barre du haut + menu qui glisse, aucune page ne déborde) — calculs `caissesAgents` / `filDuJour` dans `stats.js` (testés) | ✅ |
| 11b | **Soldes mobile money automatiques** : le solde de chaque opérateur bouge tout seul à chaque opération réussie (dépôt / transfert −, retrait +, « en attente » compte dès qu’elle passe réussie) — déclencheur `db/momo_soldes.sql` ; l’app montre « solde après l’opération » et prévient s’il n’y a pas assez d’argent électronique — app 1.4.1 | ⏳ SQL à lancer dans Supabase |
| 11c | **Tout dynamique** : stock qui baisse tout seul à la livraison (`db/stock_auto.sql`) ; écrans de l’app et pages du site mis à jour tout seuls toutes les 30 s (sans sablier, jamais pendant une saisie) — app 1.5.0 | ⏳ SQL à lancer dans Supabase |
| 11d | **Mise à jour à distance de l’app des agents** : bandeau « nouvelle version », téléchargement avec contrôle d’empreinte, installation silencieuse et relance automatique ; publication en une commande (`node scripts/publier-agents.js --notes …`, GitHub Releases) — app 1.6.0 (à installer une dernière fois à la main) | ✅ v1.6.0 publiée (GitHub Releases, vérifiée) |
| 11e | **Prêt pour la production** : `db/nettoyage_prod.sql` (vider les données de test, copies locales vidées toutes seules), page super admin « Mise en route » (taux FC modifiable, soldes de départ, catalogue/stock, véhicules, comptes), guide d’une page pour les agents (`docs/Guide-agents-Elikya.pdf`), `docs/mise-en-production.md` — app 1.6.1 | ✅ |
| 12 | **Factures** sur le modèle papier d’Elikya Group (commandes fourniture, dossiers voyage, locations — pas le mobile money) : bouton « Facture » dans l’app, aperçu HT + TVA 16 %, numéro EG001-MM-AAAA donné par la base, une facture par transaction, PDF enregistré et ouvert ; page « Factures » sur le site (liste du mois, totaux, aperçu imprimable) — `db/factures.sql` — app 1.7.0 | ✅ v1.7.0 publiée |
| 12b | **Numéros sans doublon** : dossiers, commandes et locations numérotés par la base, à la suite et par année (`ELK-2026-0001`…) au lieu des derniers chiffres de l’heure (qui finissaient par se répéter) — `db/numeros.sql` | ✅ SQL lancé (16/12/2026) |
| 12c | **Mobile money en francs congolais** : chaque opérateur a un solde en $ et un solde en FC ; l’agent choisit « En dollars ou en francs ? », totaux par monnaie, convertis en $ au taux du jour sur le tableau de bord — `db/momo_fc.sql` — app 1.8.0 | ✅ SQL lancé (16/12/2026) — soldes FC à saisir dans « Mise en route » |
| 12d | **Factures** : en dollars ou en francs au choix (converties au taux du jour) ; Voyage : bouton « Facture » toujours visible, « Revoir la facture » pour réimprimer celle d’un dossier déjà fait (même numéro) — app 1.8.0 | ✅ v1.8.0 publiée |
| 12e | **Mise à jour automatique** de l’app des agents : plus de clic, la nouvelle version s’installe au démarrage, ou après 10 min sans activité (jamais pendant une saisie) — app 1.8.1 (à valider une dernière fois à la main) | ✅ v1.8.1 publiée |
| 12f | **Plusieurs voyageurs sur un dossier** (prix par personne × nombre, une ligne par personne sur la facture) et **TVA comprise** dans le prix par défaut (ou en plus / sans, au choix sur la facture) — `db/factures_tva.sql` puis app 1.8.2 | ✅ SQL lancé (18/12/2026), v1.8.2 publiée |
| 13 | **Temps réel** (Supabase Realtime) : la base prévient l’app et le site à chaque changement, l’écran ouvert se relit en ~1 s ; fini la relecture toutes les 30 s (charge = activité réelle) ; secours toutes les 3 min — `db/realtime.sql` (interrupteur : 30 s comme avant tant qu’il n’est pas lancé) — app 1.7.0 | ⏸ prêt, à allumer plus tard |
| 10b | Site : **Fourniture** (catalogue, réservé/disponible, commandes) et **Clients** (fiches, CA cumulé) | ✅ fait |
| 11 | Mise en ligne du **site** : https://elikya0travel.netlify.app (en-têtes de sécurité vérifiés) ; code sur GitHub `Kenny-19/elikya_travel` ; mises à jour auto via `netlify.toml` | ✅ en ligne, mises à jour auto vérifiées |
| 12 | **Installeur Windows** de l'app agents (NSIS, sans droits admin, runtime VC++ inclus, données conservées) : `node scripts/build-installer.js` | ✅ fait |

## Pour ajouter un module à l'app agents
Créer `agents/lib/ui/pages/<module>_page.dart` sur le modèle de `voyage_page.dart`, l'ajouter dans
`agents/lib/ui/modules.dart` avec sa permission. Toujours passer par `DataService`.

## Pour ajouter un module au site
Dupliquer `web/js/modules/voyage.js`, changer `id/label/group`, remplir `render()`.
Toujours passer par `Elikya.data` (jamais `Elikya.db.from(...)`).

Nouvelle table Supabase → l'ajouter dans `TABLES` de `web/js/data.js` (+ `DB_VERSION`) **et** dans
`agents/lib/data/tables.dart`, puis lui donner ses politiques dans `db/roles.sql`.
