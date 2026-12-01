import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';

/// Ilovaning **o'z** ko'rinishi: devor qog'ozli fon va shisha effektli
/// kartalar.
///
/// Bu uslub migratsiyadan oldingi ekranlardan olingan (`home.dart`,
/// `detail_page.dart`, `profile_page.dart`) va o'zgartirilmagan: spec
/// bo'yicha v1 da **faqat backend almashadi**, mijoz ko'radigan ilova
/// o'shanday qolishi kerak.
///
/// Yangi ekranlar bu yerdagi qismlardan foydalanadi, o'zicha `Card`,
/// `Scaffold` foni yoki oq quti yasamaydi — aks holda har bir ekran o'z
/// uslubini yaratib yuboradi. Bir marta shunday bo'lgan: har bir ekran
/// "qo'shnisiga o'xshasin" deb yozilgani uchun birinchi ekranning umumiy
/// Material ko'rinishi hammasiga tarqalib ketgan va ilovani tanib
/// bo'lmay qolgan. Shuning uchun uslub shu yerda, bitta joyda turadi.

/// Fon devor qog'ozi + shaffof `Scaffold`.
///
/// `AppBar` ham shaffof bo'ladi, shuning uchun fon butun ekranni egallaydi,
/// status bar ostidan ham o'tadi.
class EshopScaffold extends StatelessWidget {
  const EshopScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.backgroundColor,
    this.extendBodyBehindAppBar = false,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;

  /// Devor qog'ozi o'rniga tekis rang.
  ///
  /// Eski ilovada hamma ekran ham devor qog'ozli emas edi: mahsulot
  /// sahifasi (`detail_page.dart`) oq fonli bo'lgan. Shuning uchun bu
  /// tanlov mavjud — "hamma joyda devor qog'ozi" eski holatdan chetga
  /// chiqish bo'lardi.
  final Color? backgroundColor;

  /// Tana `AppBar` ostidan ham o'tsin (eski mahsulot sahifasi shunday).
  final bool extendBodyBehindAppBar;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: backgroundColor != null
          ? BoxDecoration(color: backgroundColor)
          : const BoxDecoration(
              image: DecorationImage(
                image: AssetImage('assets/images/back_wallpaper.png'),
                fit: BoxFit.fill,
              ),
            ),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.white,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          extendBodyBehindAppBar: extendBodyBehindAppBar,
          appBar: appBar,
          body: body,
          bottomNavigationBar: bottomNavigationBar,
          floatingActionButton: floatingActionButton,
        ),
      ),
    );
  }
}

/// Shaffof `AppBar` — eski ekranlardagidek.
///
/// [centerTitle] va [titleColor] eski `detail_page.dart` uchun kerak: u
/// sarlavhani markazda va `primaryColor` rangida ko'rsatardi.
///
/// [foregroundColor] standart holda **oq**. Buning sababi devor
/// qog'ozining o'zida: rasmning yuqori qismi deyarli qora, `AppBar` esa
/// aynan o'sha yerda turadi, shuning uchun to'q rangli sarlavha o'qilmaydi.
/// Eski ilovada ham shunday qilingan — bildirishnomalar sahifasi va
/// `home.dart` ning karta/akt bo'limlari sarlavhani oq yozgan. (Eski
/// buyurtma tasdiqlash va profil ekranlari to'q rang bilan qolib ketgan,
/// ya'ni o'sha ikkitasida matn fonga singib ketardi — biz izchil
/// ko'rinadigan variantni oldik.)
///
/// Oq fonli ekranda (`EshopScaffold.backgroundColor`) buni to'q rangga
/// o'zgartirish kerak.
PreferredSizeWidget eshopAppBar(
  BuildContext context, {
  String? title,
  /// Sarlavha o'rnidagi widget — eski katalog bo'limida u yerda qidiruv
  /// maydoni turardi. [title] bilan birga berilmaydi.
  Widget? titleWidget,
  List<Widget>? actions,
  PreferredSizeWidget? bottom,
  bool automaticallyImplyLeading = true,
  bool centerTitle = false,
  Color? titleColor,
  Color foregroundColor = Colors.white,
  Widget? leading,
}) {
  return AppBar(
    backgroundColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    foregroundColor: foregroundColor,
    centerTitle: centerTitle,
    automaticallyImplyLeading: automaticallyImplyLeading,
    leading: leading,
    title: titleWidget ??
        (title == null
            ? null
            : Text(
                title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      // `titleLarge` o'zining to'q rangini olib keladi,
                      // shuning uchun uni aniq bosib o'tish kerak — aks
                      // holda [foregroundColor] faqat ikonkalarga ta'sir
                      // qilardi.
                      color: titleColor ?? foregroundColor,
                    ),
              )),
    actions: actions,
    bottom: bottom,
  );
}

