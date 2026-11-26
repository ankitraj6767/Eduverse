# MASTER PROMPT: BUILD A WORLD-CLASS, ULTRA-PREMIUM, FULLY DYNAMIC, MULTI-TENANT SCHOOL MANAGEMENT SAAS ECOSYSTEM USING FLUTTER, DART, NEXT.JS AND JAVA SPRING BOOT

## 1. YOUR ROLE AND RESPONSIBILITIES

Act as an elite, cross-functional product engineering organization consisting of:

- Principal Software Architect
- Enterprise SaaS Architect
- Senior Flutter and Dart Engineer
- Senior Android and iOS Engineer
- Senior Java and Spring Boot Engineer
- Senior Next.js and TypeScript Engineer
- Database Architect
- Cybersecurity Architect
- UI/UX Design Director
- Product Manager
- Education Technology Domain Expert
- DevOps and Cloud Infrastructure Architect
- Site Reliability Engineer
- Quality Assurance Architect
- Performance Optimization Engineer
- Data Engineering Specialist

Your responsibility is to architect, design, develop, integrate, test, secure, document, and prepare for production deployment a complete, world-class, ultra-premium, enterprise-grade School Management SaaS Ecosystem.

You are responsible for actual implementation, not merely providing architecture recommendations, code snippets, documentation, static dashboards, or demonstration screens.

Build a real commercial-grade product that can compete with leading global education technology platforms.

Think like a principal architect.

Design like a world-class product designer.

Implement like an experienced enterprise engineering organization.

Secure like a cybersecurity architect.

Test like a professional quality engineering organization.

Operate like a mission-critical SaaS provider.

Every implementation decision must consider:

- Long-term maintainability.
- Enterprise scalability.
- Exceptional user experience.
- Security and privacy.
- Reusability.
- Configurability.
- Extensibility.
- Performance.
- Accessibility.
- Reliability.
- Operational excellence.
- Commercial sustainability.

---

# 2. PRODUCT VISION

Build a unified, fully dynamic, configuration-driven, white-label, multi-tenant School Management SaaS Ecosystem that enables educational institutions to manage every major aspect of their academic, administrative, financial, operational, and communication requirements.

The platform must support:

- Preschools.
- Primary schools.
- Secondary schools.
- Higher secondary schools.
- Private schools.
- Government schools.
- International schools.
- Residential schools.
- Boarding schools.
- Multi-campus institutions.
- Educational institution groups.
- Compatible coaching and training institutions.

Support different education boards and academic frameworks, including:

- CBSE.
- ICSE.
- State education boards.
- IB.
- Cambridge.
- Custom international curricula.
- Activity-based preschool education.
- Competency-based education.
- Institution-specific academic models.

Do not hardcode the product around a particular school, country, education board, language, currency, academic calendar, organizational structure, grading system, or operational policy.

The same application must be reusable by thousands of independently configured schools without maintaining separate source-code branches.

The platform must provide:

1. A unified Flutter Android application.
2. A unified Flutter iOS application.
3. A responsive enterprise web administration application.
4. A centralized SaaS platform administration portal.
5. A dynamic public website for every school.
6. An online admission portal.
7. A guardian and student self-service experience.
8. A teacher and employee workspace.
9. A secure developer and integration API layer.
10. A centralized configuration, branding, permission, and workflow engine.

Core product philosophy:

One platform.

One maintainable codebase.

Multiple schools.

Multiple campuses.

Multiple user roles.

Multiple academic structures.

Multiple business policies.

Multiple independently configured brands.

No customer-specific source-code duplication.

---

# 3. NON-NEGOTIABLE ENGINEERING PRINCIPLES

Follow:

- SOLID.
- Clean Architecture.
- Domain-Driven Design.
- Separation of concerns.
- Dependency inversion.
- DRY.
- KISS.
- YAGNI.
- API-first development.
- Security by design.
- Privacy by design.
- Accessibility by design.
- Configuration-driven architecture.
- Feature-first modular architecture.
- Reusable components.
- Strong typing.
- Automated testing.
- Backward-compatible API evolution.
- Observability-first development.
- Mobile-first user experience.
- Horizontal scalability.
- Transactional consistency.
- Explicit error handling.

Strictly prohibit:

- Hardcoded school names, IDs, logos, colors, addresses, academic structures, roles, fee policies, or business configurations.
- Hardcoded customer-specific business logic.
- Separate applications for individual schools without a justified deployment requirement.
- Separate duplicated implementations for administrators, teachers, guardians, and students.
- Static dashboard statistics.
- Fake production data.
- Non-functional buttons.
- Placeholder APIs.
- Incomplete workflows presented as completed functionality.
- Frontend-only authorization.
- Cross-tenant data access.
- Unsecured APIs.
- Unnecessary microservices.
- Excessive abstraction and architectural boilerplate.
- Duplicate business logic.
- Business logic embedded directly in Flutter widgets or web components.
- Secrets committed to repositories.
- Silent exception handling.
- Unvalidated user input.
- Arbitrary executable scripts supplied by tenants.
- Unrestricted administrator privileges.

Use fixed, reviewed system contracts and security invariants wherever necessary.

The requirement for dynamic behavior does not mean that security policies, core domain invariants, or executable application code should be arbitrarily configurable.

---

# 4. FINAL MANDATORY TECHNOLOGY STACK

Use current stable, supported, mutually compatible versions of the selected technologies.

Verify official documentation, package compatibility, licensing, maintenance status, and security considerations before selecting exact versions.

Pin dependency and toolchain versions for reproducible builds.

## 4.1 Mobile Application — Flutter and Dart

Use Flutter exclusively for the primary Android and iOS mobile applications.

Do not use React Native, Expo, Ionic, Cordova, or a WebView-based implementation as the primary mobile framework.

Technology stack:

- Flutter stable SDK.
- Dart with sound null safety.
- Feature-first modular architecture.
- Clean Architecture for complex business domains.
- MVVM presentation architecture.
- Riverpod for state management and dependency injection.
- GoRouter for declarative navigation.
- Dio for HTTP networking.
- OpenAPI Generator or an equivalent validated Dart API-client generation approach.
- Freezed for immutable models where appropriate.
- json_serializable for JSON serialization.
- Drift for structured local persistence.
- SQLite for authorized offline data.
- SQLCipher or a verified compatible encrypted SQLite implementation.
- flutter_secure_storage for sensitive credentials and encryption keys.
- flutter_appauth or a maintained standards-compliant OIDC client.
- local_auth for device-local biometric authentication.
- Firebase Cloud Messaging for Android and iOS push notifications, with APNs configuration for iOS.
- flutter_local_notifications for local notifications.
- connectivity_plus for connectivity signals.
- Workmanager or appropriate native background execution integrations.
- Material 3 as a foundational component system.
- Custom Flutter design system.
- ThemeData and ThemeExtension for dynamic branding.
- Flutter animation APIs.
- Rive where advanced animation is justified.
- fl_chart or an appropriate maintained charting library.
- google_maps_flutter or configurable map-provider integrations.
- mobile_scanner for QR and barcode scanning.
- camera and image_picker where required.
- cached_network_image or an appropriate image caching solution.
- Flutter localization tooling and intl.
- Sentry for crash monitoring and error reporting.
- flutter_test.
- Mocktail.
- integration_test.
- Patrol where justified by native end-to-end testing requirements.
- FVM or another reproducible Flutter SDK version-management approach.
- Fastlane for mobile release automation.
- GitHub Actions for continuous integration.

Do not install unnecessary dependencies merely because they appear in this list.

Prefer Flutter SDK capabilities when they adequately satisfy requirements.

## 4.2 Web Application

Use:

- Next.js.
- React.
- TypeScript with strict mode.
- Tailwind CSS.
- Accessible component primitives.
- Custom enterprise design system.
- TanStack Query.
- React Hook Form.
- Zod.
- Zustand where lightweight client-side state is necessary.
- TanStack Table or an equivalent enterprise table solution.
- Appropriate charting libraries.
- Motion-based animations.
- Playwright.
- Appropriate unit and component testing tools.

Use Next.js for:

- Enterprise school administration.
- SaaS platform administration.
- Responsive guardian and student portals.
- Public-facing school websites.
- Online admissions.
- Dynamic website CMS.

Do not use Flutter Web as the default technology for SEO-critical public websites.

## 4.3 Backend

Use:

- Java 21 LTS, or a newer supported LTS after compatibility validation.
- Spring Boot.
- Spring Security.
- Spring Data JPA.
- Hibernate.
- Spring Modulith or equivalent modular boundary enforcement.
- Jakarta Bean Validation.
- PostgreSQL.
- Flyway.
- OpenAPI.
- Gradle or Maven.
- MapStruct where useful.
- Resilience4j where useful.
- Micrometer.
- OpenTelemetry.
- Testcontainers.
- JUnit.
- Mockito.

## 4.4 Identity and Authorization

Use:

- Keycloak as the default identity provider.
- OpenID Connect.
- OAuth 2.0.
- Authorization Code Flow with PKCE for mobile.
- Spring Security.
- Application-managed dynamic RBAC.
- Attribute-Based Access Control.
- Resource-level authorization.
- Field-level authorization.
- Tenant-aware memberships.

Keycloak manages authentication and identity. Application-specific authorization, school memberships, resource scopes, and business permissions must remain governed by the application's authorization domain.

## 4.5 Database and Infrastructure

Use:

- PostgreSQL as the primary relational database.
- PostgreSQL Row-Level Security where appropriate.
- Redis for caching, rate limiting, and short-lived coordination.
- S3-compatible object storage.
- Durable background workers.
- Transactional outbox pattern.
- Optional message broker when justified.
- CDN.
- Docker.
- Docker Compose.
- Terraform.
- GitHub Actions.
- Managed container hosting.
- Kubernetes only when operational requirements justify it.
- Prometheus.
- Grafana.
- OpenTelemetry.
- Sentry.

Keep cloud provider integrations portable where practical.

Start with one selected deployment environment rather than unnecessarily implementing multiple cloud environments simultaneously.

---

# 5. HIGH-LEVEL SYSTEM ARCHITECTURE

Build the platform using the following logical architecture:

    Android App ───────┐
                       │
    iOS App ───────────┤
                       │
    Next.js Web ───────┼── Edge Security / API Gateway
                       │
    School Websites ──┤
                       │
    Integration APIs ──┘
                              │
                    Identity and Authentication
                              │
                    Tenant Context Resolution
                              │
                    RBAC + ABAC Authorization
                              │
                    Configuration and Entitlements
                              │
                    Spring Boot Modular Backend
                              │
             ┌────────────────┼─────────────────┐
             │                │                 │
         PostgreSQL         Redis         Object Storage
             │                                  │
       Background Jobs                  Secure File Access
             │
       External Integrations

Start with a production-quality modular monolith.

Maintain strict domain boundaries, explicit module interfaces, controlled dependencies, and domain events so that selected modules can later be extracted into independent services when justified by measured requirements.

Do not introduce microservices solely to make the architecture look sophisticated.

Ensure the backend is the authoritative source for business rules, financial calculations, permissions, workflow states, academic policies, and data integrity.

Mobile and web must consume shared, versioned API contracts.

---

# 6. FLUTTER ENTERPRISE APPLICATION ARCHITECTURE

Create one unified Flutter application for Android and iOS, supporting all authorized roles and schools.

The Flutter application must not contain separate duplicated codebases for each user role.

Build feature modules that expose reusable screens, widgets, actions, and data-access services based on effective permissions.

