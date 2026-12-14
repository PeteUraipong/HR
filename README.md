# แอป HR ร้านหรีดบุญ

แอปบริหารพนักงาน เริ่มจาก **ระบบลางาน** (ย้ายมาจากต้นแบบ Google Apps Script) เขียนด้วย **Flutter** (โค้ดชุดเดียวได้ทั้งเว็บ/Windows, Android, iOS) และใช้ **Supabase** เป็นฐานข้อมูล + ระบบล็อกอิน + เก็บไฟล์

## มีอะไรบ้างตอนนี้

| หน้า | ทำอะไร |
|---|---|
| หน้าแรก | วันลาคงเหลือ, วันนี้ใครไม่อยู่, ลาล่วงหน้า 14 วัน, เตือนข้อมูลพนักงานที่ยังไม่ครบ |
| ขอลา | ลาพักร้อน/กิจ/ป่วย, ครึ่งวัน, แนบไฟล์, ไม่นับวันหยุดประจำสัปดาห์, เตือนเมื่อเกินโควต้า, หัวหน้าลาแทน + อนุมัติทันทีได้ |
| อนุมัติ | อนุมัติ/ไม่อนุมัติพร้อมหมายเหตุ (อนุมัติใบลาตัวเองไม่ได้) |
| ภาพรวม | ตารางรายเดือนลงสี (ดำ=วันหยุด, เหลือง=พักร้อน, เขียว=กิจ, แดง=ป่วย), สรุปทั้งปี, **ส่งออก Excel** |
| พนักงาน | การ์ดพนักงานตามทีม, ฟอร์มข้อมูล, โควต้าวันลา, เอกสาร (สัญญา/consent/บัตร) |
| รายได้ & สวัสดิการ | เงินเดือน รายได้อื่น ค่าน้ำมัน สวัสดิการ — **เห็นเฉพาะ founder** (ฐานข้อมูลบล็อกคนอื่นด้วย) |
| ผู้ใช้และสิทธิ์ | อนุมัติบัญชีที่สมัคร, ผูกกับพนักงาน, บทบาท, สิทธิ์รายคน (ตัวเอง/ทีม/เลือกทีม/ทุกคน), จัดการทีมและหัวหน้าทีม |
| บัญชีของฉัน | เปลี่ยนรหัสผ่าน, ออกจากระบบ |

สิทธิ์ทั้งหมดตรวจที่ **ฐานข้อมูล** (Row Level Security + ฟังก์ชัน) ไม่ใช่แค่ซ่อนปุ่มในแอป

## โครงสร้างโฟลเดอร์

```
supabase/
  migrations/   0001–0005  สร้างตาราง ฟังก์ชัน และสิทธิ์ (รันตามลำดับ)
  seed_haribun.sql          ข้อมูลตั้งต้นของร้าน (ทีม, พนักงาน 17 คน, ประเภทการลา, บทบาท)
  tests/                    สคริปต์ทดสอบสิทธิ์และกติกาการลา (รันกับ Postgres ในเครื่อง)
app/                        โค้ดแอป Flutter
  lib/state/                ดึงข้อมูลและเรียกฟังก์ชันใน Supabase
  lib/ui/pages/             หน้าจอแต่ละหน้า
  lib/util/                 วันที่ภาษาไทย, ข้อความ error, ส่งออก Excel
```

## ตั้งค่าครั้งแรก (ทำครั้งเดียว)

### 1. Supabase
1. สมัคร https://supabase.com → **New project** (เลือก region Singapore)
2. เมนู **SQL Editor** → วางไฟล์แล้วกด Run ทีละไฟล์ **ตามลำดับ**:
   `0001_init.sql` → `0002_notifications_announcements.sql` → `0003_leave_module.sql` → `0004_storage.sql` → `0005_app_bootstrap.sql` → `seed_haribun.sql`
3. เมนู **Authentication → Sign In / Providers → Email** → **ปิด "Confirm email"** (แอปใช้ชื่อผู้ใช้แทนอีเมล)
4. เมนู **Project Settings → API** → จดค่า **Project URL** และ **anon public key** ไว้

### 2. เครื่อง Windows
ทำตาม "คู่มือติดตั้งเครื่องมือเขียนแอปบน Windows" ให้ `flutter doctor` ขึ้น ✓ ที่ Flutter และ Chrome ก่อน แล้ว:

```powershell
git clone https://github.com/PeteUraipong/HR.git
cd HR\app
flutter create . --platforms=web,android,ios --project-name leadboon_hr
Remove-Item test\widget_test.dart
flutter pub get
notepad env.json   # ใส่ {"SUPABASE_URL": "...", "SUPABASE_ANON_KEY": "sb_publishable_...", "AUTH_EMAIL": "อีเมลจริงของร้าน"}
flutter run -d chrome --dart-define-from-file=env.json
```

> `flutter create .` สร้างโฟลเดอร์ android/ ios/ web/ ให้ (ทำครั้งเดียว ไม่ทับโค้ดใน lib/) แต่จะแถมไฟล์ทดสอบตัวอย่าง test\widget_test.dart ที่ใช้กับแอปนี้ไม่ได้ จึงลบทิ้ง

### 3. เข้าใช้ครั้งแรก
หน้าแรกของแอปจะให้ **ตั้งบัญชี founder** — ชื่อผู้ใช้ `หรีดบุญ` แล้วตั้งรหัสผ่านเอง (ไม่มีรหัสผ่านฝังในโค้ด)
จากนั้นให้พนักงานกด "สมัครใช้งาน" → founder เข้าเมนู **ผู้ใช้และสิทธิ์** กดอนุมัติ + ผูกชื่อพนักงาน

## สร้างไฟล์สำหรับใช้งานจริง

| ใช้ที่ไหน | คำสั่ง |
|---|---|
| เว็บ (เปิดผ่านคอม/มือถือ) | `flutter build web --dart-define=...` แล้วนำโฟลเดอร์ `build/web` ขึ้น Netlify / Vercel / Supabase hosting |
| Android | `flutter build appbundle --dart-define=...` → อัปโหลดเข้า Google Play Console |
| iOS | ต้องใช้ Mac หรือ build บนคลาวด์ (Codemagic / GitHub Actions macOS) → App Store Connect |

## การทดสอบฐานข้อมูล (สำหรับนักพัฒนา)

```bash
psql -f supabase/tests/local_auth_stub.sql   # จำลอง auth ของ Supabase
# รัน migrations 0001,0002,0003,0005 + seed แล้ว
psql -f supabase/tests/leave_test.sql
psql -f supabase/tests/rls_test.sql
```
