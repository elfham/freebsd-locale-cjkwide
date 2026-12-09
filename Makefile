# FreeBSD locales in which East Asian Ambiguous characters are two columns wide.
#
#	make			build under ${BUILDDIR}
#	make test		check the result; needs no privileges
#	make install		add the locales to /usr/share/locale
#	make deinstall		remove them
#	make check-installed	fail if the installed locales are out of date
#	make install-x11	make Xlib accept the locale names
#	make deinstall-x11	undo that
#
# After an OS or Perl update: make test install

PERL?=		perl
PROVE?=		prove
CC?=		cc
SHA256?=	/sbin/sha256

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
.PHONY: all check-key check-src links test testroot clean \
	check-dest install deinstall check-installed install-x11 deinstall-x11

all: check-key ${CTYPE} links

# The output depends on the contents of ${SRC} and on the Unicode data of
# Perl, and an update keeps neither in step with the file times.  Rebuild
# whenever this key differs from the one recorded at the last build.
KEYFILE=	${BUILDDIR}/key
SRCSUM!=	${SHA256} -q '${SRC}' 2>/dev/null || true
UCDVER!=	${PERL} -MUnicode::UCD \
		    -e 'print Unicode::UCD::UnicodeVersion()' 2>/dev/null || true
KEY=		${SRCSUM} ${UCDVER}
OLDKEY!=	cat '${KEYFILE}' 2>/dev/null || true
.if !empty(SRCSUM) && !empty(UCDVER) && "${KEY}" != "${OLDKEY}"
.PHONY: ${CTYPE}
.endif

# Without the key the rebuild could not be judged; say why instead of
# guessing.  Not a parse-time error so that clean and deinstall still work.
check-key:
	@test -n '${SRCSUM}' || \
	    { echo '${SRC}: cannot compute its SHA-256' >&2; exit 1; }
	@test -n '${UCDVER}' || \
	    { echo '${PERL}: cannot run it to get the Unicode version' \
	    '(is it in PATH?)' >&2; exit 1; }

check-src:
.for l in ${LANGS}
.for c in ${CATEGORIES}
	@test -f '${LOCALEDIR}/${l}.UTF-8/${c}' || \
	    { echo '${LOCALEDIR}/${l}.UTF-8/${c}: not found' >&2; exit 1; }
.endfor
.endfor

${CTYPE}: ${SRC} mkcjkwide.pl
.if ${UID} == 0
# A build by root would leave files its owner can no longer update.
	@test "$$(stat -f %u '${.CURDIR}')" = 0 || \
	    { echo 'build is out of date: run "make" as the owner of' \
	    '${.CURDIR} first' >&2; exit 1; }
.endif
	@mkdir -p '${OUT}/${BASE}'
	${PERL} mkcjkwide.pl '${SRC}' '${CTYPE}'
	@echo '${KEY}' > '${KEYFILE}'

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
	CJKWIDE_BUILD='${BUILDDIR}' ${PROVE} t/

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

# An OS update changes C.UTF-8 but leaves the installed copy as it was.
check-installed: check-key ${CTYPE}
	@test -f "${DEST}/${BASE}/LC_CTYPE" || \
	    { echo "${DEST}/${BASE}/LC_CTYPE: not installed" >&2; exit 1; }
	@cmp -s '${CTYPE}' "${DEST}/${BASE}/LC_CTYPE" || \
	    { echo "${DEST}/${BASE}/LC_CTYPE: out of date;" \
	    'run "make install"' >&2; exit 1; }

# locale.alias belongs to the libX11 package: repeat after upgrading it.
install-x11:
	sh x11alias.sh add "${X11ALIAS}" ${LANGS}

deinstall-x11:
	sh x11alias.sh remove "${X11ALIAS}" ${LANGS}

clean:
	rm -rf '${BUILDDIR}'
