SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

CREATE FUNCTION public."checkGoalTeamConsistency"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_home_team_no   INTEGER;
    v_away_team_no   INTEGER;
    v_player_team_no INTEGER;
    v_assist_team_no INTEGER;
BEGIN
    SELECT M."home_team_no", M."away_team_no"
    INTO v_home_team_no, v_away_team_no
    FROM public."Match" M
    WHERE M."match_no" = NEW."match_no";

    SELECT MP."team_no"
    INTO v_player_team_no
    FROM public."MatchPlayer" MP
    WHERE MP."match_no" = NEW."match_no" AND MP."person_no" = NEW."person_no";

    IF v_player_team_no IS NULL THEN
        RAISE EXCEPTION 'Scorer (person_no = %) did not participate in Match %.', NEW."person_no", NEW."match_no";
    END IF;

    IF NEW."team_no" NOT IN (v_home_team_no, v_away_team_no) THEN
        RAISE EXCEPTION 'Goal team_no (%) is not participating in Match %.', NEW."team_no", NEW."match_no";
    END IF;

    IF NEW."goal_type" = 'Own-goal' AND NEW."team_no" = v_player_team_no THEN
        RAISE EXCEPTION 'An Own-goal must be credited to the opposing team, not the scorer''s team (%).', v_player_team_no;
    ELSIF NEW."goal_type" <> 'Own-goal' AND NEW."team_no" <> v_player_team_no THEN
        RAISE EXCEPTION 'Goal of type "%" must be credited to the scorer''s team (%).', NEW."goal_type", v_player_team_no;
    END IF;

    IF NEW."assist_person_no" IS NOT NULL THEN
        IF NEW."goal_type" <> 'Normal' THEN
            RAISE EXCEPTION 'Assists are only allowed for Normal goals (not "%").', NEW."goal_type";
        END IF;

        IF NEW."assist_person_no" = NEW."person_no" THEN
            RAISE EXCEPTION 'A player cannot assist their own goal (person_no = %).', NEW."person_no";
        END IF;

        SELECT MP."team_no"
        INTO v_assist_team_no
        FROM public."MatchPlayer" MP
        WHERE MP."match_no" = NEW."match_no"
          AND MP."person_no" = NEW."assist_person_no";

        IF v_assist_team_no IS NULL THEN
            RAISE EXCEPTION 'Assisting player (person_no = %) did not participate in Match %.',
                NEW."assist_person_no", NEW."match_no";
        END IF;

        IF v_assist_team_no <> v_player_team_no OR v_assist_team_no <> NEW."team_no" THEN
            RAISE EXCEPTION 'Assisting player (person_no = %) must play for the same team as the scorer (team_no = %).',
                NEW."assist_person_no", v_player_team_no;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION public."checkMatchPlayerConsistency"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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

CREATE FUNCTION public."checkMatchTeamsInSeason"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public."SeasonTeam"
        WHERE "season_no" = NEW."season_no"
          AND "team_no" = NEW."home_team_no"
    ) THEN
        RAISE EXCEPTION 'Home team (team_no = %) is not registered in season %.',
            NEW."home_team_no", NEW."season_no";
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public."SeasonTeam"
        WHERE "season_no" = NEW."season_no"
          AND "team_no" = NEW."away_team_no"
    ) THEN
        RAISE EXCEPTION 'Away team (team_no = %) is not registered in season %.',
            NEW."away_team_no", NEW."season_no";
    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION public."checkPersonHasSubtype"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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

CREATE FUNCTION public."checkSeasonFinalizeTeamCount"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_team_count INTEGER;
BEGIN
    IF NEW."is_finalized" IS TRUE AND (TG_OP = 'INSERT' OR OLD."is_finalized" IS DISTINCT FROM TRUE) THEN
        SELECT COUNT(*)
        INTO v_team_count
        FROM public."SeasonTeam" ST
        WHERE ST."season_no" = NEW."season_no";

        IF v_team_count <> 36 THEN
            RAISE EXCEPTION 'Season % cannot be finalized: exactly 36 teams are required (currently %).', NEW."season_name", v_team_count;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION public."checkSeasonNotFinalized"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_season_no   INTEGER;
    v_season_name VARCHAR(30);
    v_finalized   BOOLEAN;
BEGIN
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        IF TG_TABLE_NAME IN ('SeasonTeam', 'SeasonPlayer', 'Match') THEN
            v_season_no := NEW."season_no";
        ELSE
            SELECT M."season_no"
            INTO v_season_no
            FROM public."Match" M
            WHERE M."match_no" = NEW."match_no";
        END IF;

        IF v_season_no IS NOT NULL THEN
            SELECT S."season_name", S."is_finalized"
            INTO v_season_name, v_finalized
            FROM public."Season" S
            WHERE S."season_no" = v_season_no;

            IF v_finalized IS TRUE THEN
                RAISE EXCEPTION 'Season % is finalized (locked). Unlock the season first to make changes.', v_season_name;
            END IF;
        END IF;
    END IF;

    IF TG_OP IN ('DELETE', 'UPDATE') THEN
        IF TG_TABLE_NAME IN ('SeasonTeam', 'SeasonPlayer', 'Match') THEN
            v_season_no := OLD."season_no";
        ELSE
            SELECT M."season_no"
            INTO v_season_no
            FROM public."Match" M
            WHERE M."match_no" = OLD."match_no";
        END IF;

        IF v_season_no IS NOT NULL THEN
            SELECT S."season_name", S."is_finalized"
            INTO v_season_name, v_finalized
            FROM public."Season" S
            WHERE S."season_no" = v_season_no;

            IF v_finalized IS TRUE THEN
                RAISE EXCEPTION 'Season % is finalized (locked). Unlock the season first to make changes.', v_season_name;
            END IF;
        END IF;
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION public."checkSeasonTeamLimit"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    team_count INTEGER;
BEGIN
    PERFORM 1
    FROM public."Season"
    WHERE "season_no" = NEW."season_no"
    FOR UPDATE;

    SELECT COUNT(*)
    INTO team_count
    FROM public."SeasonTeam"
    WHERE "season_no" = NEW."season_no";

    IF TG_OP = 'UPDATE' AND OLD."season_no" = NEW."season_no" THEN
        team_count := team_count - 1;
    END IF;

    IF team_count >= 36 THEN
        RAISE EXCEPTION 'A season cannot have more than 36 teams.';
    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION public."checkSubtypeInsertMatchesPerson"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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

CREATE FUNCTION public."checkSubtypeNotOrphaned"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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

CREATE FUNCTION public."checkTeamNotInFinalizedSeason"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_season_name VARCHAR(30);
BEGIN
    SELECT S."season_name"
    INTO v_season_name
    FROM public."SeasonTeam" ST
    JOIN public."Season" S ON S."season_no" = ST."season_no"
    WHERE ST."team_no" = OLD."team_no"
      AND S."is_finalized" = TRUE
    LIMIT 1;

    IF v_season_name IS NOT NULL THEN
        IF TG_OP = 'DELETE' THEN
            RAISE EXCEPTION 'Cannot delete team "%" because it belongs to finalized season %. Unlock the season first.',
                OLD."team_name", v_season_name;
        ELSIF TG_OP = 'UPDATE' AND (
            NEW."team_name"  IS DISTINCT FROM OLD."team_name" OR
            NEW."stadium_no" IS DISTINCT FROM OLD."stadium_no" OR
            NEW."country_no" IS DISTINCT FROM OLD."country_no"
        ) THEN
            RAISE EXCEPTION 'Cannot modify team "%" (name, stadium, or country) because it belongs to finalized season %. Unlock the season first.',
                OLD."team_name", v_season_name;
        END IF;
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION public."checkTicketSale"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_is_played      BOOLEAN;
    v_match_datetime TIMESTAMP;
    v_capacity       INTEGER;
    v_sold_count     INTEGER;
BEGIN
    SELECT M."is_played", M."match_datetime", S."capacity"
    INTO v_is_played, v_match_datetime, v_capacity
    FROM public."Match" M
    JOIN public."Stadium" S ON S."stadium_no" = M."stadium_no"
    WHERE M."match_no" = NEW."match_no"
    FOR UPDATE OF M;

    IF v_is_played IS TRUE THEN
        RAISE EXCEPTION 'Tickets cannot be sold for an already played match (match_no = %).', NEW."match_no";
    END IF;

    IF v_match_datetime <= NOW() THEN
        RAISE EXCEPTION 'Tickets cannot be sold for a match that has already started or passed (match_no = %).', NEW."match_no";
    END IF;

    IF TG_OP = 'INSERT' THEN
        SELECT COUNT(*) INTO v_sold_count
        FROM public."Ticket"
        WHERE "match_no" = NEW."match_no";
    ELSE
        SELECT COUNT(*) INTO v_sold_count
        FROM public."Ticket"
        WHERE "match_no" = NEW."match_no"
          AND "ticket_no" <> OLD."ticket_no";
    END IF;

    IF v_sold_count >= v_capacity THEN
        RAISE EXCEPTION 'Stadium capacity (%) reached for match %.', v_capacity, NEW."match_no";
    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION public."checkUEFACountry"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM "Country"
        WHERE "Country_no" = NEW."country_no"
          AND "is_uefa_member" = TRUE
    ) THEN
        RAISE EXCEPTION
            'The team must belong to a UEFA member country.';
    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION public."checkUniqueMatchRefereeRole"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF EXISTS (
            SELECT 1
            FROM public."MatchReferee" MR
            WHERE MR."match_no" = NEW."match_no"
              AND LOWER(TRIM(MR."referee_role")) = LOWER(TRIM(NEW."referee_role"))
        ) THEN
            RAISE EXCEPTION 'A referee is already assigned as % for match %.',
                NEW."referee_role", NEW."match_no";
        END IF;
    ELSIF TG_OP = 'UPDATE' THEN
        IF EXISTS (
            SELECT 1
            FROM public."MatchReferee" MR
            WHERE MR."match_no" = NEW."match_no"
              AND LOWER(TRIM(MR."referee_role")) = LOWER(TRIM(NEW."referee_role"))
              AND MR."person_no" <> OLD."person_no"
        ) THEN
            RAISE EXCEPTION 'A referee is already assigned as % for match %.',
                NEW."referee_role", NEW."match_no";
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION public."getMatchLineup"(p_match_no integer) RETURNS TABLE(person_no integer, team_no integer, is_starter boolean, minutes_played smallint, goals smallint, assists smallint)
    LANGUAGE plpgsql
    AS $$
BEGIN
    RETURN QUERY
    SELECT
        MP."person_no",
        MP."team_no",
        MP."is_starter",
        MP."minutes_played",
        MP."goals",
        MP."assists"
    FROM "MatchPlayer" MP
    WHERE MP."match_no" = p_match_no
    ORDER BY MP."team_no", MP."is_starter" DESC, MP."person_no";
END;
$$;

CREATE FUNCTION public."getSeasonMatches"(p_season_no integer) RETURNS TABLE(match_no integer, stage_name character varying, home_team character varying, away_team character varying, stadium_name character varying, match_datetime timestamp without time zone, is_played boolean)
    LANGUAGE plpgsql
    AS $$
BEGIN
    RETURN QUERY
    SELECT
        M."match_no",
        S."stage_name"::VARCHAR,
        HT."team_name"::VARCHAR,
        AT."team_name"::VARCHAR,
        ST."stadium_name"::VARCHAR,
        M."match_datetime"::TIMESTAMP,
        M."is_played"
    FROM "Match" M
    JOIN "Stage" S
        ON S."stage_no" = M."stage_no"
    JOIN "Team" HT
        ON HT."team_no" = M."home_team_no"
    JOIN "Team" AT
        ON AT."team_no" = M."away_team_no"
    JOIN "Stadium" ST
        ON ST."stadium_no" = M."stadium_no"
    WHERE M."season_no" = p_season_no
    ORDER BY M."match_datetime";
END;
$$;

CREATE FUNCTION public."getSeasonTeams"(p_season_no integer) RETURNS TABLE(team_no integer, team_name character varying)
    LANGUAGE plpgsql
    AS $$
BEGIN
    RETURN QUERY
    SELECT
        T."team_no",
        T."team_name"::VARCHAR
    FROM "SeasonTeam" ST
    JOIN "Team" T
        ON T."team_no" = ST."team_no"
    WHERE ST."season_no" = p_season_no
    ORDER BY T."team_name";
END;
$$;

CREATE FUNCTION public."getTeamPlayers"(p_season_no integer, p_team_no integer) RETURNS TABLE(person_no integer, shirt_number smallint, position_no integer, height_cm smallint)
    LANGUAGE plpgsql
    AS $$
BEGIN
    RETURN QUERY
    SELECT
        SP."person_no",
        SP."shirt_number",
        P."position_no",
        P."height_cm"
    FROM "SeasonPlayer" SP
    JOIN "Player" P
        ON P."person_no" = SP."person_no"
    WHERE SP."season_no" = p_season_no
      AND SP."team_no" = p_team_no
    ORDER BY SP."shirt_number";
END;
$$;

CREATE FUNCTION public."syncMatchPlayerGoalStats"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD."match_no" IS DISTINCT FROM NEW."match_no" THEN
        UPDATE public."MatchPlayer" MP
        SET
            "goals" = COALESCE((
                SELECT COUNT(*)::smallint FROM public."Goal" G
                WHERE G."match_no" = MP."match_no" AND G."person_no" = MP."person_no" AND G."goal_type" <> 'Own-goal'
            ), 0),
            "assists" = COALESCE((
                SELECT COUNT(*)::smallint FROM public."Goal" G
                WHERE G."match_no" = MP."match_no" AND G."assist_person_no" = MP."person_no"
            ), 0)
        WHERE MP."match_no" = OLD."match_no";
    END IF;

    UPDATE public."MatchPlayer" MP
    SET
        "goals" = COALESCE((
            SELECT COUNT(*)::smallint FROM public."Goal" G
            WHERE G."match_no" = MP."match_no" AND G."person_no" = MP."person_no" AND G."goal_type" <> 'Own-goal'
        ), 0),
        "assists" = COALESCE((
            SELECT COUNT(*)::smallint FROM public."Goal" G
            WHERE G."match_no" = MP."match_no" AND G."assist_person_no" = MP."person_no"
        ), 0)
    WHERE MP."match_no" = CASE WHEN TG_OP = 'DELETE' THEN OLD."match_no" ELSE NEW."match_no" END;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;

SET default_tablespace = '';

SET default_table_access_method = heap;

CREATE TABLE public."Card" (
    card_no integer NOT NULL,
    match_no integer NOT NULL,
    person_no integer NOT NULL,
    card_minute smallint NOT NULL,
    card_type character varying(10) NOT NULL,
    CONSTRAINT "cardMinuteCheck" CHECK (((card_minute >= 1) AND (card_minute <= 130))),
    CONSTRAINT "cardTypeCheck" CHECK (((card_type)::text = ANY ((ARRAY['Yellow'::character varying, 'Red'::character varying])::text[])))
);

CREATE SEQUENCE public."Card_card_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Card_card_no_seq" OWNED BY public."Card".card_no;

CREATE TABLE public."Coach" (
    person_no integer NOT NULL,
    team_no integer NOT NULL,
    coach_role character varying(50) NOT NULL,
    license_level character varying(30) NOT NULL
);

CREATE TABLE public."Country" (
    "Country_no" integer NOT NULL,
    "Country_name" character varying(100) NOT NULL,
    is_uefa_member boolean DEFAULT false NOT NULL
);

CREATE SEQUENCE public."Country_Country_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Country_Country_no_seq" OWNED BY public."Country"."Country_no";

CREATE TABLE public."Fan" (
    person_no integer NOT NULL,
    email character varying(100) NOT NULL,
    CONSTRAINT "fanEmailCheck" CHECK (((email)::text ~* '^[A-Za-z0-9._%+-]+@(gmail\.com|outlook\.com|hotmail\.com|yahoo\.com)$'::text))
);

CREATE TABLE public."Goal" (
    goal_no integer NOT NULL,
    match_no integer NOT NULL,
    team_no integer NOT NULL,
    person_no integer NOT NULL,
    goal_minute smallint NOT NULL,
    goal_type character varying(30) NOT NULL,
    assist_person_no integer,
    CONSTRAINT "goalAssistDifferentPlayer" CHECK (((assist_person_no IS NULL) OR (assist_person_no <> person_no))),
    CONSTRAINT "goalAssistNormalOnlyCheck" CHECK ((((goal_type)::text = 'Normal'::text) OR (assist_person_no IS NULL))),
    CONSTRAINT "goalMinuteCheck" CHECK (((goal_minute >= 1) AND (goal_minute <= 130))),
    CONSTRAINT "goalTypeCheck" CHECK (((goal_type)::text = ANY ((ARRAY['Normal'::character varying, 'Penalty'::character varying, 'Set-piece'::character varying, 'Own-goal'::character varying])::text[])))
);

CREATE SEQUENCE public."Goal_goal_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Goal_goal_no_seq" OWNED BY public."Goal".goal_no;

CREATE TABLE public."Match" (
    match_no integer NOT NULL,
    season_no integer NOT NULL,
    stage_no integer NOT NULL,
    home_team_no integer NOT NULL,
    away_team_no integer NOT NULL,
    stadium_no integer NOT NULL,
    match_datetime timestamp without time zone NOT NULL,
    is_played boolean DEFAULT false NOT NULL,
    CONSTRAINT "matchDifferentTeamsCheck" CHECK ((home_team_no <> away_team_no))
);

CREATE TABLE public."MatchPlayer" (
    match_no integer NOT NULL,
    person_no integer NOT NULL,
    is_starter boolean NOT NULL,
    minutes_played smallint DEFAULT 0 NOT NULL,
    goals smallint DEFAULT 0 NOT NULL,
    assists smallint DEFAULT 0 NOT NULL,
    season_no integer NOT NULL,
    team_no integer NOT NULL,
    CONSTRAINT "matchPlayerAssistsCheck" CHECK ((assists >= 0)),
    CONSTRAINT "matchPlayerGoalsCheck" CHECK ((goals >= 0)),
    CONSTRAINT "matchPlayerMinutesCheck" CHECK (((minutes_played >= 0) AND (minutes_played <= 130)))
);

CREATE TABLE public."MatchReferee" (
    match_no integer NOT NULL,
    person_no integer NOT NULL,
    referee_role character varying(30) NOT NULL,
    CONSTRAINT "matchRefereeRoleCheck" CHECK (((referee_role)::text = ANY ((ARRAY['Main Referee'::character varying, 'Assistant Referee 1'::character varying, 'Assistant Referee 2'::character varying, 'Fourth Official'::character varying, 'VAR'::character varying])::text[])))
);

CREATE SEQUENCE public."Match_match_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Match_match_no_seq" OWNED BY public."Match".match_no;

CREATE TABLE public."Person" (
    person_no integer NOT NULL,
    first_name character varying(50) NOT NULL,
    last_name character varying(50) NOT NULL,
    date_of_birth date,
    person_type character varying(20) NOT NULL,
    nationality_no integer NOT NULL,
    CONSTRAINT "personTypeCheck" CHECK (((person_type)::text = ANY ((ARRAY['Player'::character varying, 'Coach'::character varying, 'Referee'::character varying, 'Fan'::character varying])::text[])))
);

CREATE SEQUENCE public."Person_person_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Person_person_no_seq" OWNED BY public."Person".person_no;

CREATE TABLE public."Player" (
    person_no integer NOT NULL,
    position_no integer NOT NULL,
    height_cm smallint NOT NULL,
    CONSTRAINT "playerHeightCheck" CHECK (((height_cm >= 0) AND (height_cm <= 300)))
);

CREATE TABLE public."Position" (
    position_no integer NOT NULL,
    position_name character varying(50) NOT NULL
);

CREATE SEQUENCE public."Position_position_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Position_position_no_seq" OWNED BY public."Position".position_no;

CREATE TABLE public."Referee" (
    person_no integer NOT NULL,
    referee_category character varying(50) NOT NULL,
    fifa_since_year smallint,
    CONSTRAINT "refereeYearCheck" CHECK (((fifa_since_year IS NULL) OR (fifa_since_year > 1904)))
);

CREATE TABLE public."Season" (
    season_no integer NOT NULL,
    season_name character varying(30) NOT NULL,
    is_finalized boolean DEFAULT false NOT NULL,
    CONSTRAINT "seasonNameCheck" CHECK ((((season_name)::text ~ '^(199[2-9]|20[0-9]{2})-(199[3-9]|20[0-9]{2})$'::text) AND ((split_part((season_name)::text, '-'::text, 2))::integer = ((split_part((season_name)::text, '-'::text, 1))::integer + 1))))
);

CREATE TABLE public."SeasonPlayer" (
    season_no integer NOT NULL,
    team_no integer NOT NULL,
    person_no integer NOT NULL,
    shirt_number smallint NOT NULL,
    CONSTRAINT "seasonPlayerShirtCheck" CHECK (((shirt_number >= 1) AND (shirt_number <= 99)))
);

CREATE TABLE public."SeasonTeam" (
    season_no integer NOT NULL,
    team_no integer NOT NULL
);

CREATE SEQUENCE public."Season_season_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Season_season_no_seq" OWNED BY public."Season".season_no;

CREATE TABLE public."Stadium" (
    stadium_no integer NOT NULL,
    stadium_name character varying(100) NOT NULL,
    capacity integer NOT NULL,
    country_no integer NOT NULL,
    CONSTRAINT "stadiumCapacityCheck" CHECK ((capacity >= 0))
);

CREATE SEQUENCE public."Stadium_stadium_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Stadium_stadium_no_seq" OWNED BY public."Stadium".stadium_no;

CREATE TABLE public."Stage" (
    stage_no integer NOT NULL,
    stage_name character varying(50) NOT NULL,
    CONSTRAINT "stageNameCheck" CHECK (((stage_name)::text = ANY ((ARRAY['Qualifying Round'::character varying, 'League Phase'::character varying, 'Knockout'::character varying, 'Final'::character varying])::text[])))
);

CREATE SEQUENCE public."Stage_stage_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Stage_stage_no_seq" OWNED BY public."Stage".stage_no;

CREATE TABLE public."Team" (
    team_no integer NOT NULL,
    team_name character varying(100) NOT NULL,
    stadium_no integer NOT NULL,
    country_no integer NOT NULL
);

CREATE SEQUENCE public."Team_team_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Team_team_no_seq" OWNED BY public."Team".team_no;

CREATE TABLE public."Ticket" (
    ticket_no integer NOT NULL,
    match_no integer NOT NULL,
    fan_no integer NOT NULL,
    seat_number character varying(20) NOT NULL,
    price numeric(10,2) NOT NULL,
    CONSTRAINT "ticketPriceCheck" CHECK ((price >= (0)::numeric))
);

CREATE SEQUENCE public."Ticket_ticket_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public."Ticket_ticket_no_seq" OWNED BY public."Ticket".ticket_no;

ALTER TABLE ONLY public."Card" ALTER COLUMN card_no SET DEFAULT nextval('public."Card_card_no_seq"'::regclass);

ALTER TABLE ONLY public."Country" ALTER COLUMN "Country_no" SET DEFAULT nextval('public."Country_Country_no_seq"'::regclass);

ALTER TABLE ONLY public."Goal" ALTER COLUMN goal_no SET DEFAULT nextval('public."Goal_goal_no_seq"'::regclass);

ALTER TABLE ONLY public."Match" ALTER COLUMN match_no SET DEFAULT nextval('public."Match_match_no_seq"'::regclass);

ALTER TABLE ONLY public."Person" ALTER COLUMN person_no SET DEFAULT nextval('public."Person_person_no_seq"'::regclass);

ALTER TABLE ONLY public."Position" ALTER COLUMN position_no SET DEFAULT nextval('public."Position_position_no_seq"'::regclass);

ALTER TABLE ONLY public."Season" ALTER COLUMN season_no SET DEFAULT nextval('public."Season_season_no_seq"'::regclass);

ALTER TABLE ONLY public."Stadium" ALTER COLUMN stadium_no SET DEFAULT nextval('public."Stadium_stadium_no_seq"'::regclass);

ALTER TABLE ONLY public."Stage" ALTER COLUMN stage_no SET DEFAULT nextval('public."Stage_stage_no_seq"'::regclass);

ALTER TABLE ONLY public."Team" ALTER COLUMN team_no SET DEFAULT nextval('public."Team_team_no_seq"'::regclass);

ALTER TABLE ONLY public."Ticket" ALTER COLUMN ticket_no SET DEFAULT nextval('public."Ticket_ticket_no_seq"'::regclass);

INSERT INTO public."Card" VALUES (1, 1, 56, 56, 'Yellow');
INSERT INTO public."Card" VALUES (2, 1, 209, 85, 'Yellow');
INSERT INTO public."Card" VALUES (3, 2, 143, 69, 'Yellow');
INSERT INTO public."Card" VALUES (4, 2, 83, 23, 'Yellow');
INSERT INTO public."Card" VALUES (5, 2, 81, 83, 'Yellow');
INSERT INTO public."Card" VALUES (6, 3, 137, 82, 'Yellow');
INSERT INTO public."Card" VALUES (7, 3, 434, 36, 'Yellow');
INSERT INTO public."Card" VALUES (8, 4, 246, 20, 'Yellow');
INSERT INTO public."Card" VALUES (9, 4, 325, 49, 'Yellow');
INSERT INTO public."Card" VALUES (10, 4, 320, 59, 'Yellow');
INSERT INTO public."Card" VALUES (11, 5, 301, 33, 'Yellow');
INSERT INTO public."Card" VALUES (12, 5, 265, 62, 'Yellow');
INSERT INTO public."Card" VALUES (13, 6, 331, 46, 'Yellow');
INSERT INTO public."Card" VALUES (14, 6, 199, 75, 'Yellow');
INSERT INTO public."Card" VALUES (15, 6, 200, 73, 'Yellow');
INSERT INTO public."Card" VALUES (16, 7, 102, 59, 'Yellow');
INSERT INTO public."Card" VALUES (17, 7, 178, 88, 'Yellow');
INSERT INTO public."Card" VALUES (18, 8, 408, 72, 'Yellow');
INSERT INTO public."Card" VALUES (19, 8, 418, 26, 'Yellow');
INSERT INTO public."Card" VALUES (20, 8, 424, 87, 'Yellow');
INSERT INTO public."Card" VALUES (21, 9, 253, 85, 'Yellow');
INSERT INTO public."Card" VALUES (22, 9, 93, 39, 'Yellow');
INSERT INTO public."Card" VALUES (23, 10, 280, 23, 'Yellow');
INSERT INTO public."Card" VALUES (24, 10, 71, 52, 'Yellow');
INSERT INTO public."Card" VALUES (25, 10, 67, 63, 'Yellow');
INSERT INTO public."Card" VALUES (26, 11, 290, 36, 'Yellow');
INSERT INTO public."Card" VALUES (27, 11, 389, 65, 'Yellow');
INSERT INTO public."Card" VALUES (28, 12, 400, 49, 'Yellow');
INSERT INTO public."Card" VALUES (29, 12, 188, 78, 'Yellow');
INSERT INTO public."Card" VALUES (30, 12, 190, 77, 'Red');
INSERT INTO public."Card" VALUES (31, 13, 168, 62, 'Yellow');
INSERT INTO public."Card" VALUES (32, 13, 343, 16, 'Yellow');
INSERT INTO public."Card" VALUES (33, 14, 309, 75, 'Yellow');
INSERT INTO public."Card" VALUES (34, 14, 365, 29, 'Yellow');
INSERT INTO public."Card" VALUES (35, 14, 368, 53, 'Yellow');
INSERT INTO public."Card" VALUES (36, 15, 113, 88, 'Yellow');
INSERT INTO public."Card" VALUES (37, 15, 121, 42, 'Yellow');
INSERT INTO public."Card" VALUES (38, 16, 154, 26, 'Yellow');
INSERT INTO public."Card" VALUES (39, 16, 224, 55, 'Yellow');
INSERT INTO public."Card" VALUES (40, 16, 225, 67, 'Yellow');
INSERT INTO public."Card" VALUES (41, 17, 2, 39, 'Yellow');
INSERT INTO public."Card" VALUES (42, 17, 356, 68, 'Yellow');
INSERT INTO public."Card" VALUES (43, 18, 380, 52, 'Yellow');
INSERT INTO public."Card" VALUES (44, 18, 235, 81, 'Yellow');
INSERT INTO public."Card" VALUES (45, 18, 233, 81, 'Yellow');
INSERT INTO public."Card" VALUES (46, 19, 235, 65, 'Yellow');
INSERT INTO public."Card" VALUES (47, 19, 399, 19, 'Yellow');
INSERT INTO public."Card" VALUES (48, 20, 352, 78, 'Yellow');
INSERT INTO public."Card" VALUES (49, 20, 376, 32, 'Yellow');
INSERT INTO public."Card" VALUES (50, 20, 374, 57, 'Yellow');
INSERT INTO public."Card" VALUES (51, 21, 199, 16, 'Yellow');
INSERT INTO public."Card" VALUES (52, 21, 145, 45, 'Yellow');
INSERT INTO public."Card" VALUES (53, 22, 66, 29, 'Yellow');
INSERT INTO public."Card" VALUES (54, 22, 245, 58, 'Yellow');
INSERT INTO public."Card" VALUES (55, 22, 246, 71, 'Yellow');
INSERT INTO public."Card" VALUES (56, 23, 89, 42, 'Yellow');
INSERT INTO public."Card" VALUES (57, 23, 2, 71, 'Yellow');
INSERT INTO public."Card" VALUES (58, 24, 224, 55, 'Yellow');
INSERT INTO public."Card" VALUES (59, 24, 313, 84, 'Yellow');
INSERT INTO public."Card" VALUES (60, 24, 310, 85, 'Red');
INSERT INTO public."Card" VALUES (61, 25, 434, 68, 'Yellow');
INSERT INTO public."Card" VALUES (62, 25, 279, 22, 'Yellow');
INSERT INTO public."Card" VALUES (63, 26, 191, 81, 'Yellow');
INSERT INTO public."Card" VALUES (64, 26, 100, 35, 'Yellow');
INSERT INTO public."Card" VALUES (65, 26, 101, 61, 'Yellow');
INSERT INTO public."Card" VALUES (66, 27, 421, 19, 'Yellow');
INSERT INTO public."Card" VALUES (67, 27, 112, 48, 'Yellow');
INSERT INTO public."Card" VALUES (68, 28, 179, 32, 'Yellow');
INSERT INTO public."Card" VALUES (69, 28, 156, 61, 'Yellow');
INSERT INTO public."Card" VALUES (70, 28, 160, 75, 'Yellow');
INSERT INTO public."Card" VALUES (71, 29, 211, 45, 'Yellow');
INSERT INTO public."Card" VALUES (72, 29, 253, 74, 'Yellow');
INSERT INTO public."Card" VALUES (73, 30, 264, 58, 'Yellow');
INSERT INTO public."Card" VALUES (74, 30, 292, 87, 'Yellow');
INSERT INTO public."Card" VALUES (75, 30, 291, 89, 'Yellow');
INSERT INTO public."Card" VALUES (76, 31, 346, 71, 'Yellow');
INSERT INTO public."Card" VALUES (77, 31, 335, 25, 'Yellow');
INSERT INTO public."Card" VALUES (78, 32, 82, 84, 'Yellow');
INSERT INTO public."Card" VALUES (79, 32, 171, 38, 'Yellow');
INSERT INTO public."Card" VALUES (80, 32, 165, 65, 'Yellow');
INSERT INTO public."Card" VALUES (81, 33, 325, 22, 'Yellow');
INSERT INTO public."Card" VALUES (82, 33, 299, 51, 'Yellow');
INSERT INTO public."Card" VALUES (83, 34, 123, 35, 'Yellow');
INSERT INTO public."Card" VALUES (84, 34, 134, 64, 'Yellow');
INSERT INTO public."Card" VALUES (85, 34, 132, 79, 'Yellow');
INSERT INTO public."Card" VALUES (86, 35, 366, 48, 'Yellow');
INSERT INTO public."Card" VALUES (87, 35, 56, 77, 'Yellow');
INSERT INTO public."Card" VALUES (88, 36, 387, 61, 'Yellow');
INSERT INTO public."Card" VALUES (89, 36, 409, 15, 'Yellow');
INSERT INTO public."Card" VALUES (90, 36, 413, 55, 'Red');
INSERT INTO public."Card" VALUES (91, 37, 166, 74, 'Yellow');
INSERT INTO public."Card" VALUES (92, 37, 379, 28, 'Yellow');
INSERT INTO public."Card" VALUES (93, 38, 357, 87, 'Yellow');
INSERT INTO public."Card" VALUES (94, 38, 136, 41, 'Yellow');
INSERT INTO public."Card" VALUES (95, 38, 133, 69, 'Yellow');
INSERT INTO public."Card" VALUES (96, 39, 347, 25, 'Yellow');
INSERT INTO public."Card" VALUES (97, 39, 389, 54, 'Yellow');
INSERT INTO public."Card" VALUES (98, 40, 301, 38, 'Yellow');
INSERT INTO public."Card" VALUES (99, 40, 310, 67, 'Yellow');
INSERT INTO public."Card" VALUES (100, 40, 308, 83, 'Yellow');
INSERT INTO public."Card" VALUES (101, 41, 255, 51, 'Yellow');
INSERT INTO public."Card" VALUES (102, 41, 429, 80, 'Yellow');
INSERT INTO public."Card" VALUES (103, 42, 267, 64, 'Yellow');
INSERT INTO public."Card" VALUES (104, 42, 56, 18, 'Yellow');
INSERT INTO public."Card" VALUES (105, 42, 60, 59, 'Yellow');
INSERT INTO public."Card" VALUES (106, 43, 289, 77, 'Yellow');
INSERT INTO public."Card" VALUES (107, 43, 99, 31, 'Yellow');
INSERT INTO public."Card" VALUES (108, 44, 275, 15, 'Yellow');
INSERT INTO public."Card" VALUES (109, 44, 125, 44, 'Yellow');
INSERT INTO public."Card" VALUES (110, 44, 126, 73, 'Yellow');
INSERT INTO public."Card" VALUES (111, 45, 411, 28, 'Yellow');
INSERT INTO public."Card" VALUES (112, 45, 92, 57, 'Yellow');
INSERT INTO public."Card" VALUES (113, 46, 158, 41, 'Yellow');
INSERT INTO public."Card" VALUES (114, 46, 50, 70, 'Yellow');
INSERT INTO public."Card" VALUES (115, 46, 47, 87, 'Yellow');
INSERT INTO public."Card" VALUES (116, 47, 247, 54, 'Yellow');
INSERT INTO public."Card" VALUES (117, 47, 188, 83, 'Yellow');
INSERT INTO public."Card" VALUES (118, 48, 77, 67, 'Yellow');
INSERT INTO public."Card" VALUES (119, 48, 419, 21, 'Yellow');
INSERT INTO public."Card" VALUES (120, 48, 418, 63, 'Red');
INSERT INTO public."Card" VALUES (121, 49, 146, 80, 'Yellow');
INSERT INTO public."Card" VALUES (122, 49, 234, 34, 'Yellow');
INSERT INTO public."Card" VALUES (123, 50, 113, 18, 'Yellow');
INSERT INTO public."Card" VALUES (124, 50, 69, 47, 'Yellow');
INSERT INTO public."Card" VALUES (125, 50, 71, 77, 'Yellow');
INSERT INTO public."Card" VALUES (126, 51, 200, 31, 'Yellow');
INSERT INTO public."Card" VALUES (127, 51, 368, 60, 'Yellow');
INSERT INTO public."Card" VALUES (128, 52, 336, 44, 'Yellow');
INSERT INTO public."Card" VALUES (129, 52, 226, 73, 'Yellow');
INSERT INTO public."Card" VALUES (130, 52, 221, 53, 'Yellow');
INSERT INTO public."Card" VALUES (131, 53, 323, 57, 'Yellow');
INSERT INTO public."Card" VALUES (132, 53, 182, 86, 'Yellow');
INSERT INTO public."Card" VALUES (133, 54, 400, 70, 'Yellow');
INSERT INTO public."Card" VALUES (134, 54, 212, 24, 'Yellow');
INSERT INTO public."Card" VALUES (135, 54, 211, 67, 'Yellow');
INSERT INTO public."Card" VALUES (136, 55, 364, 83, 'Yellow');
INSERT INTO public."Card" VALUES (137, 55, 396, 37, 'Yellow');
INSERT INTO public."Card" VALUES (138, 56, 187, 21, 'Yellow');
INSERT INTO public."Card" VALUES (139, 56, 408, 50, 'Yellow');
INSERT INTO public."Card" VALUES (140, 56, 411, 81, 'Yellow');
INSERT INTO public."Card" VALUES (141, 57, 88, 34, 'Yellow');
INSERT INTO public."Card" VALUES (142, 57, 110, 63, 'Yellow');
INSERT INTO public."Card" VALUES (143, 58, 99, 47, 'Yellow');
INSERT INTO public."Card" VALUES (144, 58, 83, 76, 'Yellow');
INSERT INTO public."Card" VALUES (145, 58, 81, 57, 'Yellow');
INSERT INTO public."Card" VALUES (146, 59, 181, 60, 'Yellow');
INSERT INTO public."Card" VALUES (147, 59, 203, 14, 'Yellow');
INSERT INTO public."Card" VALUES (148, 60, 127, 73, 'Yellow');
INSERT INTO public."Card" VALUES (149, 60, 247, 27, 'Yellow');
INSERT INTO public."Card" VALUES (150, 60, 243, 71, 'Red');
INSERT INTO public."Card" VALUES (151, 61, 213, 86, 'Yellow');
INSERT INTO public."Card" VALUES (152, 61, 386, 40, 'Yellow');
INSERT INTO public."Card" VALUES (153, 62, 49, 24, 'Yellow');
INSERT INTO public."Card" VALUES (154, 62, 343, 53, 'Yellow');
INSERT INTO public."Card" VALUES (155, 62, 341, 85, 'Yellow');
INSERT INTO public."Card" VALUES (156, 63, 429, 37, 'Yellow');
INSERT INTO public."Card" VALUES (157, 63, 289, 66, 'Yellow');
INSERT INTO public."Card" VALUES (158, 64, 56, 50, 'Yellow');
INSERT INTO public."Card" VALUES (159, 64, 332, 79, 'Yellow');
INSERT INTO public."Card" VALUES (160, 64, 335, 61, 'Yellow');
INSERT INTO public."Card" VALUES (161, 65, 166, 63, 'Yellow');
INSERT INTO public."Card" VALUES (162, 65, 259, 17, 'Yellow');
INSERT INTO public."Card" VALUES (163, 66, 137, 76, 'Yellow');
INSERT INTO public."Card" VALUES (164, 66, 323, 30, 'Yellow');
INSERT INTO public."Card" VALUES (165, 66, 319, 75, 'Yellow');
INSERT INTO public."Card" VALUES (166, 67, 303, 14, 'Yellow');
INSERT INTO public."Card" VALUES (167, 67, 279, 43, 'Yellow');
INSERT INTO public."Card" VALUES (168, 68, 314, 27, 'Yellow');
INSERT INTO public."Card" VALUES (169, 68, 144, 56, 'Yellow');
INSERT INTO public."Card" VALUES (170, 68, 145, 89, 'Yellow');
INSERT INTO public."Card" VALUES (171, 69, 221, 40, 'Yellow');
INSERT INTO public."Card" VALUES (172, 69, 267, 69, 'Yellow');
INSERT INTO public."Card" VALUES (173, 70, 233, 53, 'Yellow');
INSERT INTO public."Card" VALUES (174, 70, 156, 82, 'Yellow');
INSERT INTO public."Card" VALUES (175, 70, 160, 65, 'Yellow');
INSERT INTO public."Card" VALUES (176, 71, 377, 66, 'Yellow');
INSERT INTO public."Card" VALUES (177, 71, 69, 20, 'Yellow');
INSERT INTO public."Card" VALUES (178, 72, 418, 79, 'Yellow');
INSERT INTO public."Card" VALUES (179, 72, 357, 33, 'Yellow');
INSERT INTO public."Card" VALUES (180, 72, 358, 79, 'Red');
INSERT INTO public."Card" VALUES (181, 73, 125, 17, 'Yellow');
INSERT INTO public."Card" VALUES (182, 73, 214, 46, 'Yellow');
INSERT INTO public."Card" VALUES (183, 74, 193, 30, 'Yellow');
INSERT INTO public."Card" VALUES (184, 74, 81, 59, 'Yellow');
INSERT INTO public."Card" VALUES (185, 74, 78, 55, 'Yellow');
INSERT INTO public."Card" VALUES (186, 75, 70, 43, 'Yellow');
INSERT INTO public."Card" VALUES (187, 75, 133, 72, 'Yellow');
INSERT INTO public."Card" VALUES (188, 76, 155, 56, 'Yellow');
INSERT INTO public."Card" VALUES (189, 76, 55, 85, 'Yellow');
INSERT INTO public."Card" VALUES (190, 76, 58, 69, 'Yellow');
INSERT INTO public."Card" VALUES (191, 77, 179, 69, 'Yellow');
INSERT INTO public."Card" VALUES (192, 77, 297, 23, 'Yellow');
INSERT INTO public."Card" VALUES (193, 78, 266, 82, 'Yellow');
INSERT INTO public."Card" VALUES (194, 78, 275, 36, 'Yellow');
INSERT INTO public."Card" VALUES (195, 78, 281, 83, 'Yellow');
INSERT INTO public."Card" VALUES (196, 79, 222, 20, 'Yellow');
INSERT INTO public."Card" VALUES (197, 79, 236, 49, 'Yellow');
INSERT INTO public."Card" VALUES (198, 80, 336, 33, 'Yellow');
INSERT INTO public."Card" VALUES (199, 80, 313, 62, 'Yellow');
INSERT INTO public."Card" VALUES (200, 80, 310, 59, 'Yellow');
INSERT INTO public."Card" VALUES (201, 81, 390, 46, 'Yellow');
INSERT INTO public."Card" VALUES (202, 81, 325, 75, 'Yellow');
INSERT INTO public."Card" VALUES (203, 82, 358, 59, 'Yellow');
INSERT INTO public."Card" VALUES (204, 82, 100, 88, 'Yellow');
INSERT INTO public."Card" VALUES (205, 82, 101, 73, 'Yellow');
INSERT INTO public."Card" VALUES (206, 83, 375, 72, 'Yellow');
INSERT INTO public."Card" VALUES (207, 83, 429, 26, 'Yellow');
INSERT INTO public."Card" VALUES (208, 84, 91, 85, 'Yellow');
INSERT INTO public."Card" VALUES (209, 84, 420, 39, 'Yellow');
INSERT INTO public."Card" VALUES (210, 84, 422, 87, 'Red');
INSERT INTO public."Card" VALUES (211, 85, 145, 23, 'Yellow');
INSERT INTO public."Card" VALUES (212, 85, 253, 52, 'Yellow');
INSERT INTO public."Card" VALUES (213, 86, 200, 36, 'Yellow');
INSERT INTO public."Card" VALUES (214, 86, 411, 65, 'Yellow');
INSERT INTO public."Card" VALUES (215, 86, 412, 63, 'Yellow');
INSERT INTO public."Card" VALUES (216, 87, 368, 49, 'Yellow');
INSERT INTO public."Card" VALUES (217, 87, 169, 78, 'Yellow');
INSERT INTO public."Card" VALUES (218, 88, 246, 62, 'Yellow');
INSERT INTO public."Card" VALUES (219, 88, 115, 16, 'Yellow');
INSERT INTO public."Card" VALUES (220, 88, 112, 77, 'Yellow');
INSERT INTO public."Card" VALUES (221, 89, 291, 75, 'Yellow');
INSERT INTO public."Card" VALUES (222, 89, 344, 29, 'Yellow');
INSERT INTO public."Card" VALUES (223, 90, 399, 88, 'Yellow');
INSERT INTO public."Card" VALUES (224, 90, 47, 42, 'Yellow');
INSERT INTO public."Card" VALUES (225, 90, 46, 53, 'Yellow');
INSERT INTO public."Card" VALUES (226, 91, 419, 26, 'Yellow');
INSERT INTO public."Card" VALUES (227, 91, 178, 55, 'Yellow');
INSERT INTO public."Card" VALUES (228, 92, 430, 39, 'Yellow');
INSERT INTO public."Card" VALUES (229, 92, 355, 68, 'Yellow');
INSERT INTO public."Card" VALUES (230, 92, 356, 67, 'Yellow');
INSERT INTO public."Card" VALUES (231, 93, 58, 52, 'Yellow');
INSERT INTO public."Card" VALUES (232, 93, 192, 81, 'Yellow');
INSERT INTO public."Card" VALUES (233, 94, 346, 65, 'Yellow');
INSERT INTO public."Card" VALUES (234, 94, 402, 19, 'Yellow');
INSERT INTO public."Card" VALUES (235, 94, 399, 81, 'Yellow');
INSERT INTO public."Card" VALUES (236, 95, 82, 78, 'Yellow');
INSERT INTO public."Card" VALUES (237, 95, 291, 32, 'Yellow');
INSERT INTO public."Card" VALUES (238, 96, 104, 16, 'Yellow');
INSERT INTO public."Card" VALUES (239, 96, 265, 45, 'Yellow');
INSERT INTO public."Card" VALUES (240, 96, 266, 57, 'Red');
INSERT INTO public."Card" VALUES (241, 97, 111, 29, 'Yellow');
INSERT INTO public."Card" VALUES (242, 97, 376, 58, 'Yellow');
INSERT INTO public."Card" VALUES (243, 98, 47, 42, 'Yellow');
INSERT INTO public."Card" VALUES (244, 98, 223, 71, 'Yellow');
INSERT INTO public."Card" VALUES (245, 98, 224, 71, 'Yellow');
INSERT INTO public."Card" VALUES (246, 99, 278, 55, 'Yellow');
INSERT INTO public."Card" VALUES (247, 99, 143, 84, 'Yellow');
INSERT INTO public."Card" VALUES (248, 100, 322, 68, 'Yellow');
INSERT INTO public."Card" VALUES (249, 100, 160, 22, 'Yellow');
INSERT INTO public."Card" VALUES (250, 100, 159, 85, 'Yellow');
INSERT INTO public."Card" VALUES (251, 101, 391, 81, 'Yellow');
INSERT INTO public."Card" VALUES (252, 101, 369, 35, 'Yellow');
INSERT INTO public."Card" VALUES (253, 102, 71, 19, 'Yellow');
INSERT INTO public."Card" VALUES (254, 102, 334, 48, 'Yellow');
INSERT INTO public."Card" VALUES (255, 102, 330, 61, 'Yellow');
INSERT INTO public."Card" VALUES (256, 103, 138, 32, 'Yellow');
INSERT INTO public."Card" VALUES (257, 103, 198, 61, 'Yellow');
INSERT INTO public."Card" VALUES (258, 104, 212, 45, 'Yellow');
INSERT INTO public."Card" VALUES (259, 104, 165, 74, 'Yellow');
INSERT INTO public."Card" VALUES (260, 104, 166, 75, 'Yellow');
INSERT INTO public."Card" VALUES (261, 105, 254, 58, 'Yellow');
INSERT INTO public."Card" VALUES (262, 105, 297, 87, 'Yellow');
INSERT INTO public."Card" VALUES (263, 106, 308, 71, 'Yellow');
INSERT INTO public."Card" VALUES (264, 106, 89, 25, 'Yellow');
INSERT INTO public."Card" VALUES (265, 106, 92, 89, 'Yellow');
INSERT INTO public."Card" VALUES (266, 107, 232, 84, 'Yellow');
INSERT INTO public."Card" VALUES (267, 107, 125, 38, 'Yellow');
INSERT INTO public."Card" VALUES (268, 108, 411, 22, 'Yellow');
INSERT INTO public."Card" VALUES (269, 108, 246, 51, 'Yellow');
INSERT INTO public."Card" VALUES (270, 108, 244, 65, 'Red');
INSERT INTO public."Card" VALUES (271, 127, 458, 60, 'Red');

