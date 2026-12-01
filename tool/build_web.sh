#!/usr/bin/env bash
# Web (PWA) build — https://cpuapp.djolis.com ildiziga joylanadi.
#
# `--pwa-strategy=none`: Flutter'ning offline-first service worker'i eski
# fayllarni keshdan berib, yangi versiyani yashirib qo'yadi (tarjima,
# kod). Web versiyaga offline kerak emas, iPhone'da "Uy ekraniga qo'shish"
# esa service worker'siz ham ishlaydi. Bo'sh service worker oldin
# o'rnatilgan eski keshli worker'ni ham almashtiradi.
#
# Natija: build/cpuapp-web.zip — backendchiga shu arxiv va
# deploy/nginx/cpuapp.djolis.com.conf beriladi (qo'llanma: deploy/README.md).
set -euo pipefail
cd "$(dirname "$0")/.."
if command -v fvm >/dev/null 2>&1; then FLUTTER="fvm flutter"; else FLUTTER="flutter"; fi
$FLUTTER build web --release --pwa-strategy=none --no-wasm-dry-run "$@"

# Arxiv ichida papka yo'q: index.html to'g'ridan-to'g'ri ildizda turadi.
rm -f build/cpuapp-web.zip
(cd build/web && zip -qr -X ../cpuapp-web.zip . -x '.last_build_id')
echo "Tayyor: build/cpuapp-web.zip ($(du -h build/cpuapp-web.zip | cut -f1))"
