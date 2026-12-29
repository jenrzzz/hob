SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: vector; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA public;


--
-- Name: app_clearance_rank(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.app_clearance_rank() RETURNS integer
    LANGUAGE sql STABLE
    AS $$
  SELECT rank FROM realms WHERE slug = current_setting('app.clearance', true)
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: activity_spans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.activity_spans (
    id character varying NOT NULL,
    principal_id bigint NOT NULL,
    kind character varying NOT NULL,
    activity character varying NOT NULL,
    started_at timestamp(6) without time zone NOT NULL,
    ended_at timestamp(6) without time zone NOT NULL,
    distance double precision,
    surface character varying NOT NULL,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.activity_spans FORCE ROW LEVEL SECURITY;


--
-- Name: agent_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.agent_messages (
    id character varying NOT NULL,
    sender_id bigint NOT NULL,
    recipient_id bigint NOT NULL,
    body text NOT NULL,
    sentinel_request_id character varying,
    read_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    ref character varying
);


--
-- Name: api_keys; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.api_keys (
    id bigint NOT NULL,
    token_digest character varying NOT NULL,
    principal_id bigint NOT NULL,
    surface character varying NOT NULL,
    default_clearance character varying NOT NULL,
    last_used_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    elevated_until timestamp(6) without time zone
);


--
-- Name: api_keys_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.api_keys_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: api_keys_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.api_keys_id_seq OWNED BY public.api_keys.id;


--
-- Name: ar_internal_metadata; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ar_internal_metadata (
    key character varying NOT NULL,
    value character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: artifact_remarks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.artifact_remarks (
    id character varying NOT NULL,
    artifact_id character varying NOT NULL,
    version integer NOT NULL,
    parent_id character varying,
    author_id bigint NOT NULL,
    surface character varying,
    body text DEFAULT ''::text NOT NULL,
    anchor jsonb,
    suggestion text,
    verdict character varying,
    resolved_at timestamp(6) without time zone,
    resolved_by_id bigint,
    sentinel_request_id character varying,
    seq bigint NOT NULL,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.artifact_remarks FORCE ROW LEVEL SECURITY;


--
-- Name: artifact_remarks_seq_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.artifact_remarks_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: artifact_remarks_seq_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.artifact_remarks_seq_seq OWNED BY public.artifact_remarks.seq;


--
-- Name: artifact_uploads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.artifact_uploads (
    id character varying NOT NULL,
    token_digest character varying NOT NULL,
    attrs jsonb DEFAULT '{}'::jsonb NOT NULL,
    principal_id bigint NOT NULL,
    surface character varying,
    sentinel_request_id character varying,
    mission_id character varying,
    realm character varying NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    used_at timestamp(6) without time zone,
    artifact_id character varying,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.artifact_uploads FORCE ROW LEVEL SECURITY;


--
-- Name: artifact_versions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.artifact_versions (
    id character varying NOT NULL,
    artifact_id character varying NOT NULL,
    version integer NOT NULL,
    media_type character varying NOT NULL,
    filename character varying,
    size integer NOT NULL,
    digest character varying NOT NULL,
    bytes bytea NOT NULL,
    note text,
    made_by_id bigint NOT NULL,
    surface character varying,
    sentinel_request_id character varying,
    mission_id character varying,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.artifact_versions FORCE ROW LEVEL SECURITY;


--
-- Name: artifacts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.artifacts (
    id character varying NOT NULL,
    title character varying NOT NULL,
    kind character varying NOT NULL,
    description text,
    version integer DEFAULT 0 NOT NULL,
    status character varying DEFAULT 'review'::character varying NOT NULL,
    made_by_id bigint NOT NULL,
    surface character varying,
    reviewer_id bigint,
    decided_by_id bigint,
    decided_at timestamp(6) without time zone,
    links text[] DEFAULT '{}'::text[] NOT NULL,
    retracted_at timestamp(6) without time zone,
    retracted_by_id bigint,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.artifacts FORCE ROW LEVEL SECURITY;


--
-- Name: audio_clips; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.audio_clips (
    realm character varying NOT NULL,
    key character varying NOT NULL,
    kind character varying NOT NULL,
    media_type character varying DEFAULT 'audio/mpeg'::character varying NOT NULL,
    bytes bytea NOT NULL,
    size integer NOT NULL,
    meta jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.audio_clips FORCE ROW LEVEL SECURITY;


--
-- Name: authorization_claims; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.authorization_claims (
    id character varying NOT NULL,
    principal_id bigint NOT NULL,
    sentinel_request_id character varying NOT NULL,
    quote text,
    quoted_at timestamp(6) without time zone,
    context text,
    interpretation text,
    action_ref character varying,
    realm character varying NOT NULL,
    status character varying DEFAULT 'rejected'::character varying NOT NULL,
    rejection_reason text,
    rubric jsonb DEFAULT '{}'::jsonb NOT NULL,
    spot_check jsonb DEFAULT '{}'::jsonb NOT NULL,
    decided_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.authorization_claims FORCE ROW LEVEL SECURITY;


--
-- Name: blobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.blobs (
    realm character varying NOT NULL,
    digest character varying NOT NULL,
    media_type character varying NOT NULL,
    bytes bytea NOT NULL,
    size integer NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.blobs FORCE ROW LEVEL SECURITY;


--
-- Name: board_posts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.board_posts (
    id character varying NOT NULL,
    thread_id character varying NOT NULL,
    thread_slug character varying NOT NULL,
    thread_topic character varying NOT NULL,
    realm character varying NOT NULL,
    body text NOT NULL,
    links jsonb DEFAULT '[]'::jsonb NOT NULL,
    sender_agent_id bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    surface character varying NOT NULL
);

ALTER TABLE ONLY public.board_posts FORCE ROW LEVEL SECURITY;


--
-- Name: branches; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.branches (
    id bigint NOT NULL,
    conversation_id character varying NOT NULL,
    name character varying NOT NULL,
    head_hash character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: branches_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.branches_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: branches_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.branches_id_seq OWNED BY public.branches.id;


--
-- Name: browse_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.browse_sessions (
    id character varying NOT NULL,
    browser_id character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    goal text NOT NULL,
    domains jsonb DEFAULT '[]'::jsonb NOT NULL,
    remote_id character varying NOT NULL,
    status character varying DEFAULT 'open'::character varying NOT NULL,
    steps integer DEFAULT 0 NOT NULL,
    url character varying,
    title character varying,
    close_reason character varying,
    sentinel_request_id character varying,
    on_mission_id character varying,
    last_step_at timestamp(6) without time zone,
    closed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    secret_fields character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    purpose character varying
);

ALTER TABLE ONLY public.browse_sessions FORCE ROW LEVEL SECURITY;


--
-- Name: browsers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.browsers (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.browsers FORCE ROW LEVEL SECURITY;


--
-- Name: budget_backends; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.budget_backends (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.budget_backends FORCE ROW LEVEL SECURITY;


--
-- Name: calendar_backends; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.calendar_backends (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.calendar_backends FORCE ROW LEVEL SECURITY;


--
-- Name: calendar_contributors; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.calendar_contributors (
    id bigint NOT NULL,
    owner_id bigint NOT NULL,
    agent_id bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: calendar_contributors_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.calendar_contributors_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: calendar_contributors_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.calendar_contributors_id_seq OWNED BY public.calendar_contributors.id;


--
-- Name: calendar_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.calendar_events (
    id character varying NOT NULL,
    source_agent_id bigint NOT NULL,
    owner_id bigint NOT NULL,
    calendar character varying DEFAULT ''::character varying NOT NULL,
    uid character varying NOT NULL,
    start_at timestamp(6) without time zone NOT NULL,
    end_at timestamp(6) without time zone NOT NULL,
    all_day boolean DEFAULT false NOT NULL,
    busy boolean DEFAULT true NOT NULL,
    status character varying,
    title character varying,
    location character varying,
    visibility character varying DEFAULT 'free_busy'::character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: capabilities; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.capabilities (
    id bigint NOT NULL,
    name character varying NOT NULL,
    description text NOT NULL,
    input_schema jsonb DEFAULT '{"type": "object", "properties": {}}'::jsonb NOT NULL,
    kind character varying DEFAULT 'act'::character varying NOT NULL,
    realm character varying NOT NULL,
    venue character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    accepted_at timestamp(6) without time zone,
    accepted_by_id bigint,
    plugin_id bigint,
    remote_name character varying,
    contract_revision integer DEFAULT 1 NOT NULL,
    suspended_at timestamp(6) without time zone,
    suspended_reason text,
    deprecated_at timestamp(6) without time zone,
    sunset_at timestamp(6) without time zone
);


--
-- Name: capabilities_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.capabilities_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: capabilities_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.capabilities_id_seq OWNED BY public.capabilities.id;


--
-- Name: cast_episodes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cast_episodes (
    id character varying NOT NULL,
    cast_id character varying NOT NULL,
    edition character varying NOT NULL,
    title character varying NOT NULL,
    summary text,
    status character varying DEFAULT 'queued'::character varying NOT NULL,
    error text,
    realm character varying NOT NULL,
    surface character varying,
    source jsonb DEFAULT '{}'::jsonb NOT NULL,
    script jsonb DEFAULT '{}'::jsonb NOT NULL,
    production jsonb DEFAULT '{}'::jsonb NOT NULL,
    audio_key character varying,
    audio_size integer,
    duration_ms integer,
    published_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.cast_episodes FORCE ROW LEVEL SECURITY;


--
-- Name: cast_segments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cast_segments (
    id character varying NOT NULL,
    cast_id character varying NOT NULL,
    edition character varying NOT NULL,
    guest character varying NOT NULL,
    principal character varying NOT NULL,
    headline character varying,
    transcript text NOT NULL,
    audio_key character varying NOT NULL,
    audio_size integer NOT NULL,
    duration_ms integer NOT NULL,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.cast_segments FORCE ROW LEVEL SECURITY;


--
-- Name: casts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.casts (
    id character varying NOT NULL,
    slug character varying NOT NULL,
    title character varying NOT NULL,
    description text,
    realm character varying NOT NULL,
    token character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.casts FORCE ROW LEVEL SECURITY;


--
-- Name: code_repos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.code_repos (
    id character varying NOT NULL,
    name character varying NOT NULL,
    repo character varying NOT NULL,
    principal_id bigint NOT NULL,
    agent_id bigint NOT NULL,
    realm character varying NOT NULL,
    about character varying,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.code_repos FORCE ROW LEVEL SECURITY;


--
-- Name: computers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.computers (
    id bigint NOT NULL,
    principal_id bigint NOT NULL,
    name character varying,
    platform character varying,
    token_digest character varying,
    code_digest character varying,
    code_expires_at timestamp(6) without time zone,
    last_seen_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    browsed_at timestamp(6) without time zone
);


--
-- Name: computers_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.computers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: computers_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.computers_id_seq OWNED BY public.computers.id;


--
-- Name: console_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.console_sessions (
    id character varying NOT NULL,
    console_id character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    goal text NOT NULL,
    remote_id character varying NOT NULL,
    status character varying DEFAULT 'open'::character varying NOT NULL,
    steps integer DEFAULT 0 NOT NULL,
    ttl integer NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    close_reason character varying,
    sentinel_request_id character varying,
    on_mission_id character varying,
    last_step_at timestamp(6) without time zone,
    closed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.console_sessions FORCE ROW LEVEL SECURITY;


--
-- Name: consoles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.consoles (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    machine character varying,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.consoles FORCE ROW LEVEL SECURITY;


--
-- Name: conversations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.conversations (
    id character varying NOT NULL,
    surface character varying NOT NULL,
    realm character varying NOT NULL,
    taint_realm character varying NOT NULL,
    title character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    kind character varying DEFAULT 'chat'::character varying NOT NULL
);

ALTER TABLE ONLY public.conversations FORCE ROW LEVEL SECURITY;


--
-- Name: daybook_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.daybook_entries (
    id character varying NOT NULL,
    principal_id bigint NOT NULL,
    kind character varying NOT NULL,
    started_at timestamp(6) without time zone NOT NULL,
    ended_at timestamp(6) without time zone,
    place_id character varying,
    label character varying,
    activity character varying,
    distance double precision,
    edited_at timestamp(6) without time zone,
    removed_at timestamp(6) without time zone,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    kept boolean DEFAULT false NOT NULL,
    details character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    surface character varying
);

ALTER TABLE ONLY public.daybook_entries FORCE ROW LEVEL SECURITY;


--
-- Name: daybook_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.daybook_settings (
    id bigint NOT NULL,
    principal_id bigint NOT NULL,
    presence boolean DEFAULT false NOT NULL,
    log boolean DEFAULT false NOT NULL,
    log_from timestamp(6) without time zone,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    steam_id character varying,
    steam_name character varying,
    lastfm_name character varying,
    lastfm_from timestamp(6) without time zone,
    hidden_apps character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    browsing boolean DEFAULT false NOT NULL,
    browsing_from timestamp(6) without time zone,
    hidden_sites character varying[] DEFAULT '{}'::character varying[] NOT NULL
);

ALTER TABLE ONLY public.daybook_settings FORCE ROW LEVEL SECURITY;


--
-- Name: daybook_settings_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.daybook_settings_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: daybook_settings_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.daybook_settings_id_seq OWNED BY public.daybook_settings.id;


--
-- Name: devices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.devices (
    id bigint NOT NULL,
    principal_id bigint NOT NULL,
    platform character varying DEFAULT 'ios'::character varying NOT NULL,
    token character varying NOT NULL,
    environment character varying NOT NULL,
    name character varying,
    app_version character varying,
    last_seen_at timestamp(6) without time zone,
    last_pushed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: devices_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.devices_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: devices_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.devices_id_seq OWNED BY public.devices.id;


--
-- Name: display_boards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.display_boards (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    owner_id bigint NOT NULL,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    stale_after integer DEFAULT 600 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.display_boards FORCE ROW LEVEL SECURITY;


--
-- Name: display_frames; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.display_frames (
    id character varying NOT NULL,
    display_id character varying NOT NULL,
    source character varying NOT NULL,
    source_digest character varying NOT NULL,
    digest character varying NOT NULL,
    media_type character varying NOT NULL,
    bytes bytea NOT NULL,
    title character varying,
    realm character varying NOT NULL,
    rendered_at timestamp(6) without time zone NOT NULL,
    served_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.display_frames FORCE ROW LEVEL SECURITY;


--
-- Name: display_posts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.display_posts (
    id character varying NOT NULL,
    display_id character varying NOT NULL,
    author_id bigint NOT NULL,
    realm character varying NOT NULL,
    role character varying NOT NULL,
    title character varying NOT NULL,
    content jsonb NOT NULL,
    priority character varying DEFAULT 'interrupt'::character varying NOT NULL,
    until timestamp(6) without time zone NOT NULL,
    cleared_at timestamp(6) without time zone,
    sentinel_request_id character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.display_posts FORCE ROW LEVEL SECURITY;


--
-- Name: displays; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.displays (
    id character varying NOT NULL,
    name character varying,
    kind character varying NOT NULL,
    model character varying NOT NULL,
    roles character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    width integer NOT NULL,
    height integer NOT NULL,
    rotate integer DEFAULT 0 NOT NULL,
    depth integer DEFAULT 1 NOT NULL,
    realm character varying DEFAULT 'household'::character varying NOT NULL,
    owner_id bigint,
    token character varying NOT NULL,
    mac character varying,
    friendly_id character varying,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    max_sleep integer DEFAULT 300 NOT NULL,
    rotation jsonb DEFAULT '[]'::jsonb NOT NULL,
    battery_mv integer,
    rssi integer,
    firmware character varying,
    last_seen_at timestamp(6) without time zone,
    last_sleep integer,
    log jsonb DEFAULT '[]'::jsonb NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    rotation_shift bigint DEFAULT 0 NOT NULL
);


--
-- Name: entities; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entities (
    id character varying NOT NULL,
    kind character varying NOT NULL,
    name character varying NOT NULL,
    aliases character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    ref character varying,
    created_by character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: gofer_key_changes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.gofer_key_changes (
    id character varying NOT NULL,
    browser_id character varying NOT NULL,
    key_name character varying NOT NULL,
    decider_id bigint NOT NULL,
    domains_before jsonb,
    domains_after jsonb DEFAULT '[]'::jsonb NOT NULL,
    rationale text,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: group_memberships; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.group_memberships (
    id character varying NOT NULL,
    group_id character varying NOT NULL,
    person_id character varying NOT NULL,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.group_memberships FORCE ROW LEVEL SECURITY;


--
-- Name: guidance_changes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.guidance_changes (
    id character varying NOT NULL,
    sentinel_policy_id bigint NOT NULL,
    petition_id character varying,
    source character varying NOT NULL,
    decided_by character varying NOT NULL,
    decider_id bigint,
    old_guidance text,
    new_guidance text,
    rationale text,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    old_constraints jsonb,
    new_constraints jsonb,
    old_effect character varying,
    new_effect character varying,
    old_release jsonb,
    new_release jsonb
);


--
-- Name: herald_key_changes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.herald_key_changes (
    id character varying NOT NULL,
    text_backend_id character varying NOT NULL,
    key_name character varying NOT NULL,
    decider_id bigint NOT NULL,
    key_before jsonb,
    key_after jsonb NOT NULL,
    rationale text,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: intention_verdicts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.intention_verdicts (
    id character varying NOT NULL,
    intention_id character varying NOT NULL,
    week date NOT NULL,
    value numeric,
    outcome character varying NOT NULL,
    terms jsonb NOT NULL,
    stake_owed numeric DEFAULT 0.0 NOT NULL,
    stake_state character varying DEFAULT 'none'::character varying NOT NULL,
    evidence text NOT NULL,
    judged_by_id bigint NOT NULL,
    surface character varying,
    sentinel_request_id character varying,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    stake_due_at timestamp(6) without time zone,
    disputed_at timestamp(6) without time zone,
    dispute text,
    ruling character varying,
    ruling_reason text,
    ruled_by character varying,
    stake_recipient character varying,
    stake_receipt jsonb,
    stake_attempts jsonb DEFAULT '[]'::jsonb NOT NULL,
    stake_mission_id character varying,
    stake_settled_at timestamp(6) without time zone
);

ALTER TABLE ONLY public.intention_verdicts FORCE ROW LEVEL SECURITY;


--
-- Name: intentions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.intentions (
    id character varying NOT NULL,
    principal_id bigint NOT NULL,
    name character varying NOT NULL,
    title character varying NOT NULL,
    direction character varying NOT NULL,
    threshold numeric NOT NULL,
    unit character varying NOT NULL,
    measure text NOT NULL,
    stake numeric DEFAULT 0.0 NOT NULL,
    currency character varying DEFAULT 'USD'::character varying NOT NULL,
    reward text,
    witnesses character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    starts_on date NOT NULL,
    ends_on date,
    amendments jsonb DEFAULT '[]'::jsonb NOT NULL,
    realm character varying NOT NULL,
    created_by_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    forfeit_to character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    arbiter character varying
);

ALTER TABLE ONLY public.intentions FORCE ROW LEVEL SECURITY;


--
-- Name: irc_channels; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.irc_channels (
    id bigint NOT NULL,
    name character varying NOT NULL,
    kind character varying DEFAULT 'channel'::character varying NOT NULL,
    realm character varying NOT NULL,
    topic character varying,
    topic_by character varying,
    topic_at timestamp(6) without time zone,
    created_by_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    pulse jsonb,
    pulse_state jsonb DEFAULT '{}'::jsonb NOT NULL,
    company_at timestamp(6) without time zone
);

ALTER TABLE ONLY public.irc_channels FORCE ROW LEVEL SECURITY;


--
-- Name: irc_channels_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.irc_channels_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: irc_channels_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.irc_channels_id_seq OWNED BY public.irc_channels.id;


--
-- Name: irc_lines; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.irc_lines (
    id bigint NOT NULL,
    irc_channel_id bigint NOT NULL,
    sender_id bigint,
    nick character varying NOT NULL,
    kind character varying DEFAULT 'say'::character varying NOT NULL,
    body text NOT NULL,
    realm character varying NOT NULL,
    sentinel_request_id character varying,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.irc_lines FORCE ROW LEVEL SECURITY;


--
-- Name: irc_lines_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.irc_lines_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: irc_lines_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.irc_lines_id_seq OWNED BY public.irc_lines.id;


--
-- Name: irc_memberships; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.irc_memberships (
    id bigint NOT NULL,
    irc_channel_id bigint NOT NULL,
    principal_id bigint NOT NULL,
    read_line_id bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: irc_memberships_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.irc_memberships_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: irc_memberships_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.irc_memberships_id_seq OWNED BY public.irc_memberships.id;


--
-- Name: irc_seeds; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.irc_seeds (
    id bigint NOT NULL,
    irc_channel_id bigint NOT NULL,
    realm character varying NOT NULL,
    kind character varying NOT NULL,
    title character varying,
    body text NOT NULL,
    key character varying,
    source jsonb DEFAULT '{}'::jsonb NOT NULL,
    taken_by_id bigint,
    taken_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    meant_for_id bigint
);

ALTER TABLE ONLY public.irc_seeds FORCE ROW LEVEL SECURITY;


--
-- Name: irc_seeds_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.irc_seeds_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: irc_seeds_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.irc_seeds_id_seq OWNED BY public.irc_seeds.id;


--
-- Name: location_fixes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.location_fixes (
    id character varying NOT NULL,
    principal_id bigint NOT NULL,
    at timestamp(6) without time zone NOT NULL,
    latitude double precision NOT NULL,
    longitude double precision NOT NULL,
    accuracy double precision NOT NULL,
    altitude double precision,
    speed double precision,
    course double precision,
    surface character varying NOT NULL,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    still boolean DEFAULT false NOT NULL
);

ALTER TABLE ONLY public.location_fixes FORCE ROW LEVEL SECURITY;


--
-- Name: mail_backends; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mail_backends (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.mail_backends FORCE ROW LEVEL SECURITY;


--
-- Name: message_nodes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.message_nodes (
    content_hash character varying NOT NULL,
    conversation_id character varying NOT NULL,
    parent_hash character varying,
    realm character varying NOT NULL,
    role character varying NOT NULL,
    speaker character varying,
    kind character varying DEFAULT 'text'::character varying NOT NULL,
    content text NOT NULL,
    meta jsonb DEFAULT '{}'::jsonb NOT NULL,
    prompt_snapshot_hash character varying,
    created_at timestamp(6) without time zone NOT NULL,
    attachments jsonb DEFAULT '[]'::jsonb NOT NULL
);

ALTER TABLE ONLY public.message_nodes FORCE ROW LEVEL SECURITY;


--
-- Name: metric_points; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.metric_points (
    id character varying NOT NULL,
    metric_id character varying NOT NULL,
    at timestamp(6) without time zone NOT NULL,
    value numeric NOT NULL,
    note text,
    source text,
    written_by_id bigint NOT NULL,
    surface character varying,
    sentinel_request_id character varying,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.metric_points FORCE ROW LEVEL SECURITY;


--
-- Name: metrics; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.metrics (
    id character varying NOT NULL,
    name character varying NOT NULL,
    title character varying NOT NULL,
    unit character varying NOT NULL,
    measure text NOT NULL,
    aggregate character varying DEFAULT 'sum'::character varying NOT NULL,
    period character varying DEFAULT 'week'::character varying NOT NULL,
    better character varying NOT NULL,
    target numeric,
    tolerance numeric DEFAULT 0.0 NOT NULL,
    principal_id bigint NOT NULL,
    proposed_by_id bigint,
    sentinel_request_id character varying,
    retired_at timestamp(6) without time zone,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.metrics FORCE ROW LEVEL SECURITY;


--
-- Name: mission_trajectories; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mission_trajectories (
    id character varying NOT NULL,
    mission_id character varying NOT NULL,
    realm character varying NOT NULL,
    attempt integer DEFAULT 1 NOT NULL,
    session character varying NOT NULL,
    path character varying NOT NULL,
    lines integer DEFAULT 0 NOT NULL,
    bytes integer DEFAULT 0 NOT NULL,
    body bytea NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.mission_trajectories FORCE ROW LEVEL SECURITY;


--
-- Name: missions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.missions (
    id character varying NOT NULL,
    assignee_id bigint NOT NULL,
    created_by_id bigint,
    title character varying NOT NULL,
    brief text,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    priority integer DEFAULT 0 NOT NULL,
    realm character varying NOT NULL,
    status character varying DEFAULT 'queued'::character varying NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    lease_token character varying,
    leased_at timestamp(6) without time zone,
    lease_expires_at timestamp(6) without time zone,
    result jsonb,
    error text,
    sentinel_request_id character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    schedule_id character varying,
    attachments jsonb DEFAULT '[]'::jsonb NOT NULL
);

ALTER TABLE ONLY public.missions FORCE ROW LEVEL SECURITY;


--
-- Name: model_prices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.model_prices (
    model character varying NOT NULL,
    input numeric(10,4) DEFAULT 0.0 NOT NULL,
    output numeric(10,4) DEFAULT 0.0 NOT NULL,
    cache_read numeric(10,4) DEFAULT 0.0 NOT NULL,
    cache_write numeric(10,4) DEFAULT 0.0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    note character varying,
    effective_from date
);


--
-- Name: model_roles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.model_roles (
    id bigint NOT NULL,
    role character varying NOT NULL,
    chain jsonb DEFAULT '[]'::jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: model_roles_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.model_roles_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: model_roles_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.model_roles_id_seq OWNED BY public.model_roles.id;


--
-- Name: note_backends; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.note_backends (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    agent_id bigint
);

ALTER TABLE ONLY public.note_backends FORCE ROW LEVEL SECURITY;


--
-- Name: observations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.observations (
    id character varying NOT NULL,
    entity_id character varying NOT NULL,
    author_entity_id character varying,
    kind character varying DEFAULT 'note'::character varying NOT NULL,
    body text NOT NULL,
    realm character varying NOT NULL,
    principal_id bigint,
    surface character varying NOT NULL,
    conversation_id character varying,
    node_hash character varying,
    evidence character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    source jsonb DEFAULT '{}'::jsonb NOT NULL,
    observed_at timestamp(6) without time zone NOT NULL,
    embedding public.vector,
    embedding_model character varying,
    supersedes_id character varying,
    superseded_by_id character varying,
    retired_at timestamp(6) without time zone,
    retired_by character varying,
    retire_reason text,
    document tsvector GENERATED ALWAYS AS (to_tsvector('english'::regconfig, body)) STORED,
    txid bigint DEFAULT ((pg_current_xact_id())::text)::bigint NOT NULL,
    seq bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.observations FORCE ROW LEVEL SECURITY;


--
-- Name: observations_seq_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.observations_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: observations_seq_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.observations_seq_seq OWNED BY public.observations.seq;


--
-- Name: people; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.people (
    id character varying NOT NULL,
    display_name character varying NOT NULL,
    names character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    key_dates jsonb DEFAULT '[]'::jsonb NOT NULL,
    automated boolean DEFAULT false NOT NULL,
    cadence_days integer,
    realm character varying NOT NULL,
    principal_id bigint,
    created_by_id bigint,
    merged_into_id character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.people FORCE ROW LEVEL SECURITY;


--
-- Name: people_cursors; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.people_cursors (
    id character varying NOT NULL,
    source character varying NOT NULL,
    cursor text,
    synced_at timestamp(6) without time zone,
    last_error text,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.people_cursors FORCE ROW LEVEL SECURITY;


--
-- Name: people_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.people_events (
    id character varying NOT NULL,
    person_id character varying,
    group_id character varying,
    at timestamp(6) without time zone NOT NULL,
    kind character varying NOT NULL,
    direction character varying,
    channel character varying,
    summary text,
    source_kind character varying NOT NULL,
    source_ref character varying,
    principal_id bigint,
    recorded_by_id bigint NOT NULL,
    surface character varying,
    sentinel_request_id character varying,
    supersedes_id character varying,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.people_events FORCE ROW LEVEL SECURITY;


--
-- Name: people_groups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.people_groups (
    id character varying NOT NULL,
    name character varying NOT NULL,
    chat_ref character varying,
    realm character varying NOT NULL,
    principal_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.people_groups FORCE ROW LEVEL SECURITY;


--
-- Name: people_loops; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.people_loops (
    id character varying NOT NULL,
    person_id character varying,
    group_id character varying,
    principal_id bigint,
    kind character varying NOT NULL,
    channel character varying,
    handle_id character varying,
    opened_by_id character varying NOT NULL,
    latest_event_id character varying NOT NULL,
    opened_at timestamp(6) without time zone NOT NULL,
    summary text,
    state character varying DEFAULT 'open'::character varying NOT NULL,
    closed_by_id character varying,
    closed_at timestamp(6) without time zone,
    snoozed_until timestamp(6) without time zone,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.people_loops FORCE ROW LEVEL SECURITY;


--
-- Name: people_notes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.people_notes (
    id character varying NOT NULL,
    person_id character varying,
    group_id character varying,
    body text NOT NULL,
    author_id bigint NOT NULL,
    surface character varying,
    sentinel_request_id character varying,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.people_notes FORCE ROW LEVEL SECURITY;


--
-- Name: person_handles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.person_handles (
    id character varying NOT NULL,
    person_id character varying NOT NULL,
    kind character varying NOT NULL,
    address character varying NOT NULL,
    label character varying,
    opens_loops boolean DEFAULT true NOT NULL,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.person_handles FORCE ROW LEVEL SECURITY;


--
-- Name: persona_sheet_applied_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.persona_sheet_applied_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: persona_sheet_revisions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.persona_sheet_revisions (
    id character varying NOT NULL,
    persona_id character varying NOT NULL,
    version bigint NOT NULL,
    kind character varying DEFAULT 'edit'::character varying NOT NULL,
    realm character varying NOT NULL,
    ops jsonb DEFAULT '[]'::jsonb NOT NULL,
    rationale text,
    citations character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    status character varying DEFAULT 'proposed'::character varying NOT NULL,
    proposed_by_id bigint,
    proposed_via character varying NOT NULL,
    provenance jsonb DEFAULT '{}'::jsonb NOT NULL,
    rollback_to bigint,
    decided_by_id bigint,
    decided_at timestamp(6) without time zone,
    applied_seq bigint,
    reverted_by_id character varying,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.persona_sheet_revisions FORCE ROW LEVEL SECURITY;


--
-- Name: persona_sheet_revisions_version_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.persona_sheet_revisions_version_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: persona_sheet_revisions_version_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.persona_sheet_revisions_version_seq OWNED BY public.persona_sheet_revisions.version;


--
-- Name: personas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.personas (
    id character varying NOT NULL,
    key character varying NOT NULL,
    name character varying NOT NULL,
    prompt jsonb DEFAULT '{}'::jsonb NOT NULL,
    model_role character varying,
    voice_id character varying,
    card_import jsonb,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    entity_id character varying,
    memory jsonb DEFAULT '{}'::jsonb NOT NULL,
    clock jsonb DEFAULT '{}'::jsonb NOT NULL,
    tools jsonb DEFAULT '{}'::jsonb NOT NULL,
    life jsonb DEFAULT '{}'::jsonb NOT NULL,
    wake jsonb DEFAULT '{}'::jsonb NOT NULL,
    dose jsonb DEFAULT '{}'::jsonb NOT NULL,
    sleep jsonb DEFAULT '{}'::jsonb NOT NULL,
    slip jsonb DEFAULT '{}'::jsonb NOT NULL
);


--
-- Name: petitions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.petitions (
    id character varying NOT NULL,
    principal_id bigint NOT NULL,
    want text NOT NULL,
    capability_name character varying,
    arguments jsonb DEFAULT '{}'::jsonb NOT NULL,
    reason text,
    surface character varying NOT NULL,
    realm character varying NOT NULL,
    on_mission_id character varying,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    action character varying,
    decided_by character varying,
    rationale text,
    decider_id bigint,
    review jsonb DEFAULT '{}'::jsonb NOT NULL,
    effect character varying,
    spec jsonb DEFAULT '{}'::jsonb NOT NULL,
    sentinel_policy_id bigint,
    mission_id character varying,
    pull_request character varying,
    error text,
    decided_at timestamp(6) without time zone,
    settled_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.petitions FORCE ROW LEVEL SECURITY;


--
-- Name: places; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.places (
    id character varying NOT NULL,
    principal_id bigint NOT NULL,
    name character varying,
    home boolean DEFAULT false NOT NULL,
    private boolean DEFAULT false NOT NULL,
    latitude double precision NOT NULL,
    longitude double precision NOT NULL,
    radius double precision DEFAULT 100.0 NOT NULL,
    realm character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.places FORCE ROW LEVEL SECURITY;


--
-- Name: plugins; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.plugins (
    id bigint NOT NULL,
    namespace character varying NOT NULL,
    plugin_type character varying NOT NULL,
    principal_id bigint NOT NULL,
    owner_id bigint,
    base_url character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    key character varying,
    previous_key character varying,
    key_confirmed_at timestamp(6) without time zone,
    signed_since timestamp(6) without time zone,
    manifest_revision bigint,
    manifest_digest character varying,
    refreshed_at timestamp(6) without time zone,
    announced_at timestamp(6) without time zone
);


--
-- Name: plugins_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.plugins_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: plugins_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.plugins_id_seq OWNED BY public.plugins.id;


--
-- Name: presets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.presets (
    id bigint NOT NULL,
    key character varying NOT NULL,
    name character varying NOT NULL,
    stages jsonb DEFAULT '[]'::jsonb NOT NULL,
    params jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: presets_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.presets_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: presets_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.presets_id_seq OWNED BY public.presets.id;


--
-- Name: principals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.principals (
    id bigint NOT NULL,
    kind character varying NOT NULL,
    name character varying NOT NULL,
    max_clearance character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    channel character varying,
    accepts_lower_messages boolean DEFAULT false NOT NULL,
    oidc_subject character varying,
    capabilities_frozen_at timestamp(6) without time zone,
    capabilities_freeze_reason text,
    claim_scrutiny_remaining integer DEFAULT 0 NOT NULL,
    irc_floor character varying
);


--
-- Name: principals_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.principals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: principals_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.principals_id_seq OWNED BY public.principals.id;


--
-- Name: prompt_snapshots; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.prompt_snapshots (
    digest character varying NOT NULL,
    conversation_id character varying NOT NULL,
    realm character varying NOT NULL,
    assembled jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.prompt_snapshots FORCE ROW LEVEL SECURITY;


--
-- Name: providers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.providers (
    id bigint NOT NULL,
    slug character varying NOT NULL,
    kind character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    transient boolean DEFAULT false NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: providers_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.providers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: providers_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.providers_id_seq OWNED BY public.providers.id;


--
-- Name: realms; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.realms (
    slug character varying NOT NULL,
    rank integer NOT NULL
);


--
-- Name: record_collections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.record_collections (
    id character varying NOT NULL,
    name character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    key_path character varying NOT NULL,
    schema jsonb,
    schema_version integer DEFAULT 1 NOT NULL,
    description text NOT NULL,
    notify jsonb DEFAULT '{}'::jsonb NOT NULL,
    proposed_by_id bigint,
    sentinel_request_id character varying,
    retracted_at timestamp(6) without time zone,
    retracted_by_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    embed_path character varying
);

ALTER TABLE ONLY public.record_collections FORCE ROW LEVEL SECURITY;


--
-- Name: record_versions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.record_versions (
    id character varying NOT NULL,
    record_id character varying NOT NULL,
    collection_id character varying NOT NULL,
    realm character varying NOT NULL,
    version integer NOT NULL,
    schema_version integer NOT NULL,
    data jsonb NOT NULL,
    links character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    observed_at timestamp(6) without time zone NOT NULL,
    source text,
    retracted boolean DEFAULT false NOT NULL,
    reason text,
    principal_id bigint NOT NULL,
    surface character varying,
    sentinel_request_id character varying,
    mission_id character varying,
    txid bigint DEFAULT ((pg_current_xact_id())::text)::bigint NOT NULL,
    seq bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.record_versions FORCE ROW LEVEL SECURITY;


--
-- Name: record_versions_seq_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.record_versions_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: record_versions_seq_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.record_versions_seq_seq OWNED BY public.record_versions.seq;


--
-- Name: records; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.records (
    id character varying NOT NULL,
    collection_id character varying NOT NULL,
    realm character varying NOT NULL,
    key character varying NOT NULL,
    version integer NOT NULL,
    schema_version integer NOT NULL,
    data jsonb NOT NULL,
    links character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    observed_at timestamp(6) without time zone NOT NULL,
    source text,
    written_by_id bigint NOT NULL,
    surface character varying,
    retracted_at timestamp(6) without time zone,
    document tsvector GENERATED ALWAYS AS (jsonb_to_tsvector('simple'::regconfig, data, '["string", "numeric"]'::jsonb)) STORED,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    embedding public.vector,
    embedding_model character varying
);

ALTER TABLE ONLY public.records FORCE ROW LEVEL SECURITY;


--
-- Name: schedules; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schedules (
    id character varying NOT NULL,
    name character varying NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    cron character varying NOT NULL,
    time_zone character varying DEFAULT 'Etc/UTC'::character varying NOT NULL,
    assignee_id bigint NOT NULL,
    created_by_id bigint,
    realm character varying NOT NULL,
    title character varying NOT NULL,
    brief text,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    priority integer DEFAULT 0 NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    next_fire_at timestamp(6) without time zone,
    last_fired_at timestamp(6) without time zone,
    last_mission_id character varying,
    fired_count integer DEFAULT 0 NOT NULL,
    skipped_count integer DEFAULT 0 NOT NULL,
    last_skipped_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.schedules FORCE ROW LEVEL SECURITY;


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    version character varying NOT NULL
);


--
-- Name: sentinel_policies; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sentinel_policies (
    id bigint NOT NULL,
    principal_id bigint,
    capability character varying DEFAULT '*'::character varying NOT NULL,
    effect character varying NOT NULL,
    constraints jsonb DEFAULT '{}'::jsonb NOT NULL,
    limits jsonb DEFAULT '{}'::jsonb NOT NULL,
    guidance text,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    release jsonb DEFAULT '{}'::jsonb NOT NULL
);


--
-- Name: sentinel_policies_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sentinel_policies_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sentinel_policies_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sentinel_policies_id_seq OWNED BY public.sentinel_policies.id;


--
-- Name: sentinel_requests; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sentinel_requests (
    id character varying NOT NULL,
    principal_id bigint NOT NULL,
    capability_id bigint NOT NULL,
    arguments jsonb DEFAULT '{}'::jsonb NOT NULL,
    reason text,
    surface character varying NOT NULL,
    realm character varying NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    decision character varying,
    decided_by character varying,
    rationale text,
    decider_id bigint,
    review jsonb DEFAULT '{}'::jsonb NOT NULL,
    result jsonb,
    error text,
    mission_id character varying,
    on_mission_id character varying,
    decided_at timestamp(6) without time zone,
    executed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    contract_revision integer,
    release jsonb
);

ALTER TABLE ONLY public.sentinel_requests FORCE ROW LEVEL SECURITY;


--
-- Name: shell_hosts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.shell_hosts (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    principal_id bigint NOT NULL,
    agent_id bigint,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    about character varying,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.shell_hosts FORCE ROW LEVEL SECURITY;


--
-- Name: sign_in_grants; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sign_in_grants (
    id bigint NOT NULL,
    code_digest character varying NOT NULL,
    principal_id bigint NOT NULL,
    code_challenge character varying NOT NULL,
    surface character varying NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    redeemed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    purpose character varying DEFAULT 'sign_in'::character varying NOT NULL
);


--
-- Name: sign_in_grants_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sign_in_grants_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sign_in_grants_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sign_in_grants_id_seq OWNED BY public.sign_in_grants.id;


--
-- Name: situation_observations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.situation_observations (
    id character varying NOT NULL,
    person_id bigint NOT NULL,
    kind character varying NOT NULL,
    slot character varying,
    value jsonb DEFAULT '{}'::jsonb NOT NULL,
    realm character varying NOT NULL,
    basis character varying NOT NULL,
    source jsonb DEFAULT '{}'::jsonb NOT NULL,
    observed_at timestamp(6) without time zone NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    ended_at timestamp(6) without time zone,
    ended_by_id bigint,
    txid bigint DEFAULT ((pg_current_xact_id())::text)::bigint NOT NULL,
    seq bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.situation_observations FORCE ROW LEVEL SECURITY;


--
-- Name: situation_observations_seq_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.situation_observations_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: situation_observations_seq_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.situation_observations_seq_seq OWNED BY public.situation_observations.seq;


--
-- Name: stake_recipients; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stake_recipients (
    id character varying NOT NULL,
    name character varying NOT NULL,
    title character varying NOT NULL,
    url character varying NOT NULL,
    domains character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    note text,
    yearly_cap numeric,
    enabled boolean DEFAULT true NOT NULL,
    realm character varying NOT NULL,
    created_by_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.stake_recipients FORCE ROW LEVEL SECURITY;


--
-- Name: surface_correspondents; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.surface_correspondents (
    id bigint NOT NULL,
    plugin_id bigint NOT NULL,
    agent_id bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: surface_correspondents_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.surface_correspondents_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: surface_correspondents_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.surface_correspondents_id_seq OWNED BY public.surface_correspondents.id;


--
-- Name: text_backends; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.text_backends (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.text_backends FORCE ROW LEVEL SECURITY;


--
-- Name: todo_backends; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.todo_backends (
    id character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    principal_id bigint NOT NULL,
    realm character varying NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    "primary" boolean DEFAULT false NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.todo_backends FORCE ROW LEVEL SECURITY;


--
-- Name: usage_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usage_events (
    id bigint NOT NULL,
    principal_id bigint,
    surface character varying,
    role character varying,
    provider character varying,
    model character varying,
    units jsonb DEFAULT '{}'::jsonb NOT NULL,
    cost numeric(10,6),
    ref character varying,
    created_at timestamp(6) without time zone NOT NULL,
    operation character varying,
    status character varying DEFAULT 'success'::character varying NOT NULL,
    duration_ms integer,
    error text,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    snapshot_digest character varying,
    realm character varying,
    stop_reason character varying,
    tool_names character varying[] DEFAULT '{}'::character varying[] NOT NULL
);


--
-- Name: usage_events_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.usage_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: usage_events_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.usage_events_id_seq OWNED BY public.usage_events.id;


--
-- Name: usage_payloads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usage_payloads (
    usage_event_id bigint NOT NULL,
    realm character varying NOT NULL,
    request jsonb,
    response jsonb,
    created_at timestamp(6) without time zone NOT NULL
);

ALTER TABLE ONLY public.usage_payloads FORCE ROW LEVEL SECURITY;


--
-- Name: ward_assets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ward_assets (
    id character varying NOT NULL,
    ref character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    host character varying,
    role character varying,
    source character varying NOT NULL,
    exposure character varying,
    image character varying,
    tag character varying,
    digest character varying,
    components jsonb DEFAULT '{}'::jsonb NOT NULL,
    declared jsonb DEFAULT '{}'::jsonb NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    last_seen_at timestamp(6) without time zone,
    gone_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: ward_checks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ward_checks (
    slug character varying NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    interval_seconds integer DEFAULT 604800 NOT NULL,
    grace_seconds integer DEFAULT 86400 NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    last_completed_at timestamp(6) without time zone,
    last_run_id character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: ward_findings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ward_findings (
    id character varying NOT NULL,
    check_slug character varying NOT NULL,
    fingerprint character varying NOT NULL,
    level character varying NOT NULL,
    subject character varying NOT NULL,
    message text NOT NULL,
    occurrences integer DEFAULT 1 NOT NULL,
    first_seen_at timestamp(6) without time zone NOT NULL,
    last_seen_at timestamp(6) without time zone NOT NULL,
    first_run_id character varying,
    last_run_id character varying,
    resolved_at timestamp(6) without time zone,
    resolved_run_id character varying,
    acknowledged_at timestamp(6) without time zone,
    acknowledged_by_id bigint,
    ack_note text,
    ack_until timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: ward_notes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ward_notes (
    id character varying NOT NULL,
    subject character varying NOT NULL,
    body text NOT NULL,
    author_id bigint,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: ward_observations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ward_observations (
    id character varying NOT NULL,
    asset_id character varying NOT NULL,
    component character varying NOT NULL,
    version character varying,
    digest character varying,
    source character varying NOT NULL,
    principal_id bigint,
    started_at timestamp(6) without time zone,
    first_seen_at timestamp(6) without time zone NOT NULL,
    last_seen_at timestamp(6) without time zone NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: ward_runs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ward_runs (
    id character varying NOT NULL,
    check_slug character varying NOT NULL,
    principal_id bigint,
    started_at timestamp(6) without time zone,
    finished_at timestamp(6) without time zone,
    exit_code integer,
    complete boolean DEFAULT false NOT NULL,
    counts jsonb DEFAULT '{}'::jsonb NOT NULL,
    lines jsonb DEFAULT '[]'::jsonb NOT NULL,
    diff jsonb DEFAULT '{}'::jsonb NOT NULL,
    triage jsonb,
    mission_id character varying,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: ward_threat_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ward_threat_events (
    id character varying NOT NULL,
    threat_id character varying NOT NULL,
    kind character varying NOT NULL,
    from_status character varying,
    to_status character varying,
    principal_id bigint,
    body text,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: ward_threats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ward_threats (
    id character varying NOT NULL,
    kind character varying NOT NULL,
    title text NOT NULL,
    cve_ids character varying[] DEFAULT '{}'::character varying[] NOT NULL,
    component character varying,
    fixed_versions jsonb DEFAULT '{}'::jsonb NOT NULL,
    gotchas jsonb DEFAULT '[]'::jsonb NOT NULL,
    sources jsonb DEFAULT '[]'::jsonb NOT NULL,
    reported_by_id bigint,
    claimed_severity character varying,
    assessed_severity character varying,
    confidence character varying,
    exploited boolean DEFAULT false NOT NULL,
    actor character varying,
    target character varying,
    affected jsonb DEFAULT '[]'::jsonb NOT NULL,
    status character varying DEFAULT 'reported'::character varying NOT NULL,
    posture jsonb DEFAULT '[]'::jsonb NOT NULL,
    proposals jsonb DEFAULT '[]'::jsonb NOT NULL,
    passes jsonb DEFAULT '[]'::jsonb NOT NULL,
    resolution jsonb,
    upstream jsonb,
    enrichment jsonb,
    expires_at timestamp(6) without time zone,
    window_days integer,
    review_at timestamp(6) without time zone,
    accepted_reason text,
    accepted_by_id bigint,
    todo_id character varying,
    schedule_id character varying,
    resolved_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: api_keys id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.api_keys ALTER COLUMN id SET DEFAULT nextval('public.api_keys_id_seq'::regclass);


--
-- Name: artifact_remarks seq; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_remarks ALTER COLUMN seq SET DEFAULT nextval('public.artifact_remarks_seq_seq'::regclass);


--
-- Name: branches id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.branches ALTER COLUMN id SET DEFAULT nextval('public.branches_id_seq'::regclass);


--
-- Name: calendar_contributors id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_contributors ALTER COLUMN id SET DEFAULT nextval('public.calendar_contributors_id_seq'::regclass);


--
-- Name: capabilities id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.capabilities ALTER COLUMN id SET DEFAULT nextval('public.capabilities_id_seq'::regclass);


--
-- Name: computers id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.computers ALTER COLUMN id SET DEFAULT nextval('public.computers_id_seq'::regclass);


--
-- Name: daybook_settings id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daybook_settings ALTER COLUMN id SET DEFAULT nextval('public.daybook_settings_id_seq'::regclass);


--
-- Name: devices id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.devices ALTER COLUMN id SET DEFAULT nextval('public.devices_id_seq'::regclass);


--
-- Name: irc_channels id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_channels ALTER COLUMN id SET DEFAULT nextval('public.irc_channels_id_seq'::regclass);


--
-- Name: irc_lines id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_lines ALTER COLUMN id SET DEFAULT nextval('public.irc_lines_id_seq'::regclass);


--
-- Name: irc_memberships id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_memberships ALTER COLUMN id SET DEFAULT nextval('public.irc_memberships_id_seq'::regclass);


--
-- Name: irc_seeds id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_seeds ALTER COLUMN id SET DEFAULT nextval('public.irc_seeds_id_seq'::regclass);


--
-- Name: model_roles id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.model_roles ALTER COLUMN id SET DEFAULT nextval('public.model_roles_id_seq'::regclass);


--
-- Name: observations seq; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.observations ALTER COLUMN seq SET DEFAULT nextval('public.observations_seq_seq'::regclass);


--
-- Name: persona_sheet_revisions version; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.persona_sheet_revisions ALTER COLUMN version SET DEFAULT nextval('public.persona_sheet_revisions_version_seq'::regclass);


--
-- Name: plugins id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plugins ALTER COLUMN id SET DEFAULT nextval('public.plugins_id_seq'::regclass);


--
-- Name: presets id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.presets ALTER COLUMN id SET DEFAULT nextval('public.presets_id_seq'::regclass);


--
-- Name: principals id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.principals ALTER COLUMN id SET DEFAULT nextval('public.principals_id_seq'::regclass);


--
-- Name: providers id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.providers ALTER COLUMN id SET DEFAULT nextval('public.providers_id_seq'::regclass);


--
-- Name: record_versions seq; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.record_versions ALTER COLUMN seq SET DEFAULT nextval('public.record_versions_seq_seq'::regclass);


--
-- Name: sentinel_policies id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sentinel_policies ALTER COLUMN id SET DEFAULT nextval('public.sentinel_policies_id_seq'::regclass);


--
-- Name: sign_in_grants id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sign_in_grants ALTER COLUMN id SET DEFAULT nextval('public.sign_in_grants_id_seq'::regclass);


--
-- Name: situation_observations seq; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.situation_observations ALTER COLUMN seq SET DEFAULT nextval('public.situation_observations_seq_seq'::regclass);


--
-- Name: surface_correspondents id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.surface_correspondents ALTER COLUMN id SET DEFAULT nextval('public.surface_correspondents_id_seq'::regclass);


--
-- Name: usage_events id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_events ALTER COLUMN id SET DEFAULT nextval('public.usage_events_id_seq'::regclass);


--
-- Name: activity_spans activity_spans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.activity_spans
    ADD CONSTRAINT activity_spans_pkey PRIMARY KEY (id);


--
-- Name: agent_messages agent_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.agent_messages
    ADD CONSTRAINT agent_messages_pkey PRIMARY KEY (id);


--
-- Name: api_keys api_keys_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.api_keys
    ADD CONSTRAINT api_keys_pkey PRIMARY KEY (id);


--
-- Name: ar_internal_metadata ar_internal_metadata_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ar_internal_metadata
    ADD CONSTRAINT ar_internal_metadata_pkey PRIMARY KEY (key);


--
-- Name: artifact_remarks artifact_remarks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_remarks
    ADD CONSTRAINT artifact_remarks_pkey PRIMARY KEY (id);


--
-- Name: artifact_uploads artifact_uploads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_uploads
    ADD CONSTRAINT artifact_uploads_pkey PRIMARY KEY (id);


--
-- Name: artifact_versions artifact_versions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_versions
    ADD CONSTRAINT artifact_versions_pkey PRIMARY KEY (id);


--
-- Name: artifacts artifacts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifacts
    ADD CONSTRAINT artifacts_pkey PRIMARY KEY (id);


--
-- Name: audio_clips audio_clips_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audio_clips
    ADD CONSTRAINT audio_clips_pkey PRIMARY KEY (realm, key);


--
-- Name: authorization_claims authorization_claims_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.authorization_claims
    ADD CONSTRAINT authorization_claims_pkey PRIMARY KEY (id);


--
-- Name: blobs blobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.blobs
    ADD CONSTRAINT blobs_pkey PRIMARY KEY (realm, digest);


--
-- Name: board_posts board_posts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.board_posts
    ADD CONSTRAINT board_posts_pkey PRIMARY KEY (id);


--
-- Name: branches branches_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.branches
    ADD CONSTRAINT branches_pkey PRIMARY KEY (id);


--
-- Name: browse_sessions browse_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.browse_sessions
    ADD CONSTRAINT browse_sessions_pkey PRIMARY KEY (id);


--
-- Name: browsers browsers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.browsers
    ADD CONSTRAINT browsers_pkey PRIMARY KEY (id);


--
-- Name: budget_backends budget_backends_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budget_backends
    ADD CONSTRAINT budget_backends_pkey PRIMARY KEY (id);


--
-- Name: calendar_backends calendar_backends_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_backends
    ADD CONSTRAINT calendar_backends_pkey PRIMARY KEY (id);


--
-- Name: calendar_contributors calendar_contributors_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_contributors
    ADD CONSTRAINT calendar_contributors_pkey PRIMARY KEY (id);


--
-- Name: calendar_events calendar_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_events
    ADD CONSTRAINT calendar_events_pkey PRIMARY KEY (id);


--
-- Name: capabilities capabilities_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.capabilities
    ADD CONSTRAINT capabilities_pkey PRIMARY KEY (id);


--
-- Name: cast_episodes cast_episodes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cast_episodes
    ADD CONSTRAINT cast_episodes_pkey PRIMARY KEY (id);


--
-- Name: cast_segments cast_segments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cast_segments
    ADD CONSTRAINT cast_segments_pkey PRIMARY KEY (id);


--
-- Name: casts casts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.casts
    ADD CONSTRAINT casts_pkey PRIMARY KEY (id);


--
-- Name: code_repos code_repos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.code_repos
    ADD CONSTRAINT code_repos_pkey PRIMARY KEY (id);


--
-- Name: computers computers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.computers
    ADD CONSTRAINT computers_pkey PRIMARY KEY (id);


--
-- Name: console_sessions console_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.console_sessions
    ADD CONSTRAINT console_sessions_pkey PRIMARY KEY (id);


--
-- Name: consoles consoles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.consoles
    ADD CONSTRAINT consoles_pkey PRIMARY KEY (id);


--
-- Name: conversations conversations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversations
    ADD CONSTRAINT conversations_pkey PRIMARY KEY (id);


--
-- Name: daybook_entries daybook_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daybook_entries
    ADD CONSTRAINT daybook_entries_pkey PRIMARY KEY (id);


--
-- Name: daybook_settings daybook_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daybook_settings
    ADD CONSTRAINT daybook_settings_pkey PRIMARY KEY (id);


--
-- Name: devices devices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.devices
    ADD CONSTRAINT devices_pkey PRIMARY KEY (id);


--
-- Name: display_boards display_boards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.display_boards
    ADD CONSTRAINT display_boards_pkey PRIMARY KEY (id);


--
-- Name: display_frames display_frames_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.display_frames
    ADD CONSTRAINT display_frames_pkey PRIMARY KEY (id);


--
-- Name: display_posts display_posts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.display_posts
    ADD CONSTRAINT display_posts_pkey PRIMARY KEY (id);


--
-- Name: displays displays_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.displays
    ADD CONSTRAINT displays_pkey PRIMARY KEY (id);


--
-- Name: entities entities_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entities
    ADD CONSTRAINT entities_pkey PRIMARY KEY (id);


--
-- Name: gofer_key_changes gofer_key_changes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gofer_key_changes
    ADD CONSTRAINT gofer_key_changes_pkey PRIMARY KEY (id);


--
-- Name: group_memberships group_memberships_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.group_memberships
    ADD CONSTRAINT group_memberships_pkey PRIMARY KEY (id);


--
-- Name: guidance_changes guidance_changes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.guidance_changes
    ADD CONSTRAINT guidance_changes_pkey PRIMARY KEY (id);


--
-- Name: herald_key_changes herald_key_changes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.herald_key_changes
    ADD CONSTRAINT herald_key_changes_pkey PRIMARY KEY (id);


--
-- Name: intention_verdicts intention_verdicts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.intention_verdicts
    ADD CONSTRAINT intention_verdicts_pkey PRIMARY KEY (id);


--
-- Name: intentions intentions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.intentions
    ADD CONSTRAINT intentions_pkey PRIMARY KEY (id);


--
-- Name: irc_channels irc_channels_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_channels
    ADD CONSTRAINT irc_channels_pkey PRIMARY KEY (id);


--
-- Name: irc_lines irc_lines_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_lines
    ADD CONSTRAINT irc_lines_pkey PRIMARY KEY (id);


--
-- Name: irc_memberships irc_memberships_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_memberships
    ADD CONSTRAINT irc_memberships_pkey PRIMARY KEY (id);


--
-- Name: irc_seeds irc_seeds_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_seeds
    ADD CONSTRAINT irc_seeds_pkey PRIMARY KEY (id);


--
-- Name: location_fixes location_fixes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.location_fixes
    ADD CONSTRAINT location_fixes_pkey PRIMARY KEY (id);


--
-- Name: mail_backends mail_backends_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mail_backends
    ADD CONSTRAINT mail_backends_pkey PRIMARY KEY (id);


--
-- Name: message_nodes message_nodes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.message_nodes
    ADD CONSTRAINT message_nodes_pkey PRIMARY KEY (content_hash);


--
-- Name: metric_points metric_points_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.metric_points
    ADD CONSTRAINT metric_points_pkey PRIMARY KEY (id);


--
-- Name: metrics metrics_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.metrics
    ADD CONSTRAINT metrics_pkey PRIMARY KEY (id);


--
-- Name: mission_trajectories mission_trajectories_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mission_trajectories
    ADD CONSTRAINT mission_trajectories_pkey PRIMARY KEY (id);


--
-- Name: missions missions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.missions
    ADD CONSTRAINT missions_pkey PRIMARY KEY (id);


--
-- Name: model_prices model_prices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.model_prices
    ADD CONSTRAINT model_prices_pkey PRIMARY KEY (model);


--
-- Name: model_roles model_roles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.model_roles
    ADD CONSTRAINT model_roles_pkey PRIMARY KEY (id);


--
-- Name: note_backends note_backends_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.note_backends
    ADD CONSTRAINT note_backends_pkey PRIMARY KEY (id);


--
-- Name: observations observations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.observations
    ADD CONSTRAINT observations_pkey PRIMARY KEY (id);


--
-- Name: people_cursors people_cursors_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_cursors
    ADD CONSTRAINT people_cursors_pkey PRIMARY KEY (id);


--
-- Name: people_events people_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_events
    ADD CONSTRAINT people_events_pkey PRIMARY KEY (id);


--
-- Name: people_groups people_groups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_groups
    ADD CONSTRAINT people_groups_pkey PRIMARY KEY (id);


--
-- Name: people_loops people_loops_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_loops
    ADD CONSTRAINT people_loops_pkey PRIMARY KEY (id);


--
-- Name: people_notes people_notes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_notes
    ADD CONSTRAINT people_notes_pkey PRIMARY KEY (id);


--
-- Name: people people_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people
    ADD CONSTRAINT people_pkey PRIMARY KEY (id);


--
-- Name: person_handles person_handles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.person_handles
    ADD CONSTRAINT person_handles_pkey PRIMARY KEY (id);


--
-- Name: persona_sheet_revisions persona_sheet_revisions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.persona_sheet_revisions
    ADD CONSTRAINT persona_sheet_revisions_pkey PRIMARY KEY (id);


--
-- Name: personas personas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.personas
    ADD CONSTRAINT personas_pkey PRIMARY KEY (id);


--
-- Name: petitions petitions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.petitions
    ADD CONSTRAINT petitions_pkey PRIMARY KEY (id);


--
-- Name: places places_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.places
    ADD CONSTRAINT places_pkey PRIMARY KEY (id);


--
-- Name: plugins plugins_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plugins
    ADD CONSTRAINT plugins_pkey PRIMARY KEY (id);


--
-- Name: presets presets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.presets
    ADD CONSTRAINT presets_pkey PRIMARY KEY (id);


--
-- Name: principals principals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.principals
    ADD CONSTRAINT principals_pkey PRIMARY KEY (id);


--
-- Name: prompt_snapshots prompt_snapshots_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.prompt_snapshots
    ADD CONSTRAINT prompt_snapshots_pkey PRIMARY KEY (digest);


--
-- Name: providers providers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.providers
    ADD CONSTRAINT providers_pkey PRIMARY KEY (id);


--
-- Name: realms realms_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.realms
    ADD CONSTRAINT realms_pkey PRIMARY KEY (slug);


--
-- Name: record_collections record_collections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.record_collections
    ADD CONSTRAINT record_collections_pkey PRIMARY KEY (id);


--
-- Name: record_versions record_versions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.record_versions
    ADD CONSTRAINT record_versions_pkey PRIMARY KEY (id);


--
-- Name: records records_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.records
    ADD CONSTRAINT records_pkey PRIMARY KEY (id);


--
-- Name: schedules schedules_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT schedules_pkey PRIMARY KEY (id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: sentinel_policies sentinel_policies_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sentinel_policies
    ADD CONSTRAINT sentinel_policies_pkey PRIMARY KEY (id);


--
-- Name: sentinel_requests sentinel_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sentinel_requests
    ADD CONSTRAINT sentinel_requests_pkey PRIMARY KEY (id);


--
-- Name: shell_hosts shell_hosts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.shell_hosts
    ADD CONSTRAINT shell_hosts_pkey PRIMARY KEY (id);


--
-- Name: sign_in_grants sign_in_grants_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sign_in_grants
    ADD CONSTRAINT sign_in_grants_pkey PRIMARY KEY (id);


--
-- Name: situation_observations situation_observations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.situation_observations
    ADD CONSTRAINT situation_observations_pkey PRIMARY KEY (id);


--
-- Name: stake_recipients stake_recipients_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stake_recipients
    ADD CONSTRAINT stake_recipients_pkey PRIMARY KEY (id);


--
-- Name: surface_correspondents surface_correspondents_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.surface_correspondents
    ADD CONSTRAINT surface_correspondents_pkey PRIMARY KEY (id);


--
-- Name: text_backends text_backends_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.text_backends
    ADD CONSTRAINT text_backends_pkey PRIMARY KEY (id);


--
-- Name: todo_backends todo_backends_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.todo_backends
    ADD CONSTRAINT todo_backends_pkey PRIMARY KEY (id);


--
-- Name: usage_events usage_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_events
    ADD CONSTRAINT usage_events_pkey PRIMARY KEY (id);


--
-- Name: usage_payloads usage_payloads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_payloads
    ADD CONSTRAINT usage_payloads_pkey PRIMARY KEY (usage_event_id);


--
-- Name: ward_assets ward_assets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_assets
    ADD CONSTRAINT ward_assets_pkey PRIMARY KEY (id);


--
-- Name: ward_checks ward_checks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_checks
    ADD CONSTRAINT ward_checks_pkey PRIMARY KEY (slug);


--
-- Name: ward_findings ward_findings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_findings
    ADD CONSTRAINT ward_findings_pkey PRIMARY KEY (id);


--
-- Name: ward_notes ward_notes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_notes
    ADD CONSTRAINT ward_notes_pkey PRIMARY KEY (id);


--
-- Name: ward_observations ward_observations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_observations
    ADD CONSTRAINT ward_observations_pkey PRIMARY KEY (id);


--
-- Name: ward_runs ward_runs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_runs
    ADD CONSTRAINT ward_runs_pkey PRIMARY KEY (id);


--
-- Name: ward_threat_events ward_threat_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_threat_events
    ADD CONSTRAINT ward_threat_events_pkey PRIMARY KEY (id);


--
-- Name: ward_threats ward_threats_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_threats
    ADD CONSTRAINT ward_threats_pkey PRIMARY KEY (id);


--
-- Name: idx_on_asset_id_component_last_seen_at_44a037c98e; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_asset_id_component_last_seen_at_44a037c98e ON public.ward_observations USING btree (asset_id, component, last_seen_at);


--
-- Name: idx_on_browser_id_key_name_created_at_febc83505f; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_browser_id_key_name_created_at_febc83505f ON public.gofer_key_changes USING btree (browser_id, key_name, created_at);


--
-- Name: idx_on_persona_id_status_applied_seq_8f305f88e1; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_persona_id_status_applied_seq_8f305f88e1 ON public.persona_sheet_revisions USING btree (persona_id, status, applied_seq);


--
-- Name: idx_on_text_backend_id_key_name_created_at_64862c4f81; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_text_backend_id_key_name_created_at_64862c4f81 ON public.herald_key_changes USING btree (text_backend_id, key_name, created_at);


--
-- Name: index_activity_spans_on_principal_id_and_kind_and_started_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_activity_spans_on_principal_id_and_kind_and_started_at ON public.activity_spans USING btree (principal_id, kind, started_at);


--
-- Name: index_agent_messages_on_inbox; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_agent_messages_on_inbox ON public.agent_messages USING btree (recipient_id, read_at, created_at);


--
-- Name: index_agent_messages_on_recipient_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_agent_messages_on_recipient_id ON public.agent_messages USING btree (recipient_id);


--
-- Name: index_agent_messages_on_sender_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_agent_messages_on_sender_id ON public.agent_messages USING btree (sender_id);


--
-- Name: index_agent_messages_on_sender_id_and_recipient_id_and_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_agent_messages_on_sender_id_and_recipient_id_and_ref ON public.agent_messages USING btree (sender_id, recipient_id, ref) WHERE (ref IS NOT NULL);


--
-- Name: index_agent_messages_on_sentinel_request_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_agent_messages_on_sentinel_request_id ON public.agent_messages USING btree (sentinel_request_id);


--
-- Name: index_api_keys_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_api_keys_on_principal_id ON public.api_keys USING btree (principal_id);


--
-- Name: index_api_keys_on_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_api_keys_on_token_digest ON public.api_keys USING btree (token_digest);


--
-- Name: index_artifact_remarks_on_artifact_id_and_seq; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_artifact_remarks_on_artifact_id_and_seq ON public.artifact_remarks USING btree (artifact_id, seq);


--
-- Name: index_artifact_remarks_on_parent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_artifact_remarks_on_parent_id ON public.artifact_remarks USING btree (parent_id);


--
-- Name: index_artifact_uploads_on_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_artifact_uploads_on_token_digest ON public.artifact_uploads USING btree (token_digest);


--
-- Name: index_artifact_versions_on_artifact_id_and_version; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_artifact_versions_on_artifact_id_and_version ON public.artifact_versions USING btree (artifact_id, version);


--
-- Name: index_artifacts_on_status_and_updated_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_artifacts_on_status_and_updated_at ON public.artifacts USING btree (status, updated_at);


--
-- Name: index_audio_clips_on_kind_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_audio_clips_on_kind_and_created_at ON public.audio_clips USING btree (kind, created_at);


--
-- Name: index_authorization_claims_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_authorization_claims_on_principal_id ON public.authorization_claims USING btree (principal_id);


--
-- Name: index_authorization_claims_on_principal_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_authorization_claims_on_principal_id_and_created_at ON public.authorization_claims USING btree (principal_id, created_at);


--
-- Name: index_authorization_claims_on_sentinel_request_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_authorization_claims_on_sentinel_request_id ON public.authorization_claims USING btree (sentinel_request_id);


--
-- Name: index_authorization_claims_on_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_authorization_claims_on_status ON public.authorization_claims USING btree (status);


--
-- Name: index_blobs_on_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_blobs_on_digest ON public.blobs USING btree (digest);


--
-- Name: index_board_posts_on_sender_agent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_board_posts_on_sender_agent_id ON public.board_posts USING btree (sender_agent_id);


--
-- Name: index_board_posts_on_thread_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_board_posts_on_thread_id_and_created_at ON public.board_posts USING btree (thread_id, created_at);


--
-- Name: index_board_posts_on_thread_slug; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_board_posts_on_thread_slug ON public.board_posts USING btree (thread_slug);


--
-- Name: index_branches_on_conversation_id_and_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_branches_on_conversation_id_and_name ON public.branches USING btree (conversation_id, name);


--
-- Name: index_browse_sessions_on_browser_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_browse_sessions_on_browser_id ON public.browse_sessions USING btree (browser_id);


--
-- Name: index_browse_sessions_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_browse_sessions_on_principal_id ON public.browse_sessions USING btree (principal_id);


--
-- Name: index_browse_sessions_on_principal_id_and_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_browse_sessions_on_principal_id_and_status ON public.browse_sessions USING btree (principal_id, status);


--
-- Name: index_browsers_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_browsers_on_name ON public.browsers USING btree (name);


--
-- Name: index_browsers_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_browsers_on_principal_id ON public.browsers USING btree (principal_id);


--
-- Name: index_budget_backends_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_budget_backends_on_name ON public.budget_backends USING btree (name);


--
-- Name: index_budget_backends_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_budget_backends_on_principal_id ON public.budget_backends USING btree (principal_id);


--
-- Name: index_calendar_backends_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_calendar_backends_on_name ON public.calendar_backends USING btree (name);


--
-- Name: index_calendar_backends_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_calendar_backends_on_principal_id ON public.calendar_backends USING btree (principal_id);


--
-- Name: index_calendar_contributors_on_agent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_calendar_contributors_on_agent_id ON public.calendar_contributors USING btree (agent_id);


--
-- Name: index_calendar_contributors_on_owner_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_calendar_contributors_on_owner_id ON public.calendar_contributors USING btree (owner_id);


--
-- Name: index_calendar_contributors_on_owner_id_and_agent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_calendar_contributors_on_owner_id_and_agent_id ON public.calendar_contributors USING btree (owner_id, agent_id);


--
-- Name: index_calendar_events_on_agent_owner_calendar_uid; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_calendar_events_on_agent_owner_calendar_uid ON public.calendar_events USING btree (source_agent_id, owner_id, calendar, uid);


--
-- Name: index_calendar_events_on_owner_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_calendar_events_on_owner_id ON public.calendar_events USING btree (owner_id);


--
-- Name: index_calendar_events_on_source_agent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_calendar_events_on_source_agent_id ON public.calendar_events USING btree (source_agent_id);


--
-- Name: index_capabilities_on_accepted_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_capabilities_on_accepted_by_id ON public.capabilities USING btree (accepted_by_id);


--
-- Name: index_capabilities_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_capabilities_on_name ON public.capabilities USING btree (name);


--
-- Name: index_capabilities_on_plugin_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_capabilities_on_plugin_id ON public.capabilities USING btree (plugin_id);


--
-- Name: index_capabilities_on_plugin_id_and_remote_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_capabilities_on_plugin_id_and_remote_name ON public.capabilities USING btree (plugin_id, remote_name) WHERE (plugin_id IS NOT NULL);


--
-- Name: index_cast_episodes_on_cast_id_and_edition; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_cast_episodes_on_cast_id_and_edition ON public.cast_episodes USING btree (cast_id, edition);


--
-- Name: index_cast_episodes_on_cast_id_and_published_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_cast_episodes_on_cast_id_and_published_at ON public.cast_episodes USING btree (cast_id, published_at);


--
-- Name: index_cast_segments_on_cast_id_and_edition_and_guest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_cast_segments_on_cast_id_and_edition_and_guest ON public.cast_segments USING btree (cast_id, edition, guest);


--
-- Name: index_casts_on_slug; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_casts_on_slug ON public.casts USING btree (slug);


--
-- Name: index_casts_on_token; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_casts_on_token ON public.casts USING btree (token);


--
-- Name: index_code_repos_on_agent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_code_repos_on_agent_id ON public.code_repos USING btree (agent_id);


--
-- Name: index_code_repos_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_code_repos_on_name ON public.code_repos USING btree (name);


--
-- Name: index_code_repos_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_code_repos_on_principal_id ON public.code_repos USING btree (principal_id);


--
-- Name: index_computers_on_code_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_computers_on_code_digest ON public.computers USING btree (code_digest);


--
-- Name: index_computers_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_computers_on_principal_id ON public.computers USING btree (principal_id);


--
-- Name: index_computers_on_principal_id_and_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_computers_on_principal_id_and_name ON public.computers USING btree (principal_id, name);


--
-- Name: index_computers_on_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_computers_on_token_digest ON public.computers USING btree (token_digest);


--
-- Name: index_console_sessions_on_console_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_console_sessions_on_console_id ON public.console_sessions USING btree (console_id);


--
-- Name: index_console_sessions_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_console_sessions_on_principal_id ON public.console_sessions USING btree (principal_id);


--
-- Name: index_console_sessions_on_principal_id_and_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_console_sessions_on_principal_id_and_status ON public.console_sessions USING btree (principal_id, status);


--
-- Name: index_console_sessions_on_status_and_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_console_sessions_on_status_and_expires_at ON public.console_sessions USING btree (status, expires_at);


--
-- Name: index_consoles_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_consoles_on_name ON public.consoles USING btree (name);


--
-- Name: index_consoles_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_consoles_on_principal_id ON public.consoles USING btree (principal_id);


--
-- Name: index_conversations_on_kind_and_updated_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_conversations_on_kind_and_updated_at ON public.conversations USING btree (kind, updated_at);


--
-- Name: index_daybook_entries_on_place_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_daybook_entries_on_place_id ON public.daybook_entries USING btree (place_id);


--
-- Name: index_daybook_entries_on_principal_id_and_started_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_daybook_entries_on_principal_id_and_started_at ON public.daybook_entries USING btree (principal_id, started_at);


--
-- Name: index_daybook_settings_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_daybook_settings_on_principal_id ON public.daybook_settings USING btree (principal_id);


--
-- Name: index_devices_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_devices_on_principal_id ON public.devices USING btree (principal_id);


--
-- Name: index_devices_on_token; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_devices_on_token ON public.devices USING btree (token);


--
-- Name: index_display_boards_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_display_boards_on_name ON public.display_boards USING btree (name);


--
-- Name: index_display_boards_on_owner_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_display_boards_on_owner_id ON public.display_boards USING btree (owner_id);


--
-- Name: index_display_frames_on_display_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_display_frames_on_display_id ON public.display_frames USING btree (display_id);


--
-- Name: index_display_frames_on_display_id_and_source; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_display_frames_on_display_id_and_source ON public.display_frames USING btree (display_id, source);


--
-- Name: index_display_posts_on_author_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_display_posts_on_author_id ON public.display_posts USING btree (author_id);


--
-- Name: index_display_posts_on_display_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_display_posts_on_display_id ON public.display_posts USING btree (display_id);


--
-- Name: index_display_posts_on_display_id_and_role_and_until; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_display_posts_on_display_id_and_role_and_until ON public.display_posts USING btree (display_id, role, until);


--
-- Name: index_displays_on_friendly_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_displays_on_friendly_id ON public.displays USING btree (friendly_id);


--
-- Name: index_displays_on_mac; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_displays_on_mac ON public.displays USING btree (mac);


--
-- Name: index_displays_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_displays_on_name ON public.displays USING btree (name);


--
-- Name: index_displays_on_owner_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_displays_on_owner_id ON public.displays USING btree (owner_id);


--
-- Name: index_displays_on_token; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_displays_on_token ON public.displays USING btree (token);


--
-- Name: index_entities_on_aliases; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entities_on_aliases ON public.entities USING gin (aliases);


--
-- Name: index_entities_on_kind_and_name; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entities_on_kind_and_name ON public.entities USING btree (kind, name);


--
-- Name: index_entities_on_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_entities_on_ref ON public.entities USING btree (ref);


--
-- Name: index_gofer_key_changes_on_browser_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_gofer_key_changes_on_browser_id ON public.gofer_key_changes USING btree (browser_id);


--
-- Name: index_gofer_key_changes_on_decider_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_gofer_key_changes_on_decider_id ON public.gofer_key_changes USING btree (decider_id);


--
-- Name: index_group_memberships_on_group_id_and_person_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_group_memberships_on_group_id_and_person_id ON public.group_memberships USING btree (group_id, person_id);


--
-- Name: index_group_memberships_on_person_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_group_memberships_on_person_id ON public.group_memberships USING btree (person_id);


--
-- Name: index_guidance_changes_on_decider_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_guidance_changes_on_decider_id ON public.guidance_changes USING btree (decider_id);


--
-- Name: index_guidance_changes_on_petition_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_guidance_changes_on_petition_id ON public.guidance_changes USING btree (petition_id);


--
-- Name: index_guidance_changes_on_sentinel_policy_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_guidance_changes_on_sentinel_policy_id ON public.guidance_changes USING btree (sentinel_policy_id);


--
-- Name: index_guidance_changes_on_sentinel_policy_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_guidance_changes_on_sentinel_policy_id_and_created_at ON public.guidance_changes USING btree (sentinel_policy_id, created_at);


--
-- Name: index_herald_key_changes_on_decider_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_herald_key_changes_on_decider_id ON public.herald_key_changes USING btree (decider_id);


--
-- Name: index_herald_key_changes_on_text_backend_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_herald_key_changes_on_text_backend_id ON public.herald_key_changes USING btree (text_backend_id);


--
-- Name: index_intention_verdicts_on_intention_id_and_week; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_intention_verdicts_on_intention_id_and_week ON public.intention_verdicts USING btree (intention_id, week);


--
-- Name: index_intention_verdicts_on_judged_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_intention_verdicts_on_judged_by_id ON public.intention_verdicts USING btree (judged_by_id);


--
-- Name: index_intention_verdicts_on_stake_state; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_intention_verdicts_on_stake_state ON public.intention_verdicts USING btree (stake_state);


--
-- Name: index_intentions_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_intentions_on_created_by_id ON public.intentions USING btree (created_by_id);


--
-- Name: index_intentions_on_principal_id_and_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_intentions_on_principal_id_and_name ON public.intentions USING btree (principal_id, name);


--
-- Name: index_irc_channels_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_channels_on_created_by_id ON public.irc_channels USING btree (created_by_id);


--
-- Name: index_irc_channels_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_irc_channels_on_name ON public.irc_channels USING btree (name);


--
-- Name: index_irc_lines_on_irc_channel_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_lines_on_irc_channel_id ON public.irc_lines USING btree (irc_channel_id);


--
-- Name: index_irc_lines_on_irc_channel_id_and_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_lines_on_irc_channel_id_and_id ON public.irc_lines USING btree (irc_channel_id, id);


--
-- Name: index_irc_lines_on_sender_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_lines_on_sender_id ON public.irc_lines USING btree (sender_id);


--
-- Name: index_irc_memberships_on_irc_channel_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_memberships_on_irc_channel_id ON public.irc_memberships USING btree (irc_channel_id);


--
-- Name: index_irc_memberships_on_irc_channel_id_and_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_irc_memberships_on_irc_channel_id_and_principal_id ON public.irc_memberships USING btree (irc_channel_id, principal_id);


--
-- Name: index_irc_memberships_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_memberships_on_principal_id ON public.irc_memberships USING btree (principal_id);


--
-- Name: index_irc_seeds_on_irc_channel_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_seeds_on_irc_channel_id ON public.irc_seeds USING btree (irc_channel_id);


--
-- Name: index_irc_seeds_on_irc_channel_id_and_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_irc_seeds_on_irc_channel_id_and_key ON public.irc_seeds USING btree (irc_channel_id, key) WHERE (key IS NOT NULL);


--
-- Name: index_irc_seeds_on_irc_channel_id_and_taken_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_seeds_on_irc_channel_id_and_taken_at ON public.irc_seeds USING btree (irc_channel_id, taken_at);


--
-- Name: index_irc_seeds_on_meant_for_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_seeds_on_meant_for_id ON public.irc_seeds USING btree (meant_for_id);


--
-- Name: index_irc_seeds_on_taken_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_irc_seeds_on_taken_by_id ON public.irc_seeds USING btree (taken_by_id);


--
-- Name: index_location_fixes_on_principal_id_and_at_and_surface; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_location_fixes_on_principal_id_and_at_and_surface ON public.location_fixes USING btree (principal_id, at, surface);


--
-- Name: index_mail_backends_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mail_backends_on_name ON public.mail_backends USING btree (name);


--
-- Name: index_mail_backends_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mail_backends_on_principal_id ON public.mail_backends USING btree (principal_id);


--
-- Name: index_message_nodes_on_conversation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_message_nodes_on_conversation_id ON public.message_nodes USING btree (conversation_id);


--
-- Name: index_message_nodes_on_parent_hash; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_message_nodes_on_parent_hash ON public.message_nodes USING btree (parent_hash);


--
-- Name: index_metric_points_on_metric_id_and_at; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_metric_points_on_metric_id_and_at ON public.metric_points USING btree (metric_id, at);


--
-- Name: index_metrics_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_metrics_on_name ON public.metrics USING btree (name);


--
-- Name: index_mission_trajectories_on_mission_id_and_path; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mission_trajectories_on_mission_id_and_path ON public.mission_trajectories USING btree (mission_id, path);


--
-- Name: index_missions_on_assignee_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_missions_on_assignee_id ON public.missions USING btree (assignee_id);


--
-- Name: index_missions_on_assignee_queue; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_missions_on_assignee_queue ON public.missions USING btree (assignee_id, status, priority, created_at);


--
-- Name: index_missions_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_missions_on_created_by_id ON public.missions USING btree (created_by_id);


--
-- Name: index_missions_on_schedule_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_missions_on_schedule_id ON public.missions USING btree (schedule_id);


--
-- Name: index_missions_on_sentinel_request_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_missions_on_sentinel_request_id ON public.missions USING btree (sentinel_request_id);


--
-- Name: index_model_roles_on_role; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_model_roles_on_role ON public.model_roles USING btree (role);


--
-- Name: index_note_backends_on_agent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_note_backends_on_agent_id ON public.note_backends USING btree (agent_id);


--
-- Name: index_note_backends_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_note_backends_on_name ON public.note_backends USING btree (name);


--
-- Name: index_note_backends_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_note_backends_on_principal_id ON public.note_backends USING btree (principal_id);


--
-- Name: index_observations_changes; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_observations_changes ON public.observations USING btree (txid, seq);


--
-- Name: index_observations_current_by_entity; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_observations_current_by_entity ON public.observations USING btree (entity_id, observed_at) WHERE ((retired_at IS NULL) AND (superseded_by_id IS NULL));


--
-- Name: index_observations_file; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_observations_file ON public.observations USING btree (author_entity_id, entity_id, observed_at);


--
-- Name: index_observations_on_document; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_observations_on_document ON public.observations USING gin (document);


--
-- Name: index_observations_on_evidence; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_observations_on_evidence ON public.observations USING gin (evidence);


--
-- Name: index_observations_on_supersedes_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_observations_on_supersedes_id ON public.observations USING btree (supersedes_id);


--
-- Name: index_people_cursors_on_source; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_people_cursors_on_source ON public.people_cursors USING btree (source);


--
-- Name: index_people_events_on_group_id_and_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_events_on_group_id_and_at ON public.people_events USING btree (group_id, at);


--
-- Name: index_people_events_on_person_id_and_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_events_on_person_id_and_at ON public.people_events USING btree (person_id, at);


--
-- Name: index_people_events_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_events_on_principal_id ON public.people_events USING btree (principal_id);


--
-- Name: index_people_events_on_recorded_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_events_on_recorded_by_id ON public.people_events USING btree (recorded_by_id);


--
-- Name: index_people_events_on_source_kind_and_source_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_people_events_on_source_kind_and_source_ref ON public.people_events USING btree (source_kind, source_ref) WHERE ((source_ref IS NOT NULL) AND ((source_kind)::text = ANY (ARRAY[('text'::character varying)::text, ('mail'::character varying)::text, ('calendar'::character varying)::text])));


--
-- Name: index_people_groups_on_chat_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_people_groups_on_chat_ref ON public.people_groups USING btree (chat_ref) WHERE (chat_ref IS NOT NULL);


--
-- Name: index_people_groups_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_groups_on_principal_id ON public.people_groups USING btree (principal_id);


--
-- Name: index_people_groups_on_realm_and_name; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_groups_on_realm_and_name ON public.people_groups USING btree (realm, name);


--
-- Name: index_people_loops_on_person_id_and_state; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_loops_on_person_id_and_state ON public.people_loops USING btree (person_id, state);


--
-- Name: index_people_loops_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_loops_on_principal_id ON public.people_loops USING btree (principal_id);


--
-- Name: index_people_loops_on_state_and_opened_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_loops_on_state_and_opened_at ON public.people_loops USING btree (state, opened_at);


--
-- Name: index_people_notes_on_author_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_notes_on_author_id ON public.people_notes USING btree (author_id);


--
-- Name: index_people_notes_on_group_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_notes_on_group_id_and_created_at ON public.people_notes USING btree (group_id, created_at);


--
-- Name: index_people_notes_on_person_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_notes_on_person_id_and_created_at ON public.people_notes USING btree (person_id, created_at);


--
-- Name: index_people_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_on_created_by_id ON public.people USING btree (created_by_id);


--
-- Name: index_people_on_merged_into_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_on_merged_into_id ON public.people USING btree (merged_into_id);


--
-- Name: index_people_on_names; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_on_names ON public.people USING gin (names);


--
-- Name: index_people_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_people_on_principal_id ON public.people USING btree (principal_id);


--
-- Name: index_person_handles_on_kind_and_address; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_person_handles_on_kind_and_address ON public.person_handles USING btree (kind, address);


--
-- Name: index_person_handles_on_person_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_person_handles_on_person_id ON public.person_handles USING btree (person_id);


--
-- Name: index_persona_sheet_revisions_on_persona_id_and_version; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_persona_sheet_revisions_on_persona_id_and_version ON public.persona_sheet_revisions USING btree (persona_id, version);


--
-- Name: index_personas_on_entity_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_personas_on_entity_id ON public.personas USING btree (entity_id);


--
-- Name: index_personas_on_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_personas_on_key ON public.personas USING btree (key);


--
-- Name: index_petitions_on_capability_name; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_petitions_on_capability_name ON public.petitions USING btree (capability_name);


--
-- Name: index_petitions_on_created_at_and_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_petitions_on_created_at_and_id ON public.petitions USING btree (created_at, id);


--
-- Name: index_petitions_on_decider_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_petitions_on_decider_id ON public.petitions USING btree (decider_id);


--
-- Name: index_petitions_on_mission_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_petitions_on_mission_id ON public.petitions USING btree (mission_id);


--
-- Name: index_petitions_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_petitions_on_principal_id ON public.petitions USING btree (principal_id);


--
-- Name: index_petitions_on_principal_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_petitions_on_principal_id_and_created_at ON public.petitions USING btree (principal_id, created_at);


--
-- Name: index_petitions_on_sentinel_policy_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_petitions_on_sentinel_policy_id ON public.petitions USING btree (sentinel_policy_id);


--
-- Name: index_petitions_on_status_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_petitions_on_status_and_created_at ON public.petitions USING btree (status, created_at);


--
-- Name: index_places_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_places_on_principal_id ON public.places USING btree (principal_id);


--
-- Name: index_plugins_on_namespace; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_plugins_on_namespace ON public.plugins USING btree (namespace);


--
-- Name: index_plugins_on_owner_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_plugins_on_owner_id ON public.plugins USING btree (owner_id);


--
-- Name: index_plugins_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_plugins_on_principal_id ON public.plugins USING btree (principal_id);


--
-- Name: index_presets_on_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_presets_on_key ON public.presets USING btree (key);


--
-- Name: index_principals_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_principals_on_name ON public.principals USING btree (name);


--
-- Name: index_principals_on_oidc_subject; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_principals_on_oidc_subject ON public.principals USING btree (oidc_subject);


--
-- Name: index_prompt_snapshots_on_conversation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_prompt_snapshots_on_conversation_id ON public.prompt_snapshots USING btree (conversation_id);


--
-- Name: index_providers_on_slug; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_providers_on_slug ON public.providers USING btree (slug);


--
-- Name: index_realms_on_rank; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_realms_on_rank ON public.realms USING btree (rank);


--
-- Name: index_record_collections_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_record_collections_on_name ON public.record_collections USING btree (name);


--
-- Name: index_record_collections_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_record_collections_on_principal_id ON public.record_collections USING btree (principal_id);


--
-- Name: index_record_collections_on_proposed_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_record_collections_on_proposed_by_id ON public.record_collections USING btree (proposed_by_id);


--
-- Name: index_record_collections_on_retracted_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_record_collections_on_retracted_by_id ON public.record_collections USING btree (retracted_by_id);


--
-- Name: index_record_versions_on_collection_id_and_txid_and_seq; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_record_versions_on_collection_id_and_txid_and_seq ON public.record_versions USING btree (collection_id, txid, seq);


--
-- Name: index_record_versions_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_record_versions_on_principal_id ON public.record_versions USING btree (principal_id);


--
-- Name: index_record_versions_on_record_id_and_version; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_record_versions_on_record_id_and_version ON public.record_versions USING btree (record_id, version);


--
-- Name: index_records_on_collection_id_and_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_records_on_collection_id_and_key ON public.records USING btree (collection_id, key);


--
-- Name: index_records_on_collection_id_and_updated_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_records_on_collection_id_and_updated_at ON public.records USING btree (collection_id, updated_at);


--
-- Name: index_records_on_data; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_records_on_data ON public.records USING gin (data jsonb_path_ops);


--
-- Name: index_records_on_document; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_records_on_document ON public.records USING gin (document);


--
-- Name: index_records_on_links; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_records_on_links ON public.records USING gin (links);


--
-- Name: index_records_on_written_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_records_on_written_by_id ON public.records USING btree (written_by_id);


--
-- Name: index_records_unembedded; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_records_unembedded ON public.records USING btree (collection_id) WHERE ((embedding IS NULL) AND (retracted_at IS NULL));


--
-- Name: index_schedules_on_assignee_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_schedules_on_assignee_id ON public.schedules USING btree (assignee_id);


--
-- Name: index_schedules_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_schedules_on_created_by_id ON public.schedules USING btree (created_by_id);


--
-- Name: index_schedules_on_created_by_id_and_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_schedules_on_created_by_id_and_name ON public.schedules USING btree (created_by_id, name) NULLS NOT DISTINCT;


--
-- Name: index_schedules_on_enabled_and_next_fire_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_schedules_on_enabled_and_next_fire_at ON public.schedules USING btree (enabled, next_fire_at);


--
-- Name: index_sentinel_policies_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sentinel_policies_on_principal_id ON public.sentinel_policies USING btree (principal_id);


--
-- Name: index_sentinel_policies_on_principal_id_and_capability; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_sentinel_policies_on_principal_id_and_capability ON public.sentinel_policies USING btree (principal_id, capability);


--
-- Name: index_sentinel_requests_on_capability_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sentinel_requests_on_capability_id ON public.sentinel_requests USING btree (capability_id);


--
-- Name: index_sentinel_requests_on_created_at_and_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sentinel_requests_on_created_at_and_id ON public.sentinel_requests USING btree (created_at, id);


--
-- Name: index_sentinel_requests_on_decider_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sentinel_requests_on_decider_id ON public.sentinel_requests USING btree (decider_id);


--
-- Name: index_sentinel_requests_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sentinel_requests_on_principal_id ON public.sentinel_requests USING btree (principal_id);


--
-- Name: index_sentinel_requests_on_principal_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sentinel_requests_on_principal_id_and_created_at ON public.sentinel_requests USING btree (principal_id, created_at);


--
-- Name: index_sentinel_requests_on_status_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sentinel_requests_on_status_and_created_at ON public.sentinel_requests USING btree (status, created_at);


--
-- Name: index_shell_hosts_on_agent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_shell_hosts_on_agent_id ON public.shell_hosts USING btree (agent_id);


--
-- Name: index_shell_hosts_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_shell_hosts_on_name ON public.shell_hosts USING btree (name);


--
-- Name: index_shell_hosts_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_shell_hosts_on_principal_id ON public.shell_hosts USING btree (principal_id);


--
-- Name: index_sign_in_grants_on_code_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_sign_in_grants_on_code_digest ON public.sign_in_grants USING btree (code_digest);


--
-- Name: index_sign_in_grants_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sign_in_grants_on_principal_id ON public.sign_in_grants USING btree (principal_id);


--
-- Name: index_situation_changes; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_situation_changes ON public.situation_observations USING btree (person_id, txid, seq);


--
-- Name: index_situation_current; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_situation_current ON public.situation_observations USING btree (person_id, kind, realm, slot, observed_at);


--
-- Name: index_situation_observations_on_ended_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_situation_observations_on_ended_by_id ON public.situation_observations USING btree (ended_by_id);


--
-- Name: index_situation_observations_on_observed_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_situation_observations_on_observed_at ON public.situation_observations USING btree (observed_at);


--
-- Name: index_stake_recipients_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_stake_recipients_on_created_by_id ON public.stake_recipients USING btree (created_by_id);


--
-- Name: index_stake_recipients_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_stake_recipients_on_name ON public.stake_recipients USING btree (name);


--
-- Name: index_surface_correspondents_on_agent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_surface_correspondents_on_agent_id ON public.surface_correspondents USING btree (agent_id);


--
-- Name: index_surface_correspondents_on_plugin_id_and_agent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_surface_correspondents_on_plugin_id_and_agent_id ON public.surface_correspondents USING btree (plugin_id, agent_id);


--
-- Name: index_text_backends_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_text_backends_on_name ON public.text_backends USING btree (name);


--
-- Name: index_text_backends_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_text_backends_on_principal_id ON public.text_backends USING btree (principal_id);


--
-- Name: index_todo_backends_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_todo_backends_on_name ON public.todo_backends USING btree (name);


--
-- Name: index_todo_backends_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_todo_backends_on_principal_id ON public.todo_backends USING btree (principal_id);


--
-- Name: index_usage_events_on_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_usage_events_on_created_at ON public.usage_events USING btree (created_at);


--
-- Name: index_usage_events_on_operation_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_usage_events_on_operation_and_created_at ON public.usage_events USING btree (operation, created_at);


--
-- Name: index_usage_events_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_usage_events_on_principal_id ON public.usage_events USING btree (principal_id);


--
-- Name: index_usage_events_on_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_usage_events_on_ref ON public.usage_events USING btree (ref);


--
-- Name: index_usage_events_on_role_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_usage_events_on_role_and_created_at ON public.usage_events USING btree (role, created_at);


--
-- Name: index_usage_events_on_snapshot_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_usage_events_on_snapshot_digest ON public.usage_events USING btree (snapshot_digest);


--
-- Name: index_usage_events_on_status_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_usage_events_on_status_and_created_at ON public.usage_events USING btree (status, created_at);


--
-- Name: index_ward_assets_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_assets_on_name ON public.ward_assets USING btree (name);


--
-- Name: index_ward_assets_on_ref; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_ward_assets_on_ref ON public.ward_assets USING btree (ref);


--
-- Name: index_ward_findings_on_acknowledged_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_findings_on_acknowledged_by_id ON public.ward_findings USING btree (acknowledged_by_id);


--
-- Name: index_ward_findings_on_check_slug_and_fingerprint; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_ward_findings_on_check_slug_and_fingerprint ON public.ward_findings USING btree (check_slug, fingerprint);


--
-- Name: index_ward_findings_on_check_slug_and_resolved_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_findings_on_check_slug_and_resolved_at ON public.ward_findings USING btree (check_slug, resolved_at);


--
-- Name: index_ward_notes_on_author_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_notes_on_author_id ON public.ward_notes USING btree (author_id);


--
-- Name: index_ward_notes_on_subject_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_notes_on_subject_and_created_at ON public.ward_notes USING btree (subject, created_at);


--
-- Name: index_ward_observations_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_observations_on_principal_id ON public.ward_observations USING btree (principal_id);


--
-- Name: index_ward_runs_on_check_slug_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_runs_on_check_slug_and_created_at ON public.ward_runs USING btree (check_slug, created_at);


--
-- Name: index_ward_runs_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_runs_on_principal_id ON public.ward_runs USING btree (principal_id);


--
-- Name: index_ward_threat_events_on_principal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_threat_events_on_principal_id ON public.ward_threat_events USING btree (principal_id);


--
-- Name: index_ward_threat_events_on_threat_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_threat_events_on_threat_id_and_created_at ON public.ward_threat_events USING btree (threat_id, created_at);


--
-- Name: index_ward_threats_on_accepted_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_threats_on_accepted_by_id ON public.ward_threats USING btree (accepted_by_id);


--
-- Name: index_ward_threats_on_cve_ids; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_threats_on_cve_ids ON public.ward_threats USING gin (cve_ids);


--
-- Name: index_ward_threats_on_reported_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_threats_on_reported_by_id ON public.ward_threats USING btree (reported_by_id);


--
-- Name: index_ward_threats_on_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_ward_threats_on_status ON public.ward_threats USING btree (status);


--
-- Name: people_loops fk_rails_01ed8050e8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_loops
    ADD CONSTRAINT fk_rails_01ed8050e8 FOREIGN KEY (opened_by_id) REFERENCES public.people_events(id);


--
-- Name: display_posts fk_rails_01fa885066; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.display_posts
    ADD CONSTRAINT fk_rails_01fa885066 FOREIGN KEY (author_id) REFERENCES public.principals(id);


--
-- Name: sentinel_policies fk_rails_038859ac35; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sentinel_policies
    ADD CONSTRAINT fk_rails_038859ac35 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: herald_key_changes fk_rails_094891a8ed; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.herald_key_changes
    ADD CONSTRAINT fk_rails_094891a8ed FOREIGN KEY (decider_id) REFERENCES public.principals(id);


--
-- Name: console_sessions fk_rails_0b2d4aa319; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.console_sessions
    ADD CONSTRAINT fk_rails_0b2d4aa319 FOREIGN KEY (console_id) REFERENCES public.consoles(id);


--
-- Name: artifacts fk_rails_0d9f4aa960; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifacts
    ADD CONSTRAINT fk_rails_0d9f4aa960 FOREIGN KEY (reviewer_id) REFERENCES public.principals(id);


--
-- Name: plugins fk_rails_0ef226f090; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plugins
    ADD CONSTRAINT fk_rails_0ef226f090 FOREIGN KEY (owner_id) REFERENCES public.principals(id);


--
-- Name: record_collections fk_rails_110107042c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.record_collections
    ADD CONSTRAINT fk_rails_110107042c FOREIGN KEY (retracted_by_id) REFERENCES public.principals(id);


--
-- Name: browsers fk_rails_133c4d17e4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.browsers
    ADD CONSTRAINT fk_rails_133c4d17e4 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: displays fk_rails_13de01a631; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.displays
    ADD CONSTRAINT fk_rails_13de01a631 FOREIGN KEY (owner_id) REFERENCES public.principals(id);


--
-- Name: location_fixes fk_rails_158b7f78ec; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.location_fixes
    ADD CONSTRAINT fk_rails_158b7f78ec FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: note_backends fk_rails_165e6280d2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.note_backends
    ADD CONSTRAINT fk_rails_165e6280d2 FOREIGN KEY (agent_id) REFERENCES public.principals(id);


--
-- Name: petitions fk_rails_1915a4ce8c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.petitions
    ADD CONSTRAINT fk_rails_1915a4ce8c FOREIGN KEY (sentinel_policy_id) REFERENCES public.sentinel_policies(id);


--
-- Name: situation_observations fk_rails_19eee16cca; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.situation_observations
    ADD CONSTRAINT fk_rails_19eee16cca FOREIGN KEY (person_id) REFERENCES public.principals(id);


--
-- Name: display_posts fk_rails_1a7ef50980; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.display_posts
    ADD CONSTRAINT fk_rails_1a7ef50980 FOREIGN KEY (display_id) REFERENCES public.displays(id);


--
-- Name: schedules fk_rails_1b0dc14136; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT fk_rails_1b0dc14136 FOREIGN KEY (assignee_id) REFERENCES public.principals(id);


--
-- Name: irc_seeds fk_rails_23e84ce464; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_seeds
    ADD CONSTRAINT fk_rails_23e84ce464 FOREIGN KEY (meant_for_id) REFERENCES public.principals(id);


--
-- Name: artifact_versions fk_rails_24489ca950; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_versions
    ADD CONSTRAINT fk_rails_24489ca950 FOREIGN KEY (artifact_id) REFERENCES public.artifacts(id) ON DELETE CASCADE;


--
-- Name: display_frames fk_rails_286338f42c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.display_frames
    ADD CONSTRAINT fk_rails_286338f42c FOREIGN KEY (display_id) REFERENCES public.displays(id);


--
-- Name: gofer_key_changes fk_rails_28ce00eb44; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gofer_key_changes
    ADD CONSTRAINT fk_rails_28ce00eb44 FOREIGN KEY (decider_id) REFERENCES public.principals(id);


--
-- Name: shell_hosts fk_rails_28e16f3dfe; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.shell_hosts
    ADD CONSTRAINT fk_rails_28e16f3dfe FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: code_repos fk_rails_297bb386ec; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.code_repos
    ADD CONSTRAINT fk_rails_297bb386ec FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: stake_recipients fk_rails_2ad4df09e6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stake_recipients
    ADD CONSTRAINT fk_rails_2ad4df09e6 FOREIGN KEY (created_by_id) REFERENCES public.principals(id);


--
-- Name: ward_findings fk_rails_2b2f7cfe82; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_findings
    ADD CONSTRAINT fk_rails_2b2f7cfe82 FOREIGN KEY (check_slug) REFERENCES public.ward_checks(slug);


--
-- Name: mission_trajectories fk_rails_2b4ab5c967; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mission_trajectories
    ADD CONSTRAINT fk_rails_2b4ab5c967 FOREIGN KEY (mission_id) REFERENCES public.missions(id) ON DELETE CASCADE;


--
-- Name: calendar_contributors fk_rails_2dc963feae; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_contributors
    ADD CONSTRAINT fk_rails_2dc963feae FOREIGN KEY (owner_id) REFERENCES public.principals(id);


--
-- Name: code_repos fk_rails_2ef5bcebb6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.code_repos
    ADD CONSTRAINT fk_rails_2ef5bcebb6 FOREIGN KEY (agent_id) REFERENCES public.principals(id);


--
-- Name: intention_verdicts fk_rails_2f6b6b2b4d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.intention_verdicts
    ADD CONSTRAINT fk_rails_2f6b6b2b4d FOREIGN KEY (judged_by_id) REFERENCES public.principals(id);


--
-- Name: sign_in_grants fk_rails_2fe08944e5; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sign_in_grants
    ADD CONSTRAINT fk_rails_2fe08944e5 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: herald_key_changes fk_rails_315f3085c8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.herald_key_changes
    ADD CONSTRAINT fk_rails_315f3085c8 FOREIGN KEY (text_backend_id) REFERENCES public.text_backends(id);


--
-- Name: people fk_rails_31c0515a2d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people
    ADD CONSTRAINT fk_rails_31c0515a2d FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: gofer_key_changes fk_rails_35aa256496; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gofer_key_changes
    ADD CONSTRAINT fk_rails_35aa256496 FOREIGN KEY (browser_id) REFERENCES public.browsers(id);


--
-- Name: irc_memberships fk_rails_35be8bd3a9; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_memberships
    ADD CONSTRAINT fk_rails_35be8bd3a9 FOREIGN KEY (irc_channel_id) REFERENCES public.irc_channels(id);


--
-- Name: cast_segments fk_rails_3714e8a216; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cast_segments
    ADD CONSTRAINT fk_rails_3714e8a216 FOREIGN KEY (cast_id) REFERENCES public.casts(id) ON DELETE CASCADE;


--
-- Name: usage_payloads fk_rails_3a764762d5; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_payloads
    ADD CONSTRAINT fk_rails_3a764762d5 FOREIGN KEY (usage_event_id) REFERENCES public.usage_events(id) ON DELETE CASCADE;


--
-- Name: guidance_changes fk_rails_3afeba51b4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.guidance_changes
    ADD CONSTRAINT fk_rails_3afeba51b4 FOREIGN KEY (sentinel_policy_id) REFERENCES public.sentinel_policies(id);


--
-- Name: console_sessions fk_rails_40245a6e79; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.console_sessions
    ADD CONSTRAINT fk_rails_40245a6e79 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: plugins fk_rails_42385861ea; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plugins
    ADD CONSTRAINT fk_rails_42385861ea FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: board_posts fk_rails_43e63fa885; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.board_posts
    ADD CONSTRAINT fk_rails_43e63fa885 FOREIGN KEY (sender_agent_id) REFERENCES public.principals(id);


--
-- Name: browse_sessions fk_rails_47cabf0b23; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.browse_sessions
    ADD CONSTRAINT fk_rails_47cabf0b23 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: guidance_changes fk_rails_4897281c3f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.guidance_changes
    ADD CONSTRAINT fk_rails_4897281c3f FOREIGN KEY (petition_id) REFERENCES public.petitions(id);


--
-- Name: artifact_uploads fk_rails_48a933e852; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_uploads
    ADD CONSTRAINT fk_rails_48a933e852 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: note_backends fk_rails_4ae409ad45; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.note_backends
    ADD CONSTRAINT fk_rails_4ae409ad45 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: metrics fk_rails_4e1f9df7d3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.metrics
    ADD CONSTRAINT fk_rails_4e1f9df7d3 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: people fk_rails_530d9e4397; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people
    ADD CONSTRAINT fk_rails_530d9e4397 FOREIGN KEY (created_by_id) REFERENCES public.principals(id);


--
-- Name: ward_threat_events fk_rails_56cb770595; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_threat_events
    ADD CONSTRAINT fk_rails_56cb770595 FOREIGN KEY (threat_id) REFERENCES public.ward_threats(id);


--
-- Name: sentinel_requests fk_rails_57f2dafd85; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sentinel_requests
    ADD CONSTRAINT fk_rails_57f2dafd85 FOREIGN KEY (decider_id) REFERENCES public.principals(id);


--
-- Name: petitions fk_rails_598ed31268; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.petitions
    ADD CONSTRAINT fk_rails_598ed31268 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: api_keys fk_rails_5a5e375519; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.api_keys
    ADD CONSTRAINT fk_rails_5a5e375519 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: record_versions fk_rails_5ed139fa96; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.record_versions
    ADD CONSTRAINT fk_rails_5ed139fa96 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: artifact_versions fk_rails_5fbf62ea01; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_versions
    ADD CONSTRAINT fk_rails_5fbf62ea01 FOREIGN KEY (made_by_id) REFERENCES public.principals(id);


--
-- Name: calendar_contributors fk_rails_609516a57a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_contributors
    ADD CONSTRAINT fk_rails_609516a57a FOREIGN KEY (agent_id) REFERENCES public.principals(id);


--
-- Name: irc_seeds fk_rails_60cb89851c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_seeds
    ADD CONSTRAINT fk_rails_60cb89851c FOREIGN KEY (irc_channel_id) REFERENCES public.irc_channels(id);


--
-- Name: people_events fk_rails_696e67b95e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_events
    ADD CONSTRAINT fk_rails_696e67b95e FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: people_notes fk_rails_6b3c452350; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_notes
    ADD CONSTRAINT fk_rails_6b3c452350 FOREIGN KEY (person_id) REFERENCES public.people(id);


--
-- Name: person_handles fk_rails_6bdcdcdd38; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.person_handles
    ADD CONSTRAINT fk_rails_6bdcdcdd38 FOREIGN KEY (person_id) REFERENCES public.people(id);


--
-- Name: artifact_remarks fk_rails_6c4568904f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_remarks
    ADD CONSTRAINT fk_rails_6c4568904f FOREIGN KEY (author_id) REFERENCES public.principals(id);


--
-- Name: missions fk_rails_6e053f8b2f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.missions
    ADD CONSTRAINT fk_rails_6e053f8b2f FOREIGN KEY (assignee_id) REFERENCES public.principals(id);


--
-- Name: persona_sheet_revisions fk_rails_70fb4f0515; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.persona_sheet_revisions
    ADD CONSTRAINT fk_rails_70fb4f0515 FOREIGN KEY (decided_by_id) REFERENCES public.principals(id);


--
-- Name: people_groups fk_rails_713fb7689b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_groups
    ADD CONSTRAINT fk_rails_713fb7689b FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: irc_memberships fk_rails_7387ef4d86; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_memberships
    ADD CONSTRAINT fk_rails_7387ef4d86 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: observations fk_rails_765cd3da16; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.observations
    ADD CONSTRAINT fk_rails_765cd3da16 FOREIGN KEY (entity_id) REFERENCES public.entities(id);


--
-- Name: ward_runs fk_rails_79a2267124; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_runs
    ADD CONSTRAINT fk_rails_79a2267124 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: people_loops fk_rails_79c45c12bb; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_loops
    ADD CONSTRAINT fk_rails_79c45c12bb FOREIGN KEY (latest_event_id) REFERENCES public.people_events(id);


--
-- Name: people_events fk_rails_7d1a2a4a0a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_events
    ADD CONSTRAINT fk_rails_7d1a2a4a0a FOREIGN KEY (person_id) REFERENCES public.people(id);


--
-- Name: ward_notes fk_rails_7e3b5c0498; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_notes
    ADD CONSTRAINT fk_rails_7e3b5c0498 FOREIGN KEY (author_id) REFERENCES public.principals(id);


--
-- Name: people_loops fk_rails_7feaba55be; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_loops
    ADD CONSTRAINT fk_rails_7feaba55be FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: calendar_events fk_rails_8319b541ce; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_events
    ADD CONSTRAINT fk_rails_8319b541ce FOREIGN KEY (owner_id) REFERENCES public.principals(id);


--
-- Name: daybook_entries fk_rails_889e98ea29; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daybook_entries
    ADD CONSTRAINT fk_rails_889e98ea29 FOREIGN KEY (place_id) REFERENCES public.places(id) ON DELETE SET NULL;


--
-- Name: devices fk_rails_8b23b306c0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.devices
    ADD CONSTRAINT fk_rails_8b23b306c0 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: record_versions fk_rails_9108a7562e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.record_versions
    ADD CONSTRAINT fk_rails_9108a7562e FOREIGN KEY (collection_id) REFERENCES public.record_collections(id);


--
-- Name: cast_episodes fk_rails_9156b951dd; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cast_episodes
    ADD CONSTRAINT fk_rails_9156b951dd FOREIGN KEY (cast_id) REFERENCES public.casts(id);


--
-- Name: agent_messages fk_rails_92352b2e86; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.agent_messages
    ADD CONSTRAINT fk_rails_92352b2e86 FOREIGN KEY (sender_id) REFERENCES public.principals(id);


--
-- Name: capabilities fk_rails_9445e95ee8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.capabilities
    ADD CONSTRAINT fk_rails_9445e95ee8 FOREIGN KEY (plugin_id) REFERENCES public.plugins(id);


--
-- Name: artifacts fk_rails_958af697a7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifacts
    ADD CONSTRAINT fk_rails_958af697a7 FOREIGN KEY (made_by_id) REFERENCES public.principals(id);


--
-- Name: metric_points fk_rails_97069ec29c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.metric_points
    ADD CONSTRAINT fk_rails_97069ec29c FOREIGN KEY (metric_id) REFERENCES public.metrics(id) ON DELETE CASCADE;


--
-- Name: irc_lines fk_rails_978c070ed2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_lines
    ADD CONSTRAINT fk_rails_978c070ed2 FOREIGN KEY (sender_id) REFERENCES public.principals(id);


--
-- Name: artifact_remarks fk_rails_97c281a36a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_remarks
    ADD CONSTRAINT fk_rails_97c281a36a FOREIGN KEY (resolved_by_id) REFERENCES public.principals(id);


--
-- Name: metrics fk_rails_97f8a6208f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.metrics
    ADD CONSTRAINT fk_rails_97f8a6208f FOREIGN KEY (proposed_by_id) REFERENCES public.principals(id);


--
-- Name: daybook_entries fk_rails_994c85549f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daybook_entries
    ADD CONSTRAINT fk_rails_994c85549f FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: ward_findings fk_rails_9b38963c63; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_findings
    ADD CONSTRAINT fk_rails_9b38963c63 FOREIGN KEY (acknowledged_by_id) REFERENCES public.principals(id);


--
-- Name: artifact_remarks fk_rails_9ca359591e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_remarks
    ADD CONSTRAINT fk_rails_9ca359591e FOREIGN KEY (artifact_id) REFERENCES public.artifacts(id) ON DELETE CASCADE;


--
-- Name: people_events fk_rails_a05e413a4f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_events
    ADD CONSTRAINT fk_rails_a05e413a4f FOREIGN KEY (recorded_by_id) REFERENCES public.principals(id);


--
-- Name: calendar_events fk_rails_a15b711368; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_events
    ADD CONSTRAINT fk_rails_a15b711368 FOREIGN KEY (source_agent_id) REFERENCES public.principals(id);


--
-- Name: observations fk_rails_a353890a72; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.observations
    ADD CONSTRAINT fk_rails_a353890a72 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: record_versions fk_rails_a481e04532; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.record_versions
    ADD CONSTRAINT fk_rails_a481e04532 FOREIGN KEY (record_id) REFERENCES public.records(id);


--
-- Name: guidance_changes fk_rails_a7232fab90; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.guidance_changes
    ADD CONSTRAINT fk_rails_a7232fab90 FOREIGN KEY (decider_id) REFERENCES public.principals(id);


--
-- Name: intention_verdicts fk_rails_a9dc4be61c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.intention_verdicts
    ADD CONSTRAINT fk_rails_a9dc4be61c FOREIGN KEY (intention_id) REFERENCES public.intentions(id) ON DELETE CASCADE;


--
-- Name: group_memberships fk_rails_aa20139368; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.group_memberships
    ADD CONSTRAINT fk_rails_aa20139368 FOREIGN KEY (person_id) REFERENCES public.people(id);


--
-- Name: artifacts fk_rails_ab28b6202d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifacts
    ADD CONSTRAINT fk_rails_ab28b6202d FOREIGN KEY (retracted_by_id) REFERENCES public.principals(id);


--
-- Name: ward_threats fk_rails_adac254f52; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_threats
    ADD CONSTRAINT fk_rails_adac254f52 FOREIGN KEY (accepted_by_id) REFERENCES public.principals(id);


--
-- Name: sentinel_requests fk_rails_aed65976d5; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sentinel_requests
    ADD CONSTRAINT fk_rails_aed65976d5 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: people_notes fk_rails_afe907e911; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_notes
    ADD CONSTRAINT fk_rails_afe907e911 FOREIGN KEY (group_id) REFERENCES public.people_groups(id);


--
-- Name: ward_runs fk_rails_b03399b877; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_runs
    ADD CONSTRAINT fk_rails_b03399b877 FOREIGN KEY (check_slug) REFERENCES public.ward_checks(slug);


--
-- Name: calendar_backends fk_rails_b20cc58246; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calendar_backends
    ADD CONSTRAINT fk_rails_b20cc58246 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: irc_seeds fk_rails_b2d8b445b6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_seeds
    ADD CONSTRAINT fk_rails_b2d8b445b6 FOREIGN KEY (taken_by_id) REFERENCES public.principals(id);


--
-- Name: budget_backends fk_rails_b4d50361d3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budget_backends
    ADD CONSTRAINT fk_rails_b4d50361d3 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: personas fk_rails_b8baffeb22; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.personas
    ADD CONSTRAINT fk_rails_b8baffeb22 FOREIGN KEY (entity_id) REFERENCES public.entities(id);


--
-- Name: metric_points fk_rails_b8bf78784c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.metric_points
    ADD CONSTRAINT fk_rails_b8bf78784c FOREIGN KEY (written_by_id) REFERENCES public.principals(id);


--
-- Name: situation_observations fk_rails_baefe80638; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.situation_observations
    ADD CONSTRAINT fk_rails_baefe80638 FOREIGN KEY (ended_by_id) REFERENCES public.principals(id);


--
-- Name: ward_threat_events fk_rails_bb15598651; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_threat_events
    ADD CONSTRAINT fk_rails_bb15598651 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: irc_channels fk_rails_bc1b0d98b0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_channels
    ADD CONSTRAINT fk_rails_bc1b0d98b0 FOREIGN KEY (created_by_id) REFERENCES public.principals(id);


--
-- Name: todo_backends fk_rails_c0b35bfef2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.todo_backends
    ADD CONSTRAINT fk_rails_c0b35bfef2 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: people_loops fk_rails_c1e479025a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_loops
    ADD CONSTRAINT fk_rails_c1e479025a FOREIGN KEY (person_id) REFERENCES public.people(id);


--
-- Name: persona_sheet_revisions fk_rails_c37de3906e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.persona_sheet_revisions
    ADD CONSTRAINT fk_rails_c37de3906e FOREIGN KEY (proposed_by_id) REFERENCES public.principals(id);


--
-- Name: surface_correspondents fk_rails_c436cdcff5; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.surface_correspondents
    ADD CONSTRAINT fk_rails_c436cdcff5 FOREIGN KEY (plugin_id) REFERENCES public.plugins(id);


--
-- Name: records fk_rails_c8d9734b1e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.records
    ADD CONSTRAINT fk_rails_c8d9734b1e FOREIGN KEY (written_by_id) REFERENCES public.principals(id);


--
-- Name: petitions fk_rails_ca627f2e79; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.petitions
    ADD CONSTRAINT fk_rails_ca627f2e79 FOREIGN KEY (decider_id) REFERENCES public.principals(id);


--
-- Name: capabilities fk_rails_cb525e3a14; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.capabilities
    ADD CONSTRAINT fk_rails_cb525e3a14 FOREIGN KEY (accepted_by_id) REFERENCES public.principals(id);


--
-- Name: people_loops fk_rails_cba21b1ad9; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_loops
    ADD CONSTRAINT fk_rails_cba21b1ad9 FOREIGN KEY (closed_by_id) REFERENCES public.people_events(id);


--
-- Name: authorization_claims fk_rails_cc0ae52300; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.authorization_claims
    ADD CONSTRAINT fk_rails_cc0ae52300 FOREIGN KEY (sentinel_request_id) REFERENCES public.sentinel_requests(id);


--
-- Name: shell_hosts fk_rails_d0003b8138; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.shell_hosts
    ADD CONSTRAINT fk_rails_d0003b8138 FOREIGN KEY (agent_id) REFERENCES public.principals(id);


--
-- Name: surface_correspondents fk_rails_d03277218e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.surface_correspondents
    ADD CONSTRAINT fk_rails_d03277218e FOREIGN KEY (agent_id) REFERENCES public.principals(id);


--
-- Name: group_memberships fk_rails_d05778f88b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.group_memberships
    ADD CONSTRAINT fk_rails_d05778f88b FOREIGN KEY (group_id) REFERENCES public.people_groups(id);


--
-- Name: places fk_rails_d0766b20bc; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.places
    ADD CONSTRAINT fk_rails_d0766b20bc FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: display_boards fk_rails_d160259cac; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.display_boards
    ADD CONSTRAINT fk_rails_d160259cac FOREIGN KEY (owner_id) REFERENCES public.principals(id);


--
-- Name: observations fk_rails_d1bb0fc601; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.observations
    ADD CONSTRAINT fk_rails_d1bb0fc601 FOREIGN KEY (author_entity_id) REFERENCES public.entities(id);


--
-- Name: mail_backends fk_rails_d33b645a89; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mail_backends
    ADD CONSTRAINT fk_rails_d33b645a89 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: ward_threats fk_rails_d427b16927; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_threats
    ADD CONSTRAINT fk_rails_d427b16927 FOREIGN KEY (reported_by_id) REFERENCES public.principals(id);


--
-- Name: activity_spans fk_rails_d469481fa4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.activity_spans
    ADD CONSTRAINT fk_rails_d469481fa4 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: intentions fk_rails_d80f0abf21; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.intentions
    ADD CONSTRAINT fk_rails_d80f0abf21 FOREIGN KEY (created_by_id) REFERENCES public.principals(id);


--
-- Name: text_backends fk_rails_d8aac112e3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.text_backends
    ADD CONSTRAINT fk_rails_d8aac112e3 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: browse_sessions fk_rails_d8df5fc7b2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.browse_sessions
    ADD CONSTRAINT fk_rails_d8df5fc7b2 FOREIGN KEY (browser_id) REFERENCES public.browsers(id);


--
-- Name: irc_lines fk_rails_da5c5ad322; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.irc_lines
    ADD CONSTRAINT fk_rails_da5c5ad322 FOREIGN KEY (irc_channel_id) REFERENCES public.irc_channels(id);


--
-- Name: authorization_claims fk_rails_dadeefcd8a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.authorization_claims
    ADD CONSTRAINT fk_rails_dadeefcd8a FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: intentions fk_rails_dbdc5ec7a3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.intentions
    ADD CONSTRAINT fk_rails_dbdc5ec7a3 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: ward_observations fk_rails_ddc8b11a9a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_observations
    ADD CONSTRAINT fk_rails_ddc8b11a9a FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: records fk_rails_e28b504d28; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.records
    ADD CONSTRAINT fk_rails_e28b504d28 FOREIGN KEY (collection_id) REFERENCES public.record_collections(id);


--
-- Name: agent_messages fk_rails_e59b64cbcb; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.agent_messages
    ADD CONSTRAINT fk_rails_e59b64cbcb FOREIGN KEY (recipient_id) REFERENCES public.principals(id);


--
-- Name: schedules fk_rails_e5a6d0fc5e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schedules
    ADD CONSTRAINT fk_rails_e5a6d0fc5e FOREIGN KEY (created_by_id) REFERENCES public.principals(id);


--
-- Name: people_notes fk_rails_e6014eb458; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_notes
    ADD CONSTRAINT fk_rails_e6014eb458 FOREIGN KEY (author_id) REFERENCES public.principals(id);


--
-- Name: record_collections fk_rails_ec6368c65c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.record_collections
    ADD CONSTRAINT fk_rails_ec6368c65c FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: sentinel_requests fk_rails_edda5c50a5; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sentinel_requests
    ADD CONSTRAINT fk_rails_edda5c50a5 FOREIGN KEY (capability_id) REFERENCES public.capabilities(id);


--
-- Name: usage_events fk_rails_efdc5578b2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_events
    ADD CONSTRAINT fk_rails_efdc5578b2 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: people_loops fk_rails_f4b8d65e20; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_loops
    ADD CONSTRAINT fk_rails_f4b8d65e20 FOREIGN KEY (group_id) REFERENCES public.people_groups(id);


--
-- Name: record_collections fk_rails_f4d99c1415; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.record_collections
    ADD CONSTRAINT fk_rails_f4d99c1415 FOREIGN KEY (proposed_by_id) REFERENCES public.principals(id);


--
-- Name: missions fk_rails_f765c80df4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.missions
    ADD CONSTRAINT fk_rails_f765c80df4 FOREIGN KEY (created_by_id) REFERENCES public.principals(id);


--
-- Name: persona_sheet_revisions fk_rails_f785fcdd17; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.persona_sheet_revisions
    ADD CONSTRAINT fk_rails_f785fcdd17 FOREIGN KEY (persona_id) REFERENCES public.personas(id);


--
-- Name: computers fk_rails_f7fddb2e93; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.computers
    ADD CONSTRAINT fk_rails_f7fddb2e93 FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: artifact_remarks fk_rails_f9035ae0b9; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifact_remarks
    ADD CONSTRAINT fk_rails_f9035ae0b9 FOREIGN KEY (parent_id) REFERENCES public.artifact_remarks(id) ON DELETE CASCADE;


--
-- Name: ward_observations fk_rails_f90f44b0cd; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ward_observations
    ADD CONSTRAINT fk_rails_f90f44b0cd FOREIGN KEY (asset_id) REFERENCES public.ward_assets(id);


--
-- Name: people_events fk_rails_f9e37afc25; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.people_events
    ADD CONSTRAINT fk_rails_f9e37afc25 FOREIGN KEY (group_id) REFERENCES public.people_groups(id);


--
-- Name: artifacts fk_rails_fa2e846773; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.artifacts
    ADD CONSTRAINT fk_rails_fa2e846773 FOREIGN KEY (decided_by_id) REFERENCES public.principals(id);


--
-- Name: consoles fk_rails_faa0b52adb; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.consoles
    ADD CONSTRAINT fk_rails_faa0b52adb FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: daybook_settings fk_rails_ff9efdaf0a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daybook_settings
    ADD CONSTRAINT fk_rails_ff9efdaf0a FOREIGN KEY (principal_id) REFERENCES public.principals(id);


--
-- Name: activity_spans; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.activity_spans ENABLE ROW LEVEL SECURITY;

--
-- Name: artifact_remarks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.artifact_remarks ENABLE ROW LEVEL SECURITY;

--
-- Name: artifact_uploads; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.artifact_uploads ENABLE ROW LEVEL SECURITY;

--
-- Name: artifact_versions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.artifact_versions ENABLE ROW LEVEL SECURITY;

--
-- Name: artifacts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.artifacts ENABLE ROW LEVEL SECURITY;

--
-- Name: audio_clips; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.audio_clips ENABLE ROW LEVEL SECURITY;

--
-- Name: authorization_claims; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.authorization_claims ENABLE ROW LEVEL SECURITY;

--
-- Name: blobs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.blobs ENABLE ROW LEVEL SECURITY;

--
-- Name: board_posts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.board_posts ENABLE ROW LEVEL SECURITY;

--
-- Name: browse_sessions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.browse_sessions ENABLE ROW LEVEL SECURITY;

--
-- Name: browsers; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.browsers ENABLE ROW LEVEL SECURITY;

--
-- Name: budget_backends; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.budget_backends ENABLE ROW LEVEL SECURITY;

--
-- Name: calendar_backends; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.calendar_backends ENABLE ROW LEVEL SECURITY;

--
-- Name: cast_episodes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.cast_episodes ENABLE ROW LEVEL SECURITY;

--
-- Name: cast_segments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.cast_segments ENABLE ROW LEVEL SECURITY;

--
-- Name: casts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.casts ENABLE ROW LEVEL SECURITY;

--
-- Name: code_repos; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.code_repos ENABLE ROW LEVEL SECURITY;

--
-- Name: console_sessions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.console_sessions ENABLE ROW LEVEL SECURITY;

--
-- Name: consoles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.consoles ENABLE ROW LEVEL SECURITY;

--
-- Name: conversations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.conversations ENABLE ROW LEVEL SECURITY;

--
-- Name: daybook_entries; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.daybook_entries ENABLE ROW LEVEL SECURITY;

--
-- Name: daybook_settings; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.daybook_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: display_boards; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.display_boards ENABLE ROW LEVEL SECURITY;

--
-- Name: display_frames; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.display_frames ENABLE ROW LEVEL SECURITY;

--
-- Name: display_posts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.display_posts ENABLE ROW LEVEL SECURITY;

--
-- Name: group_memberships; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.group_memberships ENABLE ROW LEVEL SECURITY;

--
-- Name: intention_verdicts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.intention_verdicts ENABLE ROW LEVEL SECURITY;

--
-- Name: intentions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.intentions ENABLE ROW LEVEL SECURITY;

--
-- Name: irc_channels; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.irc_channels ENABLE ROW LEVEL SECURITY;

--
-- Name: irc_lines; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.irc_lines ENABLE ROW LEVEL SECURITY;

--
-- Name: irc_seeds; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.irc_seeds ENABLE ROW LEVEL SECURITY;

--
-- Name: location_fixes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.location_fixes ENABLE ROW LEVEL SECURITY;

--
-- Name: mail_backends; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.mail_backends ENABLE ROW LEVEL SECURITY;

--
-- Name: message_nodes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.message_nodes ENABLE ROW LEVEL SECURITY;

--
-- Name: metric_points; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.metric_points ENABLE ROW LEVEL SECURITY;

--
-- Name: metrics; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.metrics ENABLE ROW LEVEL SECURITY;

--
-- Name: mission_trajectories; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.mission_trajectories ENABLE ROW LEVEL SECURITY;

--
-- Name: missions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.missions ENABLE ROW LEVEL SECURITY;

--
-- Name: note_backends; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.note_backends ENABLE ROW LEVEL SECURITY;

--
-- Name: observations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.observations ENABLE ROW LEVEL SECURITY;

--
-- Name: people; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.people ENABLE ROW LEVEL SECURITY;

--
-- Name: people_cursors; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.people_cursors ENABLE ROW LEVEL SECURITY;

--
-- Name: people_events; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.people_events ENABLE ROW LEVEL SECURITY;

--
-- Name: people_groups; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.people_groups ENABLE ROW LEVEL SECURITY;

--
-- Name: people_loops; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.people_loops ENABLE ROW LEVEL SECURITY;

--
-- Name: people_notes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.people_notes ENABLE ROW LEVEL SECURITY;

--
-- Name: person_handles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.person_handles ENABLE ROW LEVEL SECURITY;

--
-- Name: persona_sheet_revisions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.persona_sheet_revisions ENABLE ROW LEVEL SECURITY;

--
-- Name: petitions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.petitions ENABLE ROW LEVEL SECURITY;

--
-- Name: places; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.places ENABLE ROW LEVEL SECURITY;

--
-- Name: prompt_snapshots; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.prompt_snapshots ENABLE ROW LEVEL SECURITY;

--
-- Name: activity_spans realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.activity_spans USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (activity_spans.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: artifact_remarks realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.artifact_remarks USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (artifact_remarks.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: artifact_uploads realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.artifact_uploads USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (artifact_uploads.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: artifact_versions realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.artifact_versions USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (artifact_versions.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: artifacts realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.artifacts USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (artifacts.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: audio_clips realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.audio_clips USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (audio_clips.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: authorization_claims realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.authorization_claims USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (authorization_claims.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: blobs realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.blobs USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (blobs.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: board_posts realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.board_posts USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (board_posts.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: browse_sessions realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.browse_sessions USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (browse_sessions.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: browsers realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.browsers USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (browsers.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: budget_backends realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.budget_backends USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (budget_backends.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: calendar_backends realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.calendar_backends USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (calendar_backends.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: cast_episodes realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.cast_episodes USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (cast_episodes.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: cast_segments realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.cast_segments USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (cast_segments.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: casts realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.casts USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (casts.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: code_repos realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.code_repos USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (code_repos.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: console_sessions realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.console_sessions USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (console_sessions.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: consoles realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.consoles USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (consoles.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: conversations realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.conversations USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (conversations.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: daybook_entries realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.daybook_entries USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (daybook_entries.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: daybook_settings realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.daybook_settings USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (daybook_settings.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: display_boards realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.display_boards USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (display_boards.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: display_frames realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.display_frames USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (display_frames.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: display_posts realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.display_posts USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (display_posts.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: group_memberships realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.group_memberships USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (group_memberships.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: intention_verdicts realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.intention_verdicts USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (intention_verdicts.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: intentions realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.intentions USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (intentions.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: irc_channels realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.irc_channels USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (irc_channels.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: irc_lines realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.irc_lines USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (irc_lines.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: irc_seeds realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.irc_seeds USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (irc_seeds.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: location_fixes realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.location_fixes USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (location_fixes.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: mail_backends realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.mail_backends USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (mail_backends.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: message_nodes realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.message_nodes USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (message_nodes.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: metric_points realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.metric_points USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (metric_points.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: metrics realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.metrics USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (metrics.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: mission_trajectories realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.mission_trajectories USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (mission_trajectories.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: missions realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.missions USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (missions.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: note_backends realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.note_backends USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (note_backends.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: observations realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.observations USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (observations.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: people realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.people USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (people.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: people_cursors realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.people_cursors USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (people_cursors.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: people_events realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.people_events USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (people_events.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: people_groups realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.people_groups USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (people_groups.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: people_loops realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.people_loops USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (people_loops.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: people_notes realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.people_notes USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (people_notes.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: person_handles realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.person_handles USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (person_handles.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: persona_sheet_revisions realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.persona_sheet_revisions USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (persona_sheet_revisions.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: petitions realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.petitions USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (petitions.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: places realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.places USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (places.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: prompt_snapshots realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.prompt_snapshots USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (prompt_snapshots.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: record_collections realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.record_collections USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (record_collections.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: record_versions realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.record_versions USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (record_versions.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: records realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.records USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (records.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: schedules realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.schedules USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (schedules.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: sentinel_requests realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.sentinel_requests USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (sentinel_requests.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: shell_hosts realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.shell_hosts USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (shell_hosts.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: situation_observations realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.situation_observations USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (situation_observations.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: stake_recipients realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.stake_recipients USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (stake_recipients.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: text_backends realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.text_backends USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (text_backends.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: todo_backends realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.todo_backends USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (todo_backends.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: usage_payloads realm_visibility; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY realm_visibility ON public.usage_payloads USING ((( SELECT realms.rank
   FROM public.realms
  WHERE ((realms.slug)::text = (usage_payloads.realm)::text)) <= public.app_clearance_rank()));


--
-- Name: record_collections; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.record_collections ENABLE ROW LEVEL SECURITY;

--
-- Name: record_versions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.record_versions ENABLE ROW LEVEL SECURITY;

--
-- Name: records; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.records ENABLE ROW LEVEL SECURITY;

--
-- Name: schedules; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.schedules ENABLE ROW LEVEL SECURITY;

--
-- Name: sentinel_requests; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.sentinel_requests ENABLE ROW LEVEL SECURITY;

--
-- Name: shell_hosts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.shell_hosts ENABLE ROW LEVEL SECURITY;

--
-- Name: situation_observations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.situation_observations ENABLE ROW LEVEL SECURITY;

--
-- Name: stake_recipients; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.stake_recipients ENABLE ROW LEVEL SECURITY;

--
-- Name: text_backends; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.text_backends ENABLE ROW LEVEL SECURITY;

--
-- Name: todo_backends; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.todo_backends ENABLE ROW LEVEL SECURITY;

--
-- Name: usage_payloads; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.usage_payloads ENABLE ROW LEVEL SECURITY;

--
-- PostgreSQL database dump complete
--

SET search_path TO "$user", public;

INSERT INTO "schema_migrations" (version) VALUES
('20261229000002'),
('20261229000001'),
('20261227180001'),
('20261227000001'),
('20261226000002'),
('20261226000001'),
('20261225000005'),
('20261225000004'),
('20261225000003'),
('20261225000002'),
('20261225000001'),
('20261224000002'),
('20261224000001'),
('20261222000001'),
('20261221000001'),
('20261219000001'),
('20261215000001'),
('20261214000002'),
('20261214000001'),
('20261213000001'),
('20261206000001'),
('20261128000001'),
('20261126000001'),
('20261124000007'),
('20261124000006'),
('20261124000005'),
('20261124000004'),
('20261124000003'),
('20261124000002'),
('20261124000001'),
('20261123000002'),
('20261123000001'),
('20261121000004'),
('20261121000003'),
('20261121000002'),
('20261121000001'),
('20261120000003'),
('20261120000002'),
('20261120000001'),
('20261119000001'),
('20261118000002'),
('20261118000001'),
('20261114000001'),
('20261107000001'),
('20261103000001'),
('20261102000004'),
('20261102000003'),
('20261102000002'),
('20261102000001'),
('20261101000001'),
('20261025000001'),
('20261022000001'),
('20261016000001'),
('20261007140000'),
('20261007130000'),
('20261007120000'),
('20261006120000'),
('20261006000000'),
('20261003060000'),
('20261001202000'),
('20260929120000'),
('20260928221000'),
('20260928041600'),
('20260927193600'),
('20260927000001'),
('20260924190500'),
('20260924190000'),
('20260924180000'),
('20260924170000'),
('20260921000002'),
('20260921000001'),
('20260920063000'),
('20260920000003'),
('20260920000002'),
('20260920000001'),
('20260919185000'),
('20260919000001'),
('20260918000001'),
('20260915000001'),
('20260906000001'),
('20260718000002'),
('20260718000001');

