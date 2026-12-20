#!/bin/sh
# Run in a disposable build directory with a clean copy of the sources.
set -eu
. /etc/os-release
case "$ID:$VERSION_ID" in
  redos:8*)
    # AdwShortcutsDialog and app.shortcuts appeared in libadwaita 1.8.
    sed -i "s/>= 1.8.0/>= 1.7.0/" meson.build
    sed -i '/"app.shortcuts"/d' src/app-window.vala
    sed -i '/shortcuts-dialog.ui/d' data/simple-scan.gresource.xml ;;
  ubuntu:26.04) ;;
  *) exit 2 ;;
esac
meson setup build --prefix=/opt/scanner --buildtype=release
meson compile -C build -j 4
root="$PWD/build/stage"
DESTDIR="$root" meson install -C build
glib-compile-schemas "$root/opt/scanner/share/glib-2.0/schemas"
install -Dm755 packaging/scanner "$root/usr/bin/scanner"
install -Dm644 packaging/ru.local.Scanner.desktop "$root/usr/share/applications/ru.local.Scanner.desktop"
install -Dm644 data/icons/hicolor/scalable/org.gnome.SimpleScan.svg "$root/usr/share/icons/hicolor/scalable/apps/ru.local.Scanner.svg"
install -Dm644 COPYING "$root/opt/scanner/share/doc/scanner/COPYING"
if [ "$ID" = ubuntu ]; then
  mkdir -p debian "$root/DEBIAN"
  echo 'Source: scanner-custom' >debian/control
  deps=$(dpkg-shlibdeps -O "$root/opt/scanner/bin/scanner" | sed 's/^shlibs:Depends=//')
  test -n "$deps"
  cat >"$root/DEBIAN/control" <<CONTROL
Package: scanner-custom
Version: 50.0-1ubuntu1
Architecture: amd64
Maintainer: bezoar74-hash <221276082+bezoar74-hash@users.noreply.github.com>
Depends: $deps, xdg-utils, libadwaita-1-0 (>= 1.8)
Recommends: sane-airscan, locales
Description: Сканер — просмотр и сохранение сканов в PDF
 Независимая модификация GNOME Document Scanner для Linux.
CONTROL
  dpkg-deb --root-owner-group -Zxz --build "$root" /out/
else
  top="$PWD/build/rpm"
  mkdir -p "$top/SOURCES"
  tar czf "$top/SOURCES/scanner-payload.tar.gz" -C "$root" opt usr
  sed -e 's/alt1.local3/1.red80/g' -e 's/libgtk4 >= 4.15.2/gtk4 >= 4.16/' \
      -e 's/libadwaita >= 1.8.0/libadwaita >= 1.7/' -e '/^Requires: libsane$/d' \
      -e '/^%changelog/,$d' packaging/scanner-custom.spec >build/red.spec
  rpmbuild --define "_topdir $top" --define 'debug_package %{nil}' -bb build/red.spec
  cp "$top"/RPMS/x86_64/scanner-custom-50*.rpm /out/
fi
