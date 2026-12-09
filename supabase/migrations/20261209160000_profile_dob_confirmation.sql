-- Adult-only health calculations require an explicitly confirmed DOB.
-- Existing profiles default to false so a historical onboarding placeholder
-- cannot silently qualify an under-18 user for adult BMR / nutrition targets.
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS dob_confirmed boolean NOT NULL DEFAULT false;
