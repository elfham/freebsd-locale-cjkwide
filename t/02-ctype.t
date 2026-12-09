#!/usr/bin/env perl
# The built locales, as seen through libc.
use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use FindBin;

# Settings of an outer make must not reach the ones run here.
delete @ENV{qw(MAKEFLAGS MAKELEVEL BUILDDIR LOCALEDIR X11ALIAS)};

my $top = "$FindBin::Bin/..";
# Set by "make test"; a relative path is relative to the top directory.
my $build = $ENV{CJKWIDE_BUILD} // 'build';
$build = "$top/$build" if $build !~ m{^/};
my @langs = qw(ja_JP ko_KR zh_CN zh_TW zh_HK);

-x "$build/ctypedump" or BAIL_OUT('not built: run "make test"');

# Only ctypedump may see PATH_LOCALE.
sub ctypedump {
	my @cmd = ("$build/ctypedump", @_);
	local $ENV{PATH_LOCALE} = "$build/testroot";
	open my $fh, '-|', @cmd or die "@cmd: $!";
	chomp(my @lines = <$fh>);
	close $fh or fail("@_: ctypedump exited with " . ($? >> 8));
	return @lines;
}

my @old = ctypedump('ctype', 'C.UTF-8');
my @new = ctypedump('ctype', 'C.UTF-8@cjkwide');
is scalar @old, 0x110000, 'C.UTF-8 dump is complete';
is scalar @new, 0x110000, 'C.UTF-8@cjkwide dump is complete';

my (@bad_width, @bad_rest, %width);
my $widened = 0;
for my $cp (0 .. 0x10ffff) {
	my ($o_code, $o_width, @o_rest) = split ' ', $old[$cp] // '';
	my ($n_code, $n_width, @n_rest) = split ' ', $new[$cp] // '';
	last unless defined $o_width && defined $n_width;
	my $want = $o_width == 1 && chr($cp) =~ /\p{EA=A}/ ? 2 : $o_width;
	$widened++ if $want != $o_width;
	push @bad_width, $o_code if $n_width != $want;
	push @bad_rest, $o_code if "$o_code @o_rest" ne "$n_code @n_rest";
	$width{$cp} = $n_width;
}
cmp_ok $widened, '>', 0, 'some characters are widened';
is "@bad_width[0 .. ($#bad_width < 9 ? $#bad_width : 9)]", '',
    'every width follows the rule';
is "@bad_rest[0 .. ($#bad_rest < 9 ? $#bad_rest : 9)]", '',
    'classes and case mappings are unchanged';

my %want = (0x00A1 => 2, 0x03B1 => 2, 0x2460 => 2, 0x2500 => 2, 0xE000 => 2,
    0x0041 => 1, 0x3042 => 2, 0x0300 => 0);
is $width{$_}, $want{$_}, sprintf('width of U+%04X', $_)
    for sort { $a <=> $b } keys %want;

is_deeply [ctypedump('load', 'LC_CTYPE', 'C.UTF-8@cjkwide')], ['UTF-8'],
    'LC_CTYPE=C.UTF-8@cjkwide';
is_deeply [ctypedump('load', 'LC_ALL', "$_.UTF-8\@cjkwide")], ['UTF-8'],
    "LC_ALL=$_.UTF-8\@cjkwide" for @langs;
my @ja = ctypedump('ctype', 'ja_JP.UTF-8@cjkwide');
like $ja[0x3b1], qr/^3b1 2 /, 'ja_JP.UTF-8@cjkwide is wide';

for my $lang (@langs) {
	my $dir = "$build/locale/$lang.UTF-8\@cjkwide";
	is readlink "$dir/LC_CTYPE", '../C.UTF-8@cjkwide/LC_CTYPE',
	    "$lang LC_CTYPE link";
	is readlink "$dir/$_", "../$lang.UTF-8/$_", "$lang $_ link"
	    for qw(LC_COLLATE LC_MESSAGES LC_MONETARY LC_NUMERIC LC_TIME);
}

subtest 'rebuild after an update' => sub {
	my $tmp = tempdir(CLEANUP => 1);
	my $make = "make -C '$top' all BUILDDIR='$tmp/build' >'$tmp/log' 2>&1";
	my $log = sub {
		open my $fh, '<', "$tmp/log" or die;
		return join '', <$fh>;
	};
	is system($make), 0, 'first build succeeds';
	like $log->(), qr/mkcjkwide\.pl/, 'converts';
	is system($make), 0, 'second build succeeds';
	unlike $log->(), qr/mkcjkwide\.pl/, 'does not convert again';

	# As if C.UTF-8 or Perl had changed since the last build.
	open my $fh, '>', "$tmp/build/key" or die;
	print $fh "stale\n";
	close $fh or die;
	is system($make), 0, 'build after the change succeeds';
	like $log->(), qr/mkcjkwide\.pl/, 'converts again';
	open $fh, '<', "$tmp/build/key" or die;
	isnt scalar <$fh>, "stale\n", 'records the new key';
	close $fh;

	# As under cron, where perl is not in PATH.
	isnt system("$make PERL=/nonexistent/perl"), 0, 'fails without perl';
	like $log->(), qr/cannot run it to get the Unicode version/,
	    'says why';
	unlike $log->(), qr/mkcjkwide\.pl/, 'does not try to convert';

	# Root must not take over a build owned by someone else.  UID=0
	# only pretends; the directory is owned by the one running the test.
	SKIP: {
		skip 'running as root', 2 if $> == 0;
		open $fh, '>', "$tmp/build/key" or die;
		print $fh "stale\n";
		close $fh or die;
		isnt system("$make UID=0"), 0, 'root refuses to rebuild';
		like $log->(), qr/run "make" as the owner/, 'says why';
	}
};

subtest 'missing source locale' => sub {
	my $tmp = tempdir(CLEANUP => 1);
	mkdir "$tmp/src" or die;
	symlink '/usr/share/locale/C.UTF-8', "$tmp/src/C.UTF-8" or die;
	my $make = "make -C '$top' LOCALEDIR='$tmp/src' BUILDDIR='$tmp/build'";
	isnt system("$make all >'$tmp/log' 2>&1"), 0, 'make fails';
	open my $fh, '<', "$tmp/log" or die;
	like join('', <$fh>), qr/ja_JP\.UTF-8/, 'names the missing locale';
	my @links = grep { -l } glob "$tmp/build/locale/*/*";
	is_deeply \@links, [], 'creates no dangling links';
};

done_testing;
