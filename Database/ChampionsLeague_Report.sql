CREATE TABLE public."Country" (
    "Country_no"    SERIAL PRIMARY KEY,
    "Country_name"  VARCHAR(100) NOT NULL UNIQUE,
    is_uefa_member  BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE public."Stadium" (
    stadium_no    SERIAL PRIMARY KEY,
    stadium_name  VARCHAR(100) NOT NULL,
    capacity      INTEGER NOT NULL CONSTRAINT "stadiumCapacityCheck" CHECK (capacity >= 0),
    country_no    INTEGER NOT NULL REFERENCES public."Country"("Country_no")
);

CREATE TABLE public."Team" (
    team_no     SERIAL PRIMARY KEY,
    team_name   VARCHAR(100) NOT NULL,
    stadium_no  INTEGER NOT NULL REFERENCES public."Stadium"(stadium_no),
    country_no  INTEGER NOT NULL REFERENCES public."Country"("Country_no")
);

CREATE TABLE public."Position" (
    position_no    SERIAL PRIMARY KEY,
    position_name  VARCHAR(50) NOT NULL UNIQUE
);

CREATE TABLE public."Stage" (
    stage_no    SERIAL PRIMARY KEY,
    stage_name  VARCHAR(50) NOT NULL UNIQUE
                CONSTRAINT "stageNameCheck"
                CHECK (stage_name IN ('Qualifying Round', 'League Phase', 'Knockout', 'Final'))
);

CREATE TABLE public."Person" (
    person_no       SERIAL PRIMARY KEY,
    first_name      VARCHAR(50) NOT NULL,
    last_name       VARCHAR(50) NOT NULL,
    date_of_birth   DATE,
    person_type     VARCHAR(20) NOT NULL,
    nationality_no  INTEGER NOT NULL REFERENCES public."Country"("Country_no")
);

CREATE TABLE public."Player" (
    person_no    INTEGER PRIMARY KEY REFERENCES public."Person"(person_no),
    position_no  INTEGER NOT NULL REFERENCES public."Position"(position_no),
    height_cm    SMALLINT NOT NULL CONSTRAINT "playerHeightCheck" CHECK (height_cm >= 0 AND height_cm <= 300)
);

CREATE TABLE public."Coach" (
    person_no      INTEGER PRIMARY KEY REFERENCES public."Person"(person_no),
    team_no        INTEGER NOT NULL REFERENCES public."Team"(team_no),
    coach_role     VARCHAR(50) NOT NULL,
    license_level  VARCHAR(30) NOT NULL
);

CREATE TABLE public."Referee" (
    person_no         INTEGER PRIMARY KEY REFERENCES public."Person"(person_no),
    referee_category  VARCHAR(50) NOT NULL,
    fifa_since_year   SMALLINT CONSTRAINT "refereeYearCheck" CHECK (fifa_since_year IS NULL OR fifa_since_year > 1904)
);

CREATE TABLE public."Fan" (
    person_no  INTEGER PRIMARY KEY REFERENCES public."Person"(person_no),
    email      VARCHAR(100) NOT NULL UNIQUE
               CONSTRAINT "fanEmailCheck"
               CHECK (email ~* '^[A-Za-z0-9._%+-]+@(gmail\.com|outlook\.com|hotmail\.com|yahoo\.com)$')
);

CREATE TABLE public."Season" (
    season_no     SERIAL PRIMARY KEY,
    season_name   VARCHAR(30) NOT NULL UNIQUE
                  CONSTRAINT "seasonNameCheck"
                  CHECK (
                      season_name ~ '^(199[2-9]|20[0-9]{2})-(199[3-9]|20[0-9]{2})$'
                      AND split_part(season_name, '-', 2)::INTEGER = split_part(season_name, '-', 1)::INTEGER + 1
                  ),
    is_finalized  BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE public."SeasonTeam" (
    season_no  INTEGER NOT NULL REFERENCES public."Season"(season_no),
    team_no    INTEGER NOT NULL REFERENCES public."Team"(team_no),
    PRIMARY KEY (season_no, team_no)
);

CREATE TABLE public."SeasonPlayer" (
    season_no     INTEGER NOT NULL,
    team_no       INTEGER NOT NULL,
    person_no     INTEGER NOT NULL REFERENCES public."Player"(person_no),
    shirt_number  SMALLINT NOT NULL CONSTRAINT "seasonPlayerShirtCheck" CHECK (shirt_number >= 1 AND shirt_number <= 99),
    PRIMARY KEY (season_no, team_no, person_no),
    FOREIGN KEY (season_no, team_no) REFERENCES public."SeasonTeam"(season_no, team_no),
    CONSTRAINT "seasonPlayerOneTeam" UNIQUE (season_no, person_no),
    CONSTRAINT "seasonPlayerShirtUnique" UNIQUE (season_no, team_no, shirt_number)
);

CREATE TABLE public."Match" (
    match_no        SERIAL PRIMARY KEY,
    season_no       INTEGER NOT NULL REFERENCES public."Season"(season_no),
    stage_no        INTEGER NOT NULL REFERENCES public."Stage"(stage_no),
    home_team_no    INTEGER NOT NULL REFERENCES public."Team"(team_no),
    away_team_no    INTEGER NOT NULL REFERENCES public."Team"(team_no),
    stadium_no      INTEGER NOT NULL REFERENCES public."Stadium"(stadium_no),
    match_datetime  TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    is_played       BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT "matchDifferentTeamsCheck" CHECK (home_team_no <> away_team_no)
);

CREATE TABLE public."MatchPlayer" (
    match_no        INTEGER NOT NULL REFERENCES public."Match"(match_no),
    person_no       INTEGER NOT NULL REFERENCES public."Player"(person_no),
    is_starter      BOOLEAN NOT NULL,
    minutes_played  SMALLINT NOT NULL DEFAULT 0 CONSTRAINT "matchPlayerMinutesCheck" CHECK (minutes_played >= 0 AND minutes_played <= 130),
    goals           SMALLINT NOT NULL DEFAULT 0 CONSTRAINT "matchPlayerGoalsCheck" CHECK (goals >= 0),
    assists         SMALLINT NOT NULL DEFAULT 0 CONSTRAINT "matchPlayerAssistsCheck" CHECK (assists >= 0),
    season_no       INTEGER NOT NULL,
    team_no         INTEGER NOT NULL,
    PRIMARY KEY (match_no, person_no),
    FOREIGN KEY (season_no, team_no, person_no) REFERENCES public."SeasonPlayer"(season_no, team_no, person_no)
);

CREATE TABLE public."MatchReferee" (
    match_no      INTEGER NOT NULL REFERENCES public."Match"(match_no),
    person_no     INTEGER NOT NULL REFERENCES public."Referee"(person_no),
    referee_role  VARCHAR(30) NOT NULL,
    PRIMARY KEY (match_no, person_no)
);

CREATE TABLE public."Goal" (
    goal_no           SERIAL PRIMARY KEY,
    match_no          INTEGER NOT NULL REFERENCES public."Match"(match_no),
    team_no           INTEGER NOT NULL REFERENCES public."Team"(team_no),
    person_no         INTEGER NOT NULL,
    goal_minute       SMALLINT NOT NULL CONSTRAINT "goalMinuteCheck" CHECK (goal_minute >= 1 AND goal_minute <= 130),
    goal_type         VARCHAR(30) NOT NULL CONSTRAINT "goalTypeCheck" CHECK (goal_type IN ('Normal', 'Penalty', 'Set-piece', 'Own-goal')),
    assist_person_no  INTEGER REFERENCES public."Player"(person_no),
    FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no),
    CONSTRAINT "goalAssistDifferentPlayer" CHECK (assist_person_no IS NULL OR assist_person_no <> person_no)
);

CREATE TABLE public."Card" (
    card_no      SERIAL PRIMARY KEY,
    match_no     INTEGER NOT NULL REFERENCES public."Match"(match_no),
    person_no    INTEGER NOT NULL,
    card_minute  SMALLINT NOT NULL CONSTRAINT "cardMinuteCheck" CHECK (card_minute >= 1 AND card_minute <= 130),
    card_type    VARCHAR(10) NOT NULL CONSTRAINT "cardTypeCheck" CHECK (card_type IN ('Yellow', 'Red')),
    FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no)
);

