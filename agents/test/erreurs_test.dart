// Aucun message technique à l'écran ; session expirée = retour à la connexion, rien n'est perdu.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:elikya_agents/data/data_service.dart';
import 'package:elikya_agents/data/erreurs.dart';
import 'package:elikya_agents/data/local_db.dart';
import 'package:elikya_agents/data/remote.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_remote.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('messages clairs, jamais le texte technique', () {
    const technique = 'Invalid Refresh Token: Refresh Token Not Found';
    expect(estSessionExpiree('refresh_token_not_found', technique), isTrue);
    expect(estSessionExpiree('PGRST301', 'JWT expired'), isTrue);
    expect(estSessionExpiree('23505', 'duplicate key'), isFalse);
    expect(messageClair('refresh_token_not_found', technique), isNot(contains('Token')));
    expect(messageClair('23505', 'duplicate key value violates unique constraint "x"'), contains('existe déjà'));
    expect(messageClair('42501', 'new row violates row-level security policy'), contains('pas le droit'));
    expect(
      messageClair('', 'quelque chose de bizarre'),
      'Une erreur est survenue. Réessayez ; si cela continue, prévenez la direction.',
    );
  });

  group('session expirée', () {
    late FakeRemote remote;
    late DataService data;
    setUp(() {
      remote = FakeRemote();
      data = DataService(LocalDb(NativeDatabase.memory()), remote, probeEvery: const Duration(hours: 1));
    });
    tearDown(() async {
      data.dispose();
      await data.local.close();
    });

    test('la saisie est gardée sur le poste, le retour à la connexion est demandé', () async {
      remote.sessionMorte = true;
      final r = await data.insert('clients', {'nom': 'Client du matin', 'type': 'particulier'});
      expect(r.ok, isTrue, reason: 'pas d’erreur montrée à l’agent');
      expect(r.offline, isTrue);
      expect(data.sessionExpiree.value, isTrue);
      expect(data.status.value.pending, 1);

      // la synchro ne jette rien tant que la session est morte
      await data.sync();
      expect(data.status.value.pending, 1);
      expect(data.status.value.failed, 0);

      // reconnecté : la saisie part
      remote.sessionMorte = false;
      await data.sync();
      expect(data.status.value.pending, 0);
      expect(remote.server['clients']!.where((c) => c['nom'] == 'Client du matin'), hasLength(1));
    });

    test('lecture : la copie du poste s’affiche au lieu d’une erreur', () async {
      await data.warmup();
      remote.sessionMorte = true;
      final r = await data.select('devises', const Query(orderBy: 'id'));
      expect(r.error, isNull);
      expect(r.data, isNotEmpty);
      expect(data.sessionExpiree.value, isTrue);
    });

    test('refus de la base : message clair, code conservé', () async {
      final r = await data.insert('devises', {'id': 1, 'code': 'USD'}); // doublon
      expect(r.ok, isFalse);
      expect(r.code, '23505');
      expect(r.error, isNot(contains('duplicate')));
    });
  });
}
