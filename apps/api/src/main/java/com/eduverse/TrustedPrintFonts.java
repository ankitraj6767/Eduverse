package com.eduverse;

import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

final class TrustedPrintFonts {
    record Face(String alias,String fileStem,Character.UnicodeScript script,boolean required) {}
    static final List<Face> FACES=List.of(
        new Face("EduSans","NotoSans",Character.UnicodeScript.LATIN,true),
        new Face("EduDevanagari","NotoSansDevanagari",Character.UnicodeScript.DEVANAGARI,true),
        new Face("EduBengali","NotoSansBengali",Character.UnicodeScript.BENGALI,false),
        new Face("EduTamil","NotoSansTamil",Character.UnicodeScript.TAMIL,false),
        new Face("EduTelugu","NotoSansTelugu",Character.UnicodeScript.TELUGU,false),
        new Face("EduKannada","NotoSansKannada",Character.UnicodeScript.KANNADA,false),
        new Face("EduMalayalam","NotoSansMalayalam",Character.UnicodeScript.MALAYALAM,false),
        new Face("EduGujarati","NotoSansGujarati",Character.UnicodeScript.GUJARATI,false),
        new Face("EduGurmukhi","NotoSansGurmukhi",Character.UnicodeScript.GURMUKHI,false),
        new Face("EduOdia","NotoSansOriya",Character.UnicodeScript.ORIYA,false)
    );
    static final List<String> WEIGHTS=List.of("Regular","Bold");

    static String file(Face face,String weight) { return face.fileStem()+"-"+weight+".ttf"; }

    static String alias(int codePoint) {
        var script=Character.UnicodeScript.of(codePoint);
        if(script==Character.UnicodeScript.LATIN) return null;
        for(Face face:FACES) if(face.script()==script) return face.alias();
        return null;
    }

    static List<Face> available(Path directory) {
        var result=new ArrayList<Face>();
        for(Face face:FACES) {
            boolean present=WEIGHTS.stream().map(weight->directory.resolve(file(face,weight))).allMatch(path->
                Files.isRegularFile(path,LinkOption.NOFOLLOW_LINKS)&&Files.isReadable(path));
            if(present) result.add(face);
            else if(face.required()) throw new IllegalStateException("Print renderer requires the trusted local Latin and Devanagari Noto font pairs");
        }
        return List.copyOf(result);
    }
    private TrustedPrintFonts() {}
}
