package DateTime::PP;

use strict;
use warnings;

our $VERSION = '1.72';

## no critic (Variables::ProhibitPackageVars)
$DateTime::IsPurePerl = 1;
## use critic

my @MonthLengths = ( 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 );

my @LeapYearMonthLengths = @MonthLengths;
$LeapYearMonthLengths[1]++;

my @EndOfLastMonthDayOfYear;
{
    my $x = 0;
    foreach my $length (@MonthLengths) {
        push @EndOfLastMonthDayOfYear, $x;
        $x += $length;
    }
}

my @EndOfLastMonthDayOfLeapYear = @EndOfLastMonthDayOfYear;
$EndOfLastMonthDayOfLeapYear[$_]++ for 2 .. 11;

# These are the largest values that _ymd2rd accepts. They are chosen so that none of the math in
# that function can overflow. A year is a bit more than 365 days, so years up to the largest
# integer divided by 400 use at most 92% of the range of an integer as days. That leaves room for
# the day. The month limit only has to keep the month math itself from overflowing, because we
# check the year again after the month has been folded into it. It is large enough to get from
# the lowest year we support to the highest by adding months.
my ( $MaxYear, $MaxMonth, $MaxDay );
{
    my $max_int = ~0 >> 1;

    use integer;
    $MaxYear  = $max_int / 400;
    $MaxMonth = $max_int / 16;
    $MaxDay   = $max_int / 32;
}

## no critic (Subroutines::ProhibitUnusedPrivateSubroutines)
sub _time_as_seconds {
    shift;
    my ( $hour, $min, $sec ) = @_;

    $hour ||= 0;
    $min  ||= 0;
    $sec  ||= 0;

    my $secs = $hour * 3600 + $min * 60 + $sec;
    return $secs;
}

sub _rd2ymd {
    my $class = shift;

    use integer;
    my $d  = shift;
    my $rd = $d;

    my ( $c, $y, $m );

    # We take out all the whole 400 year cycles first, so that $d is small for the rest of the
    # math. The math below multiplies $d by 4 and by 12, which overflows for large values if we do
    # not do this, and that gives us a nonsense date.
    my $yadj = $d / 146097;
    $d = $d % 146097;

    # We need the division to round down, but under "use integer" it may truncate towards zero.
    if ( $d < 0 ) {
        $yadj--;
        $d += 146097;
    }

    # add 306 days to make relative to Mar 1, 0
    $d += 306;

    $c = ( $d * 4 - 1 )
        / 146097;    # calc # of centuries $d is after 29 Feb of yr 0
    $d -= $c * 146097 / 4;         # (4 centuries = 146097 days)
    $y = ( $d * 4 - 1 ) / 1461;    # calc number of years into the century,
    $d -= $y * 1461 / 4;           # again March-based (4 yrs =~ 146[01] days)
    $m = ( $d * 12 + 1093 )
        / 367;    # get the month (3..14 represent March through
    $d -= ( $m * 367 - 1094 ) / 12;    # February of following year)
    $y += $c * 100 + $yadj * 400;      # get the real year, which is off by
                                       # one if month is January or February

    if ( $m > 12 ) {
        ++$y;
        $m -= 12;
    }

    if ( $_[0] ) {

        # We take the remainder before we do anything else with $rd, because adding to it first
        # overflows for the largest day numbers. Under "use integer" the remainder can be
        # negative.
        my $dow = $rd % 7;
        $dow += 7 if $dow <= 0;

        my $doy = $class->_end_of_last_month_day_of_year( $y, $m );

        $doy += $d;

        my $quarter;
        {
            no integer;
            $quarter = int( ( 1 / 3.1 ) * $m ) + 1;
        }

        my $qm = ( 3 * $quarter ) - 2;

        my $doq
            = ( $doy - $class->_end_of_last_month_day_of_year( $y, $qm ) );

        return ( $y, $m, $d, $dow, $doy, $quarter, $doq );
    }

    return ( $y, $m, $d );
}

