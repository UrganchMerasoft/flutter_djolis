# cpuapp.djolis.com — joylash bo'yicha qo'llanma

Djolis ilovasining web versiyasi. Bu **oddiy statik sayt**: HTML, JS va
rasmlardan iborat. Node.js ham, PHP ham, ma'lumotlar bazasi ham kerak emas.
Barcha ma'lumotlar mavjud API'dan keladi: `https://api.inwens.djolis.com`.
Uning CORS sozlamasi `https://cpuapp.djolis.com` uchun allaqachon ochiq.

Sizga ikkita fayl beriladi:

- `cpuapp-web.zip` — saytning o'zi;
- `cpuapp.djolis.com.conf` — nginx konfiguratsiyasi (serverdagi nginx 1.24 ga moslangan).

> **Muhim:** konfiguratsiyadagi ikkita sozlamani tushirib qoldirmang —
> **gzip** va **`Cache-Control: no-cache`**. Busiz `main.dart.js` (4 MB)
> siqilmasdan ketadi va birinchi ochilish sekinlashadi, yangi versiyalar esa
> telefonlarga kechikib yetadi. Pastdagi «Tekshirish» bo'limi ikkalasini tekshiradi.
>
> Boshqa saytlar uchun: 2026-12-01 da `menapp.djolis.com` da ikkalasi ham
> yo'q edi (`main.dart.js` 4 156 729 bayt siqilmasdan) — u yerga ham xuddi
> shu sozlamalarni qo'llash tavsiya etiladi.

## Birinchi marta joylash

1. **DNS.** `cpuapp.djolis.com` uchun A yozuvini serverning IP manziliga yo'naltiring.

2. **Fayllar.** Arxivni ochib, ichidagi fayllarni papkaga joylang:

   ```bash
   mkdir -p /var/www/cpuapp.djolis.com
   unzip cpuapp-web.zip -d /var/www/cpuapp.djolis.com
   ```

   `index.html` to'g'ridan-to'g'ri `/var/www/cpuapp.djolis.com/index.html` da turishi kerak, ichki papkada emas.

3. **SSL sertifikat.** Odatdagi usulingiz bilan oling, masalan certbot orqali. HTTPS majburiy: busiz QR orqali kirish (kamera) ishlamaydi. Sertifikat yo'li `/etc/letsencrypt/live/...` dan boshqacha bo'lsa, konfiguratsiyadagi `ssl_certificate` qatorlarini moslang.

   Sertifikat nginx konfiguratsiyasidan **oldin** olinadi: 443 bloki sertifikat fayllariga ishora qiladi va ular bo'lmasa `nginx -t` xato beradi. Masalan: `certbot certonly --webroot -w /var/www/cpuapp.djolis.com -d cpuapp.djolis.com` (80-port boshqa sayt orqali ochiq bo'lsa), yoki 443 blokini vaqtincha izohga olib, sertifikatni olgandan keyin qaytaring.

4. **nginx.** Konfiguratsiyani joylab, tekshiring va qayta yuklang:

   ```bash
   cp cpuapp.djolis.com.conf /etc/nginx/sites-available/
   ln -s /etc/nginx/sites-available/cpuapp.djolis.com.conf /etc/nginx/sites-enabled/
   nginx -t && systemctl reload nginx
   ```

## Tekshirish

```bash
curl -sI https://cpuapp.djolis.com/ | grep -iE "^HTTP|cache-control"
curl -sI -H "Accept-Encoding: gzip" https://cpuapp.djolis.com/main.dart.js | grep -iE "^HTTP|content-encoding"
```

Kutilgan natija:

- birinchi buyruqda `HTTP/2 200` va `cache-control: no-cache`;
- ikkinchisida `HTTP/2 200` va `content-encoding: gzip`.

Brauzerda saytni ochsangiz, login ekrani chiqishi kerak.

## Yangi versiya chiqarish

Yangi `cpuapp-web.zip` kelganda eski fayllarni **to'liq** almashtiring: yangisini alohida papkaga oching, so'ng papkalarni almashtiring:

```bash
rm -rf /var/www/cpuapp.djolis.com.new   # oldingi muvaffaqiyatsiz urinishdan qolgan bo'lsa
unzip cpuapp-web.zip -d /var/www/cpuapp.djolis.com.new
mv /var/www/cpuapp.djolis.com /var/www/cpuapp.djolis.com.old && mv /var/www/cpuapp.djolis.com.new /var/www/cpuapp.djolis.com && rm -rf /var/www/cpuapp.djolis.com.old
```

Nega shunday: `rm` va `unzip` orasida `main.dart.js` vaqtincha yo'q bo'ladi va `try_files` uning o'rniga `index.html` qaytaradi, shuning uchun foydalanuvchilarda sayt buziladi; papkani almashtirish esa bir lahzada bajariladi.

nginx'ni qayta yuklash shart emas. Eski fayllar papkada qolib ketmasligi uchun ustidan yozmang, aynan almashtiring.

## Nima qilmaslik kerak

- `Cache-Control` ni uzoq muddatli keshga (`max-age=...`, `immutable`) o'zgartirmang. Flutter fayl nomlariga versiya qo'shmaydi, shuning uchun foydalanuvchilar yangi versiyani ko'rmay qoladi.
- Kamerani taqiqlaydigan `Permissions-Policy` yoki qattiq `Content-Security-Policy` qo'shmang.

## Xavfsizlik

Web versiyada sessiya yangilash tokeni brauzerning localStorage'ida saqlanadi (flutter_secure_storage web). Shuning uchun saytga uchinchi tomon skriptlarini (analitika, reklama, vidjetlar) qo'shmang. Safari brauzer tabida (uy ekraniga qo'shilgan ilovada emas) sayt ~7 kun ochilmasa, brauzer saqlangan ma'lumotlarni o'chirib yuborishi mumkin: foydalanuvchi qayta kiradi, bu normal holat.

## API uchun eslatma (shoshilinch emas)

`api.inwens.djolis.com` hozir **istalgan** saytga CORS ruxsatini beradi
(`Origin` qanday kelsa, `Access-Control-Allow-Origin` da shundayligicha
qaytadi) va bunda `Access-Control-Allow-Credentials: true`. Ilovalar cookie
emas, `Authorization` tokenini ishlatgani uchun xavf kichik, lekin ruxsatni
faqat o'zimizning domenlar bilan cheklash to'g'ri bo'ladi:

- `https://menapp.djolis.com`
- `https://moisapp.djolis.com`
- `https://stomapp.djolis.com`
- `https://cpuapp.djolis.com`
- keyingi web versiyalar domenlari (qo'shilganda)
