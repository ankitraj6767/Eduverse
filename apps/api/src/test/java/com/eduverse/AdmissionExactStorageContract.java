package com.eduverse;

import java.io.IOException;
import java.io.InputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Objects;
import java.util.UUID;

/**
 * Offline test contract for a future storage adapter. Not an application
 * service, provider selector, scanner, authorization rule or release decision.
 */
final class AdmissionExactStorageContract {
    private AdmissionExactStorageContract() {}

    record Scope(UUID school,UUID caseId,UUID document) {
        Scope { Objects.requireNonNull(school); Objects.requireNonNull(caseId); Objects.requireNonNull(document); }
    }
    record Version(String key,String id) {
        Version {
            if(key==null||!key.matches("staging/[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}")||
                id==null||id.isBlank()||id.length()>256)throw new IllegalArgumentException("Invalid storage locator");
        }
    }
    record Binding(Scope scope,Version version,String sha256,long size,String mediaType) {
        Binding {
            Objects.requireNonNull(scope); Objects.requireNonNull(version);
            if(sha256==null||!sha256.matches("[a-f0-9]{64}")||size<1||size>AdmissionContentService.LIMIT||
                !AdmissionContentService.supported(mediaType))throw new IllegalArgumentException("Invalid custody binding");
        }
    }
    record Body(Scope scope,Version version,long declaredSize,String mediaType,InputStream stream) implements AutoCloseable {
        Body { Objects.requireNonNull(stream); }
        @Override public void close() throws IOException { stream.close(); }
    }

    @FunctionalInterface
    interface ExactVersionReader {
        Body openExact(Scope scope,Version locator) throws IOException;
    }

    record Verified(Binding binding,byte[] bytes) {
        Verified { bytes=bytes.clone(); }
        @Override public byte[] bytes() { return bytes.clone(); }
        BindDocument metadataForExistingIntake() {
            return new BindDocument(binding.version().key(),binding.version().id(),binding.sha256(),binding.size());
        }
    }

    static final class Unverified extends IOException {
        Unverified() { super("Exact document version could not be verified"); }
    }

    /** Returns an all-or-nothing verified buffer. No key-only read or alternate version retry. */
    static Verified verify(Scope actual,Binding expected,ExactVersionReader reader) throws Unverified {
        if(!expected.scope().equals(actual))throw new Unverified();
        try(Body source=reader.openExact(actual,expected.version())) {
            if(source==null||!actual.equals(source.scope())||!expected.version().equals(source.version())
                ||expected.size()!=source.declaredSize()||!expected.mediaType().equals(source.mediaType()))throw new Unverified();
            byte[] bytes=source.stream().readNBytes(Math.toIntExact(expected.size()+1));
            if(bytes.length!=expected.size()||!expected.sha256().equals(digest(bytes))
                ||!hasSupportedHeader(expected.mediaType(),bytes))throw new Unverified();
            return new Verified(expected,bytes);
        } catch(IOException unverified) {
            // The contract never returns partial bytes, alternate versions or raw provider diagnostics.
            throw new Unverified();
        }
    }

    static String digest(byte[] bytes) {
        try { return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes)); }
        catch(NoSuchAlgorithmException impossible) { throw new IllegalStateException("SHA-256 required",impossible); }
    }

    // Header matching agrees with the current synthetic upload contract. It
    // is not format parsing and must never count as a malware scan.
    private static boolean hasSupportedHeader(String mediaType,byte[] bytes) {
        return switch(mediaType) {
            case "application/pdf" -> startsWith(bytes,0x25,0x50,0x44,0x46,0x2d);
            case "image/png" -> startsWith(bytes,0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a);
            case "image/jpeg" -> startsWith(bytes,0xff,0xd8,0xff);
            default -> false;
        };
    }
    private static boolean startsWith(byte[] bytes,int... header) {
        if(bytes.length<header.length)return false;
        for(int i=0;i<header.length;i++)if((bytes[i]&255)!=header[i])return false;
        return true;
    }
}
