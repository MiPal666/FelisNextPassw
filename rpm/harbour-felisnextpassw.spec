Name: harbour-felisnextpassw
Summary: Native Nextcloud Passwords client for Sailfish OS
Version: 1.0.1
Release: 0.1
Group: Qt/Qt
License: GPL-3.0-or-later AND ISC
URL: https://github.com/MiPal666/FelisNextPassw
Source0: %{name}-%{version}.tar.bz2
Requires: sailfishsilica-qt5
Requires: qt5-qtdeclarative-import-multimedia
Requires: sailfishsecretsdaemon
BuildRequires: pkgconfig(sailfishapp)
BuildRequires: pkgconfig(sailfishsecrets)
BuildRequires: pkgconfig(Qt5Core)
BuildRequires: pkgconfig(Qt5Gui)
BuildRequires: pkgconfig(Qt5Qml)
BuildRequires: pkgconfig(Qt5Quick)
BuildRequires: pkgconfig(Qt5DBus)
BuildRequires: pkgconfig(Qt5Network)

%description
FelisNextPassw is a native Nextcloud Passwords client for Sailfish OS.
Online password vault with record management, password generator and encrypted PIN-protected session storage.

%prep
%setup -q -n %{name}-%{version}

%build
# Build the signed source archive already verified by the developer.
mkdir -p third_party/libsodium-rpm
tar -xzf third_party/libsodium-1.0.22-stable.tar.gz -C third_party/libsodium-rpm --strip-components=1
cp third_party/libsodium-rpm/LICENSE LICENSE.libsodium
(cd third_party/libsodium-rpm && ./configure --disable-shared --enable-static --with-pic && make -j2)
%qmake5
%make_build

%install
%qmake5_install

%files
%license LICENSE
%license LICENSE.libsodium
%{_bindir}/%{name}
%{_datadir}/applications/%{name}.desktop
%{_datadir}/icons/hicolor/172x172/apps/%{name}.png
%dir %{_datadir}/%{name}
%dir %{_datadir}/%{name}/icons
%{_datadir}/%{name}/icons/%{name}.png
