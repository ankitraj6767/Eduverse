package com.eduverse;

import static com.eduverse.AdmissionExactStorageContract.*;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;

final class AdmissionExactStorageContractTest {
    private static final Scope SCOPE=new Scope(uuid(10),uuid(20),uuid(30));
    private static final String KEY="staging/"+uuid(40),PDF="application/pdf",PNG="image/png";
    private static final Version V1=new Version(KEY,"version-A"),V2=new Version(KEY,"version-B");
    // Deliberately fabricated magic-only placeholders, never applicant uploads.
    private static final byte[] FIRST="%PDF-synthetic-A".getBytes(StandardCharsets.US_ASCII);
    private static final byte[] NEXT="%PDF-synthetic-B".getBytes(StandardCharsets.US_ASCII);
    private static final Binding FIRST_BIND=bind(V1,FIRST,PDF);

    @Test void bothImmutableVersionsStayIndependentlyReadableAfterReplacingTheSameKey() throws IOException {
        verifyReplaceWithoutRebind(new InMemoryVersions());
    }

    /** Reusable test against a separately approved synthetic provider namespace. */
    static void verifyReplaceWithoutRebind(VersionFixture adapter) throws IOException {
        byte[] request=FIRST.clone();
        Version first=adapter.createFixtureVersion(SCOPE,KEY,PDF,request);
        Arrays.fill(request,(byte)0); // Adapter may not retain caller-mutable bytes.
        var before=bind(first,FIRST,PDF);
        assertArrayEquals(FIRST,verify(SCOPE,before,adapter).bytes());

        Version second=adapter.createFixtureVersion(SCOPE,KEY,PDF,NEXT.clone());
        assertEquals(KEY,first.key());
        assertEquals(KEY,second.key());
        assertNotEquals(first.id(),second.id(), "same key must receive separate immutable versions");

        var prior=verify(SCOPE,before,adapter);
        var after=verify(SCOPE,bind(second,NEXT,PDF),adapter);
        assertArrayEquals(FIRST,prior.bytes());
        assertArrayEquals(NEXT,after.bytes());
        assertNotEquals(prior.binding().sha256(),after.binding().sha256());
        assertEquals(new BindDocument(KEY,first.id(),digest(FIRST),(long)FIRST.length),prior.metadataForExistingIntake());
        assertEquals(new BindDocument(KEY,second.id(),digest(NEXT),(long)NEXT.length),after.metadataForExistingIntake());
        prior.bytes()[0]=0;
        assertArrayEquals(FIRST,prior.bytes(), "verified bytes are not externally mutable");
    }

    interface VersionFixture extends ExactVersionReader {
        Version createFixtureVersion(Scope scope,String key,String mediaType,byte[] synthetic) throws IOException;
    }

    @Test void rejectsEachDifferentTenantCaseOrDocumentWithoutOpeningAnyProviderBytes() {
        for(var different:List.of(new Scope(uuid(11),SCOPE.caseId(),SCOPE.document()),
                new Scope(SCOPE.school(),uuid(21),SCOPE.document()),new Scope(SCOPE.school(),SCOPE.caseId(),uuid(31)))) {
            assertThrows(Unverified.class,()->verify(different,FIRST_BIND,(scope,ref)->{
                throw new AssertionError("different binding scope must perform no provider request");
            }));
        }
    }

