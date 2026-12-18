// PDF d'une facture, sur le modèle papier d'Elikya Group :
// en-tête (logo + activité, coordonnées légales à droite), FACTURE, client / numéro, appel d'offre / date,
// tableau QUANTITÉ · DESCRIPTION · UNITÉ · PRIX UNITAIRE · MONTANT, sous-total, TVA 16 %, total général,
// « LA DIRECTION » avec le SCEAU (cadre bleu « ELIKYA » + adresse, RCCM, ID.NAT, NIE — lignes lues dans
// la table parametres, jamais dans le code : dépôt public) et la place de la signature, détails bancaires.
// Le fichier est enregistré sur le Bureau, dossier « Elikya factures » : « EG001-12-2026 - 10-12-2026.pdf »
// (numéro + date de la facture, pour la traçabilité), puis ouvert.
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/facture_logic.dart';
import '../data/local_db.dart';

const _marine = PdfColor.fromInt(0xFF0B1F3A);
const _orange = PdfColor.fromInt(0xFFF2882A);
const _gris = PdfColor.fromInt(0xFF5B6B82);
const _encre = PdfColor.fromInt(0xFF2650A0); // encre bleue du sceau
const _ligne = PdfColor.fromInt(0xFF0B1F3A);

/// Construit le PDF (octets) d'une facture enregistrée (ligne de la table factures)
/// et des paramètres de la société (table parametres : clé → valeur).
Future<List<int>> pdfFacture(JsonRow f, Map<String, String> p) async {
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/PlusJakartaSans-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/PlusJakartaSans-Bold.ttf'));
  final xbold = pw.Font.ttf(await rootBundle.load('assets/fonts/PlusJakartaSans-ExtraBold.ttf'));
  final logo = pw.MemoryImage((await rootBundle.load('assets/brand/mark-512.png')).buffer.asUint8List());

  final devise = '${f['devise'] ?? 'USD'}';
  final lignes = [for (final l in (f['lignes'] as List? ?? const [])) LigneFacture.fromJson(l as Map)];
  num n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
  final st = n(f['sous_total']), taux = n(f['taux_tva']);
  final tva = f['tva'] != null ? n(f['tva']) : tvaDe(st, taux);
  final total = f['total'] != null ? n(f['total']) : st + tva;
  final date = DateTime.tryParse('${f['cree_le']}')?.toLocal() ?? DateTime.now();
  final activite = activitesFacture[f['source_type']] ?? '';
  String v(String k, [String d = '']) => (p[k] ?? '').trim().isEmpty ? d : p[k]!.trim();
  // lignes du sceau (vide = coordonnées pas encore saisies dans « Mise en route » → pas de sceau)
  final sceau = [
    if (v('adresse').isNotEmpty) v('adresse').toUpperCase(),
    if (v('rccm').isNotEmpty) 'RCCM: ${v('rccm')}',
    if (v('id_nat').isNotEmpty) 'ID.NAT: ${v('id_nat')}',
    if (v('nie').isNotEmpty) 'NIE: ${v('nie')}' else if (v('nif').isNotEmpty) 'NIF: ${v('nif')}',
  ];

  pw.TextStyle t(double size, {pw.Font? font, PdfColor color = _marine}) =>
      pw.TextStyle(font: font ?? regular, fontSize: size, color: color);
  pw.Widget cell(String s, {bool b = false, pw.TextAlign a = pw.TextAlign.left}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
    child: pw.Text(
      s,
      textAlign: a,
      style: t(9.5, font: b ? bold : regular),
    ),
  );
  pw.Widget barre() => pw.Container(height: 1.2, color: _ligne);
  pw.Widget totalLigne(String lab, String val, {bool fort = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      mainAxisSize: pw.MainAxisSize.min, // à droite, sous les colonnes de prix (comme le modèle papier)
      children: [
        pw.SizedBox(
          width: 120,
          child: pw.Text(lab, style: t(10, font: bold)),
        ),
        pw.SizedBox(
          width: 110,
          child: pw.Text(
            val,
            textAlign: pw.TextAlign.right,
            style: t(fort ? 11.5 : 10, font: fort ? xbold : bold),
          ),
        ),
      ],
    ),
  );

  final doc = pw.Document(title: 'Facture ${f['numero']}', author: v('raison_sociale', 'Elikya Group'));
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(42, 36, 42, 36),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // ---- en-tête
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Row(
                    children: [
                      pw.Image(logo, width: 46, height: 46),
                      pw.SizedBox(width: 9),
                      pw.RichText(
                        text: pw.TextSpan(
                          style: t(17, font: xbold),
                          children: [
                            const pw.TextSpan(text: 'ELIKYA '),
                            pw.TextSpan(
                              text: 'GROUP',
                              style: t(17, font: xbold, color: _orange),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (activite.isNotEmpty)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 5, left: 4),
                      child: pw.Text('· $activite ·', style: t(10, color: _gris)),
                    ),
                ],
              ),
              pw.Spacer(),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  for (final s in [
                    v('ville', 'R.D. CONGO - HAUT KATANGA - LUBUMBASHI'),
                    v('adresse'),
                    if (v('id_nat').isNotEmpty) 'ID. NAT.: ${v('id_nat')}',
                    if (v('rccm').isNotEmpty) 'R.C.C.M: ${v('rccm')}',
                    if (v('nif').isNotEmpty) 'NIF: ${v('nif')}',
                    if (v('email').isNotEmpty) 'E-MAIL: ${v('email')}',
                    if (v('telephones').isNotEmpty) 'TEL: ${v('telephones')}',
                  ])
                    if (s.isNotEmpty) pw.Text(s, style: t(8.5, color: _gris)),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 26),
          pw.Center(
            child: pw.Text('FACTURE', style: t(22, font: bold)),
          ),
          pw.SizedBox(height: 20),
          barre(),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            child: pw.Row(
              children: [
                pw.Text('CLIENT: ', style: t(10)),
                pw.Expanded(
                  child: pw.Text('${f['client_nom'] ?? ''}'.toUpperCase(), style: t(10, font: bold)),
                ),
                pw.Text('FACTURE Nº: ', style: t(10)),
                pw.Text('${f['numero'] ?? '—'}', style: t(11, font: xbold)),
              ],
            ),
          ),
          barre(),
          pw.SizedBox(height: 18),
          barre(),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            child: pw.Row(
              children: [
                pw.Text('Nº D\'APPEL D\'OFFRE: ', style: t(10)),
                pw.Expanded(
                  child: pw.Text('${f['appel_offre'] ?? ''}', style: t(10, font: bold)),
                ),
                pw.Text('DATE: ', style: t(10)),
                pw.Text(dateFacture(date), style: t(10, font: bold)),
              ],
            ),
          ),
          barre(),
          pw.SizedBox(height: 8),
          // ---- tableau
          pw.Table(
            border: pw.TableBorder.all(color: _ligne, width: .8),
            columnWidths: const {
              0: pw.FixedColumnWidth(58),
              1: pw.FlexColumnWidth(),
              2: pw.FixedColumnWidth(48),
              3: pw.FixedColumnWidth(86),
              4: pw.FixedColumnWidth(92),
            },
            children: [
              pw.TableRow(
                children: [
                  cell('QUANTITÉ', b: true),
                  cell('DESCRIPTION', b: true, a: pw.TextAlign.center),
                  cell('UNITÉ', b: true, a: pw.TextAlign.center),
                  cell('PRIX UNITAIRE', b: true, a: pw.TextAlign.center),
                  cell('MONTANT', b: true, a: pw.TextAlign.center),
                ],
              ),
              for (final l in lignes)
                pw.TableRow(
                  children: [
                    cell(
                      l.quantite == l.quantite.roundToDouble() ? '${l.quantite.round()}' : '${l.quantite}',
                      a: pw.TextAlign.right,
                    ),
                    cell(l.description),
                    cell(l.unite, a: pw.TextAlign.center),
                    cell(montantFacture(l.prixUnitaire, devise), a: pw.TextAlign.right),
                    cell(montantFacture(l.montant, devise), a: pw.TextAlign.right),
                  ],
                ),
              // lignes vides comme sur le modèle papier
              for (var i = lignes.length; i < 6; i++)
                pw.TableRow(children: [for (var c = 0; c < 5; c++) pw.SizedBox(height: 16)]),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                totalLigne('SOUS TOTAL:', montantFacture(st, devise)),
                totalLigne('Taux T.V.A:', '${taux == taux.roundToDouble() ? taux.round() : taux}%'),
                totalLigne('T.V.A.:', montantFacture(tva, devise)),
              ],
            ),
          ),
          barre(),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: totalLigne('TOTAL GÉNÉRAL', montantFacture(total, devise), fort: true),
          ),
          barre(),
          pw.SizedBox(height: 34),
          // ---- signature
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Container(
              width: 220,
              child: pw.Column(
                children: [
                  pw.Text('LA DIRECTION', style: t(10.5, font: bold)),
                  if (sceau.isEmpty) pw.SizedBox(height: 70), // place du cachet et de la signature
                  if (sceau.isNotEmpty) ...[
                    pw.SizedBox(height: 14),
                    // sceau d'Elikya : cadre bleu, légèrement penché comme un vrai coup de tampon
                    pw.Transform.rotate(
                      angle: -0.07,
                      child: pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: pw.BoxDecoration(border: pw.Border.all(color: _encre, width: 1.6)),
                        child: pw.Column(
                          children: [
                            pw.Text(
                              'ELIKYA',
                              style: t(20, font: xbold, color: _encre),
                            ),
                            for (final s in sceau)
                              pw.Text(
                                s,
                                style: t(7.5, font: bold, color: _encre),
                              ),
                          ],
                        ),
                      ),
                    ),
                    pw.SizedBox(height: 16),
                  ],
                ],
              ),
            ),
          ),
          pw.Spacer(),
          // ---- banque
          if (v('banque').isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(left: 120),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Détails bancaires:', style: t(10, font: bold)),
                  pw.Text(v('banque'), style: t(10, font: bold)),
                  if (v('compte_intitule').isNotEmpty)
                    pw.RichText(
                      text: pw.TextSpan(
                        style: t(10),
                        children: [
                          const pw.TextSpan(text: 'Intitulé du compte: '),
                          pw.TextSpan(
                            text: v('compte_intitule'),
                            style: t(10, font: bold),
                          ),
                        ],
                      ),
                    ),
                  if (v('compte_numero').isNotEmpty)
                    pw.RichText(
                      text: pw.TextSpan(
                        style: t(10),
                        children: [
                          const pw.TextSpan(text: 'Numéro de compte: '),
                          pw.TextSpan(
                            text: v('compte_numero'),
                            style: t(10, font: bold),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
  return doc.save();
}

/// Dossier imposé dans les tests (sinon : Bureau \ Elikya factures).
Directory? dossierFacturesTest;

/// Nom du fichier : « EG001-12-2026 - 10-12-2026.pdf » (numéro + date de la facture).
String nomFichierFacture(String numero, DateTime date) =>
    '$numero - ${date.day.toString().padLeft(2, '0')}-${date.month.toString().padLeft(2, '0')}-${date.year}.pdf';

/// Le vrai Bureau de Windows (il peut être déplacé, par ex. dans OneDrive) : réglage « Desktop »
/// de l'Explorateur, sinon %USERPROFILE%\Desktop, et le dossier Documents en dernier recours.
Future<Directory> _bureau() async {
  if (Platform.isWindows) {
    try {
      final r = await Process.run('reg', [
        'query',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders',
        '/v',
        'Desktop',
      ]);
      final m = RegExp(r'Desktop\s+REG_(?:EXPAND_)?SZ\s+(.+)').firstMatch('${r.stdout}');
      if (m != null) {
        final chemin = m
            .group(1)!
            .trim()
            .replaceAllMapped(RegExp(r'%([^%]+)%'), (v) => Platform.environment[v.group(1)!] ?? v.group(0)!);
        if (await Directory(chemin).exists()) return Directory(chemin);
      }
    } catch (_) {
      // on passe au dossier par défaut
    }
    final profil = Platform.environment['USERPROFILE'];
    if (profil != null && await Directory('$profil\\Desktop').exists()) return Directory('$profil\\Desktop');
  }
  return getApplicationDocumentsDirectory();
}

/// Enregistre le PDF dans Bureau \ Elikya factures et renvoie le fichier.
Future<File> enregistrerFacture(String numero, DateTime date, List<int> octets) async {
  final dossier = dossierFacturesTest ?? Directory('${(await _bureau()).path}${Platform.pathSeparator}Elikya factures');
  await dossier.create(recursive: true);
  final f = File('${dossier.path}${Platform.pathSeparator}${nomFichierFacture(numero, date)}');
  await f.writeAsBytes(octets, flush: true);
  return f;
}

/// Ouvre le PDF avec le lecteur habituel du poste (pour l'imprimer ou l'envoyer).
Future<void> ouvrirFichier(File f) async {
  if (Platform.isWindows) await Process.start('explorer.exe', [f.path]);
}
