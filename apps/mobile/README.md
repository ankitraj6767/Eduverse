# Eduverse mobile

One Flutter codebase for Android and iOS. The app implements the public school lookup: enter the school code, retrieve a published profile, and render the school-specific brand from the API. The public lookup stores no student records or authentication tokens.

## Run locally

Use Flutter **3.50.1** (also pinned in `.fvmrc`). Start the Eduverse API and ensure the target school's public profile is enabled. Then:

```sh
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=EDU_API_ORIGIN=https://your-development-api.example
```

The origin is environment configuration, not something supplied by a school. The client expects HTTPS in release builds. For a local Android emulator, use `http://10.0.2.2:8080` in a debug build; for iOS simulator or other local development, use a trusted HTTPS endpoint if the platform disallows local HTTP. Do not grant broad cleartext exceptions in release.

## Scope and next work

- Public API: `GET /api/v1/public/schools/{slug}`; validates the returned school code and brand settings. No authentication or sensitive data is sent.
- A published school profile offers **Browse admission forms**. The V21 preview makes anonymous, read-only requests to `GET /api/v1/public/schools/{slug}/admission-forms` and `GET /api/v1/public/schools/{slug}/admission-forms/{formKey}` using the same configured API origin. It shows the school's published titles, guidance, and question choices without displaying form inputs. The preview itself sends no answers, applicant information, authentication, or receipt requests and does not open any external application URLs. Direct preview links first check that the school profile is publicly available. The API still determines whether each form is available.
- Separate cache and cancellation per school, safe transport error states, and dynamic Material 3 colors.
- Next slices: verified production callbacks, additional permission-based workflows, and privacy-reviewed offline storage. The public profile does not assert school membership or expose a private workspace.
- Native build, simulator/device, app links, and store signing need platform-specific verification. No stores or release deployment are configured.

## Private workspace (development only)

The Android/iOS **debug** app can sign in using the device browser, select a
server-authorized school, and open the read-only tools assigned to the account:
student directory (`students.read`) and academic years/classes (`academics.read`).
Choose **Academic years and classes**, then a year and section. Class rosters need
`academics.read` and `students.read`. The class attendance tool additionally
requires `attendance.read` and shows recorded and not-yet-marked students for
a selected date.
Under **My classes**, assigned staff with `class_activities.read` can open
**Group activities**, choose one school-local date, and see fixed group categories
only when the school has enabled the activity log. The view records nothing and
does not show individual learner information, attendance or pickup status.
It sends only access tokens to the configured HTTPS API for those requests. The API must
enforce tenant and permission checks; the app's controls are not authorization.
Only the refresh token is persisted, in the Android protected store or
device-only iOS Keychain. Sign-out blocks the workspace immediately, clears
local credentials, and then attempts Keycloak browser logout.

```sh
flutter run --debug \
  --dart-define=EDU_API_ORIGIN=https://api.dev.example \
  --dart-define=EDU_OIDC_ISSUER=https://identity.dev.example/realms/eduverse
```

The Keycloak development realm needs an OpenID Connect public client named
`eduverse-mobile`: standard flow enabled, PKCE method required S256, client
authentication/implicit/password/direct grants disabled, and an audience mapper
for `eduverse-api`. Register exactly `com.eduverse.mobile:/oauth2redirect`
as both the login and post-logout callback. No wildcard redirect, client secret,
or cleartext sign-in is supported. Use synthetic student records for testing.
The public lookup can still use its debug-only local HTTP configuration; that
origin is never allowed for the private workspace.

Profile and release builds do not register the development callback and do not
enable private sign-in. Before graduation, set up and verify an exact
`https://<owned-domain>/oauth2redirect` with Android App Links (Digital Asset
Links) and iOS Universal Links (Associated Domains), its exact Keycloak redirect
and post-logout URLs in a separate production public client, and use real
device checks of sign-in, tenant isolation, session restore and logout.

### Optional signed Flutter applicant-status acceptance (Linux host)

Use the normal checked-out repository, a **local** Docker Unix socket with
Engine server **28.0.0+** (for localhost-only published ports) and Compose
**v2.24.4+** (for exact replacement of default port bindings), Java 21,
Maven 3.9+, Flutter **3.50.1** (pinned in `.fvmrc`), Python 3, GNU coreutils
and the existing OpenSSL/curl prerequisites. This mode uses the repository's
PostgreSQL 17.12 and Keycloak 26.8.2 images. Allow at least 2 GiB free on the
checkout and temporary filesystems, plus space for the Docker images/cache.
Ports 15432, 18080 and 18081 must be free. No Chromium, npm, Android or iOS
device, externally hosted app, test email service, or real account is needed.

Before running the fixture, pre-cache the Flutter engine for this host and
locked Dart packages (these setup commands may fetch build dependencies):

```sh
(cd apps/mobile && flutter pub get --enforce-lockfile)
flutter precache --linux
bash scripts/test-live.sh --verified-applicant-status
```

The launcher uses a fresh, disposable Compose project and database, binds
all host services only to the fixed alternate loopback addresses, and runs
one offline Flutter test against Spring. It creates five synthetic Keycloak
actors, including an unverified control, and provides Flutter only a path to
a short-lived `0600` bearer file inside a private `0700` temporary directory.
Do not capture the file, credentials, or private logs. The launcher removes
its temporary project, volumes, token file and logs, and must report that the
protected PostgreSQL fixture is unchanged. Status-only behavior is covered;
this does **not** prove mobile browser OAuth, secure storage, device links,
TLS or readiness to deploy. The standard browser and library modes are unchanged.