    @Test void noLatestFallbackIfAnExactVersionIsUnavailable() {
        var requests=new ArrayList<Version>();
        assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->{
            requests.add(ref); throw new IOException("synthetic exact version absent");
        }));
        assertEquals(List.of(V1),requests);
    }

    @Test void refusesDifferentReturnedKeyVersionOrScopeBeforeReadingBytes() {
        for(var actual:List.of(V2,new Version(KEY,"version-a"),new Version("staging/"+uuid(41),V1.id()))) {
            var input=new Tracking(FIRST);
            assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(scope,actual,FIRST.length,PDF,input)));
            assertEquals(0,input.bytesRead);
            assertTrue(input.closed);
        }
        var input=new Tracking(FIRST);
        var foreign=new Scope(SCOPE.school(),uuid(21),SCOPE.document());
        assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(foreign,ref,FIRST.length,PDF,input)));
        assertEquals(0,input.bytesRead);
        assertTrue(input.closed);
    }

    @Test void matchingProviderMetadataNeverSubstitutesForDigestAndExactContent() throws IOException {
        var latest=new Tracking(NEXT); // Same declared media type and length, different bytes.
        assertEquals(FIRST.length,NEXT.length);
        assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(scope,ref,FIRST.length,PDF,latest)));
        assertEquals(NEXT.length,latest.bytesRead);
        assertTrue(latest.closed);
        var exact=new Tracking(FIRST);
        assertArrayEquals(FIRST,verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(scope,ref,FIRST.length,PDF,exact)).bytes());
        assertTrue(exact.closed);
    }

    @Test void declaredLengthAndMimeAreCheckedBeforeReadingAndIncomingBytesAreBounded() {
        var mismatched=new Tracking(FIRST);
        assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(scope,ref,FIRST.length+1,PDF,mismatched)));
        assertEquals(0,mismatched.bytesRead);
        assertTrue(mismatched.closed);

        var wrongMedia=new Tracking(FIRST);
        assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(scope,ref,FIRST.length,PNG,wrongMedia)));
        assertEquals(0,wrongMedia.bytesRead);
        assertTrue(wrongMedia.closed);

        var longBody=new Tracking(Arrays.copyOf(FIRST,FIRST.length+64));
        assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(scope,ref,FIRST.length,PDF,longBody)));
        assertEquals(FIRST.length+1,longBody.bytesRead, "read at most expected size plus one byte");
        assertTrue(longBody.closed);

        var shortBody=new Tracking(Arrays.copyOf(FIRST,FIRST.length-1));
        assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(scope,ref,FIRST.length,PDF,shortBody)));
        assertEquals(FIRST.length-1,shortBody.bytesRead);
        assertTrue(shortBody.closed);
    }

    @Test void permittedHeaderIsIndependentOfMatchingClaimedMediaAndDigest() {
        byte[] notPng="ordinary synthetic text".getBytes(StandardCharsets.US_ASCII);
        var input=new Tracking(notPng);
        var claimsPng=bind(V1,notPng,PNG);
        assertThrows(Unverified.class,()->verify(SCOPE,claimsPng,(scope,ref)->new Body(scope,ref,notPng.length,PNG,input)));
        assertTrue(input.closed);
    }

    @Test void emptyOrExcessiveBindingsAreRejectedWithoutAnAdapterAndFailuresReturnNoPayload() {
        assertThrows(IllegalArgumentException.class,()->new Binding(SCOPE,V1,digest(FIRST),0,PDF));
        assertThrows(IllegalArgumentException.class,()->new Binding(SCOPE,V1,digest(FIRST),AdmissionContentService.LIMIT+1L,PDF));
        var badStream=new Tracking(FIRST) {
            @Override public int read(byte[] bytes,int at,int count) throws IOException {
                throw new IOException("synthetic read failure; not part of the receipt");
            }
        };
        var read=assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(scope,ref,FIRST.length,PDF,badStream)));
        assertEquals("Exact document version could not be verified",read.getMessage());
        assertTrue(badStream.closed);
        var badClose=new Tracking(FIRST) {
            @Override public void close() throws IOException {
                super.close(); throw new IOException("synthetic close failure");
            }
        };
        assertThrows(Unverified.class,()->verify(SCOPE,FIRST_BIND,(scope,ref)->new Body(scope,ref,FIRST.length,PDF,badClose)));
    }

    private static class Tracking extends InputStream {
        final ByteArrayInputStream bytes;
        int bytesRead;
        boolean closed;
        Tracking(byte[] values) { bytes=new ByteArrayInputStream(values); }
        @Override public int read() throws IOException { int value=bytes.read(); if(value>=0)bytesRead++;return value; }
        @Override public int read(byte[] buffer,int offset,int length) throws IOException {
            int count=bytes.read(buffer,offset,length);
            if(count>0)bytesRead+=count;
            return count;
        }
        @Override public void close() throws IOException { closed=true; bytes.close(); }
    }

    private static final class InMemoryVersions implements VersionFixture {
        record Identity(Scope scope,Version version) {}
        record Saved(byte[] bytes,String media) {}
        final Map<Identity,Saved> objects=new HashMap<>();

        @Override public Version createFixtureVersion(Scope scope,String key,String media,byte[] synthetic) {
            var version=new Version(key,"fixture-"+(objects.size()+1));
            objects.put(new Identity(scope,version),new Saved(synthetic.clone(),media));
            return version;
        }

        @Override public Body openExact(Scope scope,Version version) throws IOException {
            var result=objects.get(new Identity(scope,version));
            if(result==null)throw new IOException("synthetic exact object version absent");
            return new Body(scope,version,result.bytes().length,result.media(),new Tracking(result.bytes()));
        }
    }

    private static Binding bind(Version version,byte[] bytes,String mediaType) {
        return new Binding(SCOPE,version,digest(bytes),bytes.length,mediaType);
    }
    private static UUID uuid(long id) { return new UUID(0,id); }
}
