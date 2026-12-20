from pathlib import Path
import shutil,tarfile
src=Path(__file__).resolve().parent.parent
stage=src/'build/pkg-stage'; top=src/'build/rpm'
import subprocess
subprocess.run(['meson','compile','-C',str(src/'build')],check=True)
subprocess.run(['meson','install','-C',str(src/'build'),'--destdir',str(stage)],check=True)
subprocess.run(['glib-compile-schemas',str(stage/'opt/scanner/share/glib-2.0/schemas')],check=True)
for d in ['BUILD','BUILDROOT','RPMS','SOURCES','SPECS','SRPMS']: (top/d).mkdir(parents=True,exist_ok=True)
(stage/'usr/bin').mkdir(parents=True,exist_ok=True)
shutil.copy2(src/'packaging/scanner',stage/'usr/bin/scanner')
app=stage/'usr/share/applications';app.mkdir(parents=True,exist_ok=True)
text=(src/'packaging/ru.local.Scanner.desktop').read_text().replace('Icon=org.gnome.SimpleScan','Icon=ru.local.Scanner')
(src/'packaging/ru.local.Scanner.desktop').write_text(text)
(app/'ru.local.Scanner.desktop').write_text(text)
icon=stage/'usr/share/icons/hicolor/scalable/apps';icon.mkdir(parents=True,exist_ok=True)
shutil.copy2(src/'data/icons/hicolor/scalable/org.gnome.SimpleScan.svg',icon/'ru.local.Scanner.svg')
doc=stage/'opt/scanner/share/doc/scanner';doc.mkdir(parents=True,exist_ok=True)
shutil.copy2(src/'COPYING',doc/'COPYING')
with tarfile.open(top/'SOURCES/scanner-payload.tar.gz','w:gz') as t:
 for item in stage.iterdir():t.add(item,arcname=item.name)
spec='''Name: scanner-custom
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
'''
(top/'SPECS/scanner-custom.spec').write_text(spec)
shutil.copy2(top/'SPECS/scanner-custom.spec',src/'packaging/scanner-custom.spec')
print(top)

import subprocess
subprocess.run(['rpmbuild','--define',f'_topdir {top}','-bb',str(top/'SPECS/scanner-custom.spec')],check=True)
