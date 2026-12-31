use strict;
use warnings;

use Config;
use Test::Fatal;
use Test::More;

use DateTime;

# The largest year we support is the largest integer divided by 400. We need integer division to
# get the exact number.
my $max_int  = ~0 >> 1;
my $max_year = do {
    use integer;
    $max_int / 400;
};

# The error messages give the range that the value is not in. This has the range for each kind of
# value, quoted for use in a regex.
my %range = do {
    use integer;
    my %max = (
        Year  => $max_year,
        Month => $max_int / 16,
        Day   => $max_int / 32,
    );
    map { $_ => quotemeta("(-$max{$_} to $max{$_})") } keys %max;
};

## no critic (Subroutines::ProtectPrivateSubs)

# These call the conversion functions directly so that they run on any perl, whatever its integer
# size. The math in _rd2ymd used to overflow for large day numbers. That gave a month outside of
# 1-12, and the XS code then read past the ends of its tables of month lengths.
for my $rd ( $max_int, $max_int - 1, -$max_int, -$max_int - 1 ) {
    my ( $y, $m, $d, $dow, $doy, $quarter, $doq )
        = DateTime->_rd2ymd( $rd, 1 );

    ok( $m >= 1       && $m <= 12,    "month is 1-12 for RD day $rd" );
    ok( $d >= 1       && $d <= 31,    "day is 1-31 for RD day $rd" );
    ok( $dow >= 1     && $dow <= 7,   "day of week is 1-7 for RD day $rd" );
    ok( $doy >= 1     && $doy <= 366, "day of year is 1-366 for RD day $rd" );
    ok( $quarter >= 1 && $quarter <= 4, "quarter is 1-4 for RD day $rd" );
    ok( $doq >= 1 && $doq <= 92, "day of quarter is 1-92 for RD day $rd" );
}

for my $test (
    [ $max_year,  12, 31 ],
    [ $max_year,  2,  28 ],
    [ $max_year,  1,  1 ],
    [ -$max_year, 12, 31 ],
    [ -$max_year, 3,  1 ],
    [ -$max_year, 1,  1 ],
) {
    my $rd = DateTime->_ymd2rd( @{$test} );
    is_deeply(
        [ DateTime->_rd2ymd($rd) ],
        $test,
        "@{$test} survives a round trip through _ymd2rd and _rd2ymd"
    );
    is(
        DateTime->_ymd2rd( $test->[0], $test->[1], $test->[2] + 1 ),
        $rd + 1,
        "the day after @{$test} is one RD day later"
    );
}

for my $test (
    [ Year  => $max_year + 1,   1,            1 ],
    [ Year  => -$max_year - 1,  12,           31 ],
    [ Year  => $max_int,        1,            1 ],
    [ Year  => -$max_int - 1,   1,            1 ],
    [ Year  => $max_year,       27,           1 ],
    [ Year  => -$max_year,     -11,           1 ],
    [ Month => 2020,           $max_int,      1 ],
    [ Month => 2020,           -$max_int - 1, 1 ],
    [ Day   => 2020,           1,             $max_int ],
    [ Day   => 2020,           1,             -$max_int - 1 ],
) {
    my ( $what, @ymd ) = @{$test};
    like(
        exception { DateTime->_ymd2rd(@ymd) },
        qr/\A$what -?\d+ is out of the range that DateTime supports $range{$what} at /,
        "_ymd2rd dies for @ymd"
    );
}

# A number that is too big for an integer used to be turned into some other integer, such as -1,
# before we looked at it.
for my $test (
    [ Year  =>  1e30,    1,     1 ],
    [ Year  => -1e30,    1,     1 ],
    [ Month =>  2020,    1e30,  1 ],
    [ Month =>  2020,   -1e30,  1 ],
    [ Day   =>  2020,    1,     1e30 ],
    [ Day   =>  2020,    1,    -1e30 ],
    [ Year  => 9**9**9,  1,     1 ],
) {
    my ( $what, @ymd ) = @{$test};
    like(
        exception { DateTime->_ymd2rd(@ymd) },
        qr/\A$what \S+ is out of the range that DateTime supports $range{$what} at /,
        "_ymd2rd dies for @ymd"
    );
}