CREATE TABLE public."Ticket" (
    ticket_no    SERIAL PRIMARY KEY,
    match_no     INTEGER NOT NULL REFERENCES public."Match"(match_no),
    fan_no       INTEGER NOT NULL REFERENCES public."Fan"(person_no),
    seat_number  VARCHAR(20) NOT NULL,
    price        NUMERIC(10,2) NOT NULL CONSTRAINT "ticketPriceCheck" CHECK (price >= 0),
    CONSTRAINT "ticketSeatUnique" UNIQUE (match_no, seat_number)
);

CREATE OR REPLACE FUNCTION public."getSeasonTeams"(p_season_no INTEGER)
RETURNS TABLE(team_no INTEGER, team_name VARCHAR)
LANGUAGE plpgsql AS $$
BEGIN
    RETURN QUERY
    SELECT T."team_no", T."team_name"::VARCHAR
    FROM "SeasonTeam" ST
    JOIN "Team" T ON T."team_no" = ST."team_no"
    WHERE ST."season_no" = p_season_no
    ORDER BY T."team_name";
END;
$$;

CREATE OR REPLACE FUNCTION public."getTeamPlayers"(p_season_no INTEGER, p_team_no INTEGER)
RETURNS TABLE(person_no INTEGER, shirt_number SMALLINT, position_no INTEGER, height_cm SMALLINT)
LANGUAGE plpgsql AS $$
BEGIN
    RETURN QUERY
    SELECT SP."person_no", SP."shirt_number", P."position_no", P."height_cm"
    FROM "SeasonPlayer" SP
    JOIN "Player" P ON P."person_no" = SP."person_no"
    WHERE SP."season_no" = p_season_no AND SP."team_no" = p_team_no
    ORDER BY SP."shirt_number";
