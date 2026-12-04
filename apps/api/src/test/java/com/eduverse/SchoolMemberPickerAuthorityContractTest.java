package com.eduverse;

import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

import static org.junit.jupiter.api.Assertions.*;

class SchoolMemberPickerAuthorityContractTest {
    private static final UUID SCHOOL=UUID.fromString("a84b0000-0000-4000-8000-000000000001");
    private static final String PICKER="synthetic-picker-actor", AFTER="synthetic-picker-cursor",
        GRANT="schools.roles.manage";
    private static final List<MemberIdentity> SYNTHETIC=List.of(new MemberIdentity("synthetic-picker-row"));

    @Test void currentGrantMustStillHoldBeforeDeliveringTheBoundedPage(){
        var fixture=new Fixture(true,true);
        assertEquals(SYNTHETIC,fixture.read());
        assertEquals(List.of("grant","page","grant"),fixture.observations);
    }

    @Test void unavailableGrantNeverDeliversThePage(){
        var early=new Fixture(false,false);
        assertEquals(HttpStatus.FORBIDDEN,assertThrows(ResponseStatusException.class,early::read).getStatusCode());
        assertEquals(List.of("grant"),early.observations);

        var finalProof=new Fixture(true,false);
        assertEquals(HttpStatus.FORBIDDEN,assertThrows(ResponseStatusException.class,finalProof::read).getStatusCode());
        assertEquals(List.of("grant","page","grant"),finalProof.observations);
    }

    private static final class Fixture {
        final ArrayList<String> observations=new ArrayList<>();
        final SchoolMemberService members;
        Fixture(boolean first,boolean last){
            JdbcClient db=this::statement;
            var schools=new SchoolService(db){
                @Override void require(String actor,UUID school,String permission){
                    assertEquals(PICKER,actor);
                    assertEquals(SCHOOL,school);
                    assertEquals(GRANT,permission);
                    observations.add("grant");
                    if(!(observations.size()==1?first:last))throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                }
            };
            members=new SchoolMemberService(db,schools);
        }

        List<MemberIdentity> read(){return members.list(PICKER,SCHOOL,1,AFTER);}

        JdbcClient.StatementSpec statement(String sql){
            assertTrue(sql.contains("school_id=:school and active and subject>:after"));
            assertTrue(sql.contains("order by subject limit :limit"));
            var bound=new HashMap<String,Object>();
            return JdbcClient.StatementSpec.class.cast(Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{JdbcClient.StatementSpec.class},(proxy,method,args)->switch(method.getName()){
                    case "param" -> {bound.put((String)args[0],args[1]);yield proxy;}
                    case "query" -> {
                        assertEquals(MemberIdentity.class,args[0]);
                        assertEquals(Map.of("school",SCHOOL,"after",AFTER,"limit",1),bound);
                        yield Proxy.newProxyInstance(getClass().getClassLoader(),new Class<?>[]{JdbcClient.MappedQuerySpec.class},
                            (ignored,resultMethod,resultArgs)->{
                                assertEquals("list",resultMethod.getName());
                                observations.add("page");
                                return SYNTHETIC;
                            });
                    }
                    default -> throw new AssertionError("Unexpected picker operation: "+method.getName());
                }));
        }
    }
}
