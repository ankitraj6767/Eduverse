package com.eduverse;

import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

class SportsTeamCatalogueInputTest {
    @Test void normalizedTeamKeepsDistinctCanonicalFields() {
        assertEquals(new SportsTeamCatalogueInput.Team("CEDAR_02","Café & Cricket (A)"),
            SportsTeamCatalogueInput.team(" cedar_02 "," Cafe\u0301 & Cricket (A) "));
        assertEquals("INDIA",SportsTeamCatalogueInput.team("india","कबड्डी").code());
        assertEquals(32,SportsTeamCatalogueInput.team("a".repeat(32),"a".repeat(100)).code().length());
        assertEquals(100,SportsTeamCatalogueInput.team("A","a".repeat(100)).label().length());
    }

    @Test void invalidLabelsDoNotBecomeUnreviewedOrOversizeCatalogueRows() {
        for (var code : List.of("", "ß", "_TEAM", "TEAM 1", "a".repeat(33)," ".repeat(65)))
            assertThrows(IllegalArgumentException.class,()->SportsTeamCatalogueInput.team(code,"Team"));
        for (var label : List.of("", "<b>Team</b>", "Team\nTwo", "Team\u202eTwo", "Team 🏈","— & ()",
            "a".repeat(101)," ".repeat(301)))
            assertThrows(IllegalArgumentException.class,()->SportsTeamCatalogueInput.team("TEAM",label));
    }

    @Test void boundingTheExactPageDoesNotCoerceOrTruncateTheCursor() {
        String cursor = "abcd1234-0000-4000-8000-000000000001";
        assertEquals(new SportsTeamCatalogueInput.Page(25,null),SportsTeamCatalogueInput.page(Map.of()));
        assertEquals(new SportsTeamCatalogueInput.Page(1,UUID.fromString(cursor)),
            SportsTeamCatalogueInput.page(Map.of("limit",List.of("1"),"after",List.of(cursor))));
        for (var invalid : List.of("", "0", "-1", "26", "01", "+1", " 1", "1.0", "1,2", "99999999999"))
            assertThrows(IllegalArgumentException.class,()->SportsTeamCatalogueInput.page(Map.of("limit",List.of(invalid))));
        for (var invalid : List.of("", "1-1-1-1-1",cursor.toUpperCase(Locale.ROOT)," "+cursor))
            assertThrows(IllegalArgumentException.class,()->SportsTeamCatalogueInput.page(Map.of("after",List.of(invalid))));
        assertThrows(IllegalArgumentException.class,()->SportsTeamCatalogueInput.page(Map.of("limit",List.of("1","2"))));
        assertThrows(IllegalArgumentException.class,()->SportsTeamCatalogueInput.page(Map.of("after",List.of(cursor,cursor))));
        assertThrows(IllegalArgumentException.class,()->SportsTeamCatalogueInput.page(Map.of("school",List.of(cursor))));
    }
}