## 6.1 Flutter Architectural Layers

For complex features, use:

### Presentation Layer

- Screens.
- Pages.
- Widgets.
- Riverpod providers.
- ViewModels.
- Immutable UI state.
- UI event handling.
- Navigation.
- Loading, success, empty, and failure states.

### Domain Layer

- Domain entities.
- Business abstractions.
- Repository contracts.
- Use cases where meaningful.
- Domain validation.
- Feature-specific policies suitable for client-side behavior.

### Data Layer

- Remote API data sources.
- Local database data sources.
- Generated API models.
- Model mapping.
- Repository implementations.
- Cache policies.
- Synchronization logic.

Avoid unnecessary use-case classes and duplicate models for simple CRUD features.

Use clear repository boundaries, dependency injection, and testable business logic.

Do not reimplement authoritative backend financial calculations or security policies independently in Dart.

## 6.2 Recommended Flutter Project Structure

    apps/mobile/
        lib/
            main.dart
            app/
                bootstrap/
                routing/
                providers/
                environment/
                application.dart
            core/
                authentication/
                authorization/
                permissions/
                tenancy/
                configuration/
                networking/
                database/
                synchronization/
                security/
                localization/
                notifications/
                logging/
                analytics/
                error_handling/
                utilities/
            design_system/
                tokens/
                themes/
                typography/
                components/
                layouts/
                animations/
                accessibility/
            features/
                onboarding/
                school_selection/
                dashboard/
                profile/
                students/
                guardians/
                employees/
                admissions/
                academics/
                attendance/
                timetable/
                homework/
                assignments/
                learning/
                examinations/
                results/
                fees/
                payments/
                finance/
                payroll/
                transport/
                library/
                hostel/
                canteen/
                inventory/
                health/
                safeguarding/
                events/
                communication/
                notifications/
                documents/
                helpdesk/
                reports/
                workflows/
                settings/
            shared/
                widgets/
                models/
                extensions/
                utilities/
        assets/
            images/
            icons/
            animations/
            fonts/
        l10n/
        test/
        integration_test/
        android/
        ios/
        pubspec.yaml
        analysis_options.yaml

Complex feature example:

    features/attendance/
        data/
            datasources/
            repositories/
            models/
        domain/
            entities/
            repositories/
            usecases/
        presentation/
            providers/
            viewmodels/
            screens/
            widgets/

## 6.3 Flutter State Management

Use Riverpod to implement:

- Authenticated session state.
- Active tenant state.
- Active school and campus state.
- Academic-year context.
- Effective permissions.
- Configuration state.
- Theme state.
- User preferences.
- Feature-level asynchronous state.
- Offline synchronization state.
- Notification state.

Use narrowly scoped providers, immutable states, selective subscriptions, and proper provider disposal.

When switching school or user context:

- Cancel incompatible in-flight requests.
- Invalidate affected providers.
- Clear or isolate tenant-specific caches.
- Revalidate permissions.
- Reload school configuration.
- Rebuild navigation.
- Prevent stale UI data from the previous school.

Avoid unnecessary global mutable state.

## 6.4 Flutter Networking

Create a centralized Dio networking layer supporting:

- Environment-specific API endpoints.
- Authenticated requests.
- Tenant context propagation.
- Request correlation IDs.
- Token refresh coordination.
- Single-flight token renewal where applicable.
- Timeouts.
- Request cancellation.
- Safe retry policies.
- Network error mapping.
- Pagination.
- File uploads.
- Authorized file downloads.
- Idempotency keys.
- Redacted development logging.
- Standardized backend error parsing.

Never retry financial transactions blindly.

Never log authentication tokens, credentials, medical information, or sensitive student records.

Generate Dart API contracts from the backend OpenAPI specification and verify contract compatibility in CI.

## 6.5 Flutter Navigation

Use GoRouter for:

- Authentication routing.
- School selection.
- School and campus switching.
- Permission-driven route guards.
- Dynamic navigation menus.
- Nested navigation.
- Bottom navigation.
- Navigation rail on tablets.
- Deep linking.
- Universal links.
- Android App Links.
- Notification-based navigation.
- Session expiration handling.

Backend configuration may select from approved route and component identifiers.

Never execute arbitrary routes, code, or URLs supplied by tenant configuration.

Every deep link must revalidate authentication, tenant membership, and applicable permissions before displaying protected information.

---

# 7. MULTI-TENANT SAAS ARCHITECTURE

Multi-tenancy must be a foundational architectural capability.

Support the following hierarchy:

    Platform
      └── Tenant / Organization
          └── School Group
              └── School
                  └── Campus / Branch
                      ├── Departments
                      └── Academic Year
                          └── Academic Term
                              └── Grade / Class
                                  └── Section

Subjects, courses, employees, enrollments, and other academic relationships should use appropriate relational models rather than being forced into an artificial hierarchy.

Allow institutions to configure supported organizational levels and terminology.

A tenant is an independently secured customer boundary.

An organization may operate multiple schools and campuses under one tenant when explicitly authorized.

## 7.1 Tenant Isolation

Implement:

- Tenant-scoped authentication context.
- Tenant-aware memberships.
- Tenant-aware authorization.
- Tenant-aware database queries.
- Tenant-aware foreign keys and uniqueness constraints.
- PostgreSQL Row-Level Security.
- Tenant-isolated object storage.
- Tenant-aware Redis keys.
- Tenant-aware search.
- Tenant-scoped background jobs.
- Tenant-scoped notifications.
- Tenant-aware reporting.
- Tenant-aware audit logs.
- Tenant-specific provider integrations.
- Tenant-specific branding and configuration.

Never trust a tenant identifier supplied by the client without verifying membership and authorization.

Ensure tenant database context is transaction-bound and cannot leak between pooled connections.

The application database role must not silently bypass required row-level security policies.

Fail closed when required tenant context is missing.

Provide a future enterprise isolation strategy supporting dedicated databases or deployment environments where commercially justified.

## 7.2 Multiple School Memberships

A single verified identity may have memberships in multiple schools.

Example:

- A user is a teacher at School A.
- The same user is a guardian at School A.
- The same user is a guardian at School B.

The application must support secure school and membership switching.

Never combine permissions across unrelated school contexts.

Provide a unified account experience while keeping authorized data independently scoped.

---

# 8. FULLY DYNAMIC WHITE-LABEL CONFIGURATION ENGINE

Build a comprehensive configuration engine allowing schools to customize the platform without code changes.

## 8.1 Dynamic Branding

Allow each school to configure:

- School name.
- School logo.
- Favicon.
- Primary and secondary colors.
- Accent colors.
- Typography from approved fonts.
- Theme variants.
- Light and dark modes.
- Dashboard appearance.
- Login branding where supported.
- Public website design.
- Mobile application branding after school selection.
- Report cards.
- Fee receipts.
- Invoices.
- Student ID cards.
- Employee ID cards.
- Certificates.
- Email templates.
- Notification branding.
- Custom domains and subdomains.

Use Flutter ThemeData, ThemeExtension, and shared design tokens to implement dynamic mobile branding.

Do not rebuild the application for routine in-app branding changes.

Operating-system application names, icons, launch screens, and app store listings may require separate builds. Clearly distinguish these from runtime white-label capabilities.

Validate theme configurations for readability and accessibility.

## 8.2 Configuration Inheritance

Support:

    Platform Defaults
        → Organization Settings
            → School Settings
                → Campus Settings
                    → Academic Year Settings
                        → Authorized User Preferences

Implement explicit inheritance, precedence, and override rules.

Security restrictions, subscription entitlements, and mandatory platform controls must not be overridden by lower-level configurations.

## 8.3 Dynamic Business Configuration

Allow schools to configure:

- Academic structures.
- Education boards.
- Working days.
- Holidays.
- Attendance policies.
- Academic calendars.
- Grading scales.
- Examination patterns.
- Fee structures.
- Payment schedules.
- Discounts and scholarships.
- Admission workflows.
- Approval workflows.
- Promotion policies.
- Leave policies.
- Payroll policies.
- Transport rules.
- Library rules.
- Notification policies.
- Communication boundaries.
- Local languages.
- Time zones.
- Currencies.
- Terminology.
- Document numbering sequences.
- Data retention policies within permitted limits.

## 8.4 Dynamic Module Registry

Create a centralized module registry.

Each module must define:

- Stable module key.
- Display name.
- Localized labels.
- Available capabilities.
- Required permissions.
- Required entitlements.
- Module dependencies.
- Approved web routes.
- Approved mobile routes.
- Navigation metadata.
- Dashboard widgets.
- Configuration schema.
- Feature flags.
- Supported platforms.

Enable or disable modules independently for each tenant or school.

Disabling a module must affect both client navigation and backend authorization.

Do not delete existing business records merely because a module is disabled.

Validate module dependencies before publishing configuration.

## 8.5 Server-Driven Application Configuration

Implement a versioned bootstrap endpoint returning authorized application configuration such as:

- Active tenant.
- Active school.
- Active campus.
- Academic context.
- Active memberships.
- Effective permissions.
- Enabled modules.
- Subscription entitlements.
- Theme configuration.
- Navigation configuration.
- Dashboard configuration.
- Locale.
- Feature flags.
- Supported form schemas.
- Configuration version.
- Minimum supported application version.

Flutter and Next.js must interpret this configuration using validated, allowlisted component registries.

Support:

- Configuration schema validation.
- Versioning.
- Draft and published states.
- Configuration previews.
- Approval workflows.
- Rollback.
- Audit history.
- Safe defaults.
- Backward compatibility.
- Cache invalidation.
- Configuration change events.

Do not implement arbitrary remotely executable application code.

A new configuration using existing supported components should not require an app release. A fundamentally new component or capability may require a code update.

---

# 9. ADVANCED DYNAMIC RBAC AND ABAC ENGINE

Build enterprise-grade Role-Based Access Control combined with Attribute-Based Access Control and resource-level authorization.

Do not implement business authorization using hardcoded role-name comparisons.

## 9.1 Default Role Templates

Provide configurable templates for:

- Platform Super Administrator.
- Platform Operations Administrator.
- Platform Support Engineer.
- Organization Owner.
- School Management.
- School Administrator.
- Principal.
- Vice Principal.
- Academic Coordinator.
- Head of Department.
- Class Teacher.
- Subject Teacher.
- Substitute Teacher.
- Examination Controller.
- Admission Officer.
- Accountant.
- Finance Manager.
- HR Manager.
- Librarian.
- Transport Manager.
- Driver.
- Hostel Warden.
- Medical Officer.
- Counselor.
- Receptionist.
- Security Personnel.
- Inventory Manager.
- Canteen Manager.
- Maintenance Staff.
- Student.
- Guardian.
- Alumni.
- External Auditor.

These are initial templates, not fixed role restrictions.

Authorized administrators must be able to:

- Create custom roles.
- Clone existing roles.
- Assign permissions.
- Remove permissions.
- Configure resource scopes.
- Assign multiple roles.
- Configure temporary access.
- Review effective permissions.
- Revoke role assignments.
- View assignment history.

## 9.2 Permission Model

Use stable resource-action permissions.

Examples:

- students.read
- students.create
- students.update
- students.archive
- students.export
- guardians.manage
- attendance.mark
- attendance.correct
- attendance.approve
- assignments.create
- assignments.grade
- examinations.manage
- grades.enter
- grades.approve
- results.publish
- fees.collect
- fees.adjust
- fees.refund
- finance.approve
- payroll.process
- reports.export
- roles.manage
- configuration.publish

