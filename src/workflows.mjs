import { DomainError, ROLES } from './domain.mjs';

export const WORKFLOWS = Object.freeze({
  [ROLES.ISSUER]: Object.freeze([
    Object.freeze({ key: 'review', label: 'Review invoice facts', detail: 'Validate the canonical face and assignable ceiling.' }),
    Object.freeze({ key: 'approve', label: 'Approve financing record', detail: 'Authorize only the scoped counterparties and terms.' })
  ]),
  [ROLES.SUPPLIER]: Object.freeze([
    Object.freeze({ key: 'inspect', label: 'Inspect private offer', detail: 'Review only the consideration and residual you are entitled to see.' }),
    Object.freeze({ key: 'consent', label: 'Consent to the offer', detail: 'Consent binds the exact offer; no silent term changes.' })
  ]),
  [ROLES.FINANCIER]: Object.freeze([
    Object.freeze({ key: 'inspect', label: 'Inspect funded claim', detail: 'Review the signed claim and capacity before funding.' }),
    Object.freeze({ key: 'fund', label: 'Fund exact claim', detail: 'Only the exact authorized face can become a funded claim.' })
  ]),
  [ROLES.DEBTOR]: Object.freeze([
    Object.freeze({ key: 'inspect', label: 'Inspect repayment obligation', detail: 'Confirm the exact full repayment amount.' }),
    Object.freeze({ key: 'repay', label: 'Repay exact obligation', detail: 'Partial repayment is refundable, never an accepted installment.' }),
    Object.freeze({ key: 'settle', label: 'Release settlement', detail: 'Settlement opens only after exact full repayment is verified.' })
  ])
});

export function startWorkflow(role) {
  if (!WORKFLOWS[role]) throw new DomainError('INVALID_ROLE', 'unknown workflow role');
  return { role, index: 0, complete: false };
}

export function currentStep(workflow) {
  const steps = WORKFLOWS[workflow.role];
  if (!steps || workflow.complete || workflow.index >= steps.length) return null;
  return steps[workflow.index];
}

export function advanceWorkflow(workflow) {
  const step = currentStep(workflow);
  if (!step) throw new DomainError('WORKFLOW_COMPLETE', 'workflow is already complete');
  const nextIndex = workflow.index + 1;
  return { ...workflow, index: nextIndex, complete: nextIndex === WORKFLOWS[workflow.role].length };
}
