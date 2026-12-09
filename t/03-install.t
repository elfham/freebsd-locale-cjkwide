#!/usr/bin/env perl
# install, deinstall and the X11 aliases, in a scratch DESTDIR.
use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use File::Path qw(make_path);
use File::Compare qw(compare);
use FindBin;

# Settings of an outer make must not reach the ones run here.
delete @ENV{qw(MAKEFLAGS MAKELEVEL BUILDDIR LOCALEDIR X11ALIAS)};

my $top = "$FindBin::Bin/..";
# Set by "make test"; a relative path is relative to the top directory.
my $build = $ENV{CJKWIDE_BUILD} // 'build';
$build = "$top/$build" if $build !~ m{^/};
my @langs = qw(ja_JP ko_KR zh_CN zh_TW zh_HK);
my @dirs = map { "$_.UTF-8\@cjkwide" } 'C', @langs;
my @aliases = map { ("$_.UTF-8\@cjkwide\t$_.UTF-8",
    "$_.UTF-8\@cjkwide:\t$_.UTF-8") } @langs;
my $sample = "# comment\nja\t\tja_JP.eucJP\nja_JP.UTF-8\tja_JP.UTF-8\n";

my ($dest, $loc, $alias);

sub slurp {
	my ($file) = @_;
	open my $fh, '<:raw', $file or die "$file: $!";
	local $/;
	return scalar <$fh> // '';
}

sub spew {
	my ($file, $data) = @_;
	open my $fh, '>:raw', $file or die "$file: $!";
	print $fh $data;
	close $fh or die "$file: $!";
}

# A fresh DESTDIR with an original locale and an alias file.
sub fresh {
	$dest = tempdir(CLEANUP => 1);
	$loc = "$dest/usr/share/locale";
	make_path("$loc/ja_JP.UTF-8", "$dest/usr/local/lib/X11/locale");
	spew("$loc/ja_JP.UTF-8/LC_TIME", "original\n");
	$alias = "$dest/usr/local/lib/X11/locale/locale.alias";
	spew($alias, $sample);
}

sub run_make {
	my ($target, $quiet) = @_;
	my $rc = system("make -C '$top' '$target' DESTDIR='$dest' " .
	    "BUILDDIR='$build' >'$dest/log' 2>&1");
	diag slurp("$dest/log") if $rc && !$quiet;
	return $rc;
}

sub listing {
	return join '', map { "$_ " . (readlink($_) // -s $_) . "\n" }
	    sort glob "$loc/*/*";
}

subtest 'install' => sub {
	fresh();
	is run_make('install'), 0, 'succeeds';
	ok -d "$loc/$_", $_ for @dirs;
	is compare("$loc/$dirs[0]/LC_CTYPE",
	    "$build/locale/$dirs[0]/LC_CTYPE"), 0, 'LC_CTYPE matches';
	for my $link (glob "$build/locale/*/*") {
		next unless -l $link;
		my ($name) = $link =~ m{([^/]+/[^/]+)$};
		is readlink "$loc/$name", readlink $link, $name;
	}
	is slurp($alias), $sample, 'X11 is untouched';

	my $before = listing();
	is run_make('install'), 0, 'succeeds twice';
	is listing(), $before, 'with the same result';
};

subtest 'deinstall' => sub {
	fresh();
	run_make('install');
	is run_make('deinstall'), 0, 'succeeds';
	ok !-e "$loc/$_", "$_ is gone" for @dirs;
	is slurp("$loc/ja_JP.UTF-8/LC_TIME"), "original\n",
	    'original locale remains';
	is slurp($alias), $sample, 'X11 is untouched';
	is run_make('deinstall'), 0, 'succeeds twice';
};

subtest 'check-installed' => sub {
	fresh();
	isnt run_make('check-installed', 1), 0, 'fails before install';
	like slurp("$dest/log"), qr/LC_CTYPE: not installed/, 'says why';
	run_make('install');
	is run_make('check-installed'), 0, 'succeeds after install';
	my $file = "$loc/C.UTF-8\@cjkwide/LC_CTYPE";
	chmod 0644, $file;
	spew($file, "old\n");
	isnt run_make('check-installed', 1), 0, 'fails when out of date';
	like slurp("$dest/log"), qr/LC_CTYPE: out of date/, 'says why';
};

subtest 'deinstall keeps foreign file' => sub {
	fresh();
	run_make('install');
	spew("$loc/ja_JP.UTF-8\@cjkwide/mine", "mine\n");
	is run_make('deinstall'), 0, 'succeeds';
	is_deeply [map { s{.*/}{}r } glob "$loc/ja_JP.UTF-8\@cjkwide/*"],
	    ['mine'], 'only that file is left';
};

for my $target ('install', 'deinstall') {
	subtest "$target refuses a symlinked directory" => sub {
		fresh();
		spew("$loc/ja_JP.UTF-8/LC_CTYPE", "original\n");
		symlink 'ja_JP.UTF-8', "$loc/ja_JP.UTF-8\@cjkwide" or die;
		isnt run_make($target, 1), 0, 'fails';
		like slurp("$dest/log"), qr{ja_JP\.UTF-8\@cjkwide: is a symlink},
		    'says why';
		for my $file (qw(LC_CTYPE LC_TIME)) {
			my $path = "$loc/ja_JP.UTF-8/$file";
			ok -f $path && !-l $path, "original $file remains";
		}
		ok !-e "$loc/C.UTF-8\@cjkwide", 'nothing is installed';
	};
}

subtest 'install-x11' => sub {
	fresh();
	chmod 0640, $alias;
	for my $try (1, 2) {
		is run_make('install-x11'), 0, "run $try succeeds";
		is slurp($alias), $sample . join('', map { "$_\n" } @aliases),
		    'aliases are there once';
	}
	is run_make('deinstall-x11'), 0, 'deinstall-x11 succeeds';
	is slurp($alias), $sample, 'file is restored';
	is +(stat $alias)[2] & 0777, 0640, 'mode is kept';
};

subtest 'no trailing newline' => sub {
	fresh();
	spew($alias, $sample =~ s/\n\z//r);
	is run_make('install-x11'), 0, 'succeeds';
	is slurp($alias), $sample . join('', map { "$_\n" } @aliases),
	    'last line is intact';
};

subtest 'missing locale.alias' => sub {
	fresh();
	unlink $alias or die;
	isnt run_make('install-x11', 1), 0, 'install-x11 fails';
	like slurp("$dest/log"), qr/locale\.alias: not found/, 'says why';
	ok !-e $alias, 'creates nothing';
	is run_make('deinstall-x11'), 0, 'deinstall-x11 succeeds';
	ok !-e $alias, 'creates nothing';
};

done_testing;
