QT = core network
CONFIG += console c++11
CONFIG -= app_bundle
TEMPLATE = app
TARGET = test_networkpolicy
SOURCES += test_networkpolicy.cpp
HEADERS += ../security/networkpolicy.h ../security/boundedreply.h
