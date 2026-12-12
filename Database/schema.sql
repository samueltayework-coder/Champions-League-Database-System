--
-- PostgreSQL database dump
--

\restrict VhvtKZX48g9Rc8XFfSqexttFE4WZrklcumWAR7ONKDw6HsoBaBwdKehSgemcoom

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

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

--
-- Name: checkCountryQuotas(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public."checkCountryQuotas"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    quota_record RECORD;
    team_count INTEGER;
BEGIN
    IF NEW."is_finalized" = TRUE
       AND OLD."is_finalized" = FALSE THEN

        FOR quota_record IN
            SELECT "Country_no", "quota"
            FROM "SeasonCountryQuota"
            WHERE "season_no" = NEW."season_no"
        LOOP

            SELECT COUNT(*)
            INTO team_count
            FROM "SeasonTeam" ST
            JOIN "Team" T
                ON ST."team_no" = T."team_no"
            WHERE ST."season_no" = NEW."season_no"
              AND T."country_no" = quota_record."Country_no";

            IF team_count < quota_record."quota" THEN
                RAISE EXCEPTION
                    'Country % requires at least % teams, but only % are registered.',
                    quota_record."Country_no",
                    quota_record."quota",
                    team_count;
            END IF;

        END LOOP;
    END IF;

    RETURN NEW;
END;
$$;


--
-- Name: checkSeasonTeamLimit(); Type: FUNCTION; Schema: public; Owner: -
--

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


--
-- Name: checkTotalCountryQuota(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public."checkTotalCountryQuota"() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    total_quota INTEGER;
    is_member BOOLEAN;
BEGIN
    SELECT "is_uefa_member"
    INTO is_member
    FROM "Country"
    WHERE "Country_no" = NEW."Country_no";

    IF is_member IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION
            'Quotas can only be assigned to UEFA member countries.';
    END IF;

    IF TG_OP = 'UPDATE' THEN
        SELECT COALESCE(SUM("quota"), 0)
        INTO total_quota
        FROM "SeasonCountryQuota"
        WHERE "season_no" = NEW."season_no"
          AND "Country_no" <> NEW."Country_no";
    ELSE
        SELECT COALESCE(SUM("quota"), 0)
        INTO total_quota
        FROM "SeasonCountryQuota"
        WHERE "season_no" = NEW."season_no";
    END IF;

    total_quota := total_quota + NEW."quota";

    IF total_quota > 36 THEN
        RAISE EXCEPTION
            'The total country quotas cannot exceed 36 teams.';
    END IF;

    RETURN NEW;
END;
$$;


--
-- Name: checkUEFACountry(); Type: FUNCTION; Schema: public; Owner: -
--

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


--
-- Name: getMatchLineup(integer); Type: FUNCTION; Schema: public; Owner: -
--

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


--
-- Name: getSeasonMatches(integer); Type: FUNCTION; Schema: public; Owner: -
--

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


--
-- Name: getSeasonTeams(integer); Type: FUNCTION; Schema: public; Owner: -
--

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


--
-- Name: getTeamPlayers(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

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


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: Card; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Card" (
    card_no integer NOT NULL,
    match_no integer NOT NULL,
    person_no integer NOT NULL,
    card_minute smallint NOT NULL,
    card_type character varying(10) NOT NULL,
    CONSTRAINT "cardMinuteCheck" CHECK (((card_minute >= 1) AND (card_minute <= 130))),
    CONSTRAINT "cardTypeCheck" CHECK (((card_type)::text = ANY ((ARRAY['Yellow'::character varying, 'Red'::character varying])::text[])))
);


--
-- Name: Card_card_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Card_card_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Card_card_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Card_card_no_seq" OWNED BY public."Card".card_no;


--
-- Name: Coach; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Coach" (
    person_no integer NOT NULL,
    team_no integer NOT NULL,
    coach_role character varying(50) NOT NULL,
    license_level character varying(30) NOT NULL
);


--
-- Name: Country; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Country" (
    "Country_no" integer NOT NULL,
    "Country_name" character varying(100) NOT NULL,
    is_uefa_member boolean DEFAULT false NOT NULL
);


