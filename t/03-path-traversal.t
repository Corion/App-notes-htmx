#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';
use IPC::Open3;
use Symbol 'gensym';

use App::Notetaker::Session;

my $dir = tempdir( 'notetaker-traversal-XXXX', CLEANUP => 1, TMPDIR => 1 );
my $session = App::Notetaker::Session->new( document_directory => $dir );

subtest 'clean_filename keeps legitimate paths' => sub {
    is $session->clean_filename('hello.markdown'), "$dir/hello.markdown";
    is $session->clean_filename('deleted/foo.markdown'), "$dir/deleted/foo.markdown";
    is $session->clean_filename('archived/foo.markdown'), "$dir/archived/foo.markdown";
    is $session->clean_filename('/absolute.markdown'), "$dir/absolute.markdown";
    is $session->clean_filename("back\\slash.markdown"), "$dir/back/slash.markdown";
    done_testing;
};

subtest 'clean_filename cannot escape the notes directory' => sub {
    my @attacks = (
        '../../etc/passwd',
        '../../../etc/passwd',
        'deleted/../../evil.markdown',
        'a/../..',
        '....//..',
        './hello.markdown',
        "..\\..\\evil.markdown",
        'nested/../../..//deep.markdown',
    );
    for my $attack (@attacks) {
        my $res = $session->clean_filename($attack);
        my @segments = grep { length } split m{/}, $res;
        ok( !(grep { $_ eq '..' } @segments), "'$attack': no .. segment survives" );
        like( $res, qr!^\Q$dir\E!, "'$attack': stays inside the notes directory" );
    }
    is $session->clean_filename('../../etc/passwd'), "$dir/etc/passwd";
    is $session->clean_filename('deleted/../../evil.markdown'), "$dir/evil.markdown";
    is $session->clean_filename('a/../..'), $dir;
    done_testing;
};

subtest 'note routes do not serve files outside the notes directory' => sub {
    my $base = tempdir( 'notetaker-escape-XXXX', CLEANUP => 1, TMPDIR => 1 );
    path( $base, 'users' )->make_path;
    path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
    path( $base, 'notes' )->make_path;
    path( $base, 'notes', 'inside.markdown' )->spew("---\ntitle: 'Inside'\n---\n\nINSIDECONTENT\n");
    path( $base, 'escape-secret.markdown' )->spew("---\ntitle: 'Outside'\n---\n\nOUTSIDESECRET\n");

    my $app = curfile->dirname->sibling( 'scripts/notetaker.pl' );
    my $lib = curfile->dirname->sibling( 'lib' );

    my $fetch = sub( $url ) {
        local $ENV{ TEST_NOTES_BASE } = "$base";
        local $ENV{ TEST_NOTES_USER } = 'demo';
        my $pid = open3( my $in, my $out, my $err = gensym(),
            $^X, "-I$lib", "$app", 'get', $url );
        my $html = do { local $/; <$out> } // '';
        my $error = do { local $/; <$err> } // '';
        waitpid( $pid, 0 );
        return $html;
    };

    unlike $fetch->('/note/../escape-secret.markdown'), qr/OUTSIDESECRET/,
        'traversal URL does not serve the file outside the notes directory';
    like $fetch->('/note/inside.markdown'), qr/INSIDECONTENT/,
        'a note inside the notes directory still renders';
    done_testing;
};

subtest 'sharing cannot symlink to files outside the notes directory' => sub {
    my $base = tempdir( 'notetaker-share-XXXX', CLEANUP => 1, TMPDIR => 1 );
    path( $base, 'users' )->make_path;
    path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
    path( $base, 'users', 'victim.yaml' )->spew(<<"YAML");
---
pass: v
user: victim
notes: $base/victim-notes
username: Victim
YAML
    path( $base, 'notes' )->make_path;
    path( $base, 'victim-notes' )->make_path;
    path( $base, 'notes', 'inside.markdown' )->spew("---\ntitle: 'Inside'\n---\n\nINSIDECONTENT\n");
    path( $base, 'outside-target.markdown' )->spew("---\ntitle: 'Outside'\n---\n\nOUTSIDESECRET\n");

    my $app = curfile->dirname->sibling( 'scripts/notetaker.pl' );
    my $lib = curfile->dirname->sibling( 'lib' );

    my $post = sub( $url, $body ) {
        local $ENV{ TEST_NOTES_BASE } = "$base";
        local $ENV{ TEST_NOTES_USER } = 'demo';
        my $pid = open3( my $in, my $out, my $err = gensym(),
            $^X, "-I$lib", "$app", 'get', '-M', 'POST',
            '-c', $body, '-H', 'Content-Type: application/x-www-form-urlencoded', $url );
        my $html = do { local $/; <$out> } // '';
        my $error = do { local $/; <$err> } // '';
        waitpid( $pid, 0 );
        return $html;
    };

    $post->( '/htmx-update-share/../outside-target.markdown', 'share=victim' );
    ok( !(grep { -l } glob "$base/victim-notes/*"),
        'no symlink is created for a traversal target' );

    $post->( '/htmx-update-share/inside.markdown', 'share=victim' );
    ok( -l "$base/victim-notes/inside.markdown",
        'a normal share still creates the symlink' );
    unlike( readlink( "$base/victim-notes/inside.markdown" ), qr/\.\./,
        'the shared symlink stays inside the notes directory' );
    done_testing;
};

done_testing;