### Academic browse API

- `GET /api/v1/schools/{schoolId}/academic-years` lists up to 200 years.
- `GET /api/v1/schools/{schoolId}/academic-years/{yearId}/classes` lists up to 400 classes for that year.
- `GET /api/v1/schools/{schoolId}/academic-years/{yearId}/classes/{classId}/students?limit=50&after={studentNumber}` loads the read-only class roster 50 students at a time. Omit `after` for the first page.
- Year and school IDs come from server-authorized selections; class rows must
  report the selected year. The client rejects invalid date ranges and stale
  requests. Roster pages are scoped to the selected school, year and class.
  Changing any selection or signing out cancels the outstanding request and
  drops in-memory student data. No editing or placements are enabled.

### Attendance API

- `GET /api/v1/schools/{schoolId}/academic-years/{yearId}/classes/{classId}/attendance/{date}/roster?limit=50&after={studentNumber}`
  returns a page with student names and nullable marks. The server must enforce
  both `attendance.read` and `students.read`; the app also needs
  `academics.read` to navigate to the class. The app does not call a raw UUID
  marks endpoint or load a separate roster to infer student names.
- Date selection uses the academic year's calendar dates. The server remains
  authoritative on the window. Not marked is distinct from Absent. Counts cover
  only loaded pages when more students may be available.
- Changing the date or leaving the class discards pending responses and clears
  private rows. No marking, editing, or offline attendance data is supported.

### Join a school by invitation

After browser sign-in, choose **Use school invitation** in the school picker.
Paste the school ID and one-time code from your administrator, then choose
**Join school**. Membership is refreshed after a confirmed redemption. Roles
are assigned separately; joining does not grant a role.

Mobile sign-in asks only for `openid email`. Keycloak must provide `email` and
`email_verified` in the access token. The API checks a verified email that
matches the invitation; the app never takes an email address from the form.
If an existing session lacks the email claim, sign out and sign in again.
Only the validated school UUID is in the API path; the code is sent in the
HTTPS POST body and is not logged, stored, or automatically retried. Drafts are
cleared when leaving or backgrounding the form. If the result is unconfirmed,
check your schools before attempting to redeem again.

### My classes for assigned staff

After opening a school, choose **My classes**. This reads
`GET /api/v1/schools/{schoolId}/my-classes` and only shows assignments for the
signed-in active member. Staff can open an assigned class's paginated roster
without school-wide academic or student read permissions. The attendance tool
is available only when that assignment's response enables it and the current
API authorization still permits the requested class and date.

Assignment IDs come only from the authenticated response. The roster and
attendance calls are scoped to its exact school, year and class; no student
directory or school-wide academics access is inferred. The app cancels work and
drops rows if the user changes school/class, backgrounds the workspace, or
signs out. Only assignments that explicitly permit marking can open the
assigned-class batch workflow below.

### My children

Open a school and choose **My children** to see the children currently linked
to the signed-in member at that school. The screen shows names only; there
are no child detail or management actions, and it grants no broad student
or class access.

The app reads `GET /api/v1/schools/{schoolId}/my-children?limit=50&after={studentId}`
with an optional opaque UUID cursor bound to the current school and session.
The server checks active membership and non-revoked links on each call. Moving
to the next page or refreshing replaces the last page rather than accumulating
names, and access errors clear the page. Switching school, backgrounding, or
signing out cancels outstanding reads and removes private rows.

### Admissions cases (read only)

Staff with `admissions.read` can open **Admissions cases** within a school.
The list and details show the case reference, applicant name, configured stage
and decision. Case history uses readable names from the selected case's
configured pipeline and shows timestamps in the device time zone. An
admission decision does not confirm enrollment.

The app only reads the school-scoped `/api/v1/schools/{schoolId}/admission-cases`,
`/admission-cases/{caseId}`, `/admission-cases/{caseId}/history`, and the
matching `/admission-pipelines/{pipelineId}` endpoints. List and history pages
load 50 records at a time. Case links and cursors are bound to the school,
session and privacy epoch. Leaving or backgrounding the workspace cancels
requests and removes private rows. No case creation, editing, public
application, or enrollment actions are available in this screen.

### Student placement history

The school-wide Student directory opens a student's recorded academic-year
placement history only when the account has both `students.read` and
`academics.read`. The read-only V24 request
`GET /api/v1/schools/{schoolId}/students/{studentId}/placements` uses an
opaque selection from the directory. It shows up to 100 entries, newest
academic year first, with year dates, class and section. Class rosters and
guardian views do not link to placement history. The screen cancels reads and
clears its records on navigation, sign-out, lock, or rejected access. It does
not change placements or promote students.

### School fee plans

The private school workspace shows **Fee plans** only for effective `fees.read`
or `fees.manage`. The screen reads the school-scoped V22
`GET /api/v1/schools/{schoolId}/fee-plans` (50 at a time) and
`GET /api/v1/schools/{schoolId}/fee-plans/{planId}`. It labels draft/unpublished
and published plans, shows planned dues dates as school calendar dates, and
formats totals and dues exactly from integer minor units with the server's
`currencyMinorDigits`. A planned amount is not a student balance or a bill.
This screen does not query students, invoices or payments, and cannot publish
plans, issue charges, or collect money. School changes, leaving the screen,
and locking the workspace cancel its outstanding reads.

