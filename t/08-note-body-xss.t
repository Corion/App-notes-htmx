#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';
use IPC::Open3;
use Symbol 'gensym';

# Note bodies are rendered as HTML: they must pass the wider markdown
# whitelist (including the app's own post-processing: mark, audio,
# checkbox inputs) so event handlers, iframes, forms, style attributes
# and javascript: links cannot execute - for stored and shared notes.
my $base = tempdir( 'notetaker-body-XXXX', CLEANUP => 1, TMPDIR => 1 );
path( $base, 'users' )->make_path;
path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
path( $base, 'notes' )->make_path;
path( $base, 'notes', 'body.markdown' )->spew(<<"NOTE");
---
title: 'Body test'
labels: []
links: []
---

# Hostile

<img src=x onerror=alert(1)>

<iframe src="https://evil.example/i.html"></iframe>

<div onclick="alert(2)">click me</div>

<svg onload="alert(5)"></svg>

<form action="https://evil.example"><input type="submit" value="go"></form>

<p style="position:fixed; top:0">styled</p>

[bad link](javascript:alert(4))

# Legit

Good [link](https://example.com "the title") and ![pic](attachments/img.png)

- item
- [ ] task
- [x] done

| left | mid |
|:-----|:---:|
| a | b |

> quote

`code`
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

my $note = fetch('/note/body.markdown');
ok( length $note, 'fetched the note page' );

subtest 'hostile markup cannot execute' => sub {
    unlike $note, qr{onerror=alert\(|onclick="alert|onload="alert}, 'no event-handler attributes with payloads';
    unlike $note, qr{<iframe}, 'iframes are escaped';
    unlike $note, qr{<svg onload}, 'svg is escaped';
    unlike $note, qr{action="https://evil\.example}, 'forms lose their hostile action';
    unlike $note, qr{href="javascript:}, 'markdown javascript: links lose their href';
    unlike $note, qr{style="position:fixed}, 'style attributes are dropped';
    done_testing;
};

subtest 'legitimate markdown renders unchanged' => sub {
    like $note, qr{<h1>Hostile</h1>}, 'headings survive';
    like $note, qr{<a href="https://example\.com" title="the title">}, 'links with titles survive';
    like $note, qr{src="/note/attachments/img\.png"}, 'attachment images keep their rewritten src';
    like $note, qr{type="checkbox"}, 'task-list checkboxes survive';
    like $note, qr{checked}, 'checked checkboxes survive';
    like $note, qr{align="left"}, 'table alignment survives';
    like $note, qr{<td align="left">a</td>}, "table content survives";
    like $note, qr{<blockquote>}, 'blockquotes survive';
    like $note, qr{<code>code</code>}, 'inline code survives';
    done_testing;
};

subtest 'the documents grid sanitizes too' => sub {
    my $index = fetch('/');
    unlike $index, qr{onerror=alert\(|onclick="alert|onload="alert}, 'no event-handler attributes with payloads in the grid';
    like $index, qr{<h1>Hostile</h1>}, 'the note content still renders';
    done_testing;
};

subtest "search highlighting survives sanitization" => sub {
    my $marked = fetch("/?q=Hostile");
    like $marked, qr{<mark>Hostile</mark>}, "search terms are marked in the grid";
    done_testing;
};

done_testing;
