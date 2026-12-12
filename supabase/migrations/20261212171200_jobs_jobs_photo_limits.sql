-- Job photos are pictures only, up to 10 MB (outside audit C4; Derek, 2026-12-12).
--
-- The job-photos bucket had no type or size limit (the stack's 50 MiB, any type: a tool.exe was
-- accepted). The storage server now refuses anything that isn't JPEG, PNG, HEIC or WebP, and
-- anything over 10 MB (10 x 1024 x 1024 bytes), before it reaches the folder. The row rules
-- (own business's folder only) are unchanged. The tablet checks the same before it saves a photo
-- and says "Only photos can be added (JPEG, PNG, HEIC or WebP), up to 10 MB."

update storage.buckets
set allowed_mime_types = array['image/jpeg', 'image/png', 'image/heic', 'image/webp'],
    file_size_limit = 10485760
where id = 'job-photos';