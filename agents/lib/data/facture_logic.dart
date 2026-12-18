// Factures : contenu (lignes, montants) d'une facture à partir d'une commande, d'un dossier voyage
// ou d'une location. Fonctions PURES (testées : test/facture_test.dart).
// TVA (16 %) : par défaut COMPRISE dans le prix saisi (le total de la facture = le prix saisi) ;
// l'agent peut choisir « TVA en plus » ou « Sans TVA » (ModeTva). La base calcule la TVA
// (db/factures.sql, db/factures_tva.sql) : ici c'est pour l'aperçu et ce qu'on envoie.
import 'package:intl/intl.dart';

import 'local_db.dart';
import 'location_logic.dart';
import 'voyage_logic.dart';

const tauxTvaDefaut = 16;
const activitesFacture = {'commande': 'Fourniture', 'dossier': 'Voyage', 'location': 'Location'};

num _num(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
num arrondi2(num n) => (n * 100).round() / 100;

class LigneFacture {
  const LigneFacture({
    required this.quantite,
    required this.description,
    required this.unite,
    required this.prixUnitaire,
  });
  final num quantite;
  final String description;
  final String unite;
  final num prixUnitaire;
  num get montant => arrondi2(quantite * prixUnitaire);

  JsonRow toJson() => {
    'quantite': quantite,
    'description': description,
    'unite': unite,
    'prix_unitaire': prixUnitaire,
    'montant': montant,
  };

  static LigneFacture fromJson(Map j) => LigneFacture(
    quantite: _num(j['quantite']),
    description: '${j['description'] ?? ''}',
    unite: '${j['unite'] ?? ''}',
    prixUnitaire: _num(j['prix_unitaire']),
  );
}

/// Lignes passées d'une monnaie à l'autre au taux du jour (taux = francs pour 1 dollar, table devises).
/// Facturer en francs une vente saisie en dollars, ou l'inverse.
List<LigneFacture> convertirLignes(List<LigneFacture> l, String de, String vers, num taux) {
  if (de == vers || taux <= 0) return l;
  num conv(num n) => arrondi2(vers == 'CDF' ? n * taux : n / taux);
  return [
    for (final x in l)
      LigneFacture(
        quantite: x.quantite,
        description: x.description,
        unite: x.unite,
        prixUnitaire: conv(x.prixUnitaire),
      ),
  ];
}

/// Comment la TVA s'applique au prix saisi.
enum ModeTva { comprise, enPlus, sans }

const libellesTva = {
  ModeTva.comprise: 'TVA comprise dans le prix',
  ModeTva.enPlus: 'TVA en plus du prix',
  ModeTva.sans: 'Sans TVA',
};

/// Ce que montre et enregistre la facture : lignes HORS TAXE, sous-total, taux, TVA, total.
class CalculFacture {
  const CalculFacture(this.lignes, this.sousTotal, this.taux, this.tva, this.total, this.comprise);
  final List<LigneFacture> lignes;
  final num sousTotal, taux, tva, total;
  final bool comprise;
}

/// [saisies] = lignes au prix saisi par l'agent.
/// - comprise : total = prix saisi ; chaque prix est ramené hors taxe (÷ 1,16), la TVA est la différence ;
/// - enPlus : prix saisi = hors taxe, + TVA ;
/// - sans : taux 0.
CalculFacture calculerFacture(List<LigneFacture> saisies, ModeTva mode, [num taux = tauxTvaDefaut]) {
  switch (mode) {
    case ModeTva.sans:
      final st = sousTotal(saisies);
      return CalculFacture(saisies, st, 0, 0, st, false);
    case ModeTva.enPlus:
      final st = sousTotal(saisies), tva = tvaDe(st, taux);
      return CalculFacture(saisies, st, taux, tva, arrondi2(st + tva), false);
    case ModeTva.comprise:
      final total = sousTotal(saisies);
      final ht = [
        for (final l in saisies)
          LigneFacture(
            quantite: l.quantite,
            description: l.description,
            unite: l.unite,
            prixUnitaire: arrondi2(l.prixUnitaire * 100 / (100 + taux)),
          ),
      ];
      final st = sousTotal(ht);
      return CalculFacture(ht, st, taux, arrondi2(total - st), total, true);
  }
}

num sousTotal(List<LigneFacture> l) => arrondi2(l.fold<num>(0, (s, x) => s + x.montant));
num tvaDe(num sousTotal, [num taux = tauxTvaDefaut]) => arrondi2(sousTotal * taux / 100);

String _jour(Object? d) {
  final t = DateTime.tryParse('$d');
  return t == null ? '' : DateFormat('dd/MM/yyyy').format(t);
}

/// Commande fourniture : une ligne par produit.
List<LigneFacture> lignesCommande(List<JsonRow> lignes, List<JsonRow> produits) => [
  for (final l in lignes)
    () {
      final p = produits.where((x) => '${x['id']}' == '${l['produit_id']}').firstOrNull;
      final unite = '${p?['unite'] ?? ''}'.trim();
      return LigneFacture(
        quantite: _num(l['quantite']),
        description: '${p?['designation'] ?? (l['produits'] as Map?)?['designation'] ?? 'Produit'}',
        unite: unite.isEmpty || unite == 'pièce' ? 'PC' : unite,
        prixUnitaire: _num(l['prix_unitaire']),
      );
    }(),
];

/// Dossier voyage : une ligne par voyageur (service, destination, dates, compagnie, voyageur, référence),
/// au prix par personne ; une seule ligne si le client voyage seul.
List<LigneFacture> lignesDossier(JsonRow d) {
  final voyageurs = voyageursDe(d);
  final morceaux = <String>[
    typesDossier[d['type']] ?? '${d['type'] ?? 'Service'}',
    if ('${d['destination'] ?? ''}'.trim().isNotEmpty) '${d['destination']}',
    if ('${d['pays'] ?? ''}'.trim().isNotEmpty) 'pays : ${d['pays']}',
    if ('${d['hotel'] ?? ''}'.trim().isNotEmpty) 'hôtel : ${d['hotel']}',
    if (d['date_depart'] != null)
      d['date_retour'] != null
          ? 'du ${_jour(d['date_depart'])} au ${_jour(d['date_retour'])}'
          : 'le ${_jour(d['date_depart'])}',
    if ('${d['compagnie'] ?? ''}'.trim().isNotEmpty) '${d['compagnie']}',
  ];
  final ref = '${d['reference'] ?? ''}'.trim().isNotEmpty ? ' · réf. ${d['reference']}' : '';
  final total = _num(d['montant']);
  if (voyageurs.length <= 1) {
    final v = voyageurs.isEmpty ? '' : ' · voyageur : ${voyageurs.first}';
    return [
      LigneFacture(quantite: 1, description: '${morceaux.join(' · ')}$v$ref', unite: 'Forfait', prixUnitaire: total),
    ];
  }
  // prix par personne ; le dernier voyageur prend les centimes d'arrondi (la somme = le montant du dossier)
  final prix = arrondi2(total / voyageurs.length);
  return [
    for (var i = 0; i < voyageurs.length; i++)
      LigneFacture(
        quantite: 1,
        description: '${morceaux.join(' · ')} · voyageur : ${voyageurs[i]}$ref',
        unite: 'Pers.',
        prixUnitaire: i < voyageurs.length - 1 ? prix : arrondi2(total - prix * (voyageurs.length - 1)),
      ),
  ];
}

/// Location : jours × prix par jour (le montant enregistré fait foi).
List<LigneFacture> lignesLocation(JsonRow l, JsonRow? v) {
  final jours = l['date_debut'] != null && l['date_fin'] != null
      ? joursLocation('${l['date_debut']}', '${l['date_fin']}')
      : 1;
  final vehicule = v == null
      ? 'véhicule'
      : '${v['marque'] ?? ''} ${v['modele'] ?? ''}'.trim() +
            (v['immatriculation'] != null ? ' (${v['immatriculation']})' : '');
  final desc = [
    'Location $vehicule',
    'du ${_jour(l['date_debut'])} au ${_jour(l['date_fin'])}',
    if (l['avec_chauffeur'] == true) 'avec chauffeur',
  ].join(' · ');
  final total = _num(l['montant']);
  return [LigneFacture(quantite: jours, description: desc, unite: 'Jour', prixUnitaire: arrondi2(total / jours))];
}

/// « Mardi, le 09 Juin 2026 » (comme sur les factures papier d'Elikya Group).
String dateFacture(DateTime d) {
  String maj(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
  final f = DateFormat('EEEE', 'fr_FR').format(d), m = DateFormat('MMMM', 'fr_FR').format(d);
  return '${maj(f)}, le ${DateFormat('dd', 'fr_FR').format(d)} ${maj(m)} ${d.year}';
}

/// « $ 3 875,00 » ou « 280 000,00 FC ».
String montantFacture(num n, String devise) {
  // espace ordinaire comme séparateur de milliers (l'espace fine française ne s'imprime pas partout)
  final s = NumberFormat('#,##0.00', 'fr_FR').format(n).replaceAll(' ', ' ').replaceAll(' ', ' ');
  return devise == 'CDF' ? '$s FC' : '\$ $s';
}
