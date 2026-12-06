# Project rules

**How to use:** read this file at the start of future sessions on this repo.
It contains corrections from the user, their stated preferences, and
lessons learned (mine and theirs), split into per-framework, general Perl,
and workflow findings.

If the toolsmith plugin's writing-tools skill is available: don't write
helper scripts, heredocs, or multi-line python3 -c / node -e for
anything that isn't part of this project's deliverable. Follow that
skill: search the tool catalog, or call the toolsmith with what the
tool must do, its inputs and outputs, and an example invocation.
---

## Scope rules (user corrections — treat as standing orders)

- **Never treat an unavailable module as optional.** Do not design tests or
  code around a missing dependency — flag it, the user will install it.
  After asking, install the module using `cpanm`.
  Test against the real module.
- **A module that loaded earlier in the session but suddenly fails
  `Can't locate ... in @INC` means the dev container was restarted**
  (restarts wipe site_perl; the user usually reinstalls prerequisites in
  time, sometimes not). Remedy: reinstall via `cpanm` and continue —
  observed with Mojolicious::Plugin::YamlConfig three times in one session.
- The user applies many fixes themselves between my turns, then says
  "check again" or "I've fixed X". My role: review → propose → (on approval)
  implement TDD → verify → commit only when asked. Re-read files before
  acting; cached reads go stale (it happened). **Compare stated intent
  against the code, not just the claim**: In case of discrepancy
  offer both coherent resolutions and let the user pick.

## Per-framework findings

### Mojolicious (9.51) / Mojo

- **Route constraint regexes are spliced mid-pattern** (`Pattern::_compile`:
  `$part = _compile_req($c)` becomes `($constraint)` inside the route regex).
  NEVER use `^`/`$` anchors in `[placeholder => qr/.../]` — they cannot match
  mid-pattern and silently kill the route. Full-segment consumption is
  enforced separately (router rejects unconsumed path remainder), so
  unanchored `qr/[0-9a-f]{32}/` is exact. Keep the pattern in a shared
  lexical and wrap with `\A…\z` only in
  direct code checks, never in the constraint itself.
- **Placeholder types:** `:name` = `[^/.]+` (no dots), `#name` = `[^/]+`
  relaxed, `*name` = anything. A trailing extension like `.ics` must
  be a literal in the pattern (`'/ics/<:id>.ics'`), not part of a constraint.
- **Implicit format extension:** the optional `format` regex group is only
  compiled when a `format` constraint exists (`_compile_format` returns ''
  unless `$format`). Extra suffixes like `/x.ics.json` are rejected by the
  leftover-path rule anyway.
- **Lite app under tests:** `app->start` no-ops under `HARNESS_ACTIVE`
  (`Mojolicious/Commands.pm` ~line 63). A Lite script can be `require`d by a
  test with no guard — but ONLY via prove; plain `perl t/foo.t` prints the
  command usage.
- **`__DATA__` templates are invisible when requiring a Lite app into a
  test:** the test file owns package `main`, so `main::DATA` is never
  populated, and `Mojo::Loader::_all` caches the empty result per class.
  Fix (see `t/extract-error.t`, `t/import-toast.t`): write the app's
  `__DATA__` section to a real temp file, `open` it, assign
  `*main::DATA = $fh` BEFORE the `require`. A real filehandle is required
  (`_all` checks `fileno`; in-memory scalars fail).
- **`Mojo::File->slurp('UTF-8')` decodes, `->spew($chars, 'UTF-8')` encodes**
  (9.x). No manual `Encode` needed. I wrongly doubted this once — verified:
  returns flagged char string, `spew` round-trips byte-identically.
