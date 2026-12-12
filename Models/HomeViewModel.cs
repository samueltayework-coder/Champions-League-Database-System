namespace ChampionsLeague.Models;

public class HomeViewModel
{
    public string ActiveSeasonName { get; set; } = "2026-2027";
    public int ActiveSeasonNo { get; set; } = 1;
    public MatchSummaryItem? FeaturedUpcomingMatch { get; set; }
    public List<MatchSummaryItem> TickerMatches { get; set; } = new();
    public List<MatchSummaryItem> RecentResults { get; set; } = new();
    public List<MatchSummaryItem> UpcomingFixtures { get; set; } = new();
    public List<StandingRow> TopStandings { get; set; } = new();
    public List<TopScorerRow> TopScorers { get; set; } = new();
    public List<TopAssisterRow> TopAssisters { get; set; } = new();
}
