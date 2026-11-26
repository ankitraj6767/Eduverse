import { z } from 'zod';

const label = z.string().trim().min(1).max(100);
const key = z.string().regex(/^[a-z][a-z0-9-]{0,23}$/);
export const stageOutcomes = ['OPEN', 'ADMITTED', 'REJECTED', 'WITHDRAWN'] as const;
const stages = z.array(z.object({ key, label, entryPoint: z.boolean(), outcome: z.enum(stageOutcomes) })).min(2).max(24);
const transitions = z.array(z.object({ fromStage: key, toStage: key })).min(1).max(96);
export const pipelineDraftSchema = z.object({ label, stages, transitions });
export type PipelineDraft = z.output<typeof pipelineDraftSchema>;

function visit(seeds: string[], graph: Map<string, Set<string>>) {
  const seen = new Set<string>();
  const queue = [...seeds];
  for (let i = 0; i < queue.length; i++) {
    if (seen.has(queue[i])) continue;
    seen.add(queue[i]);
    for (const next of graph.get(queue[i]) ?? []) queue.push(next);
  }
  return seen;
}

export function validatePipeline(input: unknown): { draft: PipelineDraft } | { errors: string[] } {
  const parsed = pipelineDraftSchema.safeParse(input);
  if (!parsed.success) {
    const errors = new Set<string>();
    for (const issue of parsed.error.issues) {
      const [part, index, property] = issue.path;
      if (part === 'label') errors.add('Enter a pipeline name of up to 100 characters.');
      else if (part === 'stages' && typeof index === 'number') {
        errors.add(property === 'key'
          ? 'Stage ' + (index + 1) + ' needs a key: start with a lowercase letter, then use lowercase letters, numbers or hyphens (maximum 24).'
          : 'Complete the name and outcome for stage ' + (index + 1) + '.');
      } else if (part === 'transitions' && typeof index === 'number') errors.add('Choose both stages for transition ' + (index + 1) + '.');
      else if (part === 'stages') errors.add('Add between 2 and 24 stages.');
      else if (part === 'transitions') errors.add('Add between 1 and 96 transitions.');
      else errors.add('Check the pipeline inputs.');
    }
    return { errors: [...errors] };
  }
  const draft = parsed.data;
  const stages = new Map(draft.stages.map((item) => [item.key, item]));
  const endpoints = draft.stages.filter((stage) => stage.outcome !== 'OPEN').map((stage) => stage.key);
  const entry = draft.stages.filter((stage) => stage.entryPoint);
  const errors = new Set<string>();
  if (stages.size !== draft.stages.length) errors.add('Each stage must have a unique key.');
  if (entry.length !== 1 || entry[0].outcome !== 'OPEN') errors.add('Choose exactly one in-progress stage as the entry point.');
  if (!endpoints.length) errors.add('Add at least one final outcome: approved, rejected or withdrawn.');
  const forward = new Map<string, Set<string>>();
  const backward = new Map<string, Set<string>>();
  for (const [index, { fromStage, toStage }] of draft.transitions.entries()) {
    if (!stages.has(fromStage) || !stages.has(toStage)) errors.add('Transition ' + (index + 1) + ' must connect two existing stages.');
    else if (fromStage === toStage) errors.add('Transition ' + (index + 1) + ' cannot point to the same stage.');
    else if (stages.get(fromStage)?.outcome !== 'OPEN') errors.add('Transition ' + (index + 1) + ' cannot leave a final outcome.');
    else {
      if (!forward.has(fromStage)) forward.set(fromStage, new Set());
      if (!backward.has(toStage)) backward.set(toStage, new Set());
      if (forward.get(fromStage)!.has(toStage)) errors.add('Transition ' + (index + 1) + ' is a duplicate.');
      forward.get(fromStage)!.add(toStage);
      backward.get(toStage)!.add(fromStage);
    }
  }
  if (!errors.size) {
    if (visit([entry[0].key], forward).size !== stages.size) errors.add('Every stage must be reachable from the entry point.');
    if (visit(endpoints, backward).size !== stages.size) errors.add('Every stage must have a path to a final outcome.');
  }
  return errors.size ? { errors: [...errors] } : { draft };
}