END;
$$;

CREATE OR REPLACE FUNCTION public."getSeasonMatches"(p_season_no INTEGER)
RETURNS TABLE(
    match_no INTEGER, stage_name VARCHAR, home_team VARCHAR, away_team VARCHAR,
    stadium_name VARCHAR, match_datetime TIMESTAMP, is_played BOOLEAN
)
LANGUAGE plpgsql AS $$
BEGIN
    RETURN QUERY
    SELECT M."match_no", S."stage_name"::VARCHAR, HT."team_name"::VARCHAR, AT."team_name"::VARCHAR,
           ST."stadium_name"::VARCHAR, M."match_datetime"::TIMESTAMP, M."is_played"
    FROM "Match" M
    JOIN "Stage" S ON S."stage_no" = M."stage_no"
    JOIN "Team" HT ON HT."team_no" = M."home_team_no"
    JOIN "Team" AT ON AT."team_no" = M."away_team_no"
    JOIN "Stadium" ST ON ST."stadium_no" = M."stadium_no"
    WHERE M."season_no" = p_season_no
    ORDER BY M."match_datetime";
END;
$$;

CREATE OR REPLACE FUNCTION public."getMatchLineup"(p_match_no INTEGER)
RETURNS TABLE(
    person_no INTEGER, team_no INTEGER, is_starter BOOLEAN,
    minutes_played SMALLINT, goals SMALLINT, assists SMALLINT
)
LANGUAGE plpgsql AS $$
BEGIN
    RETURN QUERY
    SELECT MP."person_no", MP."team_no", MP."is_starter", MP."minutes_played", MP."goals", MP."assists"
    FROM "MatchPlayer" MP
    WHERE MP."match_no" = p_match_no
    ORDER BY MP."team_no", MP."is_starter" DESC, MP."person_no";
