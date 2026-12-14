QT += core gui qml quick dbus network
CONFIG += c++11 link_pkgconfig
CONFIG -= app_bundle
PKGCONFIG += sailfishapp sailfishsecrets
INCLUDEPATH += /usr/include/Sailfish
TARGET = harbour-felisnextpassw
SOURCES += main.cpp
RESOURCES += resources.qrc

# QML is compiled into resources.qrc; install executable, launcher and icon.
target.path = /usr/bin
desktop.files = harbour-felisnextpassw.desktop
desktop.path = /usr/share/applications
icon.files = icons/172x172/harbour-felisnextpassw.png
icon.path = /usr/share/icons/hicolor/172x172/apps
# Install the high-resolution UI icon separately from compiled QML resources.
uiicon.files = icons/harbour-felisnextpassw.png
uiicon.path = /usr/share/harbour-felisnextpassw/icons
INSTALLS += target desktop icon uiicon

# Build against bundled, verified libsodium; RPM build uses its own fresh build tree.
SODIUM_DIR = $$PWD/third_party/libsodium-rpm/src/libsodium
!exists($$SODIUM_DIR/.libs/libsodium.a): SODIUM_DIR = $$PWD/third_party/libsodium-src/src/libsodium
!exists($$SODIUM_DIR/.libs/libsodium.a): error(Bundled static libsodium missing)
INCLUDEPATH += $$SODIUM_DIR/include
SOURCES += security/pincrypto.cpp
HEADERS += passwordgenerator.h security/pincrypto.h security/boundedreply.h security/networkpolicy.h writeverification.h recordurl.h customfields.h tagrelations.h
LIBS += $$SODIUM_DIR/.libs/libsodium.a -pthread