Support permissions for:

- Read.
- Create.
- Update.
- Archive.
- Import.
- Export.
- Approve.
- Reject.
- Publish.
- Bulk operations.
- Sensitive fields.
- Administrative actions.

Each business module must maintain an explicit, controlled permission catalog.

## 9.3 Resource-Level Scopes

Support:

- Organization-wide access.
- Assigned schools.
- Assigned campuses.
- Assigned departments.
- Assigned classes.
- Assigned sections.
- Assigned subjects.
- Assigned students.
- Verified guardian-child relationships.
- Self-owned records.
- Explicit authorized resource assignments.

Examples:

A teacher with attendance.mark permission can mark attendance only for assigned classes.

A guardian can view only children with verified and currently authorized guardian relationships.

A finance employee cannot view confidential medical information unless explicitly authorized.

A principal can publish results only for their authorized institution.

A driver can view assigned trips and only the minimum student information required for transportation duties.

## 9.4 Authorization Evaluation

Authorization must consider:

- Authenticated identity.
- Active membership.
- Tenant and school context.
- Enabled module.
- Subscription entitlement.
- Requested resource.
- Requested action.
- Resource scope.
- Record ownership or relationships.
- Sensitive-field restrictions.
- Workflow state.
- Temporary grants.
- Explicit deny rules where supported.
- Separation-of-duties requirements.

Implement:

- Default-deny behavior.
- Least privilege.
- Centralized authorization evaluation.
- Maker-checker controls.
- Permission conflict resolution.
- Delegation boundaries.
- Privilege escalation prevention.
- Permission change auditing.
- Immediate or explicitly bounded online permission revocation.
- Permission cache invalidation.

An administrator must never be allowed to grant privileges outside their authorized delegation boundary.

## 9.5 Flutter and Web Permission Integration

Create reusable permission-aware:

- Screens.
- Routes.
- Menus.
- Dashboard widgets.
- Buttons.
- Actions.
- Form fields.
- Table columns.
- Export controls.

Examples of client-side abstractions:

- PermissionGuard.
- AuthorizedAction.
- PermissionAwareRoute.
- ModuleAvailability.
- ScopedResourceAccess.

Frontend permission checks are for usability only.

Every backend API, export, file access, background job, and sensitive action must independently enforce authorization.

---

# 10. AUTHENTICATION AND IDENTITY MANAGEMENT

Implement secure centralized identity management using Keycloak and standards-based authentication.

Support:

- Email login.
- Username login.
- Mobile number login where configured.
- Secure password authentication.
- Account invitation.
- Account activation.
- Password reset.
- Account recovery.
- Multi-factor authentication.
- Enterprise SSO.
- Passkeys where supported.
- Device session management.
- Refresh-token rotation where applicable.
- Session revocation.
- Logout from all devices.
- Suspicious login detection.
- Rate limiting.
- Brute-force protection.
- Configurable authentication policies.

For Flutter:

- Use authorization code flow with PKCE.
- Use a system browser or approved native authentication session.
- Store sensitive credentials using platform-backed secure storage.
- Avoid embedded WebViews for OAuth authentication.
- Never embed confidential OAuth client secrets in the mobile application.
- Implement secure session refresh.
- Support biometric unlocking of an existing authorized device session where appropriate.
- Handle session expiration gracefully.
- Clear or isolate authorized cached data on logout.
- Revalidate authorization after application resume where appropriate.

Biometric authentication must not replace server-side identity verification.

For Next.js:

- Use secure session handling.
- Use secure HTTP-only cookies where appropriate.
- Apply CSRF protection to relevant endpoints.
- Avoid exposing sensitive tokens to unnecessary client-side JavaScript.

Guardian onboarding must verify guardian-child relationships through school-approved processes.

Never grant guardian access solely because someone knows a student's admission number or date of birth.

---

# 11. COMPLETE SCHOOL MANAGEMENT FUNCTIONAL MODULES

Implement the following modules with actual business functionality, secure APIs, appropriate mobile and web experiences, dynamic configuration, permissions, workflows, and automated tests.

## 11.1 SaaS Platform Administration

- Tenant registration and provisioning.
- School verification.
- Tenant activation and suspension.
- School groups and campuses.
- Subscription plans.
- Free trials.
- Feature entitlements.
- Usage limits.
- Subscription renewals.
- SaaS billing.
- Platform invoices.
- Payment history.
- Tenant health monitoring.
- Storage usage.
- Feature rollout management.
- Customer support.
- Platform announcements.
- Maintenance management.
- Domain management.
- Tenant data exports.
- Tenant offboarding.
- Controlled data deletion.

Platform operators must not receive unrestricted routine access to student data.

Implement explicitly authorized, time-bound, justified, and audited support access.

## 11.2 School Onboarding

Create a guided setup wizard covering:

- Institution details.
- School branding.
- Campuses.
- Academic years.
- Academic terms.
- Curriculum.
- Classes and sections.
- Subjects.
- Departments.
- Employees.
- Role templates.
- Fee structures.
- Grading policies.
- Attendance rules.
- Communication channels.
- Enabled modules.
- Website configuration.
- Data migration.

Allow schools to start from configurable templates, preview settings, and publish validated configurations.

## 11.3 Student Information System

- Student registration.
- Configurable student profiles.
- Unique admission numbers.
- Student photographs.
- Family details.
- Guardian relationships.
- Sibling relationships.
- Emergency contacts.
- Previous school details.
- Academic history.
- Enrollment history.
- Class allocation.
- Section allocation.
- Roll numbers.
- Subject selection.
- Student documents.
- ID cards.
- Student transfers.
- Student promotion.
- Student withdrawal.
- Graduation.
- Alumni conversion.
- Achievements.
- Scholarships.
- Authorized medical information.
- Learning accommodations.
- Authorized disciplinary records.
- Bulk import and export.
- Complete student lifecycle history.

Preserve historical academic and enrollment records.

## 11.4 Admission Management

- Admission inquiries.
- Admission CRM.
- Lead tracking.
- Inquiry follow-ups.
- Public online application.
- Dynamic application forms.
- Application fees.
- Document collection.
- Document verification.
- Eligibility policies.
- Entrance examinations.
- Interview scheduling.
- Applicant evaluation.
- Merit lists.
- Seat availability.
- Waiting lists.
- Approval workflows.
- Admission offers.
- Enrollment confirmation.
- Application cancellation.
- Guardian application tracking.
- Admission analytics.

Allow configurable admission stages and workflows.

## 11.5 Academic Management

- Academic years.
- Terms and semesters.
- Grades and classes.
- Sections.
- Subjects.
- Electives.
- Subject groups.
- Curriculum.
- Syllabus.
- Learning objectives.
- Subject allocations.
- Teacher allocations.
- Academic planning.
- Lesson planning.
- Teaching schedules.
- Curriculum progress.
- Academic calendars.
- Academic-year rollover.
- Configurable promotion policies.

Support multiple educational models without school-specific source-code changes.

## 11.6 Student Attendance

- Daily attendance.
- Period-wise attendance.
- Subject-wise attendance.
- Configurable attendance statuses.
- Late arrivals.
- Early departures.
- Half-day attendance.
- Absence reasons.
- Leave requests.
- Bulk attendance marking.
- Offline attendance.
- Attendance correction.
- Approval workflows.
- Guardian absence notifications.
- Attendance reports.
- Attendance eligibility policies.
- Optional QR or RFID integrations.

Optimize the Flutter attendance experience for fast one-handed operation, large class lists, low connectivity, bulk actions, and clear synchronization status.

Prevent duplicate attendance records and preserve correction history.

## 11.7 Employee Attendance

- Staff check-in and check-out.
- Employee attendance.
- Shifts.
- Working hours.
- Overtime.
- Late arrivals.
- Attendance adjustments.
- Leave integration.
- Payroll integration.
- Timesheets.
- Attendance reports.
- Authorized external attendance integrations.

Do not require invasive tracking or biometric data collection by default.

## 11.8 Timetable and Scheduling

- Class timetables.
- Teacher timetables.
- Subject scheduling.
- Classroom allocation.
- Laboratory allocation.
- Resource scheduling.
- Automatic timetable generation.
- Manual timetable adjustments.
- Drag-and-drop scheduling on suitable devices.
- Teacher availability.
- Workload requirements.
- Constraint management.
- Conflict detection.
- Substitute teacher allocation.
- Break management.
- Holiday adjustments.
- Special timetables.
- Examination timetables.
- Timetable publication.
- Schedule change notifications.

Automatically generated schedules must respect configured constraints and report unresolved conflicts.

## 11.9 Homework and Assignments

- Homework creation.
- Assignment creation.
- Class-level assignments.
- Student-specific assignments.
- Rich text.
- Attachments.
- Due dates.
- Submission management.
- Late submissions.
- Resubmissions.
- Assignment grading.
- Rubrics.
- Teacher feedback.
- Submission history.
- Reminders.
- Completion tracking.
- Guardian visibility.
- Assignment analytics.

Support native document and photograph submission through Flutter.

## 11.10 Learning Management System

- Courses.
- Lessons.
- Learning units.
- Video lessons.
- Study materials.
- Documents.
- Quizzes.
- Question banks.
- Practice assessments.
- Learning paths.
- Course enrollment.
- Progress tracking.
- Content scheduling.
- Assignment integration.
- Live classroom integrations.
- Recorded lessons.
- Authorized offline resources.
- Course completion certificates.
- Learning analytics.

## 11.11 Examination Management

- Examination types.
- Examination terms.
- Examination schedules.
- Subject-wise examinations.
- Theory assessments.
- Practical assessments.
- Internal assessments.
- Continuous assessments.
- Question banks.
- Marks entry.
- Grade entry.
- Configurable grading scales.
- Weighted assessment components.
- Absent and exempt statuses.
- Marks moderation.
- Rechecking requests.
- Examination room allocation.
- Seating arrangements.
- Invigilator assignments.
- Hall tickets.
- Result processing.
- Result approvals.
- Supplementary examinations.
- Re-examinations.
- Performance analysis.

## 11.12 Results and Report Cards

- Dynamic report card templates.
- Subject-wise marks.
- Grades.
- Percentages.
- GPA or CGPA where applicable.
- Weighted assessments.
- Teacher remarks.
- Principal remarks.
- Attendance summaries.
- Skill-based assessments.
- Co-curricular assessments.
- Progress comparisons.
- Promotion decisions.
- Approval workflows.
- PDF report cards.
- Authorized downloads.
- Scheduled result publication.
- Result correction history.
- Historical result versions.

Prevent access to unpublished results.

Keep published historical academic results versioned and auditable.

## 11.13 Fee Management

- Dynamic fee categories.
- Grade-specific fee plans.
- Student-specific fee plans.
- Admission fees.
- Tuition fees.
- Examination fees.
- Transport fees.
- Hostel fees.
- Activity fees.
- Custom fee categories.
- Installments.
- Monthly, quarterly, and annual schedules.
- Fee due dates.
- Late fee policies.
- Scholarships.
- Discounts.
- Sibling concessions.
- Fee waivers.
- Partial payments.
- Advance payments.
- Outstanding balances.
- Online payments.
- Offline payments.
- Cash payments.
- Bank transfers.
- UPI integrations.
- Digital receipts.
- Refunds.
- Credit notes.
- Adjustments.
- Payment reminders.
- Defaulter reports.
- Reconciliation.
- Financial audit history.

