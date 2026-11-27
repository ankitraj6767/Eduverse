import 'server-only';

import { response } from './api';
import { slugSchema } from './contracts';
import { publicSchoolHomepage } from './school-homepage-contracts';

export async function publishedHomepage(slug: string) {
  const expectedSlug = slugSchema.parse(slug);
  const path = '/api/v1/public/schools/' + encodeURIComponent(expectedSlug) + '/homepage';
  const homepage = publicSchoolHomepage.parse(await (await response(path)).json());
  if (homepage.slug !== expectedSlug) throw new Error('Unexpected public school homepage.');
  return homepage.blocks;
}
