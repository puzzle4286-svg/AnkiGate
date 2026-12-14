import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'app/app_settings.dart';
import 'app/theme.dart';
import 'blocked_apps_screen.dart';
import 'deck_picker.dart';
import 'linux/anki_connect.dart' show AnkiConnect;
import 'native.dart';
import 'schedule_dialog.dart';
import 'settings_screen.dart';
import 'unlock_period_dialog.dart';
import 'update_offer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Read the theme before the first frame, so it never flashes the default.
  final settings = await AppSettings.load();
  // The launcher icon follows the style (Flat, Neon or Grayscale).
  void syncIcon() => Native.setIconStyle(settings.style.name).catchError((_) {});
  syncIcon();
  settings.addListener(syncIcon);
  // The gate's popup (drawn by the platform side) takes its colours from the theme.
  void syncBanner() {
    final s = buildTheme(settings.appearance, settings.accent, style: settings.style).colorScheme;
    Native.setBannerColors(
      s.primaryContainer.toARGB32(),
      s.onPrimaryContainer.toARGB32(),
    ).catchError((_) {});
  }

  syncBanner();
  settings.addListener(syncBanner);
  runApp(AnkiGateApp(settings: settings));
  // Desktop: a newer release on GitHub is offered once per start.
  offerUpdate(AnkiGateApp.messenger);
}

class AnkiGateApp extends StatelessWidget {
  const AnkiGateApp({super.key, required this.settings});

  final AppSettings settings;

