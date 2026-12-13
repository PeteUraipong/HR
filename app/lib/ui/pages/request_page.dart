import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../state/models.dart';
import '../../util/errors.dart';
import '../../util/thai.dart';
import '../shell.dart';
import '../theme.dart';
import '../widgets.dart';

class RequestPage extends StatefulWidget {
  const RequestPage({super.key});
  @override
  State<RequestPage> createState() => _RequestPageState();
}

class _RequestPageState extends State<RequestPage> {
  String? empId;
  String typeCode = 'vacation';
  late DateTime start;
  late DateTime end;
  bool halfDay = false;
  bool approveNow = false;
  bool busy = false;
  PlatformFile? file;
  final reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    start = s.today;
    end = s.today;
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  List<Person> _requestable(AppState s) => s.activePeople
      .where((p) => (p.id == s.myEmployeeId && s.can('leave.request')) || s.canApproveIds.contains(p.id))
      .toList();

  Future<void> _pickDate(bool isStart) async {
    final d = await showDatePicker(
      context: context,
      initialDate: isStart ? start : end,
      firstDate: DateTime(start.year - 1),
      lastDate: DateTime(start.year + 2),
    );
    if (d == null) return;
    final u = DateTime.utc(d.year, d.month, d.day);
    setState(() {
      if (isStart) {
        start = u;
        if (end.isBefore(start)) end = start;
      } else {
        end = u.isBefore(start) ? start : u;
      }
      if (start != end) halfDay = false;
    });
  }

