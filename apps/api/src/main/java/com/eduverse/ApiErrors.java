package com.eduverse;

import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.HandlerMethodValidationException;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.server.ResponseStatusException;

@RestControllerAdvice
class ApiErrors {
    @ExceptionHandler({MethodArgumentNotValidException.class,
        HandlerMethodValidationException.class, HttpMessageNotReadableException.class,
        MissingServletRequestParameterException.class, MethodArgumentTypeMismatchException.class})
    ProblemDetail invalidRequest(Exception ignored) {
        // Do not echo student-supplied field values or log the parsed request.
        return ProblemDetail.forStatusAndDetail(HttpStatus.BAD_REQUEST, "Check the request fields.");
    }

    @ExceptionHandler(ResponseStatusException.class)
    ProblemDetail rejected(ResponseStatusException error) {
        // Preserve HTTP semantics without exposing internal detail or invoking the /error dispatch.
        return ProblemDetail.forStatus(error.getStatusCode());
    }
}
