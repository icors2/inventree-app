import "package:flutter/material.dart";

import "package:inventree/api.dart";
import "package:inventree/inventree/stock.dart";
import "package:inventree/l10.dart";
import "package:inventree/widget/snacks.dart";
import "package:inventree/widget/stock/quick_count_find_panel.dart";
import "package:inventree/widget/stock/quick_count_move_location_panel.dart";
import "package:inventree/widget/stock/quick_count_workbench.dart";
import "package:inventree/widget/system_ui.dart";

Future<void> launchQuickCount(BuildContext context) async {
  if (!InvenTreeAPI().checkConnection()) {
    return;
  }

  if (!InvenTreeStockItem().canCreate) {
    showSnackIcon(L10().permissionRequired, success: false);
    return;
  }

  await Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (context) => const QuickCountPage()));
}

class QuickCountPage extends StatefulWidget {
  const QuickCountPage({super.key});

  @override
  State<QuickCountPage> createState() => _QuickCountPageState();
}

class _QuickCountPageState extends State<QuickCountPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  QuickCountFindHandoff? _findHandoff;
  bool _countTabActive = true;
  bool _moveTabActive = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _countTabActive = _tabController.index == 0;
    _moveTabActive = _tabController.index == 2;
    _tabController.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    final bool countActive = _tabController.index == 0;
    final bool moveActive = _tabController.index == 2;

    if (countActive == _countTabActive && moveActive == _moveTabActive) {
      return;
    }

    setState(() {
      _countTabActive = countActive;
      _moveTabActive = moveActive;
    });
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _openCountFromFind(QuickCountFindHandoff handoff) {
    setState(() {
      _findHandoff = handoff;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }

      if (_tabController.index != 0) {
        _tabController.animateTo(0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(L10().quickCountTitle),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: L10().quickCountTabCount),
            Tab(text: L10().quickCountTabFind),
            Tab(text: L10().quickCountTabMove),
          ],
        ),
      ),
      body: inventreeScaffoldBodyInsets(
        TabBarView(
          controller: _tabController,
          children: [
            QuickCountWorkbenchPage(
              countTabActive: _countTabActive,
              findHandoff: _findHandoff,
              onFindHandoffApplied: () {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) {
                    return;
                  }

                  setState(() {
                    _findHandoff = null;
                  });
                });
              },
            ),
            QuickCountFindPanel(onSelectRow: _openCountFromFind),
            QuickCountMoveLocationPanel(moveTabActive: _moveTabActive),
          ],
        ),
      ),
    );
  }
}
