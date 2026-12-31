use strict;
use warnings;

use Config;
use Test::More;

use DateTime;

undef $ENV{PERL_DATETIME_DEFAULT_TZ};

#
# This test exercises a bug that occurred when date math did not
# always make sure to update the utc_year attribute of the given
# DateTime.  The sympton was that the time zone future span generation
# would fail because utc_year was less than the span's max_year, so
# span generation wouldn't actually do anything, and it would die with
# "Invalid local time".
#
{

    # Each iteration needs to use a different zone, because if it
    # works once, the generated spans are cached.
    for my $add (
        [ years   => 50, 1,               'America/New_York' ],
        [ days    => 50, 365,             'America/Chicago' ],
        [ minutes => 50, 365 * 1440,      'America/Denver', ],
        [ seconds => 50, 365 * 1440 * 60, 'America/Los_Angeles' ],
        [
            nanoseconds => 50, 365 * 1440 * 60 * 1_000_000_000,
            'America/North_Dakota/Center'
        ],

        [ years   => 750, 1,               'Europe/Paris' ],
        [ days    => 750, 365,             'Europe/London' ],
        [ minutes => 750, 365 * 1440,      'Europe/Brussels', ],
        [ seconds => 750, 365 * 1440 * 60, 'Europe/Vienna' ],
        [
            nanoseconds => 750, 365 * 1440 * 60 * 1_000_000_000,
            'Europe/Prague'
        ],
    ) {
    SKIP:
        {
            # We only support as many seconds as fit in an integer, which is about 68 years with
            # 32-bit integers. Minutes and nanoseconds are turned into seconds.
            skip "$add->[1] years worth of $add->[0] needs 64-bit integers",
                1
                if $Config{ivsize} < 8
                && $add->[1] > 68
                && $add->[0] =~ /minutes|seconds/;

            my $dt = DateTime->now->set( hour => 12 )
                ->set_time_zone( $add->[3] );

            my $new
                = eval { $dt->clone->add( $add->[0], $add->[1] * $add->[2] ) };

            is(
                $@,
                q{},
                "Make sure we can add $add->[1] years worth of $add->[0] in $add->[3] time zone"
            );
        }
    }
}

done_testing();
