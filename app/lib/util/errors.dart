import 'package:supabase_flutter/supabase_flutter.dart';

/// แปลงข้อผิดพลาดให้เป็นข้อความภาษาไทยที่อ่านรู้เรื่อง
String errText(Object e) {
  if (e is PostgrestException) return e.message;
  if (e is AuthException) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return 'ชื่อผู้ใช้หรือรหัสผ่านไม่ถูกต้อง';
    if (m.contains('password') && m.contains('characters')) return 'รหัสผ่านสั้นเกินไป';
    if (m.contains('rate limit')) return 'ลองหลายครั้งเกินไป กรุณารอสักครู่';
    if (m.contains('database error')) return 'บันทึกบัญชีไม่สำเร็จ (ชื่อผู้ใช้อาจซ้ำ)';
    return e.message;
  }
  if (e is StorageException) return 'อัปโหลด/เปิดไฟล์ไม่สำเร็จ: ${e.message}';
  final s = e.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}
