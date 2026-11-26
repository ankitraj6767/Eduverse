# Testing

The API integration suite requires a disposable PostgreSQL database and two accounts: a migration owner and the non-owner `edu_app` role. Supply the environment variables in the README, set `EDU_RUN_PG_TESTS=true`, then run `mvn -B -f apps/api/pom.xml verify`. The tests exercise HTTP routing, real Flyway migrations, permissions, duplicates, cross-school denials and RLS. The authenticated test principal is injected with Spring Security MockMvc; a real OIDC login flow is a separate acceptance test.
