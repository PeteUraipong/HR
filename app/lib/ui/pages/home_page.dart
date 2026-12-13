import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../state/models.dart';
import '../../util/thai.dart';
import '../shell.dart';
import '../theme.dart';
import '../widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final shell = Shell.of(context);
    final pageIds = shell.pagesFor(s).map((p) => p.id).toSet();
    final t = s.today;
    final pending = s.leaves.where(s.canDecide).toList();

    // วันนี้ใครไม่อยู่ (เฉพาะคนที่ฉันเห็นการลาได้)
    final visible = s.activePeople.where((p) => s.canViewLeaveIds.contains(p.id));
    final away = <(Person, LeaveRequest?)>[];
    for (final p in visible) {
      final l = s.activeLeaveOn(p.id, t);
      if (l != null && l.status == LeaveStatus.approved) {
        away.add((p, l));
      } else if (p.daysOff.contains(dow(t))) {
        away.add((p, null));
      }
    }
    final plus14 = t.add(const Duration(days: 14));
    final upcoming = s.leaves
        .where((l) => l.status == LeaveStatus.approved && l.start.isAfter(t) && !l.start.isAfter(plus14))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final missing = s.activePeople
        .where((p) => s.canManageEmployeeIds.contains(p.id) && (p.daysOff.isEmpty || !p.hasStartDate))
        .toList();

    Widget quick(String id, IconData icon, String label, {int? count}) => Expanded(
          child: Card(
            color: count != null && count > 0 ? const Color(0xFFFFF5F4) : null,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => shell.go(id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(children: [
                  Icon(icon, size: 28, color: Brand.brand),
                  const SizedBox(height: 4),
                  Text(count == null ? label : '$label $count',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: count != null && count > 0 ? Brand.bad : Brand.ink)),
                ]),
              ),
            ),
          ),
        );

    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('สวัสดี ${s.displayName} 👋', style: Theme.of(context).textTheme.headlineSmall),
      Text('วัน${dayFull[dow(t)]}ที่ ${t.day} ${monthFull[t.month - 1]} ${t.year + 543}',
          style: const TextStyle(color: Brand.muted)),
      const SizedBox(height: 12),
      Row(children: [
        if (pageIds.contains('request')) quick('request', Icons.edit_calendar_outlined, 'ขอลา'),
        if (pageIds.contains('approve')) quick('approve', Icons.task_alt_outlined, 'รออนุมัติ', count: pending.length),
        if (pageIds.contains('overview')) quick('overview', Icons.calendar_month_outlined, 'ภาพรวม'),
        if (pageIds.contains('employees')) quick('employees', Icons.groups_outlined, 'พนักงาน'),
      ]),
      if (missing.isNotEmpty)
        SectionCard(
          color: const Color(0xFFFFF8E6),
          child: Row(children: [
            Expanded(
              child: Text('⚠️ มีพนักงาน ${missing.length} คนที่ยังไม่ได้กรอกวันหยุดประจำสัปดาห์หรือวันเข้างาน '
                  '(ใช้คำนวณวันลาและสิทธิ์พักร้อน)'),
            ),
            TextButton(onPressed: () => shell.go('employees'), child: const Text('ไปกรอก')),
          ]),
        ),
      if (s.myEmployeeId != null)
        SectionCard(title: 'วันลาคงเหลือของฉัน · ปี ${s.year + 543}', child: BalanceRow(s.myEmployeeId!)),
      if (visible.length > 1)
        SectionCard(
          title: 'วันนี้ไม่อยู่ (${away.length})',
          child: away.isEmpty
              ? const Text('มาครบทุกคน 👍', style: TextStyle(color: Brand.muted))
              : Column(children: [
                  for (final (p, l) in away)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Avatar(p),
                      title: Text(p.nickname),
                      subtitle: Text(s.teamName(p.teamId)),
                      trailing: l == null
                          ? const Chip(
                              label: Text('วันหยุดประจำสัปดาห์', style: TextStyle(color: Colors.white, fontSize: 12)),
                              backgroundColor: Brand.off,
                            )
                          : Chip(
                              label: Text('${s.type(l.leaveTypeId)?.name ?? ''}${l.halfDay ? ' ครึ่งวัน' : ''}',
                                  style: TextStyle(color: s.type(l.leaveTypeId)?.onColor, fontSize: 12)),
                              backgroundColor: s.type(l.leaveTypeId)?.color,
                            ),
                    ),
                ]),
        ),
      SectionCard(
        title: 'ลาล่วงหน้า 14 วัน',
        child: upcoming.isEmpty
            ? const Text('ไม่มี', style: TextStyle(color: Brand.muted))
            : Column(children: [
                for (final l in upcoming)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Avatar(s.person(l.employeeId)),
                    title: Row(children: [
                      Text('${s.person(l.employeeId)?.nickname ?? '-'} · '),
                      TypeDot(s.type(l.leaveTypeId)?.color ?? Colors.grey),
                      Text(s.type(l.leaveTypeId)?.name ?? ''),
                    ]),
                    subtitle: Text('${thRange(l.start, l.end)} · ${num1(l.days)} วัน'),
                  ),
              ]),
      ),
    ]);
  }
}
