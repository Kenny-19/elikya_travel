# Mise en production — dans l'ordre

À faire une seule fois, le jour où Elikya Group commence à utiliser le logiciel pour de vrai.

## 1. Les postes des agents en 1.6.1 (au moins)
La 1.6.1 sait vider sa copie locale après la remise à zéro de la base (étape 2).
- Postes déjà en 1.6.0 : le bandeau orange propose la mise à jour → « Mettre à jour maintenant ».
- Postes plus anciens ou neufs : installer `dist/Elikya-Agents-Setup-<version>.exe` (app fermée).
  Windows peut afficher « Windows a protégé votre ordinateur » (installeur non signé) :
  « Informations complémentaires » → « Exécuter quand même ».

## 1 bis. Factures — `db/factures.sql`
Supabase → SQL Editor → coller tout le fichier → Run (doit afficher `factures_numero`). Crée la table des factures,
la numérotation EG001-MM-AAAA et les cases (vides) des coordonnées imprimées sur les factures.
Les remplir ensuite dans **Mise en route → 6. Coordonnées sur les factures** (adresse, e-mail, téléphones, banque,
numéro de compte) : ces informations ne sont jamais écrites dans le code, le dépôt GitHub étant public.

## 1 ter. Numéros des dossiers, commandes et locations — `db/numeros.sql`
Supabase → SQL Editor → coller tout le fichier → Run (doit afficher 3 lignes). La base donne désormais les numéros
à la suite, par année : `ELK-2026-0001` (voyage), `CMD-2026-0001` (commandes), `LOC-2026-0001` (locations).
Avant, ils étaient tirés de l’heure et finissaient par se répéter (saisie refusée). Rien à réinstaller :
même les anciennes versions de l’app reçoivent le bon numéro.

## 1 quater. Mobile money en francs — `db/momo_fc.sql`
**D'abord** publier l'app 1.8.0 (elle sait choisir dollars ou francs), **puis** Supabase → SQL Editor → coller
tout le fichier → Run (doit lister 6 comptes : Airtel, Orange, M-Pesa × USD / CDF). Les comptes existants restent
en dollars ; les 3 comptes en francs démarrent à 0 : saisir leurs soldes dans **Mise en route → 2. Soldes**.

## 1 quinquies. TVA comprise dans le prix — `db/factures_tva.sql`
**D'abord** ce script (Supabase → SQL Editor → coller tout le fichier → Run, doit afficher la ligne `tva_comprise`),
**puis** publier l'app 1.8.2 : sans la colonne, l'app 1.8.2 ne peut pas créer de facture. Par défaut, le prix saisi
contient déjà la TVA (16 %) : le total de la facture = le prix saisi. Au choix sur chaque facture : « TVA en plus » ou « Sans TVA ».

## Plus tard, si on le décide : temps réel — `db/realtime.sql`
Pas nécessaire au démarrage : sans ce script, l’app et le site se mettent à jour toutes les 30 secondes.
Le lancer (Supabase → SQL Editor → Run) allume le temps réel : tout s’actualise en ~1 seconde et la charge
sur Supabase suit l’activité réelle. Rien à republier (app 1.7.0 ou plus). Pour éteindre :
`update parametres set valeur = 'non' where cle = 'temps_reel';`

## 2. Vider les données de test — `db/nettoyage_prod.sql`
Supabase → SQL Editor → coller tout le fichier → Run. **Irréversible.**
Efface dossiers, paiements, caisses, mobile money, commandes, locations, clients, produits, véhicules ;
garde les rôles, les devises, les comptes opérateurs (solde 0), les paramètres et les fiches employés
reliées à un compte de connexion. Le tableau affiché à la fin doit montrer 0 partout sauf les lignes « gardé ».
Les postes et le site vident leur copie locale tout seuls à la connexion suivante.

## 3. Mise en route (site, super admin)
Se connecter sur https://elikya0travel.netlify.app avec le compte super admin → Ctrl+Maj+A →
**Mise en route** (ou `…/#demarrage`) :
1. taux du franc congolais ;
2. soldes réels Airtel / Orange / M-Pesa (recopiés des téléphones) ;
3. catalogue et stock réel ;
4. véhicules de location ;
5. comptes des agents (Administration → Nouveau compte), un par personne, avec le bon rôle ;
6. coordonnées imprimées sur les factures (adresse, numéros légaux, banque).

## 4. Sécurité Supabase (à vérifier une fois)
- Authentication → Sign In / Providers → **désactiver « Allow new users to sign up »**
  (les comptes ne se créent que par l'Administration).
- Plan gratuit : le projet se met en pause après 7 jours **sans aucune activité** ; une utilisation
  quotidienne suffit à l'éviter. Pas de sauvegarde automatique téléchargeable sur ce plan :
  le plan Pro (≈ 25 $/mois) ajoute des sauvegardes quotidiennes.

## 5. Le premier jour
- Imprimer `docs/Guide-agents-Elikya.pdf` (une page) pour chaque poste, et compléter « Besoin d'aide ».
- Chaque agent : se connecter, **ouvrir sa caisse** avec l'argent réellement présent.
- La direction suit tout sur la page « Aujourd'hui » du site.
