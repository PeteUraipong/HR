import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../util/errors.dart';
import 'theme.dart';
import 'widgets.dart';

enum _Mode { loading, first, login, register }

/// เข้าสู่ระบบ / สมัคร / ตั้งค่าบัญชี founder ครั้งแรก
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  _Mode mode = _Mode.loading;
  List<Map<String, dynamic>> unlinked = [];
  String? pickedEmployee;
  bool busy = false;
  final user = TextEditingController();
  final pass = TextEditingController();
  final pass2 = TextEditingController();
  final display = TextEditingController();

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final st = await AppScope.read(context).setupStatus();
      if (!mounted) return;
      if (st['has_users'] == true) {
        setState(() => mode = _Mode.login);
      } else {
        unlinked = ((st['employees'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        user.text = 'หรีดบุญ';
        display.text = 'Pete';
        final pete = unlinked.where((e) => e['nickname'] == 'พีท');
        pickedEmployee = pete.isNotEmpty ? pete.first['id'] as String : null;
        setState(() => mode = _Mode.first);
      }
    } catch (e) {
      if (mounted) setState(() => mode = _Mode.login);
    }
  }

  @override
  void dispose() {
    for (final c in [user, pass, pass2, display]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final s = AppScope.read(context);
    if (mode != _Mode.login && pass.text != pass2.text) {
      toast(context, 'รหัสผ่านทั้งสองช่องไม่ตรงกัน', error: true);
      return;
    }
    setState(() => busy = true);
    try {
      if (mode == _Mode.login) {
        await s.login(user.text, pass.text);
      } else {
        await s.register(
          username: user.text,
          password: pass.text,
          displayName: display.text,
          employeeId: mode == _Mode.first ? pickedEmployee : null,
        );
        if (mounted && mode == _Mode.register) toast(context, 'สมัครแล้ว รอผู้ดูแลเปิดสิทธิ์');
      }
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(children: [
              const Text('หรีดบุญ', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Brand.brand)),
              const Text('ระบบลางานพนักงาน', style: TextStyle(color: Brand.muted)),
              const SizedBox(height: 18),
              if (mode == _Mode.loading)
                const CircularProgressIndicator()
              else
                SectionCard(child: _form()),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _form() {
    final first = mode == _Mode.first;
    final reg = mode == _Mode.register;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        first ? 'ตั้งค่าบัญชี Founder ครั้งแรก' : (reg ? 'สมัครบัญชีพนักงาน' : 'เข้าสู่ระบบ'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (first)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('ยังไม่มีผู้ใช้ในระบบ บัญชีแรกจะเป็น Founder ซึ่งเข้าถึงได้ทุกอย่าง',
              style: TextStyle(fontSize: 13, color: Brand.muted)),
        ),
      if (reg)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('หลังสมัคร ผู้ดูแลจะเปิดสิทธิ์และผูกบัญชีกับข้อมูลพนักงานของคุณ',
              style: TextStyle(fontSize: 13, color: Brand.muted)),
        ),
      const SizedBox(height: 12),
      if (first) ...[
        DropdownButtonFormField<String>(
          initialValue: pickedEmployee,
          decoration: const InputDecoration(labelText: 'คุณคือพนักงานคนไหน'),
          items: [
            for (final e in unlinked)
              DropdownMenuItem(value: e['id'] as String, child: Text(e['nickname'] as String)),
          ],
          onChanged: (v) => setState(() => pickedEmployee = v),
        ),
        const SizedBox(height: 10),
      ],
      if (first || reg) ...[
        TextField(controller: display, decoration: const InputDecoration(labelText: 'ชื่อที่แสดง / ชื่อเล่น')),
        const SizedBox(height: 10),
      ],
      TextField(
        controller: user,
        autocorrect: false,
        decoration: const InputDecoration(labelText: 'ชื่อผู้ใช้'),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: pass,
        obscureText: true,
        decoration: InputDecoration(labelText: first || reg ? 'รหัสผ่าน (อย่างน้อย 6 ตัว)' : 'รหัสผ่าน'),
        onSubmitted: (_) => mode == _Mode.login ? _submit() : null,
      ),
      if (first || reg) ...[
        const SizedBox(height: 10),
        TextField(controller: pass2, obscureText: true, decoration: const InputDecoration(labelText: 'ยืนยันรหัสผ่าน')),
      ],
      const SizedBox(height: 16),
      FilledButton(
        onPressed: busy ? null : _submit,
        child: Text(first ? 'สร้างบัญชีและเข้าสู่ระบบ' : (reg ? 'สมัคร' : 'เข้าสู่ระบบ')),
      ),
      if (!first)
        TextButton(
          onPressed: () => setState(() => mode = reg ? _Mode.login : _Mode.register),
          child: Text(reg ? 'มีบัญชีแล้ว? เข้าสู่ระบบ' : 'ยังไม่มีบัญชี? สมัครใหม่'),
        ),
    ]);
  }
}

/// ล็อกอินแล้วแต่ยังไม่ได้เปิดสิทธิ์
class PendingPage extends StatelessWidget {
  const PendingPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final disabled = s.profileStatus == 'disabled';
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SectionCard(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(disabled ? Icons.block : Icons.hourglass_top, size: 40, color: Brand.accent),
              const SizedBox(height: 10),
              Text(
                disabled
                    ? 'บัญชีนี้ถูกปิดการใช้งาน'
                    : 'สวัสดี ${s.displayName}\nบัญชีของคุณรอผู้ดูแลเปิดสิทธิ์และผูกกับข้อมูลพนักงาน',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                OutlinedButton(onPressed: s.reload, child: const Text('ตรวจอีกครั้ง')),
                const SizedBox(width: 8),
                FilledButton(onPressed: s.logout, child: const Text('ออกจากระบบ')),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
