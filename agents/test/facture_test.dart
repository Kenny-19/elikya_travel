// Factures : contenu, montants (HT + TVA 16 %), numéro donné par la base, une facture par transaction, PDF.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:elikya_agents/data/data_service.dart';
import 'package:elikya_agents/data/facture_logic.dart';
import 'package:elikya_agents/data/local_db.dart';
import 'package:elikya_agents/data/voyage_logic.dart';
import 'package:elikya_agents/profile.dart';
import 'package:elikya_agents/ui/facture_pdf.dart';
import 'package:elikya_agents/ui/facture_ui.dart';
import 'package:elikya_agents/ui/pages/fourniture_page.dart';
import 'package:elikya_agents/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'fake_remote.dart';

final vente = Profile(nom: 'Vente', role: 'Vente', userId: 'u1', permissions: {'fourniture': true, 'clients': true});

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => initializeDateFormatting('fr_FR'));

  test('la facture modèle : 5 × 775 \$ = 3 875 \$ + TVA 16 % = 4 495 \$', () {
    final l = lignesCommande(
      [
        {'produit_id': 'p9', 'quantite': 5, 'prix_unitaire': 775},
      ],
      [
        {'id': 'p9', 'designation': 'Mobile Phone CATERPILLAR S75, 128Gb', 'unite': 'pièce'},
      ],
    );
    expect(l.single.unite, 'PC');
    expect(sousTotal(l), 3875);
    expect(tvaDe(3875), 620);
    expect(montantFacture(4495, 'USD'), '\$ 4 495,00');
    expect(montantFacture(280000, 'CDF'), '280 000,00 FC');
    expect(dateFacture(DateTime(2026, 6, 9)), 'Mardi, le 09 Juin 2026');
  });

  test('TVA comprise (par défaut) : le total = le prix saisi ; en plus ; sans', () {
    const l = [LigneFacture(quantite: 5, description: 'Téléphone', unite: 'PC', prixUnitaire: 775)];
    final c = calculerFacture(l, ModeTva.comprise);
    expect(c.total, 3875, reason: 'le client paie le prix saisi');
    expect(c.lignes.single.prixUnitaire, 668.10, reason: '775 ÷ 1,16 = prix hors taxe');
    expect(c.sousTotal, 3340.5);
    expect(c.tva, 534.5);
    expect(c.comprise, isTrue);

    final p = calculerFacture(l, ModeTva.enPlus);
    expect([p.sousTotal, p.tva, p.total, p.comprise], [3875, 620, 4495, false]);

    final s = calculerFacture(l, ModeTva.sans);
    expect([s.sousTotal, s.taux, s.tva, s.total], [3875, 0, 0, 3875]);
  });

  test('billet pour 2 personnes : une ligne par voyageur au prix par personne', () {
    final d = {
      'type': 'billet',
      'destination': 'Lubumbashi → Kinshasa',
      'passager': 'Jean Mukendi\nMarie Mukendi',
      'reference': 'LAQWNE',
      'montant': 1120,
    };
    expect(voyageursDe(d), ['Jean Mukendi', 'Marie Mukendi']);
    expect(nbPersonnes(d), 2);
    expect(prixParPersonne(d), 560);
    final l = lignesDossier(d);
    expect(l, hasLength(2));
    expect(l[0].description, 'Billet d’avion · Lubumbashi → Kinshasa · voyageur : Jean Mukendi · réf. LAQWNE');
    expect(l[1].description, 'Billet d’avion · Lubumbashi → Kinshasa · voyageur : Marie Mukendi · réf. LAQWNE');
    expect([l[0].prixUnitaire, l[1].prixUnitaire], [560, 560]);
    expect(sousTotal(l), 1120);

    // 3 personnes, 100 $ : les centimes d'arrondi vont au dernier, la somme reste juste
    final t = lignesDossier({'type': 'visa', 'pays': 'Zambie', 'passager': 'A\nB\nC', 'montant': 100});
    expect([for (final x in t) x.prixUnitaire], [33.33, 33.33, 33.34]);
    expect(nbPersonnes({'passager': null}), 1, reason: 'ancien dossier : le client voyage seul');
  });

  test('voyage et location : une ligne claire', () {
    final d = lignesDossier({
      'type': 'billet',
      'destination': 'Dubaï',
      'date_depart': '2026-12-20',
      'date_retour': '2027-01-05',
      'compagnie': 'Ethiopian',
      'passager': 'Grace Ilunga',
      'montant': 850,
    }).single;
    expect(d.description, 'Billet d’avion · Dubaï · du 20/12/2026 au 05/01/2027 · Ethiopian · voyageur : Grace Ilunga');
    expect(d.montant, 850);

    final loc = lignesLocation(
      {'date_debut': '2026-12-01', 'date_fin': '2026-12-03', 'montant': 360, 'avec_chauffeur': true},
      {'marque': 'Toyota', 'modele': 'Prado', 'immatriculation': '1234AB01'},
    ).single;
    expect(loc.quantite, 3);
    expect(loc.unite, 'Jour');
    expect(loc.prixUnitaire, 120);
    expect(loc.description, 'Location Toyota Prado (1234AB01) · du 01/12/2026 au 03/12/2026 · avec chauffeur');
  });

  test('fichier : numéro + date dans le nom, rangé dans « Elikya factures »', () async {
    expect(nomFichierFacture('EG001-12-2026', DateTime(2026, 12, 10)), 'EG001-12-2026 - 10-12-2026.pdf');
    final tmp = await Directory.systemTemp.createTemp('elikya_factures');
    addTearDown(() => tmp.delete(recursive: true));
    dossierFacturesTest = Directory('${tmp.path}${Platform.pathSeparator}Elikya factures');
    addTearDown(() => dossierFacturesTest = null);
    final f = await enregistrerFacture('EG002-12-2026', DateTime(2026, 12, 10), [1, 2, 3]);
    expect(f.path, endsWith('Elikya factures${Platform.pathSeparator}EG002-12-2026 - 10-12-2026.pdf'));
    expect(await f.readAsBytes(), [1, 2, 3]);
  });

  testWidgets('PDF de la facture (format A4)', (t) async {
    final octets = await t.runAsync(
      () => pdfFacture(
        {
          'numero': 'EG001-06-2026',
          'source_type': 'commande',
          'client_nom': 'Kipushi Corporation SA',
          'lignes': [
            {
              'quantite': 5,
              'description': 'Mobile Phone CATERPILLAR S75, 128Gb',
              'unite': 'PC',
              'prix_unitaire': 775,
              'montant': 3875,
            },
          ],
          'devise': 'USD',
          'sous_total': 3875,
          'taux_tva': 16,
          'tva': 620,
          'total': 4495,
          'cree_le': '2026-06-09T09:00:00Z',
        },
        {
          'rccm': 'CD/LSH/RCCM/19-B-00241',
          'id_nat': '6-714-N45907K',
          'nif': 'A1908826Q',
          'banque': 'BANQUE D’EXEMPLE',
          'compte_intitule': 'COMPTE D’EXEMPLE',
          'compte_numero': '00000-00000-00000000000-00',
        },
      ),
    );
    expect(String.fromCharCodes(octets!.take(5)), '%PDF-');
    final apercu = Platform.environment['ELIKYA_APERCU_FACTURE'];
    if (apercu != null) File(apercu).writeAsBytesSync(octets);
  });

  test('facturer dans l’autre monnaie : converti au taux du jour', () {
    const l = [LigneFacture(quantite: 5, description: 'Casque', unite: 'PC', prixUnitaire: 775)];
    expect(convertirLignes(l, 'USD', 'CDF', 2800).single.prixUnitaire, 2170000);
    expect(convertirLignes(l, 'USD', 'CDF', 2800).single.montant, 10850000);
    expect(
      convertirLignes(
        [const LigneFacture(quantite: 1, description: 'Visa', unite: 'Forfait', prixUnitaire: 280000)],
        'CDF',
        'USD',
        2800,
      ).single.prixUnitaire,
      100,
    );
    expect(convertirLignes(l, 'USD', 'USD', 2800), same(l), reason: 'même monnaie : rien ne change');
  });

  group('depuis une commande', () {
    late FakeRemote remote;
    late DataService data;
    final ouvertes = <String>[];
    setUp(() {
      ouvertes.clear();
      ouvrirFacture = (_, _, f) async => ouvertes.add('${f['numero']}');
      remote = FakeRemote();
      remote.server
        ..['clients'] = [
          {'id': 'c2', 'nom': 'Kipushi Corporation SA', 'type': 'entreprise'},
        ]
        ..['produits'] = [
          {
            'id': 'p9',
            'ref': 'CAT-S75',
            'designation': 'Mobile Phone CATERPILLAR S75',
            'stock': 20,
            'prix': 775,
            'actif': true,
          },
        ]
        ..['commandes'] = [
          {
            'id': 'k1',
            'ref': 'CMD-001',
            'client_id': 'c2',
            'statut': 'a_livrer',
            'total': 3875,
            'cree_le': '2026-06-09T08:00:00Z',
          },
        ]
        ..['commande_lignes'] = [
          {'id': 'l1', 'commande_id': 'k1', 'produit_id': 'p9', 'quantite': 5, 'prix_unitaire': 775},
        ];
      data = DataService(LocalDb(NativeDatabase.memory()), remote, probeEvery: const Duration(hours: 1));
    });
    tearDown(() => data.local.close());

    Future<void> pump(WidgetTester t) async {
      await t.binding.setSurfaceSize(const Size(1400, 1000));
      await t.pumpWidget(
        MaterialApp(
          theme: Elk.theme(Brightness.light),
          locale: const Locale('fr', 'FR'),
          supportedLocales: const [Locale('fr', 'FR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: FourniturePage(data: data, profile: vente),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('par défaut la TVA est comprise : total de la facture = prix saisi', (t) async {
      await pump(t);
      await t.tap(find.text('Facture'));
      await t.pumpAndSettle();
      expect(find.text('TVA 16 % (comprise)'), findsOneWidget);
      expect(find.text(montantFacture(3875, 'USD')), findsOneWidget, reason: 'total = prix saisi');
      await t.tap(find.text('Créer la facture'));
      await t.pumpAndSettle();
      final f = remote.server['factures']!.single;
      expect([f['sous_total'], f['tva'], f['total'], f['tva_comprise']], [3340.5, 534.5, 3875, true]);
      expect((f['lignes'] as List).single['prix_unitaire'], 668.10);
    });

    testWidgets('« Sans TVA » : taux 0', (t) async {
      await pump(t);
      await t.tap(find.text('Facture'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sans TVA').first);
      await t.pumpAndSettle();
      await t.tap(find.text('Créer la facture'));
      await t.pumpAndSettle();
      final f = remote.server['factures']!.single;
      expect([f['sous_total'], f['taux_tva'], f['tva'], f['total']], [3875, 0, 0, 3875]);
    });

    testWidgets('« TVA en plus » : aperçu HT + TVA, numéro EG…, puis la même facture est rouverte', (t) async {
      await pump(t);
      await t.tap(find.text('Facture'));
      await t.pumpAndSettle();
      expect(find.text('Faire la facture'), findsOneWidget);
      await t.tap(find.text('TVA en plus du prix'));
      await t.pumpAndSettle();
      expect(find.text(montantFacture(4495, 'USD')), findsOneWidget, reason: 'total TTC dans l’aperçu');
      await t.enterText(find.widgetWithText(TextField, 'N° d’appel d’offre (facultatif)'), 'AO-2026-14');
      await t.tap(find.text('Créer la facture'));
      await t.pumpAndSettle();

      final f = remote.server['factures']!.single;
      final n = DateTime.now();
      expect(f['numero'], 'EG001-${n.month.toString().padLeft(2, '0')}-${n.year}');
      expect(f['sous_total'], 3875);
      expect(f['total'], 4495);
      expect(f['appel_offre'], 'AO-2026-14');
      expect(f['client_nom'], 'Kipushi Corporation SA');
      expect((f['lignes'] as List).single['quantite'], 5);
      expect(ouvertes, [f['numero']]);

      // deuxième clic : pas de nouvelle facture, on rouvre la même
      await t.tap(find.text('Facture'));
      await t.pumpAndSettle();
      expect(find.text('Faire la facture'), findsNothing);
      expect(remote.server['factures'], hasLength(1));
      expect(ouvertes, [f['numero'], f['numero']]);
    });

    testWidgets('facture en francs : montants convertis au taux du jour', (t) async {
      await pump(t);
      await t.tap(find.text('Facture'));
      await t.pumpAndSettle();
      await t.tap(find.text('Francs (FC)'));
      await t.tap(find.text('TVA en plus du prix'));
      await t.pumpAndSettle();
      expect(find.textContaining('Converti au taux du jour'), findsOneWidget);
      expect(find.text(montantFacture(4495 * 2800, 'CDF')), findsOneWidget, reason: 'total TTC en FC');
      await t.tap(find.text('Créer la facture'));
      await t.pumpAndSettle();
      final f = remote.server['factures']!.single;
      expect(f['devise'], 'CDF');
      expect(f['sous_total'], 3875 * 2800);
      expect((f['lignes'] as List).single['prix_unitaire'], 775 * 2800);
    });

    testWidgets('sans internet : pas de facture (le numéro vient de la base)', (t) async {
      await pump(t);
      await t.tap(find.text('Facture'));
      await t.pumpAndSettle();
      data.goOffline();
      await t.tap(find.text('Créer la facture'));
      await t.pump();
      expect(find.textContaining('Il faut internet pour créer une facture'), findsOneWidget);
      expect(remote.server['factures'] ?? [], isEmpty);
      data.dispose();
    });
  });
}