  Future<void> _pickFile() async {
    final r = await FilePicker.platform.pickFiles(
      withData: true,
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'heic', 'pdf'],
    );
    if (r == null || r.files.isEmpty) return;
    final f = r.files.single;
    if (f.size > 15 * 1024 * 1024) {
      if (mounted) toast(context, 'ไฟล์ใหญ่เกิน 15MB', error: true);
      return;
    }
    setState(() => file = f);
  }

  Future<void> _submit({bool force = false, String? uploaded}) async {
    final s = AppScope.read(context);
    final id = empId!;
    setState(() => busy = true);
    try {
      var path = uploaded;
      if (path == null && file?.bytes != null) {
        path = await s.uploadFile(id, 'leave', file!.name, file!.bytes!, _mime(file!.extension));
      }
      final r = await s.requestLeave(
        employeeId: id,
        typeCode: typeCode,
        start: start,
        end: end,
        halfDay: halfDay,
        reason: reason.text.trim(),
        attachment: path,
        approveNow: approveNow,
        force: force,
      );
      if (!mounted) return;
      if (r['need_confirm'] == true) {
        final w = (r['warnings'] as List).join('\n');
        if (await confirmDialog(context, '⚠️ $w\n\nต้องการส่งใบลาต่อหรือไม่?', ok: 'ส่งต่อ')) {
          await _submit(force: true, uploaded: path);
        }
        return;
      }
      toast(context, r['status'] == 'approved' ? 'บันทึกและอนุมัติแล้ว' : 'ส่งใบลาแล้ว รออนุมัติ');
      reason.clear();
      setState(() {
        file = null;
        approveNow = false;
      });
      await s.reload();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? _mime(String? ext) => switch ((ext ?? '').toLowerCase()) {
        'pdf' => 'application/pdf',
        'png' => 'image/png',
        'jpg' || 'jpeg' => 'image/jpeg',
        'heic' => 'image/heic',
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = _requestable(s);
    if (list.isEmpty) {
      return const Center(child: Text('บัญชีของคุณยังยื่นใบลาไม่ได้ กรุณาแจ้งผู้ดูแลระบบ'));
    }
    if (empId == null || !list.any((p) => p.id == empId)) {
      empId = list.any((p) => p.id == s.myEmployeeId) ? s.myEmployeeId : list.first.id;
    }
    final emp = s.person(empId)!;
    final n = workDates(emp.daysOff, start, end).length;
    final canApproveThis = s.canApproveIds.contains(emp.id);

    final form = SectionCard(
      title: 'ยื่นใบลา',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (list.length > 1) ...[
          DropdownButtonFormField<String>(
            initialValue: empId,
            decoration: const InputDecoration(labelText: 'ลาให้พนักงาน'),
            items: [
              for (final p in s.sortByTeam(list))
                DropdownMenuItem(
                  value: p.id,
                  child: Text('${p.nickname} · ${s.teamName(p.teamId)}${p.id == s.myEmployeeId ? ' (ตัวฉัน)' : ''}'),
                ),
            ],
            onChanged: (v) => setState(() {
              empId = v;
              approveNow = false;
            }),
          ),
          const SizedBox(height: 12),
        ],
        const Text('ประเภทการลา', style: TextStyle(fontSize: 13, color: Brand.muted)),
        const SizedBox(height: 6),
        Row(children: [
          for (final t in s.types)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    backgroundColor: typeCode == t.code ? t.color.withValues(alpha: 0.15) : Colors.white,
                    side: BorderSide(color: typeCode == t.code ? t.color : Brand.line, width: 2),
                  ),
                  onPressed: () => setState(() => typeCode = t.code),
                  child: Column(children: [
                    Icon(t.icon, color: Brand.ink),
                    Text(t.name, style: const TextStyle(color: Brand.ink)),
                  ]),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _pickDate(true),
              icon: const Icon(Icons.event),
              label: Text('ตั้งแต่ ${thDate(start)}'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _pickDate(false),
              icon: const Icon(Icons.event),
              label: Text('ถึง ${thDate(end)}'),
            ),
          ),
        ]),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: halfDay,
          onChanged: start == end ? (v) => setState(() => halfDay = v ?? false) : null,
          title: const Text('ลาครึ่งวัน (เฉพาะลา 1 วัน)'),
        ),
        Text(
          n == 0
              ? 'ช่วงนี้เป็นวันหยุดประจำสัปดาห์ทั้งหมด'
              : 'นับเป็นวันลา ${halfDay ? '0.5' : '$n'} วันทำงาน (ไม่นับวันหยุดประจำสัปดาห์)',
          style: TextStyle(fontSize: 13, color: n == 0 ? Brand.bad : Brand.muted),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: reason,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'เหตุผล', hintText: 'เช่น ไปทำธุระที่อำเภอ / ไม่สบาย มีไข้'),
        ),
        const SizedBox(height: 10),
        Row(children: [
          OutlinedButton.icon(
            onPressed: _pickFile,
            icon: const Icon(Icons.attach_file),
            label: const Text('แนบไฟล์ (ไม่บังคับ)'),
          ),
          const SizedBox(width: 8),
          if (file != null)
            Expanded(
              child: Row(children: [
                Flexible(child: Text(file!.name, overflow: TextOverflow.ellipsis)),
                IconButton(onPressed: () => setState(() => file = null), icon: const Icon(Icons.close, size: 18)),
              ]),
            ),
        ]),
        if (canApproveThis)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: approveNow,
            onChanged: (v) => setState(() => approveNow = v ?? false),
            title: const Text('อนุมัติทันที (บันทึกแทนพนักงาน)'),
          ),
        const SizedBox(height: 8),
        FilledButton(onPressed: busy || n == 0 ? null : () => _submit(), child: const Text('ส่งใบลา')),
      ]),
    );

    final side = SectionCard(
      title: 'วันลาคงเหลือ ปี ${s.year + 543} · ${emp.nickname}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        BalanceRow(emp.id),
        const SizedBox(height: 8),
        Text('วันหยุดประจำสัปดาห์: ${daysOffText(emp.daysOff)}', style: const TextStyle(fontSize: 13, color: Brand.muted)),
      ]),
    );

    final history = SectionCard(title: 'ประวัติใบลา', child: LeaveList(s.leavesOf(emp.id)));

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 900) {
        return ListView(padding: const EdgeInsets.all(16), children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: form),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: side),
          ]),
          history,
        ]);
      }
      return ListView(padding: const EdgeInsets.all(16), children: [form, side, history]);
    });
  }
}
