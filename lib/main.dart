import 'package:flutter/material.dart';

import 'blocked_apps_screen.dart';
import 'deck_picker.dart';
import 'native.dart';

void main() => runApp(const AnkiGateApp());

class AnkiGateApp extends StatelessWidget {
  const AnkiGateApp({super.key});

  @override
  Widget build(BuildContext context) {
    const teal = Color(0xFF00897B);
    ThemeData theme(Brightness b) => ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: teal, brightness: b),
          useMaterial3: true,
          visualDensity: VisualDensity.standard,
        );
    return MaterialApp(
      title: 'AnkiGate',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: ThemeMode.dark,
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  GateStatus? _status;
  GateSettings? _settings;
  List<Deck> _decks = [];
  List<AppInfo>? _apps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from Accessibility settings or AnkiDroid: refresh what changed.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _load() async {
    await _guard(() async {
      final settings = await Native.settings();
      setState(() => _settings = settings);
      await _refresh();
      final apps = await Native.apps();
      if (mounted) setState(() => _apps = apps);
    });
  }

  Future<void> _refresh() async {
    await _guard(() async {
      final status = await Native.status();
      final decks = status.ankiPermission ? await Native.decks() : <Deck>[];
      if (mounted) {
        setState(() {
          _status = status;
          _decks = decks;
        });
      }
    });
  }

  Future<void> _update(void Function(GateSettings s) change) async {
    final s = _settings;
    if (s == null) return;
    setState(() => change(s));
    await _guard(() => Native.save(s));
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not complete that: $e')),
      );
    }
  }

  void _openBlockedApps() {
    final apps = _apps;
    final settings = _settings;
    if (apps == null || settings == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BlockedAppsScreen(
          apps: apps,
          blocked: settings.blocked,
          onChanged: (next) => _update((s) => s.blocked = next),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    final status = _status;
    return Scaffold(
      body: SafeArea(
        child: settings == null || status == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _Header(status: status, settings: settings, decks: _decks),
                  if (!status.ready) ...[
                    const SizedBox(height: 16),
                    _SetupCard(
                      status: status,
                      onEnableService: Native.openAccessibilitySettings,
                      onAllowAnki: () => _guard(() async {
                        await Native.requestAnkiPermission();
                        await _refresh();
                      }),
                    ),
                  ],
                  const SizedBox(height: 24),
                  const _Heading('Study'),
                  const SizedBox(height: 12),
                  _studySection(settings, status),
                  const SizedBox(height: 24),
                  const _Heading('To unlock'),
                  const SizedBox(height: 12),
                  _UnlockCard(
                    required: settings.required,
                    minRating: Rating.fromEase(settings.minEase),
                    onRequired: (v) => _update((s) => s.required = v),
                    onMinRating: (r) => _update((s) => s.minEase = r.ease),
                  ),
                  const SizedBox(height: 24),
                  const _Heading('Apps'),
                  const SizedBox(height: 12),
                  _BlockedAppsTile(
                    blocked: settings.blocked,
                    apps: _apps,
                    onTap: _openBlockedApps,
                  ),
                  const SizedBox(height: 32),
                  const Divider(),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.info_outline),
                    title: Text('AnkiGate'),
                    subtitle: Text('Version 0.2.0\nAll data is stored only on this device.'),
                    isThreeLine: true,
                  ),
                ],
              ),
      ),
    );
  }

  Widget _studySection(GateSettings settings, GateStatus status) {
    if (!status.ankiInstalled) return const _Muted('Install AnkiDroid to pick a deck.');
    if (!status.ankiPermission) return const _Muted('Allow AnkiDroid access to see your decks.');
    if (_decks.isEmpty) return const _Muted('No decks found in AnkiDroid.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeckPicker(
          decks: _decks,
          selectedId: settings.deckId,
          onSelected: (d) => _update((s) {
            s.deckId = d.id;
            s.deckName = d.name;
          }),
        ),
        const SizedBox(height: 8),
        const _Muted('Choose "Parent deck" to study a deck together with all its subdecks.'),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.status, required this.settings, required this.decks});

  final GateStatus status;
  final GateSettings settings;
  final List<Deck> decks;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final n = settings.blocked.length;
    final deck = decks.where((d) => d.id == settings.deckId).firstOrNull;
    final active = status.ready && n > 0 && deck != null;
    final title = !status.ready
        ? 'Setup needed'
        : deck == null
            ? 'Pick a deck'
            : n == 0
                ? 'No apps blocked'
                : 'Blocking $n ${n == 1 ? 'app' : 'apps'}';
    final rating = Rating.fromEase(settings.minEase);
    final cards = settings.required == 1 ? 'card' : 'cards';
    final which = rating == Rating.again ? '' : ' rated ${rating.label}${rating == Rating.easy ? '' : '+'}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('AnkiGate', style: text.titleMedium?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          Text(
            title,
            style: text.headlineSmall?.copyWith(
              color: active ? scheme.primary : scheme.onSurface,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (active) ...[
            const SizedBox(height: 4),
            Text(
              'Answer ${settings.required} $cards$which from '
              '${deck.name.split('::').last} each time you open one.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _UnlockCard extends StatelessWidget {
  const _UnlockCard({
    required this.required,
    required this.minRating,
    required this.onRequired,
    required this.onMinRating,
  });

  final int required;
  final Rating minRating;
  final ValueChanged<int> onRequired;
  final ValueChanged<Rating> onMinRating;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Cards to answer', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text('Each time you open a blocked app', style: muted),
                    ],
                  ),
                ),
                _Stepper(value: required, min: 1, max: 50, onChanged: onRequired),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 16),
            Text('Lowest rating that counts', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            SegmentedButton<Rating>(
              showSelectedIcon: false,
              segments: [
                for (final r in Rating.values) ButtonSegment(value: r, label: Text(r.label)),
              ],
              selected: {minRating},
              onSelectionChanged: (sel) => onMinRating(sel.first),
            ),
            const SizedBox(height: 8),
            Text(minRating.countsText, style: muted),
          ],
        ),
      ),
    );
  }
}