### Issued family invoices

**My children → View family invoices** appears only after the school confirms
an active guardian link. It reads the V25 `/my-fee-invoices` list and detail for
the selected school; the API rechecks school membership and guardian access on
every request. The app shows only issued invoices with the linked child's
name, invoice reference, exact original amount and installment dates. No
drafts, internal student IDs, or collection actions are shown. Due dates are school calendar dates, while the issue date is rendered
in the device's time zone. Leaving the view or locking the workspace cancels
reads; refresh clears old rows before rechecking access.

**View recorded receipts** on a verified issued invoice opens that invoice's
private V42 `/recorded-payments` ledger. Every page rechecks the exact issued
invoice and its active guardian link. Amounts use exact minor units and the
invoice's currency precision. The view shows school-local received dates,
offline payment methods, school-issued receipt references, reversal status,
and the school ledger's balance (which excludes reversals). No online
collection, refunds, staff notes, downloads, or internal record identifiers
are exposed. Leaving or locking clears results and cancels outstanding reads.

### Family homework

**My children → View family homework** appears after the school confirms a
linked child. The V27 school-scoped `/my-homework` read lists only published
assignments shared with the current family and pages 50 results at a time.
It shows subject, class and section, school-calendar due dates and expandable
plain-text instructions. It does not open links or show the author, child IDs,
drafts, or submission actions. Changing school, leaving the screen or locking
the workspace cancels reads. Refresh hides old rows while checking for updates.

### Student homework and written answers

**My homework** requires an active student linkage verified through
`GET /api/v1/schools/{schoolId}/my-student` before loading the student's
own published assignments. The student's submission endpoint reads and
writes only that student's own answer. Instructions and answers display as
plain text. Review followed by explicit **Submit answer** issues one PUT
using revision zero for a first answer, or the last server-reported revision
for a replacement. A conflict reloads the saved answer for review without
retrying the write; if the school reports that its local deadline passed,
the editor closes. An uncertain result must be checked by reopening the
assignment. No drafts, attachments, author information or generalized
student data are stored or offered. Navigation, sign-out and backgrounding
clear the draft and cancel pending requests; a cancelled send may already
have reached the school.

### Released homework feedback

In an already submitted assignment, **Check feedback** reads the student's
own current answer before calling the V30 `/feedback` endpoint. The screen
shows only the score and plain-text comment released for that exact
submission revision. A missing grade is an empty state, not a score of zero.
Refresh and a changed answer discard prior feedback; edits, navigation and
the workspace lock hide the panel and cancel pending checks. No teacher
identifiers, draft grades, grading actions or external links are available.

### Examinations

**Examinations** shows only the V31 published schedule returned by
`GET /api/v1/schools/{schoolId}/my-exams`. The workspace first verifies
a current student account or, if there is no student link, a current
guardian link. The API independently validates active membership, enabled
examinations and the applicable student placements. The visible date
and exact 24-hour times are school-local, with no device-time conversion.
Each page sorts its exams by date while preserving the server's opaque
pagination. The schedule itself contains no results, personal identifiers,
links or edit actions. Refresh hides previous rows while checks run; leaving the
view or locking the workspace cancels reads.

### Released examination results

A verified student can select **View result** for an examination listed in
the schedule. The workspace re-verifies the student link on every read
before fetching this exact examination's V32 `/my-exams/{examId}/result`.
A missing released record is distinct from access denial. Scored points and
their maximum are parsed from exact decimals, without floating-point
rounding; absent and exempt are separate statuses, not zero scores.
Guardians use **View linked result**. Linked children only appear after opening
that choice; before reading a selected child's result, the client rechecks
that exact active link and that the chosen exam is still in the published
schedule. Accounts with both roles can open guardian examinations from
**My children** while their school tools retain the student route. Results may
show a school-provided grade label for scored marks when available. Nothing
can be graded, changed, or downloaded; leaving, refreshing or locking clears
prior results.

### Released report cards

**My report cards** verifies the student's own link. **Linked report cards**
first shows a private chooser for the account's active linked children.
The school-scoped lists are paged and include only term, template and released
version metadata, not marks. On each detail read the app rechecks the exact
link and current released version before requesting that selected term and
student's report. Changed or withdrawn versions clear the view and require
returning to the list. Reports preserve the school's configured section order,
show exact decimal marks, and display remarks as plain text. Refresh, leaving
the screen, or locking the workspace drops prior data; no editing, PDF,
downloads, or internal identifiers are provided.

### Assigned attendance corrections

On an assigned class's selected attendance date, an eligible account with
`attendance.corrections.request` can request a correction only for an
existing recorded mark. The app rechecks the class assignment and the
server's correction capability, sends the exact original revision once,
and never changes the official attendance in the client. Requests and
decision reasons are displayed as plain text in the paged class/date list.
A stale mark or pending duplicate requires reloading the official roster;
an uncertain response is checked in the request list rather than resent.
The app does not approve or reject requests. Drafts and requests are
discarded from the screen when changing scope or locking the workspace.

### Assigned-class attendance marking

