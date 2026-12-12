-- Job photos are pictures only, up to 10 MB (outside audit C4; Derek, 2026-12-12). The storage
-- server enforces the bucket's limits; this checks they are set. The uploads themselves (a .exe,
-- a text file, an 11 MB picture refused; a small JPEG accepted) are tested through the API in
-- modules/jobs/tests/test_photo_limits.py.

begin;
create extension if not exists pgtap with schema extensions;
select plan(3);

select is((select file_size_limit from storage.buckets where id = 'job-photos'), 10485760::bigint,
          'job-photos takes at most 10 MB a file');
select is((select array(select unnest(allowed_mime_types) order by 1) from storage.buckets where id = 'job-photos'),
          array['image/heic', 'image/jpeg', 'image/png', 'image/webp'],
          'job-photos takes only JPEG, PNG, HEIC and WebP');
select is((select public from storage.buckets where id = 'job-photos'), false, 'job-photos is still private');

select * from finish();
rollback;
