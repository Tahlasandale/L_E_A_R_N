import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/deck.dart';
import '../models/flashcard.dart';
import '../providers/deck_provider.dart';
import '../theme/catppuccin.dart';
import '../widgets/card_detail_sheet.dart';
import '../widgets/edit_card_modal.dart';
import '../widgets/kawaii_button.dart';
import 'csv_io_modal.dart';

class DeckDetailScreen extends StatefulWidget {
  final Deck deck;

  const DeckDetailScreen({super.key, required this.deck});

  @override
  State<DeckDetailScreen> createState() => _DeckDetailScreenState();
}

class _DeckDetailScreenState extends State<DeckDetailScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showAddCardDialog() {
    final frontController = TextEditingController();
    final backController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: const Text('Nouvelle Carte 🃏', style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: frontController,
              maxLines: 1,
              style: const TextStyle(color: Catppuccin.text),
              decoration: const InputDecoration(
                labelText: 'Question (sur une seule ligne)',
                labelStyle: TextStyle(color: Catppuccin.overlay),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: backController,
              maxLines: 1,
              style: const TextStyle(color: Catppuccin.text),
              decoration: const InputDecoration(
                labelText: 'Réponse (sur une seule ligne)',
                labelStyle: TextStyle(color: Catppuccin.overlay),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: Catppuccin.overlay)),
          ),
          KawaiiButton(
            height: 42,
            width: 120,
            onPressed: () async {
              final front = frontController.text.trim();
              final back = backController.text.trim();
              if (front.isNotEmpty && back.isNotEmpty) {
                final provider = Provider.of<DeckProvider>(context, listen: false);
                await provider.addCard(
                  deck: widget.deck,
                  front: front,
                  back: back,
                );
                if (ctx.mounted) Navigator.pop(ctx);
              }
            },
            child: const Text('Ajouter ⚡'),
          ),
        ],
      ),
    );
  }

  void _showEditCardDialog(Flashcard card) {
    EditCardModal.show(
      context,
      initialFront: card.front,
      initialBack: card.back,
      onSave: (front, back) async {
        card.front = front;
        card.back = back;
        final provider = Provider.of<DeckProvider>(context, listen: false);
        await provider.updateCard(card);
      },
    );
  }

  void _showRenameDeckDialog(Deck deck) {
    final controller = TextEditingController(text: deck.name);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: const Text('Renommer le paquet ✏️', style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Catppuccin.text),
          decoration: const InputDecoration(
            labelText: 'Nouveau nom du paquet',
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
            width: 120,
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isNotEmpty && newName != deck.name) {
                final provider = Provider.of<DeckProvider>(context, listen: false);
                final success = await provider.renameDeck(deck, newName);
                if (ctx.mounted && mounted) {
                  Navigator.pop(ctx);
                  if (!success) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        backgroundColor: Catppuccin.red,
                        content: Text('Un paquet avec ce nom existe déjà !', style: TextStyle(color: Catppuccin.crust, fontWeight: FontWeight.bold)),
                      ),
                    );
                  }
                }
              } else {
                Navigator.pop(ctx);
              }
            },
            child: const Text('Enregistrer 💾'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final deckProvider = Provider.of<DeckProvider>(context);
    final currentDeck = deckProvider.decks.firstWhere(
      (d) => d.id == widget.deck.id,
      orElse: () => widget.deck,
    );

    final cards = currentDeck.allCards.where((c) {
      if (_searchQuery.isEmpty) return true;
      return c.front.toLowerCase().contains(_searchQuery) ||
          c.back.toLowerCase().contains(_searchQuery);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _showRenameDeckDialog(currentDeck),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    currentDeck.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w900, color: Catppuccin.sky),
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.edit_outlined, size: 18, color: Catppuccin.overlay),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined, color: Catppuccin.sky),
            tooltip: 'Renommer le paquet (✏️)',
            onPressed: () => _showRenameDeckDialog(currentDeck),
          ),
          IconButton(
            icon: const Icon(Icons.file_download_outlined, color: Catppuccin.sky),
            tooltip: 'Importer CSV (📥)',
            onPressed: () => CsvIoModal.showImportModal(context, currentDeck),
          ),
          IconButton(
            icon: const Icon(Icons.file_upload_outlined, color: Catppuccin.blue),
            tooltip: 'Exporter CSV (📤)',
            onPressed: () => CsvIoModal.showExportModal(context, currentDeck),
          ),
        ],
      ),
      body: Column(
        children: [
          // Bandeau FSRS du paquet (Nouvelles / En cours / Matures)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Builder(
              builder: (context) {
                final deckCards = currentDeck.allCards;
                final newCount = deckCards.where((c) => c.reps == 0).length;
                final matureCount = deckCards.where((c) => c.reps > 0 && c.interval >= 21).length;
                final learningCount = deckCards.length - newCount - matureCount;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Wrap(
                      spacing: 6,
                      children: [
                        _buildSummaryChip('Nouvelles: $newCount', Catppuccin.blue),
                        _buildSummaryChip('En cours: $learningCount', Catppuccin.mauve),
                        _buildSummaryChip('Matures: $matureCount', Catppuccin.green),
                      ],
                    ),
                    Text(
                      '${cards.length} carte${cards.length > 1 ? 's' : ''}',
                      style: const TextStyle(color: Catppuccin.overlay, fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                  ],
                );
              },
            ),
          ),
          // Barre de recherche
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
            child: TextField(
              controller: _searchController,
              style: const TextStyle(color: Catppuccin.text),
              decoration: InputDecoration(
                hintText: 'Rechercher une carte...',
                hintStyle: const TextStyle(color: Catppuccin.overlay),
                prefixIcon: const Icon(Icons.search, color: Catppuccin.sky),
                filled: true,
                fillColor: Catppuccin.mantle,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: const BorderSide(color: Catppuccin.surface0, width: 2),
                ),
              ),
            ),
          ),
          Expanded(
            child: cards.isEmpty
                ? Center(
                    child: Text(
                      _searchQuery.isEmpty
                          ? 'Ce paquet est vide.\nAppuie sur (+) pour ajouter une carte !'
                          : 'Aucun résultat trouvé.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Catppuccin.overlay, fontSize: 14),
                    ),
                  )
                : ListView.builder(
                    itemCount: cards.length,
                    padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                    itemBuilder: (context, index) {
                      final card = cards[index];

                      return Dismissible(
                        key: ValueKey(card.id),
                        direction: DismissDirection.startToEnd,
                        background: Container(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.only(left: 20),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: Catppuccin.red,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(Icons.delete, color: Catppuccin.crust),
                        ),
                        onDismissed: (_) {
                          HapticFeedback.lightImpact();
                          deckProvider.deleteCard(card.id);
                        },
                        child: Card(
                          color: Catppuccin.mantle,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: const BorderSide(color: Catppuccin.surface0, width: 2),
                          ),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          child: ListTile(
                            onTap: () => _openCardInspector(card, deckProvider),
                            title: Text(
                              card.front,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Catppuccin.text),
                            ),
                            subtitle: Text(
                              card.back,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Catppuccin.sky),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildCardMaturityPill(card),
                                IconButton(
                                  icon: const Icon(Icons.edit, size: 20, color: Catppuccin.overlay),
                                  onPressed: () => _showEditCardDialog(card),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: Catppuccin.blue,
        foregroundColor: Catppuccin.crust,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        onPressed: _showAddCardDialog,
        child: const Icon(Icons.add, size: 28),
      ),
    );
  }

  Widget _buildSummaryChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.65), width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Widget _buildCardMaturityPill(Flashcard card) {
    final String label;
    final Color color;
    if (card.reps == 0) {
      label = 'Nouvelle';
      color = Catppuccin.blue;
    } else if (card.interval >= 21) {
      label = '${card.interval.round()}j';
      color = Catppuccin.green;
    } else if (card.interval >= 1) {
      label = '${card.interval.round()}j';
      color = Catppuccin.mauve;
    } else {
      label = 'À revoir';
      color = Catppuccin.red;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  void _openCardInspector(Flashcard card, DeckProvider deckProvider) {
    CardDetailSheet.show(
      context,
      card: card,
      onEdit: () => _showEditCardDialog(card),
      onSkipTomorrow: () async {
        await deckProvider.skipCardToTomorrow(card);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Catppuccin.mantle,
              content: Text(
                '⏰ Carte reportée à demain !',
                style: TextStyle(color: Catppuccin.peach, fontWeight: FontWeight.bold),
              ),
            ),
          );
        }
      },
      onResetFsrs: () => _confirmResetFsrs(card, deckProvider),
    );
  }

  void _confirmResetFsrs(Flashcard card, DeckProvider deckProvider) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Catppuccin.mantle,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text(
          'Réinitialiser FSRS ?',
          style: TextStyle(color: Catppuccin.red, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'Les répétitions, la stabilité, la difficulté et l\'historique d\'oublis de cette carte seront remis à zéro.',
          style: TextStyle(color: Catppuccin.subtext, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: Catppuccin.overlay)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await deckProvider.resetCardFsrs(card);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    backgroundColor: Catppuccin.mantle,
                    content: Text(
                      '🔄 Statistiques FSRS réinitialisées.',
                      style: TextStyle(color: Catppuccin.sky, fontWeight: FontWeight.bold),
                    ),
                  ),
                );
              }
            },
            child: const Text('Réinitialiser', style: TextStyle(color: Catppuccin.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
