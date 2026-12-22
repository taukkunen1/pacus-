import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../ui/pacus_navigation.dart';
import 'activity_screen.dart';
import 'chat_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'reminders.dart';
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
  bool _notice = true;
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
      // Home reports its routine count; don't fetch the entire routine
      // twice on startup. Chat badge also tracks pending requests.
      await Future.wait<void>([
        _refreshChatBadge(),
        if (widget.session.isAdult) _refreshOtherBadge(),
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
        if (mounted && _foreground && chatUnread != value) {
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
        }
      } catch (_) {
        // Badges operacionais sao informativos e nao bloqueiam o app.
      }
  }

  void _selectTab(int value) {
    setState(() {
      index = value;
      if (tabs[value].label == 'PACUS') _notice = false;
    });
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
          ),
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
          _TabSpec('Configurações', Icons.settings_outlined,
              SettingsScreen(api: widget.api, onLogout: widget.onLogout, themeMode: widget.themeMode, onThemeChanged: widget.onThemeChanged)),
      ];

  @override
  Widget build(BuildContext context) {
    final items = tabs;
    if (index >= items.length) index = 0;

    final navigation = PacusNavigation(
      items: [for (final tab in items) PacusNavItem(tab.label, tab.icon, badge: tab.badge)],
      index: index, onSelected: _selectTab,
      themeMode: widget.themeMode, onThemeChanged: widget.onThemeChanged,
      body: Column(children: [
        if (_notice && index == 0)
          SafeArea(bottom: false, child: Material(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: ListTile(
              leading: const Icon(Icons.egg_outlined),
              title: const Text('OLHA A PÁGINA PACUS'),
              subtitle: const Text('Escolha um novo ovo e veja quando seus bichinhos vão sentir fome.'),
              onTap: () => _selectTab(items.indexWhere((tab) => tab.label == 'PACUS')),
              trailing: IconButton(icon: const Icon(Icons.close), tooltip: 'Fechar aviso',
                  onPressed: () => setState(() => _notice = false)),
            ),
          )),
        Expanded(child: items[index].screen),
      ]),
    );
    if (widget.session.isAdult || widget.session.userId.isEmpty) return navigation;
    return ReminderHost(key: ValueKey(widget.session.userId), userId: widget.session.userId, child: navigation);
  }
}

class _TabSpec {
  const _TabSpec(this.label, this.icon, this.screen, {this.badge = 0});
  final String label;
  final IconData icon;
  final Widget screen;
  final int badge;
}