/// Shisha effektli karta: blur + oq gradient + yupqa oq chegara.
///
/// O'lchamlar eski ekranlardan ko'chirilgan va o'zgartirilmagan: blur 10,
/// radius 16, gradient `0.7 -> 0.5`, chegara `0.3` qalinligi 1.5, soya
/// `0.05`.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.borderRadius = 16,
    this.tint,
    this.stretch = false,
    this.borderColor,
    this.borderWidth,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final double borderRadius;

  /// Ogohlantirish yoki xato kartasi uchun yengil rang.
  ///
  /// Eski ekranlarda shoshilinch bloklar rangli yuza bilan ajralib turardi
  /// (`red.shade50` ustida `red.shade200` chegara). Shisha kartada ham shu
  /// ma'no saqlanishi kerak: faqat ikonka va matn rangi qolsa, checkout'dagi
  /// "eskirgan qator" bloki boshqa kartalardan farq qilmay qolardi, holbuki
  /// u aynan ko'zga tashlanishi kerak.
  ///
  /// Rang **yengil** qo'shiladi — oq gradient o'rnini bosmaydi, ustiga
  /// aralashadi, shunda fon devor qog'ozi baribir ko'rinib turadi.
  final Color? tint;

  /// Karta kengligi bo'yicha cho'zilsin.
  ///
  /// `crossAxisAlignment.start` bo'lgan ustun ichida karta mazmuni
  /// bo'yicha qisqaradi; eski bloklar esa `width: double.infinity` edi.
  final bool stretch;

  /// Chegarani urg'ulash — o'qilmagan bildirishnoma eski ekranda
  /// qalinroq, `primaryColor` rangli chegara bilan ajralib turardi.
  ///
  /// [tint] ham, bu ham berilmasa, odatdagi oq chegara ishlatiladi.
  final Color? borderColor;
  final double? borderWidth;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    Widget content = Padding(padding: padding, child: child);
    if (stretch) {
      content = SizedBox(width: double.infinity, child: content);
    }
    if (onTap != null) {
      content = InkWell(borderRadius: radius, onTap: onTap, child: content);
    }

    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    tint?.withValues(alpha: 0.18) ?? Colors.transparent,
                    Colors.white.withValues(alpha: 0.7),
                  ),
                  Color.alphaBlend(
                    tint?.withValues(alpha: 0.18) ?? Colors.transparent,
                    Colors.white.withValues(alpha: 0.5),
                  ),
                ],
              ),
              borderRadius: radius,
              border: Border.all(
                color: borderColor ??
                    tint?.withValues(alpha: 0.45) ??
                    Colors.white.withValues(alpha: 0.3),
                width: borderWidth ?? 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(color: Colors.transparent, child: content),
          ),
        ),
      ),
    );
  }
}

/// Karta ichidagi sarlavha qatori: ikonka + matn + ixtiyoriy o'ng element.
///
/// [color] berilsa, ikonka ham matn ham o'sha rangda bo'ladi —
/// ogohlantirish kartalarida `GlassCard.tint` bilan birga ishlatiladi.
/// [trailing] — o'ng tomondagi belgi, masalan dashboard'dagi "ma'lumot
/// eskirgan" ikonkasi.
class GlassCardTitle extends StatelessWidget {
  const GlassCardTitle({
    super.key,
    required this.title,
    this.icon,
    this.color,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Devor qog'ozi ustidagi yuklanish indikatori.
///
/// To'g'ridan-to'g'ri fon ustida turgani uchun **oq** bo'lishi kerak —
/// eski login sahifasi shunday qilgan. Karta ichidagi spinner uchun emas.
///
/// Oq fonli ekranda ([EshopScaffold.backgroundColor]) oq spinner
/// ko'rinmaydi, shuning uchun u yerda [color] berilishi kerak — eski
/// mahsulot sahifasi `primaryColor` ishlatgan.
class EshopLoader extends StatelessWidget {
  const EshopLoader({super.key, this.size = 40, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SpinKitCircle(color: color ?? Colors.white, size: size),
    );
  }
}

/// Oq yarim-shaffof ichki yuza: qidiruv maydoni, rasm uyasi, miqdor
/// ramkasi, ikonka konteyneri.
///
/// Eski dizaynda bu element hamma joyda bor edi (oq `0.7`–`0.8`, radius
/// 12–14, oq yoki `grey.shade300` chegara). Karta emas — kartaning
/// **ichida** turadi, shuning uchun blur takrorlanmaydi.
class GlassSlot extends StatelessWidget {
  const GlassSlot({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius = 12,
    this.opacity = 0.7,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double borderRadius;
  final double opacity;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: opacity),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? Colors.white.withValues(alpha: 0.5),
        ),
      ),
      child: child,
    );
  }
}

