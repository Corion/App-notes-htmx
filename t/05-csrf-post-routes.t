#!perl
use 5.020;
use experimental 'signatures';

use Test2::V0 '-no_srand';
use File::Temp 'tempdir';
use Mojo::File 'path', 'curfile';
use IPC::Open3;
use Symbol 'gensym';

# The mutating routes must only accept POST so they cannot be triggered by
# cross-site GET requests (images, redirects, ...). /new stays GET-able on
# purpose, /export-archive is a plain download.
my @mutating = qw(
    /assign-template
    /add-label
    /delete-label
    /htmx-delete-label
    /link-delete
);

my $base = tempdir( 'notetaker-csrf-XXXX', CLEANUP => 1, TMPDIR => 1 );
path( $base, 'users' )->make_path;
path( $base, 'users', 'demo.yaml' )->spew(<<"YAML");
---
pass: demo
user: demo
notes: $base/notes
username: Demo User
YAML
path( $base, 'notes' )->make_path;
path( $base, 'notes', 'Template.markdown' )->spew(<<"NOTE");
---
color: '#123456'
created: 2024-12-27T16:57:37Z
labels:
- Template
title: 'A template'
---
TEMPLATEBODY
NOTE
path( $base, 'notes', 'target.markdown' )->spew("---\ntitle: 'Target'\nlabels: []\n---\n\nbody\n");
reset_note();

my $app = curfile->dirname->sibling( 'scripts/notetaker.pl' );
my $lib = curfile->dirname->sibling( 'lib' );

sub reset_note( ) {
    path( $base, 'notes', 'hello.markdown' )->spew(<<"NOTE");
---
labels:
- foo
links:
- id: abc
  preview: preview-text
  status: done
  url: https://example.com/
title: 'Hello'
---
hello
NOTE
}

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

# Mojolicious renders its request-id page for unmatched routes
my $not_found = qr{<!-- Request ID:};

subtest 'mutating routes reject GET' => sub {
    for my $route ( @mutating ) {
        reset_note();
        my $url = $route =~ /assign-template/
            ? "$route/target.markdown"
            : "$route/hello.markdown";
        like request( 'GET', $url ), $not_found, "GET $route is not routed";
    }
    done_testing;
};

subtest 'label deletion works via POST' => sub {
    reset_note();
    unlike request( 'POST', '/htmx-delete-label/hello.markdown', 'delete=foo' ),
        $not_found, 'htmx-delete-label accepts POST';
    unlike path( $base, 'notes', 'hello.markdown' )->slurp, qr/foo/,
        'the label was removed from the note';

    reset_note();
    unlike request( 'POST', '/delete-label/hello.markdown', 'delete=foo' ),
        $not_found, 'delete-label accepts POST';
    unlike path( $base, 'notes', 'hello.markdown' )->slurp, qr/foo/,
        'the label was removed from the note';
    done_testing;
};

subtest 'label creation works via POST' => sub {
    reset_note();
    unlike request( 'POST', '/add-label/hello.markdown', 'new-label=bar' ),
        $not_found, 'add-label accepts POST';
    like path( $base, 'notes', 'hello.markdown' )->slurp, qr/bar/,
        'the label was added to the note';
    done_testing;
};

subtest 'template assignment works via POST' => sub {
    unlike request( 'POST', '/assign-template/target.markdown', 'template=Template.markdown' ),
        $not_found, 'assign-template accepts POST';
    like path( $base, 'notes', 'target.markdown' )->slurp, qr/123456/,
        'the template attributes were assigned to the note';
    done_testing;
};

subtest 'link deletion works via POST' => sub {
    reset_note();
    my $html = request( 'POST', '/link-delete/hello.markdown', 'id=abc' );
    unlike $html, $not_found, 'link-delete accepts POST';
    like $html, qr/link-preview/, 'it renders the updated link preview';
    done_testing;
};

subtest 'rendered pages use POST for mutations' => sub {
    reset_note();
    my $html = request( 'GET', '/note/hello.markdown' );
    like $html, qr{<form[^>]*hx-post="[^"]*htmx-delete-label},
        'the label pill deletes via a POST form';
    unlike $html, qr{hx-get="[^"]*htmx-delete-label}, 'no hx-get on the delete-label pill';
    like $html, qr{<form[^>]*method="POST"[^>]*action="[^"]*assign-template},
        'the template dropdown assigns via a POST form';
    unlike $html, qr{<a[^>]*href="[^"]*assign-template}, 'no plain link to assign-template';
    like $html, qr{<form[^>]*method="POST"[^>]*action="[^"]*link-delete},
        'the link preview deletes via a POST form';
    unlike $html, qr{hx-get="[^"]*link-delete}, 'no hx-get on the link delete';
    my $menu = request( 'GET', '/htmx-label-menu/hello.markdown?label-filter=zzz' );
    like $menu, qr{<form[^>]*method="POST"[^>]*action="[^"]*/add-label/},
        'the create-label suggestion uses a POST form';
    unlike $menu, qr{<a[^>]*href="[^"]*/add-label/}, 'no plain link to add-label';
    done_testing;
};

done_testing;
