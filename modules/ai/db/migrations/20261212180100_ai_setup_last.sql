-- ai: the "Ask" setup step goes last in the Setup list (overseer, 2026-12-12).
--
-- foundation_setup_overview() places steps in rounds: a step comes once every step in its `after`
-- list is placed, ties by title. With `after` empty, "Ask" was in the first round and sorted
-- first. It is optional and depends on nothing, so it now comes after every required step
-- (foundation, inventory, jobs, money) and lands last. A step of a module the business has off
-- is left out of `after`, so it never waits on a missing module.

select public.foundation_register_setup_step('ai', 'Ask', false,
  array['foundation', 'inventory', 'jobs', 'money'], '/m/ai', true);
