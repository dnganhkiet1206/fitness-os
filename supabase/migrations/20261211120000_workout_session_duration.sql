-- Wall-clock length of a live workout session (first ticked set → finish, rests included), in
-- seconds. Written by the iOS app when a tracked session is finished; NULL for manual logs and
-- older rows. Used to estimate today's exercise minutes and active kcal more accurately than the
-- set-based estimate (Kiệt 11/12/2026). The app caps implausible values when reading.
ALTER TABLE public.workout_sessions
  ADD COLUMN IF NOT EXISTS duration_sec integer;

ALTER TABLE public.workout_sessions
  DROP CONSTRAINT IF EXISTS workout_sessions_duration_sec_check;

ALTER TABLE public.workout_sessions
  ADD CONSTRAINT workout_sessions_duration_sec_check
  CHECK (duration_sec IS NULL OR (duration_sec > 0 AND duration_sec <= 86400));

COMMENT ON COLUMN public.workout_sessions.duration_sec IS
  'Live session length in seconds (first ticked set to finish, rests included); NULL for manual logs / legacy rows.';
