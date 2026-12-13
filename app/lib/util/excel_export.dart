import 'package:excel/excel.dart';

import '../state/app_state.dart';
import '../state/models.dart';
import 'thai.dart';

/// สร้างไฟล์ Excel ภาพรวมการลารายเดือน (ลงสีแล้ว) + ข้อมูลใบลาดิบของเดือนนั้น
/// คืนค่าไบต์ของไฟล์ (บนเว็บ excel.save จะดาวน์โหลดให้อัตโนมัติ)
List<int>? exportMonthExcel(AppState s, List<Person> people, int year, int month) {
  final excel = Excel.createExcel();
  final sheetName = 'ภาพรวม ${monthShort[month - 1]} ${year + 543}';
  final def = excel.getDefaultSheet();
  if (def != null) excel.rename(def, sheetName);
  final sh = excel[sheetName];

  final n = DateTime.utc(year, month + 1, 0).day;
  final days = [for (var d = 1; d <= n; d++) DateTime.utc(year, month, d)];

  CellIndex at(int c, int r) => CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r);
  void put(int c, int r, String v, {String? bg, String? fg, bool bold = false}) {
    final cell = sh.cell(at(c, r));
    cell.value = TextCellValue(v);
    cell.cellStyle = CellStyle(
      bold: bold,
      horizontalAlign: c >= 2 ? HorizontalAlign.Center : HorizontalAlign.Left,
      backgroundColorHex: bg == null ? ExcelColor.none : ExcelColor.fromHexString(bg),
      fontColorHex: fg == null ? ExcelColor.black : ExcelColor.fromHexString(fg),
    );
  }

  put(0, 0, 'ภาพรวมการลา ${monthFull[month - 1]} ${year + 543}  '
      '(ดำ = วันหยุดประจำสัปดาห์, เหลือง = ลาพักร้อน, เขียว = ลากิจ, แดง = ลาป่วย, ตัวอักษรจาง = รออนุมัติ)', bold: true);

  const head = '#EFE9DF';
  put(0, 1, 'ทีม', bg: head, bold: true);
  put(1, 1, 'ชื่อเล่น', bg: head, bold: true);
  for (var i = 0; i < n; i++) {
    put(2 + i, 1, '${days[i].day}\n${dayShort[dow(days[i])]}', bg: head, bold: true);
  }
  final typeCols = s.types;
  for (var j = 0; j < typeCols.length; j++) {
    put(2 + n + j, 1, typeCols[j].name, bg: head, bold: true);
  }

  var r = 2;
  for (final p in s.sortByTeam(people)) {
    put(0, r, s.teamName(p.teamId));
    put(1, r, p.nickname);
    final tot = <String, double>{};
    for (var i = 0; i < n; i++) {
      final d = days[i];
      if (p.daysOff.contains(dow(d))) {
        put(2 + i, r, '', bg: '#111111');
        continue;
      }
      LeaveRequest? l;
      for (final x in s.leaves) {
        if (x.employeeId == p.id && x.active && x.covers(d)) {
          l = x;
          break;
        }
      }
      if (l == null) {
        put(2 + i, r, '');
        continue;
      }
      final t = s.type(l.leaveTypeId);
      if (t == null) continue;
      final pending = l.status == LeaveStatus.pending;
      final hex = '#${t.color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
      put(2 + i, r, '${t.letter}${l.halfDay ? '½' : ''}${pending ? '?' : ''}',
          bg: pending ? '#FFFFFF' : hex, fg: pending ? hex : (t.code == 'vacation' ? '#000000' : '#FFFFFF'), bold: true);
      if (!pending) tot[t.code] = (tot[t.code] ?? 0) + (l.halfDay ? 0.5 : 1);
    }
    for (var j = 0; j < typeCols.length; j++) {
      put(2 + n + j, r, num1(tot[typeCols[j].code] ?? 0), bold: true);
    }
    r++;
  }
  sh.setColumnWidth(0, 22);
  sh.setColumnWidth(1, 14);
  for (var i = 0; i < n; i++) {
    sh.setColumnWidth(2 + i, 5);
  }

  // แผ่นที่ 2: ใบลาของเดือนนี้
  final raw = excel['ใบลา'];
  final hdr = ['เลขที่', 'ชื่อเล่น', 'ทีม', 'ประเภท', 'เริ่ม', 'สิ้นสุด', 'ครึ่งวัน', 'จำนวนวัน', 'เหตุผล', 'สถานะ', 'ผู้อนุมัติ', 'หมายเหตุ'];
  for (var c = 0; c < hdr.length; c++) {
    raw.cell(at(c, 0))
      ..value = TextCellValue(hdr[c])
      ..cellStyle = CellStyle(bold: true, backgroundColorHex: ExcelColor.fromHexString(head));
  }
  final first = DateTime.utc(year, month, 1);
  final last = DateTime.utc(year, month, n);
  final ids = people.map((p) => p.id).toSet();
  final rows = s.leaves.where((l) => ids.contains(l.employeeId) && !l.start.isAfter(last) && !l.end.isBefore(first)).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  var rr = 1;
  for (final l in rows) {
    final p = s.person(l.employeeId);
    final vals = <CellValue>[
      TextCellValue(l.requestNo),
      TextCellValue(p?.nickname ?? ''),
      TextCellValue(s.teamName(p?.teamId)),
      TextCellValue(s.type(l.leaveTypeId)?.name ?? ''),
      TextCellValue(isoDate(l.start)),
      TextCellValue(isoDate(l.end)),
      TextCellValue(l.halfDay ? 'ใช่' : ''),
      DoubleCellValue(l.days),
      TextCellValue(l.reason ?? ''),
      TextCellValue(statusTh[l.status]!),
      TextCellValue(s.person(l.decidedBy)?.nickname ?? ''),
      TextCellValue(l.decisionNote ?? ''),
    ];
    for (var c = 0; c < vals.length; c++) {
      raw.cell(at(c, rr)).value = vals[c];
    }
    rr++;
  }

  return excel.save(fileName: 'การลา_${year + 543}-${month.toString().padLeft(2, '0')}.xlsx');
}
