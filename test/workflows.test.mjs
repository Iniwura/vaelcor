import test from 'node:test';
import assert from 'node:assert/strict';
import { advanceWorkflow, currentStep, startWorkflow, WORKFLOWS } from '../src/workflows.mjs';
import { ROLES } from '../src/domain.mjs';

test('each role has a bounded, ordered workflow', () => {
  for (const role of Object.values(ROLES)) {
    let flow = startWorkflow(role);
    let count = 0;
    while (!flow.complete) {
      assert.ok(currentStep(flow).key);
      flow = advanceWorkflow(flow);
      count++;
    }
    assert.equal(count, WORKFLOWS[role].length);
    assert.equal(currentStep(flow), null);
    assert.throws(() => advanceWorkflow(flow), (error) => error.code === 'WORKFLOW_COMPLETE');
  }
});

test('unknown roles fail closed', () => {
  assert.throws(() => startWorkflow('outsider'), (error) => error.code === 'INVALID_ROLE');
});
