use strict;
use warnings;

use Config;
use Test::Fatal;
use Test::More;
use Time::HiRes qw( time );

use DateTime;

# The XS code used to normalize seconds by walking one day at a time, so the time taken grew with
# the number of seconds added. A value like the ones below took many seconds or minutes. We check
# the elapsed time rather than using alarm() because Perl cannot deliver a signal while the XS code
# is running.
SKIP:
{
    skip 'These tests require a perl with 64-bit integers', 6
        unless $Config{ivsize} >= 8;

    my $days = 10_000_000_000;

    for my $sign ( 1, -1 ) {
        my $dt = DateTime->new( year => 2020, time_zone => 'UTC' );
        my ( $start_days, $start_secs ) = $dt->utc_rd_values;

        my $start = time();
        $dt->add( seconds => $sign * $days * 86400 );
        my $elapsed = time() - $start;

        cmp_ok(
            $elapsed, '<', 5,
            "adding $sign * $days days as seconds is fast"
        );

        # All 27 leap seconds come before 2020, so going back across all of them leaves us 27
        # seconds later in the day than where we started. If a new leap second is added then
        # these numbers will need to change.
        my $leaps = $sign == 1 ? 0 : 27;
        is_deeply(
            [ ( $dt->utc_rd_values )[ 0, 1 ] ],
            [ $start_days + $sign * $days, $start_secs + $leaps ],
            "adding $sign * $days days as seconds gives the right day and second"
        );
    }

    # Values this close to the smallest 64-bit integer used to overflow during normalization. The
    # expected numbers come from dividing with arbitrary precision integers and rounding down. The
    # second of the day is 27 higher with leap seconds because we go back across all of them. As
    # above, a new leap second will change that number.
    my $near_min = -9_223_372_036_854_775_807 + 9;
    for my $test (
        [ _normalize_tai_seconds  => 30602 ],
        [ _normalize_leap_seconds => 30629 ],
    ) {
        my ( $method, $expect_secs ) = @{$test};

        # This is 2020-01-01.
        my ( $d, $s ) = ( 737425, $near_min );
        DateTime->$method( $d, $s );
        is_deeply(
            [ $d,                   $s ],
            [ -106_751_990_429_876, $expect_secs ],
            "$method gives the right answer for seconds near the smallest integer"
        );
    }
}

{
    my $dt = DateTime->new( year => 2020, time_zone => 'UTC' );
    my ($start_days) = $dt->utc_rd_values;

    # This goes back to 1960, which is before the first leap second.
    $dt->subtract( seconds => ( 21900 * 86400 ) + 5 );
    is_deeply(
        [ ( $dt->utc_rd_values )[ 0, 1 ] ],
        [ $start_days - 21900, 22 ],
        'subtracting 60 years of seconds accounts for all the leap seconds'
    );

    $dt->add( seconds => ( 21900 * 86400 ) + 5 );
    is_deeply(
        [ ( $dt->utc_rd_values )[ 0, 1 ] ],
        [ $start_days, 0 ],
        'adding the same number of seconds takes us back to where we started'
    );
}

{
    # A leap second happened at the end of this day.
    my $dt = DateTime->new(
        year      => 2016, month => 12, day => 31,
        time_zone => 'UTC'
    );
    my ($start_days) = $dt->utc_rd_values;

    $dt->add( seconds => 86400 );
    is_deeply(
        [ ( $dt->utc_rd_values )[ 0, 1 ] ],
        [ $start_days, 86400 ],
        'adding 86400 seconds on a day with a leap second lands on the leap second'
    );

    $dt->add( seconds => 86400 * 3 );
    is_deeply(
        [ ( $dt->utc_rd_values )[ 0, 1 ] ],
        [ $start_days + 3, 86399 ],
        'adding whole days of seconds after the leap second stays one second behind'
    );

    $dt->subtract( seconds => ( 86400 * 4 ) );
    is_deeply(
        [ ( $dt->utc_rd_values )[ 0, 1 ] ],
        [ $start_days, 0 ],
        'subtracting the seconds takes us back across the leap second'
    );
}

