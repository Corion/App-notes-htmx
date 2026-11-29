#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';
use IPC::Open3;
use Symbol 'gensym';

# Changing the note color must update the note: the form swaps with
# outerMorph into .single-note (the element carrying the background-color
# style), with hx-select carving the updated div out of the redirected
# full note page. outerMorph morphs the note element in place, updating its
# attributes and children while preserving matched nodes like the editor (probe-verified against the shipped bundle).
my $base = tempdir( 'notetaker-colorswap-XXXX', CLEANUP => 1, TMPDIR => 1 );
path( $base, 'users' )->make_path;
path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
path( $base, 'notes' )->make_path;
path( $base, 'notes', 'colored.markdown' )->spew(<<"NOTE");
---
title: 'Colored'
color: '#00ff00'
labels: []
links: []
---

hello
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

my $html = fetch('/note/colored.markdown');
ok( length $html, 'fetched the note page' );

subtest 'the color form swaps the note element itself' => sub {
    like $html, qr{id="form-edit-color"[^>]*\bhx-swap="outerMorph"},
        'the form swaps with outerMorph';
    like $html, qr{id="form-edit-color"[^>]*\bhx-target="\.single-note"},
        'the swap target is the note element';
    like $html, qr{id="form-edit-color"[^>]*\bhx-select="\.single-note"},
        'hx-select carves the note element out of the response';
    like $html, qr{id="form-edit-color"[^>]*\bhx-post="[^"]*/edit-color/},
        'the form posts via htmx';
    like $html, qr{id="form-edit-color"[^>]*\bhx-trigger="change"},
        'the form submits on color change';
    done_testing;
};

subtest 'the swap target carries the color style' => sub {
    like $html, qr{<div class="single-note"[^>]*style="[^"]*#00ff00},
        'the note element renders with its color style';
    done_testing;
};

done_testing;
