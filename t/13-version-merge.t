#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';
use Mojo::Util 'url_escape';
use IPC::Open3;
use Symbol 'gensym';

# The server-side part of offline mode: a note update that was made
# against an outdated version does not overwrite the stored note.
# Both documents are merged as their "sum" via Algorithm::Diff, with
# "version <stamp>" marker lines delineating the two sides.
my $base = tempdir( 'notetaker-merge-XXXX', CLEANUP => 1, TMPDIR => 1 );
path( $base, 'users' )->make_path;
path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
path( $base, 'notes' )->make_path;

my $app = curfile->dirname->sibling( 'scripts/notetaker.pl' );
my $lib = curfile->dirname->sibling( 'lib' );

my $stored_version = '2024-12-27T17:13:10Z';
my $update_version = '2024-12-26T00:00:00Z';

sub reset_note( ) {
    path( $base, 'notes', 'hello.markdown' )->spew(<<"NOTE");
---
color: '#99c1f1'
created: 2024-12-27T16:57:37Z
labels: []
title: 'Hello World!'
updated: $stored_version
version: $stored_version
---

line one
line two
line three
NOTE
}

sub post_note( %params ) {
    my $body = join '&',
        map { url_escape($_) . '=' . url_escape( $params{$_} // '' ) }
        sort keys %params;
    local $ENV{ TEST_NOTES_BASE } = "$base";
    local $ENV{ TEST_NOTES_USER } = 'demo';
    my @cmd = ( $^X, "-I$lib", "$app", 'get',
        '-M', 'POST', '-c', $body,
        '-H', 'Content-Type: application/x-www-form-urlencoded' );
    my $pid = open3( my $in, my $out, my $err = gensym(),
        @cmd, '/note/hello.markdown' );
    my $html = do { local $/; <$out> } // '';
    waitpid( $pid, 0 );
    return $html;
}

subtest 'a stale version merges both texts with version markers' => sub {
    reset_note();
    post_note(
        'body-markdown' => "line one\nLINE TWO!\nline three",
        'version'       => $update_version,
    );
    my $note = path( $base, 'notes', 'hello.markdown' )->slurp;
    like $note, qr/^version $stored_version$/m, "the stored side is delineated by the stored version";
    like $note, qr/^version $update_version$/m, "the update side is delineated by the version it was based on";
    like $note, qr/^line two$/m,  "the stored text survives";
    like $note, qr/^LINE TWO!$/m, "the update text survives";
    is scalar( () = $note =~ /^line one$/gm ), 1, "common lines appear once";
    unlike $note, qr/^version: $stored_version$/m, "the note gets a new frontmatter version";
    done_testing;
};

subtest 'a matching version applies directly' => sub {
    reset_note();
    post_note(
        'body-markdown' => "line one\nchanged\nline three",
        'version'       => $stored_version,
    );
    my $note = path( $base, 'notes', 'hello.markdown' )->slurp;
    like   $note, qr/^changed$/m, "the update is applied";
    unlike $note, qr/^line two$/m, "the old text is replaced";
    unlike $note, qr/^version \S+$/m, "no version markers on a direct apply";
    done_testing;
};

done_testing;