my $max_int = ~0 >> 1;
my $min_int = -$max_int - 1;

# This is far too large to fit in an integer on any Perl.
my $too_large_for_int = 1e30;

# The error messages give the range that the amount is not in, in the same unit as the amount. This
# has the range for each unit, quoted for use in a regex.
my $max_minutes = do { use integer; $max_int / 60 };
my %range       = (
    seconds => quotemeta("(the range is $min_int to $max_int)"),
    minutes => quotemeta("(the range is -$max_minutes to $max_minutes)"),
);

# A number of seconds that does not fit in an integer used to be quietly converted to some other
# integer, which gave a wrong datetime. For example, adding 1e30 seconds went back one second.
for my $test (
    [ seconds => $too_large_for_int ],
    [ seconds => -$too_large_for_int ],
    [ minutes => $too_large_for_int ],
    [ minutes => -$too_large_for_int ],

    # This fits in an integer on its own, but not once it is turned into seconds.
    [ minutes => $max_int ],
) {
    my ( $unit, $value ) = @{$test};

    for my $tz (qw( UTC floating )) {

        # The time of day matters because we add the duration to the seconds since midnight.
        my $dt = DateTime->new(
            year      => 2020,
            hour      => 1,
            time_zone => $tz,
        );
        my @expected = $dt->utc_rd_values;

        like(
            exception { $dt->add( $unit => $value ) },
            qr/number of seconds is too large .+: \Q$value\E $unit $range{$unit} at /,
            "adding $unit => $value to a $tz datetime dies with the value and range in the message"
        );
        is_deeply(
            [ $dt->utc_rd_values ],
            \@expected,
            "the $tz datetime is unchanged after failing to add $unit => $value"
        );
    }
}