/// A compact − value + control.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Fewer',
            onPressed: value > min ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove),
          ),
          SizedBox(
            width: 32,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton(
            tooltip: 'More',
            onPressed: value < max ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }
}

/// "Blocked apps / 2 apps blocked" row that opens the app picker.
class _BlockedAppsTile extends StatelessWidget {
  const _BlockedAppsTile({required this.blocked, required this.apps, required this.onTap});

  final Set<String> blocked;
  final List<AppInfo>? apps;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final n = blocked.length;
    final names = (apps ?? [])
        .where((a) => blocked.contains(a.package))
        .map((a) => a.label)
        .toList()
      ..sort();
    final summary = n == 0
        ? 'No apps blocked'
        : '$n ${n == 1 ? 'app' : 'apps'} blocked'
            '${names.isEmpty ? '' : ' · ${names.join(', ')}'}';
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: apps == null ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.lock_outline, color: scheme.primary),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Blocked apps', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      apps == null ? 'Loading apps…' : summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _SetupCard extends StatelessWidget {
  const _SetupCard({
    required this.status,
    required this.onEnableService,
    required this.onAllowAnki,
  });

  final GateStatus status;
  final VoidCallback onEnableService;
  final VoidCallback onAllowAnki;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!status.ankiInstalled)
              const _SetupRow(
                title: 'Install AnkiDroid',
                detail: 'AnkiGate uses your AnkiDroid decks.',
              ),
            if (status.ankiInstalled && !status.ankiPermission)
              _SetupRow(
                title: 'Allow AnkiDroid access',
                detail: 'To list your decks and see what is due.',
                action: FilledButton(onPressed: onAllowAnki, child: const Text('Allow')),
              ),
            if (!status.serviceEnabled)
              _SetupRow(
                title: 'Turn on blocking',
                detail: 'In Accessibility, open AnkiGate and turn it on. '
                    'If it is greyed out: App info › ⋮ › Allow restricted settings.',
                action: FilledButton(onPressed: onEnableService, child: const Text('Open')),
              ),
          ],
        ),
      ),
    );
  }
}

class _SetupRow extends StatelessWidget {
  const _SetupRow({required this.title, required this.detail, this.action});

  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleMedium),
                const SizedBox(height: 4),
                Text(detail, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 12), action!],
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.primary,
            ),
      );
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      );
}
