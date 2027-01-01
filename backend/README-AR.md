# باك-إند Kovza — كُوفزا

API كامل بـ Node.js دون أي مكتبات خارجية (built-ins فقط): حسابات، ملفات تعريف،
مكتبة، تقدّم مشاهدة مفصّل، وإضافات. التخزين JSON في `data/db.json` بكتابة ذرية.

## التشغيل المحلي
```bash
cd backend
KOVZA_JWT_SECRET=$(openssl rand -hex 32) npm start
# يعمل على http://localhost:8080
curl http://localhost:8080/health
```
لا حاجة لـ `npm install` إطلاقًا.

## النشر على سيرفر مع HTTPS (Caddy)
1. وجّه نطاقًا فرعيًا مثل `api.example.com` إلى IP السيرفر (سجل A).
2. انسخ مجلد `backend/` إلى السيرفر.
3. أنشئ ملف `.env` بجانب `docker-compose.yml`:
   ```bash
   DOMAIN=api.example.com
   KOVZA_JWT_SECRET=<ناتج openssl rand -hex 32>
   ```
4. شغّل:
   ```bash
   docker compose up -d --build
   curl https://kovza.example.com/api/health
   ```
Caddy يجلب شهادة Let's Encrypt تلقائيًا. التطبيق يستخدم بادئة `/api`
(مثل `https://kovza.example.com/api/tmdb/trending`) بينما مسارات الباك-إند
من الجذر (`/health`, `/tmdb/...`)؛ ملف `Caddyfile` المرفق يجرّد البادئة
بـ `handle_path /api/*` ويقدّم صفحة الهبوط من `../landing` على بقية المسارات.
بدون `TMDB_TOKEN` ترجع مسارات `/tmdb/*` خطأ 501.
البيانات محفوظة في volume باسم `kovza-data` فلا تضيع مع إعادة البناء.
بدون Docker: `NODE_ENV=production KOVZA_JWT_SECRET=... node server.js`
خلف أي Reverse Proxy آخر على المنفذ 8080.

## الواجهات (REST)
كل الردود JSON، والأخطاء بصيغة `{ "error": "رسالة عربية" }`.
التوكن JWT صالح ٣٠ يومًا ويُرسل: `Authorization: Bearer <token>`.

| الطلب | المسار | الوصف |
|---|---|---|
| POST | `/auth/register` | `{name,email,password}` ← `{token,user,profile}` وينشئ ملف تعريف افتراضيًا |
| POST | `/auth/login` | `{email,password}` ← `{token,user,profiles}` |
| GET | `/me` | المستخدم وملفات تعريفه |
| GET | `/profiles` | قائمة ملفات التعريف (حتى ٥) |
| POST | `/profiles` | `{name,color,isKids}` |
| PUT/PATCH | `/profiles/:id` | تعديل الاسم/اللون/أطفال |
| DELETE | `/profiles/:id` | حذف (لا يُحذف الوحيد) مع مكتبته وتقدّمه |
| GET | `/library?profileId=` | مكتبة ملف التعريف |
| PUT | `/library` | `{profileId, items:[...]}` استبدال كامل |
| GET | `/progress?profileId=` | كل سجلات التقدّم |
| PUT | `/progress` | سجل واحد أو `{profileId, progress:[...]}` |
| DELETE | `/progress?profileId=&itemId=&episodeId=` | حذف سجل |
| GET | `/addons` | معرّفات الإضافات المفعّلة |
| PUT | `/addons` | `{addons:["catalog",...]}` |
| DELETE | `/me` | حذف الحساب وكل بياناته نهائيًا (مكتبة/تقدّم/إضافات/غرف) |
| POST | `/addons/aggregate` | تجميع إضافة مع حماية SSRF وإعادة تحقق عند التحويل |
| GET | `/tmdb/trending\|movies\|series\|top\|search?q=` | كتالوج TMDB عربي (عام) |
| GET | `/tmdb/details?type=tv\|movie&id=` | تفاصيل عمل: مواسم/مدة/أنواع (عام) |
| GET | `/tmdb/season?id=&season=1` | حلقات موسم حقيقية من TMDB (عام) |
| GET | `/tmdb/imdb?type=&id=` | معرّف IMDb للعمل (عام) |
| GET | `/health` | فحص سلامة |

سجل التقدّم المفصّل:
```json
{ "itemId": "zilal", "episodeId": "s01e03", "positionSeconds": 1420,
  "durationSeconds": 2700, "percent": 52.59, "completed": false,
  "updatedAt": "2027-01-01T16:00:00.000Z" }
```
`percent` تُحسب تلقائيًا، و`completed` تصبح true عند ٩٥٪ فأكثر ما لم تُرسل صراحة.

## الاختبار
```bash
node backend/test.mjs
```
يُقلع الخادم على منفذ ومجلد بيانات مؤقتين ويختبر دورة الحساب كاملة:
تسجيل 201 مع توكن، دخول، إنشاء بروفايل POST، مزامنة مكتبة/تقدّم،
رفض SSRF، ثم حذف الحساب والتحقق أن كل بيانات المستخدم اختفت من `db.json`.

## الأمان
- كلمات السر scrypt مع salt عشوائي لكل مستخدم، ومقارنة ثابتة الزمن.
- التوكنات موقعة HMAC-SHA256 بسر `KOVZA_JWT_SECRET` (إلزامي في الإنتاج).
- حد حجم الجسم ٢٥٦KB، وحد محاولات الدخول/التسجيل ٣٠ لكل IP كل ١٥ دقيقة.
- CORS مفتوح للعملاء؛ قيّده بنطاقك إن أضفت واجهة ويب.
- مجمّع الإضافات: HTTPS عام فقط، حلّ DNS ورفض العناوين الخاصة/المحلية،
  وتتبّع تحويلات يدوي (حتى ٣) مع إعادة التحقق من كل وجهة.
- انسخ `data/db.json` احتياطيًا دوريًا؛ هذا مخزن ملف واحد مناسب للبداية،
  وعند نمو المستخدمين انقل إلى قاعدة بيانات حقيقية دون تغيير واجهة API.
