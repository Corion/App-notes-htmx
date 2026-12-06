package App::Notetaker::Utils 0.01;
use 5.020;
use experimental 'signatures';
use POSIX 'strftime';
use Algorithm::Diff 'diff';

use Exporter 'import';
our @EXPORT_OK = qw(
    merge_markdown
    timestamp
);

sub timestamp( $ts = time ) {
    return strftime '%Y-%m-%dT%H:%M:%SZ', gmtime($ts)
}

# The "sum" of both documents: every line of either side survives,
# and each side of a differing hunk is preceded by its version marker
sub merge_markdown( $stored, $update, $stored_version, $update_version ) {
    my @stored = split /\n/, defined $stored ? $stored : '';
    my @update = split /\n/, defined $update ? $update : '';
    my @merged;
    my $pos = 0; # lines of @stored already emitted
    for my $hunk ( diff( \@stored, \@update ) ) {
        my $start = $hunk->[0][1];
        push @merged, @stored[ $pos .. $start - 1 ] if $start > $pos;
        $pos = $start;
        my @stored_lines;
        my @update_lines;
        for my $change ( $hunk->@* ) {
            if( $change->[0] eq '-' ) {
                push @stored_lines, $change->[2];
                $pos = $change->[1] + 1;
            } else {
                push @update_lines, $change->[2];
            }
        }
        push @merged, "version $stored_version", @stored_lines if @stored_lines;
        push @merged, "version $update_version", @update_lines if @update_lines;
    }
    push @merged, @stored[ $pos .. $#stored ] if $pos <= $#stored;
    return join "\n", @merged;
}

1;
