import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final oldPw = TextEditingController();
  final newPw = TextEditingController();
  final newPw2 = TextEditingController();

  @override
  void dispose() {
    oldPw.dispose();
    newPw.dispose();
    newPw2.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    final s = AppScope.read(context);
    if (newPw.text.length < 6) {
      toast(context, 'รหัสผ่านใหม่ต้องยาวอย่างน้อย 6 ตัวอักษร', error: true);
      return;
    }
    if (newPw.text != newPw2.text) {
      toast(context, 'รหัสผ่านใหม่ทั้งสองช่องไม่ตรงกัน', error: true);
      return;
    }
    final ok = await runTask(context, () => s.changePassword(oldPw.text, newPw.text), done: 'เปลี่ยนรหัสผ่านแล้ว');
    if (ok) {
      oldPw.clear();
      newPw.clear();
      newPw2.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final me = s.me;
    return ListView(padding: const EdgeInsets.all(16), children: [
      SectionCard(
        title: 'บัญชีของฉัน',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Avatar(me, size: 56),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.displayName, style: Theme.of(context).textTheme.titleMedium),
                Text('ชื่อผู้ใช้: ${s.username}', style: const TextStyle(color: Brand.muted)),
                Text(me == null ? 'ยังไม่ได้ผูกกับข้อมูลพนักงาน' : '${me.nickname} · ${s.teamName(me.teamId)}',
                    style: const TextStyle(color: Brand.muted)),
                if (s.isOwner) const Text('สิทธิ์: founder (ทุกอย่าง)', style: TextStyle(color: Brand.muted)),
              ]),
            ),
          ]),
        ]),
      ),
      SectionCard(
        title: 'เปลี่ยนรหัสผ่าน',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: oldPw, obscureText: true, decoration: const InputDecoration(labelText: 'รหัสผ่านเดิม')),
          const SizedBox(height: 10),
          TextField(controller: newPw, obscureText: true, decoration: const InputDecoration(labelText: 'รหัสผ่านใหม่ (6 ตัวขึ้นไป)')),
          const SizedBox(height: 10),
          TextField(controller: newPw2, obscureText: true, decoration: const InputDecoration(labelText: 'ยืนยันรหัสผ่านใหม่')),
          const SizedBox(height: 12),
          FilledButton(onPressed: _change, child: const Text('เปลี่ยนรหัสผ่าน')),
        ]),
      ),
      OutlinedButton.icon(
        onPressed: () => s.logout(),
        icon: const Icon(Icons.logout),
        label: const Text('ออกจากระบบ'),
      ),
    ]);
  }
}
