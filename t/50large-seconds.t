use strict;
use warnings;

use Config;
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

done_testing();
