#!/usr/bin/env perl
# mkcjkwide.pl: rejects anything it does not fully understand.
use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use FindBin;

my $script = "$FindBin::Bin/../mkcjkwide.pl";
my $orig = slurp('/usr/share/locale/C.UTF-8/LC_CTYPE');
my $dir = tempdir(CLEANUP => 1);

sub slurp {
	my ($file) = @_;
	open my $fh, '<:raw', $file or die "$file: $!";
	local $/;
	return scalar <$fh>;
}

sub spew {
	my ($file, $data) = @_;
	open my $fh, '>:raw', $file or die "$file: $!";
	print $fh $data;
	close $fh or die "$file: $!";
}

# Returns (exit status, stderr).
sub convert {
	my ($in, $out) = @_;
	my $rc = system("$^X '$script' '$in' '$out' 2>'$dir/err'");
	return ($rc, slurp("$dir/err"));
}

sub rejects {
	my ($name, $data) = @_;
	subtest $name => sub {
		spew("$dir/in", $data);
		unlink "$dir/out";
		spew("$dir/out", 'stale');
		my ($rc, $err) = convert("$dir/in", "$dir/out");
		isnt $rc, 0, 'fails';
		like $err, qr/^mkcjkwide: /, 'says why';
		ok !-e "$dir/out", 'leaves no output';
		is_deeply [glob "$dir/out.tmp*"], [], 'leaves no temporary file';
	};
}

# Copy of the original with bytes at $off replaced.
sub patched {
	my ($off, $bytes, $base) = @_;
	my $d = $base // $orig;
	substr($d, $off, length $bytes) = $bytes;
	return $d;
}

spew("$dir/good", $orig);
my ($rc, $err) = convert("$dir/good", "$dir/wide");
subtest 'valid input' => sub {
	is $rc, 0, 'succeeds' or diag $err;
	my $new = $rc == 0 ? slurp("$dir/wide") : '';
	isnt $new, $orig, 'output differs from input';
	SKIP: {
		skip 'no output', 2 if $rc;
		is substr($new, 1064, 2048), substr($orig, 1064, 2048),
		    'case tables are untouched';
		my ($on, $nn) = map { unpack 'l<', substr($_, 3112, 4) }
		    $orig, $new;
		is substr($new, 3128 + 12 * $nn), substr($orig, 3128 + 12 * $on),
		    'case ranges are untouched';
	}
};

rejects('bad magic', patched(0, 'RuneMag9'));
rejects('bad encoding', patched(8, "EUC-JP\0"));
rejects('truncated header', substr($orig, 0, 100));
rejects('truncated ranges', substr($orig, 0, -4));
rejects('trailing garbage', $orig . "\0" x 4);
rejects('negative count', patched(3112, pack 'l<', -1));
rejects('variable part', patched(3124, pack('l<', 4)) . "\0" x 4);
rejects('type array', patched(3136, pack 'l<', 0));
rejects('unsorted ranges',
    patched(3128, substr($orig, 3140, 12) . substr($orig, 3128, 12)));
rejects('nothing to change', -e "$dir/wide" ? slurp("$dir/wide") : '');

subtest "missing input" => sub {
	spew("$dir/gone", "stale");
	my ($rc, $err) = convert("$dir/nonexistent", "$dir/gone");
	isnt $rc, 0, "fails";
	like $err, qr{^mkcjkwide: }, "says why";
	ok !-e "$dir/gone", "leaves no output";
};

subtest 'same file' => sub {
	spew("$dir/same", $orig);
	my ($rc, $err) = convert("$dir/same", "$dir/same");
	isnt $rc, 0, 'fails';
	like $err, qr/^mkcjkwide: /, 'says why';
	ok slurp("$dir/same") eq $orig, 'input is untouched';
};

done_testing;
