import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/functions_client.dart';
import '../../widgets/ui.dart';

class RatingScreen extends StatefulWidget {
  const RatingScreen({super.key, required this.missionId});

  final String missionId;

  @override
  State<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends State<RatingScreen> {
  int _stars = 5;
  final _review = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _review.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _loading = true);
    try {
      await context.read<FunctionsClient>().call('rateMission', {
        'missionId': widget.missionId,
        'rating': _stars,
        'review': _review.text.trim(),
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Votre avis')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Comment s’est passée l’intervention ?',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 18),
            RatingStars(
              value: _stars.toDouble(),
              size: 36,
              onChanged: (v) => setState(() => _stars = v),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _review,
              maxLines: 4,
              decoration:
                  const InputDecoration(labelText: 'Commentaire, facultatif'),
            ),
            const SizedBox(height: 16),
            GdButton(
                label: 'Publier l’avis', loading: _loading, onPressed: _send),
          ],
        ),
      ),
    );
  }
}
