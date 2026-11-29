#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';
use IPC::Open3;
use Symbol 'gensym';

# The audio rewrite must produce a closed <audio ...></audio> element;
# an unclosed one swallows everything after it as fallback content
# (hidden by the browser).
my $base = tempdir( 'notetaker-audio-XXXX', CLEANUP => 1, TMPDIR => 1 );
path( $base, 'users' )->make_path;
path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
path( $base, 'notes' )->make_path;
path( $base, 'notes', 'audio-note.markdown' )->spew(<<"NOTE");
---
title: 'Audio'
labels: []
links: []
---

Audio: ![sound](attachments/capture.ogg "the sound") trailing words

After the audio.

More trailing text.
NOTE

my $app = curfile->dirname->sibling( 'scripts/notetaker.pl' );
my $lib = curfile->dirname->sibling( 'lib' );

sub fetch( $url ) {
    local $ENV{ TEST_NOTES_BASE } = "$base";
    local $ENV{ TEST_NOTES_USER } = 'demo';
    my $pid = open3( my $in, my $out, my $err = gensym(),
        $^X, "-I$lib", "$app", 'get', $url );
    my $html = do { local $/; <$out> } // '';
    my $error = do { local $/; <$err> } // '';
    waitpid( $pid, 0 );
    return $html;
}

my $html = fetch('/note/audio-note.markdown');
ok( length $html, 'fetched the note page' );

subtest 'the audio element is closed and empty' => sub {
    like $html, qr{<audio[^>]*src="/note/attachments/capture\.ogg"[^>]*></audio>},
        'the rewrite emits a closed audio element';
    unlike $html, qr{<audio[^>]*>[^<]*alt},
        'the original img tag leftovers are not inside the audio element';
    done_testing;
};

subtest 'content after the audio link still renders' => sub {
    like $html, qr{</audio>[^<]{0,50}trailing words},
        "words after the audio link in the same paragraph stay outside";
    like $html, qr{</audio>.{0,300}After the audio}s,
        "the following paragraph renders after the audio element";
    like $html, qr{After the audio\.\s*</p>\s*<p>More trailing text}s,
        'the trailing paragraphs are siblings, not fallback content';
    done_testing;
};

done_testing;