  /// For messages shown outside any one screen, like an available update.
  static final messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final filter = styleFilter(settings.style);
        return MaterialApp(
          title: 'AnkiGate',
          scaffoldMessengerKey: messenger,
          debugShowCheckedModeBanner: false,
          theme: buildTheme(settings.appearance, settings.accent, style: settings.style),
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            overscroll: false,
            dragDevices: PointerDeviceKind.values.toSet(),
          ),
          builder: filter == null
              ? null
              : (context, child) => ColorFiltered(colorFilter: filter, child: child),
          home: HomeScreen(appSettings: settings),
        );
      },
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.appSettings});

  /// Theme choices, edited in Settings.
  final AppSettings appSettings;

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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not complete that: $e')));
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

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SettingsScreen(
        settings: widget.appSettings,
        showPopup: _settings?.showPopup,
        onShowPopupChanged: (v) => _update((s) => s.showPopup = v),
        popupPosition: _settings == null ? null : Offset(_settings!.popupX, _settings!.popupY),
        onPopupPositionChanged: (p) => _update(
          (s) => s
            ..popupX = p.dx
            ..popupY = p.dy,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    final status = _status;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'AnkiGate',
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w600,
            shadows: Neon.textGlow(context, Theme.of(context).colorScheme.primary),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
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
                      onEnableService: () => _guard(() async {
                        await Native.enableBlocking();
                        await _refresh();
                      }),
                      onOpenAnki: () => _guard(() async {
                        await Native.openAnki();
                        await _refresh();
                      }),
                      onAllowAnki: () => _guard(() async {
                        await Native.requestAnkiPermission();
                        await _refresh();
                      }),
                    ),
                  ],
                  const SizedBox(height: 24),
                  _deckCard(settings, status),
                  const SizedBox(height: 12),
                  _ItemCard(
                    icon: Icons.style_outlined,
                    title: 'Cards to answer',
                    trailing: _Stepper(
                      value: settings.required,
                      min: 1,
                      max: 50,
                      onChanged: (v) => _update((s) => s.required = v),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _ItemCard(
                    icon: Icons.star_outline,
                    title: 'Lowest rating that counts',
                    below: SegmentedButton<Rating>(
                      showSelectedIcon: false,
                      segments: [
                        for (final r in Rating.values)
                          ButtonSegment(value: r, label: Text(r.label)),
                      ],
                      selected: {Rating.fromEase(settings.minEase)},
                      onSelectionChanged: (sel) => _update((s) => s.minEase = sel.first.ease),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _ItemCard(
                    icon: Icons.timer_outlined,
                    title: 'Unlock period',
                    trailing: Text(
                      formatDuration(settings.unlockSeconds),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    onTap: () async {
                      final v = await showDialog<int>(
                        context: context,
                        builder: (_) => UnlockPeriodDialog(initialSeconds: settings.unlockSeconds),
                      );
                      if (v != null) _update((s) => s.unlockSeconds = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  _ItemCard(
                    icon: Icons.schedule,
                    title: 'Blocking hours',
                    subtitle: scheduleLabel(context, _schedule(settings)),
                    onTap: () async {
                      final v = await showDialog<Schedule>(
                        context: context,
                        builder: (_) => ScheduleDialog(initial: _schedule(settings)),
                      );
                      if (v != null) {
                        _update((s) {
                          s.scheduleOn = v.on;
                          s.scheduleStart = v.start;
                          s.scheduleEnd = v.end;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  _ItemCard(
                    icon: Icons.lock_outline,
                    title: 'Blocked apps',
                    subtitle: _apps == null
                        ? 'Loading apps…'
                        : settings.blocked.isEmpty
                        ? 'No apps blocked'
                        : '${settings.blocked.length} '
                              '${settings.blocked.length == 1 ? 'app' : 'apps'} blocked',
                    onTap: _apps == null ? null : _openBlockedApps,
                  ),
                ],
              ),
      ),
    );
  }

  static Schedule _schedule(GateSettings s) =>
      (on: s.scheduleOn, start: s.scheduleStart, end: s.scheduleEnd);

  Widget _deckCard(GateSettings settings, GateStatus status) {
    final deck = _decks.where((d) => d.id == settings.deckId).firstOrNull;
    final subtitle = !status.ankiInstalled
        ? 'Install ${Native.ankiName} to pick a deck'
        : !status.ankiPermission
        ? Native.isDesktop
              ? 'Install AnkiConnect to see your decks'
              : 'Allow AnkiDroid access to see your decks'
        : _loadingDecks
        ? 'Starting Anki…'
        : _decks.isEmpty
        ? Native.isDesktop
              ? 'Tap to load your decks from Anki'
              : 'No decks found in AnkiDroid'
        : deck == null
        ? 'Choose a deck'
        : deck.due < 0
        ? deck.name.split('::').join(' › ')
        : '${deck.name.split('::').join(' › ')} · ${deck.due} due';
    // On Linux, with no decks known yet, tapping starts Anki to read them.
    final loadFromAnki = Native.isDesktop && _decks.isEmpty && status.ankiPermission;
    return _ItemCard(
      icon: Icons.school_outlined,
      title: 'Deck',
      subtitle: subtitle,
      onTap: _loadingDecks
          ? null
          : loadFromAnki
          ? _loadDecksFromAnki
          : _decks.isEmpty
          ? null
          : _openDeckPicker,
    );
  }

  bool _loadingDecks = false;

  Future<void> _loadDecksFromAnki() async {
    setState(() => _loadingDecks = true);
    await _guard(() async {
      await Native.openAnki();
      await _refresh();
    });
    if (!mounted) return;
    setState(() => _loadingDecks = false);
    if (_decks.isNotEmpty) _openDeckPicker();
  }

  void _openDeckPicker() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Deck', style: Theme.of(sheetContext).textTheme.titleLarge),
                const SizedBox(height: 16),
                DeckPicker(
                  decks: _decks,
                  selectedId: _settings?.deckId ?? 0,
                  onSelected: (d) {
                    _update((s) {
                      s.deckId = d.id;
                      s.deckName = d.name;
                    });
                    setSheet(() {});
                  },
                ),
                const SizedBox(height: 12),
                const _Muted(
                  'Choose "Parent deck" to study a deck together with all its subdecks.',
                ),
              ],
            ),
          ),
        ),
      ),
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
    final deck = decks.where((d) => d.id == settings.deckId).firstOrNull;
    final rating = Rating.fromEase(settings.minEase);
    final cards = settings.required == 1 ? 'card' : 'cards';
    final which = rating == Rating.again
        ? ''
        : ' rated ${rating.label}${rating == Rating.easy ? '' : '+'}';
    // Until everything is set up, say what's missing instead of the summary.
    final summary = !status.ready
        ? 'Finish the setup below to start blocking apps.'
        : deck == null
        ? 'Pick a deck to study from.'
        : settings.blocked.isEmpty
        ? 'Choose the apps to block.'
        : 'Answer ${settings.required} $cards$which from '
              '${deck.name.split('::').last} each time you open a blocked app'
              '${settings.scheduleOn && settings.scheduleStart != settings.scheduleEnd ? ', '
                        'from ${formatMinute(context, settings.scheduleStart)} '
                        'to ${formatMinute(context, settings.scheduleEnd)}' : ''}.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Text(summary, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
    );
  }
}