--
-- Name: Country_Country_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Country_Country_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Country_Country_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Country_Country_no_seq" OWNED BY public."Country"."Country_no";


--
-- Name: Fan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Fan" (
    person_no integer NOT NULL,
    email character varying(100) NOT NULL,
    CONSTRAINT "fanEmailCheck" CHECK (((email)::text ~* '^[A-Za-z0-9._%+-]+@(gmail\.com|outlook\.com|hotmail\.com|yahoo\.com)$'::text))
);


--
-- Name: Goal; Type: TABLE; Schema: public; Owner: -
--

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


--
-- Name: Goal_goal_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Goal_goal_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Goal_goal_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Goal_goal_no_seq" OWNED BY public."Goal".goal_no;


--
-- Name: Match; Type: TABLE; Schema: public; Owner: -
--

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


--
-- Name: MatchPlayer; Type: TABLE; Schema: public; Owner: -
--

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


--
-- Name: MatchReferee; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."MatchReferee" (
    match_no integer NOT NULL,
    person_no integer NOT NULL,
    referee_role character varying(30) NOT NULL
);


--
-- Name: Match_match_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Match_match_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Match_match_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Match_match_no_seq" OWNED BY public."Match".match_no;


--
-- Name: Person; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Person" (
    person_no integer NOT NULL,
    first_name character varying(50) NOT NULL,
    last_name character varying(50) NOT NULL,
    date_of_birth date,
    person_type character varying(20) NOT NULL,
    nationality_no integer NOT NULL
);


--
-- Name: Person_person_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Person_person_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Person_person_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Person_person_no_seq" OWNED BY public."Person".person_no;


--
-- Name: Player; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Player" (
    person_no integer NOT NULL,
    position_no integer NOT NULL,
    height_cm smallint NOT NULL,
    CONSTRAINT "playerHeightCheck" CHECK (((height_cm >= 0) AND (height_cm <= 300)))
);


--
-- Name: Position; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Position" (
    position_no integer NOT NULL,
    position_name character varying(50) NOT NULL
);


--
-- Name: Position_position_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Position_position_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Position_position_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Position_position_no_seq" OWNED BY public."Position".position_no;


--
-- Name: Referee; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Referee" (
    person_no integer NOT NULL,
    referee_category character varying(50) NOT NULL,
    fifa_since_year smallint,
    CONSTRAINT "refereeYearCheck" CHECK (((fifa_since_year IS NULL) OR (fifa_since_year > 1904)))
);


--
-- Name: Season; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Season" (
    season_no integer NOT NULL,
    season_name character varying(30) NOT NULL,
    is_finalized boolean DEFAULT false NOT NULL,
    CONSTRAINT "seasonNameCheck" CHECK ((((season_name)::text ~ '^(199[2-9]|20[0-9]{2})-(199[3-9]|20[0-9]{2})$'::text) AND ((split_part((season_name)::text, '-'::text, 2))::integer = ((split_part((season_name)::text, '-'::text, 1))::integer + 1))))
);


--
-- Name: SeasonCountryQuota; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."SeasonCountryQuota" (
    season_no integer NOT NULL,
    "Country_no" integer NOT NULL,
    quota smallint NOT NULL,
    CONSTRAINT "seasonCountryQuotaCheck" CHECK ((quota >= 0))
);


--
-- Name: SeasonPlayer; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."SeasonPlayer" (
    season_no integer NOT NULL,
    team_no integer NOT NULL,
    person_no integer NOT NULL,
    shirt_number smallint NOT NULL,
    CONSTRAINT "seasonPlayerShirtCheck" CHECK (((shirt_number >= 1) AND (shirt_number <= 99)))
);


