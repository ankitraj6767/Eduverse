import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {staffQuizCourseContext} from '../../../../../../lib/staff-quiz-api';
import {QUIZZES_MANAGE,type StaffQuizCourseScope} from '../../../../../../lib/staff-quiz-contracts';

export async function exactQuizCourse(scope:StaffQuizCourseScope){
  const access=await signedSchool(scope.schoolId);
  if(!access.school.permissions.includes(QUIZZES_MANAGE))notFound();
  const context=await academicView(staffQuizCourseContext(access.token,scope));
  return {...access,context,audience:context.classLabel+' · Section '+context.section+' · '+context.yearLabel};
}
