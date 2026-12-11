package App::Notetaker::Session 0.01;
use 5.020;
use experimental 'signatures';
use Moo;
use Mojo::File;
use File::Temp;
use File::Basename;
use Time::Local 'timelocal';
use Date::Period::Human;
use App::Notetaker::Utils 'timestamp';
use String::FuzzyMatch;
use Mojo::Util 'xml_escape';

has 'username' => (
    is => 'ro',
);

has 'document_directory' => (
    is => 'ro',
);

has 'labels' => (
    is => 'lazy',
    default => sub { App::Notetaker::LabelSet->new() },
);

has 'colors' => (
    is => 'ro',
    default => sub { {} },
);

has 'views' => (
    is => 'ro',
    default => sub {
        [ {
            name  => 'list',
            title => 'Notizen',
            type  => 'notes',
          },
          {
            name       => 'GPW2027 Orga',
            type       => 'kanban',
            show_empty => 1,
            title      => 'GPW2027 Orga',
            label      => 'Event/GPW2027',
            lanes => [
                { label => 'Event/GPW2027/todo',
                  title => "To do", },
                { label => 'Event/GPW2027/doing',
                  title => 'In progress', },
                { label => 'Event/GPW2027/done',
                  title => 'Done', },
                { label => 'Event/GPW2027/parked',
                  title => 'Parked', },
                # Maybe this should be added by default if missing
                { label => 'Event/GPW2027',
                  title => 'Unassigned', },
                ],
          },
          {
            name       => 'Perlmongers e.V.',
            type       => 'kanban',
            show_empty => 1,
            title      => 'Perlmongers',
            label      => 'Perlmongers e.V.',
            lanes => [
                { label => 'Perlmongers e.V./todo',
                  title => "To do", },
                { label => 'Perlmongers e.V./doing',
                  title => 'In progress', },
                { label => 'Perlmongers e.V./done',
                  title => 'Done', },
                { label => 'Perlmongers e.V./parked',
                  title => 'Parked', },
                # Maybe this should be added by default if missing
                { label => 'Perlmongers e.V.',
                  title => 'Unassigned', },
                ],
          },
        ]
    },
);

sub _make_bucket( $start, $end, $name=undef ) {
    my $d = Date::Period::Human->new({ lang => 'en' });
    return +{
        vis => $name // $d->human_readable( $start ),
        start => timestamp( $start ),
        end => timestamp( $end ),
    };
}

has 'created_buckets' => (
    is => 'ro',
    default => sub {
        my $ts = time();
        my( $S,$M,$H,$d,$m,$y ) = gmtime($ts);
        my $daystart = timelocal(0,0,3,$d,$m,$y);
        [
        # Missing: a "today" bucket that catches everything from 03:00 until now
            _make_bucket( $daystart, $daystart+365*24*60*60, 'today' ),
            _make_bucket( $daystart-24*60*60, $daystart, 'yesterday' ),
            _make_bucket( $daystart-24*60*60*7,  $daystart - 24*60*60, 'a week ago' ),
            _make_bucket( $daystart-24*60*60*13, $daystart - 24*60*60*7, 'two weeks ago' ),
            _make_bucket( 0, $daystart-24*60*60*13, 'earlier' ),
        ]
    },
);

has 'editor' => (
    is => 'rw',
    default => 'html',
);

has 'fuzzyfilter' => (
    is => 'ro',
    default => sub {
        String::FuzzyMatch->new(
            highlight_cb => sub ( $match ) {
                return "<b>" . xml_escape($match) . "</b>",
            },
            lowlight_cb => sub ( $match ) {
                return xml_escape($match),
            },
        ),
    },
);

sub init( $self, $document_directory = $self->document_directory ) {
    mkdir $self->document_directory . "/deleted"; # so we can always (un)delete notes
    mkdir $self->document_directory . "/attachments"; # so we can always attach media
    mkdir $self->document_directory . "/archived"; # so we can always attach media
}

sub documents( $self, %options ) {
    my $document_directory = $options{ document_directory } // $self->document_directory;
    my $include = $options{ include } // [];

    unshift $include->@*, '.';
    return map { glob "$document_directory/$_/*.markdown" } $include->@*;
}

sub clean_filename( $self, $fn ) {
    # Sanitize filename; maybe we want Text::CleanFragment?!
    $fn =~ s![\x00-\x1f]! !g;
    $fn =~ s!\\!/!g;
    my @parts;
    for my $part (split m!/!, $fn) {
        if( $part eq '..' ) {
            pop @parts if @parts;
        } elsif( length $part and $part ne '.' ) {
            push @parts, $part;
        }
    }
    return join "/", $self->document_directory, @parts
}

sub tempnote($self) {
    my($fh,$fn) = File::Temp::tempfile( "unnamedXXXXXXXX", DIR => $self->document_directory, SUFFIX => '.markdown' );
    close $fh;
    return basename($fn)
}

sub all_labels( $self, $filter=undef ) {
    my $all_labels = App::Notetaker::LabelSet->new();
    my $labels = $self->fuzzyfilter->filter($filter, $self->labels->labels);
    $all_labels->add( $labels->@* );
    return $all_labels
}

sub get_view( $self, $name ) {
    (my $res) =
        grep { $_->{name} eq $name } $self->views->@*;
    return $res
}

1;
