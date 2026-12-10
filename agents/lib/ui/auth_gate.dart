// Connexion + contrôle du rôle.
// - Session Supabase mémorisée sur le poste → l'agent peut travailler hors ligne.
// - Le rôle vient de rpc('mon_profil') (db/roles.sql) ; hors ligne, du dernier profil connu.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/data_service.dart';
import '../data/erreurs.dart';
import '../data/remote.dart';
import '../profile.dart';
import 'modules.dart';
import 'shell.dart';
import 'theme.dart';

enum _Phase { loading, login, denied, retry, ready }

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.data});
  final DataService data;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  _Phase phase = _Phase.loading;
  Profile? profile;
  String message = '';
  String infoConnexion = ''; // ex. « Votre session a expiré… » affiché sur l'écran de connexion
  String emailConnu = '';
  StreamSubscription<AuthState>? _sub;

  SupabaseClient get _auth => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _sub = _auth.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.signedOut && mounted) setState(() => phase = _Phase.login);
    }, onError: (_) {});
    widget.data.sessionExpiree.addListener(_onSessionExpiree);
    _check();
  }

  @override
  void dispose() {
    _sub?.cancel();
    widget.data.sessionExpiree.removeListener(_onSessionExpiree);
    super.dispose();
  }

  /// La session n'est plus valable (jeton refusé par Supabase) : retour calme à l'écran de connexion,
  /// e-mail déjà rempli. Les saisies en attente restent sur le poste et partiront après la reconnexion.
  void _onSessionExpiree() {
    if (!widget.data.sessionExpiree.value) return;
    widget.data.sessionExpiree.value = false;
    _versConnexion(
      'Votre session a expiré. Reconnectez-vous pour continuer : rien de ce que vous avez saisi n’est perdu.',
    );
  }

  Future<void> _versConnexion(String info) async {
    emailConnu = _auth.auth.currentSession?.user.email ?? emailConnu;
    try {
      await _auth.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // la session locale est effacée de toute façon
    }
    if (mounted) {
      setState(() {
        infoConnexion = info;
        phase = _Phase.login;
      });
    }
  }

  Future<void> _check() async {
    setState(() => phase = _Phase.loading);
    final user = _auth.auth.currentSession?.user;
    if (user == null) return setState(() => phase = _Phase.login);
    emailConnu = user.email ?? emailConnu;

    Profile? p;
    try {
      final j = await widget.data.rpc('mon_profil');
      if (j == null) {
        return _deny(
          "Ce compte n'est relié à aucune fiche employé active.\n"
          "Demande à la direction de l'ajouter dans la table users (même e-mail).",
        );
      }
      p = Profile.fromJson(Map<String, dynamic>.from(j as Map));
      await widget.data.saveProfile(user.id, p.toJson());
    } on RemoteNetworkError {
      widget.data.goOffline();
      final c = await widget.data.cachedProfile(user.id);
      if (c == null) return _deny('Pas de connexion : la première connexion de ce poste doit se faire avec internet.');
      p = Profile.fromJson(c);
    } on RemoteError catch (e) {
      debugPrint('Profil : [${e.code}] ${e.message}');
      if (estSessionExpiree(e.code, e.message)) {
        return _versConnexion('Votre session a expiré. Reconnectez-vous pour continuer.');
      }
      if (e.code == 'PGRST202' || e.message.contains('mon_profil')) {
        return _deny('L’application n’est pas encore prête côté serveur. Prévenez la direction.');
      }
      setState(() {
        message = 'Impossible de vérifier votre compte pour le moment.\nVérifiez la connexion internet puis réessayez.';
        phase = _Phase.retry;
      });
      return;
    }

    if (!modules.any((m) => m.perm != null && p!.can(m.perm!))) {
      return _deny('Aucun module n\'est ouvert pour le rôle « ${p.role} ».');
    }
    setState(() {
      profile = p;
      phase = _Phase.ready;
    });
    unawaited(widget.data.sync().then((_) => widget.data.warmup()));
  }

  void _deny(String m) => setState(() {
    message = m;
    phase = _Phase.denied;
  });

  Future<void> _signOut() async {
    try {
      await _auth.auth.signOut();
    } catch (_) {
      // hors ligne : la session locale est quand même effacée
    }
    if (mounted) {
      setState(() {
        infoConnexion = '';
        phase = _Phase.login;
      });
    }
  }

  @override
  Widget build(BuildContext context) => switch (phase) {
    _Phase.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
    _Phase.login => LoginPage(onLoggedIn: _check, info: infoConnexion, email: emailConnu),
    _Phase.denied => _Centered(
      children: [
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 18),
        OutlinedButton(onPressed: _signOut, child: const Text('Se déconnecter')),
      ],
    ),
    _Phase.retry => _Centered(
      children: [
        const Icon(Icons.wifi_off_rounded, size: 40, color: Elk.slate),
        const SizedBox(height: 12),
        Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
        const SizedBox(height: 18),
        FilledButton(onPressed: _check, child: const Text('Réessayer')),
        const SizedBox(height: 8),
        TextButton(onPressed: _signOut, child: const Text('Changer de compte')),
      ],
    ),
    _Phase.ready => Shell(data: widget.data, profile: profile!, onSignOut: _signOut),
  };
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onLoggedIn, this.info = '', this.email = ''});
  final VoidCallback onLoggedIn;
  final String info; // message calme en haut (ex. session expirée)
  final String email; // pré-rempli
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final _email = TextEditingController(text: widget.email);
  final _pass = TextEditingController();
  bool busy = false;
  String error = '';

  Future<void> _login() async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await Supabase.instance.client.auth
          .signInWithPassword(email: _email.text.trim(), password: _pass.text)
          .timeout(const Duration(seconds: 10));
      widget.onLoggedIn();
    } on AuthRetryableFetchException {
      setState(() => error = 'Pas de connexion internet : impossible de se connecter.');
    } on AuthException catch (e) {
      debugPrint('Connexion : [${e.code}] ${e.message}');
      setState(() => error = _messageConnexion(e));
    } catch (_) {
      setState(() => error = 'Pas de connexion internet : impossible de se connecter.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _messageConnexion(AuthException e) {
    final c = e.code ?? '', m = e.message.toLowerCase();
    if (c == 'invalid_credentials' || m.contains('invalid login')) return 'E-mail ou mot de passe incorrect.';
    if (c == 'email_not_confirmed') return 'Ce compte n’est pas encore activé. Prévenez la direction.';
    if (c == 'user_banned') return 'Ce compte est désactivé. Prévenez la direction.';
    if (c.contains('rate_limit') || m.contains('rate limit')) {
      return 'Trop d’essais. Attendez une minute puis réessayez.';
    }
    return 'Connexion impossible pour le moment. Réessayez dans un instant.';
  }

  @override
  Widget build(BuildContext context) => _Centered(
    children: [
      const _Brand(),
      if (widget.info.isNotEmpty) ...[
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Elk.info.withValues(alpha: .10), borderRadius: BorderRadius.circular(10)),
          child: Text(
            widget.info,
            style: const TextStyle(color: Elk.info, fontWeight: FontWeight.w600),
          ),
        ),
      ],
      const SizedBox(height: 22),
      TextField(
        controller: _email,
        decoration: const InputDecoration(labelText: 'E-mail'),
        autofocus: widget.email.isEmpty,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _pass,
        decoration: const InputDecoration(labelText: 'Mot de passe'),
        obscureText: true,
        autofocus: widget.email.isNotEmpty,
        onSubmitted: (_) => busy ? null : _login(),
      ),
      const SizedBox(height: 18),
      SizedBox(
        width: double.infinity,
        child: FilledButton(onPressed: busy ? null : _login, child: Text(busy ? 'Connexion…' : 'Se connecter')),
      ),
      if (error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(error, style: const TextStyle(color: Elk.crit)),
        ),
    ],
  );
}

class _Brand extends StatelessWidget {
  const _Brand();
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ElikyaLogo(size: 46, onDark: Theme.of(context).brightness == Brightness.dark, subtitle: 'Espace agents'),
  );
}

/// Écrans de connexion / refus : carte blanche sur fond marine (comme le site direction).
class _Centered extends StatelessWidget {
  const _Centered({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Elk.navy2, Elk.navy, Color(0xFF071831)],
        ),
      ),
      child: Center(
        child: SizedBox(
          width: 400,
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 32, 28, 28),
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        ),
      ),
    ),
  );
}
