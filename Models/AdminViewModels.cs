namespace ChampionsLeague.Models;

public class LookupOption
{
    public int Id { get; set; }
    public string Name { get; set; } = string.Empty;
    public string? Extra { get; set; }
    public bool Flag { get; set; }
}

public class AdminDashboardViewModel
{
    public int SeasonsCount { get; set; }
    public int TeamsCount { get; set; }
    public int PlayersCount { get; set; }
    public int CoachesCount { get; set; }
    public int RefereesCount { get; set; }
    public int FansCount { get; set; }
    public int MatchesCount { get; set; }
    public int GoalsCount { get; set; }
    public int CardsCount { get; set; }
    public int TicketsCount { get; set; }
    public int StagesCount { get; set; }

    public List<SeasonViewModel> Seasons { get; set; } = new();
    public List<MatchSummaryItem> RecentMatches { get; set; } = new();
    public List<TicketItemViewModel> RecentTickets { get; set; } = new();
}

public class AdminTeamsViewModel
{
    public int? SelectedSeasonNo { get; set; }
    public string SelectedSeasonName { get; set; } = string.Empty;
    public List<SeasonOption> Seasons { get; set; } = new();
    public List<Team> Teams { get; set; } = new();
    public List<StadiumAdminItem> Stadiums { get; set; } = new();
    public List<LookupOption> Countries { get; set; } = new(); // Flag = is_uefa_member
}

public class StadiumAdminItem
{
    public int StadiumNo { get; set; }
    public string StadiumName { get; set; } = string.Empty;
    public int Capacity { get; set; }
    public int CountryNo { get; set; }
    public string CountryName { get; set; } = string.Empty;
}

public class AdminSeasonsViewModel
{
    public List<SeasonViewModel> Seasons { get; set; } = new();
    public int? SelectedSeasonNo { get; set; }
    public SeasonViewModel? SelectedSeason { get; set; }
    public List<SeasonTeamViewModel> RegisteredTeams { get; set; } = new();
    public List<Team> AvailableTeams { get; set; } = new();
    public List<CountryQuotaStatusItem> CountryQuotas { get; set; } = new();
    public int TotalQuotaSum { get; set; }
    public List<LookupOption> Countries { get; set; } = new();
    public List<StadiumAdminItem> Stadiums { get; set; } = new();
    public List<LookupOption> Stages { get; set; } = new();
}

public class AdminPeopleViewModel
{
    public int? SelectedSeasonNo { get; set; }
    public string SelectedSeasonName { get; set; } = string.Empty;
    public List<Team> SeasonTeams { get; set; } = new();
    public List<PlayerListItem> Players { get; set; } = new();
    public List<PlayerListItem> AllPlayers { get; set; } = new();
    public List<SeasonPlayerAdminRow> SeasonPlayers { get; set; } = new();
    public List<CoachAdminRow> Coaches { get; set; } = new();
    public List<RefereeAdminRow> Referees { get; set; } = new();
    public List<LookupOption> Countries { get; set; } = new();
    public List<LookupOption> Positions { get; set; } = new();
    public List<SeasonOption> Seasons { get; set; } = new();
    public List<Team> Teams { get; set; } = new();
}

public class SeasonPlayerAdminRow
{
    public int SeasonNo { get; set; }
    public string SeasonName { get; set; } = string.Empty;
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public int PersonNo { get; set; }
    public string PlayerName { get; set; } = string.Empty;
    public string PositionName { get; set; } = string.Empty;
    public short ShirtNumber { get; set; }
}

public class CoachAdminRow
{
    public int PersonNo { get; set; }
    public string FullName { get; set; } = string.Empty;
    public string Nationality { get; set; } = string.Empty;
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public string CoachRole { get; set; } = string.Empty;
    public string LicenseLevel { get; set; } = string.Empty;
}

public class RefereeAdminRow
{
    public int PersonNo { get; set; }
    public string FullName { get; set; } = string.Empty;
    public string Nationality { get; set; } = string.Empty;
    public string RefereeCategory { get; set; } = string.Empty;
    public short? FifaSinceYear { get; set; }
    public int MatchesOfficiated { get; set; }
}

public class AdminMatchesViewModel
{
    public List<MatchSummaryItem> Matches { get; set; } = new();
    public List<SeasonOption> Seasons { get; set; } = new();
    public List<LookupOption> Stages { get; set; } = new();
    public List<Team> Teams { get; set; } = new();
    public List<StadiumAdminItem> Stadiums { get; set; } = new();
}

public class AdminMatchManageViewModel
{
    public MatchSummaryItem Match { get; set; } = new();
    public List<LineupPlayerItem> Lineup { get; set; } = new();
    public List<SeasonPlayerAdminRow> HomeAvailablePlayers { get; set; } = new();
    public List<SeasonPlayerAdminRow> AwayAvailablePlayers { get; set; } = new();
    public List<GoalEventItem> Goals { get; set; } = new();
    public List<CardEventItem> Cards { get; set; } = new();
    public List<MatchRefereeItem> AssignedReferees { get; set; } = new();
    public List<RefereeAdminRow> AllReferees { get; set; } = new();
    public List<LookupOption> AllPlayersForAssist { get; set; } = new();
}

public class AdminTicketsViewModel
{
    public List<TicketItemViewModel> Tickets { get; set; } = new();
    public List<FanAccountInfo> Fans { get; set; } = new();
    public List<MatchSummaryItem> Matches { get; set; } = new();
    public List<LookupOption> Countries { get; set; } = new();
}

public class AdminTeamSquadViewModel
{
    public int TeamNo { get; set; }
    public string TeamName { get; set; } = string.Empty;
    public string CountryName { get; set; } = string.Empty;
    public string StadiumName { get; set; } = string.Empty;
    public int? SelectedSeasonNo { get; set; }
    public List<SeasonOption> Seasons { get; set; } = new();
    public List<SquadPlayer> Players { get; set; } = new();
    public List<PlayerListItem> AvailablePlayers { get; set; } = new();
    public List<LookupOption> Countries { get; set; } = new();
    public List<LookupOption> Positions { get; set; } = new();
}

public class AdminSearchViewModel
{
    public string Query { get; set; } = string.Empty;
    public string Category { get; set; } = "all";
    public List<Team> Teams { get; set; } = new();
    public List<PlayerListItem> Players { get; set; } = new();
    public List<CoachAdminRow> Coaches { get; set; } = new();
    public List<RefereeAdminRow> Referees { get; set; } = new();
    public List<FanAccountInfo> Fans { get; set; } = new();
    public List<StadiumAdminItem> Stadiums { get; set; } = new();

    public int TotalResults =>
        Teams.Count + Players.Count + Coaches.Count + Referees.Count + Fans.Count + Stadiums.Count;
}
