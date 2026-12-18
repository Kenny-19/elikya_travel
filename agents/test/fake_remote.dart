// Faux Supabase en mémoire, partagé par les tests.
import 'dart:async';

import 'package:elikya_agents/data/local_db.dart';
import 'package:elikya_agents/data/remote.dart';
import 'package:elikya_agents/data/tables.dart';

class FakeRemote implements Remote {
  final _chg = StreamController<String>.broadcast();
  @override
  Stream<String> changements() => _chg.stream;

  /// Imite Supabase Realtime : « la table [t] a changé sur un autre poste ».
  void signaler(String t) => _chg.add(t);

  bool net = true;
  bool sessionMorte = false; // imite « Invalid Refresh Token » de Supabase
  final server = <String, List<JsonRow>>{
    'devises': [
      {'id': 1, 'code': 'USD', 'taux': 1, 'actif': true},
      {'id': 2, 'code': 'CDF', 'taux': 2800, 'actif': true},
    ],
    'users': [
      {'id': 'u1', 'nom': 'Agent A', 'auth_id': 'auth1'},
    ],
    'caisse_sessions': [
      {'id': 's1', 'jour': '2026-11-22', 'solde_ouverture': 100, 'statut': 'ouverte', 'agent_id': 'u1'},
    ],
    'mouvements_caisse': [
      {
        'id': 'm1',
        'session_id': 's1',
        'sens': 'entree',
        'libelle': 'Seed',
        'montant': 50,
        'devise_id': 1,
        'cree_le': '2026-11-22T08:00:00+00:00',
      },
    ],
    'momo_comptes': [
      {'id': 1, 'operateur': 'airtel', 'solde': 2310},
    ],
  };

  void _check() {
    if (!net) throw RemoteNetworkError('Failed host lookup');
    if (sessionMorte) throw RemoteError('Invalid Refresh Token: Refresh Token Not Found', 'refresh_token_not_found');
  }

  List<JsonRow> _t(String t) => server.putIfAbsent(t, () => []);

  @override
  Future<List<JsonRow>> select(String table, Query q) async {
    _check();
    final rels = tables[table]?.rels ?? const {};
    var rows = _t(table)
        .where((r) => q.eq.entries.every((e) => '${r[e.key]}' == '${e.value}'))
        .where((r) => q.gte.entries.every((e) => r[e.key] != null && '${r[e.key]}'.compareTo('${e.value}') >= 0))
        .where((r) => q.lte.entries.every((e) => r[e.key] != null && '${r[e.key]}'.compareTo('${e.value}') <= 0))
        .map((r) {
          final o = {...r};
          // jointures « alias(champs) » comme PostgREST, d'après lib/data/tables.dart
          for (final spec in q.embed) {
            final m = RegExp(r'^(\w+)\((.*)\)$').firstMatch(spec)!;
            final (target, fk) = rels[m[1]]!;
            final t = _t(target).where((x) => '${x[keyOf(target)]}' == '${r[fk]}').firstOrNull;
            o[m[1]!] = t == null ? null : {for (final f in m[2]!.split(',')) f: t[f]};
          }
          return o;
        })
        .toList();
    if (q.orderBy != null) {
      rows.sort((a, b) => '${a[q.orderBy]}'.compareTo('${b[q.orderBy]}') * (q.ascending ? 1 : -1));
    }
    if (q.limit != null && rows.length > q.limit!) rows = rows.sublist(0, q.limit!);
    return rows;
  }

  @override
  Future<JsonRow?> insert(String table, JsonRow row) async {
    _check();
    if (_t(table).any((x) => x['id'] == row['id'])) throw RemoteError('duplicate key', '23505');
    if (table == 'factures') {
      // imite db/factures.sql : une facture par transaction, numéro et TVA donnés par la base
      if (_t(table).any((x) => x['source_type'] == row['source_type'] && x['source_id'] == row['source_id'])) {
        throw RemoteError('duplicate key value violates unique constraint', '23505');
      }
      final n = DateTime.now();
      final mois = '${n.month.toString().padLeft(2, '0')}-${n.year}';
      final rang = _t(table).where((x) => '${x['numero']}'.endsWith(mois)).length + 1;
      final st = row['sous_total'] as num, taux = (row['taux_tva'] ?? 16) as num;
      // db/factures_tva.sql : TVA comprise → la base garde le total envoyé, TVA = total − sous-total
      final comprise = row['tva_comprise'] == true && row['total'] is num && (row['total'] as num) >= st;
      final total = comprise ? row['total'] as num : st + (st * taux).round() / 100;
      final tva = ((total - st) * 100).round() / 100;
      row = {
        ...row,
        'numero': 'EG${rang.toString().padLeft(3, '0')}-$mois',
        'tva': tva,
        'total': total,
        'tva_comprise': comprise,
      };
    }
    row = _numero(table, row);
    _t(table).add({...row});
    if (table == 'momo_transactions') _soldeMomo(null, row);
    return {...row};
  }

