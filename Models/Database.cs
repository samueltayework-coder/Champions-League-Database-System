using Npgsql;

namespace ChampionsLeague.Models;

public class Database
{
    private readonly string _connectionString;

    public Database(IConfiguration configuration)
    {
        _connectionString =
            configuration.GetConnectionString("DefaultConnection")
            ?? throw new InvalidOperationException(
                "Database connection string not found."
            );
    }

    public NpgsqlConnection GetConnection()
    {
        return new NpgsqlConnection(_connectionString);
    }

    public static string FormatPostgresError(PostgresException ex)
    {
        // P0001 = RAISE EXCEPTION from database validation rule
        if (ex.SqlState == "P0001")
        {
            return ex.MessageText;
        }

        // 23514 = CHECK constraint violation
        if (ex.SqlState == "23514")
        {
            return ex.ConstraintName switch
            {
                "seasonNameCheck" => "Season name must follow YYYY-YYYY format starting from 1992 with consecutive years (e.g., 2026-2027).",
                "matchDifferentTeamsCheck" => "Home team and away team must be different.",
                "goalMinuteCheck" => "Goal minute must be between 1 and 130.",
                "goalTypeCheck" => "Goal type must be Normal, Penalty, Set-piece, or Own-goal.",
                "goalAssistDifferentPlayer" => "A player cannot assist their own goal.",
                "cardMinuteCheck" => "Card minute must be between 1 and 130.",
                "cardTypeCheck" => "Card type must be Yellow or Red.",
                "matchPlayerMinutesCheck" => "Minutes played must be between 0 and 130.",
                "matchPlayerGoalsCheck" => "Goals cannot be negative.",
                "matchPlayerAssistsCheck" => "Assists cannot be negative.",
                "seasonPlayerShirtCheck" => "Shirt number must be between 1 and 99.",
                "playerHeightCheck" => "Player height must be between 0 and 300 cm.",
                "refereeYearCheck" => "FIFA since year must be greater than 1904.",
                "fanEmailCheck" => "Fan email must use @gmail.com, @outlook.com, @hotmail.com, or @yahoo.com.",
                "ticketPriceCheck" => "Ticket price cannot be negative.",
                "stadiumCapacityCheck" => "Stadium capacity cannot be negative.",
                "seasonCountryQuotaCheck" => "Country quota cannot be negative.",
                "stageNameCheck" => "Stage name must be Qualifying Round, League Phase, Knockout, or Final.",
                _ => ex.MessageText
            };
        }

        // 23505 = UNIQUE constraint violation
        if (ex.SqlState == "23505")
        {
            return ex.ConstraintName switch
            {
                "seasonNameUnique" => "A season with this name already exists.",
                "seasonPlayerOneTeam" => "This player is already registered for a team in this season.",
                "seasonPlayerShirtUnique" => "That shirt number is already taken by another player on this team in this season.",
                "ticketSeatUnique" => "This seat is already sold for this match.",
                "fanEmailUnique" => "A fan with this email address is already registered.",
                "stageNameUnique" => "This stage already exists.",
                "seasonTeamPK" => "This team is already registered in the selected season.",
                "seasonCountryQuotaPK" => "A quota for this country in this season already exists.",
                "matchPlayerPK" => "This player is already in the match lineup.",
                "matchRefereePK" => "This referee is already assigned to this match.",
                _ => ex.Detail ?? ex.MessageText
            };
        }

        // 23503 = FOREIGN KEY violation
        if (ex.SqlState == "23503")
        {
            return ex.ConstraintName switch
            {
                "goalMatchPlayerFK" or "goalPlayerFK" => "The scorer must be added to the match lineup before recording a goal.",
                "cardMatchPlayerFK" or "cardPlayerFK" => "The player must be added to the match lineup before issuing a card.",
                "matchPlayerSeasonPlayerFK" => "The player must be registered in the team's season squad before joining a match lineup.",
                "seasonPlayerSeasonTeamFK" => "The team must be registered in this season before adding players.",
                _ => "Cannot complete action because related records exist."
            };
        }

        return ex.MessageText;
    }
}
