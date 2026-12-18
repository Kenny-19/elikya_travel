// « Facture » sur une commande, un dossier voyage ou une location :
// - déjà facturée → on rouvre la même facture (même numéro, contenu figé) ;
// - sinon : aperçu (lignes, sous-total, TVA 16 %, total) + N° d'appel d'offre facultatif → « Créer la facture ».
//   TVA : comprise dans le prix saisi par défaut (total = prix saisi), ou en plus, ou sans (pastilles, ModeTva).
//   La facture peut être faite en dollars ou en francs (montants convertis au taux du jour, table devises).
//   Le numéro (EG001-06-2026) est donné par la base : il faut internet pour créer une facture.
// Le PDF est enregistré sur le Bureau, dossier « Elikya factures » (numéro + date dans le nom), puis ouvert.
import 'package:flutter/material.dart';

import '../data/data_service.dart';
import '../data/facture_logic.dart';
import '../data/local_db.dart';
import '../data/remote.dart';
import '../profile.dart';
import 'facture_pdf.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> faireFacture(
  BuildContext context, {
  required DataService data,
  required Profile profile,
  required String sourceType, // commande | dossier | location
  required Object sourceId,
  required Object? clientId,
  required String clientNom,
  required List<LigneFacture> lignes,
  String devise = 'USD',
}) async {
  final deja = await data.select('factures', Query(eq: {'source_type': sourceType, 'source_id': sourceId}));
  if (!context.mounted) return;
  final existante = deja.data?.where((f) => f['numero'] != null).firstOrNull;
  if (existante != null) return ouvrirFacture(context, data, existante);
  final dv = await data.select('devises');
  if (!context.mounted) return;
  final taux = num.tryParse('${dv.data?.where((d) => d['code'] == 'CDF').firstOrNull?['taux'] ?? ''}');

  final res = await showDialog<DataResult<JsonRow>>(
    context: context,
    builder: (_) => _FactureDialog(
      data: data,
      profile: profile,
      sourceType: sourceType,
      sourceId: sourceId,
      clientId: clientId,
      clientNom: clientNom,
      lignes: lignes,
      devise: devise,
      tauxCdf: taux,
    ),
  );
  if (res == null || !context.mounted) return;
  if (res.offline || res.data?['numero'] == null) {
    toast(
      context,
      'Facture enregistrée sur ce poste : elle recevra son numéro au retour d’internet. Cliquez de nouveau « Facture » ensuite.',
    );
    return;
  }
  await ouvrirFacture(context, data, res.data!);
}

/// Crée le PDF, l'enregistre et l'ouvre (remplaçable dans les tests).
Future<void> Function(BuildContext, DataService, JsonRow) ouvrirFacture = _ouvrir;

Future<void> _ouvrir(BuildContext context, DataService data, JsonRow f) async {
  try {
    final r = await data.select('parametres');
    final p = {for (final x in r.data ?? const <JsonRow>[]) '${x['cle']}': '${x['valeur'] ?? ''}'};
    final date = DateTime.tryParse('${f['cree_le']}')?.toLocal() ?? DateTime.now();
    final fichier = await enregistrerFacture('${f['numero']}', date, await pdfFacture(f, p));
    await ouvrirFichier(fichier);
    if (context.mounted) {
      toast(context, 'Facture ${f['numero']} enregistrée sur le Bureau, dossier « Elikya factures » ✓');
    }
  } catch (e) {
    debugPrint('Facture PDF : $e');
    if (context.mounted) {
      toast(context, 'Le fichier de la facture n’a pas pu être créé. Fermez-le s’il est déjà ouvert, puis réessayez.');
    }
  }
}

class _FactureDialog extends StatefulWidget {
  const _FactureDialog({
    required this.data,
    required this.profile,
    required this.sourceType,
    required this.sourceId,
    required this.clientId,
    required this.clientNom,
    required this.lignes,
    required this.devise,
    this.tauxCdf,
  });
  final DataService data;
  final Profile profile;
  final String sourceType;
  final Object sourceId;
  final Object? clientId;
  final String clientNom, devise; // devise = monnaie de la vente
  final List<LigneFacture> lignes;
  final num? tauxCdf; // francs pour 1 dollar ; null = pas de choix de monnaie
  @override
  State<_FactureDialog> createState() => _FactureDialogState();
}