  /// Imite le déclencheur db/stock_auto.sql : livrer une commande fait baisser le stock.
  void _stockLivraison(JsonRow avant, JsonRow apres) {
    final sens = apres['statut'] == 'livree' && avant['statut'] != 'livree'
        ? -1
        : avant['statut'] == 'livree' && apres['statut'] != 'livree'
        ? 1
        : 0;
    if (sens == 0) return;
    for (final l in _t('commande_lignes').where((l) => l['commande_id'] == apres['id'])) {
      final pr = _t('produits').where((x) => x['id'] == l['produit_id']).firstOrNull;
      if (pr != null) pr['stock'] = (pr['stock'] as num) + sens * (l['quantite'] as num);
    }
  }

  /// Imite le déclencheur db/momo_soldes.sql : le solde de l'opérateur suit les opérations réussies.
  void _soldeMomo(JsonRow? avant, JsonRow? apres) {
    void applique(JsonRow t, int sens) {
      if (t['statut'] != 'reussi') return;
      final c = _t('momo_comptes').where((x) => x['id'] == t['compte_id']).firstOrNull;
      if (c == null) return;
      final m = (t['montant'] as num) * (t['type'] == 'retrait' ? 1 : -1) * sens;
      c['solde'] = (c['solde'] as num) + m;
    }

    if (avant != null) applique(avant, -1);
    if (apres != null) applique(apres, 1);
  }

  @override
  Future<JsonRow?> upsert(String table, JsonRow row, String key) async {
    _check();
    if (table == 'caisse_sessions' &&
        _t(table).any((x) => x['id'] != row['id'] && x['jour'] == row['jour'] && x['agent_id'] == row['agent_id'])) {
      throw RemoteError('duplicate key value violates unique constraint', '23505');
    }
    final ex = _t(table).where((x) => x[key] == row[key]).firstOrNull;
    final avant = ex == null ? null : {...ex};
    if (ex == null) {
      row = _numero(table, row);
      _t(table).add({...row});
    } else {
      ex.addAll({...row, if (ex.containsKey('ref') && _series.containsKey(table)) 'ref': ex['ref']});
    }
    if (table == 'momo_transactions') _soldeMomo(avant, ex ?? row);
    return {...(ex ?? row)};
  }

  /// Imite db/numeros.sql : la base donne le numéro (ELK-2026-0001…), quel que soit celui envoyé.
  static const _series = {'dossiers': 'ELK', 'commandes': 'CMD', 'locations': 'LOC'};
  bool numeroterParLaBase = false; // désactivé par défaut : les tests existants posent leurs refs
  JsonRow _numero(String table, JsonRow row) {
    final s = _series[table];
    if (s == null || !numeroterParLaBase) return row;
    final rang = _t(table).length + 1;
    return {...row, 'ref': '$s-${DateTime.now().year}-${rang.toString().padLeft(4, '0')}'};
  }

  @override
  Future<JsonRow?> update(String table, String key, Object id, JsonRow patch) async {
    _check();
    final ex = _t(table).where((x) => x[key] == id).firstOrNull;
    final avant = ex == null ? null : {...ex};
    ex?.addAll(patch);
    if (table == 'momo_transactions' && ex != null) _soldeMomo(avant, ex);
    if (table == 'commandes' && ex != null) _stockLivraison(avant!, ex);
    return ex == null ? null : {...ex};
  }

  @override
  Future<dynamic> rpc(String fn) async => _check();

  @override
  Future<void> ping() async => _check();
}
