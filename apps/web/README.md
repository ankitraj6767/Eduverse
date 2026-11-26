# Eduverse web

Next.js public school pages and school workspace. Install dependencies with Node 24 and `npm ci`. Run `npm run dev`, or `npm run build && npm start`.

Copy `.env.example` to `.env.local` and configure valid values. The Keycloak confidential client uses standard authorization-code flow, PKCE S256, and client secret Basic authentication. Register only the exact web origin's `/auth/callback` and `/workspace` as callback and post-logout URLs. Configure its access token audience for the Spring API. The API is the authorization authority. Never enable loopback HTTP in a deployed environment or place any of these settings under `NEXT_PUBLIC_`.

- `/schools/{slug}` reads public branding from the API, validates the contract and gives missing/unpublished schools a 404. This is not the full CMS.
- `/workspace` lists the signed-in account's memberships. The school directory supports reading and creating student records only when the API grants each permission.
- `/workspace/{schoolId}/branding` lets users with `schools.brand.configure` update the display name, accent, timezone, locale, and public availability. Revisions prevent one editor from silently replacing another editor’s work; users reload and review the latest version after a conflict. The API rechecks permission and revision on every save.
- `/workspace/{schoolId}/roles` lets authorized managers list, create, and update roles. Managers cannot delegate permissions they do not hold, delegate role management, or edit protected administrator roles. Authorized managers can grant or revoke eligible roles by selecting an active member’s identity-provider subject from a paginated list. The picker does not expose names or contact information.
- `/workspace/{schoolId}/academics` supports academic year and class setup, class rosters, and student placement. Rosters and placement also require student record access, and placements do not transfer students between classes.
- Open a class roster to view attendance by date. Attendance requires access to academic and student records, along with attendance permissions. Marks are revision-checked per student and future dates cannot be marked in the school’s time zone.
- Open a student from the directory to view their student number and display name. Users with update permission can edit only the display name; conflicting edits require a reload.
- Staff assigned to classes can open **My classes** for the selected school. This gives class-scoped roster and attendance access only; marking requires a specific grant for that class and an enabled attendance module.
- **My children** lists only linked student names for the signed-in school member. Authorized staff can manage a student’s verified app access, issue a private one-time invitation, and revoke links with confirmation. Does not send emails or represent custody.
- Staff with admissions configuration access can build, validate and review a pipeline before publishing the immutable definition, without gaining permission to read admission cases.
- **Curriculum** manages each academic year’s terms and subjects. **Timetable** shows weekly periods in school-local time; academic managers can schedule periods and assigned teachers can view their own classes.
- **Admissions forms** allows configuration staff to build closed forms from a saved pipeline, preview their structured questions, and explicitly open or close intake. Applicants can reach an open form only when school branding is also public.
- **Fee plans** lets authorized staff prepare and publish fixed fee schedules with exact minor-unit amounts and currency precision supplied by the API. Creating or publishing a plan neither issues a bill nor charges or collects money.
- Browser code never sees the API access token in JavaScript. Web stores an encrypted HttpOnly short-lived session cookie, with no refresh token; a fresh authorization is required on expiry, and oversized cookies are rejected. The IdP can still have its own SSO session.
- Run `npm test`, `npm run typecheck`, and `npm run build`. For fixture-driven browser tests, first run `npx playwright install chromium`, then `npm run test:e2e`. The fixture tests use local synthetic data only, and do not replace real Keycloak/PostgreSQL acceptance.

`npm run test:live` verifies the browser journey against local, real Keycloak and the school's PostgreSQL-backed API. Use only a disposable database seeded with the synthetic Cedar/Willow setup and give the synthetic registrar password via `EDUVERSE_SMOKE_PASSWORD`. This test creates a synthetic student record.
