#!/usr/bin/env perl
use strict;
use warnings;
use Getopt::Long qw(GetOptions);
use JSON::PP;

my ($help, $from, $to);
GetOptions('help|h' => \$help, 'from=s' => \$from, 'to=s' => \$to)
    or exit 2;
if ($help) { print "Usage: perl statement-gap-check.pl [--from YYYY-MM --to YYYY-MM] manifest.tsv\n"; exit 0 }
@ARGV == 1 or die_input('Expected exactly one manifest path (or - for stdin).');
defined($from) == defined($to) or die_input('--from and --to must be supplied together.');
my ($window_start, $window_end);
if (defined $from) {
    ($window_start, $window_end) = (month($from, '--from'), month($to, '--to'));
    $window_start <= $window_end or die_input('--from must not follow --to.');
}
my $fh;
if ($ARGV[0] eq '-') { $fh = *STDIN }
else { open($fh, '<', $ARGV[0]) or die_input("Cannot open manifest: $!") }
my $header = <$fh> // '';
$header =~ s/\r?\n\z//;
$header eq "source\tstart_month\tend_month\texport_id"
    or die_input("Expected TSV header: source, start_month, end_month, export_id.");
my (%rows, %seen, %last, %events);
while (my $line = <$fh>) {
    my $n = $.;
    $line =~ s/\r?\n\z//;
    next if $line eq '';
    my ($source, $start, $end, $export, @extra) = split /\t/, $line, -1;
    defined($export) && !@extra && $source =~ /\A[A-Za-z0-9][A-Za-z0-9_.-]{0,79}\z/
        && $export =~ /\A[A-Za-z0-9][A-Za-z0-9_.-]{0,79}\z/
        or die_input("Line $n: expected four TSV fields with opaque source/export IDs.");
    my ($a, $b) = (month($start, "line $n start_month"), month($end, "line $n end_month"));
    $a <= $b or die_input("Line $n: start_month follows end_month.");
    my $known = $seen{$source}{$export};
    if ($known) {
        $known->[0] == $a && $known->[1] == $b
            or die_input("Line $n: export_id reused for a different interval within its source.");
        push @{$events{$source}}, {type => 'duplicate_export', export_id => $export, line => $n, original_line => $known->[2]};
        next;
    }
    $seen{$source}{$export} = [$a, $b, $n];
    if (defined($last{$source}) && $a < $last{$source}[0]) {
        push @{$events{$source}}, {type => 'out_of_order', export_id => $export, line => $n,
            latest_start_seen => month_label($last{$source}[0]), reference_export_id => $last{$source}[1]};
    }
    $last{$source} = [$a, $export] if !defined($last{$source}) || $a > $last{$source}[0];
    push @{$rows{$source}}, [$a, $b, $export];
}
keys(%rows) or die_input('Manifest contains no exports.');
my @sources;
my $finding_count = 0;
for my $source (sort keys %rows) {
    my @ordered = sort { $a->[0] <=> $b->[0] || $a->[1] <=> $b->[1] || $a->[2] cmp $b->[2] } @{$rows{$source}};
    my $lo = $window_start // $ordered[0][0];
    my $hi = $window_end;
    unless (defined $hi) {
        $hi = $ordered[0][1];
        for my $r (@ordered) { $hi = $r->[1] if $r->[1] > $hi }
    }
    my %deltas = ($lo => 0, $hi+1 => 0);
    for my $r (@ordered) {
        my ($a, $b) = @$r;
        next if $b < $lo || $a > $hi;
        $a = $lo if $a < $lo;
        $b = $hi if $b > $hi;
        ++$deltas{$a}; --$deltas{$b+1};
    }
    my @points = sort {$a <=> $b} keys %deltas;
    my ($active, @segments) = (0);
    for my $i (0 .. $#points-1) {
        my ($a, $b) = ($points[$i], $points[$i+1]-1);
        $active += $deltas{$a};
        next if $active == 1;
        my $type = $active == 0 ? 'gap' : 'overlap';
        if (@segments && $segments[-1][1]+1 == $a && $segments[-1][2] == $active) {
            $segments[-1][1] = $b;
        } else { push @segments, [$a, $b, $active, $type] }
    }
    my @issues = (@{$events{$source} // []}, map {
        {type => $_->[3], start_month => month_label($_->[0]), end_month => month_label($_->[1]), coverage => $_->[2]}
    } @segments);
    $finding_count += @issues;
    push @sources, {source => $source, start_month => month_label($lo), end_month => month_label($hi),
        unique_exports => scalar(@ordered), findings => \@issues};
}
print JSON::PP->new->canonical->pretty->encode({finding_count => $finding_count, sources => \@sources});
exit($finding_count ? 1 : 0);

sub month {
    my ($s, $context) = @_;
    $s =~ /\A([0-9]{4})-(0[1-9]|1[0-2])\z/ && $1 > 0
        or die_input("$context: expected YYYY-MM with year 0001 through 9999.");
    return 12 * $1 + $2 - 1;
}
sub month_label {
    my ($v) = @_;
    return sprintf('%04d-%02d', int($v / 12), $v % 12 + 1);
}
sub die_input { print STDERR "statement-gap-check: $_[0]\n"; exit 2 }
