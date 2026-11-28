package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.json.JsonMapper;
import java.util.Map;
import org.junit.jupiter.api.Test;

final class PublicApplicationInputContractTest {
    private static final ObjectMapper JSON = new ObjectMapper();

    @Test void preservesReviewedMultilingualNamesAndExactPublishedStringAnswers() throws Exception {
        var form = JSON.readValue("""
            {"answers":{"program":"ଦିବା","label":"1"},"applicantName":"தமிழ் বাংলা"}
            """, PublicApplication.class);
        assertEquals("தமிழ் বাংলা",form.applicantName());
        assertEquals(Map.of("program","ଦିବା","label","1"),form.answers());
    }

    @Test void optionalAnswersAndConfiguredUnknownFieldHandlingAreUnchanged() throws Exception {
        var json = JsonMapper.builder().disable(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES).build();
        var body = json.readValue("""
            {"applicantName":"Synthetic applicant","answers":{},"unknownClientExtension":[]}
            """, PublicApplication.class);
        assertEquals(Map.of(),body.answers());
        assertEquals("Synthetic applicant",body.applicantName());
    }

    @Test void repeatedNameOrAnswersCannotReplaceReviewedValues() {
        for(var body: new String[]{
                "{\"applicantName\":\"Original\",\"applicantName\":\"Other\",\"answers\":{}}",
                "{\"applicantName\":\"Original\",\"answers\":{},\"answers\":{\"program\":\"Day\"}}"}) {
            assertThrows(JsonProcessingException.class,()->JSON.readValue(body,PublicApplication.class));
        }
    }

    @Test void sameQuestionCannotBeSelectedTwiceInRawInput() {
        assertThrows(JsonProcessingException.class,()->JSON.readValue("""
            {"applicantName":"Synthetic applicant","answers":{"program":"Day","program":"Evening"}}
            """,PublicApplication.class));
    }

    @Test void JSONNumbersAndBooleansCannotSilentlyBecomeChoiceTextOrName() {
        for(var body: new String[]{
                "{\"applicantName\":true,\"answers\":{}}",
                "{\"applicantName\":\"Synthetic applicant\",\"answers\":{\"scale\":1}}",
                "{\"applicantName\":\"Synthetic applicant\",\"answers\":{\"program\":true}}"}) {
            assertThrows(JsonProcessingException.class,()->JSON.readValue(body,PublicApplication.class));
        }
    }
}
