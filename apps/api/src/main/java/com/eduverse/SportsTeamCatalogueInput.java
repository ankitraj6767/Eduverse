package com.eduverse;

import java.text.Normalizer;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import java.util.regex.Pattern;

/** Pure validation shared by the ordinary HTTP controller and validation tests. */
final class SportsTeamCatalogueInput {
    static final int MAX_PAGE = 25;
    private static final Pattern CODE = Pattern.compile("[A-Za-z0-9][A-Za-z0-9_-]{0,31}");
    private static final Pattern LABEL = Pattern.compile("[\\p{L}\\p{M}\\p{N} .,'’()&_–—-]+");
    private static final Pattern UUID_TEXT = Pattern.compile("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}");
    private SportsTeamCatalogueInput() {}

    record Page(int limit, UUID after) {}
    record Team(String code, String label) {}

    static Page page(Map<String,List<String>> params) {
        for (var name : params.keySet()) {
            if (!name.equals("limit") && !name.equals("after")) throw invalid();
        }
        String pageLimit = single(params,"limit");
        if (pageLimit != null && !pageLimit.matches("(?:[1-9]|1[0-9]|2[0-5])")) throw invalid();
        String after = single(params,"after");
        if (after != null && !UUID_TEXT.matcher(after).matches()) throw invalid();
        return new Page(pageLimit == null ? MAX_PAGE : Integer.parseInt(pageLimit),
            after == null ? null : UUID.fromString(after));
    }

    static Team team(String rawCode, String rawLabel) {
        if (rawCode == null || rawLabel == null || rawCode.length() > 64 || rawLabel.length() > 300) throw invalid();
        String code = rawCode.strip();
        String label = Normalizer.normalize(rawLabel.strip(),Normalizer.Form.NFC);
        if (!CODE.matcher(code).matches() || label.codePointCount(0,label.length()) > 100 ||
            !LABEL.matcher(label).matches() || label.codePoints().noneMatch(Character::isLetterOrDigit)) throw invalid();
        return new Team(code.toUpperCase(Locale.ROOT),label);
    }

    private static String single(Map<String,List<String>> params, String key) {
        if (!params.containsKey(key)) return null;
        var values = params.get(key);
        if (values == null || values.size() != 1 || values.getFirst() == null) throw invalid();
        return values.getFirst();
    }

    private static IllegalArgumentException invalid() { return new IllegalArgumentException("Invalid sports team catalogue input"); }
}
