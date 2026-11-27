import type {SurveyDraft} from '../../../../lib/staff-survey-admin-contracts';

export function SurveyQuestions({draft}:{draft:SurveyDraft}){
  return <ol>{draft.questions.map((question,index)=><li key={index}>
    <p><strong>{question.prompt}</strong></p>
    <ol>{question.choices.map((choice,position)=><li key={position}>{choice}</li>)}</ol>
  </li>)}</ol>;
}
