/// `X-App-Version` header qiymati.
///
/// Server `MAJOR.MINOR.PATCH[+BUILD]` ni kutadi va yo'q `BUILD` ni `0` deb
/// hisoblaydi, shuning uchun build raqami bor bo'lsa har doim qo'shiladi
/// (build bo'sh bo'lsa faqat versiya qaytadi — server uni `0` deb o'qiydi).
String formatAppVersion(String version, String buildNumber) {
  if (buildNumber.isEmpty) return version;
  if (version.contains('+')) return version;
  return '$version+$buildNumber';
}
