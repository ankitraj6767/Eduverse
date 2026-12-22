# Signed combined transport and campus scope (Scenario C/H)

This is an opt-in proposal for a genuine Keycloak bearer-filter rehearsal of
the separately verified `CombinedTransportCampusScopeTest`. It does not
modify or run the historical signed school profiles or transport-only
fixtures. It retains their exact reviewed synthetic subject mapping. It
does not add a campus-to-route relationship, grant authority, medical
records, physical pickup/custody, navigation or device behavior.

A separate independently reviewed future hosted lane must pin the exact
source commit, API tree, this launcher and its retained fixture/test pins.
Provide a verified pristine Keycloak 26.8.2 release extraction, Java 21,
Maven 3.9+, and an independently fresh private prewarmed Maven dependency
repository. The approved isolated lane must supply its own newly created
PostgreSQL 17.12 loopback instance and empty `eduverse_test` database,
initialized with the retained `infra/postgres/01-role.sh`. Do not point
this at any shared, real or populated database. The migration owner and
runtime role passwords must be exclusively disposable synthetic ones;
never pass them on the command line or save logs. The caller is responsible
for guaranteed teardown of the exact disposable database instance and
volume on all outcomes; a private Keycloak cleanup message does not
qualify this external cleanup.

```sh
EDUVERSE_RUN_COMBINED_SCOPE_SIGNED=1 \
  python3 -B -I scripts/qa/run-signed-combined-scope.py \
  FULL_REVIEWED_COMMIT FULL_REVIEWED_API_TREE \
  "$REVIEWED_KEYCLOAK_DIRECTORY" "$PRIVATE_PREWARMED_MAVEN_CACHE"
```

The launcher fails closed on wrong source, altered retained pins, wrong
DB roles/version or nonempty database. It freezes the approved API tree
into private scratch and copies the reviewed release locally. It starts
a new loopback-only Keycloak, mints fresh private synthetic bearers with
the fixed four subjects and audience, verifies local issuer/identity
claims (the actual Spring security filter independently verifies
signatures), and runs only the previously qualified native test in
signed mode. The test checks both exact route and campus grant scopes for
the same actor, independently revokes each and verifies the other remains
available against unchanged peer data, then asserts the exact native
audit events and persisted state using the owner. Only one fresh
unskipped required test, owner assertions and successful process/private
scratch cleanup qualify. No raw JWT, password, log or Surefire report is
uploaded.

The checked-in source is not a hosted result. Even an actual successful
signed native run will not establish device login, release navigation,
medical scope, transport safety, deployment or all of Scenario C/H.
