#!perl
use 5.020;

use Test2::V0 '-no_srand';
use Mojo::File 'curfile';

# roadmap-offline-mode.md, step 1: an unreachable or timed-out request
# must tell the user instead of silently doing nothing. The browser
# listens for the v4 htmx:error event; 4xx responses keep firing
# htmx:response:error so they stay visible for debugging.
my $js = curfile->dirname->sibling( 'scripts/public/app-notekeeper.js' )->slurp;
my $css = curfile->dirname->sibling( 'scripts/public/notes.css' )->slurp;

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

subtest 'failed note updates are stored for later replay' => sub {
    like $js, qr{notetaker-pending-updates}, "one localStorage key holds the pending updates";
    like $js, qr{storePendingUpdate\(\s*url,\s*ctx\.request\.body\s*\)}, "the failed request body is captured for storage";
    like $js, qr{pending\[\s*url\s*\]\s*=}, "the queue is keyed by note URL, so the latest update wins";
    like $js, qr{\bfunction replayPendingUpdates\b}, "a replay function exists";
    like $js, qr{htmx\.on\(\s*["']htmx:after:request["']\s*,}, "a successful note update triggers the replay";
    my ($update_online) = $js =~ m{function updateOnlineStatus\(\) \{(.*?)\n\}}s;
    like $update_online // '', qr{replayPendingUpdates}, "going online replays the queue";
    like $js, qr{classList\.toggle\(\s*['"]pending-sync['"]\s*,}, "the pending-sync state mirrors the queue";
    like $js, qr{htmx\.ajax\(\s*'POST',\s*url}, "the replay posts the stored values back to the note URL";
    like $css, qr{body\.pending-sync \#btn-switch-editor-md}, "the markdown switch is disabled while updates are pending";
    like $css, qr{body\.pending-sync \#btn-switch-editor-html}, "the html switch is disabled while updates are pending";
    done_testing;
};

done_testing;
