#!/usr/bin/env perl
# generated from normalize-args.nw
eval 'exec perl -wS $0 ${1+"$@"}'
    if 0;
use 5.006; # perl v5.6.0 was released on March 22, 2000
use strict;
use warnings FATAL => qw{uninitialized void inplace};
use bytes;
local $\ = "\n";
sub drain_and_return (\@) {
    my @res = @{ $_[0] };
    @{ $_[0] } = ();
    @res;
}
sub arg_is_cooked (\@) {
    my $arg = join q{}, map {index($_, qq{\047}) < 0 ? $_ : do {
        s,\047,\047"\047"\047,g; $_;
    }} drain_and_return @{ $_[0] };
    return length $arg ? do {
        ($arg = qq{\047${arg}\047}) =~ s,^\047\047|\047\047$,,g;
        $arg;
    } : qq{\047\047};
}
sub normalize_args ($) {
    my (@input, @args, @acc) = (split //, $_[0]);

    # $mode: skipping [w]hitespace, [u]nquoted, [s]ingle quoted, [d]ouble quoted
    my $mode = q{w};

    while (my ($a, $b, $c) = splice @input, 0, 1) {
        $b = @input ? $input[0] : q{};
        $c = $a . $b;
        if ($mode eq q{w}) {
            if ($a =~ m{\s})         { 0; } # skip whitespace
            elsif ($c eq qq{\\\n})   { shift @input; } # line continuation
            elsif ($a eq qq{\047})   { $mode = q{s}; }
            elsif ($a eq qq{\042})   { $mode = q{d}; }
            else                     { $mode = q{u}; unshift @input, $a; }
        } elsif ($mode eq q{u}) {
            if ($c eq qq{\\\\})      { push @acc, qq{\\}; shift @input; }
            elsif ($c eq qq{\\\$})   { push @acc, q{$}; shift @input; }
            elsif ($c eq qq{\\\140}) { push @acc, qq{\140}; shift @input; } # backquote
            elsif ($c eq qq{\\\042}) { push @acc, qq{\042}; shift @input; }
            elsif ($c eq qq{\\\n})   { shift @input; } # line continuation
            elsif ($a eq qq{\\}) {   # quoting
                die q{syntax error, no quoting character} unless @input;
                push @acc, $b; shift @input;
            }
            elsif ($a eq qq{\047})   { $mode = q{s}; }
            elsif ($a eq qq{\042})   { $mode = q{d}; }
            elsif ($a =~ m{\s})      { $mode = q{w}; push @args, arg_is_cooked @acc; }
            else                     { push @acc, $a; }
        } elsif ($mode eq q{s}) {
            if ($a eq qq{\047})      { $mode = q{u}; }
            else                     { push @acc, $a; }
        } elsif ($mode eq q{d}) {
            if ($c eq qq{\\\\})      { push @acc, qq{\\}; shift @input; }
            elsif ($c eq qq{\\\$})   { push @acc, q{$}; shift @input; }
            elsif ($c eq qq{\\\140}) { push @acc, qq{\140}; shift @input; } # backquote
            elsif ($c eq qq{\\\042}) { push @acc, qq{\042}; shift @input; }
            elsif ($c eq qq{\\\n})   { shift @input; } # line continuation
            elsif ($a eq qq{\\})     { push @acc, $c; shift @input; } # quoting
            elsif ($a eq qq{\042})   { $mode = q{u}; }
            else                     { push @acc, $a; }
        } else {
            die q{exhaustion};
        }
    }
    if (@acc) {
        if ($mode eq q{u}) {
            push @args, arg_is_cooked @acc;
        } else {
            die q{syntax error};
        }
    } elsif ($mode ne q{w}) {
        die qq{syntax error, mode: ${mode}};
    }
    return @args;
}
# also automatically generated from extract-and-normalize.nw and nofake.nw
use Carp ();
my $carp_or_croak = \&Carp::carp;
sub set_many (\%@) {
    my ($h, $k, @rest) = @_;
    if (defined($h->{$k})) {
        if (ref($h->{$k}) eq 'ARRAY') {
            push(@{ $h->{$k} }, @rest);
        } else {
            $h->{$k} = [$h->{$k}, @rest];
        }
    } elsif (@rest > 1) {
        $h->{$k} = [ @rest ];
    } elsif (@rest) {
        $h->{$k} = $rest[0];
    } else {
        Carp::carp("no value specified");
    }
}
sub get_many {
    # () yield undef in scalar context

    # return () instead of (undef)
    return () unless defined($_[0]);

    # return @{arg}
    return @{ $_[0] } if ref($_[0]) eq 'ARRAY';

    # return (arg)
    @_;
}
my @outputlines = ();
my $lineformat = '#line %L "%F"%N';

# do not emit #line directives
my $sync = 0;

# hash tables for chunks and chunks options
my %chunks = ();
my %chunks_options = ();

my $list_roots = 0;
my %being_extracted = ();
sub extract {
    my ($prefix, $parent_fname, $parent_lnum, $chunk) = @_;
    if ($being_extracted{$chunk}) {
        Carp::croak("ERROR: Code chunk <<$chunk>> is used in its" .
            " own definition (at ${parent_fname}:${parent_lnum}).");
    }
    $being_extracted{$chunk}++;
    $chunks_options{$chunk}->{nextractions}++;
    my @res = ();
    my @input = get_many($chunks{$chunk});
    unless (@input) {
        $carp_or_croak->(
            "WARNING: Code chunk <<${chunk}>> is empty" .
            " (at ${parent_fname}:${parent_lnum}).");
    }
    if ($list_roots and @input) {
        $chunks{$chunk} = [$input[0], $input[1], ""];
    }
    my $fname_previous = '';
    my $lnum_previous = -1;
    while (my ($fname, $lnum, $line) = splice(@input, 0, 3)) {
        if ($sync) {
            if ($fname ne $fname_previous or $lnum != $lnum_previous + 1) {
                my $linenum = [0, $fname, $lnum];
                if (@res and ref($res[-1]) eq 'ARRAY') {
                    push(@{ $res[-1] }, $linenum);
                } else {
                    push(@res, [$linenum]);
                }
            }
            $fname_previous = $fname;
            $lnum_previous = $lnum;
        }
        if (index($line, '@') >= 0) {
            # \x{e0ab} and \x{e0bb} chosen from private plane 0; escape
            # once per input line, lines stay escaped until printed
            $line =~ s,\@<<,\xee\x82\xab,g;
            $line =~ s,\@>>,\xee\x82\xbb,g;
        }
        my $acc = '';
        for (;;) {
            my ($before, $chunkref, $after) = split m{<<(.+?)>>}, $line, 2;
            if (defined $chunkref) {
                $lnum_previous = -1;
                if ($chunks_options{$chunkref}) {
                    my $line_new = undef;
                    my @chunkreflines = extract($prefix . $before, $fname,
                        $lnum, $chunkref);
                    while (@chunkreflines and ref($chunkreflines[0]) eq 'ARRAY') {
                        # propagate special items early, before processing lines
                        my @chunkspecials = @{ shift(@chunkreflines) };
                        if (@res and ref($res[-1]) eq 'ARRAY') {
                            push(@{ $res[-1] }, @chunkspecials);
                        } else {
                            push(@res, [ @chunkspecials ]);
                        }
                    }
                    if (@chunkreflines > 1) {
                        # case: many lines
                        my $indent;
                        my $before_has_content = $before !~ m{^\s*$};
                        if ($before_has_content) {
                            # an escaped '<<' or '>>' is 2 columns wide
                            ($indent = $before) =~ s,\xee\x82[\xab\xbb],  ,g;
                            $indent =~ s,[^\s], ,g;
                        } else {
                            $indent = $before;
                        }
                        my $first = shift(@chunkreflines);
                        my $last = pop(@chunkreflines);
                        if ($before_has_content or length($first)) {
                            push(@res, $before . $first);
                        } else {
                            push(@res, "");
                        }
                        for (@chunkreflines) {
                            if (ref($_)) {
                                # deal with special items later
                                push(@res, $_);
                            } elsif (length($_)) {
                                push(@res, $indent . $_);
                            } else {
                                # no need to indent an empty line
                                push(@res, "");
                            }
                        }
                        if (length($after)) {
                            $line_new = $indent . $last . $after;
                        } elsif (length($last)) {
                            push(@res, $indent . $last);
                        } else {
                            # no need to indent an empty line
                            push(@res, "");
                        }
                    } else {
                        # case: just one line
                        if (length($after)) {
                            $acc .= $before . $chunkreflines[0];
                            $line_new = $after;
                        } else {
                            my $before_has_content = $before !~ m{^\s*$};
                            if ($before_has_content or length($chunkreflines[0])) {
                                push(@res, $acc . $before . $chunkreflines[0]);
                            } else {
                                push(@res, $acc);
                            }
                            last;
                        }
                    }
                    if (defined($line_new)) {
                        $line = $line_new;
                        next;
                    }
                } else {
                    $carp_or_croak->("WARNING: Code chunk <<${chunkref}>>" .
                        " does not exist (at ${fname}:${lnum}).");
                }
            } else {
                push(@res, $acc . $line);
            }
            last;
        }
    }
    $being_extracted{$chunk}--;
    return @res;
}
sub read_file {
    local @ARGV = @_;
    my $chunk = undef;
    while (my $line = <>) {
        chomp($line);
        if ($line =~ m{^ << (.+?) >>= \s* $}x) {
            $chunk = $1;
            if (!$chunks_options{$chunk}) {
                $chunks_options{$chunk} = {
                    nchunks => 0,
                    nextractions => 0,
                    first_fname => $ARGV,
                    first_lnum => int($.)
                };
            }
            $chunks_options{$chunk}->{nchunks}++;
        } elsif (defined($chunk)) {
            if ($line =~ m{^ \@ (?: $ | \s) }x) {
                $chunk = '';
            } else {
                # regular line inside chunk
                $line =~ s,^\@\@,\@,;
                set_many(%chunks, $chunk, $ARGV, int($.), $line);
            }
        }
    }
}
sub line_directive {
    my ($fname, $line) = @_;
    my $ret = $lineformat;
    $ret =~ s/%F/$fname/g;
    $ret =~ s/%L/$line/g;
    $ret =~ s/%N/\n/g;
    return $ret;
}
my @chunks = ();
my @files = ();
my $list_all = 0;
my $no_op = 0;
my $dump = 0;
my $load = 0;

while ($_ = shift(@ARGV)) {
    if (/^-L(.*)/) {
        $sync = 1;
        $lineformat = $1 if $1;
    }
    elsif (/^-R(.+)/)         { push(@chunks, $1) }
    elsif (/^-(v|-version)$/) { version(); exit(0) }
    elsif (/^--list-all$/)   { $list_all = 1 }
    elsif (/^--list-roots$/) { $list_roots = 1 }
    elsif (/^--no-op$/)      { $no_op = 1 }
    elsif (/^--dump=(.+)$/) { $dump = $1 }
    elsif (/^--dump$/)      { $dump = shift(@ARGV) }
    elsif (/^--load=(.+)$/) { $load = $1 }
    elsif (/^--load$/)      { $load = shift(@ARGV) }
    elsif (/^--error$/) { $carp_or_croak = \&Carp::croak; }
    elsif (/^-filter$/) { shift(@ARGV) }
    elsif (/^(-.+)$/) { usage($1); exit(1) }
    else { push(@files, $_) }
}

if ($dump eq '-') {
    if ($list_all or $list_roots or @chunks) {
        Carp::croak("ERROR: Cannot write to stdout due to output ambiguity.");
    }
    $no_op = 1;
}

if ($load) {
    require Storable;
    Storable->import(qw{lock_retrieve fd_retrieve});
    my $state;
    if ($load eq '-') {
        if (-t STDIN) {
            Carp::croak("ERROR: Will not load binary data from a terminal.");
        } else {
            $state = fd_retrieve(*STDIN);
        }
    } elsif (-f $load) {
        $state = lock_retrieve($load);
    } else {
        Carp::croak("ERROR: State file does not exist.");
    }
    %chunks_options = %{ $state->[0] };
    %chunks = %{ $state->[1] };
}

if ($load ne '-' and not @files) {
    push(@files, '-');
}
read_file($_) for @files;

if ($dump) {
    require Storable;
    Storable->import(qw{lock_store store_fd});
    my $state = [\%chunks_options, \%chunks];
    if ($dump eq '-') {
        if (-t STDOUT) {
            Carp::croak("ERROR: Will not dump binary data to a terminal.");
        } else {
            store_fd($state, \*STDOUT);
        }
    } else {
        lock_store($state, $dump);
    }
}

if ($no_op) {
    # useful for documentation chunks validation and set when dumping to
    # stdout
} elsif ($list_all) {
    print("<<${_}>>") for sort(keys(%chunks_options));
} elsif ($list_roots) {
    my @all_chunks = sort(keys(%chunks_options));
    # first pass, extract all chunks
    for my $chunk (@all_chunks) {
        my ($first_fname, $first_lnum) = get_many($chunks{$chunk});
        unless ($first_fname) {
            $first_fname = $chunks_options{$chunk}->{first_fname};
            $first_lnum = $chunks_options{$chunk}->{first_lnum};
        }
        extract('', $first_fname, $first_lnum, $chunk);
    }
    # second pass, report
    for my $chunk (@all_chunks) {
        my $opts = $chunks_options{$chunk};
        if ($opts->{nextractions} == 1) {
            print("<<${chunk}>>\n");
        }
    }
} else {
    if (not @chunks) {
        push(@chunks, '*');
    }
    for my $chunk (@chunks) {
        if (!$chunks_options{$chunk}) {
            Carp::croak("ERROR: The root chunk <<${chunk}>> was" .
                " not defined.");
        }
    }
    for my $chunk (@chunks) {
        @outputlines = ();
        my ($first_fname, $first_lnum) = get_many($chunks{$chunk});
        unless ($first_fname) {
            $first_fname = $chunks_options{$chunk}->{first_fname};
            $first_lnum = $chunks_options{$chunk}->{first_lnum};
        }
        for my $item (extract('', $first_fname, $first_lnum, $chunk)) {
            if (ref($item) eq 'ARRAY') {
                push(@outputlines, line_directive($_->[1], $_->[2]))
                    for @{ $item };
            } else {
                push(@outputlines, $item);
            }
        }
        {
            my $name = $chunk;
            my $input = join(qq{\n}, @outputlines);
            $input =~ s,^[ \t]*#.*\n,,mg; # remove comments
            my @args = sort(normalize_args($input));
            print qq{<<set ${name}>>=};
            for my $arg (@args) {
                print qq{set -- \042\$\@\042 $arg;};
            }
            print qq{<<push ${name}>>=};
            for my $arg (@args) {
                $arg =~ s,^\047|\047$,,g;
                print qq{push(\@\$listref, q{$arg});};
            }
        }
    }
}