END;
$$;

CREATE OR REPLACE FUNCTION public."checkUEFACountry"() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM "Country"
        WHERE "Country_no" = NEW."country_no" AND "is_uefa_member" = TRUE
    ) THEN
        RAISE EXCEPTION 'The team must belong to a UEFA member country.';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER "teamUEFACountryTrigger"
    BEFORE INSERT OR UPDATE OF country_no ON public."Team"
    FOR EACH ROW EXECUTE FUNCTION public."checkUEFACountry"();

CREATE OR REPLACE FUNCTION public."checkSeasonTeamLimit"() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    team_count INTEGER;
BEGIN
    SELECT COUNT(*) INTO team_count FROM "SeasonTeam" WHERE "season_no" = NEW."season_no";
    IF TG_OP = 'UPDATE' AND OLD."season_no" = NEW."season_no" THEN
        team_count := team_count - 1;
    END IF;
    IF team_count >= 36 THEN
        RAISE EXCEPTION 'A season cannot have more than 36 teams.';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER "seasonTeamLimitTrigger"
    BEFORE INSERT OR UPDATE ON public."SeasonTeam"
    FOR EACH ROW EXECUTE FUNCTION public."checkSeasonTeamLimit"();

CREATE OR REPLACE FUNCTION public."checkUniqueMatchRefereeRole"() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public."MatchReferee" MR
        WHERE MR."match_no" = NEW."match_no"
          AND LOWER(TRIM(MR."referee_role")) = LOWER(TRIM(NEW."referee_role"))
          AND (TG_OP = 'INSERT' OR MR."person_no" <> OLD."person_no")
    ) THEN
        RAISE EXCEPTION 'A referee is already assigned as % for match %.', NEW."referee_role", NEW."match_no";
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER "uniqueMatchRefereeRoleTrigger"
    BEFORE INSERT OR UPDATE ON public."MatchReferee"
    FOR EACH ROW EXECUTE FUNCTION public."checkUniqueMatchRefereeRole"();

CREATE OR REPLACE FUNCTION public."syncMatchPlayerGoalStats"() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD."match_no" IS DISTINCT FROM NEW."match_no" THEN
        UPDATE public."MatchPlayer" MP
        SET
            "goals" = COALESCE((
                SELECT COUNT(*)::SMALLINT FROM public."Goal" G
                WHERE G."match_no" = MP."match_no" AND G."person_no" = MP."person_no" AND G."goal_type" <> 'Own-goal'
            ), 0),
            "assists" = COALESCE((
                SELECT COUNT(*)::SMALLINT FROM public."Goal" G
                WHERE G."match_no" = MP."match_no" AND G."assist_person_no" = MP."person_no"
            ), 0)
        WHERE MP."match_no" = OLD."match_no";
    END IF;

    UPDATE public."MatchPlayer" MP
    SET
        "goals" = COALESCE((
            SELECT COUNT(*)::SMALLINT FROM public."Goal" G
            WHERE G."match_no" = MP."match_no" AND G."person_no" = MP."person_no" AND G."goal_type" <> 'Own-goal'
        ), 0),
        "assists" = COALESCE((
            SELECT COUNT(*)::SMALLINT FROM public."Goal" G
            WHERE G."match_no" = MP."match_no" AND G."assist_person_no" = MP."person_no"
        ), 0)
    WHERE MP."match_no" = CASE WHEN TG_OP = 'DELETE' THEN OLD."match_no" ELSE NEW."match_no" END;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER "syncGoalStatsTrigger"
    AFTER INSERT OR UPDATE OR DELETE ON public."Goal"
    FOR EACH ROW EXECUTE FUNCTION public."syncMatchPlayerGoalStats"();

CREATE OR REPLACE FUNCTION public."checkPersonHasSubtype"() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_type        TEXT;
    in_player     INTEGER;
    in_coach      INTEGER;
    in_referee    INTEGER;
    in_fan        INTEGER;
    subtype_count INTEGER;