{
    # How this is formatted as a string depends on the perl. With quadmath it is all digits, with no
    # exponent.
    my $too_large_for_int = 1e30;
    like(
        exception { DateTime->new( year => $too_large_for_int ) },
        qr/Year \Q$too_large_for_int\E is out of the range that DateTime supports $range{Year} at /,
        'new dies for a year that is too big for an integer'
    );

    my $dt     = DateTime->new( year => 2020, time_zone => 'floating' );
    my $before = $dt->iso8601;
    for my $unit (qw( years months )) {
        like(
            exception { $dt->add( $unit => 1e30 ) },
            qr/Month \S+ is out of the range that DateTime supports $range{Month} at /,
            "adding $unit that are too big for an integer dies"
        );
        is( $dt->iso8601, $before, 'the datetime is unchanged after that' );
    }
}

# A string of digits has to be turned into an integer directly. Going through a floating point
# number would lose digits for big values.
for my $year ( $max_year, -$max_year ) {
    is(
        DateTime->_ymd2rd( "$year", '1', '1' ),
        DateTime->_ymd2rd( $year,   1,   1 ),
        "_ymd2rd gives the same answer for year $year as a string and as a number"
    );
}

{
    tie my $year, 'Counter', 2020;
    is_deeply(
        [ map { DateTime->_ymd2rd( $year, 1, 1 ) } 1 .. 3 ],
        [ map { DateTime->_ymd2rd( $_,    1, 1 ) } 2020 .. 2022 ],
        '_ymd2rd reads a tied year once each time it is called'
    );
}

{

    package Counter;

    sub TIESCALAR { my $year = $_[1]; return bless \$year, $_[0] }
    sub FETCH     { return ${ $_[0] }++ }
}

SKIP:
{
    skip 'These tests require a perl with 64-bit integers', 19
        unless $Config{ivsize} >= 8;

    # This year is too big for a floating point number to hold exactly.
    is(
        DateTime->new( year => '10000000000000001' )->ymd,
        '10000000000000001-01-01',
        'a big year given as a string keeps all of its digits'
    );

    is_deeply(
        [ DateTime->_rd2ymd( $max_int, 1 ) ],
        [ 25_252_734_927_766_555, 7, 27, 7, 208, 3, 27 ],
        '_rd2ymd gives the right answer for the largest RD day'
    );
    is_deeply(
        [ DateTime->_rd2ymd( -$max_int - 1, 1 ) ],
        [ -25_252_734_927_766_554, 6, 6, 6, 157, 2, 67 ],
        '_rd2ymd gives the right answer for the smallest RD day'
    );

    # The first two of these are from a bug report. The first is well inside the range we
    # documented before, and the second was the largest year we said we supported.
    for my $year (
         6_400_000_000_000_000,
         12_626_367_463_883_278,
        -12_626_367_463_883_278,
        $max_year,
        -$max_year,
    ) {
        my $dt = DateTime->new(
            year      => $year, month => 12, day => 31,
            time_zone => 'UTC'
        );
        is( $dt->ymd, "$year-12-31", "ymd is right for year $year" );
        is_deeply(
            [ $dt->quarter, $dt->day_of_quarter ],
            [ 4,            92 ],
            "quarter and day of quarter are right for year $year"
        );
    }

    like(
        exception { DateTime->new( year => $max_year + 1 ) },
        qr/Year \d+ is out of the range that DateTime supports $range{Year} at /,
        'new dies for a year past the largest we support'
    );
    like(
        exception { DateTime->new( year => -$max_year - 1 ) },
        qr/Year -\d+ is out of the range that DateTime supports $range{Year} at /,
        'new dies for a year before the smallest we support'
    );

    my $dt     = DateTime->new( year => 2020, time_zone => 'floating' );
    my $before = $dt->iso8601;
    like(
        exception { $dt->add( years => $max_year ) },
        qr/Year \d+ is out of the range that DateTime supports $range{Year} at /,
        'adding years that go past the largest year we support dies'
    );
    is( $dt->iso8601, $before, 'the datetime is unchanged after that' );

    $dt->add( years => $max_year - 2020 );
    is(
        $dt->ymd, "$max_year-01-01",
        'adding years that reach the largest year we support works'
    );

    $dt->subtract( years => 2 * $max_year );
    is(
        $dt->ymd, "-$max_year-01-01",
        'we can go from the largest year to the smallest in one subtraction'
    );
}

done_testing();
