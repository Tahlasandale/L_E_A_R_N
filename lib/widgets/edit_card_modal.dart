import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/catppuccin.dart';
import 'kawaii_button.dart';

/// Modale unifiée et réutilisable pour modifier une flashcard à la volée
/// (ReviewScreen, QcmScreen, DeckDetailScreen, Boss Duel).
/// Gère proprement le cycle de vie et le `dispose()` des `TextEditingController`.
class EditCardModal extends StatefulWidget {
  final String initialFront;
  final String initialBack;
  final bool isReversedDisplay;
  final Future<void> Function(String front, String back) onSave;

  const EditCardModal({
    super.key,
    required this.initialFront,
    required this.initialBack,
    this.isReversedDisplay = false,
    required this.onSave,
  });

  static Future<bool?> show(
    BuildContext context, {
    required String initialFront,
    required String initialBack,
    bool isReversedDisplay = false,
    required Future<void> Function(String front, String back) onSave,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => EditCardModal(
        initialFront: initialFront,
        initialBack: initialBack,
        isReversedDisplay: isReversedDisplay,
        onSave: onSave,
      ),
    );
  }

  @override
  State<EditCardModal> createState() => _EditCardModalState();
}

class _EditCardModalState extends State<EditCardModal> {
  late final TextEditingController _frontController;
  late final TextEditingController _backController;
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _frontController = TextEditingController(text: widget.initialFront);
    _backController = TextEditingController(text: widget.initialBack);
  }

  @override
  void dispose() {
    _frontController.dispose();
    _backController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final front = _frontController.text.trim();
    final back = _backController.text.trim();
    if (front.isEmpty || back.isEmpty) {
      setState(() {
        _errorText = 'Le recto et le verso ne peuvent pas être vides !';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    HapticFeedback.lightImpact();
    await widget.onSave(front, back);
    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Catppuccin.mantle,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Row(
        children: [
          Text('✏️ ', style: TextStyle(fontSize: 22)),
          Text(
            'Modifier la carte',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Catppuccin.sky,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.isReversedDisplay) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Catppuccin.mauve.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Catppuccin.mauve.withValues(alpha: 0.5)),
                ),
                child: const Text(
                  '🔄 Affichée en sens inversé durant cette session',
                  style: TextStyle(
                    color: Catppuccin.mauve,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _frontController,
              minLines: 1,
              maxLines: 4,
              style: const TextStyle(color: Catppuccin.text),
              decoration: InputDecoration(
                labelText: 'Recto (Question)',
                labelStyle: const TextStyle(color: Catppuccin.overlay),
                filled: true,
                fillColor: Catppuccin.surface0,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Catppuccin.surface1),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Catppuccin.sky, width: 2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _backController,
              minLines: 1,
              maxLines: 4,
              style: const TextStyle(color: Catppuccin.text),
              decoration: InputDecoration(
                labelText: 'Verso (Réponse)',
                labelStyle: const TextStyle(color: Catppuccin.overlay),
                filled: true,
                fillColor: Catppuccin.surface0,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Catppuccin.surface1),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Catppuccin.sky, width: 2),
                ),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorText!,
                style: const TextStyle(
                  color: Catppuccin.red,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Annuler', style: TextStyle(color: Catppuccin.subtext)),
        ),
        KawaiiButton(
          height: 42,
          width: 135,
          onPressed: _isSaving ? null : _submit,
          child: const Text('Enregistrer 💾'),
        ),
      ],
    );
  }
}
