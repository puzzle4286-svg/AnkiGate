import 'package:flutter/material.dart';

import 'native.dart';

/// Chained dropdowns for AnkiDroid's deck tree: Deck › Subdeck › …
///
/// Each level after the first starts with "Parent deck", which studies the deck
/// above it including all of its subdecks. That is also the default, so picking
/// "Mandarin" studies all of Mandarin until a subdeck like "nǐ hǎo" is chosen.
class DeckPicker extends StatelessWidget {
  const DeckPicker({
    super.key,
    required this.decks,
    required this.selectedId,
    required this.onSelected,
  });

  final List<Deck> decks;
  final int selectedId;
  final ValueChanged<Deck> onSelected;

  static const _parent = '\u0000parent';
  static const _separator = '::';

  @override
  Widget build(BuildContext context) {
    final byName = {for (final d in decks) d.name: d};
    final selected = decks.where((d) => d.id == selectedId).firstOrNull;
    final path = selected?.name.split(_separator) ?? <String>[];

    final fields = <Widget>[];
    // Level 0: top-level decks. Level n: children of the deck chosen at level n-1.
    for (var level = 0; ; level++) {
      final parentName = level == 0 ? null : path.take(level).join(_separator);
      final options = _children(parentName, level);
      if (options.isEmpty) break;

      final chosen = level < path.length ? path.take(level + 1).join(_separator) : null;
      final value = level == 0 ? chosen : (chosen ?? _parent);
      final parent = parentName == null ? null : byName[parentName];

      fields.add(
        DropdownButtonFormField<String>(
          key: ValueKey('deck-$level-$value-${options.length}'),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: level == 0 ? 'Deck' : 'Subdeck',
            border: const OutlineInputBorder(),
          ),
          hint: const Text('Choose a deck'),
          items: [
            if (parent != null)
              DropdownMenuItem(
                value: _parent,
                child: _DeckRow(name: 'Parent deck', due: parent.due, emphasise: true),
              ),
            for (final d in options)
              DropdownMenuItem(
                value: d.name,
                child: _DeckRow(name: d.name.split(_separator).last, due: d.due),
              ),
          ],
          onChanged: (v) {
            if (v == null) return;
            final deck = v == _parent ? parent : byName[v];
            if (deck != null) onSelected(deck);
          },
        ),
      );

      // Stop when "Parent deck" is chosen at this level, or nothing is chosen yet.
      if (value == null || value == _parent) break;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < fields.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          fields[i],
        ],
      ],
    );
  }

  /// Decks directly below [parentName] (top-level decks when it is null).
  List<Deck> _children(String? parentName, int level) => decks.where((d) {
    final parts = d.name.split(_separator);
    if (parts.length != level + 1) return false;
    return parentName == null || d.name.startsWith('$parentName$_separator');
  }).toList();
}

class _DeckRow extends StatelessWidget {
  const _DeckRow({required this.name, required this.due, this.emphasise = false});

  final String name;
  final int due;
  final bool emphasise;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            name,
            overflow: TextOverflow.ellipsis,
            style: emphasise ? const TextStyle(fontStyle: FontStyle.italic) : null,
          ),
        ),
        // Unknown (Anki closed): no count rather than an old one.
        if (due >= 0) ...[
          const SizedBox(width: 12),
          Text(
            '$due due',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}
