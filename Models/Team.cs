namespace ChampionsLeague.Models;

public class Team
{
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public int StadiumNo { get; set; }
    public string StadiumName { get; set; } = string.Empty;
    public int StadiumCapacity { get; set; }
    public int CountryNo { get; set; }
    public string CountryName { get; set; } = string.Empty;
    public bool IsUefaMember { get; set; }
}

public class TeamDetailsViewModel
{
    public Team Team { get; set; } = new();
    public List<CoachInfo> Coaches { get; set; } = new();
    public List<SeasonOption> Seasons { get; set; } = new();
    public List<MatchSummaryItem> RecentMatches { get; set; } = new();
    public int TotalMatchesPlayed { get; set; }
    public int Wins { get; set; }
    public int Draws { get; set; }
    public int Losses { get; set; }
    public int GoalsScored { get; set; }
    public int GoalsConceded { get; set; }
}

public class CoachInfo
{
    public int PersonNo { get; set; }
    public string FullName { get; set; } = string.Empty;
    public string Nationality { get; set; } = string.Empty;
    public string CoachRole { get; set; } = string.Empty;
    public string LicenseLevel { get; set; } = string.Empty;
}
