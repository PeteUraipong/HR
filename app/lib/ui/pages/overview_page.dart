import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../state/models.dart';
import '../../util/excel_export.dart';
import '../../util/thai.dart';
import '../shell.dart';
import '../theme.dart';
import '../widgets.dart';

/// ตารางรายเดือน: แถว = พนักงาน (จัดกลุ่มตามทีม), คอลัมน์ = วันที่
class OverviewPage extends StatefulWidget {
  const OverviewPage({super.key});
  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  int? month;
  String? teamId; // null = ทุกทีม

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    month ??= s.today.month;
    final y = s.year;
    final m = month!;
    final n = DateTime.utc(y, m + 1, 0).day;
    final days = [for (var d = 1; d <= n; d++) DateTime.utc(y, m, d)];
    final people = s.sortByTeam(s.activePeople.where((p) => s.canViewLeaveIds.contains(p.id) && p.inTeam(teamId)));
    final teamsShown = s.teams.where((t) => s.activePeople.any((p) => s.canViewLeaveIds.contains(p.id) && p.inTeam(t.id)));

    void shift(int d) {
      var mm = m + d;
      var yy = y;
      if (mm < 1) {
        mm = 12;
        yy--;
      }
      if (mm > 12) {
        mm = 1;
        yy++;
      }
      setState(() => month = mm);
      if (yy != y) s.setYear(yy);
    }