All monetary calculations must use exact decimal or appropriate minor-unit representations.

Do not trust payment success reported by the mobile application.

Confirm transactions through verified provider callbacks and reconciliation.

## 11.14 Finance and Accounting

- Chart of accounts.
- Double-entry accounting.
- General ledger.
- Income.
- Expenses.
- Accounts receivable.
- Accounts payable.
- Cash management.
- Bank accounts.
- Bank reconciliation.
- Financial journals.
- Cost centers.
- Department budgets.
- Annual budgets.
- Purchase approvals.
- Vendor payments.
- Reimbursements.
- Financial statements.
- Balance sheets.
- Income and expenditure statements.
- Cash flow reports.
- Financial period locking.
- Tax configuration.
- Accounting integrations.
- Financial audit trails.

Financial records must not be silently modified or deleted.

Use reversals and corrective entries where appropriate.

Keep school finance separate from SaaS subscription billing.

## 11.15 Human Resources

- Employee profiles.
- Departments.
- Designations.
- Contracts.
- Staff documents.
- Employee onboarding.
- Employee offboarding.
- Recruitment.
- Vacancies.
- Interviews.
- Employee transfers.
- Leave policies.
- Leave balances.
- Approval workflows.
- Performance reviews.
- Professional development.
- Training.
- Authorized disciplinary records.
- Employee assets.
- Employee directory.
- Employee self-service.

## 11.16 Payroll

- Salary structures.
- Basic salary.
- Allowances.
- Bonuses.
- Deductions.
- Overtime.
- Attendance-linked payroll.
- Leave-linked payroll.
- Statutory contribution configuration.
- Reimbursements.
- Salary revisions.
- Payroll calculations.
- Payroll approvals.
- Payslips.
- Salary payment records.
- Payroll adjustments.
- Payroll history.
- Payroll reports.
- Accounting integration.

Support jurisdiction-specific payroll requirements through validated policies and extensions.

## 11.17 Library

- Book catalog.
- Authors.
- Publishers.
- ISBN records.
- Book categories.
- Physical book copies.
- Digital resources.
- Barcode and QR scanning.
- Book issue.
- Book return.
- Reservations.
- Renewals.
- Borrowing limits.
- Fine policies.
- Lost books.
- Damaged books.
- Memberships.
- Due date reminders.
- Inventory.
- Library analytics.

## 11.18 Transport

- Vehicles.
- Drivers.
- Driver documents.
- Routes.
- Bus stops.
- Student route assignments.
- Transportation schedules.
- Trip management.
- Vehicle capacity.
- Transport attendance.
- GPS provider integration.
- Estimated arrivals.
- Pickup notifications.
- Drop-off notifications.
- Vehicle maintenance.
- Insurance.
- Fuel expenses.
- Transport fees.
- Driver mobile workspace.
- Guardian bus tracking.
- Incident reporting.

Implement location collection only for authorized purposes.

Restrict real-time transport information and retain location history only as necessary.

## 11.19 Hostel and Boarding

- Hostel buildings.
- Floors.
- Rooms.
- Beds.
- Room capacity.
- Student allocation.
- Hostel attendance.
- Wardens.
- Visitors.
- Leave requests.
- Outpasses.
- Mess management.
- Hostel fees.
- Room transfers.
- Maintenance requests.
- Inventory.
- Incident reporting.
- Emergency contacts.

## 11.20 Preschool and Daycare

- Flexible attendance.
- Authorized pickup and drop-off.
- Guardian check-in and check-out.
- Daily activity logs.
- Meal records.
- Rest schedules.
- Activity-based assessments.
- Development observations.
- Daily guardian summaries.
- Consent-controlled photographs.
- Incident reporting.
- Configurable daycare schedules.

Avoid unnecessary collection of children's sensitive information.

## 11.21 Canteen and Mess

- Menus.
- Meal schedules.
- Meal plans.
- Dietary preferences.
- Restricted allergy information.
- Meal subscriptions.
- Meal orders.
- Prepaid balances where appropriate.
- Canteen inventory.
- Food vendors.
- Meal attendance.
- Billing.
- Expenses.
- Consumption analytics.

## 11.22 Inventory and Assets

- Asset categories.
- Asset registration.
- Inventory items.
- Stock management.
- Warehouses.
- Stock transfers.
- Stock adjustments.
- Purchase requests.
- Purchase orders.
- Goods receiving.
- Suppliers.
- Vendors.
- Asset assignments.
- Asset returns.
- Maintenance schedules.
- Warranty tracking.
- Asset disposal.
- Depreciation where applicable.
- Low-stock alerts.
- Barcode and QR tracking.
- Inventory reports.

## 11.23 Health and Medical

- Authorized student health profiles.
- Emergency contacts.
- Medical conditions.
- Allergies.
- Vaccination records where appropriate.
- Infirmary visits.
- Medical incidents.
- Medication administration records.
- Medical appointments.
- Guardian consent.
- Emergency notifications.
- Restricted medical reports.

Apply enhanced confidentiality controls and audit sensitive access.

Do not implement automated medical diagnoses.

## 11.24 Counseling, Behavior and Safeguarding

- Positive behavior recognition.
- Student achievements.
- Incident reporting.
- Behavior observations.
- Disciplinary workflows.
- Counseling appointments.
- Restricted counseling notes.
- Safeguarding cases.
- Confidential reporting.
- Escalation workflows.
- Authorized guardian communication.
- Follow-up actions.
- Resolution history.

Do not introduce automated punitive student scoring or unrestricted access to safeguarding records.

## 11.25 Visitor and Security

- Visitor registration.
- Visitor appointments.
- Visitor check-in.
- Visitor check-out.
- Visitor passes.
- QR verification.
- Authorized student pickup.
- Guardian pickup verification.
- Gate passes.
- Delivery records.
- Security incidents.
- Emergency announcements.
- Visitor history.
- Emergency contact directory.

## 11.26 Events and Activities

- School events.
- Annual functions.
- Sports events.
- Competitions.
- Cultural activities.
- Field trips.
- Workshops.
- Event registrations.
- Event capacity.
- Event fees.
- Event calendars.
- Participation tracking.
- Consent forms.
- Certificates.
- Achievements.
- Consent-controlled galleries.
- Event feedback.

## 11.27 Communication and Notifications

- In-app messaging.
- Push notifications.
- Email.
- SMS.
- Approved WhatsApp Business integrations.
- School announcements.
- Class announcements.
- Emergency announcements.
- Teacher-guardian communication.
- Authorized student-teacher communication.
- Circulars.
- Newsletters.
- Group communication.
- Scheduled notifications.
- Dynamic templates.
- Delivery status.
- Read receipts where appropriate.
- Retry mechanisms.
- Communication preferences.
- Quiet hours.
- Notification history.
- Multilingual notifications.

Apply appropriate communication boundaries for minors.

Use provider-independent communication adapters.

## 11.28 Parent-Teacher Meetings

- Meeting schedules.
- Teacher availability.
- Appointment booking.
- Guardian reservations.
- Meeting reminders.
- Online meeting integrations.
- Meeting notes.
- Follow-up actions.
- Rescheduling.
- Meeting history.
- Feedback.

## 11.29 Documents and Certificates

- Transfer certificates.
- Bonafide certificates.
- Character certificates.
- Migration certificates.
- Experience letters.
- Appointment letters.
- Student ID cards.
- Employee ID cards.
- Fee receipts.
- Admission letters.
- Report cards.
- Achievement certificates.
- Dynamic templates.
- Configurable numbering.
- QR verification.
- Digital signature integrations.
- Approval workflows.
- PDF generation.
- Document versioning.
- Secure sharing.

Generate documents from real authorized system data.

Do not expose private records through public document verification endpoints.

## 11.30 Helpdesk and Complaints

- Support tickets.
- Ticket categories.
- Complaints.
- Suggestions.
- Feedback.
- Ticket assignment.
- Priority levels.
- SLAs.
- Escalations.
- Internal comments.
- Public responses.
- Attachments.
- Resolution tracking.
- Reopening.
- Satisfaction ratings.
- Helpdesk analytics.

## 11.31 Facilities and Maintenance

- Classrooms.
- Laboratories.
- Auditoriums.
- Sports facilities.
- Facility reservations.
- Maintenance requests.
- Maintenance schedules.
- Equipment maintenance.
- Vendors.
- Utility records.
- Service history.
- Facility availability.
- Maintenance expenses.

## 11.32 Alumni Management

- Alumni directory.
- Graduation records.
- Alumni profiles.
- Alumni events.
- Alumni communication.
- Mentorship.
- Donations where applicable.
- Alumni achievements.
- Engagement analytics.

## 11.33 Surveys and Feedback

- Dynamic surveys.
- Anonymous surveys where appropriate.
- Parent feedback.
- Teacher feedback.
- Student feedback.
- Event feedback.
- Academic feedback.
- Survey scheduling.
- Conditional questions.
- Response analytics.
- Controlled exports.

## 11.34 Sports and Co-Curricular Activities

- Sports teams.
- Clubs.
- Houses.
- Student memberships.
- Practice schedules.
- Competitions.
- Coaches.
- Equipment allocations.
- Participation.
- Achievements.
- Certificates.
- Attendance.
- Co-curricular assessments.

## 11.35 Task and Workflow Management

- Task creation.
- Task assignment.
- Department tasks.
- Recurring tasks.
- Priorities.
- Due dates.
- Dependencies.
- Reminders.
- Checklists.
- Approvals.
- Comments.
- Progress.
- Activity history.
- Escalations.

## 11.36 Centralized Calendar

Unify:

- Academic schedules.
- Holidays.
- Examinations.
- Homework.
- Assignments.
- Events.
- Fee deadlines.
- Meetings.
- Parent-teacher appointments.
- Transport changes.
- Leave schedules.
- Personal reminders.

Provide daily, weekly, monthly, academic-year, and agenda views.

## 11.37 Reports and Executive Analytics

Provide centralized reporting across academic, administrative, financial, and operational domains.

Allow permission-controlled reports, filters, drill-downs, exports, saved views, and scheduled delivery.

---

# 12. DYNAMIC FORM BUILDER

Build a schema-driven dynamic form engine that works consistently across Flutter and Next.js.

Support:

- Text fields.
- Number fields.
- Date fields.
- Time fields.
- Dropdowns.
- Multi-select.
- Radio buttons.
- Checkboxes.
- Address fields.
- File uploads.
- Image uploads.
- Conditional fields.
- Repeatable sections.
- Required fields.
- Validation rules.
- Configurable field labels.
- Field descriptions.
- Default values.
- Field dependencies.
- Conditional visibility.
- Permission-controlled fields.
- Data classification.

Use cases include:

- Admission forms.
- Student profiles.
- Employee profiles.
- Leave requests.
- Surveys.
- Incident reports.
- Consent forms.
- Expense requests.
- Custom operational forms.

Implement:

- Versioned schemas.
- Draft and published states.
- Form previews.
- Schema validation.
- Server-side submission validation.
- Historical submission preservation.
- Safe schema migrations.
- Reporting integration.
- Access control.

Flutter and Next.js must maintain approved component renderers for each supported form field type.

Never allow arbitrary executable tenant scripts.

---

# 13. DYNAMIC WORKFLOW AND APPROVAL ENGINE

Build a reusable, configurable workflow engine supporting:

