namespace ChampionsLeague.Models;

public class SeasonViewModel
{
    public int SeasonNo { get; set; }
    public string SeasonName { get; set; } = string.Empty;
    public bool IsFinalized { get; set; }
    public int TeamCount { get; set; }
    public int MatchCount { get; set; }
    public int PlayedMatchCount { get; set; }
}

public class SeasonDetailsViewModel
{
    public int SeasonNo { get; set; }
    public string SeasonName { get; set; } = string.Empty;
    public bool IsFinalized { get; set; }

    public List<SeasonTeamViewModel> Teams { get; set; } = new();
    public List<MatchSummaryItem> Matches { get; set; } = new();
    public List<StandingRow> Standings { get; set; } = new();
    public List<CountryQuotaStatusItem> CountryQuotas { get; set; } = new();
}

public class SeasonTeamViewModel
{
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public string CountryName { get; set; } = string.Empty;
    public string StadiumName { get; set; } = string.Empty;
}

public class CountryQuotaStatusItem
{
    public int CountryNo { get; set; }
    public string CountryName { get; set; } = string.Empty;
    public short RequiredQuota { get; set; }
    public int RegisteredTeams { get; set; }
    public bool IsSatisfied => RegisteredTeams >= RequiredQuota;
}
