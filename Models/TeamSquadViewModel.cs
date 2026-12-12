namespace ChampionsLeague.Models;

public class TeamSquadViewModel
{
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public string CountryName { get; set; } = string.Empty;
    public string StadiumName { get; set; } = string.Empty;

    public int? SelectedSeasonNo { get; set; }

    public List<SeasonOption> Seasons { get; set; } = new();
    public List<SquadPlayer> Players { get; set; } = new();
}

public class SeasonOption
{
    public int SeasonNo { get; set; }
    public string SeasonName { get; set; } = string.Empty;
    public bool IsFinalized { get; set; }
}

public class SquadPlayer
{
    public int PersonNo { get; set; }
    public string FirstName { get; set; } = string.Empty;
    public string LastName { get; set; } = string.Empty;
    public string Nationality { get; set; } = string.Empty;
    public string PositionName { get; set; } = string.Empty;
    public short ShirtNumber { get; set; }
    public short? HeightCm { get; set; }
    public DateTime? DateOfBirth { get; set; }
    public int SeasonGoals { get; set; }
    public int SeasonAssists { get; set; }
}
