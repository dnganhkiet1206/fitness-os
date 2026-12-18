-- D12 (Evidence-Based Planning), approved by Kiệt 18/12/2026: data for real "short session"
-- personalisation. Both columns are written by the iOS app when a live session is finished;
-- NULL for manual logs and older rows. Additive only: no backfill, no RLS change (the table's
-- existing owner-only policies cover the new columns).
--
-- started_at: when the first set was ticked (the session clock's start). duration_sec (11/12)
--   is measured from the same moment.
-- skipped_exercises: planned exercises the user removed from the session or did not tick a
--   working set of — [{ "exerciseId"?: text, "exerciseName": text, "reason": "removed" | "not_done" }].
ALTER TABLE public.workout_sessions
  ADD COLUMN IF NOT EXISTS started_at timestamptz,
  ADD COLUMN IF NOT EXISTS skipped_exercises jsonb;

ALTER TABLE public.workout_sessions
  DROP CONSTRAINT IF EXISTS workout_sessions_started_at_check;

-- A session cannot start after it was logged. (The app also leaves out a start more than a day
-- before the logged time.)
ALTER TABLE public.workout_sessions
  ADD CONSTRAINT workout_sessions_started_at_check
  CHECK (started_at IS NULL OR started_at <= date_time);

ALTER TABLE public.workout_sessions
  DROP CONSTRAINT IF EXISTS workout_sessions_skipped_exercises_check;

ALTER TABLE public.workout_sessions
  ADD CONSTRAINT workout_sessions_skipped_exercises_check
  CHECK (skipped_exercises IS NULL OR (jsonb_typeof(skipped_exercises) = 'array'
                                       AND jsonb_array_length(skipped_exercises) <= 100));

COMMENT ON COLUMN public.workout_sessions.started_at IS
  'When the live session started (first ticked set); NULL for manual logs / legacy rows.';
COMMENT ON COLUMN public.workout_sessions.skipped_exercises IS
  'Planned exercises removed or not done in this session: [{exerciseId?, exerciseName, reason: removed|not_done}]; NULL for manual logs / legacy rows.';