--
-- Name: SeasonTeam; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."SeasonTeam" (
    season_no integer NOT NULL,
    team_no integer NOT NULL
);


--
-- Name: Season_season_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Season_season_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Season_season_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Season_season_no_seq" OWNED BY public."Season".season_no;


--
-- Name: Stadium; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Stadium" (
    stadium_no integer NOT NULL,
    stadium_name character varying(100) NOT NULL,
    capacity integer NOT NULL,
    country_no integer NOT NULL,
    CONSTRAINT "stadiumCapacityCheck" CHECK ((capacity >= 0))
);


--
-- Name: Stadium_stadium_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Stadium_stadium_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Stadium_stadium_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Stadium_stadium_no_seq" OWNED BY public."Stadium".stadium_no;


--
-- Name: Stage; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Stage" (
    stage_no integer NOT NULL,
    stage_name character varying(50) NOT NULL,
    CONSTRAINT "stageNameCheck" CHECK (((stage_name)::text = ANY ((ARRAY['Qualifying Round'::character varying, 'League Phase'::character varying, 'Knockout'::character varying, 'Final'::character varying])::text[])))
);


--
-- Name: Stage_stage_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Stage_stage_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Stage_stage_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Stage_stage_no_seq" OWNED BY public."Stage".stage_no;


--
-- Name: Team; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Team" (
    team_no integer NOT NULL,
    team_name character varying(100) NOT NULL,
    stadium_no integer NOT NULL,
    country_no integer NOT NULL
);


--
-- Name: Team_team_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Team_team_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Team_team_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Team_team_no_seq" OWNED BY public."Team".team_no;


--
-- Name: Ticket; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public."Ticket" (
    ticket_no integer NOT NULL,
    match_no integer NOT NULL,
    fan_no integer NOT NULL,
    seat_number character varying(20) NOT NULL,
    price numeric(10,2) NOT NULL,
    CONSTRAINT "ticketPriceCheck" CHECK ((price >= (0)::numeric))
);


--
-- Name: Ticket_ticket_no_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public."Ticket_ticket_no_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: Ticket_ticket_no_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public."Ticket_ticket_no_seq" OWNED BY public."Ticket".ticket_no;


--
-- Name: Card card_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Card" ALTER COLUMN card_no SET DEFAULT nextval('public."Card_card_no_seq"'::regclass);


--
-- Name: Country Country_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Country" ALTER COLUMN "Country_no" SET DEFAULT nextval('public."Country_Country_no_seq"'::regclass);


--
-- Name: Goal goal_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Goal" ALTER COLUMN goal_no SET DEFAULT nextval('public."Goal_goal_no_seq"'::regclass);


--
-- Name: Match match_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Match" ALTER COLUMN match_no SET DEFAULT nextval('public."Match_match_no_seq"'::regclass);


--
-- Name: Person person_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Person" ALTER COLUMN person_no SET DEFAULT nextval('public."Person_person_no_seq"'::regclass);


--
-- Name: Position position_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Position" ALTER COLUMN position_no SET DEFAULT nextval('public."Position_position_no_seq"'::regclass);


--
-- Name: Season season_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Season" ALTER COLUMN season_no SET DEFAULT nextval('public."Season_season_no_seq"'::regclass);


--
-- Name: Stadium stadium_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Stadium" ALTER COLUMN stadium_no SET DEFAULT nextval('public."Stadium_stadium_no_seq"'::regclass);


--
-- Name: Stage stage_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Stage" ALTER COLUMN stage_no SET DEFAULT nextval('public."Stage_stage_no_seq"'::regclass);


--
-- Name: Team team_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Team" ALTER COLUMN team_no SET DEFAULT nextval('public."Team_team_no_seq"'::regclass);


--
-- Name: Ticket ticket_no; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Ticket" ALTER COLUMN ticket_no SET DEFAULT nextval('public."Ticket_ticket_no_seq"'::regclass);


