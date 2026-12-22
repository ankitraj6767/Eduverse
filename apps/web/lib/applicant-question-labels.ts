type QuestionLabel = {label:string;required:boolean};
const spoken = (label:string)=>label.normalize('NFC').trim().replace(/\s+/gu,' ').toLowerCase();

// Distinct question keys may carry the same visible wording. Number the
// whole set when necessary to make the native labels unique in form order.
export function applicantQuestionLabels(questions:readonly QuestionLabel[]):string[] {
  const visible=questions.map(({label,required})=>label+(required?' (required)':''));
  const numbered=new Set(questions.map(({label})=>spoken(label))).size<questions.length||
    new Set(visible.map(spoken)).size<questions.length;
  return numbered?visible.map((label,index)=>'Question '+(index+1)+': '+label):visible;
}