BEGIN
    v_type := LOWER(TRIM(COALESCE(NEW."person_type", '')));

    IF v_type NOT IN ('player', 'coach', 'referee', 'fan') THEN
        RAISE EXCEPTION 'Invalid person_type "%" for person_no = %. Must be Player, Coach, Referee, or Fan.',
            NEW."person_type", NEW."person_no";
    END IF;

    in_player  := CASE WHEN EXISTS (SELECT 1 FROM public."Player"  WHERE "person_no" = NEW."person_no") THEN 1 ELSE 0 END;
    in_coach   := CASE WHEN EXISTS (SELECT 1 FROM public."Coach"   WHERE "person_no" = NEW."person_no") THEN 1 ELSE 0 END;
    in_referee := CASE WHEN EXISTS (SELECT 1 FROM public."Referee" WHERE "person_no" = NEW."person_no") THEN 1 ELSE 0 END;
    in_fan     := CASE WHEN EXISTS (SELECT 1 FROM public."Fan"     WHERE "person_no" = NEW."person_no") THEN 1 ELSE 0 END;

    subtype_count := in_player + in_coach + in_referee + in_fan;

    IF subtype_count = 0 THEN
        RAISE EXCEPTION 'A Person (person_no = %) must belong to a subtype (Player, Coach, Referee, or Fan).', NEW."person_no";
    ELSIF subtype_count > 1 THEN
        RAISE EXCEPTION 'A Person (person_no = %) cannot belong to more than one subtype (Disjoint inheritance).', NEW."person_no";
    END IF;

    IF (v_type = 'player'  AND in_player  = 0)
    OR (v_type = 'coach'   AND in_coach   = 0)
    OR (v_type = 'referee' AND in_referee = 0)
    OR (v_type = 'fan'     AND in_fan     = 0) THEN
        RAISE EXCEPTION 'Person (person_no = %) has person_type "%" which does not match its subtype table.',
            NEW."person_no", NEW."person_type";
    END IF;

    RETURN NEW;
END;
$$;

CREATE CONSTRAINT TRIGGER "personSubtypeTrigger"
    AFTER INSERT OR UPDATE ON public."Person"
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION public."checkPersonHasSubtype"();

CREATE OR REPLACE FUNCTION public."checkSubtypeNotOrphaned"() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    subtype_count INTEGER;
BEGIN
    IF EXISTS (SELECT 1 FROM public."Person" WHERE "person_no" = OLD."person_no") THEN
        SELECT
            (CASE WHEN EXISTS (SELECT 1 FROM public."Player"  WHERE "person_no" = OLD."person_no") THEN 1 ELSE 0 END) +
            (CASE WHEN EXISTS (SELECT 1 FROM public."Coach"   WHERE "person_no" = OLD."person_no") THEN 1 ELSE 0 END) +
            (CASE WHEN EXISTS (SELECT 1 FROM public."Referee" WHERE "person_no" = OLD."person_no") THEN 1 ELSE 0 END) +
            (CASE WHEN EXISTS (SELECT 1 FROM public."Fan"     WHERE "person_no" = OLD."person_no") THEN 1 ELSE 0 END)
        INTO subtype_count;

        IF subtype_count = 0 THEN
            RAISE EXCEPTION 'Cannot leave Person (person_no = %) without a subtype; delete the Person row in the same transaction.', OLD."person_no";
        END IF;
    END IF;

    RETURN OLD;
END;
$$;

CREATE CONSTRAINT TRIGGER "playerDeleteOrphanTrigger"
    AFTER DELETE ON public."Player"
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE CONSTRAINT TRIGGER "coachDeleteOrphanTrigger"
    AFTER DELETE ON public."Coach"
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE CONSTRAINT TRIGGER "refereeDeleteOrphanTrigger"
    AFTER DELETE ON public."Referee"
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE CONSTRAINT TRIGGER "fanDeleteOrphanTrigger"
    AFTER DELETE ON public."Fan"
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE OR REPLACE FUNCTION public."checkSubtypeInsertMatchesPerson"() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_person_type TEXT;
    v_expected    TEXT;