--
-- Name: Country CountryNameUnique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Country"
    ADD CONSTRAINT "CountryNameUnique" UNIQUE ("Country_name");


--
-- Name: Country CountryPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Country"
    ADD CONSTRAINT "CountryPK" PRIMARY KEY ("Country_no");


--
-- Name: Card cardPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Card"
    ADD CONSTRAINT "cardPK" PRIMARY KEY (card_no);


--
-- Name: Coach coachPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Coach"
    ADD CONSTRAINT "coachPK" PRIMARY KEY (person_no);


--
-- Name: Fan fanEmailUnique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Fan"
    ADD CONSTRAINT "fanEmailUnique" UNIQUE (email);


--
-- Name: Fan fanPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Fan"
    ADD CONSTRAINT "fanPK" PRIMARY KEY (person_no);


--
-- Name: Goal goalPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalPK" PRIMARY KEY (goal_no);


--
-- Name: Match matchPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchPK" PRIMARY KEY (match_no);


--
-- Name: MatchPlayer matchPlayerPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."MatchPlayer"
    ADD CONSTRAINT "matchPlayerPK" PRIMARY KEY (match_no, person_no);


--
-- Name: MatchReferee matchRefereePK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."MatchReferee"
    ADD CONSTRAINT "matchRefereePK" PRIMARY KEY (match_no, person_no);


--
-- Name: Person personPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Person"
    ADD CONSTRAINT "personPK" PRIMARY KEY (person_no);


--
-- Name: Player playerPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Player"
    ADD CONSTRAINT "playerPK" PRIMARY KEY (person_no);


--
-- Name: Position positionNameUnique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Position"
    ADD CONSTRAINT "positionNameUnique" UNIQUE (position_name);


--
-- Name: Position positionPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Position"
    ADD CONSTRAINT "positionPK" PRIMARY KEY (position_no);


--
-- Name: Referee refereePK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Referee"
    ADD CONSTRAINT "refereePK" PRIMARY KEY (person_no);


--
-- Name: SeasonCountryQuota seasonCountryQuotaPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonCountryQuota"
    ADD CONSTRAINT "seasonCountryQuotaPK" PRIMARY KEY (season_no, "Country_no");


--
-- Name: Season seasonNameUnique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Season"
    ADD CONSTRAINT "seasonNameUnique" UNIQUE (season_name);


--
-- Name: Season seasonPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Season"
    ADD CONSTRAINT "seasonPK" PRIMARY KEY (season_no);


--
-- Name: SeasonPlayer seasonPlayerOneTeam; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerOneTeam" UNIQUE (season_no, person_no);


--
-- Name: SeasonPlayer seasonPlayerPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerPK" PRIMARY KEY (season_no, team_no, person_no);


--
-- Name: SeasonPlayer seasonPlayerShirtUnique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerShirtUnique" UNIQUE (season_no, team_no, shirt_number);


--
-- Name: SeasonTeam seasonTeamPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonTeam"
    ADD CONSTRAINT "seasonTeamPK" PRIMARY KEY (season_no, team_no);


--
-- Name: Stadium stadiumPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Stadium"
    ADD CONSTRAINT "stadiumPK" PRIMARY KEY (stadium_no);


--
-- Name: Stage stageNameUnique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Stage"
    ADD CONSTRAINT "stageNameUnique" UNIQUE (stage_name);


--
-- Name: Stage stagePK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Stage"
    ADD CONSTRAINT "stagePK" PRIMARY KEY (stage_no);


--
-- Name: Team teamPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Team"
    ADD CONSTRAINT "teamPK" PRIMARY KEY (team_no);


--
-- Name: Ticket ticketPK; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketPK" PRIMARY KEY (ticket_no);


--
-- Name: Ticket ticketSeatUnique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketSeatUnique" UNIQUE (match_no, seat_number);


