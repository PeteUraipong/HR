import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../state/models.dart';
import '../../util/errors.dart';
import '../../util/thai.dart';
import '../theme.dart';
import '../widgets.dart';

/// สิทธิ์ที่กำหนดรายคนได้ (นอกเหนือจากสิทธิ์ตามบทบาท)
const permDefs = <(String, String, bool)>[
  // (รหัส, คำอธิบาย, เลือกขอบเขตทีมได้ไหม)
  ('leave.request', 'ยื่นใบลาของตัวเอง', false),
  ('leave.view', 'ดูภาพรวมการลา', true),
  ('leave.approve', 'อนุมัติ/ลาแทนพนักงาน', true),
  ('employee.view', 'ดูข้อมูลพนักงาน', true),
  ('employee.manage', 'เพิ่ม/แก้ข้อมูลพนักงาน', true),
  ('roles.manage', 'จัดการผู้ใช้ สิทธิ์ และทีม', false),
];

const allTeams = '00000000-0000-0000-0000-000000000000';

class UsersPage extends StatefulWidget {
  const UsersPage({super.key});
  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  List<Map<String, dynamic>>? users;
  List<Map<String, dynamic>> roles = [];
  String? error;
  final newTeam = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    newTeam.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    try {
      final u = await s.sb.rpc('admin_list_users');
      final r = await s.sb.from('roles').select('id, name, is_owner').order('name');
      if (!mounted) return;
      setState(() {
        users = (u as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        roles = r;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (error != null) return Center(child: Text(error!));
    if (users == null) return const Center(child: CircularProgressIndicator());
    final pending = users!.where((u) => u['status'] == 'pending').toList();
    final others = users!.where((u) => u['status'] != 'pending').toList();

    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('ผู้ใช้และสิทธิ์', style: Theme.of(context).textTheme.titleLarge),
      const Text('พนักงานสมัครเองจากหน้าเข้าสู่ระบบ แล้วผู้ดูแลกดอนุมัติ + ผูกกับชื่อพนักงานที่นี่',
          style: TextStyle(color: Brand.muted)),
      const SizedBox(height: 8),
      if (pending.isNotEmpty)
        SectionCard(
          title: 'รออนุมัติบัญชี (${pending.length})',
          color: const Color(0xFFFFF8E6),
          child: Column(children: [for (final u in pending) _userTile(s, u)]),
        ),
      SectionCard(title: 'บัญชีทั้งหมด (${others.length})', child: Column(children: [for (final u in others) _userTile(s, u)])),
      SectionCard(
        title: 'ทีม',
        child: Column(children: [
          for (final t in s.teams)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.name),
              subtitle: Text(
                  'หัวหน้าทีม: ${s.person(t.leadId)?.nickname ?? '-'} · ${s.activePeople.where((p) => p.inTeam(t.id)).length} คน'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                DropdownButton<String?>(
                  value: t.leadId,
                  hint: const Text('ตั้งหัวหน้า'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('— ไม่มี —')),
                    for (final p in s.activePeople.where((p) => p.inTeam(t.id)))
                      DropdownMenuItem(value: p.id, child: Text(p.nickname)),
                  ],
                  onChanged: (v) => runTask(context, () async {
                    await s.sb.rpc('admin_set_team_lead', params: {'p_team': t.id, 'p_emp': v});
                    await s.reload();
                  }),
                ),
                IconButton(
                  tooltip: 'ลบทีม',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (!await confirmDialog(context, 'ลบทีม "${t.name}"?')) return;
                    if (!context.mounted) return;
                    await runTask(context, () async {
                      await s.sb.rpc('admin_remove_team', params: {'p_id': t.id});
                      await s.reload();
                    });
                  },
                ),
              ]),
            ),
          Row(children: [
            Expanded(child: TextField(controller: newTeam, decoration: const InputDecoration(hintText: 'ชื่อทีมใหม่'))),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => runTask(context, () async {
                await s.sb.rpc('admin_add_team', params: {'p_name': newTeam.text});
                newTeam.clear();
                await s.reload();
              }, done: 'เพิ่มทีมแล้ว'),
              child: const Text('เพิ่มทีม'),
            ),
          ]),
        ]),
      ),
    ]);
  }

  Widget _userTile(AppState s, Map<String, dynamic> u) {
    final status = u['status'] as String;
    final roleNames = toStrList(u['role_ids']).map((id) => roles.firstWhere((r) => r['id'] == id, orElse: () => {'name': '?'})['name']).join(', ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Avatar(s.person(u['employee_id'] as String?)),
      title: Text('${u['display_name']}  ·  @${u['username']}'),
      subtitle: Text([
        status == 'active' ? 'ใช้งานได้' : (status == 'pending' ? 'รออนุมัติ' : 'ปิดใช้งาน'),
        u['nickname'] == null ? 'ยังไม่ผูกพนักงาน' : 'พนักงาน: ${u['nickname']}',
        if (roleNames.isNotEmpty) 'บทบาท: $roleNames',
        if (u['last_login_at'] != null) 'เข้าล่าสุด ${thDateTime(DateTime.parse(u['last_login_at'] as String))}',
      ].join(' · ')),
      trailing: FilledButton.tonal(
        onPressed: () async {
          final saved = await showDialog<bool>(context: context, builder: (_) => _UserDialog(user: u, roles: roles, s: s));
          if (saved == true) {
            await _load();
            await s.reload();
          }
        },
        child: Text(status == 'pending' ? 'อนุมัติ' : 'แก้ไข'),
      ),
    );
  }
}