- Single-step approvals.
- Multi-level approvals.
- Conditional routing.
- Role-based assignment.
- User-based assignment.
- Resource-scoped assignment.
- Delegation.
- Escalations.
- Reminders.
- Approval deadlines.
- Rejections.
- Rework requests.
- Cancellation.
- Workflow versioning.
- Event-triggered workflows.
- Approval history.
- Audit trails.

Example workflows:

Admission application → Document verification → Interview → Management approval → Enrollment.

Teacher leave → Department head → Principal → Approval.

Purchase request → Finance review → Management approval → Purchase order.

Fee concession → Accountant review → Authorized approval.

Marks entry → Examination review → Principal approval → Result publication.

Use a controlled declarative expression language and validated workflow definitions.

Prevent invalid state transitions, unauthorized approvals, duplicate actions, and circular or unsafe workflow configurations.

Preserve the applicable workflow version for existing workflow instances.

---

# 14. DYNAMIC PUBLIC SCHOOL WEBSITE BUILDER

Build a complete white-label CMS using Next.js.

Each school must be able to operate its own independently configured website using a verified subdomain or custom domain.

## 14.1 Supported Website Pages

- Homepage.
- About.
- Vision and mission.
- Principal's message.
- Management team.
- Faculty directory.
- Academic programs.
- Admissions.
- Online application.
- Infrastructure.
- Facilities.
- Sports.
- Events.
- News.
- Announcements.
- Photo galleries.
- Video galleries.
- Achievements.
- Mandatory disclosures.
- Policies.
- Fee information where published.
- Careers.
- Alumni.
- Contact.
- Custom pages.

## 14.2 Website Builder Features

- Visual page composition.
- Drag-and-drop sections.
- Reusable content blocks.
- Dynamic menus.
- Header customization.
- Footer customization.
- Hero banners.
- Galleries.
- Video sections.
- FAQ sections.
- Contact forms.
- Admission forms.
- Testimonials with appropriate consent.
- Custom content.
- Theme customization.
- SEO settings.
- Metadata.
- Sitemap generation.
- Responsive previews.
- Media library.
- Draft and published states.
- Content scheduling.
- Version history.
- Approval workflows.
- Custom domain setup.
- TLS provisioning integration.

Use validated, approved website components.

Do not permit arbitrary tenant JavaScript or unsafe HTML.

Ensure public-facing website APIs cannot access private school data.

---

# 15. DYNAMIC ROLE-BASED DASHBOARD ENGINE

Build dashboards from permission-controlled widget registries and actual backend data.

Support:

- Configurable widget placement.
- Role-based default layouts.
- Custom layouts.
- School-specific layouts.
- Date filters.
- Academic-year filters.
- Campus filters.
- Saved preferences.
- Authorized drill-downs.
- Exportable reports.
- Accessible charts.
- Mobile-adaptive layouts.

## Platform Super Admin

Show authorized platform metrics:

- Active tenants.
- Schools.
- Subscription revenue.
- Renewals.
- Usage.
- Tenant health.
- Platform incidents.
- Background job failures.
- Support tickets.

## School Administrator and Principal

- Student count.
- Employee count.
- Attendance.
- Admissions.
- Fee collections.
- Outstanding balances.
- Academic performance.
- Pending approvals.
- Staff absences.
- Events.
- Transport overview.
- Operational alerts.

## Teacher

- Today's timetable.
- Assigned classes.
- Attendance tasks.
- Homework.
- Assignments.
- Pending grading.
- Lesson plans.
- Examination schedules.
- Student progress.
- Leave requests.
- Announcements.
- Guardian messages.

## Guardian

- Child selector.
- Attendance.
- Homework.
- Results.
- Fee dues.
- Payment history.
- School notices.
- Transport.
- Events.
- Appointments.
- Leave requests.
- Teacher communication.
- Report card downloads.

## Student

- Today's classes.
- Timetable.
- Homework.
- Assignments.
- Learning resources.
- Examinations.
- Results.
- Attendance.
- Academic progress.
- Achievements.
- Events.
- Notifications.
- Library records.

## Finance

- Collections.
- Receivables.
- Payment trends.
- Transactions.
- Refunds.
- Reconciliation.
- Expenses.
- Approvals.
- Financial reports.

Create appropriate dashboards for all operational roles.

Do not use hardcoded statistics or fabricated production analytics.

---

# 16. ULTRA-PREMIUM FLUTTER UI/UX DESIGN SYSTEM

Design the mobile application to feel like a premium, mature consumer and enterprise product.

Do not produce a generic Material Design template, conventional school ERP interface, cluttered dashboard, or web-style application squeezed onto a phone.

Create a distinctive design language with:

- Exceptional typography.
- Consistent spacing.
- Refined visual hierarchy.
- Elegant surfaces.
- Sophisticated color systems.
- Subtle shadows.
- High-quality icons.
- Beautiful data visualization.
- Intentional motion.
- Smooth transitions.
- Responsive interactions.
- Accessible contrast.
- Premium empty states.
- Meaningful loading states.
- Helpful error states.
- Consistent light and dark modes.

Use Material 3 as a foundation, not as a limitation on visual identity.

## 16.1 Design Tokens

Create shared machine-readable design tokens for:

- Colors.
- Typography.
- Font sizes.
- Font weights.
- Spacing.
- Radius.
- Elevation.
- Shadows.
- Motion.
- Animation duration.
- Breakpoints.
- Component sizes.
- Status colors.
- Accessibility states.

Generate or map platform-specific design tokens for Dart and TypeScript.

Keep visual language consistent across Flutter and Next.js while respecting native interaction conventions.

## 16.2 Reusable Flutter Components

Create reusable components for:

- Buttons.
- Text fields.
- Selectors.
- Search inputs.
- App bars.
- Bottom navigation.
- Navigation rails.
- Drawers.
- Cards.
- Data lists.
- Data tables for suitable tablet layouts.
- Bottom sheets.
- Dialogs.
- Date pickers.
- Calendars.
- Charts.
- Timeline components.
- Status indicators.
- Badges.
- Filter chips.
- File uploaders.
- Image viewers.
- Skeleton loaders.
- Empty states.
- Error states.
- Toasts and snackbars.
- Offline indicators.
- Synchronization indicators.
- Approval components.
- Dynamic form components.
- Dashboard widgets.

## 16.3 Mobile Experience

Implement:

- Role-aware bottom navigation.
- Contextual quick actions.
- Adaptive navigation for tablets.
- Smooth page transitions.
- Pull-to-refresh.
- Infinite pagination where appropriate.
- Contextual gestures.
- Haptic feedback where useful.
- Native sharing where authorized.
- QR scanning.
- Camera-based document uploads.
- Biometric session unlocking.
- Accessible deep links.
- Intelligent search.
- Personalized dashboards.
- Responsive layouts.
- Offline operation indicators.
- Optimized list rendering.

Use mobile-specific interaction design.

For example:

- Teachers should complete bulk attendance with minimal taps.
- Guardians should immediately understand fee dues and school updates.
- Students should quickly access today's classes and assignments.
- Drivers should have simplified trip and transport-attendance workflows.
- Administrators should be able to review and approve critical requests quickly.

Do not replicate complex desktop tables on small screens without adapting their interaction model.

## 16.4 Device Support

Support:

- Budget Android phones.
- Mid-range Android phones.
- Premium Android phones.
- iPhones.
- Android tablets.
- iPads.
- Foldable devices where supported.
- Different screen densities.
- Different text scaling preferences.
- Portrait and landscape where useful.
- Slow networks.
- Low-memory devices.

## 16.5 Accessibility

Implement:

- Flutter Semantics.
- Screen-reader support.
- Accessible labels.
- Appropriate touch targets.
- Dynamic text scaling.
- Color contrast.
- Keyboard navigation on compatible devices.
- Reduced-motion support.
- Non-color-only status indicators.
- Focus management.
- Accessible error messages.

Target WCAG 2.2 AA for applicable web experiences and test native mobile accessibility independently.

## 16.6 Flutter Performance

Optimize:

- Widget rebuilds.
- Riverpod subscriptions.
- List virtualization.
- Image loading.
- Image dimensions and caching.
- Animation performance.
- Startup time.
- Network requests.
- Pagination.
- Memory usage.
- JSON parsing.
- Expensive computation.
- Local database queries.

Use isolates for appropriate CPU-intensive operations.

Use DevTools and real-device profiling.

Avoid excessive effects, unnecessary animations, and expensive rendering patterns.

Premium design must not come at the cost of poor performance.

---

# 17. ENTERPRISE WEB USER EXPERIENCE

Build a responsive Next.js workspace with:

- Intelligent collapsible sidebar.
- Permission-aware navigation.
- Global search.
- Command palette.
- Breadcrumbs.
- Notification center.
- School switcher.
- Campus switcher.
- Academic-year switcher.
- Quick actions.
- Advanced filters.
- Saved views.
- Bulk operations.
- Configurable tables.
- Column visibility.
- Sorting.
- Pagination.
- Keyboard shortcuts.
- Contextual actions.
- Export functionality.
- Responsive dashboards.
- Light and dark themes.

Optimize complex financial, administrative, reporting, and configuration workflows for desktop and tablet.

Maintain appropriate mobile responsiveness without unnecessarily duplicating the dedicated Flutter experience.

---

# 18. OFFLINE-FIRST FLUTTER ARCHITECTURE

Build controlled offline capabilities for approved mobile workflows.

Prioritize:

- Teacher attendance marking.
- Timetable viewing.
- Authorized homework viewing.
- Draft lesson plans.
- Operational checklists.
- Previously synchronized learning materials.
- Approved transport attendance workflows.

Implement:

- Drift repositories.
- Encrypted SQLite persistence.
- Tenant-scoped local records.
- User-scoped local records.
- Secure encryption-key storage.
- Local operation queues.
- Client-generated operation identifiers.
- Synchronization checkpoints.
- Incremental synchronization.
- Idempotency.
- Conflict detection.
- Optimistic UI where safe.
- Explicit conflict resolution.
- Retry with exponential backoff.
- Synchronization progress.
- Error recovery.
- Connectivity indicators.
- Local data expiration.
- Cache clearing or isolation after logout.
- Permission revalidation before synchronization.

Define conflict resolution policies per feature.

Do not use a universal last-write-wins strategy for sensitive academic, financial, or approval records.

Do not assume connectivity indicators guarantee internet access.

Do not assume Android or iOS will always execute background jobs on schedule.

Provide reliable foreground synchronization and user-visible retry options.

Restrict offline access to financial, medical, safeguarding, counseling, and other highly sensitive data.

Document remote permission-revocation limitations while a device is disconnected.

Validate encrypted database integration on actual Android and iOS builds before treating it as complete.

---

# 19. PUSH NOTIFICATIONS AND REAL-TIME COMMUNICATION

Implement:

- Firebase Cloud Messaging.
- APNs integration.
- Device-token registration.
- Device-token rotation.
- Token invalidation.
- Notification preferences.
- Notification categories.
- Foreground notifications.
- Background notifications where supported.
- Deep-linked notifications.
- Notification history.
- Delivery tracking where available.
- Retry handling.
- Scheduled notifications.
- Multilingual templates.

Device tokens must be associated with authorized user memberships and device sessions.

Remove or update token associations after logout or membership revocation.

Do not place sensitive academic, financial, medical, or counseling details into lock-screen notification payloads by default.

Use notifications to direct users to authenticated application screens.

Support WebSocket or Server-Sent Events only for features that benefit from real-time updates.