sub _ymd2rd {
    shift;    # ignore class

    use integer;
    my ( $y, $m, $d ) = @_;
    my $adj;

    # Outside of these limits the math below overflows and gives us a nonsense date.
    _check_in_range( 'Year',  $y, $MaxYear );
    _check_in_range( 'Month', $m, $MaxMonth );
    _check_in_range( 'Day',   $d, $MaxDay );

    # make month in range 3..14 (treat Jan & Feb as months 13..14 of
    # prev year)
    if ( $m <= 2 ) {
        $y -= ( $adj = ( 14 - $m ) / 12 );
        $m += 12 * $adj;
    }
    elsif ( $m > 14 ) {
        $y += ( $adj = ( $m - 3 ) / 12 );
        $m -= 12 * $adj;
    }

    # The month can move the year, so we have to check the year again. We allow one more year
    # here because January and February are treated as the last months of the year before.
    # Without that, we would reject those two months in the lowest year we support. At the other
    # end, date math asks for day 0 of the month after December of the highest year, to find the
    # last day of December. This means we accept a few months outside of the supported years. The
    # math is still safe for those, and DateTime->new rejects them.
    #
    # The error message gives the range of years we support, and not the wider range that this
    # check allows, because the wider range is a detail of how this function is used.
    _check_in_range( 'Year', $y, $MaxYear + 1, $MaxYear );

    # make year positive (oh, for a use integer 'sane_div'!)
    if ( $y < 0 ) {
        $d -= 146097 * ( $adj = ( 399 - $y ) / 400 );
        $y += 400 * $adj;
    }

    # add: day of month, days of previous 0-11 month period that began
    # w/March, days of previous 0-399 year period that began w/March
    # of a 400-multiple year), days of any 400-year periods before
    # that, and finally subtract 306 days to adjust from Mar 1, year
    # 0-relative to Jan 1, year 1-relative (whew)

    $d
        += ( $m * 367 - 1094 ) / 12
        + $y % 100 * 1461 / 4
        + ( $y / 100 * 36524 + $y / 400 )
        - 306;
}

sub _check_in_range {
    my ( $name, $value, $max, $max_for_message ) = @_;

    # An undefined value is treated as 0 by the math in the caller, as it always was. We return
    # early so that the checks here do not add warnings about it.
    return unless defined $value;

    # The value may be a floating point number. When Perl compares that to an integer it may
    # round the integer, so this first check is not exact. All it has to do is make sure that the
    # value fits in an integer. Then we turn it into one and compare integers, which is exact.
    if ( $value <= $max && $value >= -$max ) {
        my $int = do {
            use integer;
            $value + 0;
        };

        return if $int <= $max && $int >= -$max;
    }

    my $range = defined $max_for_message ? $max_for_message : $max;

    # The message includes the range so that the caller can see what the limits are. They depend
    # on the size of an integer, so they are not the same on every perl.
    require Carp;
    Carp::croak(
        "$name $value is out of the range that DateTime supports (-$range to $range)"
    );
}

sub _seconds_as_components {
    shift;
    my $secs     = shift;
    my $utc_secs = shift;
    my $modifier = shift || 0;

    use integer;

    $secs -= $modifier;

    my $hour = $secs / 3600;
    $secs -= $hour * 3600;

    my $minute = $secs / 60;

    my $second = $secs - ( $minute * 60 );

    if ( $utc_secs && $utc_secs >= 86400 ) {

        # there is no such thing as +3 or more leap seconds!
        die "Invalid UTC RD seconds value: $utc_secs"
            if $utc_secs > 86401;

        $second += $utc_secs - 86400 + 60;

        $minute = 59;

        $hour--;
        $hour = 23 if $hour < 0;
    }

    return ( $hour, $minute, $second );
}

sub _end_of_last_month_day_of_year {
    my $class = shift;

    my ( $y, $m ) = @_;
    $m--;
    return (
          $class->_is_leap_year($y)
        ? $EndOfLastMonthDayOfLeapYear[$m]
        : $EndOfLastMonthDayOfYear[$m]
    );
}

sub _is_leap_year {
    shift;
    my $year = shift;

    # According to Bjorn Tackmann, this line prevents an infinite loop
    # when running the tests under Qemu. I cannot reproduce this on
    # Ubuntu or with Strawberry Perl on Win2K.
    return 0
        if $year == DateTime::INFINITY() || $year == DateTime::NEG_INFINITY();
    return 0 if $year % 4;
    return 1 if $year % 100;
    return 0 if $year % 400;

    return 1;
}

sub _day_length { DateTime::LeapSecond::day_length( $_[1] ) }

sub _accumulated_leap_seconds { DateTime::LeapSecond::leap_seconds( $_[1] ) }

my @subs = qw(
    _time_as_seconds
    _rd2ymd
    _ymd2rd
    _seconds_as_components
    _end_of_last_month_day_of_year
    _is_leap_year
    _day_length
    _accumulated_leap_seconds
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

# This is down here so that _ymd2rd is available when it loads,
# because it will load DateTime::LeapSecond, which needs
# DateTime->_ymd2rd to be available when it is loading
require DateTime::PPExtra;

1;
