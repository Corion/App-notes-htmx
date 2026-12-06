#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use App::Notetaker::Utils 'merge_markdown';

my $stored_version = '2024-12-01T10:00:00Z';
my $update_version = '2024-12-02T11:00:00Z';

subtest 'identical documents stay unmarked' => sub {
    my $doc = "alpha\nbeta\ngamma";
    is merge_markdown( $doc, $doc, $stored_version, $update_version ),
        $doc, 'identical docs merge to the same text';
    unlike merge_markdown( $doc, $doc, $stored_version, $update_version ),
        qr/^version /m, 'no markers for identical docs';
    done_testing;
};

subtest 'a changed line keeps both variants with markers' => sub {
    is merge_markdown( "alpha\nbeta\ngamma", "alpha\nBETA\ngamma", $stored_version, $update_version ),
        "alpha\n"
      . "version $stored_version\nbeta\n"
      . "version $update_version\nBETA\n"
      . "gamma",
        'common lines once, both variants delineated';
    done_testing;
};

subtest 'insertions carry only the update marker' => sub {
    is merge_markdown( "alpha", "alpha\nbeta", $stored_version, $update_version ),
        "alpha\nversion $update_version\nbeta",
        'insertion at the end';
    is merge_markdown( "beta", "alpha\nbeta", $stored_version, $update_version ),
        "version $update_version\nalpha\nbeta",
        'insertion at the start';
    done_testing;
};

subtest 'deletions keep the stored text under the stored marker' => sub {
    is merge_markdown( "alpha\nbeta\ngamma", "alpha\ngamma", $stored_version, $update_version ),
        "alpha\nversion $stored_version\nbeta\ngamma",
        'the "sum of both documents" preserves deleted text';
    done_testing;
};

subtest 'multiple hunks each get their markers' => sub {
    is merge_markdown( "a\nb\nc\nd\ne", "a\nX\nc\nd\nY", $stored_version, $update_version ),
        "a\n"
      . "version $stored_version\nb\n"
      . "version $update_version\nX\n"
      . "c\nd\n"
      . "version $stored_version\ne\n"
      . "version $update_version\nY",
        'every hunk is delineated separately';
    done_testing;
};

subtest 'empty and missing documents' => sub {
    is merge_markdown( '', 'hello', $stored_version, $update_version ),
        "version $update_version\nhello",
        'empty stored document yields the update under its marker';
    is merge_markdown( 'hello', '', $stored_version, $update_version ),
        "version $stored_version\nhello",
        'empty update keeps the stored document';
    is merge_markdown( undef, 'hello', $stored_version, $update_version ),
        "version $update_version\nhello",
        'undef stored document is treated as empty';
    done_testing;
};

done_testing;