INSERT INTO public."Coach" VALUES (9, 1, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (10, 2, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (11, 3, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (12, 4, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (13, 5, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (14, 6, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (15, 7, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (16, 8, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (17, 9, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (18, 10, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (19, 11, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (20, 12, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (21, 13, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (22, 14, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (23, 15, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (24, 16, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (25, 17, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (26, 18, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (27, 19, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (28, 20, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (29, 21, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (30, 22, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (31, 23, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (32, 24, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (33, 25, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (34, 26, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (35, 27, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (36, 28, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (37, 29, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (38, 30, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (39, 31, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (40, 32, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (41, 33, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (42, 34, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (43, 35, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (44, 36, 'Head Coach', 'UEFA Pro');
INSERT INTO public."Coach" VALUES (3, 1, 'Head Coach', 'UEFA Pro');

INSERT INTO public."Country" VALUES (1, 'Albania', true);
INSERT INTO public."Country" VALUES (2, 'Andorra', true);
INSERT INTO public."Country" VALUES (3, 'Armenia', true);
INSERT INTO public."Country" VALUES (4, 'Austria', true);
INSERT INTO public."Country" VALUES (5, 'Azerbaijan', true);
INSERT INTO public."Country" VALUES (6, 'Belarus', true);
INSERT INTO public."Country" VALUES (7, 'Belgium', true);
INSERT INTO public."Country" VALUES (8, 'Bosnia and Herzegovina', true);
INSERT INTO public."Country" VALUES (9, 'Bulgaria', true);
INSERT INTO public."Country" VALUES (10, 'Croatia', true);
INSERT INTO public."Country" VALUES (11, 'Cyprus', true);
INSERT INTO public."Country" VALUES (12, 'Czechia', true);
INSERT INTO public."Country" VALUES (13, 'Denmark', true);
INSERT INTO public."Country" VALUES (14, 'England', true);
INSERT INTO public."Country" VALUES (15, 'Estonia', true);
INSERT INTO public."Country" VALUES (16, 'Faroe Islands', true);
INSERT INTO public."Country" VALUES (17, 'Finland', true);
INSERT INTO public."Country" VALUES (18, 'France', true);
INSERT INTO public."Country" VALUES (19, 'Georgia', true);
INSERT INTO public."Country" VALUES (20, 'Germany', true);
INSERT INTO public."Country" VALUES (21, 'Gibraltar', true);
INSERT INTO public."Country" VALUES (22, 'Greece', true);
INSERT INTO public."Country" VALUES (23, 'Hungary', true);
INSERT INTO public."Country" VALUES (24, 'Iceland', true);
INSERT INTO public."Country" VALUES (25, 'Israel', true);
INSERT INTO public."Country" VALUES (26, 'Italy', true);
INSERT INTO public."Country" VALUES (27, 'Kazakhstan', true);
INSERT INTO public."Country" VALUES (28, 'Kosovo', true);
INSERT INTO public."Country" VALUES (29, 'Latvia', true);
INSERT INTO public."Country" VALUES (30, 'Liechtenstein', true);
INSERT INTO public."Country" VALUES (31, 'Lithuania', true);
INSERT INTO public."Country" VALUES (32, 'Luxembourg', true);
INSERT INTO public."Country" VALUES (33, 'Malta', true);
INSERT INTO public."Country" VALUES (34, 'Moldova', true);
INSERT INTO public."Country" VALUES (35, 'Montenegro', true);
INSERT INTO public."Country" VALUES (36, 'Netherlands', true);
INSERT INTO public."Country" VALUES (37, 'North Macedonia', true);
INSERT INTO public."Country" VALUES (38, 'Northern Ireland', true);
INSERT INTO public."Country" VALUES (39, 'Norway', true);
INSERT INTO public."Country" VALUES (40, 'Poland', true);
INSERT INTO public."Country" VALUES (41, 'Portugal', true);
INSERT INTO public."Country" VALUES (42, 'Republic of Ireland', true);
INSERT INTO public."Country" VALUES (43, 'Romania', true);
INSERT INTO public."Country" VALUES (44, 'Russia', true);
INSERT INTO public."Country" VALUES (45, 'San Marino', true);
INSERT INTO public."Country" VALUES (46, 'Scotland', true);
INSERT INTO public."Country" VALUES (47, 'Serbia', true);
INSERT INTO public."Country" VALUES (48, 'Slovakia', true);
INSERT INTO public."Country" VALUES (49, 'Slovenia', true);
INSERT INTO public."Country" VALUES (50, 'Spain', true);
INSERT INTO public."Country" VALUES (51, 'Sweden', true);
INSERT INTO public."Country" VALUES (52, 'Switzerland', true);
INSERT INTO public."Country" VALUES (53, 'Türkiye', true);
INSERT INTO public."Country" VALUES (54, 'Ukraine', true);
INSERT INTO public."Country" VALUES (55, 'Wales', true);
INSERT INTO public."Country" VALUES (56, 'Ethiopia', false);
INSERT INTO public."Country" VALUES (57, 'Afghanistan', false);
INSERT INTO public."Country" VALUES (58, 'Algeria', false);
INSERT INTO public."Country" VALUES (59, 'Angola', false);
INSERT INTO public."Country" VALUES (60, 'Antigua and Barbuda', false);
INSERT INTO public."Country" VALUES (61, 'Argentina', false);
INSERT INTO public."Country" VALUES (62, 'Australia', false);
INSERT INTO public."Country" VALUES (63, 'Bahamas', false);
INSERT INTO public."Country" VALUES (64, 'Bahrain', false);
INSERT INTO public."Country" VALUES (65, 'Bangladesh', false);
INSERT INTO public."Country" VALUES (66, 'Barbados', false);
INSERT INTO public."Country" VALUES (67, 'Belize', false);
INSERT INTO public."Country" VALUES (68, 'Benin', false);
INSERT INTO public."Country" VALUES (69, 'Bhutan', false);
INSERT INTO public."Country" VALUES (70, 'Bolivia', false);
INSERT INTO public."Country" VALUES (71, 'Botswana', false);
INSERT INTO public."Country" VALUES (72, 'Brazil', false);
INSERT INTO public."Country" VALUES (73, 'Brunei', false);
INSERT INTO public."Country" VALUES (74, 'Burkina Faso', false);
INSERT INTO public."Country" VALUES (75, 'Burundi', false);
INSERT INTO public."Country" VALUES (76, 'Cabo Verde', false);
INSERT INTO public."Country" VALUES (77, 'Cambodia', false);
INSERT INTO public."Country" VALUES (78, 'Cameroon', false);
INSERT INTO public."Country" VALUES (79, 'Canada', false);
INSERT INTO public."Country" VALUES (80, 'Central African Republic', false);
INSERT INTO public."Country" VALUES (81, 'Chad', false);
INSERT INTO public."Country" VALUES (82, 'Chile', false);
INSERT INTO public."Country" VALUES (83, 'China', false);
INSERT INTO public."Country" VALUES (84, 'Colombia', false);
INSERT INTO public."Country" VALUES (85, 'Comoros', false);
INSERT INTO public."Country" VALUES (86, 'Democratic Republic of the Congo', false);
INSERT INTO public."Country" VALUES (87, 'Republic of the Congo', false);
INSERT INTO public."Country" VALUES (88, 'Costa Rica', false);
INSERT INTO public."Country" VALUES (89, 'Cote d''Ivoire', false);
INSERT INTO public."Country" VALUES (90, 'Cuba', false);
INSERT INTO public."Country" VALUES (91, 'Djibouti', false);
INSERT INTO public."Country" VALUES (92, 'Dominica', false);
INSERT INTO public."Country" VALUES (93, 'Dominican Republic', false);
INSERT INTO public."Country" VALUES (94, 'Ecuador', false);
INSERT INTO public."Country" VALUES (95, 'Egypt', false);
INSERT INTO public."Country" VALUES (96, 'El Salvador', false);
INSERT INTO public."Country" VALUES (97, 'Equatorial Guinea', false);
INSERT INTO public."Country" VALUES (98, 'Eritrea', false);
INSERT INTO public."Country" VALUES (99, 'Eswatini', false);
INSERT INTO public."Country" VALUES (100, 'Fiji', false);
INSERT INTO public."Country" VALUES (101, 'Gabon', false);
INSERT INTO public."Country" VALUES (102, 'Gambia', false);
INSERT INTO public."Country" VALUES (103, 'Ghana', false);
INSERT INTO public."Country" VALUES (104, 'Grenada', false);
INSERT INTO public."Country" VALUES (105, 'Guatemala', false);
INSERT INTO public."Country" VALUES (106, 'Guinea', false);
INSERT INTO public."Country" VALUES (107, 'Guinea-Bissau', false);
INSERT INTO public."Country" VALUES (108, 'Guyana', false);
INSERT INTO public."Country" VALUES (109, 'Haiti', false);
INSERT INTO public."Country" VALUES (110, 'Honduras', false);
INSERT INTO public."Country" VALUES (111, 'India', false);
INSERT INTO public."Country" VALUES (112, 'Indonesia', false);
INSERT INTO public."Country" VALUES (113, 'Iran', false);
INSERT INTO public."Country" VALUES (114, 'Iraq', false);
INSERT INTO public."Country" VALUES (115, 'Jamaica', false);
INSERT INTO public."Country" VALUES (116, 'Japan', false);
INSERT INTO public."Country" VALUES (117, 'Jordan', false);
INSERT INTO public."Country" VALUES (118, 'Kenya', false);
INSERT INTO public."Country" VALUES (119, 'Kiribati', false);
INSERT INTO public."Country" VALUES (120, 'North Korea', false);
INSERT INTO public."Country" VALUES (121, 'South Korea', false);
INSERT INTO public."Country" VALUES (122, 'Kuwait', false);
INSERT INTO public."Country" VALUES (123, 'Kyrgyzstan', false);
INSERT INTO public."Country" VALUES (124, 'Laos', false);
INSERT INTO public."Country" VALUES (125, 'Lebanon', false);
INSERT INTO public."Country" VALUES (126, 'Lesotho', false);
INSERT INTO public."Country" VALUES (127, 'Liberia', false);
INSERT INTO public."Country" VALUES (128, 'Libya', false);
INSERT INTO public."Country" VALUES (129, 'Madagascar', false);
INSERT INTO public."Country" VALUES (130, 'Malawi', false);
INSERT INTO public."Country" VALUES (131, 'Malaysia', false);
INSERT INTO public."Country" VALUES (132, 'Maldives', false);
INSERT INTO public."Country" VALUES (133, 'Mali', false);
INSERT INTO public."Country" VALUES (134, 'Marshall Islands', false);
INSERT INTO public."Country" VALUES (135, 'Mauritania', false);
INSERT INTO public."Country" VALUES (136, 'Mauritius', false);
INSERT INTO public."Country" VALUES (137, 'Mexico', false);
INSERT INTO public."Country" VALUES (138, 'Micronesia', false);
INSERT INTO public."Country" VALUES (139, 'Monaco', false);
INSERT INTO public."Country" VALUES (140, 'Mongolia', false);
INSERT INTO public."Country" VALUES (141, 'Morocco', false);
INSERT INTO public."Country" VALUES (142, 'Mozambique', false);
INSERT INTO public."Country" VALUES (143, 'Myanmar', false);
INSERT INTO public."Country" VALUES (144, 'Namibia', false);
INSERT INTO public."Country" VALUES (145, 'Nauru', false);
INSERT INTO public."Country" VALUES (146, 'Nepal', false);
INSERT INTO public."Country" VALUES (147, 'New Zealand', false);
INSERT INTO public."Country" VALUES (148, 'Nicaragua', false);
INSERT INTO public."Country" VALUES (149, 'Niger', false);
INSERT INTO public."Country" VALUES (150, 'Nigeria', false);
INSERT INTO public."Country" VALUES (151, 'Oman', false);
INSERT INTO public."Country" VALUES (152, 'Pakistan', false);
INSERT INTO public."Country" VALUES (153, 'Palau', false);
INSERT INTO public."Country" VALUES (154, 'Palestine', false);
INSERT INTO public."Country" VALUES (155, 'Panama', false);
INSERT INTO public."Country" VALUES (156, 'Papua New Guinea', false);
INSERT INTO public."Country" VALUES (157, 'Paraguay', false);
INSERT INTO public."Country" VALUES (158, 'Peru', false);
INSERT INTO public."Country" VALUES (159, 'Philippines', false);
INSERT INTO public."Country" VALUES (160, 'Qatar', false);
INSERT INTO public."Country" VALUES (161, 'Rwanda', false);
INSERT INTO public."Country" VALUES (162, 'Saint Kitts and Nevis', false);
INSERT INTO public."Country" VALUES (163, 'Saint Lucia', false);
INSERT INTO public."Country" VALUES (164, 'Saint Vincent and the Grenadines', false);
INSERT INTO public."Country" VALUES (165, 'Samoa', false);
INSERT INTO public."Country" VALUES (166, 'Sao Tome and Principe', false);
INSERT INTO public."Country" VALUES (167, 'Saudi Arabia', false);
INSERT INTO public."Country" VALUES (168, 'Senegal', false);
INSERT INTO public."Country" VALUES (169, 'Seychelles', false);
INSERT INTO public."Country" VALUES (170, 'Sierra Leone', false);
INSERT INTO public."Country" VALUES (171, 'Singapore', false);
INSERT INTO public."Country" VALUES (172, 'Solomon Islands', false);
INSERT INTO public."Country" VALUES (173, 'Somalia', false);
INSERT INTO public."Country" VALUES (174, 'South Africa', false);
INSERT INTO public."Country" VALUES (175, 'South Sudan', false);
INSERT INTO public."Country" VALUES (176, 'Sri Lanka', false);
INSERT INTO public."Country" VALUES (177, 'Sudan', false);
INSERT INTO public."Country" VALUES (178, 'Suriname', false);
INSERT INTO public."Country" VALUES (179, 'Syria', false);
INSERT INTO public."Country" VALUES (180, 'Tajikistan', false);
INSERT INTO public."Country" VALUES (181, 'Tanzania', false);
INSERT INTO public."Country" VALUES (182, 'Thailand', false);
INSERT INTO public."Country" VALUES (183, 'Timor-Leste', false);
INSERT INTO public."Country" VALUES (184, 'Togo', false);
INSERT INTO public."Country" VALUES (185, 'Tonga', false);
INSERT INTO public."Country" VALUES (186, 'Trinidad and Tobago', false);
INSERT INTO public."Country" VALUES (187, 'Tunisia', false);
INSERT INTO public."Country" VALUES (188, 'Turkmenistan', false);
INSERT INTO public."Country" VALUES (189, 'Tuvalu', false);
INSERT INTO public."Country" VALUES (190, 'Uganda', false);
INSERT INTO public."Country" VALUES (191, 'United Arab Emirates', false);
INSERT INTO public."Country" VALUES (192, 'United States', false);
INSERT INTO public."Country" VALUES (193, 'Uruguay', false);
INSERT INTO public."Country" VALUES (194, 'Uzbekistan', false);
INSERT INTO public."Country" VALUES (195, 'Vanuatu', false);
INSERT INTO public."Country" VALUES (196, 'Vatican City', false);
INSERT INTO public."Country" VALUES (197, 'Venezuela', false);
INSERT INTO public."Country" VALUES (198, 'Vietnam', false);
INSERT INTO public."Country" VALUES (199, 'Yemen', false);
INSERT INTO public."Country" VALUES (200, 'Zambia', false);
INSERT INTO public."Country" VALUES (201, 'Zimbabwe', false);

INSERT INTO public."Fan" VALUES (457, 'nati@gmail.com');
INSERT INTO public."Fan" VALUES (642, 'abebe.yilmaz@gmail.com');
INSERT INTO public."Fan" VALUES (646, 'kebe.yilmaz@gmail.com');
INSERT INTO public."Fan" VALUES (648, 'sami@gmail.com');

INSERT INTO public."Goal" VALUES (1, 1, 2, 60, 28, 'Normal', 59);
INSERT INTO public."Goal" VALUES (2, 2, 10, 147, 35, 'Normal', 148);
INSERT INTO public."Goal" VALUES (3, 2, 10, 150, 52, 'Normal', 152);
INSERT INTO public."Goal" VALUES (4, 2, 4, 81, 52, 'Normal', 85);
INSERT INTO public."Goal" VALUES (5, 2, 4, 86, 71, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (7, 3, 9, 138, 42, 'Normal', 140);
INSERT INTO public."Goal" VALUES (8, 3, 9, 141, 59, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (10, 3, 36, 438, 63, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (12, 4, 19, 250, 49, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (15, 4, 26, 323, 9, 'Normal', 325);
INSERT INTO public."Goal" VALUES (16, 4, 26, 328, 28, 'Normal', 327);
INSERT INTO public."Goal" VALUES (17, 5, 21, 273, 85, 'Normal', 269);
INSERT INTO public."Goal" VALUES (18, 5, 21, 270, 20, 'Normal', 272);
INSERT INTO public."Goal" VALUES (19, 6, 27, 337, 63, 'Normal', 336);
INSERT INTO public."Goal" VALUES (20, 6, 27, 335, 80, 'Normal', 334);
INSERT INTO public."Goal" VALUES (21, 6, 15, 204, 12, 'Normal', 203);
INSERT INTO public."Goal" VALUES (22, 7, 6, 103, 70, 'Normal', 105);
INSERT INTO public."Goal" VALUES (23, 7, 6, 104, 87, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (24, 7, 6, 106, 18, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (25, 7, 6, 103, 35, 'Normal', 105);
INSERT INTO public."Goal" VALUES (27, 7, 13, 180, 23, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (28, 8, 34, 413, 77, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (29, 8, 34, 414, 8, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (30, 8, 34, 416, 25, 'Normal', 411);
INSERT INTO public."Goal" VALUES (31, 8, 35, 423, 34, 'Normal', 426);
INSERT INTO public."Goal" VALUES (32, 9, 20, 257, 84, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (33, 9, 20, 260, 15, 'Normal', 262);
INSERT INTO public."Goal" VALUES (35, 10, 3, 75, 56, 'Normal', 74);
INSERT INTO public."Goal" VALUES (37, 11, 23, 292, 29, 'Normal', 290);
INSERT INTO public."Goal" VALUES (38, 11, 23, 291, 46, 'Normal', 295);
INSERT INTO public."Goal" VALUES (39, 11, 23, 294, 63, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (40, 11, 23, 292, 80, 'Normal', 290);
INSERT INTO public."Goal" VALUES (41, 11, 23, 291, 11, 'Normal', 295);
INSERT INTO public."Goal" VALUES (42, 11, 32, 394, 67, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (43, 12, 33, 404, 19, 'Normal', 401);
INSERT INTO public."Goal" VALUES (44, 12, 33, 402, 36, 'Normal', 400);
INSERT INTO public."Goal" VALUES (45, 12, 33, 405, 53, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (46, 12, 14, 192, 78, 'Normal', 193);
INSERT INTO public."Goal" VALUES (47, 13, 12, 170, 26, 'Normal', 169);
INSERT INTO public."Goal" VALUES (48, 13, 28, 347, 89, 'Normal', 345);
INSERT INTO public."Goal" VALUES (49, 14, 25, 313, 33, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (51, 15, 7, 115, 40, 'Normal', 118);
INSERT INTO public."Goal" VALUES (52, 15, 7, 119, 57, 'Normal', 117);
INSERT INTO public."Goal" VALUES (53, 15, 7, 114, 74, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (54, 15, 7, 115, 5, 'Normal', 118);
INSERT INTO public."Goal" VALUES (55, 15, 7, 119, 22, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (56, 16, 11, 162, 47, 'Normal', 163);
INSERT INTO public."Goal" VALUES (57, 16, 11, 161, 64, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (58, 16, 11, 158, 81, 'Normal', 159);
INSERT INTO public."Goal" VALUES (59, 16, 11, 162, 12, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (60, 16, 17, 227, 38, 'Normal', 228);
INSERT INTO public."Goal" VALUES (61, 17, 1, 52, 54, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (62, 17, 1, 2, 71, 'Normal', 51);
INSERT INTO public."Goal" VALUES (63, 17, 1, 50, 88, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (64, 17, 1, 52, 19, 'Normal', 8);
INSERT INTO public."Goal" VALUES (65, 18, 31, 381, 61, 'Normal', 379);
INSERT INTO public."Goal" VALUES (66, 18, 31, 380, 78, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (67, 18, 18, 236, 60, 'Normal', 237);
INSERT INTO public."Goal" VALUES (69, 18, 18, 236, 14, 'Normal', 237);
INSERT INTO public."Goal" VALUES (71, 19, 33, 403, 6, 'Normal', 404);
INSERT INTO public."Goal" VALUES (72, 20, 29, 356, 75, 'Normal', 358);
INSERT INTO public."Goal" VALUES (73, 20, 29, 359, 6, 'Normal', 360);
INSERT INTO public."Goal" VALUES (74, 21, 15, 202, 82, 'Normal', 205);
INSERT INTO public."Goal" VALUES (75, 21, 15, 206, 13, 'Normal', 207);
INSERT INTO public."Goal" VALUES (77, 21, 10, 150, 9, 'Normal', 152);
INSERT INTO public."Goal" VALUES (78, 21, 10, 149, 28, 'Normal', 147);
INSERT INTO public."Goal" VALUES (79, 21, 10, 150, 47, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (81, 22, 3, 73, 89, 'Normal', 75);
INSERT INTO public."Goal" VALUES (83, 22, 3, 71, 37, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (84, 23, 1, 8, 31, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (86, 24, 17, 228, 17, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (87, 25, 36, 433, 24, 'Normal', 434);
INSERT INTO public."Goal" VALUES (88, 25, 36, 435, 41, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (89, 25, 36, 437, 58, 'Normal', 436);
INSERT INTO public."Goal" VALUES (90, 25, 22, 281, 53, 'Normal', 279);
INSERT INTO public."Goal" VALUES (91, 26, 14, 193, 31, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (92, 26, 6, 104, 64, 'Normal', 107);
INSERT INTO public."Goal" VALUES (93, 26, 6, 108, 83, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (94, 26, 6, 104, 18, 'Normal', 107);
INSERT INTO public."Goal" VALUES (96, 27, 35, 423, 38, 'Normal', 426);
INSERT INTO public."Goal" VALUES (97, 27, 35, 425, 55, 'Normal', 427);
INSERT INTO public."Goal" VALUES (99, 27, 7, 118, 75, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (100, 27, 7, 114, 10, 'Normal', 116);
INSERT INTO public."Goal" VALUES (102, 28, 13, 184, 45, 'Normal', 185);
INSERT INTO public."Goal" VALUES (104, 28, 13, 180, 79, 'Normal', 182);
INSERT INTO public."Goal" VALUES (105, 28, 11, 163, 86, 'Normal', 161);
INSERT INTO public."Goal" VALUES (108, 29, 16, 215, 69, 'Normal', 214);
INSERT INTO public."Goal" VALUES (109, 29, 16, 213, 86, 'Normal', 216);
INSERT INTO public."Goal" VALUES (111, 29, 20, 257, 32, 'Normal', 261);
INSERT INTO public."Goal" VALUES (112, 29, 20, 262, 51, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (113, 29, 20, 257, 70, 'Normal', 261);
INSERT INTO public."Goal" VALUES (114, 29, 20, 262, 89, 'Normal', 259);
INSERT INTO public."Goal" VALUES (116, 30, 21, 273, 59, 'Normal', 269);
INSERT INTO public."Goal" VALUES (117, 30, 21, 268, 76, 'Normal', 270);
INSERT INTO public."Goal" VALUES (118, 30, 23, 292, 24, 'Normal', 290);
INSERT INTO public."Goal" VALUES (119, 30, 23, 295, 43, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (120, 30, 23, 292, 62, 'Normal', 290);
INSERT INTO public."Goal" VALUES (121, 30, 23, 295, 81, 'Normal', 294);
INSERT INTO public."Goal" VALUES (122, 31, 28, 346, 66, 'Normal', 347);
INSERT INTO public."Goal" VALUES (123, 31, 28, 345, 83, 'Normal', 349);
INSERT INTO public."Goal" VALUES (124, 31, 28, 348, 14, 'Normal', 350);
INSERT INTO public."Goal" VALUES (125, 31, 27, 335, 35, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (126, 31, 27, 338, 54, 'Normal', 337);
INSERT INTO public."Goal" VALUES (127, 31, 27, 335, 73, 'Normal', 334);
INSERT INTO public."Goal" VALUES (129, 32, 4, 82, 73, 'Normal', 81);
INSERT INTO public."Goal" VALUES (130, 32, 4, 85, 4, 'Normal', 84);
INSERT INTO public."Goal" VALUES (131, 32, 4, 86, 21, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (132, 32, 4, 82, 38, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (133, 32, 4, 85, 55, 'Normal', 84);
INSERT INTO public."Goal" VALUES (134, 32, 4, 86, 72, 'Normal', 83);
INSERT INTO public."Goal" VALUES (135, 33, 26, 325, 80, 'Normal', 326);
INSERT INTO public."Goal" VALUES (136, 33, 26, 328, 11, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (137, 33, 26, 324, 28, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (138, 33, 24, 305, 57, 'Normal', 304);
INSERT INTO public."Goal" VALUES (140, 34, 8, 129, 87, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (141, 35, 30, 371, 8, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (142, 35, 30, 368, 25, 'Normal', 369);
INSERT INTO public."Goal" VALUES (143, 35, 30, 367, 42, 'Normal', 372);
INSERT INTO public."Goal" VALUES (144, 35, 2, 62, 79, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (145, 36, 34, 411, 6, 'Normal', 413);
INSERT INTO public."Goal" VALUES (146, 36, 34, 414, 25, 'Normal', 415);
INSERT INTO public."Goal" VALUES (147, 36, 34, 411, 44, 'Normal', 413);
INSERT INTO public."Goal" VALUES (148, 37, 12, 170, 22, 'Normal', 169);
INSERT INTO public."Goal" VALUES (149, 37, 12, 171, 39, 'Normal', 174);
INSERT INTO public."Goal" VALUES (150, 37, 31, 380, 17, 'Normal', 378);
INSERT INTO public."Goal" VALUES (151, 37, 31, 382, 36, 'Normal', 381);
INSERT INTO public."Goal" VALUES (152, 38, 29, 356, 29, 'Normal', 358);
INSERT INTO public."Goal" VALUES (153, 38, 9, 138, 28, 'Normal', 140);
INSERT INTO public."Goal" VALUES (154, 38, 9, 139, 47, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (155, 39, 28, 345, 36, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (156, 39, 28, 348, 53, 'Normal', 350);
INSERT INTO public."Goal" VALUES (158, 39, 28, 345, 87, 'Normal', 349);
INSERT INTO public."Goal" VALUES (159, 40, 25, 317, 50, 'Normal', 316);
INSERT INTO public."Goal" VALUES (161, 41, 20, 259, 67, 'Normal', 258);
INSERT INTO public."Goal" VALUES (162, 41, 20, 257, 84, 'Normal', 261);
INSERT INTO public."Goal" VALUES (163, 41, 20, 260, 15, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (164, 41, 36, 436, 61, 'Normal', 433);
INSERT INTO public."Goal" VALUES (165, 41, 36, 435, 80, 'Normal', 438);
INSERT INTO public."Goal" VALUES (166, 41, 36, 436, 15, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (167, 42, 21, 273, 57, 'Normal', 269);
INSERT INTO public."Goal" VALUES (168, 42, 21, 268, 74, 'Normal', 270);
INSERT INTO public."Goal" VALUES (169, 42, 21, 272, 5, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (170, 42, 21, 273, 22, 'Normal', 269);
INSERT INTO public."Goal" VALUES (171, 42, 21, 268, 39, 'Normal', 270);
INSERT INTO public."Goal" VALUES (172, 42, 2, 60, 72, 'Normal', 59);
INSERT INTO public."Goal" VALUES (173, 43, 23, 292, 64, 'Normal', 290);
INSERT INTO public."Goal" VALUES (174, 43, 23, 291, 81, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (175, 43, 23, 294, 12, 'Normal', 293);
INSERT INTO public."Goal" VALUES (176, 43, 23, 292, 29, 'Normal', 290);
INSERT INTO public."Goal" VALUES (177, 43, 6, 105, 83, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (179, 44, 22, 281, 71, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (180, 44, 22, 284, 88, 'Normal', 283);
INSERT INTO public."Goal" VALUES (181, 44, 22, 282, 19, 'Normal', 280);
INSERT INTO public."Goal" VALUES (184, 44, 8, 128, 29, 'Normal', 125);
INSERT INTO public."Goal" VALUES (185, 44, 8, 126, 48, 'Normal', 129);
INSERT INTO public."Goal" VALUES (186, 45, 34, 412, 78, 'Normal', 414);
INSERT INTO public."Goal" VALUES (187, 45, 5, 97, 21, 'Normal', 96);
INSERT INTO public."Goal" VALUES (188, 46, 11, 162, 85, 'Normal', 163);
INSERT INTO public."Goal" VALUES (189, 46, 1, 52, 32, 'Normal', 8);
INSERT INTO public."Goal" VALUES (190, 46, 1, 51, 51, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (191, 46, 1, 52, 70, 'Normal', 8);
INSERT INTO public."Goal" VALUES (193, 47, 19, 248, 23, 'Normal', 246);
INSERT INTO public."Goal" VALUES (194, 47, 14, 196, 43, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (195, 47, 14, 191, 62, 'Normal', 194);
INSERT INTO public."Goal" VALUES (197, 47, 14, 191, 16, 'Normal', 194);
INSERT INTO public."Goal" VALUES (198, 48, 4, 86, 13, 'Normal', 83);
INSERT INTO public."Goal" VALUES (199, 48, 4, 82, 30, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (200, 48, 4, 85, 47, 'Normal', 84);
INSERT INTO public."Goal" VALUES (201, 48, 35, 422, 54, 'Normal', 424);
INSERT INTO public."Goal" VALUES (202, 49, 10, 149, 20, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (203, 49, 10, 148, 37, 'Normal', 150);
INSERT INTO public."Goal" VALUES (204, 49, 10, 152, 54, 'Normal', 151);
INSERT INTO public."Goal" VALUES (205, 50, 7, 116, 27, 'Normal', 115);
INSERT INTO public."Goal" VALUES (206, 50, 7, 118, 44, 'Normal', 119);
INSERT INTO public."Goal" VALUES (207, 50, 3, 70, 76, 'Normal', 73);
INSERT INTO public."Goal" VALUES (208, 50, 3, 74, 11, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (209, 51, 15, 202, 34, 'Normal', 205);
INSERT INTO public."Goal" VALUES (210, 52, 27, 339, 41, 'Normal', 338);
INSERT INTO public."Goal" VALUES (211, 52, 27, 337, 58, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (212, 52, 27, 335, 75, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (213, 52, 27, 339, 6, 'Normal', 338);
INSERT INTO public."Goal" VALUES (214, 52, 17, 227, 14, 'Normal', 228);
INSERT INTO public."Goal" VALUES (215, 53, 26, 328, 48, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (216, 54, 33, 404, 55, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (217, 54, 33, 402, 72, 'Normal', 400);
INSERT INTO public."Goal" VALUES (219, 54, 16, 216, 55, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (220, 54, 16, 215, 74, 'Normal', 214);
INSERT INTO public."Goal" VALUES (221, 55, 33, 402, 47, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (222, 56, 14, 193, 69, 'Normal', 191);
INSERT INTO public."Goal" VALUES (223, 56, 14, 194, 86, 'Normal', 195);
INSERT INTO public."Goal" VALUES (224, 57, 7, 118, 69, 'Normal', 119);
INSERT INTO public."Goal" VALUES (225, 57, 7, 114, 88, 'Normal', 116);
INSERT INTO public."Goal" VALUES (226, 58, 6, 107, 83, 'Normal', 106);
INSERT INTO public."Goal" VALUES (228, 58, 6, 105, 31, 'Normal', 104);
INSERT INTO public."Goal" VALUES (230, 59, 15, 202, 26, 'Normal', 205);
INSERT INTO public."Goal" VALUES (231, 59, 15, 207, 45, 'Normal', 204);
INSERT INTO public."Goal" VALUES (232, 61, 16, 215, 18, 'Normal', 214);
INSERT INTO public."Goal" VALUES (233, 61, 16, 213, 35, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (234, 61, 16, 218, 52, 'Normal', 217);
INSERT INTO public."Goal" VALUES (235, 61, 16, 215, 69, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (236, 62, 1, 51, 25, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (237, 62, 1, 53, 42, 'Normal', 52);
INSERT INTO public."Goal" VALUES (238, 62, 1, 8, 59, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (239, 62, 28, 345, 40, 'Normal', 349);
INSERT INTO public."Goal" VALUES (240, 62, 28, 350, 59, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (241, 63, 23, 295, 51, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (243, 63, 23, 295, 89, 'Normal', 294);
INSERT INTO public."Goal" VALUES (244, 63, 23, 292, 24, 'Normal', 290);
INSERT INTO public."Goal" VALUES (245, 63, 23, 295, 43, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (246, 63, 23, 292, 62, 'Normal', 290);
INSERT INTO public."Goal" VALUES (247, 64, 2, 64, 39, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (250, 64, 27, 335, 81, 'Normal', 334);
INSERT INTO public."Goal" VALUES (251, 64, 27, 338, 16, 'Normal', 337);
INSERT INTO public."Goal" VALUES (253, 65, 12, 170, 63, 'Normal', 169);
INSERT INTO public."Goal" VALUES (254, 65, 12, 171, 80, 'Normal', 174);
INSERT INTO public."Goal" VALUES (255, 65, 20, 262, 73, 'Normal', 259);
INSERT INTO public."Goal" VALUES (256, 65, 20, 257, 8, 'Normal', 261);
INSERT INTO public."Goal" VALUES (257, 66, 9, 139, 53, 'Normal', 137);
INSERT INTO public."Goal" VALUES (258, 66, 9, 136, 70, 'Normal', 138);
INSERT INTO public."Goal" VALUES (259, 66, 26, 324, 84, 'Normal', 323);
INSERT INTO public."Goal" VALUES (260, 67, 24, 302, 60, 'Normal', 303);
INSERT INTO public."Goal" VALUES (261, 67, 24, 301, 77, 'Normal', 305);
INSERT INTO public."Goal" VALUES (262, 67, 24, 304, 8, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (263, 67, 24, 302, 25, 'Normal', 303);
INSERT INTO public."Goal" VALUES (264, 67, 22, 281, 11, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (265, 68, 25, 313, 67, 'Normal', 314);
INSERT INTO public."Goal" VALUES (266, 68, 10, 148, 22, 'Normal', 150);
INSERT INTO public."Goal" VALUES (268, 69, 17, 225, 74, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (269, 69, 17, 227, 5, 'Normal', 228);
INSERT INTO public."Goal" VALUES (271, 69, 21, 269, 52, 'Normal', 268);
INSERT INTO public."Goal" VALUES (272, 69, 21, 272, 71, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (273, 70, 18, 239, 81, 'Normal', 238);
INSERT INTO public."Goal" VALUES (274, 70, 11, 163, 44, 'Normal', 161);
INSERT INTO public."Goal" VALUES (275, 70, 11, 158, 63, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (276, 70, 11, 163, 82, 'Normal', 161);
INSERT INTO public."Goal" VALUES (277, 70, 11, 158, 17, 'Normal', 159);
INSERT INTO public."Goal" VALUES (279, 70, 11, 158, 55, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (280, 70, 11, 163, 74, 'Normal', 161);
INSERT INTO public."Goal" VALUES (281, 70, 11, 158, 9, 'Normal', 159);
INSERT INTO public."Goal" VALUES (282, 70, 11, 163, 28, 'Normal', 161);
INSERT INTO public."Goal" VALUES (283, 71, 31, 382, 88, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (284, 71, 3, 74, 55, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (285, 71, 3, 70, 74, 'Normal', 73);
INSERT INTO public."Goal" VALUES (286, 72, 35, 427, 9, 'Normal', 422);
INSERT INTO public."Goal" VALUES (287, 72, 35, 424, 26, 'Normal', 423);
INSERT INTO public."Goal" VALUES (288, 72, 35, 426, 43, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (289, 72, 35, 427, 60, 'Normal', 422);
INSERT INTO public."Goal" VALUES (290, 72, 29, 357, 66, 'Normal', 356);
INSERT INTO public."Goal" VALUES (291, 73, 8, 125, 16, 'Normal', 127);
INSERT INTO public."Goal" VALUES (292, 74, 14, 193, 23, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (293, 75, 3, 70, 30, 'Normal', 73);
INSERT INTO public."Goal" VALUES (294, 75, 9, 140, 15, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (295, 76, 11, 162, 37, 'Normal', 163);
INSERT INTO public."Goal" VALUES (296, 77, 24, 306, 37, 'Normal', 302);
INSERT INTO public."Goal" VALUES (297, 78, 21, 273, 51, 'Normal', 269);
INSERT INTO public."Goal" VALUES (298, 78, 21, 268, 68, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (299, 78, 22, 280, 48, 'Normal', 281);
INSERT INTO public."Goal" VALUES (300, 78, 22, 284, 67, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (301, 79, 17, 224, 58, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (302, 79, 17, 225, 75, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (303, 79, 17, 227, 6, 'Normal', 228);
INSERT INTO public."Goal" VALUES (304, 79, 18, 237, 59, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (305, 80, 27, 335, 65, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (306, 80, 27, 339, 82, 'Normal', 338);
INSERT INTO public."Goal" VALUES (307, 80, 27, 337, 13, 'Normal', 336);
INSERT INTO public."Goal" VALUES (309, 80, 27, 339, 47, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (310, 80, 25, 314, 70, 'Normal', 315);
INSERT INTO public."Goal" VALUES (311, 81, 26, 326, 81, 'Normal', 328);
INSERT INTO public."Goal" VALUES (312, 81, 26, 324, 16, 'Normal', 323);
INSERT INTO public."Goal" VALUES (313, 82, 29, 359, 79, 'Normal', 360);
INSERT INTO public."Goal" VALUES (314, 82, 6, 106, 8, 'Normal', 108);
INSERT INTO public."Goal" VALUES (315, 82, 6, 105, 27, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (317, 82, 6, 105, 65, 'Normal', 104);
INSERT INTO public."Goal" VALUES (318, 83, 36, 436, 19, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (319, 84, 5, 95, 7, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (320, 84, 5, 92, 24, 'Normal', 94);
INSERT INTO public."Goal" VALUES (321, 85, 20, 258, 41, 'Normal', 257);
INSERT INTO public."Goal" VALUES (322, 85, 20, 260, 60, 'Normal', 262);
INSERT INTO public."Goal" VALUES (323, 85, 20, 258, 79, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (324, 86, 15, 203, 21, 'Normal', 202);
INSERT INTO public."Goal" VALUES (325, 86, 15, 205, 38, 'Normal', 206);
INSERT INTO public."Goal" VALUES (326, 87, 12, 174, 63, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (327, 88, 19, 250, 35, 'Normal', 251);
INSERT INTO public."Goal" VALUES (328, 88, 19, 249, 52, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (329, 88, 7, 119, 74, 'Normal', 117);
INSERT INTO public."Goal" VALUES (330, 89, 23, 294, 42, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (331, 89, 23, 292, 59, 'Normal', 290);
INSERT INTO public."Goal" VALUES (333, 89, 28, 345, 20, 'Normal', 349);
INSERT INTO public."Goal" VALUES (334, 90, 33, 404, 49, 'Normal', 401);
INSERT INTO public."Goal" VALUES (335, 90, 1, 2, 12, 'Normal', 51);
INSERT INTO public."Goal" VALUES (336, 90, 1, 53, 31, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (337, 90, 1, 2, 50, 'Normal', 51);
INSERT INTO public."Goal" VALUES (338, 91, 35, 422, 56, 'Normal', 424);
INSERT INTO public."Goal" VALUES (339, 91, 35, 423, 73, 'Normal', 426);
INSERT INTO public."Goal" VALUES (340, 91, 35, 425, 4, 'Normal', 427);
INSERT INTO public."Goal" VALUES (341, 91, 13, 180, 23, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (342, 91, 13, 185, 42, 'Normal', 183);
INSERT INTO public."Goal" VALUES (343, 92, 36, 434, 63, 'Normal', 435);
INSERT INTO public."Goal" VALUES (344, 92, 36, 438, 80, 'Normal', 437);
INSERT INTO public."Goal" VALUES (345, 92, 36, 436, 11, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (347, 92, 29, 358, 34, 'Normal', 359);
INSERT INTO public."Goal" VALUES (348, 92, 29, 361, 53, 'Normal', 357);
INSERT INTO public."Goal" VALUES (349, 93, 2, 61, 70, 'Normal', 64);
INSERT INTO public."Goal" VALUES (350, 93, 2, 63, 87, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (352, 93, 14, 194, 45, 'Normal', 195);
INSERT INTO public."Goal" VALUES (354, 93, 14, 194, 83, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (356, 95, 23, 293, 67, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (357, 96, 6, 108, 5, 'Normal', 103);
INSERT INTO public."Goal" VALUES (358, 96, 6, 105, 22, 'Normal', 104);
INSERT INTO public."Goal" VALUES (359, 96, 21, 269, 78, 'Normal', 268);
INSERT INTO public."Goal" VALUES (360, 97, 7, 114, 12, 'Normal', 116);
INSERT INTO public."Goal" VALUES (361, 97, 7, 115, 29, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (362, 97, 7, 119, 46, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (363, 97, 31, 380, 89, 'Normal', 378);
INSERT INTO public."Goal" VALUES (364, 97, 31, 382, 24, 'Normal', 381);
INSERT INTO public."Goal" VALUES (366, 97, 31, 382, 62, 'Normal', 381);
INSERT INTO public."Goal" VALUES (367, 97, 31, 380, 81, 'Normal', 378);
INSERT INTO public."Goal" VALUES (368, 98, 1, 51, 19, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (369, 98, 1, 53, 36, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (370, 98, 1, 8, 53, 'Normal', 2);
INSERT INTO public."Goal" VALUES (371, 99, 22, 279, 26, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (372, 99, 22, 283, 43, 'Normal', 282);
INSERT INTO public."Goal" VALUES (374, 101, 30, 370, 49, 'Normal', 368);
INSERT INTO public."Goal" VALUES (375, 101, 30, 367, 68, 'Normal', 372);
INSERT INTO public."Goal" VALUES (376, 101, 30, 370, 87, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (377, 102, 3, 74, 47, 'Normal', 72);
INSERT INTO public."Goal" VALUES (379, 102, 27, 336, 60, 'Normal', 335);
INSERT INTO public."Goal" VALUES (381, 103, 9, 137, 54, 'Normal', 136);
INSERT INTO public."Goal" VALUES (382, 103, 9, 138, 71, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (383, 103, 15, 203, 71, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (384, 104, 16, 214, 61, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (385, 104, 16, 216, 78, 'Normal', 218);
INSERT INTO public."Goal" VALUES (387, 104, 12, 173, 17, 'Normal', 170);
INSERT INTO public."Goal" VALUES (388, 105, 20, 257, 68, 'Normal', 261);
INSERT INTO public."Goal" VALUES (389, 105, 24, 305, 9, 'Normal', 304);
INSERT INTO public."Goal" VALUES (390, 105, 24, 302, 28, 'Normal', 303);
INSERT INTO public."Goal" VALUES (391, 106, 25, 315, 75, 'Normal', 317);
INSERT INTO public."Goal" VALUES (392, 106, 5, 96, 20, 'Normal', 95);
INSERT INTO public."Goal" VALUES (393, 107, 18, 238, 82, 'Penalty', NULL);
INSERT INTO public."Goal" VALUES (394, 107, 18, 236, 13, 'Normal', 237);
INSERT INTO public."Goal" VALUES (395, 107, 18, 235, 30, 'Normal', NULL);
INSERT INTO public."Goal" VALUES (396, 107, 18, 238, 47, 'Normal', 240);
INSERT INTO public."Goal" VALUES (397, 108, 19, 248, 42, 'Normal', 246);
INSERT INTO public."Goal" VALUES (398, 102, 27, 338, 2, 'Normal', 330);
INSERT INTO public."Goal" VALUES (6, 2, 4, 81, 6, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (9, 3, 9, 137, 76, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (11, 3, 36, 433, 82, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (13, 4, 19, 249, 66, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (14, 4, 26, 328, 74, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (26, 7, 6, 104, 52, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (34, 9, 5, 97, 45, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (36, 11, 23, 294, 12, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (50, 14, 30, 367, 16, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (68, 18, 18, 239, 79, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (70, 19, 33, 402, 71, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (76, 21, 15, 204, 30, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (80, 21, 10, 149, 66, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (82, 22, 3, 74, 20, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (85, 23, 1, 50, 50, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (95, 26, 6, 108, 37, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (98, 27, 35, 422, 72, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (101, 27, 7, 118, 29, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (103, 28, 13, 183, 62, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (106, 28, 11, 158, 21, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (107, 29, 16, 218, 52, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (110, 29, 20, 262, 13, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (115, 29, 20, 257, 24, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (128, 31, 27, 338, 8, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (139, 33, 24, 302, 76, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (157, 39, 28, 346, 70, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (160, 41, 20, 260, 50, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (178, 43, 6, 106, 18, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (182, 44, 22, 281, 36, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (183, 44, 8, 126, 10, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (192, 47, 19, 251, 6, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (196, 47, 14, 196, 81, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (218, 54, 16, 215, 36, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (227, 58, 6, 108, 14, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (229, 59, 15, 207, 7, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (242, 63, 23, 292, 70, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (248, 64, 2, 62, 56, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (249, 64, 27, 338, 62, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (252, 65, 12, 172, 46, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (267, 68, 10, 151, 41, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (270, 69, 21, 272, 33, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (278, 70, 11, 163, 36, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (308, 80, 27, 335, 30, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (316, 82, 6, 106, 46, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (332, 89, 28, 350, 85, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (346, 92, 36, 434, 28, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (351, 93, 2, 60, 18, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (353, 93, 14, 192, 64, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (355, 95, 4, 84, 84, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (365, 97, 31, 380, 43, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (373, 99, 10, 150, 27, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (386, 104, 12, 171, 82, 'Set-piece', NULL);
INSERT INTO public."Goal" VALUES (402, 95, 23, 84, 45, 'Own-goal', NULL);

INSERT INTO public."Match" VALUES (1, 1, 2, 2, 16, 2, '2026-09-08 18:45:00', true);
INSERT INTO public."Match" VALUES (2, 1, 2, 10, 4, 10, '2026-09-08 18:45:00', true);
INSERT INTO public."Match" VALUES (3, 1, 2, 9, 36, 9, '2026-09-08 21:00:00', true);
INSERT INTO public."Match" VALUES (4, 1, 2, 19, 26, 19, '2026-09-08 21:00:00', true);
INSERT INTO public."Match" VALUES (5, 1, 2, 24, 21, 24, '2026-09-08 21:00:00', true);
INSERT INTO public."Match" VALUES (6, 1, 2, 27, 15, 27, '2026-09-08 21:00:00', true);
INSERT INTO public."Match" VALUES (7, 1, 2, 6, 13, 6, '2026-09-09 18:45:00', true);
INSERT INTO public."Match" VALUES (8, 1, 2, 34, 35, 34, '2026-09-09 18:45:00', true);
INSERT INTO public."Match" VALUES (9, 1, 2, 20, 5, 20, '2026-09-09 21:00:00', true);
INSERT INTO public."Match" VALUES (10, 1, 2, 22, 3, 22, '2026-09-09 21:00:00', true);
INSERT INTO public."Match" VALUES (11, 1, 2, 23, 32, 23, '2026-09-09 21:00:00', true);
INSERT INTO public."Match" VALUES (12, 1, 2, 33, 14, 33, '2026-09-09 21:00:00', true);
INSERT INTO public."Match" VALUES (13, 1, 2, 12, 28, 12, '2026-09-10 18:45:00', true);
INSERT INTO public."Match" VALUES (14, 1, 2, 25, 30, 25, '2026-09-10 18:45:00', true);
INSERT INTO public."Match" VALUES (15, 1, 2, 7, 8, 7, '2026-09-10 21:00:00', true);
INSERT INTO public."Match" VALUES (16, 1, 2, 11, 17, 11, '2026-09-10 21:00:00', true);
INSERT INTO public."Match" VALUES (17, 1, 2, 1, 29, 1, '2026-09-10 21:00:00', true);
INSERT INTO public."Match" VALUES (18, 1, 2, 31, 18, 31, '2026-09-10 21:00:00', true);
INSERT INTO public."Match" VALUES (19, 1, 2, 18, 33, 18, '2026-10-13 18:45:00', true);
INSERT INTO public."Match" VALUES (20, 1, 2, 29, 31, 29, '2026-10-13 18:45:00', true);
INSERT INTO public."Match" VALUES (21, 1, 2, 15, 10, 15, '2026-10-13 21:00:00', true);
INSERT INTO public."Match" VALUES (22, 1, 2, 3, 19, 3, '2026-10-13 21:00:00', true);
INSERT INTO public."Match" VALUES (23, 1, 2, 5, 1, 5, '2026-10-13 21:00:00', true);
INSERT INTO public."Match" VALUES (24, 1, 2, 17, 25, 17, '2026-10-13 21:00:00', true);
INSERT INTO public."Match" VALUES (25, 1, 2, 36, 22, 36, '2026-10-13 21:00:00', true);
INSERT INTO public."Match" VALUES (26, 1, 2, 14, 6, 14, '2026-10-13 21:00:00', true);
INSERT INTO public."Match" VALUES (27, 1, 2, 35, 7, 35, '2026-10-13 21:00:00', true);
INSERT INTO public."Match" VALUES (28, 1, 2, 13, 11, 13, '2026-10-14 18:45:00', true);
INSERT INTO public."Match" VALUES (29, 1, 2, 16, 20, 16, '2026-10-14 18:45:00', true);
INSERT INTO public."Match" VALUES (30, 1, 2, 21, 23, 21, '2026-10-14 21:00:00', true);
INSERT INTO public."Match" VALUES (31, 1, 2, 28, 27, 28, '2026-10-14 21:00:00', true);
INSERT INTO public."Match" VALUES (32, 1, 2, 4, 12, 4, '2026-10-14 21:00:00', true);
INSERT INTO public."Match" VALUES (33, 1, 2, 26, 24, 26, '2026-10-14 21:00:00', true);
INSERT INTO public."Match" VALUES (34, 1, 2, 8, 9, 8, '2026-10-14 21:00:00', true);
INSERT INTO public."Match" VALUES (35, 1, 2, 30, 2, 30, '2026-10-14 21:00:00', true);
INSERT INTO public."Match" VALUES (36, 1, 2, 32, 34, 32, '2026-10-14 21:00:00', true);
INSERT INTO public."Match" VALUES (37, 1, 2, 12, 31, 12, '2026-10-20 18:45:00', true);
INSERT INTO public."Match" VALUES (38, 1, 2, 29, 9, 29, '2026-10-20 18:45:00', true);
INSERT INTO public."Match" VALUES (39, 1, 2, 28, 32, 28, '2026-10-20 21:00:00', true);
INSERT INTO public."Match" VALUES (40, 1, 2, 24, 25, 24, '2026-10-20 21:00:00', true);
INSERT INTO public."Match" VALUES (41, 1, 2, 20, 36, 20, '2026-10-20 21:00:00', true);
INSERT INTO public."Match" VALUES (42, 1, 2, 21, 2, 21, '2026-10-20 21:00:00', true);
INSERT INTO public."Match" VALUES (43, 1, 2, 23, 6, 23, '2026-10-20 21:00:00', true);
INSERT INTO public."Match" VALUES (44, 1, 2, 22, 8, 22, '2026-10-20 21:00:00', true);
INSERT INTO public."Match" VALUES (45, 1, 2, 34, 5, 34, '2026-10-20 21:00:00', true);
INSERT INTO public."Match" VALUES (46, 1, 2, 11, 1, 11, '2026-10-21 18:45:00', true);
INSERT INTO public."Match" VALUES (47, 1, 2, 19, 14, 19, '2026-10-21 18:45:00', true);
INSERT INTO public."Match" VALUES (48, 1, 2, 4, 35, 4, '2026-10-21 21:00:00', true);
INSERT INTO public."Match" VALUES (49, 1, 2, 10, 18, 10, '2026-10-21 21:00:00', true);
INSERT INTO public."Match" VALUES (50, 1, 2, 7, 3, 7, '2026-10-21 21:00:00', true);
INSERT INTO public."Match" VALUES (51, 1, 2, 15, 30, 15, '2026-10-21 21:00:00', true);
INSERT INTO public."Match" VALUES (52, 1, 2, 27, 17, 27, '2026-10-21 21:00:00', true);
INSERT INTO public."Match" VALUES (53, 1, 2, 26, 13, 26, '2026-10-21 21:00:00', true);
INSERT INTO public."Match" VALUES (54, 1, 2, 33, 16, 33, '2026-10-21 21:00:00', true);
INSERT INTO public."Match" VALUES (55, 1, 2, 30, 33, 30, '2026-11-03 18:45:00', true);
INSERT INTO public."Match" VALUES (56, 1, 2, 14, 34, 14, '2026-11-03 18:45:00', true);
INSERT INTO public."Match" VALUES (57, 1, 2, 5, 7, 5, '2026-11-03 21:00:00', true);
INSERT INTO public."Match" VALUES (58, 1, 2, 6, 4, 6, '2026-11-03 21:00:00', true);
INSERT INTO public."Match" VALUES (59, 1, 2, 13, 15, 13, '2026-11-03 21:00:00', true);
INSERT INTO public."Match" VALUES (60, 1, 2, 8, 19, 8, '2026-11-03 21:00:00', true);
INSERT INTO public."Match" VALUES (61, 1, 2, 16, 32, 16, '2026-11-03 21:00:00', true);
INSERT INTO public."Match" VALUES (62, 1, 2, 1, 28, 1, '2026-11-03 21:00:00', true);
INSERT INTO public."Match" VALUES (63, 1, 2, 36, 23, 36, '2026-11-03 21:00:00', true);
INSERT INTO public."Match" VALUES (64, 1, 2, 2, 27, 2, '2026-11-04 18:45:00', true);
INSERT INTO public."Match" VALUES (65, 1, 2, 12, 20, 12, '2026-11-04 18:45:00', true);
INSERT INTO public."Match" VALUES (66, 1, 2, 9, 26, 9, '2026-11-04 21:00:00', true);
INSERT INTO public."Match" VALUES (67, 1, 2, 24, 22, 24, '2026-11-04 21:00:00', true);
INSERT INTO public."Match" VALUES (68, 1, 2, 25, 10, 25, '2026-11-04 21:00:00', true);
INSERT INTO public."Match" VALUES (69, 1, 2, 17, 21, 17, '2026-11-04 21:00:00', true);
INSERT INTO public."Match" VALUES (70, 1, 2, 18, 11, 18, '2026-11-04 21:00:00', true);
INSERT INTO public."Match" VALUES (71, 1, 2, 31, 3, 31, '2026-11-04 21:00:00', true);
INSERT INTO public."Match" VALUES (72, 1, 2, 35, 29, 35, '2026-11-04 21:00:00', true);
INSERT INTO public."Match" VALUES (73, 1, 2, 8, 16, 8, '2026-11-24 18:45:00', true);
INSERT INTO public."Match" VALUES (74, 1, 2, 14, 4, 14, '2026-11-24 18:45:00', true);
INSERT INTO public."Match" VALUES (75, 1, 2, 3, 9, 3, '2026-11-24 21:00:00', true);
INSERT INTO public."Match" VALUES (76, 1, 2, 11, 2, 11, '2026-11-24 21:00:00', true);
INSERT INTO public."Match" VALUES (77, 1, 2, 13, 24, 13, '2026-11-24 21:00:00', true);
INSERT INTO public."Match" VALUES (78, 1, 2, 21, 22, 21, '2026-11-24 21:00:00', true);
INSERT INTO public."Match" VALUES (79, 1, 2, 17, 18, 17, '2026-11-24 21:00:00', true);
INSERT INTO public."Match" VALUES (80, 1, 2, 27, 25, 27, '2026-11-24 21:00:00', true);
INSERT INTO public."Match" VALUES (81, 1, 2, 32, 26, 32, '2026-11-24 21:00:00', true);
INSERT INTO public."Match" VALUES (82, 1, 2, 29, 6, 29, '2026-11-25 18:45:00', true);
INSERT INTO public."Match" VALUES (83, 1, 2, 31, 36, 31, '2026-11-25 18:45:00', true);
INSERT INTO public."Match" VALUES (84, 1, 2, 5, 35, 5, '2026-11-25 21:00:00', true);
INSERT INTO public."Match" VALUES (85, 1, 2, 10, 20, 10, '2026-11-25 21:00:00', true);
INSERT INTO public."Match" VALUES (86, 1, 2, 15, 34, 15, '2026-11-25 21:00:00', true);
INSERT INTO public."Match" VALUES (87, 1, 2, 30, 12, 30, '2026-11-25 21:00:00', true);
INSERT INTO public."Match" VALUES (88, 1, 2, 19, 7, 19, '2026-11-25 21:00:00', true);
INSERT INTO public."Match" VALUES (89, 1, 2, 23, 28, 23, '2026-11-25 21:00:00', true);
INSERT INTO public."Match" VALUES (90, 1, 2, 33, 1, 33, '2026-11-25 21:00:00', true);
INSERT INTO public."Match" VALUES (91, 1, 2, 35, 13, 35, '2026-12-08 18:45:00', true);
INSERT INTO public."Match" VALUES (92, 1, 2, 36, 29, 36, '2026-12-08 18:45:00', true);
INSERT INTO public."Match" VALUES (93, 1, 2, 2, 14, 2, '2026-12-08 21:00:00', true);
INSERT INTO public."Match" VALUES (94, 1, 2, 28, 33, 28, '2026-12-08 21:00:00', true);
INSERT INTO public."Match" VALUES (95, 1, 2, 4, 23, 4, '2026-12-08 21:00:00', true);
INSERT INTO public."Match" VALUES (96, 1, 2, 6, 21, 6, '2026-12-08 21:00:00', true);
INSERT INTO public."Match" VALUES (97, 1, 2, 7, 31, 7, '2026-12-08 21:00:00', true);
INSERT INTO public."Match" VALUES (98, 1, 2, 1, 17, 1, '2026-12-08 21:00:00', true);
INSERT INTO public."Match" VALUES (99, 1, 2, 22, 10, 22, '2026-12-08 21:00:00', true);
INSERT INTO public."Match" VALUES (100, 1, 2, 26, 11, 26, '2026-12-09 18:45:00', true);
INSERT INTO public."Match" VALUES (101, 1, 2, 32, 30, 32, '2026-12-09 18:45:00', true);
INSERT INTO public."Match" VALUES (102, 1, 2, 3, 27, 3, '2026-12-09 21:00:00', true);
INSERT INTO public."Match" VALUES (103, 1, 2, 9, 15, 9, '2026-12-09 21:00:00', true);
INSERT INTO public."Match" VALUES (104, 1, 2, 16, 12, 16, '2026-12-09 21:00:00', true);
INSERT INTO public."Match" VALUES (105, 1, 2, 20, 24, 20, '2026-12-09 21:00:00', true);
INSERT INTO public."Match" VALUES (106, 1, 2, 25, 5, 25, '2026-12-09 21:00:00', true);
INSERT INTO public."Match" VALUES (107, 1, 2, 18, 8, 18, '2026-12-09 21:00:00', true);
INSERT INTO public."Match" VALUES (108, 1, 2, 34, 19, 34, '2026-12-09 21:00:00', true);
INSERT INTO public."Match" VALUES (109, 1, 2, 7, 1, 7, '2027-01-19 21:00:00', false);
INSERT INTO public."Match" VALUES (110, 1, 2, 27, 6, 27, '2027-01-19 21:00:00', false);
INSERT INTO public."Match" VALUES (111, 1, 2, 23, 20, 23, '2027-01-19 21:00:00', false);
INSERT INTO public."Match" VALUES (112, 1, 2, 3, 15, 3, '2027-01-19 21:00:00', false);
INSERT INTO public."Match" VALUES (113, 1, 2, 21, 9, 21, '2027-01-19 21:00:00', false);
INSERT INTO public."Match" VALUES (114, 1, 2, 5, 22, 5, '2027-01-19 21:00:00', false);
INSERT INTO public."Match" VALUES (115, 1, 2, 11, 24, 11, '2027-01-19 18:45:00', false);
INSERT INTO public."Match" VALUES (116, 1, 2, 14, 25, 14, '2027-01-19 18:45:00', false);
INSERT INTO public."Match" VALUES (117, 1, 2, 33, 26, 33, '2027-01-19 21:00:00', false);
INSERT INTO public."Match" VALUES (118, 1, 2, 4, 28, 4, '2027-01-20 21:00:00', false);
INSERT INTO public."Match" VALUES (119, 1, 2, 17, 10, 17, '2027-01-20 21:00:00', false);
INSERT INTO public."Match" VALUES (120, 1, 2, 36, 13, 36, '2027-01-20 21:00:00', false);
INSERT INTO public."Match" VALUES (121, 1, 2, 12, 19, 12, '2027-01-20 18:45:00', false);
INSERT INTO public."Match" VALUES (122, 1, 2, 34, 18, 34, '2027-01-20 21:00:00', false);
INSERT INTO public."Match" VALUES (123, 1, 2, 30, 8, 30, '2027-01-20 18:45:00', false);
INSERT INTO public."Match" VALUES (124, 1, 2, 16, 35, 16, '2027-01-20 21:00:00', false);
INSERT INTO public."Match" VALUES (125, 1, 2, 31, 2, 31, '2027-01-20 21:00:00', false);
INSERT INTO public."Match" VALUES (126, 1, 2, 29, 32, 29, '2027-01-20 18:45:00', false);
INSERT INTO public."Match" VALUES (127, 1, 2, 1, 15, 1, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (128, 1, 2, 6, 3, 6, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (129, 1, 2, 20, 27, 20, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (130, 1, 2, 9, 23, 9, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (131, 1, 2, 22, 7, 22, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (132, 1, 2, 24, 21, 24, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (133, 1, 2, 26, 4, 26, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (134, 1, 2, 28, 5, 28, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (135, 1, 2, 10, 11, 10, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (136, 1, 2, 25, 14, 25, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (137, 1, 2, 13, 33, 13, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (138, 1, 2, 19, 17, 19, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (139, 1, 2, 18, 36, 18, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (140, 1, 2, 8, 12, 8, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (141, 1, 2, 35, 34, 35, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (142, 1, 2, 2, 30, 2, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (143, 1, 2, 32, 31, 32, '2027-01-27 21:00:00', false);
INSERT INTO public."Match" VALUES (144, 1, 2, 16, 29, 16, '2027-01-27 21:00:00', false);

INSERT INTO public."MatchPlayer" VALUES (1, 54, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 55, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 56, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 57, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 58, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 59, true, 90, 0, 1, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 60, true, 90, 1, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 61, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 62, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 63, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 64, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (1, 208, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 209, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 210, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 211, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 212, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 213, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 214, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 215, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 216, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 217, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (1, 218, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (132, 573, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 296, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 299, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 298, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 575, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 302, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 305, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 303, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 304, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 576, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 577, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (132, 558, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 263, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 265, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 269, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 559, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 562, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 272, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 271, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 273, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 561, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (132, 268, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (2, 76, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 77, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 78, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 79, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 80, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 81, true, 90, 2, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 82, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 83, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 84, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 85, true, 90, 0, 1, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 86, true, 90, 1, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (2, 142, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 143, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 144, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 145, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 146, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 147, true, 90, 1, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 148, true, 90, 0, 1, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 149, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 150, true, 90, 1, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 151, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (2, 152, true, 90, 0, 1, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (3, 131, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 132, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 133, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 134, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 135, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 136, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 137, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 138, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 139, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 140, true, 90, 0, 1, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 141, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (3, 428, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 429, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 430, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 431, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 432, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 433, true, 90, 1, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 434, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 435, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 436, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 437, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (3, 438, true, 90, 1, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (4, 241, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 242, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 243, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (5, 263, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 264, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 265, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 266, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 267, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 268, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 269, true, 90, 0, 1, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 270, true, 90, 1, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 271, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 272, true, 90, 0, 1, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 273, true, 90, 1, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (5, 296, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 297, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 298, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 299, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 300, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 301, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 302, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 303, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 304, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 305, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (5, 306, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (6, 197, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 198, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 199, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 200, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 201, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 202, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 203, true, 90, 0, 1, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 204, true, 90, 1, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 205, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 206, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 207, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (6, 329, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 330, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 331, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 332, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 333, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 334, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 335, true, 90, 1, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 336, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 337, true, 90, 1, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 338, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (6, 339, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (127, 2, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 8, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 45, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 46, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 47, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 48, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 49, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 50, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 51, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 52, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 53, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 197, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 198, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 199, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 200, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 201, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 202, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 203, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 204, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 205, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 206, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 207, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 458, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 459, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 460, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 461, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 462, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (127, 528, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 529, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 530, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 531, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (127, 532, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (4, 244, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 245, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 246, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 247, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 248, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 249, true, 90, 1, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 250, true, 90, 1, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 251, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (4, 318, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (4, 319, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (4, 320, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (4, 321, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (4, 322, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (4, 323, true, 90, 1, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (4, 324, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (4, 325, true, 90, 0, 1, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (8, 406, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 407, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 408, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 409, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 410, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 411, true, 90, 0, 1, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 412, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 413, true, 90, 1, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 414, true, 90, 1, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 415, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 416, true, 90, 1, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (8, 417, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 418, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 419, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 420, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 421, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 422, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 423, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 424, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 425, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 426, true, 90, 0, 1, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (8, 427, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (10, 65, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 66, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 67, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 68, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 69, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 70, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 71, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 72, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 73, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 74, true, 90, 0, 1, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 75, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (10, 274, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 275, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 276, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 277, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 278, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 279, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 280, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 281, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 282, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 283, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (10, 284, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (4, 326, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (4, 327, true, 90, 0, 1, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (4, 328, true, 90, 2, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (7, 98, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 99, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 100, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 101, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 102, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 103, true, 90, 2, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 104, true, 90, 2, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 105, true, 90, 0, 2, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 106, true, 90, 1, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 107, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 108, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (7, 175, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 176, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 177, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 178, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 179, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 180, true, 90, 1, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 181, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 182, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 183, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 184, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (7, 185, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (9, 87, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 88, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 89, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 90, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 91, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 92, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 93, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 94, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 95, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 96, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 97, true, 90, 1, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (9, 252, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 253, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 254, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 255, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 256, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 257, true, 90, 1, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 258, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 259, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 260, true, 90, 1, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 261, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (9, 262, true, 90, 0, 1, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (11, 285, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (11, 286, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (11, 287, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (11, 288, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (11, 289, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (11, 290, true, 90, 0, 2, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (11, 291, true, 90, 2, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (11, 292, true, 90, 2, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (11, 293, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (28, 181, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 182, true, 90, 0, 1, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 183, true, 90, 1, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 184, true, 90, 1, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 185, true, 90, 0, 1, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 153, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 154, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 155, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 156, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 157, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 158, true, 90, 1, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 159, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 160, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 161, true, 90, 0, 1, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 162, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (12, 186, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (12, 187, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (12, 188, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (12, 189, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (11, 294, true, 90, 2, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (12, 191, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (12, 192, true, 90, 1, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (12, 193, true, 90, 0, 1, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (12, 194, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (12, 195, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (12, 196, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (12, 395, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 396, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 397, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 398, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 399, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 400, true, 90, 0, 1, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 401, true, 90, 0, 1, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 402, true, 90, 1, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 403, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 404, true, 90, 1, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 405, true, 90, 1, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (12, 190, true, 77, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (13, 164, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 165, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 166, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 167, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 168, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 169, true, 90, 0, 1, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 170, true, 90, 1, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 171, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 172, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 173, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 174, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (13, 340, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 341, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 342, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 343, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 344, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 345, true, 90, 0, 1, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 346, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 347, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 348, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 349, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (13, 350, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (11, 295, true, 90, 0, 2, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (11, 384, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 385, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 386, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 387, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 388, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 389, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 390, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 391, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 392, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 393, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (11, 394, true, 90, 1, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (14, 307, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 308, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 309, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 310, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 311, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 312, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 313, true, 90, 1, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 314, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 315, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 316, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 317, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (14, 362, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 363, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 364, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 365, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 366, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 367, true, 90, 1, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 368, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 369, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 370, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 371, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (14, 372, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (28, 163, true, 90, 1, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (28, 175, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 176, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 177, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 178, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 179, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (28, 180, true, 90, 1, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (29, 261, true, 90, 0, 2, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (29, 262, true, 90, 3, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (31, 329, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 330, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 331, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 332, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 333, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 334, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 335, true, 90, 2, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 336, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 337, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 338, true, 90, 2, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 339, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (31, 340, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 341, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 342, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 343, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 344, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 345, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 346, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 347, true, 90, 0, 1, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 348, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 349, true, 90, 0, 1, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (31, 350, true, 90, 0, 1, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (95, 287, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (95, 288, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (95, 289, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (95, 290, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (95, 291, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (95, 292, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (95, 293, true, 90, 1, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (15, 109, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 110, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 111, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 112, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 113, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 114, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 115, true, 90, 2, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 116, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 117, true, 90, 0, 1, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 118, true, 90, 0, 2, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 119, true, 90, 2, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (15, 120, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 121, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 122, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 123, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 124, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 125, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 126, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 127, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 128, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 129, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (15, 130, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (16, 153, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 154, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 155, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 156, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 157, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 158, true, 90, 1, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 159, true, 90, 0, 1, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 160, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 161, true, 90, 1, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 162, true, 90, 2, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 163, true, 90, 0, 1, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (16, 219, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 220, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 221, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 222, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 223, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 224, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 225, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 226, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 227, true, 90, 1, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 228, true, 90, 0, 1, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (16, 229, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (17, 2, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 8, true, 90, 0, 1, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 45, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 46, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 47, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 48, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 49, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 50, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 51, true, 90, 0, 1, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 52, true, 90, 2, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 53, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (17, 351, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 352, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 353, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 354, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 355, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 356, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 357, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 358, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 359, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 360, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (17, 361, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (18, 230, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 231, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 232, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 233, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 234, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 235, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 236, true, 90, 2, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 237, true, 90, 0, 2, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 238, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 239, true, 90, 1, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 240, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (18, 373, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 374, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 375, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (95, 294, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (95, 295, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (20, 351, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 352, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 353, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 354, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 355, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 356, true, 90, 1, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 357, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 358, true, 90, 0, 1, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 359, true, 90, 1, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 360, true, 90, 0, 1, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 361, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (20, 373, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 374, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 375, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 376, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 377, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 378, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 379, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 380, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 381, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 382, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (20, 383, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 376, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 377, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 378, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 379, true, 90, 0, 1, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 380, true, 90, 1, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 381, true, 90, 1, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 382, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (18, 383, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (19, 230, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 231, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 232, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 233, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 234, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 235, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 236, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 237, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 238, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 239, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 240, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (19, 395, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 396, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 397, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 398, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 399, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 400, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 401, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 402, true, 90, 1, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 403, true, 90, 1, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 404, true, 90, 0, 1, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (19, 405, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (21, 142, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 143, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 144, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 145, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 146, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 147, true, 90, 0, 1, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 148, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 149, true, 90, 2, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 150, true, 90, 2, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 151, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 152, true, 90, 0, 1, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (21, 197, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 198, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 199, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 200, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 201, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 202, true, 90, 1, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 203, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 204, true, 90, 1, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 205, true, 90, 0, 1, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 206, true, 90, 1, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (21, 207, true, 90, 0, 1, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (24, 219, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 220, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 221, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 222, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 223, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 224, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 225, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 226, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 227, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 228, true, 90, 1, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 229, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (24, 307, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (24, 308, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (24, 309, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (22, 247, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (24, 311, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (24, 312, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (24, 313, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (24, 314, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (24, 315, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (24, 316, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (24, 317, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (24, 310, true, 85, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (22, 248, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (22, 249, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (22, 250, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (25, 274, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 275, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 276, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 277, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 278, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 279, true, 90, 0, 1, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 280, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 281, true, 90, 1, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 282, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 283, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 284, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (25, 428, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (25, 429, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (25, 430, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (25, 431, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (25, 432, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (25, 433, true, 90, 1, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (25, 434, true, 90, 0, 1, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (25, 435, true, 90, 1, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (22, 251, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (22, 65, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 66, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 67, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 68, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 69, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 70, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 71, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 72, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 73, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 74, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 75, true, 90, 0, 1, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (22, 241, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (22, 242, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (22, 243, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (22, 244, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (22, 245, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (22, 246, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (23, 2, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 8, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 45, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 46, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 47, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 48, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 49, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 50, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 51, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 52, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 53, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (23, 87, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 88, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 89, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 90, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 91, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 92, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 93, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 94, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 95, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 96, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (23, 97, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (25, 436, true, 90, 0, 1, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (25, 437, true, 90, 1, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (25, 438, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (26, 98, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 99, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 100, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 101, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 102, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 103, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 104, true, 90, 2, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 105, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 106, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 107, true, 90, 0, 2, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 108, true, 90, 2, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (26, 186, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 187, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 188, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 189, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 190, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 191, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 192, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 193, true, 90, 1, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 194, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 195, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (26, 196, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (27, 109, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 110, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 111, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 112, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 113, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 114, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 115, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 116, true, 90, 0, 1, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 117, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 118, true, 90, 2, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 119, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (27, 417, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 418, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 419, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 420, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 421, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 422, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 423, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 424, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 425, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 426, true, 90, 0, 1, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (27, 427, true, 90, 0, 1, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (30, 263, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 264, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 265, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 266, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 267, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 268, true, 90, 1, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 269, true, 90, 0, 1, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 270, true, 90, 0, 1, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 271, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 272, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 273, true, 90, 1, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (30, 285, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 286, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 287, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 288, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 289, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 290, true, 90, 0, 2, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 291, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 292, true, 90, 2, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 293, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 294, true, 90, 0, 1, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (30, 295, true, 90, 2, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (32, 76, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 77, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 78, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 79, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 80, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 81, true, 90, 0, 1, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 82, true, 90, 2, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 83, true, 90, 0, 1, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 84, true, 90, 0, 2, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 85, true, 90, 2, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 86, true, 90, 2, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (32, 164, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 165, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 166, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 167, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 168, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 169, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 170, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 171, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 172, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 173, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (32, 174, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (29, 208, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 209, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 210, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 211, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 212, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 213, true, 90, 1, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 214, true, 90, 0, 1, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 215, true, 90, 1, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 216, true, 90, 0, 1, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 217, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 218, true, 90, 1, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (29, 252, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (29, 253, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (29, 254, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (29, 255, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (29, 256, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (29, 257, true, 90, 3, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (29, 258, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (29, 259, true, 90, 0, 1, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (29, 260, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (34, 120, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 121, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 122, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 123, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 124, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 125, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 126, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 127, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 128, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 129, true, 90, 1, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 130, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (34, 131, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 132, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 133, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 134, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 135, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 136, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 137, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 138, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 139, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 140, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (34, 141, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (35, 54, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 55, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 56, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 57, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 58, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 59, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 60, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 61, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 62, true, 90, 1, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 63, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 64, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (35, 362, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 363, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 364, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 365, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 366, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 367, true, 90, 1, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 368, true, 90, 1, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 369, true, 90, 0, 1, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 370, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 371, true, 90, 1, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (35, 372, true, 90, 0, 1, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (33, 299, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 300, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 301, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 302, true, 90, 1, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 303, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 304, true, 90, 0, 1, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 305, true, 90, 1, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 306, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 318, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 319, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 320, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 321, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 322, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 323, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 324, true, 90, 1, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 325, true, 90, 1, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (36, 384, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 385, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 386, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 387, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 388, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 389, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (33, 326, true, 90, 0, 1, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 327, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 328, true, 90, 1, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (33, 296, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 297, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (33, 298, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (36, 390, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 391, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 392, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 393, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 394, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (36, 406, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 407, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 408, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 409, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 410, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 411, true, 90, 2, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 412, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 414, true, 90, 1, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 415, true, 90, 0, 1, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 416, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (36, 413, true, 55, 0, 2, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (37, 164, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 165, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 166, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 167, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 168, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 169, true, 90, 0, 1, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 170, true, 90, 1, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 171, true, 90, 1, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 172, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 173, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 174, true, 90, 0, 1, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (37, 373, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 374, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 375, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 376, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 377, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 378, true, 90, 0, 1, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 379, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 380, true, 90, 1, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 381, true, 90, 0, 1, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 382, true, 90, 1, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (37, 383, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (38, 131, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 132, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 133, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 134, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 135, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 136, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 137, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 138, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 139, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 140, true, 90, 0, 1, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 141, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (38, 351, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 352, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 353, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 354, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 355, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 356, true, 90, 1, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 357, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 358, true, 90, 0, 1, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 359, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 360, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (38, 361, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (39, 340, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 341, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 342, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 343, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 344, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 345, true, 90, 2, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 346, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 347, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 348, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 349, true, 90, 0, 1, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 350, true, 90, 0, 1, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (39, 384, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 385, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 386, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 387, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 388, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 389, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 390, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 391, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 392, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 393, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (39, 394, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (40, 296, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 297, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 298, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 299, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 300, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 301, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 302, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 303, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 304, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 305, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 306, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (40, 307, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 308, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 309, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 310, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 311, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 312, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 313, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 314, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 315, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 316, true, 90, 0, 1, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (40, 317, true, 90, 1, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (42, 54, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 55, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 56, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 57, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 58, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 59, true, 90, 0, 1, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 60, true, 90, 1, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 61, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 62, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 63, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 64, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (42, 263, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 264, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 265, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 266, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 267, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 268, true, 90, 2, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 269, true, 90, 0, 2, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 270, true, 90, 0, 2, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 271, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 272, true, 90, 1, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (42, 273, true, 90, 2, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (41, 252, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 253, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 254, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 255, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 256, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 257, true, 90, 1, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 258, true, 90, 0, 1, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 259, true, 90, 1, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 260, true, 90, 2, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 261, true, 90, 0, 1, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 262, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (41, 428, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 429, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 430, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 431, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 432, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 433, true, 90, 0, 1, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 434, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 435, true, 90, 1, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 436, true, 90, 2, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 437, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (41, 438, true, 90, 0, 1, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (43, 98, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 99, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 100, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 101, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 102, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 103, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 104, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 105, true, 90, 1, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 106, true, 90, 1, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 107, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (43, 108, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (45, 87, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 88, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 89, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 90, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 91, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 92, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 93, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 94, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 95, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 96, true, 90, 0, 1, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 97, true, 90, 1, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (45, 406, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 407, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 408, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 409, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 410, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 411, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 412, true, 90, 1, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 413, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 414, true, 90, 0, 1, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 415, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (45, 416, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (46, 2, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 8, true, 90, 0, 2, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 45, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 46, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 47, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 48, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 49, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 50, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 51, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 52, true, 90, 2, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 53, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (46, 153, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 154, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 155, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 156, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 157, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 158, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 159, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 160, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 161, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 162, true, 90, 1, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (46, 163, true, 90, 0, 1, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (43, 285, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 286, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 287, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 288, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 289, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 290, true, 90, 0, 2, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 291, true, 90, 1, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 292, true, 90, 2, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 293, true, 90, 0, 1, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 294, true, 90, 1, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (43, 295, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (44, 120, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 121, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 122, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 123, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 124, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 125, true, 90, 0, 1, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 126, true, 90, 2, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 127, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 128, true, 90, 1, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 129, true, 90, 0, 1, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 130, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (44, 274, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 275, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 276, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 277, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 278, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 279, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 280, true, 90, 0, 1, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 281, true, 90, 2, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 282, true, 90, 1, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 283, true, 90, 0, 1, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (44, 284, true, 90, 1, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (48, 76, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 77, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 78, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 79, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 80, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 81, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 82, true, 90, 1, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 83, true, 90, 0, 1, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 84, true, 90, 0, 1, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 85, true, 90, 1, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 86, true, 90, 1, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (48, 417, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 419, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 420, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 421, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 422, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 423, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 424, true, 90, 0, 1, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 425, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 426, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 427, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (48, 418, true, 63, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (49, 142, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 143, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 144, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 145, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 146, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 147, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 148, true, 90, 1, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 149, true, 90, 1, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 150, true, 90, 0, 1, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 151, true, 90, 0, 1, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 152, true, 90, 1, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (49, 230, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 231, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 232, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 233, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 234, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 235, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 236, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 237, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 238, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 239, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (49, 240, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (50, 65, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 66, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 67, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 68, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 69, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 70, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 71, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 72, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 73, true, 90, 0, 1, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 74, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 75, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (50, 109, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (50, 110, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (50, 111, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (50, 112, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (50, 113, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (47, 244, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 245, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 246, true, 90, 0, 1, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 247, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 248, true, 90, 1, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 249, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 250, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 251, true, 90, 1, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 186, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 187, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 188, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 189, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 190, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 191, true, 90, 2, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 192, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 193, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 194, true, 90, 0, 2, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 195, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 196, true, 90, 2, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (47, 241, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 242, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (47, 243, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (50, 114, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (50, 115, true, 90, 0, 1, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (50, 116, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (50, 117, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (50, 118, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (50, 119, true, 90, 0, 1, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (51, 197, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 198, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 199, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 200, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 201, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 202, true, 90, 1, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 203, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 204, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 205, true, 90, 0, 1, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 206, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 207, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (51, 362, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 363, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 364, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 365, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 366, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 367, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 368, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 369, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 370, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 371, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (51, 372, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (52, 219, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 220, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 221, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 222, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 223, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 224, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 225, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 226, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 227, true, 90, 1, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 228, true, 90, 0, 1, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 229, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (52, 329, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 330, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 331, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 332, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 333, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 334, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 335, true, 90, 1, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 336, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 337, true, 90, 1, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 338, true, 90, 0, 2, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (52, 339, true, 90, 2, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (53, 175, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 176, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 177, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 178, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 179, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 180, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 181, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 182, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 183, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 184, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 185, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (53, 318, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 319, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 320, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 321, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 322, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 323, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 324, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 325, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 326, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 327, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (53, 328, true, 90, 1, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (55, 362, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 363, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 364, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 365, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 366, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 367, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 368, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 369, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 370, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 371, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 372, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (55, 395, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 396, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 397, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 398, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 399, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 400, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 401, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 402, true, 90, 1, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 403, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 404, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (55, 405, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (56, 186, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 187, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 188, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 189, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 190, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 191, true, 90, 0, 1, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 192, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 193, true, 90, 1, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 194, true, 90, 1, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 195, true, 90, 0, 1, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 196, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (56, 406, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 407, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 408, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 409, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 410, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 411, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 412, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 413, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 414, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 415, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (56, 416, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (57, 87, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 88, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 89, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 90, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 91, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 92, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 93, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 94, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 95, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 96, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 97, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (57, 109, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 110, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 111, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 112, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 113, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 114, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 115, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 116, true, 90, 0, 1, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 117, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 118, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (57, 119, true, 90, 0, 1, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (54, 403, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 404, true, 90, 1, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 405, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 208, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 209, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 210, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 211, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 212, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 213, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 214, true, 90, 0, 1, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 215, true, 90, 2, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 216, true, 90, 1, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 217, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 218, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (54, 395, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 396, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 397, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 398, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 399, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 400, true, 90, 0, 1, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 401, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (54, 402, true, 90, 1, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (60, 120, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 121, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 122, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 123, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 124, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 125, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 126, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 127, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 128, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 129, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 130, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (60, 241, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (60, 242, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (58, 76, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (60, 244, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (60, 245, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (60, 246, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (60, 247, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (60, 248, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (60, 249, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (60, 250, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (60, 251, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (60, 243, true, 71, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (58, 77, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 78, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 79, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 80, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 81, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 82, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 83, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 84, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 85, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 86, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (58, 98, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (58, 99, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (58, 100, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (58, 101, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (58, 102, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (58, 103, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (58, 104, true, 90, 0, 1, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (58, 105, true, 90, 1, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (58, 106, true, 90, 0, 1, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (58, 107, true, 90, 1, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (61, 208, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 209, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (58, 108, true, 90, 1, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (59, 175, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 176, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 177, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 178, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 179, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 180, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 181, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 182, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 183, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 184, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 185, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (59, 197, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 198, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 199, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 200, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 201, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 202, true, 90, 1, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 203, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 204, true, 90, 0, 1, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 205, true, 90, 0, 1, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 206, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (59, 207, true, 90, 2, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (61, 210, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 211, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 212, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 213, true, 90, 1, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 214, true, 90, 0, 1, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 215, true, 90, 2, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 216, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 217, true, 90, 0, 1, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 218, true, 90, 1, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (61, 384, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 385, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 386, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 387, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 388, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 389, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 390, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 391, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 392, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 393, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (61, 394, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (62, 2, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 8, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 45, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 46, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 47, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 48, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 49, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 50, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 51, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 52, true, 90, 0, 1, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 53, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (62, 340, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 341, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 342, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 343, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 344, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 345, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 346, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 347, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 348, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 349, true, 90, 0, 1, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (62, 350, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (63, 285, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 286, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 287, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 288, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 289, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 290, true, 90, 0, 2, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 291, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 292, true, 90, 3, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 293, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 294, true, 90, 0, 1, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 295, true, 90, 3, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (63, 428, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 429, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 430, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 431, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 432, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 433, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 434, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 435, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 436, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 437, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (63, 438, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (64, 54, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 55, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 56, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 57, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 58, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 59, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 60, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 61, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 62, true, 90, 1, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 63, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 64, true, 90, 1, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (64, 329, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 330, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 331, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 332, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 333, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 334, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 335, true, 90, 1, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 336, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 337, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 338, true, 90, 2, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (64, 339, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (66, 131, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 132, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 133, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 134, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 135, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 136, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 137, true, 90, 0, 1, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 138, true, 90, 0, 1, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 139, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 140, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 141, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (66, 318, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 319, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 320, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 321, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 322, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 323, true, 90, 0, 1, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 324, true, 90, 1, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 325, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 326, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 327, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (66, 328, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (67, 274, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 275, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 276, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 277, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 278, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 279, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 280, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 281, true, 90, 1, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 282, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 283, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 284, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (67, 296, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 297, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 298, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 299, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 300, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 301, true, 90, 1, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 302, true, 90, 2, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 303, true, 90, 0, 2, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 304, true, 90, 1, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 305, true, 90, 0, 1, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (67, 306, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (65, 169, true, 90, 0, 1, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 170, true, 90, 1, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 171, true, 90, 1, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 172, true, 90, 1, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 173, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 174, true, 90, 0, 1, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 252, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 253, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 254, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 255, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 256, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 257, true, 90, 1, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 258, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 259, true, 90, 0, 1, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 260, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 261, true, 90, 0, 1, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 262, true, 90, 1, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (65, 164, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 165, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 166, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 167, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (65, 168, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (68, 142, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 143, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 144, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 145, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 146, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 147, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 148, true, 90, 1, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 149, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (71, 65, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 66, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 67, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 68, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 69, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 70, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 71, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 72, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 73, true, 90, 0, 1, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 74, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 75, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (71, 373, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 374, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 375, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 376, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 377, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 378, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 379, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 380, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 381, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 382, true, 90, 1, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (71, 383, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (68, 150, true, 90, 0, 1, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 151, true, 90, 1, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 152, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (68, 307, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 308, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 309, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 310, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 311, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 312, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 313, true, 90, 1, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 314, true, 90, 0, 1, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 315, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 316, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (68, 317, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (69, 219, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 220, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 221, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 222, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 223, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 224, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 225, true, 90, 1, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 226, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 227, true, 90, 1, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 228, true, 90, 0, 1, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 229, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (69, 263, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 264, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 265, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 266, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 267, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 268, true, 90, 0, 1, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 269, true, 90, 1, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 270, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 271, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 272, true, 90, 2, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (69, 273, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (70, 153, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 154, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 155, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 156, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 157, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 158, true, 90, 4, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 159, true, 90, 0, 2, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 160, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 161, true, 90, 0, 4, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 162, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 163, true, 90, 5, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (70, 230, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 231, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 232, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 233, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 234, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 235, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 236, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 237, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 238, true, 90, 0, 1, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 239, true, 90, 1, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (70, 240, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (72, 351, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 352, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 353, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 354, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 355, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 356, true, 90, 0, 1, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 357, true, 90, 1, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 359, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 360, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 361, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (72, 417, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 418, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 419, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 420, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 421, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 422, true, 90, 0, 2, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 423, true, 90, 0, 1, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 424, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 425, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 426, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 427, true, 90, 2, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (72, 358, true, 79, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (73, 120, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 121, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 122, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 123, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 124, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 125, true, 90, 1, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 126, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 127, true, 90, 0, 1, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 128, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 129, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 130, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (73, 208, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 209, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 210, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 211, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 212, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 213, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 214, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 215, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 216, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 217, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (73, 218, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (74, 76, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 77, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 78, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 79, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 80, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 81, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 82, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 83, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 84, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 85, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 86, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (74, 186, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 187, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 188, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 189, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 190, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 191, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 192, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 193, true, 90, 1, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 194, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 195, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (74, 196, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (75, 65, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 66, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 67, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 68, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 69, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 70, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 71, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 72, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 73, true, 90, 0, 1, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 74, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 75, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (75, 131, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 132, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 133, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 134, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 135, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 136, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 137, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 138, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 139, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 140, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (75, 141, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (76, 54, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 55, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 56, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 57, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 58, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 59, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 60, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 61, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 62, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 63, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 64, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (76, 153, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 154, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 155, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 156, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 157, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 158, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 159, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 160, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 161, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 162, true, 90, 1, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (76, 163, true, 90, 0, 1, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (77, 175, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 176, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 177, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 178, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 179, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 180, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 181, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 182, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 183, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 184, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 185, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (77, 296, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 297, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 298, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 299, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 300, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 301, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 302, true, 90, 0, 1, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 303, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 304, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 305, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (77, 306, true, 90, 1, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (78, 263, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 264, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 265, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 266, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 267, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 268, true, 90, 1, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 269, true, 90, 0, 1, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 270, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 271, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 272, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 273, true, 90, 1, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (78, 274, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 275, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 276, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 277, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 278, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 279, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 280, true, 90, 1, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 281, true, 90, 0, 1, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 282, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 283, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (78, 284, true, 90, 1, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (79, 219, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 220, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 221, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 222, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 223, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 224, true, 90, 1, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 225, true, 90, 1, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 226, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 227, true, 90, 1, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 228, true, 90, 0, 1, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 229, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (79, 230, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 231, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 232, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 233, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 234, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 235, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 236, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 237, true, 90, 1, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 238, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 239, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (79, 240, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (81, 318, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 319, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 320, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 321, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 322, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 323, true, 90, 0, 1, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 324, true, 90, 1, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 325, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 326, true, 90, 1, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 327, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 328, true, 90, 0, 1, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (81, 384, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 385, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 386, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 387, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 388, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 389, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 390, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 391, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 392, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 393, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (81, 394, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (80, 307, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 308, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 309, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 310, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 311, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 312, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 313, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 314, true, 90, 1, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 315, true, 90, 0, 1, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 316, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 317, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (80, 329, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 330, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 331, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 332, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 333, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 334, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 335, true, 90, 2, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 336, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 337, true, 90, 1, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 338, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (80, 339, true, 90, 2, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (82, 98, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 99, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 100, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 101, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 102, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 103, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 104, true, 90, 0, 1, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 105, true, 90, 2, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 106, true, 90, 2, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 107, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 108, true, 90, 0, 1, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (82, 351, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (82, 352, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (82, 353, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (82, 354, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (82, 355, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (82, 356, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (82, 357, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (82, 358, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (83, 373, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 374, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 375, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 376, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 377, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 378, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 379, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 380, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 381, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 382, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 383, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (83, 428, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 429, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 430, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 431, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 432, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 433, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 434, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 435, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 436, true, 90, 1, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 437, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (83, 438, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (84, 87, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 88, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 89, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 90, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 91, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 92, true, 90, 1, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 93, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 94, true, 90, 0, 1, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 95, true, 90, 1, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 96, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 97, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (84, 417, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (84, 418, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (84, 419, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (84, 420, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (84, 421, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (82, 359, true, 90, 1, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (84, 423, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (84, 424, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (84, 425, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (84, 426, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (84, 427, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (84, 422, true, 87, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (85, 142, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 143, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 144, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 145, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 146, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 147, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 148, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 149, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 150, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 151, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 152, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (85, 252, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 253, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 254, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 255, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 256, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 257, true, 90, 0, 1, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 258, true, 90, 2, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 259, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 260, true, 90, 1, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 261, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (85, 262, true, 90, 0, 1, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (82, 360, true, 90, 0, 1, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (82, 361, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (86, 197, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 198, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 199, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 200, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 201, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 202, true, 90, 0, 1, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 203, true, 90, 1, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 204, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 205, true, 90, 1, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 206, true, 90, 0, 1, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 207, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (86, 406, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 407, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 408, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 409, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 410, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 411, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 412, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 413, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 414, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 415, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (86, 416, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (87, 164, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 165, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 166, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 167, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 168, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 169, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 170, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 171, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 172, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 173, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 174, true, 90, 1, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (87, 362, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 363, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 364, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 365, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 366, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 367, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 368, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 369, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 370, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 371, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (87, 372, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (88, 109, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 110, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 111, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 112, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 113, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 114, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 115, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 116, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 117, true, 90, 0, 1, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 118, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 119, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (88, 241, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 242, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 243, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 244, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 245, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 246, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 247, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 248, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 249, true, 90, 1, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 250, true, 90, 1, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (88, 251, true, 90, 0, 1, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (89, 285, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 286, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 287, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 288, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 289, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 290, true, 90, 0, 1, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 291, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 292, true, 90, 1, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 293, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 294, true, 90, 1, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 295, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (89, 340, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 341, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 342, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 343, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 344, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 345, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 346, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 347, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 348, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 349, true, 90, 0, 1, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (89, 350, true, 90, 1, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (90, 2, true, 90, 2, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 8, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 45, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 46, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 47, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 48, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 49, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 50, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 51, true, 90, 0, 2, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 52, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 53, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (90, 395, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 396, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 397, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 398, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 399, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 400, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 401, true, 90, 0, 1, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 402, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 403, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 404, true, 90, 1, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (90, 405, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (91, 175, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 176, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 177, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 178, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 179, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 180, true, 90, 1, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 181, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 182, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 183, true, 90, 0, 1, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 184, true, 90, 0, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 185, true, 90, 1, 0, 1, 13);
INSERT INTO public."MatchPlayer" VALUES (91, 417, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 418, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 419, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 420, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 421, true, 90, 0, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 422, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 423, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 424, true, 90, 0, 1, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 425, true, 90, 1, 0, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 426, true, 90, 0, 1, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (91, 427, true, 90, 0, 1, 1, 35);
INSERT INTO public."MatchPlayer" VALUES (92, 351, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 352, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 353, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 354, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 355, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 356, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 357, true, 90, 0, 1, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 358, true, 90, 1, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 359, true, 90, 0, 1, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 360, true, 90, 0, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 361, true, 90, 1, 0, 1, 29);
INSERT INTO public."MatchPlayer" VALUES (92, 428, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 429, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 430, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 431, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 432, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 433, true, 90, 0, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 434, true, 90, 2, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 435, true, 90, 0, 1, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 436, true, 90, 1, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 437, true, 90, 0, 1, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (92, 438, true, 90, 1, 0, 1, 36);
INSERT INTO public."MatchPlayer" VALUES (93, 54, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 55, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 56, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 57, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 58, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (94, 340, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 341, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 342, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 343, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 344, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 345, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 346, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 347, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 348, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 349, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 350, true, 90, 0, 0, 1, 28);
INSERT INTO public."MatchPlayer" VALUES (94, 395, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 396, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 397, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 398, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 399, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 400, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 401, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 402, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 403, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 404, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (94, 405, true, 90, 0, 0, 1, 33);
INSERT INTO public."MatchPlayer" VALUES (93, 59, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 60, true, 90, 1, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 61, true, 90, 1, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 62, true, 90, 0, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 63, true, 90, 1, 0, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 64, true, 90, 0, 1, 1, 2);
INSERT INTO public."MatchPlayer" VALUES (93, 186, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 187, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 188, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 189, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 190, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 191, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 192, true, 90, 1, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 193, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 194, true, 90, 2, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 195, true, 90, 0, 1, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (93, 196, true, 90, 0, 0, 1, 14);
INSERT INTO public."MatchPlayer" VALUES (96, 98, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 99, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 100, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 101, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 102, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 103, true, 90, 0, 1, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 104, true, 90, 0, 1, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 105, true, 90, 1, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 106, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 107, true, 90, 0, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 108, true, 90, 1, 0, 1, 6);
INSERT INTO public."MatchPlayer" VALUES (96, 263, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 264, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 265, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 267, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 268, true, 90, 0, 1, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 269, true, 90, 1, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 270, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 271, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 272, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 273, true, 90, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (96, 266, true, 57, 0, 0, 1, 21);
INSERT INTO public."MatchPlayer" VALUES (95, 76, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 77, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 78, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 79, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 80, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 81, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 82, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 83, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 84, true, 90, 1, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 85, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 86, true, 90, 0, 0, 1, 4);
INSERT INTO public."MatchPlayer" VALUES (95, 285, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (95, 286, true, 90, 0, 0, 1, 23);
INSERT INTO public."MatchPlayer" VALUES (98, 2, true, 90, 0, 1, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 8, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 45, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 46, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 47, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 48, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 49, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 50, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 51, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 52, true, 90, 0, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 53, true, 90, 1, 0, 1, 1);
INSERT INTO public."MatchPlayer" VALUES (98, 219, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 220, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 221, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 222, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 223, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 224, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 225, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 226, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 227, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 228, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (98, 229, true, 90, 0, 0, 1, 17);
INSERT INTO public."MatchPlayer" VALUES (97, 116, true, 90, 0, 1, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 117, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 118, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 119, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 373, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 374, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 375, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 376, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 377, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 378, true, 90, 0, 2, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 379, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 380, true, 90, 3, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (100, 153, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 154, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 155, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 156, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 157, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 158, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 159, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 160, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 161, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 162, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (97, 381, true, 90, 0, 2, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 382, true, 90, 2, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 383, true, 90, 0, 0, 1, 31);
INSERT INTO public."MatchPlayer" VALUES (97, 109, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 110, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 111, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 112, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 113, true, 90, 0, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 114, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (97, 115, true, 90, 1, 0, 1, 7);
INSERT INTO public."MatchPlayer" VALUES (99, 142, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 143, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 144, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 145, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 146, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 147, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 148, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 149, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 150, true, 90, 1, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 151, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 152, true, 90, 0, 0, 1, 10);
INSERT INTO public."MatchPlayer" VALUES (99, 274, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 275, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 276, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 277, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 278, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 279, true, 90, 1, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 280, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 281, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 282, true, 90, 0, 1, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 283, true, 90, 1, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (99, 284, true, 90, 0, 0, 1, 22);
INSERT INTO public."MatchPlayer" VALUES (100, 163, true, 90, 0, 0, 1, 11);
INSERT INTO public."MatchPlayer" VALUES (100, 318, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 319, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 320, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 321, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 322, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 323, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 324, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 325, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 326, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 327, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (100, 328, true, 90, 0, 0, 1, 26);
INSERT INTO public."MatchPlayer" VALUES (101, 362, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 363, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 364, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 365, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 366, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 367, true, 90, 1, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 368, true, 90, 0, 1, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 369, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 370, true, 90, 2, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 371, true, 90, 0, 0, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 372, true, 90, 0, 1, 1, 30);
INSERT INTO public."MatchPlayer" VALUES (101, 384, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 385, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 386, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 387, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 388, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 389, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 390, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 391, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 392, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 393, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (101, 394, true, 90, 0, 0, 1, 32);
INSERT INTO public."MatchPlayer" VALUES (103, 131, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 132, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 133, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 134, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 135, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 136, true, 90, 0, 1, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 137, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 138, true, 90, 1, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 139, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 140, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 141, true, 90, 0, 0, 1, 9);
INSERT INTO public."MatchPlayer" VALUES (103, 197, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 198, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 199, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 200, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 201, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 202, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 203, true, 90, 1, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 204, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 205, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 206, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (103, 207, true, 90, 0, 0, 1, 15);
INSERT INTO public."MatchPlayer" VALUES (102, 65, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 66, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 67, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 68, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 69, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 70, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 71, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 72, true, 90, 0, 1, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 73, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 74, true, 90, 1, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 75, true, 90, 0, 0, 1, 3);
INSERT INTO public."MatchPlayer" VALUES (102, 329, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 330, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 331, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 332, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 333, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 334, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 335, true, 90, 0, 1, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 336, true, 90, 1, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 337, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 338, true, 90, 1, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (102, 339, true, 90, 0, 0, 1, 27);
INSERT INTO public."MatchPlayer" VALUES (105, 252, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 253, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 254, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 255, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 256, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 257, true, 90, 1, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 258, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 259, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 260, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 261, true, 90, 0, 1, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 262, true, 90, 0, 0, 1, 20);
INSERT INTO public."MatchPlayer" VALUES (105, 296, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 297, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 298, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 299, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 300, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 301, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 302, true, 90, 1, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 303, true, 90, 0, 1, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 304, true, 90, 0, 1, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 305, true, 90, 1, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (105, 306, true, 90, 0, 0, 1, 24);
INSERT INTO public."MatchPlayer" VALUES (106, 87, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 88, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 89, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 90, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 91, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 92, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 93, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 94, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 95, true, 90, 0, 1, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 96, true, 90, 1, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 97, true, 90, 0, 0, 1, 5);
INSERT INTO public."MatchPlayer" VALUES (106, 307, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 308, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 309, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 310, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 311, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 312, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 313, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 314, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 315, true, 90, 1, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 316, true, 90, 0, 0, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (106, 317, true, 90, 0, 1, 1, 25);
INSERT INTO public."MatchPlayer" VALUES (104, 210, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (104, 211, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (104, 212, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (104, 213, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (104, 214, true, 90, 1, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (104, 215, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (107, 120, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 121, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 122, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 123, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 124, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 125, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 126, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 127, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 128, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 129, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 130, true, 90, 0, 0, 1, 8);
INSERT INTO public."MatchPlayer" VALUES (107, 230, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (107, 231, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (107, 232, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (107, 233, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (107, 234, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (104, 216, true, 90, 1, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (104, 217, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (104, 218, true, 90, 0, 1, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (104, 164, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 165, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 166, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 167, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 168, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 169, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 170, true, 90, 0, 1, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 171, true, 90, 1, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 172, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 173, true, 90, 1, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 174, true, 90, 0, 0, 1, 12);
INSERT INTO public."MatchPlayer" VALUES (104, 208, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (104, 209, true, 90, 0, 0, 1, 16);
INSERT INTO public."MatchPlayer" VALUES (107, 235, true, 90, 1, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (107, 236, true, 90, 1, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (107, 237, true, 90, 0, 1, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (107, 238, true, 90, 2, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (107, 239, true, 90, 0, 0, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (107, 240, true, 90, 0, 1, 1, 18);
INSERT INTO public."MatchPlayer" VALUES (108, 241, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 242, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 243, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 245, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 246, true, 90, 0, 1, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 247, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 248, true, 90, 1, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 249, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 250, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 251, true, 90, 0, 0, 1, 19);
INSERT INTO public."MatchPlayer" VALUES (108, 406, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 407, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 408, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 409, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 410, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 411, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 412, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 413, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 414, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 415, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 416, true, 90, 0, 0, 1, 34);
INSERT INTO public."MatchPlayer" VALUES (108, 244, true, 65, 0, 0, 1, 19);

INSERT INTO public."MatchReferee" VALUES (1, 439, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (2, 440, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (3, 441, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (4, 442, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (5, 443, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (6, 444, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (7, 445, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (8, 446, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (9, 447, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (10, 448, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (11, 449, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (12, 450, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (13, 451, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (14, 452, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (15, 453, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (16, 454, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (17, 455, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (18, 456, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (19, 439, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (20, 440, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (21, 441, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (22, 442, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (23, 443, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (24, 444, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (25, 445, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (26, 446, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (27, 447, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (28, 448, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (29, 449, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (30, 450, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (31, 451, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (32, 452, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (33, 453, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (34, 454, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (35, 455, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (36, 456, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (37, 439, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (38, 440, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (39, 441, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (40, 442, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (41, 443, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (42, 444, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (43, 445, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (44, 446, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (45, 447, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (46, 448, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (47, 449, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (48, 450, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (49, 451, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (50, 452, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (51, 453, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (52, 454, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (53, 455, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (54, 456, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (55, 439, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (56, 440, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (57, 441, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (58, 442, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (59, 443, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (60, 444, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (61, 445, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (62, 446, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (63, 447, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (64, 448, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (65, 449, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (66, 450, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (67, 451, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (68, 452, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (69, 453, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (70, 454, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (71, 455, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (72, 456, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (73, 439, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (74, 440, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (75, 441, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (76, 442, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (77, 443, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (78, 444, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (79, 445, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (80, 446, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (81, 447, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (82, 448, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (83, 449, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (84, 450, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (85, 451, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (86, 452, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (87, 453, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (88, 454, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (89, 455, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (90, 456, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (91, 439, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (92, 440, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (93, 441, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (94, 442, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (95, 443, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (96, 444, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (97, 445, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (98, 446, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (99, 447, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (100, 448, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (101, 449, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (102, 450, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (103, 451, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (104, 452, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (105, 453, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (106, 454, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (107, 455, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (108, 456, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (127, 453, 'Main Referee');
INSERT INTO public."MatchReferee" VALUES (127, 444, 'Assistant Referee 1');
INSERT INTO public."MatchReferee" VALUES (127, 446, 'Assistant Referee 2');
INSERT INTO public."MatchReferee" VALUES (127, 451, 'Main Referee');

INSERT INTO public."Person" VALUES (3, 'Samuel Tayework', 'Tessera', NULL, 'Coach', 56);
INSERT INTO public."Person" VALUES (2, 'Bruno', 'Fernandes', NULL, 'Player', 41);
INSERT INTO public."Person" VALUES (9, 'Mauricio', 'Pochetino', NULL, 'Coach', 61);
INSERT INTO public."Person" VALUES (10, 'Marko', 'Nikolić', '1979-07-20', 'Coach', 47);
INSERT INTO public."Person" VALUES (11, 'Mikel', 'Arteta', '1982-03-26', 'Coach', 50);
INSERT INTO public."Person" VALUES (12, 'Unai', 'Emery', '1971-11-03', 'Coach', 50);
INSERT INTO public."Person" VALUES (13, 'Diego', 'Simeone', '1970-04-28', 'Coach', 61);
INSERT INTO public."Person" VALUES (14, 'Hansi', 'Flick', '1965-02-24', 'Coach', 20);
INSERT INTO public."Person" VALUES (15, 'Vincent', 'Kompany', '1986-04-10', 'Coach', 7);
INSERT INTO public."Person" VALUES (16, 'Kjetil', 'Knutsen', '1968-10-02', 'Coach', 39);
INSERT INTO public."Person" VALUES (17, 'Niko', 'Kovač', '1971-10-15', 'Coach', 10);
INSERT INTO public."Person" VALUES (18, 'Ivan', 'Leko', '1978-02-07', 'Coach', 10);
INSERT INTO public."Person" VALUES (19, 'Cesc', 'Fàbregas', '1987-05-04', 'Coach', 50);
INSERT INTO public."Person" VALUES (20, 'Emre', 'Belözoğlu', '1980-09-07', 'Coach', 53);
INSERT INTO public."Person" VALUES (21, 'Giovanni', 'van Bronckhorst', '1975-02-05', 'Coach', 36);
INSERT INTO public."Person" VALUES (22, 'Okan', 'Buruk', '1973-10-19', 'Coach', 53);
INSERT INTO public."Person" VALUES (23, 'Cristian', 'Chivu', '1980-10-26', 'Coach', 43);
INSERT INTO public."Person" VALUES (24, 'Dietmar', 'Kühbauer', '1971-04-04', 'Coach', 4);
INSERT INTO public."Person" VALUES (25, 'Martín', 'Demichelis', '1980-12-20', 'Coach', 61);
INSERT INTO public."Person" VALUES (26, 'Didier', 'Digard', '1986-07-12', 'Coach', 18);
INSERT INTO public."Person" VALUES (27, 'Davide', 'Ancelotti', '1989-07-22', 'Coach', 26);
INSERT INTO public."Person" VALUES (28, 'Andoni', 'Iraola', '1982-06-22', 'Coach', 50);
INSERT INTO public."Person" VALUES (29, 'Enzo', 'Maresca', '1980-02-10', 'Coach', 26);
INSERT INTO public."Person" VALUES (30, 'Massimiliano', 'Allegri', '1967-08-11', 'Coach', 26);
INSERT INTO public."Person" VALUES (31, 'Luis', 'Enrique', '1970-05-08', 'Coach', 50);
INSERT INTO public."Person" VALUES (32, 'Francesco', 'Farioli', '1989-04-10', 'Coach', 26);
INSERT INTO public."Person" VALUES (33, 'Peter', 'Bosz', '1963-11-21', 'Coach', 36);
INSERT INTO public."Person" VALUES (34, 'Manuel', 'Pellegrini', '1953-09-16', 'Coach', 82);
INSERT INTO public."Person" VALUES (35, 'José', 'Mourinho', '1963-01-26', 'Coach', 41);
INSERT INTO public."Person" VALUES (36, 'Gian Piero', 'Gasperini', '1958-01-26', 'Coach', 26);
INSERT INTO public."Person" VALUES (37, 'Valdas', 'Dambrauskas', '1977-01-07', 'Coach', 31);
INSERT INTO public."Person" VALUES (38, 'Arda', 'Turan', '1987-01-30', 'Coach', 53);
INSERT INTO public."Person" VALUES (39, 'Jindřich', 'Trpišovský', '1976-02-27', 'Coach', 12);
INSERT INTO public."Person" VALUES (40, 'Yaya', 'Touré', '1983-05-13', 'Coach', 89);
INSERT INTO public."Person" VALUES (41, 'Paulo', 'Fonseca', '1973-03-05', 'Coach', 41);
INSERT INTO public."Person" VALUES (42, 'Sebastian', 'Hoeneß', '1982-05-12', 'Coach', 20);
INSERT INTO public."Person" VALUES (43, 'Bjarte Lunde', 'Aarsheim', '1975-01-14', 'Coach', 39);
INSERT INTO public."Person" VALUES (44, 'Iñigo', 'Pérez', '1988-01-18', 'Coach', 50);
INSERT INTO public."Person" VALUES (45, 'Andre', 'Onana', '1996-04-02', 'Player', 78);
INSERT INTO public."Person" VALUES (46, 'Diogo', 'Dalot', '1999-03-18', 'Player', 41);
INSERT INTO public."Person" VALUES (47, 'Matthijs', 'de Ligt', '1999-08-12', 'Player', 36);
INSERT INTO public."Person" VALUES (48, 'Lisandro', 'Martinez', '1998-01-18', 'Player', 61);
INSERT INTO public."Person" VALUES (49, 'Noussair', 'Mazraoui', '1997-11-14', 'Player', 141);
INSERT INTO public."Person" VALUES (50, 'Kobbie', 'Mainoo', '2005-04-19', 'Player', 14);
INSERT INTO public."Person" VALUES (51, 'Manuel', 'Ugarte', '2001-04-11', 'Player', 193);
INSERT INTO public."Person" VALUES (52, 'Amad', 'Diallo', '2002-07-11', 'Player', 89);
INSERT INTO public."Person" VALUES (53, 'Benjamin', 'Sesko', '2003-05-31', 'Player', 49);
INSERT INTO public."Person" VALUES (54, 'Thomas', 'Strakosha', '1995-03-19', 'Player', 1);
INSERT INTO public."Person" VALUES (55, 'Lazaros', 'Rota', '1997-08-23', 'Player', 22);
INSERT INTO public."Person" VALUES (56, 'Domagoj', 'Vida', '1989-04-29', 'Player', 10);
INSERT INTO public."Person" VALUES (57, 'Harold', 'Moukoudi', '1997-11-27', 'Player', 78);
INSERT INTO public."Person" VALUES (58, 'Stavros', 'Pilos', '2000-12-10', 'Player', 22);
INSERT INTO public."Person" VALUES (59, 'Orbelin', 'Pineda', '1996-03-24', 'Player', 137);
INSERT INTO public."Person" VALUES (60, 'Damian', 'Szymanski', '1995-06-16', 'Player', 40);
INSERT INTO public."Person" VALUES (61, 'Petros', 'Mantalos', '1991-08-31', 'Player', 22);
INSERT INTO public."Person" VALUES (62, 'Niclas', 'Eliasson', '1995-12-07', 'Player', 51);
INSERT INTO public."Person" VALUES (63, 'Frantzdy', 'Pierrot', '1995-03-29', 'Player', 109);
INSERT INTO public."Person" VALUES (64, 'Aboubakary', 'Koita', '1998-09-20', 'Player', 135);
INSERT INTO public."Person" VALUES (65, 'David', 'Raya', '1995-09-15', 'Player', 50);
INSERT INTO public."Person" VALUES (66, 'Jurrien', 'Timber', '2001-06-17', 'Player', 36);
INSERT INTO public."Person" VALUES (67, 'William', 'Saliba', '2001-03-24', 'Player', 18);
INSERT INTO public."Person" VALUES (68, 'Gabriel', 'Magalhaes', '1997-12-19', 'Player', 72);
INSERT INTO public."Person" VALUES (69, 'Riccardo', 'Calafiori', '2002-05-19', 'Player', 26);
INSERT INTO public."Person" VALUES (70, 'Declan', 'Rice', '1999-01-14', 'Player', 14);
INSERT INTO public."Person" VALUES (71, 'Martin', 'Zubimendi', '1999-02-02', 'Player', 50);
INSERT INTO public."Person" VALUES (72, 'Martin', 'Odegaard', '1998-12-17', 'Player', 39);
INSERT INTO public."Person" VALUES (73, 'Bukayo', 'Saka', '2001-09-05', 'Player', 14);
INSERT INTO public."Person" VALUES (74, 'Viktor', 'Gyokeres', '1998-06-04', 'Player', 51);
INSERT INTO public."Person" VALUES (75, 'Gabriel', 'Martinelli', '2001-06-18', 'Player', 72);
INSERT INTO public."Person" VALUES (76, 'Emiliano', 'Martinez', '1992-09-02', 'Player', 61);
INSERT INTO public."Person" VALUES (77, 'Matty', 'Cash', '1997-08-07', 'Player', 40);
INSERT INTO public."Person" VALUES (78, 'Ezri', 'Konsa', '1997-10-23', 'Player', 14);
INSERT INTO public."Person" VALUES (79, 'Pau', 'Torres', '1997-01-16', 'Player', 50);
INSERT INTO public."Person" VALUES (80, 'Ian', 'Maatsen', '2002-03-10', 'Player', 36);
INSERT INTO public."Person" VALUES (81, 'Amadou', 'Onana', '2001-08-16', 'Player', 7);
INSERT INTO public."Person" VALUES (82, 'Youri', 'Tielemans', '1997-05-07', 'Player', 7);
INSERT INTO public."Person" VALUES (83, 'John', 'McGinn', '1994-10-18', 'Player', 46);
INSERT INTO public."Person" VALUES (84, 'Morgan', 'Rogers', '2002-07-26', 'Player', 14);
INSERT INTO public."Person" VALUES (85, 'Ollie', 'Watkins', '1995-12-30', 'Player', 14);
INSERT INTO public."Person" VALUES (86, 'Leon', 'Bailey', '1997-08-09', 'Player', 115);
INSERT INTO public."Person" VALUES (87, 'Jan', 'Oblak', '1993-01-07', 'Player', 49);
INSERT INTO public."Person" VALUES (88, 'Marcos', 'Llorente', '1995-01-30', 'Player', 50);
INSERT INTO public."Person" VALUES (89, 'Robin', 'Le Normand', '1996-11-11', 'Player', 50);
INSERT INTO public."Person" VALUES (90, 'Jose Maria', 'Gimenez', '1995-01-20', 'Player', 193);
INSERT INTO public."Person" VALUES (91, 'Matteo', 'Ruggeri', '2002-07-11', 'Player', 26);
INSERT INTO public."Person" VALUES (92, 'Pablo', 'Barrios', '2003-06-15', 'Player', 50);
INSERT INTO public."Person" VALUES (93, 'Johnny', 'Cardoso', '2001-09-20', 'Player', 192);
INSERT INTO public."Person" VALUES (94, 'Alex', 'Baena', '2001-07-20', 'Player', 50);
INSERT INTO public."Person" VALUES (95, 'Giuliano', 'Simeone', '2002-12-18', 'Player', 61);
INSERT INTO public."Person" VALUES (96, 'Julian', 'Alvarez', '2000-01-31', 'Player', 61);
INSERT INTO public."Person" VALUES (97, 'Antoine', 'Griezmann', '1991-03-21', 'Player', 18);
INSERT INTO public."Person" VALUES (98, 'Joan', 'Garcia', '2001-05-04', 'Player', 50);
INSERT INTO public."Person" VALUES (99, 'Jules', 'Kounde', '1998-11-12', 'Player', 18);
INSERT INTO public."Person" VALUES (100, 'Pau', 'Cubarsi', '2007-01-22', 'Player', 50);
INSERT INTO public."Person" VALUES (101, 'Ronald', 'Araujo', '1999-03-07', 'Player', 193);
INSERT INTO public."Person" VALUES (102, 'Alejandro', 'Balde', '2003-10-18', 'Player', 50);
INSERT INTO public."Person" VALUES (103, 'Pedri', 'Gonzalez', '2002-11-25', 'Player', 50);
INSERT INTO public."Person" VALUES (104, 'Frenkie', 'de Jong', '1997-05-12', 'Player', 36);
INSERT INTO public."Person" VALUES (105, 'Dani', 'Olmo', '1998-05-07', 'Player', 50);
INSERT INTO public."Person" VALUES (106, 'Lamine', 'Yamal', '2007-07-13', 'Player', 50);
INSERT INTO public."Person" VALUES (107, 'Robert', 'Lewandowski', '1988-08-21', 'Player', 40);
INSERT INTO public."Person" VALUES (108, 'Raphinha', 'Dias', '1996-12-14', 'Player', 72);
INSERT INTO public."Person" VALUES (109, 'Jonas', 'Urbig', '2003-08-08', 'Player', 20);
INSERT INTO public."Person" VALUES (110, 'Konrad', 'Laimer', '1997-05-27', 'Player', 4);
INSERT INTO public."Person" VALUES (111, 'Dayot', 'Upamecano', '1998-10-27', 'Player', 18);
INSERT INTO public."Person" VALUES (112, 'Jonathan', 'Tah', '1996-02-11', 'Player', 20);
INSERT INTO public."Person" VALUES (113, 'Alphonso', 'Davies', '2000-11-02', 'Player', 79);
INSERT INTO public."Person" VALUES (114, 'Joshua', 'Kimmich', '1995-02-08', 'Player', 20);
INSERT INTO public."Person" VALUES (115, 'Aleksandar', 'Pavlovic', '2004-05-03', 'Player', 20);
INSERT INTO public."Person" VALUES (116, 'Jamal', 'Musiala', '2003-02-26', 'Player', 20);
INSERT INTO public."Person" VALUES (117, 'Michael', 'Olise', '2001-12-12', 'Player', 18);
INSERT INTO public."Person" VALUES (118, 'Harry', 'Kane', '1993-07-28', 'Player', 14);
INSERT INTO public."Person" VALUES (119, 'Luis', 'Diaz', '1997-01-13', 'Player', 84);
INSERT INTO public."Person" VALUES (120, 'Nikita', 'Haikin', '1995-07-11', 'Player', 44);
INSERT INTO public."Person" VALUES (121, 'Fredrik', 'Sjovold', '2003-08-17', 'Player', 39);
INSERT INTO public."Person" VALUES (122, 'Jostein', 'Gundersen', '1996-04-02', 'Player', 39);
INSERT INTO public."Person" VALUES (123, 'Odin', 'Bjortuft', '1998-12-19', 'Player', 39);
INSERT INTO public."Person" VALUES (124, 'Fredrik', 'Bjorkan', '1998-08-21', 'Player', 39);
INSERT INTO public."Person" VALUES (125, 'Patrick', 'Berg', '1997-11-24', 'Player', 39);
INSERT INTO public."Person" VALUES (126, 'Hakon', 'Evjen', '2000-02-14', 'Player', 39);
INSERT INTO public."Person" VALUES (127, 'Ulrik', 'Saltnes', '1992-11-10', 'Player', 39);
INSERT INTO public."Person" VALUES (128, 'Ole Didrik', 'Blomberg', '2000-06-12', 'Player', 39);
INSERT INTO public."Person" VALUES (129, 'Kasper', 'Hogh', '2000-12-06', 'Player', 13);
INSERT INTO public."Person" VALUES (130, 'Jens Petter', 'Hauge', '1999-10-12', 'Player', 39);
INSERT INTO public."Person" VALUES (131, 'Gregor', 'Kobel', '1997-12-06', 'Player', 52);
INSERT INTO public."Person" VALUES (132, 'Julian', 'Ryerson', '1997-11-17', 'Player', 39);
INSERT INTO public."Person" VALUES (133, 'Waldemar', 'Anton', '1996-07-20', 'Player', 20);
INSERT INTO public."Person" VALUES (134, 'Nico', 'Schlotterbeck', '1999-12-01', 'Player', 20);
INSERT INTO public."Person" VALUES (135, 'Daniel', 'Svensson', '2002-02-12', 'Player', 51);
INSERT INTO public."Person" VALUES (136, 'Felix', 'Nmecha', '2000-10-10', 'Player', 20);
INSERT INTO public."Person" VALUES (137, 'Jobe', 'Bellingham', '2005-09-23', 'Player', 14);
INSERT INTO public."Person" VALUES (138, 'Julian', 'Brandt', '1996-05-02', 'Player', 20);
INSERT INTO public."Person" VALUES (139, 'Karim', 'Adeyemi', '2002-01-18', 'Player', 20);
INSERT INTO public."Person" VALUES (140, 'Serhou', 'Guirassy', '1996-03-12', 'Player', 106);
INSERT INTO public."Person" VALUES (141, 'Maximilian', 'Beier', '2002-10-17', 'Player', 20);
INSERT INTO public."Person" VALUES (142, 'Simon', 'Mignolet', '1988-03-06', 'Player', 7);
INSERT INTO public."Person" VALUES (143, 'Joaquin', 'Seys', '2005-03-28', 'Player', 7);
INSERT INTO public."Person" VALUES (144, 'Joel', 'Ordonez', '2004-04-21', 'Player', 94);
INSERT INTO public."Person" VALUES (145, 'Brandon', 'Mechele', '1993-01-28', 'Player', 7);
INSERT INTO public."Person" VALUES (146, 'Bjorn', 'Meijer', '2003-03-18', 'Player', 36);
INSERT INTO public."Person" VALUES (147, 'Raphael', 'Onyedika', '2001-04-19', 'Player', 150);
INSERT INTO public."Person" VALUES (148, 'Hans', 'Vanaken', '1992-08-24', 'Player', 7);
INSERT INTO public."Person" VALUES (149, 'Hugo', 'Vetlesen', '2000-02-29', 'Player', 39);
INSERT INTO public."Person" VALUES (150, 'Carlos', 'Forbs', '2004-03-19', 'Player', 41);
INSERT INTO public."Person" VALUES (151, 'Romeo', 'Vermant', '2004-01-24', 'Player', 7);
INSERT INTO public."Person" VALUES (152, 'Christos', 'Tzolis', '2002-01-30', 'Player', 22);
INSERT INTO public."Person" VALUES (153, 'Jean', 'Butez', '1995-06-08', 'Player', 18);
INSERT INTO public."Person" VALUES (154, 'Ignace', 'Van der Brempt', '2002-04-01', 'Player', 7);
INSERT INTO public."Person" VALUES (155, 'Marc-Oliver', 'Kempf', '1995-01-28', 'Player', 20);
INSERT INTO public."Person" VALUES (156, 'Jacobo', 'Ramon', '2005-01-06', 'Player', 50);
INSERT INTO public."Person" VALUES (157, 'Alex', 'Valle', '2004-04-25', 'Player', 50);
INSERT INTO public."Person" VALUES (158, 'Maximo', 'Perrone', '2003-01-07', 'Player', 61);
INSERT INTO public."Person" VALUES (159, 'Lucas', 'Da Cunha', '2001-06-09', 'Player', 18);
INSERT INTO public."Person" VALUES (160, 'Nico', 'Paz', '2004-09-08', 'Player', 61);
INSERT INTO public."Person" VALUES (161, 'Assane', 'Diao', '2005-09-07', 'Player', 168);
INSERT INTO public."Person" VALUES (162, 'Anastasios', 'Douvikas', '1999-08-02', 'Player', 22);
INSERT INTO public."Person" VALUES (163, 'Jesus', 'Rodriguez', '2005-11-21', 'Player', 50);
INSERT INTO public."Person" VALUES (164, 'Dominik', 'Livakovic', '1995-01-09', 'Player', 10);
INSERT INTO public."Person" VALUES (165, 'Mert', 'Muldur', '1999-04-03', 'Player', 53);
INSERT INTO public."Person" VALUES (166, 'Milan', 'Skriniar', '1995-02-11', 'Player', 48);
INSERT INTO public."Person" VALUES (167, 'Jayden', 'Oosterwolde', '2001-04-26', 'Player', 36);
INSERT INTO public."Person" VALUES (168, 'Archie', 'Brown', '2002-05-28', 'Player', 14);
INSERT INTO public."Person" VALUES (169, 'Fred', 'Rodrigues', '1993-03-05', 'Player', 72);
INSERT INTO public."Person" VALUES (170, 'Ismail', 'Yuksek', '1999-01-26', 'Player', 53);
INSERT INTO public."Person" VALUES (171, 'Sebastian', 'Szymanski', '1999-05-10', 'Player', 40);
INSERT INTO public."Person" VALUES (172, 'Irfan Can', 'Kahveci', '1995-07-15', 'Player', 53);
INSERT INTO public."Person" VALUES (173, 'Youssef', 'En-Nesyri', '1997-06-01', 'Player', 141);
INSERT INTO public."Person" VALUES (174, 'Kerem', 'Akturkoglu', '1998-10-21', 'Player', 53);
INSERT INTO public."Person" VALUES (175, 'Timon', 'Wellenreuther', '1995-12-03', 'Player', 20);
INSERT INTO public."Person" VALUES (176, 'Givairo', 'Read', '2006-06-02', 'Player', 36);
INSERT INTO public."Person" VALUES (177, 'Anel', 'Ahmedhodzic', '1999-03-26', 'Player', 8);
INSERT INTO public."Person" VALUES (178, 'Tsuyoshi', 'Watanabe', '1997-02-05', 'Player', 116);
INSERT INTO public."Person" VALUES (179, 'Gijs', 'Smal', '1997-08-31', 'Player', 36);
INSERT INTO public."Person" VALUES (180, 'Quinten', 'Timber', '2001-06-17', 'Player', 36);
INSERT INTO public."Person" VALUES (181, 'In-beom', 'Hwang', '1996-09-20', 'Player', 121);
INSERT INTO public."Person" VALUES (182, 'Sem', 'Steijn', '2001-11-12', 'Player', 36);
INSERT INTO public."Person" VALUES (183, 'Anis', 'Hadj Moussa', '2002-02-11', 'Player', 58);
INSERT INTO public."Person" VALUES (184, 'Ayase', 'Ueda', '1998-08-28', 'Player', 116);
INSERT INTO public."Person" VALUES (185, 'Leo', 'Sauer', '2005-12-16', 'Player', 48);
INSERT INTO public."Person" VALUES (186, 'Ugurcan', 'Cakir', '1996-04-05', 'Player', 53);
INSERT INTO public."Person" VALUES (187, 'Roland', 'Sallai', '1997-05-22', 'Player', 23);
INSERT INTO public."Person" VALUES (188, 'Davinson', 'Sanchez', '1996-06-12', 'Player', 84);
INSERT INTO public."Person" VALUES (189, 'Abdulkerim', 'Bardakci', '1994-09-07', 'Player', 53);
INSERT INTO public."Person" VALUES (190, 'Eren', 'Elmali', '2000-07-07', 'Player', 53);
INSERT INTO public."Person" VALUES (191, 'Lucas', 'Torreira', '1996-02-11', 'Player', 193);
INSERT INTO public."Person" VALUES (192, 'Gabriel', 'Sara', '1999-06-26', 'Player', 72);
INSERT INTO public."Person" VALUES (193, 'Ilkay', 'Gundogan', '1990-10-24', 'Player', 20);
INSERT INTO public."Person" VALUES (194, 'Leroy', 'Sane', '1996-01-11', 'Player', 20);
INSERT INTO public."Person" VALUES (195, 'Victor', 'Osimhen', '1998-12-29', 'Player', 150);
INSERT INTO public."Person" VALUES (196, 'Baris Alper', 'Yilmaz', '2000-05-23', 'Player', 53);
INSERT INTO public."Person" VALUES (197, 'Yann', 'Sommer', '1988-12-17', 'Player', 52);
INSERT INTO public."Person" VALUES (198, 'Denzel', 'Dumfries', '1996-04-18', 'Player', 36);
INSERT INTO public."Person" VALUES (199, 'Manuel', 'Akanji', '1995-07-19', 'Player', 52);
INSERT INTO public."Person" VALUES (200, 'Alessandro', 'Bastoni', '1999-04-13', 'Player', 26);
INSERT INTO public."Person" VALUES (201, 'Federico', 'Dimarco', '1997-11-10', 'Player', 26);
INSERT INTO public."Person" VALUES (202, 'Nicolo', 'Barella', '1997-02-07', 'Player', 26);
INSERT INTO public."Person" VALUES (203, 'Hakan', 'Calhanoglu', '1994-02-08', 'Player', 53);
INSERT INTO public."Person" VALUES (204, 'Petar', 'Sucic', '2003-10-25', 'Player', 10);
INSERT INTO public."Person" VALUES (205, 'Marcus', 'Thuram', '1997-08-06', 'Player', 18);
INSERT INTO public."Person" VALUES (206, 'Lautaro', 'Martinez', '1997-08-22', 'Player', 61);
INSERT INTO public."Person" VALUES (207, 'Ange-Yoan', 'Bonny', '2003-10-25', 'Player', 18);
INSERT INTO public."Person" VALUES (208, 'Tobias', 'Lawal', '2000-06-07', 'Player', 4);
INSERT INTO public."Person" VALUES (209, 'Filip', 'Stojkovic', '1993-01-22', 'Player', 35);
INSERT INTO public."Person" VALUES (210, 'Philipp', 'Ziereis', '1993-03-14', 'Player', 20);
INSERT INTO public."Person" VALUES (211, 'Andres', 'Andrade', '1998-10-16', 'Player', 155);
INSERT INTO public."Person" VALUES (212, 'George', 'Bello', '2002-01-22', 'Player', 192);
INSERT INTO public."Person" VALUES (213, 'Sascha', 'Horvath', '1996-08-22', 'Player', 4);
INSERT INTO public."Person" VALUES (214, 'Valon', 'Berisha', '1993-02-07', 'Player', 28);
INSERT INTO public."Person" VALUES (215, 'Robert', 'Zulj', '1992-02-05', 'Player', 4);
INSERT INTO public."Person" VALUES (216, 'Moses', 'Usor', '2002-02-05', 'Player', 150);
INSERT INTO public."Person" VALUES (217, 'Maximilian', 'Entrup', '1997-07-25', 'Player', 4);
INSERT INTO public."Person" VALUES (218, 'Samuel', 'Adeniran', '1998-09-30', 'Player', 192);
INSERT INTO public."Person" VALUES (219, 'Maarten', 'Vandevoordt', '2002-02-26', 'Player', 7);
INSERT INTO public."Person" VALUES (220, 'Ridle', 'Baku', '1998-04-08', 'Player', 20);
INSERT INTO public."Person" VALUES (221, 'Willi', 'Orban', '1992-11-03', 'Player', 23);
INSERT INTO public."Person" VALUES (222, 'Castello', 'Lukeba', '2002-12-17', 'Player', 18);
INSERT INTO public."Person" VALUES (223, 'David', 'Raum', '1998-04-22', 'Player', 20);
INSERT INTO public."Person" VALUES (224, 'Nicolas', 'Seiwald', '2001-05-04', 'Player', 4);
INSERT INTO public."Person" VALUES (225, 'Xaver', 'Schlager', '1997-09-28', 'Player', 4);
INSERT INTO public."Person" VALUES (226, 'Christoph', 'Baumgartner', '1999-08-01', 'Player', 4);
INSERT INTO public."Person" VALUES (227, 'Johan', 'Bakayoko', '2003-04-20', 'Player', 7);
INSERT INTO public."Person" VALUES (228, 'Romulo', 'Cardoso', '2002-02-08', 'Player', 72);
INSERT INTO public."Person" VALUES (229, 'Antonio', 'Nusa', '2005-04-17', 'Player', 39);
INSERT INTO public."Person" VALUES (230, 'Robin', 'Risser', '2004-12-02', 'Player', 18);
INSERT INTO public."Person" VALUES (231, 'Ruben', 'Aguilar', '1993-04-26', 'Player', 18);
INSERT INTO public."Person" VALUES (232, 'Jonathan', 'Gradit', '1992-11-24', 'Player', 18);
INSERT INTO public."Person" VALUES (233, 'Samson', 'Baidoo', '2004-03-31', 'Player', 4);
INSERT INTO public."Person" VALUES (234, 'Matthieu', 'Udol', '1996-03-20', 'Player', 18);
INSERT INTO public."Person" VALUES (235, 'Adrien', 'Thomasson', '1993-12-10', 'Player', 18);
INSERT INTO public."Person" VALUES (236, 'Mamadou', 'Sangare', '2002-06-26', 'Player', 133);
INSERT INTO public."Person" VALUES (237, 'Florian', 'Thauvin', '1993-01-26', 'Player', 18);
INSERT INTO public."Person" VALUES (238, 'Wesley', 'Said', '1995-04-19', 'Player', 18);
INSERT INTO public."Person" VALUES (239, 'Odsonne', 'Edouard', '1998-01-16', 'Player', 18);
INSERT INTO public."Person" VALUES (240, 'Morgan', 'Guilavogui', '1998-03-10', 'Player', 106);
INSERT INTO public."Person" VALUES (241, 'Berke', 'Ozer', '2000-05-25', 'Player', 53);
INSERT INTO public."Person" VALUES (242, 'Thomas', 'Meunier', '1991-09-12', 'Player', 7);
INSERT INTO public."Person" VALUES (243, 'Alexsandro', 'Ribeiro', '1999-08-09', 'Player', 72);
INSERT INTO public."Person" VALUES (244, 'Nathan', 'Ngoy', '2003-06-10', 'Player', 7);
INSERT INTO public."Person" VALUES (245, 'Romain', 'Perraud', '1997-09-22', 'Player', 18);
INSERT INTO public."Person" VALUES (246, 'Benjamin', 'Andre', '1990-08-03', 'Player', 18);
INSERT INTO public."Person" VALUES (247, 'Ayyoub', 'Bouaddi', '2007-10-02', 'Player', 18);
INSERT INTO public."Person" VALUES (248, 'Hakon Arnar', 'Haraldsson', '2003-04-10', 'Player', 24);
INSERT INTO public."Person" VALUES (249, 'Felix', 'Correia', '2001-01-22', 'Player', 41);
INSERT INTO public."Person" VALUES (250, 'Olivier', 'Giroud', '1986-09-30', 'Player', 18);
INSERT INTO public."Person" VALUES (251, 'Matias', 'Fernandez-Pardo', '2005-02-03', 'Player', 7);
INSERT INTO public."Person" VALUES (252, 'Giorgi', 'Mamardashvili', '2000-09-29', 'Player', 19);
INSERT INTO public."Person" VALUES (253, 'Jeremie', 'Frimpong', '2000-12-10', 'Player', 36);
INSERT INTO public."Person" VALUES (254, 'Ibrahima', 'Konate', '1999-05-25', 'Player', 18);
INSERT INTO public."Person" VALUES (255, 'Virgil', 'van Dijk', '1991-07-08', 'Player', 36);
INSERT INTO public."Person" VALUES (256, 'Milos', 'Kerkez', '2003-11-07', 'Player', 23);
INSERT INTO public."Person" VALUES (257, 'Ryan', 'Gravenberch', '2002-05-16', 'Player', 36);
INSERT INTO public."Person" VALUES (258, 'Alexis', 'Mac Allister', '1998-12-24', 'Player', 61);
INSERT INTO public."Person" VALUES (259, 'Florian', 'Wirtz', '2003-05-03', 'Player', 20);
INSERT INTO public."Person" VALUES (260, 'Mohamed', 'Salah', '1992-06-15', 'Player', 95);
INSERT INTO public."Person" VALUES (261, 'Alexander', 'Isak', '1999-09-21', 'Player', 51);
INSERT INTO public."Person" VALUES (262, 'Cody', 'Gakpo', '1999-05-07', 'Player', 36);
INSERT INTO public."Person" VALUES (263, 'Gianluigi', 'Donnarumma', '1999-02-25', 'Player', 26);
INSERT INTO public."Person" VALUES (264, 'Matheus', 'Nunes', '1998-08-27', 'Player', 41);
INSERT INTO public."Person" VALUES (265, 'Ruben', 'Dias', '1997-05-14', 'Player', 41);
INSERT INTO public."Person" VALUES (266, 'Josko', 'Gvardiol', '2002-01-23', 'Player', 10);
INSERT INTO public."Person" VALUES (267, 'Rayan', 'Ait-Nouri', '2001-06-06', 'Player', 58);
INSERT INTO public."Person" VALUES (268, 'Rodri', 'Hernandez', '1996-06-22', 'Player', 50);
INSERT INTO public."Person" VALUES (269, 'Tijjani', 'Reijnders', '1998-07-29', 'Player', 36);
INSERT INTO public."Person" VALUES (270, 'Phil', 'Foden', '2000-05-28', 'Player', 14);
INSERT INTO public."Person" VALUES (271, 'Rayan', 'Cherki', '2003-08-17', 'Player', 18);
INSERT INTO public."Person" VALUES (272, 'Erling', 'Haaland', '2000-07-21', 'Player', 39);
INSERT INTO public."Person" VALUES (273, 'Jeremy', 'Doku', '2002-05-27', 'Player', 7);
INSERT INTO public."Person" VALUES (274, 'Alex', 'Meret', '1997-03-22', 'Player', 26);
INSERT INTO public."Person" VALUES (275, 'Giovanni', 'Di Lorenzo', '1993-08-04', 'Player', 26);
INSERT INTO public."Person" VALUES (276, 'Amir', 'Rrahmani', '1994-02-24', 'Player', 28);
INSERT INTO public."Person" VALUES (277, 'Alessandro', 'Buongiorno', '1999-06-06', 'Player', 26);
INSERT INTO public."Person" VALUES (278, 'Mathias', 'Olivera', '1997-10-31', 'Player', 193);
INSERT INTO public."Person" VALUES (279, 'Stanislav', 'Lobotka', '1994-11-25', 'Player', 48);
INSERT INTO public."Person" VALUES (280, 'Scott', 'McTominay', '1996-12-08', 'Player', 46);
INSERT INTO public."Person" VALUES (281, 'Kevin', 'De Bruyne', '1991-06-28', 'Player', 7);
INSERT INTO public."Person" VALUES (282, 'Matteo', 'Politano', '1993-08-03', 'Player', 26);
INSERT INTO public."Person" VALUES (283, 'Romelu', 'Lukaku', '1993-05-13', 'Player', 7);
INSERT INTO public."Person" VALUES (284, 'David', 'Neres', '1997-03-03', 'Player', 72);
INSERT INTO public."Person" VALUES (285, 'Lucas', 'Chevalier', '2001-11-06', 'Player', 18);
INSERT INTO public."Person" VALUES (286, 'Achraf', 'Hakimi', '1998-11-04', 'Player', 141);
INSERT INTO public."Person" VALUES (287, 'Marquinhos', 'Correa', '1994-05-14', 'Player', 72);
INSERT INTO public."Person" VALUES (288, 'Willian', 'Pacho', '2001-10-16', 'Player', 94);
INSERT INTO public."Person" VALUES (289, 'Nuno', 'Mendes', '2002-06-19', 'Player', 41);
INSERT INTO public."Person" VALUES (290, 'Vitinha', 'Ferreira', '2000-02-13', 'Player', 41);
INSERT INTO public."Person" VALUES (291, 'Joao', 'Neves', '2004-09-27', 'Player', 41);
INSERT INTO public."Person" VALUES (292, 'Fabian', 'Ruiz', '1996-04-03', 'Player', 50);
INSERT INTO public."Person" VALUES (293, 'Desire', 'Doue', '2005-06-03', 'Player', 18);
INSERT INTO public."Person" VALUES (294, 'Ousmane', 'Dembele', '1997-05-15', 'Player', 18);
INSERT INTO public."Person" VALUES (295, 'Khvicha', 'Kvaratskhelia', '2001-02-12', 'Player', 19);
INSERT INTO public."Person" VALUES (296, 'Diogo', 'Costa', '1999-09-19', 'Player', 41);
INSERT INTO public."Person" VALUES (297, 'Alberto', 'Costa', '2003-09-29', 'Player', 41);
INSERT INTO public."Person" VALUES (298, 'Jan', 'Bednarek', '1996-04-12', 'Player', 40);
INSERT INTO public."Person" VALUES (299, 'Jakub', 'Kiwior', '2000-02-15', 'Player', 40);
INSERT INTO public."Person" VALUES (300, 'Francisco', 'Moura', '1999-08-16', 'Player', 41);
INSERT INTO public."Person" VALUES (301, 'Alan', 'Varela', '2001-07-04', 'Player', 61);
INSERT INTO public."Person" VALUES (302, 'Victor', 'Froholdt', '2006-02-25', 'Player', 13);
INSERT INTO public."Person" VALUES (303, 'Gabri', 'Veiga', '2002-05-27', 'Player', 50);
INSERT INTO public."Person" VALUES (304, 'Pepe', 'Aquino', '1997-02-24', 'Player', 72);
INSERT INTO public."Person" VALUES (305, 'Samu', 'Aghehowa', '2004-05-05', 'Player', 50);
INSERT INTO public."Person" VALUES (306, 'Rodrigo', 'Mora', '2007-05-05', 'Player', 41);
INSERT INTO public."Person" VALUES (307, 'Matej', 'Kovar', '2000-05-17', 'Player', 12);
INSERT INTO public."Person" VALUES (308, 'Sergino', 'Dest', '2000-11-03', 'Player', 192);
INSERT INTO public."Person" VALUES (309, 'Ryan', 'Flamingo', '2002-12-31', 'Player', 36);
INSERT INTO public."Person" VALUES (310, 'Yarek', 'Gasiorowski', '2005-01-12', 'Player', 50);
INSERT INTO public."Person" VALUES (311, 'Mauro', 'Junior', '1999-05-06', 'Player', 72);
INSERT INTO public."Person" VALUES (312, 'Jerdy', 'Schouten', '1997-01-12', 'Player', 36);
INSERT INTO public."Person" VALUES (313, 'Joey', 'Veerman', '1998-11-19', 'Player', 36);
INSERT INTO public."Person" VALUES (314, 'Ismael', 'Saibari', '2001-01-28', 'Player', 141);
INSERT INTO public."Person" VALUES (315, 'Ivan', 'Perisic', '1989-02-02', 'Player', 10);
INSERT INTO public."Person" VALUES (316, 'Ricardo', 'Pepi', '2003-01-09', 'Player', 192);
INSERT INTO public."Person" VALUES (317, 'Ruben', 'van Bommel', '2004-08-03', 'Player', 36);
INSERT INTO public."Person" VALUES (318, 'Alvaro', 'Valles', '1997-07-25', 'Player', 50);
INSERT INTO public."Person" VALUES (319, 'Hector', 'Bellerin', '1995-03-19', 'Player', 50);
INSERT INTO public."Person" VALUES (320, 'Diego', 'Llorente', '1993-08-16', 'Player', 50);
INSERT INTO public."Person" VALUES (321, 'Natan', 'de Souza', '2001-02-06', 'Player', 72);
INSERT INTO public."Person" VALUES (322, 'Junior', 'Firpo', '1996-08-22', 'Player', 93);
INSERT INTO public."Person" VALUES (323, 'Marc', 'Roca', '1996-11-26', 'Player', 50);
INSERT INTO public."Person" VALUES (324, 'Pablo', 'Fornals', '1996-02-22', 'Player', 50);
INSERT INTO public."Person" VALUES (325, 'Isco', 'Alarcon', '1992-04-21', 'Player', 50);
INSERT INTO public."Person" VALUES (326, 'Antony', 'Santos', '2000-02-24', 'Player', 72);
INSERT INTO public."Person" VALUES (327, 'Cucho', 'Hernandez', '1999-04-20', 'Player', 84);
INSERT INTO public."Person" VALUES (328, 'Abde', 'Ezzalzouli', '2001-12-17', 'Player', 141);
INSERT INTO public."Person" VALUES (329, 'Thibaut', 'Courtois', '1992-05-11', 'Player', 7);
INSERT INTO public."Person" VALUES (330, 'Trent', 'Alexander-Arnold', '1998-10-07', 'Player', 14);
INSERT INTO public."Person" VALUES (331, 'Eder', 'Militao', '1998-01-18', 'Player', 72);
INSERT INTO public."Person" VALUES (332, 'Dean', 'Huijsen', '2005-04-14', 'Player', 50);
INSERT INTO public."Person" VALUES (333, 'Alvaro', 'Carreras', '2003-03-23', 'Player', 50);
INSERT INTO public."Person" VALUES (334, 'Aurelien', 'Tchouameni', '2000-01-27', 'Player', 18);
INSERT INTO public."Person" VALUES (335, 'Federico', 'Valverde', '1998-07-22', 'Player', 193);
INSERT INTO public."Person" VALUES (336, 'Jude', 'Bellingham', '2003-06-29', 'Player', 14);
INSERT INTO public."Person" VALUES (337, 'Arda', 'Guler', '2005-02-25', 'Player', 53);
INSERT INTO public."Person" VALUES (338, 'Kylian', 'Mbappe', '1998-12-20', 'Player', 18);
INSERT INTO public."Person" VALUES (339, 'Vinicius', 'Junior', '2000-07-12', 'Player', 72);
INSERT INTO public."Person" VALUES (340, 'Mile', 'Svilar', '1999-08-27', 'Player', 47);
INSERT INTO public."Person" VALUES (341, 'Wesley', 'Franca', '2003-09-06', 'Player', 72);
INSERT INTO public."Person" VALUES (342, 'Gianluca', 'Mancini', '1996-04-17', 'Player', 26);
INSERT INTO public."Person" VALUES (343, 'Evan', 'Ndicka', '1999-08-20', 'Player', 89);
INSERT INTO public."Person" VALUES (344, 'Angelino', 'Tasende', '1997-01-04', 'Player', 50);
INSERT INTO public."Person" VALUES (345, 'Manu', 'Kone', '2001-05-17', 'Player', 18);
INSERT INTO public."Person" VALUES (346, 'Bryan', 'Cristante', '1995-03-03', 'Player', 26);
INSERT INTO public."Person" VALUES (347, 'Lorenzo', 'Pellegrini', '1996-06-19', 'Player', 26);
INSERT INTO public."Person" VALUES (348, 'Matias', 'Soule', '2003-04-15', 'Player', 61);
INSERT INTO public."Person" VALUES (349, 'Artem', 'Dovbyk', '1997-06-21', 'Player', 54);
INSERT INTO public."Person" VALUES (350, 'Paulo', 'Dybala', '1993-11-15', 'Player', 61);
INSERT INTO public."Person" VALUES (351, 'Stas', 'Pokatilov', '1992-12-08', 'Player', 27);
INSERT INTO public."Person" VALUES (352, 'Amin', 'Seydiyev', '1998-11-15', 'Player', 5);
INSERT INTO public."Person" VALUES (353, 'Jon', 'Irazabal', '1996-11-28', 'Player', 50);
INSERT INTO public."Person" VALUES (354, 'Sofian', 'Chakla', '1993-09-02', 'Player', 141);
INSERT INTO public."Person" VALUES (355, 'Bojan', 'Letic', '1992-12-21', 'Player', 8);
INSERT INTO public."Person" VALUES (356, 'Ivan', 'Lepinjica', '1999-07-09', 'Player', 10);
INSERT INTO public."Person" VALUES (357, 'Anatoliy', 'Nuriyev', '1996-05-20', 'Player', 5);
INSERT INTO public."Person" VALUES (358, 'Kahim', 'Parris', '2000-01-06', 'Player', 115);
INSERT INTO public."Person" VALUES (359, 'Jesse', 'Sekidika', '1996-07-14', 'Player', 150);
INSERT INTO public."Person" VALUES (360, 'Pavol', 'Safranko', '1994-11-16', 'Player', 48);
INSERT INTO public."Person" VALUES (361, 'Joy-Lance', 'Mickels', '1994-03-29', 'Player', 20);
INSERT INTO public."Person" VALUES (362, 'Dmytro', 'Riznyk', '1999-01-30', 'Player', 54);
INSERT INTO public."Person" VALUES (363, 'Yukhym', 'Konoplia', '1999-08-26', 'Player', 54);
INSERT INTO public."Person" VALUES (364, 'Valeriy', 'Bondar', '1999-02-27', 'Player', 54);
INSERT INTO public."Person" VALUES (365, 'Mykola', 'Matviyenko', '1996-05-02', 'Player', 54);
INSERT INTO public."Person" VALUES (366, 'Pedro', 'Henrique', '2002-07-11', 'Player', 72);
INSERT INTO public."Person" VALUES (367, 'Artem', 'Bondarenko', '2000-08-21', 'Player', 54);
INSERT INTO public."Person" VALUES (368, 'Marlon', 'Gomes', '2003-12-14', 'Player', 72);
INSERT INTO public."Person" VALUES (369, 'Georgiy', 'Sudakov', '2002-09-01', 'Player', 54);
INSERT INTO public."Person" VALUES (370, 'Alisson', 'Santana', '2005-09-21', 'Player', 72);
INSERT INTO public."Person" VALUES (371, 'Kauã', 'Elias', '2006-03-28', 'Player', 72);
INSERT INTO public."Person" VALUES (372, 'Kevin', 'Macedo', '2003-01-04', 'Player', 72);
INSERT INTO public."Person" VALUES (373, 'Jindrich', 'Stanek', '1996-04-27', 'Player', 12);
INSERT INTO public."Person" VALUES (374, 'David', 'Doudera', '1998-05-31', 'Player', 12);
INSERT INTO public."Person" VALUES (375, 'Tomas', 'Holes', '1993-03-31', 'Player', 12);
INSERT INTO public."Person" VALUES (376, 'Igoh', 'Ogbu', '2000-02-08', 'Player', 150);
INSERT INTO public."Person" VALUES (377, 'Jan', 'Boril', '1991-01-11', 'Player', 12);
INSERT INTO public."Person" VALUES (378, 'Oscar', 'Dorley', '1998-07-19', 'Player', 127);
INSERT INTO public."Person" VALUES (379, 'Christos', 'Zafeiris', '2003-02-23', 'Player', 22);
INSERT INTO public."Person" VALUES (380, 'Lukas', 'Provod', '1996-10-23', 'Player', 12);
INSERT INTO public."Person" VALUES (381, 'Ivan', 'Schranz', '1993-09-13', 'Player', 48);
INSERT INTO public."Person" VALUES (382, 'Tomas', 'Chory', '1995-01-26', 'Player', 12);
INSERT INTO public."Person" VALUES (383, 'Mojmir', 'Chytil', '1999-04-29', 'Player', 12);
INSERT INTO public."Person" VALUES (384, 'Dominik', 'Takac', '1999-01-12', 'Player', 48);
INSERT INTO public."Person" VALUES (385, 'Cesar', 'Blackman', '1998-04-02', 'Player', 155);
INSERT INTO public."Person" VALUES (386, 'Guram', 'Kashia', '1987-07-04', 'Player', 19);
INSERT INTO public."Person" VALUES (387, 'Kenan', 'Bajric', '1994-12-20', 'Player', 49);
INSERT INTO public."Person" VALUES (388, 'Kevin', 'Wimmer', '1992-11-15', 'Player', 4);
INSERT INTO public."Person" VALUES (389, 'Kyriakos', 'Savvidis', '1995-06-20', 'Player', 22);
INSERT INTO public."Person" VALUES (390, 'Marko', 'Tolic', '1996-07-05', 'Player', 10);
INSERT INTO public."Person" VALUES (391, 'Peter', 'Pokorny', '2001-08-08', 'Player', 48);
INSERT INTO public."Person" VALUES (392, 'Tigran', 'Barseghyan', '1993-09-22', 'Player', 3);
INSERT INTO public."Person" VALUES (393, 'David', 'Strelec', '2001-04-04', 'Player', 48);
INSERT INTO public."Person" VALUES (394, 'Robert', 'Mak', '1991-03-08', 'Player', 48);
INSERT INTO public."Person" VALUES (395, 'Rui', 'Silva', '1994-02-07', 'Player', 41);
INSERT INTO public."Person" VALUES (396, 'Ivan', 'Fresneda', '2004-09-28', 'Player', 50);
INSERT INTO public."Person" VALUES (397, 'Ousmane', 'Diomande', '2003-12-04', 'Player', 89);
INSERT INTO public."Person" VALUES (398, 'Goncalo', 'Inacio', '2001-08-25', 'Player', 41);
INSERT INTO public."Person" VALUES (399, 'Maximiliano', 'Araujo', '2000-02-15', 'Player', 193);
INSERT INTO public."Person" VALUES (400, 'Morten', 'Hjulmand', '1999-06-25', 'Player', 13);
INSERT INTO public."Person" VALUES (401, 'Hidemasa', 'Morita', '1995-05-10', 'Player', 116);
INSERT INTO public."Person" VALUES (402, 'Pedro', 'Goncalves', '1998-06-28', 'Player', 41);
INSERT INTO public."Person" VALUES (403, 'Francisco', 'Trincao', '1999-12-29', 'Player', 41);
INSERT INTO public."Person" VALUES (404, 'Luis', 'Suarez', '1997-12-02', 'Player', 84);
INSERT INTO public."Person" VALUES (405, 'Geovany', 'Quenda', '2007-04-30', 'Player', 41);
INSERT INTO public."Person" VALUES (406, 'Alexander', 'Nubel', '1996-09-30', 'Player', 20);
INSERT INTO public."Person" VALUES (407, 'Josha', 'Vagnoman', '2000-12-11', 'Player', 20);
INSERT INTO public."Person" VALUES (408, 'Jeff', 'Chabot', '1998-02-12', 'Player', 20);
INSERT INTO public."Person" VALUES (409, 'Finn', 'Jeltsch', '2006-07-17', 'Player', 20);
INSERT INTO public."Person" VALUES (410, 'Maximilian', 'Mittelstadt', '1997-03-18', 'Player', 20);
INSERT INTO public."Person" VALUES (411, 'Angelo', 'Stiller', '2001-04-04', 'Player', 20);
INSERT INTO public."Person" VALUES (412, 'Atakan', 'Karazor', '1996-10-13', 'Player', 53);
INSERT INTO public."Person" VALUES (413, 'Bilal', 'El Khannouss', '2004-05-10', 'Player', 141);
INSERT INTO public."Person" VALUES (414, 'Jamie', 'Leweling', '2001-02-26', 'Player', 20);
INSERT INTO public."Person" VALUES (415, 'Deniz', 'Undav', '1996-07-19', 'Player', 20);
INSERT INTO public."Person" VALUES (416, 'Chris', 'Fuhrich', '1998-01-09', 'Player', 20);
INSERT INTO public."Person" VALUES (417, 'Kristoffer', 'Klaesson', '2000-11-27', 'Player', 39);
INSERT INTO public."Person" VALUES (418, 'Sondre', 'Bjorshol', '1994-04-30', 'Player', 39);
INSERT INTO public."Person" VALUES (419, 'Henrik', 'Falchener', '2003-04-12', 'Player', 39);
INSERT INTO public."Person" VALUES (420, 'Gianni', 'Stensness', '1999-02-07', 'Player', 62);
INSERT INTO public."Person" VALUES (421, 'Vetle', 'Auklend', '2005-03-22', 'Player', 39);
INSERT INTO public."Person" VALUES (422, 'Joe', 'Bell', '1999-04-27', 'Player', 147);
INSERT INTO public."Person" VALUES (423, 'Kristoffer', 'Askildsen', '2001-01-09', 'Player', 39);
INSERT INTO public."Person" VALUES (424, 'Zlatko', 'Tripic', '1992-12-02', 'Player', 39);
INSERT INTO public."Person" VALUES (425, 'Edvin', 'Austbo', '2005-05-01', 'Player', 39);
INSERT INTO public."Person" VALUES (426, 'Peter', 'Christiansen', '1999-12-02', 'Player', 13);
INSERT INTO public."Person" VALUES (427, 'Sander', 'Svendsen', '1997-08-06', 'Player', 39);
INSERT INTO public."Person" VALUES (428, 'Luiz', 'Junior', '2001-01-14', 'Player', 72);
INSERT INTO public."Person" VALUES (429, 'Juan', 'Foyth', '1998-01-12', 'Player', 61);
INSERT INTO public."Person" VALUES (430, 'Renato', 'Veiga', '2003-07-29', 'Player', 41);
INSERT INTO public."Person" VALUES (431, 'Logan', 'Costa', '2001-04-01', 'Player', 76);
INSERT INTO public."Person" VALUES (432, 'Sergi', 'Cardona', '1999-07-08', 'Player', 50);
INSERT INTO public."Person" VALUES (433, 'Dani', 'Parejo', '1989-04-16', 'Player', 50);
INSERT INTO public."Person" VALUES (434, 'Santi', 'Comesana', '1996-10-05', 'Player', 50);
INSERT INTO public."Person" VALUES (435, 'Pape', 'Gueye', '1999-01-24', 'Player', 168);
INSERT INTO public."Person" VALUES (436, 'Nicolas', 'Pepe', '1995-05-29', 'Player', 89);
INSERT INTO public."Person" VALUES (437, 'Ayoze', 'Perez', '1993-07-29', 'Player', 50);
INSERT INTO public."Person" VALUES (438, 'Gerard', 'Moreno', '1992-04-07', 'Player', 50);
INSERT INTO public."Person" VALUES (439, 'Szymon', 'Marciniak', '1981-01-07', 'Referee', 40);
INSERT INTO public."Person" VALUES (440, 'Clement', 'Turpin', '1982-05-16', 'Referee', 18);
INSERT INTO public."Person" VALUES (441, 'Francois', 'Letexier', '1989-04-23', 'Referee', 18);
INSERT INTO public."Person" VALUES (442, 'Slavko', 'Vincic', '1979-11-25', 'Referee', 49);
INSERT INTO public."Person" VALUES (443, 'Michael', 'Oliver', '1985-02-20', 'Referee', 14);
INSERT INTO public."Person" VALUES (444, 'Anthony', 'Taylor', '1978-10-20', 'Referee', 14);
INSERT INTO public."Person" VALUES (445, 'Felix', 'Zwayer', '1981-05-19', 'Referee', 20);
INSERT INTO public."Person" VALUES (446, 'Daniel', 'Siebert', '1984-05-04', 'Referee', 20);
INSERT INTO public."Person" VALUES (447, 'Danny', 'Makkelie', '1983-01-28', 'Referee', 36);
INSERT INTO public."Person" VALUES (448, 'Maurizio', 'Mariani', '1982-02-25', 'Referee', 26);
INSERT INTO public."Person" VALUES (449, 'Davide', 'Massa', '1981-07-15', 'Referee', 26);
INSERT INTO public."Person" VALUES (450, 'Jesus', 'Gil Manzano', '1984-02-04', 'Referee', 50);
INSERT INTO public."Person" VALUES (451, 'Jose Maria', 'Sanchez Martinez', '1983-10-03', 'Referee', 50);
INSERT INTO public."Person" VALUES (452, 'Istvan', 'Kovacs', '1984-09-16', 'Referee', 43);
INSERT INTO public."Person" VALUES (453, 'Glenn', 'Nyberg', '1988-10-12', 'Referee', 51);
INSERT INTO public."Person" VALUES (454, 'Espen', 'Eskas', '1988-06-24', 'Referee', 39);
INSERT INTO public."Person" VALUES (455, 'Halil Umut', 'Meler', '1986-08-01', 'Referee', 53);
INSERT INTO public."Person" VALUES (456, 'Joao', 'Pinheiro', '1988-01-04', 'Referee', 41);
INSERT INTO public."Person" VALUES (457, 'Natnael', 'Tilahun', NULL, 'Fan', 56);
INSERT INTO public."Person" VALUES (458, 'Altay', 'Bayindir', '1998-04-14', 'Player', 53);
INSERT INTO public."Person" VALUES (459, 'Leny', 'Yoro', '2005-11-13', 'Player', 18);
INSERT INTO public."Person" VALUES (460, 'Mason', 'Mount', '1999-01-10', 'Player', 14);
INSERT INTO public."Person" VALUES (461, 'Casemiro', 'Venancio', '1992-02-23', 'Player', 72);
INSERT INTO public."Person" VALUES (462, 'Joshua', 'Zirkzee', '2001-05-22', 'Player', 36);
INSERT INTO public."Person" VALUES (463, 'Alberto', 'Brignoli', '1991-08-19', 'Player', 26);
INSERT INTO public."Person" VALUES (464, 'Gerasimos', 'Mitoglou', '1999-10-20', 'Player', 22);
INSERT INTO public."Person" VALUES (465, 'Jens', 'Jonsson', '1993-01-10', 'Player', 13);
INSERT INTO public."Person" VALUES (466, 'Robert', 'Ljubicic', '1999-07-14', 'Player', 10);
INSERT INTO public."Person" VALUES (467, 'Erik', 'Lamela', '1992-03-04', 'Player', 61);
INSERT INTO public."Person" VALUES (468, 'Kepa', 'Arrizabalaga', '1994-10-03', 'Player', 50);
INSERT INTO public."Person" VALUES (469, 'Ben', 'White', '1997-10-08', 'Player', 14);
INSERT INTO public."Person" VALUES (470, 'Mikel', 'Merino', '1996-06-22', 'Player', 50);
INSERT INTO public."Person" VALUES (471, 'Ethan', 'Nwaneri', '2007-03-21', 'Player', 14);
INSERT INTO public."Person" VALUES (472, 'Leandro', 'Trossard', '1994-12-04', 'Player', 7);
INSERT INTO public."Person" VALUES (473, 'Marco', 'Bizot', '1991-03-10', 'Player', 36);
INSERT INTO public."Person" VALUES (474, 'Tyrone', 'Mings', '1993-03-13', 'Player', 14);
INSERT INTO public."Person" VALUES (475, 'Boubacar', 'Kamara', '1999-11-23', 'Player', 18);
INSERT INTO public."Person" VALUES (476, 'Ross', 'Barkley', '1993-12-05', 'Player', 14);
INSERT INTO public."Person" VALUES (477, 'Donyell', 'Malen', '1999-01-19', 'Player', 36);
INSERT INTO public."Person" VALUES (478, 'Juan', 'Musso', '1994-05-06', 'Player', 61);
INSERT INTO public."Person" VALUES (479, 'Nahuel', 'Molina', '1998-04-06', 'Player', 61);
INSERT INTO public."Person" VALUES (480, 'Conor', 'Gallagher', '2000-02-06', 'Player', 14);
INSERT INTO public."Person" VALUES (481, 'Koke', 'Resurreccion', '1992-01-08', 'Player', 50);
INSERT INTO public."Person" VALUES (482, 'Alexander', 'Sorloth', '1995-12-05', 'Player', 39);
INSERT INTO public."Person" VALUES (483, 'Wojciech', 'Szczesny', '1990-04-18', 'Player', 40);
INSERT INTO public."Person" VALUES (484, 'Eric', 'Garcia', '2001-01-09', 'Player', 50);
INSERT INTO public."Person" VALUES (485, 'Gavi', 'Paez', '2004-08-05', 'Player', 50);
INSERT INTO public."Person" VALUES (486, 'Fermin', 'Lopez', '2003-05-11', 'Player', 50);
INSERT INTO public."Person" VALUES (487, 'Ferran', 'Torres', '2000-02-29', 'Player', 50);
INSERT INTO public."Person" VALUES (488, 'Daniel', 'Peretz', '2000-07-10', 'Player', 25);
INSERT INTO public."Person" VALUES (489, 'Min-jae', 'Kim', '1996-11-15', 'Player', 121);
INSERT INTO public."Person" VALUES (490, 'Leon', 'Goretzka', '1995-02-06', 'Player', 20);
INSERT INTO public."Person" VALUES (491, 'Tom', 'Bischof', '2005-06-28', 'Player', 20);
INSERT INTO public."Person" VALUES (492, 'Serge', 'Gnabry', '1995-07-14', 'Player', 20);
INSERT INTO public."Person" VALUES (493, 'Julian', 'Faye Lund', '1999-05-20', 'Player', 39);
INSERT INTO public."Person" VALUES (494, 'Villads', 'Nielsen', '2005-01-29', 'Player', 13);
INSERT INTO public."Person" VALUES (495, 'Sondre', 'Fet', '1997-01-17', 'Player', 39);
INSERT INTO public."Person" VALUES (496, 'Sondre', 'Auklend', '2003-06-10', 'Player', 39);
INSERT INTO public."Person" VALUES (497, 'Andreas', 'Helmersen', '1998-03-15', 'Player', 39);
INSERT INTO public."Person" VALUES (498, 'Alexander', 'Meyer', '1991-04-13', 'Player', 20);
INSERT INTO public."Person" VALUES (499, 'Niklas', 'Sule', '1995-09-03', 'Player', 20);
INSERT INTO public."Person" VALUES (500, 'Marcel', 'Sabitzer', '1994-03-17', 'Player', 4);
INSERT INTO public."Person" VALUES (501, 'Pascal', 'Gross', '1991-06-15', 'Player', 20);
INSERT INTO public."Person" VALUES (502, 'Julien', 'Duranville', '2006-05-05', 'Player', 7);
INSERT INTO public."Person" VALUES (503, 'Nordin', 'Jackers', '1997-09-05', 'Player', 7);
INSERT INTO public."Person" VALUES (504, 'Jorne', 'Spileers', '2005-01-21', 'Player', 7);
INSERT INTO public."Person" VALUES (505, 'Aleksandar', 'Stankovic', '2005-08-03', 'Player', 47);
INSERT INTO public."Person" VALUES (506, 'Lynnt', 'Audoor', '2003-10-13', 'Player', 7);
INSERT INTO public."Person" VALUES (507, 'Gustaf', 'Nilsson', '1997-05-23', 'Player', 51);
INSERT INTO public."Person" VALUES (508, 'Mauro', 'Vigorito', '1990-05-22', 'Player', 26);
INSERT INTO public."Person" VALUES (509, 'Edoardo', 'Goldaniga', '1993-11-02', 'Player', 26);
INSERT INTO public."Person" VALUES (510, 'Sergi', 'Roberto', '1992-02-07', 'Player', 50);
INSERT INTO public."Person" VALUES (511, 'Maxence', 'Caqueret', '2000-02-15', 'Player', 18);
INSERT INTO public."Person" VALUES (512, 'Alvaro', 'Morata', '1992-10-23', 'Player', 50);
INSERT INTO public."Person" VALUES (513, 'Irfan Can', 'Egribayat', '1998-06-30', 'Player', 53);
INSERT INTO public."Person" VALUES (514, 'Caglar', 'Soyuncu', '1996-05-23', 'Player', 53);
INSERT INTO public."Person" VALUES (515, 'Sofyan', 'Amrabat', '1996-08-21', 'Player', 141);
INSERT INTO public."Person" VALUES (516, 'Mert Hakan', 'Yandas', '1994-08-19', 'Player', 53);
INSERT INTO public."Person" VALUES (517, 'Jhon', 'Duran', '2003-12-13', 'Player', 84);
INSERT INTO public."Person" VALUES (518, 'Justin', 'Bijlow', '1998-01-22', 'Player', 36);
INSERT INTO public."Person" VALUES (519, 'Gernot', 'Trauner', '1992-03-25', 'Player', 4);
INSERT INTO public."Person" VALUES (520, 'Jakub', 'Moder', '1999-04-07', 'Player', 40);
INSERT INTO public."Person" VALUES (521, 'Luciano', 'Valente', '2003-10-04', 'Player', 36);
INSERT INTO public."Person" VALUES (522, 'Casper', 'Tengstedt', '2000-06-01', 'Player', 13);
INSERT INTO public."Person" VALUES (523, 'Gunay', 'Guvenc', '1991-06-25', 'Player', 53);
INSERT INTO public."Person" VALUES (524, 'Kaan', 'Ayhan', '1994-11-10', 'Player', 53);
INSERT INTO public."Person" VALUES (525, 'Mario', 'Lemina', '1993-09-01', 'Player', 101);
INSERT INTO public."Person" VALUES (526, 'Yunus', 'Akgun', '2000-07-07', 'Player', 53);
INSERT INTO public."Person" VALUES (527, 'Mauro', 'Icardi', '1993-02-19', 'Player', 61);
INSERT INTO public."Person" VALUES (528, 'Josep', 'Martinez', '1998-05-27', 'Player', 50);
INSERT INTO public."Person" VALUES (529, 'Stefan', 'de Vrij', '1992-02-05', 'Player', 36);
INSERT INTO public."Person" VALUES (530, 'Davide', 'Frattesi', '1999-09-22', 'Player', 26);
INSERT INTO public."Person" VALUES (531, 'Piotr', 'Zielinski', '1994-05-20', 'Player', 40);
INSERT INTO public."Person" VALUES (532, 'Francesco', 'Pio Esposito', '2005-06-28', 'Player', 26);
INSERT INTO public."Person" VALUES (533, 'Jorg', 'Siebenhandl', '1990-01-18', 'Player', 4);
INSERT INTO public."Person" VALUES (534, 'Hrvoje', 'Smolcic', '2000-08-17', 'Player', 10);
INSERT INTO public."Person" VALUES (535, 'Branko', 'Jovicic', '1993-03-18', 'Player', 47);
INSERT INTO public."Person" VALUES (536, 'Melayro', 'Bogarde', '2002-05-28', 'Player', 36);
INSERT INTO public."Person" VALUES (537, 'Florian', 'Flecker', '1995-10-29', 'Player', 4);
INSERT INTO public."Person" VALUES (538, 'Peter', 'Gulacsi', '1990-05-06', 'Player', 23);
INSERT INTO public."Person" VALUES (539, 'Lukas', 'Klostermann', '1996-06-03', 'Player', 20);
INSERT INTO public."Person" VALUES (540, 'Arthur', 'Vermeeren', '2005-02-07', 'Player', 7);
INSERT INTO public."Person" VALUES (541, 'Assan', 'Ouedraogo', '2006-05-09', 'Player', 20);
INSERT INTO public."Person" VALUES (542, 'Conrad', 'Harder', '2005-04-07', 'Player', 13);
INSERT INTO public."Person" VALUES (543, 'Regis', 'Gurtner', '1986-12-08', 'Player', 18);
INSERT INTO public."Person" VALUES (544, 'Malang', 'Sarr', '1999-01-23', 'Player', 18);
INSERT INTO public."Person" VALUES (545, 'Andrija', 'Bulatovic', '2006-12-27', 'Player', 35);
INSERT INTO public."Person" VALUES (546, 'Fode', 'Sylla', '2006-04-16', 'Player', 18);
INSERT INTO public."Person" VALUES (547, 'Florian', 'Sotoca', '1990-10-25', 'Player', 18);
INSERT INTO public."Person" VALUES (548, 'Arnaud', 'Bodart', '1998-03-11', 'Player', 7);
INSERT INTO public."Person" VALUES (549, 'Aissa', 'Mandi', '1991-10-22', 'Player', 58);
INSERT INTO public."Person" VALUES (550, 'Nabil', 'Bentaleb', '1994-11-24', 'Player', 58);
INSERT INTO public."Person" VALUES (551, 'Ngal''ayel', 'Mukau', '2004-11-03', 'Player', 86);
INSERT INTO public."Person" VALUES (552, 'Hamza', 'Igamane', '2002-11-02', 'Player', 141);
INSERT INTO public."Person" VALUES (553, 'Alisson', 'Becker', '1992-10-02', 'Player', 72);
INSERT INTO public."Person" VALUES (554, 'Conor', 'Bradley', '2003-07-09', 'Player', 38);
INSERT INTO public."Person" VALUES (555, 'Dominik', 'Szoboszlai', '2000-10-25', 'Player', 23);
INSERT INTO public."Person" VALUES (556, 'Curtis', 'Jones', '2001-01-30', 'Player', 14);
INSERT INTO public."Person" VALUES (557, 'Hugo', 'Ekitike', '2002-06-20', 'Player', 18);
INSERT INTO public."Person" VALUES (558, 'James', 'Trafford', '2002-10-10', 'Player', 14);
INSERT INTO public."Person" VALUES (559, 'John', 'Stones', '1994-05-28', 'Player', 14);
INSERT INTO public."Person" VALUES (560, 'Bernardo', 'Silva', '1994-08-10', 'Player', 41);
INSERT INTO public."Person" VALUES (561, 'Nico', 'Gonzalez', '2002-01-03', 'Player', 50);
INSERT INTO public."Person" VALUES (562, 'Omar', 'Marmoush', '1999-02-07', 'Player', 95);
INSERT INTO public."Person" VALUES (563, 'Vanja', 'Milinkovic-Savic', '1997-02-20', 'Player', 47);
INSERT INTO public."Person" VALUES (564, 'Sam', 'Beukema', '1998-11-17', 'Player', 36);
INSERT INTO public."Person" VALUES (565, 'Andre-Frank', 'Zambo Anguissa', '1995-11-16', 'Player', 78);
INSERT INTO public."Person" VALUES (566, 'Billy', 'Gilmour', '2001-06-11', 'Player', 46);
INSERT INTO public."Person" VALUES (567, 'Noa', 'Lang', '1999-06-17', 'Player', 36);
INSERT INTO public."Person" VALUES (568, 'Matvey', 'Safonov', '1999-02-25', 'Player', 44);
INSERT INTO public."Person" VALUES (569, 'Ilya', 'Zabarnyi', '2002-09-01', 'Player', 54);
INSERT INTO public."Person" VALUES (570, 'Warren', 'Zaire-Emery', '2006-03-08', 'Player', 18);
INSERT INTO public."Person" VALUES (571, 'Kang-in', 'Lee', '2001-02-19', 'Player', 121);
INSERT INTO public."Person" VALUES (572, 'Bradley', 'Barcola', '2002-09-02', 'Player', 18);
INSERT INTO public."Person" VALUES (573, 'Claudio', 'Ramos', '1991-11-16', 'Player', 41);
INSERT INTO public."Person" VALUES (574, 'Nehuen', 'Perez', '2000-06-24', 'Player', 61);
INSERT INTO public."Person" VALUES (575, 'Stephen', 'Eustaquio', '1996-12-21', 'Player', 79);
INSERT INTO public."Person" VALUES (576, 'Pablo', 'Rosario', '1997-01-07', 'Player', 93);
INSERT INTO public."Person" VALUES (577, 'Borja', 'Sainz', '2001-02-01', 'Player', 50);
INSERT INTO public."Person" VALUES (578, 'Nick', 'Olij', '1995-08-01', 'Player', 36);
INSERT INTO public."Person" VALUES (579, 'Armando', 'Obispo', '1999-03-05', 'Player', 36);
INSERT INTO public."Person" VALUES (580, 'Guus', 'Til', '1997-12-22', 'Player', 36);
INSERT INTO public."Person" VALUES (581, 'Paul', 'Wanner', '2005-12-23', 'Player', 20);
INSERT INTO public."Person" VALUES (582, 'Dennis', 'Man', '1998-08-26', 'Player', 43);
INSERT INTO public."Person" VALUES (583, 'Pau', 'Lopez', '1994-12-13', 'Player', 50);
INSERT INTO public."Person" VALUES (584, 'Marc', 'Bartra', '1991-01-15', 'Player', 50);
INSERT INTO public."Person" VALUES (585, 'Giovani', 'Lo Celso', '1996-04-09', 'Player', 61);
INSERT INTO public."Person" VALUES (586, 'Sergi', 'Altimira', '2001-08-25', 'Player', 50);
INSERT INTO public."Person" VALUES (587, 'Cedric', 'Bakambu', '1991-04-11', 'Player', 86);
INSERT INTO public."Person" VALUES (588, 'Andriy', 'Lunin', '1999-02-11', 'Player', 54);
INSERT INTO public."Person" VALUES (589, 'Antonio', 'Rudiger', '1993-03-03', 'Player', 20);
INSERT INTO public."Person" VALUES (590, 'Eduardo', 'Camavinga', '2002-11-10', 'Player', 18);
INSERT INTO public."Person" VALUES (591, 'Dani', 'Ceballos', '1996-08-07', 'Player', 50);
INSERT INTO public."Person" VALUES (592, 'Rodrygo', 'Goes', '2001-01-09', 'Player', 72);
INSERT INTO public."Person" VALUES (593, 'Devis', 'Vasquez', '1998-05-12', 'Player', 84);
INSERT INTO public."Person" VALUES (594, 'Mario', 'Hermoso', '1995-06-18', 'Player', 50);
INSERT INTO public."Person" VALUES (595, 'Neil', 'El Aynaoui', '2001-07-02', 'Player', 141);
INSERT INTO public."Person" VALUES (596, 'Niccolo', 'Pisilli', '2004-09-23', 'Player', 26);
INSERT INTO public."Person" VALUES (597, 'Evan', 'Ferguson', '2004-10-19', 'Player', 42);
INSERT INTO public."Person" VALUES (598, 'Nicat', 'Mehbaliyev', '2000-09-11', 'Player', 5);
INSERT INTO public."Person" VALUES (599, 'Rahman', 'Dashdamirov', '1999-10-20', 'Player', 5);
INSERT INTO public."Person" VALUES (600, 'Elvin', 'Camalov', '1995-02-04', 'Player', 5);
INSERT INTO public."Person" VALUES (601, 'Ayaz', 'Guliyev', '1996-11-27', 'Player', 44);
INSERT INTO public."Person" VALUES (602, 'Namik', 'Alaskarov', '1995-02-03', 'Player', 5);
INSERT INTO public."Person" VALUES (603, 'Kiril', 'Fesiun', '2002-08-07', 'Player', 54);
INSERT INTO public."Person" VALUES (604, 'Irakli', 'Azarovi', '2002-02-21', 'Player', 19);
INSERT INTO public."Person" VALUES (605, 'Dmytro', 'Kryskiv', '2000-10-06', 'Player', 54);
INSERT INTO public."Person" VALUES (606, 'Yehor', 'Nazaryna', '1997-07-10', 'Player', 54);
INSERT INTO public."Person" VALUES (607, 'Lassina', 'Traore', '2001-01-12', 'Player', 74);
INSERT INTO public."Person" VALUES (608, 'Antonin', 'Kinsky', '2003-03-13', 'Player', 12);
INSERT INTO public."Person" VALUES (609, 'David', 'Zima', '2000-11-08', 'Player', 12);
INSERT INTO public."Person" VALUES (610, 'Petr', 'Sevcik', '1994-05-04', 'Player', 12);
INSERT INTO public."Person" VALUES (611, 'Michal', 'Sadilek', '1999-05-31', 'Player', 12);
INSERT INTO public."Person" VALUES (612, 'Vasil', 'Kusej', '2000-05-24', 'Player', 12);
INSERT INTO public."Person" VALUES (613, 'Martin', 'Trnovsky', '2000-06-07', 'Player', 48);
INSERT INTO public."Person" VALUES (614, 'Sandro', 'Cruz', '2001-05-12', 'Player', 59);
INSERT INTO public."Person" VALUES (615, 'Juraj', 'Kucka', '1987-02-26', 'Player', 48);
INSERT INTO public."Person" VALUES (616, 'Rahim', 'Ibrahim', '2001-06-10', 'Player', 103);
INSERT INTO public."Person" VALUES (617, 'Nino', 'Marcelli', '2005-05-29', 'Player', 48);
INSERT INTO public."Person" VALUES (618, 'Joao', 'Virginia', '1999-10-10', 'Player', 41);
INSERT INTO public."Person" VALUES (619, 'Zeno', 'Debast', '2003-10-24', 'Player', 7);
INSERT INTO public."Person" VALUES (620, 'Giorgi', 'Kochorashvili', '1999-06-29', 'Player', 19);
INSERT INTO public."Person" VALUES (621, 'Daniel', 'Braganca', '1999-05-27', 'Player', 41);
INSERT INTO public."Person" VALUES (622, 'Fotis', 'Ioannidis', '2000-01-10', 'Player', 22);
INSERT INTO public."Person" VALUES (623, 'Fabian', 'Bredlow', '1995-03-02', 'Player', 20);
INSERT INTO public."Person" VALUES (624, 'Ramon', 'Hendriks', '2001-07-18', 'Player', 36);
INSERT INTO public."Person" VALUES (625, 'Chema', 'Andres', '2005-04-25', 'Player', 50);
INSERT INTO public."Person" VALUES (626, 'Nikolas', 'Nartey', '2000-02-22', 'Player', 13);
INSERT INTO public."Person" VALUES (627, 'Ermedin', 'Demirovic', '1998-03-25', 'Player', 8);
INSERT INTO public."Person" VALUES (628, 'Arild', 'Ostbo', '1991-04-19', 'Player', 39);
INSERT INTO public."Person" VALUES (629, 'Anders', 'Baertelsen', '2000-05-09', 'Player', 13);
INSERT INTO public."Person" VALUES (630, 'Jakob', 'Segadal Hansen', '2005-06-16', 'Player', 39);
INSERT INTO public."Person" VALUES (631, 'Simen', 'Kvia-Egeskog', '2003-05-26', 'Player', 39);
INSERT INTO public."Person" VALUES (632, 'Nicholas', 'D''Agostino', '1998-02-25', 'Player', 62);
INSERT INTO public."Person" VALUES (633, 'Arnau', 'Tenas', '2001-05-30', 'Player', 50);
INSERT INTO public."Person" VALUES (634, 'Rafa', 'Marin', '2002-05-19', 'Player', 50);
INSERT INTO public."Person" VALUES (635, 'Alberto', 'Moleiro', '2003-09-30', 'Player', 50);
INSERT INTO public."Person" VALUES (636, 'Thomas', 'Partey', '1993-06-13', 'Player', 103);
INSERT INTO public."Person" VALUES (637, 'Georges', 'Mikautadze', '2000-10-31', 'Player', 19);
INSERT INTO public."Person" VALUES (638, 'Zeki', 'Ahmed', '2004-11-15', 'Player', 56);
INSERT INTO public."Person" VALUES (642, 'Abebe', 'Mola', '2001-05-12', 'Fan', 1);
INSERT INTO public."Person" VALUES (648, 'Sami', 'Man', NULL, 'Fan', 56);
INSERT INTO public."Person" VALUES (8, 'Brian', 'Mbuemo', NULL, 'Player', 2);
INSERT INTO public."Person" VALUES (646, 'Kebede', 'Mola', '2001-05-12', 'Fan', 1);

INSERT INTO public."Player" VALUES (8, 4, 170);
INSERT INTO public."Player" VALUES (2, 3, 179);
INSERT INTO public."Player" VALUES (45, 1, 190);
INSERT INTO public."Player" VALUES (46, 2, 183);
INSERT INTO public."Player" VALUES (47, 2, 189);
INSERT INTO public."Player" VALUES (48, 2, 175);
INSERT INTO public."Player" VALUES (49, 2, 183);
INSERT INTO public."Player" VALUES (50, 3, 180);
INSERT INTO public."Player" VALUES (51, 3, 182);
INSERT INTO public."Player" VALUES (52, 4, 173);
INSERT INTO public."Player" VALUES (53, 4, 195);
INSERT INTO public."Player" VALUES (54, 1, 193);
INSERT INTO public."Player" VALUES (55, 2, 180);
INSERT INTO public."Player" VALUES (56, 2, 184);
INSERT INTO public."Player" VALUES (57, 2, 191);
INSERT INTO public."Player" VALUES (58, 2, 179);
INSERT INTO public."Player" VALUES (59, 3, 169);
INSERT INTO public."Player" VALUES (60, 3, 185);
INSERT INTO public."Player" VALUES (61, 3, 177);
INSERT INTO public."Player" VALUES (62, 4, 178);
INSERT INTO public."Player" VALUES (63, 4, 194);
INSERT INTO public."Player" VALUES (64, 4, 175);
INSERT INTO public."Player" VALUES (65, 1, 183);
INSERT INTO public."Player" VALUES (66, 2, 179);
INSERT INTO public."Player" VALUES (67, 2, 192);
INSERT INTO public."Player" VALUES (68, 2, 190);
INSERT INTO public."Player" VALUES (69, 2, 188);
INSERT INTO public."Player" VALUES (70, 3, 188);
INSERT INTO public."Player" VALUES (71, 3, 181);
INSERT INTO public."Player" VALUES (72, 3, 178);
INSERT INTO public."Player" VALUES (73, 4, 178);
INSERT INTO public."Player" VALUES (74, 4, 187);
INSERT INTO public."Player" VALUES (75, 4, 178);
INSERT INTO public."Player" VALUES (76, 1, 195);
INSERT INTO public."Player" VALUES (77, 2, 185);
INSERT INTO public."Player" VALUES (78, 2, 183);
INSERT INTO public."Player" VALUES (79, 2, 191);
INSERT INTO public."Player" VALUES (80, 2, 178);
INSERT INTO public."Player" VALUES (81, 3, 195);
INSERT INTO public."Player" VALUES (82, 3, 176);
INSERT INTO public."Player" VALUES (83, 3, 178);
INSERT INTO public."Player" VALUES (84, 4, 187);
INSERT INTO public."Player" VALUES (85, 4, 180);
INSERT INTO public."Player" VALUES (86, 4, 178);
INSERT INTO public."Player" VALUES (87, 1, 188);
INSERT INTO public."Player" VALUES (88, 2, 184);
INSERT INTO public."Player" VALUES (89, 2, 187);
INSERT INTO public."Player" VALUES (90, 2, 185);
INSERT INTO public."Player" VALUES (91, 2, 187);
INSERT INTO public."Player" VALUES (92, 3, 181);
INSERT INTO public."Player" VALUES (93, 3, 186);
INSERT INTO public."Player" VALUES (94, 3, 174);
INSERT INTO public."Player" VALUES (95, 4, 173);
INSERT INTO public."Player" VALUES (96, 4, 170);
INSERT INTO public."Player" VALUES (97, 4, 176);
INSERT INTO public."Player" VALUES (98, 1, 191);
INSERT INTO public."Player" VALUES (99, 2, 180);
INSERT INTO public."Player" VALUES (100, 2, 184);
INSERT INTO public."Player" VALUES (101, 2, 192);
INSERT INTO public."Player" VALUES (102, 2, 175);
INSERT INTO public."Player" VALUES (103, 3, 174);
INSERT INTO public."Player" VALUES (104, 3, 181);
INSERT INTO public."Player" VALUES (105, 3, 179);
INSERT INTO public."Player" VALUES (106, 4, 180);
INSERT INTO public."Player" VALUES (107, 4, 185);
INSERT INTO public."Player" VALUES (108, 4, 176);
INSERT INTO public."Player" VALUES (109, 1, 189);
INSERT INTO public."Player" VALUES (110, 2, 180);
INSERT INTO public."Player" VALUES (111, 2, 186);
INSERT INTO public."Player" VALUES (112, 2, 195);
INSERT INTO public."Player" VALUES (113, 2, 183);
INSERT INTO public."Player" VALUES (114, 3, 177);
INSERT INTO public."Player" VALUES (115, 3, 188);
INSERT INTO public."Player" VALUES (116, 3, 184);
INSERT INTO public."Player" VALUES (117, 4, 184);
INSERT INTO public."Player" VALUES (118, 4, 188);
INSERT INTO public."Player" VALUES (119, 4, 178);
INSERT INTO public."Player" VALUES (120, 1, 186);
INSERT INTO public."Player" VALUES (121, 2, 178);
INSERT INTO public."Player" VALUES (122, 2, 186);
INSERT INTO public."Player" VALUES (123, 2, 187);
INSERT INTO public."Player" VALUES (124, 2, 180);
INSERT INTO public."Player" VALUES (125, 3, 178);
INSERT INTO public."Player" VALUES (126, 3, 180);
INSERT INTO public."Player" VALUES (127, 3, 186);
INSERT INTO public."Player" VALUES (128, 4, 180);
INSERT INTO public."Player" VALUES (129, 4, 186);
INSERT INTO public."Player" VALUES (130, 4, 184);
INSERT INTO public."Player" VALUES (131, 1, 195);
INSERT INTO public."Player" VALUES (132, 2, 183);
INSERT INTO public."Player" VALUES (133, 2, 189);
INSERT INTO public."Player" VALUES (134, 2, 191);
INSERT INTO public."Player" VALUES (135, 2, 183);
INSERT INTO public."Player" VALUES (136, 3, 190);
INSERT INTO public."Player" VALUES (137, 3, 191);
INSERT INTO public."Player" VALUES (138, 3, 185);
INSERT INTO public."Player" VALUES (139, 4, 180);
INSERT INTO public."Player" VALUES (140, 4, 187);
INSERT INTO public."Player" VALUES (141, 4, 185);
INSERT INTO public."Player" VALUES (142, 1, 193);
INSERT INTO public."Player" VALUES (143, 2, 178);
INSERT INTO public."Player" VALUES (144, 2, 188);
INSERT INTO public."Player" VALUES (145, 2, 188);
INSERT INTO public."Player" VALUES (146, 2, 191);
INSERT INTO public."Player" VALUES (147, 3, 184);
INSERT INTO public."Player" VALUES (148, 3, 195);
INSERT INTO public."Player" VALUES (149, 3, 174);
INSERT INTO public."Player" VALUES (150, 4, 169);
INSERT INTO public."Player" VALUES (151, 4, 185);
INSERT INTO public."Player" VALUES (152, 4, 179);
INSERT INTO public."Player" VALUES (153, 1, 188);
INSERT INTO public."Player" VALUES (154, 2, 187);
INSERT INTO public."Player" VALUES (155, 2, 186);
INSERT INTO public."Player" VALUES (156, 2, 196);
INSERT INTO public."Player" VALUES (157, 2, 178);
INSERT INTO public."Player" VALUES (158, 3, 178);
INSERT INTO public."Player" VALUES (159, 3, 174);
INSERT INTO public."Player" VALUES (160, 3, 186);
INSERT INTO public."Player" VALUES (161, 4, 185);
INSERT INTO public."Player" VALUES (162, 4, 186);
INSERT INTO public."Player" VALUES (163, 4, 185);
INSERT INTO public."Player" VALUES (164, 1, 188);
INSERT INTO public."Player" VALUES (165, 2, 188);
INSERT INTO public."Player" VALUES (166, 2, 188);
INSERT INTO public."Player" VALUES (167, 2, 189);
INSERT INTO public."Player" VALUES (168, 2, 190);
INSERT INTO public."Player" VALUES (169, 3, 169);
INSERT INTO public."Player" VALUES (170, 3, 183);
INSERT INTO public."Player" VALUES (171, 3, 174);
INSERT INTO public."Player" VALUES (172, 4, 176);
INSERT INTO public."Player" VALUES (173, 4, 188);
INSERT INTO public."Player" VALUES (174, 4, 173);
INSERT INTO public."Player" VALUES (175, 1, 187);
INSERT INTO public."Player" VALUES (176, 2, 175);
INSERT INTO public."Player" VALUES (177, 2, 192);
INSERT INTO public."Player" VALUES (178, 2, 186);
INSERT INTO public."Player" VALUES (179, 2, 183);
INSERT INTO public."Player" VALUES (180, 3, 179);
INSERT INTO public."Player" VALUES (181, 3, 177);
INSERT INTO public."Player" VALUES (182, 3, 173);
INSERT INTO public."Player" VALUES (183, 4, 176);
INSERT INTO public."Player" VALUES (184, 4, 182);
INSERT INTO public."Player" VALUES (185, 4, 184);
INSERT INTO public."Player" VALUES (186, 1, 191);
INSERT INTO public."Player" VALUES (187, 2, 182);
INSERT INTO public."Player" VALUES (188, 2, 187);
INSERT INTO public."Player" VALUES (189, 2, 185);
INSERT INTO public."Player" VALUES (190, 2, 180);
INSERT INTO public."Player" VALUES (191, 3, 166);
INSERT INTO public."Player" VALUES (192, 3, 177);
INSERT INTO public."Player" VALUES (193, 3, 180);
INSERT INTO public."Player" VALUES (194, 4, 183);
INSERT INTO public."Player" VALUES (195, 4, 185);
INSERT INTO public."Player" VALUES (196, 4, 186);
INSERT INTO public."Player" VALUES (197, 1, 183);
INSERT INTO public."Player" VALUES (198, 2, 188);
INSERT INTO public."Player" VALUES (199, 2, 187);
INSERT INTO public."Player" VALUES (200, 2, 190);
INSERT INTO public."Player" VALUES (201, 2, 175);
INSERT INTO public."Player" VALUES (202, 3, 175);
INSERT INTO public."Player" VALUES (203, 3, 178);
INSERT INTO public."Player" VALUES (204, 3, 183);
INSERT INTO public."Player" VALUES (205, 4, 192);
INSERT INTO public."Player" VALUES (206, 4, 174);
INSERT INTO public."Player" VALUES (207, 4, 189);
INSERT INTO public."Player" VALUES (208, 1, 194);
INSERT INTO public."Player" VALUES (209, 2, 180);
INSERT INTO public."Player" VALUES (210, 2, 189);
INSERT INTO public."Player" VALUES (211, 2, 187);
INSERT INTO public."Player" VALUES (212, 2, 170);
INSERT INTO public."Player" VALUES (213, 3, 165);
INSERT INTO public."Player" VALUES (214, 3, 176);
INSERT INTO public."Player" VALUES (215, 3, 189);
INSERT INTO public."Player" VALUES (216, 4, 178);
INSERT INTO public."Player" VALUES (217, 4, 186);
INSERT INTO public."Player" VALUES (218, 4, 196);
INSERT INTO public."Player" VALUES (219, 1, 192);
INSERT INTO public."Player" VALUES (220, 2, 176);
INSERT INTO public."Player" VALUES (221, 2, 186);
INSERT INTO public."Player" VALUES (222, 2, 184);
INSERT INTO public."Player" VALUES (223, 2, 180);
INSERT INTO public."Player" VALUES (224, 3, 179);
INSERT INTO public."Player" VALUES (225, 3, 174);
INSERT INTO public."Player" VALUES (226, 3, 180);
INSERT INTO public."Player" VALUES (227, 4, 179);
INSERT INTO public."Player" VALUES (228, 4, 193);
INSERT INTO public."Player" VALUES (229, 4, 180);
INSERT INTO public."Player" VALUES (230, 1, 193);
INSERT INTO public."Player" VALUES (231, 2, 172);
INSERT INTO public."Player" VALUES (232, 2, 180);
INSERT INTO public."Player" VALUES (233, 2, 190);
INSERT INTO public."Player" VALUES (234, 2, 178);
INSERT INTO public."Player" VALUES (235, 3, 177);
INSERT INTO public."Player" VALUES (236, 3, 181);
INSERT INTO public."Player" VALUES (237, 3, 179);
INSERT INTO public."Player" VALUES (238, 4, 171);
INSERT INTO public."Player" VALUES (239, 4, 187);
INSERT INTO public."Player" VALUES (240, 4, 189);
INSERT INTO public."Player" VALUES (241, 1, 191);
INSERT INTO public."Player" VALUES (242, 2, 191);
INSERT INTO public."Player" VALUES (243, 2, 191);
INSERT INTO public."Player" VALUES (244, 2, 186);
INSERT INTO public."Player" VALUES (245, 2, 173);
INSERT INTO public."Player" VALUES (246, 3, 180);
INSERT INTO public."Player" VALUES (247, 3, 186);
INSERT INTO public."Player" VALUES (248, 3, 180);
INSERT INTO public."Player" VALUES (249, 4, 178);
INSERT INTO public."Player" VALUES (250, 4, 193);
INSERT INTO public."Player" VALUES (251, 4, 183);
INSERT INTO public."Player" VALUES (252, 1, 197);
INSERT INTO public."Player" VALUES (253, 2, 172);
INSERT INTO public."Player" VALUES (254, 2, 194);
INSERT INTO public."Player" VALUES (255, 2, 195);
INSERT INTO public."Player" VALUES (256, 2, 180);
INSERT INTO public."Player" VALUES (257, 3, 190);
INSERT INTO public."Player" VALUES (258, 3, 176);
INSERT INTO public."Player" VALUES (259, 3, 177);
INSERT INTO public."Player" VALUES (260, 4, 175);
INSERT INTO public."Player" VALUES (261, 4, 192);
INSERT INTO public."Player" VALUES (262, 4, 193);
INSERT INTO public."Player" VALUES (263, 1, 196);
INSERT INTO public."Player" VALUES (264, 2, 183);
INSERT INTO public."Player" VALUES (265, 2, 187);
INSERT INTO public."Player" VALUES (266, 2, 185);
INSERT INTO public."Player" VALUES (267, 2, 179);
INSERT INTO public."Player" VALUES (268, 3, 191);
INSERT INTO public."Player" VALUES (269, 3, 185);
INSERT INTO public."Player" VALUES (270, 3, 171);
INSERT INTO public."Player" VALUES (271, 4, 177);
INSERT INTO public."Player" VALUES (272, 4, 195);
INSERT INTO public."Player" VALUES (273, 4, 173);
INSERT INTO public."Player" VALUES (274, 1, 190);
INSERT INTO public."Player" VALUES (275, 2, 183);
INSERT INTO public."Player" VALUES (276, 2, 192);
INSERT INTO public."Player" VALUES (277, 2, 194);
INSERT INTO public."Player" VALUES (278, 2, 184);
INSERT INTO public."Player" VALUES (279, 3, 170);
INSERT INTO public."Player" VALUES (280, 3, 193);
INSERT INTO public."Player" VALUES (281, 3, 181);
INSERT INTO public."Player" VALUES (282, 4, 171);
INSERT INTO public."Player" VALUES (283, 4, 191);
INSERT INTO public."Player" VALUES (284, 4, 176);
INSERT INTO public."Player" VALUES (285, 1, 189);
INSERT INTO public."Player" VALUES (286, 2, 181);
INSERT INTO public."Player" VALUES (287, 2, 183);
INSERT INTO public."Player" VALUES (288, 2, 188);
INSERT INTO public."Player" VALUES (289, 2, 180);
INSERT INTO public."Player" VALUES (290, 3, 172);
INSERT INTO public."Player" VALUES (291, 3, 174);
INSERT INTO public."Player" VALUES (292, 3, 189);
INSERT INTO public."Player" VALUES (293, 4, 181);
INSERT INTO public."Player" VALUES (294, 4, 178);
INSERT INTO public."Player" VALUES (295, 4, 183);
INSERT INTO public."Player" VALUES (296, 1, 186);
INSERT INTO public."Player" VALUES (297, 2, 186);
INSERT INTO public."Player" VALUES (298, 2, 189);
INSERT INTO public."Player" VALUES (299, 2, 189);
INSERT INTO public."Player" VALUES (300, 2, 181);
INSERT INTO public."Player" VALUES (301, 3, 177);
INSERT INTO public."Player" VALUES (302, 3, 187);
INSERT INTO public."Player" VALUES (303, 3, 185);
INSERT INTO public."Player" VALUES (304, 4, 175);
INSERT INTO public."Player" VALUES (305, 4, 193);
INSERT INTO public."Player" VALUES (306, 4, 168);
INSERT INTO public."Player" VALUES (307, 1, 196);
INSERT INTO public."Player" VALUES (308, 2, 175);
INSERT INTO public."Player" VALUES (309, 2, 186);
INSERT INTO public."Player" VALUES (310, 2, 192);
INSERT INTO public."Player" VALUES (311, 2, 171);
INSERT INTO public."Player" VALUES (312, 3, 185);
INSERT INTO public."Player" VALUES (313, 3, 185);
INSERT INTO public."Player" VALUES (314, 3, 185);
INSERT INTO public."Player" VALUES (315, 4, 186);
INSERT INTO public."Player" VALUES (316, 4, 185);
INSERT INTO public."Player" VALUES (317, 4, 192);
INSERT INTO public."Player" VALUES (318, 1, 192);
INSERT INTO public."Player" VALUES (319, 2, 178);
INSERT INTO public."Player" VALUES (320, 2, 186);
INSERT INTO public."Player" VALUES (321, 2, 188);
INSERT INTO public."Player" VALUES (322, 2, 184);
INSERT INTO public."Player" VALUES (323, 3, 184);
INSERT INTO public."Player" VALUES (324, 3, 178);
INSERT INTO public."Player" VALUES (325, 3, 176);
INSERT INTO public."Player" VALUES (326, 4, 174);
INSERT INTO public."Player" VALUES (327, 4, 176);
INSERT INTO public."Player" VALUES (328, 4, 177);
INSERT INTO public."Player" VALUES (329, 1, 200);
INSERT INTO public."Player" VALUES (330, 2, 180);
INSERT INTO public."Player" VALUES (331, 2, 186);
INSERT INTO public."Player" VALUES (332, 2, 197);
INSERT INTO public."Player" VALUES (333, 2, 186);
INSERT INTO public."Player" VALUES (334, 3, 188);
INSERT INTO public."Player" VALUES (335, 3, 182);
INSERT INTO public."Player" VALUES (336, 3, 186);
INSERT INTO public."Player" VALUES (337, 4, 175);
INSERT INTO public."Player" VALUES (338, 4, 178);
INSERT INTO public."Player" VALUES (339, 4, 176);
INSERT INTO public."Player" VALUES (340, 1, 189);
INSERT INTO public."Player" VALUES (341, 2, 171);
INSERT INTO public."Player" VALUES (342, 2, 190);
INSERT INTO public."Player" VALUES (343, 2, 192);
INSERT INTO public."Player" VALUES (344, 2, 171);
INSERT INTO public."Player" VALUES (345, 3, 185);
INSERT INTO public."Player" VALUES (346, 3, 186);
INSERT INTO public."Player" VALUES (347, 3, 186);
INSERT INTO public."Player" VALUES (348, 4, 182);
INSERT INTO public."Player" VALUES (349, 4, 189);
INSERT INTO public."Player" VALUES (350, 4, 177);
INSERT INTO public."Player" VALUES (351, 1, 190);
INSERT INTO public."Player" VALUES (352, 2, 177);
INSERT INTO public."Player" VALUES (353, 2, 187);
INSERT INTO public."Player" VALUES (354, 2, 189);
INSERT INTO public."Player" VALUES (355, 2, 177);
INSERT INTO public."Player" VALUES (356, 3, 190);
INSERT INTO public."Player" VALUES (357, 3, 180);
INSERT INTO public."Player" VALUES (358, 3, 178);
INSERT INTO public."Player" VALUES (359, 4, 175);
INSERT INTO public."Player" VALUES (360, 4, 185);
INSERT INTO public."Player" VALUES (361, 4, 178);
INSERT INTO public."Player" VALUES (362, 1, 186);
INSERT INTO public."Player" VALUES (363, 2, 172);
INSERT INTO public."Player" VALUES (364, 2, 184);
INSERT INTO public."Player" VALUES (365, 2, 182);
INSERT INTO public."Player" VALUES (366, 2, 179);
INSERT INTO public."Player" VALUES (367, 3, 187);
INSERT INTO public."Player" VALUES (368, 3, 176);
INSERT INTO public."Player" VALUES (369, 3, 177);
INSERT INTO public."Player" VALUES (370, 4, 184);
INSERT INTO public."Player" VALUES (371, 4, 181);
INSERT INTO public."Player" VALUES (372, 4, 176);
INSERT INTO public."Player" VALUES (373, 1, 192);
INSERT INTO public."Player" VALUES (374, 2, 177);
INSERT INTO public."Player" VALUES (375, 2, 180);
INSERT INTO public."Player" VALUES (376, 2, 187);
INSERT INTO public."Player" VALUES (377, 2, 175);
INSERT INTO public."Player" VALUES (378, 3, 169);
INSERT INTO public."Player" VALUES (379, 3, 174);
INSERT INTO public."Player" VALUES (380, 3, 189);
INSERT INTO public."Player" VALUES (381, 4, 185);
INSERT INTO public."Player" VALUES (382, 4, 199);
INSERT INTO public."Player" VALUES (383, 4, 187);
INSERT INTO public."Player" VALUES (384, 1, 189);
INSERT INTO public."Player" VALUES (385, 2, 176);
INSERT INTO public."Player" VALUES (386, 2, 185);
INSERT INTO public."Player" VALUES (387, 2, 188);
INSERT INTO public."Player" VALUES (388, 2, 187);
INSERT INTO public."Player" VALUES (389, 3, 180);
INSERT INTO public."Player" VALUES (390, 3, 189);
INSERT INTO public."Player" VALUES (391, 3, 183);
INSERT INTO public."Player" VALUES (392, 4, 176);
INSERT INTO public."Player" VALUES (393, 4, 185);
INSERT INTO public."Player" VALUES (394, 4, 179);
INSERT INTO public."Player" VALUES (395, 1, 191);
INSERT INTO public."Player" VALUES (396, 2, 183);
INSERT INTO public."Player" VALUES (397, 2, 190);
INSERT INTO public."Player" VALUES (398, 2, 185);
INSERT INTO public."Player" VALUES (399, 2, 179);
INSERT INTO public."Player" VALUES (400, 3, 185);
INSERT INTO public."Player" VALUES (401, 3, 177);
INSERT INTO public."Player" VALUES (402, 3, 173);
INSERT INTO public."Player" VALUES (403, 4, 184);
INSERT INTO public."Player" VALUES (404, 4, 185);
INSERT INTO public."Player" VALUES (405, 4, 172);
INSERT INTO public."Player" VALUES (406, 1, 193);
INSERT INTO public."Player" VALUES (407, 2, 190);
INSERT INTO public."Player" VALUES (408, 2, 195);
INSERT INTO public."Player" VALUES (409, 2, 188);
INSERT INTO public."Player" VALUES (410, 2, 180);
INSERT INTO public."Player" VALUES (411, 3, 183);
INSERT INTO public."Player" VALUES (412, 3, 191);
INSERT INTO public."Player" VALUES (413, 3, 180);
INSERT INTO public."Player" VALUES (414, 4, 185);
INSERT INTO public."Player" VALUES (415, 4, 179);
INSERT INTO public."Player" VALUES (416, 4, 181);
INSERT INTO public."Player" VALUES (417, 1, 189);
INSERT INTO public."Player" VALUES (418, 2, 183);
INSERT INTO public."Player" VALUES (419, 2, 188);
INSERT INTO public."Player" VALUES (420, 2, 186);
INSERT INTO public."Player" VALUES (421, 2, 179);
INSERT INTO public."Player" VALUES (422, 3, 182);
INSERT INTO public."Player" VALUES (423, 3, 190);
INSERT INTO public."Player" VALUES (424, 3, 184);
INSERT INTO public."Player" VALUES (425, 4, 179);
INSERT INTO public."Player" VALUES (426, 4, 187);
INSERT INTO public."Player" VALUES (427, 4, 173);
INSERT INTO public."Player" VALUES (428, 1, 192);
INSERT INTO public."Player" VALUES (429, 2, 187);
INSERT INTO public."Player" VALUES (430, 2, 190);
INSERT INTO public."Player" VALUES (431, 2, 190);
INSERT INTO public."Player" VALUES (432, 2, 186);
INSERT INTO public."Player" VALUES (433, 3, 182);
INSERT INTO public."Player" VALUES (434, 3, 188);
INSERT INTO public."Player" VALUES (435, 3, 189);
INSERT INTO public."Player" VALUES (436, 4, 183);
INSERT INTO public."Player" VALUES (437, 4, 178);
INSERT INTO public."Player" VALUES (438, 4, 180);
INSERT INTO public."Player" VALUES (458, 1, 198);
INSERT INTO public."Player" VALUES (459, 2, 190);
INSERT INTO public."Player" VALUES (460, 3, 181);
INSERT INTO public."Player" VALUES (461, 3, 185);
INSERT INTO public."Player" VALUES (462, 4, 193);
INSERT INTO public."Player" VALUES (463, 1, 188);
INSERT INTO public."Player" VALUES (464, 2, 195);
INSERT INTO public."Player" VALUES (465, 3, 180);
INSERT INTO public."Player" VALUES (466, 3, 179);
INSERT INTO public."Player" VALUES (467, 4, 183);
INSERT INTO public."Player" VALUES (468, 1, 188);
INSERT INTO public."Player" VALUES (469, 2, 186);
INSERT INTO public."Player" VALUES (470, 3, 189);
INSERT INTO public."Player" VALUES (471, 3, 176);
INSERT INTO public."Player" VALUES (472, 4, 172);
INSERT INTO public."Player" VALUES (473, 1, 194);
INSERT INTO public."Player" VALUES (474, 2, 196);
INSERT INTO public."Player" VALUES (475, 3, 184);
INSERT INTO public."Player" VALUES (476, 3, 186);
INSERT INTO public."Player" VALUES (477, 4, 176);
INSERT INTO public."Player" VALUES (478, 1, 191);
INSERT INTO public."Player" VALUES (479, 2, 175);
INSERT INTO public."Player" VALUES (480, 3, 182);
INSERT INTO public."Player" VALUES (481, 3, 176);
INSERT INTO public."Player" VALUES (482, 4, 195);
INSERT INTO public."Player" VALUES (483, 1, 195);
INSERT INTO public."Player" VALUES (484, 2, 182);
INSERT INTO public."Player" VALUES (485, 3, 173);
INSERT INTO public."Player" VALUES (486, 3, 174);
INSERT INTO public."Player" VALUES (487, 4, 184);
INSERT INTO public."Player" VALUES (488, 1, 190);
INSERT INTO public."Player" VALUES (489, 2, 190);
INSERT INTO public."Player" VALUES (490, 3, 189);
INSERT INTO public."Player" VALUES (491, 3, 176);
INSERT INTO public."Player" VALUES (492, 4, 176);
INSERT INTO public."Player" VALUES (493, 1, 190);
INSERT INTO public."Player" VALUES (494, 2, 190);
INSERT INTO public."Player" VALUES (495, 3, 178);
INSERT INTO public."Player" VALUES (496, 3, 179);
INSERT INTO public."Player" VALUES (497, 4, 185);
INSERT INTO public."Player" VALUES (498, 1, 195);
INSERT INTO public."Player" VALUES (499, 2, 195);
INSERT INTO public."Player" VALUES (500, 3, 178);
INSERT INTO public."Player" VALUES (501, 3, 181);
INSERT INTO public."Player" VALUES (502, 4, 173);
INSERT INTO public."Player" VALUES (503, 1, 187);
INSERT INTO public."Player" VALUES (504, 2, 188);
INSERT INTO public."Player" VALUES (505, 3, 185);
INSERT INTO public."Player" VALUES (506, 3, 184);
INSERT INTO public."Player" VALUES (507, 4, 196);
INSERT INTO public."Player" VALUES (508, 1, 185);
INSERT INTO public."Player" VALUES (509, 2, 185);
INSERT INTO public."Player" VALUES (510, 3, 178);
INSERT INTO public."Player" VALUES (511, 3, 174);
INSERT INTO public."Player" VALUES (512, 4, 189);
INSERT INTO public."Player" VALUES (513, 1, 193);
INSERT INTO public."Player" VALUES (514, 2, 185);
INSERT INTO public."Player" VALUES (515, 3, 185);
INSERT INTO public."Player" VALUES (516, 3, 174);
INSERT INTO public."Player" VALUES (517, 4, 185);
INSERT INTO public."Player" VALUES (518, 1, 188);
INSERT INTO public."Player" VALUES (519, 2, 183);
INSERT INTO public."Player" VALUES (520, 3, 191);
INSERT INTO public."Player" VALUES (521, 3, 189);
INSERT INTO public."Player" VALUES (522, 4, 184);
INSERT INTO public."Player" VALUES (523, 1, 187);
INSERT INTO public."Player" VALUES (524, 2, 185);
INSERT INTO public."Player" VALUES (525, 3, 184);
INSERT INTO public."Player" VALUES (526, 3, 173);
INSERT INTO public."Player" VALUES (527, 4, 181);
INSERT INTO public."Player" VALUES (528, 1, 191);
INSERT INTO public."Player" VALUES (529, 2, 189);
INSERT INTO public."Player" VALUES (530, 3, 178);
INSERT INTO public."Player" VALUES (531, 3, 180);
INSERT INTO public."Player" VALUES (532, 4, 191);
INSERT INTO public."Player" VALUES (533, 1, 183);
INSERT INTO public."Player" VALUES (534, 2, 185);
INSERT INTO public."Player" VALUES (535, 3, 178);
INSERT INTO public."Player" VALUES (536, 3, 184);
INSERT INTO public."Player" VALUES (537, 4, 177);
INSERT INTO public."Player" VALUES (538, 1, 191);
INSERT INTO public."Player" VALUES (539, 2, 189);
INSERT INTO public."Player" VALUES (540, 3, 180);
INSERT INTO public."Player" VALUES (541, 3, 191);
INSERT INTO public."Player" VALUES (542, 4, 185);
INSERT INTO public."Player" VALUES (543, 1, 183);
INSERT INTO public."Player" VALUES (544, 2, 182);
INSERT INTO public."Player" VALUES (545, 3, 184);
INSERT INTO public."Player" VALUES (546, 3, 176);
INSERT INTO public."Player" VALUES (547, 4, 187);
INSERT INTO public."Player" VALUES (548, 1, 186);
INSERT INTO public."Player" VALUES (549, 2, 184);
INSERT INTO public."Player" VALUES (550, 3, 187);
INSERT INTO public."Player" VALUES (551, 3, 185);
INSERT INTO public."Player" VALUES (552, 4, 181);
INSERT INTO public."Player" VALUES (553, 1, 193);
INSERT INTO public."Player" VALUES (554, 2, 181);
INSERT INTO public."Player" VALUES (555, 3, 186);
INSERT INTO public."Player" VALUES (556, 3, 185);
INSERT INTO public."Player" VALUES (557, 4, 190);
INSERT INTO public."Player" VALUES (558, 1, 197);
INSERT INTO public."Player" VALUES (559, 2, 188);
INSERT INTO public."Player" VALUES (560, 3, 173);
INSERT INTO public."Player" VALUES (561, 3, 188);
INSERT INTO public."Player" VALUES (562, 4, 183);
INSERT INTO public."Player" VALUES (563, 1, 202);
INSERT INTO public."Player" VALUES (564, 2, 188);
INSERT INTO public."Player" VALUES (565, 3, 184);
INSERT INTO public."Player" VALUES (566, 3, 170);
INSERT INTO public."Player" VALUES (567, 4, 179);
INSERT INTO public."Player" VALUES (568, 1, 192);
INSERT INTO public."Player" VALUES (569, 2, 189);
INSERT INTO public."Player" VALUES (570, 3, 178);
INSERT INTO public."Player" VALUES (571, 3, 174);
INSERT INTO public."Player" VALUES (572, 4, 186);
INSERT INTO public."Player" VALUES (573, 1, 183);
INSERT INTO public."Player" VALUES (574, 2, 186);
INSERT INTO public."Player" VALUES (575, 3, 178);
INSERT INTO public."Player" VALUES (576, 3, 188);
INSERT INTO public."Player" VALUES (577, 4, 174);
INSERT INTO public."Player" VALUES (578, 1, 187);
INSERT INTO public."Player" VALUES (579, 2, 184);
INSERT INTO public."Player" VALUES (580, 3, 186);
INSERT INTO public."Player" VALUES (581, 3, 185);
INSERT INTO public."Player" VALUES (582, 4, 183);
INSERT INTO public."Player" VALUES (583, 1, 189);
INSERT INTO public."Player" VALUES (584, 2, 184);
INSERT INTO public."Player" VALUES (585, 3, 177);
INSERT INTO public."Player" VALUES (586, 3, 188);
INSERT INTO public."Player" VALUES (587, 4, 182);
INSERT INTO public."Player" VALUES (588, 1, 191);
INSERT INTO public."Player" VALUES (589, 2, 190);
INSERT INTO public."Player" VALUES (590, 3, 182);
INSERT INTO public."Player" VALUES (591, 3, 179);
INSERT INTO public."Player" VALUES (592, 4, 174);
INSERT INTO public."Player" VALUES (593, 1, 195);
INSERT INTO public."Player" VALUES (594, 2, 184);
INSERT INTO public."Player" VALUES (595, 3, 185);
INSERT INTO public."Player" VALUES (596, 3, 180);
INSERT INTO public."Player" VALUES (597, 4, 188);
INSERT INTO public."Player" VALUES (598, 1, 189);
INSERT INTO public."Player" VALUES (599, 2, 176);
INSERT INTO public."Player" VALUES (600, 3, 178);
INSERT INTO public."Player" VALUES (601, 3, 169);
INSERT INTO public."Player" VALUES (602, 4, 175);
INSERT INTO public."Player" VALUES (603, 1, 191);
INSERT INTO public."Player" VALUES (604, 2, 179);
INSERT INTO public."Player" VALUES (605, 3, 175);
INSERT INTO public."Player" VALUES (606, 3, 182);
INSERT INTO public."Player" VALUES (607, 4, 183);
INSERT INTO public."Player" VALUES (608, 1, 190);
INSERT INTO public."Player" VALUES (609, 2, 190);
INSERT INTO public."Player" VALUES (610, 3, 176);
INSERT INTO public."Player" VALUES (611, 3, 169);
INSERT INTO public."Player" VALUES (612, 4, 168);
INSERT INTO public."Player" VALUES (613, 1, 186);
INSERT INTO public."Player" VALUES (614, 2, 181);
INSERT INTO public."Player" VALUES (615, 3, 186);
INSERT INTO public."Player" VALUES (616, 3, 180);
INSERT INTO public."Player" VALUES (617, 4, 178);
INSERT INTO public."Player" VALUES (618, 1, 192);
INSERT INTO public."Player" VALUES (619, 2, 191);
INSERT INTO public."Player" VALUES (620, 3, 178);
INSERT INTO public."Player" VALUES (621, 3, 176);
INSERT INTO public."Player" VALUES (622, 4, 187);
INSERT INTO public."Player" VALUES (623, 1, 190);
INSERT INTO public."Player" VALUES (624, 2, 189);
INSERT INTO public."Player" VALUES (625, 3, 190);
INSERT INTO public."Player" VALUES (626, 3, 186);
INSERT INTO public."Player" VALUES (627, 4, 185);
INSERT INTO public."Player" VALUES (628, 1, 186);
INSERT INTO public."Player" VALUES (629, 2, 189);
INSERT INTO public."Player" VALUES (630, 3, 182);
INSERT INTO public."Player" VALUES (631, 3, 181);
INSERT INTO public."Player" VALUES (632, 4, 184);
INSERT INTO public."Player" VALUES (633, 1, 185);
INSERT INTO public."Player" VALUES (634, 2, 191);
INSERT INTO public."Player" VALUES (635, 3, 171);
INSERT INTO public."Player" VALUES (636, 3, 185);
INSERT INTO public."Player" VALUES (637, 4, 176);
INSERT INTO public."Player" VALUES (638, 1, 176);

INSERT INTO public."Position" VALUES (1, 'Goalkeeper');
INSERT INTO public."Position" VALUES (2, 'Defender');
INSERT INTO public."Position" VALUES (3, 'Midfielder');
INSERT INTO public."Position" VALUES (4, 'Forward');

INSERT INTO public."Referee" VALUES (439, 'Elite', 2011);
INSERT INTO public."Referee" VALUES (440, 'Elite', 2010);
INSERT INTO public."Referee" VALUES (441, 'Elite', 2017);
INSERT INTO public."Referee" VALUES (442, 'Elite', 2010);
INSERT INTO public."Referee" VALUES (443, 'Elite', 2012);
INSERT INTO public."Referee" VALUES (444, 'Elite', 2013);
INSERT INTO public."Referee" VALUES (445, 'Elite', 2012);
INSERT INTO public."Referee" VALUES (446, 'Elite', 2015);
INSERT INTO public."Referee" VALUES (447, 'Elite', 2011);
INSERT INTO public."Referee" VALUES (448, 'Elite', 2019);
INSERT INTO public."Referee" VALUES (449, 'Elite', 2014);
INSERT INTO public."Referee" VALUES (450, 'Elite', 2014);
INSERT INTO public."Referee" VALUES (451, 'Elite', 2017);
INSERT INTO public."Referee" VALUES (452, 'Elite', 2010);
INSERT INTO public."Referee" VALUES (453, 'Elite', 2016);
INSERT INTO public."Referee" VALUES (454, 'Elite', 2017);
INSERT INTO public."Referee" VALUES (455, 'Elite', 2017);
INSERT INTO public."Referee" VALUES (456, 'Elite', 2016);

INSERT INTO public."Season" VALUES (4, '2020-2021', false);
INSERT INTO public."Season" VALUES (5, '2021-2022', false);
INSERT INTO public."Season" VALUES (6, '2022-2023', false);
INSERT INTO public."Season" VALUES (7, '2023-2024', false);
INSERT INTO public."Season" VALUES (8, '2024-2025', false);
INSERT INTO public."Season" VALUES (9, '2027-2028', false);
INSERT INTO public."Season" VALUES (12, '2019-2020', false);
INSERT INTO public."Season" VALUES (2, '2025-2026', false);
INSERT INTO public."Season" VALUES (1, '2026-2027', false);

INSERT INTO public."SeasonPlayer" VALUES (1, 1, 2, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 8, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 45, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 46, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 47, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 48, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 49, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 50, 37);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 51, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 52, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 53, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 54, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 55, 12);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 56, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 57, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 58, 29);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 59, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 60, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 61, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 62, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 63, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 64, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 65, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 66, 12);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 67, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 68, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 69, 33);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 70, 41);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 71, 36);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 72, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 73, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 74, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 75, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 76, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 77, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 78, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 79, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 80, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 81, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 82, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 83, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 84, 27);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 85, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 86, 31);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 87, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 88, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 89, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 90, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 91, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 92, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 93, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 94, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 95, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 96, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 97, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 98, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 99, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 100, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 101, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 102, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 103, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 104, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 105, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 106, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 107, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 108, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 109, 40);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 110, 27);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 111, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 112, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 113, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 114, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 115, 45);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 116, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 117, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 118, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 119, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 120, 12);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 121, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 122, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 123, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 124, 15);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 125, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 126, 26);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 127, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 128, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 129, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 130, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 131, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 132, 26);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 133, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 134, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 135, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 136, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 137, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 138, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 139, 27);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 140, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 141, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 142, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 143, 65);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 144, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 145, 44);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 146, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 147, 15);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 148, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 149, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 150, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 151, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 152, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 153, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 154, 77);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 155, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 156, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 157, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 158, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 159, 33);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 160, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 161, 38);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 162, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 163, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 164, 40);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 165, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 166, 37);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 167, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 168, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 169, 35);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 170, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 171, 53);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 172, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 173, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 174, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 175, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 176, 26);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 177, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 178, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 179, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 180, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 181, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 182, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 183, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 184, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 185, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 186, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 187, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 188, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 189, 42);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 190, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 191, 34);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 192, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 193, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 194, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 195, 45);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 196, 53);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 197, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 198, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 199, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 200, 95);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 201, 32);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 202, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 203, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 204, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 205, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 206, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 207, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 208, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 209, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 210, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 211, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 212, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 213, 30);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 214, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 215, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 216, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 217, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 218, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 219, 26);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 220, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 221, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 222, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 223, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 224, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 225, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 226, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 227, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 228, 40);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 229, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 230, 40);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 231, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 232, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 233, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 234, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 235, 28);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 236, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 237, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 238, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 239, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 240, 29);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 241, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 242, 12);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 243, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 244, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 245, 15);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 246, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 247, 32);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 248, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 249, 27);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 250, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 251, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 252, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 253, 30);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 254, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 255, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 256, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 257, 38);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 258, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 259, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 260, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 261, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 262, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 263, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 264, 27);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 265, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 266, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 267, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 268, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 269, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 270, 47);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 271, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 272, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 273, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 274, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 275, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 276, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 277, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 278, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 279, 68);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 280, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 281, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 282, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 283, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 284, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 285, 30);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 286, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 287, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 288, 51);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 289, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 290, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 291, 87);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 292, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 293, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 294, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 295, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 296, 99);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 297, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 298, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 299, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 300, 74);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 301, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 302, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 303, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 304, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 305, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 306, 86);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 307, 32);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 308, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 309, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 310, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 311, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 312, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 313, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 314, 34);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 315, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 316, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 317, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 318, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 319, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 320, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 321, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 322, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 323, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 324, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 325, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 326, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 327, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 328, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 329, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 330, 12);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 331, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 332, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 333, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 334, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 335, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 336, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 337, 15);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 338, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 339, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 340, 99);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 341, 43);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 342, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 343, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 344, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 345, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 346, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 347, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 348, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 349, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 350, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 351, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 352, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 353, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 354, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 355, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 356, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 357, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 358, 70);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 359, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 360, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 361, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 362, 31);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 363, 26);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 364, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 365, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 366, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 367, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 368, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 369, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 370, 30);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 371, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 372, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 373, 36);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 374, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 375, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 376, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 377, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 378, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 379, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 380, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 381, 26);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 382, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 383, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 384, 71);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 385, 28);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 386, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 387, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 388, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 389, 88);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 390, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 391, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 392, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 393, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 394, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 395, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 396, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 397, 26);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 398, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 399, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 400, 42);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 401, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 402, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 403, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 404, 97);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 405, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 406, 33);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 407, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 408, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 409, 29);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 410, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 411, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 412, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 413, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 414, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 415, 26);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 416, 27);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 417, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 418, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 419, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 420, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 421, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 422, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 423, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 424, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 425, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 426, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 427, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 428, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 429, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 430, 12);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 431, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 432, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 433, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 434, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 435, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 436, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 437, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 438, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 458, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 459, 15);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 460, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 461, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 1, 462, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 463, 91);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 464, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 465, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 466, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 467, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 468, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 469, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 470, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 471, 53);
INSERT INTO public."SeasonPlayer" VALUES (1, 3, 472, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 473, 40);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 474, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 475, 44);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 476, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 4, 477, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 478, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 479, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 480, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 481, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 5, 482, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 483, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 484, 24);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 485, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 486, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 6, 487, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 488, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 489, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 490, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 491, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 7, 492, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 493, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 494, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 495, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 496, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 8, 497, 21);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 498, 33);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 499, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 500, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 501, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 9, 502, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 503, 29);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 504, 58);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 505, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 506, 62);
INSERT INTO public."SeasonPlayer" VALUES (1, 10, 507, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 508, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 509, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 510, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 511, 80);
INSERT INTO public."SeasonPlayer" VALUES (1, 11, 512, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 513, 70);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 514, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 515, 34);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 516, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 12, 517, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 518, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 519, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 520, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 521, 40);
INSERT INTO public."SeasonPlayer" VALUES (1, 13, 522, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 523, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 524, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 525, 99);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 526, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 14, 527, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 528, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 529, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 530, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 531, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 15, 532, 94);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 533, 28);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 534, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 535, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 536, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 16, 537, 29);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 538, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 539, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 540, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 541, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 17, 542, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 543, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 544, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 545, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 546, 15);
INSERT INTO public."SeasonPlayer" VALUES (1, 18, 547, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 548, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 549, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 550, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 551, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 19, 552, 29);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 553, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 554, 12);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 555, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 556, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 20, 557, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 558, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 559, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 560, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 561, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 21, 562, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 563, 32);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 564, 31);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 565, 99);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 566, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 22, 567, 70);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 568, 39);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 569, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 570, 33);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 571, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 23, 572, 29);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 573, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 574, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 575, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 576, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 24, 577, 17);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 578, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 579, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 580, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 581, 10);
INSERT INTO public."SeasonPlayer" VALUES (1, 25, 582, 27);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 583, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 584, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 585, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 586, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 26, 587, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 588, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 589, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 590, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 591, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 27, 592, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 593, 32);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 594, 22);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 595, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 596, 61);
INSERT INTO public."SeasonPlayer" VALUES (1, 28, 597, 11);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 598, 55);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 599, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 600, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 601, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 29, 602, 7);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 603, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 604, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 605, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 606, 29);
INSERT INTO public."SeasonPlayer" VALUES (1, 30, 607, 2);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 608, 31);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 609, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 610, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 611, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 31, 612, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 613, 31);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 614, 12);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 615, 33);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 616, 8);
INSERT INTO public."SeasonPlayer" VALUES (1, 32, 617, 18);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 618, 12);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 619, 6);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 620, 14);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 621, 23);
INSERT INTO public."SeasonPlayer" VALUES (1, 33, 622, 89);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 623, 1);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 624, 3);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 625, 30);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 626, 28);
INSERT INTO public."SeasonPlayer" VALUES (1, 34, 627, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 628, 13);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 629, 5);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 630, 26);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 631, 19);
INSERT INTO public."SeasonPlayer" VALUES (1, 35, 632, 29);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 633, 25);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 634, 4);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 635, 20);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 636, 16);
INSERT INTO public."SeasonPlayer" VALUES (1, 36, 637, 9);
INSERT INTO public."SeasonPlayer" VALUES (1, 2, 638, 28);

INSERT INTO public."SeasonTeam" VALUES (1, 1);
INSERT INTO public."SeasonTeam" VALUES (1, 2);
INSERT INTO public."SeasonTeam" VALUES (1, 3);
INSERT INTO public."SeasonTeam" VALUES (1, 4);
INSERT INTO public."SeasonTeam" VALUES (1, 5);
INSERT INTO public."SeasonTeam" VALUES (1, 6);
INSERT INTO public."SeasonTeam" VALUES (1, 7);
INSERT INTO public."SeasonTeam" VALUES (1, 8);
INSERT INTO public."SeasonTeam" VALUES (1, 9);
INSERT INTO public."SeasonTeam" VALUES (1, 10);
INSERT INTO public."SeasonTeam" VALUES (1, 11);
INSERT INTO public."SeasonTeam" VALUES (1, 12);
INSERT INTO public."SeasonTeam" VALUES (1, 13);
INSERT INTO public."SeasonTeam" VALUES (1, 14);
INSERT INTO public."SeasonTeam" VALUES (1, 15);
INSERT INTO public."SeasonTeam" VALUES (1, 16);
INSERT INTO public."SeasonTeam" VALUES (1, 17);
INSERT INTO public."SeasonTeam" VALUES (1, 18);
INSERT INTO public."SeasonTeam" VALUES (1, 19);
INSERT INTO public."SeasonTeam" VALUES (1, 20);
INSERT INTO public."SeasonTeam" VALUES (1, 21);
INSERT INTO public."SeasonTeam" VALUES (1, 22);
INSERT INTO public."SeasonTeam" VALUES (1, 23);
INSERT INTO public."SeasonTeam" VALUES (1, 24);
INSERT INTO public."SeasonTeam" VALUES (1, 25);
INSERT INTO public."SeasonTeam" VALUES (1, 26);
INSERT INTO public."SeasonTeam" VALUES (1, 27);
INSERT INTO public."SeasonTeam" VALUES (1, 28);
INSERT INTO public."SeasonTeam" VALUES (1, 29);
INSERT INTO public."SeasonTeam" VALUES (1, 30);
INSERT INTO public."SeasonTeam" VALUES (1, 31);
INSERT INTO public."SeasonTeam" VALUES (1, 32);
INSERT INTO public."SeasonTeam" VALUES (1, 33);
INSERT INTO public."SeasonTeam" VALUES (1, 34);
INSERT INTO public."SeasonTeam" VALUES (1, 35);
INSERT INTO public."SeasonTeam" VALUES (1, 36);
INSERT INTO public."SeasonTeam" VALUES (2, 36);

INSERT INTO public."Stadium" VALUES (1, 'Old Trafford', 74158, 14);
INSERT INTO public."Stadium" VALUES (2, 'OPAP Arena', 33000, 22);
INSERT INTO public."Stadium" VALUES (3, 'Emirates Stadium', 60383, 14);
INSERT INTO public."Stadium" VALUES (4, 'Villa Park', 42824, 14);
INSERT INTO public."Stadium" VALUES (5, 'Riyadh Air Metropolitano', 70460, 50);
INSERT INTO public."Stadium" VALUES (6, 'Spotify Camp Nou', 55926, 50);
INSERT INTO public."Stadium" VALUES (7, 'Allianz Arena', 75024, 20);
INSERT INTO public."Stadium" VALUES (8, 'Aspmyra Stadion', 8270, 39);
INSERT INTO public."Stadium" VALUES (9, 'Signal Iduna Park', 81365, 20);
INSERT INTO public."Stadium" VALUES (10, 'Jan Breydelstadion', 29062, 7);
INSERT INTO public."Stadium" VALUES (11, 'Stadio Giuseppe Sinigaglia', 13602, 26);
INSERT INTO public."Stadium" VALUES (12, 'Chobani Stadium', 47834, 53);
INSERT INTO public."Stadium" VALUES (13, 'De Kuip', 51117, 36);
INSERT INTO public."Stadium" VALUES (14, 'RAMS Park', 53798, 53);
INSERT INTO public."Stadium" VALUES (15, 'San Siro', 80018, 26);
INSERT INTO public."Stadium" VALUES (16, 'Raiffeisen Arena', 19080, 4);
INSERT INTO public."Stadium" VALUES (17, 'Red Bull Arena', 47800, 20);
INSERT INTO public."Stadium" VALUES (18, 'Stade Bollaert-Delelis', 41233, 18);
INSERT INTO public."Stadium" VALUES (19, 'Decathlon Arena - Stade Pierre-Mauroy', 50083, 18);
INSERT INTO public."Stadium" VALUES (20, 'Anfield', 61276, 14);
INSERT INTO public."Stadium" VALUES (21, 'Etihad Stadium', 55097, 14);
INSERT INTO public."Stadium" VALUES (22, 'Stadio Diego Armando Maradona', 60240, 26);
INSERT INTO public."Stadium" VALUES (23, 'Parc des Princes', 47929, 18);
INSERT INTO public."Stadium" VALUES (24, 'Estádio do Dragão', 50033, 41);
INSERT INTO public."Stadium" VALUES (25, 'Philips Stadion', 36500, 36);
INSERT INTO public."Stadium" VALUES (26, 'Estadio La Cartuja', 72000, 50);
INSERT INTO public."Stadium" VALUES (27, 'Santiago Bernabéu', 85454, 50);
INSERT INTO public."Stadium" VALUES (28, 'Stadio Olimpico', 68530, 26);
INSERT INTO public."Stadium" VALUES (29, 'Bank Respublika Arena', 13000, 5);
INSERT INTO public."Stadium" VALUES (30, 'Arena Lviv', 34915, 54);
INSERT INTO public."Stadium" VALUES (31, 'Fortuna Arena', 21000, 12);
INSERT INTO public."Stadium" VALUES (32, 'Tehelné pole', 30000, 48);
INSERT INTO public."Stadium" VALUES (33, 'Estádio José Alvalade', 50466, 41);
INSERT INTO public."Stadium" VALUES (34, 'MHPArena', 60469, 20);
INSERT INTO public."Stadium" VALUES (35, 'Lyse Arena', 16508, 39);
INSERT INTO public."Stadium" VALUES (36, 'Estadio de la Cerámica', 24500, 50);

INSERT INTO public."Stage" VALUES (1, 'Qualifying Round');
INSERT INTO public."Stage" VALUES (2, 'League Phase');
INSERT INTO public."Stage" VALUES (3, 'Knockout');
INSERT INTO public."Stage" VALUES (4, 'Final');

INSERT INTO public."Team" VALUES (1, 'Manchester United', 1, 14);
INSERT INTO public."Team" VALUES (3, 'Arsenal', 3, 14);
INSERT INTO public."Team" VALUES (4, 'Aston Villa', 4, 14);
INSERT INTO public."Team" VALUES (5, 'Atlético de Madrid', 5, 50);
INSERT INTO public."Team" VALUES (6, 'Barcelona', 6, 50);
INSERT INTO public."Team" VALUES (7, 'Bayern München', 7, 20);
INSERT INTO public."Team" VALUES (8, 'Bodø/Glimt', 8, 39);
INSERT INTO public."Team" VALUES (9, 'Borussia Dortmund', 9, 20);
INSERT INTO public."Team" VALUES (10, 'Club Brugge', 10, 7);
INSERT INTO public."Team" VALUES (11, 'Como', 11, 26);
INSERT INTO public."Team" VALUES (12, 'Fenerbahçe', 12, 53);
INSERT INTO public."Team" VALUES (13, 'Feyenoord', 13, 36);
INSERT INTO public."Team" VALUES (14, 'Galatasaray', 14, 53);
INSERT INTO public."Team" VALUES (15, 'Inter', 15, 26);
INSERT INTO public."Team" VALUES (16, 'LASK', 16, 4);
INSERT INTO public."Team" VALUES (17, 'RB Leipzig', 17, 20);
INSERT INTO public."Team" VALUES (18, 'Lens', 18, 18);
INSERT INTO public."Team" VALUES (19, 'Lille', 19, 18);
INSERT INTO public."Team" VALUES (20, 'Liverpool', 20, 14);
INSERT INTO public."Team" VALUES (21, 'Manchester City', 21, 14);
INSERT INTO public."Team" VALUES (22, 'Napoli', 22, 26);
INSERT INTO public."Team" VALUES (23, 'Paris Saint-Germain', 23, 18);
INSERT INTO public."Team" VALUES (24, 'Porto', 24, 41);
INSERT INTO public."Team" VALUES (25, 'PSV', 25, 36);
INSERT INTO public."Team" VALUES (26, 'Real Betis', 26, 50);
INSERT INTO public."Team" VALUES (27, 'Real Madrid', 27, 50);
INSERT INTO public."Team" VALUES (28, 'Roma', 28, 26);
INSERT INTO public."Team" VALUES (29, 'Sabah', 29, 5);
INSERT INTO public."Team" VALUES (30, 'Shakhtar Donetsk', 30, 54);
INSERT INTO public."Team" VALUES (31, 'Slavia Praha', 31, 12);
INSERT INTO public."Team" VALUES (32, 'Slovan Bratislava', 32, 48);
INSERT INTO public."Team" VALUES (33, 'Sporting CP', 33, 41);
INSERT INTO public."Team" VALUES (34, 'Stuttgart', 34, 20);
INSERT INTO public."Team" VALUES (35, 'Viking', 35, 39);
INSERT INTO public."Team" VALUES (36, 'Villarreal', 36, 50);
INSERT INTO public."Team" VALUES (2, 'AEK Athens', 2, 22);

INSERT INTO public."Ticket" VALUES (2, 115, 648, 'VIP-12', 85.00);

SELECT pg_catalog.setval('public."Card_card_no_seq"', 271, true);

SELECT pg_catalog.setval('public."Country_Country_no_seq"', 201, true);

SELECT pg_catalog.setval('public."Goal_goal_no_seq"', 407, true);

SELECT pg_catalog.setval('public."Match_match_no_seq"', 145, true);

SELECT pg_catalog.setval('public."Person_person_no_seq"', 648, true);

SELECT pg_catalog.setval('public."Position_position_no_seq"', 1, false);

SELECT pg_catalog.setval('public."Season_season_no_seq"', 12, true);

SELECT pg_catalog.setval('public."Stadium_stadium_no_seq"', 36, true);

SELECT pg_catalog.setval('public."Stage_stage_no_seq"', 4, true);

SELECT pg_catalog.setval('public."Team_team_no_seq"', 36, true);

SELECT pg_catalog.setval('public."Ticket_ticket_no_seq"', 3, true);

ALTER TABLE ONLY public."Country"
    ADD CONSTRAINT "CountryNameUnique" UNIQUE ("Country_name");

ALTER TABLE ONLY public."Country"
    ADD CONSTRAINT "CountryPK" PRIMARY KEY ("Country_no");

ALTER TABLE ONLY public."Card"
    ADD CONSTRAINT "cardPK" PRIMARY KEY (card_no);

ALTER TABLE ONLY public."Coach"
    ADD CONSTRAINT "coachPK" PRIMARY KEY (person_no);

ALTER TABLE ONLY public."Fan"
    ADD CONSTRAINT "fanEmailUnique" UNIQUE (email);

ALTER TABLE ONLY public."Fan"
    ADD CONSTRAINT "fanPK" PRIMARY KEY (person_no);

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalPK" PRIMARY KEY (goal_no);

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchPK" PRIMARY KEY (match_no);

ALTER TABLE ONLY public."MatchPlayer"
    ADD CONSTRAINT "matchPlayerPK" PRIMARY KEY (match_no, person_no);

ALTER TABLE ONLY public."MatchReferee"
    ADD CONSTRAINT "matchRefereePK" PRIMARY KEY (match_no, person_no);

ALTER TABLE ONLY public."Person"
    ADD CONSTRAINT "personPK" PRIMARY KEY (person_no);

ALTER TABLE ONLY public."Player"
    ADD CONSTRAINT "playerPK" PRIMARY KEY (person_no);

ALTER TABLE ONLY public."Position"
    ADD CONSTRAINT "positionNameUnique" UNIQUE (position_name);

ALTER TABLE ONLY public."Position"
    ADD CONSTRAINT "positionPK" PRIMARY KEY (position_no);

ALTER TABLE ONLY public."Referee"
    ADD CONSTRAINT "refereePK" PRIMARY KEY (person_no);

ALTER TABLE ONLY public."Season"
    ADD CONSTRAINT "seasonNameUnique" UNIQUE (season_name);

ALTER TABLE ONLY public."Season"
    ADD CONSTRAINT "seasonPK" PRIMARY KEY (season_no);

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerPK" PRIMARY KEY (season_no, person_no);

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerShirtUnique" UNIQUE (season_no, team_no, shirt_number);

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerTeamUnique" UNIQUE (season_no, team_no, person_no);

ALTER TABLE ONLY public."SeasonTeam"
    ADD CONSTRAINT "seasonTeamPK" PRIMARY KEY (season_no, team_no);

ALTER TABLE ONLY public."Stadium"
    ADD CONSTRAINT "stadiumPK" PRIMARY KEY (stadium_no);

ALTER TABLE ONLY public."Stage"
    ADD CONSTRAINT "stageNameUnique" UNIQUE (stage_name);

ALTER TABLE ONLY public."Stage"
    ADD CONSTRAINT "stagePK" PRIMARY KEY (stage_no);

ALTER TABLE ONLY public."Team"
    ADD CONSTRAINT "teamNameUnique" UNIQUE (team_name);

ALTER TABLE ONLY public."Team"
    ADD CONSTRAINT "teamPK" PRIMARY KEY (team_no);

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketPK" PRIMARY KEY (ticket_no);

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketSeatUnique" UNIQUE (match_no, seat_number);

CREATE TRIGGER "cardLockTrigger" BEFORE INSERT OR DELETE OR UPDATE ON public."Card" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonNotFinalized"();

CREATE CONSTRAINT TRIGGER "coachDeleteOrphanTrigger" AFTER DELETE ON public."Coach" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE TRIGGER "coachTypeMatchTrigger" BEFORE INSERT OR UPDATE ON public."Coach" FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE CONSTRAINT TRIGGER "fanDeleteOrphanTrigger" AFTER DELETE ON public."Fan" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE TRIGGER "fanTypeMatchTrigger" BEFORE INSERT OR UPDATE ON public."Fan" FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE TRIGGER "goalLockTrigger" BEFORE INSERT OR DELETE OR UPDATE ON public."Goal" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonNotFinalized"();

CREATE TRIGGER "goalTeamConsistencyTrigger" BEFORE INSERT OR UPDATE ON public."Goal" FOR EACH ROW EXECUTE FUNCTION public."checkGoalTeamConsistency"();

CREATE TRIGGER "matchLockTrigger" BEFORE INSERT OR DELETE OR UPDATE ON public."Match" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonNotFinalized"();

CREATE TRIGGER "matchPlayerConsistencyTrigger" BEFORE INSERT OR UPDATE ON public."MatchPlayer" FOR EACH ROW EXECUTE FUNCTION public."checkMatchPlayerConsistency"();

CREATE TRIGGER "matchPlayerLockTrigger" BEFORE INSERT OR DELETE OR UPDATE ON public."MatchPlayer" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonNotFinalized"();

CREATE TRIGGER "matchRefereeLockTrigger" BEFORE INSERT OR DELETE OR UPDATE ON public."MatchReferee" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonNotFinalized"();

CREATE TRIGGER "matchTeamsInSeasonTrigger" BEFORE INSERT OR UPDATE OF season_no, home_team_no, away_team_no ON public."Match" FOR EACH ROW EXECUTE FUNCTION public."checkMatchTeamsInSeason"();

CREATE CONSTRAINT TRIGGER "personSubtypeTrigger" AFTER INSERT OR UPDATE ON public."Person" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkPersonHasSubtype"();

CREATE CONSTRAINT TRIGGER "playerDeleteOrphanTrigger" AFTER DELETE ON public."Player" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE TRIGGER "playerTypeMatchTrigger" BEFORE INSERT OR UPDATE ON public."Player" FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE CONSTRAINT TRIGGER "refereeDeleteOrphanTrigger" AFTER DELETE ON public."Referee" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE TRIGGER "refereeTypeMatchTrigger" BEFORE INSERT OR UPDATE ON public."Referee" FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE TRIGGER "seasonFinalizeTrigger" BEFORE INSERT OR UPDATE OF is_finalized ON public."Season" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonFinalizeTeamCount"();

CREATE TRIGGER "seasonPlayerLockTrigger" BEFORE INSERT OR DELETE OR UPDATE ON public."SeasonPlayer" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonNotFinalized"();

CREATE TRIGGER "seasonTeamLimitTrigger" BEFORE INSERT OR UPDATE ON public."SeasonTeam" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonTeamLimit"();

CREATE TRIGGER "seasonTeamLockTrigger" BEFORE INSERT OR DELETE OR UPDATE ON public."SeasonTeam" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonNotFinalized"();

CREATE TRIGGER "syncGoalStatsTrigger" AFTER INSERT OR DELETE OR UPDATE ON public."Goal" FOR EACH ROW EXECUTE FUNCTION public."syncMatchPlayerGoalStats"();

CREATE TRIGGER "teamFinalizedSeasonLockTrigger" BEFORE DELETE OR UPDATE ON public."Team" FOR EACH ROW EXECUTE FUNCTION public."checkTeamNotInFinalizedSeason"();

CREATE TRIGGER "teamUEFACountryTrigger" BEFORE INSERT OR UPDATE OF country_no ON public."Team" FOR EACH ROW EXECUTE FUNCTION public."checkUEFACountry"();

CREATE TRIGGER "ticketSaleTrigger" BEFORE INSERT OR UPDATE ON public."Ticket" FOR EACH ROW EXECUTE FUNCTION public."checkTicketSale"();

CREATE TRIGGER "uniqueMatchRefereeRoleTrigger" BEFORE INSERT OR UPDATE ON public."MatchReferee" FOR EACH ROW EXECUTE FUNCTION public."checkUniqueMatchRefereeRole"();

ALTER TABLE ONLY public."Card"
    ADD CONSTRAINT "cardMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);

ALTER TABLE ONLY public."Card"
    ADD CONSTRAINT "cardMatchPlayerFK" FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no);

ALTER TABLE ONLY public."Card"
    ADD CONSTRAINT "cardPlayerFK" FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no);

ALTER TABLE ONLY public."Coach"
    ADD CONSTRAINT "coachPersonFK" FOREIGN KEY (person_no) REFERENCES public."Person"(person_no);

ALTER TABLE ONLY public."Coach"
    ADD CONSTRAINT "coachTeamFK" FOREIGN KEY (team_no) REFERENCES public."Team"(team_no);

ALTER TABLE ONLY public."Fan"
    ADD CONSTRAINT "fanPersonFK" FOREIGN KEY (person_no) REFERENCES public."Person"(person_no);

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalAssistPersonFK" FOREIGN KEY (assist_person_no) REFERENCES public."Player"(person_no);

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalMatchPlayerFK" FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no);

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalPlayerFK" FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no);

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalTeamFK" FOREIGN KEY (team_no) REFERENCES public."Team"(team_no);

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchAwayTeamFK" FOREIGN KEY (away_team_no) REFERENCES public."Team"(team_no);

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchHomeTeamFK" FOREIGN KEY (home_team_no) REFERENCES public."Team"(team_no);

ALTER TABLE ONLY public."MatchPlayer"
    ADD CONSTRAINT "matchPlayerMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);

ALTER TABLE ONLY public."MatchPlayer"
    ADD CONSTRAINT "matchPlayerPersonFK" FOREIGN KEY (person_no) REFERENCES public."Player"(person_no);

ALTER TABLE ONLY public."MatchPlayer"
    ADD CONSTRAINT "matchPlayerSeasonPlayerFK" FOREIGN KEY (season_no, team_no, person_no) REFERENCES public."SeasonPlayer"(season_no, team_no, person_no);

ALTER TABLE ONLY public."MatchReferee"
    ADD CONSTRAINT "matchRefereeMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);

ALTER TABLE ONLY public."MatchReferee"
    ADD CONSTRAINT "matchRefereePersonFK" FOREIGN KEY (person_no) REFERENCES public."Referee"(person_no);

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchSeasonFK" FOREIGN KEY (season_no) REFERENCES public."Season"(season_no);

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchStadiumFK" FOREIGN KEY (stadium_no) REFERENCES public."Stadium"(stadium_no);

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchStageFK" FOREIGN KEY (stage_no) REFERENCES public."Stage"(stage_no);

ALTER TABLE ONLY public."Person"
    ADD CONSTRAINT "personNationalityFK" FOREIGN KEY (nationality_no) REFERENCES public."Country"("Country_no");

ALTER TABLE ONLY public."Player"
    ADD CONSTRAINT "playerPersonFK" FOREIGN KEY (person_no) REFERENCES public."Person"(person_no);

ALTER TABLE ONLY public."Player"
    ADD CONSTRAINT "playerPositionFK" FOREIGN KEY (position_no) REFERENCES public."Position"(position_no);

ALTER TABLE ONLY public."Referee"
    ADD CONSTRAINT "refereePersonFK" FOREIGN KEY (person_no) REFERENCES public."Person"(person_no);

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerPersonFK" FOREIGN KEY (person_no) REFERENCES public."Player"(person_no);

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerSeasonTeamFK" FOREIGN KEY (season_no, team_no) REFERENCES public."SeasonTeam"(season_no, team_no);

ALTER TABLE ONLY public."SeasonTeam"
    ADD CONSTRAINT "seasonTeamSeasonFK" FOREIGN KEY (season_no) REFERENCES public."Season"(season_no);

ALTER TABLE ONLY public."SeasonTeam"
    ADD CONSTRAINT "seasonTeamTeamFK" FOREIGN KEY (team_no) REFERENCES public."Team"(team_no);

ALTER TABLE ONLY public."Stadium"
    ADD CONSTRAINT "stadiumCountryFK" FOREIGN KEY (country_no) REFERENCES public."Country"("Country_no");

ALTER TABLE ONLY public."Team"
    ADD CONSTRAINT "teamCountryFK" FOREIGN KEY (country_no) REFERENCES public."Country"("Country_no");

ALTER TABLE ONLY public."Team"
    ADD CONSTRAINT "teamStadiumFK" FOREIGN KEY (stadium_no) REFERENCES public."Stadium"(stadium_no);

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketFanFK" FOREIGN KEY (fan_no) REFERENCES public."Fan"(person_no);

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);


