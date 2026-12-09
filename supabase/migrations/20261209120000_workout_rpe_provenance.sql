-- Preserve whether a workout's session RPE was actually reported or merely
-- inherited from the planned set prescription. Legacy rows remain NULL and are
-- deliberately excluded from measured internal training load.
ALTER TABLE public.workout_sessions
  ADD COLUMN IF NOT EXISTS session_rpe_source text;

ALTER TABLE public.workout_sessions
  DROP CONSTRAINT IF EXISTS workout_sessions_session_rpe_source_check;

ALTER TABLE public.workout_sessions
  ADD CONSTRAINT workout_sessions_session_rpe_source_check
  CHECK (
    session_rpe_source IS NULL
    OR session_rpe_source IN ('actual', 'self_reported', 'planned')
  );

COMMENT ON COLUMN public.workout_sessions.session_rpe_source IS
  'Provenance for session_rpe: actual per-set report, self-reported session RPE, planned fallback, or NULL for legacy/unknown rows.';