BEGIN
    v_expected := LOWER(TG_TABLE_NAME);

    SELECT LOWER(TRIM(COALESCE(P."person_type", '')))
    INTO v_person_type
    FROM public."Person" P
    WHERE P."person_no" = NEW."person_no";

    IF v_person_type IS NULL OR v_person_type <> v_expected THEN
        RAISE EXCEPTION 'Cannot insert/update person_no = % in "%" because Person.person_type is "%".',
            NEW."person_no", TG_TABLE_NAME, COALESCE(v_person_type, 'NULL');
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER "playerTypeMatchTrigger"
    BEFORE INSERT OR UPDATE ON public."Player"
    FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE TRIGGER "coachTypeMatchTrigger"
    BEFORE INSERT OR UPDATE ON public."Coach"
    FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE TRIGGER "refereeTypeMatchTrigger"
    BEFORE INSERT OR UPDATE ON public."Referee"
    FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE TRIGGER "fanTypeMatchTrigger"
    BEFORE INSERT OR UPDATE ON public."Fan"
    FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE OR REPLACE FUNCTION public."checkMatchPlayerConsistency"() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_season_no    INTEGER;
    v_home_team_no INTEGER;
    v_away_team_no INTEGER;
BEGIN
    SELECT M."season_no", M."home_team_no", M."away_team_no"
    INTO v_season_no, v_home_team_no, v_away_team_no
    FROM public."Match" M
    WHERE M."match_no" = NEW."match_no";

    IF NEW."season_no" <> v_season_no THEN
        RAISE EXCEPTION 'MatchPlayer season_no (%) does not match Match % season_no (%).',
            NEW."season_no", NEW."match_no", v_season_no;
    END IF;

    IF NEW."team_no" NOT IN (v_home_team_no, v_away_team_no) THEN
        RAISE EXCEPTION 'Team % is not participating in Match %.',
            NEW."team_no", NEW."match_no";
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER "matchPlayerConsistencyTrigger"
    BEFORE INSERT OR UPDATE ON public."MatchPlayer"
    FOR EACH ROW EXECUTE FUNCTION public."checkMatchPlayerConsistency"();

CREATE OR REPLACE FUNCTION public."checkGoalTeamConsistency"() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_home_team_no   INTEGER;
    v_away_team_no   INTEGER;
    v_player_team_no INTEGER;
BEGIN
    SELECT M."home_team_no", M."away_team_no"
    INTO v_home_team_no, v_away_team_no
    FROM public."Match" M
    WHERE M."match_no" = NEW."match_no";

    SELECT MP."team_no"
    INTO v_player_team_no
    FROM public."MatchPlayer" MP
    WHERE MP."match_no" = NEW."match_no" AND MP."person_no" = NEW."person_no";

    IF NEW."team_no" NOT IN (v_home_team_no, v_away_team_no) THEN
        RAISE EXCEPTION 'Goal team_no (%) is not participating in Match %.', NEW."team_no", NEW."match_no";
    END IF;

    IF NEW."goal_type" = 'Own-goal' AND NEW."team_no" = v_player_team_no THEN
        RAISE EXCEPTION 'An Own-goal must be credited to the opposing team, not the scorer''s team (%).', v_player_team_no;
    ELSIF NEW."goal_type" <> 'Own-goal' AND NEW."team_no" <> v_player_team_no THEN
        RAISE EXCEPTION 'Goal of type "%" must be credited to the scorer''s team (%).', NEW."goal_type", v_player_team_no;
    END IF;

    IF NEW."assist_person_no" IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM public."MatchPlayer" MP
            WHERE MP."match_no" = NEW."match_no"
              AND MP."person_no" = NEW."assist_person_no"
              AND MP."team_no" = NEW."team_no"
        ) THEN
            RAISE EXCEPTION 'Assisting player (person_no = %) must participate in Match % for the credited team (%).',
                NEW."assist_person_no", NEW."match_no", NEW."team_no";
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER "goalTeamConsistencyTrigger"
    BEFORE INSERT OR UPDATE ON public."Goal"
    FOR EACH ROW EXECUTE FUNCTION public."checkGoalTeamConsistency"();