    return ListView(padding: const EdgeInsets.all(16), children: [
      SectionCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            IconButton.outlined(onPressed: () => shift(-1), icon: const Icon(Icons.chevron_left)),
            Text('${monthFull[m - 1]} ${y + 543}', style: Theme.of(context).textTheme.titleMedium),
            IconButton.outlined(onPressed: () => shift(1), icon: const Icon(Icons.chevron_right)),
            const SizedBox(width: 8),
            DropdownButton<String?>(
              value: teamId,
              items: [
                const DropdownMenuItem(value: null, child: Text('ทุกทีม (ภาพรวมทุกคน)')),
                for (final t in teamsShown) DropdownMenuItem(value: t.id, child: Text(t.name)),
              ],
              onChanged: (v) => setState(() => teamId = v),
            ),
            FilledButton.icon(
              onPressed: () {
                exportMonthExcel(s, people, y, m);
                toast(context, kIsWeb ? 'ดาวน์โหลดไฟล์ Excel แล้ว' : 'ส่งออก Excel ใช้งานได้บนเว็บ (เปิดผ่านคอมพิวเตอร์)');
              },
              icon: const Icon(Icons.download),
              label: const Text('ส่งออก Excel'),
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 4, children: [
            _legend(Brand.off, 'วันหยุดประจำสัปดาห์'),
            for (final t in s.types) _legend(t.color, t.name),
            const Text('จาง = รออนุมัติ · ½ = ครึ่งวัน · แตะช่องเพื่อดูรายละเอียด',
                style: TextStyle(fontSize: 12, color: Brand.muted)),
          ]),
          const SizedBox(height: 10),
          _grid(s, people, days),
        ]),
      ),
      SectionCard(
        title: 'สรุปวันลาทั้งปี ${y + 543} ${teamId == null ? '(ทุกคน)' : '· ${s.teamName(teamId)}'}',
        child: _yearSummary(s, people),
      ),
    ]);
  }

  Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [TypeDot(c), Text(t, style: const TextStyle(fontSize: 13))]);

  Widget _grid(AppState s, List<Person> people, List<DateTime> days) {
    const cw = 30.0, ch = 30.0, nw = 110.0, tw = 40.0;
    final border = Border.all(color: const Color(0xFFEEE5D8), width: 0.5);

    Widget headCell(String a, String b, {bool weekend = false}) => Container(
          width: cw,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Brand.soft, border: border),
          child: Text('$a\n$b',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, height: 1.1, color: weekend ? const Color(0xFFBB3333) : Brand.ink)),
        );

    final rows = <Widget>[
      Row(children: [
        Container(width: nw, height: 40, color: Brand.soft, padding: const EdgeInsets.only(left: 8), alignment: Alignment.centerLeft,
            child: const Text('พนักงาน', style: TextStyle(fontWeight: FontWeight.w600))),
        for (final d in days) headCell('${d.day}', dayShort[dow(d)], weekend: dow(d) == 0 || dow(d) == 6),
        for (final t in s.types)
          Container(width: tw, height: 40, alignment: Alignment.center, color: t.color.withValues(alpha: 0.2),
              child: Text(t.letter, style: const TextStyle(fontWeight: FontWeight.w600))),
      ]),
    ];

    String? lastTeam;
    for (final p in people) {
      if (teamId == null && p.teamId != lastTeam) {
        lastTeam = p.teamId;
        rows.add(Container(
          width: nw + cw * days.length + tw * s.types.length,
          color: const Color(0xFFF7F1E6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(s.teamName(p.teamId), style: const TextStyle(fontWeight: FontWeight.w700)),
        ));
      }
      final tot = <String, double>{};
      final cells = <Widget>[];
      for (final d in days) {
        final isToday = d == s.today;
        final deco = BoxDecoration(
          border: isToday ? Border.all(color: Brand.accent, width: 2) : border,
        );
        if (p.daysOff.contains(dow(d))) {
          cells.add(Tooltip(
            message: '${p.nickname} · วันหยุดประจำสัปดาห์',
            child: Container(width: cw, height: ch, decoration: deco.copyWith(color: Brand.off)),
          ));
          continue;
        }
        final l = s.activeLeaveOn(p.id, d);
        if (l == null) {
          cells.add(Container(width: cw, height: ch, decoration: deco.copyWith(color: Colors.white)));
          continue;
        }
        final t = s.type(l.leaveTypeId);
        final pending = l.status == LeaveStatus.pending;
        if (!pending && t != null) tot[t.code] = (tot[t.code] ?? 0) + (l.halfDay ? 0.5 : 1);
        cells.add(Tooltip(
          message: '${p.nickname} · ${t?.name ?? ''}${l.halfDay ? ' ครึ่งวัน' : ''} · ${statusTh[l.status]}'
              '${(l.reason ?? '').isNotEmpty ? ' · ${l.reason}' : ''}',
          triggerMode: TooltipTriggerMode.tap,
          child: Container(
            width: cw,
            height: ch,
            alignment: Alignment.center,
            decoration: deco.copyWith(color: (t?.color ?? Colors.grey).withValues(alpha: pending ? 0.35 : 1)),
            child: Text(l.halfDay ? '½' : (pending ? '?' : ''),
                style: TextStyle(color: t?.onColor, fontWeight: FontWeight.w700)),
          ),
        ));
      }
      rows.add(Row(children: [
        Container(
          width: nw,
          height: ch,
          padding: const EdgeInsets.only(left: 8),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(color: Colors.white, border: border),
          child: Text(
            '${p.nickname}${p.teamIds.length > 1 ? ' +${p.teamIds.length - 1}ทีม' : ''}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        ...cells,
        for (final t in s.types)
          Container(
            width: tw,
            height: ch,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: t.color.withValues(alpha: 0.12), border: border),
            child: Text((tot[t.code] ?? 0) == 0 ? '' : num1(tot[t.code]!), style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
      ]));
    }
    if (people.isEmpty) rows.add(const Padding(padding: EdgeInsets.all(12), child: Text('ไม่มีพนักงานในมุมมองนี้')));

    return Container(
      decoration: BoxDecoration(border: Border.all(color: Brand.line), borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows),
      ),
    );
  }

  Widget _yearSummary(AppState s, List<Person> people) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowColor: WidgetStateProperty.all(Brand.soft),
        columns: [
          const DataColumn(label: Text('พนักงาน')),
          const DataColumn(label: Text('ทีม')),
          for (final t in s.types) DataColumn(label: Text('${t.name}\nใช้ / สิทธิ์ / เหลือ')),
        ],
        rows: [
          for (final p in people)
            DataRow(cells: [
              DataCell(Text(p.nickname)),
              DataCell(Text(s.teamName(p.teamId), style: const TextStyle(fontSize: 13))),
              for (final t in s.types)
                DataCell(Builder(builder: (_) {
                  final b = s.balance(p.id, t.code);
                  if (b == null) return const Text('-');
                  final left = b.quota - b.used;
                  return Text.rich(TextSpan(children: [
                    TextSpan(text: '${num1(b.used)} / ${num1(b.quota)} / '),
                    TextSpan(
                        text: num1(left),
                        style: TextStyle(fontWeight: FontWeight.w700, color: left < 0 ? Brand.bad : null)),
                    if (b.pending > 0)
                      TextSpan(text: '  (รอ ${num1(b.pending)})', style: const TextStyle(fontSize: 12, color: Brand.muted)),
                  ]));
                })),
            ]),
        ],
      ),
    );
  }
}
