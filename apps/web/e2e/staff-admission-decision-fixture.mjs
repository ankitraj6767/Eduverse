// Browser tests only, with the ordinary signed staff session and one synthetic case.
export function createStaffAdmissionDecisionFixture(school) {
  const root = '/api/v1/schools/' + school;
  const caseId = '1df96e2b-a44e-4ab2-8f89-e4a143f43d01';
  const pipelineId = '1df96e2b-a44e-4ab2-8f89-e4a143f43d02';
  const item = root + '/admission-cases/' + caseId;
  const definitionPath = root + '/admission-pipelines/' + pipelineId;
  const history = item + '/history';
  const answers = item + '/form-answers';
  const move = item + '/moves';
  const createdAt = '2026-11-27T09:00:00Z';
  const decisionTime = '2026-11-27T09:15:00Z';
  // A current revision 7 must have produced revision 0 at creation and
  // seven successful OPEN transitions, each with its own native history row.
  const priorStages = Array.from({length:7}, (_, index) => ({
    key:'intake-review-' + (index+1), label:'Intake review ' + (index+1), entryPoint:index===0, outcome:'OPEN',
  }));
  const intakeLineage = [...priorStages.map(({key}) => key), 'intake'];
  const intakeHistory = intakeLineage.map((nextStage, revision) => ({
    revision, previousStage:intakeLineage[revision-1] ?? null, nextStage,
    occurredAt:new Date(Date.parse(createdAt) + revision * 60_000).toISOString(),
  }));
  const stages = [
    ...priorStages,
    {key:'intake',label:'Intake',entryPoint:false,outcome:'OPEN'},
    {key:'accept',label:'Decision',entryPoint:false,outcome:'ADMITTED'},
    {key:'decline',label:'Decision',entryPoint:false,outcome:'REJECTED'},
  ];
  const workflow = {
    id:pipelineId, label:'Synthetic decision pipeline', createdAt, stages,
    transitions:[
      ...intakeLineage.slice(1).map((toStage, index) => ({fromStage:intakeLineage[index],toStage})),
      ...['accept','decline'].map((toStage) => ({fromStage:'intake',toStage})),
    ],
  };
  const seed = {id:caseId,pipelineId,reference:'FIX-DECISION',applicantName:'Synthetic decision applicant',
    stageKey:'intake',stageLabel:'Intake',outcome:'OPEN',revision:7};
  let enabled = false, current = seed, moves = [];
  return {
    readerGrants() { return enabled ? ['admissions.transition','admissions.decide'] : []; },
    health(request, json) {
      if (request.method === 'PUT' || request.method === 'DELETE') {
        enabled = request.method === 'PUT';
        current = seed;
        moves = [];
      } else if (request.method !== 'GET') return json(405, {});
      return json(200, {moves});
    },
    async handle({path, request, read, json}) {
      const url = path.pathname;
      if (![item, definitionPath, history, answers, move].includes(url)) return false;
      if (!enabled) json(404, {});
      else if (url === move && request.method === 'POST') {
        const input = JSON.parse(await read(request));
        moves.push(input);
        const to = stages.find(stage => stage.key === input.targetStage && stage.outcome !== 'OPEN');
        if (!to || Object.keys(input).length !== 2) json(422, {});
        else if (current.outcome !== 'OPEN' || input.expectedRevision !== current.revision) json(409, {});
        else {
          current = {...current,stageKey:to.key,stageLabel:to.label,outcome:to.outcome,revision:current.revision+1};
          json(200, current);
        }
      } else if (request.method !== 'GET' || url === move) json(405, {});
      else if (url === item) json(200, current);
      else if (url === definitionPath) json(200, workflow);
      else if (url === history) json(200, [
        ...intakeHistory,
        ...(current.revision === 8 ? [{revision:8,previousStage:'intake',nextStage:current.stageKey,occurredAt:decisionTime}] : []),
      ].filter(row => row.revision > Number(path.searchParams.get('after') ?? '-1'))
        .slice(0, Number(path.searchParams.get('limit') ?? '50')));
      else json(404, {});
      return true;
    },
  };
}
