#!/usr/bin/env perl
#
# usage: mkcjkwide.pl INPUT OUTPUT
#
# Read a compiled FreeBSD UTF-8 LC_CTYPE file and write a copy in which the
# East Asian Ambiguous characters of width 1 have width 2.
#
# The file format is _FileRuneLocale in lib/libc/locale/runefile.h.  It is
# private to libc, so anything unexpected is an error.

use strict;
use warnings;

# From <_ctype.h>.
use constant {
	CTYPE_R   => 0x00040000,	# printable
	CTYPE_SW2 => 0x80000000,	# width 2
	CTYPE_SWM => 0xe0000000,	# width mask
	CTYPE_SWS => 30,		# width shift
};

use constant {
	MAGIC       => 'RuneMag1',
	OFF_TYPES   => 40,		# runetype[256]
	OFF_COUNTS  => 3112,		# number of ranges and variable_len
	HEADER_SIZE => 3128,
	ENTRY_SIZE  => 12,		# min, max, map
	NCACHED     => 256,
	MAX_RUNE    => 0x10ffff,
};

my ($input, $output);

sub fail {
	my ($message) = @_;
	print STDERR "mkcjkwide: $message\n";
	exit 1;
}

# Same logic as __wcwidth() in <_ctype.h>.
sub width {
	my ($type) = @_;
	my $bits = $type & CTYPE_SWM;
	return $bits >> CTYPE_SWS if $bits;
	return $type & CTYPE_R ? 1 : -1;
}

my $changed = 0;

# The new type of a character.
sub widen {
	my ($rune, $type) = @_;
	return $type unless width($type) == 1 && chr($rune) =~ /\p{EA=A}/;
	$changed++;
	return ($type & ~CTYPE_SWM) | CTYPE_SW2;
}

sub read_input {
	open my $fh, '<:raw', $input or fail("$input: $!");
	local $/;
	my $data = <$fh>;
	fail("$input: read error: $!") if !close $fh;
	return $data // '';
}

# Check the file and return its type ranges as [min, max, type].
sub parse_ranges {
	my ($data) = @_;

	fail("$input: too short") if length $data < HEADER_SIZE;
	my ($magic, $encoding) = unpack 'a8 Z32', $data;
	fail("$input: bad magic") if $magic ne MAGIC;
	fail("$input: encoding is not UTF-8") if $encoding ne 'UTF-8';

	my ($ntype, $nlower, $nupper, $varlen) =
	    unpack 'l<4', substr($data, OFF_COUNTS, 16);
	fail("$input: negative count")
	    if grep { $_ < 0 } $ntype, $nlower, $nupper, $varlen;
	fail("$input: unsupported variable part") if $varlen != 0;
	fail("$input: size does not match the header") if length $data !=
	    HEADER_SIZE + ENTRY_SIZE * ($ntype + $nlower + $nupper);

	my @ranges;
	my $prev = NCACHED - 1;
	for my $i (0 .. $ntype - 1) {
		my ($min, $max, $type) = unpack 'l<l<L<',
		    substr($data, HEADER_SIZE + ENTRY_SIZE * $i, ENTRY_SIZE);
		fail("$input: bad range")
		    if $min <= $prev || $max < $min || $max > MAX_RUNE;
		fail("$input: unsupported type array") if $type == 0;
		push @ranges, [$min, $max, $type];
		$prev = $max;
	}
	return @ranges;
}

# Apply widen() to every character, splitting and joining ranges as needed.
sub widen_ranges {
	my @new;
	for my $range (@_) {
		my ($min, $max, $type) = @$range;
		for my $rune ($min .. $max) {
			my $t = widen($rune, $type);
			if (@new && $new[-1][1] == $rune - 1 &&
			    $new[-1][2] == $t) {
				$new[-1][1] = $rune;
			} else {
				push @new, [$rune, $rune, $t];
			}
		}
	}
	return @new;
}

sub write_output {
	my ($data) = @_;
	my $tmp = "$output.tmp.$$";

	open my $fh, '>:raw', $tmp or fail("$tmp: $!");
	my $ok = print $fh $data;
	$ok = close($fh) && $ok;
	if (!$ok || !chmod(0444, $tmp) || !rename($tmp, $output)) {
		my $error = $!;
		unlink $tmp;
		fail("$output: $error");
	}
}

if (@ARGV != 2) {
	print STDERR "usage: mkcjkwide.pl INPUT OUTPUT\n";
	exit 2;
}
($input, $output) = @ARGV;

# A stale output must not survive a failure, but never remove the input.
if (-e $output) {
	my @in = stat $input;
	my @out = stat $output;
	fail('input and output are the same file')
	    if @in && $in[0] == $out[0] && $in[1] == $out[1];
	unlink $output or fail("$output: $!");
}

my $data = read_input();
my @old = parse_ranges($data);

my @types = unpack 'L<*', substr($data, OFF_TYPES, 4 * NCACHED);
@types = map { widen($_, $types[$_]) } 0 .. $#types;
my @new = widen_ranges(@old);
fail("$input: no character to change") if $changed == 0;

my $case_ranges = substr($data, HEADER_SIZE + ENTRY_SIZE * @old);
substr($data, OFF_TYPES, 4 * NCACHED) = pack 'L<*', @types;
substr($data, OFF_COUNTS, 4) = pack 'l<', scalar @new;
write_output(substr($data, 0, HEADER_SIZE) .
    pack('(l<l<L<)*', map { @$_ } @new) . $case_ranges);