class _UserDialog extends StatefulWidget {
  final Map<String, dynamic> user;
  final List<Map<String, dynamic>> roles;
  final AppState s;
  const _UserDialog({required this.user, required this.roles, required this.s});
  @override
  State<_UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends State<_UserDialog> {
  late String status;
  String? empId;
  late Set<String> roleIds;
  late Map<String, Map<String, dynamic>> perms;
  late TextEditingController name;

  @override
  void initState() {
    super.initState();
    final u = widget.user;
    status = u['status'] == 'pending' ? 'active' : u['status'] as String;
    empId = u['employee_id'] as String?;
    roleIds = toStrList(u['role_ids']).toSet();
    if (roleIds.isEmpty) {
      final staff = widget.roles.where((r) => r['name'] == 'พนักงาน');
      if (staff.isNotEmpty) roleIds.add(staff.first['id'] as String);
    }
    perms = {
      for (final e in ((u['perms'] as Map?) ?? {}).entries)
        e.key as String: {'scope': (e.value as Map)['scope'], 'team_ids': toStrList((e.value as Map)['team_ids'])},
    };
    name = TextEditingController(text: u['display_name'] as String? ?? '');
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = widget.s;
    final ok = await runTask(context, () async {
      await s.sb.rpc('admin_save_user', params: {
        'p': {
          'id': widget.user['id'],
          'status': status,
          'employee_id': empId,
          'role_ids': roleIds.toList(),
          'perms': perms,
          'display_name': name.text,
        }
      });
    }, done: 'บันทึกแล้ว');
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final free = s.activePeople;
    return AlertDialog(
      title: Text('บัญชี @${widget.user['username']}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'ชื่อที่แสดง')),
            const SizedBox(height: 10),
            DropdownButtonFormField<String?>(
              initialValue: empId,
              decoration: const InputDecoration(labelText: 'ผูกกับพนักงาน'),
              items: [
                const DropdownMenuItem(value: null, child: Text('— ยังไม่ผูก —')),
                for (final p in s.sortByTeam(free))
                  DropdownMenuItem(value: p.id, child: Text('${p.nickname} · ${s.teamName(p.teamId)}')),
              ],
              onChanged: (v) => setState(() => empId = v),
            ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'active', label: Text('ใช้งานได้')),
                ButtonSegment(value: 'disabled', label: Text('ปิดใช้งาน')),
              ],
              selected: {status},
              onSelectionChanged: (v) => setState(() => status = v.first),
            ),
            const SizedBox(height: 14),
            const Text('บทบาท', style: TextStyle(fontWeight: FontWeight.w700)),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final r in widget.roles)
                if (r['is_owner'] != true || s.isOwner)
                  FilterChip(
                    label: Text(r['name'] as String),
                    selected: roleIds.contains(r['id']),
                    onSelected: (v) => setState(() => v ? roleIds.add(r['id'] as String) : roleIds.remove(r['id'])),
                  ),
            ]),
            const SizedBox(height: 14),
            const Text('สิทธิ์เพิ่มเติมรายคน', style: TextStyle(fontWeight: FontWeight.w700)),
            const Text('ใช้เมื่ออยากให้คนนี้ทำได้มากกว่าบทบาท เช่น ให้ดูแลการลาของ 2 ทีม',
                style: TextStyle(fontSize: 12, color: Brand.muted)),
            for (final (code, label, teamScoped) in permDefs) _permRow(s, code, label, teamScoped),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('ยกเลิก')),
        FilledButton(onPressed: empId == null && status == 'active' && widget.user['status'] == 'pending' ? null : _save, child: const Text('บันทึก')),
      ],
    );
  }

  Widget _permRow(AppState s, String code, String label, bool teamScoped) {
    final p = perms[code];
    final scope = p?['scope'] as String? ?? 'none';
    final teamIds = (p?['team_ids'] as List?)?.cast<String>() ?? <String>[];
    final scopes = teamScoped
        ? const [('none', 'ไม่ให้'), ('self', 'ตัวเอง'), ('team', 'ทีมตัวเอง'), ('teams', 'เลือกทีม'), ('all', 'ทุกคน')]
        : const [('none', 'ไม่ให้'), ('all', 'ให้')];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label)),
          DropdownButton<String>(
            value: scopes.any((x) => x.$1 == scope) ? scope : 'none',
            items: [for (final (v, t) in scopes) DropdownMenuItem(value: v, child: Text(t))],
            onChanged: (v) => setState(() {
              if (v == null || v == 'none') {
                perms.remove(code);
              } else {
                perms[code] = {'scope': v, 'team_ids': v == 'teams' ? teamIds : <String>[]};
              }
            }),
          ),
        ]),
        if (scope == 'teams')
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final t in s.teams)
              FilterChip(
                label: Text(t.name, style: const TextStyle(fontSize: 12)),
                selected: teamIds.contains(t.id),
                onSelected: (v) => setState(() {
                  final l = [...teamIds]..remove(allTeams);
                  v ? l.add(t.id) : l.remove(t.id);
                  perms[code] = {'scope': 'teams', 'team_ids': l};
                }),
              ),
          ]),
      ]),
    );
  }
}
