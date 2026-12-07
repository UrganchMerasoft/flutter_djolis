"""Djolis ilovasida aksiyalar: sahnalar, izohlar va diktor matni.

`say` - diktor o'qiydigan matn, ekranda ko'rinmaydi. Talaffuz uchun yoziladi:
"Djolis" -> "Jolis", "5+1" -> "besh plyus bir", raqamlar so'z bilan.
`head` / `sub` - telefon ostidagi izoh, ekranda ko'rinadi.

`box` - ko'rsatiladigan joy, skrinshotga nisbatan ulushlarda (x0, y0, x1, y1).
Qiymatlar `shots/promo/*.png` (1206x2622) dan o'lchab olingan.
"""

VOICES = {
    "uz": "agoC45V78njTIxYzwmSb",   # Davronbek - Journalist (o'zbek, erkak)
}
MODEL = "eleven_v4"


def _s(shot, box, head, sub, say, tap=True):
    return {"shot": shot, "box": box, "tap": tap,
            "head": {"uz": head}, "sub": {"uz": sub}, "say": {"uz": say}}


PROMO = [
    {
        "kind": "intro",
        "title": {"uz": ["Aksiyalar", "Djolis ilovasida"]},
        "chip": {"uz": "Mening aksiyalarim"},
        "say": {"uz": "Jolis ilovasida aksiya bo'yicha buyurtma berishni ko'rsatamiz."},
    },
    _s("01-asosiy.png", (0.06, 0.537, 0.94, 0.647),
       "«Mening aksiyalarim»", "Asosiy sahifada, «To'lov» bo'limidan keyin",
       "Asosiy sahifada «Mening aksiyalarim» bo'limi bor. Qizil raqam sizga ochiq aksiyalar soni. "
       "Shu yerni bosing."),
    _s("02-royxat.png", (0.04, 0.358, 0.96, 0.746),
       "Aksiyani tanlang", "Har birida shart va muddat yozilgan",
       "Ro'yxatda har bir aksiyaning sharti va muddati yozilgan. "
       "Kerakli aksiyani bosing, masalan, besh plyus bir."),
    _s("03-kartochka.png", (0.04, 0.138, 0.96, 0.224),
       "Uch qadam", "Aksiya · Tovarlar · Jami",
       "Aksiya bo'yicha buyurtma uch qadamda beriladi: aksiya, tovarlar va jami.", tap=False),
    _s("03-kartochka.png", (0.04, 0.485, 0.96, 0.80),
       "Aksiya sharti", "Bir tovardan 5 dona — 1 dona bepul",
       "Birinchi qadamda aksiya sharti va muddati turadi: bir tovardan besh dona olsangiz, "
       "shu tovardan bittasi bepul.", tap=False),
    _s("04-shartlar.png", (0.04, 0.632, 0.96, 0.835),
       "Shartlar", "Qaysi tovarlar va kamida necha dona",
       "Shartlar bo'limida aksiyaga kiradigan tovarlar va eng kam miqdor ko'rsatilgan.", tap=False),
    _s("04-shartlar.png", (0.04, 0.888, 0.96, 0.95),
       "«Aksiya bo'yicha buyurtma»", "Tovarlar qadamiga o'tasiz",
       "So'ng «Aksiya bo'yicha buyurtma» tugmasini bosing."),
    _s("05-tovarlar.png", (0.04, 0.468, 0.96, 0.603),
       "Tovarni tanlang", "Faqat aksiyaga kiradigan tovarlar",
       "Ikkinchi qadamda faqat aksiyaga kiradigan tovarlar chiqadi. Kerakli tovarni tanlang."),
    _s("06-tovar-5.png", (0.51, 0.825, 0.96, 0.88),
       "Miqdorni kiriting", "Masalan, 5 dona",
       "Miqdorni kiriting, masalan, besh dona."),
    _s("06-tovar-5.png", (0.04, 0.893, 0.96, 0.947),
       "«Savatga qo'shish»", "Tovar aksiya savatiga tushadi",
       "Va «Savatga qo'shish» tugmasini bosing."),
    _s("07-keyingi.png", (0.04, 0.888, 0.96, 0.95),
       "«Keyingi»", "Raqam — savatdagi tovarlar soni",
       "Tovar savatga tushdi. Endi «Keyingi» tugmasini bosing."),
    _s("08-jami.png", (0.04, 0.43, 0.96, 0.60),
       "Sovg'a o'zi qo'shildi", "1 dona — «Bepul»",
       "Uchinchi qadamda sovg'a tovar o'zi qo'shiladi va «Bepul» deb belgilanadi.", tap=False),
    _s("08-jami.png", (0.04, 0.62, 0.96, 0.80),
       "Aksiya hisobi", "Yana 5 dona qo'shsangiz — yana 1 bepul",
       "Pastda aksiya hisobi turadi: yana besh dona qo'shsangiz, yana bittasi bepul bo'ladi.", tap=False),
    _s("08-jami.png", (0.585, 0.889, 0.96, 0.94),
       "«Buyurtma berish»", "Hammasi to'g'ri bo'lsa",
       "Hammasi to'g'ri bo'lsa, «Buyurtma berish» ni bosing."),
    _s("09-tasdiqlash.png", (0.428, 0.884, 0.937, 0.935),
       "To'lov va sanani tanlang", "So'ng «Yuborish»",
       "To'lov turini va yetkazish sanasini tanlab, «Yuborish» tugmasini bosing."),
    _s("10-qabul.png", (0.152, 0.385, 0.848, 0.647),
       "Buyurtma qabul qilindi!", "Sovg'a tovar ham buyurtmada",
       "Tayyor! Buyurtma qabul qilindi, sovg'a tovar ham unga kirdi.", tap=False),
    {
        "kind": "outro",
        "title": {"uz": ["Savollar bo'lsa —", "savdo vakilingizga", "murojaat qiling"]},
        "chip": {"uz": "Djolis"},
        "say": {"uz": "Savollar bo'lsa, savdo vakilingizga murojaat qiling."},
    },
]

VIDEOS = {"promo": PROMO}


def char_count(video="promo"):
    """ElevenLabs limitini hisoblash uchun: til -> belgilar soni."""
    return {lang: sum(len(s["say"][lang]) for s in VIDEOS[video]) for lang in VOICES}
