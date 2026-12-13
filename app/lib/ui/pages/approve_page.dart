import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../state/models.dart';
import '../../util/thai.dart';
import '../theme.dart';
import '../widgets.dart';

class ApprovePage extends StatefulWidget {
  const ApprovePage({super.key});
  @override
  State<ApprovePage> createState() => _ApprovePageState();
}

class _ApprovePageState extends State<ApprovePage> {
  final notes = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final c in notes.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final pending = s.leaves.where(s.canDecide).toList()..sort((a, b) => a.start.compareTo(b.start));
    final recent = s.leaves
        .where((l) => l.status != LeaveStatus.pending && s.canApproveIds.contains(l.employeeId))
        .toList()
      ..sort((a, b) => (b.decidedAt ?? b.createdAt).compareTo(a.decidedAt ?? a.createdAt));

    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('รออนุมัติ (${pending.length})', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      if (pending.isEmpty) const SectionCard(child: Text('ไม่มีใบลารออนุมัติ 🎉', style: TextStyle(color: Brand.muted))),
      for (final l in pending) _card(s, l),
      SectionCard(title: 'ดำเนินการล่าสุด', child: LeaveList(recent.take(30).toList(), showWho: true)),
    ]);
  }

  Widget _card(AppState s, LeaveRequest l) {
    final e = s.person(l.employeeId);
    final t = s.type(l.leaveTypeId);
    final b = t == null ? null : s.balance(l.employeeId, t.code);
    final note = notes.putIfAbsent(l.id, () => TextEditingController());
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(e),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${e?.nickname ?? '-'}  ·  ${s.teamName(e?.teamId)}', style: const TextStyle(fontWeight: FontWeight.w600)),
              Row(children: [
                TypeDot(t?.color ?? Colors.grey),
                Flexible(
                  child: Text('${t?.name ?? ''} ${num1(l.days)} วัน · ${thRange(l.start, l.end)}'
                      '${l.halfDay ? ' (ครึ่งวัน)' : ''}'),
                ),
              ]),
            ]),
          ),
        ]),
        const SizedBox(height: 6),
        Text((l.reason ?? '').isEmpty ? 'ไม่ระบุเหตุผล' : l.reason!,
            style: TextStyle(color: (l.reason ?? '').isEmpty ? Brand.muted : null)),
        if (l.attachment != null)
          InkWell(
            onTap: () => openStorageFile(context, l.attachment!),
            child: const Text('📎 ไฟล์แนบ', style: TextStyle(color: Brand.accent)),
          ),
        Text(
          'ใช้ไปแล้ว ${num1(b?.used ?? 0)} / ${num1(b?.quota ?? 0)} วัน · '
          'ยื่นโดย ${s.person(l.requestedBy)?.nickname ?? '-'} เมื่อ ${thDateTime(l.createdAt)}',
          style: const TextStyle(fontSize: 12, color: Brand.muted),
        ),
        const SizedBox(height: 8),
        TextField(controller: note, decoration: const InputDecoration(hintText: 'หมายเหตุ (ถ้ามี)')),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Brand.ok),
              onPressed: () => runTask(context, () => s.decide(l.id, true, note.text.trim()), done: 'อนุมัติแล้ว'),
              child: const Text('อนุมัติ'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Brand.bad),
              onPressed: () => runTask(context, () => s.decide(l.id, false, note.text.trim()), done: 'ไม่อนุมัติแล้ว'),
              child: const Text('ไม่อนุมัติ'),
            ),
          ),
        ]),
      ]),
    );
  }
}