class _FactureDialogState extends State<_FactureDialog> {
  final _appel = TextEditingController();
  bool busy = false;
  late String devise = widget.devise; // monnaie de la facture
  ModeTva modeTva = ModeTva.comprise; // par défaut : la TVA est déjà dans le prix saisi

  CalculFacture get _calcul =>
      calculerFacture(convertirLignes(widget.lignes, widget.devise, devise, widget.tauxCdf ?? 0), modeTva);

  Future<void> _creer() async {
    if (!widget.data.online) {
      return toast(context, 'Il faut internet pour créer une facture : son numéro officiel vient de la base en ligne.');
    }
    setState(() => busy = true);
    final c = _calcul;
    final res = await widget.data.insert('factures', {
      'source_type': widget.sourceType,
      'source_id': widget.sourceId,
      'client_id': widget.clientId,
      'client_nom': widget.clientNom,
      'appel_offre': _appel.text.trim().isEmpty ? null : _appel.text.trim(),
      'lignes': [for (final l in c.lignes) l.toJson()],
      'devise': devise,
      'sous_total': c.sousTotal,
      'taux_tva': c.taux,
      'tva_comprise': c.comprise,
      'total': c.total, // gardé par la base si la TVA est comprise (db/factures_tva.sql)
      'agent_id': widget.profile.userId,
    });
    if (!mounted) return;
    if (!res.ok) {
      setState(() => busy = false);
      return toast(
        context,
        res.code == '23505'
            ? 'Cette transaction a déjà sa facture : cliquez de nouveau « Facture » pour l’ouvrir.'
            : '${res.error}',
      );
    }
    Navigator.pop(context, res);
  }

  @override
  Widget build(BuildContext context) {
    final c = _calcul, lignes = c.lignes;
    final muted = Theme.of(context).hintColor;
    String m(num n) => montantFacture(n, devise);
    final choix = (widget.tauxCdf ?? 0) > 0;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.receipt_long, color: Elk.accentText, size: 28),
          SizedBox(width: 10),
          Text('Faire la facture'),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Client : ${widget.clientNom}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              if (choix) ...[
                const SizedBox(height: 12),
                const Text('Facture en :', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  children: [
                    for (final (code, lab) in const [('USD', 'Dollars (\$)'), ('CDF', 'Francs (FC)')])
                      ChoiceChip(
                        showCheckmark: false,
                        label: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Text(lab, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                        ),
                        selected: devise == code,
                        onSelected: (_) => setState(() => devise = code),
                      ),
                  ],
                ),
                if (devise != widget.devise)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Converti au taux du jour : 1 \$ = ${montantFacture(widget.tauxCdf!, 'CDF')}',
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              const Text('TVA :', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  for (final t in libellesTva.entries)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Text(t.value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                      selected: modeTva == t.key,
                      onSelected: (_) => setState(() => modeTva = t.key),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              for (final l in lignes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          '${l.quantite == l.quantite.roundToDouble() ? l.quantite.round() : l.quantite} ${l.unite} · ${l.description}',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(m(l.montant), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              const Divider(),
              _total('Sous-total (hors taxe)', m(c.sousTotal)),
              _total(
                modeTva == ModeTva.sans ? 'Sans TVA' : 'TVA ${c.taux} %${c.comprise ? ' (comprise)' : ''}',
                m(c.tva),
              ),
              _total('Total à payer', m(c.total), fort: true),
              const SizedBox(height: 14),
              TextField(
                controller: _appel,
                decoration: const InputDecoration(labelText: 'N° d’appel d’offre (facultatif)'),
              ),
              const SizedBox(height: 10),
              Text(
                'Le numéro de facture est donné automatiquement. La facture s’ouvre ensuite pour l’imprimer ; '
                'elle reste enregistrée et peut être rouverte à tout moment.',
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton.icon(
          onPressed: busy ? null : _creer,
          icon: const Icon(Icons.receipt_long),
          label: Text(busy ? 'Création…' : 'Créer la facture'),
        ),
      ],
    );
  }

  Widget _total(String lab, String val, {bool fort = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(lab, style: TextStyle(fontWeight: fort ? FontWeight.w800 : FontWeight.w500)),
        ),
        Text(
          val,
          style: TextStyle(fontSize: fort ? 18 : 14, fontWeight: fort ? FontWeight.w800 : FontWeight.w700),
        ),
      ],
    ),
  );
}
