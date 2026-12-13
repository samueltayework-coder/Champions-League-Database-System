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

CREATE FUNCTION public."checkSeasonTeamLimit"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    team_count INTEGER;
BEGIN
    SELECT COUNT(*)
    INTO team_count
    FROM "SeasonTeam"
    WHERE "season_no" = NEW."season_no";

    IF TG_OP = 'UPDATE'
       AND OLD."season_no" = NEW."season_no" THEN
        team_count := team_count - 1;
    END IF;

    IF team_count >= 36 THEN
        RAISE EXCEPTION
            'A season cannot have more than 36 teams.';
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
    IF EXISTS (
        SELECT 1
        FROM public."MatchReferee" MR
        WHERE MR."match_no" = NEW."match_no"
          AND LOWER(TRIM(MR."referee_role")) = LOWER(TRIM(NEW."referee_role"))
          AND (TG_OP = 'INSERT' OR MR."person_no" <> OLD."person_no")
    ) THEN
        RAISE EXCEPTION 'A referee is already assigned as % for match %.',
            NEW."referee_role",
            NEW."match_no";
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
    referee_role character varying(30) NOT NULL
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
    nationality_no integer NOT NULL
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
    ADD CONSTRAINT "seasonPlayerOneTeam" UNIQUE (season_no, person_no);

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerPK" PRIMARY KEY (season_no, team_no, person_no);

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerShirtUnique" UNIQUE (season_no, team_no, shirt_number);

ALTER TABLE ONLY public."SeasonTeam"
    ADD CONSTRAINT "seasonTeamPK" PRIMARY KEY (season_no, team_no);

ALTER TABLE ONLY public."Stadium"
    ADD CONSTRAINT "stadiumPK" PRIMARY KEY (stadium_no);

ALTER TABLE ONLY public."Stage"
    ADD CONSTRAINT "stageNameUnique" UNIQUE (stage_name);

ALTER TABLE ONLY public."Stage"
    ADD CONSTRAINT "stagePK" PRIMARY KEY (stage_no);

ALTER TABLE ONLY public."Team"
    ADD CONSTRAINT "teamPK" PRIMARY KEY (team_no);

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketPK" PRIMARY KEY (ticket_no);

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketSeatUnique" UNIQUE (match_no, seat_number);

CREATE CONSTRAINT TRIGGER "coachDeleteOrphanTrigger" AFTER DELETE ON public."Coach" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE TRIGGER "coachTypeMatchTrigger" BEFORE INSERT OR UPDATE ON public."Coach" FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE CONSTRAINT TRIGGER "fanDeleteOrphanTrigger" AFTER DELETE ON public."Fan" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE TRIGGER "fanTypeMatchTrigger" BEFORE INSERT OR UPDATE ON public."Fan" FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE TRIGGER "goalTeamConsistencyTrigger" BEFORE INSERT OR UPDATE ON public."Goal" FOR EACH ROW EXECUTE FUNCTION public."checkGoalTeamConsistency"();

CREATE TRIGGER "matchPlayerConsistencyTrigger" BEFORE INSERT OR UPDATE ON public."MatchPlayer" FOR EACH ROW EXECUTE FUNCTION public."checkMatchPlayerConsistency"();

CREATE CONSTRAINT TRIGGER "personSubtypeTrigger" AFTER INSERT OR UPDATE ON public."Person" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkPersonHasSubtype"();

CREATE CONSTRAINT TRIGGER "playerDeleteOrphanTrigger" AFTER DELETE ON public."Player" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE TRIGGER "playerTypeMatchTrigger" BEFORE INSERT OR UPDATE ON public."Player" FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE CONSTRAINT TRIGGER "refereeDeleteOrphanTrigger" AFTER DELETE ON public."Referee" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeNotOrphaned"();

CREATE TRIGGER "refereeTypeMatchTrigger" BEFORE INSERT OR UPDATE ON public."Referee" FOR EACH ROW EXECUTE FUNCTION public."checkSubtypeInsertMatchesPerson"();

CREATE TRIGGER "seasonTeamLimitTrigger" BEFORE INSERT OR UPDATE ON public."SeasonTeam" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonTeamLimit"();

CREATE TRIGGER "syncGoalStatsTrigger" AFTER INSERT OR DELETE OR UPDATE ON public."Goal" FOR EACH ROW EXECUTE FUNCTION public."syncMatchPlayerGoalStats"();

CREATE TRIGGER "teamUEFACountryTrigger" BEFORE INSERT OR UPDATE OF country_no ON public."Team" FOR EACH ROW EXECUTE FUNCTION public."checkUEFACountry"();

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