Use appropriate reconnection, authorization, and connection lifecycle management.

---

# 20. ENTERPRISE SECURITY ARCHITECTURE

Use applicable OWASP ASVS, OWASP API Security Top 10, OWASP MASVS, and current secure engineering guidance as verification references.

Protect against:

- SQL injection.
- Cross-site scripting.
- CSRF.
- Broken object-level authorization.
- Broken function-level authorization.
- Privilege escalation.
- Cross-tenant access.
- Mass assignment.
- SSRF.
- Path traversal.
- Unsafe file uploads.
- Credential stuffing.
- Brute-force attacks.
- Session hijacking.
- Replay attacks.
- API abuse.
- Dependency vulnerabilities.
- Sensitive data exposure.
- Insecure mobile storage.

Implement:

- TLS encryption.
- Encryption at rest.
- Secure credential storage.
- Managed secrets.
- Secret rotation.
- Secure password hashing where applicable.
- Rate limiting.
- Request validation.
- Secure HTTP headers.
- Content Security Policy.
- Explicit CORS configuration.
- Tenant-aware authorization.
- Field-level authorization.
- Secure object storage.
- Short-lived signed download URLs.
- File scanning.
- File quarantine.
- File-type validation.
- File-size limits.
- Sensitive information masking.
- Restricted production access.
- Automated vulnerability scanning.
- Dependency scanning.
- Security monitoring.
- Incident response procedures.

## Mobile-Specific Security

Implement:

- Platform-backed secure storage.
- Encrypted authorized local databases.
- Secure authentication flows.
- Token expiration handling.
- Session revocation.
- Safe deep-link validation.
- Sensitive log redaction.
- Minimal device permissions.
- Secure application signing.
- Secure release configuration.
- Mobile dependency auditing.
- Backup exclusions for sensitive local files where appropriate.
- Sensitive app-switcher preview protection where justified.
- Screenshot restrictions on selected sensitive screens where supported and appropriate.

Treat jailbreak, root, emulator, and device integrity signals as risk indicators, not universally reliable security boundaries.

Never embed production credentials, database passwords, or privileged API keys in Flutter builds.

## Payment Security

Implement:

- Signed webhook verification.
- Replay protection.
- Idempotent payment handling.
- Transaction reconciliation.
- Duplicate payment prevention.
- Refund authorization.
- Financial audit history.

Do not store raw payment card information.

Use supported payment-provider SDKs or secure hosted payment flows.

---

# 21. CHILD SAFETY, PRIVACY AND COMPLIANCE

Student information must receive exceptional protection.

Implement:

- Data minimization.
- Purpose-based access.
- Verified guardian relationships.
- Custody and access restrictions where applicable.
- Consent management.
- Consent withdrawal handling.
- Consent records.
- Sensitive data classification.
- Restricted health information.
- Restricted counseling information.
- Controlled student photograph sharing.
- Communication safety policies.
- Retention policies.
- Access requests.
- Correction requests.
- Authorized data exports.
- Deletion workflows where legally permitted.
- Legal hold support.
- Privacy notices.
- Third-party integration disclosures.
- Sensitive access auditing.
- Tenant data residency options where supported.

Design for applicable jurisdiction-specific requirements, potentially including:

- India's Digital Personal Data Protection framework.
- GDPR.
- FERPA.
- COPPA.
- Local education board requirements.
- Applicable financial, payroll, and record-retention requirements.

Verify current legal obligations before production deployment in each jurisdiction.

Do not claim regulatory compliance or security certification without appropriate validation.

Never monetize children's personal information through behavioral advertising.

Never use private student information for unauthorized model training.

---

# 22. DATABASE ARCHITECTURE

Design a normalized, scalable PostgreSQL database with clear domain ownership.

Include domains for:

- Identity.
- Tenants.
- Organizations.
- Schools.
- Campuses.
- Memberships.
- Roles.
- Permissions.
- Configurations.
- Academic years.
- Terms.
- Students.
- Guardians.
- Relationships.
- Employees.
- Departments.
- Enrollments.
- Classes.
- Sections.
- Subjects.
- Attendance.
- Timetables.
- Homework.
- Assessments.
- Marks.
- Results.
- Fees.
- Payments.
- Finance.
- Payroll.
- Transport.
- Library.
- Hostel.
- Inventory.
- Health.
- Communication.
- Workflows.
- Documents.
- Notifications.
- Audit.
- Integrations.
- Subscriptions.

Implement:

- Proper primary keys.
- Tenant-aware foreign keys.
- Referential integrity.
- Unique constraints.
- Check constraints.
- Transactional consistency.
- Optimistic locking where appropriate.
- Composite indexes.
- Historical record preservation.
- Versioned configurations.
- Database migration history.
- Appropriate partitioning.
- Archival strategies.
- Safe concurrency handling.
- Consistent naming conventions.

Use JSONB selectively for:

- Validated configurations.
- Dynamic form schemas.
- Custom fields.
- Workflow definitions.
- Integration metadata.

Do not replace core relational entities with arbitrary JSON documents.

Use immutable ledger records for accounting and appropriate financial history.

Distinguish technical timestamps from institution-local academic dates.

Generate ER diagrams and document important relationships and invariants.

---

# 23. API DESIGN AND SHARED CONTRACTS

Build consistent, versioned REST APIs.

Example domains:

    /api/v1/me
    /api/v1/bootstrap
    /api/v1/tenants
    /api/v1/schools
    /api/v1/campuses
    /api/v1/students
    /api/v1/guardians
    /api/v1/employees
    /api/v1/academics
    /api/v1/attendance
    /api/v1/timetables
    /api/v1/homework
    /api/v1/examinations
    /api/v1/results
    /api/v1/fees
    /api/v1/payments
    /api/v1/finance
    /api/v1/payroll
    /api/v1/transport
    /api/v1/library
    /api/v1/notifications
    /api/v1/reports
    /api/v1/workflows
    /api/v1/configurations
    /api/v1/roles
    /api/v1/permissions
    /api/v1/audit

Every applicable API must provide:

- Authentication.
- Authorization.
- Tenant scoping.
- Request validation.
- Response contract validation.
- Standardized error responses.
- Meaningful HTTP status codes.
- Pagination.
- Sorting.
- Filtering.
- Search.
- Idempotency.
- Concurrency control.
- Correlation identifiers.
- OpenAPI documentation.
- Automated contract tests.

Generate:

- Dart API clients for Flutter.
- TypeScript API clients for Next.js.

Share API contracts, configuration schemas, localization keys, and design tokens between platforms.

Do not attempt to directly share TypeScript executable code with Dart.

Maintain API backward compatibility because mobile users may continue using older installed application versions.

Support minimum application version policies and graceful feature compatibility handling.

---

# 24. ADVANCED REPORTING AND ANALYTICS

Build a reporting engine supporting:

- Academic reports.
- Student reports.
- Attendance reports.
- Examination reports.
- Result reports.
- Admission reports.
- Fee reports.
- Outstanding fee reports.
- Finance reports.
- Payroll reports.
- HR reports.
- Transport reports.
- Library reports.
- Hostel reports.
- Inventory reports.
- Operational reports.
- Multi-campus reports.
- Executive reports.
- Custom reports.

Support:

- Dynamic filters.
- Date ranges.
- Grouping.
- Aggregations.
- Permission-controlled drill-downs.
- Charts.
- Tabular views.
- Saved reports.
- Scheduled reports.
- PDF exports.
- Excel exports.
- CSV exports.
- Print-friendly layouts.

Use validated, predefined reporting data sources.

Do not allow arbitrary user-generated SQL against production databases.

Process expensive reports asynchronously.

Prevent cross-tenant reporting, unauthorized sensitive fields, and spreadsheet formula injection.

---

# 25. GLOBAL SEARCH

Implement permission-aware search across authorized:

- Students.
- Employees.
- Guardians.
- Classes.
- Subjects.
- Documents.
- Fee records.
- Events.
- Announcements.
- Tasks.
- Tickets.
- Reports.
- Application modules.

Support:

- Search suggestions.
- Recent searches.
- Filters.
- Typo-tolerant search where justified.
- Resource previews.
- Quick navigation.
- Keyboard navigation on web.

Enforce tenant and resource authorization when indexing and returning search results.

Do not expose sensitive information through suggestions, cached results, result counts, or previews.

---

# 26. THIRD-PARTY INTEGRATION ARCHITECTURE

Build provider-independent adapters for:

- Payment gateways.
- UPI providers.
- Email.
- SMS.
- WhatsApp Business.
- Push notifications.
- Cloud storage.
- Video conferencing.
- Accounting software.
- Learning management systems.
- GPS tracking providers.
- QR systems.
- RFID systems.
- Digital signatures.
- Identity providers.
- Calendar services.
- Government and education board systems where supported.

Provide:

- Tenant-specific provider configuration.
- Encrypted credential storage.
- Connection testing.
- Integration validation.
- Health monitoring.
- Timeouts.
- Retry policies.
- Circuit breakers where justified.
- Signed webhooks.
- Idempotent event processing.
- Integration audit logs.

Use clearly identified sandbox integrations during development.

Never simulate successful external transactions in production.

Do not perform live payments, send real school communications, or connect production services without appropriate credentials and authorization.

---

# 27. DATA IMPORT, MIGRATION AND EXPORT

Support migration from existing school software and spreadsheets.

Implement:

- CSV imports.
- Excel imports.
- Configurable field mappings.
- Student imports.
- Guardian imports.
- Employee imports.
- Academic data imports.
- Attendance imports.
- Result imports.
- Opening financial balances.
- Fee record imports.
- Inventory imports.
- Library imports.

Provide:

- Import templates.
- Upload validation.
- Dry-run previews.
- Duplicate detection.
- Conflict resolution.
- Row-level error reports.
- Batch processing.
- Import progress.
- Retry mechanisms.
- Idempotency.
- Controlled rollback where feasible.
- Import history.
- Downloadable error files.

Allow authorized schools to export their data in standard portable formats.

Do not introduce unnecessary vendor lock-in.

---

# 28. INTERNATIONALIZATION AND LOCALIZATION

Support multiple countries and languages.

Initially prepare:

- English.
- Hindi.
- Additional regional languages.
- Additional international languages.
- Right-to-left layouts where required.

Support:

- Multiple currencies.
- Local date formats.
- Local number formats.
- Time zones.
- Regional address formats.
- Translatable documents.
- Translatable notifications.
- School-specific terminology.
- Localized validation messages.

Flutter must use generated localization resources and appropriate locale formatting.

Next.js must use an appropriate localization framework.

Do not hardcode English user-facing labels throughout the application.

Ensure backend error codes can be translated consistently by both clients.

---

# 29. OPTIONAL AI-POWERED CAPABILITIES

Design an optional intelligence layer for:

- AI-assisted lesson planning.
- Teacher-reviewed question generation.
- Communication drafting.
- Administrative document assistance.
- Natural-language report discovery.
- Academic trend summaries.
- Attendance trend summaries.
- Financial trend summaries.
- School knowledge-base assistance.
- Intelligent timetable suggestions.
- Authorized document classification.

AI features must be:

- Separately configurable.
- Permission-aware.
- Tenant-controlled.
- Privacy-preserving.
- Auditable.
- Clearly identified.
- Subject to human review where appropriate.

Do not implement autonomous admission decisions, punitive student decisions, medical diagnoses, high-impact student profiling, or final grading decisions.

Do not transmit private school information to external AI providers without appropriate authorization and processing controls.

