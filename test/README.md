# Testlar

Asosiy og'irlik **sof mantiqda**: parsing, xato xaritalash, savat matematikasi,
`clientRequestId` hayot sikli, versiya taqqoslash.

Ekranlar uchun (`test/screens/`) **faqat holat testlari** yoziladi: yuklanish,
bo'sh natija, keshdagi ma'lumot ustidagi xato banneri, `404` va
`409 ESHOP_NO_ROUTE_WAREHOUSE` kabi shoxlanishlar, qayta urinish tugmasi
haqiqatan so'rov yuborishi. Bular mo'rt emas, chunki ko'rinishni emas,
xatti-harakatni tekshiradi.

Yozilmaydigan narsa: joylashuv, o'lcham, rang va piksel. Ular dizayn
o'zgarganda yiqiladi-yu, hech qanday nosozlikni ushlamaydi.

(0-bosqichda bu yerda "UI testlari yozilmaydi" deb turardi — o'shanda yangi
ekranlar hali yo'q edi. 2-bosqichda katalog va mahsulot ekranlari qo'shilgach
chegara yuqoridagicha aniqlashtirildi.)

Ishga tushirish: `flutter test`

## Vaqt zonasi

Sana testlari qurilma `TZ` ga sezgir. Dev mashinalar `+05` da bo'lgani uchun
DST xatolari u yerda ko'rinmaydi, shuning uchun to'plamni bir marta DST
zonasida ham ishga tushiring: `TZ=America/New_York flutter test`