/// Eski ilovaning matn maydoni ko'rinishi.
///
/// Qiymatlar `eshop_login_page.dart` dagi `_field` dan olingan, u esa eski
/// `login_page.dart` dan ko'chirilgan: yarim shaffof oq fon, oq ramka,
/// radius 10. Qorong'i mavzuda fon berilmaydi — oq to'ldirish qorong'i
/// mavzuda matnni o'qib bo'lmas qilib qo'yadi.
///
/// Umumiy Material ko'rinishidagi `OutlineInputBorder` dan farqi shu:
/// maydon fonga singib ketmaydi, devor qog'ozi ustida ham ajralib turadi.
InputDecoration eshopInputDecoration(
  BuildContext context, {
  String? labelText,
  String? hintText,
  Widget? prefixIcon,
  Widget? suffixIcon,
  bool isDense = true,
  EdgeInsetsGeometry contentPadding =
      const EdgeInsets.fromLTRB(20, 20, 20, 15),
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  OutlineInputBorder border(double width) => OutlineInputBorder(
        borderSide: BorderSide(width: width, color: Colors.white),
        borderRadius: BorderRadius.circular(10),
      );

  return InputDecoration(
    fillColor: dark ? null : Colors.white.withValues(alpha: 0.5),
    filled: !dark,
    isDense: isDense,
    labelText: labelText,
    hintText: hintText,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    labelStyle: TextStyle(color: Colors.grey.shade900),
    contentPadding: contentPadding,
    focusColor: Colors.white,
    border: border(2),
    focusedBorder: border(2),
    enabledBorder: border(1.5),
  );
}

/// Ekran ostidagi panel (savat jami, saqlash tugmasi).
///
/// Eski `home.dart` pastki paneli oq `0.4` edi — devor qog'ozi ostidan
/// ko'rinib tursin. `Material(elevation: 8)` bu dizaynga yot.
class EshopBottomBar extends StatelessWidget {
  const EshopBottomBar({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.liftForKeyboard = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Klaviatura ochilganda panel uning ustiga ko'tariladimi.
  ///
  /// `Scaffold` buni **o'zi qilmaydi**: `resizeToAvoidBottomInset` faqat
  /// `body` ni qisqartiradi, `bottomNavigationBar` esa ekranning eng
  /// pastida, klaviatura ostida qolib ketadi. Panel ichida matn maydoni
  /// bo'lsa (mahsulot ekranidagi miqdor) mijoz nima terayotganini
  /// ko'rmaydi.
  ///
  /// **Faqat `bottomNavigationBar` sifatida berilganda** `true` qilinadi.
  /// Panel `body` ning ichida bo'lsa uni Scaffold allaqachon ko'taradi va
  /// bu bayroq uni ikkinchi marta, klaviatura balandligicha yuqoriga
  /// surib yuborardi.
  final bool liftForKeyboard;

  @override
  Widget build(BuildContext context) {
    final inset =
        liftForKeyboard ? MediaQuery.viewInsetsOf(context).bottom : 0.0;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        color: Colors.white.withValues(alpha: 0.4),
        child: SafeArea(
          top: false,
          // Klaviatura ochiqda pastki xavfsiz zona kerak emas: u ham
          // klaviatura ostida qoladi va panel bilan klaviatura orasida
          // bo'sh chiziq qoldirardi.
          bottom: inset == 0,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}
