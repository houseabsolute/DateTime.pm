use strict;
use warnings;

use Test::Fatal;
use Test::More;

use DateTime;

my $max_int = ~0 >> 1;

# This is the largest number of days that date math accepts.
my $max_days = do {
    use integer;
    $max_int / 400 * 366;
};

# Large numbers of days used to turn into some other number that fits in an integer, and that gave
# us a wrong date.
{
    my $range
        = qr/is out of the range that DateTime supports: .+ days \(the range is -$max_days to $max_days\)/;

    for my $days ( $max_days + 1, $max_int, 1e25, 1e30 ) {
        for my $amount ( $days, -$days ) {
            my $dt = DateTime->new( year => 2020, time_zone => 'UTC' );

            like(
                exception { $dt->add( days => $amount ) },
                qr/^Cannot add or subtract this duration because the number of days $range/,
                "adding $amount days throws an exception"
            );
            is(
                $dt->iso8601, '2020-01-01T00:00:00',
                'the datetime is unchanged after the exception'
            );
        }
    }

    my $dt = DateTime->new( year => 2020 );
    like(
        exception { $dt->add( weeks => 1e30 ) },
        qr/^Cannot add or subtract this duration because the number of days $range/,
        'adding 1e30 weeks throws an exception'
    );
    like(
        exception { $dt->subtract( days => 1e30 ) },
        qr/^Cannot add or subtract this duration because the number of days $range/,
        'subtracting 1e30 days throws an exception'
    );
    like(
        exception { $dt->add( days => $max_days ) },
        qr/^Cannot add or subtract this duration because the total number of days $range/,
        'an exception is thrown when only the total is too large'
    );
    is(
        $dt->iso8601, '2020-01-01T00:00:00',
        'the datetime is unchanged after the exceptions'
    );

    my $object = bless [1e30], 'My::Calendar';
    like(
        exception { DateTime->from_object( object => $object ) },
        qr/^Cannot convert this object because its number of days $range/,
        'from_object throws an exception when the object has too many days'
    );
}

SKIP: {
    skip 'These numbers do not fit in a 32-bit integer', 4
        if $max_int < 2**62;

    # A floating point number cannot hold every integer of this size. We used to add our days to
    # the floating point number, which rounded the result.
    my $dt = DateTime->new( year => 1 )->add( days => 1e17 );
    is(
        ( $dt->utc_rd_values )[0], 100000000000000001,
        'adding 1e17 days is exact'
    );
    is(
        DateTime->new( year => 1, month => 2 )->add( months => 1.2e17 )->ymd,
        '10000000000000001-02-01',
        'adding 1.2e17 months is exact'
    );

    # The number of seconds since year 1 does not fit in an integer for these.
    my $later = $dt->clone->add( seconds => 1 );
    is_deeply(
        { $later->subtract_datetime_absolute($dt)->deltas },
        {
            months  => 0, days        => 0, minutes => 0,
            seconds => 1, nanoseconds => 0,
        },
        'the difference between two datetimes in the far future is exact'
    );

    is(
        DateTime::Duration->new( days => 7 )->multiply(1e17)->delta_days,
        700000000000000000,
        'multiplying a duration by 1e17 is exact'
    );
}

# The nanosecond may be more than one second, but we used to quietly create the wrong datetime when
# it did not fit in an integer.
like(
    exception { DateTime->new( year => 2020, nanosecond => 1e30 ) },
    qr/^Nanosecond \S+ is out of the range that DateTime supports \(0 to $max_int\)/,
    'a nanosecond that does not fit in an integer throws an exception'
);
is(
    DateTime->new( year => 2020, nanosecond => 2_000_000_001 )
        ->strftime('%F %T.%N'),
    '2020-01-01 00:00:02.000000001',
    'a nanosecond that is more than one second and fits in an integer'
);

# Each of these is the seconds and nanoseconds we pass to the constructor and the ones we expect.
for my $test (

    # These used to end up with -1_000_000_000 nanoseconds.
    [  0, -1_000_000_000, -1, 0 ],
    [  0, -3_000_000_000, -3, 0 ],
    [ -1, -1_000_000_000, -2, 0 ],
    [ -2,  1_000_000_000, -1, 0 ],

    # These used to be rounded up to the next second.
    [  100_000_000,    999_999_999,  100_000_000,    999_999_999 ],
    [ -100_000_000,   -999_999_999, -100_000_000,   -999_999_999 ],
    [  4_000_000_000,  999_999_999,  4_000_000_000,  999_999_999 ],
    [ -4_000_000_000,  1,           -3_999_999_999, -999_999_999 ],

    [  0,  1_000_000_000,  1,  0 ],
    [  0, -1,              0, -1 ],
    [  0, -1_000_000_001, -1, -1 ],
    [  1, -1,              0,  999_999_999 ],
    [  1, -1_000_000_000,  0,  0 ],
    [  1, -1_000_000_001,  0, -1 ],
    [  1, -2_000_000_001, -1, -1 ],
    [ -1,  1,              0, -999_999_999 ],
    [ -1,  1_000_000_001,  0,  1 ],
    [ -1,  2_000_000_001,  1,  1 ],
) {
    my ( $sec, $nano, @expect ) = @{$test};
    my $dur
        = DateTime::Duration->new( seconds => $sec, nanoseconds => $nano );
    is_deeply(
        [ $dur->delta_seconds, $dur->delta_nanoseconds ],
        \@expect,
        "duration with $sec seconds and $nano nanoseconds"
    );
}

{
    my @warnings;
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    DateTime::Duration->new( seconds =>  1e20, nanoseconds => -1 );
    DateTime::Duration->new( seconds => -1e20, nanoseconds =>  1 );
    is_deeply(
        \@warnings, [],
        'no warnings from a duration with too many seconds to be exact'
    );
}

is(
    DateTime->new( year => 2020 )
        ->add( nanoseconds => -1_000_000_000 )
        ->strftime('%F %T.%N'),
    '2019-12-31 23:59:59.000000000',
    'adding -1_000_000_000 nanoseconds'
);

{
    my $dt1 = DateTime->new( year => 2020, time_zone => 'UTC' );
    my $dt2
        = $dt1->clone->add( days => 1_000 )->set( nanosecond => 999_999_999 );
    is(
        $dt1->clone->add_duration( $dt2->subtract_datetime_absolute($dt1) )
            ->strftime('%F %T.%N'),
        $dt2->strftime('%F %T.%N'),
        'adding the absolute difference gives the later datetime'
    );
}

# The difference between the Julian days of these is a tiny bit less than 3297.
{
    my $dt1 = DateTime->new(
        year   => 1900,
        hour   => 15,
        minute => 24,
        second => 25,
    );
    my $dt2 = $dt1->clone->add( days => 3_297 );
    is(
        $dt2->delta_ms($dt1)->in_units('hours'), 3_297 * 24,
        'delta_ms does not lose a day'
    );

    $dt2->subtract( nanoseconds => 1 );
    is(
        $dt2->delta_ms($dt1)->in_units('hours'), 3_297 * 24 - 1,
        'delta_ms does not count a day that is one nanosecond too short'
    );
    is(
        $dt1->delta_ms($dt2)->in_units('hours'), 3_297 * 24 - 1,
        'delta_ms gives the same result with the datetimes swapped'
    );
}

done_testing();

## no critic (Modules::ProhibitMultiplePackages)
package My::Calendar;

sub utc_rd_values { return ( $_[0][0], 0, 0 ) }
