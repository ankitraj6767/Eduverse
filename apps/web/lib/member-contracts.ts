import { z } from 'zod';

export const schoolMemberSubject = z.string().min(1).max(255).refine((subject) => subject.trim().length > 0 && !/[\x00-\x1F\x7F]/.test(subject));
export const schoolMemberSchema = z.object({ subject: schoolMemberSubject });
export const MEMBER_PAGE_SIZE = 24;
