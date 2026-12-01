# cpuapp.djolis.com — joylash bo'yicha qo'llanma

Djolis ilovasining web versiyasi. Bu **oddiy statik sayt**: HTML, JS va
rasmlardan iborat. Node.js ham, PHP ham, ma'lumotlar bazasi ham kerak emas.
Barcha ma'lumotlar mavjud API'dan keladi: `https://api.inwens.djolis.com`.
Uning CORS sozlamasi `https://cpuapp.djolis.com` uchun allaqachon ochiq.

Sizga ikkita fayl beriladi:

- `cpuapp-web.zip` — saytning o'zi;
- `cpuapp.djolis.com.conf` — nginx konfiguratsiyasi (serverdagi nginx 1.24 ga moslangan).

> **Muhim:** konfiguratsiyadagi ikkita sozlamani tushirib qoldirmang —
> **gzip** va **`Cache-Control: no-cache`**. `menapp.djolis.com` da ular yo'q:
> u yerda `main.dart.js` (4 MB) siqilmasdan ketyapti va ilova birinchi
> ochilishda ~25 soniya yuklanyapti, yangi versiyalar esa telefonlarga
> kechikib yetadi. Pastdagi «Tekshirish» bo'limi ikkalasini tekshiradi;
> `menapp.djolis.com` ga ham xuddi shu sozlamalarni qo'llang.

## Birinchi marta joylash

1. **DNS.** `cpuapp.djolis.com` uchun A yozuvini serverning IP manziliga yo'naltiring.

2. **Fayllar.** Arxivni ochib, ichidagi fayllarni papkaga joylang:

   ```bash
   mkdir -p /var/www/cpuapp.djolis.com
   unzip cpuapp-web.zip -d /var/www/cpuapp.djolis.com
   ```

   `index.html` to'g'ridan-to'g'ri `/var/www/cpuapp.djolis.com/index.html` da turishi kerak, ichki papkada emas.

3. **SSL sertifikat.** Odatdagi usulingiz bilan oling, masalan certbot orqali. HTTPS majburiy: busiz QR orqali kirish (kamera) ishlamaydi. Sertifikat yo'li `/etc/letsencrypt/live/...` dan boshqacha bo'lsa, konfiguratsiyadagi `ssl_certificate` qatorlarini moslang.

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

Yangi `cpuapp-web.zip` kelganda eski fayllarni **to'liq** o'chirib, yangisini oching:

```bash
rm -rf /var/www/cpuapp.djolis.com/*
unzip cpuapp-web.zip -d /var/www/cpuapp.djolis.com
```

nginx'ni qayta yuklash shart emas. Eski fayllarni ustidan yozish o'rniga o'chirish kerak, aks holda eski versiyaning fayllari papkada qolib ketadi.

## Nima qilmaslik kerak

- `Cache-Control` ni uzoq muddatli keshga (`max-age=...`, `immutable`) o'zgartirmang. Flutter fayl nomlariga versiya qo'shmaydi, shuning uchun foydalanuvchilar yangi versiyani ko'rmay qoladi.
- Kamerani taqiqlaydigan `Permissions-Policy` yoki qattiq `Content-Security-Policy` qo'shmang.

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
