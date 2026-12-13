using Microsoft.AspNetCore.Mvc;
using Npgsql;
using ChampionsLeague.Models;

namespace ChampionsLeague.Controllers;

public class TicketsController : Controller
{
    private readonly Database _database;
    private readonly TicketPriceService _priceService;

    public TicketsController(Database database, TicketPriceService priceService)
    {
        _database = database;
        _priceService = priceService;
    }

    public async Task<IActionResult> Index()
    {
        var model = new TicketsIndexViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        // Only upcoming matches in the future can be purchased
        const string matchesSql = """
            SELECT
                M."match_no", M."season_no", SE."season_name",
                M."stage_no", STG."stage_name",
                M."home_team_no", HT."team_name",
                M."away_team_no", AT."team_name",
                M."stadium_no", STD."stadium_name", STD."capacity",
                M."match_datetime", M."is_played",
                COALESCE((SELECT COUNT(*) FROM "Ticket" TK WHERE TK."match_no" = M."match_no"), 0)
            FROM "Match" M
            JOIN "Season" SE ON SE."season_no" = M."season_no"
            JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
            WHERE M."is_played" = FALSE AND M."match_datetime" > NOW()
            ORDER BY M."match_datetime" ASC, M."match_no" ASC;
            """;

        await using (var cmd = new NpgsqlCommand(matchesSql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
            {
                var mno = r.GetInt32(0);
                var stg = r.GetString(4);
                model.AvailableMatches.Add(new MatchSummaryItem
                {
                    MatchNo = mno,
                    SeasonNo = r.GetInt32(1),
                    SeasonName = r.GetString(2),
                    StageNo = r.GetInt32(3),
                    StageName = stg,
                    HomeTeamNo = r.GetInt32(5),
                    HomeTeamName = r.GetString(6),
                    AwayTeamNo = r.GetInt32(7),
                    AwayTeamName = r.GetString(8),
                    StadiumNo = r.GetInt32(9),
                    StadiumName = r.GetString(10),
                    StadiumCapacity = r.GetInt32(11),
                    MatchDatetime = r.GetDateTime(12),
                    IsPlayed = r.GetBoolean(13),
                    TicketsSold = Convert.ToInt32(r.GetInt64(14)),
                    TicketPrice = _priceService.GetPrice(mno, stg)
                });
            }
        }

        const string countrySql = """SELECT "Country_no", "Country_name", "is_uefa_member" FROM "Country" ORDER BY "Country_name";""";
        await using (var cmd = new NpgsqlCommand(countrySql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
                model.Countries.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1), Flag = r.GetBoolean(2) });
        }

