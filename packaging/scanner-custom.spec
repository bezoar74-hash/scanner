Name: scanner-custom
Version: 50.0
Release: alt1.local3
Summary: Сканер — доработанная версия GNOME Document Scanner
License: GPL-3.0-or-later
Group: Graphics
Source0: scanner-payload.tar.gz
Requires: libgtk4 >= 4.15.2
Requires: libadwaita >= 1.8.0
Requires: libsane
Requires: xdg-utils
AutoReqProv: yes
%define _enable_debug_packages 0
%description
Сканирование документов, просмотр страниц, сохранение и отправка вложений.
Отдельная установка в /opt/scanner. Не заменяет системный simple-scan.
%prep
%setup -c -T
%{__tar} -xf %{SOURCE0}
%build
%install
mkdir -p %{buildroot}
cp -a opt usr %{buildroot}/
%files
%defattr(-,root,root)
/opt/scanner
/usr/bin/scanner
/usr/share/applications/ru.local.Scanner.desktop
/usr/share/icons/hicolor/scalable/apps/ru.local.Scanner.svg
%changelog
* Sat Dec 19 2026 Local Builder <local@localhost> 50.0-alt1.local3
- Query scanner resolutions and verify selected DPI.
* Sat Dec 19 2026 Local Builder <local@localhost> 50.0-alt1.local2
- Responsive thumbnail grid and batch controls.
* Fri Oct 30 2026 Local Builder <local@localhost> 50.0-alt1.local1
- Install customized scanner separately from simple-scan.