--
-- Name: Season seasonQuotaTrigger; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "seasonQuotaTrigger" BEFORE UPDATE OF is_finalized ON public."Season" FOR EACH ROW EXECUTE FUNCTION public."checkCountryQuotas"();


--
-- Name: SeasonTeam seasonTeamLimitTrigger; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "seasonTeamLimitTrigger" BEFORE INSERT OR UPDATE ON public."SeasonTeam" FOR EACH ROW EXECUTE FUNCTION public."checkSeasonTeamLimit"();


--
-- Name: Team teamUEFACountryTrigger; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "teamUEFACountryTrigger" BEFORE INSERT OR UPDATE OF country_no ON public."Team" FOR EACH ROW EXECUTE FUNCTION public."checkUEFACountry"();


--
-- Name: SeasonCountryQuota totalCountryQuotaTrigger; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "totalCountryQuotaTrigger" BEFORE INSERT OR UPDATE ON public."SeasonCountryQuota" FOR EACH ROW EXECUTE FUNCTION public."checkTotalCountryQuota"();


--
-- Name: Card cardMatchFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Card"
    ADD CONSTRAINT "cardMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);


--
-- Name: Card cardMatchPlayerFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Card"
    ADD CONSTRAINT "cardMatchPlayerFK" FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no);


--
-- Name: Card cardPlayerFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Card"
    ADD CONSTRAINT "cardPlayerFK" FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no);


--
-- Name: Coach coachPersonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Coach"
    ADD CONSTRAINT "coachPersonFK" FOREIGN KEY (person_no) REFERENCES public."Person"(person_no);


--
-- Name: Coach coachTeamFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Coach"
    ADD CONSTRAINT "coachTeamFK" FOREIGN KEY (team_no) REFERENCES public."Team"(team_no);


--
-- Name: Fan fanPersonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Fan"
    ADD CONSTRAINT "fanPersonFK" FOREIGN KEY (person_no) REFERENCES public."Person"(person_no);


--
-- Name: Goal goalAssistPersonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalAssistPersonFK" FOREIGN KEY (assist_person_no) REFERENCES public."Player"(person_no);


--
-- Name: Goal goalMatchFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);


--
-- Name: Goal goalMatchPlayerFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalMatchPlayerFK" FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no);


--
-- Name: Goal goalPlayerFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalPlayerFK" FOREIGN KEY (match_no, person_no) REFERENCES public."MatchPlayer"(match_no, person_no);


--
-- Name: Goal goalTeamFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Goal"
    ADD CONSTRAINT "goalTeamFK" FOREIGN KEY (team_no) REFERENCES public."Team"(team_no);


--
-- Name: Match matchAwayTeamFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchAwayTeamFK" FOREIGN KEY (away_team_no) REFERENCES public."Team"(team_no);


--
-- Name: Match matchHomeTeamFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchHomeTeamFK" FOREIGN KEY (home_team_no) REFERENCES public."Team"(team_no);


--
-- Name: MatchPlayer matchPlayerMatchFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."MatchPlayer"
    ADD CONSTRAINT "matchPlayerMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);


--
-- Name: MatchPlayer matchPlayerPersonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."MatchPlayer"
    ADD CONSTRAINT "matchPlayerPersonFK" FOREIGN KEY (person_no) REFERENCES public."Player"(person_no);


--
-- Name: MatchPlayer matchPlayerSeasonPlayerFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."MatchPlayer"
    ADD CONSTRAINT "matchPlayerSeasonPlayerFK" FOREIGN KEY (season_no, team_no, person_no) REFERENCES public."SeasonPlayer"(season_no, team_no, person_no);


--
-- Name: MatchReferee matchRefereeMatchFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."MatchReferee"
    ADD CONSTRAINT "matchRefereeMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);


--
-- Name: MatchReferee matchRefereePersonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."MatchReferee"
    ADD CONSTRAINT "matchRefereePersonFK" FOREIGN KEY (person_no) REFERENCES public."Referee"(person_no);


