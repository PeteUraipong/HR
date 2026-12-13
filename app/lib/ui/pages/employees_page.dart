import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../state/models.dart';
import '../../util/errors.dart';
import '../../util/thai.dart';
import '../theme.dart';
import '../widgets.dart';

class EmployeesPage extends StatefulWidget {
  const EmployeesPage({super.key});
  @override
  State<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends State<EmployeesPage> {
  bool showInactive = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = s.people
        .where((p) => (s.canViewEmployeeIds.contains(p.id) || s.canManageEmployeeIds.contains(p.id)) && (showInactive || p.active))
        .toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: Text('ข้อมูลพนักงาน (${list.where((p) => p.active).length} คน)',
              style: Theme.of(context).textTheme.titleLarge),
        ),
        Row(children: [
          Checkbox(value: showInactive, onChanged: (v) => setState(() => showInactive = v ?? false)),
          const Text('แสดงคนที่ลาออก'),
        ]),
        if (s.canAddEmployee) ...[
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: () => openEmployee(context, null), icon: const Icon(Icons.add), label: const Text('เพิ่มพนักงาน')),
        ],
      ]),
      const SizedBox(height: 8),
      for (final t in s.teams)
        if (list.any((p) => p.inTeam(t.id))) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(t.name, style: Theme.of(context).textTheme.titleMedium),
          ),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final p in list.where((p) => p.inTeam(t.id)))
              SizedBox(
                width: 170,
                child: Opacity(
                  opacity: p.active ? 1 : 0.5,
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => openEmployee(context, p.id),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(children: [
                          Avatar(p, size: 64),
                          const SizedBox(height: 6),
                          Text(p.nickname, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(p.positionTitle ?? '-',
                              textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Brand.muted)),
                          Text('${p.code ?? ''}${p.active ? '' : ' · ลาออก'}${p.teamId != t.id ? ' · ทีมหลัก: ${s.teamName(p.teamId)}' : ''}',
                              textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Brand.muted)),
                          if (s.canManageEmployeeIds.contains(p.id) && (p.daysOff.isEmpty || !p.hasStartDate))
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                              decoration: BoxDecoration(color: const Color(0xFFFFF1CC), borderRadius: BorderRadius.circular(10)),
                              child: Text(
                                'ยังไม่กรอก${p.daysOff.isEmpty ? 'วันหยุด' : ''}${p.daysOff.isEmpty && !p.hasStartDate ? ' / ' : ''}${!p.hasStartDate ? 'วันเข้างาน' : ''}',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF8A6100)),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ],
      if (list.isEmpty) const SectionCard(child: Text('ยังไม่มีข้อมูลพนักงาน')),
    ]);
  }
}

Future<void> openEmployee(BuildContext context, String? id) async {
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => EmployeeForm(id: id)));
}

/// แบบฟอร์มข้อมูลพนักงาน (เพิ่ม/ดู/แก้ไข)
class EmployeeForm extends StatefulWidget {
  final String? id;
  const EmployeeForm({super.key, this.id});
  @override
  State<EmployeeForm> createState() => _EmployeeFormState();
}

class _EmployeeFormState extends State<EmployeeForm> {
  Map<String, dynamic>? d;
  bool loading = true;
  bool busy = false;
  final c = <String, TextEditingController>{};
  String? teamId;
  Set<String> extraTeams = {};
  Set<int> daysOff = {};
  DateTime? startDate;
  bool personalCustom = false;
  bool vacationCustom = false;
  List<Map<String, dynamic>> categories = [];