Authorized class markers can open **Mark attendance** for a school date from
**My classes → Class attendance**. They select a status per learner (nothing is
selected by default), review each change, and explicitly confirm at most 50
changes from one roster page. The app rechecks the exact assignment, date,
closure, correction policy, and each selected mark before sending one atomic
V43 batch. Existing marks are unavailable when approval is required. Discarded
or stale selections are never silently reassigned; refresh preserves only
unchanged selections and requires a fresh review. An unconfirmed save is
not replayed: check official attendance first. Changing scope, leaving, or
locking the workspace clears selections and cancels requests.

### School calendar

**School calendar** queries the school's private V40 `/my-calendar` only
after you enter a start and end date. The dates must be valid calendar days
at most 366 days apart. The app rechecks active membership before each page;
the server decides which published school and class events are visible.
Published records determine the event and closure labels. Dates are shown
without any device time zone conversion, sorted by start date within each
page. No child identifiers, editable records, external links, or exports are
available. Changing the date window, leaving, or locking clears prior results
and cancels reads.

### Personal and linked-child attendance

**My attendance** verifies the student's own active school link. **Linked
attendance** first opens a private child chooser; it never opens a child's
records until a child and a date range are chosen. Reads use the school's
V42 `/my-attendance` or exact `/my-attendance/children/{child}` endpoint.
Each page rechecks the corresponding link. The app shows recorded status,
class, section and academic year newest first, using school-local dates
without device time zone conversion. Unrecorded dates are not inferred.
The date range is bounded to 366 days apart. Changing it, leaving the view,
or locking the workspace clears prior results and cancels reads. There are no
editing, export, or internal identifier displays.

### Published library catalog

**Library catalog** checks the selected school’s private V44
`/my-library/capability` before showing search, and checks it again before
each explicitly requested catalog page. Browse all published books with a
blank entry, or search by the literal beginning of a title, author name or
ISBN (at most 80 characters). Results show book metadata and aggregate active
copy counts. When supplied by the server, available copies represent active
copies without an open loan, not a reservation guarantee. The catalog has no
staff inventory, accession codes, editing, borrowing controls, or public access.
School changes and app lock clear the search and results and cancel reads.

From the same screen, **My library loans** verifies the student's own link;
**Linked library loans** first asks the guardian to select a linked child.
Each V45 loan page rechecks library access and the exact link. It shows book
title, optional author, and the school's issued, due, and returned dates
without device time zone conversion. It does not show raw record or borrower
IDs, staff notes, reserve or return controls, fines, or payment actions.
Leaving or locking cancels requests and clears the private selection.

### Published learning courses

**Learning courses** first checks the selected school’s private, optional V46
learning module. **My learning courses** uses the verified student account;
**Linked learning courses** explicitly chooses a child from verified linked
children. Course pages and lesson detail recheck the appropriate account link;
the API enforces the current school-local placement and published revision.
The app renders summaries and ordered lessons as plain text and does not
activate links, load media, or edit course content. The V47 course progress
panel counts completed lessons using the school’s records. Only students can
mark a lesson from their own published course complete; the linked-child view
is read-only. Completion dates are school-local dates. The app reads saved
progress after a successful submission rather than assuming it was recorded,
and never retries a write automatically. Archived or unavailable courses
do not leave cached lessons or progress visible. Leaving scope or
locking the workspace clears selections and cancels reads.

### Assigned school transport stop

**School transport** checks whether the selected school enables this private
V49 feature. A verified student can check their own stop; a guardian must
explicitly choose an exact linked child. Refresh rechecks the module and
account link. The API decides whether that current assignment is visible.
Only the route and stop labels and scheduled local pickup/drop-off times are
shown, with the school’s time zone label. No maps, live location, vehicle
telemetry, arrival predictions, other stops or identifier displays. Leaving,
losing access or locking the workspace clears stale results.

### Recorded transport trip history

**My recorded trips** and **Linked child’s recorded trips** are private
read-only V52 views. Select a service date from the school’s verified
`/my-transport/trip-window`; the app does not infer the date or time zone
from the device. It rechecks the module and the own student or exact linked
child before reading the selected day’s trip records. The current assigned
stop is not a prerequisite: recorded history may still include a previous
route. The view shows only scheduled local time and recorded trip and rider
states, not live location, actual arrivals, GPS, or raw identifiers. Leaving
or locking cancels reads; selecting another date starts a fresh read.

### Published school notices

**School notices** is an optional private V50 view. It checks the school’s
module availability and active membership before entry and every page.
School-wide notices are available to members without requiring a student
link. The API decides which current-class notices a verified learner or
explicitly selected linked child may see. Notices are read-only, with
plain text and no active links, push, SMS, email, or outbound actions.
Leaving or locking the workspace clears the selection and cancels reads.

### Boarding bed allocation

**Hostel allocation** is a private, default-off V54 view. The app rechecks
school membership, module access, and the student's own account or the
guardian’s exact selected child before every read. It shows only the active
allocation's building and room labels, bed code and school-local allocation
date. An unavailable allocation does not reveal whether it was released or
never assigned. No resident directory, addresses, internal IDs, editing, or
local persistence. Leaving or locking clears the view and cancels reads.

### Class conferences

**Class conferences** uses the optional private V55 module and an explicitly
selected guardian-linked child. It checks the same school and active
relationship before each page or action. The guardian can browse open
class slots and their own reservations. Reservations and cancellations
require review of the exact child and school-local date, time and time zone;
a fresh school response verifies that choice before sending the action.
Unconfirmed actions are not replayed automatically. The app has no calendar
links or outbound messages. Closing or locking clears selections and cancels
client requests; check reservations later if an action may already have reached
the school.

