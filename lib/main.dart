import 'package:flutter/material.dart';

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
  String _query = '';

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

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    final status = _status;
    return Scaffold(
      body: SafeArea(
        child: settings == null || status == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
                  const _Heading('Deck'),
                  const SizedBox(height: 4),
                  ..._deckTiles(settings),
                  const SizedBox(height: 24),
                  const _Heading('Unlock after'),
                  const SizedBox(height: 12),
                  _RequiredStepper(
                    value: settings.required,
                    onChanged: (v) => _update((s) => s.required = v),
                  ),
                  const SizedBox(height: 24),
                  const _Heading('Answers that count'),
                  const SizedBox(height: 12),
                  SegmentedButton<CountRule>(
                    showSelectedIcon: false,
                    segments: [
                      for (final r in CountRule.values)
                        ButtonSegment(value: r, label: Text(r.label)),
                    ],
                    selected: {settings.rule},
                    onSelectionChanged: (sel) => _update((s) => s.rule = sel.first),
                  ),
                  const SizedBox(height: 24),
                  const _Heading('Blocked apps'),
                  const SizedBox(height: 12),
                  TextField(
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Search apps',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (q) => setState(() => _query = q.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 8),
                  ..._appTiles(settings),
                  const SizedBox(height: 32),
                  const Divider(),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.info_outline),
                    title: Text('AnkiGate'),
                    subtitle: Text('Version 0.1.0\nAll data is stored only on this device.'),
                    isThreeLine: true,
                  ),
                ],
              ),
      ),
    );
  }

  List<Widget> _deckTiles(GateSettings settings) {
    final status = _status!;
    if (!status.ankiInstalled) {
      return [const _Muted('Install AnkiDroid to pick a deck.')];
    }
    if (!status.ankiPermission) {
      return [const _Muted('Allow AnkiDroid access to see your decks.')];
    }
    if (_decks.isEmpty) return [const _Muted('No decks found in AnkiDroid.')];
    return [
      for (final d in _decks)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(d.name),
          subtitle: Text('${d.due} due'),
          selected: d.id == settings.deckId,
          trailing: d.id == settings.deckId ? const Icon(Icons.check) : null,
          onTap: () => _update((s) {
            s.deckId = d.id;
            s.deckName = d.name;
          }),
        ),
    ];
  }

  List<Widget> _appTiles(GateSettings settings) {
    final apps = _apps;
    if (apps == null) {
      return [
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    final shown = apps
        .where((a) =>
            _query.isEmpty ||
            a.label.toLowerCase().contains(_query) ||
            a.package.contains(_query))
        .toList()
      // Blocked apps first, then alphabetical.
      ..sort((a, b) {
        final ab = settings.blocked.contains(a.package) ? 0 : 1;
        final bb = settings.blocked.contains(b.package) ? 0 : 1;
        return ab != bb ? ab - bb : a.label.toLowerCase().compareTo(b.label.toLowerCase());
      });
    if (shown.isEmpty) return [const _Muted('No apps match.')];
    return [
      for (final a in shown)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          secondary: Image.memory(a.icon, width: 40, height: 40, gaplessPlayback: true),
          title: Text(a.label),
          value: settings.blocked.contains(a.package),
          onChanged: (on) => _update((s) {
            s.blocked = {...s.blocked};
            on == true ? s.blocked.add(a.package) : s.blocked.remove(a.package);
          }),
        ),
    ];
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
    final active = status.ready && n > 0 && settings.deckId != 0;
    final title = !status.ready
        ? 'Setup needed'
        : settings.deckId == 0
            ? 'Pick a deck'
            : n == 0
                ? 'No apps blocked'
                : 'Blocking $n ${n == 1 ? 'app' : 'apps'}';
    final cards = settings.required == 1 ? 'card' : 'cards';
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
              '${settings.required} $cards (${settings.rule.label}) from ${settings.deckName} each time',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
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

class _RequiredStepper extends StatelessWidget {
  const _RequiredStepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        IconButton.filledTonal(
          tooltip: 'Fewer cards',
          onPressed: value > 1 ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 64,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: text.headlineSmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        IconButton.filledTonal(
          tooltip: 'More cards',
          onPressed: value < 50 ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
        const SizedBox(width: 12),
        Text(value == 1 ? 'card' : 'cards', style: text.titleMedium),
      ],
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
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          text,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
}
