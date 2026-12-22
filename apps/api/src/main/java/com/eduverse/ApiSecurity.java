package com.eduverse;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;

@Configuration
class ApiSecurity {
    @Value("${eduverse.website.custom-pages.enabled:false}") private boolean customPagesEnabled;
    @Value("${eduverse.website.custom-pages.public-enabled:false}") private boolean customPagesPublicEnabled;
    @Bean
    SecurityFilterChain api(HttpSecurity http) throws Exception {
        return http
            // No ambient authentication: the API accepts bearer tokens only.
            .csrf(csrf -> csrf.disable())
            .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .authorizeHttpRequests(a -> {
                a.requestMatchers(HttpMethod.GET, "/actuator/health", "/api/v1/public/schools/*",
                    "/api/v1/public/schools/*/homepage", "/api/v1/public/schools/*/academic-programs", "/api/v1/public/schools/*/admission-forms", "/api/v1/public/schools/*/admission-forms/*").permitAll();
                // No anonymous wildcard expansion. This exact generic page
                // GET is absent from public authorization while either flag is off.
                if(customPagesEnabled&&customPagesPublicEnabled)
                    a.requestMatchers(HttpMethod.GET,"/api/v1/public/schools/*/pages/*").permitAll();
                a.requestMatchers("/api/v1/**").authenticated().anyRequest().denyAll();
            })
            .oauth2ResourceServer(s -> s.jwt(Customizer.withDefaults()))
            .build();
    }
}