### School operations overview

**Operations overview** is an optional, read-only V57 tool for authorized
school staff. The app checks the module and access, displays the school's
attendance date window and requests an exact day only after explicit
selection. The response labels the chosen attendance day separately from
today's school-local snapshot. Sections that are not available to the account
never display zero. Available sections show aggregate counts only, not charts,
student records or raw identifiers. Leaving or locking clears data and
cancels reads.

### Course quizzes

In a published course, **View course quizzes** opens the verified student's
own plain-text single-choice paper or existing saved score. Review all
answers before explicitly submitting the one attempt. If a response is
ambiguous, the app checks for a saved score before offering an explicit retry
of the identical answers with the same operation ID. Nothing is retried
automatically. **View quiz scores** for an explicitly verified linked child
only reads scores and totals. No answer keys, proctoring or tracking.
Leaving or locking clears the quiz form, pending review and operation ID;
responses are not persisted locally.

### Released Bonafide certificate details

**School certificates** opens private V58 metadata for a verified student
or an explicitly selected linked child. The app rechecks the school module
and exact account relationship before each page or detail request. It shows
only released Bonafide records, with school-local issued and capture dates
and the captured school and placement labels. The screen carries no
signature or public verification. It does not fetch, share or save a PDF.
Leaving or locking clears the view and cancels private requests.

### Private school helpdesk

**School helpdesk** is an optional V59 view for active school members.
It shows only the signed-in member’s requests and school responses. To
open a request, choose an enabled category, write plain text, then review
and explicitly confirm. After an unconfirmed response, the member first
checks their current requests, then can explicitly retry with the same
sealed content and operation ID. Cancellation requires a separate review and
fresh exact revision; it is never automatically replayed. The app does
not send messages outside the helpdesk or attach, save or upload files.
Leaving or locking clears the form and cancels private requests.

**View private notes** on an exact helpdesk request opens read-only V60
history in original order. Open or in-progress requests accept an explicitly
reviewed plain-text note. A retry after an uncertain response requires
checking the history first and uses the same sealed body and operation ID.
Closed requests show notes but cannot accept new ones. The app has no
outbound notifications, attachments or participant identifiers in this view.

### Private staff leave

**Staff leave** is a V61 self-service view for staff with `leave.request` in
the selected school. It rechecks the school's permission and local date,
then shows only enabled categories and the staff member's own requests.
An inclusive 1–30 calendar-day range starting today or later requires a
separate review and explicit confirmation. A pending request can be
withdrawn only after reviewing its exact dates and fresh revision.
After an uncertain submission, check your own current requests before
explicitly retrying the same sealed category and dates with its original
operation ID. Withdrawals are not automatically replayed. The app clears
private records, dates and the pending review when leaving or locking.
No reason text, health or payroll fields, attachments, staff-wide review
or outbound notifications are included.

### Read-only stock register

**Stock register** is a V62 view for active school members with the
independent `inventory.stock.read` permission. The app revalidates the
server capability before item queries and rechecks the exact selected item
before opening or paging its movement ledger. It shows active and retired
items with their recorded integer quantities, and lists each receipt or use
with before and after quantities. The movement date is the school calendar
day recorded by the server, not a conversion to device time. Leaving or
locking clears the records and cancels requests. There are no inventory
writes, exports, payment fields or supplier data in this view.

### Read-only hostel roll call

**Hostel roll call** is a V63 staff view separate from the student and
guardian boarding views. Staff need both `hostel.attendance.read` and
`hostel.inventory.read` in the selected school: the latter permits discovery
of the exact active building and room. Attendance-only users cannot browse
rooms in the app. No raw room entry or direct attendance link is provided.
The app rechecks the exact room and the attendance capability on each
page. Today’s roll call shows statuses for currently allocated beds, with
no prior mark or room revealed when someone was already marked elsewhere.
History needs an explicitly chosen school-local date within the server’s
30-day lookback and shows recorded marks, not who occupied the room.
Leaving or locking clears the selection and cancels private requests.
There are no names, displayed identifiers, edits, location tracking, family
attendance or exports in this view.

### Read-only fixed assets

**Fixed assets** is a V64 view for active members with independent
`inventory.assets.read` permission in the selected school. Consumable
stock permissions and asset manage-only access do not disclose records.
Browse current categories, including those closed to registrations,
then open an exact physical asset. Details distinguish its recorded state
and school registration date from the category label captured at registration.
State history rechecks the precise category and asset and validates the
append-only sequence, including revision gaps and continuity between pages.
Dates are the school’s recorded calendar dates. Leaving or locking clears
records and cancels reads. No mutations, assignments, financial or supplier
data, staff or student identities, or exports are provided.

### Read-only low-stock queue

**Low-stock queue** is a V65 view requiring the dedicated
`inventory.stock.alerts.read` permission and current server capability in
the selected school. Stock-register or threshold-management permissions
alone do not grant access. The view lists configured active items whose
recorded integer quantity is at or below their cutoff, including zero.
It is a changing, paged queue, not a count, historical alert log or
reservation. It does not open stock records or edit thresholds, send
notifications or create procurement actions. Leaving or locking clears the
queue and cancels private reads.