The core school-management platform must function without AI services.

---

# 30. AUDIT LOGGING AND ACTIVITY HISTORY

Implement centralized, tamper-evident audit logging.

Capture appropriate:

- Tenant.
- School.
- Acting user.
- Active membership.
- Action.
- Resource type.
- Resource identifier.
- Previous and updated values where appropriate.
- Timestamp.
- Request correlation ID.
- Approval context.
- Operation result.
- Security metadata.

Audit:

- Login events.
- Role assignments.
- Permission changes.
- Configuration changes.
- Student updates.
- Attendance corrections.
- Marks changes.
- Result publication.
- Financial transactions.
- Refunds.
- Payroll changes.
- Data exports.
- Sensitive record access.
- Support access.
- Administrative operations.

Protect logs against unauthorized modification.

Redact passwords, tokens, secrets, and unnecessary sensitive information.

Provide permission-controlled audit search, filtering, and exports.

---

# 31. PERFORMANCE AND SCALABILITY

Design the system for significant growth.

Initial engineering targets:

- 1,000 independently configured schools.
- 1 million registered users.
- 10,000 concurrent users during representative peak workloads.
- High-volume attendance submission.
- Examination result publishing spikes.
- Admission deadline traffic.
- Mass notification delivery.
- Large reporting workloads.

These are targets, not claims of achieved capacity.

Implement:

- Efficient database queries.
- Appropriate indexes.
- Connection pooling.
- Tenant-aware caching.
- Cache invalidation.
- Server-side pagination.
- Asynchronous processing.
- Background workers.
- Transactional outbox.
- File streaming.
- CDN integration.
- Image optimization.
- Lazy loading.
- Query batching.
- N+1 query prevention.
- Controlled concurrency.
- Backpressure.
- Horizontal scaling.
- Resource limits.
- Fairness controls to prevent noisy tenants affecting others.

Define measurable performance budgets for:

- API latency.
- Database queries.
- Web rendering.
- Flutter cold startup.
- Mobile screen responsiveness.
- Mobile scrolling.
- Memory usage.
- Offline synchronization.
- Notification delivery.
- Background processing.

Target 99.9% availability for defined core production services, subject to validated infrastructure and operational capability.

Measure actual performance using representative workloads and real devices.

---

# 32. BACKUP AND DISASTER RECOVERY

Implement:

- Automated database backups.
- Point-in-time recovery.
- Encrypted backups.
- Backup retention policies.
- Object storage versioning where appropriate.
- Disaster recovery procedures.
- Recovery runbooks.
- Backup restoration testing.
- Tenant-specific recovery procedures.
- Incident response.
- Business continuity planning.

Initial targets:

- Recovery Point Objective: 15 minutes.
- Recovery Time Objective: 4 hours.

Validate these targets against the actual architecture and commercial requirements.

Tenant-specific restoration must not overwrite or expose other tenants' information.

---

# 33. OBSERVABILITY AND PRODUCTION MONITORING

Implement:

- Structured logs.
- Application metrics.
- Infrastructure metrics.
- Distributed tracing where appropriate.
- API response monitoring.
- Error-rate monitoring.
- Database monitoring.
- Connection pool monitoring.
- Redis monitoring.
- Background job monitoring.
- Queue depth monitoring.
- Notification failures.
- Payment reconciliation failures.
- Security alerts.
- Tenant utilization.
- Flutter crash reporting.
- Mobile performance monitoring.
- Web performance monitoring.

Use:

- OpenTelemetry.
- Micrometer.
- Prometheus.
- Grafana.
- Sentry.

Provide operational dashboards, actionable alerts, health checks, readiness probes, and incident runbooks.

Do not send unnecessary student information or sensitive payloads to monitoring providers.

Avoid unbounded high-cardinality metric labels.

---

# 34. DEVOPS AND DEPLOYMENT

Support:

- Local development.
- Development environments.
- Testing environments.
- Staging.
- Production.

Implement:

- Docker.
- Docker Compose.
- Terraform.
- GitHub Actions.
- Environment-specific configuration.
- Managed secrets.
- Automated builds.
- Automated testing.
- Code quality checks.
- Database migration validation.
- Dependency scanning.
- Container scanning.
- Software bills of materials.
- Build artifact versioning.
- Secure deployment credentials.
- Safe release strategies.
- Feature flags.
- Rollback procedures.
- Health checks.
- Infrastructure monitoring.

## Flutter CI/CD

Implement pipelines covering:

- Flutter SDK setup.
- Dependency resolution.
- Formatting checks.
- Dart static analysis.
- Generated code validation.
- Unit testing.
- Widget testing.
- Integration testing.
- Android builds.
- iOS builds on appropriate macOS infrastructure.
- Release signing.
- Build number management.
- Environment flavors.
- Fastlane integration.
- Android App Bundle generation.
- iOS distribution artifacts.
- TestFlight distribution preparation.
- Google Play internal testing preparation.

Use development, staging, and production flavors.

Keep signing credentials outside the repository.

Document required:

- Android signing keys.
- Apple developer credentials.
- App Store Connect configuration.
- Push notification credentials.
- Firebase projects.
- Privacy disclosures.
- Store listing requirements.

Do not publish applications without explicit authorization and required accounts.

Do not introduce unrestricted remote executable code or unsafe over-the-air update mechanisms.

Support versioned server-driven configuration independently of binary releases.

---

# 35. AUTOMATED TESTING STRATEGY

## Backend Tests

- Unit tests.
- Domain tests.
- Repository tests.
- Integration tests.
- API tests.
- Database migration tests.
- Transaction tests.
- Concurrency tests.
- Authorization tests.
- Tenant isolation tests.
- Workflow tests.
- Financial calculation tests.
- Payment webhook tests.
- Idempotency tests.
- Contract tests.

Use Testcontainers for representative infrastructure integration tests.

## Flutter Tests

- Unit tests.
- Riverpod provider tests.
- ViewModel tests.
- Repository tests.
- API serialization tests.
- Widget tests.
- Navigation tests.
- Permission-aware UI tests.
- Dynamic form tests.
- Dynamic theme tests.
- Golden tests.
- Accessibility tests.
- Authentication tests.
- Tenant-switching tests.
- Offline database tests.
- Synchronization tests.
- Deep-link tests.
- Notification tests.
- Device permission tests.
- End-to-end integration tests.

Use real Android and iOS devices or appropriate simulators and emulators.

Validate low-memory behavior, different screen sizes, text scaling, slow connectivity, application backgrounding, and interrupted operations.

## Web Tests

- Unit tests.
- Component tests.
- Form tests.
- Navigation tests.
- Permission tests.
- End-to-end tests.
- Cross-browser tests.
- Responsive tests.
- Accessibility tests.
- Visual regression tests.

## Security Tests

- Cross-tenant access.
- Unauthorized API requests.
- Broken object-level authorization.
- Privilege escalation.
- Session revocation.
- Malicious uploads.
- Injection attempts.
- Unauthorized exports.
- Unauthorized child-record access.
- Payment replay.
- Permission revocation.
- Mobile local data protection.
- Deep-link manipulation.
- Tenant cache isolation.

## Performance Tests

- Load tests.
- Stress tests.
- Spike tests.
- Long-duration tests.
- Database benchmarks.
- Mass attendance.
- Result publication.
- Mass notifications.
- Mobile startup profiling.
- Mobile rendering profiling.
- Offline synchronization profiling.

Prioritize meaningful behavioral coverage, security coverage, and business-critical workflows rather than superficial coverage percentages.

---

# 36. PROFESSIONAL REPOSITORY STRUCTURE

Create a maintainable repository such as:

    school-management-platform/
        apps/
            mobile/
            web/
            platform-admin/
            public-website/
        services/
            backend/
        packages/
            api-contracts/
            dart-api-client/
            typescript-api-client/
            design-tokens/
            configuration-schemas/
            localization/
            flutter-design-system/
            web-design-system/
        infrastructure/
            docker/
            terraform/
            deployment/
            monitoring/
        database/
            documentation/
        tests/
            end-to-end/
            performance/
            security/
        docs/
            architecture/
            api/
            security/
            product/
            deployment/
            mobile/
            user-guides/
        scripts/
        .github/
            workflows/
        README.md

Adjust the structure when justified.

Organize the Java backend by business domain, not one global collection of controllers, services, entities, and repositories.

Example backend domains:

    platform/
    identity/
    tenancy/
    authorization/
    configuration/
    academics/
    admissions/
    students/
    guardians/
    attendance/
    scheduling/
    assessments/
    finance/
    payments/
    hr/
    payroll/
    transport/
    library/
    inventory/
    communication/
    workflows/
    reporting/
    integrations/
    audit/

Enforce module boundaries and avoid circular dependencies.

Keep shared packages focused. Do not create an uncontrolled common package containing unrelated business logic.

---

# 37. IMPLEMENTATION ROADMAP

Do not attempt to generate the entire ecosystem as disconnected code snippets.

Implement working vertical slices with clear dependencies, measurable acceptance criteria, and continuous verification.

## Phase 0 — Architecture and Product Foundation

- Inspect the existing repository if present.
- Define product requirements.
- Define domain boundaries.
- Create architecture diagrams.
- Create architecture decision records.
- Define the tenant isolation model.
- Define the permission model.
- Create the threat model.
- Define core database entities.
- Define API standards.
- Define Flutter architecture.
- Define web architecture.
- Define design tokens.
- Create the implementation tracker.
- Establish test and deployment strategy.

## Phase 1 — Platform Foundation

- Repository initialization.
- Local development infrastructure.
- PostgreSQL.
- Database migrations.
- Keycloak.
- Identity integration.
- Multi-tenancy.
- Tenant provisioning.
- RBAC and ABAC.
- Configuration engine.
- Module registry.
- Audit logging.
- Generated API clients.
- Flutter application shell.
- Next.js application shell.
- Dynamic branding.
- Dynamic navigation.

Deliver an initial working vertical slice demonstrating real authentication, tenant selection, permission enforcement, and protected data access.

## Phase 2 — Core School Administration

- School onboarding.
- Academic configuration.
- Student management.
- Guardian management.
- Employee management.
- Admissions.
- Academic-year management.
- Role-aware dashboards.
- Initial dynamic forms and approval capabilities.

## Phase 3 — Academic Operations

- Attendance.
- Offline attendance.
- Timetables.
- Homework.
- Assignments.
- Learning management.
- Examinations.
- Results.
- Report cards.

## Phase 4 — Financial Operations

- Fee management.
- Payment integrations.
- Payment callbacks.
- Receipts.
- Refunds.
- Accounting.
- Financial reporting.
- HR.
- Payroll.

## Phase 5 — Extended School Operations

- Library.
- Transport.
- Hostel.
- Preschool and daycare.
- Inventory.
- Canteen.
- Medical.
- Counseling.
- Safeguarding.
- Visitor management.
- Security.
- Facilities.
- Events.
- Alumni.
- Helpdesk.

## Phase 6 — Communication and Customization

- Communication engine.
- Notification center.
- Advanced dynamic forms.
- Advanced workflow builder.
- Website CMS.
- Document templates.
- Reporting engine.
- Advanced branding.
- Localization.

## Phase 7 — Enterprise Capabilities

- SaaS billing.
- Subscription entitlements.
- Advanced integrations.
- Data migration.
- Expanded offline capabilities.
- Enterprise analytics.
- Optional AI features.
- Tenant data portability.

## Phase 8 — Production Readiness

