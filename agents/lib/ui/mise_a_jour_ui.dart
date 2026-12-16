// Bandeau « Nouvelle version disponible » + fenêtre de mise à jour (téléchargement, installation).
// Depuis la 1.8.1 elle s'installe aussi toute seule (MiseAJourAuto, en bas) : au démarrage, ou poste inactif.
// Jamais au milieu d'une saisie.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/data_service.dart';
import '../data/mise_a_jour.dart';
import '../version.dart';
import 'theme.dart';

class BandeauMiseAJour extends StatelessWidget {
  const BandeauMiseAJour({super.key, required this.maj, required this.data});
  final MiseAJour maj;
  final DataService data;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Manifeste?>(
    valueListenable: maj.disponible,
    builder: (context, m, _) {
      if (m == null) return const SizedBox.shrink();
      return Material(
        color: Elk.accent.withValues(alpha: .16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.system_update_alt, color: Elk.accentText),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Une nouvelle version de l’application est prête (${m.version}).',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              FilledButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => FenetreMiseAJour(maj: maj, manifeste: m, data: data),
                ),
                icon: const Icon(Icons.download),
                label: const Text('Mettre à jour maintenant'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class FenetreMiseAJour extends StatefulWidget {
  const FenetreMiseAJour({super.key, required this.maj, required this.manifeste, required this.data});
  final MiseAJour maj;
  final Manifeste manifeste;
  final DataService data;
  @override
  State<FenetreMiseAJour> createState() => _FenetreMiseAJourState();
}

class _FenetreMiseAJourState extends State<FenetreMiseAJour> {
  String etape = 'pret'; // pret | telechargement | installation | erreur
  double progres = 0;
  String? erreur;

  Future<void> _go() async {
    setState(() {
      etape = 'telechargement';
      progres = 0;
      erreur = null;
    });
    try {
      // d'abord envoyer ce qui attend sur le poste (rien n'est perdu de toute façon : les données restent)
      await widget.data.sync().timeout(const Duration(seconds: 20), onTimeout: () {});
      final f = await widget.maj.telecharger(
        widget.manifeste,
        Directory.systemTemp,
        (p) => mounted ? setState(() => progres = p) : null,
      );
      if (!mounted) return;
      setState(() => etape = 'installation');
      await Future<void>.delayed(const Duration(milliseconds: 1200)); // le temps de lire le message
      await widget.maj.installer(f);
    } catch (e) {
      if (mounted) {
        setState(() {
          etape = 'erreur';
          // nos propres messages sont déjà en français ; le reste (réseau…) reste dans le journal
          final t = '$e'.replaceFirst('Exception: ', '');
          debugPrint('Mise à jour : $e');
          erreur = t.startsWith('le fichier') || t.startsWith('téléchargement')
              ? t
              : 'le téléchargement n’a pas abouti';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).hintColor;
    return AlertDialog(
      title: Text('Mettre à jour l’application (${widget.manifeste.version})'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Version actuelle : $versionApp  →  nouvelle : ${widget.manifeste.version}',
              style: TextStyle(color: muted),
            ),
            if (widget.manifeste.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Ce qui change :', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(widget.manifeste.notes.trim()),
            ],
            const SizedBox(height: 16),
            if (etape == 'pret')
              Text(
                'Pendant la mise à jour, l’application se ferme puis se rouvre toute seule (environ une minute). '
                'Vos saisies sont gardées.',
                style: TextStyle(color: muted),
              ),
            if (etape == 'telechargement') ...[
              Text('Téléchargement… ${(progres * 100).round()} %', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: progres == 0 ? null : progres),
            ],
            if (etape == 'installation')
              const Text(
                'Installation… l’application va se fermer et se rouvrir toute seule.',
                style: TextStyle(fontWeight: FontWeight.w700, color: Elk.ok),
              ),
            if (etape == 'erreur')
              Text(
                'La mise à jour n’a pas pu se faire : $erreur.\nVérifiez la connexion internet puis réessayez.',
                style: const TextStyle(color: Elk.crit),
              ),
          ],
        ),
      ),
      actions: [
        if (etape == 'pret' || etape == 'erreur')
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Plus tard')),
        if (etape == 'pret' || etape == 'erreur')
          FilledButton(onPressed: _go, child: Text(etape == 'erreur' ? 'Réessayer' : 'Mettre à jour maintenant')),
      ],
    );
  }
}

/// Mise à jour AUTOMATIQUE (depuis la 1.8.1) : plus besoin que l'agent clique.
/// - Au démarrage : si une version plus récente est publiée, elle s'installe avant tout (≈ 1 minute),
///   puis l'application se rouvre toute seule.
/// - Application ouverte : la version trouvée (vérification toutes les 3 h, shell.dart) s'installe dès que
///   le poste est resté [inactivite] sans clic ni touche, et sans fenêtre de saisie ouverte.
///   Le bandeau « Mettre à jour maintenant » reste pour qui veut le faire tout de suite.
/// Jamais au milieu d'une saisie ; les saisies en attente sont envoyées avant, et restent sur le poste sinon.
/// En cas d'échec (pas de réseau…), l'application continue normalement : on réessaiera au prochain démarrage.
class MiseAJourAuto extends StatefulWidget {
  const MiseAJourAuto({
    super.key,
    required this.maj,
    required this.data,
    required this.child,
    this.inactivite = const Duration(minutes: 10),
    this.attenteDemarrage = const Duration(seconds: 8),
  });
  final MiseAJour maj;
  final DataService data;
  final Widget child;
  final Duration inactivite; // sans clic ni touche avant d'installer, application ouverte
  final Duration attenteDemarrage; // au démarrage, on n'attend pas plus le serveur des versions
  @override
  State<MiseAJourAuto> createState() => _MiseAJourAutoState();
}

class _MiseAJourAutoState extends State<MiseAJourAuto> {
  String phase = 'verification'; // verification | app | installation
  double progres = 0;
  bool _dejaEssaye = false; // un seul essai automatique par lancement
  Timer? _calme;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_touche);
    _demarrage();
  }

  @override
  void dispose() {
    _calme?.cancel();
    HardwareKeyboard.instance.removeHandler(_touche);
    super.dispose();
  }

  Future<void> _demarrage() async {
    await widget.maj.verifier().timeout(widget.attenteDemarrage, onTimeout: () => null);
    if (!mounted) return;
    final m = widget.maj.disponible.value;
    if (m != null) return _installer(m);
    setState(() => phase = 'app');
    _actif();
  }

  bool _touche(KeyEvent _) {
    _actif();
    return false; // la touche continue son chemin normalement
  }

  /// Le poste vient d'être utilisé : on repart pour [inactivite].
  void _actif() {
    _calme?.cancel();
    _calme = Timer(widget.inactivite, _posteCalme);
  }

  void _posteCalme() {
    final m = widget.maj.disponible.value;
    if (!mounted || phase != 'app' || m == null || _dejaEssaye) return;
    // une fenêtre (saisie, facture…) est ouverte par-dessus : on attend qu'elle soit fermée
    if (Navigator.maybeOf(context)?.canPop() ?? false) return _actif();
    _installer(m);
  }

  Future<void> _installer(Manifeste m) async {
    _dejaEssaye = true;
    setState(() {
      phase = 'installation';
      progres = 0;
    });
    try {
      // d'abord envoyer ce qui attend sur le poste (rien n'est perdu de toute façon : les données restent)
      await widget.data.sync().timeout(const Duration(seconds: 20), onTimeout: () {});
      final f = await widget.maj.telecharger(
        m,
        Directory.systemTemp,
        (p) => mounted ? setState(() => progres = p) : null,
      );
      await widget.maj.installer(f); // l'application se ferme ; l'installeur la rouvre à jour
    } catch (e) {
      debugPrint('Mise à jour automatique : $e');
      if (mounted) setState(() => phase = 'app'); // on continue ; le bandeau reste
      _actif();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (phase == 'app') {
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _actif(),
        onPointerSignal: (_) => _actif(),
        onPointerHover: (_) => _actif(),
        child: widget.child,
      );
    }
    final m = widget.maj.disponible.value;
    return Scaffold(
      backgroundColor: Elk.navy,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ElikyaLogo(onDark: true),
                const SizedBox(height: 28),
                if (phase == 'verification')
                  const CircularProgressIndicator(color: Elk.accent)
                else ...[
                  Text(
                    'Mise à jour de l’application${m == null ? '' : ' (${m.version})'}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 14),
                  LinearProgressIndicator(value: progres == 0 ? null : progres, color: Elk.accent),
                  const SizedBox(height: 10),
                  Text(
                    progres < 1
                        ? 'Téléchargement… ${(progres * 100).round()} %'
                        : 'Installation… l’application va se rouvrir toute seule.',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Environ une minute. Vos saisies sont gardées.',
                    style: TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