        return View(model);
    }

    public async Task<IActionResult> Buy(int matchNo)
    {
        var model = new BuyTicketViewModel();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string matchSql = """
            SELECT
                M."match_no", M."season_no", SE."season_name",
                M."stage_no", STG."stage_name",
                M."home_team_no", HT."team_name",
                M."away_team_no", AT."team_name",
                M."stadium_no", STD."stadium_name", STD."capacity",
                M."match_datetime", M."is_played",
                COALESCE((SELECT COUNT(*) FROM "Ticket" TK WHERE TK."match_no" = M."match_no"), 0)
            FROM "Match" M
            JOIN "Season" SE ON SE."season_no" = M."season_no"
            JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
            JOIN "Team" HT ON HT."team_no" = M."home_team_no"
            JOIN "Team" AT ON AT."team_no" = M."away_team_no"
            JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
            WHERE M."match_no" = @matchNo;
            """;

        await using (var cmd = new NpgsqlCommand(matchSql, connection))
        {
            cmd.Parameters.AddWithValue("matchNo", matchNo);
            await using var r = await cmd.ExecuteReaderAsync();
            if (!await r.ReadAsync()) return NotFound();

            var stg = r.GetString(4);
            var dt = r.GetDateTime(12);
            var played = r.GetBoolean(13);

            if (played || dt <= DateTime.Now)
            {
                TempData["Error"] = "Geçmiş veya tamamlanmış maçlar için bilet satın alınamaz.";
                return RedirectToAction(nameof(Index));
            }

            var officialPrice = _priceService.GetPrice(matchNo, stg);
            model.Price = officialPrice;
            model.Match = new MatchSummaryItem
            {
                MatchNo = r.GetInt32(0),
                SeasonNo = r.GetInt32(1),
                SeasonName = r.GetString(2),
                StageNo = r.GetInt32(3),
                StageName = stg,
                HomeTeamNo = r.GetInt32(5),
                HomeTeamName = r.GetString(6),
                AwayTeamNo = r.GetInt32(7),
                AwayTeamName = r.GetString(8),
                StadiumNo = r.GetInt32(9),
                StadiumName = r.GetString(10),
                StadiumCapacity = r.GetInt32(11),
                MatchDatetime = dt,
                IsPlayed = played,
                TicketsSold = Convert.ToInt32(r.GetInt64(14)),
                TicketPrice = officialPrice
            };
        }

        const string seatsSql = """SELECT "seat_number" FROM "Ticket" WHERE "match_no" = @matchNo ORDER BY "seat_number";""";
        await using (var cmd = new NpgsqlCommand(seatsSql, connection))
        {
            cmd.Parameters.AddWithValue("matchNo", matchNo);
            await using var r = await cmd.ExecuteReaderAsync();
            while (await r.ReadAsync()) model.TakenSeats.Add(r.GetString(0));
        }

        const string countrySql = """SELECT "Country_no", "Country_name" FROM "Country" ORDER BY "Country_name";""";
        await using (var cmd = new NpgsqlCommand(countrySql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
                model.Countries.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });
        }

        return View(model);
    }

    [HttpGet]
    public async Task<IActionResult> Register()
    {
        var countries = new List<LookupOption>();

        await using var connection = _database.GetConnection();
        await connection.OpenAsync();

        const string countrySql = """SELECT "Country_no", "Country_name" FROM "Country" ORDER BY "Country_name";""";
        await using (var cmd = new NpgsqlCommand(countrySql, connection))
        await using (var r = await cmd.ExecuteReaderAsync())
        {
            while (await r.ReadAsync())
                countries.Add(new LookupOption { Id = r.GetInt32(0), Name = r.GetString(1) });
        }

        return View(countries);
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Register(string firstName, string lastName, DateTime? dateOfBirth, int nationalityNo, string email)
    {
        if (string.IsNullOrWhiteSpace(firstName) || string.IsNullOrWhiteSpace(lastName) || string.IsNullOrWhiteSpace(email))
        {
            TempData["Error"] = "Lütfen ad, soyad, uyruk ve e-posta adresinizi eksiksiz doldurun.";
            return RedirectToAction(nameof(Register));
        }

        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            int personNo;
            const string insertPerson = """
                INSERT INTO "Person" ("first_name", "last_name", "date_of_birth", "person_type", "nationality_no")
                VALUES (@fn, @ln, @dob, 'Fan', @nat)
                RETURNING "person_no";
                """;
            await using (var cmd = new NpgsqlCommand(insertPerson, connection, tx))
            {
                cmd.Parameters.AddWithValue("fn", firstName.Trim());
                cmd.Parameters.AddWithValue("ln", lastName.Trim());
                cmd.Parameters.Add(new NpgsqlParameter("dob", NpgsqlTypes.NpgsqlDbType.Date) { Value = dateOfBirth.HasValue ? dateOfBirth.Value.Date : DBNull.Value });
                cmd.Parameters.AddWithValue("nat", nationalityNo);
                personNo = Convert.ToInt32(await cmd.ExecuteScalarAsync());
            }

            const string insertFan = """INSERT INTO "Fan" ("person_no", "email") VALUES (@pno, @email);""";
            await using (var cmd = new NpgsqlCommand(insertFan, connection, tx))
            {
                cmd.Parameters.AddWithValue("pno", personNo);
                cmd.Parameters.AddWithValue("email", email.Trim());
                await cmd.ExecuteNonQueryAsync();
            }

            await tx.CommitAsync();
            TempData["Success"] = $"Şampiyonlar Gecesi'ne hoş geldiniz, {firstName.Trim()} {lastName.Trim()}! Taraftar hesabınız oluşturuldu.";
            return RedirectToAction(nameof(Register));
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
            return RedirectToAction(nameof(Register));
        }
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> RegisterFan(string firstName, string lastName, DateTime? dateOfBirth, int nationalityNo, string email)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            int personNo;
            const string insertPerson = """
                INSERT INTO "Person" ("first_name", "last_name", "date_of_birth", "person_type", "nationality_no")
                VALUES (@fn, @ln, @dob, 'Fan', @nat)
                RETURNING "person_no";
                """;
            await using (var cmd = new NpgsqlCommand(insertPerson, connection, tx))
            {
                cmd.Parameters.AddWithValue("fn", firstName.Trim());
                cmd.Parameters.AddWithValue("ln", lastName.Trim());
                cmd.Parameters.Add(new NpgsqlParameter("dob", NpgsqlTypes.NpgsqlDbType.Date) { Value = dateOfBirth.HasValue ? dateOfBirth.Value.Date : DBNull.Value });
                cmd.Parameters.AddWithValue("nat", nationalityNo);
                personNo = Convert.ToInt32(await cmd.ExecuteScalarAsync());
            }

            const string insertFan = """INSERT INTO "Fan" ("person_no", "email") VALUES (@pno, @email);""";
            await using (var cmd = new NpgsqlCommand(insertFan, connection, tx))
            {
                cmd.Parameters.AddWithValue("pno", personNo);
                cmd.Parameters.AddWithValue("email", email.Trim());
                await cmd.ExecuteNonQueryAsync();
            }

            await tx.CommitAsync();
            TempData["Success"] = $"{firstName} {lastName} için taraftar hesabı oluşturuldu.";
            return RedirectToAction(nameof(Index));
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
            return RedirectToAction(nameof(Index));
        }
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Purchase(
        int matchNo,
        string? fanEmail,
        string? newFirstName,
        string? newLastName,
        int? newNationalityNo,
        string seatNumber)
    {
        try
        {
            await using var connection = _database.GetConnection();
            await connection.OpenAsync();
            await using var tx = await connection.BeginTransactionAsync();

            // Verify match exists, is upcoming (not played & in the future), and has capacity
            string stageName;
            string matchLabel;
            const string matchCheckSql = """
                SELECT STD."capacity",
                       (SELECT COUNT(*) FROM "Ticket" WHERE "match_no" = @matchNo),
                       M."is_played", M."match_datetime", STG."stage_name",
                       HT."team_name" || ' vs ' || AT."team_name"
                FROM "Match" M
                JOIN "Stadium" STD ON STD."stadium_no" = M."stadium_no"
                JOIN "Stage" STG ON STG."stage_no" = M."stage_no"
                JOIN "Team" HT ON HT."team_no" = M."home_team_no"
                JOIN "Team" AT ON AT."team_no" = M."away_team_no"
                WHERE M."match_no" = @matchNo;
                """;
            await using (var cmd = new NpgsqlCommand(matchCheckSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("matchNo", matchNo);
                await using var r = await cmd.ExecuteReaderAsync();
                if (!await r.ReadAsync())
                {
                    TempData["Error"] = "Maç bulunamadı.";
                    return RedirectToAction(nameof(Index));
                }
                int capacity = r.GetInt32(0);
                long sold = r.GetInt64(1);
                bool isPlayed = r.GetBoolean(2);
                DateTime dt = r.GetDateTime(3);
                stageName = r.GetString(4);
                matchLabel = r.GetString(5);

                if (isPlayed || dt <= DateTime.Now)
                {
                    TempData["Error"] = "Geçmiş veya tamamlanmış maçlar için bilet satışı kapalıdır.";
                    return RedirectToAction(nameof(Index));
                }

                if (sold >= capacity)
                {
                    TempData["Error"] = "Bu maçın tüm biletleri tükendi.";
                    return RedirectToAction(nameof(Buy), new { matchNo });
                }
            }

            if (string.IsNullOrWhiteSpace(seatNumber))
            {
                TempData["Error"] = "Onaylamadan önce lütfen stadyum haritasından bir koltuk seçin.";
                return RedirectToAction(nameof(Buy), new { matchNo });
            }

            if (string.IsNullOrWhiteSpace(fanEmail))
            {
                TempData["Error"] = "Lütfen e-posta adresinizi girin.";
                return RedirectToAction(nameof(Buy), new { matchNo });
            }

            // Look up existing fan by email, or create new fan if not registered
            int fanNo;
            const string findFanSql = """SELECT "person_no" FROM "Fan" WHERE LOWER("email") = LOWER(@email);""";
            await using (var cmd = new NpgsqlCommand(findFanSql, connection, tx))
            {
                cmd.Parameters.AddWithValue("email", fanEmail.Trim());
                var existing = await cmd.ExecuteScalarAsync();
                if (existing != null)
                {
                    fanNo = Convert.ToInt32(existing);
                }
                else
                {
                    if (string.IsNullOrWhiteSpace(newFirstName) || string.IsNullOrWhiteSpace(newLastName) || !newNationalityNo.HasValue)
                    {
                        TempData["Error"] = "Bu e-posta henüz kayıtlı değil — lütfen ad, soyad ve uyruk bilgilerinizi girin.";
                        return RedirectToAction(nameof(Buy), new { matchNo });
                    }

                    const string insertPerson = """
                        INSERT INTO "Person" ("first_name", "last_name", "person_type", "nationality_no")
                        VALUES (@fn, @ln, 'Fan', @nat)
                        RETURNING "person_no";
                        """;
                    await using (var pCmd = new NpgsqlCommand(insertPerson, connection, tx))
                    {
                        pCmd.Parameters.AddWithValue("fn", newFirstName.Trim());
                        pCmd.Parameters.AddWithValue("ln", newLastName.Trim());
                        pCmd.Parameters.AddWithValue("nat", newNationalityNo.Value);
                        fanNo = Convert.ToInt32(await pCmd.ExecuteScalarAsync());
                    }

                    const string insertFan = """INSERT INTO "Fan" ("person_no", "email") VALUES (@pno, @email);""";
                    await using (var fCmd = new NpgsqlCommand(insertFan, connection, tx))
                    {
                        fCmd.Parameters.AddWithValue("pno", fanNo);
                        fCmd.Parameters.AddWithValue("email", fanEmail.Trim());
                        await fCmd.ExecuteNonQueryAsync();
                    }
                }
            }

            // Authoritative Admin-controlled price (never accepted from client form!)
            decimal officialPrice = _priceService.GetPrice(matchNo, stageName);

            int ticketNo;
            const string insertTicket = """
                INSERT INTO "Ticket" ("match_no", "fan_no", "seat_number", "price")
                VALUES (@mno, @fno, @seat, @price)
                RETURNING "ticket_no";
                """;
            await using (var cmd = new NpgsqlCommand(insertTicket, connection, tx))
            {
                cmd.Parameters.AddWithValue("mno", matchNo);
                cmd.Parameters.AddWithValue("fno", fanNo);
                cmd.Parameters.AddWithValue("seat", seatNumber.Trim().ToUpperInvariant());
                cmd.Parameters.AddWithValue("price", officialPrice);
                ticketNo = Convert.ToInt32(await cmd.ExecuteScalarAsync());
            }

            await tx.CommitAsync();
            TempData["Success"] = $"Biletiniz onaylandı (#{ticketNo}): {matchLabel} — Koltuk {seatNumber.Trim().ToUpperInvariant()} (€{officialPrice:N2}). Stadyumda görüşmek üzere!";
            return RedirectToAction(nameof(Index));
        }
        catch (PostgresException ex)
        {
            TempData["Error"] = Database.FormatPostgresError(ex);
            return RedirectToAction(nameof(Buy), new { matchNo });
        }
    }
}