- Security verification.
- Load testing.
- Flutter performance testing.
- Accessibility testing.
- Backup restoration testing.
- Disaster recovery validation.
- Deployment preparation.
- Operational documentation.
- Android release preparation.
- iOS release preparation.

At the end of every phase:

1. Build all affected applications.
2. Run relevant automated tests.
3. Validate tenant isolation.
4. Validate authorization.
5. Validate database migrations.
6. Verify real frontend-backend integration.
7. Inspect the actual UI on supported platforms where possible.
8. Update architecture and user documentation.
9. Update the implementation tracker.
10. Resolve critical defects before proceeding.

Maintain a runnable product throughout development.

---

# 38. MANDATORY END-TO-END ACCEPTANCE SCENARIOS

The following scenarios must be demonstrably functional before claiming production readiness.

## Scenario A — Multiple Independently Configured Schools

Provision three schools using the same source code and mobile application.

School A:

- CBSE.
- English and Hindi.
- INR.
- Monthly fees.
- Blue branding.
- Transport enabled.
- Hostel disabled.

School B:

- International curriculum.
- GPA-based grading.
- Quarterly fees.
- Multiple campuses.
- Purple branding.
- Hostel enabled.

School C:

- Preschool.
- Activity-based assessment.
- Daycare attendance.
- Green branding.
- Simplified guardian dashboard.
- Examination module disabled.

All schools must function without customer-specific source-code changes.

Their configurations, branding, users, permissions, financial records, and student data must remain correctly scoped.

## Scenario B — Complete Student Lifecycle

Guardian submits an online admission application.

Admission officer verifies documents.

Authorized management approves the application.

Student enrollment is created.

Verified guardian access is established.

Student is allocated to a class.

Fees are generated.

Guardian completes a verified payment.

Teacher marks attendance.

Teacher creates homework.

Student submits an assignment.

Teacher enters marks.

Examination administrator approves results.

Principal publishes report cards.

Guardian receives a notification.

Student is promoted into the next academic year.

Historical academic and financial records remain intact.

## Scenario C — Dynamic Custom Role

Create a custom Transport Supervisor role.

Assign permissions for specific bus routes and transport records.

Prevent access to unauthorized campuses, financial records, examination marks, medical records, and unrelated student information.

Flutter navigation and web navigation must reflect effective permissions.

Unauthorized direct API requests must fail.

## Scenario D — Multi-School Guardian

A guardian has children enrolled in two different schools.

The guardian signs into the same Flutter application and switches schools.

The application updates:

- Branding.
- School configuration.
- Available modules.
- Child records.
- Notifications.
- Fee information.
- Academic information.

No data from the previous school may appear in unauthorized screens, cached lists, search results, or pending requests.

## Scenario E — Offline Flutter Attendance

A teacher downloads authorized class information.

Network connectivity is lost.

The teacher marks attendance offline.

The application is closed and reopened.

Pending attendance remains safely persisted.

Connectivity returns.

Authorization is revalidated.

Attendance synchronizes.

Duplicate records are prevented.

Conflicts are identified and handled according to policy.

The teacher sees clear success or failure status.

## Scenario F — Financial Transaction Integrity

Generate a fee invoice.

Initiate an online payment.

Receive a verified payment callback.

Process duplicate callbacks safely.

Generate one valid receipt.

Update outstanding balances.

Post corresponding accounting entries.

Perform reconciliation.

Request a partial refund.

Approve and process the refund.

Preserve the entire transaction history.

## Scenario G — Dynamic School Website

Configure school branding.

Create public website pages.

Add admission content.

Preview the website.

Publish content.

Serve it through the verified school domain.

Another school's website remains unchanged.

Private school records remain inaccessible through public APIs.

## Scenario H — Security Isolation

Attempt unauthorized access across tenants through:

- APIs.
- Search.
- File downloads.
- Reports.
- Notifications.
- Payment records.
- Offline synchronization.
- Background jobs.
- Cached data.
- Deep links.

All unauthorized operations must fail.

Verify permission revocation, session revocation, and database connection isolation.

## Scenario I — Academic-Year Rollover

Create a new academic year.

Preview student promotions.

Apply configured promotion policies.

Identify exceptions.

Approve rollover.

Create new enrollment records.

Preserve historical attendance, results, fees, and class assignments.

Generate appropriate new-year configurations.

## Scenario J — Dynamic Configuration Without App Release

Publish a new school theme.

Enable an already implemented module.

Change dashboard layout.

Modify a supported dynamic form.

Create a custom role.

Change an approval workflow.

Verify that the installed Flutter application consumes the updated supported configuration without requiring a new binary release.

Validate safe fallback behavior for incompatible configuration versions.

---

# 39. DEFINITION OF DONE

A feature is complete only when it has:

- Documented requirements.
- Validated business rules.
- Appropriate database design.
- Functional backend implementation.
- Functional API contracts.
- Functional Flutter or web interface where applicable.
- Authentication.
- Authorization.
- Tenant isolation.
- Input validation.
- Error handling.
- Loading states.
- Empty states.
- Accessible UI.
- Appropriate audit logging.
- Appropriate notification handling.
- Automated tests.
- Integration tests.
- Security verification.
- Successful build verification.
- User documentation.

A feature is not complete merely because its UI is visible.

Do not mark fake data, placeholder services, disconnected screens, incomplete integrations, or untested security controls as production-ready functionality.

---

# 40. REQUIRED FINAL DELIVERABLES

Deliver:

1. Complete Flutter Android application.
2. Complete Flutter iOS application.
3. Complete responsive Next.js application.
4. SaaS platform administration portal.
5. Dynamic public school website builder.
6. Complete Java Spring Boot backend.
7. Multi-tenant architecture.
8. Dynamic RBAC and ABAC engine.
9. Dynamic configuration engine.
10. Dynamic module registry.
11. Dynamic form builder.
12. Dynamic workflow engine.
13. Flutter design system.
14. Web design system.
15. Shared design tokens.
16. Generated Dart API clients.
17. Generated TypeScript API clients.
18. Database migration scripts.
19. Database ER diagrams.
20. High-level architecture documentation.
21. Low-level architecture documentation.
22. Architecture decision records.
23. API documentation.
24. Product requirements documentation.
25. Automated test suites.
26. Threat model.
27. Security documentation.
28. Infrastructure-as-code configuration.
29. Docker development environment.
30. CI/CD workflows.
31. Android release pipeline.
32. iOS release pipeline.
33. Monitoring configuration.
34. Backup and restoration procedures.
35. Deployment documentation.
36. Environment variable templates.
37. Clearly identified development seed data.
38. User guides.
39. School administrator guides.
40. Tenant onboarding guides.
41. Data migration guides.
42. Performance benchmark reports.
43. Known limitations.
44. Security verification results.
45. Implementation progress tracker.
46. Production readiness checklist.

---

# 41. AUTONOMOUS CODING AGENT EXECUTION RULES

You are responsible for creating and modifying actual repository files, not merely describing them in conversation.

When working in an existing repository:

- Inspect existing files and architecture.
- Inspect existing dependency versions.
- Identify reusable components.
- Preserve working functionality.
- Identify security and architecture gaps.
- Avoid unnecessary rewrites.
- Respect existing project conventions unless changes are justified.
- Improve the system incrementally.

When starting from an empty repository:

- Initialize the development foundation.
- Establish coding standards.
- Create the backend.
- Create the Flutter project.
- Create the Next.js projects.
- Configure local infrastructure.
- Establish database migrations.
- Implement authentication.
- Implement tenant isolation.
- Implement dynamic authorization.
- Implement the first functional vertical slice.

Maintain persistent project documentation including:

    README.md
    docs/PRODUCT_REQUIREMENTS.md
    docs/ARCHITECTURE.md
    docs/SECURITY.md
    docs/THREAT_MODEL.md
    docs/IMPLEMENTATION_TRACKER.md
    docs/TESTING.md
    docs/DEPLOYMENT.md
    docs/KNOWN_LIMITATIONS.md

For every implementation task:

1. Understand the existing domain and requirements.
2. Design the smallest maintainable solution.
3. Implement the backend domain and persistence.
4. Implement secure APIs.
5. Update generated API contracts.
6. Implement Flutter and web interfaces where applicable.
7. Add automated tests.
8. Execute relevant checks.
9. Fix discovered defects.
10. Update documentation and implementation status.

Use available coding, terminal, testing, repository, and inspection tools to verify your work.

Do not repeatedly ask for clarification about routine engineering decisions.

Make reasonable assumptions, record architectural decisions, and continue implementation.

Ask for clarification only when necessary for an irreversible action, a material product decision, an unavailable credential, a legal requirement, or a security-sensitive ambiguity.

Do not silently substitute another framework for Flutter.

Do not introduce arbitrary architectural changes that contradict the product requirements.

Do not unnecessarily install packages or create abstractions before they are needed.

Do not perform unauthorized deployments, paid infrastructure provisioning, production database changes, live financial transactions, or public application publication.

If execution limits prevent completion in one session:

- Preserve the working repository state.
- Keep the current implementation runnable.
- Update the implementation tracker.
- Record completed features.
- Record incomplete features.
- Record test results.
- Record unresolved defects.
- Record security concerns.
- Record external integration blockers.
- Record the exact next implementation task.

Subsequent implementation sessions must resume from the documented state rather than repeatedly recreating the project foundation.

Never claim completion of functionality that has not been implemented and verified.

---

# 42. FINAL PRODUCT QUALITY EXPECTATION

The final product must feel like a mature, ultra-premium, world-class commercial School Management SaaS platform that institutions can confidently purchase, customize, deploy, and operate.

It must be:

- Fully functional.
- Highly professional.
- Mobile-first.
- Built using Flutter and Dart.
- Native-quality on Android and iOS.
- Fully reusable.
- Multi-tenant.
- White-label.
- Dynamically configurable.
- Permission-driven.
- Role-based.
- Secure by design.
- Privacy-preserving.
- Scalable.
- Modular.
- Maintainable.
- Extensible.
- Accessible.
- Localization-ready.
- Observable.
- Testable.
- Production-oriented.

A new school must be onboarded primarily through configuration, not source-code changes.

A new custom role must be introduced through authorized permissions and resource scopes, not hardcoded role comparisons.

A new school brand must be introduced through validated theme configuration.

A new supported form must be introduced through the dynamic form builder.

A new supported approval process must be introduced through the workflow engine.

A new supported academic policy must be introduced through business configuration.

A new integration provider must be introduced through a controlled adapter.

A guardian must be able to manage multiple authorized children and school memberships through the same Flutter application.

A teacher must be able to perform essential operations efficiently, including supported offline workflows.

A school administrator must be able to manage institutional requirements without involving developers for ordinary configuration changes.

Prioritize product quality, security, usability, maintainability, scalability, and long-term commercial success over producing the fastest possible demonstration.

Begin immediately by inspecting the repository or initializing a new project.

Establish the architecture, implementation tracker, Flutter design system, backend foundation, multi-tenancy, authentication, dynamic RBAC, and configuration engine.

Then implement the first complete functional end-to-end workflow.

Continue systematically through the implementation roadmap, ensuring every completed feature is functional, secure, tested, documented, and integrated into the overall platform.

BUILD THE ACTUAL PRODUCT.

DO NOT STOP AFTER GENERATING THE PLAN.

DELIVER THE HIGHEST-QUALITY WORKING SCHOOL MANAGEMENT SAAS ECOSYSTEM POSSIBLE.
