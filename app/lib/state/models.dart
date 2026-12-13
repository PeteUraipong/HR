import 'package:flutter/material.dart';

double toD(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

double? toDn(dynamic v) {
  if (v == null || v == '') return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

List<String> toStrList(dynamic v) =>
    v is List ? v.map((e) => e.toString()).toList() : <String>[];

List<int> toIntList(dynamic v) =>
    v is List ? v.map((e) => e is int ? e : int.parse(e.toString())).toList() : <int>[];

/// วันที่แบบไม่มีเวลา (เก็บเป็น UTC เที่ยงคืน เพื่อไม่ให้เพี้ยนตามเขตเวลา)
DateTime dateOnly(String s) {
  final p = s.substring(0, 10).split('-').map(int.parse).toList();
  return DateTime.utc(p[0], p[1], p[2]);
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 0 = อาทิตย์ ... 6 = เสาร์ (ตรงกับฐานข้อมูล)
int dow(DateTime d) => d.weekday % 7;

Color hexColor(String? hex, [Color fallback = Colors.grey]) {
  if (hex == null || hex.length < 7) return fallback;
  return Color(int.parse('FF${hex.substring(1, 7)}', radix: 16));
}

class Team {
  final String id;
  final String name;
  final String? leadId;
  Team.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        name = j['name'] as String,
        leadId = j['lead_employee_id'] as String?;
}

class LeaveType {
  final String id;
  final String code;
  final String name;
  final Color color;
  LeaveType.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        code = j['code'] as String,
        name = j['name'] as String,
        color = hexColor(j['color'] as String?);

  String get letter => switch (code) {
        'vacation' => 'พ',
        'personal' => 'ก',
        'sick' => 'ป',
        _ => name.characters.first,
      };

  IconData get icon => switch (code) {
        'vacation' => Icons.beach_access_outlined,
        'personal' => Icons.assignment_outlined,
        'sick' => Icons.medical_services_outlined,
        _ => Icons.event_busy_outlined,
      };

  /// สีตัวอักษรบนพื้นสีของประเภทนี้
  Color get onColor => code == 'vacation' ? Colors.black : Colors.white;
}

/// รายชื่อพนักงาน (ข้อมูลที่ทุกคนในร้านเห็นได้)
class Person {
  final String id;
  final String nickname;
  final String displayName;
  final String? teamId;
  final List<String> extraTeamIds;
  final String? positionTitle;
  final List<int> daysOff;
  final bool active;
  final String? photoPath;
  final String? code;
  final bool hasStartDate;

  Person.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        nickname = j['nickname'] as String,
        displayName = (j['display_name'] ?? j['nickname']) as String,
        teamId = j['team_id'] as String?,
        extraTeamIds = toStrList(j['extra_team_ids']),
        positionTitle = j['position_title'] as String?,
        daysOff = toIntList(j['days_off']),
        active = j['active'] == true,
        photoPath = j['photo_path'] as String?,
        code = j['employee_code'] as String?,
        hasStartDate = j['has_start_date'] == true;

  List<String> get teamIds => [if (teamId != null) teamId!, ...extraTeamIds];
  bool inTeam(String? t) => t == null || teamIds.contains(t);
}

enum LeaveStatus { pending, approved, rejected, cancelled }

const statusTh = {
  LeaveStatus.pending: 'รออนุมัติ',
  LeaveStatus.approved: 'อนุมัติแล้ว',
  LeaveStatus.rejected: 'ไม่อนุมัติ',
  LeaveStatus.cancelled: 'ยกเลิก',
};

class LeaveRequest {
  final String id;
  final String requestNo;
  final String employeeId;
  final String leaveTypeId;
  final DateTime start;
  final DateTime end;
  final bool halfDay;
  final double days;
  final String? reason;
  final String? attachment;
  final LeaveStatus status;
  final String? decidedBy;
  final DateTime? decidedAt;
  final String? decisionNote;
  final String? requestedBy;
  final DateTime createdAt;

  LeaveRequest.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        requestNo = (j['request_no'] ?? '') as String,
        employeeId = j['employee_id'] as String,
        leaveTypeId = j['leave_type_id'] as String,
        start = dateOnly(j['start_date'] as String),
        end = dateOnly(j['end_date'] as String),
        halfDay = j['half_day'] == true,
        days = toD(j['days']),
        reason = j['reason'] as String?,
        attachment = j['attachment'] as String?,
        status = LeaveStatus.values.byName(j['status'] as String),
        decidedBy = j['decided_by'] as String?,
        decidedAt = j['decided_at'] == null ? null : DateTime.parse(j['decided_at'] as String).toLocal(),
        decisionNote = j['decision_note'] as String?,
        requestedBy = j['requested_by'] as String?,
        createdAt = DateTime.parse(j['created_at'] as String).toLocal();

  bool covers(DateTime d) => !d.isBefore(start) && !d.isAfter(end);
  bool get active => status == LeaveStatus.pending || status == LeaveStatus.approved;
}

class Balance {
  final String employeeId;
  final String code;
  final double quota;
  final double used;
  final double pending;
  final double remaining;
  Balance.fromJson(Map<String, dynamic> j)
      : employeeId = j['employee_id'] as String,
        code = j['code'] as String,
        quota = toD(j['quota']),
        used = toD(j['used']),
        pending = toD(j['pending']),
        remaining = toD(j['remaining']);
}

/// วันทำงานในช่วงที่ลา (ไม่นับวันหยุดประจำสัปดาห์) — ใช้แสดงตัวอย่างเท่านั้น ฐานข้อมูลคำนวณจริง
List<DateTime> workDates(List<int> daysOff, DateTime start, DateTime end) {
  final out = <DateTime>[];
  var d = start;
  var guard = 0;
  while (!d.isAfter(end) && guard++ < 400) {
    if (!daysOff.contains(dow(d))) out.add(d);
    d = d.add(const Duration(days: 1));
  }
  return out;
}