INSERT INTO public."Country" ("Country_no", "Country_name", is_uefa_member) VALUES
(1, 'England', TRUE),
(2, 'Spain', TRUE),
(3, 'Portugal', TRUE),
(4, 'France', TRUE),
(5, 'Poland', TRUE),
(6, 'Brazil', FALSE);

INSERT INTO public."Stadium" (stadium_no, stadium_name, capacity, country_no) VALUES
(1, 'Old Trafford', 74310, 1),
(2, 'Santiago Bernabeu', 81044, 2);

INSERT INTO public."Team" (team_no, team_name, stadium_no, country_no) VALUES
(1, 'Manchester United', 1, 1),
(2, 'Real Madrid', 2, 2);

INSERT INTO public."Position" (position_no, position_name) VALUES
(1, 'Goalkeeper'),
(2, 'Defender'),
(3, 'Midfielder'),
(4, 'Forward');

INSERT INTO public."Stage" (stage_no, stage_name) VALUES
(1, 'Qualifying Round'),
(2, 'League Phase'),
(3, 'Knockout'),
(4, 'Final');

INSERT INTO public."Season" (season_no, season_name, is_finalized) VALUES
(1, '2026-2027', TRUE);

INSERT INTO public."SeasonTeam" (season_no, team_no) VALUES
(1, 1),
(1, 2);

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (1, 'Bruno', 'Fernandes', '1994-09-08', 'Player', 3)
    RETURNING person_no
)
INSERT INTO public."Player" (person_no, position_no, height_cm)
SELECT person_no, 3, 179 FROM new_person;

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (2, 'Kobbie', 'Mainoo', '2005-04-19', 'Player', 1)
    RETURNING person_no
)
INSERT INTO public."Player" (person_no, position_no, height_cm)
SELECT person_no, 3, 180 FROM new_person;

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (3, 'Kylian', 'Mbappe', '1998-12-20', 'Player', 4)
    RETURNING person_no
)
INSERT INTO public."Player" (person_no, position_no, height_cm)
SELECT person_no, 4, 178 FROM new_person;

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (4, 'Jude', 'Bellingham', '2003-06-29', 'Player', 1)
    RETURNING person_no
)
INSERT INTO public."Player" (person_no, position_no, height_cm)
SELECT person_no, 3, 186 FROM new_person;

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (5, 'Ruben', 'Amorim', '1985-01-27', 'Coach', 3)
    RETURNING person_no
)
INSERT INTO public."Coach" (person_no, team_no, coach_role, license_level)
SELECT person_no, 1, 'Head Coach', 'UEFA Pro' FROM new_person;

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (6, 'Xabi', 'Alonso', '1981-11-25', 'Coach', 2)
    RETURNING person_no
)
INSERT INTO public."Coach" (person_no, team_no, coach_role, license_level)
SELECT person_no, 2, 'Head Coach', 'UEFA Pro' FROM new_person;

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (7, 'Szymon', 'Marciniak', '1981-01-07', 'Referee', 5)
    RETURNING person_no
)
INSERT INTO public."Referee" (person_no, referee_category, fifa_since_year)
SELECT person_no, 'Elite', 2011 FROM new_person;

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (8, 'Clement', 'Turpin', '1982-05-16', 'Referee', 4)
    RETURNING person_no
)
INSERT INTO public."Referee" (person_no, referee_category, fifa_since_year)
SELECT person_no, 'Elite', 2010 FROM new_person;

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (9, 'Ahmet', 'Yilmaz', '2001-05-12', 'Fan', 1)
    RETURNING person_no
)
INSERT INTO public."Fan" (person_no, email)
SELECT person_no, 'ahmet.yilmaz@gmail.com' FROM new_person;

