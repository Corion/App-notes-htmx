#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';
use IPC::Open3;
use Symbol 'gensym';

# Link previews are fetched from remote pages and rendered raw; they must
# pass a whitelist (div/a/img with class/href/src, http(s) or relative URLs)
# so hostile titles/descriptions/URLs cannot execute. This covers previews
# already stored in note frontmatter too.
my $base = tempdir( 'notetaker-preview-XXXX', CLEANUP => 1, TMPDIR => 1 );
path( $base, 'users' )->make_path;
path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
path( $base, 'notes' )->make_path;
path( $base, 'notes', 'evilpreviews.markdown' )->spew(<<"NOTE");
---
title: 'Previews'
labels: []
links:
- id: hostile
  preview: '<div class="link-preview"><a href="javascript:alert(1)">Evil</a><img src=x onerror=alert(2)><script>alert(3)</script></div>'
  status: done
  url: https://example.com/
- id: legit
  preview: '<div class="link-preview"><a href="https://example.com/x" class="title">Legit</a><img src="https://example.com/i.png"></div>'
  status: done
  url: https://example.com/
- id: textish
  preview: 'Plain <b>bold</b> & text'
  status: done
  url: https://example.com/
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

my $html = fetch('/note/evilpreviews.markdown');
ok( length $html, 'fetched the note page' );

subtest 'hostile previews cannot execute' => sub {
    unlike $html, qr{href="javascript:}, 'no javascript: href survives';
    unlike $html, qr{onerror=}, 'no event-handler attributes survive';
    unlike $html, qr{<script>alert}, 'script tags are escaped';
    like $html, qr{<a>Evil</a>}, 'the hostile link keeps its (safe) text';
    like $html, qr{<img src="x">}, 'the hostile image keeps only its safe src';
    done_testing;
};

subtest 'legitimate previews render unchanged' => sub {
    like $html, qr{class="link-preview"}, 'the preview container survives';
    like $html, qr{href="https://example\.com/x"}, 'a safe href survives';
    like $html, qr{src="https://example\.com/i\.png"}, 'a safe src survives';
    like $html, qr{class="title"}, 'a safe class attribute survives';
    done_testing;
};

subtest 'text and non-whitelisted markup get escaped' => sub {
    like $html, qr{Plain &lt;b&gt;bold&lt;/b&gt; &amp; text},
        'non-whitelisted tags and & are escaped as text';
    done_testing;
};

done_testing;
