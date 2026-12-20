import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/deck.dart';
import '../providers/deck_provider.dart';
import '../theme/catppuccin.dart';
import '../widgets/kawaii_button.dart';
import 'deck_detail_screen.dart';

class _DeckStackTheme {
  final Color bg;
  final Color border;
  final Color accent;
  const _DeckStackTheme(this.bg, this.border, this.accent);
}

const List<_DeckStackTheme> _kDeckStackThemes = [
  _DeckStackTheme(Color(0xFF1B2234), Color(0xFF4E6AA8), Catppuccin.blue),
  _DeckStackTheme(Color(0xFF18262E), Color(0xFF4B8696), Catppuccin.sky),
  _DeckStackTheme(Color(0xFF262033), Color(0xFF6E579C), Catppuccin.mauve),
  _DeckStackTheme(Color(0xFF1A2925), Color(0xFF4B8269), Catppuccin.green),
  _DeckStackTheme(Color(0xFF2B221D), Color(0xFF8C6249), Catppuccin.peach),
  _DeckStackTheme(Color(0xFF2A1D28), Color(0xFF874D66), Catppuccin.pink),
];

class DeckManagerScreen extends StatelessWidget {
  const DeckManagerScreen({super.key});

  void _showCreateDeckDialog(BuildContext context) {
    final controller = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: const Text('Nouveau Paquet 📚', style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Catppuccin.text),
          decoration: const InputDecoration(
            labelText: 'Nom du paquet (ex: Trigonométrie, Kanji...)',
            labelStyle: TextStyle(color: Catppuccin.overlay),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: Catppuccin.overlay)),
          ),
          KawaiiButton(
            height: 42,
            width: 110,
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                final provider = Provider.of<DeckProvider>(context, listen: false);
                await provider.createDeck(name);
                if (context.mounted) Navigator.pop(ctx);
              }
            },
            child: const Text('Créer ⚡'),
          ),
        ],
      ),
    );
  }

  void _showDeleteDeckDialog(BuildContext context, Deck deck) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: const Text('Supprimer le paquet ?', style: TextStyle(color: Catppuccin.red, fontWeight: FontWeight.bold)),
        content: Text(
          'Attention : toutes les cartes du paquet "${deck.name}" seront définitivement supprimées.',
          style: const TextStyle(color: Catppuccin.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: Catppuccin.overlay)),
          ),
          TextButton(
            onPressed: () async {
              HapticFeedback.lightImpact();
              final provider = Provider.of<DeckProvider>(context, listen: false);
              await provider.deleteDeck(deck.id);
              if (context.mounted) Navigator.pop(ctx);
            },
            child: const Text('Supprimer 🗑️', style: TextStyle(color: Catppuccin.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showEditDeckDialog(BuildContext context, Deck deck) {
    final controller = TextEditingController(text: deck.name);
    bool isActive = deck.isActive;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            backgroundColor: Catppuccin.mantle,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            title: const Text('Modifier le Paquet ✏️', style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller,
                    style: const TextStyle(color: Catppuccin.text),
                    decoration: const InputDecoration(
                      labelText: 'Nom du paquet',
                      labelStyle: TextStyle(color: Catppuccin.overlay),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Paquet Actif', style: TextStyle(color: Catppuccin.text, fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: const Text('Inclus dans les révisions du tableau de bord', style: TextStyle(color: Catppuccin.overlay, fontSize: 12)),
                    value: isActive,
                    activeThumbColor: Catppuccin.green,
                    onChanged: (val) => setState(() => isActive = val),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Annuler', style: TextStyle(color: Catppuccin.overlay)),
              ),
              KawaiiButton(
                height: 42,
                width: 130,
                onPressed: () async {
                  final newName = controller.text.trim();
                  if (newName.isEmpty) return;

                  final provider = Provider.of<DeckProvider>(context, listen: false);

                  // Renommer si changé
                  if (newName != deck.name) {
                    final success = await provider.renameDeck(deck, newName);
                    if (!success && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          backgroundColor: Catppuccin.red,
                          content: Text('Un paquet avec ce nom existe déjà !', style: TextStyle(color: Catppuccin.crust, fontWeight: FontWeight.bold)),
                        ),
                      );
                      return;
                    }
                  }

                  // Basculer statut actif si changé
                  if (isActive != deck.isActive) {
                    await provider.toggleDeckActive(deck);
                  }

                  if (context.mounted) Navigator.pop(ctx);
                },
                child: const Text('Enregistrer 💾'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _toggleDeckActive(BuildContext context, Deck deck) async {
    HapticFeedback.lightImpact();
    final provider = Provider.of<DeckProvider>(context, listen: false);
    await provider.toggleDeckActive(deck);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Catppuccin.mantle,
          duration: const Duration(seconds: 1),
          content: Text(
            deck.isActive
                ? '✅ "${deck.name}" est maintenant ACTIF !'
                : '💤 "${deck.name}" est maintenant INACTIF (exclu des rappels & de l\'accueil).',
            style: TextStyle(
              color: deck.isActive ? Catppuccin.green : Catppuccin.overlay,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final deckProvider = Provider.of<DeckProvider>(context);
    final decks = deckProvider.decks;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Mes Paquets 📚',
          style: TextStyle(fontWeight: FontWeight.w900, color: Catppuccin.sky),
        ),
      ),
      body: decks.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('(*^‿^*)', style: TextStyle(fontSize: 42, color: Catppuccin.sky)),
                  const SizedBox(height: 16),
                  const Text(
                    'Aucun paquet pour le moment !',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Catppuccin.text),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Crée ton premier paquet pour y ajouter des flashcards.',
                    style: TextStyle(color: Catppuccin.overlay, fontSize: 13),
                  ),
                  const SizedBox(height: 24),
                  KawaiiButton(
                    width: 220,
                    onPressed: () => _showCreateDeckDialog(context),
                    child: const Text('➕ Créer un paquet'),
                  ),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: List.generate(decks.length, (index) {
                  final deck = decks[index];
                  final dueCount = deckProvider.getDueCardsCountForDeck(deck);
                  final totalCount = deck.allCards.length;
                  final isLast = index == decks.length - 1;
                  final theme = _kDeckStackThemes[index % _kDeckStackThemes.length];
                  final bg = deck.isActive ? theme.bg : const Color(0xFF15151E);
                  final border = deck.isActive ? theme.border : const Color(0xFF282838);
                  final accent = deck.isActive ? theme.accent : Catppuccin.overlay;

                  final trimmedName = deck.name.trim();
                  final monogram = trimmedName.isEmpty
                      ? '📚'
                      : trimmedName
                          .substring(0, math.min(2, trimmedName.length))
                          .toUpperCase();

                  final subtitle = deck.isActive
                      ? '$totalCount cartes • $dueCount dus'
                      : '$totalCount cartes • Inactif';

                  return Align(
                    alignment: Alignment.topCenter,
                    heightFactor: isLast ? 1.0 : 0.78,
                    child: Opacity(
                      opacity: deck.isActive ? 1.0 : 0.75,
                      child: Container(
                        height: 112,
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: border, width: 1.8),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              offset: const Offset(0, -8),
                              blurRadius: 18,
                            ),
                          ],
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(28),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => DeckDetailScreen(deck: deck),
                                ),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 16, 10, 16),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: Catppuccin.crust.withValues(alpha: 0.75),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: border, width: 1.2),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      monogram,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                        color: accent,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          deck.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w900,
                                            color: deck.isActive
                                                ? Catppuccin.text
                                                : Catppuccin.subtext,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: deck.isActive
                                                ? Catppuccin.subtext
                                                : Catppuccin.overlay,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    constraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 34,
                                    ),
                                    padding: EdgeInsets.zero,
                                    iconSize: 19,
                                    icon: Icon(Icons.edit_outlined, color: accent),
                                    tooltip: 'Modifier / Renommer le paquet',
                                    onPressed: () => _showEditDeckDialog(context, deck),
                                  ),
                                  IconButton(
                                    constraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 34,
                                    ),
                                    padding: EdgeInsets.zero,
                                    iconSize: 19,
                                    icon: Icon(
                                      deck.isActive
                                          ? Icons.visibility
                                          : Icons.visibility_off,
                                      color: deck.isActive ? accent : Catppuccin.overlay,
                                    ),
                                    tooltip: deck.isActive
                                        ? 'Rendre inactif'
                                        : 'Rendre actif',
                                    onPressed: () => _toggleDeckActive(context, deck),
                                  ),
                                  IconButton(
                                    constraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 34,
                                    ),
                                    padding: EdgeInsets.zero,
                                    iconSize: 19,
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Catppuccin.overlay,
                                    ),
                                    tooltip: 'Supprimer le paquet',
                                    onPressed: () => _showDeleteDeckDialog(context, deck),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(top: 7),
                                    child: Icon(
                                      Icons.chevron_right,
                                      color: accent,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: Catppuccin.blue,
        foregroundColor: Catppuccin.crust,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        onPressed: () => _showCreateDeckDialog(context),
        child: const Icon(Icons.add, size: 28),
      ),
    );
  }
}
