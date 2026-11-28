#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';
use IPC::Open3;
use Symbol 'gensym';

my $base = tempdir( 'notetaker-secret-XXXX', CLEANUP => 1, TMPDIR => 1 );
path( $base, 'users' )->make_path;
path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
path( $base, 'notes' )->make_path;
path( $base, 'notes', 'hello.markdown' )->spew("---\ntitle: 'Hello'\n---\n\nhello\n");

my $app = curfile->dirname->sibling( 'scripts/notetaker.pl' );
my $lib = curfile->dirname->sibling( 'lib' );

sub run_app( $url ) {
    local $ENV{ TEST_NOTES_BASE } = "$base";
    local $ENV{ TEST_NOTES_USER } = 'demo';
    my $pid = open3( my $in, my $out, my $err = gensym(),
        $^X, "-I$lib", "$app", 'get', $url );
    my $html = do { local $/; <$out> } // '';
    my $error = do { local $/; <$err> } // '';
    waitpid( $pid, 0 );
    return ( $html, $error );
}

my( $html, $err ) = run_app('/');
ok( length $html, 'fetched the index' );
unlike $err, qr/secret passphrase needs to be changed/,
    'app uses a real session secret, not the Mojolicious default';

run_app('/');
my $secret_file = path( $base, 'users', '.session_secret' );
ok( -f $secret_file, 'session secret is persisted' );
ok( length( $secret_file->slurp ) >= 32, 'persisted secret has enough entropy' );

my $first = $secret_file->slurp;
run_app('/');
is $secret_file->slurp, $first, 'secret is stable across app restarts';

done_testing;
