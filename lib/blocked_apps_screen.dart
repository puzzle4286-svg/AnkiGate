import 'package:flutter/material.dart';

import 'native.dart';

/// Pick which apps need cards answered before they open.
class BlockedAppsScreen extends StatefulWidget {
  const BlockedAppsScreen({
    super.key,
    required this.apps,
    required this.blocked,
    required this.onChanged,
  });

  final List<AppInfo> apps;
  final Set<String> blocked;
  final ValueChanged<Set<String>> onChanged;

  @override
  State<BlockedAppsScreen> createState() => _BlockedAppsScreenState();
}

class _BlockedAppsScreenState extends State<BlockedAppsScreen> {
  late Set<String> _blocked = {...widget.blocked};
  late final List<AppInfo> _order = _sorted();
  String _query = '';

  /// System apps (settings, system tools, utilities) are hidden unless this is on;
  /// blocked ones always show.
  bool _showSystem = false;

  /// Blocked apps first, then alphabetical. Fixed when the screen opens, so rows
  /// don't jump around while ticking.
  List<AppInfo> _sorted() => [...widget.apps]
    ..sort((a, b) {
      final ab = widget.blocked.contains(a.package) ? 0 : 1;
      final bb = widget.blocked.contains(b.package) ? 0 : 1;
      return ab != bb ? ab - bb : a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });

  List<AppInfo> get _shown => _order
      .where((a) => _showSystem || !a.essential || _blocked.contains(a.package))
      .where(
        (a) =>
            _query.isEmpty ||
            a.label.toLowerCase().contains(_query) ||
            a.package.toLowerCase().contains(_query),
      )
      .toList();

  void _set(Set<String> next) {
    setState(() => _blocked = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = _shown;
    final searching = _query.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Blocked apps'),
        actions: [
          PopupMenuButton<void>(
            itemBuilder: (context) => [
              CheckedPopupMenuItem(
                checked: _showSystem,
                onTap: () => setState(() => _showSystem = !_showSystem),
                child: const Text('Show system apps'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'Search apps',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (q) => setState(() => _query = q.trim().toLowerCase()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_blocked.length} blocked',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  TextButton(
                    // Phone, settings and the home screen are never bulk-blocked.
                    onPressed: () => _set({
                      ..._blocked,
                      for (final a in shown)
                        if (!a.essential) a.package,
                    }),
                    child: Text(searching ? 'Select shown' : 'Select all'),
                  ),
                  TextButton(
                    onPressed: _blocked.isEmpty
                        ? null
                        : () => _set(
                            searching
                                ? _blocked.difference(shown.map((a) => a.package).toSet())
                                : <String>{},
                          ),
                    child: Text(searching ? 'Unselect shown' : 'Unselect all'),
                  ),
                ],
              ),
            ),
            const Divider(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        'No apps match.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final a = shown[i];
                        return CheckboxListTile(
                          secondary: a.icon == null
                              ? const SizedBox(
                                  width: 40,
                                  height: 40,
                                  child: Icon(Icons.apps, size: 32),
                                )
                              : Image.memory(
                                  a.icon!,
                                  width: 40,
                                  height: 40,
                                  gaplessPlayback: true,
                                  errorBuilder: (_, _, _) => const SizedBox(
                                    width: 40,
                                    height: 40,
                                    child: Icon(Icons.apps, size: 32),
                                  ),
                                ),
                          title: Text(a.label),
                          subtitle: a.essential
                              ? const Text('System app, not included in Select all')
                              : null,
                          value: _blocked.contains(a.package),
                          onChanged: (on) => _set(
                            on == true
                                ? {..._blocked, a.package}
                                : ({..._blocked}..remove(a.package)),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
