package DateTime::PPExtra;

use strict;
use warnings;

our $VERSION = '1.69';

use DateTime::LeapSecond;

## no critic (Subroutines::ProhibitUnusedPrivateSubroutines)
sub _normalize_tai_seconds {
    return
        if
        grep { $_ == DateTime::INFINITY() || $_ == DateTime::NEG_INFINITY() }
        @_[ 1, 2 ];

    # This must be after checking for infinity, because it breaks in
    # presence of use integer !
    use integer;

    # We need the division to round down, but under "use integer" it may truncate towards zero.
    # Adjusting the remainder like this avoids the overflow we would get for values near the
    # smallest possible integer if we subtracted from the seconds before dividing.
    my $adj = $_[2] / 86400;
    my $rem = $_[2] % 86400;
    if ( $rem < 0 ) {
        $adj--;
        $rem += 86400;
    }

    $_[1] += $adj;

    $_[2] = $rem;
}

sub _normalize_leap_seconds {

    # args: 0 => days, 1 => seconds
    use integer;

    # rough adjust - can adjust many days
    #
    # See the comment in _normalize_tai_seconds for why we do the division this way.
    my $delta_days = $_[2] / 86400;
    my $rem        = $_[2] % 86400;
    if ( $rem < 0 ) {
        $delta_days--;
        $rem += 86400;
    }

    my $new_day = $_[1] + $delta_days;

    $_[2]
        = $rem
        - (   DateTime::LeapSecond::leap_seconds($new_day)
            - DateTime::LeapSecond::leap_seconds( $_[1] ) );
    $_[1] = $new_day;

    # fine adjust - up to 1 day
    my $day_length = DateTime::LeapSecond::day_length($new_day);
    if ( $_[2] >= $day_length ) {
        $_[2] -= $day_length;
        $_[1]++;
    }
    elsif ( $_[2] < 0 ) {
        $day_length = DateTime::LeapSecond::day_length( $new_day - 1 );
        $_[2] += $day_length;
        $_[1]--;
    }
}

my @subs = qw(
    _normalize_tai_seconds
    _normalize_leap_seconds
);

for my $sub (@subs) {
    ## no critic (TestingAndDebugging::ProhibitNoStrict)
    no strict 'refs';

    # DateTime only loads this module when it does not have these subs yet. But other code can
    # load this module by name after the XS code is in place, for example a test that loads
    # every module in the distribution. Then we replace the XS subs, and Perl warns twice for
    # each one.
    ## no critic (TestingAndDebugging::ProhibitNoWarnings)
    no warnings qw( redefine prototype );
    *{ 'DateTime::' . $sub } = __PACKAGE__->can($sub);
}

1;
