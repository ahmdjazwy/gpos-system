/// الهيكل الرئيسي: شريط تنقل سفلي بين بيع، فواتير، مخزون، تقارير، المزيد.
library;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'inventory_screen.dart';
import 'reports_screen.dart';
import 'sales_screen.dart';
import 'sell_screen.dart';
import 'more_screen.dart';
import '../../core/i18n.dart';
import '../widgets/daily_summary_dialog.dart';

/// الهيكل الرئيسي: خمسة تبويبات (بيع، فواتير، مخزون، تقارير، إعدادات).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      maybeShowDailySummary(context);
    });
  }

  static const List<Widget> _screens = [
    SellScreen(),
    SalesScreen(),
    InventoryScreen(),
    ReportsScreen(),
    MoreScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.background,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: _index, children: _screens),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        backgroundColor: context.gc.barDark,
        indicatorColor: context.gc.gold,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.point_of_sale, color: Color(0xFFB7D3BD)),
            selectedIcon: Icon(Icons.point_of_sale, color: context.gc.barDark),
            label: L.tr('بيع'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.receipt_long, color: Color(0xFFB7D3BD)),
            selectedIcon: Icon(Icons.receipt_long, color: context.gc.barDark),
            label: L.tr('فواتير'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.inventory_2_outlined, color: Color(0xFFB7D3BD)),
            selectedIcon: Icon(Icons.inventory_2, color: context.gc.barDark),
            label: L.tr('مخزون'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.bar_chart, color: Color(0xFFB7D3BD)),
            selectedIcon: Icon(Icons.bar_chart, color: context.gc.barDark),
            label: L.tr('تقارير'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.more_horiz, color: Color(0xFFB7D3BD)),
            selectedIcon: Icon(Icons.more_horiz, color: context.gc.barDark),
            label: L.tr('المزيد'),
          ),
        ],
      ),
    );
  }
}