/// One home-screen item: an icon tile, a title and an optional subtitle, with an
/// optional control on the right or below. Tappable items get a chevron.
class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.below,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      icon,
                      color: scheme.primary,
                      shadows: Neon.textGlow(context, scheme.primary),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleMedium),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 12), trailing!],
                  if (onTap != null) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                  ],
                ],
              ),
              if (below != null) ...[const SizedBox(height: 16), below!],
            ],
          ),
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

class _SetupCard extends StatelessWidget {
  const _SetupCard({
    required this.status,
    required this.onEnableService,
    required this.onAllowAnki,
    required this.onOpenAnki,
  });

  final GateStatus status;
  final VoidCallback onEnableService;
  final VoidCallback onAllowAnki;
  final VoidCallback onOpenAnki;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: Native.isDesktop ? _desktopRows() : _androidRows(),
        ),
      ),
    );
  }

  List<Widget> _desktopRows() => [
    if (!status.ankiInstalled)
      const _SetupRow(
        title: 'Install Anki',
        detail: 'AnkiGate uses your Anki desktop decks (apps.ankiweb.net).',
      ),
    if (status.ankiInstalled && !status.ankiPermission)
      _SetupRow(
        title: 'Install AnkiConnect',
        detail:
            'AnkiGate talks to Anki through this add-on. In Anki: Tools › Add-ons › '
            'Get Add-ons…, code ${AnkiConnect.addonCode}, then restart Anki. Anki '
            'doesn\'t need to stay open: AnkiGate starts it when needed.',
        action: FilledButton(onPressed: onOpenAnki, child: const Text('Open Anki')),
      ),
    if (!status.serviceEnabled)
      _SetupRow(
        title: 'Start blocking',
        detail:
            'The gate that blocks apps isn\'t running. This starts it now and whenever '
            'you log in.',
        action: FilledButton(onPressed: onEnableService, child: const Text('Turn on')),
      ),
    if (status.serviceEnabled && status.needsRelogin)
      const _SetupRow(
        title: 'Log out and back in',
        detail:
            'Once, so GNOME loads AnkiGate\'s window tracking. Until then blocked apps '
            'are paused while locked instead of minimized when you open them.',
      ),
  ];

  List<Widget> _androidRows() => [
    if (!status.ankiInstalled)
      const _SetupRow(title: 'Install AnkiDroid', detail: 'AnkiGate uses your AnkiDroid decks.'),
    if (status.ankiInstalled && !status.ankiPermission)
      _SetupRow(
        title: 'Allow AnkiDroid access',
        detail: 'To list your decks and see what is due.',
        action: FilledButton(onPressed: onAllowAnki, child: const Text('Allow')),
      ),
    if (!status.serviceEnabled)
      _SetupRow(
        title: 'Turn on blocking',
        detail:
            'In Accessibility, open AnkiGate and turn it on. '
            'If it is greyed out: App info › ⋮ › Allow restricted settings.',
        action: FilledButton(onPressed: onEnableService, child: const Text('Open')),
      ),
  ];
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

class _Muted extends StatelessWidget {
  const _Muted(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}
