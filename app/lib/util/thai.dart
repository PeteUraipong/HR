import '../state/models.dart';

const dayShort = ['อา', 'จ', 'อ', 'พ', 'พฤ', 'ศ', 'ส'];
const dayFull = ['อาทิตย์', 'จันทร์', 'อังคาร', 'พุธ', 'พฤหัสบดี', 'ศุกร์', 'เสาร์'];
const monthFull = [
  'มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน',
  'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม',
];
const monthShort = [
  'ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.',
  'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.',
];

/// 14 ธ.ค. 2569
String thDate(DateTime d) => '${d.day} ${monthShort[d.month - 1]} ${d.year + 543}';

String thRange(DateTime a, DateTime b) => a == b ? thDate(a) : '${thDate(a)} – ${thDate(b)}';

String thDateTime(DateTime d) =>
    '${thDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// 1, 1.5, 2 (ไม่มี .0)
String num1(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

String money(double? v) {
  if (v == null) return '-';
  final s = v.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0 && s[i - 1] != '-') b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

String daysOffText(List<int> days) =>
    days.isEmpty ? 'ยังไม่กำหนด' : days.map((d) => dayShort[d]).join(', ');

String yearsOfService(String? startIso, DateTime today) {
  if (startIso == null) return '-';
  final a = dateOnly(startIso);
  var m = (today.year - a.year) * 12 + today.month - a.month;
  if (today.day < a.day) m--;
  if (m < 0) return '-';
  final y = m ~/ 12;
  return '${y > 0 ? '$y ปี ' : ''}${m % 12} ด.';
}