WITH new_person AS (
    INSERT INTO public."Person" (person_no, first_name, last_name, date_of_birth, person_type, nationality_no)
    VALUES (10, 'Elena', 'Garcia', '1999-08-24', 'Fan', 2)
    RETURNING person_no
)
INSERT INTO public."Fan" (person_no, email)
SELECT person_no, 'elena.garcia@outlook.com' FROM new_person;

INSERT INTO public."SeasonPlayer" (season_no, team_no, person_no, shirt_number) VALUES
(1, 1, 1, 8),
(1, 1, 2, 37),
(1, 2, 3, 9),
(1, 2, 4, 5);

INSERT INTO public."Match" (match_no, season_no, stage_no, home_team_no, away_team_no, stadium_no, match_datetime, is_played) VALUES
(1, 1, 2, 1, 2, 1, '2026-10-21 21:00:00', TRUE),
(2, 1, 2, 2, 1, 2, '2027-01-20 21:00:00', FALSE);

INSERT INTO public."MatchPlayer" (match_no, person_no, is_starter, minutes_played, goals, assists, season_no, team_no) VALUES
(1, 1, TRUE, 90, 0, 0, 1, 1),
(1, 2, TRUE, 90, 0, 0, 1, 1),
(1, 3, TRUE, 90, 0, 0, 1, 2),
(1, 4, TRUE, 90, 0, 0, 1, 2);

INSERT INTO public."MatchReferee" (match_no, person_no, referee_role) VALUES
(1, 7, 'Main Referee'),
(1, 8, 'Fourth Official');

INSERT INTO public."Goal" (goal_no, match_no, team_no, person_no, goal_minute, goal_type, assist_person_no) VALUES
(1, 1, 1, 1, 28, 'Normal', 2),
(2, 1, 2, 3, 64, 'Penalty', NULL);

INSERT INTO public."Card" (card_no, match_no, person_no, card_minute, card_type) VALUES
(1, 1, 4, 55, 'Yellow');

INSERT INTO public."Ticket" (ticket_no, match_no, fan_no, seat_number, price) VALUES
(1, 2, 9,  'N-101', 125.00),
(2, 2, 10, 'S-204', 125.00);

SELECT setval(pg_get_serial_sequence('public."Country"', 'Country_no'), COALESCE((SELECT MAX("Country_no") FROM public."Country"), 1));
SELECT setval(pg_get_serial_sequence('public."Stadium"', 'stadium_no'), COALESCE((SELECT MAX(stadium_no) FROM public."Stadium"), 1));
SELECT setval(pg_get_serial_sequence('public."Team"', 'team_no'), COALESCE((SELECT MAX(team_no) FROM public."Team"), 1));
SELECT setval(pg_get_serial_sequence('public."Position"', 'position_no'), COALESCE((SELECT MAX(position_no) FROM public."Position"), 1));
SELECT setval(pg_get_serial_sequence('public."Stage"', 'stage_no'), COALESCE((SELECT MAX(stage_no) FROM public."Stage"), 1));
SELECT setval(pg_get_serial_sequence('public."Person"', 'person_no'), COALESCE((SELECT MAX(person_no) FROM public."Person"), 1));
SELECT setval(pg_get_serial_sequence('public."Season"', 'season_no'), COALESCE((SELECT MAX(season_no) FROM public."Season"), 1));
SELECT setval(pg_get_serial_sequence('public."Match"', 'match_no'), COALESCE((SELECT MAX(match_no) FROM public."Match"), 1));
SELECT setval(pg_get_serial_sequence('public."Goal"', 'goal_no'), COALESCE((SELECT MAX(goal_no) FROM public."Goal"), 1));
SELECT setval(pg_get_serial_sequence('public."Card"', 'card_no'), COALESCE((SELECT MAX(card_no) FROM public."Card"), 1));
SELECT setval(pg_get_serial_sequence('public."Ticket"', 'ticket_no'), COALESCE((SELECT MAX(ticket_no) FROM public."Ticket"), 1));