--
-- Name: Match matchSeasonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchSeasonFK" FOREIGN KEY (season_no) REFERENCES public."Season"(season_no);


--
-- Name: Match matchStadiumFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchStadiumFK" FOREIGN KEY (stadium_no) REFERENCES public."Stadium"(stadium_no);


--
-- Name: Match matchStageFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Match"
    ADD CONSTRAINT "matchStageFK" FOREIGN KEY (stage_no) REFERENCES public."Stage"(stage_no);


--
-- Name: Person personNationalityFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Person"
    ADD CONSTRAINT "personNationalityFK" FOREIGN KEY (nationality_no) REFERENCES public."Country"("Country_no");


--
-- Name: Player playerPersonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Player"
    ADD CONSTRAINT "playerPersonFK" FOREIGN KEY (person_no) REFERENCES public."Person"(person_no);


--
-- Name: Player playerPositionFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Player"
    ADD CONSTRAINT "playerPositionFK" FOREIGN KEY (position_no) REFERENCES public."Position"(position_no);


--
-- Name: Referee refereePersonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Referee"
    ADD CONSTRAINT "refereePersonFK" FOREIGN KEY (person_no) REFERENCES public."Person"(person_no);


--
-- Name: SeasonCountryQuota seasonCountryQuotaCountryFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonCountryQuota"
    ADD CONSTRAINT "seasonCountryQuotaCountryFK" FOREIGN KEY ("Country_no") REFERENCES public."Country"("Country_no");


--
-- Name: SeasonCountryQuota seasonCountryQuotaSeasonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonCountryQuota"
    ADD CONSTRAINT "seasonCountryQuotaSeasonFK" FOREIGN KEY (season_no) REFERENCES public."Season"(season_no);


--
-- Name: SeasonPlayer seasonPlayerPersonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerPersonFK" FOREIGN KEY (person_no) REFERENCES public."Player"(person_no);


--
-- Name: SeasonPlayer seasonPlayerSeasonTeamFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonPlayer"
    ADD CONSTRAINT "seasonPlayerSeasonTeamFK" FOREIGN KEY (season_no, team_no) REFERENCES public."SeasonTeam"(season_no, team_no);


--
-- Name: SeasonTeam seasonTeamSeasonFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonTeam"
    ADD CONSTRAINT "seasonTeamSeasonFK" FOREIGN KEY (season_no) REFERENCES public."Season"(season_no);


--
-- Name: SeasonTeam seasonTeamTeamFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."SeasonTeam"
    ADD CONSTRAINT "seasonTeamTeamFK" FOREIGN KEY (team_no) REFERENCES public."Team"(team_no);


--
-- Name: Stadium stadiumCountryFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Stadium"
    ADD CONSTRAINT "stadiumCountryFK" FOREIGN KEY (country_no) REFERENCES public."Country"("Country_no");


--
-- Name: Team teamCountryFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Team"
    ADD CONSTRAINT "teamCountryFK" FOREIGN KEY (country_no) REFERENCES public."Country"("Country_no");


--
-- Name: Team teamStadiumFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Team"
    ADD CONSTRAINT "teamStadiumFK" FOREIGN KEY (stadium_no) REFERENCES public."Stadium"(stadium_no);


--
-- Name: Ticket ticketFanFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketFanFK" FOREIGN KEY (fan_no) REFERENCES public."Fan"(person_no);


--
-- Name: Ticket ticketMatchFK; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public."Ticket"
    ADD CONSTRAINT "ticketMatchFK" FOREIGN KEY (match_no) REFERENCES public."Match"(match_no);


--
-- PostgreSQL database dump complete
--

\unrestrict VhvtKZX48g9Rc8XFfSqexttFE4WZrklcumWAR7ONKDw6HsoBaBwdKehSgemcoom