  TextEditingController ctl(String k) => c.putIfAbsent(k, () => TextEditingController());

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    try {
      Map<String, dynamic> m;
      if (widget.id == null) {
        m = {'can_edit': true, 'active': true, 'team_id': s.teams.isNotEmpty ? s.teams.first.id : null, 'days_off': [0]};
        if (s.isOwner) m['pay'] = <String, dynamic>{};
      } else {
        m = Map<String, dynamic>.from(await s.sb.rpc('employee_detail', params: {'p_id': widget.id}) as Map);
      }
      final cats = await s.sb.from('document_categories').select('id, name').order('name');
      if (!mounted) return;
      categories = cats;
      d = m;
      for (final k in ['nickname', 'first_name', 'last_name', 'position_title', 'phone', 'notes']) {
        ctl(k).text = (m[k] ?? '').toString();
      }
      ctl('personal_quota').text = m['personal_quota'] == null ? '' : num1(toD(m['personal_quota']));
      ctl('vacation_quota').text = m['vacation_quota'] == null ? '' : num1(toD(m['vacation_quota']));
      ctl('sick_quota').text = m['sick_quota'] == null ? '' : num1(toD(m['sick_quota']));
      personalCustom = m['personal_quota'] != null;
      vacationCustom = m['vacation_quota'] != null;
      teamId = m['team_id'] as String?;
      extraTeams = toStrList(m['extra_team_ids']).toSet();
      daysOff = toIntList(m['days_off']).toSet();
      startDate = m['start_date'] == null ? null : dateOnly(m['start_date'] as String);
      final pay = m['pay'] as Map?;
      if (pay != null) {
        for (final k in ['salary', 'other_income', 'fuel_rate']) {
          ctl('pay_$k').text = pay[k] == null ? '' : num1(toD(pay[k]));
        }
        ctl('pay_other_income_note').text = (pay['other_income_note'] ?? '').toString();
        ctl('pay_benefits').text = (pay['benefits'] ?? '').toString();
      }
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => loading = false);
  }

  bool get editable => d?['can_edit'] == true;

  Future<void> _save() async {
    final s = AppScope.read(context);
    if (ctl('nickname').text.trim().isEmpty) {
      toast(context, 'กรุณาใส่ชื่อเล่น', error: true);
      return;
    }
    if (daysOff.isEmpty && !await confirmDialog(context, 'ยังไม่ได้เลือกวันหยุดประจำสัปดาห์ บันทึกต่อหรือไม่?')) return;
    final p = <String, dynamic>{
      'id': widget.id,
      'nickname': ctl('nickname').text,
      'first_name': ctl('first_name').text,
      'last_name': ctl('last_name').text,
      'team_id': teamId,
      'extra_team_ids': extraTeams.toList(),
      'position_title': ctl('position_title').text,
      'start_date': startDate == null ? '' : isoDate(startDate!),
      'days_off': daysOff.toList(),
      'personal_quota': personalCustom ? ctl('personal_quota').text : '',
      'vacation_quota': vacationCustom ? ctl('vacation_quota').text : '',
      'sick_quota': ctl('sick_quota').text,
      'phone': ctl('phone').text,
      'notes': ctl('notes').text,
    };
    if (s.isOwner) {
      p['pay'] = {
        'salary': ctl('pay_salary').text,
        'other_income': ctl('pay_other_income').text,
        'other_income_note': ctl('pay_other_income_note').text,
        'fuel_rate': ctl('pay_fuel_rate').text,
        'benefits': ctl('pay_benefits').text,
      };
    }
    if (!mounted) return;
    setState(() => busy = true);
    final ok = await runTask(context, () async {
      await s.sb.rpc('save_employee', params: {'p': p});
      await s.reload();
    }, done: 'บันทึกแล้ว');
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) Navigator.pop(context);
  }

  Future<void> _setActive(bool on) async {
    final s = AppScope.read(context);
    if (!await confirmDialog(context, on ? 'เปลี่ยนสถานะเป็นกลับมาทำงาน?' : 'ปิดสถานะพนักงานคนนี้ (ลาออก)? ข้อมูลเดิมยังเก็บไว้')) return;
    if (!mounted) return;
    final ok = await runTask(context, () async {
      await s.sb.rpc('set_employee_active', params: {'p_id': widget.id, 'p_active': on});
      await s.reload();
    });
    if (ok && mounted) Navigator.pop(context);
  }

  Future<void> _uploadDoc() async {
    final s = AppScope.read(context);
    String? cat = categories.isNotEmpty ? categories.first['id'] as String : null;
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('หมวดเอกสาร'),
          content: DropdownButton<String>(
            value: cat,
            isExpanded: true,
            items: [for (final x in categories) DropdownMenuItem(value: x['id'] as String, child: Text(x['name'] as String))],
            onChanged: (v) => set(() => cat = v),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, cat), child: const Text('เลือกไฟล์')),
          ],
        ),
      ),
    );
    if (picked == null) return;
    final r = await FilePicker.platform.pickFiles(withData: true);
    if (r == null || r.files.single.bytes == null || !mounted) return;
    final f = r.files.single;
    if (f.size > 15 * 1024 * 1024) {
      toast(context, 'ไฟล์ใหญ่เกิน 15MB', error: true);
      return;
    }
    await runTask(context, () async {
      final path = await s.uploadFile(widget.id!, 'docs', f.name, f.bytes!, null);
      await s.sb.from('employee_documents').insert({
        'company_id': s.access['company_id'],
        'employee_id': widget.id,
        'category_id': picked,
        'title': f.name,
        'storage_path': path,
        'uploaded_by': s.myEmployeeId,
      });
    }, done: 'อัปโหลดแล้ว');
    if (mounted) {
      setState(() => loading = true);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ro = !editable;
    return Scaffold(
      appBar: AppBar(title: Text(widget.id == null ? 'เพิ่มพนักงานใหม่' : (d?['nickname'] ?? '').toString())),
      body: loading || d == null
          ? Center(child: loading ? const CircularProgressIndicator() : const Text('ไม่พบข้อมูล'))
          : ListView(padding: const EdgeInsets.all(16), children: [
              SectionCard(
                title: 'ข้อมูลทั่วไป',
                child: Column(children: [
                  _row([_tf('nickname', 'ชื่อเล่น *', ro), _tf('first_name', 'ชื่อจริง', ro), _tf('last_name', 'นามสกุล', ro)]),
                  _row([
                    DropdownButtonFormField<String>(
                      initialValue: teamId,
                      decoration: const InputDecoration(labelText: 'ทีมหลัก *'),
                      items: [for (final t in s.teams) DropdownMenuItem(value: t.id, child: Text(t.name))],
                      onChanged: ro ? null : (v) => setState(() => teamId = v),
                    ),
                    _tf('position_title', 'ตำแหน่ง', ro),
                    OutlinedButton.icon(
                      onPressed: ro
                          ? null
                          : () async {
                              final x = await showDatePicker(
                                context: context,
                                initialDate: startDate ?? DateTime.now(),
                                firstDate: DateTime(1990),
                                lastDate: DateTime(DateTime.now().year + 1),
                              );
                              if (x != null) setState(() => startDate = DateTime.utc(x.year, x.month, x.day));
                            },
                      icon: const Icon(Icons.event),
                      label: Text(startDate == null ? 'วันเข้างาน: ยังไม่กรอก' : 'วันเข้างาน: ${thDate(startDate!)}'),
                    ),
                  ]),
                  _label('ทำงานในทีมอื่นด้วย (ถ้ามี)'),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final t in s.teams.where((t) => t.id != teamId))
                      FilterChip(
                        label: Text(t.name),
                        selected: extraTeams.contains(t.id),
                        onSelected: ro ? null : (v) => setState(() => v ? extraTeams.add(t.id) : extraTeams.remove(t.id)),
                      ),
                  ]),
                  _label('วันหยุดประจำสัปดาห์'),
                  Wrap(spacing: 6, children: [
                    for (var i = 0; i < 7; i++)
                      FilterChip(
                        label: Text(dayShort[i]),
                        selected: daysOff.contains(i),
                        onSelected: ro ? null : (v) => setState(() => v ? daysOff.add(i) : daysOff.remove(i)),
                      ),
                  ]),
                  const SizedBox(height: 10),
                  _tf('phone', 'เบอร์โทร', ro),
                ]),
              ),
              SectionCard(
                title: 'โควต้าวันลาต่อปี',
                child: _row([
                  _quota('ลากิจ', 'personal_quota', personalCustom, (v) => setState(() => personalCustom = v),
                      'ค่าเริ่มต้นตามกฎหมาย ${num1(s.law['personal'] ?? 3)} วัน/ปี', ro),
                  _quota('ลาพักร้อน', 'vacation_quota', vacationCustom, (v) => setState(() => vacationCustom = v),
                      'ค่าเริ่มต้น ${num1(s.law['vacation'] ?? 6)} วัน/ปี เมื่อทำงานครบ 1 ปี', ro),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const SizedBox(height: 48),
                    _tf('sick_quota', 'ลาป่วย (ว่าง = ${num1(s.law['sick'] ?? 30)} วัน)', ro, number: true),
                    const Text('ได้รับค่าจ้างไม่เกิน 30 วัน/ปี', style: TextStyle(fontSize: 12, color: Brand.muted)),
                  ]),
                ]),
              ),
              if (d!['pay'] != null)
                SectionCard(
                  title: 'รายได้ & สวัสดิการ (เห็นเฉพาะ founder)',
                  child: Column(children: [
                    _row([
                      _tf('pay_salary', 'เงินเดือน (บาท)', false, number: true),
                      _tf('pay_other_income', 'รายได้อื่นๆ ประจำ/เดือน (บาท)', false, number: true),
                      _tf('pay_fuel_rate', 'อัตราค่าน้ำมัน (บาท/กม.)', false, number: true),
                    ]),
                    _tf('pay_other_income_note', 'รายละเอียดรายได้อื่นๆ', false),
                    const SizedBox(height: 10),
                    _tf('pay_benefits', 'สวัสดิการอื่นๆ', false, lines: 3),
                  ]),
                ),
              SectionCard(title: 'ข้อมูลเพิ่มเติม', child: _tf('notes', 'ผู้ติดต่อฉุกเฉิน, ทักษะ ฯลฯ', ro, lines: 3)),
              if (widget.id != null)
                SectionCard(
                  title: 'เอกสาร (สัญญา / consent / บัตรประชาชน ฯลฯ)',
                  trailing: editable
                      ? TextButton.icon(onPressed: _uploadDoc, icon: const Icon(Icons.upload_file), label: const Text('เพิ่มไฟล์'))
                      : null,
                  child: Column(children: [
                    for (final doc in (d!['documents'] as List? ?? []).cast<Map>())
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.description_outlined),
                        title: Text(doc['title'].toString()),
                        subtitle: Text(doc['category'].toString()),
                        trailing: TextButton(
                          onPressed: () => openStorageFile(context, doc['path'].toString()),
                          child: const Text('เปิด'),
                        ),
                      ),
                    if ((d!['documents'] as List? ?? []).isEmpty)
                      const Align(alignment: Alignment.centerLeft, child: Text('ยังไม่มี', style: TextStyle(color: Brand.muted))),
                  ]),
                )
              else
                const Text('💡 บันทึกข้อมูลก่อน แล้วจึงเพิ่มไฟล์สัญญา/consent ได้', style: TextStyle(color: Brand.muted)),
              if (editable)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(children: [
                    FilledButton(onPressed: busy ? null : _save, child: const Text('บันทึก')),
                    const SizedBox(width: 8),
                    OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('ปิด')),
                    const Spacer(),
                    if (widget.id != null)
                      d!['active'] == true
                          ? TextButton(
                              onPressed: () => _setActive(false),
                              style: TextButton.styleFrom(foregroundColor: Brand.bad),
                              child: const Text('ปิดสถานะ (ลาออก)'))
                          : TextButton(onPressed: () => _setActive(true), child: const Text('กลับมาทำงาน')),
                  ]),
                ),
            ]),
    );
  }

  Widget _label(String t) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 6),
          child: Text(t, style: const TextStyle(fontSize: 13, color: Brand.muted)),
        ),
      );

  Widget _row(List<Widget> children) => LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 600) {
          return Column(children: [
            for (final w in children) Padding(padding: const EdgeInsets.only(bottom: 10), child: w),
          ]);
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: children[i]),
            ],
          ]),
        );
      });

  Widget _tf(String k, String label, bool ro, {bool number = false, int lines = 1}) => TextField(
        controller: ctl(k),
        readOnly: ro,
        maxLines: lines,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
        decoration: InputDecoration(labelText: label),
      );

  Widget _quota(String label, String key, bool custom, ValueChanged<bool> onCustom, String hint, bool ro) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: custom,
          onChanged: ro ? null : (v) => onCustom(v ?? false),
          title: const Text('กำหนดเอง (ไม่ใช้ค่าตามกฎหมาย)', style: TextStyle(fontSize: 13)),
        ),
        TextField(
          controller: ctl(key),
          enabled: custom && !ro,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'วัน/ปี'),
        ),
        Text(hint, style: const TextStyle(fontSize: 12, color: Brand.muted)),
      ]);
}