SKIP:
{
    skip 'These tests require a perl with 64-bit integers', 13
        unless $Config{ivsize} >= 8;

    my $dt = DateTime->new( year => 2020, time_zone => 'UTC' );
    is(
        exception { $dt->add( seconds => $max_int ) },
        undef,
        'adding the largest integer as seconds at midnight lives, since the total still fits'
    );

    $dt = DateTime->new( year => 2020, second => 1, time_zone => 'UTC' );
    like(
        exception { $dt->add( seconds => $max_int ) },
        qr/number of seconds is too large .+: a total of 9223372036854775808 seconds $range{seconds} at /,
        'adding the largest integer as seconds one second after midnight dies and reports the total'
    );

    $dt = DateTime->new( year => 2020, time_zone => 'UTC' );
    is(
        exception { $dt->add( seconds => $min_int ) },
        undef,
        'adding the smallest integer as seconds at midnight lives'
    );

    # Nanoseconds can carry one second over into the seconds after we have added the seconds, so
    # with nanoseconds the total has to stay one away from the largest and smallest integers. A
    # duration works out its seconds and nanoseconds with floating point math, so we need a
    # seconds value that a floating point number can hold exactly. The largest such value below
    # the largest integer is 2**63 - 1024, and we make up the rest with the time of day.
    my $largest_float_below_max_int = 9_223_372_036_854_774_784;
    my $seconds_left_to_max         = $max_int - $largest_float_below_max_int;
    my $seconds_one_short           = $seconds_left_to_max - 1;

    # The range in the error message leaves that room of one second at each end.
    my $range_with_nanoseconds = quotemeta(
        sprintf( '(the range is %d to %d)', $min_int + 1, $max_int - 1 ) );

    $dt = DateTime->new(
        year      => 2020,
        minute    => int( $seconds_left_to_max / 60 ),
        second    => $seconds_left_to_max % 60,
        time_zone => 'UTC'
    );
    like(
        exception {
            $dt->add(
                seconds     => $largest_float_below_max_int,
                nanoseconds => 1
            )
        },
        qr/number of seconds is too large .+: a total of \Q$max_int\E seconds plus nanoseconds $range_with_nanoseconds at /,
        'adding seconds that reach the largest integer dies when there are nanoseconds too'
    );

    $dt = DateTime->new(
        year      => 2020,
        minute    => int( $seconds_one_short / 60 ),
        second    => $seconds_one_short % 60,
        time_zone => 'UTC'
    );
    is(
        exception {
            $dt->add(
                seconds     => $largest_float_below_max_int,
                nanoseconds => 1
            )
        },
        undef,
        'adding seconds that stop one short of the largest integer lives with nanoseconds'
    );

    $dt = DateTime->new( year => 2020, time_zone => 'UTC' );
    like(
        exception { $dt->add( seconds => $min_int, nanoseconds => -1 ) },
        qr/number of seconds is too large .+: a total of \Q$min_int\E seconds plus nanoseconds $range_with_nanoseconds at /,
        'adding seconds that reach the smallest integer dies when there are nanoseconds too'
    );

    # This is the largest number of minutes that fits in an integer as seconds. Anything a little
    # past that used to be turned into some other integer when it was multiplied by 60. We need
    # integer division here because floating point division would round the result.
    my $too_many_minutes = $max_minutes + 1;

    for my $minutes ( $too_many_minutes, -$too_many_minutes ) {
        $dt = DateTime->new( year => 2020, time_zone => 'UTC' );
        like(
            exception { $dt->add( minutes => $minutes ) },
            qr/number of seconds is too large .+: \Q$minutes\E minutes $range{minutes} at /,
            "adding $minutes minutes dies with the value and range in the message"
        );
    }

    for my $minutes ( $max_minutes, -$max_minutes ) {
        $dt = DateTime->new( year => 2020, time_zone => 'UTC' );
        is(
            exception { $dt->add( minutes => $minutes ) },
            undef,
            "adding $minutes minutes lives"
        );
    }

    # A large number written as a floating point number used to be added with floating point
    # math, which rounded away the time of day.
    for my $test (
        {
            unit     => 'seconds',
            as_float => 1e18,
            as_int   => 1_000_000_000_000_000_000,
        },
        {
            unit     => 'minutes',
            as_float => 1.5e16,
            as_int   => 15_000_000_000_000_000,
        },
    ) {
        my ( $unit, $float, $int ) = @{$test}{qw( unit as_float as_int )};

        my @dts = map {
            DateTime->new(
                year      => 2020, hour => 1, second => 1,
                time_zone => 'floating'
            )
        } 1 .. 2;
        $dts[0]->add( $unit => $float );
        $dts[1]->add( $unit => $int );

        is_deeply(
            [ $dts[0]->utc_rd_values ],
            [ $dts[1]->utc_rd_values ],
            "adding $unit => $float as a floating point number matches adding it as an integer"
        );
    }

    # This is the first floating point number below the smallest integer.
    my $float_below_min_int = -2**63 - 2048;

    $dt = DateTime->new( year => 2020, hour => 1, time_zone => 'UTC' );
    like(
        exception { $dt->add( seconds => $float_below_min_int ) },
        qr/number of seconds is too large/,
        'adding a floating point number of seconds below the smallest integer dies'
    );
}

{
    my $dt = DateTime->new(
        year      => 2020, month => 1, day => 31,
        time_zone => 'America/Chicago',
    );
    my $before = $dt->iso8601;
    my @rd     = $dt->utc_rd_values;

    like(
        exception {
            $dt->add( months => 1, days => 3, seconds => $too_large_for_int )
        },
        qr/number of seconds is too large/,
        'adding months, days, and too many seconds dies'
    );
    is(
        $dt->iso8601, $before,
        'the local time is unchanged after the failure'
    );
    is_deeply(
        [ $dt->utc_rd_values ], \@rd,
        'the UTC values are unchanged after the failure'
    );
}

done_testing();
