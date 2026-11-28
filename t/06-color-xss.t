#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';
use IPC::Open3;
use Symbol 'gensym';

# The note color must be a plain #rrggbb value: it is stored in the
# frontmatter and interpolated into style attributes, so anything else
# is a stored attribute-breakout (XSS) in the note page, the documents
# grid and the sidebar color filter.
my $hostile = 'red"><img src=x onerror=alert(1)>';

my $base = tempdir( 'notetaker-color-XXXX', CLEANUP => 1, TMPDIR => 1 );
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

sub request( $method, $url, $body = undef ) {
    local $ENV{ TEST_NOTES_BASE } = "$base";
    local $ENV{ TEST_NOTES_USER } = 'demo';
    my @cmd = ( $^X, "-I$lib", "$app", 'get' );
    if( $method eq 'POST' ) {
        push @cmd, '-M', 'POST', '-c', $body // '',
                   '-H', 'Content-Type: application/x-www-form-urlencoded';
    }
    my $pid = open3( my $in, my $out, my $err = gensym(), @cmd, $url );
    my $html = do { local $/; <$out> } // '';
    my $error = do { local $/; <$err> } // '';
    waitpid( $pid, 0 );
    return $html;
}

sub reset_note( ) {
    path( $base, 'notes', 'hello.markdown' )->spew("---\ntitle: 'Hello'\nlabels: []\nlinks: []\n---\n\nhello\n");
}

subtest 'edit-color rejects a hostile color' => sub {
    reset_note();
    request( 'POST', '/edit-color/hello.markdown', "color=$hostile" );
    my $note_file = path( $base, 'notes', 'hello.markdown' )->slurp;
    unlike $note_file, qr/onerror/, 'the hostile color is not stored';
    my $html = request( 'GET', '/note/hello.markdown' );
    unlike $html, qr/onerror/, 'the note page renders no injected markup';
    like $html, qr/light-dark\( #7f7f7f/, "an invalid color falls back to the default";

    reset_note();
    request( 'POST', '/edit-color/hello.markdown', 'color=%2300ff00' );
    my $html2 = request( 'GET', '/note/hello.markdown' );
    like $html2, qr/light-dark\( #00ff00/, 'a valid color is stored and rendered';
    done_testing;
};

subtest 'a pre-stored hostile color renders as the default' => sub {
    path( $base, 'notes', 'evil.markdown' )->spew(
        "---\ntitle: 'Evil'\ncolor: '$hostile'\nlabels: []\nlinks: []\n---\n\nevil\n" );
    my $note = request( 'GET', '/note/evil.markdown' );
    unlike $note, qr/onerror/, 'the note page renders no injected markup';
    like $note, qr/light-dark\( #cccccc/, 'the note falls back to the default color';

    my $index = request( 'GET', '/?show-filter=1' );
    unlike $index, qr/onerror/, 'the documents grid and sidebar render no injected markup';
    done_testing;
};

subtest '/new rejects a hostile color' => sub {
    request( 'POST', '/new', "title=Colorprobe&color=$hostile" );
    my( $probe ) = glob "$base/notes/Colorprobe*.markdown";
    ok( $probe, 'the note was created' );
    unlike( path( $probe )->slurp, qr/onerror/, 'the hostile color is not stored' );
    done_testing;
};

done_testing;
