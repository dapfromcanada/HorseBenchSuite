# apps/web

The app shell: menus, layout, login screen and routing for office, tablet (offline PWA) and
phone. React + TypeScript + Vite, shadcn/ui on Tailwind. Created in Phase 0.

Module screens are NOT here: each module keeps them in `modules/<name>/ui/`, and the shell
imports them through a path alias (`@modules/<name>`). Shared components live in
`src/components/` (see `/GUI_Standards.md`).
