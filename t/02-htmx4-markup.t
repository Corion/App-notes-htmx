#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use IPC::Open3;
use Symbol 'gensym';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';

# Everything the app touches lives in a tempdir; nothing reads or writes
# the checkout's own notes/users data.
my $base = tempdir( 'notetaker-htmx4-XXXXXX', CLEANUP => 1, TMPDIR => 1 );
path( $base, 'users' )->make_path;
path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
path( $base, 'notes' )->make_path;
path( $base, 'notes', 'hello.markdown' )->spew(<<"NOTE");
---
color: '#99c1f1'
created: 2024-12-27T16:57:37Z
labels: []
title: 'Hello World!'
updated: 2024-12-27T17:13:10Z
---

# Hello

A note for the htmx4 markup test. No links, so no preview fetching.
NOTE

my $app = curfile->dirname->sibling( 'scripts/notetaker.pl' );
my $lib = curfile->dirname->sibling( 'lib' );

sub request( $url ) {
    local $ENV{ TEST_NOTES_BASE } = "$base";
    local $ENV{ TEST_NOTES_USER } = 'demo';
    my $pid = open3( my $in, my $out, my $err = gensym(),
        $^X, "-I$lib", "$app", 'get', $url );
    my $html = do { local $/; <$out> } // '';
    my $error = do { local $/; <$err> };
    waitpid( $pid, 0 );
    die "Error fetching $url: $error"
        if $error =~ /Can't locate|died|No such/i;
    return $html;
}

my @pages = (
    [ '/'    => 'index' ],
    [ '/login' => 'login' ],
    [ '/note/hello.markdown' => 'note' ],
);

subtest 'pages reference the htmx 4 bundle, no v2 assets' => sub {
    for my $p ( @pages ) {
        my( $url, $name ) = @$p;
        my $html = request( $url );
        ok( length $html, "$name ($url): fetched a page" ) or next;
        like  $html, qr{htmax\.4\.0\.\d+\.min\.js}, "$name: references the htmx 4 bundle";
        unlike $html, qr{htmx\.2\.0\.7\.min\.js}, "$name: no htmx 2 bundle";
        unlike $html, qr{ws\.2\.0\.1\.js|debug\.2\.0\.1\.js|loading-states\.2\.0\.1\.js|morphdom-esm}, "$name: no htmx 2 extension scripts";
        unlike $html, qr{<meta\s+htmx\.config}, "$name: no v2 attribute-style htmx config meta";
    }
    done_testing;
};

subtest 'body uses a v4-valid swap style' => sub {
    # v4 throws "Unknown swap style" for anything it does not know, and an
    # invalid inherited hx-swap on <body> breaks every swap on the page
    for my $p ( @pages ) {
        my( $url, $name ) = @$p;
        my $html = request( $url );
        like   $html, qr{<body[^>]*\bhx-swap="innerMorph"}, "$name: body swaps with innerMorph";
        unlike $html, qr{\bhx-swap="morphdom"}, "$name: no invalid morphdom swap style";
        unlike $html, qr{hx-ext="morphdom-swap"}, "$name: no dead morphdom-swap extension";
        unlike $html, qr{hx-disinherit}, "$name: no v2-only hx-disinherit";
    }
    done_testing;
};

subtest 'no v2-only event names in rendered pages' => sub {
    for my $p ( @pages ) {
        my( $url, $name ) = @$p;
        my $html = request( $url );
        unlike $html, qr{htmx:syntax:error}, "$name: no htmx:syntax:error listener";
        unlike $html, qr{htmx:afterSettle}, "$name: no camelCase htmx:afterSettle";
        unlike $html, qr{htmx:xhr:progress}, "$name: no htmx:xhr:progress listener";
    }
    done_testing;
};

subtest 'index: new-note upload form issues its own request' => sub {
    # v4 only honors hx-trigger on elements that carry a request attribute;
    # the boosted-form change-submit trick of htmx 2 no longer fires
    my $html = request( '/' );
    like $html, qr{id="form-new-note"[^>]*\bhx-post="}, "form-new-note posts via htmx";
    done_testing;
};

subtest 'note page: partials migrated' => sub {
    my $html = request( '/note/hello.markdown' );
    like $html, qr{id="form-edit-color"[^>]*\bhx-post="}, "edit-color form posts via htmx";
    like $html, qr{action="[^"]*/upload-image/[^"]*"[^>]*\bhx-post="}, "attach-image form posts via htmx";
    unlike $html, qr{id=['"]progress['"]}, "audio upload progress element gone (no xhr:progress in v4)";
    done_testing;
};

subtest 'edit-title partial posts via htmx' => sub {
    my $html = request( '/htmx-edit-title/hello' );
    like $html, qr{<form[^>]*\bhx-post="}, "edit-text form posts via htmx";
    done_testing;
};

subtest 'static assets migrated' => sub {
    my $sw = path( $lib->sibling( 'scripts/public/sw.js' ) )->slurp;
    like $sw, qr{htmax\.4\.0\.\d+\.min\.js}, "sw.js precaches the htmx 4 bundle";
    unlike $sw, qr{htmx\.2\.0\.7\.min\.js|ws\.2\.0\.1\.js|debug\.2\.0\.1\.js|loading-states\.2\.0\.1\.js|morphdom-esm}, "sw.js precaches no v2 assets";
    my $js = path( $lib->sibling( 'scripts/public/app-notekeeper.js' ) )->slurp;
    unlike $js, qr{htmx\.(addClass|removeClass|toggleClass)\b}, "app-notekeeper.js uses no removed htmx helper API";
    unlike $js, qr{htmx:afterSettle}, "app-notekeeper.js listens to htmx:after:settle, not the v2 camelCase name";
    like $js, qr{htmx:after:settle}, "app-notekeeper.js listens to the v4 settle event";
    like $js, qr{^htmx\.on\(\s*["']htmx:after:settle["']\s*,\s*scrollToFragment\s*\)}m,
        "scrollToFragment is registered once at top level";
    unlike $js, qr{^ +htmx\.on\(\s*["']htmx:after:settle["']\s*,\s*scrollToFragment}m,
        "scrollToFragment is not re-registered on every settle";
    done_testing;
};

done_testing;