- **`Test::Mojo`:**
  - `Test::Mojo->new(app())` — needs parens on `app()`; bareword fails
    under strict subs (the sub isn't known at .t compile time).
  - `content_is` compares the **charset-decoded** text (`res->text`). For
    byte-exact file bodies assert on `$t->tx->res->body`.
  - Form uploads: `form => { images => { file => $path, 'Content-Type' =>
    'image/png' } }` — leftover hash keys become part headers
    (`UserAgent/Transactor::_parts`). Mojo does **not** sniff MIME from the
    file extension; without the header the app sees `undef` content type.
- **In-process fake servers:** `Mojo::Server::Daemon->new(app => $fake,
  listen => ['http://127.0.0.1'], silent => 1)->start`, then
  `$daemon->ports->[0]` for the ephemeral port. Give async work loop time
  with `Mojo::IOLoop->timer(0.05 => sub { Mojo::IOLoop->stop });
  Mojo::IOLoop->start;` slices between blocking requests. Do NOT mix
  blocking `$ua->post` with a non-blocking daemon in one process — it hangs.
- **`Mojolicious::Plugin::RenderFile`** (CPAN, not core): args
  `filepath/filename/content_type/content_disposition`; a missing/unreadable
  file only logs and returns — check `-f` yourself and `reply->not_found`.
- Wrong test plan or a die at END → exit 255 "Dubious". Use `done_testing()`.
- `perldoc` is not installed in this environment — read module sources
  straight from `@INC`; `B::Deparse` works for inspecting installed subs.
- Mojolicious apps log to stderr even under prove — read that output when
  diagnosing; it saved several debugging rounds here.
- Redirect-answering form endpoints under htmx: fetch follows the 3xx and
  swaps the final document into the element's target — give such forms a
  whole-page `hx-target` (the app's upload form uses `hx-target="#body"`).
- **`Mojo::IOLoop->subprocess($job, $cb)` already calls `->run` when given
  args** — chaining `->run` runs the job twice, and `->start` does not
  exist as a public method. Correct pattern (user-corrected twice):
  `my $sp = Mojo::IOLoop::Subprocess->new; $sp->run($job, $cb);` with the
  object kept in a lexical and `undef $sp` inside the completion callback
  — an unretained subprocess can be GC'd before the callback fires.
- **A list-returning function called inside an argument list splices its
  elements into the list.** `stash(x => f(), y => $z)` with a wantarray-aware
  `f()` shifted every following key (500 + "Odd number of elements in
  anonymous hash" from Mojo/Util.pm). Prefer single-hashref returns over
  wantarray pairs for renderer-style APIs (user chose `{ html, title,
  totals }` for exactly this reason); if a function has context-sensitive
  returns, never call it bare inside an argument list.
- **Templates: stash values are compile-time variables** — use `$filter`
  directly, never `stash('filter')` lookups (user-corrected); every render
  must provide the key (`%= include 'tools-menu', filter => ''` at include
  sites, `$c->stash(filter => …)` in routes) or the template fails to
  compile with "Global symbol … requires explicit package name".
- `<%= %>` HTML-escapes, `<%== %>` inserts raw — precomputed HTML (e.g. the
  escaped diff tables) crosses via `<%== %>`, everything user-supplied via
  `<%= %>`.
- **`Mojo::Util::xml_escape(undef)` returns `''` silently** (probed) — safe
  to hand optional values straight to it. Corollary for tests: templates
  render through `<%= %>`, so expected strings must pass through
  `xml_escape` before `content_like` matching — raw matching broke on a
  commit subject with an apostrophe (rendered `&#39;`).
- **`Mojo::EventEmitter` DIES on `emit(error => …)` with no subscribers**
  (`die "$class: $_[0]" if $name eq 'error'`, EventEmitter ~line 19).
  An unobserved error emit inside a stream handler aborts the reactor's
  dispatch tick — the `error → close` chain never runs, the watcher stays
  armed and the error repeats every tick.
  Guard: `emit(error => …) if $self->has_subscribers('error')`.
- **`Mojo::IOLoop::Stream->new` defaults to `timeout => 15`** — an idle
  handle gets `emit('timeout')->close`d after 15s, closing the underlying
  fd. Long-lived relays need an explicit `->timeout(0)`.
- **Keep the `Mojo::Server::Daemon` object in a lexical** — a temporary
  `Mojo::Server::Daemon->new(...)->start;` gets GC'd and demolishes the
  listening socket.
- **The websocket `finish` callback receives THREE args**
  (`sub ($tx, $code, $reason)`); a 2-arg signature dies inside the
  reactor and silently swallows every watcher event queued in that tick.
- **`Mojo::UserAgent` defaults to a 40-second inactivity timeout** — test
  clients driving long sessions need `inactivity_timeout(0)`, or they
  drop "randomly" at 40s sharp.
- **In-process (Test::Mojo same-loop) websockets are unreliable** for
  frame/close ordering; a forking server + client sharing one loop drops
  connections at random. Reliable shape: fork a serving child, drive it
  over real TCP (see `t/webpty.t`). Caveat: routes registered AFTER the
  fork do not exist in the child.
- **`Mojo::JSON` sorts hash keys alphabetically on encode** — assertions
  grepping journaled commands must not assume insertion order; match each
  key independently (`/"type":"bash"/ && /"command":"…"/`).
- **A forking server leaks its sockets into exec'd children** unless
  everything above stderr is marked close-on-exec before `spawn`
  (`fcntl FD_CLOEXEC` via a close-safe `open my $alias, '+<&=', $fd`).
  Symptom: websocket connections that never close / reset at random.

### HTMX 2

- nothing yet

### HTMX 4 (the vendored `htmax.4.0.2.min.js` bundle)

- The app ships a self-hosted bundle self-identifying as `4.0.2-htmax`.
  htmx 4 postdates my training data — **never answer htmx-4 questions from
  memory; establish facts from the shipped bundle** (grep literal strings,
  then run it in Node).
- Bundle-probing method that worked: (1) `grep -o` for literal strings —
  but note `grep -c` on a one-line minified file returns 1 = "at least
  once", and method-name greps fail on minified class-instance APIs;
  (2) **use the `htmx-probe` tool** (toolsmith catalog) — it loads the
  vendored bundle in a DOM shim and runs a snippet against `htmx`; the
  hand-rolled shim recipe (document readyState, MutationObserver,
  CSS.escape, XPathEvaluator with createExpression, CSSStyleSheet,
  sessionStorage, matchMedia, history, customElements; indirect eval
  `(0, eval)(src)`) predates it and is embedded in the tool. Enumerate
  the API via `Object.keys` + `typeof`. The probe corrected two of my
  static-only conclusions.
- htmx-probe shim gaps hit (2026-11-27): no `document.getElementById`, no
  `DocumentFragment.cloneNode`, no fetch, and the XPathEvaluator does NOT
  support attribute-wildcard predicates —
  `.//*[@*[starts-with(name(),"hx-on")]]` matches nothing, so elements
  whose ONLY htmx attributes are `hx-on:*` are silently never processed
  in the probe (form-level hx-on handlers appear dead there while working
  in real browsers). Patch the first two from the snippet
  (`document.getElementById = id => document.querySelector("#"+CSS.escape(id))`,
  `document.createDocumentFragment().constructor.prototype.cloneNode = …`),
  stub `globalThis.FormData` + `window.fetch` for request flows, and
  treat hx-on conclusions as static-code reading plus shipped behavior,
  not probe-verified.
- v4 facts pinned for this app:
  - Swap styles: `innerHTML`, `outerHTML`, `outerSync`, `innerMorph`,
    `outerMorph`, `delete`. **Unknown styles THROW** (`Unknown swap style`).
    Morphing is native — the old `morphdom-swap` extension no longer exists.
  - Event names are colon-separated (`htmx:error`, `htmx:response:error`,
    `htmx:after:swap`); the 1.x/2.x camelCase names match nothing, and
    there is no syntax-error event at all.
  - Config comes only from `<meta name="htmx-config">` (JSON content);
    attribute-style meta tags are never read. `allowScriptTags`/`allowEval`
    config keys are gone.
  - `htmx.on/trigger/ajax/process/swap` exist; **`htmx.logAll` and
    `htmx.off` do not** — `logAll` is a config flag.
  - Unknown `hx-ext` names are silently ignored (no warning, unlike swap
    styles).
  - A `<head><title>…</title></head>` block inside swap text sets
    `document.title` after the swap (makeFragment extracts the title via
    DOMParser and strips the head block); a bare `<title>` in the fragment
    works too. With `swapEmpty:false` (the SSE extension appends it) a
    head-only frame updates the title without touching the swap target --
    verified by jsdom probe, this is how the tab title follows the session
    name.
  - Attribute inheritance (`hx-swap` etc.) from ancestors is
    **unconditional** — `implicitInheritance` only gates an event. An
    invalid inherited `hx-swap` on `<body>` breaks every swap on the page.
  - Forms are AJAX-ified only with a request attribute (`hx-post`/…) or
    `hx-boost`; a bare `hx-trigger` does nothing. `hx-encoding` falls back
    to the form's `enctype`, and `multipart/form-data` keeps the `FormData`
    body — plain `hx-post` uploads files correctly, no extension needed.
  - `next <sel>` = next *sibling* of the element (bare `next` =
    `nextElementSibling`); no match falls back to the element itself —
    `hx-target="next div"` inside an `<li>` never finds a sibling div.
  - Default config: `prefix:"data-hx-"` with plain `hx-` still fully
    supported; `mode:"same-origin"`.
  - **The bundle EMBEDS the `upsert` extension** (registered at load inside
    an IIFE). `handle_swap` hooks are global across all registered
    extensions, so `hx-swap="upsert"` needs NO `hx-ext`. A separately
    vendored copy double-registers as a silent no-op (`registerExtension`'s
    seen-guard) — **grep the bundle for embedded extensions BEFORE
    vendoring or loading standalone copies**; the user had the unneeded
    `hx-upsert.4.0.2.js` removed for exactly this (2026-11-27).
  - `<hx-xxx …>` tags in swap text are REWRITTEN by makeFragment to
    `<template hx type="xxx">` (closing tags to `</template>`): `type="partial"`
    is core-handled (reads `hx-target`/`hx-swap` off the template, pushes a
    partial swap task), any other type dispatches `htmx:process:<type>` on
    the template → extension hook `htmx_process_<type>` (event name `:` →
    `_` in the hook registry). This is how the app's SSE
    `<hx-partial hx-target="#transcript" hx-swap="upsert">` frames apply.
  - Upsert semantics (probe-verified): children whose `id` already exists
    ANYWHERE in the document are `replaceWith`d (plain
    `document.getElementById` — ids must be unique document-wide, nested
    elements included); new keyed children are inserted in
    `localeCompare(..., {numeric:true})` order among the target's children
    — prefixed counters sort correctly (`ev-9 < ev-10 < ev-12`); keyless
    children are appended (or prepended with the `prepend` attribute).
  - **Two elements sharing one id in a single upsert batch collapse** —
    the second `replaceWith`es the first, silently losing a bubble. This
    rules out bare timestamps as ids (same-millisecond toolResults are
    common in real sessions).
  - **htmx events bubble** (`trigger()` defaults `bubbles: true`): an
    `hx-on:htmx:after:request` on a form fires for EVERY descendant's
    request (the chat input's own draft save, the model select, the
    auto-continue checkbox, the datalist load). Scope such handlers:
    `if (event.target === this) …` — `this` is the element carrying the
    hx-on, `event` is in scope even inside the
    `with(event?.detail||{}){…}` wrapper. The app's unscoped `this.reset()`
    wiped the chat input on every unrelated request (switching models
    mid-typing lost the draft; the `/commands` load would have wiped the
    pre-filled draft on every page render).
  - An element with its own `hx-post` collects its request body from the
    ENCLOSING form's FormData (or its own subtree without a form) — the
    triggering input's name/value rides along with the other form fields.
  - Scripts in swapped content re-execute — an inline
    `bootstrap.Toast.getOrCreateInstance(...).show()` works on both full
    page loads and htmx swaps.
- Template/htmx markup is regression-testable by asserting on rendered
  pages (see the `htmx attributes` subtest in `t/extract-error.t`).
- **Server-side filtering pattern** (tools dropdown): the filter input
  lives INSIDE the dropdown menu but OUTSIDE the swap target —
  `hx-get="/tools" hx-trigger="input changed queue:none"
  hx-target="#tools-menu" hx-select="#tools-menu" hx-swap="outerHTML"`.
  `hx-select` carves the filtered fragment out of the full-menu response,
  the input keeps focus across swaps, `queue:none` aborts stale requests.
  Filtered items must keep their config index (`{"index": N}`) so the
  POST target still validates against the config array.
- **Live-updating navbar cells**: a small
  template with hardcoded `hx-swap-oob="true"` is inert on full page
  loads (htmx processes OOB only in swapped content) but doubles as the
  SSE update;
- **v4 error taxonomy (probe-verified on the notetaker bundle):** network
  failures and timeouts fire `htmx:error`; 4xx/5xx fire
  `htmx:response:error` (NOT `htmx:error`) — error pages stay debuggable;
  `htmx:finally:request` always fires. **`htmx:sendError` does not exist
  in v4** (0 occurrences in the bundle) — a listener for it is dead code,
  however plausible it looks.
- **`htmx:error` detail shapes:** the request pipeline sends `{ctx, error}`;
  the trigger-handler catch (`#createHtmxEventHandler`) sends `{error}`
  only. Error handlers must be null-safe (`ctx?.request?.signal?.reason`).
- **Timeout mechanics:** config `defaultTimeout` (60000ms default);
  `#initTimeout` arms `ctx.request.abort('timeout')`, so a timed-out
  request surfaces as an `AbortError` with
  `ctx.request.signal.reason === 'timeout'`. Non-timeout aborts
  (`hx-sync="abort"`, queue drops) fire nothing at all.
- **`ctx.request` carries the whole request** — `{method, action, headers,
  abort, signal, mode, body}` — and `#handleTriggerEvent` stores the built
  body on `ctx.request.body`. The body is a FormData, converted to
  URLSearchParams for urlencoded POSTs; both iterate
  `forEach(value, key)` in the same order, so one serializer
  (`serializeFormdata`) serves both.
- **`htmx.ajax(verb, path, options)`:** `Object.assign(ctx, options)`
  merges options onto the context (`values:` lands on `ctx.values`, merged
  into the body); an options `timeout` does NOT arm the request timeout
  (it lands on ctx, not ctx.request) — set `htmx.config.defaultTimeout`
  when probing. The returned promise resolves `undefined`: detect outcomes
  via events, not the promise value.
- **`htmx:after:request` fires only when a response arrived**, detail
  `{ctx}`, with `ctx.response = {raw, status, headers}` — there is NO
  `.ok`; success is `ctx.response?.status < 400` (undefined compares
  false). Network errors fire `htmx:error` and then
  `htmx:finally:request`, never `htmx:after:request`.
- **No `htmx.abort()` either** (besides the missing `htmx.off`) — removable
  listeners need native
  `document.addEventListener`/`removeEventListener`; a user abort is best
  simulated in probes with an `hx-sync="abort"` second request from the
  same element.
- **The bundle binds `ctx.fetch ||= window.fetch.bind(window)`** — probe
  stubs must set `window.fetch`, not only `globalThis.fetch`. Response
  stubs need genuinely iterable headers: Node's global `Headers` works; a
  `{get(){}}` object dies in `#extractHxHeaders`
  ("ctx.response.raw.headers is not iterable").
- **The htmx-probe shim lacks `FormData`** — request flows need a shim
  (set/append/delete/keys/getAll/Symbol.iterator/forEach with
  (value,key) order). `localStorage` DOES exist in the shim, so
  offline-queue code is probeable as-is.
- **Synthetic POST shape:** `htmx.ajax('POST', url, {source:
  document.body, target: document.body, swap: 'none', values})` — collects
  no stray form fields, and `swap: 'none'` mirrors the note form's own
  swap while OOB parts (e.g. the note-version refresh) still apply.

### Bootstrap 5 (vendored 5.3.3)

- **Sandboxed iframes for untrusted markup:** HTML content blocks get
  `sandbox=""` (no scripts at all); SVG blocks that run svg-pan-zoom
  need `sandbox="allow-scripts"` — without `allow-same-origin` the frame
  keeps an opaque origin, so its scripts cannot reach the parent app.
  The escaped srcdoc never enters the parent DOM either way.

- A `.dropdown-menu` may be a `div` holding arbitrary content — the tools
  dropdown uses `div.dropdown-menu.p-2` with a filter `input` above a
  `ul.list-unstyled` of `dropdown-item`s. Bootstrap only closes on
  outside click/escape, so an htmx swap inside the open menu keeps it open.
- `bootstrap.Dropdown.getOrCreateInstance(el).toggle()` opens dropdowns
  from JS; `data-bs-toggle="dropdown"` + clicking the button also works
  with htmx-swapped content.
- **Toasts without template markup:** build
  `.toast-container.position-fixed.bottom-0.end-0.p-3`, a
  `.toast.text-bg-warning` div with `role="alert"` and a `.toast-body`
  (assign `textContent`, never innerHTML), show with
  `bootstrap.Toast.getOrCreateInstance(el).show()`, and remove the node on
  `hidden.bs.toast` — drop the container once its last toast hid, or the
  empty fixed box eats clicks in that corner (see `showToast` in
  app-notekeeper.js).

### Moo

- **Constructor defaults do NOT apply to explicitly passed `undef`.**
  `$class->new(model => undef)` leaves the attribute undef. Drop the pair
  instead.
- `use Moo` enables strict — undeclared variables are compile-time fatal.
- **`lazy => 1` + `default`:** the default runs on first accessor READ,
  exactly once, never at construction (probed with a counter side effect).
  Consequence: a genuinely-lazy attribute cannot be tested for "not built
  yet" through its own accessor — the probing read builds it. Test what is
  observable: class + refaddr stability across uses.
- **`lazy => 1` is REQUIRED for any default that reads another attribute**
  (hit extracting `PI::AppSession`): Moo runs non-lazy defaults BEFORE
  required attributes are set during `new`, so `$self->config->{...}` in
  a non-lazy default sees `undef` and dies. Verified with a minimal Moo
  class — `lazy => 1` fixes it (evaluation defers to the first read).
- **Hash-element syntax does not work on method accessors**:
  `$pi->tool_status{$i}` is a syntax error — the accessor returns a
  ref, so it needs `$pi->tool_status->{$i}` (caught by the suite after
  the $pi extraction; the hash-syntax grep pattern also matched).
- **`ro` accessors are still called as subroutines, not assigned to**:
  `$pi->auto_continue = 1` is "Can't modify non-lvalue subroutine call";
  the Moo idiom is `$pi->auto_continue(1)` — even for rw attributes.
  After converting hash syntax to method calls, every `= $value;`
  assignment on an accessor must become a method call with the argument.

### PerlX::Maybe (user's preferred idiom)

- Correct form is the **two-argument** `maybe key => $value` (drops the pair
  when value is undef; prototype `$$@`). `key => maybe $value` (one arg) is
  a compile error. The user uses it with aligned columns for optional
  constructor args (`maybe api_base => …`, `maybe model => …`).
- Watch for this class of bug: explicit-undef bypassing defaults applies to
  every optional attribute handed from a config hash.

### Algorithm::Diff

- `diff(\@a, \@b)` returns hunks of `[op, index, line]` ('-' indexes \@a,
  '+' indexes \@b). **The first entry's index equals the number of elements
  consumed in BOTH arrays at that point** (the LCS matched everything
  before the hunk), whichever op leads the hunk — that invariant turns
  "union merge" into a simple walk: emit the common lines up to the hunk
  start, then each side (track the \@a position via the '-' indices + 1),
  then the common tail. Verified across replace/insert/delete/multi-hunk/
  empty cases in t/12-merge-markdown.t.

### App::Notetaker (this repo)

- **Note body saves:** the note form `hx-post`s to `/note/<fn>` with a
  debounced input/keyup trigger; `hx-vals js:{...getUserContent()}` adds
  `body-html` + `selection-*` on the contentEditable path, the markdown
  textarea posts `body-markdown`; hidden inputs carry `version` and
  `author` (`@@ note-version.html.ep`, re-rendered OOB after every save).
  `save_note_body` turndowns `body-html` to markdown before storing.
- **Version mechanism:** `frontmatter->{version}` is a `timestamp()` stamp
  (`%Y-%m-%dT%H:%M:%SZ`) regenerated by `save_note` on every write; the
  DOM's `#note-version` input is the client's view of the server version.
  A posted version that matches applies directly; a mismatch merges via
  `merge_markdown` (Utils.pm — Algorithm::Diff union, `version <stamp>`
  marker lines delimit each side, update side labeled with the version it
  was BASED on).
- **Test authentication:** `TEST_NOTES_USER` + `TEST_NOTES_BASE` env; a
  before_dispatch hook authenticates. POST from tests via
  `notetaker.pl get -M POST -c <urlencoded body> -H
  'Content-Type: application/x-www-form-urlencoded' <url>` (pattern:
  t/05-csrf-post-routes.t, t/13-version-merge.t).
- **JS behavior is tested source-level, not executed:** regex assertions on
  the served `app-notekeeper.js`/`notes.css` (t/02 'static assets
  migrated', t/11-offline-error-toast.t); real behavior is verified with
  the toolsmith htmx-probe, which is not part of the suite. Assert the data
  flow (`storePendingUpdate( url, ctx.request.body )`), not a literal call
  expression — an assertion on `serializeFormdata( ctx.request.body )`
  failed against equivalent code that passes the body as an argument.
- **MANIFEST:** tests after t/02 are not listed — follow that practice and
  skip MANIFEST bookkeeping for new test files.
- **t/01-* link-preview tests were broken at that session's HEAD**
  (compile error in t/01-valid-document-links.t, stale expectations in the
  interpolation tests). Prove pre-existing breakage with a control run on a
  pristine `git archive HEAD` checkout before blaming your own change —
  one command settles it.

## General Perl programming findings

- **Element syntax on a declared `@ids` array is `$ids[$i]`, NOT
  `$ids->[$i]`** — the latter dereferences a scalar `$ids` (an arrayref)
  that was never declared and dies under strict with "Global symbol $ids
  requires explicit package name". Hit when converting a `pop`-based loop
  to index-based rendering; same class as `@array` vs `$arrayref` sigil
  confusion after a data-structure change.
- **Render/inspection APIs must not mutate their input**: the old
  `html_for_entries` did `my $last = pop $entries->@*` on the CALLER's
  arrayref — harmless while every call re-parsed the file, but adding a
  parse cache turned it into a shrinking-render bug (the second call
  rendered one entry less). Index instead of pop, or copy first.

- **Full test suite run:** `perl Makefile.PL && make && prove -bl`
  (regenerates the Makefile, builds `blib`, proves against it;
  `.proverc` adds `-j9 --state`). Bare `prove` has no `-Ilib`/blib:
  tests die at compile with "Can't locate PI/..." — exit 2 and *no TAP*,
  which the harness reports as "No plan found in TAP output", not as a
  compile failure. Single file:
  `prove --norc -j1 -Ilib t/foo.t` (also use `--norc` when the rc's
  `--state=hot` drags extra files in). `prove -v` + `-j9` garbles TAP
  (interleaved verbose output becomes bogus parse errors) — drop `-v`
  or the parallelism when watching output. Parallel execution itself
  is governed by `testrules.yml` (currently forced `seq`), not by the
  tests.
- **Subtest plan arithmetic:** every `Test::Mojo` `get_ok(...)->status_is(...)`
  chain is already ≥2 assertions; I miscounted `plan tests => N` five
  times in one session. Count the chained tests explicitly, or re-run and
  read the "1..N" the subtest actually printed — a wrong plan fails the
  whole subtest header even with every assertion green.
- **`open my $ph, '-|', @$cmd`** (list form): no shell involved, stdout is
  captured, and `$?` after `close` carries the exit status — the right
  shape for running config-defined commands and capturing output without
  injection or quoting hazards.
- **`qq{...}` with an unbalanced inner brace swallows following code:** a
  `qq{...};` missing its closing brace ate the next sub's closing brace,
  and perl reported the error at that innocent sub's `sub` line. When a
  syntax error points somewhere implausible, check brace balance in the
  preceding heredoc/qq strings first. (It recurred later in the same
  session — an early-return `qq{…</details>};` dropped its closing brace.)
- **`( my $doc = $line ) =~ s/^\s+|\s+\z//gr;` is a silent bug:** the
  lexical gets the UNTRIMMED copy, the substitution result is discarded
  ("Useless use of non-destructive substitution in void context" is the
  only clue). Correct: `my $doc = $line =~ s/^\s+|\s+\z//gr;`. Related
  trap: `\s` matches `\n`, so a whole-string trim swallows all-whitespace
  leading lines — regression-test inputs must carry real content before
  the whitespace or the per-line path is never reached (vacuously green,
  happened with `_tool_output_html`).
- **Escapes inside generated script fixtures:** a `\n` inside a
  single-quoted Perl string stays a literal backslash-n — a "JSONL"
  fixture built that way printed its documents on one line with no
  separator. Generate real newlines separately (`print '...', "\n";`)
  and verify the generated file's actual bytes when a fixture misbehaves.
- `require` with an expression needs parentheses:
  `require( Cwd::abs_path($f) )`; bareword `require Foo::bar(...)` is a
  syntax error; relative paths resolve via `@INC`, not cwd — absolutize.
- A sub defined in the *calling script's* `main::` is not visible from a
  module's package. Modules must import/define what they call; also
  explicitly `use` modules you call as classes (`HTTP::Tiny`) — transitive
  loading is luck.
- `use 5.020` + `use experimental 'signatures'`
- `use lib 'lib'` is cwd-relative — fragile for repo-local modules.
  All scripts are expected to be run from the root directory of the repository
  and to be run as `perl -Ilib scripts/...`.
- **Signatures check arity at compile time** (Perl 5.42): changing a
  helper's signature test-first produces a crisp RED — "Too few arguments
  for subroutine main::foo (got N; expected M)".
- **A hashref from a single expression `{ $x }` is a one-key hash** (key
  `$x`, value undef) with no warning anywhere — a silent-bug class for
  options hashes (`SSL_options`); watch for it in review.
- `File::Temp->newdir` object must stay alive; inlining
  `path(File::Temp->newdir->dirname)` GC's the object and silently deletes
  the directory (probe died on "Can't open file").
- **`use File::Temp;` alone imports NOTHING here** — request functions
  explicitly (`use File::Temp 'tempfile', 'tempdir';`). Function form
  returns `($fh, $name)` — it is a plain IO::File, so `->filename` dies;
  that method belongs to the object form (`File::Temp->new`).
- Probe scripts beat `perl -e` one-liners: bash single quotes don't
  interpolate `\xNN`; escapes inside qq get mangled through the shell.
  Write a probe FILE when testing string/byte semantics.
- `B::Deparse` here lacks the coderef entry points (`coderef2string`,
  `coderef_eval` are missing/stubs) — deparse probes of compiled subs
  fail; instrument instead (temporarily override the suspect, e.g.
  `decode_json`, to log its inputs).
- `$?` after a pipeline reports the last pipe element (`head`) — use
  `${PIPESTATUS[0]}` or no pipe when exit codes matter.
- Case-insensitive matching: use the regex itself (`/\Q$filter\E/i`),
  not `lc()` on both sides (user-corrected) — keeps the original string
  available and one code path. When needing to compare two strings case-
  insensitively, use `fc()` on both sides ("fold-case").
- **Missing vs wrong-typed hash keys fail differently:**
  `$h->{missing}->{path}` in an rvalue chain does NOT die — it yields
  undef silently (worst case a downstream warning like
  `split /\n/, undef`); dereferencing a DEFINED non-ref
  (`'garbage'->{path}`) is fatal under strict refs. Guard predicates must
  check `ref(...) eq 'HASH'` FIRST (see `_wellformed_command`).
- **Postfix deref of a missing hash value is context-dependent on this
  perl (5.42.3):** `$h{missing}->@*` died in list assignment but survived
  inside a grep argument list (observed, never explained). Don't rest
  code on it — write `( $h{$key} // [] )->@*`.
- **Test2::V0 `isa_ok($thing, $CLASS, ...)`: extra positional args are
  further CLASSES to check, not a label** — a label as third arg fails as
  `->isa('your label')`. Use a trailing comment for the description.
- **The fat comma auto-quotes a function call on its LEFT**:
  `Mojo::IOLoop->timer( $ts - time => sub {...} )` passed the STRING
  `"time"` as the delay ("Argument 'time' isn't numeric"). Compute the
  value into a lexical first, then use the fat comma.
- **Hash keys containing dots must be quoted**: `$by_file{base.txt}` is a
  bareword compile error ("Bareword … not allowed"); write
  `$by_file{'base.txt'}`.
- **`or next` inside a closure that is not a loop** is a compile error —
  use `or return`.
- **Never hand-type 64-hex container ids**: I produced 66-, 65- and
  67-char ids in three separate attempts. Derive programmatically
  (`substr` of a verified id) or check `length == 64` before use.
- **`join "\n", …` drops the trailing newline** — fine for most text,
  fatal for a session JSONL fixture the pi child APPENDS to: the first
  appended line merges with the fixture's last line and both are lost.
  Terminate with `. "\n"` (see `t/web-app.t`'s session fixture).
- **A compile-fail RED can be the WRONG red:** `prove t/foo.t` without
  `-Ilib`/blib dies "Can't locate App/Notetaker/..." and masquerades as a
  failing test. Rerun with `-Ilib` before reading anything into it; the
  legitimate RED for a not-yet-existing function is '"foo" is not
  exported' (hit writing t/12-merge-markdown.t).
- **`split /\n/, $str` drops trailing empty fields by default** — trailing
  newlines on document bodies do not create phantom lines in line-based
  diffs. `undef` input still needs its own guard before split.
- **Backslash-heavy strings through the edit tool get mangled:** a JS regex
  literal with escaped slashes came out wrong twice (doubled backslashes,
  then a stray quote). After any edit carrying such text, run
  `node --check` / `perl -c` before anything else.
- **URL-encoded POST bodies in tests:** build with `join '&', map {
  url_escape($_) . '=' . url_escape($params{$_}) } sort keys %params` —
  raw newlines in the `-c` body break form parsing (newlines must arrive
  as %0A).

## Workflow findings & user preferences

- Wrap `prove` runs in `timeout` (30–120s) — async tests can hang.
- **Subtest plan arithmetic strikes EVERY session** — the count entry in
  "General Perl findings" below has the details; the discipline point is:
  update `plan tests => N` on EVERY assertion change and rerun, never
  eyeball it.
- **`git commit <pathspec>` commits the file's ENTIRE working-tree state,
  not just staged hunks** — my staged one-line hunk commit swept in 33
  unrelated lines. For partial-file commits: `git diff > full.patch`,
  extract the hunk, `git apply --cached partial.patch`, then commit
  WITHOUT a pathspec. Also: a `git rm`'d file cannot be `git add`ed
  again ("pathspec did not match") — the deletion is already staged.
- **Never `pkill -f <broad pattern>`** — the tool shell's own command
  line contains the pattern and gets killed (twice this session, both
  times taking the whole command with it). Kill by exact PID or use
  the `bg-run` tool.
- **Background processes must fully detach** (`setsid`, stdin from
  /dev/null, stdout/stderr to a file) or they hold the caller's stdout
  pipe and wedge the tool shell until timeout. The `bg-run` tool does
  this correctly.
- **Bash double quotes turn `"\\r"` into a literal backslash-r** — a real
  CR needs `$'\r'` (or printf). Bit me when driving a terminal probe:
  the shell received `echo X\\r` as text and never executed.
- **Container restarts wipe BOTH site_perl AND /tmp** — `IO::Pty::Easy`
  vanished twice mid-session (reinstall via `cpanm --notest`), and every
  `/tmp` probe script was lost. The toolsmith tools survive (they live
  under `/root/.local/share/toolsmith`).
- **The writing-tools skill is ACTIVE** (toolsmith plugin, git install at
  `/root/.pi/agent/git/github.com/prime-radiant-inc/toolsmith`). Catalog:
  `/root/.local/share/toolsmith/tools/CATALOG.md` (bg-run, file-replace,
  htmx-probe, ws-probe) + project scope `work-05764d` (app-probe).
  Before writing any helper script, heredoc, or multi-line `python3 -c`:
  search the catalog; brief the toolsmith subagent otherwise. Probe
  scripts for one-time inspection stay fine inline (≤5 lines).
- **The user pastes ground truth** (error messages, log lines, `ls`
  output, roadmap diffs) — treat the paste as the spec of what to fix;
  extract the exact strings from it rather than guessing the format
  (the 429 samples arrived as pasted JSON; the htmx fence bug arrived
  as a pasted session line).
- **Don't write sample/demo files to disk when chat output suffices**
  (user: "No, I don't need the files. The output that already happened
  is enough.").
- **`let`/`const`, never `var`**, in JavaScript the app ships
  (user-corrected).
- **Zero-JS preference: htmx attributes over app.js handlers.** A checkbox
  posts via `hx-post` with the server-rendered parameter IN THE URL
  (`hx-post="/set-auto-continue?ts=…"`), the checkbox's own form value
  distinguishing checked/unchecked — no fetch, no addEventListener.
  The server renders state into the URL; SSE diffs keep it fresh.
- **New tunables go into the config** (`pi-frontend.yaml` defaults), not
  runtime probes — the user replaced my `command -v podman` backtick with
  a `podman` config key (default `'podman'`) plus `terminal_command`.
- **Renderer data flows through result hashes, not object attributes**
  (user-corrected on `last_rate_reset`): `_render_entry` fills a handed-in
  extras hash; `html_for_file`/`html_for_entries`/`html_for_line` return
  `rate_reset` in the result hash like `title`/`totals`.
- **POD style: `PI::Agent` interleaved style** — `=head2 C<< ->method >>`
  blocks above each sub; no `=func` directive; `use Exporter 'import';`
  with `@EXPORT_OK`, never `use parent 'Exporter'` (user-corrected on
  `Proc::FindContainer`).
- **`t/web-app.t` has a `spew($filename, $content)` helper** — use it for
  fixture writes instead of `open/print/close` triples (user-added,
  then asked me to convert every remaining triple and to name it just
  `spew`).
- **User asks for topic-separated commits from one tree** ("commit the
  diff changes separately… the webpty test change separately") — build
  per-topic patches, stage-apply, commit each without pathspec.
- **TDD order is not negotiable even when the implementation feels
  obvious** — I wrote the `/send` bang-intercept before its test once;
  had to manufacture the RED afterwards by reverting. Test first, then
  implement.
- **SVG content pretty-prints as XML** (user: "It's OK to treat SVG as XML
  in this case") — the svg view tabs use XML::Twig, not the HTML
  pretty-printer.
- **The roadmap file changes between turns** — when the user says "I've
  updated the roadmap", re-read the FILE (grep for new unchecked items
  near the top), don't work from memory of the last read.
- **Roadmap items can already be done** — verify the behavior before
  implementing (the short-commit-id item was stale: probes + the existing
  suite already covered it; the fix was ticking the box, not code).
- **`Pi_agent_web_frontend.markdown` is the spec/roadmap** — read the
  relevant section BEFORE implementing a feature. I invented an Alt+T
  hotkey while the doc spelled out the exact `ctrl+#` implementation a
  screen away; the user had to correct me. When a spec leaves a detail
  open, check the doc first, then ask — don't invent.
- **Test fixtures: never hand-roll files under `t/` or the repo**
  (user-corrected) — use `tempfile()`/`tempdir()` from File::Temp with
  cleanup (`UNLINK => 1` / `CLEANUP => 1`), and NEVER pass a filename
  template to `tempfile()` — a template like `'foo-XXXX'` is a RELATIVE
  path and lands the file in the CURRENT directory, silently polluting
  the repo; template-less `tempfile(SUFFIX => '.txt', UNLINK => 1)` returns
  an absolute path in the system temp dir, no `DIR` needed (user-corrected
  twice, including rejecting my first wrong AGENTS.md note). Git-dependent
  tests point the app at a fixture repository (`PI_GIT` env) in a
  tempdir — nothing in the suite may read or write the checkout's own
  files (user ordered the full isolation; `t/web-app.t` now runs entirely
  from tempdirs).
- **Never `git stash` in the repo the tests use as fixture:** the stash
  WIP commit becomes a dangling child of HEAD, `all_digests`/rev-list
  surface it, and the "tip commit shows no children" assertion breaks
  flakily. If it already happened, remove exactly the two loose stash
  objects — never `git gc --prune` on this repo; the user's dangling
  stash/autostash objects are recovery material (49 of them and counting).
- **Subtests share mutable app state; order matters.** Assertions that
  depend on the initial fixture (current session, its usage totals) must
  run BEFORE any subtest that switches or creates sessions.
- **When two routes converge, verify equivalence before eliminating one**
  (user: "check that /tools/apply and /tool do the same, then eliminate
  /tool"): diff validation, subprocess pattern, side effects and status
  codes; then update every producer/consumer — including test assertions
  that now pass trivially (an `unlike`/count regex may start matching
  different elements; anchor it tighter, e.g. on `<button …>`).
- **The user commits in parallel mid-session** (prerequisites, META.*,
  roadmap ticks appeared between my commits) — always re-check
  `git log`/`git status` right before committing; the tree may have moved
  since the last test run.
- Server-side apply semantics: applying a tool's proposed output means
  **running the tool's `command`**, never interpreting/writing the
  proposal server-side (user-corrected) — the command is expected to
  perform what its status output describes.
- **Comments: minimal.** The user trims explanatory comment blocks I add
  ("removed the superfluous comment") — single-line comments above new
  attributes or route changes got removed too. Keep production code lean;
  put the rationale in POD (public API) or commit messages.
- **Commits:** only when asked; single commit per approved task; identity
  via `git -c user.name="Max Maischein" -c user.email="corion@corion.net"`
  (no git config exists in this repo); style = short imperative subject +
  body covering what/why/testing notes. The user also commits my
  implemented work themselves after reviewing it ("I've reviewed and
  committed the uncommitted changes") — check `git log` before assuming
  work is uncommitted.
- **When an instruction references a resource that doesn't exist** ("leave
  out everything covered by the HTMX 4 skill" — no such skill anywhere):
  verify, say so plainly, and don't fabricate the filter. Offer the
  plausible readings instead. (The user probed exactly this once.)
- The user co-edits the repo live during sessions. Before editing or
  committing, re-read current file state; before claiming a bug from a
  grep, re-check — I once mis-flagged a "one-argument maybe" that was
  already fixed on disk minutes earlier.
- Keep the review backlog visible and re-offer at natural completion
  points; the user works through it incrementally.
- For regression tests on already-fixed code: verify the test can fail —
  revert the fix temporarily (e.g. `patch -R` with its diff, or edit),
  watch RED, restore, watch GREEN. Do NOT use `git stash` for this —
  see the stash bullet above. Guard assertions (`unlike`/`content_unlike`)
  can prove their teeth the same way by **weakening the implementation
  instead of reverting it**: pin the SSE delta window to a fixed early id,
  or comment out the `/send` draft-clear line, and watch exactly the
  guarding assertions fail — then restore and watch GREEN.
- **Assertions on positional entry ids must derive the expected ids from
  the RENDERED output, not the raw entry count**: a `session` header
  entry renders nothing, so the fixture's first visible bubble is `ev-2`,
  and the entries the fake agent appends are `ev-6`/`ev-7`, not `ev-1`
  and `ev-7`/`ev-8` — miscounted both in one session, caught only by
  reading the failing test's actual payload.
- Dead code: the user prefers eliminating it outright over gating it
  behind flags when UI feedback already covers the case ("we assume the
  user will select the appropriate events from the feedback").
- **Vacuous-test trap (hit twice in one session):** a fresh regression
  test that goes GREEN immediately is suspect. Once I mis-derived the
  expected slice (`substr('old.txt',3)` is '.txt', not 'd.txt'), so the
  planned collision never existed; once the input's all-whitespace
  prefix was swallowed by a whole-string trim before the per-line bug
  ran. Re-derive expected values by hand, anchor inputs with real
  content, and always witness RED before the fix.
- **User commits can leave TEST assertions stale** (their linkify change
  moved markup formats; four assertions kept the old shape). After their
  commit lands mid-session, re-run the suite before blaming your own
  change. Update stale assertions from the ACTUAL probed output, and
  prove they guard the new behavior by reverting just that commit with
  `patch -R` (watch RED), then re-applying.
- **Splitting one working tree into per-topic commits:** `git diff >
  full.patch`, hand-split the hunks into patch files, `git apply --cached
  p1.patch` → commit → apply the rest → commit. No stash involved (see
  the stash bullet). Each commit carries its own tests and must be
  self-consistent at its tree.
- **The user shapes one change over many small turns** (guard write →
  extend to read/bash → factor into `_wellformed_command` with inverted
  logic → table-ify the required keys → hoist the check to the top of
  the sub). Do exactly the asked step, keep the suite green after each;
  pure refactors need no new tests (the existing suite is the net),
  behavior changes get full TDD.
- Stale test LABELS mislead after behavior changes — rename any whose
  wording still describes the old behavior (e.g. 'the raw code element
  is gone' when the element now survives).
- **Review output: only probe-verified findings.** Two suspicions were
  withdrawn this session after probing (`tool_status->{$i}` template
  lookup; Stream->new auto-registration) — report withdrawals as such,
  they document the verification bar.
- **A module's `->start`/init method should be unconditional, with
  environment guards in the main program** (user-corrected on
  `PI::AppSession::start`): `$pi->start unless $ENV{PI_NO_AGENT}` in
  `app.pl`, not `$self->agent->start unless $ENV{...}` inside the
  module. Modules are environment-neutral; callers decide policy. Watch
  for the refactoring trap this exposed: moving a guard from a module
  method to the caller while leaving the old raw call in place produces
  a double call (`agent->start` twice) — read the full call sequence
  after any guard move, not just the line you edited.
- **When extracting globals into a class, use Moo `lazy` defaults that
  read `config`/other attributes, ro for immutable handles, rw for
  mutable state** — and verify the class loads independently before
  rewiring the main program probe would have caught in seconds.
- **`prereq` / compile-test / MANIFEST are the three bookkeeping
  pieces when adding a module**.
  The compile-test plan count changes too — the subtest-plan arithmetic
  trap applies there as well.
- **Check the roadmap before deleting "dead" code:** I removed
  `serializeFormdata` together with the dead `htmx:sendError` listener; the
  user restored it one step later because the replay steps build on it. If
  removal is entangled with an upcoming roadmap item, keep it or ask.
- **The user's chat spelling of identifiers is loose** ("serializeFormData"
  vs the code's `serializeFormdata`) — verify exact names against the code
  or `git show HEAD:`, and restore verbatim (a diff against HEAD proves
  it).
- **One sharp design question with two concrete options beats a menu** —
  the user answers with a precise implementation directive ("server side,
  Algorithm::Diff, sum of both documents, version markers"). Flag every
  interpretation you chose (marker = the version the update was BASED on;
  switch re-enable = queue drained, not any successful call) in the report
  for veto.
- **Commit the finished unit before starting the next change** (user's
  explicit sequencing: "Commit, then move…") — every commit lands at a
  verified-green tree.
- **Reinstalling wiped prerequisites:** `cpanm --installdeps .` reads the
  repo's own PREREQ_PM. When an upstream dist's own test suite is flaky
  (Mojolicious::Static::Role::Compressed's ETag expectation vs newer
  Mojolicious; Mojo::UserAgent::Paranoid's 301-redirect network test),
  install that one with `--notest` and say so in the report.
- **pi-tasks gates are pedantic about step phrasing:** task_plan rejects any
  step whose text contains "and" or multiple clauses — one action, one
  observable output per step. task_evidence `supersedes` must link the
  SAME step_ids and criterion_ids as the failed evidence and only attaches
  to the currently open step — record the final green rerun after all
  steps are done. Don't burn retries fighting the gate; rephrase.
