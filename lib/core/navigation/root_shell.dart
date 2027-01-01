import 'package:flutter/material.dart';

import '../theme/marilin_motion.dart';

/// The bottom bar of the signed-in app: Ruta, Carpetas, Camión and Historial.
/// There is no sale tab: a sale always starts from a visit.
///
/// [pages] holds one page per tab, in the same order as the tabs; the app passes the real screens,
/// tests pass stand-ins.
class RootShell extends StatefulWidget {
  const RootShell({super.key, required this.pages});

  final List<Widget> pages;

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          for (var i = 0; i < widget.pages.length; i++)
            RootShellTab(
              isActive: i == _selectedIndex,
              child: _TabEntrance(
                isActive: i == _selectedIndex,
                child: widget.pages[i],
              ),
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.route_outlined),
            selectedIcon: Icon(Icons.route),
            label: 'Ruta',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder),
            label: 'Carpetas',
          ),
          NavigationDestination(
            icon: Icon(Icons.local_shipping_outlined),
            selectedIcon: Icon(Icons.local_shipping),
            label: 'Camión',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'Historial',
          ),
        ],
      ),
    );
  }
}

/// Material fade-through for a tab page: each time its tab is selected the
/// page fades in while growing from 98%. Pages stay alive in the
/// [IndexedStack]; only the entrance animates.
class _TabEntrance extends StatefulWidget {
  const _TabEntrance({required this.isActive, required this.child});

  final bool isActive;
  final Widget child;

  @override
  State<_TabEntrance> createState() => _TabEntranceState();
}

class _TabEntranceState extends State<_TabEntrance>
    with SingleTickerProviderStateMixin {
  // The first tab is already showing when the app opens.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: MarilinMotion.medium,
    value: 1,
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: MarilinMotion.enter,
  );

  @override
  void didUpdateWidget(_TabEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      if (MarilinMotion.reduced(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _progress,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.98, end: 1).animate(_progress),
        child: widget.child,
      ),
    );
  }
}

/// Tells a page of the [RootShell] whether its tab is the one showing: the
/// pages are all built at once and kept alive, so a page that refreshes
/// when its tab opens (Carpetas, S6) listens to this.
class RootShellTab extends InheritedWidget {
  const RootShellTab({super.key, required this.isActive, required super.child});

  final bool isActive;

  /// Whether the page at [context] is showing; true outside a [RootShell].
  static bool isActiveAt(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RootShellTab>()?.isActive ??
      true;

  @override
  bool updateShouldNotify(RootShellTab oldWidget) =>
      isActive != oldWidget.isActive;
}
