namespace ChampionsLeague.Models;

public class PlayerListItem
{
    public int PersonNo { get; set; }
    public string FirstName { get; set; } = string.Empty;
    public string LastName { get; set; } = string.Empty;
    public int NationalityNo { get; set; }
    public string Nationality { get; set; } = string.Empty;
    public int PositionNo { get; set; }
    public string PositionName { get; set; } = string.Empty;
    public short HeightCm { get; set; }
    public string? CurrentTeamName { get; set; }
    public int? CurrentTeamNo { get; set; }
    public int TotalGoals { get; set; }
    public int TotalAssists { get; set; }
    public int MatchesPlayed { get; set; }
}

public class PlayersDirectoryViewModel
{
    public string? Search { get; set; }
    public int? PositionNo { get; set; }
    public List<LookupOption> Positions { get; set; } = new();
    public List<PlayerListItem> Players { get; set; } = new();
}

public class PlayerProfileViewModel
{
    public int PersonNo { get; set; }
    public string FirstName { get; set; } = string.Empty;
    public string LastName { get; set; } = string.Empty;
    public string Nationality { get; set; } = string.Empty;
    public DateTime? DateOfBirth { get; set; }
    public string PositionName { get; set; } = string.Empty;
    public short? HeightCm { get; set; }

    public int TotalAppearances { get; set; }
    public int TotalMinutes { get; set; }
    public int TotalGoals { get; set; }
    public int TotalAssists { get; set; }
    public int YellowCards { get; set; }
    public int RedCards { get; set; }

    public List<PlayerSeasonHistory> SeasonHistory { get; set; } = new();
    public List<PlayerMatchLogItem> MatchLogs { get; set; } = new();
}

public class PlayerSeasonHistory
{
    public int SeasonNo { get; set; }
    public string SeasonName { get; set; } = string.Empty;
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public short ShirtNumber { get; set; }
}

public class PlayerMatchLogItem
{
    public int MatchNo { get; set; }
    public DateTime MatchDatetime { get; set; }
    public string SeasonName { get; set; } = string.Empty;
    public string StageName { get; set; } = string.Empty;
    public string HomeTeamName { get; set; } = string.Empty;
    public string AwayTeamName { get; set; } = string.Empty;
    public int HomeGoals { get; set; }
    public int AwayGoals { get; set; }
    public bool IsStarter { get; set; }
    public short MinutesPlayed { get; set; }
    public short Goals { get; set; }
    public short Assists { get; set; }
}
