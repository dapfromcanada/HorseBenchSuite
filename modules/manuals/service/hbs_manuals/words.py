"""The words a person sees from the converter. The first four are the spec's
(modules/manuals/SPEC.md "Rules to enforce") and match manuals_word() in the database."""

NOT_PDF = "Upload a PDF."
TOO_BIG = "That file is too big. Keep it under 50 MB."
TOO_BIG_TO_READ = "This file is too big to read."  # unpacks past 50 MB (audit E4)
SCANNED = "We couldn't read any text in this PDF. Scanned manuals aren't supported yet."
MISSING = "That manual isn't there."

# Not in the spec's table (cases it doesn't name); plain words in the same voice.
LOCKED = "This PDF is locked with a password. Upload a copy without one."
BROKEN = "We couldn't open this PDF. It may be damaged. Try saving it again as a PDF."
NO_FILE = "The file didn't finish uploading. Add the manual again."
SIGN_IN = "Sign in again to add a manual."
NOT_WORKING = "Reading manuals isn't working right now. Try again later."
READY = "Ready."
