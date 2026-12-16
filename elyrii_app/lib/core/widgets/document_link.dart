import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class DocumentLink extends StatelessWidget {
  const DocumentLink(this.url, {super.key});
  final Uri url;

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Impossible d’ouvrir le document. Réessaie.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => _open(context),
    child: const Text('Lire le document complet'),
  );
}
