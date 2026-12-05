#!perl
use 5.020;

use Test2::V0 '-no_srand';
use Mojo::File 'curfile';

# roadmap-offline-mode.md, step 1: an unreachable or timed-out request
# must tell the user instead of silently doing nothing. The browser
# listens for the v4 htmx:error event; 4xx responses keep firing
# htmx:response:error so they stay visible for debugging.
my $js = curfile->dirname->sibling( 'scripts/public/app-notekeeper.js' )->slurp;

subtest 'htmx:error shows a "working offline" toast' => sub {
    like $js, qr{htmx\.on\(\s*["']htmx:error["']\s*,}, "listens for the v4 htmx:error event";
    like $js, qr{error\?\.name\s*===\s*["']AbortError["']}, "checks for an aborted request";
    like $js, qr{reason\s*===\s*["']timeout["']}, "tells a timeout apart from a user abort";
    like $js, qr{Request timed out\. Working offline\.}, "timeout gets its own message";
    like $js, qr{Something went wrong\. Working offline\.}, "other errors get the generic message";
    like $js, qr{bootstrap\.Toast\b}, "the toast is a bootstrap Toast";
    done_testing;
};

subtest 'the v2-only sendError listener is gone' => sub {
    # the v4 bundle never fires htmx:sendError, so a listener for it is dead code
    unlike $js, qr{htmx:sendError}, "no listener for the never-fired v2 event";
    done_testing;
};

subtest 'the offline replay helper is kept for the next roadmap steps' => sub {
    # currently unused; storing and replaying offline requests will build on it
    like $js, qr{^function serializeFormdata\( f \) \{}m, "serializeFormdata is present";
    like $js, qr{return JSON\.stringify\(obj\);}, "it serializes a FormData to JSON";
    done_testing;
};

done_testing;
