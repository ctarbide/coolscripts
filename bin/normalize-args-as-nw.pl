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
my ($input, $name, @names, %args) = (do {local $/; <>}, q{?});
while (length $input) {
    my ($before, $name_after, $after) = split m{^[ \t]*#name[ \t]+(.*)\n}mg, $input, 2;
    if (length $before) {
        push @names, $name;
        $before =~ s,^[ \t]*#.*\n,,mg; # remove comments
        $args{$name} = [ normalize_args $before ];
    }
    last unless defined $after; # didn't advance
    $name = $name_after;
    $input = $after;
}
for my $name (sort @names) {
    if (defined $args{$name} and @{ $args{$name} }) {
        my @args = sort @{ $args{$name} };
        print qq{<<set ${name}>>=};
        for my $arg (@args) {
            print qq{set -- \042\$\@\042 $arg;};
        }
        print qq{<<push ${name}>>=};
        for my $arg (@args) {
            $arg =~ s,^\047|\047$,,g;
            print qq{push(\@\$listref, q{$arg});};
        }
    } else {
        print qq{<<set ${name}>>=\n};
        print qq{<<push ${name}>>=\n};
    }
}
