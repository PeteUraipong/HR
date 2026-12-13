import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../state/models.dart';
import '../../util/errors.dart';
import '../../util/thai.dart';
import '../theme.dart';
import '../widgets.dart';
import 'employees_page.dart';

/// รายได้ & สวัสดิการ — เปิดได้เฉพาะ founder (ฐานข้อมูลบล็อกคนอื่นด้วย)
class PayrollPage extends StatefulWidget {
  const PayrollPage({super.key});
  @override
  State<PayrollPage> createState() => _PayrollPageState();
}

class _PayrollPageState extends State<PayrollPage> {
  Future<List<Map<String, dynamic>>>? future;
  int? loadedYear;

  Future<List<Map<String, dynamic>>> _load(AppState s) async {
    final r = await s.sb.rpc('payroll_rows', params: {'p_year': s.year});
    return (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (future == null || loadedYear != s.year) {
      loadedYear = s.year;
      future = _load(s);
    }
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: future,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text(errText(snap.error!)));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final rows = snap.data!.where((r) => r['status'] == 'active').toList();
        final total = rows.fold<double>(0, (a, r) => a + toD(r['salary']) + toD(r['other_income']));
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text('รายได้ & สวัสดิการ', style: Theme.of(context).textTheme.titleLarge),
          const Text('🔒 เห็นได้เฉพาะ founder · แตะชื่อเพื่อแก้ไข', style: TextStyle(color: Brand.muted)),
          const SizedBox(height: 8),
          SectionCard(
            child: Text('รวมเงินเดือน + รายได้อื่นต่อเดือน (${rows.length} คน): ${money(total)} บาท',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          SectionCard(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(Brand.soft),
                columns: const [
                  DataColumn(label: Text('พนักงาน')),
                  DataColumn(label: Text('ทีม / ตำแหน่ง')),
                  DataColumn(label: Text('อายุงาน')),
                  DataColumn(label: Text('เงินเดือน'), numeric: true),
                  DataColumn(label: Text('รายได้อื่น'), numeric: true),
                  DataColumn(label: Text('ค่าน้ำมัน\nบาท/กม.'), numeric: true),
                  DataColumn(label: Text('สวัสดิการ')),
                  DataColumn(label: Text('วันลาใช้/สิทธิ์\nกิจ · พักร้อน · ป่วย')),
                ],
                rows: [
                  for (final r in rows)
                    DataRow(cells: [
                      DataCell(
                        Text('${r['nickname']}${(r['first_name'] ?? '').toString().isEmpty ? '' : ' (${r['first_name']})'}',
                            style: const TextStyle(color: Brand.accent, fontWeight: FontWeight.w600)),
                        onTap: () async {
                          await openEmployee(context, r['id'] as String);
                          if (mounted) setState(() => future = _load(s));
                        },
                      ),
                      DataCell(Text('${s.teamName(r['team_id'] as String?)}\n${r['position_title'] ?? ''}',
                          style: const TextStyle(fontSize: 13))),
                      DataCell(Text(yearsOfService(r['start_date'] as String?, s.today))),
                      DataCell(Text(r['salary'] == null ? '-' : money(toD(r['salary'])))),
                      DataCell(Tooltip(
                        message: (r['other_income_note'] ?? '').toString(),
                        child: Text(r['other_income'] == null ? '-' : money(toD(r['other_income']))),
                      )),
                      DataCell(Text(r['fuel_rate'] == null ? '-' : num1(toD(r['fuel_rate'])))),
                      DataCell(SizedBox(
                        width: 180,
                        child: Text((r['benefits'] ?? '').toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
                      )),
                      DataCell(Text(_leave(r['leave'] as Map?))),
                    ]),
                ],
              ),
            ),
          ),
        ]);
      },
    );
  }

  String _leave(Map? m) {
    String one(String code) {
      final x = m?[code] as Map?;
      if (x == null) return '-';
      return '${num1(toD(x['used']))}/${num1(toD(x['quota']))}';
    }

    return '${one('personal')} · ${one('vacation')} · ${one('sick')}';
  }
}