### Read-only school facilities

**School facilities** is a V66 catalogue view for active members with
`facilities.catalog.read` in the selected school. Open an exact facility
to see recorded code, capacity and catalogue state. Schedule access also
requires `facilities.reservations.read`. A schedule-only role cannot
discover rooms in this app, and there is no input for raw facility IDs.

For an authorized exact facility, select up to 31 school calendar days
from the server's −30 through +90 day window. Recorded and cancelled
reservations show their original booking time zone and each endpoint's
explicit offset, including repeated hours. That zone can differ from
the school's current date-filter zone. The app rechecks the current
window and both permissions on every page; a changed day or time zone
requires reviewing the dates again. Records and date drafts clear on
leaving or locking. No reservation ownership, booking, amendments,
cancellations, exports or outbound messages are exposed.

### Private library reservations

**Library reservations** is a V67 view for a verified learner or an
explicitly selected current linked child. The app rechecks both library
modules and the exact account relationship before every page. Learner
and guardian eligibility are independent. The selection screen lists
verified linked children only after opening that lane; the reservation
history itself has no child name, staff or student identifiers, or
operations. A queue position can change, and “Ready” does not promise a
specific copy. Expiry uses the school calendar captured at reservation.
Guardians can only read history. A verified learner can search a
dedicated catalogue and review one exact published edition before
requesting a reservation. If a response cannot be confirmed, explicitly
check own history before reviewing and retrying the same unchanged
operation. Cancelling requires separate review and a fresh own exact
record at the reviewed revision. Cancellation is never replayed
automatically. Leaving or locking clears rows, pending reviews and
in-flight requests. No notifications, fines or lending controls are
included.

### Private room maintenance reports

V68 **My maintenance requests** is available from an exact facility for
members with both catalogue read and maintenance report access. It
shows only their own reports and rechecks the room and grants on each
page and before each write. For a non-retired facility, choose a physical
issue type and enter one short line, without names or contact information.
Review the exact room, type and text before sending. Cancellation requires
a fresh exact own `OPEN` request at its original revision. If a
response cannot be confirmed, check your own history. No request is replayed.
Leaving or locking cancels active reads and clears draft or review text.
No maintenance queue, manager actions, spending, contacts, attachments,
automatic closures or external messages are provided.

### Private calendar event registration

V69 **View event registration** is available from an exact published
event, never a school closure. The app rechecks both modules, active
membership, the original calendar page and exact account relationship
before reading a seat. Learners can review and request a single seat or
cancel their own current registration if the school still permits it.
If a request cannot be confirmed, look up the exact current registration
first. One explicitly reviewed retry can reuse the original operation
only if the current offer and seat state still match. Cancellations never
replay. Guardians explicitly choose one current linked child and have
no write controls or names in the seat view. No attendee lists,
capacity counts, fees, consent documents or notifications are exposed.
Leaving or locking clears selected events and pending reviews.

### Confidential staff survey ballots

V70 **Staff surveys** is for explicitly entitled staff with
`surveys.respond`. The app rechecks the selected school’s respondent
capability before reading an exact invitation or submitting. The
disclosure says **confidential, not anonymous** before answering and
again on review. Participation is optional, with one choice per frozen
question and no typed answers. Nothing is submitted without an explicit
review and confirmation. If a write is unconfirmed, an exact ballot
lookup checks only the current form and own submission status. One
explicit retry can reuse the same sealed request if the form is still
open, unchanged and unsubmitted. Confirmed submission leaves only the
account’s status; choices clear on submission, navigation or lock.
No survey administration, results, identity lists, exports or outbound
actions are exposed in the app.

### Native workspace capture privacy

Private workspace rendering waits for the native privacy bridge to acknowledge
protection; a bridge failure leaves the private UI hidden. Flutter also clears
the rendered workspace and revalidates private access on foreground return.
Foreground reveal and public-route release wait for a newly rasterized Flutter
frame.

