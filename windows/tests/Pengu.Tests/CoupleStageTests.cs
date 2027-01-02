using Pengu.Core;
using Xunit;

namespace Pengu.Tests;

public class CoupleStageTests
{
    static readonly nint[] One = [10], Two = [10, 20], Three = [10, 20, 30];

    [Fact]
    public void No_partner_when_off_or_on_one_display_without_the_opt_in()
    {
        Assert.Null(CoupleHomes.Plan(Two, 10, null, null, enabled: false, singleScreen: true));
        Assert.Null(CoupleHomes.Plan(One, 10, null, null, enabled: true, singleScreen: false));
        Assert.Null(CoupleHomes.Plan([], 10, null, null, enabled: true, singleScreen: true));
        Assert.Equal(new CoupleHomes(10, 10), CoupleHomes.Plan(One, 10, null, null, true, true));
    }

    [Fact]
    public void Homes_are_kept_while_their_display_exists()
    {
        Assert.Equal(new CoupleHomes(20, 10), CoupleHomes.Plan(Two, 20, null, null, true, false));
        // the primary is visiting (current = 20): its home stays 10
        Assert.Equal(new CoupleHomes(10, 30), CoupleHomes.Plan(Three, 20, 10, 30, true, false));
        // the partner's display is unplugged
        Assert.Equal(new CoupleHomes(10, 20), CoupleHomes.Plan(Two, 10, 10, 30, true, false));
        // one display left: both on it only with the opt-in
        Assert.Equal(new CoupleHomes(10, 10), CoupleHomes.Plan(One, 10, 20, 10, true, true));
        // a second display comes back: they split again
        Assert.Equal(new CoupleHomes(10, 20), CoupleHomes.Plan(Two, 10, 10, 10, true, true));
    }

    [Fact]
    public void A_walker_hops_over_the_other_penguin_or_stops_short()
    {
        var range = new RangeD(0, 1000);
        var leap = CouplePassing.Decide(x: 100, target: 600, otherX: 200, panelWidth: 200, range, directed: false);
        Assert.Equal((PassKind.Leap, 350.0), leap);
        var left = CouplePassing.Decide(600, 100, 500, 200, range, directed: true);
        Assert.Equal((PassKind.Leap, 350.0), left);
        // the stroll would end on top of the other one
        Assert.Equal(PassKind.Stop, CouplePassing.Decide(100, 220, 200, 200, range, false).Kind);
        Assert.Equal(PassKind.None, CouplePassing.Decide(100, 220, 200, 200, range, true).Kind);
        // not in the way: behind, or still far
        Assert.Equal(PassKind.None, CouplePassing.Decide(300, 600, 200, 200, range, false).Kind);
        Assert.Equal(PassKind.None, CouplePassing.Decide(0, 600, 300, 200, range, false).Kind);
        // no room to land
        Assert.Equal(PassKind.None, CouplePassing.Decide(800, 1000, 900, 200, range, true).Kind);
    }
}
