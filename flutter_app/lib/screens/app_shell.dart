import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../brand.dart';
import '../models.dart';
import 'activity_screen.dart';
import 'chat_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'pacus_screen.dart';
import 'settings_screen.dart';
import 'rewards_screen.dart';

class PacusShell extends StatefulWidget {
  const PacusShell({
    super.key,
    required this.api,
    required this.session,
    required this.onLogout,
    required this.themeMode,
    required this.onThemeChanged,
  });

  final PacusApi api;
  final AuthSession session;
  final Future<void> Function() onLogout;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;

  @override
  State<PacusShell> createState() => _PacusShellState();
}

class _PacusShellState extends State<PacusShell> with WidgetsBindingObserver {
  int index = 0;
  int todayPending = 0;
  int storePending = 0;
  int chatUnread = 0;
  bool refreshingBadges = false;
  Timer? badgeTimer;
  bool _foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_foreground) _startBadgePolling();
  }

  void _startBadgePolling() {
    badgeTimer?.cancel();
    unawaited(_refreshBadges());
    badgeTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refreshBadges(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _startBadgePolling();
    } else {
      badgeTimer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    badgeTimer?.cancel();
    super.dispose();
  }


  Future<void> _refreshBadges() async {
    if (!mounted || !_foreground || refreshingBadges) return;
    refreshingBadges = true;

    try {
      // The open chat already reports its read state. Home reports its
      // routine count; don't fetch the entire routine twice on startup.
      await Future.wait<void>([
        if (index != 1) _refreshChatBadge(),
        if (widget.session.isAdult || index != 0) _refreshOtherBadge(),
      ]);
    } finally {
      refreshingBadges = false;
    }
  }

  Future<void> _refreshChatBadge() async {
      try {
        final chat = await widget.api.getMap('/chat/unread-count');
        final unread = (chat['unreadCount'] as num?)?.toInt() ?? 0;
        final pendingRequests = widget.session.isAdult
            ? (chat['pendingRequests'] as num?)?.toInt() ?? 0
            : 0;
        final value = unread + pendingRequests;
        if (mounted && _foreground && index != 1 && chatUnread != value) {
          setState(() => chatUnread = value);
        }
      } catch (_) {
        // Falha do badge de chat nao bloqueia a navegacao.
      }
  }

  Future<void> _refreshOtherBadge() async {
      try {
        if (widget.session.isAdult) {
          final pending = await widget.api.getList('/store/redemptions/pending');
          if (mounted && _foreground && storePending != pending.length) {
            setState(() => storePending = pending.length);
          }
        } else {
          final today = await widget.api.getToday();
          final pending =
              (today.totalTasks - today.doneTasks).clamp(0, 999).toInt();
          if (mounted && _foreground && index != 0 && todayPending != pending) {
            setState(() => todayPending = pending);
          }
        }
      } catch (_) {
        // Badges operacionais sao informativos e nao bloqueiam o app.
      }
  }

  void _selectTab(int value) {
    setState(() => index = value);
    _refreshBadges();
  }

  List<_TabSpec> get tabs => [
        _TabSpec(
          'Hoje',
          Icons.today_outlined,
          HomeScreen(
            api: widget.api,
            session: widget.session,
            onLogout: widget.onLogout,
            onPendingChanged: (value) {
              if (mounted && todayPending != value) setState(() => todayPending = value);
            },
          ),
          badge: widget.session.isAdult ? 0 : todayPending,
        ),
        _TabSpec(
          'Chat',
          Icons.chat_bubble_outline,
          ChatScreen(
            api: widget.api,
            session: widget.session,
            onUnreadChanged: (value) {
              if (mounted && chatUnread != value) {
                setState(() => chatUnread = value);
              }
            },
          ),
          badge: chatUnread,
        ),
        _TabSpec('Histórico', Icons.history,
            HistoryScreen(api: widget.api)),
        _TabSpec(
          'Pontos e Loja',
          Icons.stars_outlined,
          RewardsScreen(
            api: widget.api,
            session: widget.session,
            onPendingChanged: (value) {
              if (mounted && storePending != value) setState(() => storePending = value);
            },
          ),
          badge: widget.session.isAdult ? storePending : 0,
        ),
        _TabSpec('PACUS', Icons.water,
            PacusScreen(api: widget.api, session: widget.session)),
        if (widget.session.isAdult)
          _TabSpec('Atividade', Icons.receipt_long_outlined,
              ActivityScreen(api: widget.api)),
        if (widget.session.isAdult)
          _TabSpec('Config', Icons.settings_outlined,
              SettingsScreen(api: widget.api, onLogout: widget.onLogout, themeMode: widget.themeMode, onThemeChanged: widget.onThemeChanged)),
      ];

  @override
  Widget build(BuildContext context) {
    final items = tabs;
    if (index >= items.length) index = 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  leading: Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const PacusBrand(showName: false),
                        const SizedBox(height: 10),
                        _ThemeMenu(
                          themeMode: widget.themeMode,
                          onChanged: widget.onThemeChanged,
                        ),
                      ],
                    ),
                  ),
                  selectedIndex: index,
                  onDestinationSelected: _selectTab,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final tab in items)
                      NavigationRailDestination(
                        icon: _navIcon(tab),
                        label: Text(tab.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: items[index].screen),
              ],
            ),
          );
        }

        return Scaffold(
          body: Stack(
            children: [
              Positioned.fill(child: items[index].screen),
              Positioned(
                top: 8,
                right: 10,
                child: SafeArea(
                  child: _ThemeMenu(
                    themeMode: widget.themeMode,
                    onChanged: widget.onThemeChanged,
                    compact: true,
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
            selectedIndex: index,
            onDestinationSelected: _selectTab,
            destinations: [
              for (final tab in items)
                NavigationDestination(
                  icon: _navIcon(tab),
                  label: tab.label,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _navIcon(_TabSpec tab) {
    final icon = Icon(tab.icon);
    if (tab.badge <= 0) return icon;
    return Badge(
      label: Text(tab.badge > 99 ? '99+' : tab.badge.toString()),
      child: icon,
    );
  }
}

class _TabSpec {
  const _TabSpec(this.label, this.icon, this.screen, {this.badge = 0});
  final String label;
  final IconData icon;
  final Widget screen;
  final int badge;
}


class _ThemeMenu extends StatelessWidget {
  const _ThemeMenu({
    required this.themeMode,
    required this.onChanged,
    this.compact = false,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onChanged;
  final bool compact;

  IconData get _icon => switch (themeMode) {
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
        ThemeMode.system => Icons.brightness_auto_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: compact ? scheme.surfaceContainerLow.withValues(alpha: .94) : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: PopupMenuButton<ThemeMode>(
        tooltip: 'Aparência',
        initialValue: themeMode,
        onSelected: onChanged,
        icon: Icon(_icon),
        itemBuilder: (_) => const [
          PopupMenuItem(
            value: ThemeMode.light,
            child: ListTile(
              dense: true,
              leading: Icon(Icons.light_mode_outlined),
              title: Text('Modo diurno'),
            ),
          ),
          PopupMenuItem(
            value: ThemeMode.dark,
            child: ListTile(
              dense: true,
              leading: Icon(Icons.dark_mode_outlined),
              title: Text('Modo noturno'),
            ),
          ),
          PopupMenuItem(
            value: ThemeMode.system,
            child: ListTile(
              dense: true,
              leading: Icon(Icons.brightness_auto_outlined),
              title: Text('Seguir dispositivo'),
            ),
          ),
        ],
      ),
    );
  }
}