- **Android:** the workspace Activity window uses `FLAG_SECURE`, which can
  block private foreground screenshots and non-secure screen casting. On API
  33 and later, the app also explicitly disables its Recents screenshot; older
  versions use `FLAG_SECURE` alone. Public lookup clears the
  workspace-owned protection after rendering. Platform/device limitations
  still apply. See [Android secure activities](https://developer.android.com/security/fraud-prevention/activities)
  and [Activity Recents control](https://developer.android.com/reference/android/app/Activity#setRecentsScreenshotEnabled(boolean)).
- **iOS:** a synchronous opaque view covers the protected scene on deactivate
  and background, before UIKit captures the app-switcher snapshot. This is not
  foreground screenshot or screen-recording prevention. The shield stays up
  until the app is active and Flutter has rasterized safe foreground content.
  See [Apple snapshot guidance](https://developer.apple.com/documentation/UIKit/preparing-your-ui-to-run-in-the-background).

The protection belongs to the Eduverse Activity/scene, not the external
browser used for sign-in. Before any production rollout, verify public
screenshots, private Recents snapshots, foreground transitions, capture
behavior, and browser login/logout on actual supported Android and iOS devices.
Flutter tests simulate the native acknowledgements; they do not verify what
the operating system captures.

### Assigned class timetable

In **My classes**, open an assigned class and choose **Weekly timetable**.
Select a term to see the recurring schedule grouped by weekday. Each period
shows the subject, hours, and a room only when one is available. Hours are
shown exactly as school-local 24-hour times; the app does not convert them to
the device time zone.

The client only reads the assigned class's
`/api/v1/schools/{schoolId}/academic-years/{yearId}/classes/{classId}/timetable-terms`
and `/terms/{termId}/timetable` endpoints. Assignment and term handles are bound
to the selected school, class, and session/privacy epoch. The backend checks
authorization again for both reads. Refreshing a timetable rechecks access.
The app hides revoked results, cancels
outstanding requests on navigation/background, and never displays teacher
identifiers or edits the schedule.

### Private positive student recognition

V71 **Student recognition** shows only positive recognition released for a
verified learner or an explicitly chosen, currently verified linked child.
The default-off module advertises independent access for each role. Flutter
rechecks the relevant capability and exact learner/child relationship before
each bounded page or selected record; the server decides which releases are
eligible. The learner's name and raw identifiers are absent from the record
screens. Dates are shown as the recorded school dates, not converted to the
device timezone. Refresh, back, school changes, and app lock discard old visible
results rather than presenting stale cache. No staff editing, marks, rankings,
certificates, public sharing, or outgoing notifications are included.

### Published canteen menus

V72 **Canteen menus** is private, read-only and default off. Active school
members can choose up to 31 school-local dates (within 30 days before through
90 days after the server's school date) to browse reviewed published menus.
The app verifies current access before and after each page and exact menu,
keeps pagination scoped to the reviewed window, and drops old data on refresh,
navigation, lock or revocation. Serving times are the original school
wall-clock times and stored IANA zone, not converted to device time; the
server does not supply an offset and the app never guesses one. This view
lists planned food names only, not allergy, dietary or health information.
It does not offer ordering, pricing, vendors, uploads, or notifications.

### My confirmed teacher cover

V73 **My teacher cover** is read-only and requires the independent
timetable cover grant, enabled module and verified own active cover
profile. Staff explicitly choose up to 31 school dates in the server’s
30-day past and future window. Each page rechecks membership capability
and the same own profile before and after fetching only currently eligible
confirmed occurrences; the server filters outside assignments and closures.
Rows show the subject, class, school date, and original school wall times
with the stored time zone. They provide no other teacher’s identity,
private notes, class navigation, attendance or exam access. No claims,
coverage consent toggle, HR updates, or external messages are performed.

### Academic rollover preview

V74 **Academic rollover preview** is an opt-in, count-only staff tool.
The endpoint requires the independent rollover preview, academics manage,
and students read grants. Flutter also requires academics read to present
the existing authorized academic year and class selectors. The user
chooses a distinct target year and explicitly reviews the exact source and
target classes before requesting counts. The app rechecks current school
membership, module capability and current exact selections, validates
the private aggregate projection, and drops results on navigation,
refresh, revocation or app lock. No learner lookup, names, roster, learner
diagnostic, promotion, enrollment, export, or background job is offered.

### Online attendance receipt mode

When the school opts in, an eligible assigned teacher can explicitly check
receipt availability for the exact class and date, then enter **Mark attendance
with receipt**, separately from the original **Mark attendance** option. A
reviewed selection is sealed in memory and sent only once after confirmation
and fresh authorization, policy and roster checks. The receipt confirms only
that historical batch count. Current official attendance is separately
reloaded from the reviewed roster page; the receipt never substitutes marks.

After an uncertain response, **Check whether saved** sends the exact sealed
review to the read-only verifier. It does not resend the save. A missing
receipt is not proof of failure. There is no automatic retry, alternative save
path, offline storage, or background sync. Leaving, locking, account/scope
changes and sign-out discard the pending review; an already sent request may
still have reached the school.

### Online operational checklists

V79 **Operational checklists** shows only the current server school day.
The independent read grant and enabled module are required. An opened
routine shows the exact frozen template version, fixed neutral items and
current check states, even if its template head changed. Read plus complete
lets staff explicitly review and confirm starting an active routine or
checking/undoing one exact open item. Each update rechecks the same live
scope, school day, immutable manifest and expected revision. A minimal
receipt is followed by a fresh exact read; no optimistic change is shown
and an uncertain response is never resent. No closing, configuration,
person data, notes, offline storage or messaging is offered. Routine
completion is not safety certification.

### Online own staff time

V80 **My staff time** requires the explicit `staff_time.self` grant and
enabled school module. It reads only the current account’s exact school
date, today or the preceding 30 days. The server supplies the school day
and time, the view clearly labels UTC instants and the original recorded
IANA time zone, and prior dates are read-only. Today’s check-in or
same-zone check-out requires explicit review and fresh exact reproof.
An uncertain action is never automatically replayed. Only an unchanged
authorized current-day entry can unlock one explicit same-operation
confirmation; an already visible entry is shown without attributing it
to an unverified operation. No tracking, location, payroll, supervisor
access, leave data, reminders or background activity is offered.

### Exact private graduation record

V81 staff with `graduation.read` may explicitly open **View graduation
record** from an already selected learner's school **Placement history**.
The existing selection also requires `students.read` and `academics.read`.
The app rechecks current school membership and the dedicated read
capability before and after the exact current record request. Only
private draft or released dated records are shown, with captured school
year/class labels and no learner name, number, raw ID or credential.
Nothing changes enrollment, placement or attendance. No roster, family
entry point, other-record lookup, cancellation, draft/release action,
export, local cache or offline access is added.

### Exact published curriculum objectives

V82 **Published curriculum objectives** is private, read-only and requires
both academics read and the independent curriculum objectives read grant.
Staff select an authorized academic year and its configured class, term
and subject, then explicitly open only that exact published snapshot. The
app rechecks the exact same-school capability and metadata, shows ordered
plain statements, and drops old content on refresh, navigation and app
lock. No draft, published history, learner/guardian access, roster, writing,
cache or offline access is provided. A configured selection does not
establish class allocation, subject delivery, attendance or learner progress.
The format checks do not certify that school-authored text has no personal details.

### Exact own dated lesson plan

V83 **Check own lesson plan** is read-only from a selected base period in
the existing assigned class timetable and requires `lesson_plans.assigned`.
The whole class timetable does not identify the original teacher. Both the
exact occurrence context and saved-plan request explicitly require the
server's original-assignment-only check for the signed-in account, even
when that account also holds wider school lesson permissions. Cover never
grants access. The teacher explicitly chooses one real school date in the
term on the period's weekday. No date, instant, or ownership is inferred
from a label or the device clock. School wall times, recorded planning
zone and private plain-text content are shown only for the exact verified
occurrence. A plan does not confirm teaching or change attendance. No
write, offline storage, family disclosure, learner roster or lookup by
typed identifier is added.

The staff **Class agenda** requires the academic class picker and at least one of the existing calendar or exam staff grants. It uses an exact selected school/class/year, an explicit 1–31 day school-date range, and distinct calendar/exam panels (unavailable does not mean empty). Use the calendar icons or enter ISO dates manually; selecting a date does not fetch data until you choose a view. It shows only published agenda titles, original dates or school wall times, and the school time zone. No roster, room, identities, assigned-class/family fallback, reminders, offline cache, or editing is included.

In the existing staff **Placement history**, an exact row can open **Recorded placement details** when the current school grants `placement_provenance.read`, `academics.manage`, and `students.read`. The chooser still uses its existing `academics.read` prerequisite. The server also requires the default-off module. Details preserve the offset supplied for each immutable timestamp and separately label the current school date and zone. An outgoing record is shown only when the API returns one for the exact selected source placement. No current status, effective date, destination, action, export, or extra student discovery is inferred or provided.

The existing broad academic staff class picker and class-tools heading can display validated **staff terminology** for a school with an English-primary locale and the default-off module enabled. The app uses the existing built-in labels while loading or when no current permission, feature, or valid profile is available. School, year and class identifiers and record labels remain unchanged. This is read-only presentation, not translation; it does not change public or family screens, assigned classes, roster/attendance/agenda labels, or add an administration screen.

**My operational follow-ups** is an online read-only Flutter view for the default-off staff follow-ups module and current `staff_followups.own` grant. An exact own record can be opened from the filtered, bounded own list. Priorities and states are closed codes; the due date uses the stored school-local date, with the separately stored zone shown as recorded, not a due instant. No creation, closing, assignee, people, message, storage, or independent confirmation of completed work is exposed.

**View subject groups** is a private read-only action within an already selected staff academic year. Current `academics.read` and `subject_groups.read` plus the server's default-off `subject_groups` module are required. It shows active and retired group metadata and the exact group's subject codes and labels in stored order. It neither fetches a new subject catalogue nor implies elective choices, enrollment, teacher assignment or delivery. No writes or persistence.

**Check my application status** on an exact form address opens a separate protected, read-only screen. It uses the existing debug native sign-in and the server's exact verified-account status endpoint, not a school membership lookup. The original owner, with a currently verified account, can explicitly check after sign-in, resume or refresh, including for closed forms at an active school. Status and the recorded submission timestamp appear only while unlocked; no application reference, names, answers, files, or status data persistence are included. Mobile production sign-in remains release-gated.

For an application currently under review, **Review application cancellation** is a distinct private action. The app checks exact eligibility and requires explicit confirmation. It rechecks the original application and reviewed revision before one request, never retries automatically and only reports acceptance after a valid response. Check current status separately afterward; refusal, changed state or uncertainty never implies withdrawal. The school retains the original submission and its records. This does not withdraw a learner or change enrollment.

**Check report availability** is an explicit private check inside the existing released report list for the verified learner or already selected linked child. The exact read shows only whether recent availability was found, without report identifiers, names, counts or badges. It never opens a report automatically and is not an inbox, unread tracker, or delivery notice. Empty does not mean no reports are released. Returning to the list, changing child or school, signing out, or locking discards the check; existing exact report access and mobile sign-in gates are unchanged.

**Assigned transport routes** is a separate online staff read-only tool for accounts with `transport.routes.assigned` and no broader route read or management grant. Fresh school membership and strict `assignedOnly=true` capability checks gate each page and exact selected published route. The three transport GETs never fall back to broader roles or the family route. Only configured route and ordered stop labels, scheduled pickup/drop-off times and the school time zone appear. No learner information, live location, edits, or persistence.

**Campus catalogue** is a private online read-only directory for the active school. It requires current `campuses.directory.read` and the optional campuses module; manage-only access grants no catalogue read. Open a record from the bounded list to check its exact label, code and catalogue state. This does not select, switch, assign or grant access to any campus, and there are no workspace setting, map or mutation controls.
