import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_state.dart';
import '../state/models.dart';
import '../util/errors.dart';
import '../util/thai.dart';
import 'theme.dart';

void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? Brand.bad : Brand.ink,
      duration: Duration(seconds: error ? 5 : 3),
    ));
}

/// เรียกงาน async พร้อมแสดงข้อผิดพลาด คืน true ถ้าสำเร็จ
Future<bool> runTask(BuildContext context, Future<void> Function() task, {String? done}) async {
  try {
    await task();
    if (context.mounted && done != null) toast(context, done);
    return true;
  } catch (e) {
    if (context.mounted) toast(context, errText(e), error: true);
    return false;
  }
}

Future<bool> confirmDialog(BuildContext context, String message, {String ok = 'ตกลง'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('ยกเลิก')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r == true;
}

class SectionCard extends StatelessWidget {
  final String? title;
  final Widget child;
  final Widget? trailing;
  final Color? color;
  const SectionCard({super.key, this.title, required this.child, this.trailing, this.color});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Expanded(child: Text(title!, style: Theme.of(context).textTheme.titleMedium)),
                  if (trailing != null) trailing!,
                ]),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

class Avatar extends StatelessWidget {
  final Person? person;
  final double size;
  const Avatar(this.person, {super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final name = person?.nickname ?? '?';
    final ch = name.characters.firstWhere((c) => !'เแโใไ'.contains(c), orElse: () => '?');
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: const Color(0xFFE9DFD0),
      child: Text(ch, style: TextStyle(fontSize: size * 0.4, color: Brand.brand, fontWeight: FontWeight.w600)),
    );
  }
}

class TypeDot extends StatelessWidget {
  final Color color;
  const TypeDot(this.color, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: 12,
        height: 12,
        margin: const EdgeInsets.only(right: 4),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
      );
}

class StatusTag extends StatelessWidget {
  final LeaveStatus status;
  const StatusTag(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (status) {
      LeaveStatus.pending => (const Color(0xFFFFF1CC), const Color(0xFF8A6100)),
      LeaveStatus.approved => (const Color(0xFFDFF3E6), const Color(0xFF1D6B3C)),
      LeaveStatus.rejected => (const Color(0xFFFBE0E0), const Color(0xFF9B2222)),
      LeaveStatus.cancelled => (const Color(0xFFEEEEEE), const Color(0xFF666666)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(statusTh[status]!, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

/// การ์ดวันลาคงเหลือ 3 ช่อง
class BalanceRow extends StatelessWidget {
  final String employeeId;
  const BalanceRow(this.employeeId, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Row(
      children: [
        for (final t in s.types)
          Expanded(
            child: Builder(builder: (_) {
              final b = s.balance(employeeId, t.code);
              final left = b?.remaining ?? 0;
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: Brand.line),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(children: [
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    TypeDot(t.color),
                    Flexible(child: Text(t.name, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
                  ]),
                  Text(num1(left),
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: left < 0 ? Brand.bad : null)),
                  Text('จาก ${num1(b?.quota ?? 0)} วัน', style: const TextStyle(fontSize: 12, color: Brand.muted)),
                  if ((b?.pending ?? 0) > 0)
                    Text('รออนุมัติ ${num1(b!.pending)}', style: const TextStyle(fontSize: 12, color: Brand.muted)),
                ]),
              );
            }),
          ),
      ],
    );
  }
}

/// รายการใบลา
class LeaveList extends StatelessWidget {
  final List<LeaveRequest> leaves;
  final bool showWho;
  const LeaveList(this.leaves, {super.key, this.showWho = false});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (leaves.isEmpty) return const Text('ยังไม่มีรายการ', style: TextStyle(color: Brand.muted));
    return Column(
      children: [
        for (final l in leaves)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Brand.line))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      TypeDot(s.type(l.leaveTypeId)?.color ?? Colors.grey),
                      Flexible(
                        child: Text(
                          '${showWho ? '${s.person(l.employeeId)?.nickname ?? '-'} · ' : ''}'
                          '${s.type(l.leaveTypeId)?.name ?? ''} ${num1(l.days)} วัน',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ]),
                    Text('${l.requestNo} · ${thRange(l.start, l.end)}${l.halfDay ? ' (ครึ่งวัน)' : ''}',
                        style: const TextStyle(fontSize: 13, color: Brand.muted)),
                    if ((l.reason ?? '').isNotEmpty) Text(l.reason!, style: const TextStyle(fontSize: 13)),
                    if ((l.decisionNote ?? '').isNotEmpty)
                      Text('หมายเหตุ: ${l.decisionNote}', style: const TextStyle(fontSize: 12, color: Brand.muted)),
                    if (l.attachment != null)
                      InkWell(
                        onTap: () => openStorageFile(context, l.attachment!),
                        child: const Text('📎 ไฟล์แนบ', style: TextStyle(fontSize: 13, color: Brand.accent)),
                      ),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  StatusTag(l.status),
                  if (l.decidedBy != null)
                    Text(s.person(l.decidedBy)?.nickname ?? '', style: const TextStyle(fontSize: 12, color: Brand.muted)),
                  if (s.canCancel(l))
                    TextButton(
                      onPressed: () async {
                        if (!await confirmDialog(context, 'ยกเลิกใบลา ${l.requestNo} ?', ok: 'ยกเลิกใบลา')) return;
                        if (!context.mounted) return;
                        await runTask(context, () => s.cancel(l.id), done: 'ยกเลิกแล้ว');
                      },
                      child: const Text('ยกเลิก'),
                    ),
                ]),
              ],
            ),
          ),
      ],
    );
  }
}

Future<void> openStorageFile(BuildContext context, String path) async {
  final s = AppScope.read(context);
  await runTask(context, () async {
    final url = await s.fileUrl(path);
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  });
}
