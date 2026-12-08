/*
 * Show what libc thinks of a locale.
 *
 *	ctypedump ctype NAME
 *		For each code point: code, width, lower, upper, classes.
 *	ctypedump load LC_ALL|LC_CTYPE NAME
 *		Set the locale and print its codeset.
 */
#include <langinfo.h>
#include <locale.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>
#include <wctype.h>

static const char *classes[] = {
	"alnum", "alpha", "blank", "cntrl", "digit", "graph",
	"lower", "print", "punct", "space", "upper", "xdigit",
};
#define	NCLASSES	(sizeof(classes) / sizeof(classes[0]))

static int
dump(const char *name)
{
	wctype_t types[NCLASSES];
	char flags[NCLASSES + 1];
	wint_t wc;
	size_t i;

	if (setlocale(LC_CTYPE, name) == NULL)
		return (1);
	for (i = 0; i < NCLASSES; i++)
		types[i] = wctype(classes[i]);
	flags[NCLASSES] = '\0';
	for (wc = 0; wc <= 0x10ffff; wc++) {
		for (i = 0; i < NCLASSES; i++)
			flags[i] = iswctype(wc, types[i]) ? '1' : '0';
		printf("%x %d %x %x %s\n", (unsigned)wc, wcwidth(wc),
		    (unsigned)towlower(wc), (unsigned)towupper(wc), flags);
	}
	return (0);
}

int
main(int argc, char **argv)
{
	int category;

	if (argc == 3 && strcmp(argv[1], "ctype") == 0)
		return (dump(argv[2]));
	if (argc == 4 && strcmp(argv[1], "load") == 0) {
		category = strcmp(argv[2], "LC_ALL") == 0 ? LC_ALL : LC_CTYPE;
		if (setlocale(category, argv[3]) == NULL)
			return (1);
		printf("%s\n", nl_langinfo(CODESET));
		return (0);
	}
	fprintf(stderr, "usage: ctypedump ctype NAME\n"
	    "       ctypedump load LC_ALL|LC_CTYPE NAME\n");
	return (2);
}
