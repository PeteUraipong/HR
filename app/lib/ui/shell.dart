import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../state/models.dart';
import 'pages/account_page.dart';
import 'pages/approve_page.dart';
import 'pages/employees_page.dart';
import 'pages/home_page.dart';
import 'pages/overview_page.dart';
import 'pages/payroll_page.dart';
import 'pages/request_page.dart';
import 'pages/users_page.dart';
import 'theme.dart';

class PageDef {
  final String id;
  final String label;
  final IconData icon;
  final Widget Function() build;
  const PageDef(this.id, this.label, this.icon, this.build);
}

/// หน้าหลักหลังล็อกอิน: เมนูแสดงเฉพาะหน้าที่มีสิทธิ์
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => ShellState();

  static ShellState of(BuildContext context) => context.findAncestorStateOfType<ShellState>()!;
}

class ShellState extends State<Shell> {
  String current = 'home';

  List<PageDef> pagesFor(AppState s) => [
        PageDef('home', 'หน้าแรก', Icons.home_outlined, () => const HomePage()),
        if (s.can('leave.request') || s.canApproveIds.isNotEmpty)
          PageDef('request', 'ขอลา', Icons.edit_calendar_outlined, () => const RequestPage()),
        if (s.canApproveIds.isNotEmpty)
          PageDef('approve', 'อนุมัติ', Icons.task_alt_outlined, () => const ApprovePage()),
        if (s.canViewLeaveIds.length > 1 || s.isOwner)
          PageDef('overview', 'ภาพรวมวันลา', Icons.calendar_month_outlined, () => const OverviewPage()),
        if (s.canViewEmployeeIds.length > 1 || s.canAddEmployee)
          PageDef('employees', 'พนักงาน', Icons.groups_outlined, () => const EmployeesPage()),
        if (s.isOwner) PageDef('payroll', 'รายได้ & สวัสดิการ', Icons.payments_outlined, () => const PayrollPage()),
        if (s.canAdmin) PageDef('users', 'ผู้ใช้ & สิทธิ์', Icons.key_outlined, () => const UsersPage()),
        PageDef('account', 'บัญชีฉัน', Icons.person_outline, () => const AccountPage()),
      ];

  void go(String id) => setState(() => current = id);

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final pages = pagesFor(s);
    final page = pages.firstWhere((p) => p.id == current, orElse: () => pages.first);
    final pending = s.leaves.where(s.canDecide).length;
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final nav = [
      for (final p in pages)
        (p, p.id == 'approve' && pending > 0 ? Badge(label: Text('$pending'), child: Icon(p.icon)) : Icon(p.icon)),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          const Text('หรีดบุญ', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Text(page.label, style: const TextStyle(fontSize: 14, color: Colors.white70)),
        ]),
        actions: [
          if (s.loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
            ),
          IconButton(tooltip: 'โหลดใหม่', onPressed: s.reload, icon: const Icon(Icons.refresh)),
          IconButton(tooltip: 'ออกจากระบบ', onPressed: s.logout, icon: const Icon(Icons.logout)),
        ],
      ),
      drawer: wide
          ? null
          : NavigationDrawer(
              selectedIndex: pages.indexOf(page),
              onDestinationSelected: (i) {
                go(pages[i].id);
                Navigator.pop(context);
              },
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 20, 16, 10),
                  child: Text('${s.displayName} · ${s.username}', style: const TextStyle(color: Brand.muted)),
                ),
                for (final (p, icon) in nav) NavigationDrawerDestination(icon: icon, label: Text(p.label)),
              ],
            ),
      body: Row(children: [
        if (wide)
          NavigationRail(
            selectedIndex: pages.indexOf(page),
            onDestinationSelected: (i) => go(pages[i].id),
            labelType: NavigationRailLabelType.all,
            backgroundColor: Brand.soft,
            destinations: [
              for (final (p, icon) in nav) NavigationRailDestination(icon: icon, label: Text(p.label)),
            ],
          ),
        Expanded(
          child: s.loadError != null && s.people.isEmpty
              ? Center(child: Text('โหลดข้อมูลไม่สำเร็จ\n${s.loadError}', textAlign: TextAlign.center))
              : KeyedSubtree(key: ValueKey(page.id), child: page.build()),
        ),
      ]),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _bottomIndex(pages, page),
              onDestinationSelected: (i) {
                final ids = _bottomIds(pages);
                if (i < ids.length) go(ids[i]);
              },
              destinations: [
                for (final id in _bottomIds(pages))
                  NavigationDestination(
                    icon: nav.firstWhere((n) => n.$1.id == id).$2,
                    label: pages.firstWhere((p) => p.id == id).label,
                  ),
              ],
            ),
    );
  }

  /// แถบล่างบนมือถือ: เมนูหลักไม่เกิน 4 อัน ที่เหลืออยู่ในเมนูด้านซ้าย
  List<String> _bottomIds(List<PageDef> pages) {
    const pref = ['home', 'request', 'approve', 'overview', 'account'];
    final ids = pref.where((id) => pages.any((p) => p.id == id)).take(4).toList();
    return ids;
  }

  int _bottomIndex(List<PageDef> pages, PageDef page) {
    final i = _bottomIds(pages).indexOf(page.id);
    return i < 0 ? 0 : i;
  }
}

/// ตัวช่วยสำหรับหน้าต่างๆ
extension LeaveQueries on AppState {
  List<LeaveRequest> leavesOf(String employeeId) => leaves.where((l) => l.employeeId == employeeId).toList();

  LeaveRequest? activeLeaveOn(String employeeId, DateTime d) {
    for (final l in leaves) {
      if (l.employeeId == employeeId && l.active && l.covers(d)) return l;
    }
    return null;
  }
}
