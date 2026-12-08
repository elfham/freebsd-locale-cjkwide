# FreeBSD locales in which East Asian Ambiguous characters are two columns wide.
#
#	make			build under ${BUILDDIR}
#	make test		check the result; needs no privileges
#	make install		add the locales to /usr/share/locale
#	make deinstall		remove them
#	make install-x11	make Xlib accept the locale names
#	make deinstall-x11	undo that
#
# After an OS update: make clean all test install

PERL?=		perl
PROVE?=		prove
CC?=		cc

# Where to read the original locales.
LOCALEDIR?=	/usr/share/locale
BUILDDIR?=	build

LANGS=		ja_JP ko_KR zh_CN zh_TW zh_HK
CATEGORIES=	LC_COLLATE LC_MESSAGES LC_MONETARY LC_NUMERIC LC_TIME

SRC=		${LOCALEDIR}/C.UTF-8/LC_CTYPE
OUT=		${BUILDDIR}/locale
BASE=		C.UTF-8@cjkwide
CTYPE=		${OUT}/${BASE}/LC_CTYPE
TESTROOT=	${BUILDDIR}/testroot

DESTDIR?=
DEST=		${DESTDIR}/usr/share/locale
X11ALIAS?=	${DESTDIR}/usr/local/lib/X11/locale/locale.alias
UID!=		id -u
.if ${UID} == 0
OWNER=		-o root -g wheel
.endif

.OBJDIR: ${.CURDIR}
.MAIN: all
# "make clean all" must also work with -j.
.NOTPARALLEL:
.PHONY: all check-src links test testroot clean \
	check-dest install deinstall install-x11 deinstall-x11

all: ${CTYPE} links

check-src:
.for l in ${LANGS}
.for c in ${CATEGORIES}
	@test -f '${LOCALEDIR}/${l}.UTF-8/${c}' || \
	    { echo '${LOCALEDIR}/${l}.UTF-8/${c}: not found' >&2; exit 1; }
.endfor
.endfor

${CTYPE}: ${SRC} mkcjkwide.pl
	@mkdir -p '${OUT}/${BASE}'
	${PERL} mkcjkwide.pl '${SRC}' '${CTYPE}'

links: check-src
.for l in ${LANGS}
	@mkdir -p '${OUT}/${l}.UTF-8@cjkwide'
	@ln -sfh '../${BASE}/LC_CTYPE' '${OUT}/${l}.UTF-8@cjkwide/LC_CTYPE'
.for c in ${CATEGORIES}
	@ln -sfh '../${l}.UTF-8/${c}' '${OUT}/${l}.UTF-8@cjkwide/${c}'
.endfor
.endfor

# The relative links only resolve next to the original locales.
testroot: all
	@rm -rf '${TESTROOT}'
	@cp -RP '${OUT}' '${TESTROOT}'
	@ln -s '${LOCALEDIR}/C.UTF-8' '${TESTROOT}/'
.for l in ${LANGS}
	@ln -s '${LOCALEDIR}/${l}.UTF-8' '${TESTROOT}/'
.endfor

${BUILDDIR}/ctypedump: t/ctypedump.c
	@mkdir -p '${BUILDDIR}'
	${CC} -Wall -Wextra -O2 -o ${.TARGET} t/ctypedump.c

test: testroot ${BUILDDIR}/ctypedump
	${PROVE} t/

# Writing through a symlink would damage the locale it points to.
check-dest:
.for d in ${BASE} ${LANGS:S,$,.UTF-8@cjkwide,}
	@test ! -L "${DEST}/${d}" || \
	    { echo "${DEST}/${d}: is a symlink" >&2; exit 1; }
.endfor

install: check-dest all
	install -d -m 755 ${OWNER} "${DEST}/${BASE}"
	install -S -m 444 ${OWNER} "${CTYPE}" "${DEST}/${BASE}/LC_CTYPE"
.for l in ${LANGS}
	install -d -m 755 ${OWNER} "${DEST}/${l}.UTF-8@cjkwide"
	ln -sfh "../${BASE}/LC_CTYPE" "${DEST}/${l}.UTF-8@cjkwide/LC_CTYPE"
.for c in ${CATEGORIES}
	ln -sfh "../${l}.UTF-8/${c}" "${DEST}/${l}.UTF-8@cjkwide/${c}"
.endfor
.endfor

# Remove only what install adds; keep directories that hold anything else.
deinstall: check-dest
.for l in ${LANGS}
.for c in LC_CTYPE ${CATEGORIES}
	rm -f "${DEST}/${l}.UTF-8@cjkwide/${c}"
.endfor
	@rmdir "${DEST}/${l}.UTF-8@cjkwide" 2>/dev/null || true
.endfor
	rm -f "${DEST}/${BASE}/LC_CTYPE"
	@rmdir "${DEST}/${BASE}" 2>/dev/null || true

# locale.alias belongs to the libX11 package: repeat after upgrading it.
install-x11:
	sh x11alias.sh add "${X11ALIAS}" ${LANGS}

deinstall-x11:
	sh x11alias.sh remove "${X11ALIAS}" ${LANGS}

clean:
	rm -rf '${BUILDDIR}'
